// Tests de EtatNouveautes : proposition « Voir les nouveautés » après une
// mise à jour, une seule fois, jamais après une installation neuve.
import 'package:bibliotheque_perso/etat/etat_nouveautes.dart';
import 'package:flutter_test/flutter_test.dart';

import 'outils_tests_etat.dart';

void main() {
  test('propose les nouveautés après une mise à jour', () async {
    final service = FauxServiceNouveautes(derniereVersionVue: '0.4.1');
    final etat = EtatNouveautes(service, versionInstallee: '0.5.0');
    var notifications = 0;
    etat.addListener(() => notifications++);

    await etat.demarrer();

    expect(etat.proposerNouveautes, isTrue);
    expect(notifications, 1);
    // Rien n'est marqué vu tant que le bandeau n'est pas affiché.
    expect(service.versionsEnregistrees, isEmpty);
  });

  test(
    "ne propose rien au premier lancement d'une installation neuve",
    () async {
      final service = FauxServiceNouveautes();
      final etat = EtatNouveautes(service, versionInstallee: '0.5.0');

      await etat.demarrer();

      expect(etat.proposerNouveautes, isFalse);
      // Le service retient la version : la prochaine mise à jour sera proposée.
      expect(service.derniereVersionVue, '0.5.0');
    },
  );

  test('ne propose rien pour la même version', () async {
    final service = FauxServiceNouveautes(derniereVersionVue: '0.5.0');
    final etat = EtatNouveautes(service, versionInstallee: '0.5.0');

    await etat.demarrer();

    expect(etat.proposerNouveautes, isFalse);
  });

  test("sans service, rien n'est jamais proposé", () async {
    final etat = EtatNouveautes(null, versionInstallee: '0.5.0');

    await etat.demarrer();
    await etat.noterPropositionAffichee();

    expect(etat.proposerNouveautes, isFalse);
    expect(etat.propositionNotee, isFalse);
  });

  test('la version est marquée vue une seule fois', () async {
    final service = FauxServiceNouveautes(derniereVersionVue: '0.4.1');
    final etat = EtatNouveautes(service, versionInstallee: '0.5.0');
    await etat.demarrer();

    await Future.wait(<Future<void>>[
      etat.noterPropositionAffichee(),
      etat.noterPropositionAffichee(),
    ]);
    await etat.noterPropositionAffichee();

    expect(service.versionsEnregistrees, <String>['0.5.0']);
    expect(etat.propositionNotee, isTrue);
    // Marquée vue, mais toujours affichée jusqu'à « Fermer ».
    expect(etat.proposerNouveautes, isTrue);
  });

  test("rien n'est marqué vu si rien n'est proposé", () async {
    final service = FauxServiceNouveautes(derniereVersionVue: '0.5.0');
    final etat = EtatNouveautes(service, versionInstallee: '0.5.0');
    await etat.demarrer();

    await etat.noterPropositionAffichee();

    expect(service.versionsEnregistrees, isEmpty);
  });

  test('fermer masque la proposition et notifie', () async {
    final service = FauxServiceNouveautes(derniereVersionVue: '0.4.1');
    final etat = EtatNouveautes(service, versionInstallee: '0.5.0');
    await etat.demarrer();
    var notifications = 0;
    etat.addListener(() => notifications++);

    etat.fermer();
    etat.fermer();

    expect(etat.proposerNouveautes, isFalse);
    expect(notifications, 1);
  });
}
