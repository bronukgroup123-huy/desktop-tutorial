#!/usr/bin/env python3
"""Шафа-вітрина з генератора (1536×1024, три однакові секції) → частини для TrophyCabinet (trophy_cabinet.dart).

  python3 -I scripts/shop/cut_cabinet.py SRC.png ID LEFT TOP RIGHT BOTTOM BAY_Y0 BAY_Y1

LEFT/TOP/RIGHT/BOTTOM — внутрішній край рамки (пікселі оригіналу); BAY_Y0..BAY_Y1 — середня секція: від низу
передньої грані верхньої полиці до низу передньої грані середньої. Пише в flutter_client/assets/shop/trophy_shelf/:
  <id>_frame.webp 768×512 — рамка, середина прозора (дев'ять частин у застосунку);
  <id>_bay.webp   624×185 — секція (середина по ширині, без бічних стінок), повторюється для кожної полиці;
  <id>_wall.webp  624×87  — смуга стіни без полиці — під заголовок.
Друкує параметри для CabinetStyle (shelfTop, frameSlice у пікселях 768×512).
"""
import sys

import numpy as np
from PIL import Image

OUT = 'flutter_client/assets/shop/trophy_shelf'


def main():
    src, sid = sys.argv[1], sys.argv[2]
    left, top, right, bottom, y0, y1 = map(int, sys.argv[3:9])
    im = Image.open(src).convert('RGBA')
    w, h = im.size
    a = np.asarray(im).copy()
    a[top:bottom, left:right, 3] = 0
    Image.fromarray(a, 'RGBA').resize((768, 512), Image.LANCZOS).save(
        f'{OUT}/{sid}_frame.webp', 'WEBP', quality=82, alpha_quality=90, method=6)
    rgb = im.convert('RGB')
    x0, x1 = int(w * 0.195), int(w * 0.805)
    rgb.crop((x0, y0, x1, y1)).resize((624, 185), Image.LANCZOS).save(f'{OUT}/{sid}_bay.webp', 'WEBP', quality=80, method=6)
    wy = y1 + 22
    rgb.crop((x0, wy, x1, wy + 130)).resize((624, 87), Image.LANCZOS).save(f'{OUT}/{sid}_wall.webp', 'WEBP', quality=80, method=6)
    # верх полиці в секції: перший світлий рядок після темної стіни (нижня третина секції)
    rows = np.asarray(rgb.convert('L')).astype(float)[y0:y1, x0:x1].mean(1)
    start = int(len(rows) * 0.55)
    wall_lum = rows[start - 20:start].mean()
    shelf = next(i for i in range(start, len(rows)) if rows[i] > wall_lum * 1.8)
    k = 768 / w
    print(f"'{sid}': (shelfTop: {shelf / len(rows):.2f}, frameSlice: Rect.fromLTRB({left * k:.0f}, {top * k:.0f}, "
          f"{right * k:.0f}, {bottom * k:.0f})),")


if __name__ == '__main__':
    main()
