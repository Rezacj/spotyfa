allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

subprojects {
    // Force AGP 8.x for all subprojects
    project.plugins.withId("com.android.library") {
        val ext = project.extensions.getByType<com.android.build.gradle.LibraryExtension>()
        ext.compileSdk = 34
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
