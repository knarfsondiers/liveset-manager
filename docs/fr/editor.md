# L'éditeur

L'éditeur est une page web servie par le norns (ou par l'app de bureau). Chaque modification
est enregistrée automatiquement un instant après ; le point à côté du nom de la page passe au
vert une fois l'enregistrement fait. Si le même Liveset est modifié sur deux appareils à la
fois, le second est invité à recharger au lieu d'écraser le premier. Avant chaque
enregistrement, une copie de la version précédente est gardée (voir
[Données et sauvegardes](data.md)).

Anglais et français sont disponibles (en haut à droite).

## Livesets

La page d'accueil montre une carte par **setup** (un rig, voir [Notions](concepts.md#setup)).
Son en-tête porte le nom du setup (un lien vers sa page), ses machines en pastilles (⏱ marque
le maître d'horloge ; un setup jamais réglé indique qu'il utilise toute la bibliothèque),
**Modifier le setup** et **Exporter le setup**. En dessous, ses Livesets ; pour chacun :
renommer, dupliquer, **Changer de setup**, exporter, supprimer (il part dans une corbeille,
d'où on peut le récupérer). **+ Nouveau Liveset** ne demande que le nom du Liveset. Un setup
vide est affiché aussi.

En haut, **+ Nouveau setup** demande son nom, les machines qu'il utilise (cochées, dans
l'ordre de la bibliothèque) et le maître d'horloge (ou aucun). **Importer…** est à côté.

**Changer de setup** déplace un Liveset vers un autre setup. La fenêtre signale les machines
que le Liveset utilise (pistes, macros, montées) et que le setup cible n'a pas : leurs pistes,
réglages et macros n'enverront rien tant que vous ne les y ajoutez pas.

**Modifier le setup** (ou le nom du setup) ouvre sa page : les machines du rig, leur ordre
(↑ ↓), le rôle d'horloge de chacune (maître, suit l'horloge, sans horloge ; une seule machine
peut être maître d'horloge), **Retirer** et **Ajouter**. **Renommer** renomme son dossier, les
Livesets qu'il contient et le dernier Liveset chargé par le norns. **Supprimer le setup** n'est
proposé que s'il ne contient aucun Liveset. La page liste les Livesets de ce setup.

## Un Liveset

- Les **morceaux** dans l'ordre du set. Glissez la poignée ⠿ pour déplacer un morceau (ou
  donnez-lui le focus et utilisez les flèches du clavier), **Dupliquer** le copie juste après.
