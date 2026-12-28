-- Modtown Madness 2 autotest: things that happen without you, district names,
-- news and remarks (gta-street branch: streetlife.lua, chatter.lua).
-- Registered from main.lua.
--
--   street to=<mode> [city=london]
--         probe     the engine calls it needs: the sounds loaded, a stand-in police car's lights, two driven cars
--         chase     a runaway and a police car come past you, ignored: they go by and are put away
--         ram       the runaway rammed to a stop: pay
--         ramcop    the police car after it rammed: "Rammed a cop!"
--         snatch    real keys on foot: into the snatcher, the bag, back to its owner
--         keep      the same, the bag kept
--         shot      the snatcher shot with F on foot
--         carhit    the snatcher run into with your car
--         ignore    a snatcher left alone: gone, nothing left behind
--         hotcar    real E: a star, line 2, the garage, the pay; then nothing left behind
--         hotlate   not delivered in time (cfg=hotCarTime:12)
--         hotleft   nobody takes it: put away (cfg=hotCarWait:8)
--         busted    busted in the hot car: over
--         mission   a mission starts in the middle: over
--         natural   nothing forced (cfg=streetFirst:5,streetGap..): one comes by itself, none with stars
--         officer   (car=vpbullet) a police car stolen with E: the officer runs after you and gives up
--         districts each district's middle: the name, a picture
--         names     driving in and out of one: named once; not while wanted; not over a message
--         news      in the car: about what you did, once; not on foot, not without a deed
--         remark    a pedestrian near you about it, once a minute
--         texts     every line at most 30 characters
--         cost      ms a frame of each kind
--         fp        first person and the small map on
--         restart   the level left in the middle of a chase and begun again
--         off       control: every switch off: nothing at all
--   <mode>+<mode>...  one after the other in one run
--   <mode>_x  the same check deliberately broken: it must say RESULT FAIL

local F = {}
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function api() return H.onfootApi() end
local function L() return api().streetlife() end
local function C() return api().chatter() end
local function cfg() return H.modCfg end
local broken = false
local fails = 0
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then fails = fails + 1 end
  return c
end
local function need(c, ...) if not ok(c, ...) then error("stop", 0) end end
local each = nil  -- run every frame while waiting
local function yield() if each then each() end; coroutine.yield() end
local function wait(s) local t = os.clock(); while os.clock() - t < s do yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do
    if fn() then return os.clock() - t end
    yield()
  end
end
local function shot(n) T.log("SHOT %s", n); wait(0.4) end
local function cash() return api().persist.cash() end
local keys = {}
local function key(k, on)
  if (keys[k] or false) ~= on then keys[k] = on; T.log("KEYS %s %s", on and "down" or "up", k) end
end
local function noKeys() for k in pairs(keys) do key(k, false) end end
local function tap(k) T.log("KEYS tap %s", k) end
local hud = {}
local function said(text) for _, h in ipairs(hud) do if h.text:find(text, 1, true) then return h end end end
local function parkedCount() return #api().getParkedCars() end

-- a free camera at `at`, looking from `off` away
local function look(at, off) if api().isOnFoot() then api().setCameraOverride(true) end H.aimFreecam(at + off, at) end
local function lookEnd() if api().isOnFoot() then api().setCameraOverride(false) else Player.CamView:SetCam(Player.NearCam) end end

-- an event now (tries for `s` s)
local function force(kind, s)
  local t = untilTrue(s or 15, function() return L().force(kind) end)
  need(t, "a %s after %.1f s of trying", kind, t or -1)
  return L().state().ev
end
-- over and put away: nothing left of it
local function gone(kind, s, before)
  local t = untilTrue(s, function() return L().state().ev == nil end)
  local st = L().state()
  local out = 0
  for _, e in pairs(st.peds) do if e.out then out = out + 1 end end
  local cars = 0
  for n = 1, 2 do if L().car(n) then cars = cars + 1 end end
  ok(t and out == 0 and cars == 0 and parkedCount() <= before and not api().pickups().extras().all["street-bag"],
     "%s: nothing left after %.1f s (%s): %d people, %d cars, %d parked (%d before)", kind, t or -1, tostring(st.lastWhy), out, cars, parkedCount(), before)
end
local function noError()
  local st = L().state()
  ok(not st.err and not L().lastError and not (C().state() or {}).err, "no errors (%s, %s, %s)", tostring(st.err), tostring(L().lastError), tostring((C().state() or {}).err))
end

-- on foot, real keys: turn towards p and run
local function goTo(p, run)
  local a = api()
  local here, h = a.getPosition(), a.getHeading()
  local want = math.atan(p.x - here.x, p.z - here.z)
  local d = (want - h + math.pi) % (2 * math.pi) - math.pi
  key("LEFT", d > 0.12)
  key("RIGHT", d < -0.12)
  key("UP", math.abs(d) < 0.9)
  key("SPACE", run and math.abs(d) < 0.9)
end
local function outOfCar()
  local at = 0  -- (rolling faster than getting out allows: again)
  need(untilTrue(10, function()
    if not api().isOnFoot() and os.clock() - at > 3 then at = os.clock(); tap("E") end
    return api().isOnFoot() and not api().entryCam().busy() end), "E: out of the car")
  wait(0.3)
end

