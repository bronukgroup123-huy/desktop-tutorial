# Android authentication backup boundary

Supabase Flutter 2.18.3 stores the session and OAuth PKCE state through legacy
Flutter SharedPreferences as configured by this app. The pinned Android
preferences plugin (2.5.4) uses `FlutterSharedPreferences.xml`. Backup rules
exclude the entire file and its temporary `.bak` sibling, for Android 11
and earlier as well as Android 12+ cloud backup and Android-to-Android
transfer. Review this mapping when updating either package or auth storage.

This does not change local session storage or run a migration, so an in-place
upgrade is not expected to sign users out. On a fresh phone the user must sign
in again; anonymous profiles should be linked to a recoverable account
before migrating phones. Other Flutter preferences in the same XML file are
also not restored. The rules do not revoke old sessions or purge backups
already taken. They do not protect tokens at rest on the source device;
moving auth to OS-backed secure storage is a separate change and must preserve
guest UUIDs when migrating an existing install.

Verification:
- `python3 scripts/ci/test_android_auth_backup.py` validates manifest links
  and both generations of XML policy; GitHub Actions runs this on PRs.
- Before release use a test account and a guest on disposable devices:
  update in place and check the same account/guest UUID survives restart;
  then verify cloud restore and supported Android-to-Android transfer do
  not restore either test session. A green APK build does not exercise restore.
- Scope: Android Auto Backup and Android-to-Android transfer; OEM tools
  outside Android's backup framework and iOS were not verified.

[Android backup rules](https://developer.android.com/identity/data/autobackup)