- **Ajouter le morceau** : un titre, puis la page du morceau s'ouvre.
- **Macros du Liveset** : les macros de tout le Liveset et leurs 16 slots
  (voir [Macros](#macros)).
- **Exporter** sur une ligne de morceau, et **Importer un morceau…** à côté d'Ajouter le
  morceau : voir [Exporter et importer un morceau](#exporter-et-importer-un-morceau).
- **Écart de tempo accepté pour les transitions** : ± n BPM. Un morceau plus éloigné que ça de
  celui qui joue est marqué `!` sur le norns (hors tempo).

## Un morceau

En haut : titre, **BPM**, **Les mutes tombent** (le réglage du Liveset, ou un propre à ce
morceau), **Tonalité** (Camelot). L'en-tête porte aussi **Macros du morceau (n)** (cerné de
la couleur du morceau quand il règle des macros ou des slots) et **Exporter le morceau**.

### Pistes

Une façade par machine du setup, disposée comme sur la machine. Cliquez une
case libre pour ajouter une piste, une case utilisée pour la modifier :

- **Où elle se trouve** : cliquez une autre case pour la déplacer (sur une autre machine
  aussi).
- **Instrument** (le nom), **rôle** (deviné d'après le nom tant que vous n'en choisissez pas),
  **groupe de mix**, **nature**, **pense-bête**.
- **Supprimer la piste** (demande confirmation).

Une nouvelle piste part muette dans toutes les sections existantes : allumez-la là où elle
joue.

### Sections

Une ligne par section. Sur chaque ligne :

- la **poignée** ⠿ à gauche : glissez-la pour déplacer la section exactement où elle doit
  aller (souris ou doigt ; flèches du clavier quand elle a le focus) ;
- le **✕** en haut à droite : supprimer la section (demande confirmation ; une montée qui y
  dropait perd sa cible) ;
- le **nom** : cliquez-le pour ouvrir le dialogue de la section ;
- un champ **pattern** par machine : vide, la machine garde le pattern qu'elle joue ; le champ
  affiche le format attendu, qui vient du profil de la machine (par ex. `A01–H16` ou `1–128`).
  Une saisie hors format passe en rouge, n'est pas enregistrée, et la ligne dit pourquoi ;
- les **pads** : cliquez pour allumer (active) ou couper une piste dans cette section ;
- **Dupliquer** : une copie juste après, avec ses patterns, ses pads, ses réglages, ses
  macros et sa montée ;
- **Macros** : les macros de la section et ses surcharges de slots.

Une machine hors du setup s'affiche *absente du setup*.

### Le dialogue de section

- **Nom**, et deux cases : **Les transitions arrivent ici** / **Les transitions partent
  d'ici**. Sans section marquée pour l'arrivée, une transition arrive sur la première section
  du morceau où son kick joue.
- **Pense-bête** (« Quoi moduler ») : deux ou trois lignes courtes, affichées sur l'écran du
  norns.
- **Réglages envoyés au début de la section** : piste, paramètre (pris dans la table des CC de
  la machine), valeur.
- **Montée** : voir [Montées](playing.md#montées).
- Monter / descendre, supprimer.

## Macros

Trois niveaux, trois pages : celle du Liveset (depuis la page du Liveset), celle du morceau
(**Macros du morceau (n)** dans l'en-tête du morceau) et celle de chaque section (depuis une
ligne de section). Les slots se superposent : un morceau surcharge les slots du Liveset qu'il
règle, une section ceux du morceau.

- **Slots** : 16 slots, deux rangées de 8. Chaque
  slot affiche le nom de sa macro et d'où elle vient : Liveset (couleur des instrus), morceau
  (couleur des drums, jaune) ou section (couleur de la basse). Un slot laissé sur **= Liveset**
  (page du morceau) ou **= Morceau** (page de la section) hérite ; **— vide** laisse le potard
  inactif.
- **Page du morceau** : même disposition que celle du Liveset : slots, macros propres au
  morceau, macros du Liveset utilisables ici, préréglages. La page d'une section liste les
  macros du morceau et du Liveset utilisables là. Une voie de montée peut utiliser une macro
  de section, de morceau ou du Liveset.
- **Macros** : un nom, puis des paramètres : machine, piste, paramètre (ou *Autre CC…*), min,
  max. Dupliquer et supprimer pour chaque macro. **Nouvelle macro** prend le premier slot
  libre.
- **Récupérer d'une autre section** (page de section) : ajoute les macros d'une autre
  section, et ses slots là où celle-ci n'en a pas.
- **Préréglages** : communs à tous les Livesets. **Ajouter ses macros** ajoute les macros d'un
  préréglage à celles déjà là (un préréglage de 3 et un de 4 font 7, rangées dans les slots
  libres). **Enregistrer ces macros comme préréglage…** garde les macros de la page sous un
  nom.
- **Supprimer** une macro : les slots et voies de montée en dessous qui pointaient dessus sont
  vidés aussi (sauf s'ils ont leur propre macro avec ce même id).

## Exporter et importer un morceau

**Exporter** sur une ligne de morceau de la page d'un Liveset, ou **Exporter le morceau** sur
la page du morceau, télécharge `<titre>.song.json` (format `liveset-manager-song`) : le
morceau, les profils des machines qu'il utilise, et les machines de son setup. Les macros du
Liveset dont le morceau dépend (dans ses slots, les slots de ses sections, ses voies de montée,
et les slots du Liveset dont il hérite) y sont placées comme macros du morceau, les slots du
Liveset hérités étant copiés dans les slots du morceau : le morceau joue pareil dans un
Liveset qui ne les a pas. Les snapshots ne sont pas exportés.

**Importer un morceau…** (à côté d'Ajouter le morceau) : choisissez le fichier. La fenêtre
montre d'où il vient (Liveset, setup, sections, macros), son nom dans ce Liveset (un suffixe
`(2)` si le titre existe), et pour chaque machine qu'il utilise :

- *ajoutée à la bibliothèque* (profil du fichier) ;
- *même profil ici* ;
- *profil différent ici* (celui d'ici est gardé) ;
- *profil d'ici* (absente du fichier) ;
- *inconnue ici et absente du fichier* ;
- *absente de ce setup*, avec un lien **Modifier le setup** : une machine absente du setup ne
  joue rien tant que vous ne l'y ajoutez pas.

L'import ajoute le morceau à la fin du Liveset (nouvel id de morceau) et l'ouvre.

## Machines

La bibliothèque des profils de machines. Voir [Profils de machines](devices.md).

## Contrôleurs

L'affectation des boutons et potards du contrôleur. Voir [Contrôleurs](controllers.md).

## Réglages

- **Réglages MUTE > Quantisation des mutes** : la grille sur laquelle une section lancée
  applique ses mutes — Désactivée (immédiat), 1 temps, 1 mesure (par défaut), 2 mesures,
  4 mesures. Aussi sur le norns, dans PARAMS.
- **Cet éditeur web tourne** : quand le script tourne (par défaut), ou toujours (voir
  [Pour démarrer](getting-started.md)).

## Guide

Une présentation intégrée, avec des schémas : ce que vous éditez, comment c'est câblé, ce que
fait chaque fonction sur scène.
