/// Écran Titre : fiche complète d'un titre et liste de ses chapitres.
library;

import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/rendering.dart' show RenderMetaData;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../etat/description_erreur.dart';
import '../etat/etat_bibliotheque.dart';
import '../etat/etat_parametres.dart';
import '../etat/etat_titre.dart';
import '../etat/outils_chapitres.dart';
import '../modeles/chapitre.dart';
import '../modeles/titre.dart';
import '../widgets/bloc_description_perso.dart';
import '../widgets/constantes_interface.dart';
import '../widgets/dialogue_couverture.dart';
import '../widgets/editeur_langues.dart';
import '../widgets/image_couverture.dart';
import '../widgets/indicateur_hors_ligne.dart';
import '../widgets/messages.dart';
import '../widgets/pastille_categorie.dart';
import '../widgets/proposition_notifications.dart';
import '../widgets/section_sites_titre.dart';
import '../widgets/textes.dart';
import '../widgets/vues_etat.dart';
import 'ecran_lecteur.dart';
import 'ecran_navigateur.dart';

/// Actions du menu de la fiche.
enum _ActionTitre { toutLu, toutNonLu, supprimer }

/// Fiche d'un titre : couverture, informations, catégories, listes et
/// chapitres (du plus récent au plus ancien).
///
/// Lit un [EtatTitre] fourni au-dessus de lui : utiliser [EcranTitre.ouvrir].
class EcranTitre extends StatelessWidget {
  /// Crée l'écran.
  const EcranTitre({super.key});

