/// Réglages du client (écran Paramètres) : noms des clés et valeurs par
/// défaut. Le stockage est assuré par `DepotParametres`.
library;

import '../donnees/depot_parametres.dart';
import '../modeles/constantes.dart';
import '../modeles/journal.dart';
import 'constantes_services.dart';
import 'erreur_service.dart';
import 'planification_mises_a_jour.dart';
import 'politique_telechargement.dart';
import 'verrou_telechargement.dart';

/// Thème de l'interface choisi par le client (Paramètres).
enum ModeTheme {
  /// Suit le thème clair ou sombre du système (par défaut).
  systeme,

  /// Toujours clair.
  clair,

  /// Toujours sombre.
  sombre,
}

/// Lancement de l'application à l'ouverture de la session (Paramètres,
/// ordinateur seulement).
enum ModeDemarrage {
  /// Pas de lancement automatique (par défaut).
  desactive,

  /// Lancement avec la fenêtre affichée.
  pleineFenetre,

  /// Lancement caché : seule l'icône de la zone de notification apparaît.
  iconeMasquee,
}

/// Lecture et écriture des réglages, avec leurs valeurs par défaut.
class ServiceParametres {
  /// Crée le service.
  const ServiceParametres(this._depot);

  final DepotParametres _depot;

  /// Clé : chapitres lus gardés pour un favori.
  static const String cleFavorisLusConserves =
      'telechargement.favoris.lus_conserves';

  /// Clé : chapitres téléchargés au départ pour un titre suivi.
  static const String cleSuivisInitial = 'telechargement.suivis.initial';

  /// Clé : chapitres gardés jusqu'au dernier lu pour un titre suivi.
  static const String cleSuivisAvant = 'telechargement.suivis.avant';

  /// Clé : chapitres téléchargés après le dernier lu pour un titre suivi.
  static const String cleSuivisApres = 'telechargement.suivis.apres';

  /// Clé : nombre de recherches de mises à jour par jour (1 à 24).
  static const String cleVerificationsParJour = 'mises_a_jour.par_jour';

  /// Clé : date (UTC, ISO 8601) de la dernière recherche de mises à jour.
  static const String cleDerniereVerification = 'mises_a_jour.derniere';

  /// Clé : langues de lecture du client (« fr,en »).
  static const String cleLangues = 'langues.preferees';

  /// Langues de lecture tant que le client n'a rien choisi.
  static const List<String> languesParDefaut = languesParDefautClient;

  /// Nombre maximal de langues retenues (borne raisonnable : au-delà, le
  /// filtre de MangaDex n'a plus d'intérêt).
  static const int nombreMaximalLangues = 10;

  /// Clé : verrou de la file de téléchargement (propriétaire et expiration),
  /// partagé entre l'application et la tâche de fond Android. Ce n'est pas un
  /// réglage du client mais la table `parametres` est le seul stockage commun
  /// aux deux isolats.
  static const String cleVerrouTelechargement = 'telechargement.verrou';

  /// Clé : dossier des chapitres téléchargés choisi par le client (chemin
  /// complet : disque local, lecteur réseau, chemin UNC, dossier monté).
  /// Absente (valeur par défaut) : dossier par défaut de l'application.
  ///
  /// Lue au démarrage seulement (`ServiceDossierChapitres.creerStockage`) :
  /// un changement s'applique au prochain démarrage. Écrite par
  /// `ServiceDossierChapitres.changerDossierChapitres`.
  // Pas de méthode d'instance ici : `ServiceParametres` est implémenté par de
  // faux services dans les tests de l'interface, qui devraient tous suivre ;
  // la lecture et l'écriture passent par `ServiceDossierChapitres`.
  static const String cleDossierChapitres = 'telechargement.dossier';

  /// Clé : dossier vers lequel un déplacement des archives a commencé sans
  /// se terminer (erreur, application fermée). Tant qu'elle existe, le
  /// contrôle des archives manquantes au démarrage est suspendu : les
  /// archives déjà déplacées ne sont pas perdues, elles sont dans ce
  /// dossier.
  static const String cleDeplacementDossierEnCours =
      'telechargement.dossier.deplacement_en_cours';

  /// Clé : « Journal détaillé (débogage) », entier 1 (activé) ou 0
  /// (désactivé, par défaut). Activé, le journal de fichier garde aussi les
  /// entrées de débogage.
  ///
  /// Lue et écrite par `ServiceJournal` (même raison que
  /// [cleDossierChapitres] : pas de nouvelle méthode d'instance ici, que
  /// tous les faux `ServiceParametres` des tests de l'interface devraient
  /// suivre).
  static const String cleJournalDetaille = 'journal.detaille';

  /// Valeur maximale acceptée pour une limite, pour éviter qu'une faute de
  /// frappe (1000 au lieu de 10) ne lance des centaines de téléchargements.
  static const int limiteMaximale = 500;

  /// Valeur minimale d'une limite de téléchargement (« favoris : lus
  /// gardés », « suivis : au départ ») : 0 veut dire aucun chapitre.
  static const int limiteMinimale = 0;

  /// Valeur minimale de « avant » et « après » des suivis (jauge des
  /// Paramètres) : voir `minimumSuivisAvantApres`.
  static const int limiteMinimaleSuivisAvantApres = minimumSuivisAvantApres;

