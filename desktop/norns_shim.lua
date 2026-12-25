-- The part of the norns API that lib/player.lua uses, for the desktop app: clock
-- (coroutines on beats and seconds), MIDI ports, params, util, _path, include.
-- `host` is the Python engine: time, beats from the MIDI clock, MIDI out, ports.
-- Only numbers and strings cross between Lua and Python (never a table): a clock task
-- runs in a coroutine, and Python touching Lua tables meanwhile corrupts the stack.
-- Only this file and live.lua differ from norns: the player itself is the same file.

local host = ...
-- every host function taken once: looking one up on the Python object at each call
-- (hundreds of times a second) makes lupa hand back the wrong function now and then
local h_now, h_beats, h_beat_sec, h_running = host.now, host.beats, host.beat_sec, host.running
local h_late, h_send, h_scandir = host.late, host.send, host.scandir
local h_clock_port, h_clock_source, h_relay = host.set_clock_port, host.set_clock_source, host.on_relay
local h_read, h_write, h_rename = host.read_file, host.write_file, host.rename
local code_dir, data_dir = host.code_dir, host.data_dir
host = nil

_path = { code = code_dir, data = data_dir }

-- ---------- files ----------
-- Read and written by Python: on Windows, Lua's own functions cannot open a path with an
-- accent, nor rename over an existing file. Only what the player uses.
local File = {}
File.__index = File
function File:read(what)
  if what == "*a" then
    local s = self.text:sub(self.at)
    self.at = #self.text + 1
    return s
  end
  if self.at > #self.text then return nil end
  local stop = self.text:find("\n", self.at, true) or #self.text + 1      -- "*l": one line
  local s = self.text:sub(self.at, stop - 1)
  self.at = stop + 1
  return s