local function intoCar()
  if not api().isOnFoot() then return end
  local m = Player.Car:GetICS():GetMatrix()
  local r, c = m:GetRow(0), m:GetRow(3)
  local p = c - r * 2.2
  local g = PHYS:Collide(v(p.x, p.y + 2, p.z), v(p.x, p.y - 3, p.z))
  api().placePed(v(p.x, g and g.Point.y or p.y, p.z), math.atan(r.x, r.z))
  wait(0.5)
  tap("E")
  untilTrue(6, function() return not api().isOnFoot() and not api().entryCam().busy() end)
end

local MODE = {}

function MODE.probe()
  local s = L().sounds()
  ok(s.alarm ~= nil, "alarm wave '%s' loaded at the level's start", tostring(cfg().hotCarSound))
  ok(s.siren ~= nil, "siren wave '%s' loaded", tostring(cfg().chaseSiren[string.lower(tostring(MMSTATE.CityName))]))
  if s.alarm then s.alarm:PlayOnce(0.6, 1.0); wait(0.1); T.log("alarm playing: %s", tostring(s.alarm.IsPlaying)) end
  wait(1)
  if s.siren then s.siren:PlayLoop(0.6, 1.0); wait(0.5); ok(s.siren.IsPlaying, "the siren loops"); s.siren:Stop(); wait(0.3); ok(not s.siren.IsPlaying, "and stops") end
  local ev = force("chase")
  wait(1)
  local a, b = L().car(1), L().car(2)
  need(a and b, "two cars of ours on the road at once: '%s' and '%s'", tostring(L().cars()[1].model()), tostring(L().cars()[2].model()))
  local okS, si = pcall(function() return b.Siren end)
  T.log("police stand-in: siren %s, lights %s (%s), on %s", tostring(si), tostring(okS and si and si.HasLights), tostring(okS and si and si.LightCount), tostring(okS and si and si.Active))
  for k = 1, 4 do
    local m = b.Instance:GetMatrix()
    local p, back = m:GetRow(3), m:GetRow(2)
    look(p + back * -8.0, v(back.x * 16 + back.z * 5, 5, back.z * 16 - back.x * 5))
    wait(0.05)
    shot("probe_" .. k)
    wait(1.2)
  end
  lookEnd()
  T.log("after %.0f s: runaway %s %.1f m/s, police car %.0f m behind", ev.t, L().cars()[1].state(), L().cars()[1].speed(), L().car(1) and L().car(2) and flat(L().cars()[1].pos(), L().cars()[2].pos()) or -1)
end

