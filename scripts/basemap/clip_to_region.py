#!/usr/bin/env python3
"""Обрізати офлайн карту області (PMTiles, векторні тайли MVT) рівно по межі області.

Рішення PO 2026-12-07: за межею області в файлі карти не лишається нічого — ні доріг, ні лісів,
ні підписів сусідніх областей. Телефону нема чого завантажувати й малювати поза областю;
там лише фон застосунку (лісова текстура).

    python3 clip_to_region.py IN.pmtiles REGION.geojson OUT.pmtiles

Для кожного тайла:
  * тайл (з буфером) повністю всередині області — без змін (байти ті самі);
  * повністю поза областю — викидається;
  * на межі — кожен об'єкт обрізається по межі в координатах тайла; точки (підписи) поза
    областю зникають; порожній тайл викидається.

Залежності: pmtiles, mapbox-vector-tile, shapely, numpy (див. requirements.txt поруч).
"""

from __future__ import annotations

import gzip
import json
import math
import sys
from dataclasses import dataclass, field

import mapbox_vector_tile
import numpy as np
import shapely
from pmtiles.reader import MmapSource, Reader, all_tiles
from pmtiles.tile import Compression, zxy_to_tileid
from pmtiles.writer import Writer
from shapely.geometry import box, shape
from shapely.prepared import prep

# Буфер тайла (частка ширини). Planetiler пише 4 px з 256, tippecanoe — 5; беремо із запасом,
# щоб «тайл усередині» означало «і його буфер усередині».
TILE_BUFFER = 8 / 256


# ─── Геометрія області ─────────────────────────────────────────────────────


def load_region(geojson: dict):
    """Polygon / MultiPolygon із GeoJSON (Geometry, Feature або FeatureCollection), lon/lat."""
    if geojson.get("type") == "FeatureCollection":
        geoms = [shape(f["geometry"]) for f in geojson["features"] if f.get("geometry")]
        geom = shapely.union_all(geoms)
    elif geojson.get("type") == "Feature":
        geom = shape(geojson["geometry"])
    else:
        geom = shape(geojson)
    geom = shapely.make_valid(geom)
    polys = _polygonal(geom)
    if polys is None or polys.is_empty:
        raise ValueError("region has no polygon")
    return polys


def to_world(geom):
    """lon/lat → Web Mercator в одиничному квадраті [0, 1] (y донизу, як у тайлах)."""

    def fwd(coords):
        lon = coords[:, 0]
        lat = np.clip(coords[:, 1], -85.0511287798, 85.0511287798)
        rad = np.radians(lat)
        x = (lon + 180.0) / 360.0
        y = (1.0 - np.log(np.tan(rad) + 1.0 / np.cos(rad)) / math.pi) / 2.0
        return np.column_stack([x, y])

    return shapely.transform(geom, fwd)


# ─── Обрізання одного тайла ────────────────────────────────────────────────


def _polygonal(geom):
    """Лише полігональні частини (перетин може дати лінії/точки на самій межі)."""
    if geom.is_empty:
        return None
    if geom.geom_type in ("Polygon", "MultiPolygon"):
        return geom
    if geom.geom_type == "GeometryCollection":
        parts = [g for g in geom.geoms if g.geom_type in ("Polygon", "MultiPolygon")]
        return shapely.union_all(parts) if parts else None
    return None


def _same_kind(result, kind: str):
    """Залишити частини того самого виду, що й вихідний об'єкт."""
    if result is None or result.is_empty:
        return None
    if kind == "polygon":
        return _polygonal(result)
    wanted = {"line": ("LineString", "MultiLineString"), "point": ("Point", "MultiPoint")}[kind]
    if result.geom_type in wanted:
        return result
    if result.geom_type == "GeometryCollection":
        parts = [g for g in result.geoms if g.geom_type in wanted]
        if not parts:
            return None
        merged = shapely.union_all(parts)
        return merged if merged.geom_type in wanted else None
    return None


def _kind(geom_type: str) -> str:
    if "Polygon" in geom_type:
        return "polygon"
    if "LineString" in geom_type:
        return "line"
    return "point"


def clip_tile_layers(layers: dict, clip) -> list[dict]:
    """Обрізати декодовані шари тайла полігоном `clip` (координати тайла, y донизу)."""
    clip_p = prep(clip)
    out = []
    for name, layer in layers.items():
        extent = layer.get("extent", 4096)
        features = []
        for f in layer["features"]:
            geom = shape(f["geometry"])
            if geom.is_empty:
                continue
            kind = _kind(geom.geom_type)
            if kind == "point":
                kept = geom if clip_p.contains(geom) else _same_kind(geom.intersection(clip), "point")
            else:
                if not geom.is_valid:
                    geom = _same_kind(shapely.make_valid(geom), kind)
                    if geom is None:
                        continue
                if clip_p.contains(geom):
                    kept = geom
                elif not clip_p.intersects(geom):
                    kept = None
                else:
                    kept = _same_kind(geom.intersection(clip), kind)
            kept = _same_kind(kept, kind)
            if kept is None or kept.is_empty:
                continue
            feat = {"geometry": kept, "properties": f.get("properties", {})}
            if f.get("id") is not None:
                feat["id"] = f["id"]
            features.append(feat)
        if features:
            out.append({"name": name, "features": features, "extent": extent})
    return out


