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

// file_picker 11.0.3 (android/build.gradle) n'applique le plugin Kotlin que si AGP < 9 :
// il suppose le « Kotlin intégré » d'AGP 9, sans lire android.builtInKotlin. Or le modèle
// Flutter 3.50 met android.builtInKotlin=false (gradle.properties) : ses sources Kotlin
// (FilePickerPlugin.kt) ne sont alors jamais compilées, et GeneratedPluginRegistrant.java
// échoue (« cannot find symbol com.mr.flutter.plugin.filepicker.FilePickerPlugin »).
// Les autres plugins (workmanager_android, desktop_drop…) lisent cette propriété et
// appliquent Kotlin eux-mêmes. Corrigé en amont dans file_picker_android (même test que
// workmanager), à retirer après une mise à jour de file_picker qui l'inclut.
subprojects {
    if (project.name == "file_picker") {
        pluginManager.withPlugin("com.android.library") {
            if (!pluginManager.hasPlugin("org.jetbrains.kotlin.android")) {
                pluginManager.apply("org.jetbrains.kotlin.android")
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
