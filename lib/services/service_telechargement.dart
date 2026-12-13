/// Téléchargement des chapitres pour la lecture hors-ligne (PLAYBOOK.md
/// sections 5 et 7) et application des règles de conservation du client.
library;

// Les paramètres nommés ne peuvent pas être privés en Dart : on garde des
// champs privés initialisés dans la liste d'initialisation.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:io' show FileStat, FileSystemEntityType, Platform;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as chemins;

import '../donnees/depot_chapitres.dart';
import '../donnees/depot_listes.dart';
import '../donnees/depot_parametres.dart';
import '../donnees/depot_sources.dart';
import '../donnees/depot_telechargements.dart';
import '../donnees/depot_titres.dart';
import '../donnees/depot_titres_sources.dart';
import '../donnees/constantes_donnees.dart' show nomFichierEmplacements;
import '../donnees/erreur_stockage.dart';
import '../donnees/fichier_emplacements.dart';
import '../donnees/journal_fichier.dart';
import '../donnees/stockage_telechargements.dart';
import '../modeles/chapitre.dart';
import '../modeles/constantes.dart';
import '../modeles/contenu_chapitre.dart';
import '../modeles/journal.dart';
import '../modeles/source.dart';
import '../modeles/telechargement.dart';
import '../modeles/titre.dart';
import '../sources/client_http_poli.dart';
import '../sources/constantes_sources.dart';
import '../sources/erreur_source.dart';
import '../sources/fabrique_sources.dart';
import '../sources/signalement_mangadex.dart';
import '../sources/source_mangadex.dart';
import '../sources/source_site.dart';
import 'canal_reseau.dart';
import 'constantes_services.dart';
import 'dossier_chapitres.dart';
import 'erreur_service.dart';
import 'extension_image.dart';
import 'limite_taille_chapitres.dart';
import 'notification_telechargement.dart';
import 'politique_telechargement.dart';
import 'service_bibliotheque.dart';
import 'service_parametres.dart';
import 'verrou_telechargement.dart';

// Le changement du dossier des chapitres a besoin de la pause et du verrou
// de la file, qui restent privés : `ServiceDossierChapitres` est donc dans
// la même bibliothèque. Sans nouveau membre public ici, les faux
// `ServiceTelechargement` des tests de l'interface restent valables.
part 'service_dossier_chapitres.dart';
// Même raison pour les enregistrements faits depuis le navigateur intégré :
// ils consultent la pause et le changement de dossier, et ce dernier compte
// les enregistrements en cours. Extension plutôt que nouveaux membres
// publics, pour la même compatibilité avec les faux services.
part 'enregistrements_web_telechargement.dart';

/// Chapitre avec son titre et sa source, tels qu'il faut les passer au
/// stockage (la langue vide est remplacée par la langue de la source pour que
/// le nom de l'archive soit toujours le même).
class _ContexteChapitre {
  const _ContexteChapitre(this.chapitre, this.titre, this.source);

  final Chapitre chapitre;
  final Titre titre;
  final Source source;
}

/// Place occupée par les archives connues de la base, mesurée pour la
/// limite de taille du dossier des chapitres (ticket #22).
class _Occupation {
  const _Occupation({
    required this.telecharges,
    required this.taillesParChapitre,
    required this.datesParChapitre,
    required this.occupe,
    required this.estimation,
  });

  /// Chapitres téléchargés (fichiers importés compris), tels que lus en
  /// base.
  final List<Chapitre> telecharges;

  /// Taille mesurée de l'archive de chaque chapitre, en octets.
  final Map<int, int> taillesParChapitre;

  /// Date d'écriture de l'archive de chaque chapitre, si connue.
  final Map<int, DateTime?> datesParChapitre;

  /// Total occupé, en octets.
  final int occupe;

  /// Taille estimée d'un chapitre à venir
  /// (`LimiteTailleChapitres.estimerTailleChapitre`).
  final int estimation;
}

/// Raison d'un refus faute de place (limite de taille, ticket #22) : chacune
/// a son message pour l'onglet Téléchargements.
enum _MotifRefus {
  /// Titre non favori : attend que de la place se libère.
  nonPrioritaire,

  /// Demande manuelle d'un titre non favori : seule la sortie d'un chapitre
  /// de favori fait de la place.
  demandeManuelle,

  /// Favori, mais pas assez de chapitres de titres seulement suivis à
  /// supprimer.
  favoriSansPlace,

  /// Favori dans la tâche de fond Android, qui ne supprime jamais rien.
  tacheDeFond,
}

/// Décision de « Télécharger seulement en Wi-Fi » avant un chapitre.
enum _DecisionReseau {
  /// Réseau permis (ou réglage sans effet) : le chapitre peut commencer.
  permis,

  /// Réseau refusé et chapitres en attente : la file attend le Wi-Fi.
  attendreWifi,

  /// Réseau refusé, mais aucun chapitre en attente : rien à faire.
  fileVide,
}

/// Signal interne : le téléchargement a été annulé (ligne de file
/// supprimée) pendant son exécution.
class _Annulation implements Exception {
  const _Annulation();
}

/// Signal interne : le verrou de la file a été repris par un autre isolat
/// pendant le téléchargement d'un chapitre.
class _VerrouPerdu implements Exception {
  const _VerrouPerdu();
}

/// File de téléchargement persistante, lecture des archives et règles de
/// conservation (favoris / suivis).
///
/// Jusqu'à N chapitres sont téléchargés en même temps (réglage du client,
/// `ServiceParametres.chargerTelechargementsSimultanes`, 1 à 32). Le rythme
/// des requêtes reste celui de `ClientHttpPoli` : 1 s entre deux requêtes
/// vers un même domaine, créneau partagé par tous les chapitres en cours.
/// Plusieurs chapitres d'un même site avancent donc en alternance, sans
/// jamais solliciter ce site plus vite qu'avec un seul chapitre ; le gain
/// vient des chapitres de sites différents.
class ServiceTelechargement {
  /// Crée le service.
  ///
  /// [plafondTelechargementsSimultanes] : nombre maximal de chapitres en
  /// même temps quel que soit le réglage du client (tâche de fond Android :
  /// [telechargementsSimultanesTacheDeFond]). `null` : plafond déduit de
  /// l'isolat (voir [_plafondEffectif]).
  ///
  /// [estTacheDeFond] : `true` pour le service de la tâche de fond Android
  /// (autre isolat, qui ne voit pas les chapitres ouverts dans le lecteur) ;
  /// `null` : déduit du journal de l'isolat, comme [_plafondEffectif]. Dans
  /// la tâche de fond, la limite de taille ne supprime jamais rien.
  ///
  /// [canalReseau] : type du réseau actif, pour « Télécharger seulement en
  /// Wi-Fi » (ticket #15). `null` hors Android : le réglage est alors sans
  /// effet. [intervalleSurveillanceReseau] : écart entre deux relectures du
  /// réseau pendant l'attente du Wi-Fi (réduit dans les tests).
  ///
  /// [notificationTelechargement] : notification de l'avancement (service
  /// de premier plan Android, 0.8.0). `null` hors Android et dans la tâche
  /// de fond : aucune notification. Depuis la 0.8.1, elle ne démarre que si
  /// le client autorise le téléchargement en arrière-plan
  /// ([telechargementArrierePlanAutorise]). [intervalleNotification] : écart
  /// minimal entre deux mises à jour de la notification (réglable dans les
  /// tests).
  ServiceTelechargement({
    required DepotTelechargements depotTelechargements,
    required DepotChapitres depotChapitres,
    required DepotTitres depotTitres,
    required DepotListes depotListes,
    required DepotSources depotSources,
    required StockageTelechargements stockage,
    required FabriqueSources fabriqueSources,
    required ClientHttpPoli client,
    required ServiceParametres serviceParametres,
    SignalementMangaDex? signalement,
    String? identifiantVerrou,
    Duration dureeVerrou = dureeVerrouParDefaut,
    DateTime Function()? horloge,
    DepotTitresSources? depotTitresSources,
    DepotParametres? depotParametres,
    int? plafondTelechargementsSimultanes,
    bool? estTacheDeFond,
    CanalReseau? canalReseau,
    Duration intervalleSurveillanceReseau = intervalleVerificationReseau,
    NotificationTelechargement? notificationTelechargement,
    Duration intervalleNotification = intervalleMiseAJourNotification,
  }) : _notification = notificationTelechargement,
       _intervalleNotification = intervalleNotification,
       _plafondSimultanes = plafondTelechargementsSimultanes,
       _estTacheDeFondImpose = estTacheDeFond,
       _canalReseau = canalReseau,
       _intervalleSurveillanceReseau = intervalleSurveillanceReseau,
       _depotTitresSources = depotTitresSources,
       _depotParametres = depotParametres,
       _accesDossier = AccesDossierChapitres.accessible(
         stockage.dossierRacine,
         estPersonnalise: stockage.estPersonnalise,
       ),
       _identifiantVerrou = identifiantVerrou ?? _genererIdentifiant(),
       _dureeVerrou = dureeVerrou,
       _horloge = horloge ?? DateTime.now,
       _depotTelechargements = depotTelechargements,
       _depotChapitres = depotChapitres,
       _depotTitres = depotTitres,
       _depotListes = depotListes,
       _depotSources = depotSources,
       _stockage = stockage,
       _fabriqueSources = fabriqueSources,
       _client = client,
       _serviceParametres = serviceParametres,
       _signalement = signalement ?? SignalementMangaDex(client);

  final DepotTelechargements _depotTelechargements;
  final DepotChapitres _depotChapitres;
  final DepotTitres _depotTitres;
  final DepotListes _depotListes;
  final DepotSources _depotSources;
  final StockageTelechargements _stockage;
  final FabriqueSources _fabriqueSources;
  final ClientHttpPoli _client;
  final ServiceParametres _serviceParametres;
  final SignalementMangaDex _signalement;

  /// Sites de chaque titre (étape 8). Facultatif pour ne pas casser les
  /// appelants existants : sans lui, tous les chapitres sont considérés
  /// comme venant d'un site lié, et seul le site principal est connu.
  final DepotTitresSources? _depotTitresSources;

  /// Paramètres bruts, pour savoir si un déplacement des archives est resté
  /// inachevé ([ServiceParametres.cleDeplacementDossierEnCours]).
  /// Facultatif pour ne pas casser les appelants existants : sans lui, ce
  /// contrôle n'est pas fait.
  final DepotParametres? _depotParametres;

  /// Dernier état connu du dossier des chapitres (bandeau de l'interface,
  /// via `ServiceDossierChapitres.accesDossier`).
  AccesDossierChapitres _accesDossier;

  /// File en pause : aucun chapitre n'est commencé (celui en cours se
  /// termine). Posée par le changement du dossier des chapitres.
  // LIMITE : en mémoire, propre à cet isolat ; la tâche de fond Android est
  // tenue à l'écart pendant un déplacement par le verrou de la file.
  bool _enPause = false;

  /// `true` une fois le dossier des chapitres changé pendant cette session :
  /// le nouveau dossier ne s'applique qu'au prochain démarrage, et d'ici là
  /// la file reste en pause et le contrôle des archives manquantes ne fait
  /// rien (il comparerait la base à l'ancien dossier).
  bool _dossierChange = false;

  /// `true` si, en plus, les archives ont été déplacées : l'ancien dossier
  /// ne les contient plus, lecture et suppression sont refusées jusqu'au
  /// redémarrage (elles chercheraient au mauvais endroit).
  bool _archivesDeplacees = false;

  /// `true` pendant un changement du dossier des chapitres demandé dans
  /// cette session (`ServiceDossierChapitres.changerDossierChapitres`) :
  /// aucune archive n'est supprimée pendant ce temps (elle peut être en
  /// cours de copie vers le nouveau dossier).
  bool _changementDossierEnCours = false;

  final String _identifiantVerrou;
  final Duration _dureeVerrou;
  final DateTime Function() _horloge;

  final StreamController<void> _changements =
      StreamController<void>.broadcast();

  /// Plafond des téléchargements simultanés imposé à la construction (voir
  /// le constructeur), ou `null`.
  final int? _plafondSimultanes;

  /// Traitement de la file en cours, partagé si on le redemande.
  Future<void>? _traitement;

  /// `true` si [lancerTraitement] a été appelé pendant un traitement après
  /// sa dernière recherche d'un chapitre en attente : le traitement refait
  /// alors un passage avant de se terminer. Sans lui, un chapitre mis en
  /// file pendant la fin d'un traitement (file vue vide, suppressions
  /// échues, libération du verrou) attendrait la relance suivante.
  bool _relanceDemandee = false;

  /// Enregistrements de chapitres en cours depuis le navigateur intégré
  /// (`executerEnregistrementWeb`) : un changement du dossier des chapitres
  /// avec déplacement est refusé tant qu'il y en a un, comme pendant un
  /// téléchargement.
  int _enregistrementsWebEnCours = 0;

  /// Réveil de la boucle de la file pendant qu'elle attend la fin d'un
  /// chapitre : complété par [lancerTraitement] (chapitre ajouté, réglage du
  /// nombre de téléchargements simultanés changé) pour qu'un emplacement
  /// libre soit rempli sans attendre la fin des chapitres en cours.
  Completer<void>? _reveil;

  /// `true` dès que le verrou de la file a été repris par l'autre isolat
  /// pendant le traitement en cours : tous les chapitres en cours
  /// s'arrêtent à leur page suivante (et pas seulement celui qui l'a vu), et
  /// aucun autre n'est commencé. Remis à `false` au début de chaque
  /// traitement.
  bool _verrouPerdu = false;

  /// Nouvel essai prévu quand le verrou était tenu par un autre isolat.
  Timer? _relance;

  /// Date du dernier renouvellement du verrou par ce service.
  DateTime? _dernierRenouvellement;

  /// Chapitres ouverts dans le lecteur, avec le nombre d'ouvertures (deux
  /// écrans peuvent ouvrir le même chapitre).
  final Map<int, int> _chapitresProteges = <int, int>{};

  /// Chapitres demandés à la main pendant cette session : les règles ne les
  /// retirent pas de la file.
  // LIMITE : en mémoire seulement (le modèle Telechargement ne distingue pas
  // une demande manuelle) ; après un redémarrage, une demande manuelle en
  // attente sur un chapitre que les règles ne veulent pas peut être retirée
  // de la file à la prochaine application des règles de ce titre.
  final Set<int> _demandesManuelles = <int>{};

  /// Valeur du réglage « Archive complète » lors du dernier
  /// [appliquerReglesATous] de cette session (`null` avant le premier) :
  /// sert à reconnaître une désactivation.
  // LIMITE : en mémoire ; une désactivation suivie d'un arrêt de
  // l'application avant l'application des règles n'est pas reconnue au
  // démarrage suivant (les téléchargements en trop restent alors en file).
  bool? _archiveCompleteAppliquee;

  /// Lignes « en attente » des titres favoris, dans l'ordre de la file, à
  /// réserver avant toutes les autres (décision du client du 2026-12-06 :
  /// les favoris sont prioritaires sur les titres seulement suivis).
  /// `null` : à relire (début d'un passage, nouvelle demande de
  /// traitement).
  List<int>? _lignesFavorisEnAttente;

  /// Taille et date d'écriture déjà mesurées, par nom d'archive : une
  /// archive écrite ne change plus. Entrée retirée quand l'archive est
  /// supprimée ou réécrite.
  final Map<String, (int, DateTime?)> _mesuresArchives =
      <String, (int, DateTime?)>{};

  /// Dernière mesure de la place occupée, réutilisée tant que rien n'a été
  /// écrit ni supprimé (une file de centaines de chapitres refusés faute de
  /// place ne relit pas toute la base à chaque ligne).
  _Occupation? _occupationEnCache;

  /// `true` après le refus faute de place d'un chapitre non prioritaire,
  /// tant que la place occupée n'a pas changé : les autres chapitres non
  /// prioritaires restent en attente sans être réservés (ils seraient
  /// refusés de même), seuls les favoris sont encore essayés. Remis à
  /// `false` avec [_occupationEnCache] ([_oublierOccupation]).
  bool _refusNonPrioritaire = false;

  /// Chapitres refusés faute de place pendant le passage en cours de la
  /// file : un seul bilan dans le journal et un seul signal à l'interface
  /// en fin de passage.
  int _refusDuPassage = 0;

  /// Voir le paramètre `estTacheDeFond` du constructeur.
  final bool? _estTacheDeFondImpose;

  /// Type du réseau actif (Android, Windows et Linux), ou `null` :
  /// « Télécharger seulement en
  /// Wi-Fi » est alors sans effet.
  final CanalReseau? _canalReseau;

  /// Écart entre deux relectures du réseau pendant l'attente du Wi-Fi.
  final Duration _intervalleSurveillanceReseau;

  /// `true` quand la file attend un réseau non facturé (voir
  /// [enAttenteWifi]).
  bool _enAttenteWifi = false;

  /// Relecture périodique du réseau pendant l'attente du Wi-Fi, application
  /// au premier plan seulement. Annulée dès que la file repart ou à la
  /// fermeture du service.
  Timer? _surveillanceReseau;

  /// Relecture du réseau en cours ([reprendreSiReseauPermis]), partagée si
  /// on la redemande (minuteur et retour au premier plan en même temps).
  Future<void>? _repriseReseau;

  /// `true` si [reprendreSiReseauPermis] a été redemandé pendant une
  /// relecture en cours : elle est refaite juste après, avec le réglage et
  /// le réseau du moment.
  bool _repriseReseauRedemandee = false;

  /// Dernier type de réseau noté dans le journal : seuls les changements
  /// sont notés (le réseau est relu avant chaque chapitre).
  TypeReseau? _dernierTypeReseauJournalise;

  /// Notification de l'avancement (Android), ou `null`.
  final NotificationTelechargement? _notification;

  /// Écart minimal entre deux mises à jour de la notification.
  final Duration _intervalleNotification;

  /// Appels à la notification, faits l'un après l'autre (démarrer, mettre à
  /// jour, arrêter restent dans l'ordre) et jamais attendus par la file :
  /// une notification lente ou en échec ne retarde aucun téléchargement.
  Future<void> _fileNotification = Future<void>.value();

  /// `true` entre le premier chapitre commencé d'un traitement et la fin de
  /// ce traitement (notification demandée).
  bool _notificationDemarree = false;

  /// `true` si le côté natif a accepté d'afficher la notification : les
  /// mises à jour ne sont envoyées que dans ce cas.
  bool _notificationAffichee = false;

  /// Chapitres traités (terminés, en échec ou annulés) depuis le début de
  /// la notification.
  int _chapitresTraitesNotification = 0;

  /// Nom du titre du dernier chapitre traité, montré dans la notification.
  String? _dernierTitreNotification;

  /// Horloge monotone de la limite d'une mise à jour par
  /// [_intervalleNotification] (indépendante de l'horloge injectée du
  /// verrou, souvent figée dans les tests).
  final Stopwatch _chronoNotification = Stopwatch()..start();

  /// Moment ([_chronoNotification]) du dernier envoi à la notification.
  Duration? _dernierEnvoiNotification;

  /// Mise à jour retardée par la limite de fréquence : elle enverra l'état
  /// du moment où elle part.
  Timer? _miseAJourNotificationDifferee;

  /// Réglage « Télécharger automatiquement en arrière-plan » lu pour le
  /// traitement en cours (`null` : pas encore lu). Lu une fois par
  /// traitement, au premier chapitre commencé, puis remplacé par
  /// [appliquerReglageArrierePlan] : pas de lecture en base par chapitre.
  bool? _arrierePlanDuTraitement;

  /// `true` entre le premier chapitre commencé d'un traitement et la fin de
  /// ce traitement, notification autorisée ou non : sert à
  /// [appliquerReglageArrierePlan] pour savoir si une file télécharge.
  bool _chapitreCommenceDuTraitement = false;

  /// Nom du titre de chaque ligne de file en cours de téléchargement, pour
  /// la notification.
  final Map<int, String> _nomsTitresEnCours = <int, String>{};

  /// Oublie la dernière mesure de la place occupée (archive écrite ou
  /// supprimée, nouvelle demande de traitement) : la prochaine décision de
  /// la limite remesure, et les chapitres non prioritaires peuvent de
  /// nouveau être essayés.
  void _oublierOccupation() {
    _occupationEnCache = null;
    _refusNonPrioritaire = false;
  }

  /// `true` dans la tâche de fond Android : paramètre du constructeur, sinon
  /// journal de l'isolat (même repère que [_plafondEffectif]).
  bool _estTacheDeFond() {
    final impose = _estTacheDeFondImpose;
    if (impose != null) return impose;
    final journal = Journal.actuel;
    return journal is JournalFichier && journal.nomIsolat == nomIsolatFond;
  }

