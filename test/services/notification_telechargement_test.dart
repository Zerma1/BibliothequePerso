// Notification des téléchargements (0.8.0) : canal Android simulé par le
// messager de test, puis cycle de vie de la notification dans la file de
// téléchargement (base en mémoire, archives dans un dossier temporaire, faux
// site derrière un `MockClient`, fausse notification). Aucun code natif ni
// réseau réel.
import 'dart:async';
import 'dart:io';

import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_listes.dart';
import 'package:bibliotheque_perso/donnees/depot_parametres.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_telechargements.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/donnees/stockage_telechargements.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/contenu_chapitre.dart';
import 'package:bibliotheque_perso/modeles/fiche_titre.dart';
import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/telechargement.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:bibliotheque_perso/services/canal_reseau.dart';
import 'package:bibliotheque_perso/services/constantes_services.dart';
import 'package:bibliotheque_perso/services/erreur_service.dart';
import 'package:bibliotheque_perso/services/notification_telechargement.dart';
import 'package:bibliotheque_perso/services/service_parametres.dart';
import 'package:bibliotheque_perso/services/service_telechargement.dart';
import 'package:bibliotheque_perso/sources/client_http_poli.dart';
import 'package:bibliotheque_perso/sources/fabrique_sources.dart';
import 'package:bibliotheque_perso/sources/source_site.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';

/// Pages de chaque chapitre du faux site.
const int _pagesParChapitre = 2;

/// Fausse notification : note chaque appel (`demarrer`, `mettreAJour`,
/// `arreter`) avec ses arguments.
class _FausseNotification implements NotificationTelechargement {
  _FausseNotification({this.leve = false, this.accepte = true});

  /// Chaque appel lève (implémentation fautive).
  final bool leve;

  /// Réponse de [demarrer].
  final bool accepte;

  /// Appels, dans l'ordre : nom de la méthode.
  final List<String> appels = <String>[];

  /// Arguments des mises à jour : (fait, total, texte).
  final List<(int, int, String)> miseAJour = <(int, int, String)>[];

  /// Texte du démarrage.
  String? texteDemarrage;

  @override
  Future<bool> demarrer({required String titre, required String texte}) async {
    appels.add('demarrer');
    texteDemarrage = texte;
    if (leve) throw StateError('notification cassée');
    return accepte;
  }

  @override
  Future<bool> mettreAJour({
    required String titre,
    required String texte,
    required int fait,
    required int total,
  }) async {
    appels.add('mettreAJour');
    miseAJour.add((fait, total, texte));
    if (leve) throw StateError('notification cassée');
    return true;
  }

  @override
  Future<bool> arreter() async {
    appels.add('arreter');
    if (leve) throw StateError('notification cassée');
    return true;
  }

  @override
  Future<bool> notificationsPermises() async {
    if (leve) throw StateError('notification cassée');
    return false;
  }

  @override
  Future<bool> demanderPermissionNotifications() async {
    appels.add('demanderPermission');
    if (leve) throw StateError('notification cassée');
    return true;
  }
}

/// Paramètres dont le réglage de l'arrière-plan ne peut pas être lu (base
/// abîmée ou occupée).
class _ParametresIllisibles extends ServiceParametres {
  _ParametresIllisibles(super.depot);

  @override
  Future<bool> chargerTelechargementArrierePlan() =>
      Future<bool>.error(StateError('base illisible'));
}

/// Faux canal du réseau, modifiable pendant le test.
class _FauxCanal implements CanalReseau {
  _FauxCanal(this.type);

  TypeReseau type;

  @override
  Future<TypeReseau> lireTypeReseau() async => type;
}

/// Faux site : une page de chapitre puis [_pagesParChapitre] images.
class _FausseSource implements SourceSite {
  _FausseSource(this._client, this._urlBase);

  final ClientHttpPoli _client;
  final String _urlBase;

  @override
  Future<List<Titre>> rechercher(String requete) async => const <Titre>[];

