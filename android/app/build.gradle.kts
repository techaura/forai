import org.jetbrains.kotlin.gradle.dsl.JvmTarget

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Set only for release builds by tool/build_android_release.ps1 or CI.
val releaseKey = providers.environmentVariable("WALLETWALLY_KEYSTORE").orNull
    ?.let { file(it) }
val releasePassword = providers.environmentVariable("WALLETWALLY_STORE_PASSWORD").orNull

android {
    namespace = "com.steppefort.keywallet_multios"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    defaultConfig {
        applicationId = "com.steppefort.keywallet_multios"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        create("release") {
            storeFile = releaseKey
            storeType = "PKCS12"
            storePassword = releasePassword
            keyAlias = "walletwally"
            keyPassword = releasePassword
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
        }
    }
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    doFirst {
        check(releaseKey?.isFile == true && !releasePassword.isNullOrBlank()) {
            "WalletWally release key missing. Use tool/build_android_release.ps1 or set WALLETWALLY_KEYSTORE and WALLETWALLY_STORE_PASSWORD."
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget.set(JvmTarget.JVM_11)
    }
}

flutter {
    source = "../.."
}
