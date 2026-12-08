/// Choix d'un dossier dans l'explorateur de fichiers du système (bouton
/// « Parcourir… » du changement de dossier des chapitres, ticket #22).
library;

import 'package:file_picker/file_picker.dart';

import 'textes.dart';

/// Ouvre l'explorateur pour choisir un dossier ; renvoie son chemin, ou
/// `null` si le client annule. [dossierInitial] : dossier ouvert en premier
/// (s'il est pris en charge).
typedef ChoisirDossier = Future<String?> Function({String? dossierInitial});

/// Sélecteur de dossier utilisé par le dialogue « Changer de dossier ».
/// L'application utilise [SelecteurDossier.systeme] ; un test en fournit un
/// faux (via `Provider<SelecteurDossier>`) pour ne jamais ouvrir de vraie
/// fenêtre.
class SelecteurDossier {
  /// Crée un sélecteur qui appelle [choisir].
  const SelecteurDossier(this.choisir);

  /// Sélecteur réel : explorateur de fichiers du système (`file_picker`).
  static const SelecteurDossier systeme = SelecteurDossier(
    choisirDossierSysteme,
  );

  /// Ouvre le choix du dossier.
  final ChoisirDossier choisir;
}

/// Explorateur de dossiers du système (Windows, Linux, Android). Renvoie
/// `null` si le client annule.
Future<String?> choisirDossierSysteme({String? dossierInitial}) {
  // LIMITE : `initialDirectory` n'est pris en compte que sous Windows,
  // Linux et macOS (documentation de file_picker 11.0.3). Sous Android, un
  // dossier protégé est renvoyé sous la forme « / » : le service refuse
  // alors le changement avec un message qui cite les emplacements permis.
  return FilePicker.getDirectoryPath(
    dialogTitle: Textes.titreChoixDossierChapitres,
    initialDirectory: dossierInitial,
    // Sous Windows, la fenêtre reste devant l'application tant qu'elle est
    // ouverte (comme une boîte de dialogue).
    lockParentWindow: true,
  );
}