  @override
  Future<FicheTitre> recupererFiche(String urlTitre) =>
      throw UnimplementedError();

  @override
  Future<List<Chapitre>> recupererChapitres(String urlTitre) async =>
      const <Chapitre>[];

  @override
  Future<ContenuChapitre> recupererContenu(String urlChapitre) async {
    await _client.recupererTexte(Uri.parse(urlChapitre));
    final numero = Uri.parse(urlChapitre).pathSegments.last;
    return ContenuChapitre.images(<String>[
      for (var page = 1; page <= _pagesParChapitre; page++)
        '$_urlBase/img/$numero/$page.jpg',
    ]);
  }
}

/// Fabrique qui renvoie le faux site pour toute source.
class _FausseFabrique extends FabriqueSources {
  _FausseFabrique(this._clientSite) : super(_clientSite);

  final ClientHttpPoli _clientSite;

  @override
  SourceSite creer(
    Source source, {
    List<String>? niveauxContenuRecherche,
    IdentifiantsApi? identifiantsApi,
  }) => _FausseSource(_clientSite, source.urlBase);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('canal Android', () {
    const canal = MethodChannel(NotificationTelechargementAndroid.nomCanal);
    final messager =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<MethodCall> appels;

    setUp(() => appels = <MethodCall>[]);
    tearDown(() => messager.setMockMethodCallHandler(canal, null));

    test('les méthodes envoient leur nom et leurs arguments, et renvoient la '
        'réponse du côté natif', () async {
      messager.setMockMethodCallHandler(canal, (MethodCall appel) async {
        appels.add(appel);
        return true;
      });
      const notification = NotificationTelechargementAndroid();

      expect(await notification.demarrer(titre: 'T', texte: 'A'), isTrue);
      expect(
        await notification.mettreAJour(
          titre: 'T',
          texte: 'B',
          fait: 2,
          total: 5,
        ),
        isTrue,
      );
      expect(await notification.arreter(), isTrue);
      expect(await notification.notificationsPermises(), isTrue);
      expect(await notification.demanderPermissionNotifications(), isTrue);

      expect(appels.map((a) => a.method), <String>[
        'demarrer',
        'mettreAJour',
        'arreter',
        'notificationsPermises',
        'demanderPermissionNotifications',
      ]);
      expect(appels[0].arguments, <String, Object>{'titre': 'T', 'texte': 'A'});
      expect(appels[1].arguments, <String, Object>{
        'titre': 'T',
        'texte': 'B',
        'fait': 2,
        'total': 5,
      });
    });

    test('un canal absent ou en erreur renvoie false sans lever', () async {
      const notification = NotificationTelechargementAndroid();
      expect(await notification.demarrer(titre: 'T', texte: 'A'), isFalse);
      expect(await notification.notificationsPermises(), isFalse);

      messager.setMockMethodCallHandler(
        canal,
        (MethodCall appel) async => throw PlatformException(code: 'refus'),
      );
      expect(await notification.arreter(), isFalse);
      expect(await notification.demanderPermissionNotifications(), isFalse);

      // Réponse inattendue : seule `true` vaut une réussite.
      messager.setMockMethodCallHandler(canal, (MethodCall appel) async => 1);
      expect(await notification.notificationsPermises(), isFalse);
    });
  });

  group('textes de la notification', () {
    test('le nombre de chapitres en attente est accordé', () {
      expect(texteNotificationEnAttente(1), '1 chapitre en attente');
      expect(texteNotificationEnAttente(3), '3 chapitres en attente');
    });

    test("l'avancement donne le titre et le nombre de chapitres traités", () {
      expect(
        texteNotificationAvancement(1, 1, null),
        '1 sur 1 chapitre traité',
      );
      expect(
        texteNotificationAvancement(2, 5, 'Titre A'),
        '« Titre A » : 2 sur 5 chapitres traités',
      );
    });
  });

