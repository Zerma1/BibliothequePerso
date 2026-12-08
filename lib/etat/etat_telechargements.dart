/// État de l'écran Téléchargements : file de téléchargement hors-ligne avec
/// sa progression, et actions du client (réessayer, supprimer, vider).
library;

import 'dart:async';

import '../modeles/chapitre.dart';
import '../modeles/chapitre_avec_titre.dart';
import '../modeles/journal.dart';
import '../modeles/telechargement.dart';
import '../modeles/titre.dart';
import '../services/service_bibliotheque.dart';
import '../services/service_telechargement.dart';
import 'constantes_etat.dart';
import 'description_erreur.dart';
import 'limiteur_relectures.dart';

/// Une ligne de la file, avec le chapitre et le nom du titre à afficher.
class ElementTelechargement {
  /// Crée l'élément.
  const ElementTelechargement({
    required this.telechargement,
    this.chapitre,
    this.nomTitre,
    this.detailsCharges = true,
  });

  /// Ligne de la file (statut, progression, erreur).
  final Telechargement telechargement;

  /// Chapitre concerné, `null` s'il n'a pas pu être retrouvé (ou pas encore
  /// lu : voir [detailsCharges]).
  final Chapitre? chapitre;

  /// `false` tant que le chapitre et le titre n'ont pas encore été lus en
  /// base : avec des milliers de lignes, ils arrivent par lots après
  /// l'affichage de la file (ticket #21).
  final bool detailsCharges;

  /// Nom du titre du chapitre, `null` s'il n'a pas pu être retrouvé : la
  /// ligne n'affiche que ce nom, lu avec le chapitre en une seule requête
  /// par lot (ticket #21).
  final String? nomTitre;

  /// Identifiant du chapitre.
  int get idChapitre => telechargement.idChapitre;

  /// Statut du téléchargement.
  StatutTelechargement get statut => telechargement.statut;
}

/// Chapitre dont la suppression automatique est prévue, avec son titre.
class ElementSuppressionPrevue {
  /// Crée l'élément.
  const ElementSuppressionPrevue({required this.chapitre, this.titre});

  /// Chapitre concerné (`dateSuppressionPrevue` renseignée).
  final Chapitre chapitre;

  /// Titre du chapitre, `null` s'il n'a pas pu être retrouvé.
  final Titre? titre;

  /// Identifiant du chapitre.
  int get idChapitre => chapitre.id!;

  /// Temps restant avant la suppression à [maintenant] (jamais négatif).
  Duration tempsRestant(DateTime maintenant) {
    final date = chapitre.dateSuppressionPrevue;
    if (date == null) return Duration.zero;
    final reste = date.difference(maintenant);
    return reste.isNegative ? Duration.zero : reste;
  }
}

/// File de téléchargement, mise à jour en direct par
/// `ServiceTelechargement.changements`.
class EtatTelechargements extends EtatNotifiant {
  /// Crée l'état et s'abonne aux changements de la file ; appeler [charger]
  /// pour la première lecture.
  ///
  /// Avec [controlerEcheances] (par défaut), les suppressions prévues dont
  /// le délai de 24 heures est passé sont faites toutes les
  /// [intervalleControleEcheance] ; l'écran d'accueil appelle aussi
  /// [controlerSuppressionsEchues] au retour au premier plan.
  ///
  /// [maintenant] permet aux tests de fixer l'heure du compte à rebours.
  ///
  /// Pendant un téléchargement, la file n'est relue qu'une fois par
  /// [intervalleRelecture] (ticket #21) ; [tailleLotDetails] chapitres sont
  /// retrouvés en base entre deux notifications.
  EtatTelechargements(
    this._service,
    this._serviceBibliotheque, {
    bool controlerEcheances = true,
    DateTime Function()? maintenant,
    Duration intervalleRelecture = intervalleRelectureFile,
    int tailleLotDetails = tailleLotDetailsFile,
  }) : _maintenant = maintenant ?? (() => DateTime.now().toUtc()),
       _tailleLotDetails = tailleLotDetails < 1 ? 1 : tailleLotDetails {
    _limiteur = LimiteurRelectures(
      relire: () => unawaited(_demanderRechargement()),
      estActif: () => _service.estEnCours,
      intervalle: intervalleRelecture,
    );
    _enAttenteWifi = _service.enAttenteWifi;
    _abonnement = _service.changements.listen((_) {
      // Le bandeau « En attente du Wi-Fi » suit le service tout de suite,
      // sans attendre la relecture (limitée) de la file.
      final attente = _service.enAttenteWifi;
      if (attente != _enAttenteWifi) {
        _enAttenteWifi = attente;
        notifier();
      }
      _limiteur.demander();
    });
    if (controlerEcheances) {
      // Le service ne fait ces suppressions qu'au démarrage, à l'application
      // des règles et en fin de file : une application laissée ouverte
      // plusieurs jours sans nouveau chapitre ne les ferait jamais. Un
      // `Timer` ne compte pas la veille : le retour au premier plan complète.
      _controleRegulier = Timer.periodic(
        intervalleControleEcheance,
        (_) => unawaited(controlerSuppressionsEchues()),
      );
    }
  }

