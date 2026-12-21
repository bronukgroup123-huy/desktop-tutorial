"""Тести мініатюр мінікарток: гриб по центру й цілий (build_app_catalog.thumb_crop).

    python3 -m unittest discover -s scripts/catalog_sync -p 'test_*.py'
"""

import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import build_app_catalog as B  # noqa: E402


def rel(box, crop):
    """Рамка гриба в частках кадру мініатюри."""
    x0, y0, x1, y1 = crop
    cw, ch = x1 - x0, y1 - y0
    return ((box[0] - x0) / cw, (box[1] - y0) / ch, (box[2] - x0) / cw, (box[3] - y0) / ch)


class ThumbCrop(unittest.TestCase):
    def test_aspect_is_card_shape(self):
        for w, h, box in [(1000, 1333, [0.3, 0.2, 0.7, 0.8]), (1600, 900, [0.1, 0.1, 0.4, 0.9]), (800, 800, None)]:
            x0, y0, x1, y1 = B.thumb_crop(w, h, box)
            self.assertAlmostEqual((x1 - x0) / (y1 - y0), B.THUMB_SIZE[0] / B.THUMB_SIZE[1], places=6)

    def test_mushroom_whole_and_centred(self):
        w, h = 1600, 1200
        box = [0.55, 0.3, 0.75, 0.7]  # гриб праворуч від центру
        crop = B.thumb_crop(w, h, box)
        r = rel([box[0] * w, box[1] * h, box[2] * w, box[3] * h], crop)
        sx0, sy0, sx1, sy1 = B.THUMB_SAFE
        self.assertGreaterEqual(r[0], sx0 - 1e-6)
        self.assertLessEqual(r[2], sx1 + 1e-6)
        self.assertGreaterEqual(r[1], sy0 - 1e-6)
        self.assertLessEqual(r[3], sy1 + 1e-6)
        self.assertAlmostEqual((r[0] + r[2]) / 2, (sx0 + sx1) / 2, places=3)
        # кадр у межах фото — без доповнених країв
        self.assertGreaterEqual(crop[0], 0)
        self.assertLessEqual(crop[2], w)

    def test_tall_mushroom_is_not_cut(self):
        # високий гриб на вертикальному фото — кадр ширший за фото (краї доповнюються), але гриб цілий
        w, h = 900, 1600
        box = [0.3, 0.02, 0.7, 0.98]
        crop = B.thumb_crop(w, h, box)
        r = rel([box[0] * w, box[1] * h, box[2] * w, box[3] * h], crop)
        self.assertGreaterEqual(min(r[0], r[1]), 0)
        self.assertLessEqual(max(r[2], r[3]), 1)
        self.assertGreater(crop[2] - crop[0], w)

    def test_small_mushroom_not_blown_up(self):
        w, h = 1200, 1200
        x0, y0, x1, y1 = B.thumb_crop(w, h, [0.48, 0.48, 0.52, 0.52])
        self.assertGreaterEqual(y1 - y0, B.THUMB_MIN_ZOOM * min(h, w * B.THUMB_SIZE[1] / B.THUMB_SIZE[0]) - 1e-6)

    def test_every_card_photo_has_a_box(self):
        src = B.CATALOG_JS.read_text(encoding="utf-8")
        catalog = json.loads(src[src.index("{"): src.rindex("}") + 1])
        boxes = json.loads(B.THUMB_BOXES.read_text(encoding="utf-8"))
        for s in catalog["species"]:
            if not s.get("photos"):
                continue
            box = boxes.get(s["photos"][0])
            self.assertIsNotNone(box, s["id"])
            self.assertTrue(0 <= box[0] < box[2] <= 1 and 0 <= box[1] < box[3] <= 1, (s["id"], box))

    def test_thumb_names(self):
        self.assertEqual(B.photo_name("boletus_edulis", 0, thumb=True), "boletus_edulis-0-c.webp")
        self.assertEqual(B.bundle_name("boletus_edulis-0-c.webp"), "thumbs-c.tar")
        self.assertEqual(B.bundle_name("boletus_edulis-2.webp"), "boletus_edulis.tar")


if __name__ == "__main__":
    unittest.main()