  /// Ouvre la fiche du titre [idTitre] avec son propre état.
  ///
  /// L'état est créé par `EtatBibliotheque` : l'écran n'a pas accès aux
  /// services (PLAYBOOK.md section 4). Il est libéré à la fermeture.
  static Future<void> ouvrir(BuildContext context, int idTitre) {
    final etatBibliotheque = context.read<EtatBibliotheque>();
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ChangeNotifierProvider<EtatTitre>(
          create: (_) => etatBibliotheque.creerEtatTitre(idTitre)..charger(),
          child: const EcranTitre(),
        ),
      ),
    );
  }

  Future<void> _actualiser(BuildContext context, EtatTitre etat) async {
    final resultat = await etat.actualiser();
    if (!context.mounted) {
      return;
    }
    final sansReponse = etat.sitesSansReponse;
    afficherResultat(
      context,
      resultat,
      succes: sansReponse.isEmpty
          ? Textes.actualisationTerminee(resultat.donnee ?? 0)
          : Textes.actualisationSitesSansReponse(
              resultat.donnee ?? 0,
              sansReponse,
            ),
    );
  }

  Future<void> _executer(
    BuildContext context,
    EtatTitre etat,
    _ActionTitre action,
  ) async {
    if (action == _ActionTitre.supprimer) {
      await _supprimer(context, etat);
      return;
    }
    final resultat = await etat.marquerTousLus(
      estLu: action == _ActionTitre.toutLu,
    );
    if (context.mounted) {
      afficherResultat(context, resultat);
    }
  }

  Future<void> _supprimer(BuildContext context, EtatTitre etat) async {
    final titre = etat.titre;
    if (titre == null) {
      return;
    }
    final confirme = await showDialog<bool>(
      context: context,
      builder: (contexteDialogue) => AlertDialog(
        title: const Text(Textes.supprimerTitre),
        content: Text(Textes.confirmationSuppression(titre.nom)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(contexteDialogue).pop(false),
            child: const Text(Textes.annuler),
          ),
          FilledButton(
            onPressed: () => Navigator.of(contexteDialogue).pop(true),
            child: const Text(Textes.supprimer),
          ),
        ],
      ),
    );
    if (confirme != true || !context.mounted) {
      return;
    }
    final resultat = await context.read<EtatBibliotheque>().supprimerTitre(
      etat.idTitre,
    );
    if (!context.mounted) {
      return;
    }
    if (resultat.estReussi) {
      // Le message est affiché par le ScaffoldMessenger de l'application :
      // il reste visible sur la bibliothèque après la fermeture de la fiche.
      afficherMessage(context, Textes.titreSupprime(titre.nom));
      Navigator.of(context).pop();
    } else {
      afficherResultat(context, resultat);
    }
  }

  /// Marque la sélection lue ou non lue, puis affiche le bilan.
  Future<void> _marquerSelection(
    BuildContext context,
    EtatTitre etat, {
    required bool lu,
  }) async {
    final resultat = await etat.marquerSelection(lu: lu);
    if (context.mounted) {
      afficherResultat(
        context,
        resultat,
        succes: Textes.chapitresMarques(resultat.donnee ?? 0, lu: lu),
      );
    }
  }

  /// « Lus jusqu'ici » depuis la barre de sélection : marque lus tous les
  /// numéros jusqu'à la ligne choisie, puis quitte la sélection.
  Future<void> _lusJusquIci(
    BuildContext context,
    EtatTitre etat,
    GroupeChapitres groupe,
  ) async {
    final resultat = await etat.marquerLusJusqua(groupe.numero);
    if (resultat.estReussi) etat.annulerSelection();
    if (context.mounted) {
      afficherResultat(
        context,
        resultat,
        succes: Textes.chapitresMarques(resultat.donnee ?? 0, lu: true),
      );
    }
  }

  /// Barre du mode sélection (X10) : nombre de lignes choisies et actions
  /// sur la sélection, à la place de la barre habituelle.
  PreferredSizeWidget _barreSelection(BuildContext context, EtatTitre etat) {
    final occupe = etat.estEnMarquageLot;
    final aucune = etat.nombreSelectionnes == 0;
    final unique = etat.groupeSelectionneUnique;
    // Libellés visibles sur grand écran, icônes seules (avec info-bulle)
    // sur téléphone, où la barre est trop étroite pour quatre textes.
    final avecLibelles =
        MediaQuery.sizeOf(context).width >= largeurMinNavigationLaterale;
    Widget action(String libelle, IconData icone, VoidCallback? surAppui) =>
        Tooltip(
          message: libelle,
          child: avecLibelles
              ? TextButton.icon(
                  onPressed: surAppui,
                  icon: Icon(icone),
                  label: Text(libelle),
                )
              : IconButton(onPressed: surAppui, icon: Icon(icone)),
        );
    return AppBar(
      leading: IconButton(
        tooltip: Textes.annulerSelection,
        icon: const Icon(Icons.close),
        onPressed: occupe ? null : etat.annulerSelection,
      ),
      title: Text(Textes.chapitresSelectionnes(etat.nombreSelectionnes)),
      actions: <Widget>[
        // Une seule ligne choisie : « Lus jusqu'ici » (accès sur téléphone,
        // où le menu d'un chapitre téléchargé n'a pas de clic droit).
        if (unique != null)
          action(
            Textes.lusJusquIci,
            Icons.vertical_align_bottom,
            occupe ? null : () => _lusJusquIci(context, etat, unique),
          ),
        action(
          Textes.toutSelectionner,
          Icons.select_all,
          occupe || etat.toutEstSelectionne ? null : etat.toutSelectionner,
        ),
        action(
          Textes.marquerSelectionLus,
          Icons.done_all,
          occupe || aucune
              ? null
              : () => _marquerSelection(context, etat, lu: true),
        ),
        action(
          Textes.marquerSelectionNonLus,
          Icons.remove_done,
          occupe || aucune
              ? null
              : () => _marquerSelection(context, etat, lu: false),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final etat = context.watch<EtatTitre>();
    final titre = etat.titre;
    // En mode sélection, « retour » quitte la sélection au lieu de fermer
    // la fiche (geste attendu sur Android).
    return PopScope(
      canPop: !etat.estEnSelection,
      onPopInvokedWithResult: (aQuitte, _) {
        if (!aQuitte) etat.annulerSelection();
      },
      child: Scaffold(
        appBar: etat.estEnSelection
            ? _barreSelection(context, etat)
            : _barreFiche(context, etat, titre),
        body: _contenu(context, etat),
      ),
    );
  }

  PreferredSizeWidget _barreFiche(
    BuildContext context,
    EtatTitre etat,
    Titre? titre,
  ) {
    return AppBar(
      title: Text(
        titre?.nom ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: <Widget>[
        if (titre != null) ...<Widget>[
          if (etat.estEnActualisation)
            const Padding(
              padding: EdgeInsets.all(espacementMoyen),
              child: SizedBox.square(
                dimension: espacementGrand,
                child: CircularProgressIndicator(),
              ),
            )
          else
            IconButton(
              tooltip: Textes.actualiser,
              icon: const Icon(Icons.refresh),
              onPressed: () => _actualiser(context, etat),
            ),
          PopupMenuButton<_ActionTitre>(
            onSelected: (action) => _executer(context, etat, action),
            itemBuilder: (_) => const <PopupMenuEntry<_ActionTitre>>[
              PopupMenuItem<_ActionTitre>(
                value: _ActionTitre.toutLu,
                child: Text(Textes.toutMarquerLu),
              ),
              PopupMenuItem<_ActionTitre>(
                value: _ActionTitre.toutNonLu,
                child: Text(Textes.toutMarquerNonLu),
              ),
              PopupMenuDivider(),
              PopupMenuItem<_ActionTitre>(
                value: _ActionTitre.supprimer,
                child: Text(Textes.supprimerTitre),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _contenu(BuildContext context, EtatTitre etat) {
    final erreur = etat.erreur;
    if (erreur != null) {
      return VueErreur(
        message: Textes.messageErreur(erreur),
        surReessayer: etat.charger,
      );
    }
    final titre = etat.titre;
    if (titre == null) {
      return const VueChargement();
    }
    return LayoutBuilder(
      builder: (context, contraintes) {
        final estLarge = contraintes.maxWidth >= largeurMinNavigationLaterale;
        final groupes = etat.groupes;
        // CustomScrollView : la fiche et les chapitres défilent ensemble, et
        // seuls les chapitres visibles sont construits (titres très longs).
        return CustomScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: _EnTete(
                etat: etat,
                titre: titre,
                estLarge: estLarge,
                largeurDisponible: contraintes.maxWidth,
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  espacementMoyen,
                  espacementGrand,
                  espacementMoyen,
                  espacementPetit,
                ),
                child: Text(
                  Textes.enTeteNumeros(
                    etat.nombreNumeros,
                    etat.nombreNumerosNonLus,
                  ),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            // Filtre par site au-dessus de la liste, seulement quand le titre
            // a plusieurs sites (inutile sinon).
            if (etat.aPlusieursSites)
              SliverToBoxAdapter(child: _FiltreSite(etat: etat)),
            if (groupes.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(espacementGrand),
                  child: Text(
                    Textes.aucunChapitre,
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else ...<Widget>[
              // La légende reste en haut de la liste pendant le défilement :
              // le client garde le sens des colonnes sous les yeux.
              SliverToBoxAdapter(child: _LegendeChapitres(etat: etat)),
              SliverList.builder(
                itemCount: groupes.length,
                itemBuilder: (context, index) => _LigneGroupe(
                  // Clé par identifiant et non par numéro : plusieurs
                  // oneshots partagent le numéro 0 mais sont des lignes
                  // distinctes.
                  key: ValueKey<int?>(groupes[index].retenu.id),
                  etat: etat,
                  groupe: groupes[index],
                ),
              ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: espacementGrand)),
          ],
        );
      },
    );
  }
}

/// Haut de la fiche : couverture, informations, résumé, catégories, listes.
class _EnTete extends StatelessWidget {
  const _EnTete({
    required this.etat,
    required this.titre,
    required this.estLarge,
    required this.largeurDisponible,
  });

  final EtatTitre etat;
  final Titre titre;
  final bool estLarge;
  final double largeurDisponible;

  Future<void> _changerCouverture(BuildContext context) async {
    final message = await afficherDialogueCouverture(context, etat);
    if (message != null && context.mounted) {
      afficherMessage(context, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Couverture proportionnelle à la largeur : à côté des informations sur
    // grand écran, centrée au-dessus sur téléphone.
    final largeurCouverture = math.min(
      largeurDisponible *
          (estLarge ? fractionCouvertureFiche : fractionCouvertureFicheEtroite),
      largeurMaxCouvertureFiche,
    );
    // Le bouton de changement suit la couverture : sous elle, à la même
    // largeur, dans les deux dispositions.
    final couverture = SizedBox(
      width: largeurCouverture,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AspectRatio(
            aspectRatio: rapportCouverture,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(espacementPetit),
              // Fiche : vignette d'abord (immédiate, hors-ligne), puis
              // l'image en pleine taille dès qu'elle arrive.
              child: ImageCouverture(titre: titre, pleineTaille: true),
            ),
          ),
          TextButton.icon(
            onPressed: etat.estEnChangementCouverture
                ? null
                : () => _changerCouverture(context),
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text(
              Textes.changerCouverture,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
    final informations = _Informations(etat: etat, titre: titre);

    return Padding(
      padding: const EdgeInsets.all(espacementMoyen),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (estLarge)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                couverture,
                const SizedBox(width: espacementGrand),
                Expanded(child: informations),
              ],
            )
          else ...<Widget>[
            Center(child: couverture),
            const SizedBox(height: espacementMoyen),
            informations,
          ],
          const SizedBox(height: espacementGrand),
          Text(Textes.resume, style: theme.textTheme.titleMedium),
          const SizedBox(height: espacementPetit),
          SelectableText(
            (titre.resume ?? '').trim().isEmpty
                ? Textes.aucunResume
                : titre.resume!.trim(),
          ),
          // Juste sous le résumé du site : le client compare d'un coup d'œil
          // le texte du site et le sien, sans les confondre.
          const SizedBox(height: espacementGrand),
          BlocDescriptionPerso(etat: etat),
          const SizedBox(height: espacementGrand),
          Text(Textes.categories, style: theme.textTheme.titleMedium),
          const SizedBox(height: espacementPetit),
          if (etat.categories.isEmpty)
            const Text(Textes.aucuneCategorie)
          else
            Wrap(
              spacing: espacementPetit,
              runSpacing: espacementPetit,
              children: <Widget>[
                for (final categorie in etat.categories)
                  PastilleCategorie(nom: categorie.nom),
              ],
            ),
          const SizedBox(height: espacementGrand),
          Text(Textes.listes, style: theme.textTheme.titleMedium),
          const SizedBox(height: espacementPetit),
          Wrap(
            spacing: espacementPetit,
            runSpacing: espacementPetit,
            children: <Widget>[
              for (final liste in etat.listes)
                if (liste.id != null)
                  FilterChip(
                    label: Text(liste.nom),
                    selected: etat.idsListesDuTitre.contains(liste.id),
                    // « En attente » est tenue par l'application : sa puce
                    // montre l'état du titre sans pouvoir être changée.
                    tooltip: etat.estListeAutomatique(liste)
                        ? Textes.listeAutomatique
                        : null,
                    onSelected: etat.estListeAutomatique(liste)
                        ? null
                        : (coche) async {
                            if (!coche) {
                              final resultat = await etat.retirerDeLaListe(
                                liste.id!,
                              );
                              if (context.mounted) {
                                afficherResultat(context, resultat);
                              }
                              return;
                            }
                            final resultat = await etat.ajouterALaListe(
                              liste.id!,
                            );
                            if (!context.mounted) return;
                            // Titre rangé dans « Terminés » (ticket #20) :
                            // le client est prévenu que ses archives vont
                            // disparaître, avec le délai réglé.
                            final delai = resultat.donnee;
                            afficherResultat(
                              context,
                              resultat,
                              succes: delai == null
                                  ? null
                                  : Textes.titreTermineSuppression(delai),
                            );
                          },
                  ),
            ],
          ),
          const SizedBox(height: espacementGrand),
          SectionSitesTitre(
            etat: etat,
            // « Lire dans l'application » seulement là où le navigateur
            // intégré existe (Windows, Android).
            surLireDansApplication: EcranNavigateur.estDisponible(context)
                ? (url) async {
                    await EcranNavigateur.ouvrir(
                      context,
                      url,
                      idTitre: etat.idTitre,
                    );
                    await etat.charger();
                  }
                : null,
          ),
          const SizedBox(height: espacementGrand),
          _SectionLanguesTitre(etat: etat),
        ],
      ),
    );
  }
}

/// Langues appliquées à ce titre (réglage général, du site ou
/// personnalisées) et boutons pour les changer.
class _SectionLanguesTitre extends StatelessWidget {
  const _SectionLanguesTitre({required this.etat});

  final EtatTitre etat;

  Future<void> _modifier(BuildContext context) async {
    final choix = await showDialog<_ChoixLangues>(
      context: context,
      builder: (_) => _DialogueLanguesTitre(
        languesActuelles: etat.langues,
        languesGenerales: etat.languesGenerales,
        aLanguesPropres: etat.aLanguesPropres,
      ),
    );
    if (choix == null || !context.mounted) return;
    await _enregistrer(context, choix.langues);
  }

  Future<void> _enregistrer(BuildContext context, List<String>? langues) async {
    final resultat = await etat.modifierLangues(langues);
    if (context.mounted) {
      afficherResultat(
        context,
        resultat,
        succes: Textes.languesTitreEnregistrees(resultat.donnee),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final langues = etat.langues;
    final String description;
    if (etat.aLanguesPropres) {
      description = Textes.languesTitrePropres(langues);
    } else if (listEquals(langues, etat.languesGenerales)) {
      description = Textes.languesTitreGenerales(langues);
    } else {
      // Titre d'un site qui garde l'ancien réglage de langues par site.
      description = Textes.languesTitreSite(langues);
    }
    final occupe = etat.estEnActualisation;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(Textes.languesDuTitre, style: theme.textTheme.titleMedium),
        const SizedBox(height: espacementPetit),
        Text(description),
        const SizedBox(height: espacementPetit),
        // Boutons qui passent à la ligne sur un écran étroit.
        Wrap(
          spacing: espacementPetit,
          runSpacing: espacementPetit,
          children: <Widget>[
            OutlinedButton.icon(
              onPressed: occupe ? null : () => _modifier(context),
              icon: const Icon(Icons.translate),
              label: const Text(Textes.modifierLangues),
            ),
            if (etat.aLanguesPropres)
              TextButton(
                onPressed: occupe ? null : () => _enregistrer(context, null),
                child: const Text(Textes.revenirAuReglageGeneral),
              ),
          ],
        ),
      ],
    );
  }
}

/// Choix fait dans le dialogue des langues d'un titre : `null` = suivre le
/// réglage général.
class _ChoixLangues {
  const _ChoixLangues(this.langues);

  final List<String>? langues;
}

/// Dialogue des langues d'un titre : suivre « Mes langues », ou choisir des
/// langues propres à ce titre (brouillon local, enregistré à la validation).
class _DialogueLanguesTitre extends StatefulWidget {
  const _DialogueLanguesTitre({
    required this.languesActuelles,
    required this.languesGenerales,
    required this.aLanguesPropres,
  });

  final List<String> languesActuelles;
  final List<String> languesGenerales;
  final bool aLanguesPropres;

  @override
  State<_DialogueLanguesTitre> createState() => _EtatDialogueLanguesTitre();
}

class _EtatDialogueLanguesTitre extends State<_DialogueLanguesTitre> {
  late bool _personnalisees = widget.aLanguesPropres;

  // Brouillon de départ : les langues appliquées aujourd'hui, que le client
  // n'a plus qu'à ajuster.
  late List<String> _brouillon = List<String>.of(
    widget.languesActuelles.isEmpty
        ? widget.languesGenerales
        : widget.languesActuelles,
  );

  void _deplacer(String code, int decalage) {
    final index = _brouillon.indexOf(code);
    final cible = index + decalage;
    if (index < 0 || cible < 0 || cible >= _brouillon.length) return;
    setState(() {
      _brouillon = List<String>.of(_brouillon)
        ..removeAt(index)
        ..insert(cible, code);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text(Textes.languesDuTitre),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: largeurMaxFormulaire),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                Textes.explicationLanguesTitre(delaiSuppressionRegle(context)),
              ),
              const SizedBox(height: espacementMoyen),
              RadioGroup<bool>(
                groupValue: _personnalisees,
                onChanged: (valeur) =>
                    setState(() => _personnalisees = valeur ?? false),
                child: Column(
                  children: <Widget>[
                    RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: false,
                      title: const Text(Textes.suivreReglageGeneral),
                      subtitle: Text(
                        Textes.listeLangues(widget.languesGenerales),
                      ),
                    ),
                    const RadioListTile<bool>(
                      contentPadding: EdgeInsets.zero,
                      value: true,
                      title: Text(Textes.languesPersonnalisees),
                    ),
                  ],
                ),
              ),
              if (_personnalisees)
                EditeurLangues(
                  langues: _brouillon,
                  nombreMaximal: EtatParametres.nombreMaximalLangues,
                  surAjouter: (code) => setState(
                    () => _brouillon = <String>[..._brouillon, code],
                  ),
                  surRetirer: (code) => setState(
                    () => _brouillon = <String>[
                      for (final langue in _brouillon)
                        if (langue != code) langue,
                    ],
                  ),
                  surDeplacer: _deplacer,
                  surChoisirFavorite: (code) =>
                      _deplacer(code, -_brouillon.indexOf(code)),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(Textes.annuler),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context)
                  .pop(_ChoixLangues(_personnalisees ? _brouillon : null)),
          child: const Text(Textes.enregistrer),
        ),
      ],
    );
  }
}

/// Nom, informations, titres alternatifs, lien vers le site et crédit.
class _Informations extends StatelessWidget {
  const _Informations({required this.etat, required this.titre});

  final EtatTitre etat;
  final Titre titre;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final alternatifs = titre.titresAlternatifs;
    final source = etat.source;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SelectableText(titre.nom, style: theme.textTheme.headlineSmall),
        const SizedBox(height: espacementPetit),
        _LigneInfo(Textes.auteur, titre.auteur ?? Textes.inconnu),
        _LigneInfo(Textes.statut, titre.statut ?? Textes.inconnu),
        _LigneInfo(Textes.typeTitre, Textes.libelleTypeTitre(titre.typeTitre)),
        if (source != null) _LigneInfo(Textes.site, source.nom),
        Text(
          Textes.derniereVerification(titre.dateDerniereVerification),
          style: theme.textTheme.bodySmall,
        ),
        if (alternatifs.isNotEmpty)
          // Repliés par défaut : un titre MangaDex en a souvent une dizaine,
          // qui repousseraient le résumé et les chapitres hors de l'écran.
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(Textes.titresAlternatifs(alternatifs.length)),
            children: <Widget>[
              for (final alternatif in alternatifs)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: SelectableText(alternatif.nom),
                  trailing: alternatif.langue.isEmpty
                      ? null
                      : Text(alternatif.langue.toUpperCase()),
                ),
            ],
          ),
        const SizedBox(height: espacementPetit),
        OutlinedButton.icon(
          onPressed: () => ouvrirLienExterne(context, titre.urlTitre),
          icon: const Icon(Icons.open_in_new),
          label: const Text(Textes.ouvrirSurLeSite),
        ),
        if (etat.estMangaDex) ...<Widget>[
          const SizedBox(height: espacementPetit),
          // Crédit exigé par les règles d'usage de MangaDex
          // (PLAYBOOK.md section 6).
          Text(Textes.creditMangaDex, style: theme.textTheme.labelSmall),
        ],
      ],
    );
  }
}

/// Légende de la liste des chapitres : intitulés des colonnes, alignés sur
/// les lignes, puis sens des icônes hors-ligne.
class _LegendeChapitres extends StatelessWidget {
  const _LegendeChapitres({required this.etat});

  final EtatTitre etat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        espacementMoyen,
        0,
        espacementMoyen,
        espacementPetit,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (etat.gereTelechargements) ...<Widget>[
            Text(Textes.aideAppuiChapitre, style: theme.textTheme.bodySmall),
            const SizedBox(height: espacementPetit),
            const LegendeHorsLigne(),
            const SizedBox(height: espacementPetit),
          ],
          Text(Textes.aideSelectionChapitres, style: theme.textTheme.bodySmall),
          const SizedBox(height: espacementPetit),
          if (etat.aPlusieursSites) ...<Widget>[
            Text(Textes.legendeSiteChapitre, style: theme.textTheme.bodySmall),
            const SizedBox(height: espacementPetit),
          ],
          // Mêmes proportions que les lignes (_ColonnesChapitre) : chaque
          // intitulé tombe au-dessus de sa colonne, quelle que soit la
          // largeur de l'écran.
          _ColonnesChapitre(
            avecHorsLigne: etat.gereTelechargements,
            nom: Text(Textes.colonneChapitre, style: style),
            langue: Text(Textes.colonneLangue, style: style),
            date: Text(Textes.colonneDate, style: style),
            horsLigne: Text(
              Textes.colonneHorsLigne,
              style: style,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
            ),
            lu: Text(
              Textes.colonneLu,
              style: style,
              textAlign: TextAlign.center,
            ),
          ),
          const Divider(height: espacementPetit),
        ],
      ),
    );
  }
}

