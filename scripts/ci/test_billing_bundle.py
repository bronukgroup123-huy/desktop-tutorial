"""Regression fixtures; never inspect actual production credentials."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import zipfile

SCRIPT = Path(__file__).with_name("check-billing-bundle.py")


class BillingBundleTests(unittest.TestCase):
    def run_fixture(self, manifest, payload, test_apk=False):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.zip"
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("base/manifest/AndroidManifest.xml", manifest)
                archive.writestr("base/lib/libapp.so", payload)
            return subprocess.run(
                [sys.executable, str(SCRIPT), *(["--test-apk"] if test_apk else []), str(path)],
                capture_output=True, check=False,
            ).returncode

    def test_store_billing_version_is_required(self):
        prop = b"com.android.vending.BILLING com.google.android.play.billingclient.version "
        self.assertEqual(self.run_fixture(prop + b"9.1.0", b"public-only"), 0)
        self.assertNotEqual(self.run_fixture(prop + b"7.0.0", b"public-only"), 0)
        self.assertNotEqual(self.run_fixture(b"", b"public-only"), 0)

    def test_secret_shape_or_configured_test_apk_is_denied(self):
        self.assertNotEqual(self.run_fixture(b"", b"sk_" + b"x" * 32, True), 0)
        self.assertNotEqual(self.run_fixture(b"", b"test_" + b"x" * 32, True), 0)
        self.assertNotEqual(self.run_fixture(b"", b"goog_" + b"x" * 32, True), 0)
        self.assertEqual(self.run_fixture(b"", b"unconfigured", True), 0)


if __name__ == "__main__":
    unittest.main()