  final ServiceTelechargement _service;
  final DateTime Function() _maintenant;
  bool _enAttenteWifi = false;

  /// `true` si la file attend le Wi-Fi (réglage « Télécharger seulement en
  /// Wi-Fi » actif sur données mobiles, ticket #15).
  bool get enAttenteWifi => _enAttenteWifi;

  /// Bouton « Réessayer » du bandeau d'attente du Wi-Fi : relit le réseau
  /// et relance la file s'il le permet. Ne lève jamais.
  Future<void> reprendreSiReseauPermis() async {
    await _service.reprendreSiReseauPermis();
    if (estLibere) return;
    if (_service.enAttenteWifi != _enAttenteWifi) {
      _enAttenteWifi = _service.enAttenteWifi;
      notifier();
    }
  }

  Timer? _controleRegulier;

  /// Contrôle en cours : deux déclenchements rapprochés (minuteur et retour
  /// au premier plan) n'en font qu'un.
  Future<int>? _controleEnCours;

  /// Supprime les archives dont la suppression prévue est échue et renvoie
  /// leur nombre (0 en cas d'erreur, journalisée : ce contrôle automatique
  /// sera refait au suivant).
  Future<int> controlerSuppressionsEchues() {
    if (estLibere) return Future<int>.value(0);
    final enCours = _controleEnCours;
    if (enCours != null) return enCours;
    final nouveau = _controler().whenComplete(() => _controleEnCours = null);
    _controleEnCours = nouveau;
    return nouveau;
  }