end
function File:write(...)
  for _, s in ipairs({ ... }) do self.out[#self.out + 1] = tostring(s) end
  return self
end
function File:close()
  if self.out then return h_write(self.path, table.concat(self.out)) end
  return true
end

function io.open(path, mode)
  if mode and mode:find("w", 1, true) then return setmetatable({ path = path, out = {} }, File) end
  local text = h_read(path)
  if not text then return nil, path .. ": cannot open" end
  return setmetatable({ text = text, at = 1 }, File)
end
function os.rename(from, to) return h_rename(from, to) or nil end
function dofile(path)
  local text = h_read(path) or error("cannot open " .. path)
  return assert(load(text, "@" .. path))()
end

function include(name)
  return dofile(_path.code .. name .. ".lua")
end

-- ---------- util ----------
util = {}
function util.clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
function util.time() return h_now() end
function util.scandir(dir)
  local out = {}
  for name in (h_scandir(dir) or ""):gmatch("[^\n]+") do out[#out + 1] = name end
  return out
end

-- ---------- clock ----------
-- clock.sync(beat, offset): the next multiple of `beat` (plus offset) on the MIDI
-- clock; clock.sleep(s): seconds. While the MIDI clock is stopped, beats stand still.
local tasks = {}
clock = { transport = {} }

local function resume(task, ...)
  local ok, w = coroutine.resume(task.co, ...)
  if not ok then
    print("clock: " .. tostring(w))
    task.done = true
  elseif coroutine.status(task.co) == "dead" then
    task.done = true
  else
    task.wait = w
  end
end

function clock.run(f, ...)
  local task = { co = coroutine.create(f) }
  tasks[#tasks + 1] = task
  resume(task, ...)
  return task
end

function clock.cancel(task) if task then task.done = true end end
function clock.sleep(s) coroutine.yield({ t = h_now() + s }) end

function clock.sync(b, off)
  off = off or 0
  local now = h_beats()
  local target = math.floor(now / b) * b + b + off
  while target <= now + 1e-9 do target = target + b end
  coroutine.yield({ beat = target })
end

function clock.get_beats() return h_beats() end
function clock.get_beat_sec() return h_beat_sec() end
function clock.get_tempo() return 60 / h_beat_sec() end

-- called by the engine about every millisecond: resume what is due
local Shim = {}
function Shim.tick()
  local now, beats, running = h_now(), h_beats(), h_running()
  local i = 1
  while i <= #tasks do
    local task = tasks[i]
    if task.done then
      table.remove(tasks, i)
    else
      local w = task.wait
      if w and w.t and w.t <= now then
        resume(task)
      elseif w and w.beat and running and w.beat <= beats + 1e-9 then
        h_late(beats - w.beat)     -- how late a beat task wakes, for the clock report
        resume(task)
      end
      i = i + 1
    end
  end
end

function Shim.transport(kind)
  local f = clock.transport[kind]
  if f then f() end
end

-- ---------- MIDI ----------
-- 16 virtual ports, as on norns; the engine fills names and plugs
midi = { vports = {}, add = function() end, remove = function() end }
for i = 1, 16 do midi.vports[i] = { name = "none", connected = false } end

local REALTIME = { [0xF8] = true, [0xFA] = true, [0xFB] = true, [0xFC] = true }
local conns = {}

local function make_conn(i)
  local c = { port = i }
  -- the player relays the master's clock with :send; the engine already does it
  -- (Player.on_relay), so realtime bytes sent this way are dropped here
  function c:send(data)
    if REALTIME[data[1]] then return end
    h_send(i, data[1], data[2], data[3])
  end
  function c:cc(cc, val, ch) h_send(i, 0xB0 + (ch or 1) - 1, cc, val) end
  function c:note_on(n, vel, ch) h_send(i, 0x90 + (ch or 1) - 1, n, vel or 100) end
  function c:note_off(n, vel, ch) h_send(i, 0x80 + (ch or 1) - 1, n, vel or 0) end
  function c:program_change(pc, ch) h_send(i, 0xC0 + (ch or 1) - 1, pc) end
  function c:start() h_send(i, 0xFA) end
  function c:stop() h_send(i, 0xFC) end
  function c:continue() h_send(i, 0xFB) end
  function c:clock() h_send(i, 0xF8) end
  return c
end

function midi.connect(i)
  i = i or 1
  conns[i] = conns[i] or make_conn(i)
  return conns[i]
end

local SYS = { [0xF8] = "clock", [0xFA] = "start", [0xFB] = "continue", [0xFC] = "stop" }
function midi.to_msg(d)
  local s = d[1] or 0
  if SYS[s] then return { type = SYS[s] } end
  local kind, ch = s & 0xF0, (s & 0x0F) + 1
  if kind == 0x90 then return { type = "note_on", note = d[2], vel = d[3], ch = ch } end
  if kind == 0x80 then return { type = "note_off", note = d[2], vel = d[3], ch = ch } end
  if kind == 0xB0 then return { type = "cc", cc = d[2], val = d[3], ch = ch } end
  if kind == 0xC0 then return { type = "program_change", val = d[2], ch = ch } end
  return { type = "other" }
end

function Shim.on_midi(i, b1, b2, b3)
  local c = conns[i]
  if c and c.event then c.event({ b1, b2, b3 }) end
end

-- the engine changed the port list (a device plugged or unplugged)
function Shim.ports(names)   -- one line per slot, empty = free
  local i = 0
  for n in (names .. "\n"):gmatch("([^\n]*)\n") do
    i = i + 1
    if i > 16 then break end
    midi.vports[i].name = n ~= "" and n or "none"
    midi.vports[i].connected = n ~= ""
  end
end

-- the player tells who relays the clock to whom (Player.on_relay): the engine relays
function Shim.on_relay(master, followers)
  h_relay(master or 0, table.concat(followers or {}, ","))
end

-- ---------- params ----------
params = {}
function params:set(k, v)
  if k == "clock_midi_in" then h_clock_port(v - 2)   -- options: all, none, 1..16
  elseif k == "clock_source" then h_clock_source(v)  -- 1 internal, 2 midi
  end
end
function params:get() return nil end
function params:add_separator() end
function params:add_option() end
function params:set_action() end
function params:set_save() end

return Shim