@dataclass
class ClipStats:
    kept: int = 0
    clipped: int = 0
    dropped: int = 0
    bytes_in: int = 0
    bytes_out: int = 0
    by_zoom: dict = field(default_factory=dict)


def tile_world_box(z: int, x: int, y: int, buffer: float = 0.0):
    n = 2**z
    b = buffer / n
    return box(x / n - b, y / n - b, (x + 1) / n + b, (y + 1) / n + b)


def region_in_tile(region_world, z: int, x: int, y: int, extent: int):
    """Частина області в межах тайла (з буфером), у координатах тайла 0…extent."""
    n = 2**z
    part = region_world.intersection(tile_world_box(z, x, y, TILE_BUFFER))
    if part.is_empty:
        return None

    def to_tile(coords):
        return np.column_stack([(coords[:, 0] * n - x) * extent, (coords[:, 1] * n - y) * extent])

    return _polygonal(shapely.transform(part, to_tile))


def clip_tile(data: bytes, z: int, x: int, y: int, region_world, region_prep, gz: bool) -> tuple[str, bytes | None]:
    """→ ("kept" | "clipped" | "dropped", байти тайла або None)."""
    buffered = tile_world_box(z, x, y, TILE_BUFFER)
    if not region_prep.intersects(buffered):
        return "dropped", None
    if region_prep.contains(buffered):
        return "kept", data
    raw = gzip.decompress(data) if gz else data
    layers = mapbox_vector_tile.decode(raw, default_options={"y_coord_down": True})
    extents = {layer.get("extent", 4096) for layer in layers.values()} or {4096}
    out_layers = []
    for extent in extents:
        clip = region_in_tile(region_world, z, x, y, extent)
        if clip is None:
            continue
        same = {k: v for k, v in layers.items() if v.get("extent", 4096) == extent}
        out_layers += clip_tile_layers(same, clip)
    if not out_layers:
        return "dropped", None
    encoded = b"".join(
        mapbox_vector_tile.encode(
            [{"name": layer["name"], "features": layer["features"]}],
            default_options={"y_coord_down": True, "extents": layer["extent"]},
        )
        for layer in out_layers
    )
    return "clipped", (gzip.compress(encoded, mtime=0) if gz else encoded)


# ─── Файл ──────────────────────────────────────────────────────────────────


def clip_pmtiles(src_path: str, region_geojson: dict, dst_path: str) -> ClipStats:
    region_ll = load_region(region_geojson)
    region_world = to_world(region_ll)
    region_prep = prep(region_world)
    stats = ClipStats()

    with open(src_path, "rb") as f_in:
        get_bytes = MmapSource(f_in)
        reader = Reader(get_bytes)
        header = reader.header()
        metadata = reader.metadata()
        gz = header["tile_compression"] == Compression.GZIP
        out_tiles: list[tuple[int, bytes]] = []
        for (z, x, y), data in all_tiles(get_bytes):
            stats.bytes_in += len(data)
            status, out = clip_tile(data, z, x, y, region_world, region_prep, gz)
            setattr(stats, status, getattr(stats, status) + 1)
            zs = stats.by_zoom.setdefault(z, {"kept": 0, "clipped": 0, "dropped": 0})
            zs[status] += 1
            if out is not None:
                out_tiles.append((zxy_to_tileid(z, x, y), out))
                stats.bytes_out += len(out)

    if not out_tiles:
        raise ValueError("nothing left inside the region")
    out_tiles.sort(key=lambda t: t[0])

    minx, miny, maxx, maxy = region_ll.bounds
    header = dict(header)
    header["min_lon_e7"], header["min_lat_e7"] = int(minx * 1e7), int(miny * 1e7)
    header["max_lon_e7"], header["max_lat_e7"] = int(maxx * 1e7), int(maxy * 1e7)
    c = region_ll.representative_point()
    header["center_lon_e7"], header["center_lat_e7"] = int(c.x * 1e7), int(c.y * 1e7)
    metadata = dict(metadata)
    metadata["clipped_to_region"] = True

    with open(dst_path, "wb") as f_out:
        writer = Writer(f_out)
        for tile_id, data in out_tiles:
            writer.write_tile(tile_id, data)
        writer.finalize(header, metadata)
    return stats


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    with open(argv[2], encoding="utf-8") as f:
        region = json.load(f)
    s = clip_pmtiles(argv[1], region, argv[3])
    print(
        f"tiles kept {s.kept}, clipped {s.clipped}, dropped {s.dropped}; "
        f"tile bytes {s.bytes_in} → {s.bytes_out}"
    )
    for z in sorted(s.by_zoom):
        print(f"  z{z}: {s.by_zoom[z]}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
