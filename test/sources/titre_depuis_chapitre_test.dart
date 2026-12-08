import 'dart:convert';

import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/sources/constantes_sources.dart';
import 'package:bibliotheque_perso/sources/erreur_source.dart';
import 'package:bibliotheque_perso/sources/titre_depuis_chapitre.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'outils_tests_sources.dart';

/// Ticket #9 : retrouver la page d'un titre à partir de l'adresse d'un de ses
/// chapitres. Pages et réponses réelles enregistrées (Madara, MangaThemesia,
/// MangaDex, générique, mgeko.cc) ; aucun appel réseau.

const String urlTitreMadara =
    'https://live.mangabooth.com/manga/hajime-boyfriend/';
const String urlChapitreMadara =
    'https://live.mangabooth.com/manga/hajime-boyfriend/volume-1/chapter-1/';
const String urlTitreTs =
    'https://mangareader.themesia.com/manga/kaze-no-doragon-raida/';
const String urlChapitreTs =
    'https://mangareader.themesia.com/kaze-no-doragon-raida-chapter-1/';
const String urlChapitreMgeko =
    'https://www.mgeko.cc/reader/en/i-shall-survive-using-potions-chapter-1-eng-li/#chapter-reader';
const String urlTitreMgeko =
    'https://www.mgeko.cc/manga/i-shall-survive-using-potions/';
const String idChapitreMangaDex = '0e9a1a32-f65c-41f9-9dbd-03864b31908a';
const String idTitreMangaDex = '12e28a8a-cbfe-4e12-bab8-b6fb0b9a59b4';

/// Réponse HTML UTF-8.
http.Response reponseHtml(String corps, {int statut = 200}) {
  return http.Response.bytes(
    utf8.encode(corps),
    statut,
    headers: <String, String>{'content-type': 'text/html; charset=UTF-8'},
  );
}

