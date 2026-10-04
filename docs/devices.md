# Device profiles

Every instrument is described once, on the **Devices** page. A Liveset's machines pick
their devices from this library.

## Fields

| Field | What it is |
|---|---|
| **Short name (id)** | Up to 8 letters or digits (`DT`, `DN`, `RTM`). Shown on faceplates, patterns and the norns screen. Cannot be changed later. |
| **Name** | The full name. |
| **MIDI port** | A part of the port name norns (or the computer) shows, e.g. `Digitakt II`. The ports seen right now are listed below the field. |
| **Tracks** | Number of tracks, and **tracks per row** to lay the faceplate out as on the device (2 rows of 8 → 8). A preview is drawn. |
| **Channels** | *One channel per track* (track 1 on channel 1, track 2 on channel 2…) or *one channel* for the whole device. |
| **Clock** | Master, follower or none: the default role; each Liveset machines setup can change it. |
| **Pattern changes** | *Program change* (with its channel) or *not by MIDI*. **Format**: banks (letters and patterns per bank, e.g. `A01…H16`) or numbers (first number, count). |
| **Pattern switch** | *Echo*: the device sends the program change back just before it switches (norns waits for it and lands everything on the switch). *Immediate*: it switches when it gets it. |
| **Track mutes** | *CC* (number, value for muted, value for playing) or *not by MIDI*. |
| **Parameters (CC table)** | Names and CC numbers. Section settings, macros and build-ups pick parameters from this table. Renaming one breaks the settings that use it. |

## Importing CCs from midi.guide

In a profile, choose a maker and a model from [midi.guide](https://midi.guide)
(`pencilresearch/midi`, CC BY-SA 4.0), then **Import**. The import adds the CCs that are
missing and the track mute CC; names already used by your sections are kept. It needs
internet on the computer running the browser, not on norns.

midi.guide gives CCs, not the faceplate: after an import, check the number of tracks, the
tracks per row and the MIDI channels against the device.

## Example: Elektron Digitakt II and Digitone

The two profiles that ship with the app, with the device settings they were measured with
(SETTINGS > MIDI CONFIG). Here the Digitakt II is the clock master and the Digitone follows
norns over USB: no DIN cable.

**Digitakt II (clock master)**

- SYNC: clock send on, transport send on (and transport receive on, for build-up stops),
  program change receive on, program change send on (the echo).
- PORT CONFIG: input from and output to MIDI+USB, parameter output = CC, encoder and mute
  destination = INT + EXT, receive CC/NRPN on, output channel = track channel (otherwise
  the knobs send nothing).
- CHANNELS: tracks 1–15 on channels 1–15, track 16 off, auto channel off, program change
  in and out channel = 16. With the program change in channel on AUTO and auto channel off,
  no program change is received.

**Digitone (follower)**

- SYSTEM > USB CONFIG = USB MIDI on norns (in Overbridge mode norns sees no MIDI port). In
  the desktop app on a Mac, Overbridge works too, as long as Overbridge Engine runs: it
  gives the device its MIDI ports (same names).
- SYNC: clock receive on, transport receive on, program change receive and send on, clock
  and transport send off.
- PORT CONFIG: input and output USB, output channel = track channel, parameter output = CC,
  encoder and mute destination = INT + EXT, receive CC/NRPN on.
- CHANNELS: tracks 1–4 on channels 1–4, auto channel off, program change in and out
  channel = 16.

On both: mutes by CC 94 (1 = muted, 0 = playing), patterns by program change on
channel 16, echoed about half a beat before the switch. Use the global track mute, not the
pattern mute (CC 110 on the Digitakt II is saved in the pattern; on the Digitone it is an
LFO destination). **After any MIDI setting, save the project on the device.**
