pluginManagement {
    repositories { google(); mavenCentral(); gradlePluginPortal() }
}
plugins {
    kotlin("jvm") version "2.4.20" apply false
    kotlin("plugin.serialization") version "2.4.20" apply false
}
dependencyResolutionManagement {
    repositories { google(); mavenCentral() }
}
rootProject.name = "chessever-wear"
include(":core")
