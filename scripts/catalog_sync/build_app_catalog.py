"""Довідник для застосунку (рішення PO 2026-11-15).

Джерела (data/catalog/, колишня вебверсія — прибрана разом із Vercel, WEB-001):
  * data/catalog/mushroom_catalog.js     — види, атрибути, фото;
  * data/catalog/mushroom_descriptions.js — книжкові описи.

Результат:
  * flutter_client/assets/catalog/catalog.json.gz — види з фото (як показує веб-довідник):
    назва, латина, їстівність, Червона книга, Топ-20 / популярні, місяці, дерева, сезони,
    імена фото й опис. Вбудовується в застосунок — працює без інтернету.
  * --photos DIR — фото для телефону (WebP: до 1080 px і мініатюра 420 px для списку) з
    іменами <id>-<n>.webp / <id>-0-c.webp, запаковані в архіви tar: <id>.tar — фото виду,
    thumbs-c.tar — мініатюри всіх видів (гриб по центру, data/catalog/thumb_boxes.json). Архіви, а не окремі файли: GitHub обмежує кількість
    завантажень у реліз (сотні окремих фото впираються в ліміт). manifest.json — розміри
    архівів (для «Фото без інтернету» в застосунку). Їх викладає
    .github/workflows/catalog.yml у реліз «catalog-photos»; застосунок завантажує архів виду під
    час перегляду, розпаковує й зберігає фото на телефоні.

Запуск: python3 scripts/catalog_sync/build_app_catalog.py [--photos dist/catalog]
"""
from __future__ import annotations

import argparse
import gzip
import io
import json
import tarfile
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOG_JS = ROOT / "data/catalog/mushroom_catalog.js"
DESC_JS = ROOT / "data/catalog/mushroom_descriptions.js"
OUT = ROOT / "flutter_client/assets/catalog/catalog.json.gz"

FULL_PX = 1080

# Мініатюри мінікарток (PO 2026-12-21: «гриб чітко в центрі і не обрізаний»): обрізані під форму картки
# навколо рамки гриба з data/catalog/thumb_boxes.json (знайдена автоматично — detect_thumb_boxes.py,
# можна поправити вручну). Нове ім'я (-c, thumbs-c.tar) — щоб телефони взяли нові замість збережених старих.
THUMB_BOXES = ROOT / "data/catalog/thumb_boxes.json"
THUMB_SIZE = (480, 400)  # 1.2 — середина форм фото на картці (1.0–1.57 на різних телефонах і шрифтах)
# Безпечна зона мініатюри (частки): гриб лишається в ній при будь-якій обрізці картки й під мохом
# зверху/з боків. Гриб — по центру цієї зони.
THUMB_SAFE = (0.07, 0.09, 0.93, 0.96)
# Якщо фото не дає відцентрувати без порожнього краю — дозволено зсунути гриб, поки він у цій зоні;
# інакше краї доповнюються тим самим фото, розмитим (як на сторінці виду).
THUMB_LOOSE = (0.03, 0.05, 0.97, 0.985)
THUMB_MARGIN = 0.02  # запас навколо гриба (частка його розміру)
THUMB_MIN_ZOOM = 0.5  # не збільшувати дрібний гриб більше, ніж до половини кадру


def load_js_object(path: Path) -> dict:
    s = path.read_text(encoding="utf-8")
    start = s.index("{")
    end = s.rstrip().rstrip(";").rindex("}") + 1
    return json.loads(s[start:end])


def photo_credits(lic: dict) -> list[dict]:
    """Автори фото з `license` (scripts/build_licenses.py): `credits`, а для старого запису —
    один автор із полів верхнього рівня."""
    credits = lic.get("credits")
    if not credits and lic.get("author"):
        credits = [{k: lic[k] for k in ("author", "type", "url", "sources") if lic.get(k)}]
    return [{k: c[k] for k in ("author", "type", "url", "sources") if c.get(k)} for c in credits or []]


def red_book_source(src: dict | None) -> dict | None:
    if not src or not (src.get("text") or src.get("url")):
        return None
    return {k: src[k].strip() for k in ("text", "url") if src.get(k)}


def photo_name(species_id: str, n: int, thumb: bool = False) -> str:
    return f"{species_id}-{n}{'-c' if thumb else ''}.webp"


