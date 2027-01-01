#!/usr/bin/env python3
"""«Чи є на фото гриб» — ваги для flutter_client/assets/ai/mushroom_gate.json (ADR-018 §18.4).

Лінійний критерій (логістична регресія) на векторах кодувальника зображень із релізу `ai-model`.
Фото — Open Images V7 (images.json: лише id; розмітка CC BY 4.0, фото CC BY 2.0), у репозиторій і застосунок вони
не потрапляють. Навчання — тільки `pos` / `neg`; `val_*`, `test_*` і мініатюри довідника — лише перевірка.

  python3 scripts/mushroom_gate/train.py --model <тека з файлами релізу ai-model> --work <тека> [--catalog <тека webp>]

Потрібні numpy, onnxruntime, opencv-python-headless, pillow. Вектори зберігаються у --work і вдруге не рахуються.
Після заміни моделі в релізі — запустити знову: ваги підходять лише до своєї моделі.
"""
import argparse
import base64
import hashlib
import json
import urllib.request
from multiprocessing import Pool
from pathlib import Path

import cv2
import numpy as np
import onnxruntime as ort
from PIL import Image, ImageOps

HERE = Path(__file__).resolve().parent
OUT = HERE.parents[1] / "flutter_client/assets/ai/mushroom_gate.json"
BUCKET = "https://open-images-dataset.s3.amazonaws.com"
L2 = 0.1  # найкращий AUC перехресної перевірки серед 0.003…1
ENCODER = "bioclip2_vision_int8.onnx"
PREPROCESSING = 1  # змінили embed() — збільшити
session = manifest = None


def init(model_dir):
    global session, manifest
    manifest = json.loads((model_dir / "manifest.json").read_text())
    options = ort.SessionOptions()
    options.intra_op_num_threads = 1
    session = ort.InferenceSession(str(model_dir / ENCODER), options, providers=["CPUExecutionProvider"])


def encoder_sha256(model_dir):
    """Відбиток самого файлу; маніфест, що каже інше, — помилка, а не джерело правди."""
    digest = hashlib.sha256()
    with (model_dir / ENCODER).open("rb") as source:
        while block := source.read(1 << 20):
            digest.update(block)
    expected = json.loads((model_dir / "manifest.json").read_text())["files"][ENCODER]["sha256"]
    if digest.hexdigest() != expected:
        raise SystemExit("Файл кодувальника не збігається з manifest.json")
    return expected


def cache_key(model_dir, catalog):
    """Кодувальник + перелік фото + підготовка зображення."""
    m = json.loads((model_dir / "manifest.json").read_text())
    parts = [encoder_sha256(model_dir), PREPROCESSING, [m["image_size"], m["mean"], m["std"]], (HERE / "images.json").read_text()]
    if catalog:
        parts.append([[str(p.relative_to(catalog)), hashlib.sha256(p.read_bytes()).hexdigest()] for p in sorted(catalog.rglob("*.webp"))])
    return hashlib.sha256(json.dumps(parts).encode()).hexdigest()[:16]


def photos_digest(jobs):
    """Вміст фото, з яких рахуватимуться вектори: файл у --work могли замінити під тією самою назвою."""
    digest = hashlib.sha256()
    for group, name, path, _ in jobs:
        digest.update(json.dumps([group, name, hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None]).encode())
    return digest.hexdigest()


def embed(job):
    group, name, path, url = job
    try:
        if not path.exists():
            path.write_bytes(urllib.request.urlopen(url, timeout=30).read())
        size = manifest["image_size"]
        image = np.asarray(ImageOps.exif_transpose(Image.open(path)).convert("RGB"))
        h, w = image.shape[:2]
        scale = size / min(w, h)
        nw, nh = max(size, round(w * scale)), max(size, round(h * scale))
        # Як у застосунку (preprocessImage): бікубічно без згладжування, центральний квадрат.
        image = cv2.resize(image, (nw, nh), interpolation=cv2.INTER_CUBIC)
        x, y = (nw - size) // 2, (nh - size) // 2
        image = (image[y:y + size, x:x + size].astype(np.float32) / 255 - np.float32(manifest["mean"])) / np.float32(manifest["std"])
        return group, name, session.run(None, {"image": image.transpose(2, 0, 1)[None]})[0][0]
    except Exception as error:  # фото прибрали з набору або файл пошкоджено
        print("пропущено", name, error)
        return group, name, None


def cached(cache, jobs):
    """Чи збережені вектори — саме цих фото."""
    if not cache.exists():
        return False
    data = np.load(cache)
    return "photos" in data and str(data["photos"]) == photos_digest(jobs)