  /// Réglages de téléchargement (valeurs par défaut si rien n'est enregistré
  /// ou si une valeur est illisible).
  Future<ReglagesTelechargement> chargerReglagesTelechargement() async {
    const defaut = ReglagesTelechargement();
    Future<int> lire(
      String cle,
      int valeurParDefaut, {
      int minimum = limiteMinimale,
    }) async {
      final valeur = await _depot.chargerEntier(cle);
      if (valeur == null || valeur < minimum || valeur > limiteMaximale) {
        return valeurParDefaut;
      }
      return valeur;
    }

    return ReglagesTelechargement(
      favorisLusConserves: await lire(
        cleFavorisLusConserves,
        defaut.favorisLusConserves,
      ),
      suivisInitial: await lire(cleSuivisInitial, defaut.suivisInitial),
      suivisAvant: await lire(
        cleSuivisAvant,
        defaut.suivisAvant,
        minimum: minimumSuivisAvantApres,
      ),
      suivisApres: await lire(
        cleSuivisApres,
        defaut.suivisApres,
        minimum: minimumSuivisAvantApres,
      ),
    );
  }

  /// Enregistre les réglages de téléchargement. Les valeurs sont ramenées
  /// entre 0 et [limiteMaximale] ; « avant » et « après » des suivis valent
  /// au moins [minimumSuivisAvantApres].
  Future<void> enregistrerReglagesTelechargement(
    ReglagesTelechargement reglages,
  ) async {
    int borner(int valeur) => valeur.clamp(limiteMinimale, limiteMaximale);
    int bornerAvantApres(int valeur) =>
        valeur.clamp(limiteMinimaleSuivisAvantApres, limiteMaximale);
    await _depot.enregistrerEntier(
      cleFavorisLusConserves,
      borner(reglages.favorisLusConserves),
    );
    await _depot.enregistrerEntier(
      cleSuivisInitial,
      borner(reglages.suivisInitial),
    );
    await _depot.enregistrerEntier(
      cleSuivisAvant,
      bornerAvantApres(reglages.suivisAvant),
    );
    await _depot.enregistrerEntier(
      cleSuivisApres,
      bornerAvantApres(reglages.suivisApres),
    );
    _journaliser(
      'téléchargement : favoris ${borner(reglages.favorisLusConserves)} '
      'lus gardés, suivis ${borner(reglages.suivisInitial)} au départ, '
      '${bornerAvantApres(reglages.suivisAvant)} avant, '
      '${bornerAvantApres(reglages.suivisApres)} après',
    );
  }

  /// Note un réglage modifié dans le journal (valeurs seulement : aucun
  /// réglage du client n'est une donnée sensible).
  static void _journaliser(String description) =>
      Journal.actuel.info(CategorieJournal.parametres, 'Réglage $description');

  /// Remet les réglages de téléchargement à leurs valeurs par défaut.
  Future<void> reinitialiserReglagesTelechargement() async {
    for (final cle in <String>[
      cleFavorisLusConserves,
      cleSuivisInitial,
      cleSuivisAvant,
      cleSuivisApres,
    ]) {
      await _depot.supprimer(cle);
    }
    _journaliser('téléchargement : valeurs par défaut rétablies');
  }

  /// Clé : « Archive complète » (retour du client sur la 0.2.1-test, X7).
  /// Activée, **tous** les chapitres connus de **tous** les titres de la
  /// bibliothèque sont voulus (une version par numéro, dans les langues du
  /// client), et aucune archive n'est supprimée automatiquement : le dossier
  /// des chapitres (en général un NAS) garde tout, au cas où les sites
  /// retireraient des chapitres. Voir `PolitiqueTelechargement.archiveComplete`.
  ///
  /// Enregistrée comme un entier (1 activée, 0 désactivée) : la table
  /// `parametres` ne stocke que du texte, et `DepotParametres` sait déjà lire
  /// et écrire les entiers.
  static const String cleArchiveComplete = 'telechargement.archive_complete';

  /// « Archive complète » tant que le client n'a rien choisi : désactivée
  /// (les règles favoris / suivis s'appliquent).
  static const bool archiveCompleteParDefaut = false;

  /// `true` si le client a activé « Archive complète » ([cleArchiveComplete]).
  /// Une valeur illisible vaut [archiveCompleteParDefaut].
  Future<bool> chargerArchiveComplete() async {
    final valeur = await _depot.chargerEntier(cleArchiveComplete);
    // Toute valeur autre que 0 ou 1 (écrite à la main, base abîmée) est
    // ignorée : activer l'archive complète par erreur lancerait des milliers
    // de téléchargements.
    if (valeur == 1) return true;
    if (valeur == 0) return false;
    return archiveCompleteParDefaut;
  }

  /// Active ou désactive « Archive complète » ([cleArchiveComplete]).
  ///
  /// N'applique pas les règles : l'appelant lance ensuite
  /// `ServiceTelechargement.appliquerReglesATous` (mise en file de tous les
  /// chapitres à l'activation ; à la désactivation, les archives qui ne sont
  /// plus voulues passent en suppression différée, après la durée de
  /// [chargerDelaiSuppression]).
  Future<void> enregistrerArchiveComplete(bool active) async {
    await _depot.enregistrerEntier(cleArchiveComplete, active ? 1 : 0);
    _journaliser('« Archive complète » ${active ? 'activée' : 'désactivée'}');
  }

