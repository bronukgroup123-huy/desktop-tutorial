# Android authentication storage and backup

On Android, Supabase stores its session and OAuth PKCE verifier in
`flutter_secure_storage` (pinned to 11.2.0). This uses Android Keystore-backed
storage, without a biometric prompt or automatic reset on storage errors.
Other platforms continue to use their previous Supabase storage settings.

## Existing installations

The pinned Supabase Flutter/GoTrue SDK used Flutter SharedPreferences. On the
first launch after updating, the app copies the exact existing session and
any pending verifier into secure storage and checks it can read back each
value. This does not recreate the user or change their guest UUID. Because the
plugin queues its disk write, the old value is kept on this first launch.
When a later startup reads the secure value, it removes the corresponding
old value without overwriting the secure one. Logout and verifier consumption
remove both copies even during the migration. If the store fails during
startup, the app asks the user to restart; it does not silently start a new
guest account. Do not clear app data to fix a storage error for a guest.

Android 11 and earlier exclude the legacy and namespaced secure preference
files, including their temporary backups. Android 12+ applies the same
exclusions to cloud backup and Android-to-Android transfer. On a fresh phone
users must sign in again; link a guest account before switching phones.
Other Flutter preferences in the legacy file also will not restore.
The rules do not revoke sessions or purge backups already taken. OEM tools
outside Android's backup framework and iOS storage are out of scope here.

Before changing either SDK or the secure-storage namespace, check the exact
session and verifier keys and the Android package's preference filenames.

## Verification

- `flutter analyze --no-pub lib/core/android_auth_storage.dart lib/main.dart
  test/android_auth_storage_test.dart`: no issues (Flutter 3.47.9).
- `flutter test --no-pub --no-test-assets test/android_auth_storage_test.dart`:
  13 passed (migration, cleanup, storage failures, verifier handling, and
  refresh/sign-out ordering).
- `python3 scripts/ci/test_android_auth_backup.py -v`: both checks passed
  (manifest links and exclusions for supported backup modes).
- OSV returned no matches for the six added Pub packages and Tink Android
  1.23.0; this is a point-in-time advisory check, not a device-level result.
- Before release, use disposable devices and test accounts: update in place
  with a guest and a registered user, check the existing UUID after two cold
  launches, finish a Google sign-in started before an update, and sign out.
  Verify that cloud restore and Android-to-Android transfer do not restore
  a test session. Do not use production credentials. APK build and unit CI
  do not exercise Keystore or backup/restore on real devices.
- A downgrade to a pre-migration client cannot read a session once the old
  copy has been cleaned up. Prefer a forward fix over downgrading.

[Android backup rules](https://developer.android.com/identity/data/autobackup) ·
[Secure storage package](https://pub.dev/packages/flutter_secure_storage/versions/11.2.0)

## Reproduce the Android upgrade on QA

Use a spare Android device or a disposable OS profile without the regular app.
Do not install the public rolling APK or the unconfigured PR artifact for this
test. `android-latest` is not an isolated QA build; the PR artifact stops before
Supabase initialization. Do not clear data or uninstall between the two installs.

### Prepare a matched APK pair

- Use [the immediate pre-merge commit](https://github.com/bronukgroup123-huy/desktop-tutorial/commit/4a75a6046a52dbf65d4cb3ae8e85c0d71c7c9791)
  as the baseline and [the #323 merge](https://github.com/bronukgroup123-huy/desktop-tutorial/commit/f330a2fcc3459cd30d98dc2253b5e3330de638cb)
  as the candidate. The [two-commit comparison](https://github.com/bronukgroup123-huy/desktop-tutorial/compare/4a75a60...f330a2f)
  contains only the storage change and its tests/docs.
- Use one isolated QA Supabase deployment reachable by the device, with the
  project schema and functions and disposable test identities. Enable guest
  sign-in in QA. Use the exact same HTTPS URL and public publishable key for
  both builds: the legacy session key depends on the URL's hostname. Never use
  production configuration, a service-role key or a Play upload key.
- With Flutter 3.47.9, JDK 21 and the Android SDK, run these commands from
  each revision's `flutter_client` directory. Set `QA_ENV` to the same local
  define file outside the checkout (`SUPABASE_URL` and
  `SUPABASE_PUBLISHABLE_KEY` only). Set `BUILD_NUMBER=100` and
  `OUTPUT=/absolute/path/baseline.apk` for the baseline; use `101` and
  `/absolute/path/candidate.apk` for the candidate.

```sh
flutter pub get
ORG_GRADLE_PROJECT_requireReleaseSigning=false flutter build apk --release \
  --dart-define-from-file="$QA_ENV" --build-number="$BUILD_NUMBER"
cp build/app/outputs/flutter-apk/app-release.apk "$OUTPUT"
apkanalyzer manifest application-id "$OUTPUT"
apkanalyzer manifest version-code "$OUTPUT"
apksigner verify --print-certs "$OUTPUT"
```

Verify both APKs have application ID `ua.mushroomradar.app` and the same
signer certificate digest, and that the candidate has the higher version code.
The public test signer is only for disposable test installs. Keep the local
artifacts separate; don't publish them or reuse either APK in production.

### Run and record the results

| Case | Expected result |
| --- | --- |
| Guest upgrade | In the baseline, create a disposable guest and save a uniquely labeled private find to QA. Record the guest ID in QA. Install the candidate as an update, then fully stop and relaunch it twice. The same ID and find remain; no replacement guest is created. |
| Registered upgrade | Repeat on a fresh disposable profile with a QA account. The existing account opens without signing in again, including after a cold restart. |
| Google OAuth | If QA OAuth is configured, complete a Google callback and verify the intended account. To test an in-flight upgrade, begin the flow in the baseline, install the candidate without clearing data, then complete the callback. If unavailable, record not tested. |
| Logout | In a separate run, log out immediately after the first upgraded launch. Cold relaunch: the old session is not restored. |
| Cloud restore and Android-to-Android transfer | Run separately, using a backup/transfer created with the candidate. The destination does not inherit the test session. Record Android version and mechanism; test Android 11 and 12+ separately where supported. |

Record candidate SHA, Android version, build numbers and pass/fail/not tested.
Do not put tokens, session dumps or real locations in the report. A failure
preserving a guest on in-place upgrade is a release blocker. A newly created
guest on a fresh device after intentional non-restoration is not an upgrade failure.

### Published test APK inspection (not device QA)

At the #323 merge, the [Android workflow](https://github.com/bronukgroup123-huy/desktop-tutorial/actions/runs/50485046472)
published `mushroom-radar-test.apk` for `f330a2f` (version code 958, target SDK
36). Its SHA-256 (`55c8c3d252ef61f32e745f93e3a077cca25f4caabc14d1df835564e2e17681c3`) matched GitHub's release asset metadata. Static inspection of the
packaged manifest and compiled XML confirmed the eight auth-related files are
excluded from the legacy policy, cloud backup, and Android-to-Android transfer.
That check did not launch the app, connect to Supabase, or exercise Keystore.

[APK Analyzer](https://developer.android.com/tools/apkanalyzer) ·
[apksigner](https://developer.android.com/tools/apksigner) ·
[Android backup/restore testing](https://developer.android.com/identity/data/testingbackup)
