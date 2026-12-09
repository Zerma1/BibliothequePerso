/// Écran « Lus récemment » (ticket #19) : dernier chapitre ouvert de chaque
/// titre, du plus récent au plus ancien.
library;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/etat_bibliotheque.dart';
import '../etat/etat_lus_recemment.dart';
import '../modeles/chapitre_avec_titre.dart';
import '../widgets/constantes_interface.dart';
import '../widgets/messages.dart';
import '../widgets/textes.dart';
import '../widgets/vues_etat.dart';
import 'ecran_lecteur.dart';
import 'ecran_titre.dart';

/// Actions du menu de l'écran.
enum _ActionLusRecemment { effacer }

/// Historique des lectures : titre, chapitre ouvert et date relative.
///
/// Toucher une ligne ouvre la fiche du titre ; le bouton de lecture d'une
/// ligne reprend directement un chapitre téléchargé dans le lecteur. Le
/// menu « Effacer l'historique » vide la liste après confirmation.
class EcranLusRecemment extends StatelessWidget {
  /// Crée l'écran ; l'état [EtatLusRecemment] doit être fourni au-dessus
  /// (voir [ouvrir]).
  const EcranLusRecemment({super.key});

  /// Ouvre l'écran, avec son état créé par la bibliothèque (l'écran n'a pas
  /// accès aux services).
  static Future<void> ouvrir(BuildContext context) {
    final etatBibliotheque = context.read<EtatBibliotheque>();
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ChangeNotifierProvider<EtatLusRecemment>(
          create: (_) => etatBibliotheque.creerEtatLusRecemment()..charger(),
          child: const EcranLusRecemment(),
        ),
      ),
    );
  }

  Future<void> _effacer(BuildContext context, EtatLusRecemment etat) async {
    final confirme = await showDialog<bool>(
      context: context,
      builder: (contexteDialogue) => AlertDialog(
        title: const Text(Textes.effacerHistorique),
        content: const Text(Textes.confirmationEffacerHistorique),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(contexteDialogue).pop(false),
            child: const Text(Textes.annuler),
          ),
          FilledButton(
            onPressed: () => Navigator.of(contexteDialogue).pop(true),
            child: const Text(Textes.effacer),
          ),
        ],
      ),
    );
    if (confirme != true || !context.mounted) return;
    final resultat = await etat.effacerHistorique();
    if (context.mounted) {
      afficherResultat(context, resultat, succes: Textes.historiqueEfface);
    }
  }

  @override
  Widget build(BuildContext context) {
    final etat = context.watch<EtatLusRecemment>();
    return Scaffold(
      appBar: AppBar(
        title: const Text(Textes.lusRecemment),
        actions: <Widget>[
          // Menu plutôt qu'une icône directe : l'effacement est rare et
          // irréversible, il ne doit pas être à portée d'un appui distrait.
          PopupMenuButton<_ActionLusRecemment>(
            enabled: !etat.estEnEffacement && etat.elements.isNotEmpty,
            onSelected: (_) => _effacer(context, etat),
            itemBuilder: (_) => const <PopupMenuEntry<_ActionLusRecemment>>[
              PopupMenuItem<_ActionLusRecemment>(
                value: _ActionLusRecemment.effacer,
                child: Text(Textes.effacerHistorique),
              ),
            ],
          ),
        ],
      ),
      body: _contenu(context, etat),
    );
  }

  Widget _contenu(BuildContext context, EtatLusRecemment etat) {
    final erreur = etat.erreur;
    if (erreur != null) {
      return VueErreur(
        message: Textes.messageErreur(erreur),
        surReessayer: etat.charger,
      );
    }
    if (!etat.estCharge) {
      return const VueChargement();
    }
    if (etat.elements.isEmpty) {
      return const VueVide(
        message: Textes.lusRecemmentVide,
        icone: Icons.history,
      );
    }
    final maintenant = etat.maintenant();
    // Liste paresseuse (ListView.builder) : au plus quelques dizaines de
    // lignes, déjà lues en une seule requête ; aucune lecture par ligne.
    // Largeur bornée et centrée : sur grand écran, le titre et sa date
    // restent proches au lieu d'être aux deux bouts de la fenêtre.
    return RefreshIndicator(
      onRefresh: etat.charger,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: largeurMaxLecture),
          child: ListView.builder(
            itemCount: etat.elements.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(
                    espacementMoyen,
                    espacementPetit,
                    espacementMoyen,
                    espacementPetit,
                  ),
                  child: Text(
                    Textes.aideLusRecemment,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                );
              }
              final element = etat.elements[index - 1];
              return _LigneLuRecemment(
                key: ValueKey<int?>(element.chapitre.idTitre),
                etat: etat,
                element: element,
                maintenant: maintenant,
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Une ligne : nom du titre, chapitre ouvert et date relative.
class _LigneLuRecemment extends StatelessWidget {
  const _LigneLuRecemment({
    super.key,
    required this.etat,
    required this.element,
    required this.maintenant,
  });

  final EtatLusRecemment etat;
  final ChapitreAvecTitre element;
  final DateTime maintenant;

  Future<void> _ouvrirFiche(BuildContext context) async {
    final idTitre = element.chapitre.idTitre;
    if (idTitre == null) return;
    await EcranTitre.ouvrir(context, idTitre);
    // Au retour, un autre chapitre a pu être ouvert : l'ordre change.
    await etat.charger();
  }

  Future<void> _reprendre(BuildContext context) async {
    final lecteur = etat.creerEtatLecteur(element);
    if (lecteur == null) {
      await _ouvrirFiche(context);
      return;
    }
    await EcranLecteur.ouvrir(context, lecteur);
    await etat.charger();
  }

  @override
  Widget build(BuildContext context) {
    final chapitre = element.chapitre;
    final date = chapitre.dateOuverture;
    final nomChapitre = Textes.nomChapitre(chapitre.nom, chapitre.numero);
    return ListTile(
      leading: const Icon(Icons.history),
      title: Text(
        element.nomTitre,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        date == null
            ? nomChapitre
            : Textes.ligneLuRecemment(
                nomChapitre,
                Textes.dateOuvertureRelative(date, maintenant),
              ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _ouvrirFiche(context),
      // Bouton seulement quand la reprise est directe (chapitre sur
      // l'appareil) : sinon, la fiche propose les autres façons de lire.
      trailing: etat.peutReprendre(element)
          ? IconButton(
              tooltip: Textes.reprendreLecture,
              icon: const Icon(Icons.play_arrow),
              onPressed: () => _reprendre(context),
            )
          : null,
    );
  }
}
