# Profils de machines

Chaque instrument se décrit une fois, dans **Réglages > Machines**. Les Machines d'un Liveset
choisissent les leurs dans cette bibliothèque.

## Champs

| Champ | Ce que c'est |
|---|---|
| **Nom court (identifiant)** | Jusqu'à 8 lettres ou chiffres (`DRM`, `SYN`, `BASS`). Affiché sur les façades, les patterns et l'écran du norns. Ne peut plus changer ensuite. |
| **Nom** | Le nom complet. |
| **Port MIDI** | Une partie du nom de port que montre le norns (ou l'ordinateur), par ex. le nom du modèle. Les ports vus à l'instant sont listés sous le champ. |
| **Pistes** | Nombre de pistes, et **pistes par rangée** pour disposer la façade comme sur la machine (2 rangées de 8 → 8). Un aperçu est dessiné. |
| **Canaux** | *Un canal par piste* (piste 1 sur le canal 1, piste 2 sur le canal 2…) ou *un seul canal* pour toute la machine. |
| **Horloge** | Maître, suit l'horloge ou sans horloge : le rôle par défaut ; chaque setup peut le changer. |
| **Changements de pattern** | *Program change* (avec son canal) ou *pas en MIDI*. **Format** : banques (lettres et patterns par banque, par ex. `A01…H16`) ou numéros (premier numéro, nombre). |
| **Bascule de pattern** | *Écho* : la machine renvoie le program change juste avant de basculer (le norns l'attend et fait tout tomber sur la bascule). *Immédiate* : elle bascule dès qu'elle le reçoit. |
| **Mutes des pistes** | *CC* (numéro, valeur muette, valeur qui joue) ou *pas en MIDI*. |
| **Paramètres (table des CC)** | Des noms et des numéros de CC. Les réglages de section, les macros et les montées prennent leurs paramètres dans cette table. En renommer un casse les réglages qui l'utilisent. |

## Importer des CC depuis midi.guide

Dans un profil, choisissez un fabricant et un modèle sur [midi.guide](https://midi.guide)
(`pencilresearch/midi`, CC BY-SA 4.0), puis **Importer**. L'import ajoute les CC manquants et
le CC de mute des pistes ; les noms déjà utilisés par vos sections sont gardés. Il faut
internet sur l'ordinateur qui affiche le navigateur, pas sur le norns.

midi.guide donne les CC, pas la façade : après un import, vérifiez le nombre de pistes, les
pistes par rangée et les canaux MIDI sur la machine.

## Exemple : une boîte à rythmes et un synthé

Une boîte à rythmes maître d'horloge et un synthé qui la suit, tous deux en USB, sans câble
DIN. Ce que disent leurs profils, et ce qu'il faut régler sur les machines (les noms changent
d'un fabricant à l'autre) :

- **Boîte à rythmes (`DRM`, maître d'horloge)** : envoie horloge et transport ; reçoit les
  program changes sur son canal de pattern et les renvoie juste avant de changer (*Écho*) ;
  coupe ses pistes par CC ; un canal par piste.
- **Synthé (`SYN`, suit l'horloge)** : reçoit horloge, transport et program changes sur son
  canal de pattern ; un canal par piste.
- **Sur les deux** : le canal de pattern n'est pas un des canaux de pistes (ici le canal 16) ;
  les potards envoient leurs CC sur le canal de la piste (sinon TEMP et les snapshots ne les
  voient jamais) ; coupez la piste globalement plutôt que dans le pattern, quand la machine
  propose les deux (un mute de pattern s'enregistre dans le pattern). **Après tout réglage
  MIDI, sauvegardez le projet sur la machine** : certaines oublient les réglages non
  sauvegardés.

## Câblage MIDI d'un setup

Dès que des machines se branchent entre elles en DIN, décrivez-le dans la section **Câblage
MIDI** de la page du setup :

- **Machines** : chaque machine du setup est *en USB* (le norns ou l'ordinateur la voit) ou
  pas. Ajoutez aussi les **machines sans profil** qui sont dans le circuit sans être pilotées
  (un effet qui suit l'horloge), et cochez *renvoie son entrée* si elle
  recopie son MIDI IN sur son MIDI OUT (soft thru). Le même réglage existe dans un profil.
- **Câbles DIN** : `DRM OUT → SYN MIDI IN`, `DRM THRU → FX MIDI IN`… Une prise ne prend qu'un
  câble.

Un OUT porte ce que la machine envoie (et ce qu'elle reçoit, si elle a un soft thru). Un THRU
porte seulement ce qui entre sur son MIDI IN. Le player en tient compte : une machine qui
reçoit l'horloge du maître par DIN ne la reçoit plus par USB, et une machine sans USB n'a pas
de port. Le schéma et la liste sous le schéma signalent :

- **les boucles** : ce qu'envoie une machine revient sur son MIDI IN (le maître qui reçoit
  son propre start, un soft thru qui renvoie à l'infini). C'est la cause classique d'une
  machine qui plante au lancement de la lecture ;
- **un THRU qui ne transmet rien**, parce que rien n'entre sur le MIDI IN de sa machine ;
- **les canaux qui se marchent dessus** : un câble DIN porte aussi les CC des potards et les
  program changes. Une boîte à rythmes sur le MIDI IN d'un synthé bouge les pistes du synthé
  qui partagent ses canaux, et lui change de pattern s'ils partagent le canal de pattern ;
- **deux machines sur un même port USB** : seule la première est connectée ;
- **une machine qui ne reçoit pas l'horloge**, ou qui la reçoit alors qu'elle n'en veut pas.

**Réglages sur les machines** (dépliable) donne, pour chaque machine, l'entrée et la sortie
MIDI et les réglages d'horloge que demande ce câblage.

Patterns, mutes et paramètres ne partent qu'en USB : une machine branchée seulement derrière
une autre n'en reçoit aucun. Pour la piloter, donnez-lui
son propre port USB (hub, interface MIDI).

**Recette simple** : les machines pilotées en USB, chacune sur son port ; le DIN pour les
machines qui ne font que suivre l'horloge, branchées sur le **OUT** du maître.
