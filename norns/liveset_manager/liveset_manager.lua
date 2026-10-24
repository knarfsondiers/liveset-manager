-- Liveset Manager
-- play your live set:
-- patterns, mutes, snapshots
--
-- E1 page · E2 select
-- K3 load / launch
-- K2 back / cancel
-- transition page: K3 pick a song,
-- E3 force rhythmic, K3 each step
-- mix page: K3 cut a group,
-- K2 learn a controller button
-- controls page: K3 learn the
-- selected action from a button,
-- E3 send it to a controller
-- that learns (its learn mode)
-- macros page: E3 move the macro,
-- K3 TEMP on / off
-- snapshots page: E2 pad, E3 mode,
-- K3 empty pad: store, else recall;
-- K2 then K3: store over a pad
-- sections: K2 stops a build-up
--
-- edit the set in a browser:
-- http://norns.local:8080
-- (up while the script runs;
-- PARAMS: web editor always)

local Player = include("liveset_manager/lib/player")
local t = include("liveset_manager/lib/i18n")
local Web = include("liveset_manager/lib/web")

local PAGES = { "projects", "songs", "sections", "transition", "mix", "macros", "snaps", "controls" }
local page = 1
local sel = { projects = 1, songs = 1, sections = 1, transition = 1, mix = 1, macros = 1, snaps = 1, controls = 1 }
local projects = {}
local beat_blink = false
local screen_dirty = false

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- Camelot code -> key name (English notation)
local KEY_NAME = {
  ["1A"] = "Abm", ["2A"] = "Ebm", ["3A"] = "Bbm", ["4A"] = "Fm", ["5A"] = "Cm", ["6A"] = "Gm",
  ["7A"] = "Dm", ["8A"] = "Am", ["9A"] = "Em", ["10A"] = "Bm", ["11A"] = "F#m", ["12A"] = "Dbm",
  ["1B"] = "B", ["2B"] = "F#", ["3B"] = "Db", ["4B"] = "Ab", ["5B"] = "Eb", ["6B"] = "Bb",
  ["7B"] = "F", ["8B"] = "C", ["9B"] = "G", ["10B"] = "D", ["11B"] = "A", ["12B"] = "E",
}
local function key_label(k)
  if not k or k == "" then return "-" end
  return k .. " " .. (KEY_NAME[k] or "")
end

-- other songs of the project: harmonic and in tempo first, then the rest
local function transition_targets()
  local out = {}
  if not (Player.project and Player.song) then return out end
  for _, s in ipairs(Player.project.songs) do
    if s ~= Player.song and s.id ~= Player.song.id then
      local h = Player.harmonic(Player.song.camelot, s.camelot)
      local b = Player.bpm_ok(Player.song.bpm, s.bpm)
      table.insert(out, { song = s, harmonic = h, tempo = b, rank = (h and 0 or 2) + (b and 0 or 1) })
    end
  end
  table.sort(out, function(a, b) return a.rank < b.rank end)
  return out
end

-- a group's name: its own, or the translated name of one of the four first groups
local function group_name(g)
  if g.name and g.name ~= "" then return g.name end
  local k = "mix_" .. g.id
  local s = t(k)
  return s ~= k and s or g.id
end

local function list_for(p)
  if p == "projects" then return projects end
  if p == "songs" then return Player.project and Player.project.songs or {} end
  if p == "sections" then return Player.song and Player.song.sections or {} end
  if p == "mix" then return Player.groups() end
  if p == "transition" then return transition_targets() end
  if p == "controls" then return Player.ACTIONS end
  if p == "macros" then
    local slots = {}
    for k = 1, Player.SLOTS do slots[k] = k end
    return slots
  end
  if p == "snaps" then
    local pads = {}
    for k = 1, Player.SNAP_PADS do pads[k] = k end
    return pads
  end
  return {}
end

