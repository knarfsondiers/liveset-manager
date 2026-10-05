# Data and backups

On norns everything lives in `dust/data/liveset/` (norns updates leave it in place); in
the desktop app, in the folder given in [Desktop app](desktop.md#data). Same layout:

| File | What it holds |
|---|---|
| `devices.json` | The device profiles (the Devices page). Installed from the defaults on first run. |
| `categories.json` | The setups: devices, order, clock role. |
| `settings.json` | Language, when mutes land, the web editor mode, the controller mapping, the snapshot recall settings (`snap_mode`, `snap_bars`, `snap_curve`, `snap_mutes`). |
| `macros.json` | The macro presets, shared by every Liveset. |
| `<setup>/<Liveset>.json` | One file per Liveset: songs, tracks, sections, macros. |
| `<setup>/<Liveset>.snap` | The Liveset's snapshots (JSON, written by the player only, not by the editor). It follows the Liveset when it is renamed, duplicated, moved to another setup or deleted (to the trash). |
| `last.txt` | The last Liveset loaded (reopened at start). |
| `.backups/` | A copy before each save: the last 50 per Liveset, and of the shared files. |
| `.trash/` | Deleted Livesets, recoverable. |

The JSON files are readable, but edit them with the editor: it keeps a revision number and
refuses a save made from an outdated copy.

## Export and import

To move Livesets between norns and the desktop app (or between two computers), use
**Export** on the Livesets page: on one Liveset, or **Export the setup** on a setup. The file (`<name>.liveset.json`) carries the machines (devices, order, clock
role), the profiles of the devices the Livesets use, and the Livesets. Macro presets,
settings and the controller mapping stay where they are. A single song exports as
`<title>.song.json`: see [Export and import a song](editor.md#export-and-import-a-song).

On the other side, **Import…** shows what the file brings before anything changes:

- **Into the setup**: keep the name or type another one, e.g. to put the Livesets in a
  setup that already exists here.
- **Device profiles**: a profile missing here is added. One that differs from the one here
  is kept as it is by default (it matches the devices plugged here); you can replace it, or
  add the file's under another short name (the Livesets are then pointed at it). The
  dialog lists the parameters the Livesets use that the profile here lacks.
- **Machines already set up here** with other devices: kept by default, or replaced.
- **Livesets already here**: added as a copy (`name (2)`) by default, replaced (a backup is
  kept in `.backups/`), or left out.
