"""Compare the same downloaded, verified model on two CPU runtime versions.

Run capture twice using isolated Python environments with numpy, Pillow and
onnxruntime 1.15.1 / 1.23.2. This is host parity, not Android acceptance.
"""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np


def capture(model, photos, output):
    import onnxruntime as ort
    from PIL import Image, ImageOps

    ort.disable_telemetry_events()
    manifest = json.loads((model / "manifest.json").read_text(encoding="utf-8"))
    for name, info in manifest["files"].items():
        p = model / name
        assert p.stat().st_size == info["size"], name
        with p.open("rb") as f:
            assert hashlib.file_digest(f, "sha256").hexdigest() == info["sha256"], name
    n = manifest["image_size"]
    mean = np.asarray(manifest["mean"], dtype=np.float32)
    std = np.asarray(manifest["std"], dtype=np.float32)
    inputs = {}
    for p in sorted(photos.glob("*.webp")):
        image = ImageOps.fit(ImageOps.exif_transpose(Image.open(p)).convert("RGB"),
                             (n, n), Image.Resampling.BICUBIC)
        inputs[p.stem] = ((np.asarray(image, dtype=np.float32) / 255 - mean) / std).transpose(2, 0, 1)[None]
    assert inputs, "supply a fixed image sample"
    inputs["zero"] = np.zeros((1, 3, n, n), dtype=np.float32)
    inputs["noise"] = np.random.default_rng(19).normal(size=(1, 3, n, n)).astype(np.float32)
    inputs["white"] = np.ones((1, 3, n, n), dtype=np.float32)
    opts = ort.SessionOptions()
    opts.intra_op_num_threads = 2
    opts.inter_op_num_threads = 1
    session = ort.InferenceSession(str(model / "bioclip2_vision_int8.onnx"), opts,
                                   providers=["CPUExecutionProvider"])
    vectors = {}
    for key, tensor in inputs.items():
        value = session.run(None, {"image": tensor})[0][0]
        assert value.shape == (manifest["dim"],) and np.all(np.isfinite(value)), key
        vectors[key] = value
    np.savez(output, **vectors)
    print(f"Runtime {ort.__version__}: {len(vectors)} finite vectors")


def compare(old, new):
    with np.load(old, allow_pickle=False) as a, np.load(new, allow_pickle=False) as b:
        assert a.files == b.files and a.files
        for key in a.files:
            np.testing.assert_allclose(a[key], b[key], rtol=0, atol=1e-6, err_msg=key)
            print(f"PASS {key}: max absolute delta {np.max(np.abs(a[key] - b[key])):.9g}")
        print(f"Host parity: {len(a.files)}/{len(a.files)}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="mode", required=True)
    c = sub.add_parser("capture")
    for k in ("model", "photos", "output"):
        c.add_argument(k, type=Path)
    c = sub.add_parser("compare")
    c.add_argument("old", type=Path)
    c.add_argument("new", type=Path)
    args = parser.parse_args()
    if args.mode == "capture":
        capture(args.model, args.photos, args.output)
    else:
        compare(args.old, args.new)
