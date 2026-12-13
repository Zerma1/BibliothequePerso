// Version 0.6.0 : ajout automatique d'un site non configuré (ticket #10) et
// ajout d'un titre depuis l'adresse d'un de ses chapitres (ticket #9), côté
// ServiceBibliotheque. Base en mémoire ; les sites sont des adaptateurs
// simulés par hôte et par type (aucune requête réseau : le client HTTP
// simulé sert quelques pages enregistrées et répond 404 ailleurs).
import 'dart:convert';

import 'package:bibliotheque_perso/donnees/depot_categories.dart';
import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_listes.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/donnees/depot_titres_sources.dart';
import 'package:bibliotheque_perso/modeles/identifiants_api.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/contenu_chapitre.dart';
import 'package:bibliotheque_perso/modeles/erreur_base_de_donnees.dart';
import 'package:bibliotheque_perso/modeles/fiche_titre.dart';
import 'package:bibliotheque_perso/modeles/lien_titre_source.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:bibliotheque_perso/services/erreur_service.dart';
import 'package:bibliotheque_perso/services/service_ajout_site.dart';
import 'package:bibliotheque_perso/services/service_bibliotheque.dart';
import 'package:bibliotheque_perso/sources/client_http_poli.dart';
import 'package:bibliotheque_perso/sources/detecteur_type_site.dart';
import 'package:bibliotheque_perso/sources/erreur_source.dart';
import 'package:bibliotheque_perso/sources/fabrique_sources.dart';
import 'package:bibliotheque_perso/sources/source_site.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../donnees/outils_tests_donnees.dart';
import '../sources/outils_tests_sources.dart';

/// Site simulé : fiches et chapitres par adresse de titre, erreur réglable,
/// journal des appels.
class _SiteSimule implements SourceSite {
  final Map<String, FicheTitre> fiches = <String, FicheTitre>{};
  final Map<String, List<Chapitre>> chapitres = <String, List<Chapitre>>{};
  final List<String> appels = <String>[];

  /// Erreur levée par la lecture de la fiche, si définie.
  ErreurSource? erreurFiche;

  @override
  Future<FicheTitre> recupererFiche(String urlTitre) async {
    appels.add('fiche $urlTitre');
    final erreur = erreurFiche;
    if (erreur != null) throw erreur;
    final fiche = fiches[urlTitre];
    if (fiche == null) {
      // Page reçue mais incomprise par ce thème (aucun code HTTP).
      throw ErreurSource(urlTitre, 'Structure de page inattendue');
    }
    return fiche;
  }

  @override
  Future<List<Chapitre>> recupererChapitres(String urlTitre) async {
    appels.add('chapitres $urlTitre');
    return chapitres[urlTitre] ?? const <Chapitre>[];
  }

  @override
  Future<List<Titre>> rechercher(String requete) async => const <Titre>[];

  @override
  Future<ContenuChapitre> recupererContenu(String urlChapitre) async =>
      throw ErreurSource(urlChapitre, 'non simulé');
}

/// Fabrique qui renvoie le site simulé de l'hôte **et du type** de la
/// source ; un type sans site simulé ne comprend aucune page.
class _FabriqueSimulee extends FabriqueSources {
  _FabriqueSimulee(super.client, this.sites);

  /// Sites par clé `hôte|type`.
  final Map<String, _SiteSimule> sites;

  @override
  SourceSite creer(
    Source source, {
    List<String>? niveauxContenuRecherche,
    IdentifiantsApi? identifiantsApi,
  }) {
    final cle = '${Uri.parse(source.urlBase).host}|${source.typeSource.name}';
    return sites.putIfAbsent(cle, _SiteSimule.new);
  }
}

/// Dépôt des liens dont l'ajout d'un site secondaire peut être mis en panne
/// (écriture refusée par la base).
class _DepotLiensPilotable extends DepotTitresSources {
  _DepotLiensPilotable(super.baseDeDonnees);

