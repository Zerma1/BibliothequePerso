/// Adresse de la page d'un titre retrouvée à partir de l'adresse d'un de ses
/// chapitres (ticket #9 : ajouter un titre en collant le lien d'un chapitre).
///
/// Trois étapes, de la plus sûre à la plus coûteuse :
/// 1. reconnaître la **nature** de l'adresse (titre, chapitre ou inconnue)
///    d'après sa seule forme : une adresse de titre n'est jamais modifiée ;
/// 2. **sans requête**, quand la forme de l'adresse donne le titre à coup sûr
///    (Madara `/manga/<nom>/<chapitre>/`, lecteur WEBTOON) ;
/// 3. sinon **une requête** : l'API officielle pour MangaDex (relation
///    `manga` du chapitre), la page du chapitre pour les sites HTML (lien
///    « tous les chapitres », fil d'Ariane, liens propres au thème), ou la
///    remontée déjà vérifiée de `SourceGenerique` pour un site générique.
///
/// Jamais de devinette : si le lien vers le titre n'est pas trouvé, une
/// [ErreurSource] claire est levée (« collez l'adresse de la page du
/// titre »). Aucune protection n'est contournée (PLAYBOOK.md section 10) :
/// les pages de lecture de Scan-Manga ne sont jamais lues.
library;

import 'package:html/dom.dart' show Document, Element;
import 'package:html/parser.dart' show parse;

import '../modeles/journal.dart';
import '../modeles/source.dart';
import 'client_http_poli.dart';
import 'constantes_sources.dart';
import 'erreur_source.dart';
import 'journal_sources.dart';
import 'lecture_json.dart';
import 'outils_wordpress.dart';
import 'source_generique.dart';
import 'source_mangadex.dart';
import 'source_scan_manga.dart';
import 'source_webtoons.dart';

/// Nature d'une adresse collée par le client.
enum NatureAdresse {
  /// Page d'un titre (fiche, liste des chapitres) : à garder telle quelle.
  titre,

  /// Page de lecture d'un chapitre : le titre est à retrouver.
  chapitre,

  /// Forme non reconnue : la page elle-même peut trancher.
  inconnue,
}

/// Résultat de [TitreDepuisChapitre.recupererUrlTitre].
class AdresseTitreRetrouvee {
  /// Crée le résultat.
  const AdresseTitreRetrouvee({
    required this.urlDonnee,
    required this.urlTitre,
    required this.depuisChapitre,
  });

  /// Adresse collée par le client.
  final String urlDonnee;

  /// Adresse de la page du titre, à passer à `SourceSite.recupererFiche` ;
  /// égale à [urlDonnee] si celle-ci n'était pas une adresse de chapitre.
  final String urlTitre;

  /// `true` si [urlDonnee] était une adresse de chapitre et que [urlTitre] a
  /// été retrouvée à partir d'elle.
  final bool depuisChapitre;
}

/// Retrouve la page d'un titre à partir de la page d'un de ses chapitres.
class TitreDepuisChapitre {
  /// Crée l'outil ; toutes les requêtes passent par [_client] (délais par
  /// domaine, User-Agent de l'application).
  TitreDepuisChapitre(this._client);

  final ClientHttpPoli _client;

  /// Premiers segments d'adresse des fiches des thèmes WordPress de lecture
  /// (`/manga/<nom>/`) : le segment est réglable dans Madara, ces valeurs
  /// sont les plus courantes. Seules elles permettent de déduire le titre
  /// sans requête.
  static const Set<String> prefixesFicheWordPress = <String>{
    'manga',
    'mangas',
    'manhwa',
    'manhua',
    'webtoon',
    'webtoons',
    'series',
    'serie',
    'comic',
    'comics',
    'novel',
    'novels',
  };

  /// Segments techniques de WordPress qui ne sont ni un nom de titre ni un
  /// chapitre (`/manga/page/2/`, `/manga/<nom>/feed/`, `ajax/chapters/`…).
  static const Set<String> _segmentsTechniques = <String>{
    'page',
    'feed',
    'ajax',
    'amp',
    'embed',
    'trackback',
  };

