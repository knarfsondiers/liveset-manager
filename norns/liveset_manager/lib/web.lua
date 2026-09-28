-- the web editor's server (web/server.py): started by the script, stopped when the
-- script is left, unless settings.json says "web_editor": "always" (then the mod
-- starts it at boot and it keeps running). Used by liveset_manager.lua and lib/mod.lua. Data stays in dust/data/liveset/.

local json = dofile(_path.code .. "liveset_manager/lib/json.lua")

local Web = {}
local here = _path.code .. "liveset_manager/"
local data = _path.data .. "liveset/"
local SERVER = here .. "web/server.py"

-- "script" (default) or "always"
function Web.mode()
  local s = json.read(data .. "settings.json") or {}
  return s.web_editor == "always" and "always" or "script"
end

function Web.start()
  os.execute("mkdir -p '" .. data .. "'")
  -- first run: install the default device profiles
  os.execute("[ -f '" .. data .. "devices.json' ] || cp '" .. here .. "data/devices.json' '" .. data .. "devices.json'")
  -- a second instance exits on its own (port already in use)
  os.execute("nohup python3 '" .. SERVER .. "' >> '" .. data .. "web.log' 2>&1 &")
end

-- "[s]erver.py" matches the server but not the shell running this pkill, whose own
-- command line holds the pattern
function Web.stop()
  os.execute("pkill -f 'python3 " .. here .. "web/[s]erver.py'")
end

return Web
