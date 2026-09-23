-- liveset mod: starts the Liveset Manager web editor when norns boots.
-- Enable once in SYSTEM > MODS, then restart norns.
-- Everything lives in dust/, so norns updates leave it in place.

local mod = require 'core/mods'

local here = _path.code .. "liveset/"
local data = _path.data .. "liveset/"
local log = data .. "web.log"

mod.hook.register("system_post_startup", "liveset web editor", function()
  os.execute("mkdir -p '" .. data .. "'")
  -- first run: install the default device profiles
  os.execute("[ -f '" .. data .. "devices.json' ] || cp '" .. here .. "data/devices.json' '" .. data .. "devices.json'")
  -- a second instance exits on its own (port already in use)
  os.execute("nohup python3 '" .. here .. "web/server.py' >> '" .. log .. "' 2>&1 &")
  print("liveset: web editor on http://norns.local:8080")
end)
