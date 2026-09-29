# Données et sauvegardes

Sur le norns, tout est rangé dans `dust/data/liveset/` (les mises à jour du norns n'y touchent
pas) ; dans l'app de bureau, dans le dossier indiqué dans [App de bureau](desktop.md#données).
Même organisation :

| Fichier | Ce qu'il contient |
|---|---|
| `devices.json` | Les profils de machines (page Machines). Installé depuis les profils par défaut au premier lancement. |
| `categories.json` | Les Machines du liveset : machines, ordre, rôle d'horloge. |
| `settings.json` | Langue, moment où tombent les mutes, mode de l'éditeur web, affectation des contrôleurs. |
| `macros.json` | Les préréglages de macros, communs à tous les Livesets. |
| `<machines>/<Liveset>.json` | Un fichier par Liveset : morceaux, pistes, sections, macros. |
| `last.txt` | Le dernier Liveset chargé (rouvert au démarrage). |
| `.backups/` | Une copie avant chaque enregistrement : les 50 dernières par Liveset, et celles des fichiers communs. |
| `.trash/` | Les Livesets supprimés, récupérables. |

Les fichiers JSON sont lisibles, mais modifiez-les avec l'éditeur : il tient un numéro de
révision et refuse un enregistrement fait depuis une copie périmée.
