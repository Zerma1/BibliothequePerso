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
    }
}
