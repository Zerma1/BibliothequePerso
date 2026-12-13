/// Ajout d'un site de lecture à partir de son URL (PLAYBOOK.md section 7).
library;

import 'dart:convert';

import '../donnees/depot_sources.dart';
import '../modeles/erreur_base_de_donnees.dart';
import '../modeles/identifiants_api.dart';
import '../modeles/journal.dart';
import '../modeles/source.dart';
import '../sources/client_http_poli.dart';
import '../sources/detecteur_type_site.dart';
import '../sources/erreur_source.dart';
import '../sources/lisibilite_site.dart';
import '../sources/portee_identifiants.dart' show verifierIdentifiantsApi;
import '../sources/rapport_erreur_source.dart' show extraireDebutReponse;
import '../sources/source_generique.dart' show ConfigurationGenerique;
import 'constantes_services.dart' show dureeCacheIdentifiantsApi;
import 'erreur_service.dart';
import 'service_bibliotheque.dart' show ServiceBibliotheque;

/// Valide une URL, détecte le type du site et enregistre la [Source].
class ServiceAjoutSite {
  /// Crée le service.
  ///
  /// [client] (facultatif pour ne pas casser les appelants existants) sert
  /// à vérifier, avant l'ajout d'un site générique, que la page collée par
  /// le client est lisible (voir [ajouterSite]). Il doit être le client
  /// unique de l'application (délai par domaine partagé). Sans lui, cette
  /// vérification n'est pas faite.
  ///
  /// [horloge] (tests) : heure courante, pour la durée de validité du cache
  /// des identifiants d'API ([chargerTousIdentifiantsApi]).
  ServiceAjoutSite(
    this._depotSources,
    this._detecteur, {
    ClientHttpPoli? client,
    DateTime Function()? horloge,
    // Un paramètre nommé ne peut pas être privé en Dart : champ privé
    // initialisé dans la liste d'initialisation.
    // ignore: prefer_initializing_formals
  }) : _client = client,
       _horloge = horloge ?? DateTime.now;

  final DepotSources _depotSources;
  final DetecteurTypeSite _detecteur;
  final ClientHttpPoli? _client;
  final DateTime Function() _horloge;

  /// Lecture groupée des identifiants d'API en cache (voir
  /// [chargerTousIdentifiantsApi]), avec l'heure de sa demande.
  Future<Map<int, IdentifiantsApi>>? _cacheIdentifiants;
  DateTime? _dateCacheIdentifiants;

  /// Ramène une URL quelconque du site à son URL de base (`schéma://hôte`).
  ///
  /// Le client peut coller l'adresse d'un titre ou d'un chapitre : on ne garde
  /// que la racine, pour qu'un même site ne soit enregistré qu'une fois.
  static String calculerUrlBase(Uri uri) {
    final port = uri.hasPort ? ':${uri.port}' : '';
    return '${uri.scheme}://${uri.host.toLowerCase()}$port';
  }

  /// Propose un nom affichable à partir de l'hôte (`www.` et `m.` retirés).
  ///
  /// Sert aussi à reconnaître un site déjà configuré : la version mobile d'un
  /// site (`m.webtoons.com`) est le même site que `www.webtoons.com`.
  static String proposerNom(Uri uri) {
    final hote = uri.host.toLowerCase();
    for (final prefixe in const <String>['www.', 'm.']) {
      if (hote.startsWith(prefixe)) {
        return hote.substring(prefixe.length);
      }
    }
    return hote;
  }

