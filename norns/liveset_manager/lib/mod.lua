-- liveset mod: starts the Liveset Manager web editor when norns boots, only when
-- PARAMS > liveset > web editor is set to "always". Otherwise the liveset script
-- starts it and stops it when you leave the script: no mod needed.
-- Enable once in SYSTEM > MODS, then restart norns.

local mod = require 'core/mods'

mod.hook.register("system_post_startup", "liveset web editor", function()
  local Web = dofile(_path.code .. "liveset_manager/lib/web.lua")
  if Web.mode() == "always" then
    Web.start()
    print("liveset: web editor on http://norns.local:8080")
  end
end)
