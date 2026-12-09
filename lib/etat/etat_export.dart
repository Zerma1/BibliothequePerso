/// Export des titres et des sites (tâche R7) et réimport d'un export (U1) :
/// section « Sauvegarde et export » des paramètres.
library;

import '../services/service_export.dart';
import '../services/service_import.dart';
import 'description_erreur.dart';

// Les écrans n'importent que les états (PLAYBOOK.md section 4) : le
// résultat d'un import leur est fourni par cet état.
export '../services/service_import.dart' show ErreurLigneImport, ResultatImport;

/// État de l'export et de l'import de la bibliothèque : opération en cours,
/// dernier résultat ou dernière erreur.
class EtatExport extends EtatNotifiant {
  /// Crée l'état sur [_service].
  ///
  /// [serviceImport] : sans lui, le bouton « Importer un export » est masqué.
  /// [listerExports] : liste les fichiers JSON du dossier des exports (le
  /// plus récent d'abord) ; sans elle, seul le dernier export de la session
  /// est proposé, et le client peut coller un autre chemin.
  EtatExport(this._service, {this._serviceImport, this._listerExports});

  final ServiceExport _service;
  final ServiceImport? _serviceImport;
  final Future<List<String>> Function()? _listerExports;

  bool _estEnCours = false;
  bool _estEnImport = false;
  bool _estEnEnvoi = false;
  bool _inclureProgression = true;
  ResultatExport? _dernierResultat;
  DescriptionErreur? _erreur;

  /// `true` pendant l'écriture des fichiers (bouton désactivé).
  bool get estEnCours => _estEnCours;

  /// `true` pendant un import (boutons désactivés).
  bool get estEnImport => _estEnImport;

  /// `true` si l'application sait importer un export.
  bool get peutImporter => _serviceImport != null;

  /// Résultat du dernier export réussi de cette session, ou `null`.
  ResultatExport? get dernierResultat => _dernierResultat;

  /// Erreur du dernier export ou import, ou `null` s'il a réussi.
  DescriptionErreur? get erreur => _erreur;

  /// Dossier où les exports sont écrits (bouton « Ouvrir le dossier »).
  String get dossierExports => _service.dossierExports;

  /// `true` (par défaut) si le prochain export écrit la progression de
  /// lecture (ticket #2). Choix gardé pendant la session seulement.
  bool get inclureProgression => _inclureProgression;

  /// Coche ou décoche « Inclure la progression de lecture ».
  void modifierInclureProgression(bool inclure) {
    if (inclure == _inclureProgression) return;
    _inclureProgression = inclure;
    notifier();
  }

  /// `true` si le prochain export écrit les identifiants d'API des sites
  /// (clés, jetons) en clair. **Décochée par défaut** (exigence du client),
  /// et à chaque ouverture de l'application : choix gardé pendant la
  /// session seulement.
  bool get inclureIdentifiantsApi => _inclureIdentifiantsApi;
  bool _inclureIdentifiantsApi = false;

  /// Coche ou décoche « Inclure les identifiants d'API ».
  void modifierInclureIdentifiantsApi(bool inclure) {
    if (inclure == _inclureIdentifiantsApi) return;
    _inclureIdentifiantsApi = inclure;
    notifier();
  }

  /// Exporte les titres et les sites, avec la progression de lecture si
  /// [inclureProgression] et les identifiants d'API si
  /// [inclureIdentifiantsApi]. Une `ErreurService` (fichier non écrit) ou une
  /// `ErreurBaseDeDonnees` devient un message lisible.
  ///
  /// Un second appel pendant l'export (double clic) reçoit le même résultat :
  /// le service n'écrit qu'une paire de fichiers.
  Future<ResultatAction<ResultatExport>> exporter() async {
    _estEnCours = true;
    _erreur = null;
    notifier();
    try {
      final resultat = await _service.exporter(
        inclureProgression: _inclureProgression,
        inclureIdentifiantsApi: _inclureIdentifiantsApi,
      );
      _dernierResultat = resultat;
      return ResultatAction<ResultatExport>.reussite(resultat);
    } catch (exception, pile) {
      final description = DescriptionErreur.depuis(exception, pile);
      _erreur = description;
      return ResultatAction<ResultatExport>.echec(description);
    } finally {
      _estEnCours = false;
      notifier();
    }
  }