/// Filtre « Tous les sites / nom du site » au-dessus de la liste des chapitres.
class _FiltreSite extends StatelessWidget {
  const _FiltreSite({required this.etat});

  final EtatTitre etat;

  @override
  Widget build(BuildContext context) {
    // Puces dans un Wrap : elles passent à la ligne sur un écran étroit,
    // quel que soit le nombre de sites.
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        espacementMoyen,
        0,
        espacementMoyen,
        espacementPetit,
      ),
      child: Semantics(
        label: Textes.filtreSite,
        child: Wrap(
          spacing: espacementPetit,
          runSpacing: espacementPetit / 2,
          children: <Widget>[
            ChoiceChip(
              label: const Text(Textes.tousLesSites),
              selected: etat.idSiteFiltre == null,
              onSelected: (_) => etat.filtrerParSite(null),
            ),
            // Un lien seul sans chapitre n'a rien à filtrer (tâche T4).
            for (final site in etat.sitesAvecChapitres)
              ChoiceChip(
                label: Text(site.nomSite),
                selected: etat.idSiteFiltre == site.idSource,
                onSelected: (_) => etat.filtrerParSite(site.idSource),
              ),
          ],
        ),
      ),
    );
  }
}

/// Disposition commune à la légende et aux lignes : cinq colonnes en
/// proportions de la largeur (pas de largeur fixe en pixels).
class _ColonnesChapitre extends StatelessWidget {
  const _ColonnesChapitre({
    required this.avecHorsLigne,
    required this.nom,
    required this.langue,
    required this.date,
    required this.horsLigne,
    required this.lu,
  });

