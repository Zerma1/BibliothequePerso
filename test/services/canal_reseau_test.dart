// Type du réseau (ticket #15, Windows et Linux en 0.8.0) : canal natif
// simulé par le messager de test de Flutter, et sorties de nmcli
// enregistrées passées par un faux exécuteur. Aucun code natif, aucun
// processus ni réseau réel.
import 'dart:async';
import 'dart:io' show ProcessException, ProcessResult;

import 'package:bibliotheque_perso/services/canal_reseau.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sortie de `nmcli -t -f NAME,TYPE,DEVICE,STATE connection show --active`
/// avec le Wi-Fi actif (et l'interface de bouclage de NetworkManager 1.42).
const String _wifiActif =
    'lo:loopback:lo:activated\n'
    'Maison\\: 5 GHz:802-11-wireless:wlp2s0:activated\n';

/// Faux exécuteur : répond selon la commande, note les appels.
class _FauxExecuteur {
  _FauxExecuteur({
    this.actives = _wifiActif,
    this.facturation = 'GENERAL.METERED:no\n',
    this.codeActives = 0,
    this.erreur,
    this.bloquer = false,
  });

  final String actives;
  final String facturation;
  final int codeActives;
  final Object? erreur;
  final bool bloquer;
  final List<List<String>> appels = <List<String>>[];

  Future<ProcessResult> call(
    String executable,
    List<String> arguments,
    Duration delai,
  ) async {
    expect(executable, CanalReseauLinux.commande);
    appels.add(arguments);
    final leve = erreur;
    if (leve != null) throw leve;
    if (bloquer) await Completer<void>().future;
    if (arguments.contains('connection')) {
      return ProcessResult(1, codeActives, actives, '');
    }
    return ProcessResult(2, 0, facturation, '');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('canal natif (Android, Windows)', () {
    const canal = MethodChannel(CanalReseauNatif.nomCanal);
    final messager =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messager.setMockMethodCallHandler(canal, null));

    /// Fait répondre [reponse] au canal (ou lever ce qu'elle lève).
    void repondre(Future<Object?> Function() reponse) {
      messager.setMockMethodCallHandler(canal, (MethodCall appel) {
        expect(appel.method, CanalReseauNatif.methodeLireTypeReseau);
        return reponse();
      });
    }

    test('les trois réponses du côté natif donnent le type de réseau '
        'correspondant', () async {
      const lecteur = CanalReseauNatif();
      repondre(() async => 'non_facture');
      expect(await lecteur.lireTypeReseau(), TypeReseau.nonFacture);
      repondre(() async => 'facture');
      expect(await lecteur.lireTypeReseau(), TypeReseau.facture);
      repondre(() async => 'aucun');
      expect(await lecteur.lireTypeReseau(), TypeReseau.aucun);
    });

    test("l'ancien nom CanalReseauAndroid désigne toujours le canal natif", () {
      const CanalReseau lecteur = CanalReseauAndroid();
      expect(lecteur, isA<CanalReseauNatif>());
    });

    test('un canal non enregistré (autre plateforme, tâche de fond) donne un '
        'réseau inconnu sans lever', () async {
      messager.setMockMethodCallHandler(canal, null);
      expect(
        await const CanalReseauNatif().lireTypeReseau(),
        TypeReseau.inconnu,
      );
    });

    test(
      'une erreur du côté natif donne un réseau inconnu sans lever',
      () async {
        repondre(() async => throw PlatformException(code: 'erreur'));
        expect(
          await const CanalReseauNatif().lireTypeReseau(),
          TypeReseau.inconnu,
        );
      },
    );

    test('une réponse inattendue (autre texte, nombre, rien) donne un réseau '
        'inconnu', () async {
      const lecteur = CanalReseauNatif();
      repondre(() async => 'wifi');
      expect(await lecteur.lireTypeReseau(), TypeReseau.inconnu);
      repondre(() async => 3);
      expect(await lecteur.lireTypeReseau(), TypeReseau.inconnu);
      repondre(() async => null);
      expect(await lecteur.lireTypeReseau(), TypeReseau.inconnu);
    });
  });