  Future<int> _controler() async {
    try {
      // Le service prévient par `changements` s'il a supprimé quelque
      // chose : la file et les fiches ouvertes se relisent d'elles-mêmes.
      return await _service.supprimerArchivesEchues();
    } catch (erreur, pile) {
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Suppressions prévues non faites',
        erreur: erreur,
        pile: pile,
      );
      return 0;
    }
  }

  final ServiceBibliotheque _serviceBibliotheque;
  late final StreamSubscription<void> _abonnement;
  late final LimiteurRelectures _limiteur;
  final int _tailleLotDetails;

  List<ElementTelechargement> _elements = const <ElementTelechargement>[];

  /// Position de chaque chapitre dans [_elements] : une ligne dont les
  /// détails arrivent est remplacée sur place, sans reconstruire la liste.
  Map<int, int> _indexParChapitre = const <int, int>{};

  /// Chapitres dont le nom et le titre restent à lire, les plus utiles
  /// d'abord (en cours, en attente, en échec, puis terminés).
  List<int> _detailsAttendus = const <int>[];

  /// Lecture des détails en arrière-plan, ou `null`.
  Future<void>? _lectureDetails;

  /// Compteurs calculés à chaque relecture : le badge de l'onglet est relu à
  /// chaque notification, sans parcourir des milliers de lignes.
  int _nombreActifs = 0;
  int _nombreTermines = 0;
  int _nombreEchecs = 0;
  bool _estEnChargement = false;
  bool _estCharge = false;
  DescriptionErreur? _erreur;

  /// Chapitres de la file déjà retrouvés, avec le nom de leur titre : la
  /// file est relue à chaque page téléchargée, inutile de les relire.
  final Map<int, ChapitreAvecTitre> _details = <int, ChapitreAvecTitre>{};

  /// Titres des suppressions prévues (peu nombreuses : lus un par un).
  final Map<int, Titre> _titres = <int, Titre>{};

  /// Chapitres introuvables (supprimés entre-temps) : on ne les recherche
  /// plus jusqu'au prochain [charger] demandé par le client.
  final Set<int> _idsIntrouvables = <int>{};

  /// Rechargement en cours, et nouveau rechargement demandé pendant celui-ci.
  Future<void>? _rechargement;
  bool _rechargementRedemande = false;

  /// Lignes de la file : en cours, en attente, en échec, puis terminées
  /// (dans l'ordre d'ajout à l'intérieur de chaque groupe).
  List<ElementTelechargement> get elements => _elements;

  /// `true` pendant le chargement demandé par le client.
  bool get estEnChargement => _estEnChargement;

  /// `true` une fois qu'un chargement a abouti.
  bool get estCharge => _estCharge;

  /// Erreur du dernier chargement, ou `null`.
  DescriptionErreur? get erreur => _erreur;

  /// `true` si le chargement a abouti sans file ni suppression prévue.
  bool get estVide =>
      _estCharge &&
      _erreur == null &&
      _elements.isEmpty &&
      _suppressions.isEmpty;

  /// Nombre de téléchargements en attente ou en cours (badge de l'onglet).
  int get nombreActifs => _nombreActifs;

  /// Nombre de téléchargements terminés (bouton « Vider les terminés »).
  int get nombreTermines => _nombreTermines;

  /// Nombre de téléchargements en échec.
  int get nombreEchecs => _nombreEchecs;

  /// Ligne de file d'un chapitre, ou `null` s'il n'y est pas.
  Telechargement? telechargementDuChapitre(int idChapitre) {
    final index = _indexParChapitre[idChapitre];
    return index == null ? null : _elements[index].telechargement;
  }

  /// Lit la file (demandé par le client : indicateur et erreur visibles).
  Future<void> charger() async {
    _estEnChargement = true;
    _erreur = null;
    _idsIntrouvables.clear();
    notifier();
    await _demanderRechargement();
    _estEnChargement = false;
    notifier();
  }

  /// Relit la file. Les demandes qui arrivent pendant une lecture sont
  /// regroupées en une seule relecture à la fin : pendant un téléchargement,
  /// le service prévient à chaque page.
  Future<void> _demanderRechargement() {
    final enCours = _rechargement;
    if (enCours != null) {
      _rechargementRedemande = true;
      return enCours;
    }
    final nouveau = _recharger().whenComplete(() => _rechargement = null);
    _rechargement = nouveau;
    return nouveau;
  }

  Future<void> _recharger() async {
    do {
      _rechargementRedemande = false;
      if (estLibere) return;
      try {
        // Compteurs (badge de l'onglet) en une requête groupée par statut,
        // sans parcourir des milliers de lignes (ticket #21).
        final compteurs = await _service.compterParStatut();
        final file = _trierPourAffichage(await _service.chargerFile());
        // Seul un premier lot de chapitres est lu avant l'affichage : avec
        // des milliers de lignes (ticket #21), tout lire d'abord bloquait
        // l'onglet et la base pendant de longues secondes. Les autres
        // arrivent ensuite par lots ([_lireDetailsParLots]).
        await _retrouverChapitres(
          _ordonnerDetailsAttendus(file).take(_tailleLotDetails),
        );
        // Pendant un téléchargement, le service prévient à chaque page : les
        // suppressions prévues ne sont relues que hors traitement ou quand
        // la file a changé de composition (moins de lectures en base).
        final composition = <int>{for (final t in file) t.idChapitre};
        if (!_service.estEnCours ||
            !_suppressionsLues ||
            composition.length != _compositionFile.length ||
            !composition.containsAll(_compositionFile)) {
          await _relireSuppressionsEtGardes();
        }
        _compositionFile = composition;
        _appliquerFile(file, compteurs);
        _estCharge = true;
        _erreur = null;
      } catch (erreur, pile) {
        _erreur = DescriptionErreur.depuis(erreur, pile);
      }
      notifier();
    } while (_rechargementRedemande);
    _lancerLectureDetails();
  }

  /// Rang d'affichage d'un statut : ce qui demande l'attention du client
  /// (progression, attente, échec) passe avant les milliers de lignes
  /// terminées, qui restaient sinon en tête de la file (ordre d'ajout).
  static int _rang(StatutTelechargement statut) => switch (statut) {
    StatutTelechargement.enCours => 0,
    StatutTelechargement.enAttente => 1,
    StatutTelechargement.echec => 2,
    StatutTelechargement.termine => 3,
  };

  /// [file] triée par [_rang], l'ordre d'ajout gardé dans chaque groupe
  /// (tri stable par seaux : une seule passe, même sur des milliers de
  /// lignes).
  static List<Telechargement> _trierPourAffichage(List<Telechargement> file) {
    final groupes = List<List<Telechargement>>.generate(
      StatutTelechargement.values.length,
      (_) => <Telechargement>[],
    );
    for (final telechargement in file) {
      groupes[_rang(telechargement.statut)].add(telechargement);
    }
    return <Telechargement>[for (final groupe in groupes) ...groupe];
  }

  /// Chapitres de [file] (déjà triée pour l'affichage) dont le nom et le
  /// titre restent à lire, dans l'ordre d'affichage : les lignes du haut
  /// (en cours d'abord) sont complétées les premières.
  List<int> _ordonnerDetailsAttendus(List<Telechargement> file) {
    return <int>[
      for (final t in file)
        if (!_details.containsKey(t.idChapitre) &&
            !_idsIntrouvables.contains(t.idChapitre))
          t.idChapitre,
    ];
  }

  /// Remplace les lignes, leurs positions, les compteurs et la liste des
  /// détails à lire par ceux de [file] et [compteurs].
  void _appliquerFile(
    List<Telechargement> file,
    Map<StatutTelechargement, int> compteurs,
  ) {
    final index = <int, int>{};
    final elements = <ElementTelechargement>[];
    for (final telechargement in file) {
      index[telechargement.idChapitre] = elements.length;
      elements.add(_element(telechargement));
    }
    _elements = elements;
    _indexParChapitre = index;
    int compte(StatutTelechargement statut) => compteurs[statut] ?? 0;
    _nombreActifs =
        compte(StatutTelechargement.enAttente) +
        compte(StatutTelechargement.enCours);
    _nombreTermines = compte(StatutTelechargement.termine);
    _nombreEchecs = compte(StatutTelechargement.echec);
    _detailsAttendus = _ordonnerDetailsAttendus(file);
    _curseurDetails = 0;
  }

  /// Ligne de [telechargement] avec le chapitre et le nom du titre déjà
  /// connus.
  ElementTelechargement _element(Telechargement telechargement) {
    final id = telechargement.idChapitre;
    final details = _details[id];
    return ElementTelechargement(
      telechargement: telechargement,
      chapitre: details?.chapitre,
      nomTitre: details?.nomTitre,
      detailsCharges: details != null || _idsIntrouvables.contains(id),
    );
  }

  /// Position de lecture dans [_detailsAttendus].
  int _curseurDetails = 0;

  /// Lance la lecture des détails restants, si elle n'est pas déjà en cours.
  void _lancerLectureDetails() {
    if (_lectureDetails != null || estLibere) return;
    if (_curseurDetails >= _detailsAttendus.length) return;
    _lectureDetails = _lireDetailsParLots().whenComplete(
      () => _lectureDetails = null,
    );
  }

  /// Lit les chapitres et titres manquants par lots de [_tailleLotDetails],
  /// et met à jour les lignes concernées après chaque lot.
  Future<void> _lireDetailsParLots() async {
    while (!estLibere) {
      final lot = <int>[];
      while (lot.length < _tailleLotDetails &&
          _curseurDetails < _detailsAttendus.length) {
        final id = _detailsAttendus[_curseurDetails++];
        if (!_details.containsKey(id) && !_idsIntrouvables.contains(id)) {
          lot.add(id);
        }
      }
      if (lot.isEmpty) return;
      try {
        await _retrouverChapitres(lot);
      } catch (erreur, pile) {
        // Les lignes gardent « Chargement… » ; la prochaine relecture de la
        // file reprendra la lecture.
        Journal.actuel.avertissement(
          CategorieJournal.telechargement,
          'Noms des chapitres de la file illisibles',
          erreur: erreur,
          pile: pile,
        );
        return;
      }
      if (estLibere) return;
      var aChange = false;
      for (final id in lot) {
        final index = _indexParChapitre[id];
        if (index == null) continue;
        _elements[index] = _element(_elements[index].telechargement);
        aChange = true;
      }
      if (aChange) notifier();
    }
  }

  // ------------------------------------------- Suppressions prévues (IN5)

  List<ElementSuppressionPrevue> _suppressions =
      const <ElementSuppressionPrevue>[];
  Set<int> _idsGardes = const <int>{};
  Set<int> _compositionFile = const <int>{};
  bool _suppressionsLues = false;

  /// Rafraîchit le compte à rebours ; actif seulement s'il y a des
  /// suppressions prévues.
  Timer? _minuterieCompteARebours;

  /// Chapitres dont la suppression automatique est prévue (tous titres), la
  /// plus proche d'abord.
  List<ElementSuppressionPrevue> get suppressionsPrevues => _suppressions;

  /// `true` si [idChapitre] est gardé par le client (repère « gardé »).
  bool estGarde(int idChapitre) => _idsGardes.contains(idChapitre);

  /// Heure actuelle (UTC) pour le compte à rebours.
  DateTime get maintenant => _maintenant();

  Future<void> _relireSuppressionsEtGardes() async {
    final prevues = await _service.chargerSuppressionsPrevues();
    final gardes = await _service.chargerChapitresGardes();
    // Les titres manquants sont lus une fois (cache partagé avec la file).
    for (final chapitre in prevues) {
      final idTitre = chapitre.idTitre;
      if (idTitre != null && !_titres.containsKey(idTitre)) {
        final titre = await _serviceBibliotheque.chargerTitre(idTitre);
        if (titre != null) _titres[idTitre] = titre;
      }
    }
    _suppressions = <ElementSuppressionPrevue>[
      for (final chapitre in prevues)
        if (chapitre.id != null)
          ElementSuppressionPrevue(
            chapitre: chapitre,
            titre: _titres[chapitre.idTitre],
          ),
    ];
    _idsGardes = gardes;
    // Le chapitre a pu changer (gardé, retéléchargé) : le cache de la file
    // est rafraîchi avec la version lue (le nom du titre ne change pas).
    for (final chapitre in prevues) {
      final id = chapitre.id;
      final connu = id == null ? null : _details[id];
      if (connu != null) _details[id!] = connu.copierAvec(chapitre: chapitre);
    }
    _suppressionsLues = true;
    _mettreAJourCompteARebours();
  }

  void _mettreAJourCompteARebours() {
    if (estLibere) return;
    if (_suppressions.isEmpty) {
      _minuterieCompteARebours?.cancel();
      _minuterieCompteARebours = null;
    } else {
      _minuterieCompteARebours ??= Timer.periodic(
        intervalleCompteARebours,
        (_) => notifier(),
      );
    }
  }

  /// Bouton « Garder » : la suppression prévue est annulée pour de bon.
  Future<ResultatAction<bool>> garder(int idChapitre) =>
      _executer(() => _service.annulerSuppression(idChapitre));

  /// Bouton « Supprimer maintenant » d'une suppression prévue.
  Future<ResultatAction<bool>> supprimerMaintenant(int idChapitre) =>
      _executer(() => _service.supprimerMaintenant(idChapitre));

  /// Bouton « Supprimer tous les chapitres à supprimer » : toutes les
  /// suppressions prévues sont faites tout de suite ; renvoie le nombre
  /// d'archives supprimées (un chapitre ouvert dans le lecteur est épargné).
  Future<ResultatAction<int>> supprimerToutesSuppressionsPrevues() async {
    try {
      final nombre = await _service.supprimerToutesSuppressionsPrevues();
      // Relecture forcée, même pendant un téléchargement : la section rouge
      // doit se vider tout de suite.
      _suppressionsLues = false;
      await _demanderRechargement();
      return ResultatAction<int>.reussite(nombre);
    } catch (erreur, pile) {
      return ResultatAction<int>.echec(DescriptionErreur.depuis(erreur, pile));
    }
  }

  /// « Ne plus garder » : le chapitre suit de nouveau les règles.
  Future<ResultatAction<bool>> nePlusGarder(int idChapitre) =>
      _executer(() => _service.retirerGarde(idChapitre));

  /// Retrouve le chapitre et le nom du titre de chaque identifiant inconnu,
  /// en une seule lecture groupée (ticket #21 : auparavant deux requêtes par
  /// ligne) ; le cache évite de relire un chapitre déjà connu.
  Future<void> _retrouverChapitres(Iterable<int> idsChapitres) async {
    final manquants = idsChapitres
        .where(
          (id) => !_details.containsKey(id) && !_idsIntrouvables.contains(id),
        )
        .toSet();
    if (manquants.isEmpty) return;
    final lus = await _serviceBibliotheque.chargerChapitresAvecTitre(manquants);
    for (final id in manquants) {
      final details = lus[id];
      if (details == null) {
        // Chapitre supprimé entre-temps (ou sans titre) : « introuvable ».
        _idsIntrouvables.add(id);
      } else {
        _details[id] = details;
      }
    }
  }

  /// Relance un téléchargement en échec.
  Future<ResultatAction<bool>> reessayer(int idChapitre) =>
      _executer(() => _service.telechargerChapitre(idChapitre));

  /// Retire un chapitre de la file et supprime son archive s'il en a une.
  Future<ResultatAction<bool>> supprimer(int idChapitre) =>
      _executer(() => _service.supprimerTelechargement(idChapitre));

  /// Retire de la file les téléchargements terminés (les archives restent).
  Future<ResultatAction<int>> viderTermines() async {
    try {
      final nombre = await _service.viderTermines();
      await _demanderRechargement();
      return ResultatAction<int>.reussite(nombre);
    } catch (erreur, pile) {
      return ResultatAction<int>.echec(DescriptionErreur.depuis(erreur, pile));
    }
  }

  /// Relance tous les téléchargements en échec.
  Future<ResultatAction<bool>> reessayerEchecs() => _executer(() async {
    for (final element in List<ElementTelechargement>.of(_elements)) {
      if (element.statut == StatutTelechargement.echec) {
        await _service.telechargerChapitre(element.idChapitre);
      }
    }
  });

  Future<ResultatAction<bool>> _executer(Future<void> Function() action) async {
    try {
      await action();
      // Une action du client change en général les suppressions prévues ou
      // les gardes : relecture forcée, même pendant un téléchargement.
      _suppressionsLues = false;
      await _demanderRechargement();
      return const ResultatAction<bool>.reussite(true);
    } catch (erreur, pile) {
      return ResultatAction<bool>.echec(DescriptionErreur.depuis(erreur, pile));
    }
  }

  @override
  void dispose() {
    _controleRegulier?.cancel();
    _controleRegulier = null;
    _limiteur.annuler();
    _minuterieCompteARebours?.cancel();
    _minuterieCompteARebours = null;
    unawaited(_abonnement.cancel());
    super.dispose();
  }
}
