package io.github.zerma1.bibliotheque_perso

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Canal `bibliotheque_perso/reseau` : indique le type du réseau actif, pour le réglage
 * « Télécharger seulement en Wi-Fi » (ticket #15). Lecture seule, aucune action sur le réseau.
 *
 * Méthode (contrat repris par lib/services/canal_reseau.dart) :
 * - `lireTypeReseau` -> String :
 *   - `aucun` : pas de réseau actif, ou réseau actif sans accès Internet ;
 *   - `non_facture` : réseau non facturé (Wi-Fi, Ethernet… ; NET_CAPABILITY_NOT_METERED) ;
 *   - `facture` : autre réseau (données mobiles, point d'accès facturé…).
 *
 * Exige ACCESS_NETWORK_STATE (manifeste). minSdk = 24 : activeNetwork et
 * getNetworkCapabilities (API 23) sont toujours disponibles, aucun repli nécessaire.
 */
class EtatReseau(private val contexte: Context) : MethodChannel.MethodCallHandler {

    companion object {
        const val NOM_CANAL = "bibliotheque_perso/reseau"

        const val AUCUN = "aucun"
        const val NON_FACTURE = "non_facture"
        const val FACTURE = "facture"

        fun enregistrer(messager: BinaryMessenger, contexte: Context) {
            MethodChannel(messager, NOM_CANAL)
                .setMethodCallHandler(EtatReseau(contexte.applicationContext))
        }
    }

    override fun onMethodCall(appel: MethodCall, resultat: MethodChannel.Result) {
        when (appel.method) {
            "lireTypeReseau" -> {
                try {
                    resultat.success(lireTypeReseau())
                } catch (e: SecurityException) {
                    // Permission ACCESS_NETWORK_STATE absente : le côté Dart traite
                    // l'erreur comme un type de réseau inconnu.
                    resultat.error("permission_absente", "ACCESS_NETWORK_STATE : ${e.message}", null)
                }
            }
            else -> resultat.notImplemented()
        }
    }

    private fun lireTypeReseau(): String {
        val gestionnaire =
            contexte.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                ?: return AUCUN
        val reseau = gestionnaire.activeNetwork ?: return AUCUN
        val capacites = gestionnaire.getNetworkCapabilities(reseau) ?: return AUCUN
        if (!capacites.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)) return AUCUN
        return if (capacites.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)) {
            NON_FACTURE
        } else {
            FACTURE
        }
    }
}
