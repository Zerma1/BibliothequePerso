// Tests de l'analyseur des notes de mise à jour et de EtatNotesDeVersion.
import 'dart:async';
import 'dart:io';

import 'package:bibliotheque_perso/etat/etat_notes_de_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('analyserNotesDeVersion', () {
    test('titres, dates, puces et gras', () {
      const texte = '''
## 0.4.1 (2026-12-02)

- **Mes tickets** (Paramètres) : signalez un bug.
- Corrigé : plus de **plantage** ni de **lenteur**.

## 0.3.3 (2026-11-27)

- **Nouveau logo**.
''';
      final notes = analyserNotesDeVersion(texte);

      expect(notes, hasLength(2));
      expect(notes[0].version, '0.4.1');
      expect(notes[0].date, DateTime(2026, 12, 2));
      expect(notes[0].lignes, hasLength(2));
      expect(notes[0].lignes[0].estPuce, isTrue);
      expect(notes[0].lignes[0].segments, const <SegmentNote>[
        SegmentNote('Mes tickets', estGras: true),
        SegmentNote(' (Paramètres) : signalez un bug.'),
      ]);
      expect(notes[0].lignes[1].segments, const <SegmentNote>[
        SegmentNote('Corrigé : plus de '),
        SegmentNote('plantage', estGras: true),
        SegmentNote(' ni de '),
        SegmentNote('lenteur', estGras: true),
        SegmentNote('.'),
      ]);
      expect(notes[1].version, '0.3.3');
      expect(notes[1].lignes.single.texteBrut, 'Nouveau logo.');
    });

    test('la version la plus récente en haut, même si le fichier est dans '
        'le désordre (0.10.0 après 0.9.2)', () {
      const texte =
          '## 0.9.2 (2026-01-01)\n- a\n'
          '## 0.10.0 (2026-02-01)\n- b\n'
          '## 0.1.0 (2025-01-01)\n- c\n';
      final versions = analyserNotesDeVersion(texte)
          .map((n) => n.version)
          .toList();

      expect(versions, <String>['0.10.0', '0.9.2', '0.1.0']);
    });

    test('une section sans numéro passe en tête sans casser le tri', () {
      const texte =
          '## 0.1.0 (2025-01-01)\n- a\n'
          '## Prochaine version\n- b\n'
          '## 0.2.0 (2025-02-01)\n- c\n';
      final notes = analyserNotesDeVersion(texte);

      expect(notes, hasLength(3));
      expect(notes.first.version, isNot(contains('0.')));
      expect(notes[1].version, '0.2.0');
      expect(notes[2].version, '0.1.0');
    });

    test('texte vide ou sans titre « ## » : aucune version', () {
      expect(analyserNotesDeVersion(''), isEmpty);
      expect(analyserNotesDeVersion('   \n\n'), isEmpty);
      expect(analyserNotesDeVersion('# Notes\n- sans version\n'), isEmpty);
    });

    test('titre sans date, paragraphe, suite de puce en retrait, fins de '
        'ligne Windows', () {
      const texte =
          '# Notes de version\r\n'
          '## Prochaine version\r\n'
          'Texte libre.\r\n'
          '- début\r\n'
          '  suite\r\n';
      final note = analyserNotesDeVersion(texte).single;

      expect(note.version, 'Prochaine version');
      expect(note.date, isNull);
      expect(note.lignes[0].estPuce, isFalse);
      expect(note.lignes[0].texteBrut, 'Texte libre.');
      expect(note.lignes[1].estPuce, isTrue);
      expect(note.lignes[1].texteBrut, 'début suite');
    });

    test('à début égal, la version la plus longue est la plus récente, et '
        'chaque nombre est comparé comme un entier (0.9.10 avant 0.9.2)', () {
      const texte =
          '## 1.0 (2026-01-01)\n- a\n'
          '## 1.0.1 (2026-01-02)\n- b\n'
          '## 0.10.0 (2025-12-01)\n- c\n'
          '## 0.9.10 (2025-11-01)\n- d\n'
          '## 0.9.2 (2025-10-01)\n- e\n';
      expect(analyserNotesDeVersion(texte).map((n) => n.version), <String>[
        '1.0.1',
        '1.0',
        '0.10.0',
        '0.9.10',
        '0.9.2',
      ]);
    });

    test("le fichier réel assets/notes_de_version.md s'analyse sans perdre "
        'de ligne', () {
      final texte = File('assets/notes_de_version.md').readAsStringSync();
      final notes = analyserNotesDeVersion(texte);

      expect(notes, isNotEmpty);
      // Chaque section est une version datée X.Y.Z.
      for (final note in notes) {
        expect(note.version, matches(RegExp(r'^\d+\.\d+\.\d+$')));
        expect(note.date, isNotNull, reason: note.version);
        expect(note.lignes, isNotEmpty, reason: note.version);
      }
      // Rangées de la plus récente à la plus ancienne.
      final dates = notes.map((n) => n.date!).toList();
      for (var i = 1; i < dates.length; i++) {
        expect(dates[i].isAfter(dates[i - 1]), isFalse);
      }
      // Aucune ligne perdue : chaque ligne non vide qui n'est pas un titre
      // « ## » se retrouve, sans « - » ni « ** », dans une note.
      final lignesFichier = <String>[
        for (final ligne in texte.split(RegExp(r'\r?\n')))
          if (ligne.trim().isNotEmpty && !ligne.startsWith('## '))
            ligne
                .trim()
                .replaceFirst(RegExp(r'^[-*]\s+'), '')
                .replaceAll('**', ''),
      ];
      final lignesAnalysees = <String>[
        for (final note in notes)
          for (final ligne in note.lignes) ligne.texteBrut,
      ];
      expect(lignesAnalysees.toSet(), lignesFichier.toSet());
      expect(lignesAnalysees, hasLength(lignesFichier.length));
      expect(
        notes.map((n) => n.version).toSet(),
        hasLength(notes.length),
        reason: 'aucune version en double',
      );
    });

    test('un « ** » sans fermeture reste affiché tel quel', () {
      expect(analyserGras('a **b'), const <SegmentNote>[SegmentNote('a **b')]);
      expect(analyserGras(''), isEmpty);
    });
  });

  group('EtatNotesDeVersion', () {
    test('charge et analyse le texte, avec chargement visible', () async {
      final texte = Completer<String>();
      final etat = EtatNotesDeVersion(() => texte.future);
      addTearDown(etat.dispose);

      final enCours = etat.charger();
      expect(etat.estEnChargement, isTrue);
      expect(etat.notes, isNull);
      texte.complete('## 1.0.0 (2027-01-01)\n- **Tout**\n');
      await enCours;

      expect(etat.estEnChargement, isFalse);
      expect(etat.aEchoue, isFalse);
      expect(etat.notes!.single.version, '1.0.0');
    });

    test('une lecture impossible ne plante pas : aEchoue, puis Réessayer '
        'réussit', () async {
      var appels = 0;
      final etat = EtatNotesDeVersion(() async {
        appels++;
        if (appels == 1) throw StateError('asset absent');
        return '## 1.0.0 (2027-01-01)\n- a\n';
      });
      addTearDown(etat.dispose);

      await etat.charger();
      expect(etat.aEchoue, isTrue);
      expect(etat.notes, isNull);

      await etat.charger();
      expect(etat.aEchoue, isFalse);
      expect(etat.notes, hasLength(1));
    });
  });
}