  /// Chemin d'une page de lecture Scan-Manga (`/lecture-en-ligne/….html`),
  /// même forme que dans `SourceScanManga`.
  static final RegExp _motifLectureScanManga = RegExp(
    r'^/lecture-en-ligne/.+\.html$',
    caseSensitive: false,
  );

  /// Nombre entier positif (paramètre `title_no` du lecteur WEBTOON).
  static final RegExp _motifNombre = RegExp(r'^\d+$');

  /// Fin commune des messages « aucun lien sûr vers la page du titre ».
  static const String _conseilAdresseTitre =
      "Collez l'adresse de la page du titre";

  /// Texte (ou `title`, `aria-label`) d'un lien vers la page du titre depuis
  /// un chapitre : « All chapters », « Tous les chapitres », « Manga
  /// details and chapter list » (mgeko.cc), « Back to manga »…
  static final RegExp _motifLienTitre = RegExp(
    r'(tous les chapitres|liste des chapitres|all chapters|chapter list|'
    r'chapters list|chapter index|manga info|series info|manga details|'
    r'series details|back to (the )?(manga|series|comic)|'
    r'retour (au|à la) (manga|série|fiche))',
    caseSensitive: false,
  );

  // ---------------------------------------------------------------------
  // Sans réseau
  // ---------------------------------------------------------------------

  /// Nature de [url] pour un site de type [type], d'après la seule forme de
  /// l'adresse (aucune requête).
  ///
  /// - MangaDex : `/title/<uuid>` → titre, `/chapter/<uuid>` → chapitre ;
  /// - WEBTOON : `…/list?title_no=` → titre, `…/viewer?title_no=` →
  ///   chapitre ;
  /// - Scan-Manga : `/<numéro>/<Nom>.html` → titre,
  ///   `/lecture-en-ligne/….html` → chapitre ;
  /// - Madara, MangaThemesia : `/<préfixe connu>/<nom>/` → titre ; plus de
  ///   segments sous un préfixe connu → chapitre ; sinon numéro de chapitre
  ///   dans l'adresse (« chapter-12 ») → chapitre ;
  /// - générique : numéro de chapitre dans l'adresse (ou
  ///   [ConfigurationGenerique.motifNumeroChapitre]) → chapitre.
  ///
  /// Une adresse invalide donne [NatureAdresse.inconnue].
  static NatureAdresse verifierNatureAdresse(
    String url,
    TypeSource type, {
    ConfigurationGenerique configuration = ConfigurationGenerique.vide,
  }) {
    final uri = _analyser(url);
    if (uri == null) {
      return NatureAdresse.inconnue;
    }
    switch (type) {
      case TypeSource.mangaDex:
        if (_essayer(() => SourceMangaDex.extraireIdTitre(url))) {
          return NatureAdresse.titre;
        }
        if (_essayer(() => SourceMangaDex.extraireIdChapitre(url))) {
          return NatureAdresse.chapitre;
        }
        return NatureAdresse.inconnue;
      case TypeSource.webtoons:
        if (_essayer(() => SourceWebtoons.validerUrlTitre(url))) {
          return NatureAdresse.titre;
        }
        return _urlTitreWebtoons(uri) == null
            ? NatureAdresse.inconnue
            : NatureAdresse.chapitre;
      case TypeSource.scanManga:
        if (_essayer(() => SourceScanManga.validerUrlTitre(url))) {
          return NatureAdresse.titre;
        }
        return SourceScanManga.estHoteScanManga(uri.host) &&
                _motifLectureScanManga.hasMatch(uri.path)
            ? NatureAdresse.chapitre
            : NatureAdresse.inconnue;
      case TypeSource.madara:
      case TypeSource.mangaThemesia:
        final segments = _segments(uri);
        if (_estSousPrefixeFiche(segments)) {
          if (segments.length == 2) {
            return NatureAdresse.titre;
          }
          if (!_segmentsTechniques.contains(segments[2].toLowerCase())) {
            return NatureAdresse.chapitre;
          }
          return NatureAdresse.inconnue;
        }
        return SourceGenerique.estAdresseChapitre(uri)
            ? NatureAdresse.chapitre
            : NatureAdresse.inconnue;
      case TypeSource.generique:
        return SourceGenerique.estAdresseChapitre(
              uri,
              configuration: configuration,
            )
            ? NatureAdresse.chapitre
            : NatureAdresse.inconnue;
    }
  }