  /// Clé : nombre de chapitres téléchargés en même temps (jauge des
  /// Paramètres, de [minimumTelechargementsSimultanes] à
  /// [maximumTelechargementsSimultanes]).
  static const String cleTelechargementsSimultanes =
      'telechargement.simultanes';

  /// Téléchargements simultanés tant que le client n'a rien choisi.
  static const int telechargementsSimultanesParDefautClient =
      telechargementsSimultanesParDefaut;

  /// Borne basse de la jauge : un chapitre à la fois.
  static const int minimumTelechargementsSimultanes =
      telechargementsSimultanesMinimum;

  /// Borne haute de la jauge (demande du client).
  static const int maximumTelechargementsSimultanes =
      telechargementsSimultanesMaximum;

  /// Nombre de chapitres téléchargés en même temps
  /// ([telechargementsSimultanesParDefautClient] si rien n'est enregistré ou
  /// si la valeur est hors bornes).
  ///
  /// Relu par `ServiceTelechargement` au début de chaque traitement de la
  /// file et à chaque relance (`lancerTraitement`) : pas de cache à
  /// invalider, la tâche de fond Android voit aussi le choix du client.
  Future<int> chargerTelechargementsSimultanes() async {
    final valeur = await _depot.chargerEntier(cleTelechargementsSimultanes);
    // Une valeur hors bornes (écrite à la main, base abîmée) est ignorée
    // plutôt que ramenée à la borne : 1000 deviendrait sinon 32 sans que le
    // client l'ait choisi.
    if (valeur == null ||
        valeur < minimumTelechargementsSimultanes ||
        valeur > maximumTelechargementsSimultanes) {
      return telechargementsSimultanesParDefautClient;
    }
    return valeur;
  }

  /// Enregistre le nombre de téléchargements simultanés (ramené entre
  /// [minimumTelechargementsSimultanes] et
  /// [maximumTelechargementsSimultanes]).
  ///
  /// Pour qu'un traitement déjà en cours en tienne compte tout de suite,
  /// l'appelant relance ensuite `ServiceTelechargement.lancerTraitement` (qui
  /// relit le réglage sans lancer de second traitement).
  Future<void> enregistrerTelechargementsSimultanes(int nombre) async {
    final borne = nombre.clamp(
      minimumTelechargementsSimultanes,
      maximumTelechargementsSimultanes,
    );
    await _depot.enregistrerEntier(cleTelechargementsSimultanes, borne);
    _journaliser('téléchargement : $borne chapitre(s) en même temps');
  }

  // ------------------------------------- Téléchargement en Wi-Fi seulement

  /// Clé : « Télécharger seulement en Wi-Fi » (ticket #15, Android), entier
  /// 1 (activé) ou 0 (désactivé). Activé, la file de téléchargement attend
  /// un réseau non facturé avant de commencer chaque chapitre
  /// (`ServiceTelechargement`, `CanalReseau`). Android, Windows et Linux
  /// (0.8.0) ; sans effet si le type de réseau est inconnu.
  static const String cleTelechargementWifiSeulement =
      'telechargement.wifi_seulement';

  /// « Télécharger seulement en Wi-Fi » tant que le client n'a rien choisi :
  /// désactivé (comportement des versions précédentes).
  static const bool telechargementWifiSeulementParDefaut = false;

  /// `true` si le client a activé « Télécharger seulement en Wi-Fi »
  /// ([cleTelechargementWifiSeulement]). Une valeur illisible vaut
  /// [telechargementWifiSeulementParDefaut].
  ///
  /// Relu avant chaque chapitre de la file (pas de cache) : la tâche de fond
  /// Android voit aussi le choix du client.
  Future<bool> chargerTelechargementWifiSeulement() async {
    final valeur = await _depot.chargerEntier(cleTelechargementWifiSeulement);
    // Même lecture stricte que [chargerArchiveComplete] : seule une valeur
    // écrite par l'application compte.
    if (valeur == 1) return true;
    if (valeur == 0) return false;
    return telechargementWifiSeulementParDefaut;
  }

  /// Active ou désactive « Télécharger seulement en Wi-Fi »
  /// ([cleTelechargementWifiSeulement]).
  ///
  /// N'agit pas sur la file : l'appelant lance ensuite
  /// `ServiceTelechargement.reprendreSiReseauPermis` (une désactivation fait
  /// repartir tout de suite une file qui attendait le Wi-Fi).
  Future<void> enregistrerTelechargementWifiSeulement(bool actif) async {
    await _depot.enregistrerEntier(
      cleTelechargementWifiSeulement,
      actif ? 1 : 0,
    );
    _journaliser(
      '« Télécharger seulement en Wi-Fi » ${actif ? 'activé' : 'désactivé'}',
    );
  }

  // ------------------------------------- Téléchargement en arrière-plan

  /// Clé : « Télécharger automatiquement en arrière-plan » (0.8.1, retour
  /// du client sur la 0.8.0), entier 1 (autorisé) ou 0 (refusé). Remplace la
  /// question posée après le premier téléchargement : autorisé, la file
  /// garde l'application en vie (service de premier plan Android, avec sa
  /// notification) et la tâche de fond Android télécharge aussi ; refusé, on
  /// ne télécharge que tant que l'application est ouverte. Dans les deux
  /// cas, les réglages de stockage et de données (Wi-Fi seulement, taille
  /// maximale, conservation, téléchargements simultanés) restent appliqués.
  static const String cleTelechargementArrierePlan =
      'telechargement.arriere_plan';

