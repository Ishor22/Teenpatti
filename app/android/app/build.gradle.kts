import java.io.File

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.ishor22.teenpatti"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.ishor22.teenpatti"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        // Google Play requires new apps and updates to target Android 16 (API 36) since 31 August 2026.
        targetSdk = 36
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Release signing uses the Google Play upload key. It is read from environment variables that CI
    // fills from GitHub Actions secrets, so no keystore or password is ever stored in the repository:
    //   TP_UPLOAD_KEYSTORE (path to the .jks), TP_UPLOAD_STORE_PASSWORD, TP_UPLOAD_KEY_ALIAS, TP_UPLOAD_KEY_PASSWORD.
    // Without them a release build is left UNSIGNED (it cannot be uploaded or installed by mistake), unless
    // TP_ALLOW_DEBUG_SIGNING=true is set for on-device testing of release-mode code.
    val uploadKeystore = System.getenv("TP_UPLOAD_KEYSTORE")?.takeIf { it.isNotBlank() && File(it).isFile }
    signingConfigs {
        if (uploadKeystore != null) {
            create("upload") {
                storeFile = File(uploadKeystore)
                storePassword = System.getenv("TP_UPLOAD_STORE_PASSWORD")
                keyAlias = System.getenv("TP_UPLOAD_KEY_ALIAS")
                keyPassword = System.getenv("TP_UPLOAD_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = when {
                uploadKeystore != null -> signingConfigs.getByName("upload")
                System.getenv("TP_ALLOW_DEBUG_SIGNING") == "true" -> signingConfigs.getByName("debug")
                else -> null
            }
            // R8 code shrinking and resource shrinking for the Play build.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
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
