-- liveset lot 0
-- tests MIDI Digitakt II / Digitone
--
-- E1 : test
-- E2 : pattern cible (bascule)
-- K3 : lancer le test
-- horloge et transport : DT2 maitre
--
-- journal : dust/data/liveset-lot0/journal.txt

local TESTS = { "ECOUTE", "MUTE DT", "MUTE DN", "BASCULE" }
local AIDE = {
  ECOUTE  = { "mute/demute piste 1", "change de pattern,", "tourne un potard :", "tout est journalise" },
  ["MUTE DT"] = { "K3 : CC94 piste 1 DT", "127, 0, 1, 0, 64, 0", "toutes les 2 s", "note ce qui mute" },
  ["MUTE DN"] = { "K3 : CC94 piste 1 DN", "127, 0, 1, 0, 64, 0", "toutes les 2 s", "note ce qui mute" },
  BASCULE = { "lance le DT2 (play)", "K3 : PC au temps 2", "de la mesure suivante", "ecoute la bascule" },
}

local RELAIS = { clock = true, start = true, stop = true, continue = true }
local test = 1
local cible = 1            -- index de pattern 0..127 (1 = A02)
local machines = {}        -- DT / DN -> { port, dev, nom }
local lignes = {}
local transport = false
local debut = 0            -- beat du start
local journal
local occupe = false

local function nom_pattern(i)
  return string.char(65 + math.floor(i / 16)) .. string.format("%02d", i % 16 + 1)
end

local function temps()
  if not transport then return "--" end
  local b = clock.get_beats() - debut
  return string.format("m%d t%.2f", math.floor(b / 4) + 1, b % 4 + 1)
end

local function log(txt)
  local l = string.format("%s %s", temps(), txt)
  print("[lot0] " .. l)
  table.insert(lignes, l)
  if #lignes > 5 then table.remove(lignes, 1) end
  if journal then
    journal:write(os.date("%H:%M:%S ") .. l .. "\n")
    journal:flush()
  end
  redraw()
end

local function decrire(msg)
  local t = msg.type
  if t == "cc" then return string.format("CC%d=%d ch%d", msg.cc, msg.val, msg.ch)
  elseif t == "program_change" then
    return string.format("PC %d (%s) ch%d", msg.val, nom_pattern(msg.val), msg.ch)
  elseif t == "note_on" or t == "note_off" then
    return string.format("%s %d v%d ch%d", t, msg.note, msg.vel, msg.ch)
  end
  return t
end

local function trouver_machines()
  for i = 1, 16 do
    local n = midi.vports[i].name or ""
    local id = nil
    if n:find("Digitakt") then id = "DT" elseif n:find("Digitone") then id = "DN" end
    if id then
      local dev = midi.connect(i)
      machines[id] = { port = i, dev = dev, nom = n }
      dev.event = function(data)
        local msg = midi.to_msg(data)
        -- relais d'horloge : le DT2 est maitre, le DN suit via le Norns
        if id == "DT" and machines.DN and RELAIS[msg.type] then
          machines.DN.dev:send(data)
        end
        if msg.type ~= "clock" then log(id .. " > " .. decrire(msg)) end
      end
      params:set("clock_midi_out_" .. i, 0)
      if id == "DT" then params:set("clock_midi_in", i + 2) end  -- options : all, none, 1..16
      log(id .. " = port " .. i .. " " .. n)
    end
  end
  if not machines.DT then log("DT absent") end
  if not machines.DN then log("DN absent") end
end

local function tous(f)
  for _, m in pairs(machines) do f(m.dev) end
end

-- transport pilote par le DT2
clock.transport.start = function()
  debut = clock.get_beats()
  transport = true
  log("start (DT2)")
end

clock.transport.stop = function()
  transport = false
  log("stop (DT2)")
end

local function test_mute(id)
  local m = machines[id]
  if not m then log(id .. " absent") return end
  for _, v in ipairs({ 127, 0, 1, 0, 64, 0 }) do
    m.dev:cc(94, v, 1)
    log(id .. " < CC94=" .. v .. " ch1")
    clock.sleep(2)
  end
end

local function test_bascule()
  if transport then
    -- attend le temps 2 de la mesure suivante : loin de toute fin de pattern
    clock.sync(4)
    clock.sync(1)
  end
  for id, m in pairs(machines) do
    local ch = params:get("pc_ch_" .. id)
    m.dev:program_change(cible, ch)
    log(id .. " < PC " .. nom_pattern(cible) .. " ch" .. ch)
  end
end

local function lancer()
  if occupe then return end
  occupe = true
  clock.run(function()
    local t = TESTS[test]
    if t == "MUTE DT" then test_mute("DT")
    elseif t == "MUTE DN" then test_mute("DN")
    elseif t == "BASCULE" then test_bascule()
    else log("ecoute : agis sur les machines") end
    occupe = false
  end)
end

function init()
  os.execute("mkdir -p " .. _path.data .. "liveset-lot0")
  journal = io.open(_path.data .. "liveset-lot0/journal.txt", "a")
  journal:write("\n=== " .. os.date("%Y-%m-%d %H:%M:%S") .. " ===\n")
  params:add_separator("liveset_lot0", "liveset lot 0")
  params:add_number("pc_ch_DT", "PC canal DT", 1, 16, 16)
  params:add_number("pc_ch_DN", "PC canal DN", 1, 16, 16)
  params:set("clock_source", 2)  -- midi
  trouver_machines()
  clock.run(function()
    while true do clock.sleep(0.1) redraw() end
  end)
end

function enc(n, d)
  if n == 1 then test = util.clamp(test + d, 1, #TESTS)
  elseif n == 2 then cible = util.clamp(cible + d, 0, 127) end
  redraw()
end

function key(n, z)
  if z == 0 then return end
  if n == 3 then lancer() end
end

function redraw()
  screen.clear()
  screen.level(15)
  screen.move(0, 7)
  screen.text(TESTS[test])
  screen.move(128, 7)
  screen.text_right(temps() .. "  > " .. nom_pattern(cible))
  screen.level(4)
  local l = #lignes == 0 and AIDE[TESTS[test]] or lignes
  for i, txt in ipairs(l) do
    screen.move(0, 16 + i * 9)
    screen.text(txt)
  end
  screen.update()
end

function cleanup()
  clock.transport.start = nil
  clock.transport.stop = nil
  if journal then journal:close() end
end
