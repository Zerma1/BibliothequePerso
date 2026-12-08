// « Télécharger seulement en Wi-Fi » (ticket #15) : réglage, et file de
// téléchargement face aux types de réseau. Base en mémoire, archives dans un
// dossier temporaire, faux site derrière un `MockClient` et faux canal du
// réseau : aucun appel réseau réel, aucun code natif.
import 'dart:async';
import 'dart:io';

import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_listes.dart';
import 'package:bibliotheque_perso/donnees/depot_parametres.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_telechargements.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/donnees/stockage_telechargements.dart';
import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/contenu_chapitre.dart';
import 'package:bibliotheque_perso/modeles/fiche_titre.dart';
import 'package:bibliotheque_perso/modeles/journal.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/telechargement.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:bibliotheque_perso/services/canal_reseau.dart';
import 'package:bibliotheque_perso/services/service_parametres.dart';
import 'package:bibliotheque_perso/services/service_telechargement.dart';
import 'package:bibliotheque_perso/sources/client_http_poli.dart';
import 'package:bibliotheque_perso/sources/fabrique_sources.dart';
import 'package:bibliotheque_perso/sources/source_site.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';

/// Pages de chaque chapitre du faux site.
const int _pagesParChapitre = 2;

/// Écart réduit entre deux relectures du réseau pendant l'attente du Wi-Fi
/// (30 s en vrai).
const Duration _intervalleCourt = Duration(milliseconds: 30);

/// Faux canal du réseau : renvoie [type], modifiable pendant le test.
class _FauxCanal implements CanalReseau {
  _FauxCanal(this.type);

  /// Type renvoyé à la prochaine lecture.
  TypeReseau type;

  /// Nombre de lectures.
  int lectures = 0;

  /// Si défini, chaque lecture attend son achèvement avant de répondre
  /// (relecture « en cours » pendant le test).
  Completer<void>? blocage;

  @override
  Future<TypeReseau> lireTypeReseau() async {
    lectures++;
    final attente = blocage;
    if (attente != null) await attente.future;
    return type;
  }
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
  late Database base;
  late Directory dossier;
  late DepotChapitres depotChapitres;
  late DepotTitres depotTitres;
  late DepotSources depotSources;
  late DepotTelechargements depot;
  late ServiceParametres parametres;
  late ClientHttpPoli client;
  ServiceTelechargement? service;
  // Nombre de requêtes reçues par le faux site.
  late int requetes;
  // Porte fermée : la première image de chaque chapitre attend son ouverture.
  Completer<void>? porte;
  late int premieresImagesBloquees;
  // Portes propres à un chapitre (par numéro dans l'URL) : sa première
  // image attend leur ouverture.
  late Map<String, Completer<void>> portesParChapitre;
  late Set<String> chapitresBloques;