  /// Autorisé tant que le client n'a rien choisi (décision du client,
  /// 2026-12-13) : les téléchargements automatiques continuent comme avant
  /// la 0.8.1 ; le client peut les couper dans les Paramètres.
  static const bool telechargementArrierePlanParDefaut = true;

  /// `true` si le client autorise le téléchargement automatique en
  /// arrière-plan ([cleTelechargementArrierePlan]). Une valeur illisible
  /// vaut [telechargementArrierePlanParDefaut].
  ///
  /// Sans cache : la tâche de fond Android (autre isolat) voit aussi le
  /// choix du client.
  Future<bool> chargerTelechargementArrierePlan() async {
    final valeur = await _depot.chargerEntier(cleTelechargementArrierePlan);
    // Lecture stricte, comme les autres réglages oui/non : seule une valeur
    // écrite par l'application compte.
    if (valeur == 1) return true;
    if (valeur == 0) return false;
    return telechargementArrierePlanParDefaut;
  }

  /// Autorise ou refuse le téléchargement automatique en arrière-plan
  /// ([cleTelechargementArrierePlan]).
  ///
  /// N'agit pas sur la file : l'appelant lance ensuite
  /// `ServiceTelechargement.appliquerReglageArrierePlan` pour qu'une file en
  /// cours en tienne compte tout de suite.
  Future<void> enregistrerTelechargementArrierePlan(bool autorise) async {
    await _depot.enregistrerEntier(
      cleTelechargementArrierePlan,
      autorise ? 1 : 0,
    );
    _journaliser(
      'Téléchargement automatique en arrière-plan '
      '${autorise ? 'autorisé' : 'refusé'}',
    );
  }

  // ------------------------------------------- Notification des téléchargements
  // 0.8.0 : question posée par l'application ; depuis la 0.8.2 : retient que
  // la demande d'Android (autorisation des notifications) a été faite une
  // fois au démarrage, quand le réglage [cleTelechargementArrierePlan] est
  // activé.

  /// Clé : `true` une fois la demande d'autorisation des notifications faite
  /// (question de l'application en 0.8.0, demande d'Android au démarrage
  /// depuis la 0.8.2), quelle que soit la réponse. Elle n'est ainsi jamais
  /// refaite à chaque lancement.
  static const String cleNotificationsProposees = 'notifications.proposees';

  /// Demande pas encore faite tant que rien n'est enregistré.
  static const bool notificationsProposeesParDefaut = false;

  /// `true` si la demande d'autorisation des notifications a déjà été faite
  /// ([cleNotificationsProposees]). Une valeur illisible vaut
  /// [notificationsProposeesParDefaut].
  Future<bool> chargerNotificationsProposees() async {
    final valeur = await _depot.chargerEntier(cleNotificationsProposees);
    // Lecture stricte, comme les autres réglages oui/non : seule une valeur
    // écrite par l'application compte.
    if (valeur == 1) return true;
    if (valeur == 0) return false;
    return notificationsProposeesParDefaut;
  }

  /// Retient que la demande d'autorisation des notifications a été faite
  /// ([proposees] `true`), ou l'oublie pour la refaire (`false`).
  Future<void> enregistrerNotificationsProposees(bool proposees) async {
    await _depot.enregistrerEntier(
      cleNotificationsProposees,
      proposees ? 1 : 0,
    );
    _journaliser(
      "Demande d'autorisation des notifications "
      '${proposees ? 'faite' : 'à refaire'}',
    );
  }

  // ------------------------------------- Taille maximale du dossier des chapitres

  /// Clé : taille maximale du dossier des chapitres, en mégaoctets (ticket
  /// #22, décision du client du 2026-12-06). Absente : pas de limite.
  ///
  /// Quand la limite est atteinte, un nouveau chapitre d'un favori fait
  /// supprimer les chapitres les plus anciens des titres seulement suivis ;
  /// un chapitre d'un titre seulement suivi attend que de la place se
  /// libère (`ServiceTelechargement`, `LimiteTailleChapitres`). Sans effet
  /// en « Archive complète » ([cleArchiveComplete]) : le NAS garde tout.
  static const String cleTailleMaximaleChapitres =
      'telechargement.taille_maximale_mo';

  /// Plus petite limite acceptée (100 Mo) : en dessous, à peine quelques
  /// chapitres tiendraient et les favoris supprimeraient sans cesse ceux
  /// des suivis.
  static const int tailleMaximaleChapitresMinimumMo = 100;

  /// Plus grande limite acceptée (10 To) : une faute de frappe ne doit pas
  /// produire un nombre absurde, et aucun disque personnel ne la dépasse.
  static const int tailleMaximaleChapitresMaximumMo = 10 * 1024 * 1024;

  /// Taille maximale du dossier des chapitres en mégaoctets, ou `null` si le
  /// client n'a pas fixé de limite (par défaut) ou si la valeur enregistrée
  /// est hors bornes.
  ///
  /// Relue avant chaque chapitre de la file (pas de cache) : la tâche de fond
  /// Android voit aussi le choix du client.
  Future<int?> chargerTailleMaximaleChapitresMo() async {
    final valeur = await _depot.chargerEntier(cleTailleMaximaleChapitres);
    // Valeur hors bornes (écrite à la main, base abîmée) : pas de limite,
    // plutôt qu'une limite minuscule qui supprimerait des chapitres.
    if (valeur == null ||
        valeur < tailleMaximaleChapitresMinimumMo ||
        valeur > tailleMaximaleChapitresMaximumMo) {
      return null;
    }
    return valeur;
  }

