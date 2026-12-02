/// « Voir les nouveautés » : après une mise à jour de l'application,
/// l'accueil le propose une seule fois (jamais après une installation
/// neuve).
library;

import '../modeles/journal.dart';
import '../services/service_nouveautes.dart';
import 'description_erreur.dart';

/// État du bandeau « Nouveautés de la version X.Y.Z » de l'accueil.
///
/// Interroge [ServiceNouveautes] au démarrage ([demarrer]), puis marque la
/// version comme vue dès que le bandeau est affiché
/// ([noterPropositionAffichee]) : la proposition ne revient pas au prochain
/// démarrage, que le client l'ouvre ou non. Sans service (tests), rien n'est
/// jamais proposé.
class EtatNouveautes extends EtatNotifiant {
  /// Crée l'état ; [versionInstallee] est la version de l'application en
  /// cours (`versionApplication`, passée par `main.dart` : un état ne lit
  /// pas les constantes de l'interface).
  EtatNouveautes(this._service, {required this.versionInstallee});

  final ServiceNouveautes? _service;

  /// Version de l'application en cours, affichée dans le bandeau.
  final String versionInstallee;

  bool _aProposer = false;
  bool _ferme = false;
  bool _propositionNotee = false;

  /// `true` si le bandeau « Nouveautés de la version » doit être affiché.
  bool get proposerNouveautes => _aProposer && !_ferme;

  /// `true` une fois la version marquée comme vue (bandeau affiché).
  bool get propositionNotee => _propositionNotee;

  /// À appeler une fois au démarrage. Ne lève jamais : une erreur
  /// inattendue est journalisée et rien n'est proposé.
  Future<void> demarrer() async {
    final service = _service;
    if (service == null) return;
    try {
      _aProposer = await service.verifierNouveautesAuDemarrage(
        versionInstallee,
      );
    } catch (erreur, pile) {
      // Le service ne lève pas en principe : sécurité pour l'accueil.
      _aProposer = false;
      Journal.actuel.avertissement(
        CategorieJournal.interface,
        'Nouveautés : vérification au démarrage impossible',
        erreur: erreur,
        pile: pile,
      );
    }
    if (_aProposer) notifier();
  }

  /// Le bandeau vient d'être affiché : la version est enregistrée comme vue
  /// (une seule fois, même si le client ne l'ouvre pas). Sans effet si rien
  /// n'est proposé ou si c'est déjà fait. Ne notifie pas : l'affichage ne
  /// change pas.
  Future<void> noterPropositionAffichee() async {
    final service = _service;
    if (service == null || !_aProposer || _propositionNotee) return;
    // Repère posé avant l'attente : plusieurs images construites avant la
    // fin de l'enregistrement ne déclenchent qu'un seul appel.
    _propositionNotee = true;
    try {
      await service.enregistrerDerniereVersionVue(versionInstallee);
    } catch (erreur, pile) {
      // Au pire, la proposition reviendra au prochain démarrage.
      Journal.actuel.avertissement(
        CategorieJournal.interface,
        'Nouveautés : version vue non enregistrée',
        erreur: erreur,
        pile: pile,
      );
    }
  }

  /// Masque le bandeau (« Fermer », ou « Voir les nouveautés » qui ouvre
  /// les notes).
  void fermer() {
    if (_ferme) return;
    _ferme = true;
    notifier();
  }
}
