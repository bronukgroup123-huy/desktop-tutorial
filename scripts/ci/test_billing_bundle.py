"""Regression fixtures; never inspect actual production credentials."""
import base64
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import zipfile
from test_staging_billing_build import StagingBuildTest

SCRIPT = Path(__file__).with_name("check-billing-bundle.py")


class BillingBundleTests(unittest.TestCase):
    def run_fixture(self, manifest, payload, test_apk=False, member="base/lib/libapp.so", staging_apk=False):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.zip"
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("base/manifest/AndroidManifest.xml", manifest)
                archive.writestr(member, payload)
            return subprocess.run(
                [sys.executable, str(SCRIPT), *(["--test-apk"] if test_apk else ["--staging-apk"] if staging_apk else []), str(path)],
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

    def test_staging_apk_has_no_server_keys(self):
        self.assertEqual(self.run_fixture(b"", b"goog_" + b"x" * 32, staging_apk=True), 0)
        self.assertNotEqual(self.run_fixture(b"", b"sk_" + b"x" * 32, staging_apk=True), 0)
        self.assertNotEqual(self.run_fixture(b"", b"sb_secret_" + b"x" * 32, staging_apk=True), 0)

    def test_legacy_jwt_is_allowed_only_for_the_public_role(self):
        part = lambda value: base64.urlsafe_b64encode(json.dumps(value).encode()).rstrip(b"=")
        jwt = lambda claims: b"." .join([part({"alg": "HS256", "typ": "JWT"}), part(claims), b"fixture-signature"])
        self.assertEqual(self.run_fixture(b"", b"x " + jwt({"role": "anon", "ref": "fixture"}), True), 0)
        self.assertEqual(self.run_fixture(b"", b"x " + jwt({"sub": "fixture-only"}), True), 0)
        for role in ("service_role", "supabase_admin"):
            for mode in ({"test_apk": True}, {"staging_apk": True}):
                self.assertNotEqual(self.run_fixture(b"", b"x " + jwt({"role": role, "ref": "fixture"}), **mode), 0)

    def test_only_verified_flutter_shader_declaration_is_allowed(self):
        shader = b"layout(builtin=29)in uint sk_LocalInvocationIndex;"
        engine = "lib/arm64-v8a/libflutter.so"
        self.assertEqual(self.run_fixture(b"", shader, True, engine), 0)
        self.assertNotEqual(self.run_fixture(b"", shader, True), 0)
        self.assertNotEqual(self.run_fixture(b"", b"sk_LocalInvocationIndex", True, engine), 0)
        self.assertNotEqual(self.run_fixture(b"", shader + b" sk_" + b"x" * 32, True, engine), 0)


if __name__ == "__main__":
    unittest.main()