def build() -> tuple[dict, list[tuple[Path, str, int]]]:
    catalog = load_js_object(CATALOG_JS)
    descriptions = load_js_object(DESC_JS)
    species, photos = [], []
    for s in catalog["species"]:
        if not s.get("photos"):
            continue  # як у веб-довіднику: показуємо види з фото
        sid = s["id"]
        names = []
        for n, rel in enumerate(s["photos"]):
            src = ROOT / rel
            if not src.exists():
                print(f"  ! немає файлу {rel}", file=sys.stderr)
                continue
            names.append(photo_name(sid, n))
            photos.append((src, photo_name(sid, n), FULL_PX))
            if n == 0:
                photos.append((src, photo_name(sid, 0, thumb=True), 0))  # 0 — мініатюра мінікартки
        attrs = s.get("attrs") or {}
        lic = s.get("license") or {}
        species.append({
            "id": sid,
            "name": s["name"],
            "latin": s.get("latin", ""),
            "edibility": s.get("edibility") or "",
            "red_listed": bool(s.get("red_listed")),
            "rarity": s.get("rarity") or "",
            "top20": bool(s.get("top20")),
            "popular": bool(s.get("popular")),
            "months": s.get("months") or [],
            "peak_months": s.get("peak_months") or [],
            "tree": attrs.get("tree") or [],
            "season": attrs.get("season") or [],
            # Області, де вид поширений (коди як у ukraine_oblasts.json) — карта на сторінці виду.
            "zones": s.get("zones") or [],
            "photos": names,
            # Автори й ліцензії фото (CC BY — підпис обов'язковий): КОЖЕН автор з файлу ліцензії
            # папки виду — свій рядок із ліцензією та посиланнями на його фото.
            "credits": photo_credits(lic),
            # Джерело статусу Червоної книги (посилання.txt у папці виду).
            "red_book_source": red_book_source(s.get("red_book_source")),
            # Ключі описів — через дефіс (agaricus-arvensis), id видів — через підкреслення.
            "description": descriptions.get(sid.replace("_", "-")) or descriptions.get(sid) or "",
        })
    species.sort(key=lambda x: x["name"])
    return {"version": catalog["meta"].get("generated", ""), "species": species}, photos


def thumb_crop(w: int, h: int, box: list[float] | None) -> tuple[float, float, float, float]:
    """Кадр мініатюри в пікселях джерела (може виходити за фото — тоді краї доповнюються).

    Гриб (рамка [box] у частках фото + запас) — по центру безпечної зони [THUMB_SAFE] кадру форми [THUMB_SIZE].
    """
    tw, th = THUMB_SIZE
    t = tw / th
    bx0, by0, bx1, by1 = box or [0.0, 0.0, 1.0, 1.0]
    bx0, bx1, by0, by1 = bx0 * w, bx1 * w, by0 * h, by1 * h
    mx, my = (bx1 - bx0) * THUMB_MARGIN, (by1 - by0) * THUMB_MARGIN
    bx0, bx1, by0, by1 = max(0, bx0 - mx), min(w, bx1 + mx), max(0, by0 - my), min(h, by1 + my)
    sx0, sy0, sx1, sy1 = THUMB_SAFE
    sw, sh = sx1 - sx0, sy1 - sy0
    full_h = min(h, w / t)  # найбільший кадр без порожніх країв
    ch = max((by1 - by0) / sh, (bx1 - bx0) / (sw * t), THUMB_MIN_ZOOM * full_h)
    cw = ch * t

    def place(b0: float, b1: float, size: float, c: float, s0: float, s1: float, l0: float, l1: float) -> float:
        want = (b0 + b1) / 2 - (s0 + s1) / 2 * c  # гриб по центру безпечної зони
        if c > size:
            return want  # кадр більший за фото — краї доповнюються з обох боків
        x = min(max(want, 0.0), size - c)  # без порожніх країв
        # не далі, ніж дозволяє вільна зона: гриб не вилазить під мох і за край картки
        lo, hi = b1 - l1 * c, b0 - l0 * c
        return min(max(x, lo), hi) if lo <= hi else want

    x0 = place(bx0, bx1, w, cw, sx0, sx1, THUMB_LOOSE[0], THUMB_LOOSE[2])
    y0 = place(by0, by1, h, ch, sy0, sy1, THUMB_LOOSE[1], THUMB_LOOSE[3])
    return x0, y0, x0 + cw, y0 + ch


