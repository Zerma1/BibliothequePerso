/// Écran Navigateur : navigateur intégré (tâche N3) pour lire un chapitre sur
/// son site sans quitter l'application, avec suivi de lecture et
/// « Enregistrer ce chapitre ».
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/etat_navigateur.dart';
import '../widgets/constantes_interface.dart';
import '../widgets/messages.dart';
import '../widgets/mode_plein_ecran.dart';
import '../widgets/textes.dart';
import '../widgets/vue_web.dart';
import '../widgets/vues_etat.dart';

/// Navigateur intégré en plein écran : la page occupe tout l'écran, et une
/// bulle flottante déplaçable ouvre le panneau des commandes (retour au
/// titre, adresse et navigation, repère du chapitre affiché « Chapitre 12
/// de … (non lu) » et « Enregistrer ce chapitre »).
///
/// Lit un [EtatNavigateur] fourni au-dessus de lui : utiliser
/// [EcranNavigateur.ouvrir]. [constructeurVueWeb] permet aux tests de
/// remplacer la vraie vue web par un faux.
class EcranNavigateur extends StatefulWidget {
  /// Crée l'écran.
  const EcranNavigateur({
    super.key,
    this.constructeurVueWeb = construireVueWeb,
  });

  /// Construit la vue web (la vraie par défaut).
  final ConstructeurVueWeb constructeurVueWeb;

  /// `true` si le navigateur intégré peut s'ouvrir ici : Windows ou Android,
  /// et état fourni par l'application.
  static bool estDisponible(BuildContext context) =>
      estNavigateurIntegrePossible &&
      context.read<FabriqueEtatNavigateur?>() != null;

  /// Ouvre [adresse] dans le navigateur intégré (depuis la fiche du titre
  /// [idTitre] si connue) ; ailleurs (Linux, ou état absent), dans le
  /// navigateur du système. Se termine à la fermeture de l'écran.
  static Future<void> ouvrir(
    BuildContext context,
    String adresse, {
    int? idTitre,
  }) async {
    final fabrique = estNavigateurIntegrePossible
        ? context.read<FabriqueEtatNavigateur?>()
        : null;
    if (fabrique == null) {
      await ouvrirLienExterne(context, adresse);
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ChangeNotifierProvider<EtatNavigateur>(
          create: (_) => fabrique.creer(adresse: adresse, idTitre: idTitre),
          child: const EcranNavigateur(),
        ),
      ),
    );
  }

  @override
  State<EcranNavigateur> createState() => _EtatEcranNavigateur();
}

class _EtatEcranNavigateur extends State<EcranNavigateur> {
  final TextEditingController _champAdresse = TextEditingController();
  final FocusNode _focusAdresse = FocusNode();
  ControleurVueWeb? _controleur;
  late final EtatNavigateur _etat;

  /// Panneau des commandes ouvert : fermé par défaut, la page occupe tout
  /// l'écran (tickets #14, #16, #18).
  bool _interfaceVisible = false;

  /// Position choisie en faisant glisser la bulle (`null` : coin bas
  /// droite).
  Offset? _positionBulle;

  /// Vue web construite une seule fois : la reconstruire à chaque
  /// notification de l'état recréerait la page.
  late final Widget _vueWeb;

  @override
  void initState() {
    super.initState();
    _etat = context.read<EtatNavigateur>();
    _champAdresse.text = _etat.adresse;
    _etat.addListener(_synchroniserAdresse);
    _vueWeb = widget.constructeurVueWeb(
      ParametresVueWeb(
        adresseInitiale: _etat.adresseInitiale,
        surCreation: (controleur) {
          _controleur = controleur;
          // Les boutons qui dépendent du contrôleur deviennent actifs.
          if (mounted) setState(() {});
        },
        surDebutChargement: _etat.signalerDebutChargement,
        surAdresse: _surAdresse,
        surFinChargement: (adresse) {
          _etat.signalerProgression(100);
          _surAdresse(adresse);
        },
        surTitre: _etat.signalerTitrePage,
        surProgression: _etat.signalerProgression,
        surErreur: _etat.signalerErreurChargement,
      ),
    );
  }

