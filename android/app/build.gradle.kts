import java.io.FileInputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("app/key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

val debugVersionName = project.findProperty("debugVersionName") as String?
val debugVersionCode = (project.findProperty("debugVersionCode") as String?)?.toInt() ?: 6
val buildingDebug = gradle.startParameter.taskRequests.any { request ->
    request.args.any { it.contains("Debug", ignoreCase = true) }
}

android {
    namespace = "com.example.remotecontrol"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    signingConfigs {
        create("release") {
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
        }
    }

    defaultConfig {
        applicationId = "com.example.remotecontrol"
        minSdk = 24
        targetSdk = 35
        // versionCode 必须为纯整数；17 对应用户口头的 017。
        versionCode = if (buildingDebug) debugVersionCode else 22
        versionName = if (buildingDebug) debugVersionName ?: "BETA-0.1.0.0-6.0.1" else "ALPHA-0.0.2.2-261203.0.1"
        ndk {
            abiFilters += listOf("arm64-v8a", "armeabi-v7a")
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
        }
        release {
            signingConfig = signingConfigs.getByName("release")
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

val buildingRelease = gradle.startParameter.taskRequests.any { request ->
    request.args.any { it.contains("Release", ignoreCase = true) }
}
val rustSourceDir = file("../../rust")
val rustJniDir = file("src/main/jniLibs")
val rustAbis = listOf(
    Triple("arm64-v8a", "aarch64-linux-android", "arm64-v8a"),
    Triple("armeabi-v7a", "armv7-linux-androideabi", "armeabi-v7a")
)

tasks.register("buildRust") {
    doLast {
        val cargoHome = System.getenv("CARGO_HOME") ?: "/home/user/.cargo"
        val cargo = File(cargoHome, "bin/cargo")
        val profile = if (buildingRelease) "release" else "debug"
        val cargoArgs = listOf(
            cargo.absolutePath,
            "build",
            "--target"
        )

        rustAbis.forEach { (abi, target, _) ->
            val arguments = ArrayList(cargoArgs)
            arguments.add(target)
            if (buildingRelease) {
                arguments.add("--release")
            }
            val processBuilder = ProcessBuilder(arguments)
            processBuilder.directory(rustSourceDir)
            processBuilder.inheritIO()
            processBuilder.environment()["CARGO_HOME"] = cargoHome
            processBuilder.environment()["PATH"] = "${File(cargoHome, "bin")}:/usr/bin:/bin"
            val exitCode = processBuilder.start().waitFor()
            if (exitCode != 0) {
                throw GradleException("Rust Android target failed: $target")
            }

            val sourceLibrary = File(rustSourceDir, "target/$target/$profile/libremote_control_native.so")
            val outputDir = File(rustJniDir, abi)
            outputDir.mkdirs()
            Files.copy(
                sourceLibrary.toPath(),
                File(outputDir, sourceLibrary.name).toPath(),
                StandardCopyOption.REPLACE_EXISTING
            )
        }
    }
}

afterEvaluate {
    tasks.matching { it.name == "assembleDebug" }.configureEach {
        dependsOn("buildRust")
    }
    tasks.matching { it.name == "assembleRelease" }.configureEach {
        dependsOn("buildRust")
    }
}
