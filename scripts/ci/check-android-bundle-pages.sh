#!/usr/bin/env bash
# Test the AAB layout and an APK generated from it using the public test key,
# never the production signing key. No upload, deployment or store credentials.
set -euo pipefail
bundle=${1:?path to AAB}
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
python3 "$root/scripts/ci/check-android-native-pages.py" --bundle "$bundle"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
jar="$tmp/bundletool.jar"
curl -fLsS --retry 3 --max-time 180 \
  https://github.com/google/bundletool/releases/download/1.18.3/bundletool-all-1.18.3.jar -o "$jar"
echo "a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29  $jar" | sha256sum -c -
java -jar "$jar" dump config --bundle="$bundle" > "$tmp/config.txt"
grep -q 'PAGE_ALIGNMENT_16K' "$tmp/config.txt" || { echo 'Expected PAGE_ALIGNMENT_16K'; exit 1; }
java -jar "$jar" build-apks --bundle="$bundle" --output="$tmp/generated.apks" --mode=universal \
  --ks="$root/flutter_client/android/app/test-signing.jks" \
  --ks-pass=pass:mushroom-radar-test --ks-key-alias=mushroom-radar-test --key-pass=pass:mushroom-radar-test
unzip -p "$tmp/generated.apks" universal.apk > "$tmp/universal.apk"
python3 "$root/scripts/ci/check-android-native-pages.py" "$tmp/universal.apk"
zipalign="$(find "${ANDROID_HOME:?ANDROID_HOME required}/build-tools" -type f -name zipalign | sort -V | tail -n 1)"
test -x "$zipalign"
"$zipalign" -c -P 16 -v 4 "$tmp/universal.apk"