  /// Enregistre la taille maximale du dossier des chapitres, en mégaoctets
  /// (l'interface convertit les Go : 1 Go = 1024 Mo), ramenée entre
  /// [tailleMaximaleChapitresMinimumMo] et
  /// [tailleMaximaleChapitresMaximumMo]. `null` (ou 0, ou négatif) retire la
  /// limite.
  ///
  /// N'agit pas sur la file : l'appelant relance ensuite
  /// `ServiceTelechargement.appliquerReglesATous` pour que les chapitres
  /// refusés faute de place soient réessayés avec la nouvelle limite.
  Future<void> enregistrerTailleMaximaleChapitresMo(int? mo) async {
    if (mo == null || mo <= 0) {
      await _depot.supprimer(cleTailleMaximaleChapitres);
      _journaliser('taille maximale des chapitres : aucune limite');
      return;
    }
    final borne = mo.clamp(
      tailleMaximaleChapitresMinimumMo,
      tailleMaximaleChapitresMaximumMo,
    );
    await _depot.enregistrerEntier(cleTailleMaximaleChapitres, borne);
    _journaliser('taille maximale des chapitres : $borne Mo');
  }

  // ------------------------------------------------------------ Thème

  /// Clé : thème de l'interface (nom d'une valeur de [ModeTheme] :
  /// `systeme`, `clair` ou `sombre`).
  static const String cleModeTheme = 'interface.theme';

  /// Thème tant que le client n'a rien choisi : celui du système.
  static const ModeTheme modeThemeParDefaut = ModeTheme.systeme;

  /// Thème choisi par le client ([modeThemeParDefaut] si rien n'est
  /// enregistré ou si la valeur est inconnue).
  Future<ModeTheme> chargerModeTheme() async {
    final texte = (await _depot.chargerTexte(cleModeTheme))?.trim();
    // Enregistré par son nom plutôt que par son rang : ajouter ou réordonner
    // une valeur de l'énumération ne change pas le choix déjà fait.
    for (final mode in ModeTheme.values) {
      if (mode.name == texte) return mode;
    }
    return modeThemeParDefaut;
  }

  /// Enregistre le thème choisi par le client.
  Future<void> enregistrerModeTheme(ModeTheme mode) async {
    await _depot.enregistrerTexte(cleModeTheme, mode.name);
    _journaliser('thème : ${mode.name}');
  }

  // ---------------------------------------------------------- Démarrage

  /// Clé : lancement à l'ouverture de la session, texte `desactive`,
  /// `pleine_fenetre` ou `icone_masquee` (voir [ModeDemarrage]).
  static const String cleModeDemarrage = 'mode_demarrage';

  /// Lancement à l'ouverture de session tant que le client n'a rien choisi :
  /// aucun (l'application ne s'inscrit pas au démarrage sans son accord).
  static const ModeDemarrage modeDemarrageParDefaut = ModeDemarrage.desactive;

  // Textes enregistrés, fixés à la main plutôt que dérivés de `name` : un
  // renommage de l'énumération ne doit pas faire oublier le choix du client.
  // Le `switch` exhaustif oblige à choisir un texte pour toute nouvelle
  // valeur.
  static String _texteModeDemarrage(ModeDemarrage mode) => switch (mode) {
    ModeDemarrage.desactive => 'desactive',
    ModeDemarrage.pleineFenetre => 'pleine_fenetre',
    ModeDemarrage.iconeMasquee => 'icone_masquee',
  };

  /// Lancement à l'ouverture de session choisi par le client
  /// ([modeDemarrageParDefaut] si rien n'est enregistré ou si la valeur est
  /// inconnue).
  ///
  /// Ce service ne fait qu'enregistrer le choix : l'inscription réelle au
  /// démarrage du système est faite par la plateforme (`main.dart`).
  Future<ModeDemarrage> chargerModeDemarrage() async {
    final texte = (await _depot.chargerTexte(cleModeDemarrage))?.trim();
    for (final mode in ModeDemarrage.values) {
      if (_texteModeDemarrage(mode) == texte) return mode;
    }
    // Valeur inconnue (base abîmée, écrite à la main) : désactivé plutôt
    // qu'un lancement que le client n'aurait pas demandé.
    return modeDemarrageParDefaut;
  }

  /// Enregistre le lancement à l'ouverture de session choisi par le client.
  Future<void> enregistrerModeDemarrage(ModeDemarrage mode) async {
    final texte = _texteModeDemarrage(mode);
    await _depot.enregistrerTexte(cleModeDemarrage, texte);
    _journaliser('démarrage avec la session : $texte');
  }

  // ------------------------------------- Durée de conservation avant suppression

  /// Clé : durée (en heures) pendant laquelle une archive sortie des règles
  /// de conservation reste sur l'appareil (en rouge, avec un compte à
  /// rebours) avant d'être supprimée.
  static const String cleHeuresAvantSuppression =
      'telechargement.suppression_differee.heures';

  /// Durée de conservation tant que le client n'a rien choisi (24 h).
  static const Duration delaiSuppressionParDefaut = delaiSuppressionDifferee;