-- snapshot recall modes, E3 on the SNAPSHOTS page: at once, on the grid, morph over n bars
local SNAP_MODES = { { mode = "instant" }, { mode = "grid" } }
for _, b in ipairs(Player.SNAP_BARS) do SNAP_MODES[#SNAP_MODES + 1] = { mode = "morph", bars = b } end
local function snap_mode_index()
  for k, m in ipairs(SNAP_MODES) do
    if m.mode == Player.snap.mode and (m.mode ~= "morph" or m.bars == Player.snap.bars) then return k end
  end
  return 2
end
local function snap_mode_label()
  local s = Player.snap
  if s.mode == "instant" then return t("sn_instant") end
  if s.mode == "morph" then return s.bars .. " " .. t("sn_bars") end
  return t("sn_grid")
end

-- word-wrap for the 128 px screen
local function wrap(text, width)
  local lines, line = {}, ""
  for word in (text or ""):gmatch("%S+") do
    if #line + #word + 1 > width then
      table.insert(lines, line)
      line = word
    else
      line = (line == "") and word or (line .. " " .. word)
    end
  end
  if line ~= "" then table.insert(lines, line) end
  return lines
end

local function action_label(a)
  if a.action == "section" then return t(a.dir < 0 and "c_prev" or "c_next") end
  if a.action == "temp" then return "TEMP" end
  if a.action == "snap_store" then return t("c_snap_store") end
  if a.action == "snap" then return t("c_snap") .. " " .. a.pad end
  if a.action == "macro" then
    local m = Player.slots[a.slot]
    return t("c_macro") .. " " .. a.slot .. (m and (" " .. (m.name or "")) or "")
  end
  local g = Player.groups()[a.group]
  return t("c_cut") .. " " .. a.group .. (g and (" " .. group_name(g)) or "")
end

-- "port|ch|cc" -> "cc 20 ch1", "port|ch|n60" -> "note 60 ch1"
local function control_label(k)
  if not k then return "--" end
  local ch, c = k:match("|(%d+)|([^|]+)$")
  if not ch then return "?" end
  local n = c:match("^n(%d+)$")
  return (n and ("n" .. n) or ("cc" .. c)) .. " ch" .. ch
end

-- "waiting DT": the devices whose pattern switch has not come back yet
local function waiting_label()
  local ids = {}
  for id in pairs(Player.pending or {}) do ids[#ids + 1] = id end
  table.sort(ids)
  if #ids == 0 then return t("armed") end
  return t("armed") .. " " .. table.concat(ids, " ") .. " " .. t("k3_force")
end

local function header(left, right)
  screen.level(15)
  screen.move(0, 7)
  screen.text(left)
  if Player.temp then right = "TEMP " .. (right or "") end   -- TEMP on, on every page
  if right then
    screen.move(128, 7)
    screen.text_right(right)
  end
  screen.level(2)
  screen.move(0, 10)
  screen.line(128, 10)
  screen.stroke()
end

-- right_of: text at the right of a row; dim_of: row drawn dimmer
local function draw_list(items, selected, label_of, marker_of, top, rows, right_of, dim_of)
  local first = clamp(selected - math.floor(rows / 2), 1, math.max(1, #items - rows + 1))
  for r = 0, rows - 1 do
    local i = first + r
    local it = items[i]
    if not it then break end
    local y = top + r * 9
    if i == selected then
      screen.level(15)
      screen.rect(0, y - 7, 128, 9)
      screen.fill()
      screen.level(0)
    else
      screen.level((dim_of and dim_of(i)) and 2 or 5)
    end
    screen.move(2, y)
    screen.text((marker_of and marker_of(i) or " ") .. " " .. label_of(it))
    if right_of then
      screen.move(126, y)
      screen.text_right(right_of(i))
    end
  end
end

function redraw()
  screen.clear()
  screen.font_face(1)
  screen.font_size(8)
  local p = PAGES[page]

  if p == "projects" then
    header(t("projects"))
    if #projects == 0 then
      screen.level(5)
      screen.move(0, 30) screen.text(t("no_projects"))
      screen.move(0, 42) screen.text(t("open_editor"))
    else
      draw_list(projects, sel.projects, function(it) return it.name end, nil, 20, 5)
      screen.level(3)
      screen.move(0, 63) screen.text(projects[sel.projects].category)
    end

  elseif p == "songs" then
    header(t("songs"), Player.project and Player.project.name or "")
    local songs = list_for("songs")
    if #songs == 0 then
      screen.level(5) screen.move(0, 30) screen.text(t("no_songs"))
    else
      draw_list(songs, sel.songs, function(s) return s.title end,
        function(i) return (Player.song == songs[i]) and ">" or " " end, 20, 4)
      local s = songs[sel.songs]
      screen.level(4)
      screen.move(0, 62)
      screen.text((s.bpm or "") .. " bpm")
      screen.move(128, 62)
      screen.text_right(key_label(s.camelot))
    end

  elseif p == "sections" then
    local song = Player.song
    local status = Player.running and (beat_blink and "*" or " ") or t("stopped")
    header(song and song.title or "-", (song and song.bpm or "") .. " " .. status)
    local secs = list_for("sections")
    if #secs == 0 then
      screen.level(5) screen.move(0, 30) screen.text(t("no_sections"))
    else
      draw_list(secs, sel.sections, function(s) return s.name end, function(i)
        if Player.armed == i then return beat_blink and "~" or " " end
        if Player.current == i then return ">" end
        return " "
      end, 20, 3)
      -- reminder of the selected section
      screen.level(4)
      local lines = wrap(secs[sel.sections].note, 25)
      for k = 1, math.min(2, #lines) do
        screen.move(0, 46 + k * 8)
        screen.text(lines[k])
      end
      local phase, n, of = Player.buildup_progress()
      if phase then
        -- build-up: bar of the ramp, or of the stop
        screen.level(15)
        screen.move(128, 63)
        screen.text_right(t(phase == "stop" and "b_stop" or "b_ramp") .. " " .. n .. "/" .. of)
      elseif Player.armed then
        screen.level(15)
        screen.move(128, 63)
        screen.text_right(waiting_label())
      end
    end
  end
  if p == "transition" then
    local tr = Player.transition
    if tr then
      local opt = tr.options[tr.option]
      header("> " .. tr.to.title, key_label(tr.to.camelot))
      screen.level(tr.step == 0 and 15 or 6)
      screen.move(0, 19)
      screen.text(t("p_" .. opt.kind) .. " > " .. (tr.to.sections[tr.entry] and tr.to.sections[tr.entry].name or "?"))
      if tr.step == 0 and #tr.options > 1 then
        screen.level(3)
        screen.move(128, 19)
        screen.text_right("E3 " .. tr.option .. "/" .. #tr.options)
      end
      -- up to 4 steps fit: keep the next one in view
      local first = math.max(1, math.min(tr.step, #opt.steps - 3))
      for k = first, math.min(#opt.steps, first + 3) do
        local s = opt.steps[k]
        local y = 21 + (k - first + 1) * 9
        local done = k <= tr.step
        local nxt = k == tr.step + 1
        screen.level(nxt and 15 or (done and 3 or 7))
        screen.move(0, y)
        -- steps name the song they act on: A (cut, stop) or B (layers, the rest)
        local label
        if s.kind == "layer" then label = s.device .. " : " .. t("l_" .. s.layer) .. " " .. tr.to.title
        elseif s.kind == "extras" then label = t("s_extras") .. " " .. tr.to.title
        else label = t("s_" .. s.kind) .. " " .. (tr.from and tr.from.title or "") end
        label = (done and "x " or (nxt and "> " or "  ")) .. label
        while #label > 4 and screen.text_extents(label) > 128 do label = label:sub(1, -2) end
        screen.text(label)
      end
      screen.level(Player.cue and (beat_blink and 15 or 4) or 5)
      screen.move(0, 63)
      screen.text(Player.cue and waiting_label() or t("next_step"))
      screen.level(3)
      screen.move(128, 63)
      screen.text_right(t("abort"))
    else
      header(t("transition"), Player.song and (key_label(Player.song.camelot) .. " " .. (Player.song.bpm or "")) or "")
      local targets = transition_targets()
      if #targets == 0 then
        screen.level(5) screen.move(0, 30) screen.text(t("no_targets"))
      else
        sel.transition = clamp(sel.transition, 1, #targets)
        -- compatible keys first, marked and bright; clashing keys dimmed
        draw_list(targets, sel.transition, function(it) return it.song.title end,
          function(i) return targets[i].harmonic and "=" or " " end, 20, 4,
          function(i) return (targets[i].song.camelot or "") .. (targets[i].tempo and "" or "!") end,
          function(i) return not targets[i].harmonic end)
        local it = targets[sel.transition]
        screen.level(4)
        screen.move(0, 63)
        screen.text(t(it.harmonic and "harmonic" or "rhythmic") .. " " .. (it.song.bpm or "") .. (it.tempo and "" or "!"))
        screen.move(128, 63)
        screen.text_right(t("choose"))
      end
    end
  end

  if p == "mix" then
    header(t("mix"), Player.learning and t("learn") or "")
    -- up to 4 groups: one row of big pads; 5 to 8: two rows of small ones
    local groups = Player.groups()
    local small = #groups > 4
    for k, g in ipairs(groups) do
      local x = ((k - 1) % 4) * 32
      local y = small and (k > 4 and 38 or 14) or 16
      local cut = Player.cut[g.id]
      local selected = (k == sel.mix)
      screen.level(cut and 2 or (selected and 15 or 8))
      screen.rect(x + 3, y, 26, small and 10 or 26)
      if cut then screen.stroke() else screen.fill() end
      screen.level(selected and 15 or 5)
      screen.move(x + 16, small and y + 19 or 52)
      screen.text_center(group_name(g):sub(1, 7))
      if selected and not small then
        screen.move(x + 4, 56)
        screen.line(x + 28, 56)
        screen.stroke()
      end
      if not small then
        screen.level(3)
        screen.move(x + 16, 63)
        screen.text_center(cut and t("cut") or "")
      end
    end
    if Player.learning and Player.learning.action == "cut" then
      screen.level(15)
      screen.rect(0, 22, 128, 20)
      screen.fill()
      screen.level(0)
      screen.move(64, 35)
      local lg = Player.groups()[Player.learning.group]
      screen.text_center(t("learn_hint") .. " " .. (lg and group_name(lg) or Player.learning.group))
    end
  end
  if p == "macros" then
    header(t("macros"), Player.temp and tostring(Player.temp.count) or "")
    draw_list(list_for("macros"), sel.macros, function(k)
      local m = Player.slots[k]
      return k .. " " .. (m and (m.name or "?") or "-")
    end, function(k)
      -- S: a macro of the section playing, M: of the song (morceau), P: the project's
      if not Player.slots[k] then return " " end
      local sc = Player.slot_scope(k)
      return sc == "section" and "S" or sc == "song" and "M" or "P"
    end, 20, 5, function(k)
      local m = Player.slots[k]
      local v = m and Player.macro_value[m.id]
      return v and tostring(v) or ""
    end, function(k) return not Player.slots[k] end)
    screen.level(3)
    screen.move(0, 63)
    screen.text(t(Player.temp and "temp_off" or "temp_on"))
  end
  if p == "snaps" then
    header(t("snaps"), snap_mode_label())
    if not Player.song then
      screen.level(5) screen.move(0, 30) screen.text(t("no_song"))
    else
      -- 4 x 4 pads: filled = stored, outline = empty, brightest = last recalled
      for k = 1, Player.SNAP_PADS do
        -- rows 14-52: the hint line (y 63) stays clear of the last row
        -- strokes sit on .5: a 1 px line on the pixels, not spread over two
        local x, y = 2 + ((k - 1) % 4) * 16, 14 + ((k - 1) // 4) * 10
        local stored = Player.snap_at(k) ~= nil
        local level = (k == Player.snap_last) and 15 or (stored and 6 or 2)
        screen.level(level)
        if stored then screen.rect(x + 2, y + 1, 11, 6) screen.fill()
        else screen.rect(x + 2.5, y + 1.5, 10, 5) screen.stroke() end
        if k == sel.snaps then
          screen.level(Player.snap_storing and (beat_blink and 15 or 4) or 15)
          screen.rect(x + 0.5, y - 0.5, 14, 9)
          screen.stroke()
        end
      end
      local s = Player.snap_at(sel.snaps)
      screen.level(15)
      screen.move(70, 20)
      screen.text("pad " .. sel.snaps)
      screen.level(5)
      screen.move(70, 30)
      screen.text(s and ((s.count or 0) .. " " .. t("sn_values")) or t("sn_empty"))
      if s and s.mutes then screen.move(70, 39) screen.text(t("sn_mutes")) end
      local pad, n, of = Player.morph_progress()
      if pad then
        screen.level(15)
        screen.move(70, 48)
        screen.text(t("sn_morph") .. " " .. pad .. " " .. n .. "/" .. of)
      end
      screen.level(Player.snap_storing and 15 or 3)
      screen.move(0, 63)
      screen.text(Player.snap_storing and (t("sn_storing") .. " " .. sel.snaps .. "  " .. t("sn_cancel"))
        or (s and t("sn_hint") or t("sn_hint_empty")))
    end
  end
  if p == "controls" then
    header(t("controls"), Player.learning and t("learn") or "")
    draw_list(Player.ACTIONS, sel.controls, action_label, function(i)
      return (Player.learning and Player.learning == Player.ACTIONS[i]) and (beat_blink and "~" or " ") or " "
    end, 20, 5, function(i) return control_label(Player.control_for(Player.ACTIONS[i])) end)
    screen.level(3)
    screen.move(0, 63)
    screen.text(Player.learning and t("learn_press") or t("learn_k3"))
  end
  screen.update()
end

function enc(n, d)
  if n == 1 then
    page = clamp(page + d, 1, #PAGES)
    Player.refresh()
  elseif n == 2 then
    local p = PAGES[page]
    if not (p == "transition" and Player.transition) then
      sel[p] = clamp(sel[p] + d, 1, math.max(1, #list_for(p)))
    end
  elseif n == 3 and PAGES[page] == "transition" then
    Player.transition_option(d)
  elseif n == 3 and PAGES[page] == "controls" then
    Player.teach(Player.ACTIONS[sel.controls])
  elseif n == 3 and PAGES[page] == "macros" then
    Player.nudge_slot(sel.macros, d)
  elseif n == 3 and PAGES[page] == "snaps" then
    local m = SNAP_MODES[clamp(snap_mode_index() + d, 1, #SNAP_MODES)]
    Player.set_snap("mode", m.mode)
    if m.bars then Player.set_snap("bars", m.bars) end
  end
  redraw()
end

function key(n, z)
  if z == 0 then return end
  local p = PAGES[page]
  if n == 3 then
    if p == "projects" and projects[sel.projects] then
      local it = projects[sel.projects]
      if Player.load_project(it.category, it.name) then
        sel.songs, page = 1, 2
      end
    elseif p == "songs" and #list_for("songs") > 0 then
      Player.select_song(sel.songs)
      sel.sections, page = 1, 3
    elseif p == "sections" and Player.cue and next(Player.pending) then
      Player.force()                               -- waiting for a device: apply now
    elseif p == "sections" and #list_for("sections") > 0 then
      Player.launch(sel.sections)
    elseif p == "transition" then
      if Player.transition then
        Player.next_move()
      else
        local it = transition_targets()[sel.transition]
        if it then Player.start_transition(it.song) end
      end
    elseif p == "mix" then
      local g = Player.group_at(sel.mix)
      if g then Player.set_cut(g, not Player.cut[g]) end
    elseif p == "controls" then
      local a = Player.ACTIONS[sel.controls]
      Player.learning = (Player.learning ~= a) and a or nil
    elseif p == "macros" then
      Player.toggle_temp()
    elseif p == "snaps" and Player.song then
      Player.snap_press(sel.snaps)
    end
  elseif n == 2 then
    if p == "transition" and Player.transition then
      Player.abort_transition()
    elseif p == "controls" and Player.learning then
      Player.learning = nil
    elseif p == "mix" then
      if Player.learning then Player.learning = nil
      else Player.learning = { action = "cut", group = sel.mix } end
    elseif p == "snaps" and Player.song then
      Player.toggle_snap_store()
    elseif p == "sections" and Player.buildup then
      Player.abort_buildup()
    elseif p == "sections" and Player.armed then
      Player.cancel()
    else
      page = clamp(page - 1, 1, #PAGES)
    end
  end
  redraw()
end

function init()
  Player.log = function(msg) print("liveset: " .. msg) end
  -- the player asks, the screen draws at most 15 times a second: a macro knob turned
  -- fast sends 50-100 CCs a second, one full redraw each would eat the CPU the clock
  -- relay needs (keys and encoders still redraw at once)
  Player.on_change = function() screen_dirty = true end
  Player.on_launch = function(i) sel.sections = i end
  Player.on_transition_end = function(i)
    for k, song in ipairs(Player.project and Player.project.songs or {}) do
      if song == Player.song then sel.songs = k end
    end
    sel.sections, sel.transition, page = i, 1, 3
    redraw()
  end
  Player.load_settings()
  Player.load_devices()

  -- the web editor launches a section while the set is being designed (Liveset, song
  -- id, section number): loaded and selected first if another one is up
  osc.event = function(path, args)
    if path ~= "/liveset/launch" then return end
    local c, n, id, i = args[1], args[2], args[3], math.floor(tonumber(args[4]) or 0)
    if not (Player.key and Player.key.category == c and Player.key.name == n) then
      if not Player.load_project(c, n) then return end
      projects = Player.list_projects()
      for k, it in ipairs(projects) do if it.category == c and it.name == n then sel.projects = k end end
    end
    Player.refresh()
    if not (Player.song and Player.song.id == id) then
      for k, s in ipairs(Player.project and Player.project.songs or {}) do
        if s.id == id then Player.select_song(k) sel.songs = k end
      end
    end
    if Player.song and Player.song.id == id and Player.song.sections[i] then
      Player.launch(i)
      sel.sections, page = i, 3
    end
    redraw()
  end

  -- PARAMS menu, kept in sync with the web editor's settings page
  local QUANT = { 0, 1, 4, 8, 16 }
  local cur = 3
  for k, b in ipairs(QUANT) do if b == Player.mute_quantize then cur = k end end
  params:add_separator("liveset", "Liveset Manager")
  params:add_option("liveset_mute_quantize", t("p_quantize"), { t("q0"), t("q1"), t("q4"), t("q8"), t("q16") }, cur)
  params:set_action("liveset_mute_quantize", function(k)
    Player.mute_quantize = QUANT[k]
    Player.save_setting("mute_quantize", QUANT[k])
  end)
  params:set_save("liveset_mute_quantize", false)   -- settings.json is the source of truth
  -- snapshots: the morph's curve, and whether a snapshot stored keeps the mutes
  local CURVE = { "linear", "in", "out" }
  local cv = 1
  for k, c in ipairs(CURVE) do if c == Player.snap.curve then cv = k end end
  params:add_option("liveset_snap_curve", t("p_snap_curve"), { t("cv_linear"), t("cv_in"), t("cv_out") }, cv)
  params:set_action("liveset_snap_curve", function(k) Player.set_snap("curve", CURVE[k]) end)
  params:set_save("liveset_snap_curve", false)
  params:add_option("liveset_snap_mutes", t("p_snap_mutes"), { t("no"), t("yes") }, Player.snap.mutes and 2 or 1)
  params:set_action("liveset_snap_mutes", function(k) Player.set_snap("mutes", k == 2) end)
  params:set_save("liveset_snap_mutes", false)
  -- the web editor: up while the script runs, or always (started at boot by the mod)
  local WEB = { "script", "always" }
  params:add_option("liveset_web_editor", t("p_web"), { t("web_script"), t("web_always") }, Web.mode() == "always" and 2 or 1)
  params:set_action("liveset_web_editor", function(k) Player.save_setting("web_editor", WEB[k]) end)
  params:set_save("liveset_web_editor", false)
  Web.start()
  Player.connect()
  projects = Player.list_projects()

  -- devices re-plugged (or moved to other ports): reconnect by name
  local reconnecting = false
  local function reconnect()
    if reconnecting then return end
    reconnecting = true
    clock.run(function()
      clock.sleep(1)
      Player.connect()
      reconnecting = false
      redraw()
    end)
  end
  midi.add = reconnect
  midi.remove = reconnect

  clock.transport.start = function() Player.running = true redraw() end
  -- a build-up's own stop keeps what it set up for the drop
  clock.transport.stop = function()
    Player.running = false
    if not Player.hold then Player.abort_buildup() Player.cancel() end
    redraw()
  end

  -- reopen the last project
  local c, n = Player.last_project()
  if c then
    for i, it in ipairs(projects) do
      if it.category == c and it.name == n and Player.load_project(c, n) then
        sel.projects, page = i, 2
      end
    end
  end

  clock.run(function()
    while true do
      clock.sync(1)
      beat_blink = not beat_blink
      screen_dirty = true
    end
  end)
  -- seconds, not beats: keeps drawing while the MIDI clock is stopped (build-up stop)
  clock.run(function()
    while true do
      clock.sleep(1 / 15)
      if screen_dirty then
        screen_dirty = false
        redraw()
      end
    end
  end)
  redraw()
end

function cleanup()
  if Web.mode() ~= "always" then Web.stop() end
  osc.event = nil
  midi.add = function() end
  midi.remove = function() end
  clock.transport.start = nil
  clock.transport.stop = nil
end
