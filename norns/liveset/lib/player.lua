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
Player.cut = { kick = false, bass = false, drums = false, instrument = false }  -- group cuts
Player.controls = {}     -- "port name|ch|cc" (or "|n<note>") -> { action = "cut", group = "kick" }
-- everything a controller button can be learned for
Player.ACTIONS = {
  { action = "section", dir = -1 }, { action = "section", dir = 1 },
  { action = "cut", group = "kick" }, { action = "cut", group = "bass" },
  { action = "cut", group = "drums" }, { action = "cut", group = "instrument" },
}
Player.learning = nil    -- action waiting for a control to be moved
Player.controllers = {}  -- connected controller ports: vport -> name
Player.controller_midi = {} -- vport -> midi connection (to teach a controller)
Player.TEACH_CH, Player.TEACH_CC = 16, 102   -- action i is taught as CC 101 + i on channel 16
Player.mute_quantize = 4   -- beats: mutes land on the next bar (1 = beat, 0 = at once)
local LEAD = 1 / 24        -- send one clock tick early so a note on the beat is already muted
Player.on_change = function() end
Player.on_launch = function(i) end   -- the screen follows sections launched from a controller
Player.on_transition_end = function(i) end   -- back to the sections, on the one we arrived at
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

-- devices.json is the library of profiles; categories.json says which devices a
-- category uses, in which order, and their clock role. A category without an entry
-- uses the whole library, with each profile's own clock role.
Player.library, Player.library_order = {}, {}
Player.category = nil    -- category whose devices are in use

local function read_library()
  local f = io.open(DATA .. "devices.json", "r")
  Player.library_text = f and f:read("*a") or ""
  if f then f:close() end
  local d = json.read(DATA .. "devices.json") or { devices = {}, order = {} }
  Player.library = d.devices or {}
  Player.library_order = d.order or {}
  if #Player.library_order == 0 then
    for id in pairs(Player.library) do table.insert(Player.library_order, id) end
    table.sort(Player.library_order)
  end
end

function Player.load_devices()
  read_library()
  Player.use_category(Player.category, true)
end

