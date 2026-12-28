#!/usr/bin/env python3
"""Reject server-only RevenueCat key material or a non-Play billing bundle."""
import re
import sys
import zipfile

test_apk = "--test-apk" in sys.argv[1:]
path = sys.argv[-1]
with zipfile.ZipFile(path) as z:
    files = z.namelist()
    if not test_apk:
        # AAB stores the merged manifest as protobuf with UTF-8 string values.
        manifest = z.read("base/manifest/AndroidManifest.xml")
        if b"com.android.vending.BILLING" not in manifest:
            raise SystemExit("Google Play billing permission missing")
        marker = b"com.google.android.play.billingclient.version"
        at = manifest.find(marker)
        if at < 0:
            raise SystemExit("Google Play Billing version metadata missing")
        # Store releases from Aug 2026 need Billing v8 or later (Google's deprecation FAQ).
        version = re.search(rb"(?<![0-9])([0-9]+)\.[0-9]+\.[0-9]+(?![0-9])", manifest[at:at+256])
        if version is None or int(version.group(1)) < 8:
            raise SystemExit("Google Play Billing version is unsupported or not verified")
    # Scan application binary/assets, never print matches. Server keys are never
    # passed as build env; this is an additional safeguard against accidental embedding.
    for name in files:
        if name.endswith((".so", ".dex", ".json", ".xml", ".env")):
            blob = z.read(name)
            if re.search(rb"(?<![A-Za-z0-9_])(?:sk_[A-Za-z0-9]{20,}|test_[A-Za-z0-9]{24,})", blob):
                raise SystemExit("Unexpected secret/test key-shaped material in Android artifact")
            if test_apk and re.search(rb"(?<![A-Za-z0-9_])goog_[A-Za-z0-9]{20,}", blob):
                raise SystemExit("Unexpected configured store SDK key in test APK")
print("Play billing manifest and key-material checks passed")
