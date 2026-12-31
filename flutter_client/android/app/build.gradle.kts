import java.util.Properties
import java.security.MessageDigest
import java.util.zip.ZipFile

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// android/key.properties створює лише ручний workflow Android Store Bundle із секретів
// ANDROID_KEYSTORE_BASE64 / ANDROID_KEYSTORE_PASSWORD / ANDROID_KEY_ALIAS / ANDROID_KEY_PASSWORD.
// Звичайні тестові APK підписуються публічним app/test-signing.jks (рішення PO 2026-11-14),
// щоб оновлення ставились поверх попередніх. Store workflow передає Gradle-властивість
// requireReleaseSigning=true: без повного справжнього ключа така збірка падає, а не відкочується
// до тестового підпису.
val requireReleaseSigningValue = providers.gradleProperty("requireReleaseSigning").orNull
if (requireReleaseSigningValue != null && requireReleaseSigningValue !in setOf("true", "false")) {
    throw GradleException("requireReleaseSigning must be true or false")
}
val requireReleaseSigning = requireReleaseSigningValue == "true"
val useTestSigning = requireReleaseSigningValue == "false"

// phoneAbisOnly=true — лише тестовий APK із GitHub: без бібліотек для емуляторів (x86, x86_64), бо телефон
// завантажує такий файл цілком. У магазинному AAB потрібні всі ABI (Chromebook): Google Play сам віддає
// кожному пристрою його частину, тож там ця властивість заборонена.
val phoneAbisOnlyValue = providers.gradleProperty("phoneAbisOnly").orNull
if (phoneAbisOnlyValue != null && phoneAbisOnlyValue !in setOf("true", "false")) {
    throw GradleException("phoneAbisOnly must be true or false")
}
val phoneAbisOnly = phoneAbisOnlyValue == "true"
if (phoneAbisOnly && requireReleaseSigning) {
    throw GradleException("phoneAbisOnly is only for the test APK, never for a store build")
}

val keystoreProperties = Properties().apply {
    val file = rootProject.file("key.properties")
    if (!useTestSigning && file.exists()) file.inputStream().use { load(it) }
}
val releasePropertyNames = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val configuredReleaseProperties = releasePropertyNames
    .filter { !keystoreProperties.getProperty(it).isNullOrBlank() }
val hasReleaseKey = configuredReleaseProperties.size == releasePropertyNames.size

if (configuredReleaseProperties.isNotEmpty() && !hasReleaseKey) {
    val missing = releasePropertyNames.filter { keystoreProperties.getProperty(it).isNullOrBlank() }
    throw GradleException("Incomplete Android release signing configuration: missing ${missing.joinToString()}")
}
if (requireReleaseSigning && !hasReleaseKey) {
    throw GradleException(
        "Store release signing is required, but android/key.properties is missing or incomplete",
    )
}
if (hasReleaseKey && !file(keystoreProperties.getProperty("storeFile")).isFile) {
    throw GradleException("Configured Android release keystore file does not exist")
}

// Download only the official Microsoft Android native runtime, not its Java
// SDK, manifest, JNI wrapper or auto-start telemetry ContentProvider. The Dart
// FFI package still uses the backwards-compatible ONNX C API (v14).
val ortAndroidVersion = "1.23.2"
val ortAndroidAar = configurations.create("ortAndroidAar") {
    isCanBeConsumed = false
    isTransitive = false
}
dependencies.add(ortAndroidAar.name, "com.microsoft.onnxruntime:onnxruntime-android:$ortAndroidVersion@aar")

// AGP 9.1 distinguishes generated and static sources. Wire an annotated task
// output to each variant's JNI source collection; never pass a Provider to
// the legacy SourceSet API or depend on a merge-task name.
abstract class PrepareOrtNative : DefaultTask() {
    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val aar: RegularFileProperty

    @get:Input
    abstract val expectedSha256: Property<String>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun extractNativeLibraries() {
        val inputFile = aar.get().asFile
        val digest = MessageDigest.getInstance("SHA-256")
        inputFile.inputStream().use { input ->
            val buffer = ByteArray(65536)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        val actual = digest.digest().joinToString("") { "%02x".format(it) }
        check(actual == expectedSha256.get()) { "ONNX Runtime AAR SHA-256 mismatch" }
        val out = outputDir.get().asFile
        if (out.exists()) check(out.deleteRecursively()) { "Could not clear generated JNI directory" }
        check(out.mkdirs()) { "Could not create generated JNI directory" }
        ZipFile(inputFile).use { zip ->
            for (abi in listOf("arm64-v8a", "armeabi-v7a", "x86_64", "x86")) {
                val member = "jni/$abi/libonnxruntime.so"
                val entry = checkNotNull(zip.getEntry(member)) { "Official ONNX Runtime missing $abi" }
                check(!entry.isDirectory && entry.size > 0) { "Invalid official ONNX Runtime $abi" }
                val target = out.resolve("$abi/libonnxruntime.so")
                check(target.parentFile.mkdirs()) { "Could not create ABI directory" }
                zip.getInputStream(entry).use { source ->
                    target.outputStream().use { destination -> source.copyTo(destination) }
                }
                check(target.length() == entry.size) { "Incomplete official ONNX Runtime $abi" }
            }
        }
    }
}

androidComponents.onVariants { variant ->
    val prepare = tasks.register<PrepareOrtNative>("prepare${variant.name.replaceFirstChar { it.uppercaseChar() }}OrtNative") {
        aar.set(layout.file(ortAndroidAar.elements.map { it.single().asFile }))
        expectedSha256.set("82048d1f462218adae4ba76477089ab0ba76093d84f733540066db1a8ba6b827")
    }
    checkNotNull(variant.sources.jniLibs) { "Android JNI source API unavailable" }
        .addGeneratedSourceDirectory(prepare, PrepareOrtNative::outputDir)
}

android {
    namespace = "ua.mushroomradar.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        // flutter_local_notifications («Час повертатися», батарея — ADR-022) потребує desugaring.
        isCoreLibraryDesugaringEnabled = true
    }

    defaultConfig {
        // Остаточний ID застосунку до першої публікації в Google Play.
        applicationId = "ua.mushroomradar.app"
        // MapLibre Native (офлайн карта, ADR-020) — Android 7.0+.
        minSdk = maxOf(flutter.minSdkVersion, 24)
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    if (phoneAbisOnly) {
        packaging {
            jniLibs.excludes += setOf("**/x86/*.so", "**/x86_64/*.so")
        }
    }

    signingConfigs {
        create("testing") {
            storeFile = file("test-signing.jks")
            storePassword = "mushroom-radar-test"
            keyAlias = "mushroom-radar-test"
            keyPassword = "mushroom-radar-test"
        }
        if (hasReleaseKey) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseKey) signingConfigs.getByName("release")
                            else signingConfigs.getByName("testing")
        }
    }
}


kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}

dependencies {
    // RevenueCat purchases-flutter 12.6.1 → hybrid-common 22.2.1 →
    // purchases-android 11.10.1 uses this version. Read-only pending query.
    implementation("com.android.billingclient:billing:9.1.0")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

// Сповіщення «Почалась хвиля» (ADR-015 §15.8 п.19): Firebase вмикається, лише коли CI поклав
// android/app/google-services.json (секрет GOOGLE_SERVICES_JSON). Без нього збірка як раніше,
// застосунок працює без push.
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}
