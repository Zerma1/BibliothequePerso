/// Lectures groupées des dépôts (ticket #21, bibliothèques de plus de 700
/// titres) : résultats identiques aux lectures unitaires, découpage en lots
/// au-delà de la limite de paramètres SQLite et plans de requête servis par
/// des index.
library;

import 'package:bibliotheque_perso/donnees/depot_chapitres.dart';
import 'package:bibliotheque_perso/donnees/depot_sources.dart';
import 'package:bibliotheque_perso/donnees/depot_telechargements.dart';
import 'package:bibliotheque_perso/donnees/depot_titres.dart';
import 'package:bibliotheque_perso/donnees/depot_titres_sources.dart';
import 'package:bibliotheque_perso/donnees/lots_sql.dart';
import 'package:bibliotheque_perso/modeles/chapitre.dart';
import 'package:bibliotheque_perso/modeles/constantes.dart';
import 'package:bibliotheque_perso/modeles/source.dart';
import 'package:bibliotheque_perso/modeles/telechargement.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'outils_tests_donnees.dart';

/// Seconde source, pour les sites secondaires.
const Source _sourceMadara = Source(
  nom: 'Madara',
  urlBase: 'https://madara.example',
  typeSource: TypeSource.madara,
  langueParDefaut: 'fr',
);

/// Lignes « detail » du plan de [sql] avec [arguments].
Future<List<String>> _plan(
  Database base,
  String sql, [
  List<Object?> arguments = const <Object?>[],
]) async {
  final lignes = await base.rawQuery('EXPLAIN QUERY PLAN $sql', arguments);
  return <String>[for (final ligne in lignes) '${ligne['detail']}'];
}

/// Vrai si une étape du plan parcourt une table entière sans index
/// (`SCAN x` ou `SCAN TABLE x`, sans `USING`).
bool _aUnParcoursComplet(List<String> plan) =>
    plan.any((etape) => etape.startsWith('SCAN ') && !etape.contains('USING'));

