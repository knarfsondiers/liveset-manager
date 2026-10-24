# Liveset Manager

A live-set companion for dawless setups, running on [norns](https://monome.org/docs/norns/) or on a computer (macOS, Windows, Linux).

Plan your set in a web editor — songs, sections, which pattern each device plays and which tracks are active — then run it on stage: pattern changes, mutes and parameter snapshots land exactly when each device switches pattern, and transitions move from one song to the next layer by layer, with the keys checked on the Camelot wheel.

**Documentation: [`docs/`](docs/README.md)** — *[en français](docs/fr/README.md)*.

Nothing is tied to one brand: every device is described by a profile (pattern format, track layout, mute CC, CC map), edited on the **Devices** page. The library starts empty: you describe the instruments you own (the Digitakt II and Digitone settings measured on stage are in [the docs](docs/devices.md#example-elektron-digitakt-ii-and-digitone)); the CC map of other instruments can be imported from [midi.guide](https://midi.guide) (CC BY-SA 4.0), fetched by the browser.

- **Devices** — the library of profiles, shared by every Liveset.
- **Setup** — a rig: which devices it uses, in which order, and which one is the clock master. A setup never set up uses the whole library.
- **Liveset** — one live set, on a setup: songs, their tracks (device + track number) and sections that say which tracks are active.
- **Macros** — one knob moves several parameters, each between its own min and max; defined for the Liveset or a section, placed in 16 slots (sections override the Liveset's), presets shared by every Liveset and added together.
- **Build-ups** — a section that ramps macros or parameters over 4 to 32 bars, can stop the devices for a few bars (norns counts the silence on its own clock), then drops into the section you choose.
- **TEMP** — a controller button: norns catches the value each parameter had before you turned it, and brings them all back on the second press.
- **Snapshots** — 16 pads per song storing every value norns knows on the devices (and the macros, optionally the mutes); recalled at once, on the grid, or morphed over 1 to 16 bars.
- **Controllers** — buttons that launch sections, cut mix groups and toggle TEMP, knobs for the 16 macro slots, with starting points for Roto-Control, Oxi E16, Midi Fighter Twister and Launch Control XL (also learnable on norns).

The **Guide** page of the editor draws all of this.

> Status: in use on stage with norns (Digitakt II + Digitone). The desktop app is new: tried on macOS with virtual devices, Windows and Linux builds not tried yet.

## Licence

© 2026 Knarf Sondiers, [GPL-3.0](LICENSE): free to use, change and share; a changed version you distribute stays
under the same licence, with its source. The Barlow fonts are under the SIL Open Font
License (`web/static/fonts/OFL.txt`).

## Without norns

`desktop/` is the same app for a computer (macOS, Windows, Linux): the same player and
editor, with a Live page instead of the norns screen. See [Desktop app](docs/desktop.md).

## What's in here

```
norns/liveset_manager/  → install as dust/code/liveset_manager/
  lib/web.lua           starts / stops the web editor (with the script, or always)
  lib/mod.lua           optional mod: starts the web editor at boot when set to "always"
  web/server.py         web editor backend (Python standard library only)
  web/static/           editor UI (no framework, no CDN — works offline)
  data/devices.json     the device library a first run starts with (empty)
  lib/player.lua        the player: sections, transitions, mix, macros, TEMP, build-ups
  liveset_manager.lua   the norns script (screen and keys)
desktop/                the same app for a computer (Live page instead of the norns screen)
docs/                   documentation (English, French in docs/fr/)
```

Data lives in `dust/data/liveset/` (`devices.json` profiles, `categories.json`, `settings.json` with the controller mappings, one JSON file per Liveset), so norns updates leave it in place.

## Install

1. Copy `norns/liveset_manager/` to `dust/code/liveset_manager/` on norns (via SMB, maiden or `rsync`).
2. Load the **liveset_manager** script on norns: it starts the web editor, and stops it when you leave the script.
3. Open **http://norns.local:8080** from any browser on the same network.

To keep the editor up without the script (to prepare a set with another script loaded), set **PARAMS > Liveset Manager > web editor** to *always*, enable the **liveset_manager** mod in **SYSTEM > MODS** and restart norns.

## Languages

English by default. The UI is translated in `web/static/i18n.js`; add a language by copying the `en` block.

## Licence

To be decided before public release. The bundled Barlow Semi Condensed font is under the SIL Open Font License (`web/static/fonts/OFL.txt`).
