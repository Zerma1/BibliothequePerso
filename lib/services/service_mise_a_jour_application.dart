/// Mise à jour automatique de l'application (version 0.4.0).
///
/// Demande du client : une fois par jour, vérifier la dernière version
/// publiée depuis `main` (release GitHub `vX.Y.Z`) et proposer de se mettre à
/// jour toute seule. Le réseau est assuré par [ClientMiseAJourGithub] ; ce
/// service décide **quand** vérifier, **quoi** proposer, où télécharger et
/// comment lancer l'installateur.
///
/// Installateur (en-tête de `installateur/bibliotheque_perso.iss`) :
/// `/ACTION=METTREAJOUR` choisit la mise à jour sans question ; `/SILENT`
/// (Inno Setup) n'affiche que la fenêtre de progression. Les deux vont
/// ensemble : `WizardSilent` vaut vrai avec `/SILENT` comme avec
/// `/VERYSILENT`, donc l'application ouverte est arrêtée sans question
/// (`FermerApplication(..., not WizardSilent)`) et installation.json est
/// gardé tel quel.
///
/// Version 0.5.5 (ticket #3) : réglage « Recevoir aussi les versions de
/// test » (pré-versions GitHub) et, sous Android, installation directe de
/// l'APK vérifié par l'installateur d'Android ([installerApk]).
library;

// Les paramètres nommés ne peuvent pas être privés en Dart : on garde des
// champs privés initialisés dans la liste d'initialisation.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:io';

import 'package:path_provider/path_provider.dart' show getTemporaryDirectory;

import '../donnees/depot_parametres.dart';
import '../modeles/journal.dart';
import '../sources/client_mise_a_jour_github.dart';
import '../sources/constantes_sources.dart';
import '../sources/empreinte_sha256.dart';
import '../sources/erreur_source.dart';
import '../sources/limite_github.dart';
import 'canal_installation_apk.dart';
import 'erreur_service.dart';

export '../sources/client_mise_a_jour_github.dart'
    show
        ProgressionTelechargement,
        ReleaseApplication,
        VersionApplication,
        FichierRelease;
export 'canal_installation_apk.dart'
    show CanalInstallationApk, ErreurInstallationApk;

/// Lance un programme **détaché** (il survit à la fermeture de
/// l'application) ; remplaçable dans les tests pour ne rien lancer.
typedef LanceurProcessus = Future<void> Function(
  String executable,
  List<String> arguments,
);

/// Raison pour laquelle aucune vérification n'a été faite.
enum RaisonNonVerification {
  /// Le client a désactivé « Vérifier les mises à jour ».
  desactivee,

  /// Une vérification a eu lieu il y a moins de
  /// [ServiceMiseAJourApplication.intervalleVerification].
  tropRecente,

  /// La dernière tentative a échoué il y a moins de
  /// [ServiceMiseAJourApplication.intervalleApresEchec].
  echecRecent,
}

/// Résultat de [ServiceMiseAJourApplication.verifier] (jamais une
/// exception).
sealed class ResultatVerificationMiseAJour {
  const ResultatVerificationMiseAJour();
}

/// Rien n'a été demandé à GitHub (voir [raison]).
class VerificationNonFaite extends ResultatVerificationMiseAJour {
  /// Crée le résultat.
  const VerificationNonFaite(this.raison);

  /// Pourquoi rien n'a été vérifié.
  final RaisonNonVerification raison;
}

/// L'application est à jour (ou le dépôt n'a encore aucune release).
class ApplicationAJour extends ResultatVerificationMiseAJour {
  /// Crée le résultat.
  const ApplicationAJour({this.derniereVersion});

  /// Dernière version publiée, ou `null` si le dépôt n'a aucune release.
  final VersionApplication? derniereVersion;
}

/// Une version plus récente que celle de l'application est publiée.
class NouvelleVersionDisponible extends ResultatVerificationMiseAJour {
  /// Crée le résultat.
  ///
  /// [estTelechargeable] : calculé par le service selon la plateforme ; à
  /// défaut, déduit de [release] pour la plateforme courante (APK et son
  /// empreinte sous Android, installateur et son empreinte ailleurs).
  NouvelleVersionDisponible(
    this.release, {
    this.estIgnoree = false,
    bool? estTelechargeable,
  }) : estTelechargeable =
           estTelechargeable ??
           (Platform.isAndroid
               ? release.estTelechargeableAndroid
               : release.estTelechargeable);

  /// Release publiée (notes, page, installateur).
  final ReleaseApplication release;

  /// `true` si le client a choisi « Ignorer cette version » pour cette
  /// version : seule une vérification **forcée** la renvoie alors
  /// (l'interface peut l'afficher avec la mention « ignorée ») ; une
  /// vérification automatique renvoie [ApplicationAJour].
  final bool estIgnoree;

  /// `true` si le fichier de cette plateforme et son empreinte sont joints
  /// (Windows et Linux : installateur `.exe` ; Android : APK) : le
  /// téléchargement peut être proposé. Sinon, seul le lien vers
  /// [ReleaseApplication.urlPage] est utilisable.
  final bool estTelechargeable;

  /// `true` si la version proposée est une version de test (pré-version
  /// GitHub, ou ancienne étiquette `vX.Y.Z-test`) : l'interface l'affiche
  /// comme « version de test ». Possible seulement si le client a activé
  /// « Recevoir aussi les versions de test ».
  bool get estVersionDeTest => release.preVersion || release.estEtiquetteTest;
}

/// La vérification a échoué ; [message] est lisible tel quel.
class EchecVerificationMiseAJour extends ResultatVerificationMiseAJour {
  /// Crée le résultat.
  const EchecVerificationMiseAJour(this.message, {this.heureReprise});

  /// Explication en français, affichable telle quelle.
  final String message;

