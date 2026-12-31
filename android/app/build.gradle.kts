plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.plata.darkroom"
    compileSdk = 36
    buildToolsVersion = "35.0.0"

    defaultConfig {
        applicationId = "com.plata.darkroom"
        minSdk = 26
        targetSdk = 36
        versionCode = 102
        versionName = "2.9.59"

        val otaPubKeyB64 = (System.getenv("AG47_OTA_PUBKEY_B64") ?: "").replace("\"", "").trim()
        buildConfigField("String", "OTA_MANIFEST_PUBKEY_B64", "\"$otaPubKeyB64\"")

        val licenseApiBase = (System.getenv("AG47_LICENSE_API_BASE") ?: "https://license.foxlaoy.com").replace("\"", "").trim()
        val licenseApiFallbacks = (System.getenv("AG47_LICENSE_API_FALLBACKS") ?: "").replace("\"", "").trim()
        buildConfigField("String", "LICENSE_API_BASE", "\"$licenseApiBase\"")
        buildConfigField("String", "LICENSE_API_FALLBACKS", "\"$licenseApiFallbacks\"")

        vectorDrawables {
            useSupportLibrary = true
        }
    }

    // Explicit release opt-in only after the HK function and signed APK mirror pass preflight.
    val useHk = providers.gradleProperty("hisscraftHk").orNull == "true"
    flavorDimensions += "distribution"

    productFlavors {
        create("direct") {
            buildConfigField("boolean", "HISSCRAFT_HK", useHk.toString())
            dimension = "distribution"
            buildConfigField("boolean", "PAYWALL_ENABLED", "true")
            buildConfigField("boolean", "ENABLE_SELF_UPDATER", "true")
            buildConfigField("boolean", "ENABLE_LICENSE_CODE", "true")
            buildConfigField("boolean", "ENABLE_PLAY_IN_APP_REVIEW", "false")
            buildConfigField("String", "DISTRIBUTION_CHANNEL", "\"direct\"")
            buildConfigField("String", "OTA_TRACK", "\"pro\"")
        }
        create("directFree") {
            buildConfigField("boolean", "HISSCRAFT_HK", useHk.toString())
            dimension = "distribution"
            // v2.9.51 (b94) final bridge release: upgrades legacy directFree installs
            // seamlessly into official Pro behavior (paywall enforced + pro OTA track).
            buildConfigField("boolean", "PAYWALL_ENABLED", "true")
            buildConfigField("boolean", "ENABLE_SELF_UPDATER", "true")
            buildConfigField("boolean", "ENABLE_LICENSE_CODE", "true")
            buildConfigField("boolean", "ENABLE_PLAY_IN_APP_REVIEW", "false")
            buildConfigField("String", "DISTRIBUTION_CHANNEL", "\"direct-free\"")
            buildConfigField("String", "OTA_TRACK", "\"pro\"")
        }
        create("play") {
            buildConfigField("boolean", "HISSCRAFT_HK", "false")
            dimension = "distribution"
            buildConfigField("boolean", "PAYWALL_ENABLED", "false")
            buildConfigField("boolean", "ENABLE_SELF_UPDATER", "false")
            buildConfigField("boolean", "ENABLE_LICENSE_CODE", "false")
            buildConfigField("boolean", "ENABLE_PLAY_IN_APP_REVIEW", "true")
            buildConfigField("String", "DISTRIBUTION_CHANNEL", "\"play\"")
            buildConfigField("String", "OTA_TRACK", "\"\"")
        }
    }

    sourceSets {
        getByName("directFree") {
            manifest.srcFile("src/direct/AndroidManifest.xml")
            java.srcDir("src/direct/java")
        }
    }

    val releaseKeystorePath = System.getenv("AG47_KEYSTORE_PATH")?.takeIf { it.isNotBlank() }
    val releaseKeystorePassword = System.getenv("AG47_KEYSTORE_PASSWORD")
    val releaseKeyAlias = System.getenv("AG47_KEY_ALIAS")
    val releaseKeyPassword = System.getenv("AG47_KEY_PASSWORD")

    signingConfigs {
        create("release") {
            if (releaseKeystorePath != null &&
                !releaseKeystorePassword.isNullOrEmpty() &&
                !releaseKeyAlias.isNullOrEmpty() &&
                !releaseKeyPassword.isNullOrEmpty()
            ) {
                storeFile = file(releaseKeystorePath)
                storePassword = releaseKeystorePassword
                keyAlias = releaseKeyAlias
                keyPassword = releaseKeyPassword
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        release {
            isDebuggable = false
            isMinifyEnabled = false
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro"
            )
            if (releaseKeystorePath != null &&
                !releaseKeystorePassword.isNullOrEmpty() &&
                !releaseKeyAlias.isNullOrEmpty() &&
                !releaseKeyPassword.isNullOrEmpty()
            ) {
                signingConfig = signingConfigs.getByName("release")
            }
        }
        debug {
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    buildFeatures {
        compose = true
        buildConfig = true
    }

    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }
}

// Fail directRelease / directFreeRelease builds loudly if AG47_OTA_PUBKEY_B64 is blank so no production APK ships without a pinned P-256 key.
tasks.configureEach {
    if ((name.contains("DirectRelease", ignoreCase = true) || name.contains("DirectFreeRelease", ignoreCase = true)) &&
        (name.startsWith("assemble") || name.startsWith("bundle") || name.startsWith("package"))
    ) {
        doFirst {
            val pub = (System.getenv("AG47_OTA_PUBKEY_B64") ?: "").trim()
            if (pub.isEmpty()) {
                throw GradleException(
                    "Refusing to build directRelease without AG47_OTA_PUBKEY_B64 (base64 X.509 SPKI NIST P-256 public key)."
                )
            }
        }
    }
}

dependencies {
    implementation("androidx.core:core-ktx:1.13.1")
    implementation("androidx.lifecycle:lifecycle-runtime-ktx:2.8.6")
    implementation("androidx.activity:activity-compose:1.9.2")

    val composeBom = platform("androidx.compose:compose-bom:2024.09.03")
    implementation(composeBom)
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-graphics")
    implementation("androidx.compose.ui:ui-tooling-preview")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-extended")

    implementation("androidx.exifinterface:exifinterface:1.3.7")
    implementation(files("libs/zxing-core-3.5.3.jar"))
    "playImplementation"("com.google.android.play:review-ktx:2.0.2")

    testImplementation("junit:junit:4.13.2")
    debugImplementation("androidx.compose.ui:ui-tooling")
}
