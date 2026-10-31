# The editor

The editor is a web page served by norns (or by the desktop app). Every change is saved
automatically a moment after you make it; the dot next to the page name turns green once
saved. If the same Liveset is changed on two devices at once, the second one is told to
reload instead of overwriting the first. Before each save, a copy of the previous version
is kept (see [Data and backups](data.md)).

English and French are available (top right).

## Livesets

The home page shows one card per **setup** (a rig, see [Concepts](concepts.md#setup)). Its
head has the setup name (a link to the setup page), its devices as chips (⏱ marks the clock
master; a setup never set up says it uses the whole library), **Edit the setup** and
**Export the setup**. Below, its Livesets; for each: rename, duplicate, **Change setup**,
export, delete (it goes to a trash folder and can be recovered). **+ New Liveset** asks only
for the Liveset's name. An empty setup is shown too.

At the top, **+ New setup** asks for its name, the devices it uses (ticked, in library
order) and the clock master (or none). **Import…** is next to it.

**Change setup** moves a Liveset to another setup. The dialog warns which devices the
Liveset uses (tracks, macros, build-ups) that the target setup lacks: their tracks,
settings and macros send nothing until you add them to it.

**Edit the setup** (or the setup name) opens its page: the devices of the rig, their order
(↑ ↓), the clock role of each (master, follower, none; only one device can be the clock
master), **Remove** and **Add**. **Rename** renames its folder, the Livesets inside and the
Liveset norns loaded last. **Delete the setup** is offered only when it has no Liveset. The
page lists the Livesets on this setup.

## A Liveset

- **Songs** in set order. Drag the grip ⠿ to move a song (or focus it and use the arrow
  keys), **Duplicate** copies it right after.
- **Add song**: a title, then the song page opens.
- **Liveset macros**: the macros of the whole Liveset and their 16 slots
  (see [Macros](#macros)).
- **Export** on a song row, and **Import a song…** next to Add song: see
  [Export and import a song](#export-and-import-a-song).
- **Tempo gap accepted for transitions**: ± n BPM. A song further than this from the one
  playing is marked `!` on norns (out of tempo).

## A song

At the top: title, **BPM**, **Mutes land** (the Liveset's setting, or one for this song),
**Key** (Camelot). The header also has **Song macros (n)** (outlined in the song colour when
the song sets macros or slots) and **Export the song**.

### Tracks

One faceplate per device of the setup, laid out as on the device. Click a free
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
- one **pattern** field per device: empty, the device keeps the pattern it plays; the field
  shows the expected format, which comes from the device profile (e.g. `A01–H16` or `1–128`).
  An entry outside the format turns red, is not saved, and the row says why;
- the **pads**: click to light (active) or mute a track in this section;
- **Duplicate**: a copy right after, with its patterns, pads, settings, macros and build-up;
- **Macros**: the section's macros and slot overrides.

A device outside the setup shows as *not in the setup*.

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

Three levels, three pages: the Liveset's (from the Liveset page), the song's (**Song macros
(n)** in the song header) and each section's (from a section row). Slots cascade: a song
overrides the Liveset slots it sets, a section overrides the song's.

- **Slots**: 16 slots, two rows of 8. Each
  slot shows the name of its macro and where it comes from: Liveset (instrument colour),
  song (drums colour, yellow) or section (bass colour). A slot left on **= Liveset** (song
  page) or **= Song** (section page) inherits; **— empty** leaves the knob idle.
- **Song page**: same layout as the Liveset's: slots, the song's own macros, the Liveset
  macros usable here, presets. The section page lists the song's and the Liveset's macros
  usable there. A build-up lane can use a section, song or Liveset macro.
- **Macros**: a name, then parameters: device, track, parameter (or *Other CC…*), min, max.
  Duplicate and delete per macro. **New macro** takes the first free slot.
- **Take from another section** (section page): adds the macros of another section, and
  its slots where this one has none.
- **Presets**: shared by every Liveset. **Add its macros** adds a preset's macros to the
  ones already there (a preset of 3 and one of 4 make 7, in the free slots). **Save these
  macros as a preset…** stores the page's macros under a name.
- **Delete** a macro: the slots and build-up lanes below it that pointed at it are emptied
  too (unless they have their own macro with that id).

## Export and import a song

**Export** on a song row of a Liveset page, or **Export the song** on the song page,
downloads `<title>.song.json` (format `liveset-manager-song`): the song, the profiles of the
devices it uses, and its setup's devices. The Liveset macros the song relies on (in its
slots, its sections' slots, its build-up lanes, and the Liveset slots it inherits) are put
inside it as song macros, the inherited Liveset slots being copied into the song's slots: the
song plays the same in a Liveset that lacks them. Snapshots are not exported.

**Import a song…** (next to Add song): choose the file. The dialog shows where it comes
from (Liveset, setup, sections, macros), its name in this Liveset (a `(2)` suffix when the
title exists), and for each device it uses:

- *added to the library* (profile from the file);
- *same profile here*;
- *profile differs here* (the one here is kept);
- *profile from here* (not in the file);
- *unknown here and not in the file*;
- *not in this setup*, with a link to **Edit the setup**: devices not in the setup play
  nothing until you add them.

Importing adds the song at the end of the Liveset (new song id) and opens it.

## Devices

The library of device profiles. See [Device profiles](devices.md).

## Controllers

The mapping of controller buttons and knobs. See [Controllers](controllers.md).

## Settings

- **MUTE Settings > Mute Quantize**: the grid on which a launched section applies its mutes —
  Off (immediate), 1 Beat, 1 Bar (default), 2 Bars, 4 Bars. Also on norns in PARAMS.
- **This web editor runs**: while the script runs (default), or always (see
  [Getting started](getting-started.md)).

## Guide

A built-in overview with drawings: what you edit, how it is wired, what each function does
on stage.