  /// Ajoute le site désigné par [url] et renvoie la source enregistrée.
  ///
  /// Si le site est déjà configuré, la source existante est renvoyée sans
  /// nouvelle détection. [nom] et [langueParDefaut] sont facultatifs ;
  /// [typeForce] permet au client de corriger un type mal détecté.
  ///
  /// **Site générique** (retour C2 de la 0.2.1-test : une page Wikipédia
  /// était acceptée) : quand le type détecté (non forcé) est générique, la
  /// page collée est récupérée (une requête de plus, avec le délai par
  /// domaine) et passée à `verifierLisibilite`, avec les réglages
  /// [configurationSelecteurs] que le client s'apprête à enregistrer.
  /// - page précise (au moins deux segments de chemin, voir
  ///   [estPageAccueil]) : refusée si elle n'est pas lisible ;
  /// - accueil (racine, un seul segment, paramètres seuls) : refusé
  ///   seulement pour un refus sûr ([raisonRefusSur] : anti-robot,
  ///   connexion, page en JavaScript), car un accueil à plusieurs œuvres ne
  ///   liste pas de chapitres.
  ///
  /// En cas de refus, **rien n'est enregistré** et une `ErreurSource` porte
  /// la raison (l'interface propose alors « Pourquoi ce site n'est pas
  /// lisible ? »). Vérification faite seulement si le service a reçu le
  /// client HTTP.
  ///
  /// **Site lu par une API** : [identifiantsApi] (facultatifs) sont
  /// vérifiés avant toute requête ([validerIdentifiantsApi], [ErreurService]
  /// sinon), envoyés pendant la détection du type, puis enregistrés avec la
  /// source. Pour un site déjà configuré, ils remplacent ses identifiants
  /// (le client vient de les saisir pour ce site). Refusés pour un site
  /// dont l'adresse n'est pas en `https://` (adresse collée, ou site déjà
  /// configuré en `http://`).
  ///
  /// Lève une `ErreurSource` (URL invalide, site injoignable, page
  /// illisible), une [ErreurService] ([typeForce] incohérent avec le site,
  /// voir [erreurTypeSite] ; identifiants refusés) ou une
  /// `ErreurBaseDeDonnees`.
  Future<Source> ajouterSite(
    String url, {
    String? nom,
    String langueParDefaut = '',
    TypeSource? typeForce,
    String? configurationSelecteurs,
    IdentifiantsApi? identifiantsApi,
  }) async {
    // Seule la racine du site est journalisée : l'adresse collée peut
    // contenir des paramètres personnels.
    final hote = Uri.tryParse(url.trim())?.host ?? '';
    try {
      final source = await _ajouterSite(
        url,
        nom: nom,
        langueParDefaut: langueParDefaut,
        typeForce: typeForce,
        configurationSelecteurs: configurationSelecteurs,
        identifiantsApi: identifiantsApi,
      );
      Journal.actuel.info(
        CategorieJournal.bibliotheque,
        'Site ajouté ou déjà configuré : ${source.urlBase} (n°${source.id}, '
        'type ${source.typeSource.name}'
        "${identifiantsApi == null ? '' : ", identifiants d'API enregistrés"})",
      );
      return source;
    } catch (erreur) {
      // Refus attendu (site illisible, type incohérent) : un avertissement
      // avec la raison, sans pile (le rapport d'erreur la donne au besoin).
      // Avec des identifiants, seul le message est journalisé (jamais la
      // cause brute, qui pourrait contenir le secret).
      Journal.actuel.avertissement(
        CategorieJournal.bibliotheque,
        'Ajout du site « $hote » refusé',
        erreur: identifiantsApi == null
            ? erreur
            : descriptionErreurSansSecret(erreur, identifiantsApi),
      );
      rethrow;
    }
  }

  /// Corps de [ajouterSite], sans journalisation.
  Future<Source> _ajouterSite(
    String url, {
    String? nom,
    String langueParDefaut = '',
    TypeSource? typeForce,
    String? configurationSelecteurs,
    IdentifiantsApi? identifiantsApi,
  }) async {
    final uri = DetecteurTypeSite.validerUrl(url);
    final urlBase = calculerUrlBase(uri);
    // Vérifiés avant toute requête : des identifiants mal formés ne doivent
    // ni partir vers le site, ni laisser un site enregistré sans eux.
    final identifiants = identifiantsApi == null
        ? null
        : validerIdentifiantsApi(identifiantsApi, urlBase: urlBase);

    // Recherche par hôte normalisé (www. et m. retirés) plutôt que par URL de
    // base exacte : sinon coller une adresse mobile (m.webtoons.com) d'un site
    // déjà configuré en www. créerait un doublon.
    final existante = await trouverSourcePourUrl(url);
    if (existante != null) {
      final id = existante.id;
      if (identifiants != null && id != null) {
        await enregistrerIdentifiantsApi(id, identifiants);
      }
      return existante;
    }

    // Type corrigé par le client : refusé avant toute requête s'il ne peut
    // pas lire ce site (MangaDex forcé sur un autre domaine…).
    if (typeForce != null) {
      final refus = erreurTypeSite(urlBase, typeForce);
      if (refus != null) throw ErreurService(refus);
    }
    // Une ErreurSource du détecteur remonte telle quelle : le type n'est pas
    // encore connu à ce stade (le rapport d'erreur indiquera « inconnu »).
    // Les identifiants accompagnent la détection : un site lu par une API
    // peut refuser une page demandée sans eux.
    final type =
        typeForce ??
        await _detecteur.detecter(urlBase, identifiantsApi: identifiants);
    if (typeForce == null && type == TypeSource.generique) {
      // Réseau d'abord : un refus ici n'a encore rien écrit.
      await _verifierPageCollee(uri, configurationSelecteurs);
    }
    final nomFinal = (nom == null || nom.trim().isEmpty)
        ? proposerNom(uri)
        : nom.trim();

    final source = await _depotSources.enregistrerSource(
      Source(
        nom: nomFinal,
        urlBase: urlBase,
        typeSource: type,
        langueParDefaut: langueParDefaut.trim().toLowerCase(),
      ),
    );
    final id = source.id;
    if (identifiants != null && id != null) {
      // LIMITE : deux écritures sans transaction commune (le dépôt ouvre la
      // sienne pour chacune). Si les identifiants ne peuvent pas être
      // écrits, le site créé à l'instant est retiré : le client recommence
      // l'ajout plutôt que de garder un site qui ne pourrait pas être lu.
      try {
        await enregistrerIdentifiantsApi(id, identifiants);
      } catch (_) {
        try {
          await _depotSources.supprimerSource(id);
        } catch (erreur) {
          Journal.actuel.avertissement(
            CategorieJournal.bibliotheque,
            "Site n°$id non retiré après l'échec de l'enregistrement de ses "
            "identifiants d'API",
            erreur: erreur,
          );
        }
        rethrow;
      }
    }
    return source;
  }

