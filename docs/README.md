# Liveset Manager — documentation

Liveset Manager is a live-set companion for dawless setups. You describe your set in a web
editor: songs, the tracks each song uses on each device, and sections that say which
pattern each device plays and which tracks are active. On stage, the player launches
sections so that pattern changes, mutes and parameter snapshots land exactly when each
device switches pattern, and moves from one song to the next layer by layer, with the keys
checked on the Camelot wheel.

It runs on **norns** (script + web editor served by norns) or on a **computer** (macOS,
Windows, Linux) with the same player and editor.

*[Version française](fr/README.md)*

## Contents

1. [Getting started](getting-started.md) — install on norns or on a computer, first Liveset
2. [Concepts](concepts.md) — devices, setups, Livesets, songs, tracks, sections
3. [The editor](editor.md) — every page of the web editor
4. [Playing live](playing.md) — sections, transitions, mix groups, macros, snapshots, TEMP, build-ups
5. [Device profiles](devices.md) — describing an instrument, midi.guide import, example setup
6. [MIDI Map](controllers.md) — which MIDI message drives each live command, MIDI Learn, teach mode
7. [Desktop app](desktop.md) — Liveset Manager without norns
8. [Data and backups](data.md) — where everything is stored, export and import
9. [Troubleshooting](troubleshooting.md)

## In one picture

```
Devices (profiles, shared)
   └── Setup (a rig: which devices, their order, the clock master)
          └── Liveset (one live set)
                 ├── macros and their 16 slots
                 └── Songs (BPM, key, when mutes land)
                        ├── Tracks (device + track number, part, mix group)
                        └── Sections (pattern per device, active tracks, settings,
                                      macros, build-up)
```
