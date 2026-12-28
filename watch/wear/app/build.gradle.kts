import com.android.build.api.dsl.ApplicationExtension

plugins {
    id("com.android.application")
    kotlin("plugin.compose")
    kotlin("plugin.serialization")
}

// name + build of the phone app, such as 40.14.0+4340.
val version = rootDir.resolve("../../pubspec.yaml").readLines().first { it.startsWith("version: ") }.removePrefix("version: ").split("+")

configure<ApplicationExtension> {
    namespace = "com.chessever.watch.app"
    compileSdk = 36
    defaultConfig {
        // Same listing as the phone app on Play.
        applicationId = "com.chessEver.app"
        minSdk = 30
        targetSdk = 36
        versionName = version[0]
        // Watch and phone share one listing on Play, where no code may be used twice. The
        // watch's code is 100,000,000 + the build number; the phone's is the build number
        // itself. Never lower this: Play and watches refuse a smaller code for good.
        // The limit there is 2,100,000,000. scripts/ci/wear_play_upload.py stops at a used one.
        val build = version[1].toInt()
        require(build in 1 until 100_000_000) { "Phone codes must stay below 100,000,000, or they meet the watch's." }
        versionCode = 100_000_000 + build
        // The public key the phone app carries too; the release run passes it in.
        buildConfigField("String", "SUPABASE_ANON_KEY", "\"${System.getenv("SUPABASE_ANON_KEY").orEmpty()}\"")
        buildConfigField("boolean", "TEST", "false")
    }
    // The phone app's upload key, on the release run only.
    val key = System.getenv("ANDROID_KEYSTORE")
    if (key != null) signingConfigs.create("upload") {
        storeFile = file(key)
        storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
        keyAlias = System.getenv("ANDROID_KEY_ALIAS")
        keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
    }
    buildFeatures { compose = true; buildConfig = true }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    buildTypes {
        debug { buildConfigField("boolean", "TEST", "true") }
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            signingConfig = signingConfigs.findByName("upload")
        }
        // The release as it ships, but able to read the test server: finds what shrinking breaks.
        create("trial") {
            initWith(getByName("release"))
            buildConfigField("boolean", "TEST", "true")
            signingConfig = signingConfigs.getByName("debug")
            matchingFallbacks += "release"
        }
    }
    sourceSets.getByName("trial").manifest.srcFile("src/debug/AndroidManifest.xml")
}

// The phone's own pieces, flags and marks for the time control; nothing is copied into the repo.
val TIMES = listOf("classical.png", "rapid.png", "blitz.png", "bullet.png")
abstract class PhonePictures : DefaultTask() {
    @get:org.gradle.api.tasks.InputFiles abstract val sources: ConfigurableFileCollection
    @get:org.gradle.api.tasks.Internal abstract val repo: DirectoryProperty
    @get:org.gradle.api.tasks.OutputDirectory abstract val output: DirectoryProperty
    @get:javax.inject.Inject abstract val files: FileSystemOperations

    @org.gradle.api.tasks.TaskAction fun copy() {
        files.sync {
            from(repo.dir("third_party/chessground/assets/piece_sets/cburnett")) { exclude("*.0x/**"); into("pieces") }
            from(repo.dir("watch/flags")) { into("flags") }
            from(repo.dir("assets/pngs")) { include("classical.png", "rapid.png", "blitz.png", "bullet.png"); into("time") }
            into(output)
        }
    }
}

val pictures = tasks.register<PhonePictures>("phonePictures") {
    repo = rootDir.resolve("../..")
    sources.from(repo.dir("third_party/chessground/assets/piece_sets/cburnett"), repo.dir("watch/flags"), repo.dir("assets/pngs").map { it.asFileTree.matching { include(TIMES) } })
}

androidComponents { onVariants { it.sources.assets?.addGeneratedSourceDirectory(pictures, PhonePictures::output) } }

// The newest stable ones that build with Android 36; 1.7 of Wear Compose needs 37.
dependencies {
    implementation(project(":core"))
    implementation("androidx.activity:activity-compose:1.13.1")
    implementation("androidx.compose.foundation:foundation:1.11.4")
    implementation("androidx.wear.compose:compose-foundation:1.6.2")
    implementation("androidx.wear.compose:compose-material3:1.6.2")
    implementation("androidx.wear:wear:1.4.0")
    implementation("androidx.core:core-splashscreen:1.2.0")
    implementation("androidx.wear:wear-remote-interactions:1.1.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-guava:1.10.2")
}