  group('file de téléchargement', () {
    late Database base;
    late Directory dossier;
    late DepotChapitres depotChapitres;
    late DepotTitres depotTitres;
    late DepotSources depotSources;
    late DepotTelechargements depot;
    late ServiceParametres parametres;
    late ClientHttpPoli client;
    ServiceTelechargement? service;
    // Portes propres à un chapitre (par numéro dans l'URL) : sa première
    // image attend leur ouverture.
    late Map<String, Completer<void>> portesParChapitre;
    late Set<String> chapitresBloques;
    late int requetes;

    setUp(() async {
      base = await ouvrirBaseDeTest();
      dossier = await Directory.systemTemp.createTemp('notification_tel');
      portesParChapitre = <String, Completer<void>>{};
      chapitresBloques = <String>{};
      requetes = 0;
      service = null;
      client = ClientHttpPoli(
        client: MockClient((http.Request requete) async {
          requetes++;
          final segments = requete.url.pathSegments;
          if (segments.first == 'img') {
            final porte = portesParChapitre[segments[1]];
            if (porte != null && segments.last == '1.jpg') {
              chapitresBloques.add(segments[1]);
              await porte.future;
            }
            return http.Response.bytes(
              <int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3],
              200,
              headers: <String, String>{'content-type': 'image/jpeg'},
            );
          }
          return http.Response(
            '<html><body>chapitre</body></html>',
            200,
            headers: <String, String>{
              'content-type': 'text/html; charset=utf-8',
            },
          );
        }),
        delaiParDomaine: const Duration(milliseconds: 1),
      );
      depotSources = DepotSources(base);
      depotTitres = DepotTitres(base);
      depotChapitres = DepotChapitres(base);
      depot = DepotTelechargements(base);
      parametres = ServiceParametres(DepotParametres(base));
      // Un chapitre à la fois : ordre des appels prévisible.
      await parametres.enregistrerTelechargementsSimultanes(1);
      // Depuis la 0.8.1, la notification ne démarre qu'avec l'autorisation
      // du téléchargement en arrière-plan : donnée ici pour les tests du
      // cycle de vie, retirée dans ceux qui vérifient le refus.
      await parametres.enregistrerTelechargementArrierePlan(true);
    });

    tearDown(() async {
      await service?.fermer();
      await base.close();
      await dossier.delete(recursive: true);
    });

    ServiceTelechargement creerService(
      NotificationTelechargement? notification, {
      Duration intervalle = Duration.zero,
      CanalReseau? canal,
      bool estTacheDeFond = false,
    }) {
      final nouveau = ServiceTelechargement(
        depotTelechargements: depot,
        depotChapitres: depotChapitres,
        depotTitres: depotTitres,
        depotListes: DepotListes(base),
        depotSources: depotSources,
        stockage: StockageTelechargements(dossier.path),
        fabriqueSources: _FausseFabrique(client),
        client: client,
        serviceParametres: parametres,
        identifiantVerrou: 'application',
        estTacheDeFond: estTacheDeFond,
        canalReseau: canal,
        notificationTelechargement: notification,
        intervalleNotification: intervalle,
      );
      service = nouveau;
      return nouveau;
    }

    /// Crée un titre « Titre A » de [nombre] chapitres et les met en file.
    Future<List<int>> mettreEnFile(int nombre) async {
      final source = await depotSources.enregistrerSource(
        const Source(
          nom: 'Site A',
          urlBase: 'https://site-a.test',
          typeSource: TypeSource.madara,
          langueParDefaut: 'fr',
        ),
      );
      final titre = await depotTitres.enregistrerTitre(
        Titre(
          idSource: source.id,
          urlTitre: 'https://site-a.test/titre',
          nom: 'Titre A',
        ),
      );
      await depotChapitres.enregistrerChapitres(<Chapitre>[
        for (var n = 1; n <= nombre; n++)
          Chapitre(
            idTitre: titre.id,
            urlChapitre: 'https://site-a.test/chapitre/$n',
            nom: 'Chapitre $n',
            numero: n.toDouble(),
            langue: 'fr',
          ),
      ]);
      final ids = <int>[
        for (final chapitre in await depotChapitres.chargerChapitres(titre.id!))
          chapitre.id!,
      ]..sort();
      for (final id in ids) {
        await depot.ajouterEnFile(id);
      }
      return ids;
    }

    /// Attend (au plus 10 s) que [condition] soit vraie.
    Future<void> attendreQue(FutureOr<bool> Function() condition) async {
      for (var essai = 0; essai < 1000; essai++) {
        if (await condition()) return;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      fail("La condition attendue ne s'est jamais réalisée.");
    }

    Future<bool> tousTermines(List<int> ids) async {
      for (final id in ids) {
        final ligne = await depot.chargerParChapitre(id);
        if (ligne?.statut != StatutTelechargement.termine) return false;
      }
      return true;
    }

    test('la notification démarre au premier chapitre, suit chaque chapitre '
        "et s'arrête quand la file est vide", () async {
      final ids = await mettreEnFile(3);
      final notification = _FausseNotification();
      final telechargement = creerService(notification);

      await telechargement.lancerTraitement();
      await attendreQue(() => notification.appels.contains('arreter'));

      expect(await tousTermines(ids), isTrue);
      expect(notification.appels, <String>[
        'demarrer',
        'mettreAJour',
        'mettreAJour',
        'mettreAJour',
        'arreter',
      ]);
      expect(notification.texteDemarrage, '3 chapitres en attente');
      expect(notification.miseAJour.map((m) => (m.$1, m.$2)), <(int, int)>[
        (1, 3),
        (2, 3),
        (3, 3),
      ]);
      expect(notification.miseAJour.last.$3, contains('Titre A'));
    });

    test('une file vide ne démarre aucune notification', () async {
      final notification = _FausseNotification();
      final telechargement = creerService(notification);

      await telechargement.lancerTraitement();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(notification.appels, isEmpty);
    });

    test('les mises à jour sont limitées à une par intervalle', () async {
      final ids = await mettreEnFile(3);
      final notification = _FausseNotification();
      final telechargement = creerService(
        notification,
        intervalle: const Duration(hours: 1),
      );

      await telechargement.lancerTraitement();
      await attendreQue(() => notification.appels.contains('arreter'));

      expect(await tousTermines(ids), isTrue);
      // Toutes les mises à jour tombent dans l'heure qui suit le
      // démarrage : la mise à jour retardée est annulée par l'arrêt.
      expect(notification.appels, <String>['demarrer', 'arreter']);
    });

    test('une mise à jour retardée part une fois l\'intervalle écoulé, avec '
        "l'état du moment", () async {
      final ids = await mettreEnFile(2);
      final notification = _FausseNotification();
      final porte = portesParChapitre['2'] = Completer<void>();
      // Intervalle d'une seconde : avec 150 ms, le test échouait parfois
      // quand toute la suite tournait en même temps (machine chargée).
      final telechargement = creerService(
        notification,
        intervalle: const Duration(seconds: 1),
      );

      final traitement = telechargement.lancerTraitement();
      await attendreQue(() => chapitresBloques.contains('2'));
      // Le chapitre 1 est fini depuis moins d'une seconde : rien encore.
      expect(notification.appels, <String>['demarrer']);
      await attendreQue(() => notification.appels.contains('mettreAJour'));
      expect(notification.miseAJour.single.$1, 1);
      porte.complete();
      await traitement;
      await attendreQue(() => notification.appels.contains('arreter'));
      expect(await tousTermines(ids), isTrue);
    });

    test("la notification s'arrête quand la file attend le Wi-Fi", () async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      final ids = await mettreEnFile(3);
      final canal = _FauxCanal(TypeReseau.nonFacture);
      final notification = _FausseNotification();
      final porte = portesParChapitre['1'] = Completer<void>();
      final telechargement = creerService(
        notification,
        canal: canal,
        estTacheDeFond: false,
      );

      final traitement = telechargement.lancerTraitement();
      await attendreQue(() => chapitresBloques.contains('1'));
      canal.type = TypeReseau.facture;
      porte.complete();
      await traitement;
      await attendreQue(() => notification.appels.contains('arreter'));

      expect(telechargement.enAttenteWifi, isTrue);
      expect(notification.appels.first, 'demarrer');
      expect(notification.appels.last, 'arreter');
      expect(
        (await depot.chargerParChapitre(ids[1]))!.statut,
        StatutTelechargement.enAttente,
      );
    });

    test("la notification s'arrête quand la file est mise en pause", () async {
      await mettreEnFile(3);
      final notification = _FausseNotification();
      final porte = portesParChapitre['1'] = Completer<void>();
      final telechargement = creerService(notification);
      final dossierChapitres = ServiceDossierChapitres(
        serviceTelechargement: telechargement,
        depotParametres: DepotParametres(base),
        cheminDossierParDefaut: () async => dossier.path,
      );

      final traitement = telechargement.lancerTraitement();
      await attendreQue(() => chapitresBloques.contains('1'));
      // Changement de dossier refusé pendant un chapitre : la file est mise
      // en pause et s'arrête après ce chapitre.
      await expectLater(
        dossierChapitres.changerDossierChapitres('${dossier.path}_autre'),
        throwsA(isA<ErreurService>()),
      );
      addTearDown(() async {
        final autre = Directory('${dossier.path}_autre');
        if (await autre.exists()) await autre.delete(recursive: true);
      });
      porte.complete();
      await traitement;
      await attendreQue(() => notification.appels.contains('arreter'));

      expect(notification.appels.first, 'demarrer');
      expect(notification.appels.last, 'arreter');
      expect(requetes, greaterThan(0));
    });

    test('une notification qui lève ne gêne aucun téléchargement', () async {
      final ids = await mettreEnFile(2);
      final notification = _FausseNotification(leve: true);
      final telechargement = creerService(notification);

      await telechargement.lancerTraitement();
      await attendreQue(() => notification.appels.contains('arreter'));

      expect(await tousTermines(ids), isTrue);
      expect(await telechargement.notificationsPermises(), isFalse);
      expect(await telechargement.demanderPermissionNotifications(), isFalse);
    });

    test('une notification refusée par le système ne reçoit pas de mise à '
        'jour, mais est quand même arrêtée', () async {
      final ids = await mettreEnFile(2);
      final notification = _FausseNotification(accepte: false);
      final telechargement = creerService(notification);

      await telechargement.lancerTraitement();
      await attendreQue(() => notification.appels.contains('arreter'));

      expect(await tousTermines(ids), isTrue);
      expect(notification.appels, <String>['demarrer', 'arreter']);
    });

    test(
      'dans la tâche de fond, aucune notification n\'est affichée',
      () async {
        final ids = await mettreEnFile(2);
        final notification = _FausseNotification();
        final telechargement = creerService(notification, estTacheDeFond: true);

        await telechargement.lancerTraitement();
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(await tousTermines(ids), isTrue);
        expect(notification.appels, isEmpty);
      },
    );

    test('sans notification, les téléchargements se font et la permission '
        'est considérée comme accordée', () async {
      final ids = await mettreEnFile(2);
      final telechargement = creerService(null);

      await telechargement.lancerTraitement();

      expect(await tousTermines(ids), isTrue);
      expect(await telechargement.notificationsPermises(), isTrue);
      expect(await telechargement.demanderPermissionNotifications(), isTrue);
    });

    test("sans l'autorisation du téléchargement en arrière-plan, aucune "
        'notification ne démarre et les chapitres se téléchargent quand '
        'même', () async {
      await parametres.enregistrerTelechargementArrierePlan(false);
      final ids = await mettreEnFile(3);
      final notification = _FausseNotification();
      final telechargement = creerService(notification);

      await telechargement.lancerTraitement();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(await tousTermines(ids), isTrue);
      expect(notification.appels, isEmpty);
    });

    test("avec l'autorisation du téléchargement en arrière-plan, la "
        'notification démarre au premier chapitre', () async {
      final ids = await mettreEnFile(1);
      final notification = _FausseNotification();
      final telechargement = creerService(notification);

      expect(await telechargement.telechargementArrierePlanAutorise(), isTrue);
      await telechargement.lancerTraitement();
      await attendreQue(() => notification.appels.contains('arreter'));

      expect(await tousTermines(ids), isTrue);
      expect(notification.appels.first, 'demarrer');
    });

    test("l'autorisation donnée pendant un téléchargement démarre la "
        'notification tout de suite', () async {
      await parametres.enregistrerTelechargementArrierePlan(false);
      final ids = await mettreEnFile(2);
      final notification = _FausseNotification();
      final porte = portesParChapitre['1'] = Completer<void>();
      final telechargement = creerService(notification);

      final traitement = telechargement.lancerTraitement();
      await attendreQue(() => chapitresBloques.contains('1'));
      expect(notification.appels, isEmpty);

      await parametres.enregistrerTelechargementArrierePlan(true);
      await telechargement.appliquerReglageArrierePlan();
      await attendreQue(() => notification.appels.contains('demarrer'));

      porte.complete();
      await traitement;
      await attendreQue(() => notification.appels.contains('arreter'));
      expect(await tousTermines(ids), isTrue);
      expect(notification.appels.first, 'demarrer');
      expect(notification.appels.last, 'arreter');
    });

    test("le refus donné pendant un téléchargement retire la notification "
        'sans arrêter les chapitres', () async {
      final ids = await mettreEnFile(2);
      final notification = _FausseNotification();
      final porte = portesParChapitre['1'] = Completer<void>();
      final telechargement = creerService(notification);

      final traitement = telechargement.lancerTraitement();
      await attendreQue(() => chapitresBloques.contains('1'));
      await attendreQue(() => notification.appels.contains('demarrer'));

      await parametres.enregistrerTelechargementArrierePlan(false);
      await telechargement.appliquerReglageArrierePlan();
      await attendreQue(() => notification.appels.contains('arreter'));

      porte.complete();
      await traitement;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await tousTermines(ids), isTrue);
      // Plus aucun appel après le retrait : ni mise à jour ni redémarrage
      // au chapitre suivant.
      expect(notification.appels, <String>['demarrer', 'arreter']);
    });