  final bool avecHorsLigne;
  final Widget nom;
  final Widget langue;
  final Widget date;
  final Widget horsLigne;
  final Widget lu;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(flex: flexColonneNom, child: nom),
        Expanded(flex: flexColonneLangue, child: langue),
        Expanded(flex: flexColonneDate, child: date),
        if (avecHorsLigne)
          Expanded(
            flex: flexColonneHorsLigne,
            child: Center(child: horsLigne),
          ),
        Expanded(
          flex: flexColonneLu,
          child: Center(child: lu),
        ),
      ],
    );
  }
}

/// Un numéro de chapitre : la version retenue, et les autres versions
/// (autres langues) repliées dessous.
class _LigneGroupe extends StatefulWidget {
  const _LigneGroupe({super.key, required this.etat, required this.groupe});

  final EtatTitre etat;
  final GroupeChapitres groupe;

  @override
  State<_LigneGroupe> createState() => _EtatLigneGroupe();
}

class _EtatLigneGroupe extends State<_LigneGroupe> {
  // Déplié d'office si une version cachée demande une décision du client
  // (suppression prévue, doublon) : sinon il ne la verrait pas.
  late bool _estDeplie = _autresDemandentAction;

  bool get _autresDemandentAction => widget.groupe.autres.any((chapitre) {
    final horsLigne = widget.etat.etatHorsLigne(chapitre);
    return horsLigne.aSuppressionPrevue ||
        (horsLigne.estDoublon &&
            horsLigne.statut == StatutHorsLigne.telecharge);
  });