  /// Heure (UTC) où GitHub accepte de nouveau les requêtes, si sa limite est
  /// atteinte.
  final DateTime? heureReprise;
}

/// Résultat de [ServiceMiseAJourApplication.lancerInstallation] (jamais une
/// exception).
class ResultatLancementInstallation {
  /// Crée le résultat.
  const ResultatLancementInstallation({
    this.lance = false,
    this.urlPage,
    this.messageErreur,
  });

  /// `true` si l'installateur est lancé : l'interface ferme l'application
  /// (l'installateur l'arrêterait de toute façon).
  final bool lance;

  /// Plateforme sans installation automatique (Android, Linux) : page de la
  /// release à ouvrir dans le navigateur.
  final Uri? urlPage;

  /// Message lisible si le lancement a échoué, sinon `null`.
  final String? messageErreur;
}

/// Résultat de [ServiceMiseAJourApplication.installerApk] (Android ; jamais
/// une exception).
sealed class ResultatInstallationApk {
  const ResultatInstallationApk();
}

/// L'installateur d'Android est ouvert sur l'APK vérifié : le client
/// confirme lui-même. L'application ne doit **pas** se fermer (Android
/// l'arrête pendant l'installation ; si le client annule, elle continue).
class InstallateurApkOuvert extends ResultatInstallationApk {
  /// Crée le résultat.
  const InstallateurApkOuvert(this.fichier);

  /// APK téléchargé et vérifié.
  final File fichier;
}

/// L'application n'a pas l'autorisation « Installer des applications
/// inconnues » : l'interface explique et propose d'ouvrir le réglage
/// ([ServiceMiseAJourApplication.ouvrirReglageSourcesInconnues]), puis de
/// relancer [ServiceMiseAJourApplication.installerApk]. Rien n'a été
/// téléchargé.
class AutorisationInstallationNecessaire extends ResultatInstallationApk {
  /// Crée le résultat.
  const AutorisationInstallationNecessaire();
}

/// Pas d'installation directe (hors Android, ou release sans APK
/// vérifiable, comme toutes celles d'avant la 0.5.5) : page de la release à
/// ouvrir dans le navigateur.
class InstallationApkParPage extends ResultatInstallationApk {
  /// Crée le résultat.
  const InstallationApkParPage(this.urlPage);

  /// Page de la release.
  final Uri urlPage;
}

/// Échec du téléchargement, de la vérification ou de l'ouverture de
/// l'installateur ; [message] est lisible tel quel.
class EchecInstallationApk extends ResultatInstallationApk {
  /// Crée le résultat.
  const EchecInstallationApk(this.message, {this.urlPage});

  /// Explication en français, affichable telle quelle.
  final String message;

  /// Page de la release, en secours (installation à la main), ou `null`.
  final Uri? urlPage;
}

/// Vérification quotidienne, téléchargement vérifié et lancement de
/// l'installateur de la dernière version de l'application.
class ServiceMiseAJourApplication {
  /// Crée le service.
  ///
  /// [versionApplication] : version de l'application en cours
  /// (`X.Y.Z`, `X.Y.Z+N` ou `X.Y.Z-test` acceptés). [dossierTemporaire] :
  /// dossier parent du sous-dossier [nomDossierTelechargement] (par défaut
  /// `Directory.systemTemp`) et, sous Android, du sous-dossier
  /// [nomDossierTelechargementAndroid] (par défaut `getTemporaryDirectory()`
  /// de path_provider, c'est-à-dire `Context.getCacheDir()`, vérifié dans
  /// path_provider_android 2.3.1). [lanceur], [canalInstallation],
  /// [estWindows], [estAndroid] et [horloge] remplacent le lancement réel,
  /// le canal natif, la plateforme et `DateTime.now` dans les tests.
  ServiceMiseAJourApplication(
    this._depot,
    this._client, {
    required String versionApplication,
    Directory? dossierTemporaire,
    LanceurProcessus? lanceur,
    CanalInstallationApk? canalInstallation,
    bool? estWindows,
    bool? estAndroid,
    DateTime Function()? horloge,
  }) : _versionApplication = versionApplication,
       _dossierTemporaire = dossierTemporaire,
       _lanceur = lanceur ?? _lancerDetache,
       _canal = canalInstallation ?? const CanalInstallationApkAndroid(),
       _estWindows = estWindows ?? Platform.isWindows,
       _estAndroid = estAndroid ?? Platform.isAndroid,
       _horloge = horloge ?? DateTime.now;

  final DepotParametres _depot;
  final ClientMiseAJourGithub _client;
  final String _versionApplication;
  final Directory? _dossierTemporaire;
  final LanceurProcessus _lanceur;
  final CanalInstallationApk _canal;
  final bool _estWindows;
  final bool _estAndroid;
  final DateTime Function() _horloge;

  Future<ResultatVerificationMiseAJour>? _verificationEnCours;
  Future<File>? _telechargementEnCours;
  Future<ResultatInstallationApk>? _installationApkEnCours;
  DateTime? _dernierEchec;

  // Dernier APK téléchargé pendant cette session (chemin absolu, version et
  // empreinte SHA-256 attendue) : après un installateur annulé ou une erreur
  // du canal, un nouvel essai ne retélécharge pas tout. Règle du client :
  // aucun APK non vérifié n'est passé à l'installateur ; la mémoire ne
  // dispense donc pas de vérifier : l'empreinte du fichier est recalculée
  // sur le disque avant chaque ouverture de l'installateur.
  String? _cheminApkVerifie;
  VersionApplication? _versionApkVerifie;
  String? _empreinteApkVerifie;

  /// Clé : « Vérifier les mises à jour », entier 1 (activé, par défaut) ou 0.
  // Clés lues ici plutôt que par des méthodes de `ServiceParametres` : ce
  // service est implémenté par de faux services dans les tests de
  // l'interface, qui devraient tous suivre (même choix que
  // `ServiceJournal` pour `journal.detaille`).
  static const String cleVerificationActivee = 'application.mise_a_jour.active';

