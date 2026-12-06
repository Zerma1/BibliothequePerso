// Tests de EtatCouvertures (ticket #21) : une seule demande par couverture
// tant qu'elle est en cours. Faux service : aucun réseau.
import 'dart:async';
import 'dart:typed_data';

import 'package:bibliotheque_perso/etat/etat_couvertures.dart';
import 'package:bibliotheque_perso/modeles/titre.dart';
import 'package:flutter_test/flutter_test.dart';

import 'outils_tests_etat.dart';

/// Service dont chaque demande de couverture attend [reponse].
class _CouverturesRetenues extends FauxServiceBibliotheque {
  Completer<Uint8List?> reponse = Completer<Uint8List?>();
  int demandes = 0;

  @override
  Future<Uint8List?> chargerCouverture(Titre titre) {
    demandes++;
    return reponse.future;
  }
}

void main() {
  final titre = Titre(
    id: 3,
    urlTitre: 'https://exemple.test/t',
    nom: 'Trois',
    urlCouverture: 'https://exemple.test/c.jpg',
  );

  test('une carte recréée pendant le téléchargement reprend la même '
      'demande', () async {
    final service = _CouverturesRetenues();
    final couvertures = EtatCouvertures(service);

    final premiere = couvertures.chargerCouverture(titre);
    final seconde = couvertures.chargerCouverture(titre);

    expect(identical(premiere, seconde), isTrue);
    expect(service.demandes, 1);
    expect(couvertures.nombreVignettesEnCours, 1);

    service.reponse.complete(pngMinimal);
    expect(await premiere, pngMinimal);
    await pumpEventQueue();
    // Terminée : rien n'est gardé, la demande suivante relit l'appareil.
    expect(couvertures.nombreVignettesEnCours, 0);
    service.reponse = Completer<Uint8List?>()..complete(null);
    await couvertures.chargerCouverture(titre);
    expect(service.demandes, 2);
  });

  test('une autre couverture du même titre est une autre demande', () async {
    final service = _CouverturesRetenues();
    final couvertures = EtatCouvertures(service);

    unawaited(couvertures.chargerCouverture(titre));
    unawaited(
      couvertures.chargerCouverture(
        titre.copierAvec(couvertureChoisie: 'https://exemple.test/autre.jpg'),
      ),
    );

    expect(service.demandes, 2);
    service.reponse.complete(null);
    await pumpEventQueue();
    expect(couvertures.nombreVignettesEnCours, 0);
  });

  test('une demande en échec est oubliée', () async {
    final service = _CouverturesRetenues();
    final couvertures = EtatCouvertures(service);

    final demande = couvertures.chargerCouverture(titre);
    service.reponse.completeError(StateError('panne'));
    await expectLater(demande, throwsStateError);
    await pumpEventQueue();
    expect(couvertures.nombreVignettesEnCours, 0);
  });
}