  /// Borne basse de la jauge (1 h : pas de suppression immédiate, voir
  /// `delaiSuppressionDiffereeMinimum`).
  static const Duration delaiSuppressionMinimum =
      delaiSuppressionDiffereeMinimum;

  /// Borne haute de la jauge (30 jours).
  static const Duration delaiSuppressionMaximum =
      delaiSuppressionDiffereeMaximum;

  /// Crans proposés pour la jauge (1 h, 6 h, 12 h, 24 h, 2 j, 3 j, 7 j,
  /// 14 j, 30 j), du plus court au plus long.
  static const List<Duration> delaisSuppressionProposes =
      delaisSuppressionDiffereeProposes;

  /// Durée de conservation avant suppression choisie par le client
  /// ([delaiSuppressionParDefaut] si rien n'est enregistré ou si la valeur
  /// est hors bornes).
  ///
  /// Relue à chaque application des règles (pas de cache) : la tâche de fond
  /// Android voit aussi le choix du client. Seules les **nouvelles**
  /// suppressions prévues l'utilisent : une suppression déjà prévue garde sa
  /// date (le compte à rebours affiché ne saute pas, et allonger le délai ne
  /// sauve pas en silence une archive que le client a déjà vue partir).
  Future<Duration> chargerDelaiSuppression() async {
    final heures = await _depot.chargerEntier(cleHeuresAvantSuppression);
    // Valeur hors bornes (écrite à la main, base abîmée) ignorée plutôt que
    // ramenée à la borne : 0 deviendrait sinon 1 h, et effacerait des
    // archives bien plus tôt que le client ne l'a choisi.
    if (heures == null ||
        heures < delaiSuppressionMinimum.inHours ||
        heures > delaiSuppressionMaximum.inHours) {
      return delaiSuppressionParDefaut;
    }
    return Duration(hours: heures);
  }

  /// Enregistre la durée de conservation avant suppression, arrondie à
  /// l'heure et ramenée entre [delaiSuppressionMinimum] et
  /// [delaiSuppressionMaximum].
  Future<void> enregistrerDelaiSuppression(Duration delai) async {
    // Stockée en heures : tous les crans proposés en sont des multiples, et
    // un entier se relit sans ambiguïté de format.
    final heures = (delai.inMinutes / Duration.minutesPerHour).round().clamp(
      delaiSuppressionMinimum.inHours,
      delaiSuppressionMaximum.inHours,
    );
    await _depot.enregistrerEntier(cleHeuresAvantSuppression, heures);
    _journaliser(
      'suppression différée : ${_texteDuree(Duration(hours: heures))} '
      'avant suppression',
    );
  }

  /// Durée lisible dans le journal : « 6 h » ou « 3 j » (jours entiers).
  static String _texteDuree(Duration duree) =>
      duree.inHours % Duration.hoursPerDay == 0 && duree.inDays > 0
      ? '${duree.inDays} j'
      : '${duree.inHours} h';

  /// Nombre de recherches de mises à jour par jour (2 par défaut : 00:00 et
  /// 12:00 UTC).
  Future<int> chargerVerificationsParJour() async {
    final valeur = await _depot.chargerEntier(cleVerificationsParJour);
    if (valeur == null ||
        valeur < PlanificationMisesAJour.minimumParJour ||
        valeur > PlanificationMisesAJour.maximumParJour) {
      return PlanificationMisesAJour.parDefautParJour;
    }
    return valeur;
  }

  /// Enregistre le nombre de recherches par jour (ramené entre 1 et 24).
  Future<void> enregistrerVerificationsParJour(int nombre) async {
    final borne = nombre.clamp(
      PlanificationMisesAJour.minimumParJour,
      PlanificationMisesAJour.maximumParJour,
    );
    await _depot.enregistrerEntier(cleVerificationsParJour, borne);
    _journaliser('mises à jour : $borne vérification(s) par jour');
  }

  /// Planification correspondant au réglage enregistré.
  Future<PlanificationMisesAJour> chargerPlanification() async =>
      PlanificationMisesAJour(await chargerVerificationsParJour());

  /// Clé : écart en heures entre deux vérifications des titres « En
  /// attente ».
  static const String cleHeuresEnAttente = 'mises_a_jour.en_attente.heures';

  /// Clé : date (UTC, ISO 8601) de la dernière vérification des titres « En
  /// attente ».
  static const String cleDerniereVerificationEnAttente =
      'mises_a_jour.en_attente.derniere';

  /// Écart maximal (en heures) accepté pour les titres « En attente » avec
  /// [verificationsParJour] vérifications normales par jour : l'intervalle
  /// normal, au moins 1 h (décision de l'étape 6 : la surveillance accrue
  /// n'est jamais plus lente que la normale).
  static int maximumHeuresEnAttente(int verificationsParJour) {
    final parJour = verificationsParJour.clamp(
      PlanificationMisesAJour.minimumParJour,
      PlanificationMisesAJour.maximumParJour,
    );
    final heures = Duration.hoursPerDay ~/ parJour;
    return heures < minimumHeuresEnAttente ? minimumHeuresEnAttente : heures;
  }

  /// Borne basse de l'écart des vérifications « En attente » : une heure
  /// (les vérifications tombent sur les heures pleines).
  static const int minimumHeuresEnAttente = 1;

