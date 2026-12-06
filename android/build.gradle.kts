allprojects {
    repositories {
        google()
        mavenCentral()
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

// MEDIKIT_TFLITE_JVM17_FIX
// Java y Kotlin del plugin TFLite deben usar el mismo destino JVM.
gradle.projectsEvaluated {
    rootProject.subprojects
        .filter { it.name == "tflite_flutter" }
        .forEach { plugin ->
            plugin.tasks
                .withType(org.gradle.api.tasks.compile.JavaCompile::class.java)
                .configureEach {
                    sourceCompatibility = "17"
                    targetCompatibility = "17"
                }
            plugin.tasks
                .withType(org.jetbrains.kotlin.gradle.tasks.KotlinJvmCompile::class.java)
                .configureEach {
                    compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
                }
        }
}
