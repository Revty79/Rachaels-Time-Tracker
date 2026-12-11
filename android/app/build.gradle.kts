import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val signingFile = rootProject.file(
    providers.gradleProperty("timeclockSigningFile").getOrElse("timeclock-signing.properties")
)
val timeclockSigning = Properties().apply {
    if (signingFile.isFile) signingFile.inputStream().use { load(it) }
}
val requiredSigningKeys = listOf("storeFile", "storePassword", "keyAlias", "keyPassword")
val missingSigningKeys = requiredSigningKeys.filter { timeclockSigning.getProperty(it).isNullOrBlank() }

val checkReleaseSigning by tasks.registering {
    doLast {
        check(signingFile.isFile) {
            "Android release signing is required. Configure android/timeclock-signing.properties or set timeclockSigningFile."
        }
        check(missingSigningKeys.isEmpty()) {
            "Android release signing settings are missing: ${missingSigningKeys.joinToString()}."
        }
    }
}

android {
    namespace = "com.rachaelstimeclock.rachaels_timeclock"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        // Keep the installed app identity so existing users can upgrade in place.
        applicationId = "com.rachaelstimeclock.rachaels_timeclock"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (missingSigningKeys.isEmpty()) {
            create("timeclock") {
                storeFile = file(timeclockSigning.getProperty("storeFile"))
                storePassword = timeclockSigning.getProperty("storePassword")
                keyAlias = timeclockSigning.getProperty("keyAlias")
                keyPassword = timeclockSigning.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("timeclock")
        }
    }
}

flutter {
    source = "../.."
}

tasks.matching { it.name == "preReleaseBuild" }.configureEach {
    dependsOn(checkReleaseSigning)
}

// The generated Flutter dependency file can lose source paths on Windows
// when the checkout path contains spaces. Track the app's Dart inputs directly.
tasks.matching { it.name.startsWith("compileFlutterBuild") }.configureEach {
    inputs.dir(rootProject.file("../lib")).withPropertyName("timeclockDartSources")
    inputs.file(rootProject.file("../pubspec.yaml")).withPropertyName("timeclockPubspec")
    inputs.file(rootProject.file("../pubspec.lock")).withPropertyName("timeclockDependencyLock")
}
