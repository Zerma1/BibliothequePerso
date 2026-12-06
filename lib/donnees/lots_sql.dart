/// Outils des lectures groupées : découpage des listes d'identifiants en lots
/// pour les requêtes `IN (…)` (ticket #21, grandes bibliothèques).
library;

import '../modeles/constantes.dart';

/// Découpe [valeurs] en lots consécutifs d'au plus [taille] éléments, dans
/// l'ordre donné ; aucun lot si [valeurs] est vide.
///
/// Les anciennes versions de SQLite (certains Android) refusent plus de 999
/// paramètres `?` par requête : une liste d'identifiants est donc lue en
/// plusieurs requêtes. Lève une [ArgumentError] si [taille] n'est pas
/// strictement positive.
Iterable<List<T>> decouperEnLots<T>(
  List<T> valeurs, {
  int taille = tailleMaxLotParametresSql,
}) sync* {
  if (taille <= 0) {
    throw ArgumentError.value(taille, 'taille');
  }
  for (var debut = 0; debut < valeurs.length; debut += taille) {
    final fin = debut + taille < valeurs.length
        ? debut + taille
        : valeurs.length;
    yield valeurs.sublist(debut, fin);
  }
}

/// Marqueurs de paramètres `?, ?, ?` pour une clause `IN (…)` de [nombre]
/// valeurs.
///
/// Seuls des `?` sont produits : les valeurs elles-mêmes sont toujours
/// passées en paramètres, jamais concaténées dans le SQL.
String marqueursSql(int nombre) => List<String>.filled(nombre, '?').join(', ');
