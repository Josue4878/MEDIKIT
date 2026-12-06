plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val standaloneInstall = providers.gradleProperty("medikitStandalone").orNull == "true"

android {
    namespace = "com.example.medikit"
    compileSdk = 36
    ndkVersion = flutter.ndkVersion

    androidResources {
        // El OCR nativo de ML Kit abre archivos de modelo por descriptor.
        noCompress += listOf("binarypb", "bincfg", "pb", "fb", "conv_model", "lstm_model", "tflite")
    }

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.medikit"
        manifestPlaceholders["medikitAppLabel"] = "MEDIKIT"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 26
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            if (standaloneInstall) {
                applicationIdSuffix = ".standalone"
                manifestPlaceholders["medikitAppLabel"] = "MEDIKIT Prueba"
            }
            // MEDIKIT_R8_RULES
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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

// Required by flutter_local_notifications 19.5.0 (scheduled notifications).
dependencies {
    implementation("com.google.mlkit:text-recognition:16.0.1")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    // Avoid known Android 12L+ desugaring/WindowManager crashes on some devices.
    implementation("androidx.window:window:1.0.0")
    implementation("androidx.window:window-java:1.0.0")
}
