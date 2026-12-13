/// Petite boîte « Afficher la progression des téléchargements dans une
/// notification ? », posée une fois au premier téléchargement lancé par le
/// client (Android seulement, 0.8.0).
library;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/etat_parametres.dart';
import 'textes.dart';

/// `true` sous Android : `defaultTargetPlatform` plutôt que la plateforme
/// du thème, figée d'un test à l'autre (E33/E34 du journal des erreurs).
bool get estAndroidPourNotifications =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// À appeler après un téléchargement lancé par le client (fiche du titre,
/// lecteur). Sous Android, si la permission manque et que la boîte n'a pas
/// encore été proposée pendant la session, explique d'abord à quoi sert la
/// notification (« Autoriser » / « Plus tard »), puis seulement demande la
/// permission au système. Ne fait rien ailleurs, ni sans [EtatParametres]
/// (tests d'écrans isolés).
Future<void> proposerNotificationsTelechargement(BuildContext context) async {
  if (!estAndroidPourNotifications) return;
  // Lecture tolérante : un écran testé seul n'a pas toujours cet état.
  final etat = Provider.of<EtatParametres?>(context, listen: false);
  if (etat == null) return;
  if (!await etat.doitProposerNotifications() || !context.mounted) return;
  // Boîte d'explication avant la demande du système : le client sait
  // pourquoi l'application la demande, et « Plus tard » ne consomme pas la
  // demande système (Android ne la repose plus après deux refus).
  final accepte = await showDialog<bool>(
    context: context,
    builder: (contexteDialogue) => AlertDialog(
      icon: const Icon(Icons.notifications_outlined),
      title: const Text(Textes.titreDemandeNotifications),
      content: const Text(Textes.questionNotifications),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(contexteDialogue).pop(false),
          child: const Text(Textes.plusTard),
        ),
        FilledButton(
          onPressed: () => Navigator.of(contexteDialogue).pop(true),
          child: const Text(Textes.autoriser),
        ),
      ],
    ),
  );
  if (accepte != true) return;
  await etat.demanderPermissionNotifications();
}
