plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.github.piggei.spookyfolio"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.github.piggei.spookyfolio"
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

    signingConfigs {
        create("release") {
            val keystorePath = System.getenv("SPOOKYFOLIO_KEYSTORE_PATH")
            val keystorePassword = System.getenv("SPOOKYFOLIO_KEYSTORE_PASSWORD")
            val keyAliasValue = System.getenv("SPOOKYFOLIO_KEY_ALIAS")
            val keyPasswordValue = System.getenv("SPOOKYFOLIO_KEY_PASSWORD")
                ?: keystorePassword

            if (!keystorePath.isNullOrBlank() &&
                !keystorePassword.isNullOrBlank() &&
                !keyAliasValue.isNullOrBlank() &&
                !keyPasswordValue.isNullOrBlank()
            ) {
                storeFile = file(keystorePath)
                storePassword = keystorePassword
                keyAlias = keyAliasValue
                keyPassword = keyPasswordValue
                storeType = "pkcs12"
            }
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

// Release artifacts must never fall back to debug signing.
val releaseSigningVariables = listOf(
    "SPOOKYFOLIO_KEYSTORE_PATH",
    "SPOOKYFOLIO_KEYSTORE_PASSWORD",
    "SPOOKYFOLIO_KEY_ALIAS"
)

tasks.configureEach {
    if (name == "validateSigningRelease") {
        doFirst {
            val missing = releaseSigningVariables.filter {
                System.getenv(it).isNullOrBlank()
            }

            check(missing.isEmpty()) {
                "Missing Spookyfolio release signing configuration: " +
                    missing.joinToString(", ")
            }

            val keystore = file(
                System.getenv("SPOOKYFOLIO_KEYSTORE_PATH")
            )

            check(keystore.isFile) {
                "Spookyfolio release keystore file not found"
            }
        }
    }
}

flutter {
    source = "../.."
}
