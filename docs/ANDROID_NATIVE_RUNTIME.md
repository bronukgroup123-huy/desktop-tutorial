# Android native runtime: 16 KiB release gate

## Scope and baseline

- No model, labels, thresholds, payment, data retention, backend, production,
  signing key, or deployment changes. Android only.
- Base #384 `d0c1c9bdd2761ab1d3a9d1a0f270be1d5922aaf8`, actual CI APK
  artifact 18149864097, ZIP SHA-256
  `9b23b01498cdb22634efe4829d04fff91a427438a5ba7bf159aa621b79894b49`.
  APK SHA-256 `d2bcf17f8b10fd3f466c624ea7e31416b977ecb61a647b57b43955f5a8fc4a21`.
- New check is red against the exact old APK: arm64 ONNX all PT_LOAD at
  0x1000; x86_64 ONNX missing. Other 14 ELF64 shared libraries aligned
  and stored APK entry offsets divisible by 16384. Not a Play rejection.
- [Official Android 16 KB requirement](https://developer.android.com/guide/practices/page-sizes#google-play-compatibility-requirement).

## Selected runtime

Keep the existing pinned Dart wrapper 1.4.1 and its C API v14; do not
switch to a third-party Flutter fork. Gradle excludes the legacy Android
jniLibs in that wrapper. It resolves only the versioned Microsoft AAR
`com.microsoft.onnxruntime:onnxruntime-android:1.23.2` from Maven Central
and verifies SHA-256
`82048d1f462218adae4ba76477089ab0ba76093d84f733540066db1a8ba6b827`.
Only `libonnxruntime.so` for the four Android ABIs is extracted; no Java
SDK, manifest, JNI wrapper or telemetry startup provider is installed.
The app rejects an unexpected native version and disables telemetry via
the C API before the model opens. Licenses/third-party notices are packaged.
Both official 64-bit CPU libraries have all LOAD headers 0x4000. OSV Maven
query for 1.23.2 returned no known advisories at the time of this check
(not a guarantee of absence of vulnerabilities).

1.32.0 was also inspected and aligned, but on the identical local model
sample it produced different vectors (minimum cosine ~0.99475, one lower
candidate changed) and slower host inference than the older runtime.
1.23.2 returned bit-identical vectors for all 11 inputs and was comparable
in host elapsed time. Prefer the narrowly validated compatible version
rather than the newest version by number. Recheck later upgrades,
including security advisories, and repeat model and device parity.

## Evidence: host, not phone

Actual published model manifest 2026.12.14.1306; all three files verified
against manifest size and SHA-256, encoder SHA-256
`cfab242243194be31ec65acfa581a3cbf9bade7bf1b94d3f72acecce8f2dfd56`.
Compared Python CPU runtimes 1.15.1 and 1.23.2, same Python 3.11.18,
NumPy 1.26.4, two threads, identical normalized inputs: eight catalog
photos (including poisonous species), zeros, deterministic noise and
ones. 11/11 output vectors exactly equal (max absolute delta 0); on these
inputs ranking and uncertainty gates are therefore unchanged. The
temporary local 1.15.1 Linux wheel required clearing only its executable
GNU_STACK flag to load under this host glibc; no shipped binary was
modified. This is not an independent field accuracy benchmark or a
mobile latency measurement.

Commands: `python scripts/ci/test_android_native_pages.py` (3 tests);
`python scripts/ci/check-android-native-pages.py baseline.apk` (red);
`python scripts/ci/check-onnx-runtime-parity.py capture MODEL PHOTOS
OUT.npz` in each isolated pinned Python environment and
`python scripts/ci/check-onnx-runtime-parity.py compare OLD.npz NEW.npz`.
Signing-policy 17/17, billing fixtures 10/10, permission checker valid
19 workflows. The signed-store workflow stays manual. Model workflow
retains compatibility check for previously installed APKs and adds a
matching Python runtime smoke; no model build/publish is triggered by
these workflow-only changes.

Independent repeat 2026-12-31: AAR SHA-256 and ELF alignment re-checked from Maven Central; 24 catalog photos
(poisonous, lookalikes, top 20) plus three synthetic inputs, 27/27 vectors identical. Test APK grows from 161 to
193 MB, 23 MB of it is x86_64 (emulators), where recognition had no library before.

## CI and device acceptance

- APK workflow scans the actual built test APK: every 64-bit ELF LOAD,
  expected ABI and ONNX version, missing libraries, ZIP storage/alignment.
- Separate read-only PR-only AAB job builds an unconfigured test-signed
  bundle, checks all ELF64s, pinned bundletool config PAGE_ALIGNMENT_16K,
  generates a universal **test** APK, checks its ELF and ZIP alignment with
  the Python checker and the Android SDK zipalign. No AAB upload or store
  keys. Actual release AAB is checked independently after signing material
  is removed; generated verification APK is temporary and test-signed.
- Required isolated arm64 Android device tests: `adb shell getconf PAGE_SIZE`
  reports 4096 and 16384 respectively. Record device/OS, APK SHA, app commit,
  model manifest. No production account or payment. Download the same
  existing verified model, enable airplane mode, run the same safe fixed
  photo set / ambiguous non-mushroom sample (repeat and multi-photo);
  confirm no runtime errors, top-1/top-3 and uncertainty, poisonous warnings,
  offline no network, latency and memory. Test download/reinstall and
  offline map separately. No changes to safety thresholds.
- Real device/Play Console acceptance not observed yet. CI artifacts cannot
  replace that evidence. Do not enable sales or merge/deploy this PR
  automatically.

Since 2026-12-31 the GitHub test APK is ARM only (`phoneAbisOnly`, `--target-platform android-arm,android-arm64`): the
whole file goes to the phone. `check-android-native-pages.py --phones` fails on any x86 library or a missing ARM one. The
store AAB keeps every ABI (Gradle refuses the flag there) and the pull-request bundle job still checks x86_64.
The test APK therefore no longer starts on x86_64 emulators; use a local debug build for those.