  group('Linux (nmcli)', () {
    Future<TypeReseau> lire(
      _FauxExecuteur executeur, {
      Duration delai = const Duration(seconds: 2),
    }) => CanalReseauLinux(
      executer: executeur.call,
      delai: delai,
    ).lireTypeReseau();

    test('un réseau facturé (« yes ») donne un réseau facturé, lu sur '
        "l'interface de la connexion active", () async {
      final executeur = _FauxExecuteur(facturation: 'GENERAL.METERED:yes\n');
      expect(await lire(executeur), TypeReseau.facture);
      expect(executeur.appels, hasLength(2));
      expect(
        executeur.appels.last,
        CanalReseauLinux.argumentsFacturation('wlp2s0'),
      );
    });

    test('une facturation déduite par NetworkManager (« (guessed) ») vaut '
        'une facturation réglée', () async {
      expect(
        await lire(
          _FauxExecuteur(facturation: 'GENERAL.METERED:yes (guessed)'),
        ),
        TypeReseau.facture,
      );
      expect(
        await lire(_FauxExecuteur(facturation: 'GENERAL.METERED:no (guessed)')),
        TypeReseau.nonFacture,
      );
    });

    test('un réseau non facturé (« no ») donne un réseau non facturé, avec '
        'ou sans le nom du champ', () async {
      expect(await lire(_FauxExecuteur()), TypeReseau.nonFacture);
      expect(
        await lire(_FauxExecuteur(facturation: 'no\n')),
        TypeReseau.nonFacture,
      );
    });

    test(
      'une facturation inconnue (« unknown ») donne un réseau inconnu',
      () async {
        expect(
          await lire(_FauxExecuteur(facturation: 'GENERAL.METERED:unknown')),
          TypeReseau.inconnu,
        );
      },
    );

    test('aucune connexion active (sortie vide ou bouclage seul) donne « pas '
        'de réseau » sans seconde commande', () async {
      final vide = _FauxExecuteur(actives: '');
      expect(await lire(vide), TypeReseau.aucun);
      expect(vide.appels, hasLength(1));
      expect(
        await lire(_FauxExecuteur(actives: 'lo:loopback:lo:activated\n')),
        TypeReseau.aucun,
      );
    });

    test('une connexion encore en cours d\'activation donne un réseau '
        'inconnu, pas une absence de réseau', () async {
      expect(
        await lire(
          _FauxExecuteur(actives: 'Maison:802-11-wireless:wlp2s0:activating\n'),
        ),
        TypeReseau.inconnu,
      );
    });

    test('nmcli absent donne un réseau inconnu sans lever', () async {
      expect(
        await lire(
          _FauxExecuteur(
            erreur: const ProcessException('nmcli', <String>[], 'introuvable'),
          ),
        ),
        TypeReseau.inconnu,
      );
    });

    test('NetworkManager arrêté (code de sortie non nul) donne un réseau '
        'inconnu', () async {
      expect(
        await lire(_FauxExecuteur(actives: '', codeActives: 8)),
        TypeReseau.inconnu,
      );
    });

    test('une commande qui ne répond pas donne un réseau inconnu dans le '
        'délai', () async {
      final chrono = Stopwatch()..start();
      expect(
        await lire(
          _FauxExecuteur(bloquer: true),
          delai: const Duration(milliseconds: 50),
        ),
        TypeReseau.inconnu,
      );
      expect(chrono.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test('une sortie illisible donne un réseau inconnu', () async {
      expect(
        await lire(_FauxExecuteur(actives: 'Erreur : n\'importe quoi\n')),
        TypeReseau.inconnu,
      );
      expect(
        await lire(_FauxExecuteur(facturation: '\u0000\u0001 ???')),
        TypeReseau.inconnu,
      );
    });

    test('les champs de nmcli respectent les « : » et « \\ » échappés', () {
      expect(
        CanalReseauLinux.decouperChampsTerse(
          r'Nom\: A\\B:wifi:wlan0:activated',
        ),
        <String>[r'Nom: A\B', 'wifi', 'wlan0', 'activated'],
      );
    });

    test('une sortie qui n\'est pas de l\'UTF-8 valide est lue sans erreur, '
        'les octets fautifs remplacés', () async {
      // 0xFF et 0xC3 seul ne sont jamais de l'UTF-8 valide.
      final texte = await lireSortieCommande(
        Stream<List<int>>.fromIterable(<List<int>>[
          <int>[0x6E, 0x6F, 0xFF],
          <int>[0xC3],
        ]),
      );
      expect(texte, startsWith('no'));
      expect(texte, contains('�'));
      // Sortie abîmée : le type de réseau reste lisible ou devient inconnu,
      // jamais une exception.
      expect(
        CanalReseauLinux.typeDepuisFacturation('GENERAL.METERED:$texte'),
        isA<TypeReseau>(),
      );
    });

    test('la première connexion activée hors bouclage est retenue', () {
      expect(CanalReseauLinux.interfacePrincipale(_wifiActif), 'wlp2s0');
      expect(
        CanalReseauLinux.interfacePrincipale(
          'Filaire:802-3-ethernet:enp3s0:activated\n'
          'Maison:802-11-wireless:wlp2s0:activated\n',
        ),
        'enp3s0',
      );
    });
  });
}
