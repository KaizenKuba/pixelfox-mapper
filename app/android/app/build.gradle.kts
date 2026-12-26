import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.qubalaserlab.pixelfox_mapper"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.qubalaserlab.pixelfox_mapper"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The effects engine (firmware/preview/pf_engine.cpp) for the gallery previews.
    externalNativeBuild {
        cmake {
            path = file("src/main/cpp/CMakeLists.txt")
        }
    }

    // Releases must always be signed with the same key, or Android refuses to
    // install an update over the old app. CI passes the key in PF_KEYSTORE_B64
    // (base64 of the .jks) and PF_KEYSTORE_PASSWORD; local builds without them
    // fall back to the debug key.
    val keystoreB64 = System.getenv("PF_KEYSTORE_B64")?.trim().orEmpty()
    val keystorePassword = System.getenv("PF_KEYSTORE_PASSWORD").orEmpty()
    val hasReleaseKey = keystoreB64.isNotEmpty() && keystorePassword.isNotEmpty()
    signingConfigs {
        if (hasReleaseKey) {
            create("pixelfox") {
                val file = layout.buildDirectory.file("pixelfox-release.jks").get().asFile
                file.parentFile.mkdirs()
                file.writeBytes(Base64.getMimeDecoder().decode(keystoreB64))
                storeFile = file
                storePassword = keystorePassword
                keyAlias = "pixelfox"
                keyPassword = keystorePassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasReleaseKey) "pixelfox" else "debug")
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
