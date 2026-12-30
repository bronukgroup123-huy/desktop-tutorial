import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location("staging_build", Path(__file__).with_name("build-staging-billing.py"))
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)

class StagingBuildTest(unittest.TestCase):
    def setUp(self):
        self.ref = "abcdefghijklmnopqrst"
        self.prod = "zyxwvutsrqponmlkjihg"
        self.config = {
            "SUPABASE_URL": f"https://{self.ref}.supabase.co",
            "SUPABASE_PUBLISHABLE_KEY": "sb_publishable_fixture",
            "REVENUECAT_ANDROID_PUBLIC_SDK_KEY": "goog_fixture",
            "PRO_TERMS_URL": "https://example.test/terms",
            "PRO_PRIVACY_URL": "https://example.test/privacy",
            "MUSHROOM_RADAR_STORE_BUILD": "false",
            "MUSHROOM_RADAR_STAGING_BILLING_BUILD": "true",
            "STAGING_SUPABASE_PROJECT_REF": self.ref,
        }
        self.firebase = {"project_info":{"project_id":"stage-fixture"},
                         "client":[{"client_info":{"android_client_info":{"package_name":build.PACKAGE}}}]}
    def check(self, config=None, prod=None, firebase=None):
        build.validate(config or self.config, prod or self.prod, firebase or self.firebase, "stage-fixture", "production-fixture")
    def test_valid(self): self.check()
    def test_project_collision(self):
        with self.assertRaises(ValueError): self.check(prod=self.ref)
    def test_invalid_config(self):
        for field, val in [("SUPABASE_URL", "https://other.supabase.co"),
                           ("SUPABASE_PUBLISHABLE_KEY", "sb_secret_fixture"),
                           ("REVENUECAT_ANDROID_PUBLIC_SDK_KEY", "test_fixture"),
                           ("MUSHROOM_RADAR_STORE_BUILD", "true"),
                           ("MUSHROOM_RADAR_STAGING_BILLING_BUILD", "false"),
                           ("PRO_TERMS_URL", "http://example.test")]:
            with self.subTest(field=field), self.assertRaises(ValueError):
                self.check(config={**self.config, field:val})
    def test_extra_secret_rejected(self):
        with self.assertRaises(ValueError): self.check(config={**self.config, "SERVER_SECRET":"fixture"})
    def test_firebase_collision(self):
        with self.assertRaises(ValueError):
            build.validate(self.config,self.prod,self.firebase,"stage-fixture","stage-fixture")
    def test_wrong_firebase(self):
        with self.assertRaises(ValueError): self.check(firebase={"project_info":{"project_id":"other"}})
if __name__ == "__main__": unittest.main()
