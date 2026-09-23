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
Player.controls = {}     -- "port name|ch|cc" -> { action = "cut", group = "kick" }
Player.learning = nil    -- action waiting for a control to be moved
Player.controllers = {}  -- connected controller ports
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

-- A device "state": the tracks it carries (from whichever song it plays), which
-- of them are muted, and the parameter snapshot. During a transition two devices
-- can carry two different songs.

local function device_tracks(song, id)
  local out = {}
  for _, tr in ipairs(song.tracks) do if tr.device == id then out[#out + 1] = tr end end
  return out
end

local function song_devices(song)
  local seen, out = {}, {}
  for _, tr in ipairs(song.tracks) do seen[tr.device] = true end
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

-- group cuts: a cut group is muted on every device, on top of the section's mutes.
-- Levels are never touched: the mix stays the one made on the devices.
function Player.set_cut(group, on)
  Player.cut[group] = on and true or false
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
  -- high = cut, low = plays: a momentary button cuts while held, a latching
  -- button toggles, an encoder cuts past half-way
  if a and a.action == "cut" then
    local on = val >= 64
    if on ~= Player.cut[a.group] then Player.set_cut(a.group, on) end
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
  for g in pairs(Player.cut) do Player.cut[g] = false end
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

-- A transition moves the devices to song B one at a time. The script proposes the
-- plan that makes the most sense and keeps the alternatives one turn away:
-- * the "anchor" is the device carrying A's beat (kick first, then the other
--   rhythmic parts): it keeps the groove going and moves last;
-- * the other devices move first, those carrying most of B's tonal parts first;
-- * who yields: keys that match (Camelot) blend — A's and B's tonal parts may play
--   together. Keys that clash never do: by default A yields (its tonal parts drop
--   on the devices still on A as soon as B arrives, the beat bridges the gap);
--   the alternative is that B waits (its tonal parts stay muted until A's are gone).
Player.transition = nil

local function rhythm_weight(st)
  local w = 0
  for _, t in ipairs(st.tracks) do
    if not st.muted[t.id] then
      if t.mix == "kick" then w = w + 3 elseif Player.nature(t) == "rhythmic" then w = w + 1 end
    end
  end
  return w
end

local function b_tonal_weight(B, e, id)
  local st, w = Player.section_state(B, e, id), 0
  for _, t in ipairs(st.tracks) do if not_rhythmic(t) and not st.muted[t.id] then w = w + 1 end end
  return w
end

function Player.start_transition(B)
  local A = Player.song
  local e = entry_index(B)
  local harmonic = A and Player.harmonic(A.camelot, B.camelot) or false

  -- every device involved: those playing now and those B uses
  local seen, devices = {}, {}
  for id in pairs(Player.live) do seen[id] = true end
  for _, id in ipairs(song_devices(B)) do seen[id] = true end
  for _, id in ipairs(Player.order) do if seen[id] then devices[#devices + 1] = id end end

  local anchor, best = nil, -1
  for _, id in ipairs(devices) do
    local st = Player.live[id]
    local w = st and rhythm_weight(st) or 0
    if w > best then anchor, best = id, w end
  end

  local others = {}
  for _, id in ipairs(devices) do if id ~= anchor then others[#others + 1] = id end end
  table.sort(others, function(a, b) return b_tonal_weight(B, e, a) > b_tonal_weight(B, e, b) end)
  local anchor_last, anchor_first = {}, { anchor }
  for _, id in ipairs(others) do anchor_last[#anchor_last + 1] = id; anchor_first[#anchor_first + 1] = id end
  anchor_last[#anchor_last + 1] = anchor

  local options
  if harmonic then
    options = {
      { order = anchor_last, policy = "blend", recommended = true },
      { order = anchor_last, policy = "blend", strip = "kick" },    -- soft: the kick drops out
      { order = anchor_last, policy = "blend", strip = "rhythm" },  -- soft: no beat at all
      { order = anchor_first, policy = "blend" },
    }
  else
    options = {
      { order = anchor_last, policy = "a_yields", recommended = true },
      { order = anchor_last, policy = "b_waits" },
      { order = anchor_first, policy = "b_waits" },
    }
  end
  if #devices < 2 then options = { options[1] } end

  -- each option becomes a list of steps: [strip] move… [beat back in]
  for _, o in ipairs(options) do
    o.steps = {}
    if o.strip then o.steps[#o.steps + 1] = { kind = "strip" } end
    for _, id in ipairs(o.order) do o.steps[#o.steps + 1] = { kind = "move", device = id } end
    if o.strip then o.steps[#o.steps + 1] = { kind = "beat" } end
  end

  Player.transition = { to = B, entry = e, harmonic = harmonic, anchor = anchor,
                        options = options, option = 1, step = 0 }
end

local STRIP = {
  kick = function(t) return t.mix == "kick" end,
  rhythm = function(t) return Player.nature(t) == "rhythmic" end,
}

function Player.transition_option(d)
  local tr = Player.transition
  if not tr or tr.step > 0 then return end
  tr.option = util.clamp(tr.option + d, 1, #tr.options)
  Player.on_change()
end

local function b_state(tr, id, extra)
  local st = Player.section_state(tr.to, tr.entry, id, extra)
  st.pattern = section_pattern(tr.to, tr.entry, id)
  return st
end

local function with_muted(st, pred)
  local m = {}
  for k, v in pairs(st.muted) do m[k] = v end
  for _, t in ipairs(st.tracks) do if pred(t) then m[t.id] = true end end
  return { song = st.song, tracks = st.tracks, muted = m, params = {}, pattern = nil }
end

local function b_uses(tr, id)
  for _, d in ipairs(song_devices(tr.to)) do if d == id then return true end end
  return false
end

-- play the next step of the chosen plan
function Player.next_move()
  Player.load_settings()
  local tr = Player.transition
  if not tr or Player.cue then return end
  local opt = tr.options[tr.option]
  if tr.step >= #opt.steps then return end
  tr.step = tr.step + 1
  local step = opt.steps[tr.step]
  local last = tr.step == #opt.steps
  local strip = opt.strip and STRIP[opt.strip]
  local states = {}

  local function full_b()
    for _, d in ipairs(opt.order) do
      if b_uses(tr, d) then states[d] = b_state(tr, d)
      elseif Player.live[d] then states[d] = with_muted(Player.live[d], function() return true end) end
    end
  end

  if step.kind == "strip" then
    -- soft transition: take the kick (or the whole beat) out of what plays now
    for id, st in pairs(Player.live) do states[id] = with_muted(st, strip) end
  elseif step.kind == "beat" then
    full_b()
  else
    local id = step.device
    local moves_left = 0
    for k = tr.step + 1, #opt.steps do if opt.steps[k].kind == "move" then moves_left = moves_left + 1 end end
    if moves_left == 0 and not strip then
      full_b()
    else
      local a_tonal_left = false
      for k = tr.step + 1, #opt.steps do
        local d = opt.steps[k].device
        local st = d and Player.live[d]
        if st and st.song ~= tr.to then
          for _, t in ipairs(st.tracks) do if not_rhythmic(t) and not st.muted[t.id] then a_tonal_left = true end end
        end
      end
      local hold_tonal = (opt.policy == "b_waits") and a_tonal_left
      local function hold(t)
        return (hold_tonal and not_rhythmic(t)) or (strip and strip(t)) or false
      end
      if b_uses(tr, id) then
        states[id] = b_state(tr, id, hold)
      elseif Player.live[id] then
        states[id] = with_muted(Player.live[id], function() return true end)
      end
      -- A yields: its tonal parts drop on the devices still to move
      if opt.policy == "a_yields" then
        for k = tr.step + 1, #opt.steps do
          local d = opt.steps[k].device
          local st = d and Player.live[d]
          if st and st.song ~= tr.to then states[d] = with_muted(st, not_rhythmic) end
        end
      end
    end
  end

  if not next(states) then return end
  Player.play(states, function()
    if last then Player.song, Player.current, Player.transition = tr.to, tr.entry, nil end
  end)
end

function Player.abort_transition()
  Player.transition = nil
  Player.cancel()
end

return Player
