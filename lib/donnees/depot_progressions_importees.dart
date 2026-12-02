/// Dépôt des progressions de lecture importées en attente (migration 16,
/// ticket #2).
library;

import 'package:sqflite/sqflite.dart';

import '../modeles/erreur_base_de_donnees.dart';
import '../modeles/progression_importee.dart';
import 'depot_chapitres.dart';
import 'gestionnaire_transactions.dart';

/// Accès à la table `progressions_importees` : au plus une progression en
/// attente par titre.
///
/// Usage prévu par la couche services :
/// 1. à l'import JSON, pour chaque titre dont `dernierChapitreLu` est
///    présent : [enregistrerProgressionImportee], puis
///    [marquerLusSelonProgressionImportee] (appliquée tout de suite si le
///    titre a déjà des chapitres, sinon gardée) ;
/// 2. après chaque enregistrement de chapitres d'un titre (mise à jour
///    depuis le site) : [marquerLusSelonProgressionImportee] pour ce titre
///    (ou pour chaque titre de [chargerProgressionsImportees]).
class DepotProgressionsImportees {
  /// Crée le dépôt sur une base déjà ouverte.
  const DepotProgressionsImportees(this._baseDeDonnees);

  final Database _baseDeDonnees;

  /// Progression en attente du titre [idTitre], ou `null`.
  ///
  /// [executeur] : transaction en cours ; `null` : la base.
  Future<ProgressionImportee?> chargerProgressionImportee(
    int idTitre, {
    DatabaseExecutor? executeur,
  }) async {
    final lignes = await (executeur ?? _baseDeDonnees).query(
      'progressions_importees',
      where: 'id_titre = ?',
      whereArgs: <Object?>[idTitre],
      limit: 1,
    );
    return lignes.isEmpty ? null : ProgressionImportee.depuisMap(lignes.first);
  }

  /// Toutes les progressions en attente, par identifiant de titre croissant.
  Future<List<ProgressionImportee>> chargerProgressionsImportees() async {
    final lignes = await _baseDeDonnees.query(
      'progressions_importees',
      orderBy: 'id_titre',
    );
    return lignes.map(ProgressionImportee.depuisMap).toList();
  }

  /// Enregistre [progression] (remplace celle du même titre, s'il y en a
  /// une : le dernier import l'emporte).
  ///
  /// [executeur] : transaction en cours (import « tout ou rien », voir
  /// `GestionnaireTransactions`) ; `null` : la base. Lève une
  /// [ErreurBaseDeDonnees] si le titre n'existe pas ou si l'écriture échoue.
  Future<void> enregistrerProgressionImportee(
    ProgressionImportee progression, {
    DatabaseExecutor? executeur,
  }) async {
    try {
      // INSERT OR REPLACE sur id_titre UNIQUE : une seule ligne par titre,
      // écrite en une instruction.
      await (executeur ?? _baseDeDonnees).insert(
        'progressions_importees',
        progression.versMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } on DatabaseException catch (erreur) {
      throw ErreurBaseDeDonnees(
        "Impossible d'enregistrer la progression importée du titre "
        'n°${progression.idTitre}.',
        cause: erreur,
      );
    }
  }

  /// Supprime la progression en attente du titre [idTitre] ; renvoie `true`
  /// si elle existait.
  ///
  /// [executeur] : transaction en cours ; `null` : la base.
  Future<bool> supprimerProgressionImportee(
    int idTitre, {
    DatabaseExecutor? executeur,
  }) async {
    final supprimees = await (executeur ?? _baseDeDonnees).delete(
      'progressions_importees',
      where: 'id_titre = ?',
      whereArgs: <Object?>[idTitre],
    );
    return supprimees > 0;
  }

  /// Applique la progression en attente du titre [idTitre], en une
  /// transaction (chapitres et progression) :
  ///
  /// - aucune progression en attente : renvoie `null`, rien n'est écrit ;
  /// - le titre n'a encore aucun chapitre : renvoie `null`, la progression
  ///   est **gardée** (elle sera appliquée à l'arrivée des chapitres) ;
  /// - sinon, si la progression locale est en retard (aucun chapitre lu, ou
  ///   plus grand numéro lu < numéro importé), les chapitres de numéro ≤
  ///   numéro importé sont marqués lus ([DepotChapitres.marquerLusJusqua] :
  ///   jamais de lu repassé en non lu, oneshots de numéro 0 exclus) ; la
  ///   progression est ensuite supprimée dans tous les cas (en avance ou
  ///   appliquée) et la méthode renvoie le nombre de chapitres marqués
  ///   (0 si la progression locale était déjà à jour).
  ///
  /// [parLangue] : si `true` et que la progression a une langue, la
  /// comparaison et le marquage ne portent que sur les chapitres de cette
  /// langue. Par défaut, toutes les langues, comme le marquage « lus
  /// jusqu'ici » de la fiche du titre.
  ///
  /// [executeur] : transaction en cours ; `null` : transaction propre à cet
  /// appel. Lève une [ErreurBaseDeDonnees] si l'écriture échoue.
  Future<int?> marquerLusSelonProgressionImportee(
    int idTitre, {
    bool parLangue = false,
    DatabaseExecutor? executeur,
  }) async {
    final chapitres = DepotChapitres(_baseDeDonnees);
    try {
      return await GestionnaireTransactions.executerAtomiquement(
        _baseDeDonnees,
        executeur,
        (txn) async {
          final progression = await chargerProgressionImportee(
            idTitre,
            executeur: txn,
          );
          if (progression == null) {
            return null;
          }
          if (await chapitres.compterChapitres(idTitre, executeur: txn) == 0) {
            return null;
          }
          final langue = parLangue ? progression.langue : null;
          final maxLu = await chapitres.chargerNumeroMaxLu(
            idTitre,
            langue: langue,
            executeur: txn,
          );
          var marques = 0;
          if (maxLu == null || maxLu < progression.numero) {
            marques = await chapitres.marquerLusJusqua(
              idTitre,
              progression.numero,
              langue: langue,
              executeur: txn,
            );
          }
          await supprimerProgressionImportee(idTitre, executeur: txn);
          return marques;
        },
      );
    } on DatabaseException catch (erreur) {
      throw ErreurBaseDeDonnees(
        "Impossible d'appliquer la progression importée du titre "
        'n°$idTitre.',
        cause: erreur,
      );
    }
  }
}
