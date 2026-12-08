/// Boutons préparatoires des fonctions annoncées pour les versions 0.7.z :
/// ils sont visibles dès maintenant mais n'affichent qu'un message.
library;

import 'package:material_ui/material_ui.dart';

import 'messages.dart';
import 'textes.dart';

/// Affiche le message « Bientôt disponible (version 0.7.x) » : seule action
/// des boutons d'une fonction pas encore livrée.
void annoncerBientotDisponible(BuildContext context) =>
    afficherMessage(context, Textes.bientotDisponible);
