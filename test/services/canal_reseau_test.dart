// Canal natif du type de réseau (ticket #15) : réponses simulées par le
// messager de test de Flutter, aucun code natif ni réseau réel.
import 'package:bibliotheque_perso/services/canal_reseau.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const canal = MethodChannel(CanalReseauAndroid.nomCanal);
  final messager =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messager.setMockMethodCallHandler(canal, null));

  /// Fait répondre [reponse] au canal (ou lever ce qu'elle lève).
  void repondre(Future<Object?> Function() reponse) {
    messager.setMockMethodCallHandler(canal, (MethodCall appel) {
      expect(appel.method, CanalReseauAndroid.methodeLireTypeReseau);
      return reponse();
    });
  }

  test('les trois réponses du côté natif donnent le type de réseau '
      'correspondant', () async {
    const lecteur = CanalReseauAndroid();
    repondre(() async => 'non_facture');
    expect(await lecteur.lireTypeReseau(), TypeReseau.nonFacture);
    repondre(() async => 'facture');
    expect(await lecteur.lireTypeReseau(), TypeReseau.facture);
    repondre(() async => 'aucun');
    expect(await lecteur.lireTypeReseau(), TypeReseau.aucun);
  });

  test('un canal non enregistré (autre plateforme, tâche de fond) donne un '
      'réseau inconnu sans lever', () async {
    messager.setMockMethodCallHandler(canal, null);
    expect(
      await const CanalReseauAndroid().lireTypeReseau(),
      TypeReseau.inconnu,
    );
  });

  test('une erreur du côté natif donne un réseau inconnu sans lever', () async {
    repondre(() async => throw PlatformException(code: 'erreur'));
    expect(
      await const CanalReseauAndroid().lireTypeReseau(),
      TypeReseau.inconnu,
    );
  });

  test('une réponse inattendue (autre texte, nombre, rien) donne un réseau '
      'inconnu', () async {
    const lecteur = CanalReseauAndroid();
    repondre(() async => 'wifi');
    expect(await lecteur.lireTypeReseau(), TypeReseau.inconnu);
    repondre(() async => 3);
    expect(await lecteur.lireTypeReseau(), TypeReseau.inconnu);
    repondre(() async => null);
    expect(await lecteur.lireTypeReseau(), TypeReseau.inconnu);
  });
}
