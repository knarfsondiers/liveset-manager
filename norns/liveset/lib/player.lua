-- liveset player: sends pattern changes, mutes and parameter snapshots so they land
-- when each device actually switches pattern. Device behaviour comes from
-- devices.json profiles; nothing here is specific to one brand.

local json = include("liveset/lib/json")

local Player = {}

local DATA = _path.data .. "liveset/"
local ECHO_TIMEOUT_BEATS = 128   -- give up waiting for an echo after this

Player.devices = {}      -- id -> profile (+ .midi, .port)
Player.order = {}
Player.project = nil
Player.song = nil
Player.current = nil     -- index of the playing section
Player.armed = nil       -- index of the section waiting to start
Player.pending = {}      -- device id -> true while waiting for its echo
Player.pattern_now = {} -- device id -> pattern name currently playing
Player.running = false
Player.MIX = { "kick", "bass", "drums", "instrument" }
Player.mix = { kick = 1, bass = 1, drums = 1, instrument = 1 }   -- attenuation per group
Player.controls = {}     -- "port name|ch|cc" -> { action = "mix", group = "kick" }
Player.learning = nil    -- action waiting for a control to be moved
Player.controllers = {}  -- connected controller ports
Player.levels = {}       -- device -> pattern -> track -> level, learned from the devices
Player.mute_quantize = 4   -- beats: mutes land on the next bar (1 = beat, 0 = at once)
local LEAD = 1 / 24        -- send one clock tick early so a note on the beat is already muted
Player.on_change = function() end
Player.log = function(msg) print("liveset: " .. msg) end

-- ---------- loading ----------

function Player.load_settings()
  local s = json.read(DATA .. "settings.json") or {}
  Player.mute_quantize = tonumber(s.mute_quantize) or 4
  Player.controls = s.controls or {}
end

-- merge-write, so the web editor's settings (language…) are kept
function Player.save_setting(key, value)
  local s = json.read(DATA .. "settings.json") or {}
  s[key] = value
  json.write(DATA .. "settings.json", s)
end

-- Devices can't be asked for their levels: we learn them when a level knob is
-- turned on the device (it echoes the level CC). Levels live in the kit, hence per pattern.
function Player.load_levels()
  Player.levels = json.read(DATA .. "levels.json") or {}
end

local levels_dirty = false
local function save_levels_soon()
  if levels_dirty then return end
  levels_dirty = true
  clock.run(function()
    clock.sleep(2)
    levels_dirty = false
    json.write(DATA .. "levels.json", Player.levels)
  end)
end

local function pattern_key(id) return Player.pattern_now[id] or "?" end

function Player.known_level(id, track)
  local byp = Player.levels[id] and Player.levels[id][pattern_key(id)]
  return byp and byp[tostring(track)]
end

local last_sent = {}   -- "device|track" -> time we last sent it a level

function Player.learn_level(id, track, value)
  local t0 = last_sent[id .. "|" .. track]
  if t0 and util.time() - t0 < 0.3 then return end   -- our own level coming back
  Player.levels[id] = Player.levels[id] or {}
  local k = pattern_key(id)
  Player.levels[id][k] = Player.levels[id][k] or {}
  Player.levels[id][k][tostring(track)] = value
  save_levels_soon()
  Player.on_change()
end

function Player.load_devices()
  local d = json.read(DATA .. "devices.json") or { devices = {}, order = {} }
  Player.devices = d.devices or {}
  Player.order = d.order or {}
  if #Player.order == 0 then
    for id in pairs(Player.devices) do table.insert(Player.order, id) end
    table.sort(Player.order)
  end
end

function Player.list_projects()
  local out = {}
  local cats = util.scandir(DATA)
  for _, c in ipairs(cats) do
    if c:sub(-1) == "/" and c:sub(1, 1) ~= "." then
      local cat = c:sub(1, -2)
      for _, f in ipairs(util.scandir(DATA .. c)) do
        if f:match("%.json$") then
          table.insert(out, { category = cat, name = f:gsub("%.json$", "") })
        end
      end
    end
  end
  return out
end