  /// Clé : date (UTC, ISO 8601) de la dernière vérification réussie.
  static const String cleDerniereVerification =
      'application.mise_a_jour.derniere';

  /// Clé : version (`X.Y.Z`) pour laquelle le client a choisi « Ignorer
  /// cette version ».
  static const String cleVersionIgnoree =
      'application.mise_a_jour.version_ignoree';

  /// Clé : « Recevoir aussi les versions de test », entier 1 (activé) ou 0
  /// (par défaut). Table `parametres` clé/valeur : aucune migration.
  static const String cleVersionsTest = 'application.mise_a_jour.versions_test';

  /// « Vérifier les mises à jour » tant que le client n'a rien choisi.
  static const bool verificationActiveeParDefaut = true;

  /// « Recevoir aussi les versions de test » tant que le client n'a rien
  /// choisi : non, une version de test n'est proposée qu'aux volontaires
  /// (ticket #3).
  static const bool versionsTestParDefaut = false;

  /// Écart minimal entre deux vérifications automatiques (demande du client :
  /// une fois par jour).
  static const Duration intervalleVerification = Duration(hours: 24);

  /// Après un échec (réseau absent…), délai avant un nouvel essai
  /// automatique : l'échec n'est pas enregistré comme une vérification (le
  /// client n'attend pas 24 h pour rien), mais on ne réessaie pas à chaque
  /// appel (limite de 60 requêtes par heure de GitHub, partagée avec les
  /// tickets).
  static const Duration intervalleApresEchec = Duration(hours: 1);

  /// Sous-dossier du dossier temporaire réservé aux installateurs.
  static const String nomDossierTelechargement = 'bibliotheque_perso_maj';

  /// Sous-dossier du cache Android réservé aux APK : le canal natif
  /// n'accepte que des fichiers sous `<cache>/mises_a_jour/`
  /// (`InstallationApk.SOUS_DOSSIER` et `res/xml/fichiers_mise_a_jour.xml`).
  static const String nomDossierTelechargementAndroid = 'mises_a_jour';

  /// Paramètres de l'installateur : mise à jour sans question, avec la
  /// barre de progression visible (`/SILENT`, et non `/VERYSILENT`, pour
  /// que le client voie que quelque chose se passe), sans redémarrage de
  /// Windows, puis relance de l'application (`/RELANCER`, lu par la section
  /// `[Run]` de `installateur/bibliotheque_perso.iss`). `/SUPPRESSMSGBOXES`
  /// est volontairement absent : une erreur de l'installateur reste visible.
  static const List<String> parametresInstallation = <String>[
    '/ACTION=METTREAJOUR',
    '/SILENT',
    '/NORESTART',
    '/RELANCER',
  ];

  // ------------------------------------------------------- Règles pures

  /// Version de l'application lue dans [texte] (fonction pure) : `v`
  /// initial, suffixe `+N` et suffixe `-…` (`-test`) retirés ; une version
  /// de test `X.Y.Z-test` vaut donc `X.Y.Z`. `null` si illisible.
  static VersionApplication? lireVersion(String texte) {
    var propre = texte.trim();
    if (propre.startsWith('v') || propre.startsWith('V')) {
      propre = propre.substring(1);
    }
    final plus = propre.indexOf('+');
    if (plus >= 0) propre = propre.substring(0, plus);
    final tiret = propre.indexOf('-');
    if (tiret >= 0) propre = propre.substring(0, tiret);
    return VersionApplication.analyser(propre);
  }

  /// `true` si une vérification automatique est due à [maintenant] (fonction
  /// pure) : jamais faite, faite il y a au moins [intervalleVerification],
  /// ou datée dans le futur (horloge de l'appareil reculée).
  static bool verificationDue(DateTime? derniere, DateTime maintenant) {
    if (derniere == null) return true;
    final ecart = maintenant.toUtc().difference(derniere.toUtc());
    return ecart.isNegative || ecart >= intervalleVerification;
  }

  /// Nom attendu de l'installateur de [version] (fonction pure).
  static String nomInstallateur(VersionApplication version) =>
      '$prefixeNomInstallateur$version$suffixeNomInstallateur';

  /// Release à proposer parmi [releases] quand « Recevoir aussi les versions
  /// de test » est activé (fonction pure) : la plus récente, pré-version ou
  /// non, **utilisable sur cette plateforme** ; `null` si aucune.
  ///
  /// Utilisable : Windows, installateur et son empreinte joints (sinon rien
  /// à installer) ; Android, APK joint (sans son empreinte, l'interface
  /// ouvre la page de la release) ; autre plateforme (Linux), toute release
  /// (seule la page est proposée). La comparaison avec la version installée
  /// est faite par l'appelant.
  static ReleaseApplication? choisirRelease(
    List<ReleaseApplication> releases, {
    required bool estWindows,
    required bool estAndroid,
  }) {
    ReleaseApplication? choisie;
    for (final release in releases) {
      final utilisable = estWindows
          ? release.estTelechargeable
          : estAndroid
          ? release.apk != null
          : true;
      if (!utilisable) continue;
      // Strictement plus récente seulement : à version égale, on garde la
      // première de la liste (`ClientMiseAJourGithub.recupererReleases`
      // range `vX.Y.Z` avant `vX.Y.Z-test`, puis la plus récemment publiée).
      if (choisie == null || release.version.compareTo(choisie.version) > 0) {
        choisie = release;
      }
    }
    return choisie;
  }

  // ------------------------------------------------------------ Réglages

