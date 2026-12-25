pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
plugins {
    id("com.android.application") version "9.3.1" apply false
    kotlin("jvm") version "2.4.20" apply false
    kotlin("plugin.serialization") version "2.4.20" apply false
    kotlin("plugin.compose") version "2.4.20" apply false
}
dependencyResolutionManagement {
    repositories { google(); mavenCentral() }
}
rootProject.name = "chessever-wear"
include(":core", ":app")