function Player.load_project(category, name)
  Player.project = json.read(DATA .. category .. "/" .. name .. ".json")
  Player.key = { category = category, name = name }
  Player.song, Player.current, Player.armed, Player.pending = nil, nil, nil, {}
  if Player.project then
    local f = io.open(DATA .. "last.txt", "w")
    if f then f:write(category .. "\n" .. name .. "\n") f:close() end
  end
  return Player.project ~= nil
end

function Player.last_project()
  local f = io.open(DATA .. "last.txt", "r")
  if not f then return nil end
  local c, n = f:read("*l"), f:read("*l")
  f:close()
  return c, n
end

-- re-read the project so edits made in the web editor apply without reloading
function Player.refresh()
  if not (Player.key and Player.project) then return end
  local p = json.read(DATA .. Player.key.category .. "/" .. Player.key.name .. ".json")
  if not p or p.rev == Player.project.rev then return end
  local song_id = Player.song and Player.song.id
  Player.project = p
  if song_id then
    Player.song = nil
    for _, s in ipairs(p.songs) do if s.id == song_id then Player.song = s end end
  end
  Player.on_change()
end

function Player.quantize()
  local q = Player.song and tonumber(Player.song.mute_quantize)
  return q or Player.mute_quantize
end

function Player.select_song(i)
  Player.song = Player.project and Player.project.songs[i] or nil
  Player.current, Player.armed, Player.pending = nil, nil, {}
end

-- ---------- MIDI ----------

local function relay_targets(master_id)
  local out = {}
  for _, id in ipairs(Player.order) do
    local d = Player.devices[id]
    if id ~= master_id and d.clock == "follower" and d.midi then table.insert(out, d.midi) end
  end
  return out
end

local RELAY = { clock = true, start = true, stop = true, continue = true }

function Player.connect()
  local master
  for _, id in ipairs(Player.order) do
    local d = Player.devices[id]
    d.midi, d.port = nil, nil
    for i = 1, 16 do
      local name = midi.vports[i].name or ""
      if d.port_match and midi.vports[i].connected and name:find(d.port_match, 1, true) then
        d.port = i
        d.midi = midi.connect(i)
        break
      end
    end
    if d.port then
      Player.log(id .. " on port " .. d.port)
      if d.clock == "master" then master = id end
      params:set("clock_midi_out_" .. d.port, 0)
    else
      Player.log(id .. " not connected")
    end
  end

  for _, id in ipairs(Player.order) do
    local d = Player.devices[id]
    if d.midi then
      local targets = (id == master) and relay_targets(master) or {}
      d.midi.event = function(data)
        local msg = midi.to_msg(data)
        if RELAY[msg.type] then
          for _, t in ipairs(targets) do t:send(data) end
          return
        end
        if msg.type == "program_change" and d.pattern and msg.ch == d.pattern.channel then
          Player.on_echo(id, msg.val)
        elseif msg.type == "cc" and d.level and msg.cc == d.level.cc and d.addressing == "channel_per_track" then
          Player.learn_level(id, msg.ch, msg.val)
        end
      end
    end
  end

  -- every other MIDI port is a potential controller (mappings are learned)
  local taken = {}
  for _, id in ipairs(Player.order) do
    if Player.devices[id].port then taken[Player.devices[id].port] = true end
  end
  Player.controllers = {}
  for i = 1, 16 do
    local name = midi.vports[i].name or ""
    if not taken[i] and midi.vports[i].connected and name ~= "" and name ~= "none" and not name:find("virtual", 1, true) then
      local m = midi.connect(i)
      Player.controllers[i] = name
      m.event = function(data)
        local msg = midi.to_msg(data)
        if msg.type == "cc" then Player.on_control(name, msg.ch, msg.cc, msg.val) end
      end
      Player.log("controller on port " .. i .. ": " .. name)
    end
  end

  if master then
    params:set("clock_source", 2)                                -- midi
    params:set("clock_midi_in", Player.devices[master].port + 2) -- options: all, none, 1..16
  end
end

-- ---------- patterns ----------

local function pattern_to_pc(d, name)
  local f = d.pattern and d.pattern.format or { type = "number", first = 1, count = 128 }
  local base = d.pattern and d.pattern.base or 0
  if f.type == "banks" then
    local bank = f.banks:find(name:sub(1, 1), 1, true)
    local n = tonumber(name:sub(2))
    if not bank or not n then return nil end
    return (bank - 1) * f.per_bank + (n - 1) + base
  end
  local n = tonumber(name)
  return n and (n - f.first + base) or nil