  /// Adresse du titre déduite de la seule forme de l'adresse de chapitre
  /// [url], sans requête ; `null` si la forme ne suffit pas à coup sûr.
  ///
  /// - Madara : `https://<site>/<préfixe>/<nom>/[<volume>/]<chapitre>/` →
  ///   `https://<site>/<préfixe>/<nom>/` (l'extension WP Manga range les
  ///   chapitres sous la fiche), seulement pour un préfixe de
  ///   [prefixesFicheWordPress] ;
  /// - WEBTOON : `…/<nom>/<épisode>/viewer?title_no=<n>&episode_no=<m>` →
  ///   `…/<nom>/list?title_no=<n>`.
  ///
  /// Les autres types demandent une requête (ou ne sont pas pris en charge).
  static String? urlTitreDepuisAdresse(String url, TypeSource type) {
    final uri = _analyser(url);
    if (uri == null ||
        verifierNatureAdresse(url, type) != NatureAdresse.chapitre) {
      return null;
    }
    switch (type) {
      case TypeSource.webtoons:
        return _urlTitreWebtoons(uri);
      case TypeSource.madara:
        final segments = _segments(uri);
        if (!_estSousPrefixeFiche(segments) || segments.length < 3) {
          return null;
        }
        return Uri(
          scheme: uri.scheme,
          host: uri.host,
          port: uri.hasPort ? uri.port : null,
          path: '/${segments[0]}/${segments[1]}/',
        ).toString();
      case TypeSource.mangaDex:
      case TypeSource.scanManga:
      case TypeSource.mangaThemesia:
      case TypeSource.generique:
        return null;
    }
  }

  /// Nature d'une page d'après son [html] (aucune requête) : lecteur de
  /// chapitre, fiche de titre ou ni l'un ni l'autre.
  static NatureAdresse natureDepuisHtml(String html) {
    final document = parse(html);
    // Lecteurs connus : `.reading-content` (Madara) ; `#readerarea` et
    // l'appel `ts_reader.run(` (MangaThemesia) ; `#chapter-reader`
    // (mgeko.cc, zone des images du chapitre). La classe `reading-manga` du
    // <body> est posée par Madara sur ses seules pages de lecture.
    final aLecteur =
        document.querySelector(
          '.reading-content, #readerarea, #chapter-reader',
        ) !=
        null;
    final aClasseLecture =
        document.body?.className.contains('reading-manga') ?? false;
    final aScriptLecteur = document
        .querySelectorAll('script')
        .any((script) => script.text.contains('ts_reader.run('));
    if (aLecteur || aClasseLecture || aScriptLecteur) {
      return NatureAdresse.chapitre;
    }
    // Fiches : `.summary_content`, `#manga-chapters-holder` et
    // `li.wp-manga-chapter` (Madara) ; `#chapterlist` et `.main-info`
    // (MangaThemesia). Aucun n'apparaît sur leurs pages de lecture.
    if (document.querySelector(
          '.summary_content, #manga-chapters-holder, li.wp-manga-chapter, '
          '#chapterlist, .main-info',
        ) !=
        null) {
      return NatureAdresse.titre;
    }
    return NatureAdresse.inconnue;
  }

