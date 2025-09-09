plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    // DİKKAT: Firebase plugin burada EKLENMEZ!
}

android {
    namespace = "com.vindbox.app"
    compileSdk = 35
    ndkVersion = "27.0.12077973"
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_11
        targetCompatibility = JavaVersion.VERSION_11
        isCoreLibraryDesugaringEnabled = true
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_11.toString()
    }

    defaultConfig {
        applicationId = "com.vindbox.app"
        minSdk = 27
        targetSdk = 35
        versionCode = 28
        versionName = "1.0.27"
    }

    signingConfigs {
        create("release") {
            storeFile = file("release-key.jks")
            storePassword = "barbrs"
            keyAlias = "windboxkey"
            keyPassword = "barbrs"
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            isMinifyEnabled = false
            isShrinkResources = false
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    implementation("com.amazonaws:aws-android-sdk-core:2.73.0")
    implementation("com.amazonaws:aws-android-sdk-s3:2.73.0")
    implementation("androidx.work:work-runtime-ktx:2.9.0")
    implementation("com.squareup.okhttp3:okhttp:4.10.0")
    implementation("com.google.firebase:firebase-firestore:24.10.3")
    implementation("com.google.firebase:firebase-analytics:21.6.0")
    implementation("com.google.firebase:firebase-auth:22.3.0")
    implementation("com.google.guava:guava:32.1.2-android")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.7.3")

    // Firebase Messaging eklendi (arka plan FCM desteği için)
    implementation("com.google.firebase:firebase-messaging:23.4.0")

    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")
}

// KOTLIN DSL ile Firebase plugin böyle eklenir:
apply(plugin = "com.google.gms.google-services")