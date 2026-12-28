// Chess rules, texts, reads and live moves of the Wear OS app, the twin of
// watch/apple/ChessEverCore. Plain Kotlin, so its tests need no emulator.
plugins {
    kotlin("jvm")
    kotlin("plugin.serialization")
}

kotlin { compilerOptions { jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17 } }
java { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }

dependencies {
    api("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.10.2")
    api("org.jetbrains.kotlinx:kotlinx-serialization-json:1.9.0")
    testImplementation(kotlin("test"))
    testImplementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.2")
}

tasks.test {
    useJUnitPlatform()
    testLogging { showStandardStreams = true }
    // Asks the real server again on every run that has the key.
    outputs.upToDateWhen { System.getenv("SUPABASE_ANON_KEY").isNullOrEmpty() }
}
