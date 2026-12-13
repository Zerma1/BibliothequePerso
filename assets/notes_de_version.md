## 0.8.2 (2026-12-13)

- **Case « Téléchargés » sur téléphone** : elle n'est plus coupée au bord de l'écran ; si la place manque, la ligne des filtres passe sur deux lignes.
- **Notifications (Android)** : au premier démarrage, Android demande une fois l'autorisation d'afficher les notifications, pour voir la progression des téléchargements en arrière-plan. Refuser ne change rien d'autre ; vous pourrez l'autoriser plus tard dans Paramètres, Téléchargements.
## 0.8.1 (2026-12-13)

- **Télécharger automatiquement en arrière-plan** (Android, Paramètres, Téléchargements) : activé par défaut. Les téléchargements continuent quand vous quittez l'application (avec la notification de progression) et pendant les recherches automatiques de nouveaux chapitres. Désactivé, rien ne se télécharge en arrière-plan : les nouveaux chapitres se téléchargent à l'ouverture de l'application. La connexion limitée, la taille maximale et les règles de conservation restent respectées. La fenêtre qui proposait les notifications après le premier téléchargement est retirée.
- **Filtre « Téléchargés »** : c'est maintenant une case à cocher, sur la même ligne que les autres filtres.
## 0.8.0 (2026-12-13)

- **Téléchargements en arrière-plan (Android)** : une notification affiche la progression, et les téléchargements continuent quand vous quittez l'application. Android demande une fois l'autorisation d'afficher les notifications ; les téléchargements marchent aussi si vous refusez. Ils s'arrêtent si vous fermez l'application depuis la liste des applications récentes.
- **Connexion limitée, aussi sur PC** : le réglage « Ne pas télécharger sur une connexion limitée » existe maintenant sous Windows et Linux. Le partage de connexion d'un téléphone (ou un réseau marqué « limité » dans Windows) met les téléchargements en attente d'une autre connexion.
- **Filtre « Téléchargés »** dans la Bibliothèque : seulement les titres qui ont des chapitres lisibles sans connexion.
## 0.7.1 (2026-12-08)

- **Lus récemment** (bouton horloge de la Bibliothèque) : les derniers titres ouverts, avec le chapitre et le moment de l'ouverture. Toucher une ligne ouvre la fiche ; le bouton lecture reprend un chapitre téléchargé. Menu pour effacer l'historique.
- **Sites par API** : à l'ajout d'un site, « Ajouter un site par API (clé ou jeton) » permet de fournir une clé ou un jeton, envoyé seulement à ce site. Dans l'onglet Sources, le bouton clé de chaque site affiche (masqués), modifie ou efface ses identifiants.
- **Export** : case « Inclure les identifiants d'API », décochée par défaut. Le fichier contient alors vos clés en clair : ne le partagez pas. Elles sont restaurées à l'import.
## 0.7.0 (2026-12-08)