  /// Adresse du titre trouvée dans la page de chapitre [html] (adresse
  /// [urlChapitre]), ou `null` si aucun lien sûr n'y figure.
  ///
  /// Ordre, du plus sûr au moins sûr ; seuls les liens du même site, autres
  /// que la page elle-même, l'accueil et les catalogues (`/manga/`,
  /// `/feed/`), sont retenus ; pour le fil d'Ariane (étapes 2 et 4), une
  /// adresse sous un préfixe de fiche doit avoir la forme `/<préfixe>/<nom>/`
  /// et un chapitre sous un préfixe connu exige au moins deux segments :
  /// 1. `.allc a` : « All chapters are in `<titre>` » de MangaThemesia ;
  /// 2. fil d'Ariane dont l'adresse est le début de celle du chapitre
  ///    (Madara range ses chapitres sous la fiche) — le plus long gagne ;
  /// 3. lien unique dont le texte, le `title` ou l'`aria-label` annonce la
  ///    liste des chapitres ou la fiche (« All chapters », « Manga details
  ///    and chapter list »…) ; plusieurs adresses différentes = ambigu,
  ///    ignoré ;
  /// 4. élément du fil d'Ariane le plus proche dont le texte figure dans le
  ///    nom du chapitre (`h1` ou `<title>`) : « Kaze no Doragon Raida » dans
  ///    « Kaze no Doragon Raida Chapter 1 ».
  static String? urlTitreDepuisHtml(String html, Uri urlChapitre) {
    final document = parse(html);
    final chapitre = urlChapitre.removeFragment();
    final cleChapitre = _cleAdresse(chapitre);

    Uri? resoudre(String? href) {
      final lien = href?.trim() ?? '';
      if (lien.isEmpty ||
          lien.startsWith('#') ||
          lien.startsWith('javascript')) {
        return null;
      }
      final Uri adresse;
      try {
        adresse = chapitre.resolve(lien).removeFragment();
      } on FormatException {
        return null;
      }
      if ((adresse.scheme != 'http' && adresse.scheme != 'https') ||
          _hote(adresse) != _hote(chapitre) ||
          _cleAdresse(adresse) == cleChapitre ||
          _segments(adresse).isEmpty ||
          _estPageCatalogue(adresse)) {
        return null;
      }
      return adresse;
    }

    // Fil d'Ariane (étapes 2 et 4) : sous un préfixe de fiche connu
    // (`/manga/…`), seule une adresse `/<préfixe>/<nom>/` peut être une
    // fiche ; un chapitre rangé sous un préfixe connu exige aussi au moins
    // deux segments (sinon le lien mène à un catalogue du site).
    final chapitreSousPrefixe = prefixesFicheWordPress.contains(
      _segments(chapitre).firstOrNull?.toLowerCase(),
    );
    bool assezPrecise(Uri adresse) {
      final segments = _segments(adresse);
      if (prefixesFicheWordPress.contains(segments.first.toLowerCase())) {
        return _estSousPrefixeFiche(segments);
      }
      return !chapitreSousPrefixe || segments.length >= 2;
    }

    // 1. MangaThemesia : bloc `.allc` sous le nom du chapitre (« All
    // chapters are in … »), lien unique vers la fiche.
    final allc = resoudre(
      document.querySelector('.allc a[href]')?.attributes['href'],
    );
    if (allc != null) {
      return allc.toString();
    }

    // Fil d'Ariane : classes et attributs usuels (Madara `.c-breadcrumb` /
    // `ol.breadcrumb`, MangaThemesia `.ts-breadcrumb` avec schema.org
    // BreadcrumbList, `nav[aria-label=breadcrumb]`). `[class*="readcrumb"]`
    // couvre « breadcrumb » et « Breadcrumb ».
    final ariane = document.querySelectorAll(
      '[class*="readcrumb"] a[href], [id*="readcrumb"] a[href], '
      '[itemtype*="BreadcrumbList"] a[href], '
      'nav[aria-label*="readcrumb"] a[href]',
    );

    // 2. Fil d'Ariane dont le chemin est le début de celui du chapitre.
    final cheminChapitre = _cheminAvecBarre(chapitre);
    Uri? parent;
    for (final lien in ariane) {
      final adresse = resoudre(lien.attributes['href']);
      if (adresse == null || !assezPrecise(adresse)) {
        continue;
      }
      final chemin = _cheminAvecBarre(adresse);
      if (chemin.length < cheminChapitre.length &&
          cheminChapitre.startsWith(chemin) &&
          (parent == null || chemin.length > _cheminAvecBarre(parent).length)) {
        parent = adresse;
      }
    }
    if (parent != null) {
      return parent.toString();
    }

    // 3. Lien explicite vers la fiche ou la liste des chapitres.
    final explicites = <String, Uri>{};
    for (final lien in document.querySelectorAll('a[href]')) {
      final texte =
          '${lien.text} ${lien.attributes['title'] ?? ''} '
          '${lien.attributes['aria-label'] ?? ''}';
      if (!_motifLienTitre.hasMatch(texte)) {
        continue;
      }
      final adresse = resoudre(lien.attributes['href']);
      if (adresse != null) {
        explicites.putIfAbsent(_cleAdresse(adresse), () => adresse);
      }
    }
    if (explicites.length == 1) {
      return explicites.values.single.toString();
    }

    // 4. Fil d'Ariane : l'élément le plus proche dont le texte est contenu
    // dans le nom du chapitre.
    final nomChapitre = _nomPage(document);
    for (final lien in ariane.reversed) {
      final texte = OutilsWordPress.nettoyer(lien.text).toLowerCase();
      if (texte.length < 3 || !nomChapitre.contains(texte)) {
        continue;
      }
      final adresse = resoudre(lien.attributes['href']);
      if (adresse != null && assezPrecise(adresse)) {
        return adresse.toString();
      }
    }
    return null;
  }

