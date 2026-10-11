# Troubleshooting

**A section or a transition step stays *waiting* for a device.** The screen shows the short
name of the device it waits for. Set to echo its program changes, it did not echo. After 4 bars norns applies anyway (on the grid) and stops waiting for
that device; **K3** (or *next* on the controller, **Force** on the Live page) applies at
once. Check that the device sends its program changes back (program change send on, on the
pattern channel) and save its project.

**A device ignores mutes or patterns.** Check its channels and receive settings (see
[Device profiles](devices.md#example-elektron-digitakt-ii-and-digitone)). Some devices lose
MIDI settings that were not saved in their project: after any MIDI setting, save the
project on the device, and turn norns off with SLEEP rather than at the power strip.

**Sections launch at once instead of on the bar.** Norns only knows the clock master is
playing once it has received *start*: start the clock master after loading the script.

**Transitions arrive on an intro without a beat.** Mark the section where transitions should
arrive (*Transitions arrive here* in the section dialog). Without a mark, the first section
where the kick plays is used.

**A build-up stop does not stop the devices.** The clock master must receive transport
(start / stop) on the port norns uses.

**The knobs of my devices do not reach TEMP.** The device must send its CCs when you turn
them (parameter output = CC, output channel = track channel on Elektron devices).

**The web editor does not open.** On norns it runs while the liveset_manager script runs
(or always, see [Getting started](getting-started.md)). Use `http://norns.local:8080` from
the same network; if `norns.local` is not found, use norns' IP address.

**A device appears as *not in the setup*.** It carries tracks of this song but is not part of
the Liveset's setup. Add it there, or move or delete its tracks.

**A device crashes when playback starts, or gets messages it should not.** Look at the
setup's **MIDI wiring** (see [Device profiles](devices.md#a-setups-midi-wiring)): a MIDI
loop, or a DIN cable carrying one device's CCs and program changes to another on the same
channels. Unplug one cable at a time to find the culprit.

**A device shows *(port of DT)*.** Its profile finds the same USB port as another device of
the setup. Give it its own port, or untick *on USB* in the wiring if it is plugged by DIN
only.
