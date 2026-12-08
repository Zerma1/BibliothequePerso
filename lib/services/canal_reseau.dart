/// Canal natif Android `bibliotheque_perso/reseau` (version 0.7.0, ticket
/// #15 « Télécharger seulement en Wi-Fi ») : type du réseau utilisé en ce
/// moment, pour que la file de téléchargement attende un réseau non facturé
/// quand le client l'a demandé.
///
/// Contrat (côté natif : code Kotlin de `android/`, écrit par
/// integrateur-plateformes) :
/// - `lireTypeReseau` → `String` : `'non_facture'` (Wi-Fi ou Ethernet non
///   facturé à l'usage), `'facture'` (données mobiles, point d'accès facturé)
///   ou `'aucun'` (pas de réseau).
///
/// Aucun nouveau paquet (choix du client) : un `MethodChannel` suffit.
library;

import 'package:flutter/services.dart'
    show MethodChannel, MissingPluginException, PlatformException;

import '../modeles/journal.dart';

/// Type du réseau actif, vu par l'application.
enum TypeReseau {
  /// Wi-Fi ou Ethernet non facturé à l'usage : téléchargement permis.
  nonFacture,

  /// Données mobiles ou point d'accès facturé à l'usage.
  facture,

  /// Aucun réseau.
  aucun,

  /// Canal absent (autre plateforme, tâche de fond Android sans le code
  /// natif) ou réponse inattendue.
  inconnu,
}

/// Accès au type de réseau, remplaçable dans les tests.
abstract interface class CanalReseau {
  /// Type du réseau actif. Ne lève jamais : toute erreur donne
  /// [TypeReseau.inconnu].
  Future<TypeReseau> lireTypeReseau();
}

/// Implémentation réelle par `MethodChannel` (Android seulement).
class CanalReseauAndroid implements CanalReseau {
  /// Crée l'accès au canal.
  const CanalReseauAndroid();

  /// Nom du canal, identique à celui déclaré côté Kotlin.
  static const String nomCanal = 'bibliotheque_perso/reseau';

  /// Nom de la méthode native.
  static const String methodeLireTypeReseau = 'lireTypeReseau';

  static const MethodChannel _canal = MethodChannel(nomCanal);

  @override
  Future<TypeReseau> lireTypeReseau() async {
    final Object? reponse;
    try {
      reponse = await _canal.invokeMethod<Object?>(methodeLireTypeReseau);
    } on MissingPluginException {
      // Attendu hors de l'application Android au premier plan (tâche de fond,
      // autre plateforme) : pas d'avertissement, la file décide seule.
      return TypeReseau.inconnu;
    } on PlatformException catch (erreur) {
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Type de réseau illisible (${erreur.code})',
      );
      return TypeReseau.inconnu;
    } on Object catch (erreur) {
      // Jamais d'exception vers la file : un réseau inconnu laisse
      // télécharger (la contrainte Wi-Fi de la tâche de fond reste en place).
      Journal.actuel.avertissement(
        CategorieJournal.telechargement,
        'Type de réseau illisible',
        erreur: erreur,
      );
      return TypeReseau.inconnu;
    }
    return typeDepuisTexte(reponse);
  }

  /// Traduit la réponse du côté natif ; toute autre valeur donne
  /// [TypeReseau.inconnu].
  static TypeReseau typeDepuisTexte(Object? reponse) => switch (reponse) {
    'non_facture' => TypeReseau.nonFacture,
    'facture' => TypeReseau.facture,
    'aucun' => TypeReseau.aucun,
    _ => TypeReseau.inconnu,
  };
}
