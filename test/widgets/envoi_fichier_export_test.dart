// Tests de l'envoi d'un fichier d'export par la fenêtre « Enregistrer sous »
// (ticket #17), avec un faux FilePicker : aucune vraie fenêtre ne s'ouvre.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bibliotheque_perso/widgets/envoi_fichier_export.dart';
import 'package:bibliotheque_perso/widgets/textes.dart';
import 'package:file_picker/file_picker.dart';
// Seul moyen de remplacer l'implémentation de la plateforme (l'interface
// n'est pas exportée par file_picker 11.0.3).
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as chemins;

/// Faux sélecteur : note les arguments de `saveFile` et renvoie [reponse].
class FauxFilePicker extends FilePickerPlatform {
  /// Valeur renvoyée par [saveFile] (`null` : le client annule).
  String? reponse = 'content://documents/export.json';

  String? nomRecu;
  String? titreRecu;
  Uint8List? octetsRecus;
  int appels = 0;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    appels++;
    titreRecu = dialogTitle;
    nomRecu = fileName;
    octetsRecus = bytes;
    return reponse;
  }
}

void main() {
  late FilePickerPlatform precedent;
  late FauxFilePicker faux;
  late Directory dossier;

  setUp(() async {
    precedent = FilePickerPlatform.instance;
    faux = FauxFilePicker();
    FilePickerPlatform.instance = faux;
    dossier = await Directory.systemTemp.createTemp('envoi_export_');
  });

  tearDown(() async {
    FilePickerPlatform.instance = precedent;
    await dossier.delete(recursive: true);
  });

  test('passe le nom actuel du fichier et son contenu en octets', () async {
    const texte = '{"titre": "L’Attaque des Titans é"}\n';
    final chemin = chemins.join(
      dossier.path,
      'bibliotheque_perso-export-2026-12-02_1030.json',
    );
    await File(chemin).writeAsString(texte, encoding: utf8);

    final enregistre = await envoyerFichierExportSysteme(chemin: chemin);

    expect(enregistre, isTrue);
    expect(faux.appels, 1);
    expect(faux.nomRecu, 'bibliotheque_perso-export-2026-12-02_1030.json');
    expect(faux.titreRecu, Textes.titreEnvoiExport);
    // Octets obligatoires sous Android : contenu identique, accents compris.
    expect(utf8.decode(faux.octetsRecus!), texte);
  });

  test('annulation : renvoie false', () async {
    faux.reponse = null;
    final chemin = chemins.join(dossier.path, 'export.md');
    await File(chemin).writeAsString('# Export\n');

    expect(await envoyerFichierExportSysteme(chemin: chemin), isFalse);
  });

  test('fichier absent : lève une exception sans ouvrir la fenêtre', () async {
    final chemin = chemins.join(dossier.path, 'absent.json');

    await expectLater(
      envoyerFichierExportSysteme(chemin: chemin),
      throwsA(isA<FileSystemException>()),
    );
    expect(faux.appels, 0);
  });

  test('l\'envoi du système n\'est proposé que sous Android', () {
    expect(EnvoiFichierExport.systeme.estNecessaire, Platform.isAndroid);
  });
}
