// Plugin do Google Services (FCM) no classpath SOMENTE se o arquivo de
// configuracao existir (ele nunca e versionado). Sem ele o build funciona e o
// app roda sem push (NoopPushService).
buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        if (file("app/google-services.json").exists()) {
            classpath("com.google.gms:google-services:4.4.2")
        }
    }
}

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
