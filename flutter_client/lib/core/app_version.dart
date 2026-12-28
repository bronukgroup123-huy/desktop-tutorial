/// Версія, яку бачить людина в «Налаштуваннях»: та сама, що в назві релізу й у самому APK / AAB
/// (`scripts/ci/app-version.sh`). Локальна збірка без номера — «локальна».
const String appVersionLabel = 'Версія ${String.fromEnvironment('APP_VERSION', defaultValue: 'локальна')}';
