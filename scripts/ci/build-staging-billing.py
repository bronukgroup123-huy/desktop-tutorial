#!/usr/bin/env python3
"""Owner-run only: a billing-capable Android build against isolated staging.

Never deploys, publishes, creates a product, or purchases. No service/API secrets.
"""
import argparse
import base64
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import urlsplit

REF = re.compile(r"[a-z0-9]{20}")
FIELDS = {
    "SUPABASE_URL", "SUPABASE_PUBLISHABLE_KEY", "REVENUECAT_ANDROID_PUBLIC_SDK_KEY",
    "PRO_TERMS_URL", "PRO_PRIVACY_URL", "MUSHROOM_RADAR_STORE_BUILD",
    "MUSHROOM_RADAR_STAGING_BILLING_BUILD", "STAGING_SUPABASE_PROJECT_REF",
}
PACKAGE = "ua.mushroomradar.app"

def require(condition, message):
    if not condition:
        raise ValueError(message)

def validate(config, production_ref, firebase, staging_firebase, production_firebase):
    require(isinstance(config, dict) and set(config) == FIELDS, "Use exactly the staging public config fields")
    require(all(isinstance(v, str) for v in config.values()), "All dart defines must be strings")
    ref = config["STAGING_SUPABASE_PROJECT_REF"]
    require(REF.fullmatch(ref) and REF.fullmatch(production_ref) and ref != production_ref,
            "Distinct staging and production Supabase project refs required")
    require(config["SUPABASE_URL"] == f"https://{ref}.supabase.co", "Staging URL must match staging project")
    require(config["MUSHROOM_RADAR_STORE_BUILD"] == "false" and
            config["MUSHROOM_RADAR_STAGING_BILLING_BUILD"] == "true", "Staging-only build flags required")
    key = config["SUPABASE_PUBLISHABLE_KEY"]
    if not re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]+", key):
        try:
            token = key.split(".")
            require(len(token) == 3, "Not a public key")
            payload = json.loads(base64.urlsafe_b64decode(token[1] + "=" * (-len(token[1]) % 4)))
            require(payload.get("role") == "anon" and payload.get("ref") == ref, "Only staging anon key is allowed")
        except (ValueError, TypeError, KeyError, AttributeError) as exc:
            raise ValueError("Only staging publishable/anon key is permitted") from None
    require(re.fullmatch(r"goog_[A-Za-z0-9]+", config["REVENUECAT_ANDROID_PUBLIC_SDK_KEY"]),
            "Google Play public SDK key required, never secret or Test Store key")
    for field in ("PRO_TERMS_URL", "PRO_PRIVACY_URL"):
        url = urlsplit(config[field])
        require(url.scheme == "https" and url.hostname and not url.username and not url.password
                and not re.search(r"\s", config[field]), "Legal HTTPS URLs required")
    require(staging_firebase and production_firebase and staging_firebase != production_firebase, "Distinct Firebase projects required")
    require(firebase.get("project_info", {}).get("project_id") == staging_firebase,
            "Firebase configuration must match separately selected staging project")
    require(any(c.get("client_info", {}).get("android_client_info", {}).get("package_name") == PACKAGE
                for c in firebase.get("client", [])), "Firebase must contain Android application package")

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--config", required=True, type=Path, help="external JSON of public staging dart defines")
    p.add_argument("--production-ref", required=True, help="public production project ref for inequality check")
    p.add_argument("--staging-firebase", required=True, help="separate staging Firebase project ID")
    p.add_argument("--production-firebase", required=True, help="public production Firebase ID for inequality check")
    p.add_argument("--aab", action="store_true", help="owner-only signed closed-track candidate; never publishes")
    p.add_argument("--build-number", type=int, required=True)
    args = p.parse_args()
    root = Path(__file__).resolve().parents[2] / "flutter_client"
    path = args.config.resolve()
    try:
        cfg = json.loads(path.read_text())
        firebase = json.loads((root / "android/app/google-services.json").read_text())
        validate(cfg, args.production_ref, firebase, args.staging_firebase, args.production_firebase)
        require(args.build_number > 0, "Positive build number required")
    except (OSError, ValueError, TypeError, AttributeError):
        # Never include file contents, keys or arbitrary parser text in output.
        p.exit(2, "Invalid or missing isolated staging configuration; check docs/PRO_SETUP.md.\n")
    env = dict(os.environ, ORG_GRADLE_PROJECT_requireReleaseSigning="true" if args.aab else "false")
    subprocess.run(["flutter", "pub", "get"], cwd=root, env=env, check=True)
    subprocess.run(["flutter", "build", "appbundle" if args.aab else "apk", "--release", "--no-pub",
                    f"--dart-define-from-file={path}", f"--build-number={args.build_number}"],
                   cwd=root, env=env, check=True)
    artifact = root / ("build/app/outputs/bundle/release/app-release.aab" if args.aab
                       else "build/app/outputs/flutter-apk/app-release.apk")
    subprocess.run([sys.executable, str(root.parent / "scripts/ci/check-billing-bundle.py"),
                    *([] if args.aab else ["--staging-apk"]), str(artifact)], check=True)
    print("Staging candidate built locally. Do not distribute to production.")

if __name__ == "__main__":
    main()
