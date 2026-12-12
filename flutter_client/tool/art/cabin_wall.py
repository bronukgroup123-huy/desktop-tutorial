"""Стіна зрубу для вкладки «Профіль» (PO 2026-12-12, «Хатинка грибника»).

Малюється процедурно (numpy + Pillow), щоб макет не чекав на згенеровану картинку:
горизонтальні колоди з об'ємом, волокнами й сучками, пакля між ними, торці колод по краях,
м'яке денне світло з лівого верхнього кута. Запуск: python3 tool/art/cabin_wall.py
→ assets/profile/cabin_wall.webp
"""
import sys

import numpy as np
from PIL import Image, ImageFilter

W, H = 1080, 2400  # пропорції телефона (9:20): на екрані колода ≈ 57 px
LOG = 150  # висота колоди, px
rng = np.random.default_rng(12)


def smooth_noise(h, w, cells_y, cells_x, seed):
    r = np.random.default_rng(seed).random((cells_y, cells_x)).astype(np.float32)
    im = Image.fromarray((r * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC)
    return np.asarray(im, dtype=np.float32) / 255.0


yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)

# волокна: дуже витягнуті вздовж колоди (x), дрібні поперек (y)
grain = (
    0.55 * smooth_noise(H, W, H // 5, 6, 1)
    + 0.30 * smooth_noise(H, W, H // 2, 14, 2)
    + 0.15 * smooth_noise(H, W, H, 40, 3)
)
blot = smooth_noise(H, W, 14, 8, 4)  # великі плями кольору (акварель)

img = np.zeros((H, W, 3), np.float32)
base_colors = [np.array(c, np.float32) / 255 for c in [(196, 140, 82), (184, 128, 74), (204, 150, 92), (190, 134, 78)]]

n_logs = H // LOG + 2
for i in range(n_logs):
    y0 = i * LOG - LOG // 3
    sel = (yy >= y0) & (yy < y0 + LOG)
    if not sel.any():
        continue
    v = (yy - y0) / LOG  # 0 — верх колоди, 1 — низ
    # об'єм колоди: світліше трохи вище середини, темніше до країв
    shade = np.clip(np.sin(np.clip(v * 1.04 - 0.02, 0, 1) * np.pi), 0, 1) ** 0.55
    shade = 0.50 + 0.50 * shade - 0.10 * np.clip(v - 0.6, 0, 1)
    col = base_colors[i % len(base_colors)] * (0.94 + 0.12 * rng.random())
    # кільця-волокна: тонкі темні лінії, що хвилясто йдуть уздовж колоди
    rings = 0.5 + 0.5 * np.sin(v * 48 + grain * 9 + i)
    lines = np.clip((rings - 0.86) / 0.14, 0, 1)
    tone = shade * (0.88 + 0.22 * grain) * (1 - 0.18 * lines) * (0.95 + 0.1 * blot)
    for c in range(3):
        img[..., c] = np.where(sel, col[c] * tone, img[..., c])
    # сучки
    for _ in range(rng.integers(0, 3)):
        kx, ky = rng.uniform(120, W - 120), y0 + LOG * rng.uniform(0.38, 0.62)
        rx, ry = rng.uniform(16, 26), rng.uniform(7, 11)
        d = np.sqrt(((xx - kx) / rx) ** 2 + ((yy - ky) / ry) ** 2)
        k = np.clip(1.6 - d, 0, 1) * sel
        ring = (0.5 + 0.5 * np.cos(d * 7)) * np.clip(2.6 - d, 0, 1) * sel
        img *= (1 - 0.28 * k)[..., None]
        img *= (1 - 0.10 * ring)[..., None]
    # пакля між колодами: світла волокниста смуга з тінню від верхньої колоди
    gap = y0 + LOG
    band = np.exp(-(((yy - gap) / 5.5) ** 2))
    fibers = 0.75 + 0.25 * smooth_noise(H, W, H // 3, 60, 10 + i)
    oakum = np.array([150, 128, 96], np.float32) / 255 * fibers[..., None]
    img = img * (1 - band[..., None] * 0.85) + oakum * band[..., None] * 0.85
    shadow = np.exp(-np.clip(yy - gap - 3, 0, None) / 10) * (yy > gap + 3) * (yy < gap + 40)
    img *= (1 - 0.22 * shadow)[..., None]

# торці колод по краях стіни (кути зрубу): півкола з річними кільцями
for i in range(n_logs):
    cy = i * LOG - LOG // 3 + LOG / 2
    for cx in (-18, W + 18):
        r = LOG * 0.47
        d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / r
        inside = d < 1
        wood = np.array([212, 168, 112], np.float32) / 255
        tone = (0.92 + 0.08 * np.cos(d * 16 + grain * 1.5)) * (1 - 0.22 * d)
        edge = np.clip((d - 0.86) / 0.14, 0, 1)
        bark = np.array([92, 62, 38], np.float32) / 255
        endc = wood * tone[..., None] * (1 - edge[..., None]) + bark * edge[..., None]
        img = np.where(inside[..., None], endc, img)

# світло: з лівого верхнього кута, м'який промінь від віконця, темніше до низу й країв
light = 0.86 + 0.22 * (1 - xx / W) * (1 - yy / H * 0.6)
beam_d = (xx * 0.62 + yy * 0.78) / 1000.0
beam = np.exp(-(((beam_d - 0.62) / 0.16) ** 2)) * np.clip(1 - yy / (H * 0.9), 0, 1)
light += 0.20 * beam
vign = 1 - 0.18 * (np.abs(xx / W - 0.5) * 2) ** 2.4 - 0.10 * (yy / H) ** 2
img = img * (light * vign)[..., None]
# теплий акварельний відтінок і трохи «паперу»
paper = smooth_noise(H, W, H // 3, W // 3, 99)
img = img * (0.97 + 0.06 * paper[..., None])
img = np.clip(img, 0, 1)

out = Image.fromarray((img * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.9))
dst = sys.argv[1] if len(sys.argv) > 1 else 'assets/profile/cabin_wall.webp'
out.save(dst, 'WEBP', quality=80, method=6)
print(dst, out.size)