void main() {
  late Database base;
  late DepotChapitres depotChapitres;
  late DepotTitres depotTitres;
  late DepotTitresSources depotTitresSources;
  late DepotTelechargements depotTelechargements;
  late int idSourceA;
  late int idSourceB;
  late DateTime instant;

  DateTime horloge() {
    instant = instant.add(const Duration(seconds: 1));
    return instant;
  }

  Future<int> creerTitre(String nom) async {
    return (await depotTitres.enregistrerTitre(
      Titre(
        idSource: idSourceA,
        urlTitre: 'https://mangadex.org/title/$nom',
        nom: nom,
        typeTitre: TypeTitre.manga,
      ),
    )).id!;
  }

  setUp(() async {
    instant = DateTime.utc(2026, 12, 6, 12);
    base = await ouvrirBaseDeTest();
    depotChapitres = DepotChapitres(base);
    depotTitres = DepotTitres(base);
    depotTitresSources = DepotTitresSources(base);
    depotTelechargements = DepotTelechargements(base, horloge: horloge);
    final depotSources = DepotSources(base);
    idSourceA = (await depotSources.enregistrerSource(sourceMangaDex)).id!;
    idSourceB = (await depotSources.enregistrerSource(_sourceMadara)).id!;
  });

  tearDown(() async {
    await base.close();
  });

  group('decouperEnLots', () {
    test('découpe dans l\'ordre, dernier lot plus court', () {
      expect(
        decouperEnLots(<int>[1, 2, 3, 4, 5], taille: 2).toList(),
        <List<int>>[
          <int>[1, 2],
          <int>[3, 4],
          <int>[5],
        ],
      );
      expect(decouperEnLots(<int>[], taille: 2), isEmpty);
      expect(
        () => decouperEnLots(<int>[1], taille: 0).toList(),
        throwsArgumentError,
      );
    });

    test('marqueursSql ne produit que des ?', () {
      expect(marqueursSql(3), '?, ?, ?');
      expect(marqueursSql(0), '');
    });
  });

  group('DepotChapitres.chargerDerniersChapitresParus', () {
    late List<int> idsTitres;

    setUp(() async {
      final dateDetection = DateTime.utc(2026, 1, 1);
      Chapitre chapitre(
        int idTitre,
        String cle,
        double numero,
        String langue,
        DateTime? publication,
      ) => Chapitre(
        idTitre: idTitre,
        urlChapitre: 'https://mangadex.org/chapter/$cle',
        nom: 'Chapitre $cle',
        numero: numero,
        langue: langue,
        datePublication: publication,
      );

      final t1 = await creerTitre('un');
      final t2 = await creerTitre('deux');
      final t3 = await creerTitre('trois');
      final t4 = await creerTitre('quatre');
      final t5 = await creerTitre('cinq');
      idsTitres = <int>[t1, t2, t3, t4, t5];
      await depotChapitres.enregistrerChapitres(<Chapitre>[
        // Titre 1 : langues de casse variée, égalités de date (départage
        // par numéro puis par identifiant), un chapitre sans date de
        // publication (date de détection, plus ancienne).
        chapitre(t1, '1a', 1, 'en', DateTime.utc(2026, 3, 1)),
        chapitre(t1, '1b', 2, 'EN', DateTime.utc(2026, 3, 5)),
        chapitre(t1, '1c', 3, 'en', DateTime.utc(2026, 3, 5)),
        chapitre(t1, '1d', 3, 'en', DateTime.utc(2026, 3, 5)),
        chapitre(t1, '1e', 9, 'fr', DateTime.utc(2026, 4, 1)),
        chapitre(t1, '1f', 0.5, 'en', null),
        // Titre 2 : seulement du français, dont un plus récent sans date de
        // publication.
        chapitre(t2, '2a', 1, 'fr', DateTime.utc(2025, 6, 1)),
        chapitre(t2, '2b', 2, 'fr', null),
        // Titre 3 : chapitres sans aucune date (mise à NULL plus bas).
        chapitre(t3, '3a', 1, 'en', null),
        // Titre 5 : variante régionale, casse différente.
        chapitre(t5, '5a', 1, 'pt-BR', DateTime.utc(2026, 2, 2)),
        chapitre(t5, '5b', 2, 'pt-br', DateTime.utc(2026, 2, 1)),
        chapitre(t5, '5c', 3, 'pt', DateTime.utc(2026, 5, 1)),
      ], dateDetection: dateDetection);
      await base.rawUpdate(
        'UPDATE chapitres SET date_publication = NULL, date_detection = NULL '
        'WHERE id_titre = ?',
        <Object?>[t3],
      );
    });

    const jeuxDeLangues = <List<String>>[
      <String>['en'],
      <String>['EN', ' fr '],
      <String>['fr'],
      <String>['pt-br'],
      <String>['pt', 'PT-BR'],
      <String>['ja'],
      <String>[],
      <String>['  '],
    ];

    test('même résultat que chargerDernierChapitreParu, jeu par jeu', () async {
      for (final langues in jeuxDeLangues) {
        final groupe = await depotChapitres.chargerDerniersChapitresParus(
          <int, List<String>>{for (final id in idsTitres) id: langues},
        );
        final unitaire = <int, Chapitre>{
          for (final id in idsTitres)
            id: ?await depotChapitres.chargerDernierChapitreParu(id, langues),
        };
        expect(groupe, unitaire, reason: 'langues $langues');
      }
    });

    test('même résultat avec des langues différentes par titre', () async {
      final languesParTitre = <int, List<String>>{
        for (var i = 0; i < idsTitres.length; i++)
          idsTitres[i]: jeuxDeLangues[i % jeuxDeLangues.length],
        // Titre inexistant : absent du résultat, comme en unitaire.
        999999: <String>['en'],
      };
      final groupe = await depotChapitres.chargerDerniersChapitresParus(
        languesParTitre,
      );
      final unitaire = <int, Chapitre>{
        for (final MapEntry(key: id, value: langues) in languesParTitre.entries)
          id: ?await depotChapitres.chargerDernierChapitreParu(id, langues),
      };
      expect(groupe, unitaire);
      // Contrôle de vraisemblance : le départage donne le plus grand numéro
      // puis le plus grand identifiant (chapitre « 1d »).
      final premier = (await depotChapitres.chargerDerniersChapitresParus(
        <int, List<String>>{
          idsTitres[0]: <String>['en'],
        },
      ))[idsTitres[0]];
      expect(premier?.urlChapitre, 'https://mangadex.org/chapter/1d');
    });

    test('liste vide : résultat vide', () async {
      expect(
        await depotChapitres.chargerDerniersChapitresParus(
          <int, List<String>>{},
        ),
        isEmpty,
      );
    });
  });

  group('DepotChapitres.chargerChapitresAvecTitre', () {
    test('chapitres et nom du titre, ordre demandé, absents ignorés', () async {
      final t1 = await creerTitre('Premier');
      final t2 = await creerTitre('Second');
      await depotChapitres.enregistrerChapitres(<Chapitre>[
        Chapitre(
          idTitre: t1,
          urlChapitre: 'https://mangadex.org/chapter/p1',
          nom: 'Chapitre 1',
          numero: 1,
        ),
        Chapitre(
          idTitre: t2,
          urlChapitre: 'https://mangadex.org/chapter/s1',
          nom: 'Chapitre 1',
          numero: 1,
        ),
      ]);
      final c1 = (await depotChapitres.chargerChapitres(t1)).single;
      final c2 = (await depotChapitres.chargerChapitres(t2)).single;

      final resultat = await depotChapitres.chargerChapitresAvecTitre(<int>[
        c2.id!,
        424242,
        c1.id!,
        c2.id!,
      ]);
      expect(resultat.keys.toList(), <int>[c2.id!, c1.id!]);
      expect(resultat[c1.id!]!.chapitre, c1);
      expect(resultat[c1.id!]!.nomTitre, 'Premier');
      expect(resultat[c2.id!]!.chapitre, c2);
      expect(resultat[c2.id!]!.nomTitre, 'Second');
      expect(await depotChapitres.chargerChapitresAvecTitre(<int>[]), isEmpty);
    });
  });

  group('DepotTitresSources : lectures groupées des sites', () {
    test('chargerLiensTitres et compterSitesLisibles égalent la lecture '
        'unitaire', () async {
      final seul = await creerTitre('seul');
      final deux = await creerTitre('deux-sites');
      final lienSeul = await creerTitre('lien-seul');
      await depotTitresSources.ajouterSourceSecondaire(
        deux,
        idSourceB,
        'https://madara.example/deux',
        dateAjout: DateTime.utc(2026, 2, 1),
      );
      await depotTitresSources.ajouterSourceSecondaire(
        lienSeul,
        idSourceB,
        'https://madara.example/lien-seul',
        lienSeul: true,
      );
      final ids = <int>[seul, deux, lienSeul, 777777];

      final liens = await depotTitresSources.chargerLiensTitres(ids);
      final comptes = await depotTitresSources.compterSitesLisibles(ids);
      for (final id in ids) {
        final unitaire = await depotTitresSources.chargerLiensTitre(id);
        expect(liens[id] ?? const [], unitaire, reason: 'titre $id');
        // Même test que ServiceBibliotheque._aPlusieursSites.
        final plusieursSites =
            unitaire.where((lien) => !lien.estLienSeul).length > 1;
        expect(comptes[id]! > 1, plusieursSites, reason: 'titre $id');
      }
      expect(liens.containsKey(777777), isFalse);
      expect(comptes, <int, int>{seul: 1, deux: 2, lienSeul: 1, 777777: 0});
    });
  });

  group('DepotTelechargements : lectures groupées', () {
    late int t1;
    late int t2;
    late List<int> chapitresT1;
    late List<int> chapitresT2;

    setUp(() async {
      t1 = await creerTitre('file-un');
      t2 = await creerTitre('file-deux');
      for (final (idTitre, cle) in <(int, String)>[(t1, 'u'), (t2, 'd')]) {
        await depotChapitres.enregistrerChapitres(<Chapitre>[
          for (var n = 1; n <= 3; n++)
            Chapitre(
              idTitre: idTitre,
              urlChapitre: 'https://mangadex.org/chapter/$cle$n',
              nom: 'Chapitre $n',
              numero: n.toDouble(),
            ),
        ]);
      }
      chapitresT1 = (await depotChapitres.chargerChapitres(t1))
          .map((c) => c.id!)
          .toList();
      chapitresT2 = (await depotChapitres.chargerChapitres(t2))
          .map((c) => c.id!)
          .toList();
      // File entrelacée : t1-3, t2-1, t1-1, t2-2.
      for (final id in <int>[
        chapitresT1[2],
        chapitresT2[0],
        chapitresT1[0],
        chapitresT2[1],
      ]) {
        await depotTelechargements.ajouterEnFile(id);
      }
    });

    test('chargerFileTitre : seulement le titre, ordre de la file', () async {
      final fileT1 = await depotTelechargements.chargerFileTitre(t1);
      expect(fileT1.map((t) => t.idChapitre), <int>[
        chapitresT1[2],
        chapitresT1[0],
      ]);
      final complete = await depotTelechargements.chargerFile();
      expect(
        fileT1,
        complete.where((t) => chapitresT1.contains(t.idChapitre)).toList(),
      );

      final premier = fileT1.first;
      await depotTelechargements.enregistrerStatut(
        premier.id!,
        StatutTelechargement.echec,
        messageErreur: 'Erreur réseau',
      );
      final echecs = await depotTelechargements.chargerFileTitre(
        t1,
        statuts: <StatutTelechargement>{StatutTelechargement.echec},
      );
      expect(echecs.map((t) => t.idChapitre), <int>[chapitresT1[2]]);
      expect(
        await depotTelechargements.chargerFileTitre(
          t1,
          statuts: <StatutTelechargement>{},
        ),
        isEmpty,
      );
      expect(await depotTelechargements.chargerFileTitre(123456), isEmpty);
    });

    test('compterParStatut : tous les statuts, 0 par défaut', () async {
      final file = await depotTelechargements.chargerFile();
      await depotTelechargements.enregistrerStatut(
        file[0].id!,
        StatutTelechargement.termine,
      );
      await depotTelechargements.enregistrerStatut(
        file[1].id!,
        StatutTelechargement.echec,
      );
      expect(
        await depotTelechargements.compterParStatut(),
        <StatutTelechargement, int>{
          StatutTelechargement.enAttente: 2,
          StatutTelechargement.enCours: 0,
          StatutTelechargement.termine: 1,
          StatutTelechargement.echec: 1,
        },
      );
    });

    test('chargerParChapitres égale chargerParChapitre', () async {
      final ids = <int>[...chapitresT1, ...chapitresT2, 555555];
      final groupe = await depotTelechargements.chargerParChapitres(ids);
      final unitaire = <int, Telechargement>{
        for (final id in ids)
          id: ?await depotTelechargements.chargerParChapitre(id),
      };
      expect(groupe, unitaire);
      expect(groupe.length, 4);
    });
  });

  group('Grandes bibliothèques : lots au-delà de la limite SQLite', () {
    test('plus de ${tailleMaxLotParametresSql * 2} titres', () async {
      const nombre = tailleMaxLotParametresSql * 2 + 37;
      // Insertions directes (plus rapides que le dépôt) : les déclencheurs
      // de la migration 7 créent le site principal et la source du
      // chapitre.
      final lot = base.batch();
      for (var i = 0; i < nombre; i++) {
        lot.rawInsert(
          'INSERT INTO titres (id_source, url_titre, nom, type_titre) '
          'VALUES (?, ?, ?, ?)',
          <Object?>[
            idSourceA,
            'https://mangadex.org/title/g$i',
            'G$i',
            'manga',
          ],
        );
      }
      await lot.commit(noResult: true);
      final idsTitres = <int>[
        for (final ligne in await base.rawQuery(
          'SELECT id FROM titres ORDER BY id',
        ))
          ligne['id']! as int,
      ];
      final chapitres = base.batch();
      for (final id in idsTitres) {
        chapitres.rawInsert(
          'INSERT INTO chapitres (id_titre, url_chapitre, nom, numero, '
          'langue, date_publication) VALUES (?, ?, ?, ?, ?, ?)',
          <Object?>[id, 'https://mangadex.org/chapter/g$id', 'C', 1, 'en', id],
        );
      }
      await chapitres.commit(noResult: true);
      final idsChapitres = <int>[
        for (final ligne in await base.rawQuery(
          'SELECT id FROM chapitres ORDER BY id',
        ))
          ligne['id']! as int,
      ];
      expect(idsTitres, hasLength(nombre));

      final derniers = await depotChapitres.chargerDerniersChapitresParus(
        <int, List<String>>{
          for (final id in idsTitres) id: <String>['en'],
        },
      );
      expect(derniers, hasLength(nombre));
      expect(derniers.entries.every((e) => e.value.idTitre == e.key), isTrue);

      final avecTitre = await depotChapitres.chargerChapitresAvecTitre(
        idsChapitres,
      );
      expect(avecTitre.keys.toList(), idsChapitres);
      expect(avecTitre.values.first.nomTitre, 'G0');

      final comptes = await depotTitresSources.compterSitesLisibles(idsTitres);
      expect(comptes.values.every((n) => n == 1), isTrue);
      expect(
        await depotTitresSources.chargerLiensTitres(idsTitres),
        hasLength(nombre),
      );

      await depotTelechargements.ajouterPlusieursEnFile(idsChapitres);
      expect(
        await depotTelechargements.chargerParChapitres(idsChapitres),
        hasLength(nombre),
      );
    });
  });

  // Plans de requête : mêmes textes SQL que les dépôts (à tenir à jour avec
  // eux). Aucun nouvel index n'est nécessaire : ces tests vérifient que les
  // index existants (migrations 1, 2 et 7) servent bien chaque lecture.
  group('Plans de requête (EXPLAIN QUERY PLAN)', () {
    test('comptage par statut : index couvrant de la migration 2', () async {
      final plan = await _plan(
        base,
        'SELECT statut, COUNT(*) AS nombre FROM telechargements '
        'GROUP BY statut',
      );
      expect(plan.join('\n'), contains('index_telechargements_statut'));
      expect(_aUnParcoursComplet(plan), isFalse, reason: plan.join('\n'));
    });

    test(
      'file d\'un titre : index de chapitres puis UNIQUE id_chapitre',
      () async {
        final plan = await _plan(
          base,
          'SELECT t.* FROM chapitres c '
          'CROSS JOIN telechargements t ON t.id_chapitre = c.id '
          'WHERE c.id_titre = ? AND t.statut IN (?) '
          'ORDER BY t.date_ajout, t.id',
          <Object?>[1, 'echec'],
        );
        final texte = plan.join('\n');
        // Départ par les chapitres du titre, pas par l'index des statuts.
        expect(plan.first, contains('index_chapitres_titre'), reason: texte);
        expect(texte, contains('sqlite_autoindex_telechargements'));
        expect(_aUnParcoursComplet(plan), isFalse, reason: texte);
      },
    );

    test('dernier chapitre paru groupé : index id_titre et clés '
        'primaires', () async {
      final plan = await _plan(
        base,
        'SELECT c.* FROM chapitres c WHERE c.id IN ('
        'SELECT (SELECT d.id FROM chapitres d '
        'WHERE d.id_titre = t.id '
        'AND lower(d.langue) IN (?, ?) '
        'AND COALESCE(d.date_publication, d.date_detection) IS NOT NULL '
        'ORDER BY COALESCE(d.date_publication, d.date_detection) DESC, '
        'd.numero DESC, d.id DESC LIMIT 1) '
        'FROM titres t WHERE t.id IN (?, ?, ?))',
        <Object?>['en', 'fr', 1, 2, 3],
      );
      final texte = plan.join('\n');
      expect(texte, contains('index_chapitres_titre'));
      expect(_aUnParcoursComplet(plan), isFalse, reason: texte);
    });

    test('chapitres avec titre : clés primaires', () async {
      final plan = await _plan(
        base,
        'SELECT c.*, t.nom AS nom_titre '
        'FROM chapitres c JOIN titres t ON t.id = c.id_titre '
        'WHERE c.id IN (?, ?)',
        <Object?>[1, 2],
      );
      expect(_aUnParcoursComplet(plan), isFalse, reason: plan.join('\n'));
    });

    test('sites par titre : index UNIQUE (id_titre, id_source)', () async {
      final plans = <List<String>>[
        await _plan(
          base,
          'SELECT id_titre, COUNT(*) AS nombre FROM titres_sources '
          'WHERE lien_seul = ? AND id_titre IN (?, ?) GROUP BY id_titre',
          <Object?>[valeurSqlFaux, 1, 2],
        ),
        await _plan(
          base,
          'SELECT * FROM titres_sources WHERE id_titre IN (?, ?) '
          'ORDER BY id_titre, est_principale DESC, date_ajout, id',
          <Object?>[1, 2],
        ),
      ];
      for (final plan in plans) {
        expect(_aUnParcoursComplet(plan), isFalse, reason: plan.join('\n'));
      }
    });
  });
}
