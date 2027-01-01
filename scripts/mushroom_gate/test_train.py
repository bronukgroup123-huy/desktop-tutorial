"""Вектори з попереднього запуску — лише для того самого кодувальника, підготовки й фото. Без моделі й мережі."""
import hashlib
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import types
import unittest

for name in ("cv2", "onnxruntime", "PIL"):  # тут не потрібні, а важать сотні мегабайтів
    sys.modules[name] = types.ModuleType(name)
sys.modules["PIL"].Image = sys.modules["PIL"].ImageOps = None
spec = importlib.util.spec_from_file_location("gate_train", Path(__file__).with_name("train.py"))
train = importlib.util.module_from_spec(spec)
spec.loader.exec_module(train)


class CacheTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.dir = Path(directory.name)

    def key(self, encoder, size=224, claim=None, catalog=None):
        (self.dir / train.ENCODER).write_bytes(encoder)
        (self.dir / "manifest.json").write_text(json.dumps({
            "image_size": size, "mean": [0], "std": [1],
            "files": {train.ENCODER: {"sha256": claim or hashlib.sha256(encoder).hexdigest()}},
        }))
        return train.cache_key(self.dir, catalog)

    def test_encoder_and_preprocessing(self):
        first = self.key(b"one")
        self.assertEqual(first, self.key(b"one"))
        # та сама назва й та сама довжина файлу, інший вміст
        self.assertNotEqual(first, self.key(b"two"))
        self.assertNotEqual(first, self.key(b"one", size=336))
        with self.assertRaises(SystemExit):
            self.key(b"two", claim="0" * 64)

    def test_catalog(self):
        catalog = self.dir / "catalog"
        catalog.mkdir()
        (catalog / "a.webp").write_bytes(b"1")
        first = self.key(b"one", catalog=catalog)
        (catalog / "a.webp").write_bytes(b"2")
        self.assertNotEqual(first, self.key(b"one", catalog=catalog))

    def test_replaced_photo(self):
        photo, cache = self.dir / "a.jpg", self.dir / "v.npz"
        jobs = [("pos", "a", photo, "")]
        self.assertFalse(train.cached(cache, jobs))
        photo.write_bytes(b"1")
        train.np.savez(cache, group=["pos"], photos=train.photos_digest(jobs))
        self.assertTrue(train.cached(cache, jobs))
        photo.write_bytes(b"2")
        self.assertFalse(train.cached(cache, jobs))
        train.np.savez(cache, group=["pos"])  # збережено до появи цієї перевірки
        self.assertFalse(train.cached(cache, jobs))


if __name__ == "__main__":
    unittest.main()
