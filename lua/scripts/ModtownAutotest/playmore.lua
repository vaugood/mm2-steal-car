-- Modtown Madness 2 autotest: more commands for the turn-based play
-- (main.lua's `play`, tools\play.ps1), for playing missions. All of them
-- press real keys; what isn't a key press is said below.
--
--   missions <n>            the career has n missions done (set, no key)
--   set <key> <value>       a config.lua value from now on (true, false, a number)
--   auto <s> [m/s] [away]   the autopilot drives on along line 2's way (away: off from
--                           the cops); ends early 25 m before the stop or when the mission moves on
--   stunts <s> [m/s]        the autopilot past moving cars on purpose
--   chase <s>               after the marked car, F while the crosshair is on it
--   noise <s> [m/s]         as auto, F while the crosshair is on a police car
--   walk <s> [car]          on foot to the mission's place (your car): UP + SPACE, the heading set
--   behind <m>              the car put m behind the marked car, on its way
--   carat <x> <z>           the car put there while you're on foot
--   stars <n>               n stars, 0: called off
--   do <what> <what> ...    keys and the mouse at once, one after the other:
--                           +W down, -W up, W tapped, +ML -ML ML the left button (MR the
--                           right one), m:<dx>,<dy>[,<ms>] the mouse (goes on meanwhile),
--                           2.5 waits, shot:<name>, away:<ms>[,up] another window in
--                           front (up: all let go meanwhile).
--                           Every frame goes to modtown_play_trace.csv
--   mouse <dx> <dy> [ms]    the mouse moved that many steps (real), over 300 ms or so
--   click <left|right> [s]  a mouse button pressed (held for s)
-- After each command: the line-1 messages and line-2 texts since the last one.

local F = { said = {}, lines = {} }
local T, H

local function api() return H.onfootApi() end
local function st() local s = api().jobs.missions.state(); return s, s and s.m end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function carPos() return Player.Car:GetICS():GetPosition() end
local function chaser() return require("scripts/ModtownAutotest/police").chaser end
local function here() return api().isOnFoot() and api().getPosition() or carPos() end
local held = {}
local function key(k, on) if (held[k] or false) ~= on then held[k] = on; T.log("KEYS %s %s", on and "down" or "up", k) end end
local function allUp() for k in pairs(held) do key(k, false) end end

-- where the mission sends you now
local function place(m)
  if not m then return nil end
  if m.case then return api().isOnFoot() and m.case.at or m.case.road end
  if (m.phase == "bag" or m.phase == "case") and m.at then return m.at end
  if m.phase == "meet" and m.spot then return m.spot.kerb end
  if m.dest and m.dest.kerb then return m.dest.kerb end
  if m.phase == "find" or m.phase == "chase" then return api().quarry().pos() end
  return m.cop and m.cop.p
end

