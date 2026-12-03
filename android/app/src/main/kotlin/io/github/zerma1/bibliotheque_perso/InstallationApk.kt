package io.github.zerma1.bibliotheque_perso

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

/**
 * Fournisseur de fichiers dédié aux APK de mise à jour (déclaré dans AndroidManifest.xml,
 * chemins dans res/xml/fichiers_mise_a_jour.xml). Sous-classe vide de FileProvider : un nom de
 * classe propre évite tout conflit de fusion de manifeste avec un plugin qui déclarerait
 * lui-même `androidx.core.content.FileProvider` (recommandation de la documentation de
 * FileProvider).
 */
class FournisseurFichiersMiseAJour : FileProvider()

/**
 * Canal `bibliotheque_perso/installation_apk` : ouvre l'installateur d'Android sur un APK
 * téléchargé par l'application (mise à jour). L'utilisateur confirme toujours lui-même
 * l'installation : aucune installation silencieuse.
 *
 * Méthodes (contrat détaillé : rapport de l'intégrateur, repris par lib/services/) :
 * - `peutInstaller` -> Boolean : l'application a le droit de demander une installation ;
 * - `ouvrirReglageSourcesInconnues` -> Boolean : réglage « Installer des applications
 *   inconnues » de cette application ouvert ;
 * - `installerApk` {chemin: String} -> Boolean (true) ou erreur `argument_invalide`,
 *   `hors_cache`, `fichier_absent`, `lancement_impossible`.
 */
class InstallationApk(private val activite: Activity) : MethodChannel.MethodCallHandler {

    companion object {
        const val NOM_CANAL = "bibliotheque_perso/installation_apk"

        /** Sous-dossier du cache de l'application où les APK doivent se trouver. */
        const val SOUS_DOSSIER = "mises_a_jour"

        /** Suffixe de l'autorité du fournisseur (`${applicationId}` + suffixe, manifeste). */
        const val SUFFIXE_AUTORITE = ".fichiers_mise_a_jour"

        const val TYPE_APK = "application/vnd.android.package-archive"

        fun enregistrer(messager: BinaryMessenger, activite: Activity) {
            MethodChannel(messager, NOM_CANAL).setMethodCallHandler(InstallationApk(activite))
        }
    }

    override fun onMethodCall(appel: MethodCall, resultat: MethodChannel.Result) {
        when (appel.method) {
            "peutInstaller" -> resultat.success(peutInstaller())
            "ouvrirReglageSourcesInconnues" -> resultat.success(ouvrirReglageSourcesInconnues())
            "installerApk" -> installerApk(appel.argument<Any?>("chemin"), resultat)
            else -> resultat.notImplemented()
        }
    }

    /**
     * Android 8 (API 26) et plus : autorisation « Installer des applications inconnues »
     * accordée à cette application (exige REQUEST_INSTALL_PACKAGES dans le manifeste, sinon
     * toujours false). En dessous : pas d'autorisation par application, réponse true (le
     * réglage global « Sources inconnues » est alors demandé par l'installateur lui-même).
     */
    private fun peutInstaller(): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            activite.packageManager.canRequestPackageInstalls()
        } else {
            true
        }

    /**
     * Ouvre la page de réglage de cette application pour les sources inconnues (API 26+).
     * Renvoie false sous Android 8 (réglage par application inexistant) ou si aucune activité
     * ne répond à l'intention.
     */
    private fun ouvrirReglageSourcesInconnues(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val intention = Intent(
            Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
            Uri.parse("package:${activite.packageName}"),
        )
        return try {
            activite.startActivity(intention)
            true
        } catch (e: ActivityNotFoundException) {
            false
        } catch (e: SecurityException) {
            false
        }
    }

    private fun installerApk(argument: Any?, resultat: MethodChannel.Result) {
        val chemin = argument as? String
        if (chemin.isNullOrBlank()) {
            resultat.error("argument_invalide", "Argument « chemin » absent ou vide.", null)
            return
        }

        // Sécurité : seul un .apk rangé sous <cache>/mises_a_jour/ est accepté. Chemins
        // canoniques : « .. » et liens symboliques sont résolus avant la comparaison.
        val fichier: File
        val dossierAutorise: File
        try {
            fichier = File(chemin).canonicalFile
            dossierAutorise = File(activite.cacheDir, SOUS_DOSSIER).canonicalFile
        } catch (e: IOException) {
            resultat.error("hors_cache", "Chemin illisible : $chemin", null)
            return
        }
        val dansDossier = fichier.path.startsWith(dossierAutorise.path + File.separator)
        if (!dansDossier || !fichier.name.endsWith(".apk", ignoreCase = true)) {
            resultat.error(
                "hors_cache",
                "Le fichier doit être un .apk dans ${dossierAutorise.path} : $chemin",
                null,
            )
            return
        }
        if (!fichier.isFile) {
            resultat.error("fichier_absent", "Fichier introuvable : ${fichier.path}", null)
            return
        }

        val uri: Uri = try {
            FileProvider.getUriForFile(
                activite,
                activite.packageName + SUFFIXE_AUTORITE,
                fichier,
            )
        } catch (e: IllegalArgumentException) {
            // Chemin non couvert par res/xml/fichiers_mise_a_jour.xml.
            resultat.error("hors_cache", "Fichier non partageable : ${e.message}", null)
            return
        }

        val intention = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, TYPE_APK)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            activite.startActivity(intention)
            resultat.success(true)
        } catch (e: ActivityNotFoundException) {
            resultat.error("lancement_impossible", "Aucun installateur disponible : ${e.message}", null)
        } catch (e: SecurityException) {
            resultat.error("lancement_impossible", "Lancement refusé : ${e.message}", null)
        }
    }
}