void main() {
  final htmlChapitreMadara = lireExemple('exemples_html/madara_chapitre.html');
  final htmlFicheMadara = lireExemple('exemples_html/madara_fiche.html');
  final htmlChapitreTs = lireExemple(
    'exemples_html/mangathemesia_chapitre.html',
  );
  final htmlFicheTs = lireExemple('exemples_html/mangathemesia_fiche.html');
  final htmlChapitreMgeko = lireExemple('exemples_html/mgeko_chapitre.html');
  final htmlChapitreRuri = lireExemple(
    'exemples_html/generique_ruri_chapitre.html',
  );
  final htmlAccueilRuri = lireExemple(
    'exemples_html/generique_ruri_accueil.html',
  );
  final jsonChapitreMangaDex = lireExemple(
    'exemples_json/chapitre_entite.json',
  );
  final htmlDefi = lireExemple('exemples_html/defi_anti_robot.html');

  group('nature d\'une adresse (sans réseau)', () {
    test('Madara : fiche, chapitre, adresses techniques', () {
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          urlTitreMadara,
          TypeSource.madara,
        ),
        NatureAdresse.titre,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          urlChapitreMadara,
          TypeSource.madara,
        ),
        NatureAdresse.chapitre,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          'https://site.exemple/manga/page/2/',
          TypeSource.madara,
        ),
        NatureAdresse.inconnue,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          'https://site.exemple/manga/nom/feed/',
          TypeSource.madara,
        ),
        NatureAdresse.inconnue,
      );
      // Préfixe inconnu, mais numéro de chapitre dans l'adresse (mgeko.cc).
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          urlChapitreMgeko,
          TypeSource.madara,
        ),
        NatureAdresse.chapitre,
      );
    });

    test('MangaThemesia : fiche sous /manga/, chapitre à la racine', () {
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          urlTitreTs,
          TypeSource.mangaThemesia,
        ),
        NatureAdresse.titre,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          urlChapitreTs,
          TypeSource.mangaThemesia,
        ),
        NatureAdresse.chapitre,
      );
    });

    test('MangaDex, WEBTOON, Scan-Manga, générique', () {
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          'https://mangadex.org/title/$idTitreMangaDex/shinigami',
          TypeSource.mangaDex,
        ),
        NatureAdresse.titre,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          'https://mangadex.org/chapter/$idChapitreMangaDex/3',
          TypeSource.mangaDex,
        ),
        NatureAdresse.chapitre,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          'https://www.webtoons.com/fr/fantasy/nom/list?title_no=123',
          TypeSource.webtoons,
        ),
        NatureAdresse.titre,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          'https://www.webtoons.com/fr/fantasy/nom/episode-3/viewer'
          '?title_no=123&episode_no=3',
          TypeSource.webtoons,
        ),
        NatureAdresse.chapitre,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          'https://www.scan-manga.com/6678/Potion-danomi.html',
          TypeSource.scanManga,
        ),
        NatureAdresse.titre,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          'https://www.scan-manga.com/lecture-en-ligne/'
          'Potion-danomi-Chapitre-1-FR_123.html',
          TypeSource.scanManga,
        ),
        NatureAdresse.chapitre,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          'https://ruri-dragon.online/',
          TypeSource.generique,
        ),
        NatureAdresse.inconnue,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          'https://ruri-dragon.online/comic/ruri-dragon-chapter-1/',
          TypeSource.generique,
        ),
        NatureAdresse.chapitre,
      );
      expect(
        TitreDepuisChapitre.verifierNatureAdresse(
          'pas une adresse',
          TypeSource.madara,
        ),
        NatureAdresse.inconnue,
      );
    });
  });

  group('titre déduit de la forme de l\'adresse (sans réseau)', () {
    test('Madara : /manga/<nom>/<volume>/<chapitre>/ → /manga/<nom>/', () {
      expect(
        TitreDepuisChapitre.urlTitreDepuisAdresse(
          urlChapitreMadara,
          TypeSource.madara,
        ),
        urlTitreMadara,
      );
      expect(
        TitreDepuisChapitre.urlTitreDepuisAdresse(
          'https://site.exemple/series/nom/chapitre-3/?style=list#haut',
          TypeSource.madara,
        ),
        'https://site.exemple/series/nom/',
      );
    });

    test('Madara : rien de déduit sans préfixe connu ni pour une fiche', () {
      expect(
        TitreDepuisChapitre.urlTitreDepuisAdresse(
          urlChapitreMgeko,
          TypeSource.madara,
        ),
        isNull,
      );
      expect(
        TitreDepuisChapitre.urlTitreDepuisAdresse(
          urlTitreMadara,
          TypeSource.madara,
        ),
        isNull,
      );
    });

    test('WEBTOON : lecteur → liste du titre', () {
      expect(
        TitreDepuisChapitre.urlTitreDepuisAdresse(
          'https://m.webtoons.com/fr/fantasy/nom/episode-3/viewer'
          '?title_no=123&episode_no=3',
          TypeSource.webtoons,
        ),
        'https://www.webtoons.com/fr/fantasy/nom/list?title_no=123',
      );
    });

    test('MangaThemesia, MangaDex, générique : une requête est nécessaire', () {
      expect(
        TitreDepuisChapitre.urlTitreDepuisAdresse(
          urlChapitreTs,
          TypeSource.mangaThemesia,
        ),
        isNull,
      );
      expect(
        TitreDepuisChapitre.urlTitreDepuisAdresse(
          'https://mangadex.org/chapter/$idChapitreMangaDex',
          TypeSource.mangaDex,
        ),
        isNull,
      );
    });
  });

  group('analyse des pages enregistrées (sans réseau)', () {
    test('nature des pages réelles', () {
      expect(
        TitreDepuisChapitre.natureDepuisHtml(htmlChapitreMadara),
        NatureAdresse.chapitre,
      );
      expect(
        TitreDepuisChapitre.natureDepuisHtml(htmlFicheMadara),
        NatureAdresse.titre,
      );
      expect(
        TitreDepuisChapitre.natureDepuisHtml(htmlChapitreTs),
        NatureAdresse.chapitre,
      );
      expect(
        TitreDepuisChapitre.natureDepuisHtml(htmlFicheTs),
        NatureAdresse.titre,
      );
      expect(
        TitreDepuisChapitre.natureDepuisHtml(htmlChapitreMgeko),
        NatureAdresse.chapitre,
      );
      expect(
        TitreDepuisChapitre.natureDepuisHtml('<html><body><p>x</p></body>'),
        NatureAdresse.inconnue,
      );
    });

    test('Madara : fil d\'Ariane parent du chapitre', () {
      expect(
        TitreDepuisChapitre.urlTitreDepuisHtml(
          htmlChapitreMadara,
          Uri.parse(urlChapitreMadara),
        ),
        urlTitreMadara,
      );
    });

    test('MangaThemesia : lien « All chapters are in »', () {
      expect(
        TitreDepuisChapitre.urlTitreDepuisHtml(
          htmlChapitreTs,
          Uri.parse(urlChapitreTs),
        ),
        urlTitreTs,
      );
    });

    test('MangaThemesia sans .allc : fil d\'Ariane dont le nom figure dans '
        'celui du chapitre', () {
      final sansAllc = htmlChapitreTs.replaceAll('class="allc"', 'class="x"');
      expect(
        TitreDepuisChapitre.urlTitreDepuisHtml(
          sansAllc,
          Uri.parse(urlChapitreTs),
        ),
        urlTitreTs,
      );
    });

    test('mgeko.cc (exemple du ticket) : lien « Manga details and chapter '
        'list »', () {
      expect(
        TitreDepuisChapitre.urlTitreDepuisHtml(
          htmlChapitreMgeko,
          Uri.parse(urlChapitreMgeko),
        ),
        urlTitreMgeko,
      );
    });

    test('aucun lien sûr : null, jamais de devinette', () {
      expect(
        TitreDepuisChapitre.urlTitreDepuisHtml(
          '<html><body><h1>Chapitre 3</h1>'
          '<a href="/">Accueil</a><a href="/autre/">Autre</a>'
          '</body></html>',
          Uri.parse('https://site.exemple/lire/chapitre-3/'),
        ),
        isNull,
      );
      // Deux liens « All chapters » vers des pages différentes : ambigu.
      expect(
        TitreDepuisChapitre.urlTitreDepuisHtml(
          '<html><body><a href="/a/">All chapters</a>'
          '<a href="/b/">All chapters</a></body></html>',
          Uri.parse('https://site.exemple/lire/chapitre-3/'),
        ),
        isNull,
      );
      // Lien vers un autre site : écarté.
      expect(
        TitreDepuisChapitre.urlTitreDepuisHtml(
          '<html><body><a href="https://autre.exemple/manga/x/">All '
          'chapters</a></body></html>',
          Uri.parse('https://site.exemple/lire/chapitre-3/'),
        ),
        isNull,
      );
    });

    test("fil d'Ariane sans lien vers la fiche donne null", () {
      // « Accueil > Manga (/manga/) > Chapitre 3 » : /manga/ est le début
      // du chemin du chapitre, mais c'est le catalogue du site.
      expect(
        TitreDepuisChapitre.urlTitreDepuisHtml(
          '<html><body><h1>Nom Chapitre 3</h1>'
          '<ol class="breadcrumb"><li><a href="/">Accueil</a></li>'
          '<li><a href="/manga/">Manga</a></li>'
          '<li><a href="/manga/nom/chapitre-3/">Chapitre 3</a></li></ol>'
          '</body></html>',
          Uri.parse('https://site.exemple/manga/nom/chapitre-3/'),
        ),
        isNull,
      );
      // Pagination du catalogue (/manga/page/2/) : pas une fiche non plus.
      expect(
        TitreDepuisChapitre.urlTitreDepuisHtml(
          '<html><body><ol class="breadcrumb">'
          '<li><a href="/manga/page/2/">Manga</a></li></ol></body></html>',
          Uri.parse('https://site.exemple/manga/page/2/chapitre-3/'),
        ),
        isNull,
      );
    });

    test('<title> générique : un catalogue du fil d\'Ariane donne null', () {
      // Le texte « Manga » figure dans le <title> « Manga - Chapitre 3 »,
      // mais le lien mène au catalogue /manga/ ou à la rubrique /series/.
      expect(
        TitreDepuisChapitre.urlTitreDepuisHtml(
          '<html><head><title>Manga - Chapitre 3 - Site</title></head><body>'
          '<nav aria-label="breadcrumb"><a href="/">Accueil</a>'
          '<a href="/manga/">Manga</a><a href="/series">Chapitre</a></nav>'
          '</body></html>',
          Uri.parse('https://site.exemple/lire/chapitre-3/'),
        ),
        isNull,
      );
      // Chapitre rangé sous un préfixe connu : un lien à un seul segment
      // (rubrique) n'est pas retenu.
      expect(
        TitreDepuisChapitre.urlTitreDepuisHtml(
          '<html><head><title>Nouveautés - Chapitre 3</title></head><body>'
          '<nav aria-label="breadcrumb">'
          '<a href="/nouveautes/">Nouveautés</a></nav></body></html>',
          Uri.parse('https://site.exemple/manga/nom/chapitre-3/'),
        ),
        isNull,
      );
    });

    test('MangaDex : relation « manga » de la réponse réelle', () {
      expect(
        TitreDepuisChapitre.urlTitreDepuisJsonMangaDex(
          jsonChapitreMangaDex,
          'https://api.mangadex.org/chapter/$idChapitreMangaDex',
        ),
        'https://mangadex.org/title/$idTitreMangaDex',
      );
    });

    test('MangaDex : réponse en erreur ou sans relation manga', () {
      expect(
        () => TitreDepuisChapitre.urlTitreDepuisJsonMangaDex(
          '{"result":"error","errors":[]}',
          'https://api.mangadex.org/chapter/x',
        ),
        throwsA(isA<ErreurSource>()),
      );
      expect(
        () => TitreDepuisChapitre.urlTitreDepuisJsonMangaDex(
          '{"result":"ok","data":{"id":"x","relationships":'
              '[{"id":"y","type":"user"}]}}',
          'https://api.mangadex.org/chapter/x',
        ),
        throwsA(
          isA<ErreurSource>().having(
            (e) => e.message,
            'message',
            contains('manga'),
          ),
        ),
      );
    });
  });

  group('réseau simulé', () {
    late List<http.Request> requetes;

    TitreDepuisChapitre creer(
      Future<http.Response> Function(http.Request requete) gestionnaire,
    ) {
      requetes = <http.Request>[];
      return TitreDepuisChapitre(
        creerClientTest((requete) {
          requetes.add(requete);
          return gestionnaire(requete);
        }, HorlogeFactice()),
      );
    }

    test('adresse de titre : inchangée, aucune requête', () async {
      final outil = creer((r) async => reponseHtml('', statut: 500));
      final resultat = await outil.recupererUrlTitre(
        urlTitreMadara,
        type: TypeSource.madara,
      );
      expect(resultat.urlTitre, urlTitreMadara);
      expect(resultat.urlDonnee, urlTitreMadara);
      expect(resultat.depuisChapitre, isFalse);
      expect(requetes, isEmpty);
    });

    test('Madara : chapitre sous /manga/ → titre sans requête', () async {
      final outil = creer((r) async => reponseHtml('', statut: 500));
      final resultat = await outil.recupererUrlTitre(
        urlChapitreMadara,
        type: TypeSource.madara,
      );
      expect(resultat.urlTitre, urlTitreMadara);
      expect(resultat.depuisChapitre, isTrue);
      expect(requetes, isEmpty);
    });

    test('MangaThemesia : une requête vers la page du chapitre', () async {
      final outil = creer((r) async => reponseHtml(htmlChapitreTs));
      final resultat = await outil.recupererUrlTitre(
        urlChapitreTs,
        type: TypeSource.mangaThemesia,
      );
      expect(resultat.urlTitre, urlTitreTs);
      expect(resultat.depuisChapitre, isTrue);
      expect(requetes.map((r) => r.url.toString()), <String>[urlChapitreTs]);
      expect(requetes.single.headers['User-Agent'], userAgentApplication);
    });

    test(
      'MangaThemesia : adresse inconnue qui est une fiche → inchangée',
      () async {
        const url = 'https://mangareader.themesia.com/kaze-no-doragon-raida/';
        final outil = creer((r) async => reponseHtml(htmlFicheTs));
        final resultat = await outil.recupererUrlTitre(
          url,
          type: TypeSource.mangaThemesia,
        );
        expect(resultat.urlTitre, url);
        expect(resultat.depuisChapitre, isFalse);
        expect(requetes, hasLength(1));
      },
    );

    test('mgeko.cc pris pour un Madara (indice /manga/) : fragment retiré, '
        'une requête, titre trouvé', () async {
      final outil = creer((r) async => reponseHtml(htmlChapitreMgeko));
      final resultat = await outil.recupererUrlTitre(
        urlChapitreMgeko,
        type: TypeSource.madara,
      );
      expect(resultat.urlTitre, urlTitreMgeko);
      expect(resultat.depuisChapitre, isTrue);
      expect(requetes.single.url.toString(), urlChapitreMgeko.split('#').first);
    });

    test(
      'mgeko.cc en générique : remontée vérifiée de SourceGenerique',
      () async {
        // Page du titre CONSTRUITE pour le test (non enregistrée : une seule
        // requête réelle vers mgeko.cc était permise) ; seuls comptent le nom
        // et les liens de chapitres de même forme que l'adresse collée.
        const htmlTitre =
            '<html lang="en"><head><title>I Shall Survive Using Potions!'
            '</title></head><body><h1>I Shall Survive Using Potions!</h1><ul>'
            '<li><a href="/reader/en/i-shall-survive-using-potions-chapter-1-eng-li/">'
            'Chapter 1</a></li>'
            '<li><a href="/reader/en/i-shall-survive-using-potions-chapter-2-eng-li/">'
            'Chapter 2</a></li>'
            '<li><a href="/reader/en/i-shall-survive-using-potions-chapter-3-eng-li/">'
            'Chapter 3</a></li></ul></body></html>';
        final outil = creer((r) async {
          final url = r.url.toString();
          if (url == urlChapitreMgeko.split('#').first) {
            return reponseHtml(htmlChapitreMgeko);
          }
          if (url == urlTitreMgeko) {
            return reponseHtml(htmlTitre);
          }
          return reponseHtml('introuvable', statut: 404);
        });
        final resultat = await outil.recupererUrlTitre(
          urlChapitreMgeko,
          type: TypeSource.generique,
          urlBase: 'https://www.mgeko.cc',
        );
        expect(resultat.urlTitre, urlTitreMgeko);
        expect(resultat.depuisChapitre, isTrue);
        expect(requetes.map((r) => r.url.toString()), <String>[
          urlChapitreMgeko.split('#').first,
          urlTitreMgeko,
        ]);
      },
    );

    const urlChapitreRuri =
        'https://ruri-dragon.online/comic/ruri-dragon-chapter-1/';
    Future<http.Response> pagesRuri(http.Request r) async {
      final url = r.url.toString();
      if (url == urlChapitreRuri) {
        return reponseHtml(htmlChapitreRuri);
      }
      if (url == 'https://ruri-dragon.online/') {
        return reponseHtml(htmlAccueilRuri);
      }
      return reponseHtml('introuvable', statut: 404);
    }

    test('générique configuré : chapitre de Ruri Dragon → accueil du '
        'site', () async {
      final outil = creer(pagesRuri);
      final resultat = await outil.recupererUrlTitre(
        urlChapitreRuri,
        type: TypeSource.generique,
        urlBase: 'https://ruri-dragon.online',
        sourceConfiguree: true,
      );
      expect(resultat.urlTitre, 'https://ruri-dragon.online/');
      expect(resultat.depuisChapitre, isTrue);
    });

    test("accueil d'agrégateur refusé en ajout automatique", () async {
      // Mêmes pages que Ruri Dragon, mais site non configuré : l'accueil
      // qui liste le chapitre ne peut pas être pris pour la page du titre.
      final outil = creer(pagesRuri);
      await expectLater(
        outil.recupererUrlTitre(
          urlChapitreRuri,
          type: TypeSource.generique,
          urlBase: 'https://ruri-dragon.online',
        ),
        throwsA(
          isA<ErreurSource>()
              .having(
                (e) => e.message,
                'message',
                contains("Collez l'adresse de la page du titre"),
              )
              .having((e) => e.typeDetecte, 'type', TypeSource.generique),
        ),
      );
    });

    test('générique : adresse sans numéro de chapitre → inchangée, aucune '
        'requête', () async {
      final outil = creer((r) async => reponseHtml('', statut: 500));
      final resultat = await outil.recupererUrlTitre(
        'https://ruri-dragon.online/',
        type: TypeSource.generique,
      );
      expect(resultat.urlTitre, 'https://ruri-dragon.online/');
      expect(resultat.depuisChapitre, isFalse);
      expect(requetes, isEmpty);
    });

    test('MangaDex : une requête à l\'API chapitre, User-Agent de '
        'l\'application', () async {
      final outil = creer((r) async => reponseJson(jsonChapitreMangaDex));
      final resultat = await outil.recupererUrlTitre(
        'https://mangadex.org/chapter/$idChapitreMangaDex/1',
        type: TypeSource.mangaDex,
      );
      expect(resultat.urlTitre, 'https://mangadex.org/title/$idTitreMangaDex');
      expect(resultat.depuisChapitre, isTrue);
      expect(
        requetes.single.url.toString(),
        'https://api.mangadex.org/chapter/$idChapitreMangaDex',
      );
      expect(requetes.single.headers['User-Agent'], userAgentApplication);
    });

    test('MangaDex : adresse de titre inchangée, aucune requête', () async {
      final outil = creer((r) async => reponseJson('{}', statut: 500));
      const url = 'https://mangadex.org/title/$idTitreMangaDex/shinigami';
      final resultat = await outil.recupererUrlTitre(
        url,
        type: TypeSource.mangaDex,
      );
      expect(resultat.urlTitre, url);
      expect(requetes, isEmpty);
    });

    test('WEBTOON : lecteur → liste, aucune requête', () async {
      final outil = creer((r) async => reponseHtml('', statut: 500));
      final resultat = await outil.recupererUrlTitre(
        'https://www.webtoons.com/en/fantasy/tower-of-god/season-1-ep-0/'
        'viewer?title_no=95&episode_no=1',
        type: TypeSource.webtoons,
      );
      expect(
        resultat.urlTitre,
        'https://www.webtoons.com/en/fantasy/tower-of-god/list?title_no=95',
      );
      expect(requetes, isEmpty);
    });

    test('Scan-Manga : chapitre → erreur claire, page jamais lue', () async {
      final outil = creer((r) async => reponseHtml('', statut: 500));
      await expectLater(
        outil.recupererUrlTitre(
          'https://www.scan-manga.com/lecture-en-ligne/'
          'Potion-danomi-Chapitre-1-FR_123.html',
          type: TypeSource.scanManga,
        ),
        throwsA(
          isA<ErreurSource>()
              .having((e) => e.message, 'message', contains('page du titre'))
              .having((e) => e.typeDetecte, 'type', TypeSource.scanManga),
        ),
      );
      expect(requetes, isEmpty);
    });

    test(
      'chapitre sans lien vers le titre : erreur claire avec extrait',
      () async {
        final outil = creer(
          (r) async => reponseHtml(
            '<html><body><div class="reading-content"><img src="/1.jpg">'
            '</div><a href="/">Accueil</a></body></html>',
          ),
        );
        await expectLater(
          outil.recupererUrlTitre(
            'https://site.exemple/lire/nom-chapter-3/',
            type: TypeSource.madara,
          ),
          throwsA(
            isA<ErreurSource>()
                .having((e) => e.message, 'message', contains('page du titre'))
                .having((e) => e.typeDetecte, 'type', TypeSource.madara)
                .having((e) => e.extraitReponse, 'extrait', isNotNull),
          ),
        );
      },
    );

    test('page anti-robot : ErreurSource dédiée, aucune devinette', () async {
      final outil = creer((r) async => reponseHtml(htmlDefi, statut: 403));
      await expectLater(
        outil.recupererUrlTitre(urlChapitreTs, type: TypeSource.mangaThemesia),
        throwsA(
          isA<ErreurSource>().having(
            (e) => e.protectionAntiRobot,
            'anti-robot',
            isTrue,
          ),
        ),
      );
    });

    test('adresse invalide : ErreurSource', () async {
      final outil = creer((r) async => reponseHtml(''));
      await expectLater(
        outil.recupererUrlTitre('ftp://x', type: TypeSource.madara),
        throwsA(isA<ErreurSource>()),
      );
      expect(requetes, isEmpty);
    });
  });
}