  /// `true` pendant l'envoi d'une copie d'un fichier d'export (ticket #17) :
  /// les boutons d'envoi sont désactivés, la fenêtre système ne s'ouvre
  /// qu'une fois.
  bool get estEnEnvoi => _estEnEnvoi;

  /// Envoie une copie d'un fichier d'export vers un emplacement choisi par
  /// le client (ticket #17, Android) : [envoi] ouvre la fenêtre système et
  /// renvoie `true` si la copie est enregistrée, `false` si le client
  /// annule. L'état ne connaît pas la plateforme : l'interface lui passe
  /// l'envoi à faire.
  ///
  /// Réussite : `true` (copie enregistrée) ou `false` (annulation, rien
  /// d'enregistré). Une exception (fichier illisible, écriture refusée par
  /// l'emplacement choisi) devient une [DescriptionErreur]. Un appel pendant
  /// un envoi en cours (double appui) renvoie aussitôt `false` sans rouvrir
  /// de fenêtre.
  Future<ResultatAction<bool>> envoyerCopie(
    Future<bool> Function() envoi,
  ) async {
    if (_estEnEnvoi) {
      return const ResultatAction<bool>.reussite(false);
    }
    _estEnEnvoi = true;
    notifier();
    try {
      return ResultatAction<bool>.reussite(await envoi());
    } catch (exception, pile) {
      // Erreur du système (plugin, fichier) : notée dans le journal par
      // `DescriptionErreur.depuis` (erreur imprévue) pour le diagnostic.
      return ResultatAction<bool>.echec(
        DescriptionErreur.depuis(exception, pile),
      );
    } finally {
      _estEnEnvoi = false;
      notifier();
    }
  }

  /// Fichiers JSON proposés à l'import : ceux du dossier des exports (si
  /// l'application sait les lister) et le dernier export de la session,
  /// sans doublon. Une erreur de lecture du dossier donne une liste vide :
  /// le client peut toujours coller un chemin.
  Future<List<String>> chargerExportsDisponibles() async {
    final chemins = <String>[];
    final lister = _listerExports;
    if (lister != null) {
      try {
        chemins.addAll(await lister());
      } catch (_) {
        // Dossier absent ou illisible : rien à proposer.
      }
    }
    final dernier = _dernierResultat?.cheminJson;
    if (dernier != null && !chemins.contains(dernier)) {
      chemins.insert(0, dernier);
    }
    return chemins;
  }

  /// Importe le fichier [chemin] (fusion sans doublon, voir
  /// `ServiceImport`). Un fichier refusé (`ErreurService`) devient un
  /// message lisible ; les lignes en erreur sont dans le résultat.
  ///
  /// [reprendreProgression] (ticket #2, par défaut `true`) : marque lus les
  /// chapitres jusqu'au dernier chapitre lu du fichier, seulement si
  /// l'appareil est moins avancé (règle appliquée par le service).
  Future<ResultatAction<ResultatImport>> importer(
    String chemin, {
    bool reprendreProgression = true,
  }) async {
    final service = _serviceImport;
    final nettoye = chemin.trim();
    if (service == null || nettoye.isEmpty) {
      return const ResultatAction<ResultatImport>.echec(
        DescriptionErreur(NatureErreur.refus, detail: 'Aucun fichier choisi.'),
      );
    }
    _estEnImport = true;
    _erreur = null;
    notifier();
    try {
      final resultat = await service.importerFichier(
        nettoye,
        reprendreProgression: reprendreProgression,
      );
      return ResultatAction<ResultatImport>.reussite(resultat);
    } catch (exception, pile) {
      final description = DescriptionErreur.depuis(exception, pile);
      _erreur = description;
      return ResultatAction<ResultatImport>.echec(description);
    } finally {
      _estEnImport = false;
      notifier();
    }
  }
}
