# Desktop app

Liveset Manager also runs on a computer (macOS, Windows, Linux), for people without norns.
It is the same app: the same player (`norns/liveset_manager/lib/player.lua`, run in Lua 5.3
inside Python) and the same editor. Only the norns screen and keys are replaced, by the
**Live** page.

> Status: played on macOS with real devices. The Windows app has been
> tried on Windows 11, without MIDI devices. The Linux and Intel Mac apps start and load a set
> on test machines, nothing more so far. Linux from the repository runs on a Raspberry Pi 3 (below),
> tried with virtual devices.

## Install

- **Packaged app**: download the file for your system from the [releases](https://github.com/knarfsondiers/liveset-manager/releases), unpack it and
  open *Liveset Manager*.
  - macOS: the app is not notarized by Apple, so macOS blocks it the first time. Open it, close
    the warning, then go to **System Settings > Privacy & Security** and click **Open Anyway**.
  - Windows: if SmartScreen shows a warning, click **More info**, then **Run anyway**.
- **From the repository**: `cd desktop && python3 -m venv .venv && .venv/bin/pip install -r
  requirements.txt && .venv/bin/python liveset_app.py`.

A small window shows the devices the app sees and opens the Live page and the editor in
your browser. **Closing it quits the app.**

Plug your devices and controllers into the computer over USB. The app follows the clock
master's MIDI clock and relays it to the followers, as norns does.

## An iPad or a phone as the Live screen

Tick **Reachable from the local network (iPad, phone)** in the app's window: it shows the
address to open on the other device (for example `http://my-mac.local:8080/#/live`), on
the same Wi-Fi network. The Live page and the editor then work from its browser, by touch;
the computer still plays the set and talks to the devices. The choice is kept for the next
launch.

It is off by default: while it is on, any device on the network can play the set.

The app answers to an IP address, a bare name or a local name (`.local`, `.lan`, `.home`…), and
only its own pages can control it: another website open in your browser cannot. To reach it by
another name (a VPN, a domain of your own), list it in `LIVESET_ALLOWED_HOSTS`, separated by commas.

## A Raspberry Pi without a screen

A Raspberry Pi 3, 4 or 5 runs the app with no screen: the devices on its USB ports, the Live
page and the editor on an iPad, a phone or a computer, at `http://liveset.local:8080/#/live`.

- **Card**: Raspberry Pi OS Lite 64-bit. On its `bootfs` partition: a cloud-init
  `user-data` (hostname `liveset`, an account with an SSH key) that unpacks the repository's
  `norns/` and `desktop/` into `/opt/liveset-manager` and runs `desktop/pi/install-pi.sh [account]`,
  and a `network-config` for the Wi-Fi. At first boot the Pi needs the network
  (`python-rtmidi`, `lupa`): about 5 minutes on a Pi 3.
- **Service**: `liveset-manager` (systemd), open to the network (`LIVESET_HOST=0.0.0.0`),
  restarted if it stops. Logs: `journalctl -u liveset-manager -f`. Data:
  `~/.local/share/liveset-manager/liveset/`, copied from a Mac or norns as is.
- **Updates**: `./deploy_pi.sh [label]` from the repository (backup of the code on the Pi,
  then the files and a restart). `LIVESET_PI` names another host than `liveset.local` (`account@name`).

Measured on a Pi 3 at 126 BPM with the fake devices running on the Pi itself: 2017 ticks
relayed out of 2017, steadiness ±0.3 ms (worst 1.2 ms), relay 0.1 ms.

## The Live page

- **Top bar**: the Liveset, bar and beat, *Waiting for …* with **Force**, build-up progress
  with **End it**, **TEMP**, **Cancel**.
- **Songs**: click to choose one.
- **Sections**: click to launch. The playing one is lit, the waiting one blinks.
- **Transition**: the other songs, compatible keys first (`=`), `!` out of tempo; click one
  to start, then **Next step** (or **Space**) for each step, **Abort** to stop.
- **Mix groups**: lit = the group plays; click to cut or bring back.
- **Macros**: the 16 slots of the section playing, one slider each.
- **Snapshots**: 16 pads (stored pads tinted, the last one lit, the one morphing blinks;
  each shows its number of values, an empty one shows +). An **empty pad** stores the values
  of this moment, a **stored pad** recalls; **Replace…** then a pad overwrites it, **Clear**
  then a pad empties it. Mode buttons **At once** / **On the grid** / **Morph** (with Morph: the
  length and the curve), checkbox **Store with the mutes**. Progress: *Morphing to pad N:
  bar n/of*. See [Snapshots](playing.md#snapshots).
- **Footer**: the devices (connected or not, ⏱ = clock master, *no echo*), the controllers,
  and the **clock report**: steadiness of the incoming clock, time to relay it, how late
  the player wakes.

Keys: **Space** = next step (or force a waiting step), **Escape** = cancel.

**Edit this song** (above the sections) opens the song playing in the editor; on a song
page, **Live page** comes back with that song selected (saved first, its Liveset loaded if
another one plays; nothing changes during a transition). Edits saved in the editor show on
the Live page within a second.

## Data

`~/Library/Application Support/Liveset Manager/liveset/` (macOS),
`%APPDATA%\Liveset Manager\liveset\` (Windows), `~/.local/share/liveset-manager/liveset/`
(Linux). Same layout as `dust/data/liveset/` on norns: a set can be copied from one to the
other as is. `LIVESET_HOME` uses another folder, `LIVESET_PORT` another port (8080).
Without it, the app takes another port when 8080 is not available; its window shows the address.

## Timing

The clock is relayed from the MIDI thread, without going through the player. Measured on a
Mac at 126 BPM with virtual devices: steadiness ±0.4 ms, relay 0.05 ms, player about 1 ms
late. With real USB devices, the Live page's clock report shows your own figures.

## Build

`desktop/build.sh` builds the app for the system it runs on (PyInstaller). The *desktop
app* workflow on GitHub builds macOS, Windows and Linux and prepares
a draft release with one file for each (push a tag `desktop-v…`; run from the Actions tab, it only
builds).

## Trying without instruments

`desktop/tools/fake_devices.py [seconds] [bpm]` (macOS, Linux) opens two virtual devices: a
clock master that echoes its pattern changes and a follower that measures the clock it
gets. In a copy of your data (`LIVESET_HOME`), set the MIDI port of your clock master's
profile to `Fake Master` and the one of a follower to `Fake Follower`.