  /// `true` si « Vérifier les mises à jour » est activé
  /// ([verificationActiveeParDefaut] si rien n'est enregistré ou si la
  /// valeur est illisible, ou si la base ne répond pas).
  Future<bool> chargerVerificationActivee() async {
    try {
      final valeur = await _depot.chargerEntier(cleVerificationActivee);
      if (valeur == 1) return true;
      if (valeur == 0) return false;
    } catch (erreur) {
      _journaliserBase('lecture du réglage impossible', erreur);
    }
    return verificationActiveeParDefaut;
  }

  /// Active ou désactive « Vérifier les mises à jour ».
  Future<void> enregistrerVerificationActivee(bool active) async {
    await _depot.enregistrerEntier(cleVerificationActivee, active ? 1 : 0);
    Journal.actuel.info(
      CategorieJournal.parametres,
      'Réglage mises à jour de l\'application : '
      '${active ? 'vérification activée' : 'vérification désactivée'}',
    );
  }

  /// `true` si « Recevoir aussi les versions de test » est activé
  /// ([versionsTestParDefaut] si rien n'est enregistré, si la valeur est
  /// illisible ou si la base ne répond pas).
  Future<bool> chargerVersionsTestActivees() async {
    try {
      final valeur = await _depot.chargerEntier(cleVersionsTest);
      if (valeur == 1) return true;
      if (valeur == 0) return false;
    } catch (erreur) {
      _journaliserBase(
        'lecture du réglage des versions de test impossible',
        erreur,
      );
    }
    return versionsTestParDefaut;
  }

  /// Active ou désactive « Recevoir aussi les versions de test ». Pris en
  /// compte à la vérification suivante (l'interface peut relancer
  /// [verifier] avec `forcee: true` pour l'appliquer tout de suite).
  Future<void> enregistrerVersionsTestActivees(bool actives) async {
    await _depot.enregistrerEntier(cleVersionsTest, actives ? 1 : 0);
    Journal.actuel.info(
      CategorieJournal.parametres,
      "Réglage mises à jour de l'application : versions de test "
      '${actives ? 'reçues' : 'non reçues'}',
    );
  }

  /// Date de la dernière vérification réussie, ou `null`.
  Future<DateTime?> chargerDerniereVerification() async {
    try {
      final texte = await _depot.chargerTexte(cleDerniereVerification);
      return texte == null ? null : DateTime.tryParse(texte)?.toUtc();
    } catch (erreur) {
      _journaliserBase(
        'lecture de la dernière vérification impossible',
        erreur,
      );
      return null;
    }
  }

  /// Version ignorée par le client, ou `null`.
  Future<VersionApplication?> chargerVersionIgnoree() async {
    try {
      final texte = await _depot.chargerTexte(cleVersionIgnoree);
      return texte == null ? null : VersionApplication.analyser(texte.trim());
    } catch (erreur) {
      _journaliserBase('lecture de la version ignorée impossible', erreur);
      return null;
    }
  }

  /// « Ignorer cette version » : [version] n'est plus proposée
  /// automatiquement ; une version plus récente le sera.
  Future<void> ignorerVersion(VersionApplication version) async {
    await _depot.enregistrerTexte(cleVersionIgnoree, version.toString());
    Journal.actuel.info(
      CategorieJournal.parametres,
      'Mise à jour : version $version ignorée',
    );
  }

  /// Oublie la version ignorée (elle est de nouveau proposée).
  Future<void> annulerVersionIgnoree() => _depot.supprimer(cleVersionIgnoree);

  // -------------------------------------------------------- Vérification

  /// Vérifie si une nouvelle version est publiée.
  ///
  /// Sans [forcee] : rien n'est demandé à GitHub si la vérification est
  /// désactivée, si la dernière date de moins de [intervalleVerification],
  /// ou si un échec date de moins de [intervalleApresEchec]. [forcee]
  /// (« Vérifier maintenant ») passe outre ces trois règles, mais jamais la
  /// limite de requêtes de GitHub.
  ///
  /// Une vérification en cours est partagée plutôt que relancée. Ne lève
  /// jamais : les erreurs sont rangées dans [EchecVerificationMiseAJour].
  Future<ResultatVerificationMiseAJour> verifier({bool forcee = false}) {
    final enCours = _verificationEnCours;
    if (enCours != null) return enCours;
    final nouvelle = _verifier(forcee)
        .whenComplete(() => _verificationEnCours = null);
    _verificationEnCours = nouvelle;
    return nouvelle;
  }