def fit(x, y, l2=L2):
    """Логістична регресія з однаковою вагою класів (метод Ньютона у просторі SVD)."""
    mean = x.mean(0)
    u, s, v = np.linalg.svd(x - mean, full_matrices=False)
    z = np.c_[u * s, np.ones(len(x))]
    reg = np.eye(z.shape[1]) * l2
    reg[-1, -1] = 1e-6
    weight = np.where(y == 1, 0.5 / y.mean(), 0.5 / (1 - y.mean()))
    w = np.zeros(z.shape[1])
    for _ in range(50):
        p = 1 / (1 + np.exp(-z @ w))
        step = np.linalg.solve((z * (weight * p * (1 - p))[:, None]).T @ z + reg, z.T @ (weight * (p - y)) + reg @ w)
        w -= step
        if abs(step).max() < 1e-7:
            break
    weights = v.T @ w[:-1]
    return weights, w[-1] - mean @ weights


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", type=Path, required=True)
    parser.add_argument("--work", type=Path, required=True)
    parser.add_argument("--catalog", type=Path)
    args = parser.parse_args()
    args.work.mkdir(parents=True, exist_ok=True)
    # Вектори придатні лише для того самого кодувальника, фото й підготовки: інша модель під тією ж назвою файлу
    # отримає власний файл векторів, а не старі.
    cache = args.work / f"embeddings-{cache_key(args.model, args.catalog)}.npz"

    jobs = []
    for group, ids in json.loads((HERE / "images.json").read_text()).items():
        split = {"val": "validation", "test": "test"}.get(group.split("_")[0], "train")
        jobs += [(group, i, args.work / f"{i}.jpg", f"{BUCKET}/{split}/{i}.jpg") for i in ids]
    if args.catalog:
        jobs += [("catalog", p.stem, p, "") for p in sorted(args.catalog.rglob("*.webp"))]

    if not cached(cache, jobs):
        with Pool(initializer=init, initargs=(args.model,)) as pool:
            rows = [r for r in pool.imap_unordered(embed, jobs, chunksize=4) if r[2] is not None]
        rows.sort(key=lambda r: (r[0], r[1]))
        np.savez(cache, photos=photos_digest(jobs), group=[r[0] for r in rows], name=[r[1] for r in rows], vector=np.array([r[2] for r in rows], np.float32))

    data = np.load(cache)
    group, x = data["group"], data["vector"].astype(np.float64)
    x /= np.linalg.norm(x, axis=1, keepdims=True)
    train = np.isin(group, ["pos", "neg"])
    tx, ty = x[train], (group[train] == "pos").astype(float)

    # Межі — з перехресної перевірки на навчальних фото, без контрольних.
    fold, cv = np.random.default_rng(0).integers(0, 5, len(ty)), np.zeros(len(ty))
    for k in range(5):
        w, b = fit(tx[fold != k], ty[fold != k])
        cv[fold == k] = tx[fold == k] @ w + b
    # 5%: серед навчальних «грибів» стільки помилок розмітки (піца, графіті, садові статуї) — переглянуто очима;
    # усі справжні гриби з лісу вище цієї межі.
    not_below = float(np.quantile(cv[ty == 1], 0.05))
    sure_from = float(max(np.quantile(cv[ty == 0], 0.98), not_below + 0.5))
    w, b = fit(tx, ty)

    print(f"навчання: {int(ty.sum())} з грибами, {int((1 - ty).sum())} без; AUC {(cv[ty == 1][:, None] > cv[ty == 0]).mean():.4f}")
    print(f"межі: не гриб < {not_below:.3f}, гриб ≥ {sure_from:.3f}")
    print("| Фото | Кількість | «не гриб» | «не впевнений» | «гриб» |\n|---|---|---|---|---|")
    for g in sorted(set(group.tolist()) - {"pos", "neg"}):
        s = x[group == g] @ w + b
        print(f"| {g} | {len(s)} | {(s < not_below).sum()} | {((s >= not_below) & (s < sure_from)).sum()} | {(s >= sure_from).sum()} |")

    OUT.write_text(json.dumps({
        "model": "BioCLIP 2",
        "encoder_sha256": encoder_sha256(args.model),
        "bias": round(float(b), 6), "not_below": round(not_below, 4), "sure_from": round(sure_from, 4),
        "weights_f32": base64.b64encode(w.astype("<f4").tobytes()).decode(),
    }, indent=1) + "\n")


if __name__ == "__main__":
    main()
