# Liveset Manager — documentation

Liveset Manager accompagne les lives dawless. Vous décrivez votre set dans un éditeur web :
les morceaux, les pistes que chaque morceau utilise sur chaque machine, et des sections qui
disent quel pattern joue chaque machine et quelles pistes sont actives. Sur scène, le player
lance les sections pour que les changements de pattern, les mutes et les instantanés de
paramètres tombent exactement quand chaque machine bascule de pattern, et passe d'un morceau
au suivant couche par couche, en vérifiant les tonalités sur la roue de Camelot.

Il tourne sur **norns** (script + éditeur web servi par le norns) ou sur un **ordinateur**
(macOS, Windows, Linux) avec le même player et le même éditeur.

*[English version](../README.md)*

## Sommaire

1. [Pour démarrer](getting-started.md) — installer sur norns ou sur un ordinateur, premier Liveset
2. [Notions](concepts.md) — machines, Machines du liveset, Livesets, morceaux, pistes, sections
3. [L'éditeur](editor.md) — chaque page de l'éditeur web
4. [Jouer en live](playing.md) — sections, transitions, groupes de mix, macros, TEMP, montées
5. [Profils de machines](devices.md) — décrire un instrument, import midi.guide, exemple de réglages
6. [Contrôleurs](controllers.md) — boutons et potards, préréglages, apprentissage
7. [App de bureau](desktop.md) — Liveset Manager sans norns
8. [Données et sauvegardes](data.md) — où tout est rangé, export et import
9. [Dépannage](troubleshooting.md)

## En une image

```
Machines (profils, communs)
   └── Machines du liveset (un setup : quelles machines, leur ordre, le maître d'horloge)
          └── Liveset (un live)
                 ├── macros et leurs 16 slots
                 └── Morceaux (BPM, tonalité, quand tombent les mutes)
                        ├── Pistes (machine + n° de piste, rôle, groupe de mix)
                        └── Sections (pattern par machine, pistes actives, réglages,
                                      macros, montée)
```