function MODE.chase()
  local n0 = parkedCount()
  local ev = force("chase")
  local gaps, near, v1, log1 = {}, 1e9, 0, 0
  local a, b = L().cars()[1], L().cars()[2]
  if broken then ev.t = 0; b.spawn = function() return false end end
  local taken = 0
  untilTrue(80, function()
    if L().state().ev ~= ev or ev.closing then return true end
    if a.pos() and b.pos() and a.state() ~= "stopped" then
      local d, g = flat(a.pos(), T.carPos()), flat(a.pos(), b.pos())
      near, v1 = math.min(near, d), math.max(v1, a.speed())
      gaps[#gaps + 1] = g
      if d < 45 and taken < 3 and ev.t > log1 then taken, log1 = taken + 1, ev.t + 0.7; T.log("SHOT chase_%d", taken) end
      if ev.t - (F.said or 0) > 4 then F.said = ev.t; T.log("t %.0f: %.0f m from you, gap %.0f, %.0f and %.0f m/s", ev.t, d, g, a.speed(), b.speed()) end
    end
  end)
  table.sort(gaps)
  ok(#gaps > 60 and gaps[#gaps // 2] < 45, "the police car behind it: median gap %.0f m, worst %.0f (%d frames)", gaps[#gaps // 2] or -1, gaps[#gaps] or -1, #gaps)
  ok(near < 40, "it came past you: nearest %.0f m, up to %.0f m/s", near, v1)
  ok(said("police chase") or near > 40, "line 1: '%s'", (said("police chase") or {}).text or "-")
  ok(cash() == F.cash0, "ignored: no pay, no penalty ($%d, %d stars)", cash() - F.cash0, api().getWanted())
  ok(L().state().stats.stopped == 0, "over: %s", tostring(L().state().lastWhy))
  gone("chase", 60, n0)
end

-------------------------------------------------------------------------------
-- the snatcher
-------------------------------------------------------------------------------
-- after the thief until they're down (real keys)
local function catch(ev, s)
  local shots, best = 0, 1e9
  local t = untilTrue(s, function()
    if ev.phase ~= "run" then return true end
    local p, here = ev.thief.pos, api().getPosition()
    local d = flat(p, here)
    best = math.min(best, d)
    if shots < 2 and d < (shots == 0 and 25 or 8) then shots = shots + 1; T.log("SHOT snatch_run_%d", shots) end
    goTo(p + ev.thief.dir * math.min(4, d * 0.4), true)
    if ev.age > 7 and d > 25 and not ev.helped then  -- (they went the other way: once put nearer, the rest is real)
      ev.helped = true
      local q = p + ev.thief.dir * 14
      local g = PHYS:Collide(v(q.x, q.y + 2, q.z), v(q.x, q.y - 3, q.z))
      if g then api().placePed(v(q.x, g.Point.y, q.z), math.atan(-ev.thief.dir.x, -ev.thief.dir.z)); T.log("put 14 m ahead of them") end
    end
  end)
  noKeys()
  return t and ev.phase ~= "run" and not ev.closing, t, best
end

-- how far off the ground our two people get, at worst
local air = 0
local function feet(ev)
  for _, e in ipairs({ ev.thief, ev.victim }) do
    if e.out then
      local p = e.p:GetMatrix():GetRow(3)
      local g = PHYS:Collide(v(p.x, p.y + 1, p.z), v(p.x, p.y - 8, p.z))
      local h = g and math.abs(p.y - g.Point.y) or 9
      if h > air then air = h; F.airAt = string.format("%s, %s", e == ev.thief and "thief" or "owner", ev.phase) end
    end
  end
end

local function caught()
  outOfCar()
  local n0 = parkedCount()
  local ev = force("snatch")
  each = function() feet(ev) end
  if broken and F.mode == "snatch" then cfg().snatchReach = 0 end
  local c, t, best = catch(ev, 40)
  need(c, "they fall %.1f s later (nearest %.1f m, '%s')", t or -1, best, tostring(ev.why))
  wait(0.5)
  shot("snatch_down")
  ok(api().pickups().extras().all["street-bag"], "the bag lies there; line 1 '%s'", (said("dropped the bag") or said("Thief") or {}).text or "-")
  wait(2.6)
  shot("snatch_bag")
  local got = untilTrue(20, function() goTo(ev.bag or api().getPosition(), false); return ev.phase == "carry" end)
  noKeys()
  need(got, "the bag picked up on foot; line 1 '%s'", (said("The bag!") or {}).text or "-")
  return ev, n0
end

function MODE.snatch()
  local ev, n0 = caught()
  wait(0.3)
  local o = ev.victim
  T.log("the owner %.0f m off", flat(o.pos, api().getPosition()))
  local shots = 0
  local t = untilTrue(45, function()
    if ev.closing then return true end
    if shots == 0 and flat(o.pos, api().getPosition()) < 9 then shots = 1; T.log("SHOT snatch_owner") end
    goTo(o.pos, flat(o.pos, api().getPosition()) > 6)
  end)
  noKeys()
  ok(t and L().stats().returned == 1 and cash() - F.cash0 >= 150 and cash() - F.cash0 <= 300, "taken back: +$%d, line 1 '%s'", cash() - F.cash0, (said("Bless you") or {}).text or "-")
  shot("snatch_paid")
  ok(air < 0.5, "their feet on the ground: %.2f m off at worst (%s)", air, tostring(F.airAt))
  T.log("thief %s outfit %s %.0f m off, %s", ev.thief.name, tostring(ev.thief.p.Variant), flat(ev.thief.pos, api().getPosition()), ev.thief.out and "out" or "put away")
  ok(api().getWanted() == 0, "no stars")
  gone("snatch", 75, n0)
end

function MODE.keep()
  if broken then cfg().snatchReturn = 1e9 else cfg().snatchReturn = 8 end
  local ev, n0 = caught()
  local t = untilTrue(14, function() return ev.closing end)
  ok(t and L().stats().kept == 1 and cash() - F.cash0 >= 60 and cash() - F.cash0 <= 120, "kept: +$%d, line 1 '%s'", cash() - F.cash0, (said("Finders") or {}).text or "-")
  gone("snatch", 75, n0)
end

function MODE.shot()
  outOfCar()
  local gun = require("scripts/ModtownMadness/gun")
  local n0 = parkedCount()
  local ev = force("snatch")
  if broken then gun.extra = nil end
  local crimes = #api().crimes()
  local t = untilTrue(35, function()
    if ev.phase ~= "run" then return true end
    local d = flat(ev.thief.pos, api().getPosition())
    goTo(ev.thief.pos, true)
    key("UP", d > 12)
    key("F", d < 28)
    if d < 25 and not ev.pic then ev.pic = true; T.log("SHOT snatch_aim") end
  end)
  noKeys()
  ok(t and ev.why == "shot", "shot with F: down %.1f s later ('%s')", t or -1, tostring(ev.why))
  local list = {}
  for k = crimes + 1, #api().crimes() do list[#list + 1] = api().crimes()[k].kind .. (api().crimes()[k].seen and " (seen)" or "") end
  T.log("crimes: %s; stars %d", table.concat(list, ", "), api().getWanted())
  wait(0.8); shot("snatch_shot")
  L().stop("test")
  gone("snatch", 75, n0)
end

function MODE.carhit()
  local n0 = parkedCount()
  local ev = force("snatch")
  wait(1)
  local at = ev.thief.pos - ev.thief.dir * 13
  H.CJ.placeCar(at, ev.thief.dir)
  wait(0.2)
  local t0 = os.clock()
  key("UP", not broken)
  local t = untilTrue(8, function()
    local m = Player.Car:GetICS():GetMatrix()
    local p, b, r = m:GetRow(3), m:GetRow(2), m:GetRow(0)
    local q = ev.thief.pos
    local e = math.atan(r.x * (q.x - p.x) + r.z * (q.z - p.z), -(b.x * (q.x - p.x) + b.z * (q.z - p.z)))
    key("RIGHT", e > 0.05); key("LEFT", e < -0.05)
    return ev.phase ~= "run"
  end)
  noKeys()
  key("DOWN", true)
  ok(t and ev.why == "your car", "run into with the car after %.1f s ('%s'), %d stars", t or -1, tostring(ev.why), api().getWanted())
  shot("snatch_car")
  noKeys()
  L().stop("test")
  gone("snatch", 75, n0)
end

function MODE.ignore()
  local n0 = parkedCount()
  local ev = force("snatch")
  local x0, d0 = v(ev.thief.pos.x, 0, ev.thief.pos.z), 0
  local last = ev.thief.pos
  each = function() if ev.thief.out then d0 = d0 + math.min(3, flat(ev.thief.pos, last)); last = ev.thief.pos end end
  wait(2.5)
  look(ev.thief.pos + v(0, 1, 0), v(ev.thief.dir.x * 7 + 3, 3, ev.thief.dir.z * 7 - 3))
  wait(0.05); T.log("SHOT ignore_run"); wait(0.3)
  lookEnd()
  local t = untilTrue(60, function() return ev.closing end)
  each = nil
  ok(t and d0 > 60, "they ran %.0f m in %.0f s, then: %s", d0, ev.age, tostring(L().state().lastWhy))
  ok(cash() == F.cash0 and api().getWanted() == 0, "nothing paid, no stars")
  if broken then L().state().peds.x = { out = true } end
  gone("snatch", 75, n0)
end

-------------------------------------------------------------------------------
-- the hot car
-------------------------------------------------------------------------------
local function takeHot()
  outOfCar()
  local ev = force("hotcar")
  local car = ev.entry.car
  local m = car:GetICS():GetMatrix()
  local c, r, b = m:GetRow(3), m:GetRow(0), m:GetRow(2)
  look(c, v(b.x * -6 + r.x * 4, 2.5, b.z * -6 + r.z * 4))
  untilTrue(2, function() return ev.lit end)
  shot("hot_lights")
  lookEnd()
  T.log("a %s ('%s') %.0f m off, %d honks", ev.model, ev.label, flat(c, api().getPosition()), L().stats().honks)
  local side = r * 2.2
  -- (the pavement's side first: the city's traffic is round you on foot now, and
  -- it ran you over on the road's side)
  local kerb = string.lower(tostring(MMSTATE.CityName)) == "london" and -1 or 1
  for _, k in ipairs({ kerb, -kerb }) do
    local p = c + side * k
    if not PHYS:Collide(c + v(0, 1.2, 0) + side * k * 0.6, p + v(0, 1.2, 0)) then
      local g = PHYS:Collide(p + v(0, 2, 0), p - v(0, 3, 0))
      api().placePed(v(p.x, g and g.Point.y or p.y, p.z), math.atan(-r.x * k, -r.z * k))
      break
    end
  end
  untilTrue(20, function() return said("Car alarm") end)
  shot("hot_beside")
  ok(said("Car alarm") ~= nil, "beside it, line 1: '%s'", (said("Car alarm") or {}).text or "-")
  tap("E")
  need(untilTrue(6, function() return ev.phase == "taken" and not api().isOnFoot() end), "E: you have the hot '%s'", tostring(MMSTATE.VehicleName))
  return ev
end

function MODE.hotcar()
  local n0 = parkedCount() + 1  -- (your own car, left)
  if broken then cfg().hotCarStars, cfg().hotCarPay = 0, 0 end
  local ev = takeHot()
  ok(api().getWanted() == 1, "%d star; line 1 '%s'", api().getWanted(), (said("Hot car") or {}).text or "-")
  wait(4); shot("hot_wanted")
  api().clearWanted("test")
  wait(1.2)
  local line = tostring(api().jobs.state().line)
  ok(line:match("^%d:%d%d "), "line 2: '%s'", line)
  ok(#line <= 40, "%d characters", #line)
  H.CJ.setMap(1); wait(1.2)
  line = tostring(api().jobs.state().line)
  ok(#line <= 30, "with the small map: '%s' (%d)", line, #line)
  shot("hot_line_map"); H.CJ.setMap(0)
  ok(L().mapTarget() ~= nil, "the garage on the map")
  local g = ev.garage
  H.CJ.placeCar(g.pos, g.fwd)
  local t = untilTrue(8, function() return ev.closing end)
  local got = cash() - F.cash0
  ok(t and L().stats().sold == 1 and got >= 1000, "sold: +$%d after %.1f s, line 1 '%s'", got, t or -1, (said("Sold") or {}).text or "-")
  shot("hot_sold")
  ok(api().isOnFoot(), "you're out of it")
  ok(not said("Wrong car"), "the car order's garage didn't butt in")
  -- another car, off with you: the sold one goes
  gone("hotcar", 5, n0 + 1)
end

function MODE.hotlate()
  local n0 = parkedCount() + 1
  cfg().hotCarTime = broken and 300 or 12
  local ev = takeHot()
  api().clearWanted("test")
  local t = untilTrue(16, function() return ev.closing end)
  ok(t and said("Buyer gave up"), "%.0f s: '%s'; still in '%s', on foot %s", t or -1, (said("Buyer") or {}).text or "-", tostring(MMSTATE.VehicleName), tostring(api().isOnFoot()))
  ok(cash() == F.cash0, "no pay")
  gone("hotcar", 3, n0)
end

function MODE.hotleft()
  local n0 = parkedCount()
  cfg().hotCarWait = 8
  force("hotcar")
  if broken then api().carjack.seen = function() return true end; cfg().hotCarWait = 1e9 end
  wait(3)
  gone("hotcar", 40, n0)
end

function MODE.busted()
  local n0 = parkedCount() + 1
  if broken then local u = L().update; L().update = function(dt) u(dt) end end
  local ev = takeHot()
  wait(1)
  api().forceRespawn("busted")
  local t = untilTrue(3, function() return ev.closing end)
  ok(t and L().state().lastWhy == "busted", "busted in it: %s", tostring(L().state().lastWhy))
  wait(6)
  shot("hot_busted")
  ok(not L().busy() and not tostring(api().jobs.state().line):match("^%d:%d%d "), "line 2 after: '%s'", tostring(api().jobs.state().line))
  gone("hotcar", 5, n0 + 1)
  force("snatch")
  api().forceRespawn("wasted")
  local w = untilTrue(3, function() return L().state().lastWhy == "wasted" end)
  ok(w, "wasted during a snatcher: %s", tostring(L().state().lastWhy))
  wait(6)
  gone("snatch", 75, n0 + 1)
end

function MODE.mission()
  local n0 = parkedCount()
  if broken then L().stop = function() end end
  force("chase")
  wait(2)
  tap("M")
  local t = untilTrue(5, function() return api().jobs.missions.active() end)
  need(t, "M: a mission runs")
  wait(0.3)
  ok(L().state().lastWhy == "mission", "the chase is over: %s", tostring(L().state().lastWhy))
  gone("chase", 60, n0 + 1)
end

function MODE.natural()
  cfg().streetGap = { 4, 6 }
  if broken then cfg().streetKinds = { snatch = 0, hotcar = 0, chase = 0 } end
  L().state().nextIn = 6
  api().crime("cop_ram")
  wait(9)
  ok(api().getWanted() > 0 and not L().state().ev, "%d stars: none for 9 s (next in %.1f)", api().getWanted(), L().state().nextIn)
  api().clearWanted("test")
  local kinds = {}
  for k = 1, 2 do
    local t = untilTrue(40, function() return L().state().ev end)
    local ev = L().state().ev
    need(t, "one by itself after %.0f s: %s", t or -1, ev and ev.kind or "-")
    kinds[k] = ev.kind
    wait(4)
    L().stop("test")
    untilTrue(70, function() return not L().state().ev end)
  end
  ok(kinds[1] ~= kinds[2], "not the same twice: %s, %s", kinds[1], kinds[2])
end

-------------------------------------------------------------------------------
-- the chase, taken part in
-------------------------------------------------------------------------------
-- your car at `gap` m behind car n, going at its speed, and into it (real UP and steering)
local function ramCar(n, ev, s, done)
  local q = L().cars()[n]
  local placed = 0
  return untilTrue(s, function()
    if done() then return true end
    local car = L().car(n)
    if not car then return end
    local m = car:GetICS():GetMatrix()
    local p, b = m:GetRow(3), m:GetRow(2)
    local me = Player.Car:GetICS():GetMatrix()
    local mp, mb, mr = me:GetRow(3), me:GetRow(2), me:GetRow(0)
    if (flat(p, mp) > 22 and os.clock() - placed > 2 or n == 2 and os.clock() - placed > 4) and q.speed() > 6 then
      placed = os.clock()
      H.CJ.placeCar(p + b * 9, v(-b.x, 0, -b.z))
      Player.Car:GetICS().Velocity = v(-b.x, 0, -b.z) * (q.speed() + (n == 1 and 7 or 15))
      return
    end
    local e = math.atan(mr.x * (p.x - mp.x) + mr.z * (p.z - mp.z), -(mb.x * (p.x - mp.x) + mb.z * (p.z - mp.z)))
    key("RIGHT", e > 0.06); key("LEFT", e < -0.06); key("UP", true)
  end)
end

function MODE.ram()
  local n0 = parkedCount()
  local ev = force("chase")
  if broken then cfg().quarryRamStop, cfg().quarryBoxTime = 1e9, 1e9 end
  wait(1.5)
  local t = ramCar(1, ev, 45, function() return ev.stoppedAt or ev.closing end)
  noKeys()
  key("DOWN", true); wait(0.6); noKeys()
  -- (a near miss on the way there pays a little too)
  ok(t and ev.you and cash() - F.cash0 >= cfg().chasePay and cash() - F.cash0 < cfg().chasePay + 100, "stopped after %.0f s (%s): +$%d, line 1 '%s'", t or -1, tostring(L().cars()[1].why()), cash() - F.cash0, (said("You stopped") or {}).text or "-")
  T.log("stars %d, crimes %d", api().getWanted(), #api().crimes())
  shot("ram_stopped")
  wait(4)
  local a, b = L().car(1), L().car(2)
  if a and b then
    local p = a.Instance:GetMatrix():GetRow(3)
    T.log("the police car %.0f m from it, %.1f m/s", flat(p, b.Instance:GetMatrix():GetRow(3)), L().cars()[2].speed())
    look(p, v(9, 6, 9)); wait(0.05); shot("ram_after"); lookEnd()
  end
  wait(5)
  H.placeOnOpenRoad(T)
  local far = T.carPos()
  if ev.p and flat(far, ev.p) < 250 then  -- (still in sight: the farthest district instead)
    local best
    for _, d in ipairs(require("scripts/ModtownMadness/districts")[string.lower(tostring(MMSTATE.CityName))]) do
      if not best or flat(v(d[1], 0, d[2]), ev.p) > flat(v(best[1], 0, best[2]), ev.p) then best = d end
    end
    local s = api().jobs.missions.kerbSpot(v(best[1], 0, best[2]))
    H.CJ.placeCar(s.kerb, s.fwd)
    T.log("(only %.0f m away: to %s, %.0f m)", flat(far, ev.p), best[4], flat(s.kerb, ev.p))
  end
  gone("chase", 60, n0)
end

function MODE.ramcop()
  local ev = force("chase")
  wait(1.5)
  if broken then L().car = function(n) return nil end end
  local t = ramCar(2, ev, 30, function() return api().getWanted() > 0 or broken and ev.t > 12 end)
  noKeys()
  local last = api().crimes()[#api().crimes()]
  ok(t and last and last.kind == "cop_ram", "the police car rammed: %s, %d stars, '%s'", last and last.kind or "no crime", api().getWanted(), (said("Rammed") or {}).text or "-")
  shot("ramcop")
  L().stop("test")
end

-------------------------------------------------------------------------------
-- the officer
-------------------------------------------------------------------------------
function MODE.officer()
  if broken then cfg().officerRuns = false end
  outOfCar()
  local best
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and T.carSpeed(cop.Car) < 0.3 and not cop.InPursuit then
      local m = cop.Car:GetICS():GetMatrix()
      local c, r, b = m:GetRow(3), m:GetRow(0), m:GetRow(2)
      local ahead = PHYS:Collide(c + v(0, 1, 0), c + v(0, 1, 0) - b * 45)
      for _, k in ipairs({ -1, 1 }) do
        local p = c + r * (2.4 * k)
        local g = PHYS:Collide(p + v(0, 2, 0), p - v(0, 3, 0))
        if g and not PHYS:Collide(c + v(0, 1.5, 0) + r * k * 1.2, p + v(0, 1.5, 0)) then
          local s = ahead and ahead.NormalizedDistance or 1
          if not best or s > best.s then best = { i = i, s = s, p = v(p.x, g.Point.y, p.z), h = math.atan(-r.x * k, -r.z * k) } end
        end
      end
    end
  end
  need(best, "a police car standing")
  api().placePed(best.p, best.h)
  wait(0.8)
  tap("E")
  need(untilTrue(8, function() return not api().isOnFoot() and not api().jackInProgress() end), "in police car #%d", best.i)
  local stars = api().getWanted()
  key("UP", true)
  local d, ran = nil, 0
  local from
  local t = untilTrue(14, function()
    for _, x in ipairs(api().carjack.drivers()) do if x.officer then d = x end end
    if T.carSpeed() > 9 then key("UP", false) end
    if d and d.phase == "chase" then
      from = from or d.pos
      if not d.pic then d.pic = true; look(d.pos + v(0, 1, 0), v(5, 3, 5)); wait(0.6); shot("officer_run"); lookEnd() end
      ran = math.max(ran, flat(d.pos, from))
    end
    return d and d.chased and d.phase == "watch"
  end)
  noKeys()
  ok(t and ran > 10, "the officer ran %.0f m, then %s; line 1 '%s'", ran, d and d.phase or "-", (said("Oi!") or {}).text or "(line 1 was busy)")
  if d then look(d.pos + v(0, 1, 0), v(5, 3, 5)); wait(0.1); shot("officer_stops"); lookEnd() end
  ok(stars == 2, "%d stars, as before (now %d)", stars, api().getWanted())
end

-------------------------------------------------------------------------------
-- words
-------------------------------------------------------------------------------
function MODE.districts()
  local city = string.lower(tostring(MMSTATE.CityName))
  local list = require("scripts/ModtownMadness/districts")[city]
  C().free = function() return true end  -- (the order's messages out of the way)
  cfg().districtAgain, C().state().lookIn = 0, 0
  H.placeOnOpenRoad(T)
  if broken then for _, d in ipairs(list) do d[1] = d[1] + 3000 end end
  for n, d in ipairs(list) do
    local s = api().jobs.missions.kerbSpot(v(d[1], 0, d[2]))
    if s then
      H.CJ.placeCar(s.kerb, s.fwd)
      wait(1.4)
      local h = C().state().lastText == d[4]
      ok(h and #d[4] <= 30, "%d: '%s' at %.0f, %.0f (%.0f m from its middle): %s", n, d[4], s.kerb.x, s.kerb.z, flat(s.kerb, v(d[1], 0, d[2])), h and "named" or "not named")
      local at = T.carPos()
      local to = v(d[1] - at.x, 0, d[2] - at.z)
      local l = math.max(1, math.sqrt(to.x ^ 2 + to.z ^ 2))
      local dir = l > 8 and v(to.x / l, 0, to.z / l) or v(s.fwd.x, 0, s.fwd.z)
      H.aimFreecam(at - dir * 45 + v(0, 38, 0), at + dir * 60)
      wait(0.6)
      shot(string.format("d%02d_%s", n, d[4]:gsub("[^%w]", "")))
      lookEnd()
      wait(0.1)
    else ok(false, "%s: no kerb near", d[4]) end
  end
end

function MODE.names()
  local city = string.lower(tostring(MMSTATE.CityName))
  local d = require("scripts/ModtownMadness/districts")[city][city == "sf" and 4 or 7]  -- (London's test road is inside Westminster)
  local s = api().jobs.missions.kerbSpot(v(d[1], 0, d[2]))
  if broken then cfg().districtAgain = 0; cfg().chatterRude = true end
  cfg().packageHints = 0  -- (a package near the spot takes line 1)
  untilTrue(20, function() return C().free() end)
  H.CJ.placeCar(s.kerb, s.fwd)
  wait(2)
  ok(said(d[4]), "in: '%s'", (said(d[4]) or {}).text or "-")
  shot("name")
  hud = {}
  H.placeOnOpenRoad(T); wait(5); hud = {}
  untilTrue(20, function() return C().free() end)
  H.CJ.placeCar(s.kerb, s.fwd); wait(2)
  ok(not said(d[4]), "in again at once: not named")
  -- over a message: dropped
  C().state().named = {}
  H.placeOnOpenRoad(T); wait(4)
  api().hudMessage("A message that stays", 5, "event", "test")
  wait(0.3)
  hud = {}
  H.CJ.placeCar(s.kerb, s.fwd); wait(2)
  ok(not said(d[4]), "line 1 busy: dropped, '%s' stays", tostring(api().hudLine().cur and api().hudLine().cur.text))
  C().state().named = {}
  H.placeOnOpenRoad(T); wait(1)
  api().crime("cop_ram"); hud = {}
  wait(5)
  H.CJ.placeCar(s.kerb, s.fwd); wait(2)
  ok(not said(d[4]), "with %d stars: not named", api().getWanted())
end

function MODE.news()
  cfg().districtNames, cfg().remarks, cfg().newsDelay = false, false, 1
  if broken then cfg().newsGap, cfg().chatterRude = { 0, 0 }, true end
  C().state().newsAt, C().state().deeds = 0, {}
  wait(6)
  local function news() local n = 0; for _, h in ipairs(hud) do if h.text:find("News:", 1, true) then n = n + 1 end end return n end
  ok(news() == 0, "nothing done: no news")
  C().did("jump", { n = 38 })
  local t = untilTrue(20, function() return said("News:") end)
  ok(t and said("38 m"), "after a jump of 38 m: '%s'", (said("News:") or {}).text or "-")
  shot("news")
  api().crime("cop_ram"); wait(1.5); api().clearWanted("test")
  wait(12)
  ok(news() == 1, "%d so far: not a second one yet", news())
  C().state().newsAt = 0
  local t2 = untilTrue(15, function() return news() == 2 end)
  ok(t2, "later, about the rammed cop: '%s'", hud[#hud].text)
  outOfCar()
  C().state().newsAt = 0; hud = {}
  C().did("jump", { n = 25 })
  wait(8)
  ok(news() == 0, "on foot: none")
end

function MODE.remark()
  cfg().districtNames, cfg().news = false, false
  if broken then cfg().remarkGap = 0 end
  outOfCar()
  local function toPed()
    local best, bestD
    for i = 0, AIMAP.NumPedestrians - 1 do
      local p = AIMAP:Pedestrian(i)
      if p and p.State == 0 then local d = flat(p.Position, api().getPosition()); if not bestD or d < bestD then best, bestD = p, d end end
    end
    if best then local q = best.Position; api().placePed(v(q.x + 2.5, q.y, q.z + 1), math.atan(-2.5, -1)) end
    return best
  end
  local function remarked(s)
    return untilTrue(s, function()
      if os.clock() - (F.moved or 0) > 3 then F.moved = os.clock(); toPed() end
      return C().state().stats.remarks > (F.n or 0)
    end)
  end
  need(toPed(), "a pedestrian")
  C().state().fresh, C().state().remarkAt = nil, 0
  untilTrue(15, function() return C().free() end)
  F.n = C().state().stats.remarks
  C().did("jump", { n = 30 })
  local t = remarked(15)
  F.n = C().state().stats.remarks
  T.log("SHOT remark")
  ok(t, "a remark %.1f s later: '%s' from %.0f m", t or -1, tostring(C().state().lastText), C().state().lastRemark and C().state().lastRemark.d or -1)
  wait(4)
  C().did("ped_hit")
  ok(not remarked(10), "a second one within the minute: none")
end

function MODE.texts()
  if broken then C().LINES.jump.news[1] = "News: a car flew %d metres. Nobody knows why" end
  local n, long = 0, {}
  local function test(s)
    n = n + 1
    s = s:gsub("%%d", "188")
    if #s > 30 then long[#long + 1] = s end
  end
  for _, l in pairs(C().LINES) do for _, k in ipairs({ "news", "remark" }) do for _, s in ipairs(l[k] or {}) do test(s) end end end
  for _, city in pairs(require("scripts/ModtownMadness/districts")) do for _, d in ipairs(city) do test(d[4]) end end
  -- (and every quoted text streetlife.lua and carjack.lua show)
  for _, name in ipairs({ "streetlife", "carjack", "chatter" }) do
    local f = io.open("lua/scripts/ModtownMadness/" .. name .. ".lua") or io.open("mods/ModtownMadness/lua/scripts/ModtownMadness/" .. name .. ".lua")
    if f then
      local s = f:read("a"); f:close()
      for line in s:gmatch("[^\r\n]+") do
        local q = line:match("say%('([^']+)'") or line:match('say%("([^"]+)"') or line:match('event%("([^"]+)"') or line:match('event%(string.format%("([^"]+)"')
        if q then test(q) end
      end
    else T.log("(no %s.lua to read)", name) end
  end
  ok(#long == 0 and n > 40, "%d texts, %d longer than 30: %s", n, #long, table.concat(long, " | "))
end

function MODE.cost()
  local function spell(label, s)
    local st = L().stats()
    local a, n = st.ms, st.frames
    st.msMax = 0
    local t0, f = os.clock(), 0
    untilTrue(s, function() f = f + 1 end)
    T.log("RESULT ok cost %s: %.3f ms a frame, worst %.1f (%.0f fps)", label, (st.ms - a) / math.max(1, st.frames - n), st.msMax, f / (os.clock() - t0))
    return (st.ms - a) / math.max(1, st.frames - n)
  end
  spell("nothing on", 5)
  force("chase"); wait(1)
  local c = spell("chase", 12)
  ok(c < (broken and 0 or 1), "the chase %.2f ms", c)
  L().stop("test", true); wait(0.5)
  force("snatch"); wait(0.5)
  c = spell("snatch", 10)
  ok(c < 1, "the snatcher %.2f ms", c)
  L().stop("test", true); wait(0.5)
  outOfCar(); force("hotcar"); wait(0.5)
  c = spell("hot car", 6)
  ok(c < 1, "the hot car %.2f ms", c)
  L().stop("test", true)
end

-- first person and the small map, with a snatcher and a chase
function MODE.fp()
  local n0 = parkedCount()
  H.CJ.setMap(1)
  outOfCar()
  if not broken then tap("C") end
  ok(untilTrue(3, function() return api().isFirstPerson() end), "C: first person")
  local ev = force("snatch")
  catch(ev, 30)
  noKeys(); wait(1)
  ok(ev.phase ~= "run" and not ev.closing, "caught in first person ('%s')", tostring(ev.why))
  if ev.bag then local b, me = ev.bag, api().getPosition(); api().placePed(me, math.atan(b.x - me.x, b.z - me.z)) end
  wait(1.5); shot("fp_bag")
  for _, h in ipairs(hud) do if #h.text > 30 and not h.text:find("order") then T.log("(long: %s)", h.text) end end
  L().stop("test", true)
  tap("C"); wait(0.5)
  H.CJ.setMap(0)
  gone("snatch", 2, n0 + 1)
end

function MODE.off()
  if not broken then ok(cfg().streetLife == false and cfg().chatter == false, "streetLife, chatter off") end
  L().state().nextIn = 0
  C().did("jump", { n = 38 })
  local d = require("scripts/ModtownMadness/districts")[string.lower(tostring(MMSTATE.CityName))][4]
  local s = api().jobs.missions.kerbSpot(v(d[1], 0, d[2]))
  H.CJ.placeCar(s.kerb, s.fwd)
  wait(15)
  local gun = require("scripts/ModtownMadness/gun")
  ok(not L().state().ev and L().stats().frames == 0 and C().state().stats.said == 0 and not gun.extra and not said(d[4]), "15 s: no event, no words (%d frames, %d said)", L().stats().frames, C().state().stats.said)
end

-- the level left in the middle of a chase and begun again (a new Lua state)
function MODE.restart()
  local mark = "modtown_street_restart.txt"
  local f = io.open(mark)
  if f then
    f:close(); os.remove(mark)
    if broken then force("chase"); wait(1) end
    ok(not L().state().ev and parkedCount() == 0 and L().stats().chase == nil, "begun again: no event, no cars left over (next in %.0f s)", L().state().nextIn)
    ok(L().sounds().alarm and L().sounds().siren, "the sounds are there again")
    force("chase"); wait(3)
    ok(L().car(1) and L().car(2), "a chase in the new level")
    L().stop("test", true)
    return
  end
  force("chase"); wait(3)
  f = io.open(mark, "w"); f:write("x"); f:close()
  T.log("ending the level (Game:BeDone)")
  Game:BeDone()
  wait(60)
end

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.street = {
    { at = 30, run = function()
        F.modes = os.getenv("MODTOWN_TEST_TO") or "chase"
        F.mode = F.modes
        api().watchHud(function(text, secs) hud[#hud + 1] = { text = text, at = os.clock(), secs = secs }; T.log("line 1: '%s'", text) end)
        if F.mode ~= "districts" then H.placeOnOpenRoad(T) end
        F.cash0 = cash()
        co = coroutine.create(function()
          wait(1.5)
          local kept = {}
          -- (what a broken mode changes in the mod is put back before the next)
          local gun = require("scripts/ModtownMadness/gun")
          for _, m in ipairs({ cfg(), L(), C(), api().carjack, L().cars()[1], L().cars()[2] }) do
            local t = {}
            for k, x in pairs(m) do t[k] = x end
            kept[#kept + 1] = { m, t }
          end
          local extra = gun.extra
          for mode in F.modes:gmatch("[^+]+") do
          broken = mode:sub(-2) == "_x"
          F.mode = broken and mode:sub(1, -3) or mode
          T.log("street: %s%s", F.mode, broken and " (deliberately broken)" or "")
          if F.ran then  -- (after another one: as it was)
            for _, x in ipairs(kept) do for k, y in pairs(x[2]) do x[1][k] = y end end
            cfg().chatterRude, gun.extra = nil, extra
            each = nil
            L().stop("next", true); api().clearWanted("next"); lookEnd()
            intoCar()
            if F.mode ~= "districts" then H.placeOnOpenRoad(T) end
            wait(1)
            local st = L().stats()
            for k in pairs(st) do st[k] = 0 end
            hud, fails, F.cash0, C().state().named = {}, 0, cash(), {}
          end
          F.ran = true
          local fn = MODE[F.mode]
          if not fn then T.log("RESULT FAIL no mode '%s'", F.mode) return end
          local fine, err = pcall(fn)
          noKeys()
          if not fine and err ~= "stop" then fails = fails + 1; T.log("RESULT FAIL error: %s", tostring(err)) end
          noError()
          local s = L().stats() or {}
          T.log("RESULT %s street %s%s: %d failed; %.3f ms a frame, worst %.1f; chatter %.3f per look, worst %.1f", fails == 0 and "ok" or "FAIL", F.mode, broken and "_x" or "", fails,
                (s.ms or 0) / math.max(1, s.frames or 0), s.msMax or 0, C().state().stats.ms / math.max(1, C().state().stats.frames), C().state().stats.msMax)
          end
        end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co or F.done then return end
        local fine, err = coroutine.resume(co)
        if not fine then T.log("RESULT FAIL error: %s", tostring(err)) end
        if coroutine.status(co) == "dead" then F.done = true; T.log("KEYS release"); T.quit() end
      end },
  }
end

return F
