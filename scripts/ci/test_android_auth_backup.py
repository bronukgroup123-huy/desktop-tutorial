"""Check default Flutter auth preferences are excluded from Android backups."""

from pathlib import Path
import unittest
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[2]
ANDROID_MAIN = ROOT / "flutter_client/android/app/src/main"
ANDROID_NS = "{http://schemas.android.com/apk/res/android}"
AUTH_FILES = {"FlutterSharedPreferences.xml", "FlutterSharedPreferences.xml.bak"}


class AndroidAuthBackupTest(unittest.TestCase):
    def policy(self, attribute, root_tag):
        manifest = ET.parse(ANDROID_MAIN / "AndroidManifest.xml").getroot()
        application = manifest.find("application")
        self.assertIsNotNone(application)
        reference = application.get(ANDROID_NS + attribute, "")
        self.assertRegex(reference, r"^@xml/[a-z0-9_]+$")
        xml_file = ANDROID_MAIN / "res/xml" / (reference.removeprefix("@xml/") + ".xml")
        policy = ET.parse(xml_file).getroot()
        self.assertEqual(policy.tag, root_tag)
        return policy

    def assert_auth_excluded(self, rules):
        # Require file-level exclusions without suppressing unrelated backups.
        excluded = {
            node.get("path")
            for node in rules.findall("exclude")
            if node.get("domain") == "sharedpref"
        }
        self.assertTrue(AUTH_FILES <= excluded)
        self.assertNotIn(".", excluded)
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
