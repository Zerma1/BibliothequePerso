/// Bandeau « Nouveautés de la version X.Y.Z » de l'accueil, proposé une
/// seule fois après une mise à jour de l'application.
library;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/etat_nouveautes.dart';
import '../etat/journal_interface.dart';
import 'bandeaux_dossier_chapitres.dart';
import 'constantes_interface.dart';
import 'textes.dart';

/// Zone qui affiche, au-dessus de [child], le bandeau « Nouveautés de la
/// version X.Y.Z » avec « Voir les nouveautés » ([ouvrirNotes]) et
/// « Fermer ».
///
/// La version est marquée vue dès le premier affichage du bandeau. Sans
/// [EtatNouveautes] (tests), [child] est affiché seul.
class ZoneBandeauNouveautes extends StatelessWidget {
  /// Crée la zone autour de [child].
  const ZoneBandeauNouveautes({
    super.key,
    required this.ouvrirNotes,
    required this.child,
  });

  /// Ouvre l'écran des notes de mise à jour (fourni par l'accueil : les
  /// widgets n'importent pas les écrans).
  final void Function(BuildContext context) ouvrirNotes;

  /// Contenu affiché sous le bandeau.
  final Widget child;

  void _voir(BuildContext context, EtatNouveautes etat) {
    noterActionInterface('Nouveautés : notes de mise à jour ouvertes');
    // Le bandeau disparaît : il a rempli son rôle, et ne doit pas réapparaître
    // au retour des notes.
    etat.fermer();
    ouvrirNotes(context);
  }

  @override
  Widget build(BuildContext context) {
    final etat = context.watch<EtatNouveautes?>();
    final visible = etat != null && etat.proposerNouveautes;
    if (visible && !etat.propositionNotee) {
      // Enregistrement après l'image : le bandeau est bien à l'écran quand la
      // version est marquée vue (demande du client : une seule proposition,
      // même ignorée).
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => etat.noterPropositionAffichee(),
      );
    }
    // Même structure avec ou sans bandeau (Column > Expanded > MediaQuery),
    // comme le bandeau de mise à jour : le contenu garde son état quand le
    // bandeau disparaît.
    return Column(
      children: <Widget>[
        if (visible)
          SafeArea(
            bottom: false,
            child: BandeauGlobal(
              icone: Icons.auto_awesome_outlined,
              texte: Textes.nouveautesDeLaVersion(etat.versionInstallee),
              // Simple information : teinte secondaire, pas d'alerte.
              estAlerte: false,
              // Boutons qui passent à la ligne sur un écran étroit.
              action: Wrap(
                alignment: WrapAlignment.end,
                spacing: espacementPetit,
                runSpacing: espacementPetit,
                children: <Widget>[
                  TextButton(
                    onPressed: etat.fermer,
                    child: const Text(Textes.fermer),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _voir(context, etat),
                    child: const Text(Textes.voirLesNouveautes),
                  ),
                ],
              ),
            ),
          ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: visible,
            child: child,
          ),
        ),
      ],
    );
  }
}