  @override
  void dispose() {
    _etat.removeListener(_synchroniserAdresse);
    _champAdresse.dispose();
    _focusAdresse.dispose();
    super.dispose();
  }

  /// Recopie l'adresse affichée dans le champ, sauf pendant que le client
  /// y tape une autre adresse.
  void _synchroniserAdresse() {
    if (_focusAdresse.hasFocus) return;
    if (_champAdresse.text != _etat.adresse) {
      _champAdresse.text = _etat.adresse;
    }
  }

  void _surAdresse(String adresse) {
    unawaited(_etat.signalerAdresse(adresse));
    unawaited(_mettreAJourHistorique());
  }

  Future<void> _mettreAJourHistorique() async {
    final controleur = _controleur;
    if (controleur == null) return;
    try {
      final reculer = await controleur.peutReculer();
      final avancer = await controleur.peutAvancer();
      if (!mounted) return;
      _etat.signalerHistorique(peutReculer: reculer, peutAvancer: avancer);
    } catch (_) {
      // Vue web fermée entre-temps : les boutons restent tels quels.
    }
  }

  Future<void> _ouvrirSaisie(String texte) async {
    final adresse = EtatNavigateur.adresseDepuisSaisie(texte);
    if (adresse == null) {
      afficherMessage(
        context,
        Textes.adresseNavigateurInvalide,
        estErreur: true,
      );
      return;
    }
    _focusAdresse.unfocus();
    await _controleur?.charger(adresse);
  }

  Future<void> _enregistrer() async {
    final controleur = _controleur;
    if (controleur == null) return;
    final resultat = await _etat.enregistrerChapitre(controleur);
    if (!mounted) return;
    final refus = resultat.refus;
    final erreur = resultat.erreur;
    if (resultat.estReussi) {
      afficherMessage(context, Textes.chapitreWebEnregistre);
    } else if (refus != null) {
      afficherMessage(
        context,
        Textes.refusEnregistrementWeb(refus),
        estErreur: refus != RefusEnregistrementWeb.annule,
      );
    } else if (erreur != null) {
      afficherMessage(context, Textes.messageErreur(erreur), estErreur: true);
    }
  }

  /// Position (coin haut gauche) de la bulle dans la zone [taille], ramenée
  /// dans l'écran : bas droite par défaut, là où les sites placent rarement
  /// leurs boutons de navigation entre chapitres.
  Offset _positionBulleDans(Size taille, EdgeInsets marges) {
    final defaut = Offset(
      taille.width - tailleBulleNavigateur - espacementMoyen - marges.right,
      taille.height - tailleBulleNavigateur - espacementMoyen - marges.bottom,
    );
    final position = _positionBulle ?? defaut;
    // Bornes jamais inversées, même dans une fenêtre minuscule.
    final xMax = math.max(0.0, taille.width - tailleBulleNavigateur);
    final yMax = math.max(
      0.0,
      taille.height - tailleBulleNavigateur - marges.bottom,
    );
    final yMin = math.min(marges.top, yMax);
    return Offset(position.dx.clamp(0.0, xMax), position.dy.clamp(yMin, yMax));
  }

