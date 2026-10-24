# MIDI Map

Le **MIDI Map** (dans le menu principal) dit quel message MIDI pilote chaque commande du
live : sections, groupes de mute, TEMP, macros, snapshots. Les messages viennent d'un
contrôleur : tout port MIDI qui n'est pas une de vos machines. Les commandes, par famille :

| Action | Commande | Comportement |
|---|---|---|
| Section précédente / Section suivante | bouton | Pendant une transition, *suivante* joue l'étape suivante ; quand une étape attend une machine, elle la force. |
| Mute groupe 1–8 | bouton | CC : haut = le groupe joue, bas = coupé (un bouton à bascule allumé veut dire que le groupe joue). Note : chaque appui bascule. La LED renvoie l'état. |
| TEMP | bouton | Un premier appui retient, le second remet. Allumé tant qu'il écoute. |
| Mémoriser un snapshot (puis un pad) | bouton | Allumé tant qu'il attend un pad : le prochain pad appuyé est écrasé. |
| Pad de snapshot 1–16 | bouton | Vide : y mémorise les valeurs du moment. Plein : le rappelle, ou l'écrase si Mémoriser vient d'être appuyé. LED : vive (127) = dernier rappelé ou mémorisé, faible (40) = mémorisé, éteinte = vide. |
| Slot de macro 1–16 | potard | Absolu (0–127). Les potards motorisés et les couronnes de LED suivent la section. |

Les boutons à bascule et les boutons momentanés marchent tous les deux : un bouton à bascule
envoie haut puis bas à des appuis successifs, les deux comptent comme des appuis.

## Affectation

Plusieurs façons, qui écrivent toutes la même liste :

- **MIDI Learn** (app de bureau) : MIDI Map, **Learn** en face d'une action, puis
  bougez le bouton ou le potard ; **Learn All** enchaîne toute une famille (transport, groupes de mute, TEMP, macros,
  snapshots) (**Suivant** en
  saute une).
- **MIDI Map** dans l'éditeur : pour chaque action, le contrôleur (choisi parmi ceux
  qui sont branchés), le canal, le CC ou la note.
- **Apprendre sur le norns** : page CONTROLES, choisissez une action, **K3**, puis appuyez sur
  le bouton. Sur la page MIX, **K2** apprend le bouton du groupe choisi.
- **Enseigner à un contrôleur programmable** : page CONTROLES, choisissez une action, mettez
  le contrôleur en mode MIDI learn, sélectionnez un bouton dessus, puis **E3** : le norns
  envoie au contrôleur le CC propre à cette action.

Les CC que le norns enseigne, tous sur le canal 16 : 102–107 pour section précédente /
suivante et la coupe des groupes 1–4, 108 pour TEMP, 110–113 pour la coupe des groupes 5–8, 70–85 pour les 16 slots de macros, 109 pour Mémoriser un snapshot, 86–101 pour les 16 pads de snapshot.