  // ------------------------------------------------- Identifiants d'API

  /// Caractères permis dans un nom d'en-tête HTTP (« token » de la RFC 9110).
  static final RegExp _motifNomEnTete = RegExp(
    r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$",
  );

  /// Message du refus d'identifiants pour un site qui n'est pas en
  /// `https://` (relecture 0.7.1, bloquant).
  static const String messageIdentifiantsSansHttps =
      "Identifiants d'API refusés : ce site n'utilise pas une adresse "
      'sécurisée (https://). Ils circuleraient en clair sur le réseau.';

  /// Identifiants vérifiés et nettoyés pour le site d'adresse [urlBase] :
  /// nom d'en-tête et valeur sans espaces autour (un copier-coller en
  /// ajoute souvent). Fonction pure.
  ///
  /// Lève une [ErreurService] au message clair si [urlBase] n'est pas une
  /// adresse `https://` ([messageIdentifiantsSansHttps] : le secret
  /// partirait en clair), si le nom d'en-tête est vide ou invalide, si la
  /// valeur est vide ou contient un retour à la ligne, ou si l'en-tête est
  /// géré par l'application (User-Agent, Referer…), mêmes règles que l'envoi
  /// (`verifierIdentifiantsApi` de lib/sources).
  ///
  /// Le message ne contient jamais la valeur, et l'erreur n'a **aucune
  /// cause** : rien de ce qui a touché le secret ne peut être journalisé
  /// avec elle.
  ///
  /// [urlBase] `null` : seule la forme est contrôlée (vérification sous le
  /// champ d'un formulaire, avant de savoir où les envoyer). Toutes les
  /// écritures de ce service et de l'import passent l'adresse du site.
  static IdentifiantsApi validerIdentifiantsApi(
    IdentifiantsApi identifiants, {
    String? urlBase,
  }) {
    if (urlBase != null &&
        Uri.tryParse(urlBase.trim())?.scheme.toLowerCase() != 'https') {
      throw const ErreurService(messageIdentifiantsSansHttps);
    }
    final propres = IdentifiantsApi(
      nomEnTete: identifiants.nomEnTete.trim(),
      valeur: identifiants.valeur.trim(),
    );
    if (propres.nomEnTete.isEmpty) {
      throw const ErreurService(
        "Identifiants d'API refusés : le nom de l'en-tête est vide "
        '(par exemple « Authorization » ou « X-API-Key »).',
      );
    }
    // Nom d'en-tête contrôlé ici (« token » de la RFC 9110, même règle que
    // le modèle) pour un message clair. La saisie n'est jamais citée : le
    // client a pu coller la clé dans le mauvais champ (relecture 0.7.1).
    if (!_motifNomEnTete.hasMatch(propres.nomEnTete)) {
      throw const ErreurService(
        "Identifiants d'API refusés : le nom de l'en-tête n'est pas un "
        "nom d'en-tête HTTP valide (lettres sans accent, chiffres et tirets, "
        'sans espace ni deux-points).',
      );
    }
    try {
      propres.verifier();
    } on ArgumentError catch (erreur) {
      // Messages du modèle : jamais la valeur.
      throw ErreurService("Identifiants d'API refusés : ${erreur.message}");
    }
    try {
      // Mêmes règles que l'envoi : en-têtes réservés (User-Agent…).
      verifierIdentifiantsApi(propres, urlBase ?? '');
    } on ErreurSource catch (erreur) {
      // Le message de lib/sources ne cite jamais la valeur secrète.
      throw ErreurService('${erreur.message}.');
    }
    return propres;
  }

