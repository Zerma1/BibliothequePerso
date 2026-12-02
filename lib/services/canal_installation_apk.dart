/// Canal natif Android `bibliotheque_perso/installation_apk` (version 0.5.5) :
/// ouverture de l'installateur d'Android sur un APK de mise à jour déjà
/// téléchargé et vérifié par `ServiceMiseAJourApplication`.
///
/// Contrat (côté natif : `android/app/src/main/kotlin/.../InstallationApk.kt`) :
/// - `peutInstaller` → `bool` : autorisation « Installer des applications
///   inconnues » accordée à l'application (toujours `true` avant Android 8) ;
/// - `ouvrirReglageSourcesInconnues` → `bool` : page de réglage ouverte ;
/// - `installerApk` `{'chemin': <chemin absolu>}` → `true`, ou erreur
///   [ErreurInstallationApk.codeArgumentInvalide],
///   [ErreurInstallationApk.codeHorsCache],
///   [ErreurInstallationApk.codeFichierAbsent],
///   [ErreurInstallationApk.codeLancementImpossible].
///
/// L'utilisateur confirme toujours lui-même l'installation dans la fenêtre
/// d'Android : aucune installation silencieuse.
library;

import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;

/// Erreur rendue par le canal (code du côté natif, ou
/// [codeCanalAbsent] / [codeReponseInattendue] côté Dart).
class ErreurInstallationApk implements Exception {
  /// Crée l'erreur.
  const ErreurInstallationApk(this.code, [this.message]);

  /// Argument « chemin » absent ou vide.
  static const String codeArgumentInvalide = 'argument_invalide';

  /// Fichier pas strictement sous `<cache>/mises_a_jour/`, ou pas en `.apk`.
  static const String codeHorsCache = 'hors_cache';

  /// Fichier introuvable.
  static const String codeFichierAbsent = 'fichier_absent';

  /// Aucun installateur n'a pu être ouvert (ou lancement refusé).
  static const String codeLancementImpossible = 'lancement_impossible';

  /// Canal non enregistré (plateforme autre qu'Android, ou application
  /// compilée sans le code natif).
  static const String codeCanalAbsent = 'canal_absent';

  /// Réponse du canal d'un type inattendu.
  static const String codeReponseInattendue = 'reponse_inattendue';

  /// Code de l'erreur (voir les constantes `code…`).
  final String code;

  /// Détail technique (journal seulement, jamais affiché tel quel).
  final String? message;

  @override
  String toString() => message == null
      ? 'ErreurInstallationApk : $code'
      : 'ErreurInstallationApk : $code ($message)';
}

/// Accès au canal d'installation, remplaçable dans les tests.
abstract interface class CanalInstallationApk {
  /// `true` si l'application a le droit de demander une installation.
  /// Lève [ErreurInstallationApk].
  Future<bool> peutInstaller();

  /// Ouvre le réglage « Installer des applications inconnues » de
  /// l'application ; `true` s'il s'est ouvert. Lève [ErreurInstallationApk].
  Future<bool> ouvrirReglageSourcesInconnues();

  /// Ouvre l'installateur d'Android sur l'APK [cheminAbsolu]. Lève
  /// [ErreurInstallationApk] si l'installateur ne s'est pas ouvert.
  Future<void> installerApk(String cheminAbsolu);
}

/// Implémentation réelle par `MethodChannel` (Android seulement).
class CanalInstallationApkAndroid implements CanalInstallationApk {
  /// Crée l'accès au canal.
  const CanalInstallationApkAndroid();

  /// Nom du canal, identique à `InstallationApk.NOM_CANAL` côté Kotlin.
  static const String nomCanal = 'bibliotheque_perso/installation_apk';

  static const MethodChannel _canal = MethodChannel(nomCanal);

  @override
  Future<bool> peutInstaller() => _appelerBooleen('peutInstaller');

  @override
  Future<bool> ouvrirReglageSourcesInconnues() =>
      _appelerBooleen('ouvrirReglageSourcesInconnues');

  @override
  Future<void> installerApk(String cheminAbsolu) async {
    final ouvert = await _appelerBooleen('installerApk', <String, Object?>{
      'chemin': cheminAbsolu,
    });
    // Le côté natif répond `true` ou une erreur ; `false` ne devrait pas
    // arriver, mais l'installateur ne serait alors pas ouvert.
    if (!ouvert) {
      throw const ErreurInstallationApk(
        ErreurInstallationApk.codeLancementImpossible,
        'installerApk a répondu false',
      );
    }
  }

  /// Appelle [methode] et traduit les erreurs du canal en
  /// [ErreurInstallationApk].
  static Future<bool> _appelerBooleen(
    String methode, [
    Map<String, Object?>? arguments,
  ]) async {
    final Object? reponse;
    try {
      reponse = await _canal.invokeMethod<Object?>(methode, arguments);
    } on PlatformException catch (erreur) {
      throw ErreurInstallationApk(erreur.code, erreur.message);
    } on MissingPluginException catch (erreur) {
      throw ErreurInstallationApk(
        ErreurInstallationApk.codeCanalAbsent,
        erreur.message,
      );
    }
    if (reponse is! bool) {
      throw ErreurInstallationApk(
        ErreurInstallationApk.codeReponseInattendue,
        '$methode : ${reponse.runtimeType}',
      );
    }
    return reponse;
  }
}
