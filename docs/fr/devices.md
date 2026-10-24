# Profils de machines

Chaque instrument se décrit une fois, sur la page **Machines**. Les Machines d'un Liveset
choisissent les leurs dans cette bibliothèque.

## Champs

| Champ | Ce que c'est |
|---|---|
| **Nom court (identifiant)** | Jusqu'à 8 lettres ou chiffres (`DT`, `DN`, `RTM`). Affiché sur les façades, les patterns et l'écran du norns. Ne peut plus changer ensuite. |
| **Nom** | Le nom complet. |
| **Port MIDI** | Une partie du nom de port que montre le norns (ou l'ordinateur), par ex. `Digitakt II`. Les ports vus à l'instant sont listés sous le champ. |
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

## Exemple Elektron Digitakt II et Digitone

Deux profils joués sur scène, avec les réglages des machines qui ont servi à les mesurer
(SETTINGS > MIDI CONFIG). Ils ne sont pas fournis avec l'app : décrivez-les sur la page
Machines avec les valeurs ci-dessous. Ici le Digitakt II est maître d'horloge et le Digitone suit le
norns en USB : aucun câble DIN.

**Digitakt II (maître d'horloge)**

- SYNC : clock send activé, transport send activé (et transport receive activé, pour les
  stops de montée), program change receive activé, program change send activé (l'écho).
- PORT CONFIG : input from et output to sur MIDI+USB, parameter output = CC, encoder et mute
  destination = INT + EXT, receive CC/NRPN activé, output channel = track channel (sinon les
  potards n'envoient rien).
- CHANNELS : pistes 1–15 sur les canaux 1–15, piste 16 sur OFF, auto channel sur OFF,
  program change in et out channel = 16. Avec le program change in channel sur AUTO et
  l'auto channel sur OFF, aucun program change n'est reçu.

**Digitone (suit l'horloge)**

- SYSTEM > USB CONFIG = USB MIDI sur le norns (en mode Overbridge, le norns ne voit pas de port
  MIDI). Dans l'app de bureau sur Mac, Overbridge marche aussi, tant qu'Overbridge Engine tourne :
  il donne à la machine ses ports MIDI (mêmes noms).
- SYNC : clock receive activé, transport receive activé, program change receive et send
  activés, clock send et transport send désactivés.
- PORT CONFIG : input et output en USB, output channel = track channel, parameter output =
  CC, encoder et mute destination = INT + EXT, receive CC/NRPN activé.
- CHANNELS : pistes 1–4 sur les canaux 1–4, auto channel sur OFF, program change in et out
  channel = 16.

Sur les deux : mutes par le CC 94 (1 = muet, 0 = joue), patterns par program change sur le
canal 16, écho environ un demi-temps avant la bascule. Utilisez le mute global de piste, pas
le pattern mute (le CC 110 du Digitakt II s'enregistre dans le pattern ; sur le Digitone
c'est une destination de LFO). **Après tout réglage MIDI, sauvegardez le projet sur la
machine.**

## Câblage MIDI d'un setup

Dès que des machines se branchent entre elles en DIN, décrivez-le dans la section **Câblage
MIDI** de la page du setup :

- **Machines** : chaque machine du setup est *en USB* (le norns ou l'ordinateur la voit) ou
  pas. Ajoutez aussi les **machines sans profil** qui sont dans le circuit sans être pilotées
  (un effet qui suit l'horloge, par ex. un Torso S-4), et cochez *renvoie son entrée* si elle
  recopie son MIDI IN sur son MIDI OUT (soft thru). Le même réglage existe dans un profil.
- **Câbles DIN** : `DT OUT → DN MIDI IN`, `DT THRU → S-4 MIDI IN`… Une prise ne prend qu'un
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
  program changes. Un Digitakt II sur le MIDI IN d'un Digitone bouge les pistes 1–4 du
  Digitone et lui change de pattern sur le canal 16 ;
- **deux machines sur un même port USB** : seule la première est connectée ;
- **une machine qui ne reçoit pas l'horloge**, ou qui la reçoit alors qu'elle n'en veut pas.

**Réglages sur les machines** (dépliable) donne, pour chaque machine, l'entrée et la sortie
MIDI et les réglages d'horloge que demande ce câblage, avec les noms de menus Elektron pour
les Elektron.

Une Elektron ne renvoie pas en DIN ce qu'elle reçoit en USB : une machine branchée seulement
derrière une autre ne reçoit ni pattern, ni mute, ni paramètre. Pour la piloter, donnez-lui
son propre port USB (hub, interface MIDI).

**Recette simple** : les machines pilotées en USB, chacune sur son port ; le DIN pour les
machines qui ne font que suivre l'horloge, branchées sur le **OUT** du maître.