  /// Écart en heures entre deux vérifications des titres « En attente » (1
  /// par défaut : à chaque heure pleine), ramené entre 1 et l'intervalle
  /// normal ([maximumHeuresEnAttente]) : si le client réduit ensuite
  /// l'intervalle normal, la valeur suit.
  Future<int> chargerHeuresEnAttente() async {
    final maximum = maximumHeuresEnAttente(await chargerVerificationsParJour());
    final valeur = await _depot.chargerEntier(cleHeuresEnAttente);
    if (valeur == null || valeur < minimumHeuresEnAttente) {
      return heuresEnAttenteParDefaut.clamp(minimumHeuresEnAttente, maximum);
    }
    return valeur > maximum ? maximum : valeur;
  }

  /// Enregistre l'écart des vérifications « En attente » (ramené entre 1 et
  /// l'intervalle normal).
  Future<void> enregistrerHeuresEnAttente(int heures) async {
    final maximum = maximumHeuresEnAttente(await chargerVerificationsParJour());
    final borne = heures.clamp(minimumHeuresEnAttente, maximum);
    await _depot.enregistrerEntier(cleHeuresEnAttente, borne);
    _journaliser('« En attente » : vérification toutes les $borne h');
  }

  /// Planification des vérifications des titres « En attente » (toutes les
  /// [chargerHeuresEnAttente] heures pleines).
  Future<PlanificationMisesAJour> chargerPlanificationEnAttente() async =>
      PlanificationMisesAJour.toutesLesHeures(await chargerHeuresEnAttente());

  /// Date de la dernière vérification des titres « En attente », ou `null`.
  Future<DateTime?> chargerDerniereVerificationEnAttente() async {
    final texte = await _depot.chargerTexte(cleDerniereVerificationEnAttente);
    return texte == null ? null : DateTime.tryParse(texte)?.toUtc();
  }

  /// Enregistre la date de la dernière vérification des titres « En
  /// attente ».
  Future<void> enregistrerDerniereVerificationEnAttente(DateTime date) =>
      _depot.enregistrerTexte(
        cleDerniereVerificationEnAttente,
        date.toUtc().toIso8601String(),
      );

  /// Clé : niveaux de contenu affichés dans la bibliothèque et demandés à la
  /// recherche (« safe,suggestive,erotica »).
  static const String cleNiveauxContenu = 'bibliotheque.niveaux_contenu';

  /// Niveaux de contenu choisis par le client, dans l'ordre de
  /// `niveauxContenu` (du plus sage au plus explicite). Par défaut
  /// `niveauxContenuParDefaut` (tout sauf `pornographic`). Les valeurs
  /// inconnues sont ignorées ; une liste vide enregistrée reste vide (le
  /// client n'affiche alors que les titres sans niveau connu).
  Future<List<String>> chargerNiveauxContenu() async {
    final texte = await _depot.chargerTexte(cleNiveauxContenu);
    if (texte == null) return List<String>.of(niveauxContenuParDefaut);
    return nettoyerNiveauxContenu(texte.split(','));
  }

  /// Enregistre les niveaux de contenu choisis (valeurs inconnues ignorées).
  Future<void> enregistrerNiveauxContenu(Iterable<String> niveaux) async {
    final texte = nettoyerNiveauxContenu(niveaux).join(',');
    await _depot.enregistrerTexte(cleNiveauxContenu, texte);
    _journaliser('niveaux de contenu : « $texte »');
  }

  /// Remet le filtre de niveau de contenu à sa valeur par défaut.
  Future<void> reinitialiserNiveauxContenu() async {
    await _depot.supprimer(cleNiveauxContenu);
    _journaliser('niveaux de contenu : valeur par défaut rétablie');
  }

  /// Garde les niveaux connus (`niveauxContenu`), sans doublon, dans l'ordre
  /// du plus sage au plus explicite.
  static List<String> nettoyerNiveauxContenu(Iterable<String> niveaux) {
    final choisis = niveaux.map((n) => n.trim().toLowerCase()).toSet();
    return <String>[
      for (final niveau in niveauxContenu)
        if (choisis.contains(niveau)) niveau,
    ];
  }

  /// Langues de lecture du client (codes ISO 639-1 par ordre de préférence,
  /// la première étant la langue favorite). Jamais vide : [languesParDefaut]
  /// si rien n'est enregistré ou si la valeur est illisible.
  Future<List<String>> chargerLangues() async {
    final langues = nettoyerLangues(
      (await _depot.chargerTexte(cleLangues) ?? '').split(','),
    );
    return langues.isEmpty ? List<String>.of(languesParDefaut) : langues;
  }

  /// Enregistre les langues de lecture du client (nettoyées, sans doublon,
  /// au plus [nombreMaximalLangues]).
  ///
  /// Lève une [ErreurService] si aucune langue valable ne reste : le client
  /// doit toujours lire dans au moins une langue.
  Future<void> enregistrerLangues(List<String> langues) async {
    final propres = nettoyerLangues(langues);
    if (propres.isEmpty) {
      throw const ErreurService('Choisissez au moins une langue de lecture.');
    }
    await _depot.enregistrerTexte(cleLangues, propres.join(','));
    _journaliser('langues de lecture : « ${propres.join(',')} »');
  }

