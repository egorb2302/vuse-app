plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeystorePath = System.getenv("VUSE_KEYSTORE_PATH").orEmpty()
val releaseKeyAlias = System.getenv("VUSE_KEY_ALIAS").orEmpty()
val releaseKeystorePassword = System.getenv("VUSE_KEYSTORE_PASSWORD").orEmpty()
val releaseSigningReady = releaseKeystorePath.isNotEmpty() &&
    releaseKeyAlias.isNotEmpty() &&
    releaseKeystorePassword.isNotEmpty()

android {
    namespace = "dev.vuse.vuse"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.vuse.vuse"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (releaseSigningReady) {
            create("release") {
                storeFile = file(releaseKeystorePath)
                storeType = "pkcs12"
                storePassword = releaseKeystorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeystorePassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.findByName("release")
        }
    }
}

gradle.taskGraph.whenReady {
    val releaseRequested = allTasks.any { task ->
        task.project == project &&
            task.name.endsWith("Release") &&
            (task.name.startsWith("assemble") ||
                task.name.startsWith("bundle") ||
                task.name.startsWith("package"))
    }
    if (releaseRequested && !releaseSigningReady) {
        throw GradleException(
            "Release builds are signed only with the release key. Set VUSE_KEYSTORE_PATH, VUSE_KEY_ALIAS and VUSE_KEYSTORE_PASSWORD (use node tool/build_release.mjs). The debug key is never used for release."
        )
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
    implementation("androidx.credentials:credentials:1.6.0")
    implementation("androidx.credentials:credentials-play-services-auth:1.6.0")
    implementation("com.google.android.libraries.identity.googleid:googleid:1.2.1")
}
