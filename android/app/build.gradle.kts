import java.io.FileInputStream
import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Clé de publication fixe (E23 de docs/JOURNAL_ERREURS.md, docs/DEPLOIEMENT.md « Signature
// de l'APK »). Fichier de propriétés au format Flutter (storeFile, storePassword, keyAlias,
// keyPassword), cherché dans cet ordre :
//   1. variable d'environnement BIBLIOTHEQUE_CLE_ANDROID_PROPRIETES (chemin ; utilisée par
//      la compilation automatique, .github/workflows/compilation.yml) ;
//   2. android/key.properties (PC du client ; ignoré par Git, jamais commité).
// Sans fichier : l'APK de publication est signé avec la clé de développement (avertissement),
// pour que `flutter build apk` marche sans la clé ; un tel APK ne met pas à jour une version
// signée avec la clé de publication.
val cheminProprietesCle: File? = run {
    val depuisEnvironnement = System.getenv("BIBLIOTHEQUE_CLE_ANDROID_PROPRIETES")
    if (!depuisEnvironnement.isNullOrBlank()) {
        val fichier = file(depuisEnvironnement)
        if (!fichier.isFile) {
            throw GradleException(
                "BIBLIOTHEQUE_CLE_ANDROID_PROPRIETES désigne un fichier absent : $depuisEnvironnement"
            )
        }
        fichier
    } else {
        rootProject.file("key.properties").takeIf { it.isFile }
    }
}
val proprietesCle = Properties()
if (cheminProprietesCle != null) {
    FileInputStream(cheminProprietesCle).use { proprietesCle.load(it) }
    for (cle in listOf("storeFile", "storePassword", "keyAlias", "keyPassword")) {
        if (proprietesCle.getProperty(cle).isNullOrBlank()) {
            throw GradleException("Propriété « $cle » manquante dans $cheminProprietesCle")
        }
    }
} else {
    logger.warn(
        "ATTENTION : aucune clé de publication Android (ni BIBLIOTHEQUE_CLE_ANDROID_PROPRIETES, " +
            "ni android/key.properties) : l'APK de publication est signé avec la clé de " +
            "développement et ne pourra pas mettre à jour une version publiée."
    )
}

android {
    // L'analyse lint de publication plante sur le code Java d'un plugin
    // (url_launcher, bug interne de lint : NoSuchMethodError dans JavaDocParser).
    // Notre code est vérifié par `flutter analyze` ; voir E9 dans
    // docs/JOURNAL_ERREURS.md.
    lint {
        checkReleaseBuilds = false
    }
    namespace = "io.github.zerma1.bibliotheque_perso"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "io.github.zerma1.bibliotheque_perso"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (cheminProprietesCle != null) {
            create("publication") {
                // storeFile relatif : résolu depuis le dossier du fichier de propriétés.
                val magasin = File(proprietesCle.getProperty("storeFile"))
                storeFile = if (magasin.isAbsolute) magasin else File(cheminProprietesCle?.parentFile, magasin.path)
                storePassword = proprietesCle.getProperty("storePassword")
                keyAlias = proprietesCle.getProperty("keyAlias")
                keyPassword = proprietesCle.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Clé de publication si elle est trouvée (voir en haut du fichier), sinon clé de
            // développement pour que `flutter build apk` local marche sans la clé.
            signingConfig = if (cheminProprietesCle != null) {
                signingConfigs.getByName("publication")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
