import java.io.FileInputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.util.Properties

plugins {
    id("com.android.application")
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
