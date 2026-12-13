package io.github.zerma1.bibliotheque_perso

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Canal `bibliotheque_perso/notification_telechargement` : service de premier plan pendant les
 * téléchargements (version 0.8.0). Il garde le processus, donc le moteur Flutter de
 * MainActivity, en vie quand l'application passe en arrière-plan, et affiche une notification
 * « Téléchargements » discrète (importance basse, sans son) avec la progression.
 *
 * Méthodes (contrat repris par lib/services/notification_telechargement.dart) :
 * - `demarrer` {titre: String, texte: String} -> Boolean (true) : démarre le service, ou met
 *   seulement la notification à jour s'il tourne déjà. Erreurs : `argument_invalide`,
 *   `demarrage_refuse` (Android 12+ : démarrage d'un service de premier plan refusé par le
 *   système, par exemple application en arrière-plan ; non fatal côté Dart),
 *   `demarrage_impossible` (autre refus du système).
 * - `mettreAJour` {titre, texte, fait: Int, total: Int} -> Boolean : notification mise à jour
 *   (barre de progression fait/total, indéterminée si total == 0). false si le service ne
 *   tourne pas (aucune notification orpheline n'est créée).
 * - `arreter` -> Boolean (true) : service arrêté, notification retirée.
 * - `notificationsPermises` -> Boolean : POST_NOTIFICATIONS accordée (toujours true avant
 *   Android 13, API < 33, où cette permission n'existe pas).
 * - `demanderPermissionNotifications` -> Boolean : demande POST_NOTIFICATIONS par l'activité
 *   et renvoie la réponse (true avant Android 13, API < 33, ou si déjà accordée ; false si
 *   l'activité se termine avant la réponse). Erreur `demande_en_cours` si une demande attend
 *   déjà la réponse de l'utilisateur.
 *
 * Sans POST_NOTIFICATIONS (Android 13+), le service tourne quand même : le système cache
 * seulement sa notification.
 */
class NotificationTelechargement(val activite: Activity) :
    MethodChannel.MethodCallHandler {

    companion object {
        const val NOM_CANAL = "bibliotheque_perso/notification_telechargement"

        /** Code de la demande de permission POST_NOTIFICATIONS (voir MainActivity). */
        const val CODE_DEMANDE_PERMISSION = 0xB1B2

        /** Gestionnaire actif (un seul moteur Flutter : celui de MainActivity). */
        private var gestionnaire: NotificationTelechargement? = null

        fun enregistrer(messager: BinaryMessenger, activite: Activity) {
            val nouveau = NotificationTelechargement(activite)
            gestionnaire = nouveau
            MethodChannel(messager, NOM_CANAL).setMethodCallHandler(nouveau)
        }

        /** Réponse de l'utilisateur, transmise par MainActivity.onRequestPermissionsResult. */
        fun recevoirResultatPermission(code: Int, resultats: IntArray): Boolean {
            if (code != CODE_DEMANDE_PERMISSION) return false
            val accordee =
                resultats.isNotEmpty() && resultats[0] == PackageManager.PERMISSION_GRANTED
            gestionnaire?.repondreDemande(accordee)
            return true
        }

        /**
         * Arrête le service s'il tourne (méthode `arreter`, fin de MainActivity : le moteur
         * Flutter, donc les téléchargements, disparaissent avec elle ; la notification ne doit
         * pas rester).
         *
         * Démarrage demandé mais onStartCommand pas encore appelé : surtout pas de
         * stopService, qui ferait planter l'application (« Context.startForegroundService()
         * did not then call Service.startForeground() »). L'arrêt est seulement noté
         * ([ServiceTelechargementPremierPlan.arretDemande]) : onStartCommand passe d'abord en
         * premier plan, comme Android l'exige, puis s'arrête aussitôt.
         */
        fun arreterService(contexte: Context) {
            val service = ServiceTelechargementPremierPlan
            if (service.demarrageDemande && !service.enCours) {
                service.arretDemande = true
                return
            }
            if (service.enCours) {
                // Tout de suite (et non dans onDestroy, appelé plus tard) : un `demarrer`
                // immédiatement après doit redemander un démarrage.
                service.enCours = false
                contexte.stopService(Intent(contexte, ServiceTelechargementPremierPlan::class.java))
            }
        }

        /**
         * Fin de MainActivity : le gestionnaire n'est plus utilisable et une demande de
         * permission en attente ne recevra jamais de réponse (réponse false).
         */
        fun liberer(activite: Activity) {
            val actuel = gestionnaire ?: return
            if (actuel.activite !== activite) return
            actuel.repondreDemande(false)
            gestionnaire = null
        }
    }

    /** Résultat Dart en attente de la réponse à la demande de permission. */
    private var demandeEnAttente: MethodChannel.Result? = null

    override fun onMethodCall(appel: MethodCall, resultat: MethodChannel.Result) {
        when (appel.method) {
            "demarrer" -> demarrer(appel, resultat)
            "mettreAJour" -> mettreAJour(appel, resultat)
            "arreter" -> {
                arreterService(activite)
                resultat.success(true)
            }
            "notificationsPermises" -> resultat.success(notificationsPermises(activite))
            "demanderPermissionNotifications" -> demanderPermission(resultat)
            else -> resultat.notImplemented()
        }
    }

    private fun demarrer(appel: MethodCall, resultat: MethodChannel.Result) {
        val titre = appel.argument<Any?>("titre") as? String
        val texte = appel.argument<Any?>("texte") as? String
        if (titre == null || texte == null) {
            resultat.error("argument_invalide", "Arguments « titre » et « texte » attendus.", null)
            return
        }
        val service = ServiceTelechargementPremierPlan
        // Un arrêt noté pendant un démarrage en cours est annulé : le service reste.
        service.arretDemande = false
        // Le service lit ce contenu au démarrage (onStartCommand).
        service.afficher(activite, titre, texte, 0, 0)
        if (service.enCours || service.demarrageDemande) {
            // Déjà en premier plan (ou en cours de démarrage) : pas de nouveau démarrage, qui
            // pourrait être refusé si l'application est en arrière-plan.
            resultat.success(true)
            return
        }
        val intention = Intent(activite, ServiceTelechargementPremierPlan::class.java)
        try {
            ContextCompat.startForegroundService(activite, intention)
            service.demarrageDemande = true
            // Nouvelle génération : le onDestroy d'une instance précédente (arrêt juste
            // avant) ne remet plus les repères à zéro.
            service.generation++
            resultat.success(true)
        } catch (e: IllegalStateException) {
            // Android 12+ : ForegroundServiceStartNotAllowedException (sous-classe de
            // IllegalStateException, API 31) ; Android 8-11 : démarrage d'un service refusé
            // en arrière-plan. Dans les deux cas, le côté Dart continue sans service.
            resultat.error("demarrage_refuse", "Service de premier plan refusé : ${e.message}", null)
        } catch (e: SecurityException) {
            resultat.error("demarrage_impossible", "Service refusé : ${e.message}", null)
        }
    }

    private fun mettreAJour(appel: MethodCall, resultat: MethodChannel.Result) {
        val titre = appel.argument<Any?>("titre") as? String
        val texte = appel.argument<Any?>("texte") as? String
        if (titre == null || texte == null) {
            resultat.error("argument_invalide", "Arguments « titre » et « texte » attendus.", null)
            return
        }
        val fait = (appel.argument<Any?>("fait") as? Number)?.toInt() ?: 0
        val total = (appel.argument<Any?>("total") as? Number)?.toInt() ?: 0
        if (!ServiceTelechargementPremierPlan.enCours &&
            !ServiceTelechargementPremierPlan.demarrageDemande
        ) {
            // Service arrêté : aucune notification orpheline.
            resultat.success(false)
            return
        }
        ServiceTelechargementPremierPlan.afficher(activite, titre, texte, fait, total)
        resultat.success(true)
    }

    private fun demanderPermission(resultat: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || notificationsPermises(activite)) {
            resultat.success(true)
            return
        }
        if (demandeEnAttente != null) {
            resultat.error("demande_en_cours", "Une demande de permission est déjà affichée.", null)
            return
        }
        demandeEnAttente = resultat
        ActivityCompat.requestPermissions(
            activite,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            CODE_DEMANDE_PERMISSION,
        )
    }

    private fun repondreDemande(accordee: Boolean) {
        val resultat = demandeEnAttente ?: return
        demandeEnAttente = null
        resultat.success(accordee)
    }
}

/**
 * POST_NOTIFICATIONS accordée (toujours vrai avant Android 13, API < 33, où cette permission
 * n'existe pas).
 */
fun notificationsPermises(contexte: Context): Boolean =
    Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
        ContextCompat.checkSelfPermission(contexte, Manifest.permission.POST_NOTIFICATIONS) ==
        PackageManager.PERMISSION_GRANTED

/**
 * Service de premier plan (type dataSync, manifeste) qui ne fait rien d'autre que maintenir
 * la notification : les téléchargements eux-mêmes restent dans le code Dart.
 *
 * LIMITE : Android 15+ (API 35) limite les services de premier plan de type dataSync à 6 h
 * cumulées par 24 h. Au-delà, le système appelle onTimeout et le service doit s'arrêter dans
 * les secondes qui suivent (sinon l'application est arrêtée) : il s'arrête alors, le processus
 * redevient un processus d'arrière-plan ordinaire et les téléchargements peuvent être
 * interrompus par le système. Un nouveau démarrage est refusé (`demarrage_refuse`) tant que
 * l'application n'est pas revenue au premier plan.
 */
class ServiceTelechargementPremierPlan : Service() {

    companion object {
        private const val ID_CANAL = "telechargements"
        private const val ID_NOTIFICATION = 0xB1B3
        private const val ETIQUETTE = "BibliothequePerso"

        // Repères partagés entre le canal et le service. Tous sont lus et écrits sur le fil
        // principal (appels du canal et cycle de vie du service) ; @Volatile par prudence.

        /**
         * Le service tourne en premier plan (de onStartCommand réussi jusqu'à `arreter` ou
         * onDestroy). Remis à false tout de suite par `arreter` (voir arreterService).
         */
        @Volatile
        var enCours = false

        /**
         * Démarrage demandé (startForegroundService) mais onStartCommand pas encore appelé :
         * les mises à jour reçues entre-temps sont gardées dans [contenu].
         */
        @Volatile
        var demarrageDemande = false

        /**
         * Arrêt demandé pendant [demarrageDemande] : onStartCommand passe en premier plan
         * (obligatoire) puis s'arrête aussitôt. Remis à false par `demarrer`.
         */
        @Volatile
        var arretDemande = false

        /**
         * Numéro du dernier démarrage demandé. Une instance ne remet les repères à zéro dans
         * onDestroy que si elle correspond au dernier démarrage : le onDestroy tardif d'une
         * instance arrêtée juste avant un nouveau `demarrer` ne doit pas effacer ce dernier.
         */
        @Volatile
        var generation = 0

        /** Dernier contenu demandé par Dart, repris par onStartCommand. */
        @Volatile
        private var contenu = Contenu("Téléchargements", "", 0, 0)

        private data class Contenu(val titre: String, val texte: String, val fait: Int, val total: Int)

        /** Retient le contenu à afficher (avant ou pendant le service). */
        fun retenir(titre: String, texte: String, fait: Int, total: Int) {
            contenu = Contenu(titre, texte, fait, total)
        }

        /** Crée le canal de notification « Téléchargements » (Android 8+, idempotent). */
        private fun creerCanal(contexte: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val gestionnaire = contexte.getSystemService(NotificationManager::class.java) ?: return
            val canal = NotificationChannel(
                ID_CANAL,
                "Téléchargements",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Progression des téléchargements de chapitres"
                setSound(null, null)
                enableVibration(false)
                setShowBadge(false)
            }
            gestionnaire.createNotificationChannel(canal)
        }

        private fun construire(
            contexte: Context,
            titre: String,
            texte: String,
            fait: Int,
            total: Int,
        ): Notification {
            creerCanal(contexte)
            val ouverture = contexte.packageManager
                .getLaunchIntentForPackage(contexte.packageName)
                ?.apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED)
                }
            val constructeur = NotificationCompat.Builder(contexte, ID_CANAL)
                .setSmallIcon(R.mipmap.ic_launcher_monochrome)
                .setContentTitle(titre)
                .setContentText(texte)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setSilent(true)
                .setPriority(NotificationCompat.PRIORITY_LOW)
                .setCategory(NotificationCompat.CATEGORY_PROGRESS)
                .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            if (ouverture != null) {
                constructeur.setContentIntent(
                    PendingIntent.getActivity(
                        contexte,
                        0,
                        ouverture,
                        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                    ),
                )
            }
            if (total > 0) {
                constructeur.setProgress(total, fait.coerceIn(0, total), false)
            } else {
                constructeur.setProgress(0, 0, true)
            }
            return constructeur.build()
        }

        /**
         * Remplace la notification du service (même identifiant). Sans POST_NOTIFICATIONS,
         * le système l'ignore sans erreur.
         */
        fun afficher(contexte: Context, titre: String, texte: String, fait: Int, total: Int) {
            retenir(titre, texte, fait, total)
            if (!enCours) return
            val gestionnaire =
                contexte.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    ?: return
            try {
                gestionnaire.notify(
                    ID_NOTIFICATION,
                    construire(contexte.applicationContext, titre, texte, fait, total),
                )
            } catch (e: SecurityException) {
                Log.w(ETIQUETTE, "Notification de téléchargement refusée : ${e.message}")
            }
        }
    }

    /** Démarrage ([generation]) auquel cette instance correspond ; -1 avant onStartCommand. */
    private var generationInstance = -1

    override fun onBind(intention: Intent?): IBinder? = null

    override fun onStartCommand(intention: Intent?, drapeaux: Int, idDemarrage: Int): Int {
        generationInstance = generation
        demarrageDemande = false
        // Contenu le plus récent : une mise à jour a pu arriver depuis « demarrer ».
        val actuel = contenu
        val notification = construire(this, actuel.titre, actuel.texte, actuel.fait, actuel.total)
        // Toujours appeler startForeground d'abord, même si un arrêt est déjà demandé : un
        // service lancé par startForegroundService puis arrêté sans startForeground fait
        // planter l'application.
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    ID_NOTIFICATION,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(ID_NOTIFICATION, notification)
            }
        } catch (e: IllegalStateException) {
            // Android 12+ : ForegroundServiceStartNotAllowedException (quota dataSync
            // d'Android 15 épuisé…). Le côté Dart continue sans service.
            refuser(e)
            return START_NOT_STICKY
        } catch (e: SecurityException) {
            // Permission de type absente (ne devrait pas arriver : déclarée au manifeste).
            refuser(e)
            return START_NOT_STICKY
        }
        if (arretDemande) {
            // `arreter` (ou fin de l'activité) pendant le démarrage : arrêt immédiat, une fois
            // l'obligation de premier plan remplie.
            arretDemande = false
            arreterPremierPlan()
            stopSelf()
            return START_NOT_STICKY
        }
        enCours = true
        // Pas de redémarrage automatique : sans le moteur Flutter de l'activité, il n'y a
        // rien à télécharger.
        return START_NOT_STICKY
    }

    /**
     * startForeground a levé une exception : le service s'arrête.
     *
     * Choix le plus sûr : startForeground a bien été appelé avant stopSelf. D'après le code
     * d'Android (ActiveServices.setServiceForegroundInnerLocked), l'attente « premier plan
     * exigé » du système est levée au début de cet appel, avant le contrôle qui refuse le
     * premier plan ; stopSelf ne déclenche donc plus le plantage « did not then call
     * Service.startForeground() ». Ne pas appeler stopSelf laisserait un service ordinaire
     * qu'Android arrête de toute façon en arrière-plan.
     * LIMITE : comportement lu dans le code d'Android, non reproduit sur un appareil (quota
     * dataSync d'Android 15 difficile à épuiser en test).
     */
    private fun refuser(e: RuntimeException) {
        Log.w(ETIQUETTE, "Service de premier plan refusé : ${e.message}")
        if (generationInstance == generation) {
            enCours = false
            arretDemande = false
        }
        stopSelf()
    }

    /** Android 15+ : quota dataSync atteint (voir LIMITE plus haut). */
    override fun onTimeout(idDemarrage: Int, typeService: Int) {
        Log.w(ETIQUETTE, "Durée maximale du service de premier plan atteinte : arrêt.")
        arreterPremierPlan()
        stopSelf()
    }

    /**
     * Filet de sécurité : avec stopWithTask="true" (manifeste), Android arrête lui-même le
     * service quand l'application est retirée des applications récentes, et cette méthode
     * n'est normalement pas appelée.
     */
    override fun onTaskRemoved(intentionRacine: Intent?) {
        arreterPremierPlan()
        stopSelf()
        super.onTaskRemoved(intentionRacine)
    }

    override fun onDestroy() {
        arreterPremierPlan()
        super.onDestroy()
    }

    /**
     * Retire la notification et quitte le premier plan. Les repères partagés ne sont remis à
     * zéro que si cette instance correspond au dernier démarrage demandé ([generation]).
     */
    private fun arreterPremierPlan() {
        if (generationInstance == generation) {
            enCours = false
            demarrageDemande = false
            arretDemande = false
        }
        // minSdk 24 : stopForeground(Int) toujours disponible.
        stopForeground(STOP_FOREGROUND_REMOVE)
    }
}