  /// Adresse du titre lue dans la réponse [json] de l'API MangaDex
  /// `GET /chapter/{id}` (adresse [url]) : relation de type `manga` de
  /// `data.relationships`.
  ///
  /// Spécification OpenAPI 5.13.1 (api.yaml, operationId `get-chapter-id`,
  /// réponse `ChapterResponse` : `result`, `data` = `Chapter` avec
  /// `relationships[]` d'objets `{id, type}`) ; docs/3-enumerations,
  /// « Relationship types » : `manga`. Réponse réelle enregistrée dans
  /// `test/sources/exemples_json/chapitre_entite.json`.
  ///
  /// Lève une [ErreurSource] si la réponse est en erreur ou sans relation
  /// `manga`.
  static String urlTitreDepuisJsonMangaDex(String json, String url) {
    final objet = decoderObjetJson(json, url);
    final resultat = objet.lireTexteOptionnel('result', url);
    if (resultat != 'ok') {
      throw ErreurSource(
        url,
        'Réponse MangaDex en erreur (result : $resultat) : chapitre '
        'introuvable ou retiré',
      );
    }
    final donnees = objet.lireObjet('data', url);
    for (final relation in donnees.lireListeObjets('relationships', url)) {
      if (relation.lireTexteOptionnel('type', url) != 'manga') {
        continue;
      }
      final id = relation.lireTexte('id', url);
      final adresse = SourceMangaDex.urlTitreDepuisId(id);
      // Contrôle de la forme de l'identifiant (UUID) par l'extraction déjà
      // utilisée pour les adresses de titre : lève une ErreurSource sinon.
      SourceMangaDex.extraireIdTitre(adresse);
      return adresse;
    }
    throw ErreurSource(
      url,
      "Chapitre MangaDex sans relation « manga » : titre introuvable",
    );
  }

  // ---------------------------------------------------------------------
  // Avec réseau
  // ---------------------------------------------------------------------