  /// Description d'une [erreur] survenue sur un chemin qui manipule
  /// [identifiants], sûre pour le journal : seulement son message (jamais
  /// sa cause brute : une `DatabaseException` de sqflite peut citer les
  /// arguments de la requête, donc la valeur), et la valeur masquée si elle
  /// y figure malgré tout. Fonction pure.
  static String descriptionErreurSansSecret(
    Object erreur,
    IdentifiantsApi? identifiants,
  ) {
    final texte = switch (erreur) {
      ErreurService(:final message) => 'ErreurService : $message',
      ErreurSource(:final message) => 'ErreurSource : $message',
      ErreurBaseDeDonnees(:final message) => 'ErreurBaseDeDonnees : $message',
      _ => '${erreur.runtimeType}',
    };
    final valeur = identifiants?.valeur.trim() ?? '';
    return valeur.isEmpty ? texte : texte.replaceAll(valeur, '***');
  }

  /// Identifiants d'API du site [idSource], ou `null` s'il n'en a pas (pour
  /// préremplir le formulaire du site ; l'affichage passe par
  /// `IdentifiantsApi.masquee`). Lecture directe en base, jamais en cache.
  Future<IdentifiantsApi?> chargerIdentifiantsApi(int idSource) =>
      _depotSources.chargerIdentifiantsApi(idSource);

