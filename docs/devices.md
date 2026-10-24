# Device profiles

Every instrument is described once, in **Settings > Devices**. A Liveset's machines pick
their devices from this library.

## Fields

| Field | What it is |
|---|---|
| **Short name (id)** | Up to 8 letters or digits (`DRM`, `SYN`, `BASS`). Shown on faceplates, patterns and the norns screen. Cannot be changed later. |
| **Name** | The full name. |
| **MIDI port** | A part of the port name norns (or the computer) shows, e.g. the model name. The ports seen right now are listed below the field. |
| **Tracks** | Number of tracks, and **tracks per row** to lay the faceplate out as on the device (2 rows of 8 → 8). A preview is drawn. |
| **Channels** | *One channel per track* (track 1 on channel 1, track 2 on channel 2…) or *one channel* for the whole device. |
| **Clock** | Master, follower or none: the default role; each setup can change it. |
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

## Example: a drum machine and a synth

A drum machine as clock master and a synth that follows, both on USB, no DIN cable. What
their profiles say, and what to set on the devices (names vary from one maker to another):

- **Drum machine (`DRM`, clock master)**: sends clock and transport; receives program
  changes on its pattern channel and sends them back just before it switches (*Echo*);
  mutes its tracks by CC; one channel per track.
- **Synth (`SYN`, follows the clock)**: receives clock, transport and program changes on
  its pattern channel; one channel per track.
- **On both**: the pattern channel is not one of the track channels (channel 16 here);
  knobs send CCs on the track's channel (otherwise TEMP and snapshots never see them); mute
  the track globally rather than in the pattern, when the device offers both (a pattern
  mute is saved in the pattern). **After any MIDI setting, save the project on the
  device**: some forget the settings that were not saved.

## A setup's MIDI wiring

As soon as devices plug into each other by DIN, describe it in the **MIDI wiring** section
of the setup page:

- **Devices**: each device of the setup is *on USB* (norns or the computer sees it) or not.
  Also add the **devices without a profile** that sit in the chain without being driven (an
  effect that follows the clock), and tick *echoes its input* if it copies
  its MIDI IN to its MIDI OUT (soft thru). Profiles have the same setting.
- **DIN cables**: `DRM OUT → SYN MIDI IN`, `DRM THRU → FX MIDI IN`… A socket takes one cable.

An OUT carries what the device sends (and what it receives, with a soft thru). A THRU
carries only what comes into its MIDI IN. The player follows the wiring: a device that gets
the master's clock by DIN no longer gets it by USB, and a device without USB has no port.
The diagram and the list under it show:

- **loops**: what a device sends comes back to its MIDI IN (the master getting its own
  start, a soft thru echoing forever). The classic cause of a device that crashes when
  playback starts;
- **a THRU that carries nothing**, because nothing comes into its device's MIDI IN;
- **channels that step on each other**: a DIN cable also carries knob CCs and program
  changes. A drum machine into a synth's MIDI IN moves the synth's tracks that share
  its channels, and switches its pattern when they share the pattern channel;
- **two devices on one USB port**: only the first one is connected;
- **a device that gets no clock**, or gets one it does not want.

**Settings on the devices** (fold-out) gives, for each device, the MIDI input and output and
the clock settings this wiring asks for.

Patterns, mutes and parameters go out over USB only: a device plugged only behind another
gets none of them. To drive it, give it its own USB port
(hub, MIDI interface).

**Simple recipe**: driven devices on USB, each on its own port; DIN for devices that only
follow the clock, plugged into the master's **OUT**.
