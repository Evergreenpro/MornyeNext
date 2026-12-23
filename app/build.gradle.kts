plugins { id("com.android.application") }

android {
    namespace = "com.tempting.mornyeenhancer"
    compileSdk { version = release(37) }
    defaultConfig {
        applicationId = "com.tempting.mornyeenhancer"
        minSdk = 26
        targetSdk = 37
        versionCode = 1
        versionName = "1.0"
    }
    buildTypes {
        getByName("release") {
            isMinifyEnabled = true
            isShrinkResources = true
            signingConfig = signingConfigs.getByName("debug")
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
}

dependencies {
    compileOnly("io.github.libxposed:api:102.0.0")
}
