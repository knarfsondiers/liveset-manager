# Data and backups

On norns everything lives in `dust/data/liveset/` (norns updates leave it in place); in
the desktop app, in the folder given in [Desktop app](desktop.md#data). Same layout:

| File | What it holds |
|---|---|
| `devices.json` | The device profiles (the Devices page). Installed from the defaults on first run. |
| `categories.json` | The Liveset machines: devices, order, clock role. |
| `settings.json` | Language, when mutes land, the web editor mode, the controller mapping. |
| `macros.json` | The macro presets, shared by every Liveset. |
| `<machines>/<Liveset>.json` | One file per Liveset: songs, tracks, sections, macros. |
| `last.txt` | The last Liveset loaded (reopened at start). |
| `.backups/` | A copy before each save: the last 50 per Liveset, and of the shared files. |
| `.trash/` | Deleted Livesets, recoverable. |

The JSON files are readable, but edit them with the editor: it keeps a revision number and
refuses a save made from an outdated copy.
