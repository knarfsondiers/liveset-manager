# Playing live

## On norns

The script has seven pages. **E1** changes page, **E2** selects, **K3** acts, **K2** goes
back or cancels.

| Page | K3 | K2 | E3 |
|---|---|---|---|
| LIVESETS | load | | |
| SONGS | choose | back | |
| SECTIONS | launch (force a step waiting for a device) | stop a build-up, cancel a waiting launch | |
| TRANSITION | pick a song, then play each step | abort | choose harmonic / rhythmic before the first step |
| MIX | cut / bring back a group | learn a controller button for it | |
| MACROS | TEMP on / off | | move the selected slot |
| CONTROLS | learn the selected action from a button | cancel learning | send its CC to a controller in learn mode |

The header shows the song, BPM and a blinking beat (or *stopped*); `TEMP` appears on every
page while TEMP listens. On the SECTIONS page, the reminder of the selected section is
shown below the list.

## On a computer

The **Live** page of the desktop app does the same with buttons: see
[Desktop app](desktop.md). **Space** plays the next step of a transition (or forces a
waiting step), **Escape** cancels.

## Launching a section

Launching a section:

1. sends each device the **program change** of its pattern, at once;
2. sends every track of the song its **mute state** (a manual mute never survives a section
   change), and the section's **settings**, on the grid chosen in Settings;
3. a device that **reloads its kit** on a pattern change gets its mutes and settings again
   right after it switches.

### When things land

- **Pattern changes** follow each device's own switch (the end of its pattern, or its
  CHANGE length). Devices that *echo* their program change announce the switch half a beat
  ahead: norns uses that echo to send the rest exactly on the switch.
- **Mutes** land on the grid: at once, next beat, next bar (default), or every 2 or 4 bars,
  always one clock tick early so the first hit is already muted or playing.
- **Waiting for a device**: if a device that should echo stays silent, norns waits 4 bars
  at most, then applies on the grid and no longer waits for that device (until it echoes
  again). The screen says which device it waits for; **K3** (or *next* on the controller,
  or **Force** on the Live page) applies at once.

## Transitions

From the section playing to another song, **one device and one layer at a time**: the beat,
then the bass, then the instruments, then the rest. Each step waits for K3 (or the
controller's *next* button).

- **Keys** (Camelot): the TRANSITION page lists compatible songs first, marked `=`;
  clashing ones are dimmed; `!` means out of the tempo gap.
- **Harmonic transition** (compatible keys): A's tonal parts keep playing until their device
  moves to B.
- **Rhythmic transition** (clashing keys, or forced with E3): the first step mutes A's tonal
  parts; only the beat plays, then B comes in.
- **What B brings**: when a device switches to B, it only brings the parts (roles) that were
  playing just before — no snare from B if A had none. The parts A was not playing come in
  on the last step. When a part of B comes in, the same part of A is muted on the devices
  still playing A.
- **Arrival**: the section marked *Transitions arrive here*, otherwise the first section of
  B where its kick plays (arriving on an intro without a beat would stop A's beat with
  nothing to take over).
- **A device carrying A's beat** only switches to B when B brings a beat on it.

At the end, the screen goes back to SECTIONS, on the section it arrived at.

## Mix groups

Cut kick, bass, drums or instruments on every device at once, on top of the section's
mutes. Levels are never touched: the mix stays the one made on the devices. A new section
brings every cut group back. On a controller, a lit button means the group plays.

## Macros

A macro moves several parameters at once, each between its own min and max, when you turn
its knob (or E3 on the MACROS page). The slots follow the section playing: the Liveset's
macros, overridden by the section's. Motorised knobs and LED rings are sent the value of
each slot when the section changes. On the norns MACROS page, `P` marks a Liveset macro and
`S` a section macro.

## TEMP

Press **TEMP**, then turn knobs or mute tracks on your devices: norns catches the value
each parameter had just before your first move, and whether each track played. Press
**TEMP** again: everything you touched comes back together, on the same grid as the mutes
(next bar by default, see [When things land](#when-things-land); at once when the devices
are stopped).

- A value norns sent (section settings, macros, build-ups) or saw earlier is exact.
- Otherwise, the first value norns sees is already one turn step away: it guesses the step
  from your next move (70 then 72 → it was 68). A single one-step move stays one step off.
- A track muted or brought back on the device comes back the other way (norns needs the
  device to send its mutes: mute destination INT + EXT).
- A pattern change with a kit reload forgets that device's parameters (its kit is back
  anyway), not its mutes.

In the desktop app, the Live page lists what TEMP holds while it is on: device, track,
parameter, the value it comes back to and the current one, and whether that value is exact,
guessed from your move, or still a single value seen (keep turning to make it exact).

Your devices must send their CCs when you turn their knobs (see
[Device profiles](devices.md#example-elektron-digitakt-ii-and-digitone)).

## Build-ups

A section set as a **build-up** (section dialog > Build-up):

- **Duration**: 4, 8, 16 or 32 bars, from the moment the section lands.
- **What rises**: macros or single parameters, each from a value to another, along a curve
  (straight, slow then fast, fast then slow).
- **Drop into**: the section that follows the build-up (or stay).
- **Stop at the end**: none, or 1 to 8 bars of silence before the drop.
- **At the drop, put back what the build-up moved**: every parameter its ramps moved, and
  every knob turned on the devices during the build-up, gets back the value it had just
  before the build-up (caught as TEMP does), so the drop finds your instruments as they
  were. A ramp on a parameter norns had neither sent nor seen goes back to its start
  value. The drop's own settings are sent right after, and a device whose pattern changes
  with a kit reload comes back as its kit was saved.

Without a stop, the drop's patterns are sent on the 2nd beat of the last bar: a device
switching every bar switches right on the drop, and mutes and settings land on it.

With a stop, norns sends **Stop** to the clock master at the end (it needs to receive
transport on its port), counts the silence on its own clock at the song's tempo, sets up
the drop while everything is silent (stopped devices switch at once), then sends
**Start**: the drop plays from its first step.

The SECTIONS page shows `build 3/8` then `stop 1/2`. **K2** ends a build-up early (during a
stop, the devices start again at once). Launching another section or song ends it too.
