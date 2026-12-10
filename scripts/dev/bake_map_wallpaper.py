#!/usr/bin/env python3
"""Готує фон-«шпалери» карти (ADR-020 §9 п. 10): розмиття + легкий серпанок «висоти».

Карта ніби висить над фоном на кілька кілометрів: далекий фон м'якший і світліший
(повітряна перспектива). Ефект запікається у файл — на телефоні нуль додаткової роботи.

    python3 -I scripts/dev/bake_map_wallpaper.py [--sigma 1.6] [--haze 0.18]

Джерело — flutter_client/design/map_wallpaper_source.webp (малюнок PO, не входить у застосунок).
"""
import argparse

from PIL import Image, ImageFilter

SRC = "flutter_client/design/map_wallpaper_source.webp"
OUT = "flutter_client/assets/textures/map_wallpaper.webp"
HAZE_COLOR = (243, 241, 236)  # «земля» області (#f3f1ec)

p = argparse.ArgumentParser()
p.add_argument("--sigma", type=float, default=1.6, help="розмиття, px джерела (≈ ×1.7 на екрані)")
p.add_argument("--haze", type=float, default=0.18, help="частка світлого серпанку 0…1")
a = p.parse_args()
im = Image.open(SRC).convert("RGB")
if a.sigma > 0:
    im = im.filter(ImageFilter.GaussianBlur(a.sigma))
im = Image.blend(im, Image.new("RGB", im.size, HAZE_COLOR), a.haze)
im.save(OUT, "WEBP", quality=88, method=6)
print(f"{OUT}: {im.size[0]}×{im.size[1]}, sigma={a.sigma}, haze={a.haze}")
