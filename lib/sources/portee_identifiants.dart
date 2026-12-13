/// Portée des identifiants d'API d'un site : adresses qui reçoivent l'en-tête
/// secret fourni par le client (clé API, jeton...), et seulement elles.
library;

import '../modeles/identifiants_api.dart';
import 'constantes_sources.dart';
import 'erreur_source.dart';

/// Noms d'en-têtes (en minuscules) que des identifiants d'API ne peuvent pas
/// porter : ils sont gérés par [ClientHttpPoli] ou par le protocole.
///
/// `user-agent` surtout : le User-Agent honnête de l'application est exigé
/// par MangaDex et un autre déclenche les pages anti-robot (journal des
/// erreurs, E10). `referer`, `content-type`, `content-length`, `host`,
/// `connection` et `transfer-encoding` fausseraient la requête elle-même.
const Set<String> enTetesReservesIdentifiants = <String>{
  'user-agent',
  'referer',
  'content-type',
  'content-length',
  'host',
  'connection',
  'transfer-encoding',
};

/// Adresses auxquelles des identifiants d'API sont envoyés.
///
/// Règle : l'en-tête n'est envoyé qu'aux [hotes] listés (hôte exact) et aux
/// [domaines] listés ou à l'un de leurs sous-domaines, **jamais** ailleurs
/// (CDN d'images tiers, sites externes, redirection vers un autre domaine).
/// Une adresse en `http://` ne le reçoit jamais : le secret ne circule
/// jamais en clair sur le réseau (pas d'option pour l'autoriser).
class PorteeIdentifiants {
  /// Crée une portée ; les noms sont comparés sans tenir compte de la casse
  /// ni d'un point final (« site.com. »).
  PorteeIdentifiants({
    Set<String> hotes = const <String>{},
    Set<String> domaines = const <String>{},
  }) : hotes = Set<String>.unmodifiable(hotes.map(_normaliserHote)),
       domaines = Set<String>.unmodifiable(domaines.map(_normaliserHote));

  /// Portée d'un site enregistré à l'adresse [urlBase] : son hôte, débarrassé
  /// d'un éventuel « www. », et tous ses sous-domaines (`api.`, `www.`...).
  ///
  /// Une adresse en `http://` du même domaine n'est pas couverte non plus
  /// (rétrogradation) : voir [couvre].
  ///
  /// LIMITE : on ne remonte pas au « domaine enregistrable » (eTLD+1), qui
  /// demanderait la liste publique des suffixes (nouveau paquet) : un site
  /// enregistré sous `lecture.site.com` ne couvre pas `api.site.com`. C'est
  /// le choix prudent (jamais de secret vers un voisin de `co.uk`...).
  ///
  /// Lève une [ErreurSource] si [urlBase] n'est pas une adresse http(s) avec
  /// un hôte, ou si elle est en `http://` : des identifiants envoyés à un
  /// site sans chiffrement pourraient être lus sur le réseau (Wi-Fi public,
  /// fournisseur d'accès...). Le message ne cite jamais la valeur.
  factory PorteeIdentifiants.depuisUrlBase(String urlBase) {
    final uri = Uri.tryParse(urlBase.trim());
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw ErreurSource(
        urlBase,
        "Adresse du site invalide : impossible de limiter l'envoi des "
        "identifiants d'API à son domaine",
      );
    }
    if (uri.scheme != 'https') {
      throw ErreurSource(
        urlBase,
        "Identifiants d'API refusés : le site n'est pas en https://, la clé "
        "circulerait en clair sur le réseau. Enregistrez le site avec une "
        'adresse en https:// ou retirez ses identifiants',
      );
    }
    var hote = _normaliserHote(uri.host);
    if (hote.startsWith('www.') && hote.length > 4) {
      hote = hote.substring(4);
    }
    return PorteeIdentifiants(domaines: <String>{hote});
  }

  /// Portée de MangaDex : l'API seulement (`api.mangadex.org`).
  ///
  /// La lecture publique de MangaDex ne demande aucune clé ; si le client en
  /// fournit une, elle ne sert qu'à l'API. Les couvertures
  /// (`uploads.mangadex.org`), les nœuds d'images MangaDex@Home
  /// (`*.mangadex.network`) et le signalement (`api.mangadex.network`) ne la
  /// reçoivent pas : la documentation ne dit pas qu'ils l'acceptent, et un
  /// nœud MangaDex@Home est un serveur tenu par un bénévole.
  ///
  /// LIMITE : pas de flux OAuth (« personal client » MangaDex : jeton obtenu
  /// puis rafraîchi) ; seul un en-tête fixe fourni par le client est envoyé.
  /// À prévoir plus tard, après lecture de la documentation officielle.
  factory PorteeIdentifiants.mangaDex() {
    return PorteeIdentifiants(hotes: <String>{'api.$domaineMangaDex'});
  }

  /// Hôtes exacts couverts (minuscules, sans point final).
  final Set<String> hotes;

  /// Domaines couverts avec tous leurs sous-domaines (minuscules, sans point
  /// final).
  final Set<String> domaines;

  /// Indique si [uri] doit recevoir les identifiants : adresse en `https://`
  /// (jamais en clair) dont l'hôte est dans [hotes] ou sous [domaines].
  bool couvre(Uri uri) {
    if (uri.scheme != 'https') {
      return false;
    }
    if (uri.host.isEmpty) {
      return false;
    }
    final hote = _normaliserHote(uri.host);
    if (hotes.contains(hote)) {
      return true;
    }
    for (final domaine in domaines) {
      if (hote == domaine || hote.endsWith('.$domaine')) {
        return true;
      }
    }
    return false;
  }

  static String _normaliserHote(String hote) {
    var h = hote.trim().toLowerCase();
    if (h.endsWith('.')) {
      h = h.substring(0, h.length - 1);
    }
    return h;
  }

  @override
  String toString() =>
      'PorteeIdentifiants(hotes: $hotes, domaines: $domaines, https seul)';
}

/// Vérifie que [identifiants] peuvent être envoyés par [ClientHttpPoli] :
/// forme valide (`IdentifiantsApi.verifier`) et nom d'en-tête qui n'est pas
/// réservé ([enTetesReservesIdentifiants], User-Agent surtout).
///
/// Lève une [ErreurSource] pour [url] sinon ; son message et sa cause ne
/// contiennent jamais la valeur secrète.
void verifierIdentifiantsApi(IdentifiantsApi identifiants, String url) {
  try {
    identifiants.verifier();
  } on ArgumentError catch (erreur) {
    // `verifier` garantit que ses messages ne citent jamais la valeur.
    throw ErreurSource(
      url,
      "Identifiants d'API invalides : ${erreur.message}",
      cause: erreur,
    );
  }
  if (enTetesReservesIdentifiants.contains(
    identifiants.nomEnTete.toLowerCase(),
  )) {
    throw ErreurSource(
      url,
      "Identifiants d'API invalides : l'en-tête « ${identifiants.nomEnTete} » "
      "est géré par l'application et ne peut pas être remplacé",
    );
  }
}
