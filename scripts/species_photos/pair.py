#!/usr/bin/env python3
"""Одна картинка «молодий ліворуч, дорослий праворуч» на білому тлі → два WebP із прозорим тлом.

  python3 -I scripts/species_photos/pair.py ASSETS_DIR species_id=image.png[#solid] [...]

Пише ASSETS_DIR/large/<id>.webp (дорослий, 512×512) і ASSETS_DIR/small/<id>.webp (молодий, 192×192) —
як решта фото довідника (catalog_detail_screen.dart: kSpeciesLargePhotos / kSpeciesSmallPhotos).
`id=small_only:image.png` — картинка лише з молодим (наприклад 15а) → тільки small.

Розріз: стовпчик між грибами, де найменше непрозорих пікселів (у середніх 30–70 % ширини); якщо гриби
стикаються — там, де вони найтонші. Тло прибирає `cutout.py` (той самий край без білого ореолу).
Потрібно: Pillow, numpy, scipy.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cutout import cutout, frame  # noqa: E402


def split_column(alpha):
    """Колонка розрізу: найширший «порожній» проміжок у середині, інакше — найтонше місце."""
    w = alpha.shape[1]
    cover = (alpha > 20).sum(0)
    lo, hi = int(w * 0.3), int(w * 0.7)
    mid = cover[lo:hi]
    empty = mid <= max(2, int(alpha.shape[0] * 0.002))
    if empty.any():
        best, run, start, best_start = 0, 0, 0, 0
        for i, e in enumerate(empty):
            if e:
                if run == 0:
                    start = i
                run += 1
                if run > best:
                    best, best_start = run, start
            else:
                run = 0
        return lo + best_start + best // 2
    return lo + int(np.argmin(mid))


def main():
    out = sys.argv[1]
    for d in ('large', 'small'):
        os.makedirs(os.path.join(out, d), exist_ok=True)
    for arg in sys.argv[2:]:
        sid, path = arg.split('=', 1)
        solid = path.endswith('#solid')
        path = path.removesuffix('#solid')
        small_only = path.startswith('small_only:')
        path = path.removeprefix('small_only:')
        rgba = cutout(path, pockets=not solid)
        if small_only:
            frame(rgba, 192).save(os.path.join(out, 'small', f'{sid}.webp'), 'WEBP', quality=88, method=6)
            print(f'{sid}: small only')
            continue
        col = split_column(rgba[..., 3])
        left, right = rgba.copy(), rgba.copy()
        left[:, col:, 3] = 0
        right[:, :col, 3] = 0
        frame(right, 512).save(os.path.join(out, 'large', f'{sid}.webp'), 'WEBP', quality=86, method=6)
        frame(left, 192).save(os.path.join(out, 'small', f'{sid}.webp'), 'WEBP', quality=88, method=6)
        print(f'{sid}: split at {col}/{rgba.shape[1]}')


if __name__ == '__main__':
    main()
