# Notions

## Machines

Une **machine** est un instrument décrit une fois par un profil : comment le norns trouve son
port MIDI, combien de pistes elle a et comment elles sont disposées, comment elle change de
pattern, comment on mute ses pistes, et quel CC pilote chaque paramètre. Les profils forment
une bibliothèque commune à tous les Livesets. Rien n'est lié à une marque : le player ne
connaît que ce que disent les profils. Voir [Profils de machines](devices.md).

## Setup

Un **setup** est un rig : les machines que vous emmenez, dans l'ordre où
elles apparaissent dans l'éditeur et sur le norns, et celle qui est **maître d'horloge** (les
autres suivent). Plusieurs Livesets peuvent partager le même setup. Une machine absente
du setup du Liveset qui joue ne joue aucun rôle dans le live : ses pistes restent dans les
morceaux (au cas où elle reviendrait), affichées *absente du setup*, mais aucune section,
transition, coupe, macro ou montée n'y touche.

## Liveset

Un **Liveset** est un live : ses morceaux dans l'ordre du set, ses macros, et l'écart de tempo
accepté pour les transitions (± BPM, 6 par défaut).

## Morceaux

Un **morceau** a un BPM, une tonalité (code Camelot, affiché avec le nom de la tonalité, par
ex. `8A — Am`), et éventuellement son propre moment pour les mutes (voir
[Jouer en live](playing.md#quand-les-choses-tombent)).

## Pistes

Une **piste** dit où vit une partie : machine + numéro de piste. Elle porte aussi :

- un **rôle** : kick, snare / clap, charley, ride / crash, percussions, basse, lead,
  accords / stabs, nappe, arpège, voix, FX / texture, autre. Il est deviné d'après le nom (une piste appelée *Sub Kick* est un kick) et
  peut se choisir à la main. Les transitions s'en servent : un beat arrive avec son kick, ses
  hats et ses percs, ses accents (snare, clap, cymbales) seulement là où les mêmes parties
  jouaient.
- un **groupe de mix**, parmi ceux du Liveset (sa couleur dans l'éditeur). Les groupes de
  mix peuvent être coupés en live. Un nouveau Liveset a Kick, Basse, Drums et Instru ;
  renommez-les, ajoutez-en (jusqu'à 8) ou supprimez-les sur la page du Liveset.
- une **nature** : auto, rythmique, tonale ou texture. Auto signifie que les groupes Kick et Drums
  sont rythmiques, Basse et Instru tonals ; dans un groupe à vous, c'est le rôle qui décide
  (kick, snare, charleys, cymbales et percs sont rythmiques). Les transitions s'en servent pour décider ce qui doit s'arrêter
  quand les tonalités se heurtent.

## Sections

Une **section** (intro, break, drop…) dit, pour un moment d'un morceau :

- quel **pattern** joue chaque machine (vide = le pattern réglé avant) ;
- quelles pistes sont **actives** (pad allumé) ou muettes ;
- des **réglages** : des valeurs de CC envoyées quand la section démarre (un instantané) ;
- un court **pense-bête** (affiché sur l'écran du norns) ;
- ses propres **macros** et ses surcharges de slots ;
- si c'est une **montée**, et sur quelle section elle drope ;
- si les transitions **arrivent** ici ou **partent** d'ici.

## Macros et slots

Une **macro** bouge plusieurs paramètres à la fois, chacun entre son min et son max. Les
macros appartiennent au Liveset, à un morceau ou à une section. **16 slots** disent quelle
macro bouge chaque potard du contrôleur ; un morceau peut surcharger n'importe quel slot du
Liveset, une section n'importe quel slot du morceau. Voir
[Jouer en live](playing.md#macros).