  Future<ResultatVerificationMiseAJour> _verifier(bool forcee) async {
    try {
      final maintenant = _horloge().toUtc();
      if (!forcee) {
        if (!await chargerVerificationActivee()) {
          return const VerificationNonFaite(RaisonNonVerification.desactivee);
        }
        if (!verificationDue(await chargerDerniereVerification(), maintenant)) {
          return const VerificationNonFaite(RaisonNonVerification.tropRecente);
        }
        final echec = _dernierEchec;
        if (echec != null &&
            !maintenant.isBefore(echec) &&
            maintenant.difference(echec) < intervalleApresEchec) {
          return const VerificationNonFaite(RaisonNonVerification.echecRecent);
        }
      }

      final actuelle = lireVersion(_versionApplication);
      if (actuelle == null) {
        // Ne devrait pas arriver (version lue dans pubspec.yaml) : sans
        // version, on ne peut rien comparer, et rien n'est demandé à GitHub.
        Journal.actuel.avertissement(
          CategorieJournal.misesAJour,
          "Mise à jour de l'application : version actuelle illisible "
          '($_versionApplication)',
        );
        return const EchecVerificationMiseAJour(
          "La version de l'application est illisible : vérification "
          'impossible.',
        );
      }

      // Lu avant la requête : le réglage choisit l'adresse interrogée (une
      // seule requête dans les deux cas, limite de GitHub oblige).
      final versionsTest = await chargerVersionsTestActivees();
      final ReleaseApplication? release;
      try {
        release = versionsTest
            ? choisirRelease(
                await _client.recupererReleases(),
                estWindows: _estWindows,
                estAndroid: _estAndroid,
              )
            : await _client.recupererDerniereVersion();
      } on ErreurLimiteGithub catch (erreur) {
        _dernierEchec = maintenant;
        Journal.actuel.avertissement(
          CategorieJournal.misesAJour,
          "Mise à jour de l'application : limite de requêtes GitHub atteinte",
        );
        return EchecVerificationMiseAJour(
          '${erreur.message}.',
          heureReprise: erreur.heureReprise,
        );
      } on ErreurSource catch (erreur) {
        _dernierEchec = maintenant;
        Journal.actuel.avertissement(
          CategorieJournal.misesAJour,
          "Mise à jour de l'application : vérification impossible",
          erreur: erreur,
        );
        return EchecVerificationMiseAJour(
          'Impossible de vérifier les mises à jour : ${erreur.message}.',
        );
      }

      // Réseau d'abord : la date n'est enregistrée qu'après une réponse
      // lisible de GitHub.
      _dernierEchec = null;
      await _enregistrerDerniereVerification(maintenant);

      // Strictement plus récente : une version installée 0.5.4 ne se voit
      // pas proposer `v0.5.4-test` (même version une fois le suffixe ôté).
      if (release == null || release.version.compareTo(actuelle) <= 0) {
        Journal.actuel.info(
          CategorieJournal.misesAJour,
          "Mise à jour de l'application : à jour ($actuelle, dernière "
          '${release?.version ?? 'aucune'}'
          '${versionsTest ? ', versions de test comprises' : ''})',
        );
        return ApplicationAJour(derniereVersion: release?.version);
      }
      final ignoree = await chargerVersionIgnoree() == release.version;
      final telechargeable = _estAndroid
          ? release.estTelechargeableAndroid
          : release.estTelechargeable;
      final nouvelle = NouvelleVersionDisponible(
        release,
        estIgnoree: ignoree,
        estTelechargeable: telechargeable,
      );
      Journal.actuel.info(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : ${release.version} disponible "
        '(actuelle $actuelle'
        '${nouvelle.estVersionDeTest ? ', version de test' : ''}'
        '${telechargeable ? '' : ', sans fichier vérifiable'}'
        '${ignoree ? ', ignorée' : ''})',
      );
      if (ignoree && !forcee) {
        return ApplicationAJour(derniereVersion: release.version);
      }
      return nouvelle;
    } catch (erreur, pile) {
      _dernierEchec = _horloge().toUtc();
      Journal.actuel.erreur(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : erreur inattendue",
        erreur: erreur,
        pile: pile,
      );
      return const EchecVerificationMiseAJour(
        'Erreur inattendue pendant la vérification des mises à jour.',
      );
    }
  }

  Future<void> _enregistrerDerniereVerification(DateTime date) async {
    try {
      await _depot.enregistrerTexte(
        cleDerniereVerification,
        date.toUtc().toIso8601String(),
      );
    } catch (erreur) {
      // La réponse reste utilisable : seule la règle « une fois par jour »
      // en pâtit (nouvel essai au prochain appel).
      _journaliserBase('date de vérification non enregistrée', erreur);
    }
  }

  // ------------------------------------------------------ Téléchargement

  /// Dossier réservé aux installateurs téléchargés
  /// (`<temporaire>/bibliotheque_perso_maj`, pas encore créé).
  Directory get dossierTelechargement => Directory(
    '${(_dossierTemporaire ?? Directory.systemTemp).path}'
    '${Platform.pathSeparator}$nomDossierTelechargement',
  );

  /// Télécharge l'installateur de [release] dans [dossierTelechargement] et
  /// vérifie son empreinte SHA-256 ; renvoie le fichier prêt à lancer.
  ///
  /// Les anciens installateurs du dossier sont d'abord supprimés. Un
  /// téléchargement déjà en cours est partagé (une seule connexion).
  ///
  /// Lève une [ErreurService] au message lisible si la release n'a pas
  /// d'installateur vérifiable, si GitHub ne répond pas, ou si le fichier
  /// est refusé (taille ou empreinte) : rien n'est alors laissé sur le
  /// disque.
  Future<File> telecharger(
    ReleaseApplication release, {
    ProgressionTelechargement? progression,
  }) {
    final enCours = _telechargementEnCours;
    if (enCours != null) return enCours;
    final nouveau = _telecharger(
      release,
      progression,
    ).whenComplete(() => _telechargementEnCours = null);
    _telechargementEnCours = nouveau;
    return nouveau;
  }

  Future<File> _telecharger(
    ReleaseApplication release,
    ProgressionTelechargement? progression,
  ) async {
    final installateur = release.installateur;
    final empreinte = release.fichierEmpreinte;
    if (installateur == null || empreinte == null) {
      throw const ErreurService(
        "Cette version n'a pas d'installateur vérifiable : "
        'téléchargez-la depuis sa page.',
      );
    }
    // LIMITE : le nom attendu est celui d'une étiquette `vX.Y.Z` ; une
    // ancienne release `vX.Y.Z-test` (jusqu'à 0.5.4, donc jamais plus
    // récente qu'une application qui a le réglage des versions de test)
    // serait refusée faute de nom concordant dans son `.sha256`.
    final nom = nomInstallateur(release.version);
    final dossier = dossierTelechargement;
    await nettoyerInstallateurs();
    final telecharge = await _telechargerVerifie(
      fichier: installateur,
      empreinte: empreinte,
      nom: nom,
      dossier: dossier,
      version: release.version,
      progression: progression,
    );
    return telecharge.fichier;
  }