  /// Ligne (numéro) sous le point [position] de l'écran, pendant un glisser
  /// de sélection : chaque ligne porte son groupe dans un [MetaData], que le
  /// test de toucher retrouve même hors de la ligne de départ.
  GroupeChapitres? _groupeSous(Offset position) {
    final resultat = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      resultat,
      position,
      View.of(context).viewId,
    );
    for (final entree in resultat.path) {
      final cible = entree.target;
      if (cible is RenderMetaData && cible.metaData is GroupeChapitres) {
        return cible.metaData as GroupeChapitres;
      }
    }
    return null;
  }

  void _etendre(Offset position) {
    final groupe = _groupeSous(position);
    if (groupe != null) widget.etat.etendreGlisser(groupe);
  }

  @override
  Widget build(BuildContext context) {
    final groupe = widget.groupe;
    final etat = widget.etat;
    final estSelectionne = etat.estEnSelection && etat.estSelectionne(groupe);
    // Deux gestes de sélection (X10) : appui long puis glisser (doigt, ou
    // souris tenue immobile), et clic maintenu puis glisser à la souris.
    // Le glisser à la souris ne gêne pas le défilement : à la souris, la
    // liste défile à la molette, pas en la tirant.
    return GestureDetector(
      onLongPressStart: (_) => etat.commencerGlisser(groupe),
      onLongPressMoveUpdate: (details) => _etendre(details.globalPosition),
      onLongPressEnd: (_) => etat.terminerGlisser(),
      child: GestureDetector(
        supportedDevices: const <PointerDeviceKind>{PointerDeviceKind.mouse},
        onPanStart: (_) => etat.commencerGlisser(groupe),
        onPanUpdate: (details) => _etendre(details.globalPosition),
        onPanEnd: (_) => etat.terminerGlisser(),
        child: MetaData(
          metaData: groupe,
          behavior: HitTestBehavior.translucent,
          child: Ink(
            // Fond teinté : la sélection se voit d'un coup d'œil en
            // faisant défiler, en plus de la case cochée.
            color: estSelectionne
                ? Theme.of(context).colorScheme.secondaryContainer
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _LigneChapitre(
                  etat: etat,
                  groupe: groupe,
                  chapitre: groupe.retenu,
                  estLu: groupe.estLu,
                  surBasculerLu: () =>
                      etat.marquerGroupeLu(groupe, estLu: !groupe.estLu),
                  autresVersions: groupe.autres.length,
                  autresATrier: _autresDemandentAction,
                  estDeplie: _estDeplie,
                  surDeplier: () => setState(() => _estDeplie = !_estDeplie),
                ),
                if (_estDeplie)
                  for (final autre in groupe.autres)
                    _LigneChapitre(
                      etat: etat,
                      groupe: groupe,
                      chapitre: autre,
                      estLu: autre.estLu,
                      surBasculerLu: () =>
                          etat.marquerLu(autre, estLu: !autre.estLu),
                      estSecondaire: true,
                    ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ligne d'un chapitre : nom, langue, date, état hors-ligne, lu.
///
/// Un appui n'ouvre jamais le site directement : chapitre téléchargé →
/// lecteur ; sinon, un menu propose de le télécharger ou de l'ouvrir sur le
/// site.
class _LigneChapitre extends StatelessWidget {
  const _LigneChapitre({
    required this.etat,
    required this.groupe,
    required this.chapitre,
    required this.estLu,
    required this.surBasculerLu,
    this.autresVersions = 0,
    this.autresATrier = false,
    this.estDeplie = false,
    this.surDeplier,
    this.estSecondaire = false,
  });

  final EtatTitre etat;

  /// Numéro auquel appartient la ligne (unité de la sélection).
  final GroupeChapitres groupe;
  final Chapitre chapitre;
  final bool estLu;
  final Future<ResultatAction<bool>> Function() surBasculerLu;
  final int autresVersions;

  /// Une des autres versions attend une décision (suppression prévue ou
  /// doublon) : mention orange sur la ligne repliée.
  final bool autresATrier;
  final bool estDeplie;
  final VoidCallback? surDeplier;
  final bool estSecondaire;

  Future<void> _surAppui(BuildContext context) async {
    // En mode sélection, un appui coche ou décoche la ligne au lieu de
    // l'ouvrir.
    if (etat.estEnSelection) {
      etat.basculerSelection(groupe);
      return;
    }
    final horsLigne = etat.etatHorsLigne(chapitre);
    if (horsLigne.statut == StatutHorsLigne.telecharge) {
      await _lire(context);
      return;
    }
    await _afficherMenu(context, horsLigne);
  }

  Future<void> _lire(BuildContext context) async {
    final etatLecteur = etat.creerEtatLecteur(chapitre);
    if (etatLecteur == null) return;
    await EcranLecteur.ouvrir(context, etatLecteur);
    // Au retour, des chapitres ont pu être lus et la file a pu avancer.
    await etat.charger();
  }

  Future<void> _afficherMenu(
    BuildContext context,
    EtatHorsLigne horsLigne,
  ) async {
    final nomSite = etat.nomSiteExterneDe(chapitre);
    // Navigateur intégré : Windows (et Android) seulement ; ailleurs, les
    // liens s'ouvrent comme avant dans le navigateur du système.
    final avecNavigateur = EcranNavigateur.estDisponible(context);
    final action = await showModalBottomSheet<_ActionChapitre>(
      context: context,
      showDragHandle: true,
      builder: (contexteMenu) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(
              title: Text(
                Textes.nomChapitre(chapitre.nom, chapitre.numero),
                style: Theme.of(contexteMenu).textTheme.titleMedium,
              ),
              subtitle: Text(Textes.libelleStatutHorsLigne(horsLigne.statut)),
            ),
            if (etat.gereTelechargements &&
                (horsLigne.statut == StatutHorsLigne.nonTelecharge ||
                    horsLigne.statut == StatutHorsLigne.echec))
              ListTile(
                leading: const Icon(Icons.download),
                title: Text(
                  horsLigne.statut == StatutHorsLigne.echec
                      ? Textes.reessayerTelechargement
                      : Textes.telecharger,
                ),
                onTap: () =>
                    Navigator.of(contexteMenu).pop(_ActionChapitre.telecharger),
              ),
            // Chapitre externe : seul le site de l'éditeur permet de le lire,
            // la page MangaDex n'y ferait que renvoyer.
            if (nomSite != null) ...<Widget>[
              ListTile(
                leading: const Icon(iconeLienExterne),
                title: Text(Textes.lireSur(nomSite)),
                onTap: () =>
                    Navigator.of(contexteMenu)
                        .pop(_ActionChapitre.lireSurSiteExterne),
              ),
              // « Lire sur … » ouvre le navigateur intégré : le navigateur
              // du système reste proposé à part.
              if (avecNavigateur)
                ListTile(
                  leading: const Icon(Icons.open_in_new),
                  title: const Text(Textes.ouvrirNavigateurExterne),
                  onTap: () =>
                      Navigator.of(contexteMenu)
                          .pop(_ActionChapitre.ouvrirExterneNavigateur),
                ),
            ] else ...<Widget>[
              if (avecNavigateur)
                ListTile(
                  leading: const Icon(Icons.public),
                  title: const Text(Textes.lireEnLigne),
                  onTap: () =>
                      Navigator.of(contexteMenu)
                          .pop(_ActionChapitre.lireEnLigne),
                ),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: const Text(Textes.ouvrirSurLeSite),
                onTap: () =>
                    Navigator.of(contexteMenu).pop(_ActionChapitre.ouvrirSite),
              ),
            ],
            ListTile(
              leading: Icon(estLu ? Icons.remove_done : Icons.done),
              title: Text(estLu ? Textes.marquerNonLu : Textes.marquerLu),
              onTap: () =>
                  Navigator.of(contexteMenu).pop(_ActionChapitre.basculerLu),
            ),
            // Reprendre un titre en cours (X10) : tous les chapitres
            // jusqu'à celui-ci, toutes langues, d'un seul geste.
            ListTile(
              leading: const Icon(Icons.done_all),
              title: const Text(Textes.marquerLusJusquIci),
              onTap: () =>
                  Navigator.of(contexteMenu).pop(_ActionChapitre.lusJusquIci),
            ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _ActionChapitre.telecharger:
        await _lancerTelechargement(context);
      // Ouvertures dans le navigateur du système : notées dans « Lus
      // récemment » (ticket #19) avant d'ouvrir la page.
      case _ActionChapitre.ouvrirSite:
        await etat.enregistrerOuverture(chapitre);
        if (context.mounted) {
          await ouvrirLienExterne(context, chapitre.urlChapitre);
        }
      case _ActionChapitre.lireSurSiteExterne:
        await _lireSurSiteExterne(context);
      case _ActionChapitre.ouvrirExterneNavigateur:
        final url = chapitre.urlExterne;
        if (url != null) {
          await etat.enregistrerOuverture(chapitre);
          if (context.mounted) await ouvrirLienExterne(context, url);
        }
      case _ActionChapitre.lireEnLigne:
        await _lireDansNavigateur(context, chapitre.urlChapitre);
      case _ActionChapitre.basculerLu:
        final resultat = await surBasculerLu();
        if (context.mounted) afficherResultat(context, resultat);
      case _ActionChapitre.lusJusquIci:
        final resultat = await etat.marquerLusJusqua(chapitre.numero);
        if (context.mounted) {
          afficherResultat(
            context,
            resultat,
            succes: Textes.chapitresMarques(resultat.donnee ?? 0, lu: true),
          );
        }
    }
  }

  /// Ouvre un chapitre externe sur le site de l'éditeur : navigateur intégré
  /// sous Windows (et Android), sinon navigateur du système.
  Future<void> _lireSurSiteExterne(BuildContext context) async {
    final url = chapitre.urlExterne;
    if (url == null) return;
    await _lireDansNavigateur(context, url);
  }

  /// Ouvre [url] dans le navigateur intégré, puis relit la fiche au retour
  /// (chapitres lus ou enregistrés depuis le navigateur).
  Future<void> _lireDansNavigateur(BuildContext context, String url) async {
    final integre = EcranNavigateur.estDisponible(context);
    // Sans navigateur intégré (Linux), la page part dans le navigateur du
    // système : l'ouverture est notée ici, faute de service de lecture web.
    if (!integre) await etat.enregistrerOuverture(chapitre);
    if (!context.mounted) return;
    await EcranNavigateur.ouvrir(context, url, idTitre: etat.idTitre);
    if (integre) await etat.charger();
  }

  /// Bouton de la colonne hors-ligne : l'action dépend de l'état.
  Future<void> _surAppuiHorsLigne(
    BuildContext context,
    EtatHorsLigne horsLigne,
  ) async {
    switch (horsLigne.statut) {
      case StatutHorsLigne.externe:
        await _lireSurSiteExterne(context);
      case StatutHorsLigne.telecharge:
        final nom = Textes.nomChapitre(chapitre.nom, chapitre.numero);
        final confirme = await confirmerSuppressionTelechargement(context, nom);
        if (!confirme || !context.mounted) return;
        final resultat = await etat.supprimerTelechargement(chapitre);
        if (context.mounted) {
          afficherResultat(
            context,
            resultat,
            succes: Textes.telechargementSupprime,
          );
        }
      case StatutHorsLigne.enFile:
      case StatutHorsLigne.enCours:
        final resultat = await etat.supprimerTelechargement(chapitre);
        if (context.mounted) afficherResultat(context, resultat);
      case StatutHorsLigne.echec:
      case StatutHorsLigne.nonTelecharge:
        await _lancerTelechargement(context);
    }
  }

  /// Ajoute le chapitre à la file ; au premier téléchargement de la
  /// session, propose ensuite la notification de progression (Android).
  Future<void> _lancerTelechargement(BuildContext context) async {
    final resultat = await etat.telecharger(chapitre);
    if (!context.mounted) return;
    afficherResultat(context, resultat, succes: Textes.telechargementAjoute);
    // Après le message : le téléchargement est déjà parti, la boîte ne le
    // retarde pas.
    if (resultat.estReussi) await proposerNotificationsTelechargement(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final couleurs = theme.colorScheme;
    final horsLigne = etat.etatHorsLigne(chapitre);
    final aSuppression = horsLigne.aSuppressionPrevue;
    final estDoublon =
        !aSuppression &&
        horsLigne.estDoublon &&
        horsLigne.statut == StatutHorsLigne.telecharge;
    // Décisions du client : rouge pour une suppression prévue, orange pour
    // un doublon ; sinon les chapitres lus sont atténués (les nouveautés
    // ressortent).
    final Color? couleurAlerte = aSuppression
        ? couleurSuppressionPrevue(couleurs)
        : (estDoublon ? couleurDoublon(couleurs) : null);
    final couleurTexte = couleurAlerte ?? (estLu ? couleurs.outline : null);
    final styleDetail = theme.textTheme.bodySmall?.copyWith(
      color: couleurTexte,
    );
    final reste = horsLigne.tempsAvantSuppression(etat.maintenant);
    final nomSite = etat.nomSiteExterneDe(chapitre);
    // Site d'origine, seulement quand le titre en a plusieurs.
    final siteOrigine = etat.aPlusieursSites ? etat.nomSiteDe(chapitre) : null;
    // Clic droit (ordinateur) : le menu du chapitre, même pour un chapitre
    // téléchargé, dont l'appui ouvre directement le lecteur.
    return InkWell(
      onTap: () => _surAppui(context),
      onSecondaryTap: etat.estEnSelection
          ? null
          : () => _afficherMenu(context, horsLigne),
      child: Ink(
        // Fond rouge léger : la ligne se repère en faisant défiler une longue
        // liste, même avant d'en lire le texte.
        color: aSuppression
            ? couleurs.errorContainer.withValues(
                alpha: opaciteFondSuppressionPrevue,
              )
            : null,
        child: Padding(
          // Les autres versions sont décalées : on voit qu'elles appartiennent
          // au numéro du dessus.
          padding: EdgeInsets.fromLTRB(
            estSecondaire ? espacementGrand + espacementMoyen : espacementMoyen,
            espacementPetit / 2,
            espacementMoyen,
            espacementPetit / 2,
          ),
          child: _ColonnesChapitre(
            avecHorsLigne: etat.gereTelechargements,
            // Case à cocher dans la colonne du nom (mode sélection) : les
            // autres colonnes restent alignées sur la légende.
            nom: Row(
              children: <Widget>[
                if (etat.estEnSelection && !estSecondaire)
                  Checkbox(
                    value: etat.estSelectionne(groupe),
                    onChanged: (_) => etat.basculerSelection(groupe),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        Textes.nomChapitre(chapitre.nom, chapitre.numero),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: couleurTexte,
                          fontWeight: estLu || estSecondaire
                              ? null
                              : FontWeight.w600,
                        ),
                      ),
                      if (siteOrigine != null)
                        Text(
                          Textes.chapitreDuSite(siteOrigine),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: styleDetail,
                        ),
                      // Mention sous le nom, visible même sans la colonne
                      // hors-ligne : le client sait d'emblée où se lit ce chapitre.
                      if (nomSite != null)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              iconeLienExterne,
                              size: theme.textTheme.bodySmall?.fontSize,
                              color: couleurHorsLigne(
                                StatutHorsLigne.externe,
                                couleurs,
                              ),
                            ),
                            const SizedBox(width: espacementPetit / 2),
                            Flexible(
                              child: Text(
                                Textes.publieSur(nomSite),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: styleDetail,
                              ),
                            ),
                          ],
                        ),
                      if (autresVersions > 0)
                        InkWell(
                          onTap: surDeplier,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Flexible(
                                child: Text(
                                  autresATrier
                                      ? '${Textes.autresVersions(autresVersions)} · '
                                            '${Textes.versionsATrier}'
                                      : Textes.autresVersions(autresVersions),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: autresATrier
                                        ? couleurDoublon(couleurs)
                                        : couleurs.primary,
                                  ),
                                ),
                              ),
                              Icon(
                                estDeplie
                                    ? Icons.expand_less
                                    : Icons.expand_more,
                                size: theme.textTheme.bodySmall?.fontSize,
                                color: couleurs.primary,
                              ),
                            ],
                          ),
                        ),
                      if (aSuppression && reste != null) ...<Widget>[
                        Text(
                          Textes.suppressionDans(reste),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: couleurAlerte,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          Textes.explicationSuppressionPrevue,
                          style: theme.textTheme.bodySmall,
                        ),
                        _ActionsArchive(
                          enfants: <Widget>[
                            TextButton(
                              onPressed: () => _garder(context),
                              child: const Text(Textes.garder),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: couleurAlerte,
                              ),
                              onPressed: () => _supprimerMaintenant(context),
                              child: const Text(Textes.supprimerMaintenant),
                            ),
                          ],
                        ),
                      ],
                      if (estDoublon) ...<Widget>[
                        Text(
                          Textes.explicationDoublon,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: couleurAlerte,
                          ),
                        ),
                        _ActionsArchive(
                          enfants: <Widget>[
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: couleurAlerte,
                              ),
                              onPressed: () => _supprimerDoublon(context),
                              child: const Text(Textes.supprimerCeDoublon),
                            ),
                          ],
                        ),
                      ],
                      // Repère « gardé » : le client sait pourquoi ce chapitre
                      // échappe aux règles, et peut revenir dessus.
                      if (chapitre.estGarde &&
                          horsLigne.statut == StatutHorsLigne.telecharge)
                        _ActionsArchive(
                          enfants: <Widget>[
                            Tooltip(
                              message: Textes.infoGarde,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    Icons.push_pin,
                                    size: theme.textTheme.bodySmall?.fontSize,
                                    color: couleurs.primary,
                                  ),
                                  const SizedBox(width: espacementPetit / 2),
                                  Text(
                                    Textes.garde,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: couleurs.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: () => _nePlusGarder(context),
                              child: const Text(Textes.nePlusGarder),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                // « ⋮ » d'un chapitre téléchargé : son appui ouvre le
                // lecteur et l'appui long sélectionne, ce bouton garde donc
                // l'accès au menu sur téléphone (sans clic droit).
                if (!etat.estEnSelection &&
                    horsLigne.statut == StatutHorsLigne.telecharge)
                  IconButton(
                    tooltip: Textes.ouvrirMenuChapitre,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.more_vert),
                    onPressed: () => _afficherMenu(context, horsLigne),
                  ),
              ],
            ),
            langue: Text(
              chapitre.langue.isEmpty ? '—' : chapitre.langue.toUpperCase(),
              style: styleDetail,
            ),
            date: Text(
              chapitre.datePublication == null
                  ? '—'
                  : Textes.formaterDate(chapitre.datePublication!),
              style: styleDetail,
            ),
            horsLigne: IconButton(
              tooltip: Textes.infoBulleHorsLigne(horsLigne),
              onPressed: () => _surAppuiHorsLigne(context, horsLigne),
              icon: IndicateurHorsLigne(etat: horsLigne),
            ),
            lu: IconButton(
              tooltip: estLu ? Textes.marquerNonLu : Textes.marquerLu,
              icon: Icon(
                estLu ? Icons.check_circle : Icons.circle_outlined,
                color: estLu ? couleurs.outline : couleurs.primary,
              ),
              onPressed: () async {
                final resultat = await surBasculerLu();
                if (context.mounted) afficherResultat(context, resultat);
              },
            ),
          ),
        ),
      ),
    );
  }

  /// « Garder » : la suppression prévue est annulée pour de bon.
  Future<void> _garder(BuildContext context) async {
    final resultat = await etat.garder(chapitre);
    if (context.mounted) {
      afficherResultat(context, resultat, succes: Textes.chapitreGarde);
    }
  }

  /// « Ne plus garder » : le chapitre suit de nouveau les règles.
  Future<void> _nePlusGarder(BuildContext context) async {
    final resultat = await etat.nePlusGarder(chapitre);
    if (context.mounted) {
      afficherResultat(context, resultat, succes: Textes.gardeRetiree);
    }
  }

  /// « Supprimer maintenant » : sans confirmation, le client vient de
  /// choisir entre deux boutons explicites et l'archive allait de toute
  /// façon être supprimée.
  Future<void> _supprimerMaintenant(BuildContext context) async {
    final resultat = await etat.supprimerMaintenant(chapitre);
    if (context.mounted) {
      afficherResultat(
        context,
        resultat,
        succes: Textes.telechargementSupprime,
      );
    }
  }

  /// Suppression d'un doublon : confirmée, car rien ne l'aurait supprimé
  /// sans l'action du client.
  Future<void> _supprimerDoublon(BuildContext context) async {
    final confirme = await confirmerSuppressionTelechargement(
      context,
      Textes.nomChapitre(chapitre.nom, chapitre.numero),
    );
    if (!confirme || !context.mounted) return;
    final resultat = await etat.supprimerMaintenant(chapitre);
    if (context.mounted) {
      afficherResultat(
        context,
        resultat,
        succes: Textes.telechargementSupprime,
      );
    }
  }
}

/// Boutons d'action sous le nom d'un chapitre (suppression prévue,
/// doublon) : compacts, et passent à la ligne si la colonne est étroite.
class _ActionsArchive extends StatelessWidget {
  const _ActionsArchive({required this.enfants});

  final List<Widget> enfants;

  @override
  Widget build(BuildContext context) {
    return TextButtonTheme(
      data: TextButtonThemeData(
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: espacementPetit),
        ),
      ),
      child: Wrap(
        spacing: espacementPetit / 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: enfants,
      ),
    );
  }
}

/// Actions du menu d'un chapitre non téléchargé.
enum _ActionChapitre {
  telecharger,
  ouvrirSite,
  lireSurSiteExterne,
  ouvrirExterneNavigateur,
  lireEnLigne,
  basculerLu,
  lusJusquIci,
}

/// Ligne « Libellé : valeur ».
class _LigneInfo extends StatelessWidget {
  const _LigneInfo(this.libelle, this.valeur);

  final String libelle;
  final String valeur;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: espacementPetit / 2),
      child: Text.rich(
        TextSpan(
          children: <InlineSpan>[
            TextSpan(
              text: Textes.libelleInfo(libelle),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            TextSpan(text: valeur),
          ],
        ),
      ),
    );
  }
}
