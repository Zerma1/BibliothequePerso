/// Fabrique des adaptateurs de sites (PLAYBOOK.md section 6).
library;

import '../modeles/identifiants_api.dart';
import '../modeles/source.dart';
import 'client_http_poli.dart';
import 'erreur_source.dart';
import 'portee_identifiants.dart';
import 'source_generique.dart';
import 'source_madara.dart';
import 'source_mangadex.dart';
import 'source_mangathemesia.dart';
import 'source_scan_manga.dart';
import 'source_site.dart';
import 'source_webtoons.dart';

/// Crée l'adaptateur [SourceSite] qui correspond au type d'une [Source].
///
/// Pour ajouter un thème, on crée une nouvelle classe qui implémente
/// [SourceSite] et on l'ajoute ici, sans modifier les adaptateurs existants.
class FabriqueSources {
  /// Crée la fabrique ; tous les adaptateurs partagent [_client], donc ses
  /// délais par domaine.
  const FabriqueSources(this._client);

  final ClientHttpPoli _client;

  /// Renvoie l'adaptateur de [source].
  ///
  /// [niveauxContenuRecherche] : niveaux de contenu acceptés par la recherche
  /// (valeurs de `niveauxContenu`, lib/modeles/constantes.dart) ; `null`
  /// garde le défaut du site (MangaDex : tout sauf `pornographic`). Ignoré
  /// par les sites qui n'ont pas cette notion.
  ///
  /// [identifiantsApi] : en-tête fourni par le client (clé API, jeton...),
  /// envoyé sur **toutes** les requêtes de l'adaptateur vers le domaine du
  /// site (hôte de `Source.urlBase` sans « www. », et ses sous-domaines) et
  /// jamais ailleurs (CDN d'images tiers, sites externes) ; pour MangaDex,
  /// vers `api.mangadex.org` seulement ([PorteeIdentifiants.mangaDex]).
  /// `null` : aucune requête n'en porte.
  ///
  /// Lève une [ErreurSource] si les réglages d'un site générique
  /// (`Source.configurationSelecteurs`) sont illisibles, ou si
  /// [identifiantsApi] est invalide (nom d'en-tête réservé comme
  /// User-Agent, valeur vide...) ; le message ne cite jamais la valeur.
  SourceSite creer(
    Source source, {
    List<String>? niveauxContenuRecherche,
    IdentifiantsApi? identifiantsApi,
  }) {
    final client = _clientPour(source, identifiantsApi);
    switch (source.typeSource) {
      case TypeSource.mangaDex:
        // Les langues de la source (« fr,en », par ordre de préférence)
        // filtrent les chapitres demandés à l'API : sans filtre, un titre très
        // traduit peut dépasser le plafond de 10 000 résultats de MangaDex.
        // Les variantes régionales (pt-br, es-la, zh-hk) sont incluses : un
        // client qui lit en « pt » veut aussi les traductions brésiliennes.
        // Valeur vide = toutes les langues.
        final preferees = SourceMangaDex.languesIsoDepuisPreference(
          source.langueParDefaut,
        );
        return SourceMangaDex(
          client,
          languesChapitres: SourceMangaDex.languesDepuisPreference(
            source.langueParDefaut,
          ),
          // Le même ordre choisit la langue du résumé ; sans préférence, on
          // garde le défaut de l'adaptateur (fr puis en).
          languesPreferees: preferees.isEmpty
              ? const <String>['fr', 'en']
              : preferees,
          niveauxContenuRecherche: niveauxContenuRecherche,
        );
      case TypeSource.scanManga:
        // Site francophone : chapitres en « fr » sauf suffixe contraire dans
        // leur adresse ; pas de filtre de langue ni de niveau de contenu.
        return SourceScanManga(client);
      case TypeSource.webtoons:
        // Langue des épisodes lue dans l'adresse du titre (/fr/, /en/…) :
        // aucun filtre de langue ni de niveau de contenu.
        return SourceWebtoons(client);
      case TypeSource.madara:
        // Langue des chapitres lue dans la page (`<html lang>`) ; les langues
        // de la source ne servent que de repli.
        return SourceMadara(
          client,
          urlBase: source.urlBase,
          languesPreferees: source.langueParDefaut,
        );
      case TypeSource.mangaThemesia:
        return SourceMangaThemesia(
          client,
          urlBase: source.urlBase,
          languesPreferees: source.langueParDefaut,
        );
      case TypeSource.generique:
        // Sélecteurs CSS réglés par le client (JSON), sinon heuristiques
        // des sites à liens explicites. Des réglages illisibles lèvent une
        // ErreurSource dès maintenant, avant toute requête.
        return SourceGenerique(
          client,
          urlBase: source.urlBase,
          configuration: ConfigurationGenerique.depuisJson(
            source.configurationSelecteurs,
            url: source.urlBase,
          ),
          languesPreferees: source.langueParDefaut,
        );
    }
  }

  /// Client à donner à l'adaptateur de [source] : le client partagé, ou une
  /// vue qui ajoute [identifiantsApi] aux requêtes vers le domaine du site
  /// (mêmes créneaux de politesse que le client partagé).
  ClientHttpPoli _clientPour(Source source, IdentifiantsApi? identifiantsApi) {
    if (identifiantsApi == null) {
      return _client;
    }
    // Erreur rattachée à l'adresse du site plutôt qu'au mot « identifiants ».
    verifierIdentifiantsApi(identifiantsApi, source.urlBase);
    // Toujours calculée, même pour MangaDex : elle refuse (ErreurSource) un
    // site enregistré en http://, où la clé circulerait en clair.
    final porteeSite = PorteeIdentifiants.depuisUrlBase(source.urlBase);
    final portee = source.typeSource == TypeSource.mangaDex
        // L'adaptateur MangaDex lit l'API (api.mangadex.org) et non le site
        // enregistré (mangadex.org) : seule l'API reçoit l'en-tête.
        ? PorteeIdentifiants.mangaDex()
        : porteeSite;
    return _client.avecIdentifiants(identifiantsApi, portee);
  }
}
