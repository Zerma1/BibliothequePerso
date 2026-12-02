/// Envoi d'un fichier d'export vers un emplacement choisi par le client
/// (ticket #17) : sous Android, l'export est écrit dans le dossier privé de
/// l'application, invisible pour le client ; la fenêtre système
/// « Enregistrer sous » (Storage Access Framework) lui permet d'en déposer
/// une copie dans Téléchargements, sur Drive, etc.
library;

import 'dart:io' show File, Platform;

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as chemins;

import 'textes.dart';

/// Envoie une copie du fichier [chemin] (déjà écrit par l'export) vers un
/// emplacement choisi par le client. Renvoie `true` si la copie est
/// enregistrée, `false` si le client annule. Lève une exception si le fichier
/// ne peut pas être lu ou écrit.
typedef EnvoyerFichierExport = Future<bool> Function({required String chemin});

/// Envoi des fichiers d'export utilisé par la section « Sauvegarde et
/// export ». L'application utilise [EnvoiFichierExport.systeme] ; un test en
/// fournit un faux (via `Provider<EnvoiFichierExport>`) pour simuler la
/// plateforme et ne jamais ouvrir de vraie fenêtre.
class EnvoiFichierExport {
  /// Crée l'envoi : [envoyer] fait la copie ; [estNecessaire] vaut `true`
  /// sur une plateforme où le dossier des exports n'est pas visible.
  const EnvoiFichierExport({
    required this.envoyer,
    required this.estNecessaire,
  });

  /// Envoi réel : fenêtre « Enregistrer sous » du système (`file_picker`),
  /// proposé seulement sous Android.
  static final EnvoiFichierExport systeme = EnvoiFichierExport(
    envoyer: envoyerFichierExportSysteme,
    // Windows et Linux : le dossier des exports est dans « Documents »,
    // visible et ouvrable (« Ouvrir le dossier ») ; rien ne change.
    estNecessaire: Platform.isAndroid,
  );

  /// Fait la copie (voir [EnvoyerFichierExport]).
  final EnvoyerFichierExport envoyer;

  /// `true` si l'interface doit proposer d'envoyer les fichiers au lieu
  /// d'afficher leurs chemins et le bouton « Ouvrir le dossier ».
  final bool estNecessaire;
}

/// Fenêtre « Enregistrer sous » du système, avec le nom actuel du fichier
/// proposé ; le contenu est relu sur le disque et passé en octets.
///
/// `file_picker` 11.0.3 exige `bytes` sous Android et iOS (sinon
/// `ArgumentError`) : sous Android, c'est le plugin qui écrit ces octets dans
/// le document créé par le client (`Intent.ACTION_CREATE_DOCUMENT`).
// LIMITE : les octets sont relus depuis le fichier déjà écrit par
// `ServiceExport` (dossier privé de l'application) : le service ne fournit
// pas encore le contenu de l'export sans l'écrire.
Future<bool> envoyerFichierExportSysteme({required String chemin}) async {
  final octets = await File(chemin).readAsBytes();
  final destination = await FilePicker.saveFile(
    dialogTitle: Textes.titreEnvoiExport,
    // Le nom contient son extension (.json ou .md) : le plugin Android n'en
    // ajoute pas, et en déduit le type du document.
    fileName: chemins.basename(chemin),
    bytes: octets,
    lockParentWindow: true,
  );
  // `null` : le client a fermé la fenêtre sans choisir d'emplacement.
  return destination != null;
}
