# L'éditeur

L'éditeur est une page web servie par le norns (ou par l'app de bureau). Chaque modification
est enregistrée automatiquement un instant après ; le point à côté du nom de la page passe au
vert une fois l'enregistrement fait. Si le même Liveset est modifié sur deux appareils à la
fois, le second est invité à recharger au lieu d'écraser le premier. Avant chaque
enregistrement, une copie de la version précédente est gardée (voir
[Données et sauvegardes](data.md)).

Anglais et français sont disponibles (en haut à droite).

## Livesets

La page d'accueil liste les Livesets, regroupés par machines. Pour chacun : renommer,
dupliquer, supprimer (il part dans une corbeille, d'où on peut le récupérer). En dessous,
créez un Liveset : le nom de ses machines, puis son propre nom. De nouvelles machines
demandent d'abord quelles machines elles utilisent.

Le lien **Machines** à côté d'un groupe ouvre la page des Machines du liveset : les machines
du setup, leur ordre, et le rôle d'horloge de chacune (maître, suit l'horloge, sans horloge).
Une seule machine peut être maître d'horloge.

## Un Liveset

- Les **morceaux** dans l'ordre du set. Glissez la poignée ⠿ pour déplacer un morceau (ou
  donnez-lui le focus et utilisez les flèches du clavier), **Dupliquer** le copie juste après.
- **Ajouter le morceau** : un titre, puis la page du morceau s'ouvre.
- **Macros du Liveset** : les macros de tout le Liveset et leurs 16 slots
  (voir [Macros](#macros)).
- **Écart de tempo accepté pour les transitions** : ± n BPM. Un morceau plus éloigné que ça de
  celui qui joue est marqué `!` sur le norns (hors tempo).

## Un morceau

En haut : titre, **BPM**, **Les mutes tombent** (le réglage du Liveset, ou un propre à ce
morceau), **Tonalité** (Camelot).

### Pistes

Une façade par machine des Machines du liveset, disposée comme sur la machine. Cliquez une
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
- un champ **pattern** par machine : vide veut dire *idem* ; le format vient du profil de la
  machine (par ex. `A01`–`H16`) ;
- les **pads** : cliquez pour allumer (active) ou couper une piste dans cette section ;
- **Dupliquer** : une copie juste après, avec ses patterns, ses pads, ses réglages, ses
  macros et sa montée ;
- **Macros** : les macros de la section et ses surcharges de slots.

Une machine hors des Machines du liveset s'affiche *absente du setup*.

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

Deux pages : celle du Liveset (depuis la page du Liveset) et celle de chaque section (depuis
une ligne de section).

- **Slots** : 16 slots, deux rangées de 8 (deux pages d'un Roto-Control, une d'un E16). Chaque
  slot affiche le nom de sa macro et indique si elle vient du Liveset (bleu) ou de la section
  (orange). Sur la page d'une section, un slot laissé sur **= Liveset** garde la macro du
  Liveset ; **— vide** laisse le potard inactif dans cette section.
- **Macros** : un nom, puis des paramètres : machine, piste, paramètre (ou *Autre CC…*), min,
  max. Dupliquer et supprimer pour chaque macro. **Nouvelle macro** prend le premier slot
  libre.
- **Récupérer d'une autre section** (page de section) : ajoute les macros d'une autre
  section, et ses slots là où celle-ci n'en a pas.
- **Préréglages** : communs à tous les Livesets. **Ajouter ses macros** ajoute les macros d'un
  préréglage à celles déjà là (un préréglage de 3 et un de 4 font 7, rangées dans les slots
  libres). **Enregistrer ces macros comme préréglage…** garde les macros de la page sous un
  nom.

## Machines

La bibliothèque des profils de machines. Voir [Profils de machines](devices.md).

## Contrôleurs

L'affectation des boutons et potards du contrôleur. Voir [Contrôleurs](controllers.md).

## Réglages

- **Quand tombent les mutes après avoir lancé une section** : tout de suite, au temps
  suivant, à la mesure suivante (par défaut), toutes les 2 ou 4 mesures. Aussi sur le norns,
  dans PARAMS.
- **Cet éditeur web tourne** : quand le script tourne (par défaut), ou toujours (voir
  [Pour démarrer](getting-started.md)).

## Guide

Une présentation intégrée, avec des schémas : ce que vous éditez, comment c'est câblé, ce que
fait chaque fonction sur scène.