local function chasing()
  local pos = {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then pos[#pos + 1] = cop.Car:GetICS():GetPosition() end
  end
  return pos
end

local function drive(secs, vmax, away, each, near)
  local _, m = st()
  local phase, t0, last = m and m.phase, os.clock(), os.clock()
  if not H.pilot.start(not away) then T.log("play: no road for the autopilot") return end
  while os.clock() - t0 < secs do
    local _, now = st()
    if now ~= m or m and m.phase ~= phase then break end
    local p = place(m)
    if near and p and flat(p, here()) < near then break end
    H.pilot.tick(os.clock() - last, vmax, chasing())
    last = os.clock()
    if each then each() end
    coroutine.yield()
  end
  H.pilot.stop()
end

-- F held while the crosshair is on a car of this kind
local shotAt = 0
local function shoot(kind)
  local g = api().gun().state()
  local on = g.target ~= nil and g.target.kind == kind
  local _, m = st()
  local at = place(m)
  -- (the first press draws it)
  if not g.out and at and flat(at, here()) < 60 and os.clock() - shotAt > 1 then shotAt = os.clock(); T.log("KEYS tap F") end
  key("F", on and g.out and true or false)
end

local V = {}
function V.missions(w) api().persist.data().missions = tonumber(w[2]) or 0 end
function V.set(w)
  local x = w[3]
  if x == "true" then x = true elseif x == "false" then x = false else x = tonumber(x) or x end
  T.log("play: %s was %s, now %s", w[2], tostring(H.modCfg[w[2]]), tostring(x))
  H.modCfg[w[2]] = x
end
function V.auto(w)
  local away = w[3] == "away" or w[4] == "away"
  drive(tonumber(w[2]) or 10, tonumber(w[3]) or 18, away, nil, not away and 25 or nil)
end
function V.stunts(w) drive(tonumber(w[2]) or 10, tonumber(w[3]) or 26, true, function() H.pilot.daring(0.4) end) end
function V.noise(w) drive(tonumber(w[2]) or 10, tonumber(w[3]) or 16, #chasing() > 0, function() shoot("cop") end) end
function V.chase(w)
  local _, m = st()
  local phase, t0 = m and m.phase, os.clock()
  chaser().go(4, 16)
  while os.clock() - t0 < (tonumber(w[2]) or 10) do
    local _, now = st()
    if now ~= m or m and m.phase ~= phase and m.phase ~= "chase" then break end
    shoot("quarry")
    coroutine.yield()
  end
  chaser().halt()
end
function V.walk(w)
  local _, m = st()
  local phase, got, t0 = m and m.phase, m and m.got, os.clock()
  local was, wasAt, aside, side = here(), t0, 0, 1
  while os.clock() - t0 < (tonumber(w[2]) or 5) do
    local _, now = st()
    local to = w[3] == "car" and carPos() or place(m)
    if not to or not api().isOnFoot() or now ~= m or m and (m.phase ~= phase or m.got ~= got) then break end
    local p = api().getPosition()
    if w[3] == "car" and flat(p, to) < 2.3 then break end
    -- (stopped by something, your own car mostly: aside for a moment, the other way next time)
    if os.clock() - wasAt > 0.8 then
      if flat(p, was) < 0.6 then aside, side = os.clock() + 1.0, -side end
      was, wasAt = p, os.clock()
    end
    api().setHeading(math.atan(to.x - p.x, to.z - p.z) + (os.clock() < aside and 1.7 * side or 0))
    key("UP", true); key("SPACE", true)
    coroutine.yield()
  end
end
function V.behind(w) chaser().behindIt(tonumber(w[2]) or 60) end
function V.carat(w)
  local x, z = tonumber(w[2]), tonumber(w[3])
  H.CJ.placeCar(Vector3(x, here().y + 0.5, z), Vector3(0, 0, 1))
end
function V.mouse(w)
  local ms = math.min(3000, tonumber(w[4]) or 300)
  T.log("MOUSE move %d %d %d", math.floor(tonumber(w[2]) or 0), math.floor(tonumber(w[3]) or 0), math.floor(ms))
  local t = os.clock()
  while os.clock() - t < ms / 1000 + 0.3 do coroutine.yield() end
end
function V.click(w)
  local b, s = (w[2] or "left"):upper(), math.min(10, tonumber(w[3]) or 0.1)
  T.log("MOUSE down %s", b)
  local t = os.clock()
  while os.clock() - t < s do coroutine.yield() end
  T.log("MOUSE up %s", b)
  while os.clock() - t < s + 0.3 do coroutine.yield() end
end
local BUTTON = { ML = "LEFT", MR = "RIGHT", MM = "MIDDLE" }
local function traceRow(t0)
  local c = Player.CamView.CurrentCamera:GetMatrix()
  local e, z = c:GetRow(3), c:GetRow(2)
  local foot = api().isOnFoot()
  local m = foot and api().getPed():GetMatrix() or Player.Car:GetICS():GetMatrix()
  local p, b = m:GetRow(3), m:GetRow(2)
  local ics = Player.Car:GetICS()
  local top = p + Vector3(0, 1.5, 0)
  local hit = PHYS:Collide(top, e)
  return string.format("%.4f,%d,%.3f,%.3f,%.3f,%.2f,%.3f,%.3f,%.3f,%.2f,%.2f,%.2f,%d,%d", os.clock() - t0, foot and 1 or 0,
    p.x, p.y, p.z, math.deg(math.atan(-b.x, -b.z)), e.x, e.y, e.z, math.deg(math.atan(-z.x, -z.z)),
    math.deg(math.asin(math.max(-1, math.min(1, z.y)))), ics.Velocity:Mag(), hit and 1 or 0, ioMouse.Held and 1 or 0)
end
V["do"] = function(w)
  local rows, t0, i, till = { "t,foot,x,y,z,facing,camx,camy,camz,camyaw,camdown,carspeed,blocked,held" }, os.clock(), 2, 0
  while i <= #w or os.clock() < till do
    while i <= #w and os.clock() >= till do
      local x = w[i]
      i = i + 1
      local sign, k = x:match("^([+-])(%u[%w]*)$")
      local dx, dy, ms = x:match("^m:(-?%d+),(-?%d+),?(%d*)$")
      if sign and BUTTON[k] then T.log("MOUSE %s %s", sign == "+" and "down" or "up", BUTTON[k])
      elseif sign then key(k, sign == "+")
      elseif BUTTON[x] then T.log("MOUSE click %s", BUTTON[x])
      elseif dx then T.log("MOUSE move %s %s %s", dx, dy, ms ~= "" and ms or "100")
      elseif x:match("^shot:") then T.log("SHOT %s", x:sub(6))
      elseif x:match("^away:") then T.log("MOUSE away %s", (x:sub(6):gsub(",", " ")))
      elseif tonumber(x) then till = os.clock() + tonumber(x)
      else T.log("KEYS tap %s", x) end
    end
    local good, row = pcall(traceRow, t0)
    rows[#rows + 1] = good and row or "# " .. tostring(row)
    coroutine.yield()
  end
  local f = io.open("modtown_play_trace.csv", "w")
  if f then f:write(table.concat(rows, "\n"), "\n"); f:close() end
end
function V.stars(w)
  local n = tonumber(w[2]) or 0
  if n == 0 then api().clearWanted() else require("scripts/ModtownMadness/wanted").setStars(n, "test", "Test stars") end
end

-- a coroutine for the command, or nil: not one of these
function F.command(words)
  local fn = V[(words[1] or ""):lower()]
  if not fn then return nil end
  return coroutine.create(function() fn(words) end)
end
function F.resume(co)
  local ok, err = coroutine.resume(co)
  if not ok then T.log("play: %s", tostring(err)) end
  if coroutine.status(co) ~= "dead" then return false end
  allUp()
  chaser().halt()
  return true
end

-- every frame while the game runs
function F.tick()
  if not F.on then F.on = true; api().watchHud(function(text) F.said[#F.said + 1] = tostring(text) end) end
  chaser().tick()
  local js = api().jobs.state()
  local l = api().getWanted() > 0 and "(after the stars) " .. tostring(api().jobs.wantedText()) or tostring(js and js.line)
  if l ~= F.lines[#F.lines] then F.lines[#F.lines + 1] = l end
end

function F.state(add)
  local s, m = st()
  add("SAID %s", #F.said > 0 and table.concat(F.said, " | ") or "-")
  local n = #F.lines
  add("LINES %s", table.concat(F.lines, " | ", math.max(1, n - 7)))
  F.said, F.lines = {}, { F.lines[n] }
  local q = api().quarry()
  add("MISSION %s | last %s | done %d, cash %s, err %s | quarry %s %.0f m | cases %d", m and string.format("%d %s got %s left %s", m.n, tostring(m.phase), tostring(m.got), tostring(m.left)) or "none",
      s.last and s.last.n .. " " .. tostring(s.last.why) or "-", s.done, tostring(api().persist.cash()), tostring(s.err), q.state(), q.dist() or -1,
      (function() local k = 0; for _ in pairs(api().pickups().extras().all) do k = k + 1 end return k end)())
  local g = api().gun().state()
  if g then add("GUN out %s, shots %s, hits %s, target %s", tostring(g.out), tostring(g.shots), tostring(g.hits), g.target and tostring(g.target.kind) or "-") end
  local p = place(m)
  if p then add("GOAL %.0f, %.0f, %.0f, %.0f m off", p.x, p.y, p.z, flat(p, here())) end
end

function F.register(_, t, h) T, H = t, h end

return F
