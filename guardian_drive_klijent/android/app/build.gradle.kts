plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
    // To ID musi być tutaj, aby Firebase działało
    id("com.google.gms.google-services")
}

android {
    namespace = "com.example.guardian_drive_klijent"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Niezbędne dla poprawnego działania flutter_local_notifications
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_1_8
        targetCompatibility = JavaVersion.VERSION_1_8
    }

    kotlinOptions {
        jvmTarget = "1.8"
    }

    defaultConfig {
        applicationId = "com.example.guardian_drive_klijent"

        // Ustawiamy sztywno 21 zamiast flutter.minSdkVersion
        // To rozwiązuje błędy z bibliotekami Firebase i Desugaringiem
        minSdk = flutter.minSdkVersion

        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName

        multiDexEnabled = true
    }

    buildTypes {
        getByName("release") {
            // Konfiguracja debugowa dla łatwiejszych testów wersji release
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    // Kluczowa biblioteka dla obsługi powiadomień na starszych Androidach
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.3")
}
