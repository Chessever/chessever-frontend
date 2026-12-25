import com.android.build.api.dsl.ApplicationExtension

plugins {
    id("com.android.application")
    kotlin("plugin.compose")
}

// The phone's version, so both apps can be told apart from older pairs.
val phone = rootDir.resolve("../../pubspec.yaml").readLines().first { it.startsWith("version: ") }.removePrefix("version: ").split("+")

configure<ApplicationExtension> {
    namespace = "com.chessever.watch.app"
    compileSdk = 36
    defaultConfig {
        // Same listing as the phone app on Play.
        applicationId = "com.chessEver.app"
        minSdk = 30
        targetSdk = 36
        versionName = phone[0]
        // Play wants one set of numbers across phone and watch: 9 leads the watch's.
        versionCode = 900_000_000 + phone[1].toInt()
        buildConfigField("String", "SUPABASE_ANON_KEY", "\"${System.getenv("SUPABASE_ANON_KEY").orEmpty()}\"")
    }
    buildFeatures { compose = true; buildConfig = true }
    compileOptions { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
    buildTypes { release { isMinifyEnabled = true; isShrinkResources = true; proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt")) } }
}

// The phone's own boards, pieces, flags and font; nothing is copied into the repo.
abstract class PhonePictures : DefaultTask() {
    @get:org.gradle.api.tasks.InputFiles abstract val sources: ConfigurableFileCollection
    @get:org.gradle.api.tasks.Internal abstract val repo: DirectoryProperty
    @get:org.gradle.api.tasks.OutputDirectory abstract val output: DirectoryProperty
    @get:javax.inject.Inject abstract val files: FileSystemOperations

    @org.gradle.api.tasks.TaskAction fun copy() {
        files.sync {
            from(repo.dir("third_party/chessground/assets")) { exclude("**/*.0x/**", "boards/horsey.*.webp", "boards/ncf-board.webp") }
            from(repo.dir("watch/flags")) { into("flags") }
            from(repo.dir("assets/fonts")) { include("Inter-*.otf"); into("fonts") }
            into(output)
        }
    }
}

val pictures = tasks.register<PhonePictures>("phonePictures") {
    repo = rootDir.resolve("../..")
    sources.from(repo.dir("third_party/chessground/assets"), repo.dir("watch/flags"), repo.dir("assets/fonts"))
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
    implementation("com.google.android.gms:play-services-wearable:19.0.0")
    implementation("androidx.wear.tiles:tiles:1.6.2")
    implementation("androidx.wear.protolayout:protolayout:1.4.2")
    implementation("androidx.wear.watchface:watchface-complications-data-source-ktx:1.3.0")
    implementation("androidx.wear:wear-remote-interactions:1.1.0")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-guava:1.10.2")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-play-services:1.10.2")
}