def _thumb(im, box: list[float] | None):
    """Мініатюра мінікартки: гриб по центру, цілий; порожні краї — те саме фото, розмите."""
    from PIL import Image, ImageDraw, ImageFilter

    w, h = im.size
    x0, y0, x1, y1 = thumb_crop(w, h, box)
    cw, ch = x1 - x0, y1 - y0
    tw, th = THUMB_SIZE
    if x0 >= -0.5 and y0 >= -0.5 and x1 <= w + 0.5 and y1 <= h + 0.5:
        return im.resize((tw, th), Image.LANCZOS, box=(max(0, x0), max(0, y0), min(w, x1), min(h, y1)))
    k = tw / cw
    # тло — те саме фото на весь кадр, розмите
    cover = max(tw / w, th / h)
    bg = im.resize((max(tw, round(w * cover)), max(th, round(h * cover))), Image.LANCZOS)
    bg = bg.crop(((bg.width - tw) // 2, (bg.height - th) // 2, (bg.width - tw) // 2 + tw, (bg.height - th) // 2 + th))
    bg = bg.filter(ImageFilter.GaussianBlur(tw * 0.04))
    # фото — у своєму місці кадру, з м'яким краєм
    pw, ph = round(w * k), round(h * k)
    fg = im.resize((pw, ph), Image.LANCZOS)
    mask = Image.new("L", (pw, ph), 0)
    f = max(2, round(tw * 0.02))
    ImageDraw.Draw(mask).rectangle((f, f, pw - 1 - f, ph - 1 - f), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(f / 2))
    bg.paste(fg, (round(-x0 * k), round(-y0 * k)), mask)
    return bg


_boxes: dict | None = None


def _thumb_box(src: Path) -> list[float] | None:
    global _boxes
    if _boxes is None:
        _boxes = json.loads(THUMB_BOXES.read_text(encoding="utf-8")) if THUMB_BOXES.exists() else {}
    return _boxes.get(src.relative_to(ROOT).as_posix())


def _webp(src: Path, px: int) -> bytes:
    from PIL import Image  # pip install pillow

    buf = io.BytesIO()
    with Image.open(src) as im:
        im = im.convert("RGB")
        if px == 0:
            im = _thumb(im, _thumb_box(src))
        else:
            im.thumbnail((px, px))
        im.save(buf, "WEBP", quality=78 if px == FULL_PX else 72, method=6)
    return buf.getvalue()


def _add(tar: tarfile.TarFile, name: str, data: bytes) -> None:
    info = tarfile.TarInfo(name)
    info.size = len(data)
    info.mtime = 0  # однаковий вміст — однаковий архів
    info.mode = 0o644
    tar.addfile(info, io.BytesIO(data))


def bundle_name(photo: str) -> str:
    """Архів, у якому лежить фото: мініатюри — thumbs-c.tar, решта — <id>.tar."""
    if photo.endswith("-c.webp"):
        return "thumbs-c.tar"
    return photo.rsplit("-", 1)[0] + ".tar"


def write_photos(photos: list[tuple[Path, str, int]], out_dir: Path) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    bundles: dict[str, list[tuple[str, bytes]]] = {}
    for src, name, px in photos:
        bundles.setdefault(bundle_name(name), []).append((name, _webp(src, px)))
    for bundle, files in sorted(bundles.items()):
        with tarfile.open(out_dir / bundle, "w", format=tarfile.USTAR_FORMAT) as tar:
            for name, data in sorted(files):
                _add(tar, name, data)
    sizes = {b: (out_dir / b).stat().st_size for b in sorted(bundles)}
    total = sum(sizes.values())
    # Розміри архівів — застосунок показує, скільки займе «Завантажити всі фото», і прогрес.
    (out_dir / "manifest.json").write_text(
        json.dumps({"total": total, "bundles": sizes}, separators=(",", ":")), encoding="utf-8")
    print(f"  фото: {len(photos)} шт. у {len(bundles)} архівах, {total / 1e6:.1f} МБ → {out_dir}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--photos", type=Path, help="куди покласти фото для релізу catalog-photos")
    args = ap.parse_args()
    data, photos = build()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    raw = json.dumps(data, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    # mtime=0 — однаковий вміст дає однаковий файл (без зайвих змін у git).
    with gzip.GzipFile(OUT, "wb", compresslevel=9, mtime=0) as f:
        f.write(raw)
    print(f"  довідник: {len(data['species'])} видів, {len(raw) / 1e3:.0f} КБ → {OUT.stat().st_size / 1e3:.0f} КБ gzip")
    if args.photos:
        write_photos(photos, args.photos)


if __name__ == "__main__":
    main()
