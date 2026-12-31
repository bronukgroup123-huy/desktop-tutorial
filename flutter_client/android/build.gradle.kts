allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
// Плагін onnxruntime (1.4.1) компілюється під android-33, а його androidx-залежності вимагають ≥ 34:
// піднімаємо compileSdk бібліотек-плагінів до того, з яким збирається застосунок (minSdk не чіпаємо).
subprojects {
    afterEvaluate {
        if (plugins.hasPlugin("com.android.library")) {
            extensions.findByName("android")?.withGroovyBuilder { "compileSdkVersion"(36) }
            // Keep the reviewed Dart FFI wrapper but never package its obsolete
            // 4 KiB Android binary. The app supplies a hash-pinned official runtime.
            if (name == "onnxruntime") {
                extensions.getByName("android").withGroovyBuilder {
                    val sources = getProperty("sourceSets") as NamedDomainObjectContainer<*>
                    sources.getByName("main")!!.withGroovyBuilder {
                        getProperty("jniLibs").withGroovyBuilder {
                            "setSrcDirs"(emptyList<String>())
                        }
                    }
                }
            }
        }
    }
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
