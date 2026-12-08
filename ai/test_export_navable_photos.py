"""Run: python -m unittest ai/test_export_navable_photos.py"""
import io
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from export_navable_photos import choose, image_hash, is_repeat, strip_metadata  # noqa: E402


def row(**kw):
    base = {"source": "report", "id": "1", "url": "https://x/1.jpg", "status": "Verified",
            "user_id": "u1", "label": "ramp", "confidence": 0.5}
    base.update(kw)
    return base


class ChooseTest(unittest.TestCase):
    def test_keeps_reviewed_photos_in_their_feature_folder(self):
        chosen = choose([row()])
        self.assertEqual([r["folder"] for r in chosen], ["ramp"])
        self.assertTrue(chosen[0]["reviewed"])

    def test_skips_rejected_and_pending_by_default(self):
        rows = [row(id="a", url="https://x/a", status="Rejected"),
                row(id="b", url="https://x/b", status="Pending"),
                row(id="c", url="https://x/c", source="guide", status="Pending")]
        self.assertEqual(choose(rows), [])

    def test_pending_only_when_asked(self):
        chosen = choose([row(status="Pending")], include_pending=True)
        self.assertEqual(len(chosen), 1)
        self.assertFalse(chosen[0]["reviewed"])

    def test_approved_guides_use_their_feature(self):
        chosen = choose([row(source="guide", status="Approved", label="elevator")])
        self.assertEqual(chosen[0]["folder"], "elevator")

    def test_place_photos_from_admins_are_unlabelled(self):
        chosen = choose([row(status=None, label=None)])
        self.assertEqual((chosen[0]["source"], chosen[0]["folder"]), ("place", "unlabelled"))
        self.assertTrue(chosen[0]["reviewed"])

    def test_most_trusted_labels_come_first(self):
        rows = [row(id="pending", url="https://x/p", status="Pending"),
                row(id="report", url="https://x/r"),
                row(id="guide", url="https://x/g", source="guide", status="Approved")]
        self.assertEqual([r["id"] for r in choose(rows, include_pending=True)],
                         ["guide", "report", "pending"])

    def test_skips_people_who_opted_out(self):
        self.assertEqual(choose([row(user_id="u9")], excluded_users=["u9"]), [])

    def test_unknown_labels_go_to_unlabelled(self):
        chosen = choose([row(label=None), row(id="2", url="https://x/2", label="parking")])
        self.assertEqual([r["folder"] for r in chosen], ["unlabelled", "unlabelled"])

    def test_skips_missing_and_duplicate_photos(self):
        rows = [row(url=""), row(url="http://insecure"), row(id="a"), row(id="b")]
        self.assertEqual([r["id"] for r in choose(rows)], ["a"])


class StripMetadataTest(unittest.TestCase):
    def test_removes_gps_and_other_exif(self):
        from PIL import Image
        image = Image.new("RGB", (8, 8), "red")
        exif = Image.Exif()
        exif[0x8825] = {2: (10.0, 17.0, 0.0)}  # GPS info
        exif[0x010F] = "PhoneMaker"
        data = io.BytesIO()
        image.save(data, "JPEG", exif=exif)
        self.assertTrue(Image.open(io.BytesIO(data.getvalue())).getexif())
        cleaned = Image.open(io.BytesIO(strip_metadata(data.getvalue())))
        self.assertEqual(dict(cleaned.getexif()), {})
        self.assertEqual(cleaned.size, (8, 8))


class RepeatTest(unittest.TestCase):
    @staticmethod
    def jpeg(image, quality=90):
        data = io.BytesIO()
        image.save(data, "JPEG", quality=quality)
        return data.getvalue()

    def test_a_resaved_copy_is_a_repeat_and_a_different_photo_is_not(self):
        from PIL import Image, ImageDraw
        a = Image.new("RGB", (64, 64), "white")
        ImageDraw.Draw(a).rectangle((0, 0, 31, 63), fill="black")
        b = Image.new("RGB", (64, 64), "white")
        ImageDraw.Draw(b).rectangle((0, 0, 63, 31), fill="black")
        seen = [image_hash(self.jpeg(a))]
        self.assertTrue(is_repeat(image_hash(self.jpeg(a.resize((48, 48)), 60)), seen))
        self.assertFalse(is_repeat(image_hash(self.jpeg(b)), seen))


if __name__ == "__main__":
    unittest.main()