end

local function pc_to_pattern(d, pc)
  local f = d.pattern and d.pattern.format or { type = "number", first = 1, count = 128 }
  local v = pc - (d.pattern and d.pattern.base or 0)
  if f.type == "banks" then
    local b = v // f.per_bank
    return f.banks:sub(b + 1, b + 1) .. string.format("%0" .. #tostring(f.per_bank) .. "d", v % f.per_bank + 1)
  end
  return tostring(v + f.first)
end

-- ---------- applying a section ----------

local function send_cc(d, channel, cc, value)
  if d.midi and channel and cc then d.midi:cc(cc, value, channel) end
end

local function track_channel(d, track)
  if d.addressing == "channel_per_track" then return track end
  return d.channel
end

-- every track of the song on this device gets an explicit state: a manual mute
-- never survives a section change
function Player.apply_mutes(id, sec)
  local d = Player.devices[id]
  local song = Player.song
  if not (d and song) then return end
  local muted = sec.muted or {}
  for _, tr in ipairs(song.tracks) do
    if tr.device == id and d.mute and d.mute.mode == "cc" then
      local v = muted[tr.id] and d.mute.muted or d.mute.unmuted
      send_cc(d, track_channel(d, tr.track), d.mute.cc, v)
    end
  end
end

function Player.apply_params(id, sec)
  local d = Player.devices[id]
  local song = Player.song
  if not (d and song) then return end
  for _, p in ipairs(sec.params or {}) do
    for _, tr in ipairs(song.tracks) do
      if tr.id == p.track and tr.device == id then
        local cc = d.params and d.params[p.param]
        send_cc(d, track_channel(d, tr.track), cc, math.floor(p.value or 0))
      end
    end
  end
  Player.apply_mix(id)
end

-- mix groups scale each track from the level learned from the device (never an
-- absolute default: the mix is made on the devices). Tracks with no learned level
-- are left alone. `force` also sends groups at 100 % (to restore a level).
function Player.apply_mix(id, group, force)
  local d = Player.devices[id]
  local song = Player.song
  if not (d and song and d.level and d.level.mode == "cc") then return end
  for _, tr in ipairs(song.tracks) do
    if tr.device == id and (not group or tr.mix == group) then
      local att = Player.mix[tr.mix] or 1
      local ref = Player.known_level(id, tr.track)
      if ref and (force or att < 1) then
        last_sent[id .. "|" .. tr.track] = util.time()
        send_cc(d, track_channel(d, tr.track), d.level.cc, util.clamp(math.floor(ref * att + 0.5), 0, 127))
      end
    end
  end
end

-- how many tracks of a group have a learned level, for the MIX page
function Player.mix_known(group)
  local known, total = 0, 0
  if not Player.song then return 0, 0 end
  for _, tr in ipairs(Player.song.tracks) do
    if tr.mix == group then
      total = total + 1
      if Player.known_level(tr.device, tr.track) then known = known + 1 end
    end
  end
  return known, total
end

function Player.set_mix(group, value)
  Player.mix[group] = util.clamp(value, 0, 1)
  if not Player.song then return end
  for _, id in ipairs(Player.order) do Player.apply_mix(id, group, true) end
  Player.on_change()
end

function Player.on_control(port, ch, cc, val)
  local key = port .. "|" .. ch .. "|" .. cc
  if Player.learning then
    for k, a in pairs(Player.controls) do            -- one control, one action
      if a.action == Player.learning.action and a.group == Player.learning.group then Player.controls[k] = nil end
    end
    Player.controls[key] = Player.learning
    Player.learning = nil
    Player.save_setting("controls", Player.controls)
    Player.on_change()
    return
  end
  local a = Player.controls[key]
  if a and a.action == "mix" then Player.set_mix(a.group, val / 127) end
end

function Player.control_for(action, group)
  for k, a in pairs(Player.controls) do
    if a.action == action and a.group == group then
      local _, ch, cc = k:match("^(.*)|(%d+)|(%d+)$")
      return "ch" .. ch .. " cc" .. cc
    end
  end
end

function Player.apply_device(id, sec)
  Player.apply_mutes(id, sec)
  Player.apply_params(id, sec)
end

local function song_devices()
  local seen, out = {}, {}
  for _, tr in ipairs(Player.song.tracks) do
    if not seen[tr.device] then seen[tr.device] = true end
  end
  for _, id in ipairs(Player.order) do if seen[id] then table.insert(out, id) end end
  return out
end

local function finish(i)
  Player.current, Player.armed, Player.pending = i, nil, {}
  Player.on_change()
end

function Player.launch(i)
  Player.load_settings()          -- picks up changes made in the web editor
  Player.refresh()
  local song = Player.song
  if not song or not song.sections[i] then return end
  local sec = song.sections[i]
  local q = Player.quantize()
  Player.armed, Player.pending = i, {}

  local waiting = false
  for _, id in ipairs(song_devices()) do
    local d = Player.devices[id]
    local want = sec.patterns and sec.patterns[id]
    if want and want ~= Player.pattern_now[id] and d.midi and d.pattern and d.pattern.mode == "program_change" then
      local pc = pattern_to_pc(d, want)
      if pc then
        d.midi:program_change(pc, d.pattern.channel)
        if Player.running and d.pattern.switch == "echo" then
          Player.pending[id] = true
          waiting = true
        else
          Player.pattern_now[id] = want
        end
      end
    end
  end
  Player.on_change()

  if not Player.running then
    -- stopped: the device switches at once; let it reload its kit before the CCs
    clock.run(function()
      clock.sleep(0.15)
      for _, id in ipairs(song_devices()) do Player.apply_device(id, sec) end
      finish(i)
    end)
    return
  end

  -- mutes on the quantize grid (default: next bar), one tick early. A device's global
  -- mute survives its pattern switch; parameters wait for the switch only where the
  -- pattern changes (kit reload) — those devices get everything again on their echo.
  do
    clock.run(function()
      if q > 0 then clock.sync(q, -LEAD) end
      if Player.armed ~= i then return end
      for _, id in ipairs(song_devices()) do
        Player.apply_mutes(id, sec)
        if not Player.pending[id] then Player.apply_params(id, sec) end
      end
      if not waiting then finish(i) end
    end)
    if not waiting then return end
  end

  -- safety net: never wait forever for an echo
  clock.run(function()
    clock.sleep(clock.get_beat_sec() * ECHO_TIMEOUT_BEATS)
    if Player.armed == i and next(Player.pending) then
      Player.log("no pattern echo, applying anyway")
      for _, id in ipairs(song_devices()) do Player.apply_device(id, sec) end
      finish(i)
    end
  end)
end

-- a device announced its switch: apply on the next beat (the switch itself)
function Player.on_echo(id, pc)
  local d = Player.devices[id]
  Player.pattern_now[id] = pc_to_pattern(d, pc)
  local i = Player.armed
  if not (i and Player.pending[id]) then Player.on_change() return end
  local sec = Player.song.sections[i]
  Player.pending[id] = nil
  clock.run(function()
    clock.sync(1, -LEAD)
    if Player.armed ~= i then return end
    Player.apply_mutes(id, sec)
    -- parameters after the switch, once the device has reloaded its kit
    clock.sleep(clock.get_beat_sec() * LEAD * 3)
    Player.apply_params(id, sec)
    -- devices whose pattern does not change switch with the first echo
    for _, other in ipairs(song_devices()) do
      local want = sec.patterns and sec.patterns[other]
      if other ~= id and not Player.pending[other] and (not want or want == Player.pattern_now[other]) and not Player["_applied_" .. other] then
        Player.apply_device(other, sec)
        Player["_applied_" .. other] = true
      end
    end
    if not next(Player.pending) then
      for _, other in ipairs(Player.order) do Player["_applied_" .. other] = nil end
      finish(i)
    else
      Player.on_change()
    end
  end)
end

function Player.cancel()
  Player.armed, Player.pending = nil, {}
  for _, other in ipairs(Player.order) do Player["_applied_" .. other] = nil end
  Player.on_change()
end

return Player
