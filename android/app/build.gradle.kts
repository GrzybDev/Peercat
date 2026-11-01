import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// The release key, named by a key.properties file that stays out of the
// repository: storeFile, storePassword, keyAlias and keyPassword.
val releaseKey = Properties().apply {
    val file = rootProject.file(System.getenv("PEERCAT_KEY_PROPERTIES") ?: "key.properties")
    if (file.exists()) file.inputStream().use { load(it) }
}

android {
    namespace = "dev.grzyb.peercat"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications uses java.time, which older Android versions lack.
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.grzyb.peercat"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Split APKs carry 1000 times their ABI's number plus this code, so it
        // stays below 1000 for the ABIs' codes never to meet.
        check(flutter.versionCode in 1..999) {
            "The build number after + in pubspec.yaml must be 1 to 999"
        }
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // The build without ads for GitHub, F-Droid and every desktop, and the
    // Google Play build; both keep one application id and differ in their
    // signing keys.
    flavorDimensions += "variant"
    productFlavors {
        create("foss") { dimension = "variant" }
        create("play") {
            dimension = "variant"
            // AdMob's id of the app; Google's test app unless the build names
            // the real one.
            manifestPlaceholders["admobAppId"] = providers.gradleProperty("peercat.admobAppId")
                .getOrElse("ca-app-pub-3940256099942544~3347511713")
        }
    }

    signingConfigs {
        if (releaseKey.containsKey("storeFile")) {
            create("release") {
                storeFile = rootProject.file(releaseKey.getProperty("storeFile"))
                storePassword = releaseKey.getProperty("storePassword")
                keyAlias = releaseKey.getProperty("keyAlias")
                keyPassword = releaseKey.getProperty("keyPassword")
            }
        }
    }

    packaging {
        jniLibs {
            // cnativeapi's build hook ships its library to every target, but only the
            // desktop window, tray and autostart code calls into it.
            excludes += "**/libcnativeapi.so"
        }
    }

    // F-Droid rejects APKs with Google's encrypted block of dependency
    // metadata; the Play bundle keeps it for the Play Console.
    dependenciesInfo {
        includeInApk = false
        includeInBundle = true
    }

    buildTypes {
        release {
            // Without the release key a local release is signed with the debug
            // key, so that it installs; F-Droid's build stays unsigned for its
            // own signer to compare with the published APK.
            signingConfig = when {
                releaseKey.containsKey("storeFile") -> signingConfigs.getByName("release")
                System.getenv("PEERCAT_UNSIGNED") == "true" -> null
                else -> signingConfigs.getByName("debug")
            }
            proguardFiles("proguard-rules.pro")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    implementation("androidx.work:work-runtime:2.11.2")
    // The QR scanner: free software, loaded only while it is open.
    implementation("androidx.camera:camera-camera2:1.4.2")
    implementation("androidx.camera:camera-lifecycle:1.4.2")
    implementation("androidx.camera:camera-view:1.4.2")
    implementation("com.google.zxing:core:3.5.4")
    testImplementation("junit:junit:4.13.2")
}
