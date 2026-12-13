package io.github.zerma1.bibliotheque_perso

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Mise à jour Android : ouverture de l'installateur sur l'APK téléchargé
        // (canal bibliotheque_perso/installation_apk, voir InstallationApk.kt).
        InstallationApk.enregistrer(flutterEngine.dartExecutor.binaryMessenger, this)
        // Réglage « Télécharger seulement en Wi-Fi » : type du réseau actif
        // (canal bibliotheque_perso/reseau, voir EtatReseau.kt).
        EtatReseau.enregistrer(flutterEngine.dartExecutor.binaryMessenger, this)
        // Téléchargements en arrière-plan : service de premier plan et notification
        // (canal bibliotheque_perso/notification_telechargement, voir
        // NotificationTelechargement.kt).
        NotificationTelechargement.enregistrer(flutterEngine.dartExecutor.binaryMessenger, this)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        // Réponse à la demande POST_NOTIFICATIONS ; les autres codes vont aux plugins.
        if (!NotificationTelechargement.recevoirResultatPermission(requestCode, grantResults)) {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    override fun onDestroy() {
        // Le moteur Flutter de l'activité (et donc les téléchargements) disparaît avec elle :
        // le service de premier plan et sa notification ne doivent pas lui survivre (arrêt
        // différé si le service est en train de démarrer : voir arreterService).
        NotificationTelechargement.arreterService(this)
        // Gestionnaire du canal oublié ; une demande de permission en attente reçoit false.
        NotificationTelechargement.liberer(this)
        super.onDestroy()
    }
}