  /// Nombre d'échecs par chapitre pendant cette session.
  // LIMITE : en mémoire ; sur Android, chaque passage de la tâche de fond
  // repart de zéro, soit au plus une relance par passage (quelques par jour).
  final Map<int, int> _echecs = <int, int>{};

  /// Durée de validité du verrou de la file s'il n'est pas renouvelé.
  ///
  /// Bien plus longue qu'une page (20 s d'attente maximale par requête dans
  /// `ClientHttpPoli`, le verrou est renouvelé entre les pages), mais assez
  /// courte pour qu'une application tuée ne bloque pas la file longtemps.
  static const Duration dureeVerrouParDefaut = Duration(minutes: 3);

  /// Prévient l'interface à chaque changement de la file (ajout,
  /// progression, fin, suppression).
  Stream<void> get changements => _changements.stream;

  /// `true` pendant que la file est traitée.
  bool get estEnCours => _traitement != null;

  /// `true` quand des chapitres attendent un réseau non facturé
  /// (« Télécharger seulement en Wi-Fi » activé, données mobiles ou pas de
  /// réseau). Chaque changement est annoncé par [changements].
  bool get enAttenteWifi => _enAttenteWifi;

  /// Identifiant de ce service dans le verrou partagé de la file.
  String get identifiantVerrou => _identifiantVerrou;

  void _signaler() {
    if (!_changements.isClosed) {
      _changements.add(null);
    }
  }

  static String _genererIdentifiant() {
    Random generateur;
    try {
      generateur = Random.secure();
    } on UnsupportedError {
      generateur = Random();
    }
    final aleatoire = List<String>.generate(
      nombreBlocsIdentifiantVerrou,
      (_) => generateur
          .nextInt(borneBlocIdentifiantVerrou)
          .toRadixString(baseBlocIdentifiantVerrou)
          .padLeft(largeurBlocIdentifiantVerrou, '0'),
    ).join();
    return '${DateTime.now().microsecondsSinceEpoch}-$aleatoire';
  }

  // ------------------------------------------------------------ Démarrage

  /// À appeler au démarrage : contrôle que chaque chapitre marqué téléchargé
  /// a bien son archive ([reparerArchivesManquantes]), applique les règles
  /// (ce qui reprend aussi les anciens chapitres gardés et supprime les
  /// archives dont la suppression prévue est échue) puis traite la file.
  ///
  /// La reprise des téléchargements interrompus (statut « en cours » remis
  /// en attente, archives partielles effacées) se fait au début de chaque
  /// traitement, une fois le verrou de la file obtenu, et seulement pour les
  /// éléments anciens : la faire ici sans verrou effacerait le `.zip.part`
  /// que la tâche de fond Android est peut-être en train d'écrire.
  Future<void> demarrer() async {
    try {
      await reparerArchivesManquantes();
    } catch (erreur, pile) {
      // Le contrôle sera refait au prochain démarrage ; il ne doit pas
      // empêcher la file de tourner.
      Journal.actuel.erreur(
        CategorieJournal.stockage,
        'Contrôle des archives impossible',
        erreur: erreur,
        pile: pile,
      );
    }
    await appliquerReglesATous();
  }

  /// Remet à « non téléchargé » les chapitres marqués téléchargés dont
  /// l'archive n'est plus sur le disque (fichier effacé à la main, chemin
  /// enregistré invalide) et renvoie leur nombre.
  ///
  /// Rien n'est modifié si le dossier des chapitres est inaccessible (NAS
  /// éteint, lecteur réseau déconnecté, support démonté), s'il le devient
  /// pendant le contrôle, si le dossier a été changé pendant cette session
  /// ou si un déplacement des archives est resté inachevé : un dossier
  /// injoignable n'est pas une archive manquante.
  ///
  /// Sans cela, le lecteur proposerait une lecture hors-ligne impossible et
  /// les règles ne retéléchargeraient jamais ces chapitres. Aucun réseau :
  /// une vérification d'existence de fichier par chapitre.
  Future<int> reparerArchivesManquantes() async {
    // Dossier changé pendant cette session : la base serait comparée à
    // l'ancien dossier, qui ne contient plus (ou plus pour longtemps) les
    // archives.
    if (_dossierChange) return 0;
    // Déplacement inachevé : une partie des archives est dans le nouveau
    // dossier ; elles seraient vues comme perdues ici.
    if (await _deplacementInacheve()) return 0;
    // Dossier racine injoignable : support amovible démonté, NAS éteint,
    // partage réseau déconnecté. Toutes les archives sembleraient perdues
    // alors qu'elles reviendront avec le support : on ne touche à rien
    // (sinon tous les chapitres seraient retéléchargés). Pour un dossier
    // choisi par le client, le fichier repère doit aussi être présent (un
    // point de montage vide n'est pas le NAS).
    if (!await _stockage.estDossierRacineAccessible()) {
      await _actualiserAcces();
      return 0;
    }
    final telecharges = await _depotChapitres.chargerChapitresTelecharges();
    // Dossier choisi par le client (lecteur réseau, NAS) : un partage
    // instable peut répondre « fichier absent » par moments. Les chapitres
    // manquants d'affilée y sont donc mis en attente, et écrits seulement
    // quand une archive présente plus loin prouve que le partage répond ; une
    // trop longue suite de manquants arrête tout sans rien écrire.
    final personnalise = _stockage.estPersonnalise;
    final enAttente = <int>[];
    var nombre = 0;
    // `false` si le contrôle a été interrompu (dossier perdu, trop de
    // manquants d'affilée) : les chapitres en attente ne sont pas écrits.
    var termine = true;
    for (final chapitre in telecharges) {
      final id = chapitre.id;
      if (id == null) continue;
      // Fichier importé (livre du client) : il ne se retélécharge pas ; le
      // marquer manquant le ferait passer pour un téléchargement à refaire.
      if (_estChapitreImporte(chapitre)) continue;
      try {
        final contexte = await _chargerContexte(id);
        if (contexte == null) continue;
        var existe = await _archivePresente(contexte);
        if (existe == null) {
          termine = false;
          break;
        }
        // Nouveau contrôle juste avant d'écrire : pour le dossier par défaut,
        // `estTelecharge` ne distingue pas un fichier absent d'un support
        // retiré à l'instant.
        if (!existe && !await _stockage.estDossierRacineAccessible()) {
          await _actualiserAcces();
          termine = false;
          break;
        }
        // Partage réseau : second contrôle de l'archive (le repère du
        // dossier vient d'être revérifié juste au-dessus).
        if (!existe && personnalise) {
          existe = await _archivePresente(contexte);
          if (existe == null) {
            termine = false;
            break;
          }
        }
        if (!personnalise) {
          if (!existe) {
            await _marquerArchiveManquante(id);
            nombre++;
          }
          continue;
        }
        if (existe) {
          // Le partage répond : les manquants précédents sont bien perdus.
          nombre += await _marquerArchivesManquantes(enAttente);
          enAttente.clear();
          continue;
        }
        enAttente.add(id);
        if (enAttente.length > nombreMaximalArchivesManquantesDAffilee) {
          Journal.actuel.avertissement(
            CategorieJournal.stockage,
            'Contrôle des archives arrêté : plus de '
            '$nombreMaximalArchivesManquantesDAffilee archives manquantes '
            "d'affilée sur ${_stockage.dossierRacine} (partage instable ?)",
          );
          termine = false;
          break;
        }
      } catch (erreur) {
        // Un chapitre illisible ne doit pas empêcher le contrôle des autres.
        Journal.actuel.avertissement(
          CategorieJournal.stockage,
          "Contrôle de l'archive du chapitre n°$id impossible",
          erreur: erreur,
        );
      }
    }
    // LIMITE : sur un dossier personnalisé, plus de
    // [nombreMaximalArchivesManquantesDAffilee] archives réellement effacées
    // à la main d'affilée ne sont pas réparées (contrôle arrêté à chaque
    // démarrage) ; le lecteur signale alors ces chapitres illisibles.
    if (termine) {
      nombre += await _marquerArchivesManquantes(enAttente);
    }
    if (nombre > 0) {
      Journal.actuel.avertissement(
        CategorieJournal.stockage,
        '$nombre archive(s) manquante(s) : chapitres remis à « non '
        'téléchargé »',
      );
      _signaler();
    }
    return nombre;
  }

  /// `true` si l'archive du chapitre est présente, `false` si elle manque
  /// (ou si son chemin enregistré est invalide), `null` si le dossier des
  /// chapitres a disparu pendant le contrôle (NAS éteint entre deux
  /// chapitres) : il faut alors arrêter tout le contrôle sans rien modifier.
  Future<bool?> _archivePresente(_ContexteChapitre contexte) async {
    try {
      return await _stockage.estTelecharge(contexte.titre, contexte.chapitre);
    } on ErreurStockage catch (erreur) {
      if (erreur.estDossierInaccessible) {
        await _actualiserAcces(nature: erreur.nature);
        return null;
      }
      // Chemin enregistré invalide : l'archive est introuvable.
      return false;
    }
  }

  /// Remet à « non téléchargé » les chapitres [ids] dont l'archive manque
  /// (voir [_marquerArchiveManquante]) et renvoie le nombre de réussites.
  Future<int> _marquerArchivesManquantes(List<int> ids) async {
    var nombre = 0;
    for (final id in ids) {
      try {
        await _marquerArchiveManquante(id);
        nombre++;
      } catch (erreur) {
        Journal.actuel.avertissement(
          CategorieJournal.stockage,
          'Archive manquante du chapitre n°$id non notée',
          erreur: erreur,
        );
      }
    }
    return nombre;
  }

  /// Remet un chapitre dont l'archive manque à « non téléchargé ».
  Future<void> _marquerArchiveManquante(int id) async {
    await _depotChapitres.enregistrerArchive(id, null);
    // Une ligne « terminé » restée dans la file empêcherait les règles de
    // remettre ce chapitre en file (elles ne relancent qu'un échec) : on la
    // retire pour qu'il soit retéléchargé s'il est voulu.
    final ligne = await _depotTelechargements.chargerParChapitre(id);
    if (ligne?.id != null && ligne!.statut == StatutTelechargement.termine) {
      await _depotTelechargements.supprimerTelechargement(ligne.id!);
    }
  }

  /// Après un déplacement avec conflits : remet à « non téléchargé » les
  /// chapitres dont l'archive est restée dans l'ancien dossier parce qu'un
  /// fichier **différent** occupait déjà son nom dans le nouveau
  /// ([cheminsEnConflit], chemins relatifs comme `nom_archive`). Sans cela,
  /// au prochain démarrage, le lecteur ouvrirait ce fichier étranger.
  /// Renvoie le nombre de chapitres remis à zéro.
  ///
  /// Une fois `nom_archive` effacé, le prochain téléchargement choisit un
  /// nom libre (`ch1.fr.2.zip`…) : le fichier étranger n'est jamais
  /// remplacé. Les couvertures en conflit ne concernent aucun chapitre.
  /// Lève l'erreur de la base : l'appelant ne doit pas enregistrer le
  /// nouveau dossier tant que ces chapitres pointent vers le fichier
  /// étranger.
  Future<int> _oublierArchivesEnConflit(List<String> cheminsEnConflit) async {
    if (cheminsEnConflit.isEmpty) return 0;
    final conflits = cheminsEnConflit.toSet();
    var nombre = 0;
    for (final chapitre
        in await _depotChapitres.chargerChapitresTelecharges()) {
      final id = chapitre.id;
      if (id == null) continue;
      var nom = chapitre.nomArchive;
      if (nom == null) {
        // Chapitre téléchargé avant la migration 4 : nom calculé.
        final contexte = await _chargerContexte(id);
        if (contexte == null) continue;
        nom = StockageTelechargements.nomArchiveDuChapitre(
          contexte.titre,
          contexte.chapitre,
        );
      }
      if (!conflits.contains(nom)) continue;
      await _marquerArchiveManquante(id);
      nombre++;
    }
    if (nombre > 0) _signaler();
    return nombre;
  }

  /// `true` si un déplacement des archives est en cours (changement de
  /// dossier demandé dans cette session) ou resté inachevé (repère en base,
  /// posé par cet isolat ou par l'autre) : aucune archive ne doit alors être
  /// supprimée, ni aucun chapitre téléchargé, dans l'ancien dossier.
  Future<bool> _deplacementEnCours() async =>
      _changementDossierEnCours || await _deplacementInacheve();

  /// Message des suppressions manuelles refusées pendant un déplacement.
  static const String _messageDeplacementEnCours =
      'Les chapitres sont en cours de déplacement vers un autre dossier : '
      'terminez (ou abandonnez) ce déplacement dans les Paramètres avant de '
      'supprimer des chapitres téléchargés.';

  /// Refuse une suppression manuelle d'archive pendant un déplacement
  /// ([_deplacementEnCours]) : l'archive est peut-être déjà copiée dans le
  /// nouveau dossier, l'effacer de l'ancien ne la supprimerait pas vraiment
  /// et marquerait à tort le chapitre « non téléchargé ».
  Future<void> _verifierAucunDeplacement() async {
    if (await _deplacementEnCours()) {
      throw const ErreurService(_messageDeplacementEnCours);
    }
  }

