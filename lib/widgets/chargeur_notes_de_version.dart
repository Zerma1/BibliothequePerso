/// Lecture du fichier des notes de mise à jour (asset de l'application).
library;

import 'package:flutter/services.dart' show rootBundle;

import '../etat/etat_notes_de_version.dart';

/// Chemin de l'asset des notes (déclaré dans `pubspec.yaml`).
const String cheminNotesDeVersion = 'assets/notes_de_version.md';

/// Lecteur du texte des notes utilisé par `EcranNotesDeVersion`.
/// L'application utilise [ChargeurNotesDeVersion.application] ; un test en
/// fournit un autre (via `Provider<ChargeurNotesDeVersion>`) pour choisir le
/// texte ou simuler un échec.
class ChargeurNotesDeVersion {
  /// Crée un chargeur qui appelle [charger].
  const ChargeurNotesDeVersion(this.charger);

  /// Chargeur réel : asset [cheminNotesDeVersion].
  static const ChargeurNotesDeVersion application = ChargeurNotesDeVersion(
    chargerNotesDeVersionAsset,
  );

  /// Lit le texte brut des notes.
  final ChargerTexteNotes charger;
}

/// Lit l'asset des notes de mise à jour.
Future<String> chargerNotesDeVersionAsset() =>
    rootBundle.loadString(cheminNotesDeVersion);
