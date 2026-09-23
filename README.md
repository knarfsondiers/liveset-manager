# Liveset Manager

A live-set companion for dawless setups, running on [norns](https://monome.org/docs/norns/).

Plan your set in a web editor served by norns — songs, sections, which pattern each device plays and which tracks are muted — then run it from norns on stage: pattern changes, mutes and parameter snapshots land exactly when each device switches pattern.

Nothing is tied to one brand: every device is described by a profile (pattern format, track layout, mute and level CCs, parameters). Profiles for the Elektron Digitakt II and Digitone ship as examples.

> Status: early development. The web editor works; the norns script that plays the set is next.

## What's in here

```
norns/liveset/          → install as dust/code/liveset/
  lib/mod.lua           norns mod that starts the web editor at boot
  web/server.py         web editor backend (Python standard library only)
  web/static/           editor UI (no framework, no CDN — works offline)
  data/devices.json     default device profiles, copied on first run
norns/liveset-lot0/     MIDI test script used to validate device behaviour
```

Data lives in `dust/data/liveset/` (device profiles, settings, one JSON file per project), so norns updates leave it in place.

## Install

1. Copy `norns/liveset/` to `dust/code/liveset/` on norns (via SMB, maiden or `rsync`).
2. On norns: **SYSTEM > MODS**, enable **liveset**, then restart.
3. Open **http://norns.local:8080** from any browser on the same network.

## Languages

English by default. The UI is translated in `web/static/i18n.js`; add a language by copying the `en` block.

## Licence

To be decided before public release. The bundled Barlow Semi Condensed font is under the SIL Open Font License (`web/static/fonts/OFL.txt`).
