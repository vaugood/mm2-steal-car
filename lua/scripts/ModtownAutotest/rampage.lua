-- Modtown Madness 2 autotest: rampages (rampage.lua, gta-rampage branch).
-- Registered from main.lua as rampage to=<mode>. Real keys.
--
--   spots       each marker driven up to: hint, room, nothing else near it
--   skittles / demolition   U, a driver who goes for people / cars until the
--               clock is out: goal, pay once, best score, U: again
--   refuse      no start with stars, on foot, during a job; no mission during a run
--   contacts    M (a contact's job) and U at the same marker, their lines on line 1:
--               nothing of a contact's during a run
--   blast       cars blown up during Demolition
--   ends        a bust, WASTED, the game's reset, jumping out
--   keep        best score and pay over the level's end (a file of its own)
--   cost        ms a frame
--   survey      people and traffic at places all over the city
--   hunt_ped_x:z:dir_...  the driver for 45 s from such places
--
-- Controls, must FAIL: cfg=rampage:false (any), skittles cfg=pedHitMinSpeed:99,
-- demolition cfg=rampageWreck:99, refuse cfg=rampageFree:false and cfg=rampageFreeAfter:0

local F = {}
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function api() return H.onfootApi() end
local function cfg() return H.modCfg end
local function RP() return api().rampage() end
local function st() return RP().state() end
local function save() return api().persist end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local fails = 0
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then fails = fails + 1 end
  return c
end
local function need(c, ...) if not ok(c, ...) then error("stop", 0) end end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do
    if fn() then return os.clock() - t end
    coroutine.yield()
  end
end
local function shot(n) T.log("SHOT rp_%s", n); wait(0.45) end
local keys = {}
local function key(k, on)
  if (keys[k] or false) ~= on then keys[k] = on; T.log("KEYS %s %s", on and "down" or "up", k) end
end
local function noKeys() for k in pairs(keys) do key(k, false) end end
local function tap(k) T.log("KEYS tap %s", k) end
local hud = {}
local function said(text, since) for _, h in ipairs(hud) do if h.at >= (since or 0) and h.text:find(text, 1, true) then return h end end end
local function city() return string.lower(tostring(MMSTATE.CityName)) end

local function peds(p, r)
  local n = 0
  for i = 0, AIMAP.NumPedestrians - 1 do
    local q = AIMAP:Pedestrian(i)
    if q and q.Instance.CurrentRoom ~= 0 and flat(q.Position, p) < r and math.abs(q.Position.y - p.y) < 6 then n = n + 1 end
  end
  return n
end
local function cars(p, r)
  local n = 0
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local a = AIMAP:Vehicle(i)
    if a and api().reactions.live(a) and flat(a:GetMatrix():GetRow(3), p) < r then n = n + 1 end
  end
  return n
end

-------------------------------------------------------------------------------
-- a driver who goes for people (or cars): real UP / DOWN / LEFT / RIGHT
-------------------------------------------------------------------------------
local B = {}
function B.start(what) B.what, B.t, B.lookAt, B.slow, B.back, B.goal = what, os.clock(), 0, 0, 0, nil end
local function target(p, f, r)
  local best, bs
  local function consider(q, vel, i)
    local dx, dz = q.x - p.x, q.z - p.z
    local d = math.sqrt(dx * dx + dz * dz)
    if d > 100 or d < 3 or math.abs(q.y - p.y) > 5 then return end
    local ang = math.abs(math.atan(dx * r.x + dz * r.z, dx * f.x + dz * f.z))
    local s = d + 35 * ang + (B.goal == i and -15 or 0)
    if bs and s >= bs then return end
    if not api().copsight.lineClear(v(p.x, p.y + 1, p.z), v(q.x, q.y + 1, q.z)) then return end
    best, bs = { i = i, q = q, vel = vel }, s
  end
  if B.what == "ped" then
    for i = 0, AIMAP.NumPedestrians - 1 do
      local a = AIMAP:Pedestrian(i)
      if a and a.State ~= 3 and a.Instance.CurrentRoom ~= 0 then consider(a.Position, nil, i) end
    end
  else
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local a = AIMAP:Vehicle(i)
      if a and api().reactions.live(a) and not a.InAccident then
        local m = a:GetMatrix()
        consider(m:GetRow(3), m:GetRow(2) * -(a.Speed or 0), i)
      end
    end
  end
  return best
end
function B.tick(vmax)
  local now = os.clock()
  local m = Player.Car.Instance:GetMatrix()
  local p, f, r = m:GetRow(3), m:GetRow(2) * -1.0, m:GetRow(0)
  local speed = T.carSpeed()
  if now > B.lookAt then B.lookAt = now + 0.25; B.at = target(p, f, r); B.goal = B.at and B.at.i end
  local ang = 0
  if B.at then
    local q = B.what == "ped" and AIMAP:Pedestrian(B.at.i).Position or AIMAP:Vehicle(B.at.i):GetMatrix():GetRow(3)
    local lead = B.at.vel and math.min(1.5, flat(q, p) / math.max(8, speed)) or 0
    local x, z = q.x + (B.at.vel and B.at.vel.x or 0) * lead - p.x, q.z + (B.at.vel and B.at.vel.z or 0) * lead - p.z
    ang = math.atan(x * r.x + z * r.z, x * f.x + z * f.z)
  end
  if now < B.back then
    key("UP", false); key("DOWN", true); key("LEFT", ang > 0.1); key("RIGHT", ang < -0.1)
    return
  end
  B.slow = speed < 1.2 and B.slow + (now - B.t) or 0
  B.t = now
  if B.slow > 1.2 then B.back, B.slow = now + 1.6, 0 end
  local want = math.abs(ang) > 0.9 and 7 or math.abs(ang) > 0.35 and 12 or vmax
  key("DOWN", speed > want + 5)
  key("UP", speed < want)
  key("LEFT", ang < -0.05); key("RIGHT", ang > 0.05)
end

local MODE = {}

-- every 3rd long lane of the city, no two within 160 m: put there, 2.5 s, counted
function MODE.survey()
  local list = {}
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    for side = 0, 1 do
      if n >= 2 and path:GetLaneCount(side) > 0 and path:GetSidewalkCount(side) > 0 then
        local a, b = path:GetLaneVertex(0, 0, side), path:GetLaneVertex(n - 1, 0, side)
        local far = flat(a, b)
        local good = far > 45 and far < 260 and math.abs(a.y - b.y) / far < 0.06
        for _, q in ipairs(list) do if good and flat(q.p, a) < 160 then good = false end end
        if good then list[#list + 1] = { p = a, d = v((b.x - a.x) / far, 0, (b.z - a.z) / far), len = far, lanes = path:GetLaneCount(side) } end
      end
    end
  end
  T.log("SURVEY %d places", #list)
  for k, c in ipairs(list) do
    if k > 75 then break end
    local p = c.p + c.d * 12
    H.CJ.placeCar(p, c.d); wait(1.8)
    local q = p + c.d * 60
    T.log("PLACE %d at %.1f, %.2f, %.1f dir %.0f len %.0f lanes %d: people %d / %d, cars %d / %d", k, p.x, T.carPos().y, p.z,
          math.deg(math.atan(c.d.x, c.d.z)), c.len, c.lanes, peds(q, 60), peds(q, 130), cars(q, 80), cars(q, 160))
  end
end

-- hunt_<ped|car>_<place>_<place>: 40 s of the driver from surveyed places "x:z:dir"
function MODE.hunt()
  local what, rest = to():match("^hunt_(%a+)_(.*)$")
  for x, z, d in rest:gmatch("([%-%d%.]+):([%-%d%.]+):([%-%d]+)") do
    x, z, d = tonumber(x), tonumber(z), math.rad(tonumber(d))
    local g = PHYS:Collide(v(x, 150, z), v(x, -20, z))
    local spot = { id = "test", kind = what == "ped" and "skittles" or "demolition", goal = 99, time = 45, pay = 0, place = "none" }
    H.CJ.placeCar(v(x, g and g.Point.y or 0, z), v(math.sin(d), 0, math.cos(d))); Player.Car:ClearDamage(); wait(1.5)
    st().run = { spot = spot, k = { name = "Hunt", hits = what, verb = "hit", row = "ROW!", colour = "orange" }, left = 45, hold = 3, n = 0, best = 0, paid = true, seen = {}, row = {} }
    B.start(what)
    local t0, at, nshot, last = os.clock(), {}, 0, 0
    local flung = st().stats.flung
    while st().run do
      B.tick(what == "ped" and 17 or 24)
      local r = st().run
      if r.n > last then
        last = r.n; at[#at + 1] = string.format("%.0f", os.clock() - t0)
        if nshot < 3 then nshot = nshot + 1; T.log("SHOT rp_%s_%d_%d", what, math.abs(math.floor(x)), nshot) end
      end
      coroutine.yield()
    end
    noKeys()
    T.log("RESULT hunt %s at %.0f, %.0f: %d in 45 s (at %s), flung %d, stars %d, damage %.2f, people %d, cars %d", what, x, z, last, table.concat(at, " "),
          st().stats.flung - flung, api().getWanted(), Player.Car.CarDamage.DamageAmount / Player.Car.CarDamage.MaxDamage, peds(T.carPos(), 120), cars(T.carPos(), 150))
    if st().err then T.log("RESULT FAIL %s", st().err) end
    if api().getWanted() > 0 then api().clearWanted("test") end
  end
end

-------------------------------------------------------------------------------
-- the feature
-------------------------------------------------------------------------------
local function money() return save().data().cash or 0 end
local function flatDir(s) return v(s.dir.x, 0, s.dir.z) end
local function noCops()
  local c = cfg()
  c.alertRange, c.dispatchRange, c.copReinforceRange = { 0, 0, 0, 0, 0 }, 0, nil
  c.bustTime, c.starEvery, c.escapeTime = 1e9, 1e9, 1e9
end
local function spots(kind)
  local l = {}
  for _, s in ipairs(st().spots) do if not kind or s.kind == kind then l[#l + 1] = s end end
  return l
end
local function fresh() save().data().cash = 1000 end

-- 22 m before the marker, then UP and DOWN until the car stands in it
local function driveUp(s)
  if api().isOnFoot() then modsystem.getMod("modtownmadness").onReset(); wait(0.3) end
  H.CJ.placeCar(s.at - flatDir(s) * 22 + v(0, 0.5, 0), flatDir(s)); Player.Car:ClearDamage()
  Player.Car:GetICS().Velocity = v(0, 0, 0)
  wait(1)
  key("UP", true)
  local there = untilTrue(6, function() return flat(T.carPos(), s.at) < 6.5 end)
  key("UP", false); key("DOWN", true)
  untilTrue(3, function() return T.carSpeed() < 1 end)
  key("DOWN", false); wait(0.3)
  return there
end
local function press() local t = os.clock(); tap("U"); wait(0.5); return t end

function MODE.spots()
  need(#spots() == 4, "%d rampages in %s", #spots(), city())
  for _, s in ipairs(spots()) do
    local near = 1e9
    for _, g in ipairs(api().jobs.garages()) do near = math.min(near, flat(g.pos, s.at)) end
    ok(near > 50, "%s: the nearest garage is %.0f m off", s.id, near)
    H.CJ.placeCar(s.at - flatDir(s) * 22 + v(0, 0.5, 0), flatDir(s)); wait(1.2)
    shot(s.id .. "_far")
    local t = os.clock()
    ok(driveUp(s), "%s: driven up to with the keys", s.id)
    local h = untilTrue(5, function() return said("U: ", t) end)
    ok(h, "%s: its hint: '%s'", s.id, h and said("U: ", t).text or "-")
    shot(s.id .. "_at")
    ok(RP().here() and not RP().busy(), "%s: nothing runs until U", s.id)
  end
end

-- one run with the driver, to the end of the clock: hits, longest line 2
local function drive(kind)
  B.start(kind == "skittles" and "ped" or "car")
  local last, shots, longest, done = 0, 0, 0, false
  while RP().busy() do
    B.tick(kind == "skittles" and 17 or 24)
    local r = st().run
    if r and r.n > last then
      last = r.n
      longest = math.max(longest, #(RP().lineText() or ""))
      if r.done and not done then done = true; T.log("SHOT rp_%s_done", kind)
      elseif shots < 4 and not r.done then shots = shots + 1; T.log("SHOT rp_%s_%d", kind, shots) end
    end
    coroutine.yield()
  end
  noKeys()
  return last, longest
end

local function play(kind)
  noCops(); fresh()
  local s = spots(kind)[tonumber(to():match("(%d+)$")) or 1]
  need(s, "a %s spot", kind)
  driveUp(s); wait(1)
  local cash, most = money(), 0
  -- (a near miss on the way pays too)
  local tricks = require("scripts/ModtownMadness/stunts").state().stats
  local trick0 = tricks.cash
  -- (the driver is no artist: three runs, with U again between them)
  for try = 1, 3 do
    press()
    need(RP().busy(), "U starts %s, run %d", s.id, try)
    if try == 1 then shot(kind .. "_go") end
    local flung = st().stats.flung
    local n, longest = drive(kind)
    most = math.max(most, n)
    local o = st().lastOver
    ok(o and o.why == nil and o.n == n, "run %d: the clock ended it: %d of %d", try, n, s.goal)
    ok(longest <= 30, "line 2 at most %d characters", longest)
    if kind == "skittles" and n > 0 then ok(st().stats.flung - flung >= n * 0.7, "%d of %d sent flying", st().stats.flung - flung, n) end
    shot(kind .. "_over")
    if n >= s.goal then break end
    Player.Car:GetICS().Velocity = v(0, 0, 0); wait(1)
  end
  need(most >= s.goal, "the goal reached: %d of %d", most, s.goal)
  local extra = tricks.cash - trick0
  ok(money() - cash - extra == s.pay, "paid $%d (expected $%d), and $%d for stunts", money() - cash - extra, s.pay, extra)
  local best, paid = RP().record(s.id)
  ok(best == most and paid, "best score kept: %d, paid %s", best, tostring(paid))
  -- (ramming a cop stays a crime during a run, and the driver doesn't look)
  local rammed
  for _, h in ipairs(hud) do if h.text == "Rammed a cop!" then rammed = true end end
  ok(api().getWanted() == 0 or rammed, "stars after it: %d%s", api().getWanted(), rammed and " (it rammed a cop)" or "")
  if api().getWanted() > 0 then api().clearWanted() end
  -- once more, from wherever it ended
  Player.Car:GetICS().Velocity = v(0, 0, 0); wait(1)
  local from = flat(T.carPos(), s.at)
  press(); wait(0.3)
  local r = st().run
  need(r, "U again starts it again (from %.0f m away)", from)
  ok(flat(T.carPos(), s.at) < 22 and r.left > s.time - 2, "back at the start, %.0f m from the marker, %.0f s on the clock", flat(T.carPos(), s.at), r.left)
  shot(kind .. "_again")
  -- the pay comes once: this run's goal set to 1
  r.spot = setmetatable({ goal = 1 }, { __index = s })
  local before, trick1 = money(), tricks.cash
  B.start(kind == "skittles" and "ped" or "car")
  untilTrue(40, function() B.tick(17); return not st().run or st().run.done end)
  noKeys()
  ok(st().run and st().run.done and money() - before == tricks.cash - trick1, "the goal a second time: $%d more, $%d of it for stunts", money() - before, tricks.cash - trick1)
  local n = st().run and st().run.n or 0
  press(); wait(0.3)
  ok(st().run and st().run.n == 0 and st().run.left > s.time - 2, "U in the middle of a run: from the top (had %d, now %s)", n, st().run and st().run.n or "none")
  if st().run then st().run.left, st().run.hold = 0.1, 0 end
  wait(1)
  ok(RP().record(s.id) == best, "a worse score doesn't replace the best: %d", (RP().record(s.id)))
end
function MODE.skittles() play("skittles") end
function MODE.demolition() play("demolition") end

function MODE.refuse()
  noCops(); fresh()
  local s = spots("skittles")[1]
  need(s, "a skittles spot")
  driveUp(s); wait(0.5)
  for _ = 1, 10 do if api().getWanted() < 1 then api().raiseWanted("test") end end
  local t = press()
  ok(not RP().busy() and said("Lose the cops", t), "with a star: '%s'", hud[#hud] and hud[#hud].text or "-")
  shot("refuse_star")
  api().clearWanted("test"); wait(4)
  -- a job
  local M = require("scripts/ModtownMadness/missions")
  local active = M.active
  tap("M"); wait(1.5)
  ok(active(), "M: a mission is on")
  t = press()
  ok(not RP().busy() and said("Finish your job", t), "during a mission: '%s'", hud[#hud] and hud[#hud].text or "-")
  shot("refuse_mission")
  tap("M"); wait(0.8); if active() then tap("M"); wait(1) end
  ok(not active(), "the mission is given up")
  wait(3)
  -- a run: no mission, and what the run asks for is no crime
  driveUp(s); press()
  need(RP().busy(), "now it starts")
  t = os.clock(); tap("M"); wait(1)
  ok(not active() and RP().busy(), "M during a run starts no mission: '%s'", hud[#hud] and hud[#hud].text or "-")
  cfg().crimeNeedsWitness = false
  ok(not api().crime("ped_hit") and api().getHeat() == 0, "a person hit during it is no crime: heat %.0f", api().getHeat())
  ok(api().crime("shooting") and api().getHeat() > 0, "a shot is one as always: heat %.0f", api().getHeat())
  if st().run then st().run.left, st().run.hold = 0.1, 0 end
  wait(0.6)
  local h = api().getHeat()
  ok(not RP().busy() and not api().crime("ped_hit") and api().getHeat() <= h, "nor just after the clock")
  wait(2.5)
  ok(api().crime("ped_hit"), "3 s after it, it is one again")
  cfg().crimeNeedsWitness = true
  wait(0.3); api().clearWanted("test"); wait(1)
  -- on foot
  driveUp(s); tap("E")
  need(untilTrue(6, function() return api().isOnFoot() end), "out of the car")
  wait(4); t = press()
  ok(not RP().busy() and said("You need a car", t), "on foot: '%s'", hud[#hud] and hud[#hud].text or "-")
end

-- M's first press only tells (contacts.lua): the marker's hint, the job and
-- the contact's lines share line 1
function MODE.contacts()
  noCops(); fresh()
  cfg().contactAsk = true
  local C, Q = api().contacts(), api().jobs.missions
  local s = spots("skittles")[1]
  need(s, "a skittles spot")
  local t = os.clock()
  driveUp(s)
  ok(untilTrue(6, function() return said("U: Skittles", t) end), "the marker's hint")
  t = os.clock(); tap("M")
  ok(untilTrue(1, function() return said(C.jobText(1), t) end) and not Q.active(), "M there tells about the mission: '%s'", tostring(hud[#hud].text))
  shot("contacts_job")
  t = press()
  need(RP().busy(), "U takes the rampage, not the mission")
  wait(1); tap("M"); wait(0.6)
  ok(not Q.active() and RP().busy(), "M during it starts nothing: '%s'", hud[#hud].text)
  shot("contacts_run")
  wait(14)
  local who = C.voice(1, C.CAST[1].offer)
  ok(RP().busy() and not said(who, t), "the contact is quiet during the run (%d said, %d dropped)", C.state().stats.said, C.state().stats.dropped)
  ok(tostring(api().jobs.state().line):find("^0:%d%d"), "line 2 is the run's: '%s'", tostring(api().jobs.state().line))
  st().run.left, st().run.hold = 0.1, 0
  t = os.clock(); wait(5)
  -- told already: this M takes it
  tap("M")
  need(untilTrue(2, Q.active), "M after it starts the mission")
  t = press()
  ok(not RP().busy() and said("Finish your job", t), "U during the mission: '%s'", hud[#hud].text)
  wait(2); tap("M"); wait(0.8); if Q.active() then tap("M"); wait(0.8) end
  need(not Q.active(), "given up")
  t = press()
  need(RP().busy(), "U straight after it: a run")
  wait(10)
  ok(not said(C.voice(1, C.CAST[1].quit), t), "what the contact says to that isn't said during the run")
  st().run.left, st().run.hold = 0.1, 0
end

function MODE.ends()
  noCops(); fresh()
  local s = spots("demolition")[1]
  need(s, "a demolition spot")
  local function begin(what)
    if api().isOnFoot() then modsystem.getMod("modtownmadness").onReset(); wait(1) end
    driveUp(s); press()
    need(RP().busy(), "%s: a run is on", what)
    st().run.n = 3
    wait(1)
  end
  for _, kind in ipairs({ "busted", "wasted" }) do
    begin(kind)
    api().forceRespawn(kind); wait(0.7)
    ok(not RP().busy() and st().lastOver.why == kind, "%s ends it (%s)", kind, tostring(st().lastOver.why))
    ok(untilTrue(15, function() return not api().respawnPending() end), "%s: back", kind); wait(2)
    ok(not RP().busy() and st().last == nil and RP().lineText() == nil, "%s: nothing left of it", kind)
  end
  begin("reset")
  modsystem.getMod("modtownmadness").onReset(); wait(0.5)
  ok(not RP().busy() and st().last == nil, "the reset ends it (%s)", tostring(st().lastOver.why))
  begin("on foot"); tap("E")
  need(untilTrue(6, function() return api().isOnFoot() end), "out of the car")
  shot("ends_foot")
  ok(RP().busy() and (RP().lineText() or ""):find("Get back in"), "line 2: '%s'", tostring(RP().lineText()))
  st().run.left, st().run.hold = 0.2, 0; wait(1)
  ok(not RP().busy(), "the clock ends it on foot too")
end

-- cars blown up during Demolition (boom.lua's blast itself, no shooting)
function MODE.blast()
  noCops(); fresh()
  local s = spots("demolition")[1]
  need(s, "a demolition spot")
  driveUp(s); press()
  need(RP().busy(), "a run is on"); wait(1)
  local l = {}
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local a = AIMAP:Vehicle(i)
    local p = a and api().reactions.live(a) and a:GetMatrix():GetRow(3)
    if p and flat(p, T.carPos()) > 40 and flat(p, T.carPos()) < 150 then l[#l + 1] = { i = i, p = v(p.x, p.y, p.z) } end
  end
  need(#l >= 2, "%d cars in reach", #l)
  local function blast(k, mine) api().boom().blast(l[k].p, { what = "traffic", index = l[k].i, byPlayer = mine }); wait(0.3); return st().run.n end
  local a, b, c = blast(1, true), blast(1, true), blast(2, false)
  ok(a == 1 and b == 1 and c == 1, "a car you blew up counts: %d; the same again: %d; one you didn't: %d", a, b, c)
  shot("blast")
end

local FILE, FLAG = "modtown_save_rampage_test.txt", "modtown_rampage_again.txt"
function MODE.keep()
  local g = io.open(FLAG, "r")
  if g and os.time() - (tonumber(g:read("l")) or 0) > 300 then g:close(); g = nil end  -- (a cut-off test's)
  local s = spots("skittles")[1]
  need(s, "a skittles spot")
  if not g then
    local h = io.open(FILE, "wb"); h:write("version=1\n"); h:close()
    save().useFile(FILE); save().setExtra("ramp_" .. s.id, "9 0")
    driveUp(s); press()
    need(RP().busy(), "a run is on")
    st().run.n = 13
    local f = io.open(FLAG, "w"); f:write(tostring(os.time())); f:close()
    T.log("ending the level (Game:BeDone)"); Game:BeDone(); wait(60)
    return
  end
  g:close(); os.remove(FLAG)
  save().useFile(FILE)
  local best = RP().record(s.id)
  ok(best == 13, "the best score of a run cut off by the level's end, read back: %d", best)
  ok(not RP().busy(), "nothing runs in the new level")
  os.remove(FILE)
end

function MODE.cost()
  noCops(); fresh()
  local s = spots("skittles")[1]
  need(s, "a skittles spot")
  local pl = api().places()
  for _, how in ipairs({ "far off", "at the marker", "a run", "at the marker", "a run" }) do
    if how == "far off" then H.placeOnOpenRoad(T) else driveUp(s) end
    if how == "a run" then press(); need(RP().busy(), "a run is on"); B.start("ped") end
    wait(1)
    local R, inside, draw, n, worst = RP(), 0, 0, 0, 0
    local a, line = R.update, R.lineText
    R.update = function(...) local t = os.clock(); a(...); t = os.clock() - t; inside = inside + t; worst = math.max(worst, t) end
    R.lineText = function() local t = os.clock(); local x = line(); inside = inside + os.clock() - t; return x end
    pl.timing = function(x) draw = draw + x end
    local t0 = os.clock()
    while os.clock() - t0 < 8 do if how == "a run" then B.tick(17) end coroutine.yield(); n = n + 1 end
    pl.timing, R.update, R.lineText = nil, a, line
    noKeys()
    ok(inside / n < 0.0005 and draw / n < 0.0005, "cost %s: %.4f ms a frame, worst %.2f, all markers' drawing %.3f, frame %.1f ms", how, inside / n * 1000, worst * 1000,
       draw / n * 1000, (os.clock() - t0) / n * 1000)
    if st().run then st().run.left, st().run.hold = 0.1, 0; wait(0.5) end
  end
end

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.rampage = {
    gameBegins = function()
      local p = require("scripts/ModtownMadness/persist")
      p.useFile(false)
      pcall(function() p.setExtra("you", "nobody:0"); p.setExtra("home_hint", "1") end)  -- (their lines hold line 1)
      return false
    end,
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
        c.streetFirst, c.news, c.remarks, c.districtNames = 1e9, false, false, false
        H.placeOnOpenRoad(T)
        api().watchHud(function(text) hud[#hud + 1] = { text = tostring(text), at = os.clock() }; T.log("HUD '%s'", tostring(text)) end)
        co = coroutine.create(function()
          wait(1.5)
          local mode = to():match("^%a+") or ""
          if not MODE[mode] then T.log("RESULT FAIL no mode '%s'", mode) return end
          local good, err = pcall(MODE[mode])
          noKeys()
          if not good and err ~= "stop" then fails = fails + 1; T.log("RESULT FAIL error: %s", tostring(err)) end
          T.log("RESULT %s rampage %s: %d failed; errors: %s, %s, %s", fails == 0 and "ok" or "FAIL", to(), fails, tostring(st() and st().err),
                tostring(api().places().lastError), tostring(api().screen.lastError))
        end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local good, err = coroutine.resume(co)
        if not good then T.log("RESULT FAIL error: %s", tostring(err)) end
        if coroutine.status(co) == "dead" then co = nil; T.log("KEYS release"); T.quit() end
      end },
  }
end

return F
