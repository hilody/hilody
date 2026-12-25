import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Set only by the script that makes the distributed build: the path of a key.properties file
// outside the repository. Without it release builds use the debug key, for testing.
// A set but wrong value stops the build, so it never falls back to the debug key.
val releaseKey: Properties? = providers.environmentVariable("HILODY_KEY_PROPERTIES").orNull?.let { path ->
    val source = File(path)
    require(source.isAbsolute && source.isFile) { "HILODY_KEY_PROPERTIES is not an absolute path of a file: '$path'" }
    Properties().apply {
        source.inputStream().use { load(it) }
        for (name in listOf("storeFile", "storePassword", "keyAlias", "keyPassword")) {
            require(!getProperty(name).isNullOrBlank()) { "$name is missing in $path" }
        }
        val store = File(getProperty("storeFile"))
        require(store.isAbsolute && store.isFile) { "storeFile in $path is not an absolute path of a file" }
    }
}

android {
    namespace = "io.github.hilody.hilody"
    compileSdk = maxOf(flutter.compileSdkVersion, 37) // permission_handler_android needs 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.github.hilody.hilody"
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
        releaseKey?.let { key ->
            create("release") {
                storeFile = File(key.getProperty("storeFile"))
                storePassword = key.getProperty("storePassword")
                keyAlias = key.getProperty("keyAlias")
                keyPassword = key.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (releaseKey != null) "release" else "debug")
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
    // WebDataChannel. The same version the WebView plugin asks for.
    implementation("androidx.webkit:webkit:1.14.0")
}
