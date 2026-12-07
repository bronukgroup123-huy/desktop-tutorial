"""Тести обрізання офлайн карти по межі області (clip_to_region.py).

    python3 -m unittest discover -s scripts/basemap -p 'test_*.py'
"""

import gzip
import math
import os
import sys
import tempfile
import unittest

import mapbox_vector_tile
from pmtiles.reader import MmapSource, Reader, all_tiles
from pmtiles.tile import Compression, TileType, zxy_to_tileid
from pmtiles.writer import Writer
from shapely.geometry import LineString, Point, Polygon, shape

sys.path.insert(0, os.path.dirname(__file__))
import clip_to_region as clip  # noqa: E402

Z = 10


def tile_xy(lon, lat, z=Z):
    n = 2**z
    r = math.radians(lat)
    return int((lon + 180) / 360 * n), int((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n)


def tile_lonlat(z, x, y):
    """Північно-західний кут тайла."""
    n = 2**z
    lon = x / n * 360 - 180
    lat = math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * y / n))))
    return lon, lat


def encode(layers):
    return gzip.compress(
        mapbox_vector_tile.encode(layers, default_options={"y_coord_down": True, "extents": 4096}), mtime=0
    )


def decode(data):
    return mapbox_vector_tile.decode(gzip.decompress(data), default_options={"y_coord_down": True})


def write_pmtiles(path, tiles):
    with open(path, "wb") as f:
        w = Writer(f)
        for (z, x, y), data in sorted(tiles.items(), key=lambda t: zxy_to_tileid(*t[0])):
            w.write_tile(zxy_to_tileid(z, x, y), data)
        w.finalize(
            {
                "tile_type": TileType.MVT,
                "tile_compression": Compression.GZIP,
                "min_lon_e7": 0, "min_lat_e7": 0, "max_lon_e7": 0, "max_lat_e7": 0,
                "center_zoom": Z, "center_lon_e7": 0, "center_lat_e7": 0,
            },
            {"vector_layers": []},
        )


def read_pmtiles(path):
    with open(path, "rb") as f:
        g = MmapSource(f)
        header = Reader(g).header()
        return header, {zxy: data for zxy, data in all_tiles(g)}


class ClipToRegionTest(unittest.TestCase):
    def setUp(self):
        # Тайли z10 біля Житомира: область — прямокутник, правий край якого проходить посередині
        # «межового» тайла; тайл ліворуч — повністю всередині, праворуч — повністю поза областю.
        self.bx, self.by = tile_xy(28.6, 50.25)
        lon0, lat0 = tile_lonlat(Z, self.bx, self.by)
        lon1, lat1 = tile_lonlat(Z, self.bx + 1, self.by + 1)
        mid_lon = (lon0 + lon1) / 2
        self.region = Polygon([(lon0 - 3, lat1 - 2), (mid_lon, lat1 - 2), (mid_lon, lat0 + 2), (lon0 - 3, lat0 + 2)])
        self.region_geojson = {"type": "Feature", "properties": {}, "geometry": self.region.__geo_interface__}

        full = {"name": "water", "features": [{"geometry": Polygon([(0, 0), (4096, 0), (4096, 4096), (0, 4096)]), "properties": {"class": "lake"}}]}
        self.inside_bytes = encode([full])
        border = [
            {"name": "transportation", "features": [
                {"geometry": LineString([(100, 2048), (4000, 2048)]), "properties": {"class": "primary"}, "id": 7},
            ]},
            {"name": "landcover", "features": [
                {"geometry": Polygon([(1000, 1000), (3500, 1000), (3500, 3000), (1000, 3000)]), "properties": {"class": "wood"}},
                {"geometry": Polygon([(3000, 100), (4000, 100), (4000, 500), (3000, 500)]), "properties": {"class": "farmland"}},
            ]},
            {"name": "place", "features": [
                {"geometry": Point(500, 500), "properties": {"name": "Всередині"}},
                {"geometry": Point(3500, 3500), "properties": {"name": "Ззовні"}},
            ]},
        ]
        self.tmp = tempfile.TemporaryDirectory()
        self.src = os.path.join(self.tmp.name, "in.pmtiles")
        self.dst = os.path.join(self.tmp.name, "out.pmtiles")
        write_pmtiles(self.src, {
            (Z, self.bx - 1, self.by): self.inside_bytes,
            (Z, self.bx, self.by): encode(border),
            (Z, self.bx + 1, self.by): encode([full]),
        })

    def tearDown(self):
        self.tmp.cleanup()

    def run_clip(self):
        stats = clip.clip_pmtiles(self.src, self.region_geojson, self.dst)
        header, tiles = read_pmtiles(self.dst)
        return stats, header, tiles

    def test_inside_kept_byte_for_byte_outside_dropped(self):
        stats, _, tiles = self.run_clip()
        self.assertEqual((stats.kept, stats.clipped, stats.dropped), (1, 1, 1))
        self.assertEqual(tiles[(Z, self.bx - 1, self.by)], self.inside_bytes)
        self.assertNotIn((Z, self.bx + 1, self.by), tiles)

    def test_border_tile_clipped_at_the_border(self):
        _, _, tiles = self.run_clip()
        layers = decode(tiles[(Z, self.bx, self.by)])
        # дорога обрізана по межі (x = 2048 у координатах тайла), id і властивості збережено
        road = layers["transportation"]["features"][0]
        xs = [c[0] for c in shape(road["geometry"]).coords]
        self.assertAlmostEqual(max(xs), 2048, delta=2)
        self.assertEqual(road["properties"]["class"], "primary")
        self.assertEqual(road["id"], 7)
        # ліс обрізаний, поле повністю поза областю — зникло
        covers = layers["landcover"]["features"]
        self.assertEqual([f["properties"]["class"] for f in covers], ["wood"])
        self.assertLessEqual(shape(covers[0]["geometry"]).bounds[2], 2050)
        # підпис поза областю зник
        self.assertEqual([f["properties"]["name"] for f in layers["place"]["features"]], ["Всередині"])

    def test_header_bounds_follow_region(self):
        _, header, _ = self.run_clip()
        minx, miny, maxx, maxy = self.region.bounds
        self.assertEqual(header["min_lon_e7"], int(minx * 1e7))
        self.assertEqual(header["max_lat_e7"], int(maxy * 1e7))
        self.assertEqual(header["tile_compression"], Compression.GZIP)

    def test_nothing_inside_is_an_error(self):
        far = {"type": "Polygon", "coordinates": [[[10, 10], [11, 10], [11, 11], [10, 11], [10, 10]]]}
        with self.assertRaises(ValueError):
            clip.clip_pmtiles(self.src, far, self.dst)

    def test_region_geojson_forms(self):
        geom = self.region.__geo_interface__
        for form in (geom, {"type": "Feature", "geometry": geom}, {"type": "FeatureCollection", "features": [{"type": "Feature", "geometry": geom}]}):
            self.assertAlmostEqual(clip.load_region(form).area, self.region.area, places=9)


if __name__ == "__main__":
    unittest.main()
