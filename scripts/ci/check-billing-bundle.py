#!/usr/bin/env python3
"""Reject server-only RevenueCat key material or a non-Play billing bundle."""
import base64
import json
import re
import sys
import zipfile


def privileged_jwt(token):
    """A legacy Supabase key is public only with the anon role."""
    try:
        body = token.split(b".")[1]
        claims = json.loads(base64.urlsafe_b64decode(body + b"=" * (-len(body) % 4)))
    except (ValueError, IndexError):
        return False
    return isinstance(claims, dict) and claims.get("role") not in (None, "anon")


test_apk = "--test-apk" in sys.argv[1:]
staging_apk = "--staging-apk" in sys.argv[1:]
if test_apk and staging_apk:
    raise SystemExit("Conflicting Android artifact modes")
path = sys.argv[-1]
with zipfile.ZipFile(path) as z:
    files = z.namelist()
    if not test_apk and not staging_apk:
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
            for candidate in re.finditer(rb"(?<![A-Za-z0-9_])(?:sk_[A-Za-z0-9]{20,}|test_[A-Za-z0-9]{24,}|sb_secret_[A-Za-z0-9_-]{20,})", blob):
                # Flutter 3.47.9's signed-distribution engine has an embedded
                # SkSL compute-shader builtin, not a RevenueCat credential.
                # Allow exactly that identifier in its shader declaration,
                # only in libflutter.so. Never exempt the library or prefix.
                declaration = b"layout(builtin=29)in uint "
                if (
                    name.rsplit("/", 1)[-1] == "libflutter.so"
                    and candidate.group() == b"sk_LocalInvocationIndex"
                    and blob[max(0, candidate.start() - len(declaration)):candidate.start()] == declaration
                    and blob[candidate.end():candidate.end() + 1] == b";"
                ):
                    continue
                # Public CI diagnostics identify the member, never key values.
                raise SystemExit(f"Unexpected secret/test key-shaped material in Android artifact member {name}")
            for candidate in re.finditer(rb"eyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}", blob):
                if privileged_jwt(candidate.group()):
                    raise SystemExit(f"Unexpected privileged token in Android artifact member {name}")
            if test_apk and re.search(rb"(?<![A-Za-z0-9_])goog_[A-Za-z0-9]{20,}", blob):
                raise SystemExit("Unexpected configured store SDK key in test APK")
print("Play billing manifest and key-material checks passed")
