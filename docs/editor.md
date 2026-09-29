# The editor

The editor is a web page served by norns (or by the desktop app). Every change is saved
automatically a moment after you make it; the dot next to the page name turns green once
saved. If the same Liveset is changed on two devices at once, the second one is told to
reload instead of overwriting the first. Before each save, a copy of the previous version
is kept (see [Data and backups](data.md)).

English and French are available (top right).

## Livesets

The home page lists the Livesets, grouped by their machines. For each: rename, duplicate,
delete (it goes to a trash folder and can be recovered). Below, create a Liveset: the name
of its machines, then its own name. New machines ask which devices they use first.

The **Machines** link next to a group opens the Liveset machines page: the devices of the
rig, their order, and the clock role of each (master, follower, none). Only one device can
be the clock master.

## A Liveset

- **Songs** in set order. Drag the grip ⠿ to move a song (or focus it and use the arrow
  keys), **Duplicate** copies it right after.
- **Add song**: a title, then the song page opens.
- **Liveset macros**: the macros of the whole Liveset and their 16 slots
  (see [Macros](#macros)).
- **Tempo gap accepted for transitions**: ± n BPM. A song further than this from the one
  playing is marked `!` on norns (out of tempo).

## A song

At the top: title, **BPM**, **Mutes land** (the Liveset's setting, or one for this song),
**Key** (Camelot).

### Tracks

One faceplate per device of the Liveset machines, laid out as on the device. Click a free
slot to add a track, a used one to edit it:

- **Where it lives**: click another slot to move it (to another device too).
- **Name**, **part** (guessed from the name until you choose one), **mix group**,
  **nature**, **reminder**.
- **Delete track** (asks for confirmation).

A new track starts muted in every existing section: light it where it plays.

### Sections

One row per section. On each row:

- the **grip** ⠿ on the left: drag it to move the section exactly where it goes (mouse or
  finger; arrow keys when focused);
- the **✕** at the top right: delete the section (asks for confirmation; a build-up that
  dropped into it loses its target);
- the **name**: click it to open the section dialog;
- one **pattern** field per device: empty means *same* as before; the format comes from
  the device profile (e.g. `A01`–`H16`);
- the **pads**: click to light (active) or mute a track in this section;
- **Duplicate**: a copy right after, with its patterns, pads, settings, macros and build-up;
- **Macros**: the section's macros and slot overrides.

A device outside the Liveset machines shows as *not in the setup*.

### The section dialog

- **Name**, and two flags: **Transitions arrive here** / **Transitions leave from here**.
  Without a section marked for arrival, a transition arrives on the first section of the
  song where its kick plays.
- **Reminder**: two or three short lines, shown on the norns screen.
- **Settings sent when the section starts**: track, parameter (from the device's CC table),
  value.
- **Build-up**: see [Build-ups](playing.md#build-ups).
- Move up / down, delete.

## Macros

Two pages: the Liveset's (from the Liveset page) and each section's (from a section row).

- **Slots**: 16 slots, two rows of 8 (two pages of a Roto-Control, one of an E16). Each
  slot shows the name of its macro and whether it comes from the Liveset (blue) or the
  section (orange). On a section page, a slot left on **= Liveset** keeps the Liveset's
  macro; **— empty** leaves the knob idle in this section.
- **Macros**: a name, then parameters: device, track, parameter (or *Other CC…*), min, max.
  Duplicate and delete per macro. **New macro** takes the first free slot.
- **Take from another section** (section page): adds the macros of another section, and
  its slots where this one has none.
- **Presets**: shared by every Liveset. **Add its macros** adds a preset's macros to the
  ones already there (a preset of 3 and one of 4 make 7, in the free slots). **Save these
  macros as a preset…** stores the page's macros under a name.

## Devices

The library of device profiles. See [Device profiles](devices.md).

## Controllers

The mapping of controller buttons and knobs. See [Controllers](controllers.md).

## Settings

- **When mutes land after you launch a section**: at once, next beat, next bar (default),
  next 2-bar or 4-bar boundary. Also on norns in PARAMS.
- **This web editor runs**: while the script runs (default), or always (see
  [Getting started](getting-started.md)).

## Guide

A built-in overview with drawings: what you edit, how it is wired, what each function does
on stage.