  /// Identifiants d'API de tous les sites qui en ont, par identifiant de
  /// source, lus en une seule requête.
  ///
  /// Sert à la création des adaptateurs de sites (`ServiceBibliotheque`) :
  /// une vérification des mises à jour en crée un par titre et par site, la
  /// lecture est donc gardée [dureeCacheIdentifiantsApi]. Le cache est vidé
  /// par chaque modification faite ici ([enregistrerIdentifiantsApi],
  /// [effacerIdentifiantsApi], [ajouterSite], [supprimerSource]).
  ///
  /// LIMITE : une écriture faite par un autre service (import) n'est vue
  /// qu'après [dureeCacheIdentifiantsApi] au plus.
  Future<Map<int, IdentifiantsApi>> chargerTousIdentifiantsApi() {
    final cache = _cacheIdentifiants;
    final date = _dateCacheIdentifiants;
    final maintenant = _horloge();
    if (cache != null &&
        date != null &&
        !maintenant.isBefore(date) &&
        maintenant.difference(date) < dureeCacheIdentifiantsApi) {
      return cache;
    }
    final lecture = _depotSources.chargerTousIdentifiantsApi();
    _cacheIdentifiants = lecture;
    _dateCacheIdentifiants = maintenant;
    // Une lecture en échec n'est pas gardée : la suivante réessaie.
    lecture.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_cacheIdentifiants, lecture)) _viderCacheIdentifiants();
      },
    );
    return lecture;
  }

  /// Enregistre les identifiants d'API du site [idSource] (remplace les
  /// précédents), après [validerIdentifiantsApi] sur l'adresse du site (un
  /// site en `http://` est refusé).
  ///
  /// Lève une [ErreurService] si le site n'existe pas, si les identifiants
  /// sont refusés ou si l'écriture échoue (rien n'est alors écrit). Ses
  /// messages ne contiennent jamais la valeur et elle n'a pas de cause :
  /// l'erreur de base d'origine (qui pourrait citer les arguments de la
  /// requête) n'est pas transmise. Le journal ne note que le nom de
  /// l'en-tête.
  Future<void> enregistrerIdentifiantsApi(
    int idSource,
    IdentifiantsApi identifiants,
  ) async {
    final Source? source;
    try {
      source = await _depotSources.chargerSource(idSource);
    } on ErreurBaseDeDonnees catch (erreur) {
      throw ErreurService(erreur.message);
    }
    if (source == null) {
      throw ErreurService("Le site n°$idSource n'existe plus.");
    }
    final propres = validerIdentifiantsApi(
      identifiants,
      urlBase: source.urlBase,
    );
    try {
      await _depotSources.enregistrerIdentifiantsApi(idSource, propres);
    } on ArgumentError catch (erreur) {
      // Filet de sécurité : le dépôt revérifie la forme ; son message ne
      // contient jamais la valeur.
      throw ErreurService("Identifiants d'API refusés : ${erreur.message}");
    } on ErreurBaseDeDonnees catch (erreur) {
      // Message seul : la cause sqflite peut citer les arguments (secret).
      throw ErreurService(erreur.message);
    } finally {
      _viderCacheIdentifiants();
    }
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      "Identifiants d'API du site n°$idSource enregistrés (en-tête "
      '« ${propres.nomEnTete} »)',
    );
  }

  /// Efface les identifiants d'API du site [idSource] (le site est ensuite
  /// lu sans eux). Lève une `ErreurBaseDeDonnees` si le site n'existe pas.
  Future<void> effacerIdentifiantsApi(int idSource) async {
    try {
      await _depotSources.enregistrerIdentifiantsApi(idSource, null);
    } finally {
      _viderCacheIdentifiants();
    }
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      "Identifiants d'API du site n°$idSource effacés",
    );
  }

  void _viderCacheIdentifiants() {
    _cacheIdentifiants = null;
    _dateCacheIdentifiants = null;
  }

  /// Types à essayer, dans l'ordre, pour lire un site **non configuré** dont
  /// le détecteur a donné [detecte] (ajout automatique d'un site, ticket
  /// #10). Fonction pure.
  ///
  /// Le détecteur ne rend qu'un type, sans dire si l'indice était fort ou
  /// faible (PLAYBOOK.md section 6, 2 bis : des liens en `/manga/` suffisent
  /// à proposer Madara, alors que beaucoup de sites MangaThemesia ou
  /// génériques en ont aussi, comme mgeko.cc). Quand la lecture du titre
  /// échoue avec le type détecté, on essaie donc les autres types qui
  /// peuvent lire un site WordPress : MangaThemesia, puis générique. Au plus
  /// trois types, donc un nombre borné de requêtes (PLAYBOOK.md section 10).
  ///
  /// LIMITE : sans indicateur de force de l'indice, un site Madara reconnu
  /// à coup sûr (classes `wp-manga`) est lui aussi réessayé avec les autres
  /// types si son titre n'est pas lisible ; quelques requêtes de plus, sans
  /// autre conséquence (rien n'est enregistré tant qu'aucun type ne lit le
  /// titre).
  static List<TypeSource> typesPlausibles(TypeSource detecte) =>
      switch (detecte) {
        TypeSource.madara => const <TypeSource>[
          TypeSource.madara,
          TypeSource.mangaThemesia,
          TypeSource.generique,
        ],
        TypeSource.mangaThemesia => const <TypeSource>[
          TypeSource.mangaThemesia,
          TypeSource.generique,
        ],
        _ => <TypeSource>[detecte],
      };

  /// Types plausibles du site de [url] (voir [typesPlausibles]), **sans
  /// rien enregistrer** : le type du domaine s'il est reconnu (aucune
  /// requête), sinon la détection de [detecteur] sur la page d'accueil (une
  /// requête), comme [ajouterSite].
  ///
  /// Sert à l'ajout automatique d'un site quand le client ajoute un titre
  /// d'un site pas encore configuré : le site n'est enregistré qu'après la
  /// lecture réussie du titre (`ServiceBibliotheque`), jamais avant. Lève
  /// une `ErreurSource` si l'URL est invalide ou si la page d'accueil ne
  /// peut pas être lue (site injoignable, protection anti-robot).
  ///
  /// Statique (avec le détecteur en paramètre) plutôt que méthode
  /// d'instance : les tests de l'interface implémentent toute cette classe,
  /// et une nouvelle méthode d'instance les casserait.
  static Future<List<TypeSource>> detecterTypesPlausibles(
    DetecteurTypeSite detecteur,
    String url,
  ) async {
    final uri = DetecteurTypeSite.validerUrl(url);
    final parDomaine = DetecteurTypeSite.verifierDomaine(uri);
    if (parDomaine != null) return <TypeSource>[parDomaine];
    // Page d'accueil (racine) comme l'écran d'ajout de site : c'est elle qui
    // porte les marqueurs du thème.
    return typesPlausibles(await detecteur.detecter(calculerUrlBase(uri)));
  }

  /// `true` si [uri] désigne une page d'accueil : chemin de moins de deux
  /// segments non vides (`/`, `/fr/`, `/index.php`, `/home`, `/manga/`),
  /// paramètres compris (`/?lang=fr`). Fonction pure.
  ///
  /// Règle du client (relecture C2) : seule une adresse d'au moins deux
  /// segments (`/wiki/Ruri_Dragon`, `/manga/titre/`) désigne une page
  /// précise dont on exige des chapitres ; un accueil, une page de langue ou
  /// un catalogue ne listent pas eux-mêmes de chapitres et étaient refusés à
  /// tort.
  static bool estPageAccueil(Uri uri) =>
      uri.pathSegments.where((segment) => segment.isNotEmpty).length < 2;

  /// Vérification C2 de [ajouterSite] sur la page collée [uri].
  ///
  /// Toute page est récupérée (une requête) : un défi anti-robot, une page
  /// de connexion ou une page construite en JavaScript sont refusés partout
  /// (refus sûrs : l'application ne pourra jamais lire ce site). Une page
  /// précise (voir [estPageAccueil]) doit en plus être lisible (liens de
  /// chapitres ou images). Lève une `ErreurSource` sinon.
  Future<void> _verifierPageCollee(
    Uri uri,
    String? configurationSelecteurs,
  ) async {
    final client = _client;
    if (client == null) return;
    final String html;
    try {
      // Une seule requête : la page n'est lue qu'une fois, sans suivre ses
      // liens (charge des sites, PLAYBOOK.md section 10).
      html = await client.recupererTexte(uri);
    } on ErreurSource catch (erreur) {
      throw erreur.avecContexte(typeDetecte: TypeSource.generique);
    }
    final diagnostic = verifierLisibilite(
      html,
      uri,
      configurationSelecteurs: configurationSelecteurs,
    );
    if (diagnostic.estLisible) return;
    final String raison;
    if (estPageAccueil(uri)) {
      // Accueil : seuls les refus sûrs comptent (l'absence de chapitres y est
      // normale).
      final sure = raisonRefusSur(diagnostic);
      if (sure == null) return;
      raison = sure;
    } else {
      raison = diagnostic.raisons.first;
    }
    throw ErreurSource(
      uri.toString(),
      raison,
      typeDetecte: TypeSource.generique,
      protectionAntiRobot: diagnostic.protectionAntiRobot,
      // Début de la page (déjà nettoyé des données personnelles) pour le
      // rapport d'erreur exportable.
      extraitReponse: extraireDebutReponse(html),
    );
  }

  /// Raison d'un refus sûr du [diagnostic] (défi anti-robot, page de
  /// connexion, page construite en JavaScript), ou `null` s'il n'y en a pas
  /// (page lisible, ou seulement sans chapitre ni image). Fonction pure.
  ///
  /// LIMITE : `DiagnosticLisibilite` ne donne un indicateur que pour le défi
  /// anti-robot ; la connexion et la page en JavaScript sont reconnues à
  /// leur message (`verifierLisibilite`, lib/sources/lisibilite_site.dart).
  /// Si ces messages changent, les tests de `service_ajout_site` échouent
  /// (ils passent par le vrai diagnostic). Un indicateur par refus dans le
  /// diagnostic serait plus solide (demande à `developpeur-sources`).
  static String? raisonRefusSur(DiagnosticLisibilite diagnostic) {
    if (diagnostic.estLisible) return null;
    if (diagnostic.protectionAntiRobot) return diagnostic.raisons.first;
    for (final raison in diagnostic.raisons) {
      if (raison.contains('demande une connexion') ||
          raison.contains('construite par des scripts')) {
        return raison;
      }
    }
    return null;
  }

  /// Motif du refus du type [type] pour le site d'adresse [urlBase], ou
  /// `null` s'il est cohérent. Fonction pure.
  ///
  /// Les sites reconnus par leur domaine (MangaDex, Scan-Manga, WEBTOON) ne
  /// sont lus que par leur adaptateur dédié : leur type ne peut pas changer,
  /// et ces types ne peuvent pas être donnés à un autre site (l'adaptateur
  /// n'y comprendrait rien). Les types Madara, MangaThemesia et générique
  /// sont libres pour tout autre site : le détecteur peut se tromper, et le
  /// client corrige.
  static String? erreurTypeSite(String urlBase, TypeSource type) {
    final uri = Uri.tryParse(urlBase.trim());
    final parDomaine = uri == null
        ? null
        : DetecteurTypeSite.verifierDomaine(uri);
    if (parDomaine != null && type != parDomaine) {
      return "Ce site est lu par son adaptateur dédié "
          "(${ServiceBibliotheque.nomTypeSource(parDomaine)}) : son type ne "
          'peut pas être changé.';
    }
    if (parDomaine == null &&
        ServiceBibliotheque.estTypeAAdaptateurParDomaine(type)) {
      return 'Le type ${ServiceBibliotheque.nomTypeSource(type)} est réservé '
          'au site officiel ; choisissez WordPress Madara, WordPress '
          'MangaThemesia ou générique.';
    }
    return null;
  }

  /// Modifie une source existante (nom, langues, type, activation, réglages
  /// d'un site générique).
  ///
  /// **Changement de type** (tâche X5) : accepté s'il est cohérent
  /// ([erreurTypeSite], sinon [ErreurService] et rien n'est écrit). Le type
  /// n'est vérifié que s'il change : un site enregistré avant cette règle
  /// peut toujours être renommé. L'adaptateur suit le nouveau type dès la
  /// lecture suivante (il est recréé à chaque lecture). Quitter le type
  /// générique **efface** ses réglages avancés (sélecteurs CSS), qui ne
  /// servent qu'à lui. Les adresses des titres et chapitres déjà
  /// enregistrés ne changent pas : la prochaine actualisation les relit
  /// avec le nouvel adaptateur.
  ///
  /// Les langues sont des codes ISO 639-1 séparés par des virgules, par ordre
  /// de préférence (« fr,en ») ; elles sont mises en minuscules et les
  /// espaces retirés. L'URL de base ne change pas.
  ///
  /// Réglages (`Source.configurationSelecteurs`, V2) : nettoyés par
  /// [normaliserReglagesGeneriques] (valeurs vides retirées) ; des réglages
  /// vides **effacent** ceux du site (retour aux heuristiques). Des réglages
  /// modifiés sont vérifiés avant tout enregistrement : une [ErreurService]
  /// nomme le champ fautif et rien n'est écrit. Des réglages inchangés ne
  /// sont pas revérifiés, pour qu'un site enregistré avant cette
  /// vérification puisse toujours être renommé.
  Future<Source> modifierSource(Source source) async {
    final langues = source.langueParDefaut
        .split(',')
        .map((code) => code.trim().toLowerCase())
        .where((code) => code.isNotEmpty)
        .join(',');
    final brut = source.configurationSelecteurs;
    final id = source.id;
    final ancienne = id == null ? null : await _depotSources.chargerSource(id);
    if (ancienne == null || ancienne.typeSource != source.typeSource) {
      final refus = erreurTypeSite(
        ancienne?.urlBase ?? source.urlBase,
        source.typeSource,
      );
      if (refus != null) throw ErreurService(refus);
    }
    final avant = ancienne?.configurationSelecteurs;
    final String? reglages;
    if (source.typeSource != TypeSource.generique) {
      // Réglages propres au type générique : inutiles (et trompeurs dans le
      // formulaire) pour un autre type.
      reglages = null;
    } else if (brut != null && brut == avant) {
      reglages = brut;
    } else {
      reglages = normaliserReglagesGeneriques(brut);
    }
    final enregistree = await _depotSources.enregistrerSource(
      source.copierAvec(
        nom: source.nom.trim(),
        langueParDefaut: langues,
        configurationSelecteurs: reglages,
        effacerConfigurationSelecteurs: reglages == null,
      ),
    );
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      'Site n°${enregistree.id} modifié (type ${enregistree.typeSource.name}, '
      '${enregistree.estActive ? 'actif' : 'inactif'})',
    );
    return enregistree;
  }

  // ------------------------------------------- Réglages d'un site générique

  /// Clés des réglages d'un site générique, dans l'ordre du formulaire
  /// (celles que lit l'adaptateur générique : `ConfigurationGenerique.cles`).
  /// L'interface s'en sert au lieu d'en garder une copie.
  static const List<String> clesReglagesGeneriques =
      ConfigurationGenerique.cles;

  /// Clé du seul réglage qui est une expression régulière (les autres sont
  /// des sélecteurs CSS).
  static const String cleMotifNumeroChapitre = 'motifNumeroChapitre';

  /// Libellé français de chaque réglage, par clé (formulaire et messages
  /// d'erreur).
  static const Map<String, String> libellesReglagesGeneriques =
      ConfigurationGenerique.libelles;

  /// Libellé français du réglage [cle] (la clé elle-même si elle est
  /// inconnue).
  static String libelleReglageGenerique(String cle) =>
      libellesReglagesGeneriques[cle] ?? cle;

  /// JSON des réglages [reglages] (par clé de [clesReglagesGeneriques],
  /// valeurs vides retirées, clés inconnues ignorées), ou `null` si aucun
  /// n'est renseigné. Ne vérifie rien : voir [normaliserReglagesGeneriques].
  static String? reglagesGeneriquesVersJson(Map<String, String> reglages) {
    final remplis = <String, String>{
      for (final cle in clesReglagesGeneriques)
        if ((reglages[cle] ?? '').trim().isNotEmpty) cle: reglages[cle]!.trim(),
    };
    return remplis.isEmpty ? null : jsonEncode(remplis);
  }

  /// Réglages enregistrés [json] par clé (pour préremplir le formulaire) ;
  /// vide si [json] est vide ou illisible.
  static Map<String, String> reglagesGeneriquesDepuisJson(String? json) {
    final texte = json?.trim() ?? '';
    if (texte.isEmpty) return const <String, String>{};
    try {
      final valeur = jsonDecode(texte);
      if (valeur is! Map<String, Object?>) return const <String, String>{};
      return <String, String>{
        for (final cle in clesReglagesGeneriques)
          if (valeur[cle] case final String texteReglage
              when texteReglage.trim().isNotEmpty)
            cle: texteReglage.trim(),
      };
    } on FormatException {
      return const <String, String>{};
    }
  }

  /// Motif court (en français, sans préfixe) du refus de la valeur
  /// [valeur] pour le réglage [cle], ou `null` si elle est acceptée ou vide
  /// (un réglage vide revient à l'heuristique). Fonction pure, pour afficher
  /// l'erreur sous le champ du formulaire.
  ///
  /// - [cleMotifNumeroChapitre] : « expression régulière invalide » ;
  /// - autre clé (sélecteur CSS) : motif de
  ///   `ConfigurationGenerique.erreurSelecteur`, même parseur que la lecture
  ///   du site (« syntaxe CSS invalide », « non pris en charge par
  ///   l'application ») ; LIMITE : ce parseur est tolérant (voir sa
  ///   documentation).
  static String? erreurReglageGenerique(String cle, String valeur) {
    final propre = valeur.trim();
    if (propre.isEmpty) return null;
    if (cle == cleMotifNumeroChapitre) {
      try {
        RegExp(propre);
        return null;
      } on FormatException {
        return 'expression régulière invalide';
      }
    }
    return ConfigurationGenerique.erreurSelecteur(propre);
  }

  /// Vérifie et nettoie des réglages de site générique (JSON de
  /// `Source.configurationSelecteurs`). Fonction pure.
  ///
  /// Renvoie le JSON nettoyé (valeurs vides et clés inconnues retirées,
  /// ordre de [clesReglagesGeneriques]), ou `null` si [json] est vide ou ne
  /// contient aucun réglage. Lève une [ErreurService] qui nomme le champ
  /// fautif (« Numéro de chapitre (expression régulière) : … ») si le JSON
  /// est illisible, si une valeur n'est pas un texte ou si le motif n'est
  /// pas une expression régulière valide. La lecture finale passe par
  /// `ConfigurationGenerique.depuisJson`, celle de l'adaptateur générique.
  ///
  /// Les sélecteurs CSS sont vérifiés par `ConfigurationGenerique.depuisJson`
  /// (même parseur que la lecture du site) : un sélecteur refusé lève une
  /// [ErreurService] qui nomme le réglage. LIMITE : le parseur est tolérant
  /// (voir `ConfigurationGenerique.erreurSelecteur`).
  static String? normaliserReglagesGeneriques(String? json) {
    final texte = json?.trim() ?? '';
    if (texte.isEmpty) return null;
    final Object? valeur;
    try {
      valeur = jsonDecode(texte);
    } on FormatException catch (erreur) {
      throw ErreurService(
        'Les réglages avancés de ce site sont illisibles (JSON invalide).',
        cause: erreur,
      );
    }
    if (valeur is! Map<String, Object?>) {
      throw const ErreurService(
        'Les réglages avancés de ce site sont illisibles (objet JSON '
        'attendu).',
      );
    }
    final remplis = <String, String>{};
    for (final cle in clesReglagesGeneriques) {
      final brut = valeur[cle];
      if (brut == null) continue;
      if (brut is! String) {
        throw ErreurService(
          '${libelleReglageGenerique(cle)} : un texte est attendu.',
        );
      }
      final propre = brut.trim();
      if (propre.isEmpty) continue;
      final refus = erreurReglageGenerique(cle, propre);
      if (refus != null) {
        throw ErreurService(
          '${libelleReglageGenerique(cle)} : « $propre » refusé ($refus).',
        );
      }
      remplis[cle] = propre;
    }
    if (remplis.isEmpty) return null;
    final resultat = jsonEncode(remplis);
    // Même lecture que l'adaptateur générique : ce qui est enregistré ici
    // sera lisible par lui (filet de sécurité si ses règles évoluent).
    try {
      ConfigurationGenerique.depuisJson(resultat);
    } on ErreurSource catch (erreur) {
      throw ErreurService(
        'Les réglages avancés de ce site sont refusés : ${erreur.message}.',
        cause: erreur,
      );
    }
    return resultat;
  }

  /// Supprime une source. Refusé (ErreurBaseDeDonnees) tant qu'elle a des
  /// titres, pour ne jamais effacer une partie de la bibliothèque.
  Future<void> supprimerSource(int idSource) async {
    await _depotSources.supprimerSource(idSource);
    // Ses identifiants d'API disparaissent avec la ligne.
    _viderCacheIdentifiants();
    Journal.actuel.info(
      CategorieJournal.bibliotheque,
      'Site n°$idSource supprimé',
    );
  }

  /// Renvoie la source configurée qui correspond à l'hôte de [url], ou `null`.
  ///
  /// La comparaison se fait sur [proposerNom] (préfixes `www.` et `m.`
  /// retirés) : une source `https://www.webtoons.com` reconnaît aussi
  /// `https://m.webtoons.com/…`, et `https://mangadex.org` reconnaît
  /// `https://www.mangadex.org/title/…`. Le schéma et le port sont ignorés.
  ///
  /// Lève une `ErreurSource` si [url] est invalide.
  Future<Source?> trouverSourcePourUrl(String url) async {
    final uri = DetecteurTypeSite.validerUrl(url);
    final hote = proposerNom(uri);
    final sources = await _depotSources.chargerSources();
    for (final source in sources) {
      final uriSource = Uri.tryParse(source.urlBase);
      if (uriSource != null && proposerNom(uriSource) == hote) {
        return source;
      }
    }
    return null;
  }
}
