#!/usr/bin/env python3
"""MIDI ports as Windows shows them, with a stand-in for rtmidi: names ending with an index,
a synth that is not a device, a port taken by another program, a device unplugged. Run it
with the Python of desktop/.venv."""
import os
import sys

DESKTOP = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path.insert(0, DESKTOP)
import engine  # noqa: E402

INS, OUTS, BUSY, opened = [], [], set(), []


class Port:
    def __init__(self, name=None):
        self.port = None

    def get_ports(self):
        return ["%s %d" % (n, i) for i, n in enumerate(self.names)]

    def open_port(self, i):
        if self.names[i] in BUSY:
            raise engine.rtmidi.SystemError("error creating Windows MM MIDI port")
        self.port = self.names[i]
        opened.append((type(self).__name__, self.port))

    def close_port(self):
        self.port = None

    def ignore_types(self, **k):
        pass

    def send_message(self, m):
        if self.port not in self.names:
            raise engine.rtmidi.SystemError("unplugged")


class In(Port):
    names = INS


class Out(Port):
    names = OUTS


engine.rtmidi.MidiIn, engine.rtmidi.MidiOut = In, Out
real = engine.port_labels
engine.port_labels = lambda names: real(names, windows=True)
e = engine.Engine(os.path.join(DESKTOP, "..", "norns"), "unused")

INS[:] = ["Drums", "Synth", "Synth"]
OUTS[:] = ["Microsoft GS Wavetable Synth", "Drums", "Synth", "Synth", "Locked"]
BUSY.add("Locked")
assert e.refresh_ports()
assert e.port_names() == ["Drums", "Synth", "Synth #2"], e.port_names()
assert sorted(opened) == [("In", "Drums"), ("In", "Synth"), ("In", "Synth"), ("Out", "Drums"), ("Out", "Synth"), ("Out", "Synth")], opened
assert sorted(e.ins) == sorted(e.outs) == [1, 2, 3], "input and output of a device share its slot"
print("ok   one device, one slot; the refused port does not stop the others")

assert not e.refresh_ports(), "nothing new, no reconnection"
BUSY.clear()
assert not e.refresh_ports(), "not before the delay"
e.refused["Locked"] = 0
assert e.refresh_ports() and "Locked" in e.port_names()
print("ok   freed by the other program, it is taken")

OUTS.remove("Drums")
INS.remove("Drums")
e.send(1, 0xB0, 94, 1)                          # the player sends before the app notices
assert e.refresh_ports() and "Drums" not in e.port_names()
print("ok   unplugged while playing")
assert real(["Synth:Synth MIDI 1 20:0"], windows=False) == ["Synth:Synth MIDI 1"]
assert real(["TR-8S 0", "Rack 2 1"], windows=True) == ["TR-8S", "Rack 2"]
print("ok   names")