- **Télécharger seulement en Wi-Fi** (Android, Paramètres, Téléchargements) : sur données mobiles, les téléchargements attendent le Wi-Fi (bandeau « En attente du Wi-Fi » dans l'onglet Téléchargements) et reprennent seuls dès que le Wi-Fi revient. Les recherches de nouveaux chapitres en arrière-plan attendent aussi un réseau Wi-Fi. Un chapitre déjà commencé se termine même si le Wi-Fi se coupe.
- **Bientôt** : boutons « Lus récemment » et « Ajouter un site par API » préparés pour les prochaines versions 0.7.x.
## 0.6.2 (2026-12-06)

- **Liste « Terminés »** : un titre rangé dans « Terminés » ne télécharge plus rien, et ses chapitres téléchargés sont supprimés après le délai de suppression réglé (sauf ceux marqués « Garder »).
- **Recherche des nouveaux chapitres** : seulement pour les titres Favoris et Suivis. Les autres s'actualisent avec le bouton de leur fiche.
- **Limite de taille** (Paramètres, Téléchargements) : choisissez la place maximale des chapitres. Les Favoris passent avant les Suivis ; si la place manque pour un nouveau chapitre d'un Favori, les plus anciens chapitres des titres seulement suivis sont supprimés.
- **Dossier des chapitres** : bouton « Parcourir… » ; sous Android, liste des emplacements utilisables (mémoire de l'application, stockage du téléphone, carte SD) au lieu d'une erreur de droits.
- **Grandes bibliothèques** : chargements bien plus légers avec des centaines de titres (onglets Téléchargements et Mises à jour, couvertures).
## 0.6.1 (2026-12-04)

- **Lecture en plein écran** : les barres du haut et du bas sont masquées pendant la lecture (sous Android, les barres du téléphone aussi). Un appui au centre de la page les affiche ou les masque ; sous Windows, la touche Échap aussi.
- **Lecture web** : la page occupe tout l'écran. Une bulle flottante, déplaçable, ouvre les commandes : retour au titre, enregistrer ce chapitre, navigation, recharger, ouvrir dans le navigateur. Pendant un enregistrement, sa progression reste visible autour de la bulle.
## 0.6.0 (2026-12-03)

- **Ajout par l'adresse d'un chapitre** : collez l'adresse d'un chapitre en cours de lecture, l'application retrouve la page du titre toute seule. Si elle n'est pas sûre de la page, elle vous demande de coller l'adresse du titre plutôt que de deviner.
- **Site ajouté automatiquement** : un titre d'un site pas encore configuré dans « Sources » peut être ajouté directement ; le site est reconnu et ajouté en même temps. Rien n'est enregistré si la lecture échoue.
- Une fenêtre « Ajout terminé » indique l'adresse retrouvée et le site ajouté.
## 0.5.6 (2026-12-02)

- **Export sur Android** : à la fin de l'export, choisissez où enregistrer chaque fichier (Téléchargements, Drive…) avec « Enregistrer sous… ». Avant, le fichier restait dans un dossier interne inaccessible.

## 0.5.5 (2026-12-02)

- **Versions de test** : dans Paramètres, mise à jour, activez « Recevoir aussi les versions de test » pour recevoir les versions pas encore validées et aider à trouver les bugs. Désactivé par défaut.
- **Mise à jour sur Android** : « Mettre à jour » télécharge la nouvelle version, vérifie le fichier et ouvre directement l'installateur d'Android. La première fois, Android demande d'autoriser l'application à installer des mises à jour.

## 0.5.4 (2026-12-02)

- **Mises à jour Android** : l'application Android est maintenant signée avec une clé fixe. À partir de cette version, chaque nouvelle version s'installe par-dessus la précédente, sans désinstaller ni perdre vos données. Pour passer à la 0.5.4, une dernière désinstallation est nécessaire : exportez d'abord votre bibliothèque, puis réimportez-la.

## 0.5.2 (2026-12-02)

- **Icône Android** : l'application affiche maintenant son propre logo sur le téléphone, adapté à la forme des icônes et aux thèmes d'Android.
- **Tickets depuis Android** : le texte du ticket est copié avant l'ouverture de GitHub. Si la page affiche un modèle vide, remplacez-le par le texte copié pour que le ticket reste suivi dans « Mes tickets ».

## 0.5.1 (2026-12-02)

- **Progression de lecture dans l'export** : cochez « Inclure la progression de lecture » pour garder le dernier chapitre lu de chaque titre dans le fichier exporté.
- **Reprise de la progression à l'import** : les chapitres sont marqués lus jusqu'au dernier chapitre lu du fichier, seulement si vous êtes moins avancé sur cet appareil. Pour un titre qui n'a pas encore ses chapitres, la progression est appliquée dès leur arrivée.
- **Tickets classés automatiquement** : un bug, une suggestion ou une question reçoit tout seul la bonne étiquette sur GitHub.
- **Notes de mise à jour** dans Paramètres, À propos ; après une mise à jour, un bandeau propose une fois de voir les nouveautés.
- **Android et Linux** : l'application est maintenant aussi proposée pour ces deux systèmes.

## 0.4.1 (2026-12-02)

- **Mes tickets** (Paramètres, Aide et retours) : signalez un bug, proposez une suggestion ou posez une question depuis l'application, puis suivez son état et les réponses sans quitter l'application.
- **Mise à jour automatique** : l'application vérifie une fois par jour si une nouvelle version existe. Un bandeau « Mettre à jour » la télécharge, l'installe et relance l'application. Réglage dans les Paramètres.

## 0.3.3 (2026-11-27)

- **Installateur unique** : un seul fichier pour installer, mettre à jour, désinstaller ou tout supprimer.
- **Choix des dossiers à l'installation** : dossier des chapitres (disque, lecteur réseau ou NAS) et dossier de la base. Ils sont retrouvés après une désinstallation qui garde vos données.
- **Désinstallation à la carte** : vous choisissez de garder ou non les chapitres téléchargés, les sites et les titres. Les mêmes choix sont proposés depuis les Applications installées de Windows.
- **Fermer la fenêtre la réduit dans les icônes masquées** (près de l'horloge) : la surveillance et les téléchargements continuent. Menu de l'icône : Ouvrir, Rechercher les nouveaux chapitres, Quitter.
- **Démarrer avec Windows** (Paramètres, Démarrage) : Désactivé, Pleine fenêtre ou Icône masquée.
- **Apparence** : thème Système, Clair ou Sombre.
- **Nouveau logo**.
- **Jauges** pour tous les réglages chiffrés, avec des boutons - et +.
- **Durée avant suppression** des chapitres réglable de 1 heure à 30 jours (24 heures par défaut).
- **Supprimer tous les chapitres à supprimer** d'un seul bouton dans l'onglet Téléchargements.
- **Import** : bouton « Parcourir… » pour choisir le fichier d'export.
- Si des chapitres existent déjà dans un autre dossier, un bandeau propose de les déplacer.
- Corrigé : après « Quitter » depuis l'icône, l'application restait ouverte en arrière-plan.

## 0.2.5 (2026-11-25)

- **Plusieurs sites pour un même titre** : ajoutez un autre site à un titre, retirez-le ou choisissez le site principal. Une seule version par chapitre : votre langue préférée d'abord.
- **Nouveaux sites** : WEBTOON, Scan-Manga et de nombreux sites de scans (suivi des chapitres, et téléchargement quand le site le permet).
- **Site en simple lien** : un site qui ne peut pas être lu peut quand même être ajouté pour l'ouvrir dans le navigateur. « Pourquoi ce site n'est pas lisible ? » explique les raisons.
- **Navigateur intégré** (Windows) : lisez un chapitre en ligne sans quitter l'application. Le chapitre affiché est reconnu et marqué comme lu quand vous passez au suivant. « Enregistrer ce chapitre » le garde pour une lecture hors ligne quand le site le permet.
- **Listes personnelles** : créez, renommez, supprimez et réordonnez vos listes. Nouvelles listes **Terminés**, **Planifié** et **En attente**.
- **Onglet Mises à jour** : vos titres triés par dernière parution dans vos langues.
- **Filtres** : catégories incluses ou exclues, niveau de contenu, recherche par site.
- **Catégories regroupées** : « Survival » et « Survie » ne font plus qu'une seule catégorie.
- **Ma description** : ajoutez vos propres notes sur la fiche d'un titre.
- **Ajout d'un titre par recherche** sur MangaDex.
- **Chapitres lus en lot** : sélection de plusieurs chapitres, « Marquer lus jusqu'ici ».
- **Dossier des chapitres au choix** : disque local, lecteur réseau ou NAS, avec déplacement des chapitres déjà téléchargés.
- **Archive complète** : télécharger tous les chapitres de tous les titres, sans suppression automatique (conseillé avec un NAS).
- **Téléchargements simultanés** réglables de 1 à 32.
- **Export et import** de votre bibliothèque (titres, sites, listes, catégories).
- **Journal de l'application** et **rapports d'erreur** pour aider à comprendre un problème.
- **Couverture au choix**, parmi celles du site ou une image de l'appareil.
- Paramètres rangés en sections pliables.
- Corrigé : les couvertures s'affichent ; les chapitres se téléchargent dès l'ajout d'un titre ; plus aucun chapitre dans une langue non choisie ; l'application s'ouvre de nouveau après le passage par une ancienne version.

## 0.1.0 (2026-11-16)

- **Première version** : ajout d'un manga MangaDex par son adresse, avec sa fiche complète (titres alternatifs, catégories, auteur, couverture, résumé).
- **Bibliothèque** : listes Favoris et Suivis, filtre par catégorie, recherche dans les titres.
- **Téléchargement hors ligne** des chapitres selon vos règles, avec suppression automatique différée de 24 heures.
- **Langues** : vos langues par ordre de préférence (français puis anglais par défaut).
- **Lecteur intégré** : défilement continu, zoom, chapitre suivant.
- **Recherche des nouveaux chapitres** à heures fixes, de 1 à 24 fois par jour.