  /// Adresse de la page du titre pour l'adresse [url] collée par le client,
  /// sur un site de type [type].
  ///
  /// - Adresse de titre (ou de forme non reconnue sans signe de chapitre) :
  ///   renvoyée **inchangée** (`depuisChapitre == false`).
  /// - Adresse de chapitre : titre déduit sans requête si possible
  ///   ([urlTitreDepuisAdresse]), sinon :
  ///   - MangaDex : une requête `GET https://api.mangadex.org/chapter/{id}`
  ///     (User-Agent de l'application, E10) ;
  ///   - Madara, MangaThemesia : une requête vers la page du chapitre, lue
  ///     par [natureDepuisHtml] et [urlTitreDepuisHtml] ;
  ///   - générique : la remontée vérifiée de `SourceGenerique`
  ///     (`recupererFiche` sur l'adresse du chapitre : la page du chapitre
  ///     puis au plus `nombreMaxCandidatsPageListe` pages candidates, chacune
  ///     gardée seulement si elle liste ce chapitre) ; [urlBase] et
  ///     [configurationSelecteurs] sont ceux de la `Source` (adresse racine
  ///     du chapitre si [urlBase] est absent). Si la page retrouvée est la
  ///     racine du site et que [sourceConfiguree] est `false` (site ajouté
  ///     automatiquement, ticket #10), une [ErreurSource] est levée :
  ///     l'accueil d'un agrégateur n'est pas la page d'un titre.
  ///
  /// [sourceConfiguree] : `true` si la `Source` vient des réglages du client
  /// (et non d'un ajout automatique). Par prudence, `false` par défaut.
  ///
  /// Lève une [ErreurSource] (avec `typeDetecte`) si l'adresse est invalide,
  /// si une requête échoue (anti-robot compris), ou si l'adresse est celle
  /// d'un chapitre dont le titre ne peut pas être retrouvé (Scan-Manga, lien
  /// introuvable) : jamais d'adresse devinée.
  ///
  /// Le fragment (`#chapter-reader`) est ignoré pour les requêtes.
  Future<AdresseTitreRetrouvee> recupererUrlTitre(
    String url, {
    required TypeSource type,
    String? urlBase,
    String? configurationSelecteurs,
    bool sourceConfiguree = false,
  }) {
    return JournalSources.operation(
      'Titre depuis chapitre',
      'adresse du titre',
      url,
      () => OutilsWordPress.avecType(type, () async {
        final urlDonnee = url.trim();
        final uri = _analyser(urlDonnee);
        if (uri == null) {
          throw ErreurSource(
            url,
            'Adresse invalide : elle doit commencer par http:// ou https:// '
            'et contenir un nom de domaine',
          );
        }
        final configuration = type == TypeSource.generique
            ? ConfigurationGenerique.depuisJson(
                configurationSelecteurs,
                url: urlBase ?? urlDonnee,
              )
            : ConfigurationGenerique.vide;
        final nature = verifierNatureAdresse(
          urlDonnee,
          type,
          configuration: configuration,
        );
        AdresseTitreRetrouvee inchangee() => AdresseTitreRetrouvee(
          urlDonnee: urlDonnee,
          urlTitre: urlDonnee,
          depuisChapitre: false,
        );
        AdresseTitreRetrouvee retrouvee(String urlTitre) {
          Journal.actuel.info(
            CategorieJournal.sources,
            'Titre depuis chapitre : ${masquerDonneesSensibles(urlDonnee)} '
            '→ ${masquerDonneesSensibles(urlTitre)}',
          );
          return AdresseTitreRetrouvee(
            urlDonnee: urlDonnee,
            urlTitre: urlTitre,
            depuisChapitre: true,
          );
        }

        if (nature == NatureAdresse.titre) {
          return inchangee();
        }
        final sansRequete = urlTitreDepuisAdresse(urlDonnee, type);
        if (sansRequete != null) {
          return retrouvee(sansRequete);
        }

        switch (type) {
          case TypeSource.mangaDex:
            if (nature != NatureAdresse.chapitre) {
              // Adresse non reconnue : l'adaptateur expliquera la forme
              // attendue au moment de lire la fiche.
              return inchangee();
            }
            final id = SourceMangaDex.extraireIdChapitre(urlDonnee);
            final adresse = Uri.https(domaineApiMangaDex, '/chapter/$id');
            final texte = await _client.recupererTexte(
              adresse,
              userAgent: userAgentApplication,
              enTetes: const <String, String>{'Accept': 'application/json'},
            );
            return retrouvee(
              OutilsWordPress.avecExtrait(
                texte,
                () => urlTitreDepuisJsonMangaDex(texte, adresse.toString()),
              ),
            );
          case TypeSource.webtoons:
            return inchangee();
          case TypeSource.scanManga:
            if (nature != NatureAdresse.chapitre) {
              return inchangee();
            }
            // LIMITE : l'adresse de lecture ne contient pas le numéro de la
            // page du titre, et les pages de lecture (script brouillé) ne sont
            // jamais lues (PLAYBOOK.md section 10).
            throw ErreurSource(
              urlDonnee,
              "Adresse d'un chapitre Scan-Manga : la page du titre ne peut "
              "pas en être déduite. Collez l'adresse de la page du titre "
              '(https://www.$domaineScanManga/<numéro>/<Nom>.html)',
            );
          case TypeSource.generique:
            if (nature != NatureAdresse.chapitre) {
              return inchangee();
            }
            final source = SourceGenerique(
              _client,
              urlBase: urlBase ?? OutilsWordPress.racineSite(uri),
              configuration: configuration,
            );
            // LIMITE : la page du titre est demandée ici (vérification de la
            // remontée) puis une seconde fois par l'appelant
            // (`recupererFiche(urlTitre)`). L'éviter demande de transmettre
            // la fiche lue à `lib/services/` (hors du scope des sources).
            final fiche = await source.recupererFiche(urlDonnee);
            final urlTitre = fiche.titre.urlTitre;
            final adresseTitre = Uri.tryParse(urlTitre);
            if (!sourceConfiguree &&
                adresseTitre != null &&
                _estRacine(adresseTitre)) {
              // Site ajouté automatiquement : l'accueil d'un agrégateur liste
              // aussi ce chapitre (« derniers chapitres ») et passerait la
              // vérification. Seul un site configuré par le client (site
              // d'un seul titre, comme ruri-dragon.online) peut avoir sa
              // fiche à la racine.
              throw ErreurSource(
                urlDonnee,
                "Adresse d'un chapitre : la page trouvée est l'accueil du "
                'site, pas la page du titre (site non configuré). '
                '$_conseilAdresseTitre',
              );
            }
            return retrouvee(urlTitre);
          case TypeSource.madara:
          case TypeSource.mangaThemesia:
            // User-Agent par défaut de ClientHttpPoli (honnête) ; une page
            // de défi anti-robot y lève déjà une ErreurSource dédiée.
            final html = await _client.recupererTexte(uri.removeFragment());
            return OutilsWordPress.avecExtrait(html, () {
              final natureHtml = natureDepuisHtml(html);
              if (natureHtml == NatureAdresse.titre ||
                  (natureHtml == NatureAdresse.inconnue &&
                      nature == NatureAdresse.inconnue)) {
                // Fiche, ou page sans aucun signe de chapitre : rien à
                // changer.
                return inchangee();
              }
              final urlTitre = urlTitreDepuisHtml(html, uri);
              if (urlTitre == null) {
                throw ErreurSource(
                  urlDonnee,
                  "Adresse d'un chapitre : aucun lien sûr vers la page du "
                  "titre dans cette page (ni « tous les chapitres », ni fil "
                  "d'Ariane). $_conseilAdresseTitre",
                );
              }
              return retrouvee(urlTitre);
            });
        }
      }),
    );
  }