local function category_devices(category)
  local c = json.read(DATA .. "categories.json") or {}
  local entry = category and c.categories and c.categories[category]
  local out = {}
  if entry and entry.devices then
    for _, u in ipairs(entry.devices) do
      if Player.library[u.id] then out[#out + 1] = { id = u.id, clock = u.clock } end
    end
  else
    for _, id in ipairs(Player.library_order) do
      out[#out + 1] = { id = id, clock = Player.library[id].clock }
    end
  end
  return out
end

-- use the devices of a category; true when the set, a clock role or a profile changed
-- (the caller then reconnects)
function Player.use_category(category, force)
  local want = category_devices(category)
  local sig = { Player.library_text or "" }
  for _, u in ipairs(want) do sig[#sig + 1] = u.id .. ":" .. tostring(u.clock) end
  sig = table.concat(sig, ",")
  Player.category = category
  if not force and sig == Player.devices_sig then return false end
  Player.devices_sig = sig
  for _, d in pairs(Player.devices) do d.midi = nil end
  Player.devices, Player.order = {}, {}
  for _, u in ipairs(want) do
    local d = {}
    for k, v in pairs(Player.library[u.id]) do d[k] = v end
    d.clock = u.clock or "none"
    Player.devices[u.id] = d
    Player.order[#Player.order + 1] = u.id
  end
  return true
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
    Player.load_devices_for(category)
    local f = io.open(DATA .. "last.txt", "w")
    if f then f:write(category .. "\n" .. name .. "\n") f:close() end
  end
  return Player.project ~= nil
end

-- the category's devices, reconnected if they differ from the ones in use
function Player.load_devices_for(category)
  read_library()
  if Player.use_category(category) then Player.connect() end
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
        end
      end
    end
  end

  -- every other MIDI port is a potential controller (mappings are learned)
  local taken = {}
  for _, id in ipairs(Player.order) do
    if Player.devices[id].port then taken[Player.devices[id].port] = true end
  end
  -- a device of the library that this category does not use is not a controller either
  for i = 1, 16 do
    local name = midi.vports[i].name or ""
    for _, p in pairs(Player.library) do
      if p.port_match and name:find(p.port_match, 1, true) then taken[i] = true end
    end
  end
  Player.controllers, Player.controller_midi = {}, {}
  for i = 1, 16 do
    local name = midi.vports[i].name or ""
    if not taken[i] and midi.vports[i].connected and name ~= "" and name ~= "none" and not name:find("virtual", 1, true) then
      local m = midi.connect(i)
      Player.controllers[i] = name
      Player.controller_midi[i] = m
      m.event = function(data)
        local msg = midi.to_msg(data)
        if msg.type == "cc" then Player.on_control(name, msg.ch, msg.cc, msg.val)
        elseif msg.type == "note_on" then Player.on_control(name, msg.ch, "n" .. msg.note, msg.vel) end
      end
      Player.log("controller on port " .. i .. ": " .. name)
    end
  end

  Player.feedback_cuts()   -- controller buttons show which groups play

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

-- A device "state": the tracks it carries (from whichever song it plays), which
-- of them are muted, and the parameter snapshot. During a transition two devices
-- can carry two different songs.

local function device_tracks(song, id)
  local out = {}
  for _, tr in ipairs(song.tracks) do if tr.device == id then out[#out + 1] = tr end end
  return out
end

-- devices a song uses: those carrying its tracks, and those given a pattern only
local function song_devices(song)
  local seen, out = {}, {}
  for _, tr in ipairs(song.tracks) do seen[tr.device] = true end
  for _, sec in ipairs(song.sections) do
    for id in pairs(sec.patterns or {}) do seen[id] = true end
  end
  for _, id in ipairs(Player.order) do if seen[id] then out[#out + 1] = id end end
  return out
end

-- the pattern a section plays on a device: its own, or the last one set before it
local function section_pattern(song, i, id)
  for k = i, 1, -1 do
    local p = song.sections[k].patterns and song.sections[k].patterns[id]
    if p then return p end
  end
  for k = i + 1, #song.sections do
    local p = song.sections[k].patterns and song.sections[k].patterns[id]
    if p then return p end
  end
end

function Player.section_state(song, i, id, extra_muted)
  local sec = song.sections[i]
  local muted = {}
  for k, v in pairs(sec.muted or {}) do muted[k] = v end
  if extra_muted then
    for _, tr in ipairs(song.tracks) do if extra_muted(tr) then muted[tr.id] = true end end
  end
  return { song = song, tracks = device_tracks(song, id), muted = muted, params = sec.params or {},
           pattern = (sec.patterns and sec.patterns[id]) or nil }
end

Player.live = {}   -- device id -> state currently applied

-- every track a state carries gets an explicit mute state: a manual mute never
-- survives a section change; group cuts are applied on top
function Player.apply_mutes(id, st)
  local d = Player.devices[id]
  if not (d and st and d.mute and d.mute.mode == "cc") then return end
  for _, tr in ipairs(st.tracks) do
    local v = (st.muted[tr.id] or Player.cut[tr.mix]) and d.mute.muted or d.mute.unmuted
    send_cc(d, track_channel(d, tr.track), d.mute.cc, v)
  end
end

function Player.apply_params(id, st)
  local d = Player.devices[id]
  if not (d and st) then return end
  for _, p in ipairs(st.params) do
    for _, tr in ipairs(st.tracks) do
      if tr.id == p.track then
        send_cc(d, track_channel(d, tr.track), d.params and d.params[p.param], math.floor(p.value or 0))
      end
    end
  end
end

function Player.apply_device(id, st)
  Player.apply_mutes(id, st)
  Player.apply_params(id, st)
end

local function same_action(a, b)
  return a.action == b.action and a.group == b.group and a.dir == b.dir
end

-- light a controller's button to show a state (0 or 127) on the CC or note it sends:
-- for a group, lit = the group plays
function Player.feedback(action, value)
  for k, a in pairs(Player.controls) do
    if same_action(a, action) then
      local name, ch, n, num = k:match("^(.*)|(%d+)|(n?)(%d+)$")
      for i, port in pairs(Player.controllers) do
        local m = Player.controller_midi[i]
        if port == name and m then
          if n == "n" then m:note_on(tonumber(num), value, tonumber(ch))
          else m:cc(tonumber(num), value, tonumber(ch)) end
        end
      end
    end
  end
end

function Player.feedback_cuts()
  for _, g in ipairs(Player.MIX) do Player.feedback({ action = "cut", group = g }, Player.cut[g] and 0 or 127) end
end

-- group cuts: a cut group is muted on every device, on top of the section's mutes.
-- Levels are never touched: the mix stays the one made on the devices.
function Player.set_cut(group, on)
  Player.cut[group] = on and true or false
  Player.feedback({ action = "cut", group = group }, on and 0 or 127)
  for id, st in pairs(Player.live) do
    local d = Player.devices[id]
    if d.midi and d.mute and d.mute.mode == "cc" then
      for _, tr in ipairs(st.tracks) do
        if tr.mix == group then
          local muted = Player.cut[group] or st.muted[tr.id]
          send_cc(d, track_channel(d, tr.track), d.mute.cc, muted and d.mute.muted or d.mute.unmuted)
        end
      end
    end
  end
  Player.on_change()
end

function Player.control_for(action)
  for k, a in pairs(Player.controls) do if same_action(a, action) then return k end end
end

-- previous / next section; during a transition, "next" plays the next step
function Player.step_section(dir)
  if Player.transition then
    if dir > 0 then Player.next_move() end
    return
  end
  if not Player.song then return end
  local i = (Player.armed or Player.current or 0) + dir
  if i >= 1 and i <= #Player.song.sections then
    Player.launch(i)
    Player.on_launch(i)
  end
end

-- the other way round, for controllers that learn what they receive: send the
-- action's own CC to every controller (put the controller in learn mode, select a
-- button on it, then send) and map that CC to the action
function Player.teach(action)
  local idx
  for i, a in ipairs(Player.ACTIONS) do if same_action(a, action) then idx = i end end
  if not idx then return end
  local cc = Player.TEACH_CC + idx - 1
  for k, a in pairs(Player.controls) do if same_action(a, action) then Player.controls[k] = nil end end
  for i, m in pairs(Player.controller_midi) do
    m:cc(cc, 127, Player.TEACH_CH)
    m:cc(cc, 0, Player.TEACH_CH)
    Player.controls[Player.controllers[i] .. "|" .. Player.TEACH_CH .. "|" .. cc] = action
  end
  Player.learning = nil
  Player.save_setting("controls", Player.controls)
  if action.action == "cut" then Player.feedback(action, Player.cut[action.group] and 0 or 127) end
  Player.on_change()
end

local last_press = {}   -- control -> time of its last "on"

function Player.on_control(port, ch, cc, val)
  local key = port .. "|" .. ch .. "|" .. cc
  local note = type(cc) == "string"
  if Player.learning then
    if val == 0 then return end                       -- the release of the button pressed
    for k, a in pairs(Player.controls) do             -- one control, one action
      if same_action(a, Player.learning) or k == key then Player.controls[k] = nil end
    end
    Player.controls[key] = Player.learning
    Player.learning = nil
    Player.save_setting("controls", Player.controls)
    Player.on_change()
    return
  end
  local a = Player.controls[key]
  if not a then
    -- maybe just mapped in the web editor (re-read at most once a second: encoders
    -- that are not mapped send a stream of CCs)
    local now = util.time()
    if now - (Player.settings_read or 0) < 1 then return end
    Player.settings_read = now
    Player.load_settings()
    a = Player.controls[key]
    if not a then return end
    Player.feedback_cuts()
  end
  if a.action == "cut" then
    -- CC: high = plays, low = cut, so a lit latching button means the group plays
    -- (a momentary button cuts while released, an encoder cuts below half-way).
    -- Note: each press toggles.
    if note then
      if val > 0 then Player.set_cut(a.group, not Player.cut[a.group]) end
    else
      local on = val < 64
      if on ~= Player.cut[a.group] then Player.set_cut(a.group, on) end
    end
  elseif a.action == "section" then
    -- a latching button sends high then low on alternate presses: both are presses;
    -- a momentary one sends low on release, right after its high: not a press
    local now = util.time()
    if val > 0 then
      last_press[key] = now
      Player.step_section(a.dir)
    elseif now - (last_press[key] or 0) > 0.35 then
      Player.step_section(a.dir)
    end
  end
end

-- ---------- cues: send a set of device states so they land on the switch ----------

Player.cue = nil   -- the cue waiting to land

local function land(cue)
  for id, st in pairs(cue.states) do Player.live[id] = st end
  Player.cue, Player.pending = nil, {}
  if cue.done then cue.done() end
  Player.on_change()
end

local function clear_cuts()
  for g in pairs(Player.cut) do
    if Player.cut[g] then Player.feedback({ action = "cut", group = g }, 127) end
    Player.cut[g] = false
  end
end

-- states: device id -> state. done: called once everything has landed.
-- A new section or song brings every group cut back in (the cuts are a live gesture).
function Player.play(states, done)
  clear_cuts()
  local cue = { states = states, done = done, applied = {} }
  Player.cue, Player.pending = cue, {}
  local q = Player.quantize()

  local waiting = false
  for id, st in pairs(states) do
    local d = Player.devices[id]
    local want = st.pattern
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
    -- stopped: devices switch at once; let them reload their kit before the CCs
    clock.run(function()
      clock.sleep(0.15)
      for id, st in pairs(states) do Player.apply_device(id, st) end
      land(cue)
    end)
    return
  end

  -- mutes on the quantize grid (default: next bar), one tick early. A device's global
  -- mute survives its pattern switch; parameters wait for the switch only where the
  -- pattern changes (kit reload) — those devices get everything again on their echo.
  clock.run(function()
    if q > 0 then clock.sync(q, -LEAD) end
    if Player.cue ~= cue then return end
    for id, st in pairs(states) do
      Player.apply_mutes(id, st)
      if not Player.pending[id] then Player.apply_params(id, st) end
    end
    if not waiting then land(cue) end
  end)
  if not waiting then return end

  -- safety net: never wait forever for an echo
  clock.run(function()
    clock.sleep(clock.get_beat_sec() * ECHO_TIMEOUT_BEATS)
    if Player.cue == cue and next(Player.pending) then
      Player.log("no pattern echo, applying anyway")
      for id, st in pairs(states) do Player.apply_device(id, st) end
      land(cue)
    end
  end)
end

-- a device announced its switch: apply on the next beat (the switch itself)
function Player.on_echo(id, pc)
  local d = Player.devices[id]
  Player.pattern_now[id] = pc_to_pattern(d, pc)
  local cue = Player.cue
  if not (cue and Player.pending[id]) then Player.on_change() return end
  local st = cue.states[id]
  Player.pending[id] = nil
  clock.run(function()
    clock.sync(1, -LEAD)
    if Player.cue ~= cue then return end
    Player.apply_mutes(id, st)
    -- parameters after the switch, once the device has reloaded its kit
    clock.sleep(clock.get_beat_sec() * LEAD * 3)
    Player.apply_params(id, st)
    -- devices whose pattern does not change switch with the first echo
    for other, ost in pairs(cue.states) do
      if other ~= id and not Player.pending[other] and not cue.applied[other]
        and (not ost.pattern or ost.pattern == Player.pattern_now[other]) then
        Player.apply_device(other, ost)
        cue.applied[other] = true
      end
    end
    if not next(Player.pending) then land(cue) else Player.on_change() end
  end)
end

function Player.cancel()
  Player.cue, Player.pending, Player.armed = nil, {}, nil
  Player.on_change()
end

-- ---------- sections ----------

function Player.launch(i)
  Player.load_settings()          -- picks up changes made in the web editor
  Player.refresh()
  local song = Player.song
  if not song or not song.sections[i] then return end
  Player.transition = nil
  local states = {}
  for _, id in ipairs(song_devices(song)) do states[id] = Player.section_state(song, i, id) end
  Player.armed = i
  Player.play(states, function() Player.current, Player.armed = i, nil end)
end

-- ---------- transitions ----------

function Player.nature(tr)
  if tr.nature and tr.nature ~= "auto" then return tr.nature end
  return (tr.mix == "kick" or tr.mix == "drums") and "rhythmic" or "tonal"
end
local function not_rhythmic(tr) return Player.nature(tr) ~= "rhythmic" end

-- what a track plays (kick, snare, bass, arp…): set in the editor, or guessed from
-- its name then its mix group (same rules as the editor's prefill)
local ROLE_WORDS = {
  { "kick", { "kick", "%f[%w]bd%f[%W]", "bass ?drum" } },
  { "snare", { "snare", "clap", "%f[%w]sd%f[%W]", "%f[%w]rim" } },
  { "hat", { "hat", "%f[%w]hh%f[%W]" } },
  { "cymbal", { "ride", "crash", "cymbal", "%f[%w]cym" } },
  { "perc", { "perc", "%f[%w]tom", "conga", "bongo", "shaker", "tamb", "cowbell", "clave" } },
  { "bass", { "bass", "%f[%w]sub%f[%W]" } },
  { "arp", { "arp" } },
  { "chords", { "chord", "stab", "keys", "piano", "organ", "%f[%w]ep%f[%W]" } },
  { "pad", { "pad", "string", "drone" } },
  { "lead", { "lead", "melod", "pluck", "synth" } },
  { "vocal", { "vox", "vocal", "voice" } },
  { "fx", { "%f[%w]fx", "noise", "riser", "sweep", "atmo", "texture", "sample" } },
}
local ROLE_OF_MIX = { kick = "kick", bass = "bass", drums = "perc" }

function Player.role(tr)
  if tr.role and tr.role ~= "" then return tr.role end
  local n = (tr.name or ""):lower()
  for _, r in ipairs(ROLE_WORDS) do
    for _, pat in ipairs(r[2]) do
      if n:find(pat) then return r[1] end
    end
  end
  return ROLE_OF_MIX[tr.mix] or "other"
end

-- the layers a transition brings in, in this order
function Player.layer(tr)
  if Player.nature(tr) == "rhythmic" then return "rhythm" end
  if Player.role(tr) == "bass" or tr.mix == "bass" then return "bass" end
  return "instrument"
end

local function camelot(k)
  local n, l = tostring(k or ""):match("^(%d+)([AB])$")
  return tonumber(n), l
end

-- Camelot wheel: same key, one step round the wheel, or the relative key
function Player.harmonic(a, b)
  local na, la = camelot(a)
  local nb, lb = camelot(b)
  if not (na and nb) then return false end
  if la == lb then
    local d = math.abs(na - nb)
    return d == 0 or d == 1 or d == 11
  end
  return na == nb
end

function Player.bpm_ok(a, b)
  local tol = (Player.project and Player.project.bpm_tolerance) or 6
  a, b = tonumber(a), tonumber(b)
  return a and b and math.abs(b - a) / a * 100 <= tol
end

local function entry_index(song)
  for k, s in ipairs(song.sections) do if s.entry then return k end end
  return 1
end

-- A transition starts from whatever A plays now and brings song B in layer by
-- layer: rhythm, then bass, then the other instruments, one device per step.
-- * rhythmic plan (keys clash): first A's tonal parts are cut, only its beat plays;
-- * harmonic plan (keys match): A's tonal parts keep playing until their device
--   moves to B.
-- A device switches to B's pattern at its first layer; its other tracks of B stay
-- muted until their own layer. When a device switches, B only brings the parts
-- (roles) that were playing just before: no snare in A, no snare from B yet. The
-- parts A was not playing come in on a last step. When a part of B comes in, the
-- same part of A is muted on the devices still playing A (no double kick).
-- The rhythm layer starts on the device carrying B's kick.
Player.transition = nil

local function copy(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end

local function plan(A_live, B, e, harmonic)
  local sim = {}         -- device id -> { song, tracks, muted, pattern, b = true when on B }
  for id, st in pairs(A_live) do
    local m = copy(st.muted)
    for _, t in ipairs(st.tracks) do if Player.cut[t.mix] then m[t.id] = true end end   -- cuts hold
    sim[id] = { song = st.song, tracks = st.tracks, muted = m }
  end

  local B_devices = song_devices(B)
  local Bst = {}
  for _, id in ipairs(B_devices) do Bst[id] = Player.section_state(B, e, id) end
  local function b_on(id, t) return not Bst[id].muted[t.id] end

  local steps, dirty, switched = {}, {}, {}
  local function push(step)
    if not next(dirty) then return end
    step.states = {}
    for id in pairs(dirty) do
      local s = sim[id]
      step.states[id] = { song = s.song, tracks = s.tracks, muted = copy(s.muted),
                          params = switched[id] and Bst[id].params or {}, pattern = s.pattern }
    end
    steps[#steps + 1] = step
    dirty, switched = {}, {}
  end

  -- rhythmic plan: cut A's tonal parts first
  if not harmonic then
    for id, s in pairs(sim) do
      for _, t in ipairs(s.tracks) do
        if not_rhythmic(t) and not s.muted[t.id] then s.muted[t.id] = true; dirty[id] = true end
      end
    end
    push({ kind = "cut" })
  end

  -- the parts playing now
  local playing = {}
  for _, s in pairs(sim) do
    for _, t in ipairs(s.tracks) do if not s.muted[t.id] then playing[Player.role(t)] = true end end
  end

  -- turn B's tracks on, on one device; returns true if something new plays
  local function bring(id, pred)
    local s = sim[id]
    if not (s and s.b) then
      local muted = {}
      for _, t in ipairs(Bst[id].tracks) do muted[t.id] = true end
      s = { song = B, tracks = Bst[id].tracks, muted = muted, b = true,
            pattern = section_pattern(B, e, id) }
      sim[id] = s
      switched[id] = true
      local p = pred
      pred = function(t) return p(t) or playing[Player.role(t)] end   -- what played before comes along
    end
    local new_roles, any = {}, false
    for _, t in ipairs(s.tracks) do
      if b_on(id, t) and s.muted[t.id] and pred(t) then
        s.muted[t.id] = nil
        new_roles[Player.role(t)] = true
        any = true
      end
    end
    if not any and not switched[id] then return false end
    dirty[id] = true
    -- the same parts of A give way on the devices still playing A
    for other, os in pairs(sim) do
      if not os.b then
        for _, t in ipairs(os.tracks) do
          if new_roles[Player.role(t)] and not os.muted[t.id] then os.muted[t.id] = true; dirty[other] = true end
        end
      end
    end
    return any
  end

  local function count(id, pred)
    local n = 0
    for _, t in ipairs(Bst[id].tracks) do if b_on(id, t) and pred(t) then n = n + 1 end end
    return n
  end

  local LAYERS = {
    { name = "rhythm", pred = function(t) return Player.layer(t) == "rhythm" and playing[Player.role(t)] end,
      first = function(t) return Player.role(t) == "kick" end },
    { name = "bass", pred = function(t) return Player.layer(t) == "bass" end },
    { name = "instrument", pred = function(t) return Player.layer(t) == "instrument" end },
  }
  for _, L in ipairs(LAYERS) do
    local ids = {}
    for _, id in ipairs(B_devices) do if count(id, L.pred) > 0 then ids[#ids + 1] = id end end
    table.sort(ids, function(a, b)
      local ka = L.first and count(a, function(t) return L.pred(t) and L.first(t) end) or 0
      local kb = L.first and count(b, function(t) return L.pred(t) and L.first(t) end) or 0
      if (ka > 0) ~= (kb > 0) then return ka > 0 end
      local na, nb = count(a, L.pred), count(b, L.pred)
      if na ~= nb then return na > nb end
      return a < b
    end)
    for _, id in ipairs(ids) do
      if bring(id, L.pred) then push({ kind = "layer", layer = L.name, device = id })
      else dirty, switched = {}, {} end
    end
  end

  -- last step: the parts A was not playing, the devices B does not use go quiet,
  -- and B's entry section in full (with its settings)
  local extras = false
  for _, id in ipairs(B_devices) do
    if bring(id, function() return true end) then extras = true end
  end
  for id, s in pairs(sim) do
    if not s.b then
      for _, t in ipairs(s.tracks) do
        if not s.muted[t.id] then s.muted[t.id] = true; dirty[id] = true end
      end
    end
  end
  push({ kind = extras and "extras" or "end" })

  -- the entry section's settings land with the last step on every device of B
  local last = steps[#steps]
  if last then
    for _, id in ipairs(B_devices) do
      local s = sim[id]
      last.states[id] = { song = B, tracks = s.tracks, muted = copy(s.muted),
                          params = Bst[id].params, pattern = s.pattern }
    end
  end
  return steps
end

function Player.start_transition(B)
  Player.refresh()
  local A = Player.song
  local e = entry_index(B)
  local harmonic = A and Player.harmonic(A.camelot, B.camelot) or false
  local options = {}
  if harmonic then options[#options + 1] = { kind = "harmonic", steps = plan(Player.live, B, e, true) } end
  options[#options + 1] = { kind = "rhythmic", steps = plan(Player.live, B, e, false) }
  Player.transition = { from = A, to = B, entry = e, harmonic = harmonic, options = options, option = 1, step = 0 }
end

-- E3 before the first step: force the rhythmic plan between compatible keys
function Player.transition_option(d)
  local tr = Player.transition
  if not tr or tr.step > 0 then return end
  tr.option = util.clamp(tr.option + d, 1, #tr.options)
  Player.on_change()
end

-- play the next step of the chosen plan
function Player.next_move()
  Player.load_settings()
  local tr = Player.transition
  if not tr or Player.cue then return end
  local opt = tr.options[tr.option]
  if tr.step >= #opt.steps then return end
  tr.step = tr.step + 1
  local last = tr.step == #opt.steps
  Player.play(opt.steps[tr.step].states, function()
    if last then
      Player.song, Player.current, Player.transition = tr.to, tr.entry, nil
      Player.on_transition_end(tr.entry)
    end
  end)
end

function Player.abort_transition()
  Player.transition = nil
  Player.cancel()
end

return Player
