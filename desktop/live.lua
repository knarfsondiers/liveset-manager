-- Desktop front of the player: what liveset_manager.lua (norns screen and keys) does,
-- as a state for the Live page of the editor and actions coming from it.
-- The player is lib/player.lua, the same file norns runs.

local Player = include("liveset_manager/lib/player")
local Live = {}

-- other songs of the Liveset: harmonic and in tempo first, then the rest (as on norns)
local function transition_targets()
  local out = {}
  if not (Player.project and Player.song) then return out end
  for i, s in ipairs(Player.project.songs) do
    if s ~= Player.song and s.id ~= Player.song.id then
      local h = Player.harmonic(Player.song.camelot, s.camelot)
      local b = Player.bpm_ok(Player.song.bpm, s.bpm)
      out[#out + 1] = { index = i, song = s, harmonic = h, tempo = b and true or false, rank = (h and 0 or 2) + (b and 0 or 1) }
    end
  end
  table.sort(out, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.index < b.index end)
  return out
end

local function song_index()
  for k, s in ipairs(Player.project and Player.project.songs or {}) do
    if s == Player.song then return k end
  end
end

function Live.init(shim)
  Player.on_relay = shim.on_relay           -- the engine relays the clock itself
  Player.log = function(msg) print("liveset: " .. msg) end
  Player.on_change = function() end         -- the page polls the state
  Player.load_settings()
  Player.load_devices()
  Player.connect()
  -- a device plugged or unplugged: reconnect by name, as on norns
  midi.add = function() Player.connect() end
  midi.remove = function() Player.connect() end
  clock.transport.start = function() Player.running = true end
  -- a build-up's own stop keeps what it set up for the drop
  clock.transport.stop = function()
    Player.running = false
    if not Player.hold then Player.abort_buildup() Player.cancel() end
  end
  local c, n = Player.last_project()
  if c then Player.load_project(c, n) end
end

-- edits saved in the editor (sections, songs): norns re-reads the project on E1, the
-- desktop every second; not in the middle of a transition or a build-up, which re-read it
-- themselves when they start
function Live.poll()
  if not (Player.transition or Player.buildup) then Player.refresh() end
end

-- ---------- actions from the Live page ----------
local ACT = {}
function ACT.load(c, n) Player.load_project(c, n) end
function ACT.song(i) Player.select_song(i) end
function ACT.launch(i) Player.launch(i) end   -- forcing a waiting step is its own button
function ACT.cancel()
  if Player.transition then Player.abort_transition()
  elseif Player.buildup then Player.abort_buildup()
  else Player.cancel() end
end
function ACT.force() Player.force() end
function ACT.stop_buildup() Player.abort_buildup() end
function ACT.transition(i)
  local s = Player.project and Player.project.songs[i]
  if s then Player.start_transition(s) end
end
function ACT.option(d) Player.transition_option(d) end
function ACT.next() Player.next_move() end
function ACT.abort() Player.abort_transition() end
function ACT.cut(g) Player.set_cut(g, not Player.cut[g]) end
function ACT.temp() Player.toggle_temp() end
function ACT.macro(k, v)
  local m = Player.slots[k]
  if m then
    Player.set_macro(m, v)
    Player.feedback({ action = "macro", slot = k }, Player.macro_value[m.id])
  end
end
-- snapshots: a pad recalls (or stores while Store is on), Store, clear, settings
function ACT.snap(k) Player.snap_press(k) end
function ACT.snap_store() Player.toggle_snap_store() end
function ACT.snap_clear(k) Player.snap_clear(k) end
function ACT.snap_set(key, value)
  if key == "mode" or key == "curve" or key == "bars" or key == "mutes" then Player.set_snap(key, value) end
end
function ACT.projects() end   -- the state lists them anyway
-- from a song page of the editor: that song on the Live page (loaded first if another
-- Liveset plays); never in the middle of a transition
function ACT.open(c, n, id)
  if Player.transition then return end
  if not (Player.key and Player.key.category == c and Player.key.name == n) then
    if not Player.load_project(c, n) then return end
  else
    Player.refresh()
  end
  if Player.song and Player.song.id == id then return end
  for i, s in ipairs(Player.project.songs) do
    if s.id == id then return Player.select_song(i) end
  end
end

-- from a song page of the editor: launch one of its sections (opened first), never in
-- the middle of a transition
function ACT.launch_in(c, n, id, i)
  if Player.transition then return end
  ACT.open(c, n, id)
  if Player.song and Player.song.id == id then Player.launch(math.floor(i)) end
end

-- learning a control from the editor's Controllers page (on norns: CONTROLS page, K3):
-- the next button or knob moved on a controller gets this action. The mapping is re-read
-- first: the editor may have changed it, and the player writes its own copy back. The
-- page's token comes back in the state: the page knows the state it reads is this learn's.
local learn_token = nil
function ACT.learn(token, action, group, dir, slot, pad)
  Player.load_settings()
  learn_token = token
  Player.learning = { action = action, group = group, dir = dir, slot = slot, pad = pad }
end
function ACT.learn_stop() Player.learning = nil end

function Live.act(name, ...)
  local f = ACT[name]
  if f then f(...) end
end

-- ---------- state for the page ----------
function Live.state()
  local st = {
    running = Player.running, beat = math.floor(clock.get_beats()), tempo = clock.get_tempo(),
    projects = Player.list_projects(),
    project = Player.key and { category = Player.key.category, name = Player.key.name } or nil,
    cue = Player.cue ~= nil, armed = Player.armed, current = Player.current,
    cut = Player.cut, groups = Player.groups(), temp = Player.temp and Player.temp.count or nil,
    devices = {}, controllers = {}, slots = {}, learning = Player.learning ~= nil, learn_token = learn_token,
  }
  local pending = {}
  for id in pairs(Player.pending or {}) do pending[#pending + 1] = id end
  table.sort(pending)
  st.pending = pending
  for _, id in ipairs(Player.order) do
    local d = Player.devices[id]
    st.devices[#st.devices + 1] = { id = id, connected = d.midi ~= nil, clock = d.clock, echo = not Player.no_echo[id],
      port_of = d.port_taken_by }
  end
  for _, name in pairs(Player.controllers) do st.controllers[#st.controllers + 1] = name end
  table.sort(st.controllers)

  if Player.project then
    st.songs = {}
    for i, s in ipairs(Player.project.songs) do
      st.songs[i] = { id = s.id, title = s.title, bpm = s.bpm, camelot = s.camelot }
    end
    st.song = song_index()
  end
  if Player.song then
    st.sections = {}
    for i, s in ipairs(Player.song.sections) do
      st.sections[i] = { name = s.name, note = s.note, buildup = s.buildup and true or false, entry = s.entry and true or false }
    end
  end
  -- what TEMP will bring back: device, track, parameter, value before (exact or guessed)
  if Player.temp then
    local items = {}
    for key, c in pairs(Player.temp.saved) do
      local d = Player.devices[c.id]
      local name
      for p, cc in pairs(d and d.params or {}) do if cc == c.cc then name = p end end
      items[#items + 1] = { device = c.id, ch = c.ch, cc = c.cc, param = c.mute and "mute" or name,
                            track = d and d.addressing == "channel_per_track" and c.ch or nil,
                            back = c.val, now = Player.known[key], exact = c.exact and true or false,
                            one_step = c.first ~= nil, mute = c.mute and true or false,
                            muted = c.mute and d and c.val ~= d.mute.unmuted or false }
    end
    table.sort(items, function(a, b)
      if a.device ~= b.device then return a.device < b.device end
      if a.ch ~= b.ch then return a.ch < b.ch end
      return a.cc < b.cc
    end)
    st.temp_items = items
  end
  -- snapshot pads of the song: stored or not, how many values, the last one recalled
  if Player.song then
    local pads = {}
    for k = 1, Player.SNAP_PADS do
      local s = Player.snap_at(k)
      pads[k] = s and { count = s.count or 0, mutes = s.mutes and true or false } or false
    end
    local mp, mn, mof = Player.morph_progress()
    st.snaps = { pads = pads, last = Player.snap_last, storing = Player.snap_storing,
                 mode = Player.snap.mode, bars = Player.snap.bars, curve = Player.snap.curve, mutes = Player.snap.mutes,
                 morph = mp and { pad = mp, n = mn, of = mof } or nil }
  end
  local phase, n, of = Player.buildup_progress()
  if phase then st.buildup = { phase = phase, n = n, of = of } end

  for k = 1, Player.SLOTS do
    local m = Player.slots[k]
    st.slots[k] = m and { name = m.name or "?", scope = Player.slot_scope(k), value = Player.macro_value[m.id] } or false
  end

  local tr = Player.transition
  if tr then
    local opt = tr.options[tr.option]
    local steps = {}
    for k, s in ipairs(opt.steps) do steps[k] = { kind = s.kind, layer = s.layer, device = s.device } end
    local kinds = {}
    for k, o in ipairs(tr.options) do kinds[k] = o.kind end
    st.transition = { from = tr.from and tr.from.title, to = tr.to.title, to_camelot = tr.to.camelot,
                      entry = tr.to.sections[tr.entry] and tr.to.sections[tr.entry].name,
                      kind = opt.kind, option = tr.option, options = kinds, step = tr.step, steps = steps }
  else
    st.targets = {}
    for k, it in ipairs(transition_targets()) do
      st.targets[k] = { index = it.index, title = it.song.title, camelot = it.song.camelot, bpm = it.song.bpm,
                        harmonic = it.harmonic, tempo = it.tempo }
    end
  end
  return st
end

return Live
