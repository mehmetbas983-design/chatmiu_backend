import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
    implementation("com.google.mlkit:language-id:17.0.6")
    implementation("com.google.mlkit:translate:17.0.3")
}

val cloudMessagingEnabled = (findProperty("dart-defines") as? String)
    ?.split(",")
    ?.any { encoded ->
        runCatching {
            String(Base64.getDecoder().decode(encoded), Charsets.UTF_8)
        }.getOrNull() == "CHATMIU_ENV=cloud"
    } == true

val uploadKeyProperties = rootProject.file("key.properties")
val uploadSigning = if (uploadKeyProperties.isFile) {
    Properties().apply { uploadKeyProperties.inputStream().use { load(it) } }
} else {
    null
}

android {
    namespace = "com.chatmiu.app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.chatmiu.app"
        manifestPlaceholders["chatmiuCloudMessaging"] = cloudMessagingEnabled.toString()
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

    if (uploadSigning != null) {
        signingConfigs.create("release") {
            fun requiredProperty(name: String): String =
                uploadSigning.getProperty(name)?.takeIf { it.isNotBlank() }
                    ?: throw GradleException("Release signing property missing: $name")

            storeFile = rootProject.file(requiredProperty("storeFile")).also {
                require(it.isFile) { "Release signing keystore file is missing." }
            }
            storePassword = requiredProperty("storePassword")
            keyAlias = requiredProperty("keyAlias")
            keyPassword = requiredProperty("keyPassword")
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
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
