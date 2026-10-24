-- liveset player: sends pattern changes, mutes and parameter snapshots so they land
-- when each device actually switches pattern. Device behaviour comes from
-- devices.json profiles; nothing here is specific to one brand.

local json = include("liveset_manager/lib/json")

local Player = {}

local DATA = _path.data .. "liveset/"
local ECHO_TIMEOUT_BEATS = 16    -- give up waiting for an echo after 4 bars
Player.no_echo = {}              -- device id -> true: it did not echo last time, do not wait for it

Player.devices = {}      -- id -> profile (+ .midi, .port)
Player.order = {}
Player.project = nil
Player.song = nil
Player.current = nil     -- index of the playing section
Player.armed = nil       -- index of the section waiting to start
Player.pending = {}      -- device id -> true while waiting for its echo
Player.pattern_now = {} -- device id -> pattern name currently playing
Player.running = false
-- mix groups: each Liveset has its own (mix_groups: { id, name, color }), up to 8; a
-- Liveset without them has these four. Tracks name their group by id.
Player.MAX_GROUPS = 8
Player.DEFAULT_GROUPS = { { id = "kick" }, { id = "bass" }, { id = "drums" }, { id = "instrument" } }
Player.cut = {}          -- group id -> true while the group is cut
Player.controls = {}     -- "port name|ch|cc" (or "|n<note>") -> { action = "cut", group = 1 }
-- everything a controller button (or knob, for macro slots) can be learned for
Player.SLOTS = 16
Player.ACTIONS = {
  { action = "section", dir = -1 }, { action = "section", dir = 1 },
}
-- a controller cuts a group by its place in the Liveset's list (controls serve every Liveset)
for k = 1, Player.MAX_GROUPS do Player.ACTIONS[#Player.ACTIONS + 1] = { action = "cut", group = k } end
Player.ACTIONS[#Player.ACTIONS + 1] = { action = "temp" }
for k = 1, Player.SLOTS do Player.ACTIONS[#Player.ACTIONS + 1] = { action = "macro", slot = k } end
Player.ACTIONS[#Player.ACTIONS + 1] = { action = "snap_store" }
for k = 1, 16 do Player.ACTIONS[#Player.ACTIONS + 1] = { action = "snap", pad = k } end

function Player.groups()
  local g = Player.project and Player.project.mix_groups
  return (type(g) == "table" and #g > 0) and g or Player.DEFAULT_GROUPS
end
-- the group at a place in the list, and the place of a group
function Player.group_at(k) local g = Player.groups()[k] return g and g.id end
function Player.group_index(id)
  for k, g in ipairs(Player.groups()) do if g.id == id then return k end end
end
-- controls learned before groups could be made name the four groups; they are 1 to 4
local LEGACY_GROUP = { kick = 1, bass = 2, drums = 3, instrument = 4 }
Player.learning = nil    -- action waiting for a control to be moved
Player.known = {}        -- "device|channel|cc" -> last value sent to or received from a device
Player.slots = {}        -- slot -> macro, for the section playing (project slots, overridden by the section)
Player.macro_value = {}  -- macro id -> last value (0-127)
Player.temp = nil        -- TEMP on: { saved = { key -> value to come back to }, macros = {}, count }
Player.buildup = nil     -- build-up running: { section, start, stop_at, phase = "ramp" | "stop", ... }
Player.hold = false      -- true while a build-up holds the devices stopped
Player.controllers = {}  -- connected controller ports: vport -> name
Player.controller_midi = {} -- vport -> midi connection (to teach a controller)
-- teach mode, channel 16: sections and cuts CC 102-107, TEMP 108, macro slots CC 70-85,
-- snapshot pads CC 86-101, snapshot store 109 (CC 120-127 are channel mode messages: never used)
Player.TEACH_CH, Player.TEACH_CC, Player.TEACH_MACRO_CC = 16, 102, 70
Player.TEACH_SNAP_CC, Player.TEACH_STORE_CC = 86, 109
Player.mute_quantize = 4   -- beats: mutes land on the next bar (1 = beat, 0 = at once)
local LEAD = 1 / 24        -- send one clock tick early so a note on the beat is already muted

-- wait for a beat of the grid (a multiple of 4 when it is a bar), one tick early
local function wait_until(beat)
  while clock.get_beats() < beat - 0.75 do clock.sync(1 / 4) end
  clock.sync(1, -LEAD)
end
Player.on_change = function() end
Player.on_launch = function(i) end   -- the screen follows sections launched from a controller
Player.on_transition_end = function(i) end   -- back to the sections, on the one we arrived at
Player.log = function(msg) print("liveset: " .. msg) end

-- ---------- loading ----------

function Player.load_settings()
  local s = json.read(DATA .. "settings.json") or {}
  Player.mute_quantize = tonumber(s.mute_quantize) or 4
  Player.controls = s.controls or {}
  for _, a in pairs(Player.controls) do
    if a.action == "cut" and LEGACY_GROUP[a.group] then a.group = LEGACY_GROUP[a.group] end
  end
  Player.snap.mode = s.snap_mode or Player.snap.mode
  Player.snap.bars = tonumber(s.snap_bars) or Player.snap.bars
  Player.snap.curve = s.snap_curve or Player.snap.curve
  if s.snap_mutes ~= nil then Player.snap.mutes = s.snap_mutes and true or false end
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

-- The setup's wiring (DIN cables between devices): the devices the master's clock
-- reaches by DIN. A THRU passes on what its device receives; an OUT passes it on only
-- from a device that echoes its input (soft thru). These get no clock relayed by USB.
local function din_clocked(entry)
  local master
  for _, u in ipairs(entry.devices) do if u.clock == "master" then master = u.id end end
  local reached = {}
  if not master or not entry.cables then return reached end
  local soft = {}
  for _, e in ipairs(entry.extras or {}) do soft[e.id] = e.soft_thru == true end
  for _, u in ipairs(entry.devices) do
    soft[u.id] = Player.library[u.id] and Player.library[u.id].soft_thru == true
  end
  local function passes(k)   -- the cable carries what reached its source
    return k.port == "thru" or soft[k.from]
  end
  local changed = true
  while changed do
    changed = false
    for _, k in ipairs(entry.cables) do
      if not reached[k.to] and k.to ~= master
          and ((k.from == master and k.port == "out") or (reached[k.from] and passes(k))) then
        reached[k.to], changed = true, true
      end
    end
  end
  return reached
end

local function category_devices(category)
  local c = json.read(DATA .. "categories.json") or {}
  local entry = category and c.categories and c.categories[category]
  local out = {}
  if entry and entry.devices then
    local din = din_clocked(entry)
    for _, u in ipairs(entry.devices) do
      if Player.library[u.id] then
        out[#out + 1] = { id = u.id, clock = u.clock, usb = u.usb ~= false, din_clock = din[u.id] == true }
      end
    end
  else
    for _, id in ipairs(Player.library_order) do
      out[#out + 1] = { id = id, clock = Player.library[id].clock, usb = true, din_clock = false }
    end
  end
  return out
end

-- use the devices of a category; true when the set, a clock role or a profile changed
-- (the caller then reconnects)
function Player.use_category(category, force)
  local want = category_devices(category)
  local sig = { Player.library_text or "" }
  for _, u in ipairs(want) do
    sig[#sig + 1] = u.id .. ":" .. tostring(u.clock) .. ":" .. tostring(u.usb) .. ":" .. tostring(u.din_clock)
  end
  sig = table.concat(sig, ",")
  Player.category = category
  if not force and sig == Player.devices_sig then return false end
  Player.devices_sig = sig
  for _, d in pairs(Player.devices) do d.midi = nil end
  Player.devices, Player.order = {}, {}
  for _, u in ipairs(want) do
    local d = {}
    for k, v in pairs(Player.library[u.id]) do d[k] = v end
    d.id = u.id
    d.clock = u.clock or "none"
    d.usb, d.din_clock = u.usb, u.din_clock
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
  Player.cut = {}          -- another Liveset, other groups
  Player.resolve_slots()
  Player.load_snaps()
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
  Player.resolve_slots()
  Player.on_change()
end

function Player.quantize()
  local q = Player.song and tonumber(Player.song.mute_quantize)
  return q or Player.mute_quantize
end

function Player.select_song(i)
  Player.abort_buildup()
  Player.song = Player.project and Player.project.songs[i] or nil
  Player.current, Player.armed, Player.pending = nil, nil, {}
  Player.snap_last, Player.morph, Player.snap_storing = nil, nil, false
  Player.resolve_slots()
  Player.feedback_snaps()
end

-- ---------- MIDI ----------

local function relay_targets(master_id)
  local out = {}
  for _, id in ipairs(Player.order) do
    local d = Player.devices[id]
    if id ~= master_id and d.clock == "follower" and d.midi and not d.din_clock then table.insert(out, d.midi) end
  end
  return out
end

local RELAY = { clock = true, start = true, stop = true, continue = true }

function Player.connect()
  local master
  -- one device per port: a second one on the same port (a device chained behind another
  -- by DIN) would take over the first one's echo, share its channels, and as a follower
  -- get the clock relayed back to the master's port. It stays unconnected.
  local owner = {}   -- port -> device id
  for _, id in ipairs(Player.order) do
    local d = Player.devices[id]
    d.midi, d.port, d.port_taken_by = nil, nil, nil
    for i = 1, d.usb and 16 or 0 do   -- a device wired by DIN only has no port
      local name = midi.vports[i].name or ""
      if d.port_match and midi.vports[i].connected and name:find(d.port_match, 1, true) then
        if owner[i] then
          d.port_taken_by = d.port_taken_by or owner[i]
        else
          d.port = i
          d.midi = midi.connect(i)
          owner[i] = id
          break
        end
      end
    end
    if d.port then
      Player.log(id .. " on port " .. d.port)
      if d.clock == "master" then master = id end
      params:set("clock_midi_out_" .. d.port, 0)
    elseif not d.usb then
      Player.log(id .. " not on USB")
    elseif d.port_taken_by then
      Player.log(id .. " not connected: its port is " .. d.port_taken_by .. "'s")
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
        elseif msg.type == "cc" then
          Player.on_device_cc(id, msg.ch, msg.cc, msg.val)   -- a knob turned on the device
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
  Player.feedback_snaps()

  -- the desktop app relays the clock itself, closer to the MIDI driver (on norns the
  -- master's event handler above does it): tell it who relays to whom
  if Player.on_relay then
    local followers = {}
    for _, id in ipairs(Player.order) do
      local d = Player.devices[id]
      if id ~= master and d.clock == "follower" and d.port and not d.din_clock then followers[#followers + 1] = d.port end
    end
    Player.on_relay(master and Player.devices[master].port, followers)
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

-- every value sent is remembered: TEMP brings a parameter back to it
local function send_cc(d, channel, cc, value)
  if d.midi and channel and cc then
    d.midi:cc(cc, value, channel)
    Player.known[d.id .. "|" .. channel .. "|" .. cc] = value
  end
end

local function track_channel(d, track)
  if d.addressing == "channel_per_track" then return track end
  return d.channel
end

-- A device "state": the tracks it carries (from whichever song it plays), which
-- of them are muted, and the parameter snapshot. During a transition two devices
-- can carry two different songs.

-- A device outside the project's category plays no part in the live: its tracks stay
-- in the songs (the device may come back), but no section, transition, cut, macro or
-- build-up sees them.
local function device_tracks(song, id)
  local out = {}
  if not Player.devices[id] then return out end
  for _, tr in ipairs(song.tracks) do if tr.device == id then out[#out + 1] = tr end end
  return out
end

-- devices a song uses: those carrying its tracks, and those given a pattern only
-- (Player.order holds the category's devices only)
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
  return a.action == b.action and a.group == b.group and a.dir == b.dir and a.slot == b.slot and a.pad == b.pad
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
  for k = 1, Player.MAX_GROUPS do
    local id = Player.group_at(k)
    Player.feedback({ action = "cut", group = k }, (id and not Player.cut[id]) and 127 or 0)
  end
end

-- group cuts: a cut group is muted on every device, on top of the section's mutes.
-- Levels are never touched: the mix stays the one made on the devices.
function Player.set_cut(group, on)
  Player.cut[group] = on and true or false
  local k = Player.group_index(group)
  if k then Player.feedback({ action = "cut", group = k }, on and 0 or 127) end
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
function Player.teach_cc(action)
  if action.action == "macro" then return Player.TEACH_MACRO_CC + action.slot - 1 end
  if action.action == "snap" then return Player.TEACH_SNAP_CC + action.pad - 1 end
  if action.action == "snap_store" then return Player.TEACH_STORE_CC end
  -- the CCs taught before groups could be made stay: sections 102-103, groups 1-4
  -- 104-107, TEMP 108; groups 5-8 come after the snapshot store (109): 110-113
  if action.action == "section" then return Player.TEACH_CC + (action.dir > 0 and 1 or 0) end
  if action.action == "temp" then return Player.TEACH_CC + 6 end
  if action.action == "cut" then return action.group <= 4 and Player.TEACH_CC + 1 + action.group or Player.TEACH_STORE_CC + action.group - 4 end
end

function Player.teach(action)
  local cc = Player.teach_cc(action)
  if not cc then return end
  for k, a in pairs(Player.controls) do if same_action(a, action) then Player.controls[k] = nil end end
  for i, m in pairs(Player.controller_midi) do
    m:cc(cc, 127, Player.TEACH_CH)
    m:cc(cc, 0, Player.TEACH_CH)
    Player.controls[Player.controllers[i] .. "|" .. Player.TEACH_CH .. "|" .. cc] = action
  end
  Player.learning = nil
  Player.save_setting("controls", Player.controls)
  if action.action == "cut" then Player.feedback(action, Player.cut[Player.group_at(action.group)] and 0 or 127) end
  if action.action == "temp" then Player.feedback(action, Player.temp and 127 or 0) end
  if action.action == "snap" or action.action == "snap_store" then Player.feedback_snaps() end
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
    Player.feedback_slots()
    Player.feedback_snaps()
  end
  if a.action == "snap" then
    -- a pad: recalls its snapshot, or stores into it when the store button was pressed
    if val > 0 then
      Player.snap_press(a.pad)
    end
    return
  end
  if a.action == "macro" then
    local m = Player.slots[a.slot]
    if m and not note then Player.set_macro(m, val) Player.on_change() end
    return
  end
  if a.action == "cut" then
    -- CC: high = plays, low = cut, so a lit latching button means the group plays
    -- (a momentary button cuts while released, an encoder cuts below half-way).
    -- Note: each press toggles.
    local g = Player.group_at(a.group)   -- this Liveset may have fewer groups
    if not g then return end
    if note then
      if val > 0 then Player.set_cut(g, not Player.cut[g]) end
    else
      local on = val < 64
      if on ~= (Player.cut[g] or false) then Player.set_cut(g, on) end
    end
  elseif a.action == "section" or a.action == "temp" or a.action == "snap_store" then
    -- a latching button sends high then low on alternate presses: both are presses;
    -- a momentary one sends low on release, right after its high: not a press
    local press = a.action == "section" and function() Player.step_section(a.dir) end
      or a.action == "temp" and Player.toggle_temp or Player.toggle_snap_store
    local now = util.time()
    if val > 0 then
      last_press[key] = now
      press()
    elseif not note and now - (last_press[key] or 0) > 0.35 then
      press()
    end
  end
end


-- ---------- macros ----------
-- A macro moves several parameters at once, each between its own min and max. Macros
-- are defined for the project, a song or a section; 16 slots say which macro each knob
-- of the controller moves. A song overrides the project's slots it sets, a section the
-- song's ("" = the slot is empty there).

local function param_cc(d, param)
  local raw = tostring(param or ""):match("^cc(%d+)$")
  if raw then return tonumber(raw) end
  return d.params and d.params[param]
end

-- a macro by id: the section's own first, then the song's, then the project's
function Player.find_macro(song, i, id)
  local sec = song and i and song.sections[i]
  for _, m in ipairs(sec and sec.macros or {}) do if m.id == id then return m end end
  for _, m in ipairs(song and song.macros or {}) do if m.id == id then return m end end
  for _, m in ipairs(Player.project and Player.project.macros or {}) do if m.id == id then return m end end
end

function Player.slots_of(song, i)
  local P, out = Player.project, {}
  local sec = song and i and song.sections[i]
  for k = 1, Player.SLOTS do
    local id = P and P.slots and P.slots[tostring(k)]
    local o = song and song.slots and song.slots[tostring(k)]
    if o ~= nil then id = o end
    o = sec and sec.slots and sec.slots[tostring(k)]
    if o ~= nil then id = o end
    out[k] = (id and id ~= "") and Player.find_macro(song, i, id) or nil
  end
  return out
end

-- "section", "song" or "project": where the slot's macro is defined
function Player.slot_scope(k)
  local m = Player.slots[k]
  local sec = Player.song and Player.current and Player.song.sections[Player.current]
  for _, sm in ipairs(sec and sec.macros or {}) do if sm == m then return "section" end end
  for _, sm in ipairs(Player.song and Player.song.macros or {}) do if sm == m then return "song" end end
  return "project"
end

-- motorised knobs and LED rings follow the macros of the section
function Player.feedback_slots()
  for k = 1, Player.SLOTS do
    local m = Player.slots[k]
    local v = m and Player.macro_value[m.id]
    if v then Player.feedback({ action = "macro", slot = k }, v) end
  end
end

function Player.resolve_slots()
  Player.slots = Player.slots_of(Player.song, Player.current)
  Player.feedback_slots()
end

-- Captures: TEMP and a build-up playing each keep, for every parameter that moves while
-- they are on, the value it had just before; they give them all back at once.
Player.captures = {}   -- capture -> true

local function new_capture()
  local C = { saved = {}, macros = {}, count = 0 }
  Player.captures[C] = true
  return C
end

local function remember(key, id, ch, cc, val)
  for C in pairs(Player.captures) do
    if not C.saved[key] then
      C.saved[key] = { id = id, ch = ch, cc = cc, val = val, exact = val ~= nil }
      C.count = C.count + 1
    end
  end
end

-- sends back what a capture kept (and ends it at once: nothing moved from now on is
-- kept); on_grid: on the mutes' grid when the devices play
local function give_back(C, on_grid)
  Player.captures[C] = nil
  local function send()
    for _, s in pairs(C.saved) do
      local d = Player.devices[s.id]
      if d and s.val then send_cc(d, s.ch, s.cc, s.val) end
    end
    for id, v in pairs(C.macros) do Player.macro_value[id] = v or nil end
    Player.feedback_slots()
    Player.on_change()
  end
  local q = Player.quantize()
  if on_grid and Player.running and q > 0 then
    clock.run(function() clock.sync(q, -LEAD) send() end)
  else
    send()
  end
end

function Player.set_macro(m, v)
  v = util.clamp(math.floor(v + 0.5), 0, 127)
  for C in pairs(Player.captures) do
    if C.macros[m.id] == nil then C.macros[m.id] = Player.macro_value[m.id] or false end
  end
  Player.macro_value[m.id] = v
  for _, tg in ipairs(m.targets or {}) do
    local d = Player.devices[tg.device]
    local cc = d and param_cc(d, tg.param)
    if cc and d.midi then
      local ch = track_channel(d, tonumber(tg.track) or 1)
      local key = d.id .. "|" .. ch .. "|" .. cc
      remember(key, d.id, ch, cc, Player.known[key])
      local lo, hi = tonumber(tg.min) or 0, tonumber(tg.max) or 127
      send_cc(d, ch, cc, math.floor(lo + (hi - lo) * v / 127 + 0.5))
    end
  end
end

-- E3 on the MACROS page
function Player.nudge_slot(k, delta)
  local m = Player.slots[k]
  if not m then return end
  Player.set_macro(m, (Player.macro_value[m.id] or 64) + delta)
  Player.feedback({ action = "macro", slot = k }, Player.macro_value[m.id])
  Player.on_change()
end

-- ---------- TEMP ----------
-- TEMP on: the first move of every parameter (and every mute) is caught, with the value
-- it had just before. TEMP off: everything touched goes back to that value, on the grid.
-- The value before is known when norns sent it (section settings, macros, build-ups)
-- or saw it move earlier. Otherwise the first value seen is already one turn step
-- away: the step is guessed from the next value (same speed, other way round).

function Player.on_device_cc(id, ch, cc, val)
  local d = Player.devices[id]
  local key = id .. "|" .. ch .. "|" .. cc
  local before = Player.known[key]
  if d.mute and d.mute.mode == "cc" and cc == d.mute.cc then
    -- a track muted or brought back on the device: no step to guess, it was the other way
    if before == nil then before = (val == d.mute.unmuted) and d.mute.muted or d.mute.unmuted end
    for C in pairs(Player.captures) do
      if not C.saved[key] then
        C.saved[key] = { id = id, ch = ch, cc = cc, val = before, exact = true, mute = true }
        C.count = C.count + 1
        Player.on_change()
      end
    end
    Player.known[key] = val
    return
  end
  for C in pairs(Player.captures) do
    local s = C.saved[key]
    if not s then
      -- exact when known; otherwise the first value seen, until the next one tells the step
      C.saved[key] = { id = id, ch = ch, cc = cc, val = before or val, exact = before ~= nil,
                       first = before == nil and val or nil }
      C.count = C.count + 1
      Player.on_change()
    elseif s.first and val ~= s.first then
      s.val = util.clamp(s.first - (val - s.first), 0, 127)
      s.first = nil
    end
  end
  Player.known[key] = val
end

-- a device reloaded its kit: what was known of it no longer holds, and TEMP has
-- nothing left to bring back on it
function Player.forget(id)
  local prefix, d = id .. "|", Player.devices[id]
  -- its global mutes survive the switch: those are still known, and still kept
  local mute = d and d.mute and d.mute.mode == "cc" and ("|" .. d.mute.cc)
  local function gone(k) return k:sub(1, #prefix) == prefix and not (mute and k:sub(-#mute) == mute) end
  for k in pairs(Player.known) do if gone(k) then Player.known[k] = nil end end
  for C in pairs(Player.captures) do
    for k in pairs(C.saved) do if gone(k) then C.saved[k] = nil C.count = C.count - 1 end end
  end
end

function Player.toggle_temp()
  if not Player.temp then
    Player.temp = new_capture()
  else
    local T = Player.temp
    Player.temp = nil
    give_back(T, true)
  end
  Player.feedback({ action = "temp" }, Player.temp and 127 or 0)
  Player.on_change()
end

-- ---------- build-ups ----------
-- A build-up is a section that, once it plays, moves parameters (macros or single
-- CCs) from one value to another over 4 to 32 bars, then drops into its target
-- section. With a stop, the devices stop at the end of the ramp: norns counts the
-- silence on its own clock (the clock master is stopped too), sets the drop while
-- everything is silent, then starts the master again: the drop lands on its first step.

local CURVES = {
  linear = function(x) return x end,
  ["in"] = function(x) return x * x end,             -- slow start, fast end
  out = function(x) return 1 - (1 - x) * (1 - x) end,  -- fast start
}

local function lane_send(song, i, lane, v)
  if lane.macro then
    local m = Player.find_macro(song, i, lane.macro)
    if m then
      Player.set_macro(m, v)
      for k, sm in pairs(Player.slots) do if sm == m then Player.feedback({ action = "macro", slot = k }, v) end end
    end
    return
  end
  local d = Player.devices[lane.device]
  local cc = d and param_cc(d, lane.param)
  if cc then send_cc(d, track_channel(d, tonumber(lane.track) or 1), cc, util.clamp(math.floor(v + 0.5), 0, 127)) end
end

local function master_device()
  for _, id in ipairs(Player.order) do
    local d = Player.devices[id]
    if d.clock == "master" and d.midi then return d end
  end
end

local function section_by_id(song, id)
  for k, s in ipairs(song.sections) do if s.id == id then return k end end
end

-- what a ramp moves and norns has neither sent nor seen goes back to the ramp's start
local function seed_capture(C, song, i, lanes)
  local function seed(d, track, cc, v)
    local ch = track_channel(d, tonumber(track) or 1)
    local key = d.id .. "|" .. ch .. "|" .. cc
    if not C.saved[key] then
      C.saved[key] = { id = d.id, ch = ch, cc = cc, val = Player.known[key] or util.clamp(math.floor(v + 0.5), 0, 127),
                       exact = Player.known[key] ~= nil }
      C.count = C.count + 1
    end
  end
  for _, lane in ipairs(lanes) do
    local from = tonumber(lane.from) or 0
    if lane.macro then
      local m = Player.find_macro(song, i, lane.macro)
      if m then
        if C.macros[m.id] == nil then C.macros[m.id] = Player.macro_value[m.id] or from end
        for _, tg in ipairs(m.targets or {}) do
          local d = Player.devices[tg.device]
          local cc = d and param_cc(d, tg.param)
          local lo, hi = tonumber(tg.min) or 0, tonumber(tg.max) or 127
          if cc then seed(d, tg.track, cc, lo + (hi - lo) * from / 127) end
        end
      end
    else
      local d = Player.devices[lane.device]
      local cc = d and param_cc(d, lane.param)
      if cc then seed(d, lane.track, cc, from) end
    end
  end
end

function Player.start_buildup(i)
  local song = Player.song
  local b = song and song.sections[i].buildup
  if not b then return end
  if not Player.running then Player.log("build-up: devices stopped, nothing to ramp") return end
  local bars = tonumber(b.bars) or 8
  local start = math.floor(clock.get_beats() / 4 + 0.5) * 4   -- it landed on a bar
  local B = { section = i, song = song, start = start, stop_at = start + bars * 4, bars = bars,
              stop_bars = tonumber(b.stop) or 0, phase = "ramp", capture = new_capture() }
  Player.buildup = B
  local lanes = b.lanes or {}
  local target = b.target and section_by_id(song, b.target)
  seed_capture(B.capture, song, i, lanes)
  -- the drop: everything the build-up moved (its ramps, and knobs turned meanwhile) goes
  -- back to the value it had before; the drop's own settings come right after
  local function reset()
    if not Player.captures[B.capture] then return end
    if b.reset == false then Player.captures[B.capture] = nil else give_back(B.capture) end
  end

  -- the ramp
  clock.run(function()
    local last = {}
    while Player.buildup == B and B.phase == "ramp" do
      -- reaches its end value on the last step, 1/8 beat before the drop
      local x = util.clamp((clock.get_beats() - start) / (bars * 4 - 1 / 8), 0, 1)
      for k, lane in ipairs(lanes) do
        local from, to = tonumber(lane.from) or 0, tonumber(lane.to) or 127
        local v = math.floor(from + (to - from) * (CURVES[lane.curve] or CURVES.linear)(x) + 0.5)
        if v ~= last[k] then last[k] = v lane_send(song, i, lane, v) end
      end
      if x >= 1 then break end
      clock.sync(1 / 8)
    end
  end)

  -- the end: drop (its patterns are sent on the 2nd beat of the last bar, so a device
  -- switching every bar switches on it), or stop, then drop after the silence
  clock.run(function()
    if B.stop_bars == 0 then
      wait_until(B.stop_at - 3)
      if Player.buildup ~= B then return end
      if not target then
        wait_until(B.stop_at)
        if Player.buildup == B then Player.buildup = nil reset() Player.on_change() end
        return
      end
      Player.launch(target, { buildup = true, at = B.stop_at, before = function()
        if Player.buildup == B then Player.buildup = nil end
        reset()
      end })
      return
    end
    wait_until(B.stop_at)
    if Player.buildup ~= B then return end
    local spb = clock.get_beat_sec()             -- the tempo, before the clock stops
    local m = master_device()
    B.phase, B.pause, B.paused_at = "stop", B.stop_bars * 4 * spb, util.time()
    Player.hold, Player.running = true, false
    if m then m.midi:stop() end
    Player.on_change()
    -- during the silence: settle the drop (stopped devices switch at once)
    clock.sleep(0.05)
    reset()
    if target then Player.launch(target, { buildup = true }) end
    -- norns's own clock counts the silence (the MIDI clock is stopped)
    while Player.buildup == B and util.time() - B.paused_at < B.pause + LEAD * spb do
      clock.sleep(0.05)
      Player.on_change()
    end
    if Player.buildup == B then Player.resume() end
  end)
  Player.on_change()
end

-- start the devices again after a build-up's stop
function Player.resume()
  local B = Player.buildup
  Player.buildup, Player.hold = nil, false
  if B then Player.captures[B.capture] = nil end
  if B and B.phase == "stop" then
    local m = master_device()
    if m then m.midi:start() end
  end
  Player.on_change()
end

-- K2, another section, another song: the build-up stops where it is (after a stop,
-- the devices start again at once)
function Player.abort_buildup()
  local B = Player.buildup
  if not B then return end
  Player.captures[B.capture] = nil
  if B.phase == "stop" then Player.resume() else Player.buildup = nil end
  Player.on_change()
end

-- bars done, bars in all (ramp or stop), for the screen
function Player.buildup_progress()
  local B = Player.buildup
  if not B then return end
  if B.phase == "stop" then
    return "stop", math.min(B.stop_bars, math.floor((util.time() - B.paused_at) / B.pause * B.stop_bars) + 1), B.stop_bars
  end
  return "ramp", util.clamp(math.floor((clock.get_beats() - B.start) / 4) + 1, 1, B.bars), B.bars
end

-- ---------- snapshots ----------
-- 16 pads per song. A snapshot keeps every value known at that moment on the setup's
-- devices (sent by the player or seen coming back: the devices never tell their state),
-- the macros' values and, when asked, the mutes. Recalled at once, on the mutes' grid,
-- or morphed over 1 to 16 bars along a curve (mutes then land on the grid, never
-- morphed). A parameter turned by hand during a morph is left to the hand.
-- Kept next to the Liveset: <setup>/<Liveset>.snap (written by the player only).
Player.SNAP_PADS = 16
Player.snap = { mode = "grid", bars = 4, curve = "linear", mutes = false }   -- settings.json
Player.SNAP_BARS = { 1, 2, 3, 4, 6, 8, 12, 16 }
Player.snapdata = { songs = {} }
Player.snap_storing = false   -- the next pad pressed stores instead of recalling
Player.snap_last = nil        -- pad last recalled or stored, in this song
Player.morph = nil            -- morph running: { pad, start, beats, ... }

local function snap_path()
  return Player.key and (DATA .. Player.key.category .. "/" .. Player.key.name .. ".snap")
end

function Player.load_snaps()
  local p = snap_path()
  Player.snapdata = (p and json.read(p)) or { songs = {} }
  Player.snapdata.songs = Player.snapdata.songs or {}
  Player.snap_last, Player.morph, Player.snap_storing = nil, nil, false
end

local function save_snaps()
  local p = snap_path()
  if p then Player.snapdata.version = 1 json.write(p, Player.snapdata) end
end

-- the pads of the song selected (nil without a song)
function Player.snaps()
  local song = Player.song
  if not song then return nil end
  local b = Player.snapdata.songs[song.id]
  if not b then b = {} Player.snapdata.songs[song.id] = b end
  return b
end

function Player.snap_at(k)
  k = math.floor(tonumber(k) or 0)   -- 1, not 1.0: the pad's key is "1"
  local b = Player.snaps()
  return b and b[tostring(k)] or nil
end

local function mute_key(key)
  local id, cc = key:match("^(.-)|%d+|(%d+)$")
  local d = id and Player.devices[id]
  return d and d.mute and d.mute.mode == "cc" and tonumber(cc) == d.mute.cc
end

-- pads light: bright = last recalled or stored, dim = stored, off = empty; the store
-- button while it waits for a pad
function Player.feedback_snaps()
  for k = 1, Player.SNAP_PADS do
    local v = (k == Player.snap_last) and 127 or (Player.snap_at(k) and 40 or 0)
    Player.feedback({ action = "snap", pad = k }, v)
  end
  Player.feedback({ action = "snap_store" }, Player.snap_storing and 127 or 0)
end

function Player.snap_store(k)
  k = math.floor(tonumber(k) or 0)
  local b = Player.snaps()
  if not b then return end
  local values, n = {}, 0
  for key, v in pairs(Player.known) do
    local id = key:match("^(.-)|")
    if Player.devices[id] and (Player.snap.mutes or not mute_key(key)) then values[key] = v n = n + 1 end
  end
  local macros = {}
  for id, v in pairs(Player.macro_value) do macros[id] = v end
  b[tostring(k)] = { values = values, macros = macros, mutes = Player.snap.mutes and true or false, count = n }
  save_snaps()
  Player.snap_storing, Player.snap_last = false, k
  Player.feedback_snaps()
  Player.on_change()
end

function Player.snap_clear(k)
  k = math.floor(tonumber(k) or 0)
  local b = Player.snaps()
  if not (b and b[tostring(k)]) then return end
  b[tostring(k)] = nil
  if Player.snap_last == k then Player.snap_last = nil end
  save_snaps()
  Player.feedback_snaps()
  Player.on_change()
end

-- a pad pressed: an empty one stores what is known now, a stored one recalls; after
-- Store, any pad stores (it replaces what it held)
function Player.snap_press(k)
  if Player.snap_storing or not Player.snap_at(k) then Player.snap_store(k) else Player.snap_recall(k) end
end

function Player.toggle_snap_store()
  Player.snap_storing = not Player.snap_storing
  Player.feedback_snaps()
  Player.on_change()
end

-- one value of a snapshot: TEMP and build-ups catch it like any other move; a mute
-- also changes the section's state (a cut group stays cut)
local function snap_send(key, v)
  local id, ch, cc = key:match("^(.-)|(%d+)|(%d+)$")
  local d = id and Player.devices[id]
  if not d then return end
  ch, cc = tonumber(ch), tonumber(cc)
  if mute_key(key) then
    local st = Player.live[id]
    for _, tr in ipairs(st and st.tracks or {}) do
      if track_channel(d, tr.track) == ch then
        st.muted[tr.id] = v ~= d.mute.unmuted or nil
        if Player.cut[tr.mix] then v = d.mute.muted end
      end
    end
    for C in pairs(Player.captures) do
      if not C.saved[key] then
        C.saved[key] = { id = id, ch = ch, cc = cc, val = Player.known[key], exact = Player.known[key] ~= nil, mute = true }
        C.count = C.count + 1
      end
    end
  else
    remember(key, id, ch, cc, Player.known[key])
  end
  send_cc(d, ch, cc, v)
end

local function snap_macros(macros)
  for id, v in pairs(macros or {}) do
    for C in pairs(Player.captures) do
      if C.macros[id] == nil then C.macros[id] = Player.macro_value[id] or false end
    end
    Player.macro_value[id] = v
  end
  Player.feedback_slots()
end

function Player.snap_recall(k)
  k = math.floor(tonumber(k) or 0)
  local snap = Player.snap_at(k)
  if not snap then return end
  Player.morph = nil                         -- a morph running stops where it is
  Player.snap_last = k
  Player.feedback_snaps()
  local params, mutes = {}, {}
  for key, v in pairs(snap.values or {}) do
    if mute_key(key) then
      if snap.mutes then mutes[key] = v end
    elseif Player.devices[key:match("^(.-)|")] then
      params[key] = v
    end
  end
  local q = Player.quantize()
  local function on_grid(f)
    if Player.running and q > 0 then clock.run(function() clock.sync(q, -LEAD) f() end) else f() end
  end
  local function all()
    for key, v in pairs(mutes) do snap_send(key, v) end
    for key, v in pairs(params) do snap_send(key, v) end
    snap_macros(snap.macros)
    Player.on_change()
  end
  local mode = Player.snap.mode
  -- devices stopped: the beats do not move, nothing to morph on
  if mode == "instant" then return all() end
  if mode ~= "morph" or not Player.running then return on_grid(all) end

  local M = { pad = k, beats = math.floor(tonumber(Player.snap.bars) or 4) * 4 }
  Player.morph = M
  local curve = CURVES[Player.snap.curve] or CURVES.linear
  on_grid(function()
    if Player.morph ~= M then return end
    for key, v in pairs(mutes) do snap_send(key, v) end
    M.start = clock.get_beats()
    -- from where each parameter is now; one never sent nor seen arrives at the end
    local from, sent, macro_from = {}, {}, {}
    for key in pairs(params) do from[key] = Player.known[key] end
    for id in pairs(snap.macros or {}) do macro_from[id] = Player.macro_value[id] end
    Player.on_change()
    clock.run(function()
      while Player.morph == M do
        local x = util.clamp((clock.get_beats() - M.start) / (M.beats - 1 / 8), 0, 1)
        local y = curve(x)
        for key, to in pairs(params) do
          local a = from[key]
          if a ~= nil and sent[key] ~= nil and Player.known[key] ~= sent[key] then
            params[key] = nil                -- turned by hand meanwhile: the hand wins
          elseif a ~= nil or x >= 1 then
            local v = a ~= nil and math.floor(a + (to - a) * y + 0.5) or to
            if v ~= sent[key] then snap_send(key, v) sent[key] = v end
          end
        end
        for id, to in pairs(snap.macros or {}) do
          local a = macro_from[id]
          Player.macro_value[id] = a and math.floor(a + (to - a) * y + 0.5) or (x >= 1 and to or Player.macro_value[id])
        end
        Player.feedback_slots()
        Player.on_change()
        if x >= 1 then Player.morph = nil break end
        clock.sync(1 / 8)
      end
    end)
  end)
end

-- bars done of a morph, for the screens
function Player.morph_progress()
  local M = Player.morph
  if not (M and M.start) then return end
  local bars = math.floor(M.beats / 4)
  return M.pad, util.clamp(math.floor((clock.get_beats() - M.start) / 4) + 1, 1, bars), bars
end

-- the recall settings, kept in settings.json (norns PARAMS, Live page)
function Player.set_snap(key, value)
  Player.snap[key] = value
  Player.save_setting("snap_" .. key, value)
  Player.on_change()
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
    local k = Player.cut[g] and Player.group_index(g)
    if k then Player.feedback({ action = "cut", group = k }, 127) end
    Player.cut[g] = false
  end
end

-- states: device id -> state. done: called once everything has landed.
-- opts.at: the beat the mutes land on (instead of the quantize grid); opts.before:
-- called right before they are sent.
-- A new section or song brings every group cut back in (the cuts are a live gesture).
function Player.play(states, done, opts)
  opts = opts or {}
  clear_cuts()
  -- before: once, whichever lands first (the grid, or a device switching earlier)
  local before = opts.before
  local cue = { states = states, done = done, applied = {},
                before = function() if before then local f = before before = nil f() end end }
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
        if Player.running and d.pattern.switch == "echo" and not Player.no_echo[id] then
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
      cue.before()
      for id, st in pairs(states) do Player.apply_device(id, st) end
      land(cue)
    end)
    return
  end

  -- mutes on the quantize grid (default: next bar), one tick early. A device's global
  -- mute survives its pattern switch; parameters wait for the switch only where the
  -- pattern changes (kit reload) — those devices get everything again on their echo.
  clock.run(function()
    if opts.at then wait_until(opts.at) elseif q > 0 then clock.sync(q, -LEAD) end
    if Player.cue ~= cue then return end
    cue.before()
    for id, st in pairs(states) do
      Player.apply_mutes(id, st)
      if not Player.pending[id] then Player.apply_params(id, st) end
    end
    if not waiting then land(cue) end
  end)
  if not waiting then return end

  -- safety net: never wait long for an echo; a device that stays silent is not
  -- waited for again (until it echoes once more)
  clock.run(function()
    clock.sleep(clock.get_beat_sec() * ECHO_TIMEOUT_BEATS)
    if Player.cue == cue and next(Player.pending) then
      clock.sync(q > 0 and q or 1, -LEAD)          -- on the grid, like everything else
    end
    if Player.cue == cue and next(Player.pending) then
      for id in pairs(Player.pending) do
        Player.no_echo[id] = true
        Player.log("no pattern echo from " .. id .. ": applying, and not waiting for it any more")
      end
      Player.force()
    end
  end)
end

-- apply now what is waiting for a pattern echo (K3 or "next" while waiting)
function Player.force()
  local cue = Player.cue
  if not cue then return end
  cue.before()
  for id, st in pairs(cue.states) do
    if Player.pending[id] then Player.pattern_now[id] = st.pattern end
    Player.apply_device(id, st)
  end
  land(cue)
end

-- a device announced its switch: apply on the next beat (the switch itself)
function Player.on_echo(id, pc)
  local d = Player.devices[id]
  Player.pattern_now[id] = pc_to_pattern(d, pc)
  Player.no_echo[id] = nil
  if d.pattern.reloads_on_switch then Player.forget(id) end   -- its kit comes back as saved
  local cue = Player.cue
  if not (cue and Player.pending[id]) then Player.on_change() return end
  local st = cue.states[id]
  Player.pending[id] = nil
  clock.run(function()
    clock.sync(1, -LEAD)
    if Player.cue ~= cue then return end
    cue.before()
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

-- opts.buildup: launched by a build-up (its drop), which it must not cancel;
-- opts.at, opts.before: see Player.play
function Player.launch(i, opts)
  opts = opts or {}
  Player.load_settings()          -- picks up changes made in the web editor
  Player.refresh()
  local song = Player.song
  if not song or not song.sections[i] then return end
  if not opts.buildup then
    Player.abort_buildup()
    -- a drop that never landed (cancelled) leaves nothing to give back
    for C in pairs(Player.captures) do if C ~= Player.temp then Player.captures[C] = nil end end
  end
  Player.transition = nil
  local states = {}
  for _, id in ipairs(song_devices(song)) do states[id] = Player.section_state(song, i, id) end
  Player.armed = i
  Player.play(states, function()
    Player.current, Player.armed = i, nil
    Player.resolve_slots()
    local b = song.sections[i].buildup
    if b and b.bars and not opts.buildup then Player.start_buildup(i) end
  end, opts)
end

-- ---------- transitions ----------

-- auto: the four first groups say it (kick and drums are rhythmic); in a group made for
-- the Liveset, the track's part does (kick, snare, hats, cymbals, percs are rhythmic)
local DRUM_ROLES = { kick = true, snare = true, hat = true, cymbal = true, perc = true }
local FIRST_GROUPS = { kick = true, bass = true, drums = true, instrument = true }
function Player.nature(tr)
  if tr.nature and tr.nature ~= "auto" then return tr.nature end
  if FIRST_GROUPS[tr.mix] then return (tr.mix == "kick" or tr.mix == "drums") and "rhythmic" or "tonal" end
  return DRUM_ROLES[Player.role(tr)] and "rhythmic" or "tonal"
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

-- in tempo: at most tempo_range BPM apart (the project's setting, 6 by default)
function Player.bpm_ok(a, b)
  local range = tonumber(Player.project and Player.project.tempo_range) or 6
  a, b = tonumber(a), tonumber(b)
  return a and b and math.abs(b - a) <= range
end

-- where a transition arrives: the section marked for it, else the first one where the
-- kick plays (else any beat): arriving on an intro without a beat would stop A's beat
-- on the devices that carry it, with nothing to take over
function Player.entry_index(song)
  for k, s in ipairs(song.sections) do if s.entry then return k end end
  for _, want in ipairs({ function(t) return Player.role(t) == "kick" end,
                          function(t) return Player.layer(t) == "rhythm" end }) do
    for k, s in ipairs(song.sections) do
      for _, t in ipairs(song.tracks) do
        if Player.devices[t.device] and not (s.muted or {})[t.id] and want(t) then return k end
      end
    end
  end
  return 1
end
local entry_index = Player.entry_index

-- A transition starts from whatever A plays now and brings song B in layer by
-- layer: rhythm, then bass, then the other instruments, one device per step.
-- * rhythmic plan (keys clash): first A's tonal parts are cut, only its beat plays;
-- * harmonic plan (keys match): A's tonal parts keep playing until their device
--   moves to B.
-- A device switches to B's pattern at its first layer; its other tracks of B stay
-- muted until their own layer. B's beat comes with its groove (kick, hats, percs:
-- a kick alone is too thin); its accents (snare, clap, cymbals) only if A was playing
-- that part just before: no snare in A, no snare from B yet. Other parts A was not
-- playing come in on a last step. When a part of B comes in, the
-- same part of A is muted on the devices still playing A (no double kick).
-- The rhythm layer starts on the device carrying B's kick.
Player.transition = nil

local function copy(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end

-- the parts of a beat that always come with it (Knarf, 05/10: a kick alone is too thin)
local GROOVE = { kick = true, hat = true, perc = true }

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
  -- force: the last step, everything moves whatever it costs
  local function bring(id, pred, force)
    local s = sim[id]
    -- a device still carrying A's beat does not switch pattern to B unless B brings
    -- a beat on it at the same time: its pattern change would stop A's beat
    if not force and s and not s.b then
      local pat = section_pattern(B, e, id)
      if pat and pat ~= Player.pattern_now[id] then
        local a_beat, b_beat = false, false
        for _, t in ipairs(s.tracks) do
          if not s.muted[t.id] and Player.layer(t) == "rhythm" then a_beat = true end
        end
        for _, t in ipairs(Bst[id].tracks) do
          if b_on(id, t) and Player.layer(t) == "rhythm" and (pred(t) or playing[Player.role(t)]) then b_beat = true end
        end
        if a_beat and not b_beat then return false end
      end
    end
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
    { name = "rhythm", pred = function(t) local r = Player.role(t) return Player.layer(t) == "rhythm" and (GROOVE[r] or playing[r]) end,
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
    if bring(id, function() return true end, true) then extras = true end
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
  if not tr then return end
  if Player.cue then Player.force() return end   -- still waiting: this press forces it
  local opt = tr.options[tr.option]
  if tr.step >= #opt.steps then return end
  tr.step = tr.step + 1
  local last = tr.step == #opt.steps
  Player.play(opt.steps[tr.step].states, function()
    if last then
      Player.song, Player.current, Player.transition = tr.to, tr.entry, nil
      Player.resolve_slots()
      Player.on_transition_end(tr.entry)
    end
  end)
end

function Player.abort_transition()
  Player.transition = nil
  Player.cancel()
end

return Player
