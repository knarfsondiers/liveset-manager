# Contrôleurs

Tout port MIDI qui n'est pas une de vos machines est traité comme un contrôleur. Ses boutons
et potards sont affectés à des **actions** :

| Action | Commande | Comportement |
|---|---|---|
| Section précédente / Section suivante | bouton | Pendant une transition, *suivante* joue l'étape suivante ; quand une étape attend une machine, elle la force. |
| Couper kick / basse / drums / instrus | bouton | CC : haut = le groupe joue, bas = coupé (un bouton à bascule allumé veut dire que le groupe joue). Note : chaque appui bascule. La LED renvoie l'état. |
| TEMP | bouton | Un premier appui retient, le second remet. Allumé tant qu'il écoute. |
| Mémoriser un snapshot (puis un pad) | bouton | Allumé tant qu'il attend un pad : le prochain pad appuyé est écrasé. |
| Pad de snapshot 1–16 | bouton | Vide : y mémorise les valeurs du moment. Plein : le rappelle, ou l'écrase si Mémoriser vient d'être appuyé. LED : vive (127) = dernier rappelé ou mémorisé, faible (40) = mémorisé, éteinte = vide. |
| Slot de macro 1–16 | potard | Absolu (0–127). Les potards motorisés et les couronnes de LED suivent la section. |

Les boutons à bascule et les boutons momentanés marchent tous les deux : un bouton à bascule
envoie haut puis bas à des appuis successifs, les deux comptent comme des appuis.

## Affectation

Trois façons, qui écrivent toutes la même liste :

- La **page Contrôleurs** de l'éditeur : pour chaque action, le port, le canal, le CC ou la
  note.
- **Apprendre sur le norns** : page CONTROLES, choisissez une action, **K3**, puis appuyez sur
  le bouton. Sur la page MIX, **K2** apprend le bouton du groupe choisi.
- **Enseigner à un contrôleur programmable** : page CONTROLES, choisissez une action, mettez
  le contrôleur en mode MIDI learn, sélectionnez un bouton dessus, puis **E3** : le norns
  envoie au contrôleur le CC propre à cette action.

Les CC que le norns enseigne, tous sur le canal 16 : 102–107 pour section précédente /
suivante et les quatre coupes, 108 pour TEMP, 70–85 pour les 16 slots de macros, 109 pour Mémoriser un snapshot, 86–101 pour les 16 pads de snapshot.
Les préréglages ci-dessous n'affectent pas les snapshots.

## Préréglages

La page Contrôleurs propose des points de départ. Vérifiez-les sur votre appareil : certains
ont été écrits d'après les réglages d'usine du fabricant et pas encore essayés.

| Contrôleur | Affectation |
|---|---|
| Melbourne Instruments Roto-Control | canal 16 : boutons CC 102–108 (en bascule), potards CC 70–85 (deux pages de 8) |
| Oxi E16 | canal 16 : boutons CC 102–108, les 16 encodeurs CC 70–85 |
| DJ TechTools Midi Fighter Twister | banque 1 d'usine : appuis sur le canal 2 (CC 0–3 coupes, 4–5 sections, 6 TEMP), encodeurs sur le canal 1 (CC 0–15 slots de macros). Passez les appuis 1–4 en CC Toggle dans Midi Fighter Utility. |
| Novation Launch Control XL | template d'usine 1 (canal 9) : boutons track control 1–4 (notes 73–76) coupes, ◀ ▶ (CC 106–107) sections, bouton 5 (note 77) TEMP, rangées de potards 1–2 (CC 13–20, 29–36) slots de macros |