  /// Télécharge [fichier] sous le nom [nom] dans [dossier] en vérifiant son
  /// SHA-256 contre [empreinte] (installateur Windows ou APK) ; renvoie le
  /// fichier et l'empreinte attendue (64 hexadécimaux minuscules). Lève une
  /// [ErreurService] lisible ; rien n'est laissé sur le disque en cas
  /// d'échec (`ClientMiseAJourGithub` supprime le `.part`).
  Future<({File fichier, String empreinte})> _telechargerVerifie({
    required FichierRelease fichier,
    required FichierRelease empreinte,
    required String nom,
    required Directory dossier,
    required VersionApplication version,
    ProgressionTelechargement? progression,
  }) async {
    try {
      // Empreinte d'abord : sans elle, rien n'est téléchargé.
      final attendue = await _client.recupererEmpreinteAttendue(
        empreinte.url,
        nomFichierAttendu: nom,
      );
      await dossier.create(recursive: true);
      final telecharge = await _client.telechargerInstallateur(
        fichier.url,
        '${dossier.path}${Platform.pathSeparator}$nom',
        empreinteAttendue: attendue,
        tailleAttendue: fichier.taille,
        progression: progression,
      );
      Journal.actuel.info(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : $nom ($version) téléchargé et "
        'vérifié',
      );
      return (fichier: telecharge, empreinte: attendue.toLowerCase());
    } on ErreurLimiteGithub catch (erreur) {
      throw ErreurService('${erreur.message}.', cause: erreur);
    } on ErreurEmpreinteInstallateur catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : empreinte de l'installateur "
        'incorrecte',
        erreur: erreur,
      );
      throw ErreurService(
        "L'installateur téléchargé est abîmé ou a été remplacé : il a été "
        'supprimé. Réessayez plus tard.',
        cause: erreur,
      );
    } on ErreurSource catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : téléchargement impossible",
        erreur: erreur,
      );
      throw ErreurService(
        'Téléchargement de la mise à jour impossible : ${erreur.message}.',
        cause: erreur,
      );
    } on FileSystemException catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : dossier temporaire inutilisable",
        erreur: erreur,
      );
      throw ErreurService(
        'Le dossier temporaire ne peut pas recevoir la mise à jour.',
        cause: erreur,
      );
    }
  }

  /// Supprime les installateurs (et morceaux `.part`) laissés dans
  /// [dossierTelechargement]. Seuls les fichiers nommés comme un
  /// installateur de l'application sont touchés. Ne lève jamais ; à appeler
  /// aussi au démarrage, après une mise à jour.
  ///
  /// Sous Android, supprime aussi les APK (et `.part`) du dossier
  /// [chargerDossierTelechargementAndroid] : après l'installation,
  /// l'application redémarre et l'APK ne sert plus (il occupe des dizaines
  /// de Mo dans le cache).
  Future<void> nettoyerInstallateurs() async {
    await _nettoyerDossier(dossierTelechargement, suffixeNomInstallateur);
    if (_estAndroid) {
      try {
        await _nettoyerDossier(
          await chargerDossierTelechargementAndroid(),
          suffixeNomApk,
        );
      } catch (erreur) {
        // path_provider indisponible : rien à nettoyer de sûr.
        Journal.actuel.avertissement(
          CategorieJournal.stockage,
          "Mise à jour de l'application : dossier cache Android introuvable",
          erreur: erreur,
        );
      }
      _oublierApkVerifie();
    }
  }

  void _oublierApkVerifie() {
    _cheminApkVerifie = null;
    _versionApkVerifie = null;
    _empreinteApkVerifie = null;
  }

  /// `true` si le contenu actuel de [fichier] sur le disque a l'empreinte
  /// SHA-256 [attendue] (minuscules). Lecture en flux (des dizaines de Mo :
  /// jamais tout le fichier en mémoire) ; `false` si le fichier est absent
  /// ou illisible. Ne lève jamais.
  static Future<bool> _empreinteFichierConforme(
    File fichier,
    String attendue,
  ) async {
    try {
      final calcul = CalculEmpreinteSha256();
      await for (final morceau in fichier.openRead()) {
        calcul.ajouter(morceau);
      }
      return calcul.terminer() == attendue;
    } on FileSystemException {
      return false;
    }
  }

  /// Supprime [fichier] s'il existe (APK refusé) ; ne lève jamais.
  static Future<void> _supprimerSansErreur(File fichier) async {
    try {
      if (await fichier.exists()) await fichier.delete();
    } on FileSystemException {
      // LIMITE : fichier verrouillé ; il sera supprimé au prochain
      // nettoyage, et il n'est de toute façon jamais passé à l'installateur.
    }
  }

  /// Supprime de [dossier] les fichiers nommés comme un fichier de mise à
  /// jour terminé par [suffixe] (ou leur `.part`). Ne lève jamais.
  Future<void> _nettoyerDossier(Directory dossier, String suffixe) async {
    try {
      if (!await dossier.exists()) return;
      await for (final element in dossier.list(followLinks: false)) {
        if (element is! File ||
            !_estNomFichierMiseAJour(_nomFichier(element), suffixe)) {
          continue;
        }
        try {
          await element.delete();
        } on FileSystemException {
          // LIMITE : installateur encore en cours d'exécution (verrouillé par
          // Windows) ou antivirus : il sera supprimé au prochain nettoyage.
        }
      }
    } on FileSystemException catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.stockage,
        "Mise à jour de l'application : nettoyage du dossier temporaire "
        'impossible',
        erreur: erreur,
      );
    }
  }

  static String _nomFichier(FileSystemEntity element) => element
      .uri
      .pathSegments
      .lastWhere((segment) => segment.isNotEmpty, orElse: () => '');

  /// `true` pour `bibliotheque_perso-X.Y.Z<suffixe>` ou
  /// `bibliotheque_perso-X.Y.Z-test<suffixe>` (ou leur `.part`) ; aucun
  /// séparateur de chemin possible (version en chiffres et points).
  static bool _estNomFichierMiseAJour(String nom, String suffixe) {
    var base = nom;
    if (base.endsWith('.part')) {
      base = base.substring(0, base.length - '.part'.length);
    }
    if (!base.startsWith(prefixeNomInstallateur) || !base.endsWith(suffixe)) {
      return false;
    }
    var version = base.substring(
      prefixeNomInstallateur.length,
      base.length - suffixe.length,
    );
    if (version.endsWith(suffixeEtiquetteTest)) {
      version = version.substring(
        0,
        version.length - suffixeEtiquetteTest.length,
      );
    }
    return VersionApplication.analyser(version) != null;
  }

  // ---------------------------------------------------------- Lancement

  /// `true` si l'installation automatique est possible sur cet appareil
  /// (Windows seulement : l'installateur est un `.exe` Inno Setup).
  bool get installationAutomatiquePossible => _estWindows;

  /// Lance l'installateur [installateur] de [release], détaché, avec
  /// [parametresInstallation], puis rend la main : l'interface ferme alors
  /// l'application.
  ///
  /// Hors Windows : rien n'est lancé, [ResultatLancementInstallation.urlPage]
  /// donne la page de la release à ouvrir. Par sécurité, seul un fichier de
  /// [dossierTelechargement] au nom de l'installateur de [release] est
  /// lancé. Ne lève jamais.
  Future<ResultatLancementInstallation> lancerInstallation(
    File installateur, {
    required ReleaseApplication release,
  }) async {
    if (!_estWindows) {
      return ResultatLancementInstallation(
        urlPage: Uri.tryParse(release.urlPage),
      );
    }
    try {
      final attendu = File(
        '${dossierTelechargement.path}${Platform.pathSeparator}'
        '${nomInstallateur(release.version)}',
      ).absolute.path;
      // Jamais un autre fichier que celui téléchargé et vérifié par
      // `telecharger` : on n'exécute rien venu d'ailleurs.
      if (installateur.absolute.path.toLowerCase() != attendu.toLowerCase() ||
          !await installateur.exists()) {
        return const ResultatLancementInstallation(
          messageErreur:
              "L'installateur est introuvable : téléchargez de nouveau la "
              'mise à jour.',
        );
      }
      await _lanceur(attendu, parametresInstallation);
      Journal.actuel.info(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : installateur ${release.version} "
        'lancé',
      );
      return const ResultatLancementInstallation(lance: true);
    } catch (erreur, pile) {
      Journal.actuel.erreur(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : lancement de l'installateur "
        'impossible',
        erreur: erreur,
        pile: pile,
      );
      return const ResultatLancementInstallation(
        messageErreur: "L'installateur n'a pas pu être lancé.",
      );
    }
  }

  // ------------------------------------------------------------ Android

  /// `true` sur Android : l'APK peut être téléchargé, vérifié et ouvert dans
  /// l'installateur d'Android par [installerApk] (si la release joint l'APK
  /// et son empreinte : voir [NouvelleVersionDisponible.estTelechargeable]).
  bool get installationAndroidPossible => _estAndroid;

  /// Dossier réservé aux APK téléchargés
  /// (`<cache de l'application>/mises_a_jour`, pas encore créé). Peut lever
  /// l'erreur de path_provider.
  Future<Directory> chargerDossierTelechargementAndroid() async {
    final parent = _dossierTemporaire ?? await getTemporaryDirectory();
    return Directory(
      '${parent.path}${Platform.pathSeparator}'
      '$nomDossierTelechargementAndroid',
    );
  }

  /// Ouvre le réglage Android « Installer des applications inconnues » de
  /// l'application (après [AutorisationInstallationNecessaire]) ; `true`
  /// s'il s'est ouvert. Ne lève jamais (`false` hors Android ou en cas
  /// d'erreur du canal).
  Future<bool> ouvrirReglageSourcesInconnues() async {
    if (!_estAndroid) return false;
    try {
      return await _canal.ouvrirReglageSourcesInconnues();
    } catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : réglage des sources inconnues non "
        'ouvert',
        erreur: erreur,
      );
      return false;
    }
  }

  /// Android : télécharge l'APK de [release] dans
  /// [chargerDossierTelechargementAndroid], vérifie son SHA-256 contre le
  /// fichier `.sha256` joint (même mécanisme que l'installateur Windows),
  /// puis ouvre l'installateur d'Android, où le client confirme lui-même.
  ///
  /// L'autorisation « Installer des applications inconnues » est demandée
  /// **avant** le téléchargement : sans elle, rien n'est téléchargé
  /// ([AutorisationInstallationNecessaire]). Sans APK vérifiable (releases
  /// d'avant la 0.5.5) ou hors Android : [InstallationApkParPage]. Un appel
  /// déjà en cours est partagé (une seule connexion). Ne lève jamais :
  /// [EchecInstallationApk] porte un message lisible.
  Future<ResultatInstallationApk> installerApk(
    ReleaseApplication release, {
    ProgressionTelechargement? progression,
  }) {
    final enCours = _installationApkEnCours;
    if (enCours != null) return enCours;
    final nouvelle = _installerApk(
      release,
      progression,
    ).whenComplete(() => _installationApkEnCours = null);
    _installationApkEnCours = nouvelle;
    return nouvelle;
  }

  Future<ResultatInstallationApk> _installerApk(
    ReleaseApplication release,
    ProgressionTelechargement? progression,
  ) async {
    final page = Uri.tryParse(release.urlPage);
    final apk = release.apk;
    final empreinte = release.fichierEmpreinteApk;
    if (!_estAndroid || apk == null || empreinte == null) {
      // Sans empreinte, le fichier ne peut pas être vérifié : jamais
      // d'installation directe, seulement la page (comportement d'avant la
      // 0.5.5).
      if (page != null) return InstallationApkParPage(page);
      return const EchecInstallationApk(
        "Cette version ne peut pas être installée depuis l'application.",
      );
    }
    // Le nom vient de GitHub (déjà limité par le client aux noms attendus) :
    // vérifié encore ici car il devient un nom de fichier.
    if (!_estNomFichierMiseAJour(apk.nom, suffixeNomApk) ||
        apk.nom.endsWith('.part')) {
      return EchecInstallationApk(
        "Le fichier de cette version a un nom inattendu : installez-la "
        'depuis sa page.',
        urlPage: page,
      );
    }
    try {
      // Autorisation d'abord : inutile de télécharger des dizaines de Mo si
      // Android refusera d'ouvrir l'installateur.
      if (!await _canal.peutInstaller()) {
        Journal.actuel.info(
          CategorieJournal.misesAJour,
          "Mise à jour de l'application : autorisation d'installer "
          'nécessaire',
        );
        return const AutorisationInstallationNecessaire();
      }

      final dossier = await chargerDossierTelechargementAndroid();
      final chemin = File('${dossier.path}${Platform.pathSeparator}${apk.nom}')
          .absolute
          .path;
      File? fichier;
      final memorisee = _empreinteApkVerifie;
      if (_cheminApkVerifie == chemin &&
          _versionApkVerifie == release.version &&
          memorisee != null) {
        // Nouvel essai : le fichier gardé n'est réutilisé que si son contenu
        // a toujours l'empreinte de la release (règle du client : aucun APK
        // non vérifié n'est passé à l'installateur).
        if (await _empreinteFichierConforme(File(chemin), memorisee)) {
          fichier = File(chemin);
        } else {
          Journal.actuel.avertissement(
            CategorieJournal.misesAJour,
            "Mise à jour de l'application : APK gardé modifié ou illisible, "
            'nouveau téléchargement',
          );
          await _supprimerSansErreur(File(chemin));
          _oublierApkVerifie();
        }
      }
      if (fichier == null) {
        await _nettoyerDossier(dossier, suffixeNomApk);
        _oublierApkVerifie();
        final telecharge = await _telechargerVerifie(
          fichier: apk,
          empreinte: empreinte,
          nom: apk.nom,
          dossier: dossier,
          version: release.version,
          progression: progression,
        );
        // L'empreinte a été calculée sur le flux reçu, avant le renommage
        // du `.part` : on la recalcule sur le fichier tel qu'il est sur le
        // disque, celui qui sera réellement installé.
        if (!await _empreinteFichierConforme(
          telecharge.fichier,
          telecharge.empreinte,
        )) {
          Journal.actuel.avertissement(
            CategorieJournal.misesAJour,
            "Mise à jour de l'application : APK différent sur le disque "
            'après le téléchargement',
          );
          await _supprimerSansErreur(telecharge.fichier);
          return EchecInstallationApk(
            "Le fichier de mise à jour a été modifié sur l'appareil : il a "
            'été supprimé. Réessayez.',
            urlPage: page,
          );
        }
        fichier = telecharge.fichier;
        _cheminApkVerifie = fichier.absolute.path;
        _versionApkVerifie = release.version;
        _empreinteApkVerifie = telecharge.empreinte;
      }

      // LIMITE : entre ce contrôle et la lecture du fichier par
      // l'installateur d'Android, rien n'empêche en théorie une écriture ;
      // le dossier est le cache privé de l'application, où rien d'autre
      // n'écrit, et le contrôle est fait juste avant l'appel au canal.
      await _canal.installerApk(fichier.absolute.path);
      Journal.actuel.info(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : installateur Android ouvert "
        '(${release.version})',
      );
      return InstallateurApkOuvert(fichier);
    } on ErreurService catch (erreur) {
      return EchecInstallationApk(erreur.message, urlPage: page);
    } on ErreurInstallationApk catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : installateur Android non ouvert",
        erreur: erreur,
      );
      if (erreur.code == ErreurInstallationApk.codeFichierAbsent) {
        _oublierApkVerifie();
      }
      return EchecInstallationApk(
        messageErreurInstallationApk(erreur.code),
        urlPage: page,
      );
    } catch (erreur, pile) {
      // path_provider indisponible ou erreur imprévue : jamais d'exception
      // jusqu'à l'interface.
      Journal.actuel.erreur(
        CategorieJournal.misesAJour,
        "Mise à jour de l'application : installation Android impossible",
        erreur: erreur,
        pile: pile,
      );
      return EchecInstallationApk(
        "La mise à jour n'a pas pu être préparée.",
        urlPage: page,
      );
    }
  }

  /// Message lisible pour un code d'erreur du canal d'installation
  /// (fonction pure).
  static String messageErreurInstallationApk(String code) => switch (code) {
    ErreurInstallationApk.codeFichierAbsent =>
      "Le fichier de mise à jour a disparu : réessayez.",
    ErreurInstallationApk.codeLancementImpossible =>
      "L'installateur d'Android n'a pas pu être ouvert.",
    ErreurInstallationApk.codeCanalAbsent =>
      "Cette version de l'application ne sait pas ouvrir l'installateur "
          "d'Android.",
    _ => "L'installateur d'Android a refusé le fichier de mise à jour.",
  };

  static Future<void> _lancerDetache(
    String executable,
    List<String> arguments,
  ) async {
    // Détaché : l'installateur continue après la fermeture de
    // l'application, qu'il doit justement remplacer.
    await Process.start(executable, arguments, mode: ProcessStartMode.detached);
  }

  static void _journaliserBase(String description, Object erreur) =>
      Journal.actuel.avertissement(
        CategorieJournal.base,
        "Mise à jour de l'application : $description",
        erreur: erreur,
      );
}
