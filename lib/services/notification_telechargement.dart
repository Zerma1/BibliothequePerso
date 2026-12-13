/// Notification des téléchargements en cours (version 0.8.0) : sous
/// Android, un service de premier plan garde l'application en vie pendant
/// que la file télécharge, avec une notification qui montre l'avancement.
///
/// Contrat du canal `bibliotheque_perso/notification_telechargement` (code
/// Kotlin de `android/`, écrit par integrateur-plateformes) :
/// - `demarrer` {`titre`: String, `texte`: String} → `bool` ;
/// - `mettreAJour` {`titre`, `texte`, `fait`: int, `total`: int} → `bool` ;
/// - `arreter` → `bool` ;
/// - `notificationsPermises` → `bool` ;
/// - `demanderPermissionNotifications` → `bool` (Android 13 et suivants).
///
/// Aucun nouveau paquet (choix du client) : un `MethodChannel` suffit.
library;

import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;

import '../modeles/journal.dart';

/// Notification de la file de téléchargement, remplaçable dans les tests.
///
/// Aucune méthode ne lève : un échec renvoie `false`, et le téléchargement
/// continue sans notification.
abstract interface class NotificationTelechargement {
  /// Affiche la notification (et démarre le service de premier plan).
  Future<bool> demarrer({required String titre, required String texte});

  /// Met à jour la notification : [fait] chapitres traités sur [total].
  Future<bool> mettreAJour({
    required String titre,
    required String texte,
    required int fait,
    required int total,
  });

  /// Retire la notification (et arrête le service de premier plan).
  Future<bool> arreter();

  /// `true` si l'application peut afficher des notifications.
  Future<bool> notificationsPermises();

  /// Demande au client la permission d'afficher des notifications ; `true`
  /// si elle est accordée.
  Future<bool> demanderPermissionNotifications();
}

/// Implémentation réelle par `MethodChannel` (Android).
class NotificationTelechargementAndroid implements NotificationTelechargement {
  /// Crée l'accès au canal.
  const NotificationTelechargementAndroid();

  /// Nom du canal, identique à celui déclaré côté Kotlin.
  static const String nomCanal =
      'bibliotheque_perso/notification_telechargement';

  /// Méthode qui affiche la notification.
  static const String methodeDemarrer = 'demarrer';

  /// Méthode qui met à jour la notification.
  static const String methodeMettreAJour = 'mettreAJour';

  /// Méthode qui retire la notification.
  static const String methodeArreter = 'arreter';

  /// Méthode qui dit si les notifications sont permises.
  static const String methodeNotificationsPermises = 'notificationsPermises';

  /// Méthode qui demande la permission d'afficher des notifications.
  static const String methodeDemanderPermission =
      'demanderPermissionNotifications';

  static const MethodChannel _canal = MethodChannel(nomCanal);

  /// Un seul avertissement par session : la notification est mise à jour
  /// après chaque chapitre, une ligne à chaque échec noierait le journal.
  static bool _erreurJournalisee = false;

  @override
  Future<bool> demarrer({required String titre, required String texte}) =>
      _appeler(methodeDemarrer, <String, Object>{
        'titre': titre,
        'texte': texte,
      });

  @override
  Future<bool> mettreAJour({
    required String titre,
    required String texte,
    required int fait,
    required int total,
  }) => _appeler(methodeMettreAJour, <String, Object>{
    'titre': titre,
    'texte': texte,
    'fait': fait,
    'total': total,
  });

  @override
  Future<bool> arreter() => _appeler(methodeArreter);

  @override
  Future<bool> notificationsPermises() =>
      _appeler(methodeNotificationsPermises);

  @override
  Future<bool> demanderPermissionNotifications() =>
      _appeler(methodeDemanderPermission);

  /// Appelle [methode] ; `true` seulement si le côté natif répond `true`.
  Future<bool> _appeler(
    String methode, [
    Map<String, Object>? arguments,
  ]) async {
    try {
      return await _canal.invokeMethod<Object?>(methode, arguments) == true;
    } on MissingPluginException catch (erreur) {
      // Canal absent (tâche de fond, autre plateforme, ancienne version du
      // code natif) : sans notification, rien d'autre ne change.
      _journaliserUneFois(methode, erreur.message ?? 'canal absent');
      return false;
    } on PlatformException catch (erreur) {
      _journaliserUneFois(methode, erreur.code);
      return false;
    } on Object catch (erreur) {
      _journaliserUneFois(methode, erreur);
      return false;
    }
  }

  static void _journaliserUneFois(String methode, Object erreur) {
    if (_erreurJournalisee) return;
    _erreurJournalisee = true;
    Journal.actuel.avertissement(
      CategorieJournal.telechargement,
      'Notification des téléchargements indisponible ($methode) : $erreur',
    );
  }
}
