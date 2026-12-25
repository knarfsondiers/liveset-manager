#!/usr/bin/env python3
"""The files the player reads and writes, through norns_shim.lua: a folder with accents, a
file written twice (Windows refuses a plain rename over it), lines, a missing file. Run it
with the Python of desktop/.venv."""
import os
import sys
import tempfile

DESKTOP = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path.insert(0, DESKTOP)
from lupa.lua53 import LuaRuntime  # noqa: E402
from engine import HostTable  # noqa: E402


class Host:
    code_dir = os.path.join(DESKTOP, "..", "norns").replace(os.sep, "/") + "/"
    data_dir = os.path.join(tempfile.mkdtemp(), "Réglages d'été").replace(os.sep, "/") + "/"
    read_file, write_file, rename = map(staticmethod, (HostTable.read_file, HostTable.write_file, HostTable.rename))

    def __getattr__(self, name):                # the clock and the ports: not used here
        if name.startswith("__"):
            raise AttributeError(name)
        return lambda *a: 0


host = Host()
os.makedirs(host.data_dir)
lua = LuaRuntime(unpack_returned_tuples=True)
with open(os.path.join(DESKTOP, "norns_shim.lua"), encoding="utf-8") as f:
    lua.execute(f.read(), host)
lua.execute('''
local json = include("liveset_manager/lib/json")
local p = _path.data .. "Fête à Noël.snap"
assert(json.write(p, { n = 1 }), "first write")
assert(json.write(p, { n = 2, t = "Été", c = "a\\n\\t\\1\\"b" }), "second write, over the first")
local v = json.read(p)
assert(v.n == 2 and v.t == "Été" and v.c == "a\\n\\t\\1\\"b", "read back")
local f = io.open(_path.data .. "last.txt", "w")
f:write("Scène\\n", "Noël\\n") f:close()
f = io.open(_path.data .. "last.txt", "r")
assert(f:read("*l") == "Scène" and f:read("*l") == "Noël" and f:read("*l") == nil, "lines")
f:close()
assert(io.open(_path.data .. "missing", "r") == nil and json.read(_path.data .. "missing") == nil, "missing file")
''')
assert sorted(os.listdir(host.data_dir)) == ["Fête à Noël.snap", "last.txt"], os.listdir(host.data_dir)
print("ok")
