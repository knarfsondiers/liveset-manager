# Liveset Manager for a computer

The same Liveset Manager as on norns, for macOS, Windows and Linux: the same player
(`norns/liveset_manager/lib/player.lua`, run in Lua 5.3 inside Python) and the same web
editor, with a **Live** page that replaces the norns screen and keys.

## Run it

- **Packaged app**: open *Liveset Manager*. A small window shows the devices it sees; the
  Live page and the editor open in the browser. Closing the window quits the app.
  macOS blocks it the first time (not notarized): System Settings > Privacy & Security >
  Open Anyway.
- **From the repository**: `python3 -m venv .venv && .venv/bin/pip install -r requirements.txt`,
  then `.venv/bin/python liveset_app.py`.

Data: `~/Library/Application Support/Liveset Manager/liveset/` (macOS),
`%APPDATA%\Liveset Manager\liveset\` (Windows), `~/.local/share/liveset-manager/liveset/`
(Linux) — the same layout as `dust/data/liveset/` on norns: copy a set over as is.
`LIVESET_HOME` points somewhere else, `LIVESET_PORT` changes the port (8080).

## An iPad or a phone as the Live screen

Tick *Reachable from the local network* in the app's window, then open the address it shows
on the iPad or phone (same Wi-Fi). Off by default: while on, any device on the network can
play the set. `LIVESET_HOST=0.0.0.0` does the same from the command line.

## On stage

The Live page: songs, sections (click to launch), transition (Space: next step, or force
a step waiting for a device), mix groups, the 16 macro slots, TEMP, build-ups. Escape
cancels. Controllers work as on norns (MIDI Map page of the editor).

The clock master's clock is relayed to the followers straight from the MIDI thread; the
footer of the Live page reports its steadiness, the relay time and how late the player
wakes. Measured on a Mac with virtual devices at 126 BPM: steadiness ±0.4 ms, relay
0.05 ms, player about 1 ms late.

## Build

`./build.sh` builds for the system it runs on (PyInstaller). The GitHub workflow
`desktop app` builds the three and prepares a draft release (tag `desktop-v…`).

## Try without instruments

`tools/fake_devices.py [seconds] [bpm]` (macOS, Linux) opens two virtual devices, a clock
master that echoes its pattern changes and a follower that measures the clock it gets.
In a copy of your data (`LIVESET_HOME`), set the port of a clock master's profile to
`Fake Master` and of a follower's to `Fake Follower`.