  setUp(() async {
    base = await ouvrirBaseDeTest();
    dossier = await Directory.systemTemp.createTemp('telechargements_wifi');
    requetes = 0;
    porte = null;
    premieresImagesBloquees = 0;
    portesParChapitre = <String, Completer<void>>{};
    chapitresBloques = <String>{};
    service = null;
    client = ClientHttpPoli(
      client: MockClient((http.Request requete) async {
        requetes++;
        final segments = requete.url.pathSegments;
        if (segments.first == 'img') {
          final attente = porte;
          if (attente != null && segments.last == '1.jpg') {
            premieresImagesBloquees++;
            await attente.future;
          }
          final porteChapitre = portesParChapitre[segments[1]];
          if (porteChapitre != null && segments.last == '1.jpg') {
            chapitresBloques.add(segments[1]);
            await porteChapitre.future;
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
          headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
        );
      }),
      delaiParDomaine: const Duration(milliseconds: 1),
    );
    depotSources = DepotSources(base);
    depotTitres = DepotTitres(base);
    depotChapitres = DepotChapitres(base);
    depot = DepotTelechargements(base);
    parametres = ServiceParametres(DepotParametres(base));
  });

  tearDown(() async {
    await service?.fermer();
    await base.close();
    await dossier.delete(recursive: true);
  });

  /// Crée le service (après les réglages du test).
  ServiceTelechargement creerService(
    CanalReseau? canal, {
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
      intervalleSurveillanceReseau: _intervalleCourt,
    );
    service = nouveau;
    return nouveau;
  }

  /// Crée un site et un titre de [nombre] chapitres, les met en file et
  /// renvoie leurs identifiants (dans l'ordre de la file).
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

  Future<Telechargement> ligne(int idChapitre) async =>
      (await depot.chargerParChapitre(idChapitre))!;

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
      if ((await ligne(id)).statut != StatutTelechargement.termine) {
        return false;
      }
    }
    return true;
  }

  /// Vérifie que les chapitres [ids] attendent encore, sans échec ni
  /// message d'erreur.
  Future<void> verifierEnAttenteSansEchec(Iterable<int> ids) async {
    for (final id in ids) {
      final telechargement = await ligne(id);
      expect(telechargement.statut, StatutTelechargement.enAttente);
      expect(telechargement.messageErreur, isNull);
      expect(telechargement.nombrePagesFaites, 0);
    }
  }

  group('réglage « Télécharger seulement en Wi-Fi »', () {
    test('il est désactivé tant que le client n\'a rien choisi', () async {
      expect(await parametres.chargerTelechargementWifiSeulement(), isFalse);
    });

    test('il est relu tel qu\'enregistré, activé puis désactivé', () async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      expect(await parametres.chargerTelechargementWifiSeulement(), isTrue);
      await parametres.enregistrerTelechargementWifiSeulement(false);
      expect(await parametres.chargerTelechargementWifiSeulement(), isFalse);
    });

    test('une valeur illisible en base vaut la valeur par défaut', () async {
      await DepotParametres(
        base,
      ).enregistrerEntier(ServiceParametres.cleTelechargementWifiSeulement, 7);
      expect(await parametres.chargerTelechargementWifiSeulement(), isFalse);
    });
  });

  group('file de téléchargement', () {
    test('sur données mobiles, la file attend le Wi-Fi sans aucune requête '
        'ni échec, et prévient l\'interface', () async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      final ids = await mettreEnFile(3);
      final canal = _FauxCanal(TypeReseau.facture);
      final telechargement = creerService(canal);
      var signaux = 0;
      final abonnement = telechargement.changements.listen((_) => signaux++);
      addTearDown(abonnement.cancel);

      await telechargement.lancerTraitement();
      await Future<void>.delayed(Duration.zero);

      expect(telechargement.enAttenteWifi, isTrue);
      expect(requetes, 0);
      await verifierEnAttenteSansEchec(ids);
      expect(signaux, greaterThan(0));
    });

    test('sans réseau, la file attend aussi le Wi-Fi sans échec', () async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      final ids = await mettreEnFile(2);
      final telechargement = creerService(_FauxCanal(TypeReseau.aucun));

      await telechargement.lancerTraitement();

      expect(telechargement.enAttenteWifi, isTrue);
      expect(requetes, 0);
      await verifierEnAttenteSansEchec(ids);
    });

    test(
      'en Wi-Fi (réseau non facturé), les chapitres sont téléchargés',
      () async {
        await parametres.enregistrerTelechargementWifiSeulement(true);
        final ids = await mettreEnFile(3);
        final telechargement = creerService(_FauxCanal(TypeReseau.nonFacture));

        await telechargement.lancerTraitement();

        expect(await tousTermines(ids), isTrue);
        expect(telechargement.enAttenteWifi, isFalse);
      },
    );

    test('un réseau inconnu (canal absent) laisse télécharger et le note '
        'dans le journal', () async {
      final journal = JournalMemoire();
      Journal.actuel = journal;
      addTearDown(() => Journal.actuel = const JournalSilencieux());
      await parametres.enregistrerTelechargementWifiSeulement(true);
      final ids = await mettreEnFile(2);
      final telechargement = creerService(_FauxCanal(TypeReseau.inconnu));

      await telechargement.lancerTraitement();

      expect(await tousTermines(ids), isTrue);
      expect(telechargement.enAttenteWifi, isFalse);
      // Une seule ligne malgré la relecture avant chaque chapitre.
      expect(
        journal.entrees.where((e) => e.message.startsWith('Réseau inconnu')),
        hasLength(1),
      );
    });

    test('réglage désactivé, le canal n\'est pas lu et les chapitres sont '
        'téléchargés même sur données mobiles', () async {
      final ids = await mettreEnFile(2);
      final canal = _FauxCanal(TypeReseau.facture);
      final telechargement = creerService(canal);

      await telechargement.lancerTraitement();

      expect(await tousTermines(ids), isTrue);
      expect(canal.lectures, 0);
      expect(telechargement.enAttenteWifi, isFalse);
    });

    test('sans canal (hors Android), le réglage est sans effet', () async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      final ids = await mettreEnFile(2);
      final telechargement = creerService(null);

      await telechargement.lancerTraitement();

      expect(await tousTermines(ids), isTrue);
      expect(telechargement.enAttenteWifi, isFalse);
    });

    test('une file vide sur données mobiles n\'est pas « en attente du '
        'Wi-Fi »', () async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      final telechargement = creerService(_FauxCanal(TypeReseau.facture));

      await telechargement.lancerTraitement();

      expect(telechargement.enAttenteWifi, isFalse);
    });

    test(
      'au retour du Wi-Fi, reprendreSiReseauPermis relance la file',
      () async {
        await parametres.enregistrerTelechargementWifiSeulement(true);
        final ids = await mettreEnFile(3);
        final canal = _FauxCanal(TypeReseau.facture);
        // Tâche de fond : pas de relecture périodique, seule la reprise
        // demandée peut relancer la file.
        final telechargement = creerService(canal, estTacheDeFond: true);
        await telechargement.lancerTraitement();
        expect(telechargement.enAttenteWifi, isTrue);

        // Toujours sur données mobiles : rien ne change.
        await telechargement.reprendreSiReseauPermis();
        expect(telechargement.enAttenteWifi, isTrue);
        await verifierEnAttenteSansEchec(ids);

        canal.type = TypeReseau.nonFacture;
        await telechargement.reprendreSiReseauPermis();
        expect(telechargement.enAttenteWifi, isFalse);
        // Traitement lancé par la reprise, partagé.
        await telechargement.lancerTraitement();
        expect(await tousTermines(ids), isTrue);
      },
    );

    test('désactiver le réglage relance tout de suite une file qui attendait '
        'le Wi-Fi', () async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      final ids = await mettreEnFile(2);
      final telechargement = creerService(
        _FauxCanal(TypeReseau.facture),
        estTacheDeFond: true,
      );
      await telechargement.lancerTraitement();
      expect(telechargement.enAttenteWifi, isTrue);

      await parametres.enregistrerTelechargementWifiSeulement(false);
      await telechargement.reprendreSiReseauPermis();
      expect(telechargement.enAttenteWifi, isFalse);
      await telechargement.lancerTraitement();
      expect(await tousTermines(ids), isTrue);
    });

    test('au premier plan, le réseau est relu périodiquement et la file '
        'repart seule au retour du Wi-Fi', () async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      final ids = await mettreEnFile(2);
      final canal = _FauxCanal(TypeReseau.facture);
      final telechargement = creerService(canal);
      await telechargement.lancerTraitement();
      expect(telechargement.enAttenteWifi, isTrue);

      canal.type = TypeReseau.nonFacture;
      await attendreQue(() => tousTermines(ids));
      expect(telechargement.enAttenteWifi, isFalse);
      // Fin du traitement attendue : il relit le réseau avant chaque
      // chapitre et une dernière fois avant de voir la file vide.
      await attendreQue(() => !telechargement.estEnCours);
      // Surveillance arrêtée une fois la file repartie : plus de lecture.
      final lectures = canal.lectures;
      await Future<void>.delayed(_intervalleCourt * 5);
      expect(canal.lectures, lectures);
    });

    test(
      'dans la tâche de fond, aucune relecture périodique n\'est prévue',
      () async {
        await parametres.enregistrerTelechargementWifiSeulement(true);
        final ids = await mettreEnFile(2);
        final canal = _FauxCanal(TypeReseau.facture);
        final telechargement = creerService(canal, estTacheDeFond: true);
        await telechargement.lancerTraitement();
        final lectures = canal.lectures;

        canal.type = TypeReseau.nonFacture;
        await Future<void>.delayed(_intervalleCourt * 5);

        expect(canal.lectures, lectures);
        expect(telechargement.enAttenteWifi, isTrue);
        await verifierEnAttenteSansEchec(ids);
      },
    );

    test('un chapitre en cours n\'est pas interrompu par le passage sur '
        'données mobiles ; les suivants attendent le Wi-Fi', () async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      await parametres.enregistrerTelechargementsSimultanes(1);
      final ids = await mettreEnFile(3);
      final canal = _FauxCanal(TypeReseau.nonFacture);
      final telechargement = creerService(canal, estTacheDeFond: true);
      final ouverture = porte = Completer<void>();

      final traitement = telechargement.lancerTraitement();
      await attendreQue(() => premieresImagesBloquees == 1);
      canal.type = TypeReseau.facture;
      ouverture.complete();
      await traitement;

      expect((await ligne(ids[0])).statut, StatutTelechargement.termine);
      await verifierEnAttenteSansEchec(ids.skip(1));
      expect(telechargement.enAttenteWifi, isTrue);
    });

    /// Deux chapitres en même temps : le 1 et le 2 commencent en Wi-Fi ; le
    /// 2 se termine sur données mobiles (le 3 attend le Wi-Fi) ; [reprendre]
    /// lève l'attente pendant que le 1 tourne encore. Le 3 doit être
    /// téléchargé une fois le 1 terminé, dans le même traitement.
    Future<void> verifierRepriseAvantFinDUnChapitre(
      Future<void> Function(_FauxCanal canal, ServiceTelechargement service)
      reprendre,
    ) async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      await parametres.enregistrerTelechargementsSimultanes(2);
      final ids = await mettreEnFile(3);
      final canal = _FauxCanal(TypeReseau.nonFacture);
      // Tâche de fond : pas de relecture périodique qui masquerait le
      // problème en relançant la file d'elle-même.
      final telechargement = creerService(canal, estTacheDeFond: true);
      final porte1 = portesParChapitre['1'] = Completer<void>();
      final porte2 = portesParChapitre['2'] = Completer<void>();

      final traitement = telechargement.lancerTraitement();
      await attendreQue(() => chapitresBloques.length == 2);
      canal.type = TypeReseau.facture;
      porte2.complete();
      await attendreQue(() => telechargement.enAttenteWifi);
      expect((await ligne(ids[1])).statut, StatutTelechargement.termine);
      await verifierEnAttenteSansEchec(<int>[ids[2]]);

      await reprendre(canal, telechargement);
      expect(telechargement.enAttenteWifi, isFalse);
      porte1.complete();
      await traitement;

      expect(await tousTermines(ids), isTrue);
      expect(telechargement.enAttenteWifi, isFalse);
    }

    test('le Wi-Fi revenu pendant un chapitre encore en cours fait télécharger '
        'les chapitres restants une fois celui-ci fini', () async {
      await verifierRepriseAvantFinDUnChapitre((canal, service) {
        canal.type = TypeReseau.nonFacture;
        return service.reprendreSiReseauPermis();
      });
    });

    test('le réglage désactivé pendant un chapitre encore en cours fait '
        'télécharger les chapitres restants une fois celui-ci fini', () async {
      await verifierRepriseAvantFinDUnChapitre((canal, service) async {
        await parametres.enregistrerTelechargementWifiSeulement(false);
        await service.reprendreSiReseauPermis();
      });
    });

    test('une reprise demandée pendant une relecture déjà en cours est '
        'refaite avec le réglage du moment', () async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      final ids = await mettreEnFile(2);
      final canal = _FauxCanal(TypeReseau.facture);
      final telechargement = creerService(canal, estTacheDeFond: true);
      await telechargement.lancerTraitement();
      expect(telechargement.enAttenteWifi, isTrue);

      // Relecture en cours (réglage encore actif, réseau facturé)…
      final lecturesAvant = canal.lectures;
      final blocage = canal.blocage = Completer<void>();
      final premiere = telechargement.reprendreSiReseauPermis();
      await attendreQue(() => canal.lectures > lecturesAvant);
      // … pendant laquelle le client désactive le réglage.
      await parametres.enregistrerTelechargementWifiSeulement(false);
      final seconde = telechargement.reprendreSiReseauPermis();
      canal.blocage = null;
      blocage.complete();
      await Future.wait<void>(<Future<void>>[premiere, seconde]);

      expect(telechargement.enAttenteWifi, isFalse);
      await telechargement.lancerTraitement();
      expect(await tousTermines(ids), isTrue);
    });

    test('une attente du Wi-Fi qui dure ne relance pas la file en boucle, '
        'même redemandée pendant la fin des chapitres en cours', () async {
      await parametres.enregistrerTelechargementWifiSeulement(true);
      await parametres.enregistrerTelechargementsSimultanes(2);
      final ids = await mettreEnFile(3);
      final canal = _FauxCanal(TypeReseau.nonFacture);
      final telechargement = creerService(canal, estTacheDeFond: true);
      final porte1 = portesParChapitre['1'] = Completer<void>();
      final porte2 = portesParChapitre['2'] = Completer<void>();

      final traitement = telechargement.lancerTraitement();
      await attendreQue(() => chapitresBloques.length == 2);
      canal.type = TypeReseau.facture;
      porte2.complete();
      await attendreQue(() => telechargement.enAttenteWifi);
      // Demandes ordinaires (lecture, règles) pendant l'attente.
      unawaited(telechargement.lancerTraitement());
      unawaited(telechargement.lancerTraitement());
      porte1.complete();
      await traitement;
      final lectures = canal.lectures;
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(telechargement.estEnCours, isFalse);
      expect(canal.lectures, lectures);
      expect(telechargement.enAttenteWifi, isTrue);
      await verifierEnAttenteSansEchec(<int>[ids[2]]);
    });
  });
}
