/// Historique « Lus récemment » (ticket #19) : pour chaque titre, le dernier
/// chapitre ouvert, du plus récent au plus ancien.
library;

import '../modeles/chapitre_avec_titre.dart';
import '../services/service_bibliotheque.dart';
import '../services/service_telechargement.dart';
import 'description_erreur.dart';
import 'etat_lecteur.dart';

/// État de l'écran « Lus récemment ».
///
/// Une seule lecture en base par chargement
/// (`ServiceBibliotheque.chargerLusRecemment`), quelle que soit la taille de
/// la bibliothèque : aucune lecture par ligne.
class EtatLusRecemment extends EtatNotifiant {
  /// Crée l'état ; appeler [charger] pour lire l'historique.
  ///
  /// [serviceTelechargement] permet de reprendre la lecture d'un chapitre
  /// téléchargé ([creerEtatLecteur]) ; sans lui, seule la fiche s'ouvre.
  /// [maintenant] sert aux dates relatives (horloge fixe dans les tests).
  EtatLusRecemment(
    this._service, {
    this._serviceTelechargement,
    DateTime Function()? maintenant,
  }) : _maintenant = maintenant ?? DateTime.now;

  final ServiceBibliotheque _service;
  final ServiceTelechargement? _serviceTelechargement;
  final DateTime Function() _maintenant;

  List<ChapitreAvecTitre> _elements = const <ChapitreAvecTitre>[];
  bool _estEnChargement = false;
  bool _estCharge = false;
  bool _estEnEffacement = false;
  DescriptionErreur? _erreur;

  /// Numéro du dernier chargement lancé : une réponse plus ancienne est
  /// ignorée.
  int _numeroChargement = 0;

  /// Dernier chapitre ouvert de chaque titre, du plus récent au plus ancien.
  List<ChapitreAvecTitre> get elements => _elements;

  /// `true` pendant un chargement.
  bool get estEnChargement => _estEnChargement;

  /// `true` une fois qu'un chargement a abouti.
  bool get estCharge => _estCharge;

  /// `true` pendant l'effacement de l'historique (menu désactivé).
  bool get estEnEffacement => _estEnEffacement;

  /// Erreur du dernier chargement, ou `null`.
  DescriptionErreur? get erreur => _erreur;

  /// `true` si le chargement a abouti sans aucun chapitre ouvert.
  bool get estVide => _estCharge && _erreur == null && _elements.isEmpty;

  /// Heure actuelle, référence des dates relatives (« il y a 2 h »).
  DateTime maintenant() => _maintenant();

  /// Lit l'historique (au plus la limite par défaut du service).
  Future<void> charger() async {
    final numero = ++_numeroChargement;
    _estEnChargement = true;
    _erreur = null;
    notifier();
    try {
      final elements = await _service.chargerLusRecemment();
      if (numero != _numeroChargement) return;
      _elements = elements;
      _estCharge = true;
    } catch (erreur, pile) {
      if (numero != _numeroChargement) return;
      _erreur = DescriptionErreur.depuis(erreur, pile);
    }
    _estEnChargement = false;
    notifier();
  }

  /// Efface tout l'historique (rien d'autre ne change : état lu, positions,
  /// téléchargements). Réussite : nombre de chapitres retirés.
  Future<ResultatAction<int>> effacerHistorique() async {
    if (_estEnEffacement) {
      return const ResultatAction<int>.reussite(0);
    }
    _estEnEffacement = true;
    notifier();
    try {
      final nombre = await _service.effacerLusRecemment();
      _estEnEffacement = false;
      await charger();
      return ResultatAction<int>.reussite(nombre);
    } catch (erreur, pile) {
      _estEnEffacement = false;
      notifier();
      return ResultatAction<int>.echec(DescriptionErreur.depuis(erreur, pile));
    }
  }

  /// `true` si la lecture de [element] peut reprendre directement dans le
  /// lecteur : chapitre téléchargé, lisible dans l'application (pas un lien
  /// vers un site externe). Sinon, l'écran ouvre la fiche du titre.
  bool peutReprendre(ChapitreAvecTitre element) {
    final chapitre = element.chapitre;
    return _serviceTelechargement != null &&
        chapitre.id != null &&
        chapitre.idTitre != null &&
        chapitre.estTelecharge &&
        !chapitre.estExterne;
  }

  /// Lecteur ouvert sur le chapitre de [element], ou `null` si la lecture ne
  /// peut pas reprendre ([peutReprendre]).
  EtatLecteur? creerEtatLecteur(ChapitreAvecTitre element) {
    final service = _serviceTelechargement;
    final chapitre = element.chapitre;
    final idChapitre = chapitre.id;
    final idTitre = chapitre.idTitre;
    if (!peutReprendre(element) ||
        service == null ||
        idChapitre == null ||
        idTitre == null) {
      return null;
    }
    return EtatLecteur(
      serviceBibliotheque: _service,
      serviceTelechargement: service,
      idTitre: idTitre,
      idChapitre: idChapitre,
    );
  }
}
