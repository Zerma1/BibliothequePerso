/// « Voir les nouveautés » : après une mise à jour de l'application, l'écran
/// d'accueil le propose **une seule fois** (demande du client). Ce service
/// mémorise la dernière version dont les nouveautés ont été vues et décide
/// s'il faut les proposer.
library;

import '../donnees/depot_parametres.dart';
import '../modeles/journal.dart';
import 'service_mise_a_jour_application.dart';

/// Mémoire de la dernière version dont les nouveautés ont été vues, et règle
/// qui décide de proposer « Voir les nouveautés ».
///
/// Usage prévu au démarrage (écran d'accueil) :
/// 1. `final proposer = await service.verifierNouveautesAuDemarrage(versionApplication);`
/// 2. si `proposer`, afficher « Voir les nouveautés » puis appeler
///    [enregistrerDerniereVersionVue] dès que la proposition est montrée
///    (le client l'ouvre ou l'ignore : elle n'est proposée qu'une fois).
class ServiceNouveautes {
  /// Crée le service.
  const ServiceNouveautes(this._depot);

  final DepotParametres _depot;

  /// Clé : dernière version (`X.Y.Z` ou `X.Y.Z-test`, texte tel que
  /// l'application l'affiche) dont les nouveautés ont été vues ou proposées.
  // Clé et méthodes ici plutôt que dans `ServiceParametres` : ce dernier est
  // implémenté par de faux services dans les tests de l'interface, qui
  // devraient tous suivre (même choix que `ServiceJournal` et
  // `ServiceMiseAJourApplication`). La table `parametres` étant une table
  // clé/valeur générique, aucune migration n'est nécessaire.
  static const String cleDerniereVersionVue =
      'application.nouveautes.derniere_version_vue';

  /// Longueur maximale du texte enregistré : une version fait une vingtaine
  /// de caractères ; au-delà, c'est une valeur abîmée.
  static const int longueurMaximaleVersion = 64;

  // ------------------------------------------------------- Règle pure

  /// `true` s'il faut proposer « Voir les nouveautés » (fonction pure).
  ///
  /// - [derniereVersionVue] `null` (installation neuve, ou première version
  ///   qui mémorise ce choix) : **non** — un nouvel utilisateur n'a rien de
  ///   « nouveau » à découvrir. L'appelant enregistre alors
  ///   [versionInstallee] (voir [verifierNouveautesAuDemarrage]) pour que
  ///   la prochaine mise à jour soit proposée.
  /// - [versionInstallee] plus récente que [derniereVersionVue] : **oui**.
  /// - égale ou plus ancienne (retour à une version précédente) : **non**.
  ///
  /// Comparaison numérique `X.Y.Z` (`0.10.0` > `0.9.9`) ; les suffixes
  /// `-test` et `+N` et un `v` initial sont ignorés (`0.5.0-test` vaut
  /// `0.5.0`). Une version illisible (d'un côté ou de l'autre) donne
  /// **non** : mieux vaut ne rien proposer que proposer à tort à chaque
  /// démarrage.
  static bool doitProposerNouveautes({
    required String versionInstallee,
    required String? derniereVersionVue,
  }) {
    if (derniereVersionVue == null) return false;
    final installee = ServiceMiseAJourApplication.lireVersion(versionInstallee);
    final vue = ServiceMiseAJourApplication.lireVersion(derniereVersionVue);
    if (installee == null || vue == null) return false;
    return installee.compareTo(vue) > 0;
  }

  // ---------------------------------------------------------- Stockage

  /// Dernière version dont les nouveautés ont été vues, ou `null` si aucune
  /// n'est enregistrée (installation neuve). Une erreur de la base est
  /// journalisée et vaut `null` : l'accueil ne doit jamais planter pour ça.
  Future<String?> chargerDerniereVersionVue() async {
    try {
      final texte = (await _depot.chargerTexte(cleDerniereVersionVue))?.trim();
      return texte == null || texte.isEmpty ? null : texte;
    } catch (erreur, pile) {
      Journal.actuel.avertissement(
        CategorieJournal.parametres,
        'Nouveautés : lecture de la dernière version vue impossible',
        erreur: erreur,
        pile: pile,
      );
      return null;
    }
  }

  /// Enregistre [version] comme dernière version dont les nouveautés ont été
  /// vues. Une version illisible (pas de `X.Y.Z` reconnaissable) ou trop
  /// longue est ignorée ; une erreur de la base est journalisée, jamais
  /// levée (au pire, la proposition revient au prochain démarrage).
  Future<void> enregistrerDerniereVersionVue(String version) async {
    final propre = version.trim();
    if (propre.length > longueurMaximaleVersion ||
        ServiceMiseAJourApplication.lireVersion(propre) == null) {
      Journal.actuel.avertissement(
        CategorieJournal.parametres,
        'Nouveautés : version illisible non enregistrée',
      );
      return;
    }
    try {
      await _depot.enregistrerTexte(cleDerniereVersionVue, propre);
      Journal.actuel.info(
        CategorieJournal.parametres,
        'Nouveautés : version $propre vue',
      );
    } catch (erreur, pile) {
      Journal.actuel.avertissement(
        CategorieJournal.parametres,
        'Nouveautés : enregistrement de la dernière version vue impossible',
        erreur: erreur,
        pile: pile,
      );
    }
  }

  /// À appeler au démarrage : `true` s'il faut proposer « Voir les
  /// nouveautés » pour [versionInstallee] (règle de
  /// [doitProposerNouveautes]).
  ///
  /// Si rien n'est encore enregistré (installation neuve) ou si la valeur
  /// enregistrée est illisible, enregistre [versionInstallee] et renvoie
  /// `false`. Ne marque **pas** la version comme vue quand la réponse est
  /// `true` : l'appelant appelle [enregistrerDerniereVersionVue] une fois la
  /// proposition affichée. Ne lève jamais d'exception.
  Future<bool> verifierNouveautesAuDemarrage(String versionInstallee) async {
    final derniere = await chargerDerniereVersionVue();
    // Valeur abîmée : on repart de la version installée plutôt que de
    // proposer (ou de taire) les nouveautés à chaque démarrage.
    if (derniere == null ||
        ServiceMiseAJourApplication.lireVersion(derniere) == null) {
      await enregistrerDerniereVersionVue(versionInstallee);
      return false;
    }
    return doitProposerNouveautes(
      versionInstallee: versionInstallee,
      derniereVersionVue: derniere,
    );
  }
}
