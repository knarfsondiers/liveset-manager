# Liveset Manager

A live-set companion for dawless setups, running on [norns](https://monome.org/docs/norns/).

Plan your set in a web editor served by norns — songs, sections, which pattern each device plays and which tracks are muted — then run it from norns on stage: pattern changes, mutes and parameter snapshots land exactly when each device switches pattern.

Nothing is tied to one brand: every device is described by a profile (pattern format, track layout, mute CC, CC map), edited on the **Devices** page. Profiles for the Elektron Digitakt II and Digitone ship as examples; the CC map of other instruments can be imported from [midi.guide](https://midi.guide) (CC BY-SA 4.0), fetched by the browser.

- **Devices** — the library of profiles, shared by every Liveset.
- **Liveset machines** — a rig: which devices it uses, in which order, and which one is the clock master. A rig never set up uses the whole library.
- **Liveset** — one live set, on its machines: songs, their tracks (device + track number) and sections that say which tracks are active.
- **Macros** — one knob moves several parameters, each between its own min and max; defined for the Liveset or a section, placed in 16 slots (sections override the Liveset's), presets shared by every Liveset and added together.
- **Build-ups** — a section that ramps macros or parameters over 4 to 32 bars, can stop the devices for a few bars (norns counts the silence on its own clock), then drops into the section you choose.
- **TEMP** — a controller button: norns catches the value each parameter had before you turned it, and brings them all back on the second press.
- **Controllers** — the buttons that launch sections and cut mix groups, with starting points for Roto-Control, Oxi E16, Midi Fighter Twister and Launch Control XL (also learnable on norns).

The **Guide** page of the editor draws all of this.

> Status: early development. The web editor works; the norns script that plays the set is next.

## Without norns

`desktop/` is the same app for a computer (macOS, Windows, Linux): the same player and
editor, with a Live page instead of the norns screen. See `desktop/README.md`.

## What's in here

```
norns/liveset_manager/  → install as dust/code/liveset_manager/
  lib/web.lua           starts / stops the web editor (with the script, or always)
  lib/mod.lua           optional mod: starts the web editor at boot when set to "always"
  web/server.py         web editor backend (Python standard library only)
  web/static/           editor UI (no framework, no CDN — works offline)
  data/devices.json     default device profiles, copied on first run
norns/liveset-lot0/     MIDI test script used to validate device behaviour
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
