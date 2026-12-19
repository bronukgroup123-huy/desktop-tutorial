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