  /// `true` si le dossier des chapitres enregistré dans les réglages n'est
  /// plus celui de cette instance : le dossier a été changé depuis sa
  /// création (tâche de fond Android lancée juste avant le changement, ou
  /// autre isolat). Ses téléchargements iraient alors dans l'ancien
  /// dossier. Sans dépôt des paramètres, ce contrôle n'est pas fait. En cas
  /// de doute (base illisible), répond `true` : la file attendra.
  Future<bool> _dossierRegleChange() async {
    final depot = _depotParametres;
    if (depot == null) return false;
    try {
      final regle =
          (await depot.chargerTexte(ServiceParametres.cleDossierChapitres))
              ?.trim() ??
          '';
      if (regle.isEmpty) return _stockage.estPersonnalise;
      return !_stockage.estPersonnalise ||
          !chemins.equals(
            chemins.normalize(regle),
            chemins.normalize(_stockage.dossierRacine.trim()),
          );
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.parametres,
        'Dossier des chapitres réglé illisible',
        erreur: erreur,
      );
      return true;
    }
  }

  /// Avant chaque chapitre de la file : `false` si le dossier réglé a
  /// changé ([_dossierRegleChange]) ou si un déplacement est en cours
  /// ([_deplacementEnCours]). La file s'arrête alors sans échec ni nouvel
  /// essai : le prochain démarrage (ou l'abandon du déplacement) la relance
  /// sur le bon dossier.
  Future<bool> _dossierStablePourLaFile() async {
    if (await _deplacementEnCours()) return false;
    return !await _dossierRegleChange();
  }

  /// `true` si un déplacement des archives vers un autre dossier a commencé
  /// sans se terminer ([ServiceParametres.cleDeplacementDossierEnCours]).
  /// En cas de doute (base illisible), répond `true` : mieux vaut sauter un
  /// contrôle que remettre à tort des chapitres à « non téléchargé ».
  Future<bool> _deplacementInacheve() async {
    final depot = _depotParametres;
    if (depot == null) return false;
    try {
      final cible = await depot.chargerTexte(
        ServiceParametres.cleDeplacementDossierEnCours,
      );
      return cible != null && cible.trim().isNotEmpty;
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.parametres,
        'Repère de déplacement des archives illisible',
        erreur: erreur,
      );
      return true;
    }
  }

  // --------------------------------------------- Accès au dossier des chapitres

  /// `true` si le dossier des chapitres, **choisi par le client**, est
  /// injoignable en ce moment. Le dossier par défaut n'est jamais considéré
  /// comme injoignable : il est créé à la première écriture.
  Future<bool> _dossierInjoignable() async =>
      _stockage.estPersonnalise &&
      !await _stockage.estDossierRacineAccessible();

  /// Contrôle le dossier des chapitres, met à jour [_accesDossier] et
  /// prévient l'interface s'il a changé. Quand le dossier redevient
  /// accessible, la file est relancée (reprise normale des téléchargements).
  ///
  /// [nature] : nature connue du problème (erreur d'une écriture), sinon
  /// déduite du chemin. Ne lève jamais.
  Future<AccesDossierChapitres> _actualiserAcces({
    NatureErreurStockage? nature,
  }) async {
    bool injoignable;
    try {
      injoignable = await _dossierInjoignable();
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.stockage,
        'Contrôle du dossier des chapitres impossible',
        erreur: erreur,
      );
      injoignable = _stockage.estPersonnalise;
    }
    final ancien = _accesDossier;
    final nouveau = injoignable
        ? AccesDossierChapitres.inaccessible(
            _stockage.dossierRacine,
            estPersonnalise: _stockage.estPersonnalise,
            nature: _natureInaccessible(nature ?? ancien.nature),
          )
        : AccesDossierChapitres.accessible(
            _stockage.dossierRacine,
            estPersonnalise: _stockage.estPersonnalise,
          );
    _accesDossier = nouveau;
    if (nouveau != ancien) {
      // Seuls les changements d'état sont notés : le contrôle est refait
      // avant chaque chapitre et toutes les 2 minutes quand le NAS est
      // éteint, une ligne à chaque fois noierait le journal.
      if (nouveau.estAccessible) {
        Journal.actuel.info(
          CategorieJournal.stockage,
          'Dossier des chapitres accessible : ${nouveau.chemin}',
        );
      } else {
        Journal.actuel.avertissement(
          CategorieJournal.stockage,
          'Dossier des chapitres inaccessible (${nouveau.nature?.name}) : '
          '${nouveau.chemin}, téléchargements en pause',
        );
      }
      _signaler();
      // Retour du NAS : les téléchargements en attente repartent sans
      // attendre la prochaine action du client.
      if (nouveau.estAccessible && !_changements.isClosed) {
        unawaited(lancerTraitement());
      }
    }
    return nouveau;
  }

  /// Nature à afficher pour un dossier injoignable : celle de l'erreur si
  /// elle décrit une absence du dossier, sinon « partage réseau » pour un
  /// chemin réseau (`\\nas\…`) et « dossier introuvable » pour le reste.
  NatureErreurStockage _natureInaccessible(NatureErreurStockage? connue) {
    if (connue == NatureErreurStockage.dossierInaccessible ||
        connue == NatureErreurStockage.reseauIndisponible) {
      return connue!;
    }
    final chemin = _stockage.dossierRacine;
    return chemin.startsWith(r'\\') || chemin.startsWith('//')
        ? NatureErreurStockage.reseauIndisponible
        : NatureErreurStockage.dossierInaccessible;
  }

  /// Avant de commencer un chapitre : `false` si le dossier des chapitres
  /// est injoignable. La file s'arrête alors sans toucher aux
  /// téléchargements en attente (ni échec, ni compteur) et un seul nouvel
  /// essai est prévu ([attenteNouvelEssaiDossierInaccessible]) : un simple
  /// contrôle du disque, sans requête vers les sites.
  Future<bool> _dossierPretPourLaFile() async {
    final acces = await _actualiserAcces();
    if (acces.estAccessible) return true;
    _planifierNouvelEssai(attenteNouvelEssaiDossierInaccessible);
    return false;
  }

  // ------------------------------------- Téléchargement en Wi-Fi seulement

  /// Relit le réseau et, s'il permet de télécharger (réglage « Télécharger
  /// seulement en Wi-Fi » désactivé, réseau non facturé ou inconnu, pas de
  /// canal), quitte l'attente du Wi-Fi et relance la file **sans attendre
  /// son traitement** (attendre [lancerTraitement] pour cela). Sinon, la
  /// file reste (ou passe) en attente du Wi-Fi s'il reste des chapitres à
  /// télécharger.
  ///
  /// À appeler par l'interface au retour de l'application au premier plan
  /// et après chaque changement du réglage (une désactivation fait repartir
  /// la file tout de suite). Partagé si on le redemande ; une demande
  /// arrivée pendant une relecture déjà en cours en fait refaire une juste
  /// après (le réglage a pu changer entre-temps), et le `Future` renvoyé
  /// couvre les deux. Ne lève jamais.
  Future<void> reprendreSiReseauPermis() {
    if (_changements.isClosed) return Future<void>.value();
    final enCours = _repriseReseau;
    if (enCours != null) {
      _repriseReseauRedemandee = true;
      return enCours;
    }
    final nouvelle = _reprendreTantQueDemande().whenComplete(() {
      _repriseReseau = null;
    });
    _repriseReseau = nouvelle;
    return nouvelle;
  }

  /// Relit le réseau, puis recommence tant qu'une demande est arrivée
  /// pendant la relecture. Borné : une relecture de plus par demande reçue,
  /// jamais de boucle seule.
  Future<void> _reprendreTantQueDemande() async {
    do {
      _repriseReseauRedemandee = false;
      await _reprendreSiReseauPermis();
    } while (_repriseReseauRedemandee && !_changements.isClosed);
    _repriseReseauRedemandee = false;
  }

  Future<void> _reprendreSiReseauPermis() async {
    try {
      final refuse = await _typeReseauRefuse();
      if (refuse != null) {
        await _noterReseauRefuse(refuse);
        return;
      }
      _quitterAttenteWifi();
      if (!_changements.isClosed) unawaited(lancerTraitement());
    } catch (erreur, pile) {
      // Appelé par un minuteur ou au retour au premier plan : rien ne doit
      // remonter jusqu'à l'interface.
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Reprise des téléchargements après changement de réseau impossible',
        erreur: erreur,
        pile: pile,
      );
    }
  }

  /// Avant de commencer un chapitre : décision de « Télécharger seulement en
  /// Wi-Fi » (voir [_DecisionReseau]). Met à jour [enAttenteWifi].
  Future<_DecisionReseau> _verifierReseauPourLaFile() async {
    final refuse = await _typeReseauRefuse();
    if (refuse == null) {
      _quitterAttenteWifi();
      return _DecisionReseau.permis;
    }
    return await _noterReseauRefuse(refuse)
        ? _DecisionReseau.attendreWifi
        : _DecisionReseau.fileVide;
  }

  /// Type du réseau actif s'il interdit de télécharger ([TypeReseau.facture]
  /// ou [TypeReseau.aucun], réglage activé), `null` s'il le permet. Ne lève
  /// jamais.
  ///
  /// Sans canal ou réglage désactivé, le réseau n'est pas lu. Pas de canal
  /// hors Android, ni dans la tâche de fond Android (`lib/main.dart` passe
  /// `null`) : celle-ci ne tourne de toute façon que sur un réseau non
  /// facturé quand le réglage est actif (contrainte
  /// `NetworkType.unmetered`). [TypeReseau.inconnu] (canal présent mais
  /// réponse absente ou inattendue) permet aussi de télécharger : un canal
  /// défaillant ne doit pas bloquer la file pour toujours.
  // LIMITE : si la tâche de fond était planifiée avant l'activation du
  // réglage sans cette contrainte, un passage déjà prévu peut télécharger sur
  // données mobiles ; la planification relève de lib/main.dart.
  Future<TypeReseau?> _typeReseauRefuse() async {
    final canal = _canalReseau;
    if (canal == null) return null;
    bool wifiSeulement;
    try {
      wifiSeulement = await _serviceParametres
          .chargerTelechargementWifiSeulement();
    } catch (erreur) {
      // Réglage illisible : valeur par défaut (désactivé), comme les autres
      // réglages ; la file ne reste pas bloquée sur une base abîmée.
      Journal.actuel.avertissement(
        CategorieJournal.parametres,
        '« Télécharger seulement en Wi-Fi » illisible',
        erreur: erreur,
      );
      wifiSeulement = ServiceParametres.telechargementWifiSeulementParDefaut;
    }
    if (!wifiSeulement) {
      _dernierTypeReseauJournalise = null;
      return null;
    }
    TypeReseau type;
    try {
      type = await canal.lireTypeReseau();
    } catch (erreur) {
      // Le contrat du canal interdit de lever ; un faux canal (ou une future
      // implémentation) ne doit pas arrêter la file pour autant.
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Type de réseau illisible',
        erreur: erreur,
      );
      type = TypeReseau.inconnu;
    }
    _journaliserTypeReseau(type);
    return type == TypeReseau.facture || type == TypeReseau.aucun ? type : null;
  }

  /// Réseau refusé : passe en attente du Wi-Fi s'il reste des chapitres en
  /// attente (`true`), sinon quitte l'attente (`false`, rien à télécharger).
  /// Rien n'est marqué en échec ni compté comme tentative.
  Future<bool> _noterReseauRefuse(TypeReseau type) async {
    bool resteAFaire;
    try {
      final parStatut = await _depotTelechargements.compterParStatut();
      resteAFaire = (parStatut[StatutTelechargement.enAttente] ?? 0) > 0;
    } catch (erreur) {
      // Dans le doute, on attend : aucune requête sur données mobiles.
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Comptage de la file impossible',
        erreur: erreur,
      );
      resteAFaire = true;
    }
    if (!resteAFaire) {
      _quitterAttenteWifi();
      return false;
    }
    _entrerAttenteWifi(type);
    return true;
  }

  /// Passe la file en attente du Wi-Fi (prévient l'interface au premier
  /// passage) et, au premier plan, relit le réseau toutes les
  /// [_intervalleSurveillanceReseau].
  void _entrerAttenteWifi(TypeReseau type) {
    if (!_enAttenteWifi) {
      _enAttenteWifi = true;
      Journal.actuel.info(
        CategorieJournal.telechargement,
        'Téléchargements en attente du Wi-Fi (réseau : ${type.name})',
      );
      _signaler();
    }
    // Tâche de fond Android : pas de minuteur (elle doit se terminer vite) ;
    // workmanager la relance sur un réseau non facturé.
    if (_estTacheDeFond()) return;
    if (_surveillanceReseau != null || _changements.isClosed) return;
    // Une seule surveillance à la fois, un appel au système par écart :
    // aucune requête vers les sites tant que le Wi-Fi n'est pas revenu.
    _surveillanceReseau = Timer.periodic(_intervalleSurveillanceReseau, (
      minuteur,
    ) {
      if (_changements.isClosed) {
        minuteur.cancel();
        return;
      }
      unawaited(reprendreSiReseauPermis());
    });
  }

  /// Quitte l'attente du Wi-Fi (prévient l'interface si elle était en
  /// cours) et arrête la surveillance du réseau.
  void _quitterAttenteWifi() {
    _surveillanceReseau?.cancel();
    _surveillanceReseau = null;
    if (!_enAttenteWifi) return;
    _enAttenteWifi = false;
    Journal.actuel.info(
      CategorieJournal.telechargement,
      "Fin de l'attente du Wi-Fi : reprise des téléchargements",
    );
    _signaler();
  }

  /// Note le type de réseau dans le journal quand il change (relu avant
  /// chaque chapitre : une ligne à chaque fois noierait le journal).
  void _journaliserTypeReseau(TypeReseau type) {
    if (type == _dernierTypeReseauJournalise) return;
    _dernierTypeReseauJournalise = type;
    Journal.actuel.info(
      CategorieJournal.telechargement,
      type == TypeReseau.inconnu
          ? 'Réseau inconnu (canal absent) : téléchargement permis, la '
                'tâche de fond Android ne tourne que sur un réseau non facturé'
          : 'Réseau pour les téléchargements : ${type.name}',
    );
  }

  // ------------------------------------- Notification des téléchargements

  /// `true` si l'application peut afficher la notification des
  /// téléchargements. Sans notification (hors Android), `true` : il n'y a
  /// rien à demander au client. Ne lève jamais (`false` en cas d'erreur).
  Future<bool> notificationsPermises() async {
    final notification = _notification;
    if (notification == null) return true;
    try {
      return await notification.notificationsPermises();
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Permission des notifications illisible',
        erreur: erreur,
      );
      return false;
    }
  }

  /// Demande au client la permission d'afficher la notification des
  /// téléchargements (Android 13 et suivants) ; `true` si elle est
  /// accordée. Sans notification (hors Android), ne fait rien et renvoie
  /// `true`. Ne lève jamais (`false` en cas d'erreur).
  Future<bool> demanderPermissionNotifications() async {
    final notification = _notification;
    if (notification == null) return true;
    try {
      return await notification.demanderPermissionNotifications();
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Demande de permission des notifications impossible',
        erreur: erreur,
      );
      return false;
    }
  }

  /// Ajoute un appel à la notification, après ceux déjà demandés. Jamais
  /// attendu par la file et ne lève jamais : un échec de la notification ne
  /// change rien aux téléchargements.
  void _enchainerNotification(
    Future<void> Function(NotificationTelechargement notification) appel,
  ) {
    final notification = _notification;
    if (notification == null) return;
    _fileNotification = _fileNotification.then((_) async {
      try {
        await appel(notification);
      } catch (erreur) {
        // Le contrat interdit de lever ; une implémentation fautive ne doit
        // pas arrêter les appels suivants (l'arrêt surtout).
        Journal.actuel.debogage(
          CategorieJournal.telechargement,
          'Notification des téléchargements en échec : $erreur',
        );
      }
    });
  }

  /// Chapitres encore à faire (en attente et en cours), ou `null` si la
  /// file est illisible.
  Future<int?> _compterChapitresRestants() async {
    try {
      final parStatut = await _depotTelechargements.compterParStatut();
      return (parStatut[StatutTelechargement.enAttente] ?? 0) +
          (parStatut[StatutTelechargement.enCours] ?? 0);
    } catch (_) {
      // Base fermée ou occupée : la notification se contente d'un texte
      // sans nombre.
      return null;
    }
  }

  /// `true` si le client autorise le téléchargement automatique en
  /// arrière-plan (`ServiceParametres.chargerTelechargementArrierePlan`).
  /// Ne lève jamais : `false` en cas d'erreur (dans le doute, rien ne se
  /// télécharge sans l'accord du client).
  ///
  /// La tâche de fond Android (`lib/main.dart`) l'appelle avant
  /// [appliquerReglesATous] et [lancerTraitement] : refusé, elle ne fait que
  /// la vérification des mises à jour.
  Future<bool> telechargementArrierePlanAutorise() async {
    try {
      return await _serviceParametres.chargerTelechargementArrierePlan();
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.parametres,
        '« Télécharger automatiquement en arrière-plan » illisible',
        erreur: erreur,
      );
      return false;
    }
  }

  /// Applique tout de suite le réglage « Télécharger automatiquement en
  /// arrière-plan » à la file en cours : l'interface l'appelle après
  /// `ServiceParametres.enregistrerTelechargementArrierePlan`. Autorisé
  /// pendant un téléchargement, la notification (service de premier plan
  /// Android) démarre ; refusé, elle est retirée et les téléchargements
  /// continuent tant que l'application est ouverte. Sans file en cours, ne
  /// fait rien : le traitement suivant relit le réglage. Ne lève jamais.
  Future<void> appliquerReglageArrierePlan() async {
    if (_notification == null || _estTacheDeFond()) return;
    final autorise = await telechargementArrierePlanAutorise();
    // Vérifié après la lecture : le traitement a pu finir pendant ce temps
    // (le drapeau est remis à `false` dans son `finally`).
    if (!_chapitreCommenceDuTraitement || _changements.isClosed) return;
    _arrierePlanDuTraitement = autorise;
    if (autorise) {
      _demarrerNotification();
    } else {
      _arreterNotification();
    }
  }

  /// Au premier chapitre commencé d'un traitement : lit le réglage de
  /// l'arrière-plan (une fois par traitement) et ne démarre la notification
  /// que s'il est autorisé. Refusé : aucun service de premier plan, la file
  /// télécharge tant que l'application est ouverte et reprend à l'ouverture
  /// suivante (`_reprendreApresInterruption`). Ne lève jamais.
  Future<void> _demarrerNotificationSiAutorisee() async {
    _chapitreCommenceDuTraitement = true;
    if (_notification == null || _notificationDemarree) return;
    if (_estTacheDeFond()) return;
    var autorise = _arrierePlanDuTraitement;
    if (autorise == null) {
      final lu = await telechargementArrierePlanAutorise();
      // Une valeur posée pendant la lecture par [appliquerReglageArrierePlan]
      // est plus récente : elle gagne.
      autorise = _arrierePlanDuTraitement ??= lu;
      // Service fermé pendant la lecture : ne plus rien démarrer.
      if (_changements.isClosed) return;
    }
    if (autorise && !_notificationDemarree) _demarrerNotification();
  }

  /// Affiche la notification (« 3 chapitres en attente »). Jamais dans la
  /// tâche de fond Android (elle n'a pas d'activité pour démarrer un service
  /// de premier plan).
  void _demarrerNotification() {
    if (_notification == null || _notificationDemarree) return;
    if (_estTacheDeFond()) return;
    _notificationDemarree = true;
    _chapitresTraitesNotification = 0;
    _dernierTitreNotification = null;
    _dernierEnvoiNotification = _chronoNotification.elapsed;
    _enchainerNotification((notification) async {
      final restants = await _compterChapitresRestants();
      _notificationAffichee = await notification.demarrer(
        titre: titreNotificationTelechargements,
        texte: restants == null
            ? texteNotificationPreparation
            : texteNotificationEnAttente(restants),
      );
    });
  }

  /// Après chaque chapitre traité : compte le chapitre et met à jour la
  /// notification, au plus une fois par [_intervalleNotification] (une mise
  /// à jour retardée part ensuite avec l'état du moment).
  void _noterChapitreTraiteNotification(String? nomTitre) {
    if (!_notificationDemarree) return;
    _chapitresTraitesNotification++;
    if (nomTitre != null) _dernierTitreNotification = nomTitre;
    // Une mise à jour est déjà prévue : elle prendra ce chapitre en compte.
    if (_miseAJourNotificationDifferee != null) return;
    final dernier = _dernierEnvoiNotification;
    final ecoule = dernier == null
        ? null
        : _chronoNotification.elapsed - dernier;
    if (ecoule == null || ecoule >= _intervalleNotification) {
      _envoyerMiseAJourNotification();
      return;
    }
    _miseAJourNotificationDifferee = Timer(
      _intervalleNotification - ecoule,
      () {
        _miseAJourNotificationDifferee = null;
        if (_notificationDemarree) _envoyerMiseAJourNotification();
      },
    );
  }

  /// Envoie l'avancement du moment : chapitres traités sur le total du
  /// traitement (traités + encore à faire, qui grandit si des chapitres
  /// sont ajoutés pendant le traitement).
  void _envoyerMiseAJourNotification() {
    _dernierEnvoiNotification = _chronoNotification.elapsed;
    final fait = _chapitresTraitesNotification;
    final nom = _dernierTitreNotification;
    _enchainerNotification((notification) async {
      if (!_notificationAffichee) return;
      final restants = await _compterChapitresRestants();
      final total = fait + (restants ?? 0);
      await notification.mettreAJour(
        titre: titreNotificationTelechargements,
        texte: texteNotificationAvancement(fait, total, nom),
        fait: fait,
        total: total,
      );
    });
  }

  /// Fin du traitement (file vide, pause, attente du Wi-Fi, arrêt, erreur)
  /// ou fermeture du service : retire la notification si elle a été
  /// demandée.
  void _arreterNotification() {
    _miseAJourNotificationDifferee?.cancel();
    _miseAJourNotificationDifferee = null;
    if (!_notificationDemarree) return;
    _notificationDemarree = false;
    _enchainerNotification((notification) async {
      _notificationAffichee = false;
      await notification.arreter();
    });
  }

  /// Refuse la lecture et la suppression d'archives quand elles ont été
  /// déplacées vers un autre dossier pendant cette session : les services
  /// pointent encore sur l'ancien dossier jusqu'au redémarrage.
  void _verifierArchivesSurPlace() {
    if (_archivesDeplacees) {
      throw const ErreurService(_messageRedemarrage);
    }
  }

  /// Reprise des chapitres gardés mémorisés avant la migration 5 (faite une
  /// fois par service, partagée si on la redemande).
  Future<void>? _repriseGardes;

  /// Reprend dans `chapitres.est_garde` les chapitres gardés que l'ancienne
  /// version mémorisait dans `parametres`, puis supprime cette clé. Ne lève
  /// jamais : en cas d'échec, la clé reste et la reprise sera refaite au
  /// prochain démarrage (elle est idempotente).
  Future<void> _reprendreAnciensGardes() => _repriseGardes ??= () async {
    try {
      final anciens = await _serviceParametres.chargerChapitresGardes();
      if (anciens.isEmpty) return;
      // Base d'abord, clé ensuite : un arrêt entre les deux refait
      // seulement la reprise (sans effet la seconde fois).
      await _depotChapitres.marquerGardes(anciens);
      await _serviceParametres.supprimerChapitresGardes();
    } catch (erreur, pile) {
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Reprise des chapitres gardés impossible',
        erreur: erreur,
        pile: pile,
      );
      _repriseGardes = null;
    }
  }();

  /// Libère le service (annule le nouvel essai prévu).
  Future<void> fermer() {
    _relance?.cancel();
    _relance = null;
    _surveillanceReseau?.cancel();
    _surveillanceReseau = null;
    _arreterNotification();
    return _changements.close();
  }

  // ------------------------------------------- Protection pendant la lecture

  /// Protège un chapitre ouvert dans le lecteur : les règles de conservation
  /// ne suppriment pas son archive tant qu'il n'est pas libéré par
  /// [libererChapitre] (appeler autant de fois l'une que l'autre).
  ///
  /// La protection est en mémoire, donc propre à cet isolat : la tâche de
  /// fond Android (autre isolat) ne la voit pas. Pour qu'elle n'efface pas
  /// le chapitre ouvert, une suppression déjà prévue est aussi repoussée en
  /// base à maintenant + [delaiProtectionLecture] (24 h, en arrière-plan,
  /// sans bloquer l'ouverture du lecteur). Ce délai ne suit pas le réglage
  /// de conservation : voir [delaiProtectionLecture].
  ///
  /// LIMITE : une lecture qui dure plus de 24 h sans rouvrir le chapitre
  /// reste exposée côté tâche de fond ; et une date posée par les règles
  /// **après** l'ouverture vaut maintenant + la durée de conservation réglée
  /// (au moins 1 h) : avec un réglage court, la tâche de fond Android peut
  /// effacer un chapitre ouvert dont la lecture dure plus longtemps.
  void protegerChapitre(int idChapitre) {
    _chapitresProteges.update(
      idChapitre,
      (nombre) => nombre + 1,
      ifAbsent: () => 1,
    );
    unawaited(_repousserSuppressionPrevue(idChapitre));
  }

  /// Repousse en base la suppression prévue d'un chapitre ouvert (voir
  /// [protegerChapitre]). Ne lève jamais : un échec laisse seulement la
  /// protection en mémoire.
  Future<void> _repousserSuppressionPrevue(int idChapitre) async {
    try {
      // Une seule requête conditionnelle (date existante et plus proche) :
      // pas de course avec « Garder » ni avec l'autre isolat, et une
      // suppression jamais créée pour un chapitre qui n'en avait pas.
      if (await _depotChapitres.repousserSuppressionPrevue(
        idChapitre,
        _maintenant().add(delaiProtectionLecture),
      )) {
        _signaler();
      }
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Suppression prévue du chapitre n°$idChapitre non repoussée',
        erreur: erreur,
      );
    }
  }

  /// Retire la protection posée par [protegerChapitre]. Le chapitre sera
  /// supprimé à la prochaine application des règles s'il n'est plus voulu.
  void libererChapitre(int idChapitre) {
    final nombre = _chapitresProteges[idChapitre];
    if (nombre == null) return;
    if (nombre <= 1) {
      _chapitresProteges.remove(idChapitre);
    } else {
      _chapitresProteges[idChapitre] = nombre - 1;
    }
  }

  /// `true` si le chapitre est ouvert dans le lecteur (voir
  /// [protegerChapitre]).
  bool estProtege(int idChapitre) => _chapitresProteges.containsKey(idChapitre);

  /// `true` si [chapitre] est un fichier importé (CBZ, PDF, EPUB du client),
  /// reconnu au nom de son fichier : à exclure de toute règle de
  /// conservation, de tout retéléchargement et de toute suppression
  /// automatique.
  static bool _estChapitreImporte(Chapitre chapitre) {
    final nomArchive = chapitre.nomArchive;
    return nomArchive != null &&
        StockageTelechargements.estFichierImporte(nomArchive);
  }

  // ------------------------------------------------- Règles de conservation

  /// Applique les règles à tous les titres favoris, suivis et terminés (à **tous** les
  /// titres de la bibliothèque si « Archive complète » est activée,
  /// `ServiceParametres.chargerArchiveComplete`), puis lance le traitement
  /// de la file (sans l'attendre).
  ///
  /// Un titre en erreur est journalisé et n'empêche pas les autres ; la file
  /// est lancée même si la lecture des listes échoue (l'erreur remonte alors
  /// à l'appelant).
  ///
  /// À appeler après un changement du réglage « Archive complète » : à
  /// l'activation, tous les chapitres manquants sont mis en file et les
  /// suppressions prévues annulées ; à la désactivation, les archives que
  /// les règles ordinaires ne veulent plus passent en suppression différée,
  /// et, une seule fois, toute la bibliothèque est recalculée pour retirer
  /// de la file les téléchargements automatiques qui ne sont plus voulus
  /// (titres sans liste ou des seules listes du client).
  Future<void> appliquerReglesATous() async {
    // Avant les règles : un chapitre gardé avec l'ancienne version ne doit
    // pas recevoir de suppression prévue.
    await _reprendreAnciensGardes();
    try {
      final ids = <int>{};
      final archiveComplete = await _serviceParametres.chargerArchiveComplete();
      // Désactivation dans cette session : les titres ni favoris ni suivis
      // gardaient en file tous leurs chapitres ; sans ce recalcul, la file
      // les téléchargerait quand même (des centaines de requêtes non
      // voulues, PLAYBOOK.md section 10). Les demandes manuelles de la
      // session restent (`_demandesManuelles`).
      final vientDEtreDesactivee =
          _archiveCompleteAppliquee == true && !archiveComplete;
      if (archiveComplete || vientDEtreDesactivee) {
        // Archive complète : toute la bibliothèque, y compris les titres
        // sans liste et ceux des listes du client. La file reste traitée
        // au plus N chapitres à la fois, avec le délai par domaine de
        // `ClientHttpPoli` : le volume ne change rien au rythme des requêtes.
        // Juste désactivée : même parcours, sans réseau (calcul en base),
        // pour vider la file de ce qui n'est plus voulu.
        final titres = await _depotTitres.chargerTitres();
        ids.addAll(titres.map((titre) => titre.id).whereType<int>());
      }
      // « Terminés » aussi (ticket #20) : un titre terminé qui n'est ni
      // favori ni suivi doit quand même voir ses archives passer en
      // suppression différée (titre rangé avant cette version, import). Le
      // calcul se fait en base, sans aucune requête vers les sites.
      for (final nomListe in <String>[
        nomListeFavoris,
        nomListeSuivis,
        nomListeTermines,
      ]) {
        final liste = await _depotListes.chargerListeParNom(nomListe);
        if (liste?.id == null) continue;
        final titres = await _depotTitres.chargerTitres(idListe: liste!.id);
        ids.addAll(titres.map((titre) => titre.id).whereType<int>());
      }
      // Retenu seulement une fois les titres lus : si la lecture a échoué,
      // la désactivation sera encore reconnue à l'appel suivant.
      _archiveCompleteAppliquee = archiveComplete;
      var aTelecharger = 0;
      var aSupprimer = 0;
      var enEchec = 0;
      for (final idTitre in ids) {
        try {
          final plan = await _appliquerRegles(idTitre, supprimerEchues: false);
          aTelecharger += plan.idsATelecharger.length;
          aSupprimer += plan.idsASupprimer.length;
        } catch (erreur, pile) {
          // Par exemple une écriture refusée pendant que l'autre isolat
          // écrit : ce titre sera repris à la prochaine application.
          enEchec++;
          Journal.actuel.avertissement(
            CategorieJournal.telechargement,
            'Règles du titre n°$idTitre non appliquées',
            erreur: erreur,
            pile: pile,
          );
        }
      }
      Journal.actuel.info(
        CategorieJournal.telechargement,
        'Règles appliquées à ${ids.length} titre(s)'
        '${archiveComplete ? ' (archive complète)' : ''} : '
        '$aTelecharger à télécharger, $aSupprimer à supprimer'
        '${enEchec > 0 ? ', $enEchec titre(s) en échec' : ''}',
      );
    } finally {
      // Une seule passe pour tous les titres (et même si la lecture des
      // listes a échoué) : les échéances concernent aussi des titres sortis
      // de Favoris et Suivis entre-temps.
      await _supprimerArchivesEchuesSansErreur();
      unawaited(lancerTraitement());
    }
  }

  /// Applique les règles à un titre (après une lecture, un changement de
  /// liste ou de réglages), puis lance le traitement de la file.
  ///
  /// Un titre retiré de Favoris et de Suivis perd ses téléchargements en
  /// attente (sauf ceux demandés à la main pendant cette session) ; ses
  /// archives déjà présentes sont gardées (et leurs suppressions prévues
  /// annulées).
  ///
  /// Un titre rangé dans « Terminés » (ticket #20) perd ses téléchargements
  /// en attente et toutes ses archives passent en suppression différée,
  /// sauf en archive complète. L'en retirer ne remet en file que ce que les
  /// règles ordinaires demandent (fenêtre des suivis, non lus des favoris,
  /// rien pour un titre d'aucune de ces listes) et annule les suppressions
  /// pas encore faites des chapitres de nouveau voulus.
  ///
  /// Les archives qui ne sont plus voulues ne sont pas effacées tout de
  /// suite : leur suppression est prévue après la durée de conservation
  /// réglée par le client (`ServiceParametres.chargerDelaiSuppression`, 24 h
  /// par défaut ; `Chapitre.dateSuppressionPrevue`), et
  /// annulée si le chapitre redevient voulu entre-temps. Les suppressions
  /// échues (de tous les titres) sont faites à la fin.
  Future<PlanTelechargement> appliquerRegles(int idTitre) async {
    try {
      return await _appliquerRegles(idTitre, supprimerEchues: true);
    } finally {
      unawaited(lancerTraitement());
    }
  }

  /// Enregistre les langues propres à un titre ([langues] `null` ou vide :
  /// retour au réglage général) puis applique les règles de ce titre : les
  /// archives dans une langue retirée passent en suppression différée, les
  /// chapitres d'une langue ajoutée sont mis en file.
  ///
  /// Les chapitres d'une langue ajoutée ne sont connus qu'après une
  /// actualisation du titre (`ServiceBibliotheque.actualiserTitre`, qui
  /// demande au site les langues du titre) : l'interface l'appelle ensuite,
  /// puis [appliquerRegles]. Lève une `ErreurService` si le titre n'existe
  /// plus.
  Future<PlanTelechargement> modifierLanguesTitre(
    int idTitre,
    List<String>? langues,
  ) async {
    await ServiceBibliotheque.enregistrerLanguesTitre(
      _depotTitres,
      idTitre,
      langues,
    );
    return appliquerRegles(idTitre);
  }

  /// Calcule le plan d'un titre à partir de l'état actuel de la base (listes,
  /// réglages, langues, chapitres). Renvoie `null` si le titre n'existe plus.
  /// Lecture seule.
  Future<({PlanTelechargement plan, List<Chapitre> chapitres})?> _calculerPlan(
    int idTitre,
  ) async {
    final titre = await _depotTitres.chargerTitre(idTitre);
    final idSource = titre?.idSource;
    if (titre == null || idSource == null) {
      return null;
    }
    final source = await _depotSources.chargerSource(idSource);
    final listes = await _depotListes.chargerListesDuTitre(idTitre);
    final noms = listes.map((liste) => liste.nom).toSet();
    final idsSourcesLiees = await _chargerIdsSourcesLiees(idTitre, idSource);
    final politique = PolitiqueTelechargement(
      reglages: await _serviceParametres.chargerReglagesTelechargement(),
      // Même résolution que ServiceBibliotheque.languesPourTitre : langues
      // propres au titre, sinon de la source si réglées (titre à un seul
      // site), sinon réglage général du client. Pour un titre à plusieurs
      // sites, changer de site principal ne doit pas changer ses langues
      // (relecture B1 : archives anglaises effacées).
      languesPreferees: ServiceBibliotheque.languesPreferees(
        source,
        general: await _serviceParametres.chargerLangues(),
        titre: titre,
        plusieursSites: (idsSourcesLiees?.length ?? 1) > 1,
      ),
      // Étape 8 : une version par numéro, le site principal départageant
      // deux versions équivalentes ; les chapitres d'un site retiré ne sont
      // plus suivis (leurs archives passent en suppression différée).
      idSourcePrincipale: idSource,
      idsSourcesLiees: idsSourcesLiees,
      // Relu à chaque calcul (une lecture en base) : la tâche de fond
      // Android voit ainsi le choix fait dans l'application, sans cache à
      // invalider entre les isolats.
      archiveComplete: await _serviceParametres.chargerArchiveComplete(),
    );
    // Fichiers importés (livres du client) : hors de toute règle de
    // conservation, jamais mis en file ni supprimés automatiquement.
    final chapitres = <Chapitre>[
      for (final chapitre in await _depotChapitres.chargerChapitres(idTitre))
        if (!_estChapitreImporte(chapitre)) chapitre,
    ];
    final plan = politique.calculer(
      chapitres,
      estFavori: noms.contains(nomListeFavoris),
      estSuivi: noms.contains(nomListeSuivis),
      // Ticket #20 : un titre rangé dans « Terminés » perd toutes ses
      // archives et n'est plus téléchargé (sauf archive complète).
      estTermine: noms.contains(nomListeTermines),
    );
    return (plan: plan, chapitres: chapitres);
  }

  /// Sites liés et lus du titre (principal compris), ou `null` sans dépôt
  /// des sites (pas de filtre par site).
  Future<Set<int>?> _chargerIdsSourcesLiees(
    int idTitre,
    int idSourcePrincipale,
  ) async {
    final depot = _depotTitresSources;
    if (depot == null) return null;
    final liens = await depot.chargerLiensTitre(idTitre);
    // Un lien seul (tâche T4) compte comme un site retiré : ses chapitres
    // restants (lus ou téléchargés avant le passage en lien seul) ne sont
    // plus suivis et leurs archives suivent la règle des 24 h.
    return <int>{
      idSourcePrincipale,
      for (final lien in liens)
        if (!lien.estLienSeul) lien.idSource,
    };
  }

  Future<PlanTelechargement> _appliquerRegles(
    int idTitre, {
    required bool supprimerEchues,
  }) async {
    final calcul = await _calculerPlan(idTitre);
    if (calcul == null) {
      return PlanTelechargement.vide;
    }
    final (:plan, :chapitres) = calcul;

    // Ordre : mise en file d'abord, suppressions ensuite. Si une étape
    // échoue au milieu, le client garde ses archives et la file est déjà
    // complète ; l'inverse pourrait laisser un trou dans sa lecture.
    // LIMITE : pas de transaction commune (les dépôts ouvrent chacune la
    // leur) ; une application suivante des règles termine le travail.
    var misEnFile = 0;
    for (final idChapitre in plan.idsATelecharger) {
      if (await _mettreEnFileAutomatiquement(idChapitre)) misEnFile++;
    }
    var retiresDeLaFile = 0;
    var suppressionsPrevues = 0;
    var suppressionsAnnulees = 0;
    // Les téléchargements en attente qui ne sont plus voulus (lecture qui a
    // avancé, titre retiré de Favoris et Suivis) sont retirés de la file ;
    // ceux que le client a demandés à la main restent.
    final idsChapitres = chapitres.map((c) => c.id).whereType<int>().toSet();
    // Chapitres devenus externes (R4) : retirés de la file même s'ils avaient
    // été demandés à la main (ils n'ont aucune page à télécharger). Les
    // échecs aussi : sinon « Réessayer » resterait proposé.
    final idsExternes = <int>{
      for (final chapitre in chapitres)
        if (chapitre.id != null && chapitre.estExterne) chapitre.id!,
    };
    final file = await _depotTelechargements.chargerFile(
      statuts: <StatutTelechargement>{
        StatutTelechargement.enAttente,
        StatutTelechargement.echec,
      },
    );
    for (final telechargement in file) {
      final idChapitre = telechargement.idChapitre;
      if (!idsChapitres.contains(idChapitre)) continue;
      final plusVoulu =
          telechargement.statut == StatutTelechargement.enAttente &&
          !plan.idsVoulus.contains(idChapitre) &&
          !_demandesManuelles.contains(idChapitre);
      if (plusVoulu || idsExternes.contains(idChapitre)) {
        await _depotTelechargements.supprimerTelechargement(telechargement.id!);
        retiresDeLaFile++;
      }
    }
    // Suppression différée (décision du client) : une date est posée pour
    // les archives qui ne sont plus voulues, et retirée pour celles qui le
    // redeviennent. Une date déjà posée n'est pas repoussée : sinon chaque
    // application des règles relancerait le compte à rebours affiché.
    final aSupprimer = plan.idsASupprimer.toSet();
    // Durée réglée par le client (Paramètres), lue seulement si une nouvelle
    // suppression est à prévoir : la plupart des applications des règles
    // n'en prévoient aucune, inutile de relire le réglage pour chaque titre.
    // Les suppressions déjà prévues gardent leur date (voir plus haut).
    DateTime? echeance;
    for (final chapitre in chapitres) {
      final id = chapitre.id;
      if (id == null || !chapitre.estTelecharge) continue;
      // Choix « Garder » du client (`est_garde`) : jamais supprimé par les
      // règles. Un téléchargement manuel hors des règles (autre langue,
      // chapitre ancien) n'est pas exempté : le compte à rebours affiché
      // laisse au client le temps de le garder.
      final voulu = !aSupprimer.contains(id) || chapitre.estGarde;
      if (!voulu && chapitre.dateSuppressionPrevue == null) {
        echeance ??= _maintenant().add(
          await _serviceParametres.chargerDelaiSuppression(),
        );
        await _depotChapitres.planifierSuppression(id, echeance);
        suppressionsPrevues++;
      } else if (voulu && chapitre.dateSuppressionPrevue != null) {
        await _depotChapitres.planifierSuppression(id, null);
        suppressionsAnnulees++;
      }
    }
    // Une ligne seulement quand quelque chose change : les règles sont
    // appliquées à chaque lecture et à chaque démarrage, pour tous les
    // titres ; un titre déjà à jour ne mérite qu'une ligne de débogage.
    final aChange =
        misEnFile +
            retiresDeLaFile +
            suppressionsPrevues +
            suppressionsAnnulees >
        0;
    Journal.actuel.journaliser(
      aChange ? NiveauJournal.info : NiveauJournal.debogage,
      CategorieJournal.telechargement,
      'Règles du titre n°$idTitre : ${plan.idsATelecharger.length} à '
      'télécharger, ${plan.idsASupprimer.length} à supprimer ; $misEnFile '
      'mis en file, $retiresDeLaFile retiré(s) de la file, '
      '$suppressionsPrevues suppression(s) prévue(s), $suppressionsAnnulees '
      'annulée(s)',
    );
    if (supprimerEchues) {
      await _supprimerArchivesEchuesSansErreur(signalerChangement: false);
    }
    _signaler();
    return plan;
  }

  // ---------------------------------------------------- Suppression différée

  /// Supprime les archives dont la suppression prévue est échue (tous
  /// titres) et renvoie leur nombre.
  ///
  /// Appelée au démarrage, à chaque application des règles et en fin de
  /// file ; l'interface peut aussi l'appeler régulièrement (par exemple au
  /// retour au premier plan). Un chapitre ouvert dans le lecteur
  /// ([protegerChapitre]) ou gardé par le client est épargné. Les règles du
  /// titre sont recalculées juste avant : un chapitre qui n'est plus à
  /// supprimer (réglages changés, titre retiré de Favoris et Suivis) perd sa
  /// date au lieu d'être effacé. Un chapitre en erreur est journalisé et
  /// n'empêche pas les autres.
  Future<int> supprimerArchivesEchues() async {
    final nombre = await _supprimerArchivesEchues();
    if (nombre > 0) _signaler();
    return nombre;
  }

  Future<int> _supprimerArchivesEchues() async {
    // Avant tout effacement : un chapitre gardé avec l'ancienne version (clé
    // `parametres`) n'a pas encore `est_garde` et serait sinon supprimé si
    // cette méthode passe avant `appliquerReglesATous` (tâche de fond,
    // appel de l'interface au retour au premier plan).
    await _reprendreAnciensGardes();
    // Dossier changé pendant cette session (les archives sont ou seront
    // ailleurs) ou injoignable : effacer échouerait, ou effacerait au mauvais
    // endroit en marquant le chapitre « non téléchargé ». Les échéances
    // restent en base et seront traitées plus tard.
    if (_dossierChange || await _dossierInjoignable()) return 0;
    // Déplacement en cours ou inachevé : l'archive est peut-être déjà dans
    // le nouveau dossier ; l'effacer de l'ancien laisserait sa copie et
    // marquerait le chapitre « non téléchargé ». Les échéances attendent.
    if (await _deplacementEnCours()) return 0;
    final echues = await _depotChapitres.chargerSuppressionsEchues(
      _maintenant(),
    );
    if (echues.isEmpty) return 0;
    // Chapitres encore à supprimer selon les règles, par titre (un calcul
    // par titre concerné, pas par chapitre).
    final aSupprimerParTitre = <int, Set<int>>{};
    var nombre = 0;
    var annulees = 0;
    for (final chapitre in echues) {
      final id = chapitre.id;
      // Chapitre lu en ce moment : supprimé au prochain passage, une fois le
      // lecteur fermé (effacer l'archive ferait échouer les pages suivantes).
      // Un fichier importé n'est jamais supprimé automatiquement (le
      // déclencheur de la migration 15 l'empêche déjà d'avoir une date).
      if (id == null || estProtege(id) || _estChapitreImporte(chapitre)) {
        continue;
      }
      try {
        // Les règles sont recalculées juste avant d'effacer : depuis la pose
        // de la date (jusqu'à 30 jours plus tôt), le client a pu changer ses
        // réglages ou ses langues, revenir en arrière dans sa lecture, ou
        // retirer le titre de Favoris et Suivis (règle : alors rien n'est
        // supprimé). Sans ce contrôle, la tâche de fond effacerait une
        // archive redevenue voulue avant que l'application n'annule la date.
        final idTitre = chapitre.idTitre;
        var aSupprimer = const <int>{};
        if (idTitre != null) {
          aSupprimer = aSupprimerParTitre[idTitre] ??=
              (await _calculerPlan(idTitre))?.plan.idsASupprimer.toSet() ??
              const <int>{};
        }
        // Les chapitres gardés sont déjà exclus par la requête des échéances
        // (`est_garde`), même gardés dans l'autre isolat.
        if (!aSupprimer.contains(id)) {
          // Plus à supprimer : la date n'a plus lieu d'être.
          await _depotChapitres.planifierSuppression(id, null);
          annulees++;
          continue;
        }
        await supprimerTelechargement(id, signalerChangement: false);
        nombre++;
      } catch (erreur) {
        Journal.actuel.avertissement(
          CategorieJournal.telechargement,
          'Suppression prévue du chapitre n°$id impossible',
          erreur: erreur,
        );
      }
    }
    Journal.actuel.info(
      CategorieJournal.telechargement,
      'Suppressions échues : $nombre archive(s) supprimée(s), $annulees '
      'annulée(s) sur ${echues.length}',
    );
    // Les dates annulées changent l'affichage (fin du compte à rebours
    // rouge) même si rien n'a été effacé.
    if (annulees > 0) _signaler();
    return nombre;
  }

  /// Comme [supprimerArchivesEchues], sans jamais lever (appel depuis les
  /// règles ou la file, qui ne doivent pas échouer pour si peu).
  Future<void> _supprimerArchivesEchuesSansErreur({
    bool signalerChangement = true,
  }) async {
    try {
      final nombre = await _supprimerArchivesEchues();
      if (nombre > 0 && signalerChangement) _signaler();
    } catch (erreur, pile) {
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Suppressions prévues non faites',
        erreur: erreur,
        pile: pile,
      );
    }
  }

  /// Supprime tout de suite l'archive d'un chapitre (bouton « Supprimer
  /// maintenant » d'une suppression prévue, ou suppression demandée par le
  /// client) : même effet que [supprimerTelechargement].
  Future<void> supprimerMaintenant(int idChapitre) =>
      supprimerTelechargement(idChapitre);

  /// Suppression groupée en cours : un double clic (ou un second écran)
  /// attend la même au lieu d'en lancer une seconde.
  Future<int>? _suppressionGroupeeEnCours;

  /// Supprime tout de suite les archives de **toutes** les suppressions
  /// prévues (bouton « Supprimer tous les chapitres à supprimer » de
  /// l'onglet Téléchargements) et renvoie le nombre d'archives supprimées.
  ///
  /// Mêmes règles que [supprimerMaintenant] pour chaque chapitre, avec en
  /// plus :
  /// - un chapitre ouvert dans le lecteur ([protegerChapitre]) est épargné :
  ///   sa suppression reste prévue et sera faite plus tard ;
  /// - rien n'est supprimé, et une [ErreurService] au message clair est
  ///   levée, si un déplacement des archives est en cours ou inachevé, si
  ///   le dossier vient d'être changé (redémarrage demandé) ou si le dossier
  ///   des chapitres est inaccessible (NAS éteint) ;
  /// - un chapitre en erreur est journalisé et n'empêche pas les autres ;
  ///   si aucun n'a pu être supprimé, la première erreur est levée.
  ///
  /// Un second appel pendant la suppression partage la même.
  Future<int> supprimerToutesSuppressionsPrevues() =>
      _suppressionGroupeeEnCours ??= _supprimerToutesSuppressionsPrevues()
          .whenComplete(() => _suppressionGroupeeEnCours = null);

  Future<int> _supprimerToutesSuppressionsPrevues() async {
    // Contrôles avant toute écriture : en cas de refus, aucune archive n'est
    // touchée (pas de suppression à moitié faite).
    _verifierArchivesSurPlace();
    await _verifierAucunDeplacement();
    // NAS éteint : chaque effacement échouerait l'un après l'autre (attente
    // réseau à chaque fois). Le bandeau du dossier est mis à jour au passage.
    final acces = await _actualiserAcces();
    if (!acces.estAccessible) {
      throw ErreurService(
        "Aucun chapitre n'a été supprimé. ${acces.message ?? ''}".trim(),
      );
    }
    final prevues = await _depotChapitres.chargerSuppressionsPrevues();
    var nombre = 0;
    var epargnes = 0;
    var echecs = 0;
    Object? premiereErreur;
    StackTrace? premierePile;
    // Boucle bornée par la liste lue (aucune requête réseau : disque et base
    // seulement).
    for (final chapitre in prevues) {
      final id = chapitre.id;
      // Fichier importé : jamais concerné par une suppression prévue.
      if (id == null || _estChapitreImporte(chapitre)) continue;
      // Chapitre lu en ce moment : l'effacer ferait échouer les pages
      // suivantes du lecteur. Sa date reste : il sera supprimé plus tard.
      if (estProtege(id)) {
        epargnes++;
        continue;
      }
      try {
        await supprimerTelechargement(id, signalerChangement: false);
        nombre++;
      } catch (erreur, pile) {
        echecs++;
        premiereErreur ??= erreur;
        premierePile ??= pile;
        Journal.actuel.avertissement(
          CategorieJournal.telechargement,
          'Suppression immédiate du chapitre n°$id impossible',
          erreur: erreur,
        );
        // Dossier perdu en cours de route (NAS éteint entre deux
        // chapitres) : inutile d'essayer les suivants un par un.
        if (!(await _actualiserAcces()).estAccessible) break;
      }
    }
    Journal.actuel.info(
      CategorieJournal.telechargement,
      'Suppression de toutes les suppressions prévues : $nombre archive(s) '
      'supprimée(s), $epargnes épargnée(s) (chapitre ouvert), $echecs '
      'échec(s) sur ${prevues.length}',
    );
    if (nombre > 0 || echecs > 0) _signaler();
    final erreur = premiereErreur;
    if (nombre == 0 && erreur != null) {
      Error.throwWithStackTrace(erreur, premierePile ?? StackTrace.current);
    }
    return nombre;
  }

  /// Annule la suppression prévue d'un chapitre (bouton « Garder ») : les
  /// règles ne le suppriment plus jamais automatiquement ; seul le client
  /// peut encore le supprimer. Sans effet visible si aucune suppression
  /// n'était prévue (le chapitre est simplement marqué gardé).
  Future<void> annulerSuppression(int idChapitre) async {
    // Une seule requête : le chapitre est marqué gardé et sa date effacée
    // ensemble, sans fenêtre où l'autre isolat pourrait le supprimer.
    await _depotChapitres.marquerGarde(idChapitre);
    _signaler();
  }

  /// Retire le choix « Garder » d'un chapitre ([annulerSuppression]) puis
  /// applique les règles de son titre : s'il n'est plus voulu, sa
  /// suppression est de nouveau prévue, après la durée de conservation
  /// réglée (24 h par défaut).
  ///
  /// Sans effet sur un fichier importé : c'est un livre du client, toujours
  /// gardé (il ne peut pas être retéléchargé).
  Future<void> retirerGarde(int idChapitre) async {
    final chapitre = await _depotChapitres.chargerChapitre(idChapitre);
    if (chapitre != null && _estChapitreImporte(chapitre)) return;
    await _depotChapitres.marquerGarde(idChapitre, estGarde: false);
    final idTitre = chapitre?.idTitre;
    if (idTitre != null) {
      await appliquerRegles(idTitre);
    } else {
      _signaler();
    }
  }

  /// Chapitres gardés par le client ([annulerSuppression]) : l'interface
  /// peut l'indiquer à côté du chapitre (`Chapitre.estGarde` donne la même
  /// information chapitre par chapitre).
  Future<Set<int>> chargerChapitresGardes() =>
      _depotChapitres.chargerIdsChapitresGardes();

  /// Chapitres dont la suppression est prévue (tous titres, ou seulement
  /// [idTitre]), la plus proche d'abord : section rouge de l'onglet
  /// Téléchargements, avec le compte à rebours
  /// (`Chapitre.dateSuppressionPrevue`).
  Future<List<Chapitre>> chargerSuppressionsPrevues({int? idTitre}) =>
      _depotChapitres.chargerSuppressionsPrevues(idTitre: idTitre);

  /// Met un chapitre voulu par les règles en file, ou relance son échec.
  /// Renvoie `true` si la file a changé (pour le bilan du journal).
  Future<bool> _mettreEnFileAutomatiquement(int idChapitre) async {
    // Relu juste avant : l'autre isolat a pu le terminer depuis le calcul du
    // plan.
    final chapitre = await _depotChapitres.chargerChapitre(idChapitre);
    // Chapitre hébergé ailleurs (R4) : jamais téléchargeable. La politique
    // l'écarte déjà ; contrôle redit ici car il a pu devenir externe depuis
    // le calcul du plan.
    if (chapitre == null ||
        chapitre.estTelecharge ||
        chapitre.estExterne ||
        _estChapitreImporte(chapitre)) {
      return false;
    }
    final existant = await _depotTelechargements.chargerParChapitre(idChapitre);
    if (existant == null) {
      await _depotTelechargements.ajouterEnFile(idChapitre);
      Journal.actuel.debogage(
        CategorieJournal.telechargement,
        'Chapitre n°$idChapitre mis en file (règles)',
      );
      return true;
    }
    // Seul un échec est relancé : « en attente » et « en cours » sont déjà
    // pris en charge, et « terminé » signifie qu'un autre traitement vient de
    // finir (l'état du chapitre sera à jour au prochain calcul).
    if (existant.statut != StatutTelechargement.echec) return false;
    // Pas de relance sans fin d'un chapitre que le site refuse.
    if ((_echecs[idChapitre] ?? 0) >= nombreMaximalEchecsAutomatiques) {
      return false;
    }
    await _depotTelechargements.enregistrerStatut(
      existant.id!,
      StatutTelechargement.enAttente,
    );
    Journal.actuel.debogage(
      CategorieJournal.telechargement,
      'Chapitre n°$idChapitre relancé après un échec (règles)',
    );
    return true;
  }

  // --------------------------------- Priorité des favoris et limite de taille

  /// Réserve le prochain chapitre à télécharger : d'abord ceux des titres
  /// favoris (dans l'ordre de la file), puis les autres
  /// (`DepotTelechargements.reserverProchain`).
  ///
  /// Décision du client du 2026-12-06 : « les titres Favoris sont
  /// prioritaires au téléchargement sur les titres seulement Suivis ». Les
  /// lignes des favoris sont lues une fois par passage (une requête par
  /// favori, servie par l'index des chapitres du titre), pas à chaque
  /// chapitre. Une erreur de lecture fait simplement revenir à l'ordre de la
  /// file.
  Future<Telechargement?> _reserverSuivant() async {
    try {
      final lignes = _lignesFavorisEnAttente ??=
          await _chargerLignesFavorisEnAttente();
      while (lignes.isNotEmpty) {
        final reservee = await _reserverLigne(lignes.removeAt(0));
        if (reservee != null) return reservee;
      }
    } catch (erreur) {
      _lignesFavorisEnAttente = <int>[];
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Priorité des favoris non appliquée (ordre de la file gardé)',
        erreur: erreur,
      );
    }
    // Un chapitre non prioritaire vient d'être refusé faute de place et
    // rien n'a changé depuis : les suivants le seraient aussi. Ils restent
    // en attente, sans réservation ni écriture (pas de file qui tourne à
    // vide).
    if (_refusNonPrioritaire) return null;
    return _depotTelechargements.reserverProchain();
  }

  /// Lignes « en attente » des titres favoris, triées comme la file (date
  /// d'ajout, puis identifiant).
  ///
  /// Une seule requête de comptage quand rien n'attend (cas le plus
  /// fréquent : la file est relancée après chaque lecture) ; sinon une
  /// requête par favori.
  // LIMITE : avec beaucoup de favoris et une file non vide, une requête par
  // favori à chaque passage. Besoin transmis à developpeur-donnees : une
  // lecture groupée `DepotTelechargements.chargerFileDeListe(int idListe,
  // {Set<StatutTelechargement>? statuts})` (jointure telechargements /
  // chapitres / titres_listes, triée comme la file).
  Future<List<int>> _chargerLignesFavorisEnAttente() async {
    final parStatut = await _depotTelechargements.compterParStatut();
    if ((parStatut[StatutTelechargement.enAttente] ?? 0) == 0) return <int>[];
    final liste = await _depotListes.chargerListeParNom(nomListeFavoris);
    if (liste?.id == null) return <int>[];
    final lignes = <Telechargement>[];
    for (final titre in await _depotTitres.chargerTitres(idListe: liste!.id)) {
      final id = titre.id;
      if (id == null) continue;
      lignes.addAll(
        await _depotTelechargements.chargerFileTitre(
          id,
          statuts: const <StatutTelechargement>{StatutTelechargement.enAttente},
        ),
      );
    }
    lignes.sort((a, b) {
      final dateA = a.dateAjout;
      final dateB = b.dateAjout;
      if (dateA != null && dateB != null && dateA != dateB) {
        return dateA.compareTo(dateB);
      }
      return (a.id ?? 0).compareTo(b.id ?? 0);
    });
    return <int>[for (final ligne in lignes) ?ligne.id];
  }

  /// Réserve la ligne [id] si elle est toujours « en attente » (passée « en
  /// cours ») et la renvoie ; `null` si elle a disparu ou changé de statut.
  // LIMITE : lecture puis écriture, pas un UPDATE conditionnel atomique
  // comme `DepotTelechargements.reserverProchain` (aucune méthode du dépôt
  // ne réserve une ligne précise). Le verrou de la file tient déjà l'autre
  // isolat à l'écart ; seule la petite fenêtre de course décrite plus bas
  // (« Verrou entre isolats ») pourrait faire prendre le même chapitre par
  // les deux. Besoin transmis à developpeur-donnees :
  // `Future<Telechargement?> reserver(int id)`.
  Future<Telechargement?> _reserverLigne(int id) async {
    final ligne = await _depotTelechargements.chargerTelechargement(id);
    if (ligne == null || ligne.statut != StatutTelechargement.enAttente) {
      return null;
    }
    if (!await _depotTelechargements.enregistrerStatut(
      id,
      StatutTelechargement.enCours,
    )) {
      return null;
    }
    return _depotTelechargements.chargerTelechargement(id);
  }

  /// Place occupée dans le dossier des chapitres et limite réglée, pour
  /// l'écran Paramètres (ticket #22).
  ///
  /// La taille est la somme des archives téléchargées et des fichiers
  /// importés connus de la base, mesurés sur le disque (taille des
  /// fichiers ; la base ne la garde pas). Chaque fichier n'est mesuré
  /// qu'une fois par session, puis gardé en mémoire : le premier appel sur
  /// une grande bibliothèque peut prendre un moment (lectures du disque
  /// asynchrones, sans bloquer l'interface). Ne lit aucun contenu
  /// d'archive et ne fait aucune requête réseau.
  ///
  /// Lève une [ErreurService] (message clair) si le dossier des chapitres
  /// choisi par le client est injoignable (NAS éteint) : chaque mesure
  /// attendrait le réseau et toutes les archives compteraient pour rien.
  Future<OccupationDossierChapitres> chargerOccupationDossier() async {
    if (await _dossierInjoignable()) {
      final acces = await _actualiserAcces();
      throw ErreurService(
        'Place occupée non mesurée : le dossier des chapitres est '
                'inaccessible. ${acces.message ?? ''}'
            .trim(),
      );
    }
    final limiteMo = await _serviceParametres
        .chargerTailleMaximaleChapitresMo();
    final archiveComplete = await _serviceParametres.chargerArchiveComplete();
    final occupation = await _mesurerOccupation();
    return OccupationDossierChapitres(
      octetsOccupes: occupation.occupe,
      nombreArchives: occupation.taillesParChapitre.length,
      octetsMaximum: limiteMo == null
          ? null
          : limiteMo * LimiteTailleChapitres.octetsParMo,
      estLimiteAppliquee: limiteMo != null && !archiveComplete,
    );
  }

  /// Mesure la place occupée par les archives connues de la base (ou
  /// renvoie la dernière mesure, si rien n'a changé depuis).
  Future<_Occupation> _mesurerOccupation() async {
    final enCache = _occupationEnCache;
    if (enCache != null) return enCache;
    final telecharges = await _depotChapitres.chargerChapitresTelecharges();
    final tailles = <int, int>{};
    final dates = <int, DateTime?>{};
    final taillesTelechargees = <int>[];
    var occupe = 0;
    var sansNom = 0;
    for (final chapitre in telecharges) {
      final id = chapitre.id;
      if (id == null) continue;
      final nom = chapitre.nomArchive;
      if (nom == null) {
        sansNom++;
        continue;
      }
      final importe = _estChapitreImporte(chapitre);
      final (taille, date) = await _mesurerArchive(nom, importe: importe);
      tailles[id] = taille;
      dates[id] = date;
      occupe += taille;
      // Un livre importé (PDF, EPUB) ne dit rien de la taille d'un chapitre
      // à télécharger.
      if (!importe) taillesTelechargees.add(taille);
    }
    final estimation = LimiteTailleChapitres.estimerTailleChapitre(
      taillesTelechargees,
    );
    // LIMITE : un chapitre téléchargé avant la migration 4 n'a pas de nom
    // d'archive enregistré ; retrouver son nom demanderait de relire son
    // titre et sa source. Il compte pour la taille estimée d'un chapitre et
    // n'est jamais supprimé par la limite.
    occupe += sansNom * estimation;
    return _occupationEnCache = _Occupation(
      telecharges: telecharges,
      taillesParChapitre: tailles,
      datesParChapitre: dates,
      occupe: occupe,
      estimation: estimation,
    );
  }

  /// Taille (octets) et date d'écriture d'une archive ou d'un fichier
  /// importé ; `(0, null)` s'il est absent ou si son nom est invalide.
  // LIMITE : PLAYBOOK.md section 5 réserve l'accès aux archives à
  // `StockageTelechargements`, qui n'offre pas encore de mesure de taille.
  // On n'ouvre ni ne lit aucun fichier : seuls son chemin (méthodes
  // publiques du stockage) et ses métadonnées (`FileStat`) sont utilisés.
  // Besoin transmis à developpeur-donnees :
  // `Future<(int taille, DateTime? date)> mesurerArchive(String nomArchive)`.
  Future<(int, DateTime?)> _mesurerArchive(
    String nomArchive, {
    required bool importe,
  }) async {
    final connue = _mesuresArchives[nomArchive];
    if (connue != null) return connue;
    try {
      final chemin = importe
          ? _stockage.cheminFichierImporte(nomArchive)
          : _stockage.cheminDepuisNomArchive(nomArchive);
      final stat = await FileStat.stat(chemin);
      if (stat.type != FileSystemEntityType.notFound) {
        // Seule une mesure réussie est gardée : une archive absente (partage
        // momentanément muet) ou illisible est remesurée la fois suivante.
        return _mesuresArchives[nomArchive] = (
          stat.size,
          stat.modified.toUtc(),
        );
      }
    } catch (erreur) {
      // Nom invalide ou disque illisible : l'archive compte pour rien
      // plutôt que d'empêcher tout téléchargement.
      Journal.actuel.debogage(
        CategorieJournal.stockage,
        'Taille de $nomArchive non mesurée : $erreur',
      );
    }
    return (0, null);
  }

  /// Applique la limite de taille du dossier des chapitres avant de
  /// télécharger la ligne réservée [ligne] ([nombreEnCours] chapitres déjà
  /// commencés). Renvoie `true` si le chapitre peut être téléchargé.
  ///
  /// Règles du client (ticket #22, 2026-12-06), calcul dans
  /// `LimiteTailleChapitres.decider` :
  /// - pas de limite réglée, ou « Archive complète » : toujours `true` ;
  /// - chapitre d'un **favori** (seule la sortie d'un nouveau chapitre de
  ///   favori libère de la place, décision du client) : si la limite serait
  ///   dépassée, les chapitres les plus anciens des titres seulement suivis
  ///   (ni favori, ni « Garder », ni importé, ni doublon, ni ouvert dans le
  ///   lecteur) sont supprimés **tout de suite** jusqu'à avoir la place ;
  ///   s'il n'y en a pas assez, rien n'est supprimé ;
  /// - dans la tâche de fond Android, rien n'est jamais supprimé (elle ne
  ///   voit pas le chapitre ouvert dans le lecteur) : le favori attend
  ///   l'application ;
  /// - autre chapitre, même demandé à la main : téléchargé seulement s'il y
  ///   a la place. Après un tel refus, les autres chapitres non prioritaires
  ///   du passage restent en attente sans être réservés
  ///   ([_refusNonPrioritaire]).
  ///
  /// Un chapitre refusé passe en échec avec un message en français, sans
  /// compter comme un échec du site : les règles le remettent en file à
  /// leur prochaine application et il passe dès que la place le permet. Ne
  /// lève jamais (une erreur laisse passer le chapitre : la limite ne doit
  /// pas bloquer la file).
  Future<bool> _verifierPlace(
    Telechargement ligne, {
    required int nombreEnCours,
  }) async {
    try {
      final limiteMo = await _serviceParametres
          .chargerTailleMaximaleChapitresMo();
      if (limiteMo == null) return true;
      // Archive complète (NAS) : la limite ne s'applique jamais, rien n'y
      // est supprimé automatiquement (règle du client).
      if (await _serviceParametres.chargerArchiveComplete()) return true;
      final chapitre = await _depotChapitres.chargerChapitre(ligne.idChapitre);
      final idTitre = chapitre?.idTitre;
      // Chapitre disparu : `_telecharger` retire la ligne sans requête.
      if (chapitre == null || idTitre == null) return true;
      final limite = limiteMo * LimiteTailleChapitres.octetsParMo;
      final noms = <String>{
        for (final liste in await _depotListes.chargerListesDuTitre(idTitre))
          liste.nom,
      };
      // B2 (relecture 0.6.2) : seul un favori fait de la place. Une demande
      // manuelle (« Réessayer tous les échecs » compris) d'un autre titre
      // ne supprime rien : sinon deux suivis se supprimeraient l'un l'autre
      // à chaque essai.
      final estFavori = noms.contains(nomListeFavoris);
      final estTacheDeFond = _estTacheDeFond();
      // Deux essais au plus : si un chapitre choisi a changé entre la
      // mesure et la suppression (« Garder », autre isolat), la place est
      // remesurée une fois.
      for (var essai = 0; essai < 2; essai++) {
        final occupation = await _mesurerOccupation();
        final besoin = occupation.estimation * (nombreEnCours + 1);
        final depasse = occupation.occupe + besoin > limite;
        if (!depasse) return true;
        if (!estFavori || estTacheDeFond) {
          await _refuserFauteDePlace(
            ligne,
            occupe: occupation.occupe,
            limite: limite,
            motif: !estFavori
                ? (_demandesManuelles.contains(ligne.idChapitre)
                      ? _MotifRefus.demandeManuelle
                      : _MotifRefus.nonPrioritaire)
                : _MotifRefus.tacheDeFond,
          );
          return false;
        }
        final decision = LimiteTailleChapitres.decider(
          limite: limite,
          occupe: occupation.occupe,
          besoin: besoin,
          estPrioritaire: true,
          supprimables: await _chargerArchivesSupprimables(
            occupation,
            idChapitreExclu: ligne.idChapitre,
          ),
        );
        if (!decision.estAutorise) {
          await _refuserFauteDePlace(
            ligne,
            occupe: occupation.occupe,
            limite: limite,
            motif: _MotifRefus.favoriSansPlace,
          );
          return false;
        }
        // C1 : état relu avant toute suppression ; s'il a changé, nouvelle
        // mesure (deuxième tour) plutôt qu'une suppression à moitié utile.
        if (!await _sontEncoreSupprimables(decision.idsASupprimer)) {
          _oublierOccupation();
          continue;
        }
        if (await _libererPlace(decision, pour: ligne.idChapitre)) {
          return true;
        }
        break;
      }
      final occupation = await _mesurerOccupation();
      await _refuserFauteDePlace(
        ligne,
        occupe: occupation.occupe,
        limite: limite,
        motif: _MotifRefus.favoriSansPlace,
      );
      return false;
    } catch (erreur, pile) {
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Limite de taille non vérifiée pour le chapitre n°'
        '${ligne.idChapitre}',
        erreur: erreur,
        pile: pile,
      );
      return true;
    }
  }

  /// Archives que la limite peut supprimer : celles des titres de
  /// « Suivis » qui ne sont pas favoris, hors chapitre gardé, fichier
  /// importé, doublon, chapitre ouvert dans le lecteur et
  /// [idChapitreExclu].
  Future<List<ArchiveSupprimable>> _chargerArchivesSupprimables(
    _Occupation occupation, {
    required int idChapitreExclu,
  }) async {
    Future<Set<int>> idsDe(String nom) async {
      final liste = await _depotListes.chargerListeParNom(nom);
      if (liste?.id == null) return <int>{};
      return <int>{
        for (final titre in await _depotTitres.chargerTitres(
          idListe: liste!.id,
        ))
          ?titre.id,
      };
    }

    final suivisSeuls = (await idsDe(nomListeSuivis))
        .difference(await idsDe(nomListeFavoris));
    // C2 : les doublons (même numéro, même langue) ne sont jamais supprimés
    // par une règle automatique (PLAYBOOK.md section 5) : c'est le client
    // qui choisit lequel garder.
    final parTitre = <int, List<Chapitre>>{};
    for (final chapitre in occupation.telecharges) {
      final idTitre = chapitre.idTitre;
      if (idTitre != null && suivisSeuls.contains(idTitre)) {
        parTitre.putIfAbsent(idTitre, () => <Chapitre>[]).add(chapitre);
      }
    }
    final doublons = <int>{
      for (final chapitres in parTitre.values)
        for (final groupe in PolitiqueTelechargement.trouverDoublons(chapitres))
          for (final chapitre in groupe) ?chapitre.id,
    };
    return <ArchiveSupprimable>[
      for (final chapitres in parTitre.values)
        for (final chapitre in chapitres)
          if (chapitre.id != null &&
              chapitre.id != idChapitreExclu &&
              !doublons.contains(chapitre.id) &&
              !chapitre.estGarde &&
              !_estChapitreImporte(chapitre) &&
              !estProtege(chapitre.id!) &&
              occupation.taillesParChapitre.containsKey(chapitre.id))
            ArchiveSupprimable(
              idChapitre: chapitre.id!,
              taille: occupation.taillesParChapitre[chapitre.id]!,
              dateTelechargement: occupation.datesParChapitre[chapitre.id],
            ),
    ];
  }

  /// `true` si tous les chapitres [ids] peuvent encore être supprimés par
  /// la limite ([_estEncoreSupprimable]).
  Future<bool> _sontEncoreSupprimables(List<int> ids) async {
    for (final id in ids) {
      if (!await _estEncoreSupprimable(id)) return false;
    }
    return true;
  }

  /// Relit [idChapitre] en base : `true` s'il est toujours téléchargé, ni
  /// gardé, ni importé, ni ouvert dans le lecteur, et si son titre est
  /// toujours suivi sans être favori. La mesure en cache peut dater (choix
  /// « Garder » entre-temps, écriture de l'autre isolat).
  Future<bool> _estEncoreSupprimable(int idChapitre) async {
    final chapitre = await _depotChapitres.chargerChapitre(idChapitre);
    final idTitre = chapitre?.idTitre;
    if (chapitre == null ||
        idTitre == null ||
        !chapitre.estTelecharge ||
        chapitre.estGarde ||
        _estChapitreImporte(chapitre) ||
        estProtege(idChapitre)) {
      return false;
    }
    final noms = <String>{
      for (final liste in await _depotListes.chargerListesDuTitre(idTitre))
        liste.nom,
    };
    return noms.contains(nomListeSuivis) && !noms.contains(nomListeFavoris);
  }

  /// Supprime tout de suite les archives choisies par [decision] pour faire
  /// de la place au chapitre [pour], chacune relue juste avant
  /// ([_estEncoreSupprimable]). Renvoie `false` si l'une ne peut plus être
  /// supprimée ou si une suppression a échoué (déplacement du dossier en
  /// cours, fichier verrouillé…) : le chapitre est alors refusé.
  // LIMITE : les suppressions sont faites une à une (fichier puis base,
  // comme `supprimerTelechargement`) ; si l'une échoue, celles déjà faites
  // restent faites (place libérée pour plus tard), sans pouvoir être
  // annulées.
  Future<bool> _libererPlace(
    DecisionPlace decision, {
    required int pour,
  }) async {
    var supprimes = 0;
    for (final id in decision.idsASupprimer) {
      try {
        if (!await _estEncoreSupprimable(id)) {
          Journal.actuel.debogage(
            CategorieJournal.telechargement,
            'Chapitre n°$id plus supprimable (état changé) : place non '
            'libérée pour le chapitre n°$pour',
          );
          if (supprimes > 0) _signaler();
          return false;
        }
        await supprimerTelechargement(id, signalerChangement: false);
        supprimes++;
      } catch (erreur) {
        Journal.actuel.avertissement(
          CategorieJournal.telechargement,
          'Chapitre n°$id non supprimé pour faire de la place au chapitre '
          'n°$pour (limite de taille)',
          erreur: erreur,
        );
        if (supprimes > 0) _signaler();
        return false;
      }
    }
    Journal.actuel.info(
      CategorieJournal.telechargement,
      '${decision.idsASupprimer.length} chapitre(s) de titres seulement '
      'suivis supprimé(s) '
      '(${LimiteTailleChapitres.formaterTaille(decision.octetsLiberes)}) '
      'pour faire de la place au chapitre n°$pour (limite de taille du '
      'dossier des chapitres)',
    );
    _signaler();
    return true;
  }

  /// Passe [ligne] en échec faute de place, avec un message clair pour
  /// l'onglet Téléchargements. Pas de compteur d'échecs : le site n'y est
  /// pour rien, et les règles doivent pouvoir le remettre en file dès que la
  /// place le permet.
  ///
  /// Journal au niveau débogage et aucun signal ici : un seul bilan et un
  /// seul signal en fin de passage ([_refusDuPassage]). Un refus non
  /// prioritaire laisse les suivants non prioritaires en attente
  /// ([_refusNonPrioritaire]).
  Future<void> _refuserFauteDePlace(
    Telechargement ligne, {
    required int occupe,
    required int limite,
    required _MotifRefus motif,
  }) async {
    final etat =
        '${LimiteTailleChapitres.formaterTaille(occupe)} sur '
        '${LimiteTailleChapitres.formaterTaille(limite)}';
    const debut = 'Limite de taille du dossier des chapitres atteinte';
    final message = switch (motif) {
      _MotifRefus.favoriSansPlace =>
        '$debut ($etat) et pas assez de chapitres de titres seulement '
            'suivis à supprimer : chapitre non téléchargé.',
      _MotifRefus.tacheDeFond =>
        '$debut ($etat) : chapitre téléchargé à la prochaine ouverture de '
            "l'application (aucun chapitre n'est supprimé en arrière-plan).",
      _MotifRefus.demandeManuelle =>
        '$debut ($etat) : seuls les nouveaux chapitres des favoris peuvent '
            'faire de la place. Supprimez des chapitres ou augmentez la '
            'limite pour télécharger celui-ci.',
      _MotifRefus.nonPrioritaire =>
        '$debut ($etat) : ce chapitre sera téléchargé quand de la place se '
            'libérera.',
    };
    await _depotTelechargements.enregistrerStatut(
      ligne.id!,
      StatutTelechargement.echec,
      messageErreur: message,
    );
    _refusDuPassage++;
    if (motif == _MotifRefus.nonPrioritaire ||
        motif == _MotifRefus.demandeManuelle) {
      _refusNonPrioritaire = true;
    }
    Journal.actuel.debogage(
      CategorieJournal.telechargement,
      'Chapitre n°${ligne.idChapitre} non téléchargé : $message',
    );
  }

  // ------------------------------------------------- Actions du client

  /// File de téléchargement dans l'ordre d'ajout : tous statuts, ou
  /// seulement ceux de [statuts] (ensemble vide : liste vide).
  ///
  /// Ticket #21 : avec des milliers de lignes « terminé », l'onglet
  /// Téléchargements peut ne lire que les lignes actives (`enAttente`,
  /// `enCours`) et les échecs, et compter le reste avec [compterParStatut].
  Future<List<Telechargement>> chargerFile({
    Set<StatutTelechargement>? statuts,
  }) => _depotTelechargements.chargerFile(statuts: statuts);

  /// Nombre de lignes de la file par statut, en une seule requête ; chaque
  /// statut est présent (0 s'il n'a aucune ligne).
  ///
  /// Remplace le comptage après un [chargerFile] complet (ticket #21).
  Future<Map<StatutTelechargement, int>> compterParStatut() =>
      _depotTelechargements.compterParStatut();

  /// File d'un seul titre, dans l'ordre d'ajout ; si [statuts] est donné,
  /// seulement ces statuts.
  ///
  /// Pour la fiche d'un titre : lit les seules lignes de ce titre au lieu de
  /// toute la file (ticket #21, plus de 700 titres chez le client).
  Future<List<Telechargement>> chargerFileDuTitre(
    int idTitre, {
    Set<StatutTelechargement>? statuts,
  }) => _depotTelechargements.chargerFileTitre(idTitre, statuts: statuts);

  /// Ligne de file du chapitre [idChapitre], ou `null` s'il n'est pas dans
  /// la file (lecteur : une requête par clé au lieu de toute la file).
  Future<Telechargement?> chargerTelechargementDuChapitre(int idChapitre) =>
      _depotTelechargements.chargerParChapitre(idChapitre);

  /// Lignes de file de plusieurs chapitres : idChapitre → téléchargement,
  /// pour ceux de [idsChapitres] qui sont dans la file (les autres sont
  /// absents ; doublons ignorés). Lecture par lots, sans limite de nombre.
  Future<Map<int, Telechargement>> chargerTelechargementsDesChapitres(
    Iterable<int> idsChapitres,
  ) => _depotTelechargements.chargerParChapitres(idsChapitres);

  /// Ajoute un chapitre à la file (téléchargement manuel) et lance la file.
  ///
  /// Une demande manuelle relance aussi un chapitre que les règles ne
  /// relancent plus (trop d'échecs), et n'est pas retirée de la file par les
  /// règles pendant cette session.
  ///
  /// Lève une [ErreurService] pour un chapitre hébergé sur un site externe
  /// (`Chapitre.estExterne`) : il se lit sur ce site et n'a aucune page à
  /// télécharger (R4).
  Future<void> telechargerChapitre(int idChapitre) async {
    final chapitre = await _depotChapitres.chargerChapitre(idChapitre);
    if (chapitre != null && chapitre.estExterne) {
      throw const ErreurService(
        "Ce chapitre se lit sur le site de l'éditeur : il ne peut pas être "
        'téléchargé.',
      );
    }
    // Fichier importé : aucun site d'où le télécharger.
    if (chapitre != null && _estChapitreImporte(chapitre)) {
      throw const ErreurService(
        'Ce livre a été importé depuis un fichier : il ne se télécharge pas.',
      );
    }
    _demandesManuelles.add(idChapitre);
    _echecs.remove(idChapitre);
    final existant = await _depotTelechargements.chargerParChapitre(idChapitre);
    if (existant == null) {
      await _depotTelechargements.ajouterEnFile(idChapitre);
      Journal.actuel.info(
        CategorieJournal.telechargement,
        'Chapitre n°$idChapitre mis en file (demande manuelle)',
      );
    } else if (existant.statut == StatutTelechargement.echec) {
      await _depotTelechargements.enregistrerStatut(
        existant.id!,
        StatutTelechargement.enAttente,
      );
      Journal.actuel.info(
        CategorieJournal.telechargement,
        'Chapitre n°$idChapitre relancé (demande manuelle)',
      );
    }
    _signaler();
    unawaited(lancerTraitement());
  }

  /// Supprime un titre de la bibliothèque avec ses archives : à utiliser à
  /// la place de `ServiceBibliotheque.supprimerTitre`, qui laisserait les
  /// fichiers `.zip` sur l'appareil.
  ///
  /// Les archives sont effacées d'abord (et leurs chapitres marqués non
  /// téléchargés), puis la couverture enregistrée : si une suppression de
  /// fichier échoue, l'erreur remonte et le titre reste, pour pouvoir
  /// réessayer sans perdre la trace des fichiers. Un téléchargement en cours
  /// pour ce titre s'arrête à la page suivante (sa ligne de file disparaît
  /// avec le titre).
  ///
  /// Lève une [ErreurService] pendant un déplacement des archives (en cours
  /// ou inachevé) : archives et couverture sont peut-être déjà copiées
  /// ailleurs.
  Future<void> supprimerTitre(int idTitre) async {
    _verifierArchivesSurPlace();
    await _verifierAucunDeplacement();
    final chapitres = await _depotChapitres.chargerChapitres(idTitre);
    var archives = 0;
    for (final chapitre in chapitres) {
      final id = chapitre.id;
      final nomArchive = chapitre.nomArchive;
      if (id != null && nomArchive != null && _estChapitreImporte(chapitre)) {
        // Fichier importé : suppression du titre demandée explicitement par
        // le client, seul cas où son fichier est effacé.
        await _stockage.supprimerFichierImporte(nomArchive);
        archives++;
      } else if (id != null && chapitre.estTelecharge) {
        await supprimerTelechargement(id, signalerChangement: false);
        archives++;
      }
    }
    final titre = await _depotTitres.chargerTitre(idTitre);
    if (titre != null) {
      // Après les archives : le dossier du titre n'est retiré que vide.
      await _stockage.supprimerCouverture(titre);
    }
    await _depotTitres.supprimerTitre(idTitre);
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      'Titre n°$idTitre${titre == null ? '' : ' « ${titre.nom} »'} supprimé '
      'avec $archives archive(s)',
    );
    _signaler();
  }

  /// Supprime l'archive d'un chapitre et sa ligne de file.
  ///
  /// Si le chapitre est en cours de téléchargement, ce dernier s'arrête à la
  /// page suivante et son archive partielle est effacée (annulation). Un
  /// chapitre seulement en file (jamais téléchargé) perd sa ligne de file
  /// sans qu'aucune archive ne soit touchée.
  ///
  /// Lève une [ErreurService] (message clair) si le chapitre a une archive
  /// et qu'un déplacement des archives est en cours ou resté inachevé :
  /// l'archive est peut-être déjà copiée dans le nouveau dossier. Retirer de
  /// la file un chapitre sans archive reste possible.
  Future<void> supprimerTelechargement(
    int idChapitre, {
    bool signalerChangement = true,
  }) async {
    _verifierArchivesSurPlace();
    final avant = await _depotChapitres.chargerChapitre(idChapitre);
    // Fichier importé : ce n'est pas un téléchargement ; il ne disparaît
    // qu'avec son titre (ServiceFichiersImportes.supprimerImport).
    if (avant != null && _estChapitreImporte(avant)) {
      throw const ErreurService(
        "Ce livre a été importé depuis un fichier : supprimez le titre pour "
        "l'enlever de la bibliothèque.",
      );
    }
    if (avant != null && (avant.estTelecharge || avant.nomArchive != null)) {
      await _verifierAucunDeplacement();
    }
    // Ligne de file d'abord : un téléchargement qui se termine pendant cette
    // suppression ne peut plus s'enregistrer « terminé » (sa ligne a
    // disparu) et efface lui-même son archive. Dans l'ordre inverse, il
    // pourrait marquer le chapitre téléchargé juste après l'effacement.
    final ligne = await _depotTelechargements.chargerParChapitre(idChapitre);
    if (ligne?.id != null) {
      await _depotTelechargements.supprimerTelechargement(ligne!.id!);
    }
    final chapitre = await _depotChapitres.chargerChapitre(idChapitre);
    final nomArchive = chapitre?.nomArchive;
    if (nomArchive != null) {
      // Nom réellement écrit, enregistré au téléchargement : le seul sûr
      // quand le chapitre a des homonymes (`ch1.fr.2.zip`).
      await _stockage.supprimerArchive(nomArchive);
    } else if (chapitre != null && chapitre.estTelecharge) {
      // Chapitre téléchargé avant la migration 4 (pas de nom enregistré) :
      // seul le nom calculé est possible. Jamais pour un chapitre non
      // téléchargé : son nom calculé (`ch0.fr.zip` d'un oneshot, `ch1.fr.zip`
      // d'un autre groupe) est souvent l'archive d'un AUTRE chapitre.
      final contexte = await _chargerContexte(idChapitre);
      if (contexte != null) {
        await _stockage.supprimerChapitre(contexte.titre, contexte.chapitre);
      }
    }
    // Efface aussi le nom d'archive et la suppression prévue.
    await _depotChapitres.enregistrerArchive(idChapitre, null);
    // Place libérée : la mesure gardée pour la limite de taille ne vaut
    // plus (le même nom peut resservir à un futur téléchargement).
    if (nomArchive != null) _mesuresArchives.remove(nomArchive);
    _oublierOccupation();
    if (avant != null && (avant.estTelecharge || avant.nomArchive != null)) {
      Journal.actuel.info(
        CategorieJournal.telechargement,
        'Archive du chapitre n°$idChapitre supprimée'
        '${avant.dateSuppressionPrevue != null ? ' (suppression prévue)' : ''}',
      );
    } else if (ligne != null) {
      Journal.actuel.info(
        CategorieJournal.telechargement,
        'Chapitre n°$idChapitre retiré de la file',
      );
    }
    // Un chapitre supprimé n'a plus à être « gardé » : s'il est retéléchargé,
    // les règles s'appliquent à nouveau normalement.
    if (chapitre?.estGarde ?? false) {
      await _depotChapitres.marquerGarde(idChapitre, estGarde: false);
    }
    if (signalerChangement) {
      _signaler();
    }
  }

  /// Doublons téléchargés d'un titre : groupes de chapitres de même numéro
  /// et même langue (voir `PolitiqueTelechargement.trouverDoublons`), à
  /// montrer au client pour qu'il choisisse lesquels supprimer.
  Future<List<List<Chapitre>>> chargerDoublons(int idTitre) async =>
      PolitiqueTelechargement.trouverDoublons(
        await _depotChapitres.chargerChapitres(idTitre),
      );

  /// Retire de la file les téléchargements terminés (l'archive reste).
  Future<int> viderTermines() async {
    final nombre = await _depotTelechargements.supprimerTermines();
    _signaler();
    return nombre;
  }

  // ---------------------------------------------------------------- Lecture

  /// Nombre de pages d'un chapitre téléchargé (0 pour un chapitre texte).
  Future<int> compterPages(int idChapitre) async {
    final contexte = await _exigerContexte(idChapitre);
    return _stockage.compterPages(contexte.titre, contexte.chapitre);
  }

  /// Octets de la page [index] (à partir de 0), lus dans l'archive.
  Future<Uint8List> lirePage(int idChapitre, int index) async {
    final contexte = await _exigerContexte(idChapitre);
    return _stockage.lirePage(contexte.titre, contexte.chapitre, index);
  }

  /// Texte HTML d'un chapitre de roman, ou `null` s'il s'agit d'images.
  Future<String?> lireTexte(int idChapitre) async {
    final contexte = await _exigerContexte(idChapitre);
    return _stockage.lireTexte(contexte.titre, contexte.chapitre);
  }

  Future<_ContexteChapitre> _exigerContexte(int idChapitre) async {
    // Lecture d'une archive : refusée si les archives viennent d'être
    // déplacées (message clair plutôt que « pas téléchargé »).
    _verifierArchivesSurPlace();
    final contexte = await _chargerContexte(idChapitre);
    if (contexte == null) {
      throw const ErreurService('Ce chapitre n\'existe plus.');
    }
    return contexte;
  }

  Future<_ContexteChapitre?> _chargerContexte(int idChapitre) async {
    final chapitre = await _depotChapitres.chargerChapitre(idChapitre);
    final idTitre = chapitre?.idTitre;
    if (chapitre == null || idTitre == null) return null;
    final titre = await _depotTitres.chargerTitre(idTitre);
    // Étape 8 : le contenu d'un chapitre se demande au site d'où il vient
    // (un site secondaire peut être d'un autre type que le principal) ; un
    // chapitre sans site connu vient du site principal.
    final idSource = chapitre.idSource ?? titre?.idSource;
    if (titre == null || idSource == null) return null;
    final source = await _depotSources.chargerSource(idSource);
    if (source == null) return null;
    // Nom calculé de l'archive (repli quand aucun `nomArchive` n'est
    // enregistré, c'est-à-dire pour un nouveau téléchargement ou un chapitre
    // téléchargé avant la migration 4) : une langue vide est remplacée par
    // la première langue de la source (PLAYBOOK.md section 5), sinon par la
    // langue par défaut fixe (« fr ») et non par le réglage général, pour
    // que ce repli ne dépende pas d'un réglage qui peut changer. Dès que le
    // nom est enregistré, c'est lui qui sert à la lecture et à la
    // suppression.
    final langues = ServiceBibliotheque.languesPreferees(source);
    final chapitrePourChemin = chapitre.langue.isEmpty && langues.isNotEmpty
        ? chapitre.copierAvec(langue: langues.first)
        : chapitre;
    // LIMITE : le suffixe « (nom de la source) » prévu par le playbook en cas
    // de titres homonymes de sources différentes n'est pas encore appliqué.
    return _ContexteChapitre(chapitrePourChemin, titre, source);
  }

  // ------------------------------------------------------ Traitement file

  /// Lance le traitement de la file s'il n'est pas déjà en cours. Renvoie le
  /// traitement (déjà en cours ou nouveau) : les tests peuvent l'attendre.
  ///
  /// Si un autre isolat (tâche de fond Android ou application ouverte) tient
  /// le verrou de la file, rien n'est traité : un nouvel essai est prévu à
  /// l'expiration de ce verrou, et tout appel suivant réessaie aussi. Ne lève
  /// jamais d'erreur (elles sont journalisées) : l'appel peut être lancé sans
  /// être attendu.
  ///
  /// File en pause (changement du dossier des chapitres) : rien n'est lancé.
  ///
  /// Pendant un traitement, l'appel le réveille : le nombre de
  /// téléchargements simultanés est relu et les emplacements libres sont
  /// remplis tout de suite. À appeler après
  /// `ServiceParametres.enregistrerTelechargementsSimultanes`.
  Future<void> lancerTraitement() {
    // Une demande suit souvent une mise en file ou un changement de liste :
    // la priorité des favoris et la place occupée sont relues.
    _lignesFavorisEnAttente = null;
    _oublierOccupation();
    final enCours = _traitement;
    if (enCours != null) {
      // Demande notée même si la boucle est en train de finir : elle sera
      // servie par un nouveau passage ([_traiterFileTantQueDemande]).
      _relanceDemandee = true;
      _reveiller();
      return enCours;
    }
    if (_enPause) {
      return Future<void>.value();
    }
    _relance?.cancel();
    _relance = null;
    final nouveau = _traiterFileTantQueDemande().whenComplete(() {
      _traitement = null;
      _signaler();
    });
    _traitement = nouveau;
    return nouveau;
  }

  /// Traite la file, puis la retraite tant que [lancerTraitement] a été
  /// appelé pendant la fin du passage précédent ([_relanceDemandee]).
  ///
  /// Relance faite dans le même `Future` plutôt qu'après sa fin : celui qui
  /// attend [lancerTraitement] attend aussi le chapitre ajouté au dernier
  /// moment. Toujours borné : un passage de plus n'a lieu que si un appel
  /// est arrivé pendant le précédent (le drapeau est remis à `false` à
  /// chaque recherche d'un chapitre en attente), jamais en boucle seule.
  Future<void> _traiterFileTantQueDemande() async {
    try {
      do {
        _relanceDemandee = false;
        await _traiterFile();
      } while (_relanceDemandee && !_enPause && !_changements.isClosed);
      _relanceDemandee = false;
    } finally {
      // Une seule notification pour tout le traitement, passages suivants
      // compris : retirée quand plus rien ne se télécharge (file vide,
      // pause, attente du Wi-Fi, dossier perdu, verrou repris, erreur).
      // Réglage de l'arrière-plan oublié : relu au traitement suivant.
      // Remis à zéro ici, de façon synchrone, avant que `_traitement` ne
      // repasse à `null` : un [appliquerReglageArrierePlan] arrivé entre les
      // deux ne redémarre pas une notification que plus rien n'arrêterait.
      _chapitreCommenceDuTraitement = false;
      _arrierePlanDuTraitement = null;
      _arreterNotification();
    }
  }

  Future<void> _traiterFile() async {
    // Rend la main avant de commencer : `_traitement` est affecté avant
    // qu'une fin immédiate ne le remette à null.
    await Future<void>.value();
    if (_enPause) return;
    try {
      // Dossier des chapitres injoignable (NAS éteint) : la file attend, sans
      // rien demander aux sites ni compter d'échec.
      if (!await _dossierPretPourLaFile()) return;
      final verrou = await _prendreVerrou();
      if (verrou != null) {
        _planifierRelance(verrou);
        return;
      }
      try {
        _verrouPerdu = false;
        // Même contrôle qu'avant chaque chapitre, avant de toucher aux
        // archives partielles de l'ancien dossier.
        if (!await _dossierStablePourLaFile()) return;
        await _reprendreApresInterruption();
        await _traiterChapitresEnParallele();
      } finally {
        // Toujours après la fin de tous les chapitres en cours
        // (`_traiterChapitresEnParallele` les attend même en cas d'erreur) :
        // l'autre isolat ne doit pas reprendre la file pendant qu'on écrit.
        await _libererVerrou();
      }
    } catch (erreur, pile) {
      // Une erreur de base (par exemple une écriture concurrente de l'autre
      // isolat) ne doit pas remonter jusqu'à l'interface : la file sera
      // reprise au prochain lancement.
      Journal.actuel.erreur(
        CategorieJournal.telechargement,
        'Traitement de la file interrompu',
        erreur: erreur,
        pile: pile,
      );
    }
  }

  /// Cœur de la file, verrou pris : garde jusqu'à N chapitres en cours
  /// ([_chargerLimiteSimultanes]) et commence le suivant dès qu'un
  /// emplacement se libère, jusqu'à ce que la file soit vide ou qu'un
  /// contrôle demande l'arrêt. Ne rend la main qu'une fois **tous** les
  /// chapitres commencés terminés (même si une erreur de base interrompt la
  /// boucle) : le verrou reste ainsi tenu, et renouvelé page après page,
  /// tant qu'une archive est en cours d'écriture.
  ///
  /// Les contrôles d'avant chapitre de la file à un seul chapitre sont faits
  /// avant **chaque** réservation (pause, dossier réglé ou en déplacement,
  /// verrou, dossier joignable). Quand l'un d'eux échoue, aucun chapitre
  /// n'est plus commencé ; ceux en cours se terminent (comme le chapitre en
  /// cours d'avant), sauf verrou perdu, où ils s'arrêtent à leur page
  /// suivante.
  Future<void> _traiterChapitresEnParallele() async {
    final enCours = <Future<void>>{};
    var limite = await _chargerLimiteSimultanes();
    // Ligne de début écrite au premier chapitre réservé seulement : la file
    // est relancée à chaque lecture et à chaque application des règles, une
    // ligne par relance sans rien à télécharger noierait le journal.
    var debutAnnonce = false;
    // Plus aucun chapitre ne doit être commencé (pause, dossier changé ou
    // injoignable, verrou perdu, erreur inattendue).
    var arret = false;
    // Dossier des chapitres devenu injoignable pendant un chapitre.
    var dossierPerdu = false;
    _lignesFavorisEnAttente = null;
    _oublierOccupation();
    _refusDuPassage = 0;
    try {
      while (!_changements.isClosed) {
        // Les demandes arrivées jusqu'ici sont servies par le remplissage
        // qui suit (il relit la file) : seules les suivantes demandent un
        // nouveau passage. Après un arrêt, plus rien n'est rempli dans ce
        // passage : une demande arrivée pendant que les chapitres en cours
        // se terminent (Wi-Fi revenu, réglage désactivé, NAS revenu) doit
        // donc être gardée pour le passage suivant
        // ([_traiterFileTantQueDemande]), sinon les chapitres restants
        // attendraient sans surveillance ni nouvel essai. Toujours borné :
        // un passage de plus par demande reçue, qui refait tous les
        // contrôles et s'arrête de même si la cause de l'arrêt dure.
        if (!arret) _relanceDemandee = false;
        // Remplissage des emplacements libres.
        while (!arret && enCours.length < limite) {
          // Pause demandée pendant le traitement (changement du dossier) :
          // les chapitres en cours se terminent, aucun autre n'est commencé.
          // Verrou repris par l'autre isolat (vu par un chapitre en cours) :
          // on lui laisse la file.
          if (_enPause || _verrouPerdu) {
            arret = true;
            break;
          }
          // Réglages relus avant chaque chapitre : la pause est propre à cet
          // isolat, et une tâche de fond Android lancée avant un changement
          // de dossier écrirait sinon dans l'ancien dossier (ou pendant la
          // copie). Arrêt sans échec : le chapitre reste en attente.
          if (!await _dossierStablePourLaFile()) {
            arret = true;
            break;
          }
          // Renouvelé avant chaque chapitre ; si un autre isolat a repris le
          // verrou entre-temps (le nôtre avait expiré), on lui laisse la file
          // plutôt que d'écrire les mêmes archives que lui.
          if (!await _renouvelerVerrou(verifier: true)) {
            _verrouPerdu = true;
            arret = true;
            break;
          }
          // Le NAS peut s'éteindre au milieu d'une longue file : contrôle
          // avant chaque chapitre, avant toute requête vers le site.
          if (!await _dossierPretPourLaFile()) {
            arret = true;
            break;
          }
          // « Télécharger seulement en Wi-Fi » (ticket #15) : relu avant
          // chaque chapitre, avant toute requête vers le site. Refusé, aucun
          // chapitre n'est plus commencé (ceux en cours se terminent) et rien
          // n'est marqué en échec : la file attend le Wi-Fi.
          // LIMITE : le réseau n'est lu qu'avant de commencer un chapitre ;
          // un chapitre commencé en Wi-Fi se termine sur données mobiles si
          // le téléphone change de réseau entre-temps (choix du contrat :
          // pas d'interruption au milieu d'une archive).
          final reseau = await _verifierReseauPourLaFile();
          if (reseau == _DecisionReseau.attendreWifi) {
            arret = true;
            break;
          }
          // Réseau refusé mais rien en attente : fin normale du passage
          // (comme une file vide), sans réservation sur données mobiles.
          if (reseau == _DecisionReseau.fileVide) break;
          // Réservation atomique (en attente → en cours) : ni deux chapitres
          // en cours de ce traitement, ni les deux isolats (même s'ils se
          // croient tous deux propriétaires du verrou, voir la LIMITE plus
          // bas) ne peuvent prendre la même ligne. Les réservations de ce
          // traitement se font de plus une par une (chaque `await` ci-dessus
          // est fini avant la suivante). Les favoris passent avant les
          // autres titres ([_reserverSuivant]).
          final suivant = await _reserverSuivant();
          if (suivant == null) break;
          // Limite de taille du dossier (ticket #22) : vérifiée ici, avant
          // toute requête vers le site, et une ligne à la fois (chaque
          // décision voit les chapitres déjà commencés). Un chapitre refusé
          // passe en échec avec un message clair ; on passe au suivant.
          if (!await _verifierPlace(suivant, nombreEnCours: enCours.length)) {
            continue;
          }
          if (!debutAnnonce) {
            debutAnnonce = true;
            Journal.actuel.info(
              CategorieJournal.telechargement,
              "File de téléchargement : début, jusqu'à $limite chapitre(s) "
              'en même temps${_descriptionPlafond(limite)}',
            );
          }
          // Premier chapitre réellement commencé : notification affichée si
          // le client autorise le téléchargement en arrière-plan (sans effet
          // si elle l'est déjà, ou sans notification).
          await _demarrerNotificationSiAutorisee();
          late final Future<void> tache;
          tache =
              _executerChapitre(
                suivant,
                surDossierPerdu: () {
                  dossierPerdu = true;
                  arret = true;
                },
                surErreur: () => arret = true,
              ).whenComplete(() {
                enCours.remove(tache);
              });
          enCours.add(tache);
        }
        if (enCours.isEmpty) {
          if (!arret) {
            // File vide : les suppressions prévues échues pendant le
            // traitement (qui peut durer longtemps) sont faites maintenant.
            await _supprimerArchivesEchuesSansErreur();
            await _planifierRepriseSiNecessaire();
          }
          return;
        }
        // Attente de la fin d'un chapitre, ou d'un réveil
        // ([lancerTraitement] : chapitre ajouté, réglage changé). Jamais de
        // boucle active : sans l'un ou l'autre, rien n'est relu.
        final reveil = _reveil = Completer<void>();
        await Future.any<void>(<Future<void>>[...enCours, reveil.future]);
        _reveil = null;
        if (!arret) {
          // Réglage relu à chaque emplacement libéré (une lecture en base) :
          // la jauge des Paramètres s'applique sans redémarrer la file. Une
          // baisse laisse finir les chapitres en trop sans en commencer.
          final nouvelle = await _chargerLimiteSimultanes();
          if (nouvelle != limite) {
            Journal.actuel.info(
              CategorieJournal.telechargement,
              'File de téléchargement : $limite → $nouvelle chapitre(s) en '
              'même temps${_descriptionPlafond(nouvelle)}',
            );
            limite = nouvelle;
          }
        }
      }
    } finally {
      _reveil = null;
      // Copie : chaque fin de chapitre retire sa tâche de l'ensemble.
      await Future.wait<void>(enCours.toList());
      if (dossierPerdu) {
        // Dossier devenu injoignable pendant un chapitre : la file attend
        // son retour (un seul nouvel essai prévu).
        _planifierNouvelEssai(attenteNouvelEssaiDossierInaccessible);
      }
      // Limite de taille : un seul bilan et un seul signal par passage,
      // quel que soit le nombre de chapitres refusés.
      if (_refusDuPassage > 0) {
        Journal.actuel.info(
          CategorieJournal.telechargement,
          'Limite de taille du dossier des chapitres : $_refusDuPassage '
          'chapitre(s) refusé(s) faute de place'
          '${_refusNonPrioritaire ? ', les autres chapitres non prioritaires '
                    'restent en attente' : ''}',
        );
        _refusDuPassage = 0;
        _signaler();
      }
    }
  }

  /// Télécharge un chapitre réservé, pour [_traiterChapitresEnParallele].
  /// Ne lève jamais : [surDossierPerdu] est appelé si le dossier des
  /// chapitres est devenu injoignable, [surErreur] pour une erreur
  /// inattendue (qui arrêtait toute la file quand un seul chapitre était
  /// traité à la fois : même effet ici, plus aucun chapitre n'est commencé).
  Future<void> _executerChapitre(
    Telechargement telechargement, {
    required void Function() surDossierPerdu,
    required void Function() surErreur,
  }) async {
    try {
      if (!await _telecharger(telechargement)) surDossierPerdu();
    } catch (erreur, pile) {
      surErreur();
      Journal.actuel.erreur(
        CategorieJournal.telechargement,
        'Traitement de la file interrompu (chapitre n°'
        '${telechargement.idChapitre})',
        erreur: erreur,
        pile: pile,
      );
    } finally {
      // Réussi, en échec ou annulé : le chapitre compte comme traité.
      final id = telechargement.id;
      _noterChapitreTraiteNotification(
        id == null ? null : _nomsTitresEnCours.remove(id),
      );
    }
  }

  /// Réveille la boucle de la file si elle attend (voir [_reveil]).
  void _reveiller() {
    final reveil = _reveil;
    if (reveil != null && !reveil.isCompleted) reveil.complete();
  }

  /// Nombre de chapitres à télécharger en même temps : réglage du client,
  /// ramené au plafond de l'isolat ([_plafondEffectif]). Ne lève jamais :
  /// un réglage illisible vaut la valeur par défaut.
  Future<int> _chargerLimiteSimultanes() async {
    int reglage;
    try {
      reglage = await _serviceParametres.chargerTelechargementsSimultanes();
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.parametres,
        'Nombre de téléchargements simultanés illisible',
        erreur: erreur,
      );
      reglage = telechargementsSimultanesParDefaut;
    }
    // Bornes redites ici : un faux `ServiceParametres` (ou une future
    // version) ne doit jamais lancer 0 ou 1000 chapitres.
    final borne = reglage.clamp(
      telechargementsSimultanesMinimum,
      telechargementsSimultanesMaximum,
    );
    final plafond = _plafondEffectif();
    return plafond != null && plafond < borne ? plafond : borne;
  }

  /// Plafond des téléchargements simultanés de cet isolat, ou `null`.
  ///
  /// Celui passé au constructeur s'il existe ; sinon
  /// [telechargementsSimultanesTacheDeFond] dans la tâche de fond Android,
  /// reconnue à son journal (`JournalFichier` installé avec
  /// [nomIsolatFond] avant la construction des services).
  // LIMITE : sans plafond passé au constructeur, la tâche de fond n'est
  // reconnue que par son journal ; si celui-ci n'a pas pu être ouvert, elle
  // suit le réglage du client (32 au plus). Passer
  // `plafondTelechargementsSimultanes` depuis `executerTacheDeFond`
  // (lib/main.dart) supprimerait cette dépendance.
  int? _plafondEffectif() {
    final impose = _plafondSimultanes;
    if (impose != null) {
      return impose < telechargementsSimultanesMinimum
          ? telechargementsSimultanesMinimum
          : impose;
    }
    final journal = Journal.actuel;
    if (journal is JournalFichier && journal.nomIsolat == nomIsolatFond) {
      return telechargementsSimultanesTacheDeFond;
    }
    return null;
  }

  /// Précision du journal quand [limite] vient du plafond de l'isolat.
  String _descriptionPlafond(int limite) {
    final plafond = _plafondEffectif();
    return plafond != null && limite >= plafond
        ? ' (plafond de cet isolat : $plafond)'
        : '';
  }

  /// Remet en attente les téléchargements « en cours » et efface les
  /// archives partielles, **anciens** seulement (rien d'écrit depuis une
  /// durée de verrou). Appelé avec le verrou : un « en cours » ancien ne
  /// peut venir que d'un traitement interrompu (application tuée, tâche de
  /// fond arrêtée par Android). Un « en cours » récent peut être celui de
  /// l'autre isolat dans la fenêtre de course du verrou (voir la LIMITE plus
  /// bas) : sa progression est écrite à chaque page, il n'est donc pas
  /// touché.
  Future<void> _reprendreApresInterruption() async {
    await _depotTelechargements.reprendreApresInterruption(
      ancienneteMinimale: _dureeVerrou,
    );
    try {
      await _stockage.nettoyerFichiersPartiels(
        ancienneteMinimale: _dureeVerrou,
      );
    } catch (erreur) {
      // Un fichier partiel impossible à effacer ne doit pas bloquer la file :
      // l'écriture du même chapitre repartira de zéro.
      Journal.actuel.avertissement(
        CategorieJournal.stockage,
        'Nettoyage des archives partielles impossible',
        erreur: erreur,
      );
    }
  }

  // ------------------------------------------------- Verrou entre isolats

  // LIMITE : DepotParametres n'offre pas de compare-and-set atomique. La
  // prise du verrou se fait donc en trois temps : lecture, écriture, relecture
  // de contrôle. Fenêtre de course : si les deux isolats lisent le verrou
  // libre avant que l'un ou l'autre ne l'écrive, et que la relecture du
  // premier se fait avant l'écriture du second, les deux se croient
  // propriétaires. Le perdant s'en aperçoit au renouvellement suivant (avant
  // le chapitre suivant, ou entre deux pages d'un long chapitre) et
  // s'arrête. Un même chapitre n'est jamais pris par
  // les deux (DepotTelechargements.reserverProchain est atomique), et la
  // reprise après interruption ne touche que les « en cours » et `.zip.part`
  // anciens (rien d'écrit depuis une durée de verrou) : le chapitre en cours
  // de l'autre n'est donc ni remis en attente ni effacé. La fenêtre ne dure
  // que quelques millisecondes et ne s'ouvre que si la tâche de fond démarre
  // pile au lancement d'un traitement dans l'application.

  /// Essaie de prendre le verrou de la file. Renvoie `null` en cas de succès,
  /// sinon le verrou de l'autre propriétaire.
  Future<VerrouTelechargement?> _prendreVerrou() async {
    final actuel = await _serviceParametres.chargerVerrouTelechargement();
    if (actuel != null &&
        !actuel.estLibrePour(_identifiantVerrou, _maintenant())) {
      return actuel;
    }
    await _renouvelerVerrou(verifier: false);
    // Relecture de contrôle : si l'autre isolat a écrit juste après nous,
    // c'est lui qui garde la file.
    final relu = await _serviceParametres.chargerVerrouTelechargement();
    if (relu != null && relu.proprietaire != _identifiantVerrou) {
      return relu;
    }
    return null;
  }

  /// Repousse l'expiration du verrou. Avec [verifier], s'assure d'abord que
  /// le verrou est toujours à nous (ou libre) et renvoie `false` sinon.
  Future<bool> _renouvelerVerrou({required bool verifier}) async {
    if (verifier) {
      final actuel = await _serviceParametres.chargerVerrouTelechargement();
      if (actuel != null && actuel.proprietaire != _identifiantVerrou) {
        return false;
      }
    }
    final maintenant = _maintenant();
    await _serviceParametres.enregistrerVerrouTelechargement(
      VerrouTelechargement(
        proprietaire: _identifiantVerrou,
        expiration: maintenant.add(_dureeVerrou),
      ),
    );
    _dernierRenouvellement = maintenant;
    return true;
  }

  /// Renouvelle le verrou pendant un long chapitre (entre deux pages), au
  /// plus une fois par fraction de sa durée
  /// ([fractionRenouvellementVerrou]) pour ne pas écrire en base à chaque
  /// page.
  ///
  /// Renvoie `false` si le verrou a été perdu (notre verrou a expiré et
  /// l'autre isolat l'a repris) : le chapitre doit alors être abandonné.
  /// Continuer écrirait la même archive que l'autre isolat, qui reprendra
  /// ce chapitre à son tour (sa ligne « en cours » ne sera plus rafraîchie,
  /// donc vue comme interrompue).
  Future<bool> _renouvelerVerrouSiNecessaire() async {
    final dernier = _dernierRenouvellement;
    if (dernier != null &&
        _maintenant().difference(dernier) <
            _dureeVerrou ~/ fractionRenouvellementVerrou) {
      return true;
    }
    try {
      final garde = await _renouvelerVerrou(verifier: true);
      // Partagé par tous les chapitres en cours (voir [_verrouPerdu]).
      if (!garde) _verrouPerdu = true;
      return garde;
    } catch (erreur) {
      // Un renouvellement manqué (base momentanément occupée) ne doit pas
      // faire échouer le chapitre : le verrou reste valable jusqu'à son
      // expiration, et sera revérifié à la page suivante.
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Renouvellement du verrou impossible',
        erreur: erreur,
      );
      return true;
    }
  }

  /// Libère le verrou s'il est toujours à nous.
  Future<void> _libererVerrou() async {
    _dernierRenouvellement = null;
    try {
      final actuel = await _serviceParametres.chargerVerrouTelechargement();
      if (actuel?.proprietaire == _identifiantVerrou) {
        await _serviceParametres.supprimerVerrouTelechargement();
      }
    } catch (erreur) {
      // Le verrou expirera de lui-même.
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Libération du verrou de téléchargement impossible',
        erreur: erreur,
      );
    }
  }

  /// Prévoit un seul nouvel essai à l'expiration du verrou de l'autre
  /// isolat (au moins 5 s plus tard, au plus une durée de verrou) : l'autre
  /// a pu être tué, et la file ne doit pas rester bloquée jusqu'à la
  /// prochaine action du client. Une lecture en base par essai, sans réseau.
  void _planifierRelance(VerrouTelechargement verrou) {
    _planifierNouvelEssai(
      verrou.expiration.difference(_maintenant()) + margeNouvelEssaiVerrou,
    );
  }

  /// Après une file vidée : s'il reste des téléchargements « en cours » trop
  /// récents pour être repris (application tuée juste avant ce démarrage,
  /// ou chapitre de l'autre isolat), un seul nouvel essai est prévu une
  /// durée de verrou plus tard, quand ils seront assez anciens pour être
  /// repris s'ils sont vraiment abandonnés. Lecture en base seulement.
  Future<void> _planifierRepriseSiNecessaire() async {
    try {
      final enCours = await _depotTelechargements.chargerFile(
        statuts: <StatutTelechargement>{StatutTelechargement.enCours},
      );
      if (enCours.isNotEmpty) {
        _planifierNouvelEssai(_dureeVerrou + margeNouvelEssaiVerrou);
      }
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Contrôle des téléchargements en cours impossible',
        erreur: erreur,
      );
    }
  }

  /// Prévoit un seul nouvel essai de traitement après [attente] (ramenée
  /// entre 5 s et une durée de verrou un peu dépassée).
  void _planifierNouvelEssai(Duration demandee) {
    if (_changements.isClosed) return;
    const minimum = attenteMinimaleNouvelEssai;
    final maximum = _dureeVerrou + margeNouvelEssaiVerrou;
    final attente = demandee < minimum
        ? minimum
        : (demandee > maximum ? maximum : demandee);
    _relance?.cancel();
    _relance = Timer(attente, () {
      _relance = null;
      if (!_changements.isClosed) {
        unawaited(lancerTraitement());
      }
    });
  }

  DateTime _maintenant() => _horloge().toUtc();

  /// Télécharge un chapitre de la file. Ne lève jamais : toute erreur met le
  /// téléchargement en échec (ou est journalisée si même cela échoue).
  ///
  /// Exception : si le dossier des chapitres (choisi par le client) est
  /// injoignable, le téléchargement est remis en attente, sans échec ni
  /// compteur d'échecs, et la méthode renvoie `false` pour que la file
  /// s'arrête. Renvoie `true` dans tous les autres cas.
  Future<bool> _telecharger(Telechargement telechargement) async {
    final id = telechargement.id!;
    final idChapitre = telechargement.idChapitre;
    EcritureChapitre? ecriture;
    // Archive finalisée mais pas encore enregistrée en base : à effacer si
    // l'enregistrement échoue, sinon elle resterait sur le disque sans
    // qu'aucun chapitre ne la désigne.
    String? archiveOrpheline;
    // Durée et nombre de pages pour le journal (aide au diagnostic d'un site
    // lent ou d'un chapitre incomplet).
    final chrono = Stopwatch()..start();
    var nombrePages = 0;
    var description = 'chapitre n°$idChapitre';
    try {
      // Déjà « en cours » : la ligne a été réservée par reserverProchain().
      _signaler();

      final contexte = await _chargerContexte(idChapitre);
      // Chapitre disparu, ou devenu externe depuis sa mise en file (R4) :
      // la ligne est retirée sans rien demander au site.
      if (contexte == null || contexte.chapitre.estExterne) {
        await _depotTelechargements.supprimerTelechargement(id);
        Journal.actuel.info(
          CategorieJournal.telechargement,
          'Chapitre n°$idChapitre retiré de la file (disparu ou externe)',
        );
        return true;
      }
      // Pour la notification, après la fin de ce chapitre.
      _nomsTitresEnCours[id] = contexte.titre.nom;
      description =
          'chapitre n°$idChapitre (« ${contexte.titre.nom} » '
          'ch. ${_formaterNumero(contexte.chapitre.numero)} '
          '${contexte.chapitre.langue}, ${contexte.source.nom})';
      Journal.actuel.info(
        CategorieJournal.telechargement,
        'Téléchargement du $description : début',
      );
      final idSource = contexte.source.id;
      // Identifiants d'API du site (fournis par le client) : lus par la clé
      // primaire à chaque chapitre plutôt que gardés en mémoire, pour qu'un
      // changement fait dans « Sources » serve dès le chapitre suivant (une
      // requête locale de plus, négligeable à côté du téléchargement).
      final adaptateur = _fabriqueSources.creer(
        contexte.source,
        identifiantsApi: idSource == null
            ? null
            : await _depotSources.chargerIdentifiantsApi(idSource),
      );
      var contenu = await adaptateur.recupererContenu(
        contexte.chapitre.urlChapitre,
      );
      ecriture = await _stockage.ouvrirEcriture(
        contexte.titre,
        contexte.chapitre,
      );

      final texte = contenu.texteHtml;
      if (contenu.estTexte && texte != null) {
        await ecriture.ajouterTexte(texte);
      } else {
        final total = contenu.urlsImages.length;
        nombrePages = total;
        await _depotTelechargements.enregistrerProgression(
          id,
          nombrePagesFaites: 0,
          nombrePagesTotal: total,
        );
        for (var index = 0; index < total; index++) {
          final (octets, url, contenuAJour) = await _telechargerPage(
            contenu,
            index,
            adaptateur,
            contexte,
          );
          contenu = contenuAJour;
          await ecriture.ajouterPage(
            octets,
            extension: extensionImage(octets, url),
          );
          // La ligne a disparu (le client a annulé ou supprimé le titre) :
          // on s'arrête sans solliciter le site pour les pages restantes.
          if (!await _depotTelechargements.enregistrerProgression(
            id,
            nombrePagesFaites: index + 1,
          )) {
            throw const _Annulation();
          }
          // Verrou repris par l'autre isolat, vu par un autre chapitre en
          // cours (ou par celui-ci) : chaque chapitre s'arrête à sa page
          // suivante, sans attendre son propre renouvellement.
          if (_verrouPerdu || !await _renouvelerVerrouSiNecessaire()) {
            throw const _VerrouPerdu();
          }
          _signaler();
        }
      }
      // Nom réellement retenu par le stockage (`ch1.fr.2.zip` en cas de
      // doublon) : enregistré avec le statut, dans la même transaction, pour
      // que la lecture et la suppression retrouvent toujours cette archive.
      final nomArchive = ecriture.nomArchive;
      // Archive neuve (aucun nom déjà connu en base pour ce chapitre) : si
      // l'enregistrement du statut échoue, plus rien ne la référence et il
      // faut l'effacer. Un re-téléchargement réutilise au contraire le nom
      // enregistré : l'archive reste référencée par la base, on la garde.
      final estArchiveNeuve =
          contexte.chapitre.nomArchive == null &&
          !contexte.chapitre.estTelecharge;
      await ecriture.finaliser();
      ecriture = null;
      if (estArchiveNeuve) archiveOrpheline = nomArchive;
      if (!await _depotTelechargements.enregistrerStatut(
        id,
        StatutTelechargement.termine,
        nomArchive: nomArchive,
      )) {
        // Annulé pendant la toute dernière page : l'archive finie n'est
        // plus voulue et ne serait suivie par aucune ligne en base.
        archiveOrpheline = null;
        await _stockage.supprimerArchive(nomArchive);
        Journal.actuel.info(
          CategorieJournal.telechargement,
          'Téléchargement du $description annulé à la fin',
        );
        return true;
      }
      archiveOrpheline = null;
      _echecs.remove(idChapitre);
      // Nouvelle archive (ou réécrite sous le même nom) : la place occupée
      // a changé.
      _mesuresArchives.remove(nomArchive);
      _oublierOccupation();
      Journal.actuel.info(
        CategorieJournal.telechargement,
        'Téléchargement du $description : terminé en '
        '${_formaterDuree(chrono.elapsed)}, '
        '${contenu.estTexte ? 'texte' : '$nombrePages page(s)'}',
      );
    } on _Annulation {
      Journal.actuel.info(
        CategorieJournal.telechargement,
        'Téléchargement du $description annulé',
      );
      await _abandonner(ecriture);
    } on _VerrouPerdu {
      // L'autre isolat a repris la file : on efface seulement notre archive
      // partielle, sans toucher la ligne de file (c'est désormais à lui de
      // la gérer ; elle sera reprise comme interrompue).
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Téléchargement du $description abandonné : file reprise par '
        "l'autre isolat",
      );
      await _abandonner(ecriture);
    } catch (erreur, pile) {
      await _abandonner(ecriture);
      await _supprimerArchiveOrpheline(archiveOrpheline);
      if (await _estDossierDevenuInjoignable()) {
        // NAS éteint, partage déconnecté : le site n'y est pour rien. Le
        // chapitre retourne en attente (sans échec ni compteur) et la file
        // s'arrête jusqu'au retour du dossier.
        Journal.actuel.avertissement(
          CategorieJournal.telechargement,
          'Téléchargement du $description suspendu : dossier des chapitres '
          'inaccessible (NAS ?)',
          erreur: erreur,
        );
        try {
          await _depotTelechargements.enregistrerStatut(
            id,
            StatutTelechargement.enAttente,
          );
        } catch (erreurStatut) {
          // La ligne restera « en cours » et sera reprise comme interrompue.
          Journal.actuel.avertissement(
            CategorieJournal.telechargement,
            'Téléchargement n°$id non remis en attente',
            erreur: erreurStatut,
          );
        }
        await _actualiserAcces(
          nature: erreur is ErreurStockage ? erreur.nature : null,
        );
        return false;
      }
      _echecs.update(idChapitre, (n) => n + 1, ifAbsent: () => 1);
      // La pile n'est utile que pour une erreur inattendue : un refus du
      // site (`ErreurSource`) se comprend avec son message.
      Journal.actuel.erreur(
        CategorieJournal.telechargement,
        'Téléchargement du $description en échec après '
        '${_formaterDuree(chrono.elapsed)} (échec n°${_echecs[idChapitre]}) : '
        '${_messageErreur(erreur)}',
        erreur: erreur,
        pile: erreur is ErreurSource ? null : pile,
      );
      try {
        await _depotTelechargements.enregistrerStatut(
          id,
          StatutTelechargement.echec,
          messageErreur: _messageErreur(erreur),
        );
      } catch (erreurStatut) {
        // La ligne restera « en cours » et sera reprise au prochain
        // traitement.
        Journal.actuel.avertissement(
          CategorieJournal.telechargement,
          'Statut du téléchargement n°$id non enregistré',
          erreur: erreurStatut,
        );
      }
    } finally {
      _signaler();
    }
    return true;
  }

  /// `true` si l'échec d'un chapitre vient du dossier des chapitres choisi
  /// par le client, devenu injoignable.
  ///
  /// Le dossier est contrôlé **après** l'erreur, quelle qu'elle soit : une
  /// écriture coupée par la perte du partage remonte souvent comme une
  /// simple erreur d'écriture. À l'inverse, une erreur qui se dit « dossier
  /// introuvable » alors que le dossier racine répond (dossier du titre
  /// effacé à cet instant) reste un échec ordinaire : la remettre en attente
  /// relancerait le même chapitre sans fin. Toujours `false` pour le dossier
  /// par défaut, qui n'est jamais injoignable.
  Future<bool> _estDossierDevenuInjoignable() async {
    try {
      return await _dossierInjoignable();
    } catch (_) {
      return false;
    }
  }

  static Future<void> _abandonner(EcritureChapitre? ecriture) async {
    try {
      await ecriture?.abandonner();
    } catch (_) {
      // L'archive partielle sera effacée au début du prochain traitement.
    }
  }

  /// Efface une archive finalisée que la base ne référence pas (voir
  /// `archiveOrpheline` dans [_telecharger]), sans lever : on est déjà dans
  /// un chemin d'échec.
  Future<void> _supprimerArchiveOrpheline(String? nomArchive) async {
    if (nomArchive == null) return;
    try {
      await _stockage.supprimerArchive(nomArchive);
    } catch (erreur) {
      // LIMITE : l'archive reste sur le disque sans chapitre associé ; elle
      // sera remplacée si ce chapitre est retéléchargé sous le même nom.
      Journal.actuel.avertissement(
        CategorieJournal.stockage,
        'Archive orpheline $nomArchive non effacée',
        erreur: erreur,
      );
    }
  }

  /// Télécharge une page. Sur MangaDex, une adresse d'images expirée (403
  /// après 15 minutes) ou un nœud MangaDex@Home en panne est remplacée une
  /// fois en redemandant le contenu du chapitre (règle de la documentation).
  Future<(Uint8List, String, ContenuChapitre)> _telechargerPage(
    ContenuChapitre contenu,
    int index,
    SourceSite adaptateur,
    _ContexteChapitre contexte,
  ) async {
    var contenuCourant = contenu;
    for (var essai = 0; essai < nombreEssaisParPage; essai++) {
      final url = contenuCourant.urlsImages[index];
      try {
        final octets = await _recupererImage(url, contenuCourant, contexte);
        return (octets, url, contenuCourant);
      } on ErreurSource catch (erreur) {
        final dernierEssai = essai >= nombreEssaisParPage - 1;
        if (dernierEssai || !_peutRenouvelerAdresse(url, erreur, contexte)) {
          rethrow;
        }
        contenuCourant = await adaptateur.recupererContenu(
          contexte.chapitre.urlChapitre,
        );
        if (contenuCourant.urlsImages.length <= index) {
          throw ErreurSource(
            url,
            'Le chapitre a changé pendant le téléchargement.',
            cause: erreur,
          );
        }
      }
    }
    // Inatteignable : la boucle renvoie ou relance toujours.
    throw StateError('Téléchargement de page interrompu');
  }

  Future<Uint8List> _recupererImage(
    String url,
    ContenuChapitre contenu,
    _ContexteChapitre contexte,
  ) async {
    final uri = Uri.parse(url);
    if (_estImageMangaDexAtHome(url, contexte)) {
      // Une seule tentative : chaque échec doit être signalé, puis on change
      // de serveur plutôt que d'insister (documentation MangaDex).
      try {
        final reponse = await _client.recupererOctetsAvecDetails(
          uri,
          userAgent: userAgentApplication,
          nouvellesTentatives: 0,
          // Une page d'erreur HTML servie en 200 n'est pas une page du
          // chapitre : signalée comme un échec, puis nœud renouvelé.
          exigerImage: true,
        );
        unawaited(_signalement.signalerReussite(url, reponse));
        return reponse.octets;
      } on ErreurSource catch (erreur) {
        unawaited(_signalement.signalerEchec(url, erreur));
        rethrow;
      }
    }
    return _client.recupererOctets(
      uri,
      referer: contenu.urlReferer ?? contexte.source.urlBase,
      // Pas de User-Agent précisé : `ClientHttpPoli` envoie celui de
      // l'application à tous les sites (tâche T1), ce qu'exigent aussi tous
      // les serveurs MangaDex (`uploads.mangadex.org`, E10).
      // Une page anti-robot HTML servie en 200 (E10) ne doit jamais être
      // écrite dans l'archive comme une page du chapitre. Une image servie
      // sans `Content-Type` `image/*` est reconnue par ses octets
      // (`detecterFormatImage`, retour X1 de la 0.2.1-test).
      exigerImage: true,
    );
  }

  /// `true` si [url] est une page servie par un nœud MangaDex@Home : chapitre
  /// d'une source MangaDex **et** adresse hors `mangadex.org`.
  ///
  /// `SignalementMangaDex.estServeurMangaDexAtHome` ne regarde que l'adresse
  /// (« base url that doesn't contain mangadex.org ») : seule, elle prenait
  /// les images de tous les autres sites (Madara, Scan-Manga…) pour des
  /// nœuds MangaDex@Home. Chacune était alors signalée à
  /// `api.mangadex.network` (une requête de plus par page, vers un tiers qui
  /// n'a rien servi) et téléchargée sans nouvelle tentative.
  static bool _estImageMangaDexAtHome(String url, _ContexteChapitre contexte) =>
      contexte.source.typeSource == TypeSource.mangaDex &&
      SignalementMangaDex.estServeurMangaDexAtHome(url);

  /// `true` si un échec sur [url] justifie de redemander les adresses des
  /// images : tout échec d'un nœud MangaDex@Home (nœud en panne), ou un 403
  /// sur une autre adresse MangaDex (adresse expirée). Les autres sites ne
  /// renouvellent pas leurs adresses : réessayer serait inutile.
  static bool _peutRenouvelerAdresse(
    String url,
    ErreurSource erreur,
    _ContexteChapitre contexte,
  ) {
    if (_estImageMangaDexAtHome(url, contexte)) return true;
    final hote = Uri.tryParse(url)?.host ?? '';
    final estMangaDex =
        contexte.source.typeSource == TypeSource.mangaDex ||
        SourceMangaDex.estServeurMangaDex(hote);
    return estMangaDex && erreur.codeStatut == 403;
  }

  static String _messageErreur(Object erreur) {
    if (erreur is ErreurSource) return erreur.message;
    if (erreur is ErreurService) return erreur.message;
    return erreur.toString();
  }

  /// Numéro de chapitre lisible pour le journal : `12` plutôt que `12.0`.
  static String _formaterNumero(double numero) =>
      numero == numero.truncateToDouble() && numero.isFinite
      ? numero.toInt().toString()
      : numero.toString();

  /// Durée lisible pour le journal : `850 ms` ou `12,4 s`.
  static String _formaterDuree(Duration duree) {
    final ms = duree.inMilliseconds;
    if (ms < Duration.millisecondsPerSecond) return '$ms ms';
    return '${(ms / Duration.millisecondsPerSecond).toStringAsFixed(1).replaceAll('.', ',')} s';
  }
}