  /// Si `true`, [ajouterSourceSecondaire] lève une [ErreurBaseDeDonnees].
  bool enPanne = false;

  @override
  Future<LienTitreSource> ajouterSourceSecondaire(
    int idTitre,
    int idSource,
    String urlTitre, {
    DateTime? dateAjout,
    bool lienSeul = false,
    DatabaseExecutor? executeur,
  }) async {
    if (enPanne) {
      throw const ErreurBaseDeDonnees('Écriture du lien impossible.');
    }
    return super.ajouterSourceSecondaire(
      idTitre,
      idSource,
      urlTitre,
      dateAjout: dateAjout,
      lienSeul: lienSeul,
      executeur: executeur,
    );
  }
}

const String _hoteAuto = 'auto.test';
const String _urlTitreAuto = 'https://$_hoteAuto/manga/mon-titre/';
const String _urlChapitreAuto =
    'https://$_hoteAuto/manga/mon-titre/chapitre-3/';
const String _urlMangaDex =
    'https://mangadex.org/title/12e28a8a-cbfe-4e12-bab8-b6fb0b9a59b4';
const String _urlChapitreMangaDex =
    'https://mangadex.org/chapter/0e9a1a32-f65c-41f9-9dbd-03864b31908a';

/// Page d'accueil d'un site WordPress dont le seul indice de thème est un
/// lien en `/manga/` (indice faible de Madara, comme mgeko.cc).
const String _accueilIndiceFaible =
    '<html><body><a href="/manga/mon-titre/">Mon titre</a></body></html>';

Chapitre _chapitre(String url, double numero) => Chapitre(
  urlChapitre: url,
  nom: 'Chapitre $numero',
  numero: numero,
  langue: 'fr',
);

http.Response _pageHtml(String corps, {int statut = 200}) =>
    http.Response.bytes(
      utf8.encode(corps),
      statut,
      headers: <String, String>{'content-type': 'text/html; charset=utf-8'},
    );

/// Adresse sans barre finale, pour comparer `https://x` et `https://x/`.
String _cle(Uri uri) {
  final texte = uri.toString();
  return texte.endsWith('/') ? texte.substring(0, texte.length - 1) : texte;
}

