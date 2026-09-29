# Pour démarrer

## Sur norns

1. Copiez `norns/liveset_manager/` dans `dust/code/liveset_manager/` sur le norns (SMB, maiden
   ou `rsync`).
2. Sur le norns, **SELECT > liveset_manager**. Le script lance l'éditeur web.
3. Ouvrez **http://norns.local:8080** dans un navigateur sur le même réseau (ordinateur,
   téléphone, tablette). Internet n'est pas nécessaire, sauf pour importer des CC depuis
   midi.guide.

L'éditeur web tourne quand le script tourne et s'arrête quand vous en sortez. Pour le garder
avec un autre script chargé, réglez **PARAMS > Liveset Manager > éditeur web** sur *toujours*,
activez le mod **liveset_manager** dans **SYSTEM > MODS** et redémarrez le norns.

Branchez vos machines et votre contrôleur au norns en USB. Le norns suit l'horloge de la
machine réglée comme maître d'horloge et la relaie aux autres : aucun câble DIN n'est
nécessaire.

## Sur un ordinateur

Voir [App de bureau](desktop.md). En bref : ouvrez l'app *Liveset Manager* ; sa page Live
remplace l'écran du norns, et l'éditeur est le même.

## Votre premier Liveset

1. Page **Machines** : vérifiez les profils de vos instruments (deux exemples Elektron sont
   fournis). Ajoutez ceux qui manquent, et importez leurs CC depuis midi.guide. Voir
   [Profils de machines](devices.md).
2. Page **Livesets** : saisissez le nom de vos *Machines du liveset* (votre setup, par exemple
   `LIVE DT2+DN`) et le nom du Liveset, puis **Créer le Liveset**. Un nouveau setup demande
   quelles machines il utilise et laquelle est le maître d'horloge.
3. Ajoutez vos **morceaux** dans l'ordre du set, avec BPM et tonalité (Camelot).
4. Dans un morceau, cliquez sur les **façades** pour placer chaque partie : nom, rôle, groupe
   de mix. Ajoutez ensuite les **sections** et allumez les pads qui jouent dans chacune.
   Donnez à chaque section le pattern que joue chaque machine.
5. Page **Contrôleurs** : affectez les boutons qui lancent les sections et coupent les groupes
   de mix, TEMP, et les potards des 16 slots de macros.
6. Sur scène : **LIVESETS → MORCEAUX → SECTIONS**, K3 lance (norns), ou la page Live
   (ordinateur). Démarrez d'abord le maître d'horloge.

Préparez vos patterns avec la **même longueur de CHANGE (longueur de bascule) sur toutes les
machines** : sinon chaque machine bascule à la fin de son propre cycle.