  /// « Retour au titre » : ferme le navigateur, après confirmation si un
  /// enregistrement est en cours (il serait perdu).
  Future<void> _quitter() async {
    if (_etat.estEnEnregistrement) {
      final confirme = await showDialog<bool>(
        context: context,
        builder: (contexteDialogue) => AlertDialog(
          title: const Text(Textes.titreQuitterPendantEnregistrement),
          content: const Text(Textes.confirmationQuitterPendantEnregistrement),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(contexteDialogue).pop(false),
              child: const Text(Textes.continuerEnregistrement),
            ),
            FilledButton(
              onPressed: () => Navigator.of(contexteDialogue).pop(true),
              child: const Text(Textes.quitterNavigateur),
            ),
          ],
        ),
      );
      if (confirme != true || !mounted) return;
      _etat.annulerEnregistrement();
    }
    if (mounted) Navigator.of(context).pop();
  }

  void _basculerInterface() {
    _focusAdresse.unfocus();
    setState(() => _interfaceVisible = !_interfaceVisible);
  }

  @override
  Widget build(BuildContext context) {
    final etat = context.watch<EtatNavigateur>();
    final controleur = _controleur;
    final marges = MediaQuery.paddingOf(context);
    return PopScope(
      // Geste « retour » d'Android : page précédente du site d'abord ;
      // « Retour au titre » ferme toujours le navigateur.
      canPop: !etat.peutReculer,
      onPopInvokedWithResult: (aFerme, _) {
        if (!aFerme) unawaited(_controleur?.reculer());
      },
      // Barres du système masquées tant que le panneau des commandes est
      // fermé : la page occupe tout l'écran (tickets #14, #16, #18).
      child: ModePleinEcran(
        pleinEcran: !_interfaceVisible,
        child: Scaffold(
          body: LayoutBuilder(
            builder: (context, contraintes) {
              final positionBulle = _positionBulleDans(
                contraintes.biggest,
                marges,
              );
              return Stack(
                children: <Widget>[
                  // Toujours le premier enfant : la vue web n'est jamais
                  // recréée quand les commandes apparaissent. Pas de
                  // SafeArea : la page ne bouge pas quand les barres du
                  // système vont et viennent.
                  Positioned.fill(child: _vueWeb),
                  // Erreur de chargement par-dessus la vue web (gardée en
                  // dessous : « Réessayer » recharge la même page).
                  if (etat.erreurChargement case final description?)
                    Positioned.fill(
                      child: ColoredBox(
                        color: Theme.of(context).colorScheme.surface,
                        child: SafeArea(
                          child: VueErreur(
                            message: Textes.erreurChargementPage(description),
                            surReessayer: () => _controleur?.recharger(),
                          ),
                        ),
                      ),
                    ),
                  // Fine barre de chargement tout en haut : la page reste
                  // visible et utilisable.
                  if (etat.estEnChargement)
                    Positioned(
                      top: marges.top,
                      left: 0,
                      right: 0,
                      child: LinearProgressIndicator(
                        minHeight: hauteurBarreProgression,
                        value: etat.progression <= 0
                            ? null
                            : etat.progression / 100,
                      ),
                    ),
                  // Panneau fermé pendant un enregistrement : bandeau discret
                  // en haut, pour garder la progression et « Annuler » sans
                  // couvrir la bulle (en bas par défaut).
                  if (etat.estEnEnregistrement && !_interfaceVisible)
                    Positioned(
                      top: marges.top + hauteurBarreProgression,
                      left: 0,
                      right: 0,
                      child: SafeArea(
                        top: false,
                        bottom: false,
                        child: Material(
                          color: Theme.of(context).colorScheme.surfaceContainer
                              .withValues(alpha: opaciteBulleNavigateur),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: espacementMoyen,
                              vertical: espacementMinuscule,
                            ),
                            child: _ProgressionEnregistrement(etat: etat),
                          ),
                        ),
                      ),
                    ),
                  // Panneau des commandes en surimpression, en bas (à portée
                  // du pouce) : la page garde sa taille.
                  if (_interfaceVisible)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _PanneauCommandes(
                        etat: etat,
                        controleur: controleur,
                        champAdresse: _champAdresse,
                        focusAdresse: _focusAdresse,
                        surSaisie: _ouvrirSaisie,
                        surEnregistrer: controleur == null
                            ? null
                            : _enregistrer,
                        surMasquer: _basculerInterface,
                        surQuitter: _quitter,
                      ),
                    )
                  else
                    Positioned(
                      left: positionBulle.dx,
                      top: positionBulle.dy,
                      // Glisser la bulle la déplace (si elle gêne un bouton
                      // du site) ; un appui simple ouvre le panneau.
                      child: GestureDetector(
                        onPanUpdate: (details) => setState(
                          () => _positionBulle = positionBulle + details.delta,
                        ),
                        child: _BulleCommandes(
                          etat: etat,
                          surAppui: _basculerInterface,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Actions du menu « ⋮ » sur écran étroit.
enum _ActionNavigateur { recharger, externe }

/// Bulle flottante semi-transparente qui ouvre le panneau des commandes ;
/// pendant un enregistrement, un anneau autour d'elle en montre l'avancée.
class _BulleCommandes extends StatelessWidget {
  const _BulleCommandes({required this.etat, required this.surAppui});

  final EtatNavigateur etat;
  final VoidCallback surAppui;

  @override
  Widget build(BuildContext context) {
    final couleurs = Theme.of(context).colorScheme;
    final total = etat.pagesTotal;
    return SizedBox.square(
      dimension: tailleBulleNavigateur,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Material(
            shape: const CircleBorder(),
            elevation: elevationBulleNavigateur,
            color: couleurs.surfaceContainerHighest.withValues(
              alpha: opaciteBulleNavigateur,
            ),
            child: IconButton(
              tooltip: Textes.afficherCommandesNavigateur,
              icon: const Icon(Icons.menu),
              onPressed: surAppui,
            ),
          ),
          if (etat.estEnEnregistrement)
            IgnorePointer(
              child: CircularProgressIndicator(
                strokeWidth: epaisseurIndicateurBouton,
                value: total == 0 ? null : etat.pagesFaites / total,
              ),
            ),
        ],
      ),
    );
  }
}

/// Panneau des commandes du navigateur, ouvert par la bulle : retour au
/// titre, adresse et navigation, repère du chapitre et « Enregistrer ce
/// chapitre » (ou sa progression avec « Annuler »).
class _PanneauCommandes extends StatelessWidget {
  const _PanneauCommandes({
    required this.etat,
    required this.controleur,
    required this.champAdresse,
    required this.focusAdresse,
    required this.surSaisie,
    required this.surEnregistrer,
    required this.surMasquer,
    required this.surQuitter,
  });

  final EtatNavigateur etat;
  final ControleurVueWeb? controleur;
  final TextEditingController champAdresse;
  final FocusNode focusAdresse;
  final ValueChanged<String> surSaisie;
  final VoidCallback? surEnregistrer;
  final VoidCallback surMasquer;

  /// « Retour au titre » (ou « Fermer le navigateur »).
  final VoidCallback surQuitter;

  @override
  Widget build(BuildContext context) {
    final controleur = this.controleur;
    // Toutes les actions sur grand écran ; sous 600 px, recharger et
    // « navigateur externe » passent dans un menu pour laisser de la place à
    // l'adresse.
    final estLarge =
        MediaQuery.sizeOf(context).width >= largeurMinNavigationLaterale;
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      elevation: elevationPanneauNavigateur,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            espacementMoyen,
            espacementMinuscule,
            espacementPetit,
            espacementPetit,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Ligne 1 : l'action la plus demandée à gauche, fermeture du
              // panneau à droite (là où était la bulle).
              Row(
                children: <Widget>[
                  TextButton.icon(
                    onPressed: surQuitter,
                    icon: const Icon(Icons.arrow_back),
                    label: Text(
                      etat.idTitre == null
                          ? Textes.fermerNavigateur
                          : Textes.retourAuTitre,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: Textes.masquerCommandesNavigateur,
                    icon: const Icon(Icons.expand_more),
                    onPressed: surMasquer,
                  ),
                ],
              ),
              // Ligne 2 : adresse et navigation dans l'historique.
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: champAdresse,
                      focusNode: focusAdresse,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.go,
                      maxLines: 1,
                      decoration: const InputDecoration(
                        hintText: Textes.champAdresse,
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: surSaisie,
                    ),
                  ),
                  IconButton(
                    tooltip: Textes.pagePrecedente,
                    icon: const Icon(Icons.arrow_back),
                    onPressed: controleur != null && etat.peutReculer
                        ? () => controleur.reculer()
                        : null,
                  ),
                  IconButton(
                    tooltip: Textes.pageSuivante,
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: controleur != null && etat.peutAvancer
                        ? () => controleur.avancer()
                        : null,
                  ),
                  if (estLarge) ...<Widget>[
                    IconButton(
                      tooltip: Textes.rechargerPage,
                      icon: const Icon(Icons.refresh),
                      onPressed: controleur == null
                          ? null
                          : () => controleur.recharger(),
                    ),
                    IconButton(
                      tooltip: Textes.ouvrirNavigateurExterne,
                      icon: const Icon(Icons.open_in_new),
                      onPressed: () => ouvrirLienExterne(context, etat.adresse),
                    ),
                  ] else
                    PopupMenuButton<_ActionNavigateur>(
                      tooltip: Textes.autresActions,
                      onSelected: (action) {
                        switch (action) {
                          case _ActionNavigateur.recharger:
                            unawaited(controleur?.recharger());
                          case _ActionNavigateur.externe:
                            unawaited(ouvrirLienExterne(context, etat.adresse));
                        }
                      },
                      itemBuilder: (_) =>
                          const <PopupMenuEntry<_ActionNavigateur>>[
                            PopupMenuItem<_ActionNavigateur>(
                              value: _ActionNavigateur.recharger,
                              child: ListTile(
                                leading: Icon(Icons.refresh),
                                title: Text(Textes.rechargerPage),
                              ),
                            ),
                            PopupMenuItem<_ActionNavigateur>(
                              value: _ActionNavigateur.externe,
                              child: ListTile(
                                leading: Icon(Icons.open_in_new),
                                title: Text(Textes.ouvrirNavigateurExterne),
                              ),
                            ),
                          ],
                    ),
                ],
              ),
              const SizedBox(height: espacementPetit),
              // Ligne 3 : repère du chapitre et « Enregistrer ce chapitre ».
              Padding(
                padding: const EdgeInsets.only(right: espacementPetit),
                child: _BarreChapitre(
                  etat: etat,
                  surEnregistrer: surEnregistrer,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Progression d'un enregistrement en cours, avec « Annuler ».
class _ProgressionEnregistrement extends StatelessWidget {
  const _ProgressionEnregistrement({required this.etat});

  final EtatNavigateur etat;

  @override
  Widget build(BuildContext context) {
    final total = etat.pagesTotal;
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                total == 0
                    ? Textes.rechercheImagesPage
                    : Textes.progressionEnregistrementWeb(
                        etat.pagesFaites,
                        total,
                      ),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: espacementMinuscule),
              LinearProgressIndicator(
                value: total == 0 ? null : etat.pagesFaites / total,
              ),
            ],
          ),
        ),
        const SizedBox(width: espacementPetit),
        TextButton(
          onPressed: etat.annulerEnregistrement,
          child: const Text(Textes.annuler),
        ),
      ],
    );
  }
}

/// Repère du chapitre affiché et « Enregistrer ce chapitre », ou
/// progression de l'enregistrement avec « Annuler ».
class _BarreChapitre extends StatelessWidget {
  const _BarreChapitre({required this.etat, required this.surEnregistrer});

  final EtatNavigateur etat;
  final VoidCallback? surEnregistrer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final chapitre = etat.chapitre;
    final Widget contenu;
    if (etat.estEnEnregistrement) {
      contenu = _ProgressionEnregistrement(etat: etat);
    } else {
      final reconnu = etat.chapitreReconnu;
      final String repere;
      if (chapitre != null) {
        repere = Textes.repereChapitreWeb(
          numero: chapitre.numero,
          nomTitre: etat.nomTitreChapitre,
          estLu: chapitre.estLu,
          estTelecharge: chapitre.estTelecharge,
        );
      } else if (reconnu != null) {
        // Chapitre reconnu, en cours d'enregistrement en base.
        repere = Textes.repereChapitreWeb(
          numero: reconnu.numero,
          nomTitre: etat.nomTitreChapitre,
          estLu: false,
        );
      } else {
        repere = Textes.pageNonReconnue;
      }
      // Texte et bouton dans un Wrap : sur téléphone, le bouton passe sous
      // le repère au lieu de l'écraser.
      contenu = Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: espacementPetit,
        runSpacing: espacementMinuscule,
        children: <Widget>[
          // Wrap borne chaque enfant à sa largeur : un long repère passe à
          // la ligne.
          Text(
            repere,
            style: chapitre == null
                ? theme.textTheme.bodySmall
                : theme.textTheme.titleSmall,
          ),
          // Grisé (avec l'explication à côté) quand la page n'est pas un
          // chapitre reconnu : choix le plus simple, pas de saisie du titre
          // et du numéro.
          FilledButton.icon(
            onPressed: etat.peutEnregistrer ? surEnregistrer : null,
            icon: const Icon(Icons.download_for_offline_outlined),
            label: const Text(Textes.enregistrerCeChapitre),
          ),
        ],
      );
    }
    // Fond et marges fournis par le panneau qui l'entoure.
    return contenu;
  }
}
