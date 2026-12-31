"""Check Flutter auth preferences and private app files are excluded from Android backups."""

from pathlib import Path
import re
import unittest
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[2]
ANDROID_MAIN = ROOT / "flutter_client/android/app/src/main"
ANDROID_NS = "{http://schemas.android.com/apk/res/android}"
AUTH_STORAGE = ROOT / "flutter_client/lib/core/android_auth_storage.dart"


class AndroidAuthBackupTest(unittest.TestCase):
    def policy(self, attribute, root_tag):
        manifest = ET.parse(ANDROID_MAIN / "AndroidManifest.xml").getroot()  # nosemgrep: use-defused-xml-parse
        application = manifest.find("application")
        self.assertIsNotNone(application)
        reference = application.get(ANDROID_NS + attribute, "")
        self.assertRegex(reference, r"^@xml/[a-z0-9_]+$")
        xml_file = ANDROID_MAIN / "res/xml" / (reference.removeprefix("@xml/") + ".xml")
        policy = ET.parse(xml_file).getroot()  # nosemgrep: use-defused-xml-parse
        self.assertEqual(policy.tag, root_tag)
        return policy

    def assert_auth_excluded(self, rules):
        # Require file-level exclusions for shared preferences.
        excluded = {
            node.get("path")
            for node in rules.findall("exclude")
            if node.get("domain") == "sharedpref"
        }
        # Match the namespace configured by the app, not a second copy of it.
        namespace = re.search(r"storageNamespace:\s*'([a-z0-9_]+)'", AUTH_STORAGE.read_text())
        self.assertIsNotNone(namespace)
        name = namespace.group(1)
        auth_files = {
            pref + suffix
            for pref in (
                "FlutterSharedPreferences",
                name,
                f"FlutterSecureKeyStorage:{name}",
                f"FlutterSecureStorageConfiguration:{name}",
            )
            for suffix in (".xml", ".xml.bak")
        }
        self.assertEqual(auth_files - excluded, set())
        self.assertNotIn(".", excluded)
        # Tracks, the rescue card, recognition history: app files never leave the phone.
        self.assertIn(("file", "."), {(n.get("domain"), n.get("path")) for n in rules.findall("exclude")})
        self.assertIn("HomeWidgetPreferences.xml", excluded)
        self.assertIn("HomeWidgetPreferences.xml.bak", excluded)
        self.assertIn("com_revenuecat_purchases_preferences.xml", excluded)
        self.assertIn("com_revenuecat_purchases_preferences.xml.bak", excluded)
        self.assertFalse(rules.findall("include"))

    def test_legacy_android_backup(self):
        self.assert_auth_excluded(self.policy("fullBackupContent", "full-backup-content"))

    def test_android_12_plus_cloud_and_device_transfer(self):
        rules = self.policy("dataExtractionRules", "data-extraction-rules")
        for mode in ("cloud-backup", "device-transfer"):
            with self.subTest(mode=mode):
                groups = rules.findall(mode)
                self.assertEqual(len(groups), 1)
                self.assert_auth_excluded(groups[0])


if __name__ == "__main__":
    unittest.main()
