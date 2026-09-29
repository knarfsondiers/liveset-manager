# Getting started

## On norns

1. Copy `norns/liveset_manager/` to `dust/code/liveset_manager/` on norns (SMB, maiden or
   `rsync`).
2. On norns, **SELECT > liveset_manager**. The script starts the web editor.
3. Open **http://norns.local:8080** in a browser on the same network (computer, phone,
   tablet). No internet is needed, except to import CCs from midi.guide.

The web editor runs while the script runs and stops when you leave it. To keep it running
with another script loaded, set **PARAMS > Liveset Manager > web editor** to *always*,
enable the **liveset_manager** mod in **SYSTEM > MODS** and restart norns.

Plug your devices and your controller into norns over USB. Norns follows the clock of the
device you set as clock master and relays it to the others: no DIN cable is needed.

## On a computer

See [Desktop app](desktop.md). In short: open the *Liveset Manager* app; its Live page
replaces the norns screen, and the editor is the same.

## Your first Liveset

1. **Devices** page: check the profiles of your instruments (two Elektron examples ship with
   the app). Add a missing one, and import its CCs from midi.guide. See
   [Device profiles](devices.md).
2. **Livesets** page: type the name of your *Liveset machines* (your rig, for example
   `LIVE DT2+DN`) and the name of the Liveset, then **Create Liveset**. A new rig asks
   which devices it uses and which one is the clock master.
3. Add your **songs** in set order, with BPM and key (Camelot).
4. In a song, click the **faceplates** to place each part: name, part (kick, bass, pad…),
   mix group. Then add **sections** and light the pads that play in each one. Give each
   section the pattern each device plays.
5. **Controllers** page: map the buttons that launch sections and cut mix groups, TEMP, and
   the knobs of the 16 macro slots.
6. On stage: **LIVESETS → SONGS → SECTIONS**, K3 launches (norns), or the Live page (computer).
   Start the clock master first.

Prepare your patterns with the **same CHANGE length (pattern switch length) on every
device**: otherwise each device switches at the end of its own cycle.