  // ---------------------------------------------------------------------
  // Outils privés
  // ---------------------------------------------------------------------

  /// [url] analysée si elle est en `http`/`https` avec un hôte, sinon `null`.
  static Uri? _analyser(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return null;
    }
    return uri;
  }

  /// `true` si [action] réussit sans [ErreurSource].
  static bool _essayer(Object? Function() action) {
    try {
      action();
      return true;
    } on ErreurSource {
      return false;
    }
  }

  /// Segments non vides du chemin de [uri].
  static List<String> _segments(Uri uri) =>
      uri.pathSegments.where((s) => s.isNotEmpty).toList();

  /// `true` si [segments] commence par un préfixe de fiche connu suivi d'un
  /// nom qui n'est pas un segment technique (`/manga/page/2/`).
  static bool _estSousPrefixeFiche(List<String> segments) =>
      segments.length >= 2 &&
      prefixesFicheWordPress.contains(segments[0].toLowerCase()) &&
      !_segmentsTechniques.contains(segments[1].toLowerCase());

  /// `true` si [uri] n'a qu'un segment de chemin et que c'est un préfixe de
  /// fiche (`/manga/`, catalogue du site) ou un segment technique (`/feed/`) :
  /// jamais la page d'un titre.
  static bool _estPageCatalogue(Uri uri) {
    final segments = _segments(uri);
    if (segments.length != 1) {
      return false;
    }
    final segment = segments.single.toLowerCase();
    return prefixesFicheWordPress.contains(segment) ||
        _segmentsTechniques.contains(segment);
  }

  /// `true` si [uri] est la racine du site (chemin vide ou « / », sans
  /// paramètres) : la page d'accueil.
  static bool _estRacine(Uri uri) => _segments(uri).isEmpty && !uri.hasQuery;

  /// Adresse de la liste d'un titre WEBTOON pour une adresse de lecteur
  /// `https://www.webtoons.com/<langue>/<genre>/<nom>/<épisode>/viewer`
  /// (paramètres `title_no` et `episode_no`), ou `null` si [uri] n'a pas
  /// cette forme.
  static String? _urlTitreWebtoons(Uri uri) {
    if (!SourceWebtoons.estHoteWebtoons(uri.host)) {
      return null;
    }
    final segments = _segments(uri);
    final numero = uri.queryParameters['title_no'] ?? '';
    if (segments.length != 5 ||
        segments[4] != 'viewer' ||
        !_motifNombre.hasMatch(numero)) {
      return null;
    }
    final candidat = Uri(
      scheme: 'https',
      host: 'www.$domaineWebtoons',
      pathSegments: <String>[...segments.take(3), 'list'],
      queryParameters: <String, String>{'title_no': numero},
    ).toString();
    // Même validation que l'adaptateur : la langue doit être reconnue.
    try {
      return SourceWebtoons.validerUrlTitre(candidat).toString();
    } on ErreurSource {
      return null;
    }
  }

  /// Hôte sans `www.`, en minuscules.
  static String _hote(Uri uri) {
    final hote = uri.host.toLowerCase();
    return hote.startsWith('www.') ? hote.substring(4) : hote;
  }

  /// Chemin de [uri] terminé par « / » (comparaison de préfixes).
  static String _cheminAvecBarre(Uri uri) =>
      uri.path.endsWith('/') ? uri.path : '${uri.path}/';

  /// Clé de comparaison : hôte sans `www.`, chemin sans barre finale,
  /// paramètres.
  static String _cleAdresse(Uri uri) {
    var chemin = uri.path;
    while (chemin.endsWith('/')) {
      chemin = chemin.substring(0, chemin.length - 1);
    }
    return '${_hote(uri)}$chemin${uri.hasQuery ? '?${uri.query}' : ''}';
  }

  /// Nom de la page (`h1` et `<title>`), nettoyé et en minuscules.
  static String _nomPage(Document document) {
    final h1 = document.querySelector('h1');
    final titre = document.querySelector('title');
    return OutilsWordPress.nettoyer('${_texte(h1)} ${_texte(titre)}')
        .toLowerCase();
  }

  static String _texte(Element? element) => element?.text ?? '';
}