void main() {
  late Database base;
  late DepotSources depotSources;
  late _DepotLiensPilotable depotLiens;
  late ServiceBibliotheque service;
  late Map<String, _SiteSimule> sites;
  late Map<String, http.Response> pages;
  late List<String> requetes;

  _SiteSimule site(String hote, TypeSource type) =>
      sites.putIfAbsent('$hote|${type.name}', _SiteSimule.new);

  setUp(() async {
    base = await ouvrirBaseDeTest();
    depotSources = DepotSources(base);
    depotLiens = _DepotLiensPilotable(base);
    pages = <String, http.Response>{};
    requetes = <String>[];
    sites = <String, _SiteSimule>{};
    final ClientHttpPoli client = creerClientTest((http.Request requete) async {
      requetes.add(requete.url.toString());
      return pages[_cle(requete.url)] ?? http.Response('introuvable', 404);
    }, HorlogeFactice());
    service = ServiceBibliotheque(
      depotSources: depotSources,
      depotTitres: DepotTitres(base),
      depotChapitres: DepotChapitres(base),
      depotListes: DepotListes(base),
      depotCategories: DepotCategories(base),
      fabriqueSources: _FabriqueSimulee(client, sites),
      serviceAjoutSite: ServiceAjoutSite(
        depotSources,
        DetecteurTypeSite(client),
      ),
      client: client,
      depotTitresSources: depotLiens,
    );
  });

  tearDown(() => base.close());

  /// Rend le titre `mon-titre` lisible sur auto.test avec le [type] donné.
  void titreLisible(TypeSource type) {
    site(_hoteAuto, type)
      ..fiches[_urlTitreAuto] = FicheTitre(
        titre: Titre(urlTitre: _urlTitreAuto, nom: 'Mon titre'),
      )
      ..chapitres[_urlTitreAuto] = <Chapitre>[
        _chapitre('https://$_hoteAuto/manga/mon-titre/chapitre-1/', 1),
        _chapitre('https://$_hoteAuto/manga/mon-titre/chapitre-2/', 2),
      ];
  }

  Future<List<Source>> sourcesAuto() async =>
      (await depotSources.chargerSources())
          .where((source) => source.urlBase == 'https://$_hoteAuto')
          .toList();

  Future<Object?> erreurDe(Future<Object?> Function() action) async {
    try {
      await action();
    } catch (erreur) {
      return erreur;
    }
    return null;
  }

  group('ajout automatique du site (ticket #10)', () {
    test("un site non configuré est détecté, lu, puis enregistré avec "
        "l'ajout du titre", () async {
      pages['https://$_hoteAuto'] = _pageHtml(
        '<html><body class="wp-manga-page"></body></html>',
      );
      titreLisible(TypeSource.madara);

      final resultat = await service.ajouterTitreDepuisUrl(_urlTitreAuto);

      expect(resultat.titre.nom, 'Mon titre');
      expect(resultat.nombreNouveauxChapitres, 2);
      expect(resultat.estDepuisChapitre, isFalse);
      final ajoute = resultat.siteAjoute;
      expect(ajoute, isNotNull);
      expect(ajoute!.id, isNotNull);
      expect(ajoute.typeSource, TypeSource.madara);
      expect(ajoute.nom, _hoteAuto);
      final enregistrees = await sourcesAuto();
      expect(enregistrees.single.id, ajoute.id);
      expect(resultat.titre.idSource, ajoute.id);
      // Une seule requête : la page d'accueil, pour la détection.
      expect(requetes.map((url) => _cle(Uri.parse(url))), <String>[
        'https://$_hoteAuto',
      ]);
    });

    test('un indice faible de Madara qui ne lit pas le titre fait essayer '
        'MangaThemesia puis générique, et seul le type qui lit est '
        'enregistré', () async {
      pages['https://$_hoteAuto'] = _pageHtml(_accueilIndiceFaible);
      titreLisible(TypeSource.generique);

      final resultat = await service.ajouterTitreDepuisUrl(_urlTitreAuto);

      expect(resultat.siteAjoute!.typeSource, TypeSource.generique);
      expect((await sourcesAuto()).single.typeSource, TypeSource.generique);
      expect(site(_hoteAuto, TypeSource.madara).appels, <String>[
        'fiche $_urlTitreAuto',
      ]);
      expect(site(_hoteAuto, TypeSource.mangaThemesia).appels, <String>[
        'fiche $_urlTitreAuto',
      ]);
      expect(site(_hoteAuto, TypeSource.generique).appels, <String>[
        'fiche $_urlTitreAuto',
        'chapitres $_urlTitreAuto',
      ]);
    });

    test("si aucun type ne lit le titre, rien n'est enregistré et "
        "l'erreur claire permet l'ajout comme simple lien", () async {
      pages['https://$_hoteAuto'] = _pageHtml(_accueilIndiceFaible);
      final avant = (await depotSources.chargerSources()).length;

      final erreur = await erreurDe(
        () => service.ajouterTitreDepuisUrl(_urlTitreAuto),
      );

      expect(
        erreur,
        isA<ErreurService>()
            .having((e) => e.message, 'message', contains('types essayés'))
            .having(
              (e) => e.message,
              'message',
              contains("Aucun site n'a été ajouté"),
            )
            .having((e) => e.cause, 'cause', isA<ErreurSource>()),
      );
      expect(ServiceBibliotheque.peutAjouterCommeLienSeul(erreur!), isTrue);
      expect((await depotSources.chargerSources()).length, avant);
      expect(await service.chargerTitres(), isEmpty);
    });

    test("une protection anti-robot n'est pas réessayée avec d'autres "
        'types', () async {
      pages['https://$_hoteAuto'] = _pageHtml(_accueilIndiceFaible);
      titreLisible(TypeSource.generique);
      site(_hoteAuto, TypeSource.madara).erreurFiche = const ErreurSource(
        _urlTitreAuto,
        'Protection anti-robot',
        codeStatut: 403,
        protectionAntiRobot: true,
      );

      final erreur = await erreurDe(
        () => service.ajouterTitreDepuisUrl(_urlTitreAuto),
      );

      expect(
        erreur,
        isA<ErreurService>()
            .having((e) => e.message, 'message', contains('type reconnu'))
            .having(
              (e) => (e.cause! as ErreurSource).protectionAntiRobot,
              'protection',
              isTrue,
            ),
      );
      expect(site(_hoteAuto, TypeSource.generique).appels, isEmpty);
      expect(await sourcesAuto(), isEmpty);
    });

    test("une page d'accueil illisible donne une erreur claire, sans site "
        'ajouté', () async {
      // Aucune page servie : la page d'accueil répond 404.
      final erreur = await erreurDe(
        () => service.ajouterTitreDepuisUrl(_urlTitreAuto),
      );

      expect(
        erreur,
        isA<ErreurService>()
            .having(
              (e) => e.message,
              'message',
              contains("son type n'a pas pu être reconnu"),
            )
            .having((e) => e.ajoutLienSeulPossible, 'lien seul', isTrue),
      );
      expect(await sourcesAuto(), isEmpty);
    });

    test('un site configuré garde son type, sans détection ni nouvel '
        'enregistrement', () async {
      final configure = await depotSources.enregistrerSource(
        const Source(
          nom: 'Auto',
          urlBase: 'https://$_hoteAuto',
          typeSource: TypeSource.mangaThemesia,
        ),
      );
      titreLisible(TypeSource.mangaThemesia);

      final resultat = await service.ajouterTitreDepuisUrl(_urlTitreAuto);

      expect(resultat.siteAjoute, isNull);
      expect(resultat.titre.idSource, configure.id);
      expect(requetes, isEmpty);
    });

    test(
      'MangaDex non configuré est ajouté seulement si le titre est lu',
      () async {
        site(
          'mangadex.org',
          TypeSource.mangaDex,
        ).erreurFiche = const ErreurSource(
          _urlMangaDex,
          'site injoignable',
          codeStatut: 503,
        );

        await expectLater(
          service.ajouterTitreDepuisUrl(_urlMangaDex),
          throwsA(
            isA<ErreurSource>().having(
              (e) => e.typeDetecte,
              'type',
              TypeSource.mangaDex,
            ),
          ),
        );
        expect(
          await depotSources.chargerSourceParUrl('https://mangadex.org'),
          isNull,
        );

        site('mangadex.org', TypeSource.mangaDex)
          ..erreurFiche = null
          ..fiches[_urlMangaDex] = FicheTitre(
            titre: Titre(urlTitre: _urlMangaDex, nom: 'Titre MangaDex'),
          );
        final resultat = await service.ajouterTitreDepuisUrl(_urlMangaDex);
        expect(resultat.siteAjoute!.nom, 'MangaDex');
        expect(resultat.siteAjoute!.typeSource, TypeSource.mangaDex);
      },
    );

    test("ajouter un site non configuré à un titre l'enregistre avec le "
        'lien et ses chapitres', () async {
      site(
        'mangadex.org',
        TypeSource.mangaDex,
      ).fiches[_urlMangaDex] = FicheTitre(
        titre: Titre(urlTitre: _urlMangaDex, nom: 'Titre'),
      );
      final titre = (await service.ajouterTitreDepuisUrl(_urlMangaDex)).titre;
      pages['https://$_hoteAuto'] = _pageHtml(_accueilIndiceFaible);
      titreLisible(TypeSource.mangaThemesia);

      final resultat = await service.ajouterSiteAuTitre(
        titre.id!,
        _urlTitreAuto,
      );

      expect(resultat.nombreNouveauxChapitres, 2);
      expect(resultat.siteAjoute!.typeSource, TypeSource.mangaThemesia);
      final liens = await depotLiens.chargerLiensTitre(titre.id!);
      expect(liens.map((lien) => lien.urlTitre), contains(_urlTitreAuto));
      expect(liens.last.idSource, resultat.siteAjoute!.id);
    });

    test("ajouter à un titre un site dont la détection échoue n'écrit rien "
        'et propose le simple lien', () async {
      site(
        'mangadex.org',
        TypeSource.mangaDex,
      ).fiches[_urlMangaDex] = FicheTitre(
        titre: Titre(urlTitre: _urlMangaDex, nom: 'Titre'),
      );
      final titre = (await service.ajouterTitreDepuisUrl(_urlMangaDex)).titre;
      pages['https://$_hoteAuto'] = _pageHtml(_accueilIndiceFaible);

      final erreur = await erreurDe(
        () => service.ajouterSiteAuTitre(titre.id!, _urlTitreAuto),
      );

      expect(erreur, isA<ErreurService>());
      expect(ServiceBibliotheque.peutAjouterCommeLienSeul(erreur!), isTrue);
      expect(await sourcesAuto(), isEmpty);
      expect(await depotLiens.chargerLiensTitre(titre.id!), hasLength(1));
    });

    test("un lien seul dont l'écriture échoue ne laisse pas le site créé "
        'dans les sources', () async {
      site(
        'mangadex.org',
        TypeSource.mangaDex,
      ).fiches[_urlMangaDex] = FicheTitre(
        titre: Titre(urlTitre: _urlMangaDex, nom: 'Titre'),
      );
      final titre = (await service.ajouterTitreDepuisUrl(_urlMangaDex)).titre;
      depotLiens.enPanne = true;

      final erreur = await erreurDe(
        () => service.ajouterSiteAuTitre(
          titre.id!,
          _urlTitreAuto,
          lienSeul: true,
        ),
      );

      expect(
        erreur,
        isA<ErreurService>().having(
          (e) => e.cause,
          'cause',
          isA<ErreurBaseDeDonnees>(),
        ),
      );
      expect(await sourcesAuto(), isEmpty);
      expect(await depotLiens.chargerLiensTitre(titre.id!), hasLength(1));
      // Aucune requête : un lien seul ne lit pas le site.
      expect(requetes, isEmpty);
    });

    test('un lien seul vers un site déjà configuré garde ce site si '
        "l'écriture du lien échoue", () async {
      site(
        'mangadex.org',
        TypeSource.mangaDex,
      ).fiches[_urlMangaDex] = FicheTitre(
        titre: Titre(urlTitre: _urlMangaDex, nom: 'Titre'),
      );
      final titre = (await service.ajouterTitreDepuisUrl(_urlMangaDex)).titre;
      final configure = await depotSources.enregistrerSource(
        const Source(
          nom: 'Auto',
          urlBase: 'https://$_hoteAuto',
          typeSource: TypeSource.generique,
        ),
      );
      depotLiens.enPanne = true;

      final erreur = await erreurDe(
        () => service.ajouterSiteAuTitre(
          titre.id!,
          _urlTitreAuto,
          lienSeul: true,
        ),
      );

      expect(erreur, isA<ErreurService>());
      expect((await sourcesAuto()).single.id, configure.id);
    });
  });

  group("titre depuis l'adresse d'un chapitre (ticket #9)", () {
    test("l'adresse d'un chapitre Madara est remplacée par celle du titre, "
        'sans requête', () async {
      await depotSources.enregistrerSource(
        const Source(
          nom: 'Auto',
          urlBase: 'https://$_hoteAuto',
          typeSource: TypeSource.madara,
        ),
      );
      titreLisible(TypeSource.madara);

      final resultat = await service.ajouterTitreDepuisUrl(_urlChapitreAuto);

      expect(resultat.estDepuisChapitre, isTrue);
      expect(resultat.urlTitreRetrouvee, _urlTitreAuto);
      expect(resultat.titre.urlTitre, _urlTitreAuto);
      expect(
        site(_hoteAuto, TypeSource.madara).appels.first,
        'fiche $_urlTitreAuto',
      );
      expect(requetes, isEmpty);
    });

    test(
      "l'adresse d'un chapitre MangaDex retrouve son titre par l'API",
      () async {
        pages['https://api.mangadex.org/chapter/'
            '0e9a1a32-f65c-41f9-9dbd-03864b31908a'] = reponseJson(
          lireExemple('exemples_json/chapitre_entite.json'),
        );
        site(
          'mangadex.org',
          TypeSource.mangaDex,
        ).fiches[_urlMangaDex] = FicheTitre(
          titre: Titre(urlTitre: _urlMangaDex, nom: 'Titre'),
        );

        final resultat = await service.ajouterTitreDepuisUrl(
          _urlChapitreMangaDex,
        );

        expect(resultat.urlTitreRetrouvee, _urlMangaDex);
        expect(resultat.titre.urlTitre, _urlMangaDex);
        expect(resultat.siteAjoute, isNotNull);
      },
    );

    test('une adresse de titre reste telle quelle', () async {
      site(
        'mangadex.org',
        TypeSource.mangaDex,
      ).fiches[_urlMangaDex] = FicheTitre(
        titre: Titre(urlTitre: _urlMangaDex, nom: 'Titre'),
      );

      final resultat = await service.ajouterTitreDepuisUrl(_urlMangaDex);

      expect(resultat.estDepuisChapitre, isFalse);
      expect(resultat.urlTitreRetrouvee, isNull);
      expect(requetes, isEmpty);
    });

    test("le chapitre d'un titre déjà lié en site secondaire renvoie ce "
        'titre sans lire la fiche', () async {
      site(
        'mangadex.org',
        TypeSource.mangaDex,
      ).fiches[_urlMangaDex] = FicheTitre(
        titre: Titre(urlTitre: _urlMangaDex, nom: 'Titre'),
      );
      final titre = (await service.ajouterTitreDepuisUrl(_urlMangaDex)).titre;
      await depotSources.enregistrerSource(
        const Source(
          nom: 'Auto',
          urlBase: 'https://$_hoteAuto',
          typeSource: TypeSource.madara,
        ),
      );
      titreLisible(TypeSource.madara);
      await service.ajouterSiteAuTitre(titre.id!, _urlTitreAuto);
      site(_hoteAuto, TypeSource.madara).appels.clear();

      final resultat = await service.ajouterTitreDepuisUrl(_urlChapitreAuto);

      expect(resultat.estDejaPresent, isTrue);
      expect(resultat.titre.id, titre.id);
      expect(resultat.urlTitreRetrouvee, _urlTitreAuto);
      expect(site(_hoteAuto, TypeSource.madara).appels, isEmpty);
    });

    test("ajouter à un titre le chapitre d'une adresse déjà liée à un autre "
        'titre est refusé sans lire la fiche', () async {
      const urlAutre =
          'https://mangadex.org/title/00000000-0000-4000-8000-000000000001';
      site('mangadex.org', TypeSource.mangaDex)
        ..fiches[_urlMangaDex] = FicheTitre(
          titre: Titre(urlTitre: _urlMangaDex, nom: 'Titre'),
        )
        ..fiches[urlAutre] = FicheTitre(
          titre: Titre(urlTitre: urlAutre, nom: 'Autre'),
        );
      final titre = (await service.ajouterTitreDepuisUrl(_urlMangaDex)).titre;
      final autre = (await service.ajouterTitreDepuisUrl(urlAutre)).titre;
      await depotSources.enregistrerSource(
        const Source(
          nom: 'Auto',
          urlBase: 'https://$_hoteAuto',
          typeSource: TypeSource.madara,
        ),
      );
      titreLisible(TypeSource.madara);
      await service.ajouterSiteAuTitre(autre.id!, _urlTitreAuto);
      site(_hoteAuto, TypeSource.madara).appels.clear();

      final erreur = await erreurDe(
        () => service.ajouterSiteAuTitre(titre.id!, _urlChapitreAuto),
      );

      expect(
        erreur,
        isA<ErreurService>().having(
          (e) => e.message,
          'message',
          contains('« Autre »'),
        ),
      );
      expect(site(_hoteAuto, TypeSource.madara).appels, isEmpty);
    });

    test("si Madara ne retrouve pas le titre depuis la page du chapitre, "
        "MangaThemesia ne redemande pas cette page et le générique est "
        'essayé', () async {
      // Adresse hors préfixe de fiche : Madara doit lire la page du chapitre.
      const urlChapitre = 'https://$_hoteAuto/mon-titre-chapitre-3/';
      pages['https://$_hoteAuto'] = _pageHtml(_accueilIndiceFaible);
      // Page de lecture sans aucun lien sûr vers la fiche du titre.
      pages[_cle(Uri.parse(urlChapitre))] = _pageHtml(
        '<html><body><div class="reading-content">'
        '<img src="/images/page-1.jpg"></div></body></html>',
      );

      final erreur = await erreurDe(
        () => service.ajouterTitreDepuisUrl(urlChapitre),
      );

      expect(erreur, isA<ErreurService>());
      final message = (erreur! as ErreurService).message;
      expect(message, contains('WordPress Madara, générique'));
      expect(message, isNot(contains('MangaThemesia')));
      final requetesChapitre = requetes
          .where((url) => _cle(Uri.parse(url)) == _cle(Uri.parse(urlChapitre)))
          .length;
      // Une lecture pour Madara (MangaThemesia sauté), une pour la remontée
      // propre au générique ; avant la correction : trois.
      expect(requetesChapitre, 2);
      expect(site(_hoteAuto, TypeSource.mangaThemesia).appels, isEmpty);
      expect(await sourcesAuto(), isEmpty);
    });

    // Ruri Dragon (pages enregistrées) : site d'un seul titre dont la page
    // du titre est l'accueil, comme celui d'un agrégateur.
    const hoteRuri = 'ruri-dragon.online';
    const urlChapitreRuri = 'https://$hoteRuri/comic/ruri-dragon-chapter-1/';
    const urlAccueilRuri = 'https://$hoteRuri/';

    void servirRuri() {
      pages[_cle(Uri.parse(urlChapitreRuri))] = _pageHtml(
        lireExemple('exemples_html/generique_ruri_chapitre.html'),
      );
      pages[_cle(Uri.parse(urlAccueilRuri))] = _pageHtml(
        lireExemple('exemples_html/generique_ruri_accueil.html'),
      );
      site(hoteRuri, TypeSource.generique)
        ..fiches[urlAccueilRuri] = FicheTitre(
          titre: Titre(urlTitre: urlAccueilRuri, nom: 'Ruri Dragon'),
        )
        ..chapitres[urlAccueilRuri] = <Chapitre>[_chapitre(urlChapitreRuri, 1)];
    }

    test("un site générique configuré dont la page du titre est l'accueil "
        "accepte l'ajout par l'adresse d'un chapitre", () async {
      servirRuri();
      final configure = await depotSources.enregistrerSource(
        const Source(
          nom: 'Ruri Dragon',
          urlBase: 'https://$hoteRuri',
          typeSource: TypeSource.generique,
        ),
      );

      final resultat = await service.ajouterTitreDepuisUrl(urlChapitreRuri);

      expect(resultat.urlTitreRetrouvee, urlAccueilRuri);
      expect(resultat.titre.urlTitre, urlAccueilRuri);
      expect(resultat.titre.idSource, configure.id);
      expect(resultat.siteAjoute, isNull);
    });

    test("le même site non configuré est refusé : l'accueil n'est pas pris "
        "pour la page du titre et aucun site n'est enregistré", () async {
      servirRuri();

      final erreur = await erreurDe(
        () => service.ajouterTitreDepuisUrl(urlChapitreRuri),
      );

      expect(
        erreur,
        isA<ErreurService>().having(
          (e) => e.ajoutLienSeulPossible,
          'lien seul',
          isTrue,
        ),
      );
      expect(
        (await depotSources.chargerSources()).where(
          (source) => Uri.parse(source.urlBase).host == hoteRuri,
        ),
        isEmpty,
      );
      expect(await service.chargerTitres(), isEmpty);
      expect(site(hoteRuri, TypeSource.generique).appels, isEmpty);
    });

    test("ajouter à un titre un site par l'adresse d'un chapitre enregistre "
        "l'adresse du titre", () async {
      site(
        'mangadex.org',
        TypeSource.mangaDex,
      ).fiches[_urlMangaDex] = FicheTitre(
        titre: Titre(urlTitre: _urlMangaDex, nom: 'Titre'),
      );
      final titre = (await service.ajouterTitreDepuisUrl(_urlMangaDex)).titre;
      pages['https://$_hoteAuto'] = _pageHtml(
        '<html><body class="wp-manga-page"></body></html>',
      );
      titreLisible(TypeSource.madara);

      final resultat = await service.ajouterSiteAuTitre(
        titre.id!,
        _urlChapitreAuto,
      );

      expect(resultat.urlTitreRetrouvee, _urlTitreAuto);
      expect(resultat.siteAjoute!.typeSource, TypeSource.madara);
      final liens = await depotLiens.chargerLiensTitre(titre.id!);
      expect(liens.last.urlTitre, _urlTitreAuto);
    });
  });

  group('règles pures', () {
    test('les types plausibles suivent le type détecté', () {
      expect(ServiceAjoutSite.typesPlausibles(TypeSource.madara), <TypeSource>[
        TypeSource.madara,
        TypeSource.mangaThemesia,
        TypeSource.generique,
      ]);
      expect(
        ServiceAjoutSite.typesPlausibles(TypeSource.mangaThemesia),
        <TypeSource>[TypeSource.mangaThemesia, TypeSource.generique],
      );
      expect(
        ServiceAjoutSite.typesPlausibles(TypeSource.generique),
        <TypeSource>[TypeSource.generique],
      );
      expect(
        ServiceAjoutSite.typesPlausibles(TypeSource.mangaDex),
        <TypeSource>[TypeSource.mangaDex],
      );
    });

    test("après l'échec de la remontée Madara ou MangaThemesia, seul "
        'MangaThemesia est sauté', () {
      bool saute(TypeSource? echec, TypeSource type) =>
          ServiceBibliotheque.remonteeDejaEchouee(echec, type);
      expect(saute(TypeSource.madara, TypeSource.mangaThemesia), isTrue);
      expect(saute(TypeSource.mangaThemesia, TypeSource.mangaThemesia), isTrue);
      expect(saute(TypeSource.mangaThemesia, TypeSource.madara), isFalse);
      expect(saute(TypeSource.madara, TypeSource.generique), isFalse);
      expect(saute(TypeSource.generique, TypeSource.mangaThemesia), isFalse);
      expect(saute(null, TypeSource.mangaThemesia), isFalse);
    });

    test("seule une erreur qui peut venir du type fait essayer le type "
        'suivant', () {
      bool essayer(ErreurSource erreur) =>
          ServiceBibliotheque.peutEssayerTypeSuivant(erreur);
      expect(essayer(const ErreurSource('u', 'incomprise')), isTrue);
      expect(
        essayer(const ErreurSource('u', 'introuvable', codeStatut: 404)),
        isTrue,
      );
      expect(
        essayer(const ErreurSource('u', 'injoignable', octetsRecus: 0)),
        isFalse,
      );
      expect(
        essayer(const ErreurSource('u', 'panne', codeStatut: 503)),
        isFalse,
      );
      expect(
        essayer(const ErreurSource('u', 'trop vite', codeStatut: 429)),
        isFalse,
      );
      expect(
        essayer(
          const ErreurSource(
            'u',
            'défi',
            codeStatut: 200,
            protectionAntiRobot: true,
          ),
        ),
        isFalse,
      );
    });
  });
}
