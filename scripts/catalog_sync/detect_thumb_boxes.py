"""Рамка гриба на першому фото кожного виду → data/catalog/thumb_boxes.json (PO 2026-12-21).

Мініатюри мінікарток у «Розпізнати» обрізаються навколо цієї рамки (build_app_catalog.py):
гриб по центру й цілий. Рамку знаходять дві моделі виділення головного об'єкта (rembg: U²-Net і
IS-Net) локально — без серверів; береться спільна рамка обох (одна часто бачить лише шапку чи
один гриб із групи). Після запуску перегляньте результат: на групах грибів моделі помиляються —
рамку виправляють вручну (так зроблено для butyriboletus_regius, grifola_frondosa, polyporus_umbellatus, kuehneromyces_mutabilis). Запуск вручну, коли додали чи замінили фото:

    pip install rembg onnxruntime pillow numpy
    python3 scripts/catalog_sync/detect_thumb_boxes.py            # лише нові фото
    python3 scripts/catalog_sync/detect_thumb_boxes.py --all      # усі наново

Рамку будь-якого фото можна поправити вручну у thumb_boxes.json: [x0, y0, x1, y1] — частки
ширини й висоти фото (0…1). Скрипт без --all існуючі рамки не чіпає.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CATALOG_JS = ROOT / "data/catalog/mushroom_catalog.js"
OUT = ROOT / "data/catalog/thumb_boxes.json"


def box_of(mask) -> list[float] | None:
    """Рамка за масою маски: 1 %…99 % уздовж кожної осі — дрібні сторонні плями не розтягують її."""
    import numpy as np

    a = np.asarray(mask, dtype=float) / 255
    a = np.where(a > 0.35, a, 0)
    if a.sum() < 1:
        return None

    def span(v):
        c = np.cumsum(v) / v.sum()
        return np.searchsorted(c, 0.01) / len(v), (np.searchsorted(c, 0.99) + 1) / len(v)

    x0, x1 = span(a.sum(0))
    y0, y1 = span(a.sum(1))
    return [round(float(x0), 4), round(float(y0), 4), round(float(min(x1, 1.0)), 4), round(float(min(y1, 1.0)), 4)]


def main() -> None:
    from PIL import Image
    from rembg import new_session, remove

    ap = argparse.ArgumentParser()
    ap.add_argument("--all", action="store_true", help="перерахувати всі рамки")
    args = ap.parse_args()
    src = CATALOG_JS.read_text(encoding="utf-8")
    catalog = json.loads(src[src.index("{"): src.rindex("}") + 1])
    boxes = {} if args.all or not OUT.exists() else json.loads(OUT.read_text(encoding="utf-8"))
    sessions = [new_session("u2net"), new_session("isnet-general-use")]
    for s in catalog["species"]:
        if not s.get("photos"):
            continue
        rel = s["photos"][0]
        if rel in boxes or not (ROOT / rel).exists():
            continue
        im = Image.open(ROOT / rel).convert("RGB")
        im.thumbnail((640, 640))
        found = [b for b in (box_of(remove(im, session=x, only_mask=True)) for x in sessions) if b]
        boxes[rel] = [min(b[0] for b in found), min(b[1] for b in found),
                      max(b[2] for b in found), max(b[3] for b in found)] if found else None
        print(f"  {s['id']}: {boxes[rel]}")
    OUT.write_text(json.dumps(dict(sorted(boxes.items())), ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    print(f"  рамок: {len(boxes)} → {OUT}")


if __name__ == "__main__":
    main()