    test('appliquer le réglage sans file en cours ne démarre rien', () async {
      final notification = _FausseNotification();
      final telechargement = creerService(notification);

      await telechargement.appliquerReglageArrierePlan();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(notification.appels, isEmpty);
    });

    test("l'autorisation de l'arrière-plan vaut faux si le réglage est "
        'illisible', () async {
      final telechargement = ServiceTelechargement(
        depotTelechargements: depot,
        depotChapitres: depotChapitres,
        depotTitres: depotTitres,
        depotListes: DepotListes(base),
        depotSources: depotSources,
        stockage: StockageTelechargements(dossier.path),
        fabriqueSources: _FausseFabrique(client),
        client: client,
        serviceParametres: _ParametresIllisibles(DepotParametres(base)),
        identifiantVerrou: 'application',
        estTacheDeFond: false,
      );
      service = telechargement;

      expect(await telechargement.telechargementArrierePlanAutorise(), isFalse);
    });

    test(
      'la permission est lue et demandée auprès de la notification',
      () async {
        final notification = _FausseNotification();
        final telechargement = creerService(notification);

        expect(await telechargement.notificationsPermises(), isFalse);
        expect(await telechargement.demanderPermissionNotifications(), isTrue);
        expect(notification.appels, <String>['demanderPermission']);
      },
    );
  });
}