  /// Nettoie une liste de codes de langue : minuscules, sans espaces, codes
  /// invalides et doublons retirés (le premier garde sa place), au plus
  /// [nombreMaximalLangues].
  ///
  /// Variantes régionales (tâche P3) : un code `xx-yy` est accepté tel quel
  /// (`pt-br`, `es-la`, `zh-hk`), distinct de sa langue de base `xx` ; la
  /// forme `pt_BR` (souvent vue dans les réglages système) devient `pt-br`.
  /// La correspondance avec les chapitres (exacte d'abord, langue de base
  /// en repli) est décrite par `PolitiqueTelechargement.rangLangue`.
  static List<String> nettoyerLangues(Iterable<String> langues) {
    final propres = <String>[];
    for (final langue in langues) {
      final code = langue.trim().toLowerCase().replaceAll('_', '-');
      if (!_motifLangue.hasMatch(code) || propres.contains(code)) continue;
      propres.add(code);
      if (propres.length >= nombreMaximalLangues) break;
    }
    return propres;
  }

  static final RegExp _motifLangue = RegExp(r'^[a-z]{2,3}(-[a-z0-9]{2,4})?$');

  /// Clé : chapitres que le client a choisi de garder (« Garder » sur une
  /// suppression prévue), identifiants séparés par des virgules.
  ///
  /// Ancien stockage (avant la migration 5) : le choix est désormais la
  /// colonne `chapitres.est_garde`. `ServiceTelechargement` reprend ces
  /// identifiants une fois puis supprime la clé ; rien n'y est plus écrit.
  static const String cleChapitresGardes = 'telechargement.gardes';

  /// Nombre maximal de chapitres gardés mémorisés : borne la taille du texte
  /// enregistré (les plus anciens sont oubliés au-delà).
  static const int nombreMaximalChapitresGardes = 5000;

  /// Chapitres gardés mémorisés par l'ancien stockage ([cleChapitresGardes]),
  /// à reprendre dans `chapitres.est_garde`. Valeurs illisibles ignorées.
  Future<Set<int>> chargerChapitresGardes() async {
    final texte = await _depot.chargerTexte(cleChapitresGardes) ?? '';
    return <int>{
      for (final morceau in texte.split(',')) ?int.tryParse(morceau.trim()),
    };
  }

  /// Supprime l'ancien stockage des chapitres gardés, une fois repris en
  /// base.
  Future<void> supprimerChapitresGardes() =>
      _depot.supprimer(cleChapitresGardes);

  /// Enregistre les chapitres gardés dans l'ancien stockage (au plus
  /// [nombreMaximalChapitresGardes], les derniers ajoutés étant conservés).
  ///
  /// Gardé pour les tests de la reprise : le service n'y écrit plus.
  Future<void> enregistrerChapitresGardes(Iterable<int> ids) async {
    final liste = ids.toSet().toList();
    final bornee = liste.length > nombreMaximalChapitresGardes
        ? liste.sublist(liste.length - nombreMaximalChapitresGardes)
        : liste;
    if (bornee.isEmpty) {
      await _depot.supprimer(cleChapitresGardes);
    } else {
      await _depot.enregistrerTexte(cleChapitresGardes, bornee.join(','));
    }
  }

  /// Verrou de la file de téléchargement, ou `null` s'il est libre (ou
  /// illisible).
  Future<VerrouTelechargement?> chargerVerrouTelechargement() async =>
      VerrouTelechargement.depuisTexte(
        await _depot.chargerTexte(cleVerrouTelechargement),
      );

  /// Enregistre (prend ou renouvelle) le verrou de la file.
  Future<void> enregistrerVerrouTelechargement(VerrouTelechargement verrou) =>
      _depot.enregistrerTexte(cleVerrouTelechargement, verrou.versTexte());

  /// Libère le verrou de la file.
  Future<void> supprimerVerrouTelechargement() =>
      _depot.supprimer(cleVerrouTelechargement);

  /// Clé : identifiants des sources par défaut déjà proposées au client
  /// (« mangadex,scan-manga »). Une source proposée puis supprimée par le
  /// client n'est jamais recréée (tâche R9).
  static const String cleSourcesParDefautProposees =
      'sources.par_defaut.proposees';

  /// Identifiants des sources par défaut déjà proposées (vide si aucune).
  Future<Set<String>> chargerSourcesParDefautProposees() async {
    final texte = await _depot.chargerTexte(cleSourcesParDefautProposees) ?? '';
    return <String>{
      for (final morceau in texte.split(','))
        if (morceau.trim().isNotEmpty) morceau.trim(),
    };
  }

  /// Enregistre les identifiants des sources par défaut déjà proposées
  /// (vides et identifiants contenant une virgule ignorés).
  Future<void> enregistrerSourcesParDefautProposees(
    Iterable<String> identifiants,
  ) {
    final propres = <String>{
      for (final identifiant in identifiants)
        if (identifiant.trim().isNotEmpty && !identifiant.contains(','))
          identifiant.trim(),
    };
    return _depot.enregistrerTexte(
      cleSourcesParDefautProposees,
      propres.join(','),
    );
  }

  /// Date de la dernière recherche de mises à jour, ou `null`.
  Future<DateTime?> chargerDerniereVerification() async {
    final texte = await _depot.chargerTexte(cleDerniereVerification);
    return texte == null ? null : DateTime.tryParse(texte)?.toUtc();
  }

  /// Enregistre la date de la dernière recherche de mises à jour.
  Future<void> enregistrerDerniereVerification(DateTime date) =>
      _depot.enregistrerTexte(
        cleDerniereVerification,
        date.toUtc().toIso8601String(),
      );
}
