# Données et sauvegardes

Sur le norns, tout est rangé dans `dust/data/liveset/` (les mises à jour du norns n'y touchent
pas) ; dans l'app de bureau, dans le dossier indiqué dans [App de bureau](desktop.md#données).
Même organisation :

| Fichier | Ce qu'il contient |
|---|---|
| `devices.json` | Les profils de machines (page Machines). Installé depuis les profils par défaut au premier lancement. |
| `categories.json` | Les setups : machines, ordre, rôle d'horloge. |
| `settings.json` | Langue, moment où tombent les mutes, mode de l'éditeur web, affectation des contrôleurs, réglages de rappel des snapshots (`snap_mode`, `snap_bars`, `snap_curve`, `snap_mutes`). |
| `macros.json` | Les préréglages de macros, communs à tous les Livesets. |
| `<setup>/<Liveset>.json` | Un fichier par Liveset : morceaux, pistes, sections, macros. |
| `<setup>/<Liveset>.snap` | Les snapshots du Liveset (JSON, écrit par le player seulement, pas par l'éditeur). Il suit le Liveset quand il est renommé, dupliqué, déplacé dans un autre setup ou supprimé (vers la corbeille). |
| `last.txt` | Le dernier Liveset chargé (rouvert au démarrage). |
| `.backups/` | Une copie avant chaque enregistrement : les 50 dernières par Liveset, et celles des fichiers communs. |
| `.trash/` | Les Livesets supprimés, récupérables. |

Les fichiers JSON sont lisibles, mais modifiez-les avec l'éditeur : il tient un numéro de
révision et refuse un enregistrement fait depuis une copie périmée.

## Exporter et importer

Pour passer des Livesets du norns à l'app de bureau et inversement (ou d'un ordinateur à un
autre), utilisez **Exporter** sur la page Livesets : sur un Liveset, ou **Exporter le setup** sur un setup. Le fichier (`<nom>.liveset.json`) contient les machines (appareils,
ordre, rôle d'horloge), les profils des machines utilisées par les Livesets, et les Livesets.
Les préréglages de macros, les réglages et l'affectation des contrôleurs restent sur place.
Un morceau seul s'exporte en `<titre>.song.json` : voir
[Exporter et importer un morceau](editor.md#exporter-et-importer-un-morceau).

De l'autre côté, **Importer…** montre ce qu'apporte le fichier avant de rien changer :

- **Dans le setup** : gardez le nom ou tapez-en un autre, par exemple pour ranger les
  Livesets dans un setup qui existe déjà ici.
- **Profils des machines** : un profil absent ici est ajouté. Un profil qui diffère de celui
  d'ici est gardé tel quel par défaut (il correspond aux machines branchées ici) ; vous pouvez
  le remplacer, ou ajouter celui du fichier sous un autre nom court (les Livesets pointent
  alors dessus). La fenêtre liste les paramètres utilisés par les Livesets qui manquent au
  profil d'ici.
- **Machines déjà réglées ici** avec d'autres appareils : gardées par défaut, ou remplacées.
- **Livesets déjà présents** : ajoutés en copie (`nom (2)`) par défaut, remplacés (une copie
  de secours reste dans `.backups/`), ou laissés de côté.
