import java.util.Properties
import java.security.MessageDigest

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
val ortNativeDir = layout.buildDirectory.dir("generated/ort-native")
val prepareOrtNative = tasks.register<Sync>("prepareOrtNative") {
    inputs.files(ortAndroidAar)
    val expectedSha256 = "82048d1f462218adae4ba76477089ab0ba76093d84f733540066db1a8ba6b827"
    inputs.property("expectedSha256", expectedSha256)
    doFirst {
        val digest = MessageDigest.getInstance("SHA-256")
        ortAndroidAar.singleFile.inputStream().use { input ->
            val buffer = ByteArray(65536)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        val actual = digest.digest().joinToString("") { "%02x".format(it) }
        check(actual == expectedSha256) { "ONNX Runtime AAR SHA-256 mismatch" }
    }
    from({ zipTree(ortAndroidAar.singleFile) }) {
        include("jni/arm64-v8a/libonnxruntime.so", "jni/armeabi-v7a/libonnxruntime.so",
                "jni/x86_64/libonnxruntime.so", "jni/x86/libonnxruntime.so")
        eachFile { path = path.removePrefix("jni/") }
        includeEmptyDirs = false
    }
    into(ortNativeDir)
    doLast {
        for (abi in listOf("arm64-v8a", "armeabi-v7a", "x86_64", "x86")) {
            check(ortNativeDir.get().file("$abi/libonnxruntime.so").asFile.isFile) {
                "Official ONNX Runtime missing $abi"
            }
        }
    }
}

android {
    namespace = "ua.mushroomradar.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    sourceSets.getByName("main").jniLibs.srcDir(ortNativeDir)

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

tasks.named("preBuild") { dependsOn(prepareOrtNative) }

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
