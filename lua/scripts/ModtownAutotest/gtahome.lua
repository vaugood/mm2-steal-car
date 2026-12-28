-- Modtown Madness 2 autotest: places.lua and home.lua (gta-home branch).
-- Registered from main.lua as gta_home to=<mode>. Real keys, a save file of
-- its own; "again" = the level ended and begun again half way.
--
--   visit    walk in hurt (healed, hint), N, U, first person, wanted, then by car
--   car      a stolen car kept with U, a bust gives it back; again: it stands
--            outside, E, drive
--   swap     another car kept: the old one outside goes
--   bust, bust_wasted, bust_cop (a police car)   the kept car is given back and not outside as well
--   bad      a save with a car and a person there aren't
--   buy      a car bought at a garage; again: outside home
--   person   four exits, WASTED, again: the same person
--   markers  shots of the markers, the map; hidden for a mission (_broken: must FAIL)
--   cost     ms a frame
--   off      with cfg=home:false,places:false,newPedEachExit:true: as 0.3.20
--   survey   candidate homes, a shot of each
-- Broken on purpose, must FAIL: visit cfg=home:false; car, swap, bust, buy
-- cfg=homeKeepCar:false; person cfg=newPedEachExit:true; markers cfg=places:false;
-- off without its cfg.

local F = {}
local T, H, co
local persist = require("scripts/ModtownMadness/persist")
local FLAG = "modtown_gtahome_flag.txt"

local function v(x, y, z) return Vector3(x, y, z) end
local function api() return H.onfootApi() end
local function home() return api().home() end
local function places() return api().places() end
local function to() return os.getenv("MODTOWN_TEST_TO") or "visit" end
local failed = 0
local function check(c, fmt, ...)
  if not c then failed = failed + 1 end
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  return c
end
local function need(c, fmt, ...) if not check(c, fmt, ...) then error("stop", 0) end end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do
    if fn() then return os.clock() - t end
    coroutine.yield()
  end
end
local function shot(n) T.log("SHOT gh_%s", n); wait(0.45) end
local function flat(a, b) local dx, dz = a.x - b.x, a.z - b.z; return math.sqrt(dx * dx + dz * dz) end
local texts = {}
local function said(s) for _, t in ipairs(texts) do if t:find(s, 1, true) then return true end end return false end
local function heading(a, b) return math.atan(b.x - a.x, b.z - a.z) end
local function tap(k) T.log("KEYS tap %s", k); wait(0.8) end
local function city() return string.lower(tostring(MMSTATE.CityName)) end

local function onFootNow()
  if api().isOnFoot() then return end
  T.log("KEYS tap E")
  need(untilTrue(8, function() return api().isOnFoot() and not api().entryCam().busy() end), "on foot")
  wait(0.5)
end

local MODE = {}

-- candidate homes: from the road, looking at the building; and who lives here
local CANDS = {
  sf = { { -1070, 69, -320 }, { -1608, 17, -578 }, { -2001, 41, 170 }, { -1161, 51, 522 }, { -1003, 52, -142 }, { -1138, 41, 1061 },
         { -1237, 51, 420 }, { -739, 38, 0 }, { -1254, 11, -580 }, { -344, 69, -411 }, { -1300, 60, -200 }, { -1500, 40, 100 },
         { -1700, 40, -400 }, { -900, 60, -300 }, { -1400, 40, 700 }, { -600, 40, -300 } },
  london = { { -720, 0, 128 }, { -1054, 0, -407 }, { -770, 0, -159 }, { -598, 0, 181 }, { -775, 0, 207 }, { -267, 5, -578 },
             { -160, 5, -571 }, { -729, 5, -754 }, { 68, 0, 714 }, { 553, 5, -553 }, { -950, 0, 100 }, { -400, 5, -700 },
             { -300, 0, 300 }, { 0, 0, 500 }, { 700, 5, -800 }, { -900, 0, -100 } },
}
function MODE.survey()
  onFootNow()
  T.log("PEOPLE %s: %s", city(), table.concat(home().people(), " "))
  for i, c in ipairs(CANDS[city()]) do
    local s = home().spotAt(v(c[1], c[2], c[3]))
    if s then
      local u = s.walk - s.kerb
      local l = math.sqrt(u.x * u.x + u.z * u.z)
      u = v(u.x / l, 0, u.z / l)
      local near = 1e9
      for _, g in ipairs(api().jobs.garages()) do near = math.min(near, flat(g.pos, s.kerb)) end
      local _, at = api().copsight.lineClear(s.walk + v(0, 1.5, 0), s.walk + v(u.x * 30, 1.5, u.z * 30))
      T.log("CAND %d: kerb %.1f, %.2f, %.1f walk %.1f, %.2f, %.1f; wall %s m, garage %.0f m", i, s.kerb.x, s.kerb.y, s.kerb.z,
            s.walk.x, s.walk.y, s.walk.z, tostring(at), near)
      api().placePed(s.kerb - u * 6, math.atan(u.x, u.z)); wait(0.9)
      shot(string.format("cand%02d", i))
    else T.log("CAND %d: none", i) end
  end
end

-- the level ended and begun again (a new Lua state): MODE.x(true) then
local FILE = "modtown_save_gtahome_test.txt"
local function save(text)
  local h = io.open(FILE, "wb"); h:write("version=1\n" .. (text or "")); h:close()
  persist.useFile(FILE)
end
local function restart()
  local g = io.open(FLAG, "w"); g:write(string.format("%d %s %s", os.time(), to(), city())); g:close()
  T.log("ending the level (Game:BeDone)")
  Game:BeDone()
  wait(60)
end
local function inFile(s)
  local h = io.open(FILE, "rb")
  local t = h and h:read("a") or ""
  if h then h:close() end
  return t:find(s, 1, true) ~= nil
end
local function noCops()
  local c = H.modCfg
  c.alertRange, c.dispatchRange, c.bustTime, c.escapeTime = { 0, 0, 0, 0, 0 }, 0, 999, 999
end
local function paint() return Player.Car.Instance.Variant end

-- on foot `m` m along the pavement from home, then there with real UP
local function spot()
  local s = home().state().spot or home().spotAt(v(table.unpack(H.modCfg.homeSpots[city()], 1, 3)))
  return s, home().pos() or s.walk
end
local function walkHome(m, done)
  local s, p = spot()
  local q = p + s.fwd * m
  api().placePed(q, heading(q, p)); wait(0.8)
  api().setHeading(heading(api().getPosition(), p))
  T.log("KEYS down UP")
  local got = untilTrue(math.abs(m) + 4, done or function() return flat(api().getPosition(), p) < 4 end)
  T.log("KEYS up UP"); wait(0.3)
  return got
end
-- the car up to home with real UP / DOWN from 45 m back
local function driveHome()
  local s, p = spot()
  local lane, dir = H.CJ.approachLine({ pos = s.kerb, fwd = s.fwd, walk = s.walk })
  H.CJ.placeCar(lane - dir * 45, dir); wait(1.5)
  T.log("KEYS down UP")
  local braking
  local got = untilTrue(14, function()
    local c, sp = T.carPos(), T.carSpeed()
    local left = (p.x - c.x) * dir.x + (p.z - c.z) * dir.z
    if not braking and left < sp * sp / 18 then braking = true; T.log("KEYS up UP"); T.log("KEYS down DOWN") end
    -- (along the road, signed: a hitch at the standstill had it reverse away)
    local vel = Player.Car:GetICS().Velocity
    return braking and vel.x * dir.x + vel.z * dir.z < 0.8
  end)
  T.log("KEYS up UP"); T.log("KEYS up DOWN"); T.log("KEYS down SPACE")
  T.log("drove home: %.1f m from it", flat(T.carPos(), p))
  return got and flat(T.carPos(), p) < H.modCfg.homeRadius
end
local function look()
  local n, c = api().getPedVariant()
  return string.format("%s:%s", tostring(api().getPedName()), tostring(n)), c
end

function MODE.visit()
  save()
  onFootNow(); noCops()
  api().setHealth(40); texts = {}
  walkHome(18)
  check(api().getHealth() == 100 and said("Home. Good as new"), "walked in: health %.0f, %s", api().getHealth(), table.concat(texts, " | "))
  shot("visit_in")
  need(untilTrue(8, function() return said("N: clothes") end), "the hint"); wait(0.3); shot("visit_hint")
  local a = look()
  tap("N"); shot("visit_n1"); local b = look()
  tap("N"); shot("visit_n2")
  tap("U"); shot("visit_u"); local c = look()
  check(a ~= b and b ~= c and a:match("^[^:]+") == b:match("^[^:]+") and a:match("^[^:]+") ~= c:match("^[^:]+"), "N other clothes, U another person: %s, %s, %s", a, b, c)
  check(inFile("you=" .. c .. "\n"), "in the file: %s", c)
  check(not said("Only at a garage"), "the shop says nothing here")
  T.log("KEYS down UP"); wait(1.0); T.log("KEYS up UP"); shot("visit_walk")
  tap("C"); tap("N"); shot("visit_first"); check(api().isFirstPerson() and look() ~= c, "first person: N works, %s", (look())); tap("C")
  texts = {}
  -- wanted
  local _, p = spot()
  walkHome(18, function() return flat(api().getPosition(), p) < 13 end)
  api().raiseWanted("test"); wait(0.5); api().setHealth(40); texts = {}
  T.log("KEYS down UP"); untilTrue(6, function() return flat(api().getPosition(), p) < 5 end); T.log("KEYS up UP")
  wait(0.8)
  check(api().getWanted() > 0 and api().getHealth() == 40 and said("Not with cops on your tail"), "wanted: health %.0f, %s", api().getHealth(), table.concat(texts, " | "))
  local d = look(); tap("N"); shot("visit_wanted"); check(look() == d, "wanted: N does nothing")
  api().clearWanted("Lost them"); wait(1)
  check(api().getHealth() == 100, "the stars gone: health %.0f", api().getHealth())
  -- in a car
  api().setHealth(50); T.log("KEYS release")
  local s = spot()
  local far = p + s.fwd * 20
  api().placePed(far, 0); wait(0.4)
  local cp = Player.Car.Instance:GetMatrix()
  local r = cp:GetRow(3) - cp:GetRow(0) * 2.2
  api().placePed(r, 0); wait(0.5); tap("E")
  need(untilTrue(6, function() return not api().isOnFoot() and not api().entryCam().busy() end), "in the car")
  api().setHealth(50); texts = {}
  check(driveHome(), "drove in"); wait(1)
  check(api().getHealth() == 100, "stopped in the car: health %.0f, %s", api().getHealth(), table.concat(texts, " | ")); shot("visit_car")
  wait(3); check(not said("U: keep"), "no offer to keep the car you started in")
end

-- a traffic car, taken at once (the theft itself is tested elsewhere)
local function steal()
  local was = api().getCarName()
  for _ = 1, 20 do
    local me, best, bd = api().getPosition(), nil, 1e9
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local a = AIMAP:Vehicle(i)
      if a and a.Instance.Flags ~= 0 then
        local d = a:GetMatrix():GetRow(3):Dist(me)
        if d < bd then best, bd = a, d end
      end
    end
    if best then
      local m = best:GetMatrix()
      api().placePed(m:GetRow(3) + m:GetRow(0) * (best.RSideDistance + 0.8), 0); coroutine.yield()
      api().enterCar(); wait(0.5)
      if not api().isOnFoot() and api().getCarName() ~= was then return true end
    end
    wait(0.5)
  end
end

function MODE.car(again)
  if not again then
    save()
    onFootNow(); noCops()
    need(steal(), "a stolen car: %s", api().getCarName())
    if api().getWanted() > 0 then api().clearWanted("test") end
    wait(1); texts = {}
    need(driveHome(), "drove it home")
    need(untilTrue(8, function() return said("U: keep this car") end), "the offer: %s", table.concat(texts, " | ")); wait(0.3); shot("car_offer")
    local mine = api().getCarName() .. ":" .. paint()
    tap("U"); shot("car_kept")
    check(persist.extra("car_" .. city()) == mine and inFile("car_" .. city() .. "=" .. mine .. "\n"), "kept: %s", mine)
    tap("U"); check(said("It's yours already"), "again: %s", table.concat(texts, " | "))
    T.log("KEYS up SPACE")
    api().forceRespawn("busted"); wait(0.5)
    need(untilTrue(12, function() return not api().respawnPending() end), "bust over"); wait(1.5)
    check(api().getCarName() .. ":" .. paint() == mine, "a bust gives it back: %s:%d", api().getCarName(), paint())
    local me = api().getPosition(); api().setHeading(heading(me, T.carPos())); wait(0.7); shot("car_bust")
    return restart()
  end
  local want = persist.extra("car_" .. city())
  local e = home().parkedCar()
  need(e ~= nil, "outside home at the start: %s", tostring(want))
  check(e.basename .. ":" .. e.variant == want and api().getCarName() ~= e.basename, "it is %s:%d, you start in your '%s'", e.basename, e.variant, api().getCarName())
  onFootNow()
  local _, p = spot()
  local c = e.car:GetICS():GetPosition()
  local q = p + (p - c) * 0.5
  api().placePed(q, heading(q, c)); wait(1.5)
  local c2 = e.car:GetICS():GetPosition()
  T.log("the car: %.1f m from home, moved %.2f m while settling", flat(c2, p), flat(c, c2)); shot("car_outside")
  api().placePed(p - (c - p) * 1.2, heading(p, c)); wait(1); shot("car_outside2")
  api().placePed(q, heading(q, c)); wait(0.5)
  local m = e.car:GetICS():GetMatrix()
  local r = c2 - m:GetRow(0) * (e.car.CarSim.Size.x / 2 + 1.0)
  api().placePed(r, heading(r, c2)); wait(0.5); tap("E")
  need(untilTrue(6, function() return not api().isOnFoot() and not api().entryCam().busy() end), "in with E")
  check(api().getCarName() .. ":" .. paint() == want and not home().parkedCar(), "you drive it: %s:%d", api().getCarName(), paint())
  local a = T.carPos()
  T.log("KEYS down UP"); wait(3); T.log("KEYS up UP"); shot("car_drive")
  check(flat(a, T.carPos()) > 8 and api().getWanted() == 0, "it drives: %.0f m, no crime", flat(a, T.carPos()))
end

-- a kept car outside, another one kept: the old one goes
function MODE.swap(again)
  if not again then save("car_" .. city() .. "=vpbug:2\n"); return restart() end
  local e = home().parkedCar()
  need(e and e.basename == "vpbug" and e.variant == 2, "the Beetle outside")
  texts = {}
  need(driveHome(), "home in the '%s'", api().getCarName()); wait(1); shot("swap_before")
  tap("U"); shot("swap_after")
  local left = 0
  for _, q in ipairs(api().getParkedCars()) do if q.basename == "vpbug" then left = left + 1 end end
  check(not home().parkedCar() and left == 0 and inFile("car_" .. city() .. "=" .. api().getCarName() .. ":"), "one slot: %s kept, %d Beetles left: %s", tostring(persist.extra("car_" .. city())), left, table.concat(texts, " | "))
end

-- busted: the kept car is with you, not outside as well; the menu's car gone
function MODE.bust(again)
  local model = to():find("cop") and "vpcop" or "vpbug"
  local n = model == "vpbug" and 2 or 0
  if not again then save("car_" .. city() .. "=" .. model .. ":" .. n .. "\n"); return restart() end
  need(home().parkedCar(), "the '%s' outside", model)
  onFootNow(); walkHome(18); wait(0.5)
  api().forceRespawn(to():find("wasted") and "wasted" or "busted"); wait(0.6); texts = {}
  need(untilTrue(12, function() return not api().respawnPending() end), "over"); wait(1.5)
  check(api().getCarName() == model and paint() == n and not home().parkedCar(), "given back %s:%d, outside home: %s", api().getCarName(), paint(), tostring(home().parkedCar()))
  shot("bust")
  walkHome(18); shot("bust_home"); check(api().getHealth() == 100, "home still works")
end

-- a save with a car and a person there aren't
function MODE.bad(again)
  if not again then save("car_" .. city() .. "=nosuchcar:3\nyou=nobody:99\n"); return restart() end
  check(not home().parkedCar() and home().kept() == nil, "no such car: none outside")
  onFootNow(); local a = look()
  check(a:find("^pedmodel_") and persist.extra("you") == a, "no such person: you are %s", a)
  api().forceRespawn("busted"); wait(1); untilTrue(12, function() return not api().respawnPending() end); wait(1)
  check(api().getCarName() == "vpbullet", "a bust gives the menu's car: %s", api().getCarName())
end

function MODE.buy(again)
  local key = "car_" .. city()
  if not again then
    save("cash=20000\n")
    onFootNow(); noCops()
    local g = api().jobs.garages()[1]
    api().placePed(g.walk, heading(g.walk, g.pos)); texts = {}
    need(untilTrue(10, function() return said("U: Nitro") end), "the garage's offer")
    -- (the upgrades come first: on to the first car)
    for _ = 1, 6 do if said("U: New Beetle") then break end; wait(0.6); tap("N"); wait(0.6) end
    need(said("U: New Beetle"), "N: the Beetle: %s", table.concat(texts, " | ")); shot("buy_offer")
    tap("U"); wait(1); shot("buy")
    check(api().getCarName() == "vpbug" and persist.extra(key) == "vpbug:" .. paint() and inFile(key .. "=vpbug"), "bought and kept: %s", tostring(persist.extra(key)))
    return restart()
  end
  local e = home().parkedCar()
  need(e and e.basename .. ":" .. e.variant == persist.extra(key), "the bought car is outside: %s", tostring(persist.extra(key)))
end

function MODE.person(again)
  if not again then save() end
  local first = again and persist.extra("you")
  for k = 1, again and 1 or 4 do
    onFootNow(); shot("person" .. (again and "_again" or k))
    local l = look()
    first = first or l
    check(l == first, "exit %d: %s", k, l)
    if k < 4 and not again then
      tap("E"); need(untilTrue(6, function() return not api().isOnFoot() and not api().entryCam().busy() end), "back in")
      wait(0.5)
    end
  end
  if not again then
    api().forceRespawn("wasted"); wait(1); untilTrue(12, function() return not api().respawnPending() end)
    check(look() == first, "after WASTED: %s", (look()))
    return restart()
  end
end

-- the garages' and home's markers from the road; the map; a mission at the kerb
function MODE.markers()
  onFootNow(); noCops()
  local g = api().jobs.garages()[1]
  local u = g.fwd
  local n0 = places().state().drawn
  for _, d in ipairs({ 6, 20, 50, 100 }) do
    local q = g.walk - u * d
    api().placePed(q, heading(q, g.pos)); wait(1.2); shot("garage" .. d)
  end
  check(places().state().drawn > n0 + 50, "drawn %d times", places().state().drawn - n0)
  for i, h in ipairs(api().jobs.garages()) do
    local q = h.walk - h.fwd * 9
    api().placePed(q, heading(q, h.pos)); wait(1); shot("garage_" .. i)
  end
  local s, p = spot()
  for _, d in ipairs({ 12, 60 }) do
    local q = p - s.fwd * d
    api().placePed(q, heading(q, p)); wait(1.2); shot("home" .. d)
  end
  api().placePed(p, 0); wait(0.8); shot("home_in")
  for _, mode in ipairs({ 1, 2 }) do
    Player.HUD.Map:SetMapMode(mode); wait(1); shot("map" .. mode)
  end
  check((places().state().mapDrawn or 0) > 0, "on the map: %d", places().state().mapDrawn)
  walkHome(18); wait(1); shot("map_line")
  -- a mission whose stop is that kerb
  local ms = api().jobs.missions
  local active, target = ms.active, ms.mapTarget
  local q = g.walk - u * 12
  api().placePed(q, heading(q, g.pos)); wait(0.8)
  check(places().get("garage:" .. g.name).near, "the marker is there")
  ms.active, ms.mapTarget = function() return true end, function() return to():find("broken") and g.pos + v(80, 0, 0) or g.pos + v(5, 0, 0) end
  wait(0.8); shot("mission_hidden")
  check(not places().get("garage:" .. g.name).near and not places().inside("garage:" .. g.name), "hidden while a mission uses the kerb")
  ms.active, ms.mapTarget = active, target
  wait(0.8); check(places().get("garage:" .. g.name).near, "and back")
end

function MODE.cost()
  onFootNow()
  local s, p = spot()
  for _, there in ipairs({ false, true, false, true }) do
    api().placePed(p + s.fwd * (there and 12 or 300), 0); wait(1.5)
    local h, pl, spent, inUpdate, frames = home(), places(), 0, 0, 0
    local a, b = h.update, pl.update
    local function timed(fn) return function(dt) local t = os.clock(); fn(dt); inUpdate = inUpdate + os.clock() - t end end
    h.update, pl.update = timed(a), timed(b)
    pl.timing = function(x) spent = spent + x end
    local t0, kb = os.clock(), collectgarbage("count")
    while os.clock() - t0 < 6 do coroutine.yield(); frames = frames + 1 end
    pl.timing = nil; h.update, pl.update = a, b
    T.log("RESULT COST %s home: frame %.2f ms, drawing %.3f, updates %.3f ms a frame", there and "at" or "far from", (os.clock() - t0) * 1000 / frames,
          spent * 1000 / frames, inUpdate * 1000 / frames)
  end
end

-- everything off (cfg=home:false,places:false,newPedEachExit:true): as before
function MODE.off(again)
  if not again then
    save("car_" .. city() .. "=vpbug:2\n")
    onFootNow()
    api().setHealth(40); texts = {}
    walkHome(18); wait(1); shot("off")
    check(api().getHealth() == 40, "no healing: %.0f", api().getHealth())
    tap("U"); check(said("Only at a garage"), "U: %s", table.concat(texts, " | "))
    check(places().state().drawn == 0 and home().here() == false, "no marker drawn")
    check(persist.extra("you") == nil, "nobody kept")
    return restart()
  end
  check(not home().parkedCar(), "no car outside")
end

function F.register(scenarios, t, h)
  T, H = t, h
  local steps = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false, false
        H.placeOnOpenRoad(T)
        api().watchHud(function(text) texts[#texts + 1] = text; T.log("LINE '%s'", text) end)
        co = coroutine.create(function() 
          local flag = io.open(FLAG, "r")
          local when, rest
          if flag then when, rest = (flag:read("a") or ""):match("^(%d+) (.*)$"); flag:close(); os.remove(FLAG) end
          -- (one left behind by a run that was killed isn't ours)
          local again = rest == to() .. " " .. city() and os.time() - tonumber(when) < 45
          if when and not again then T.log("an old restart flag: ignored") end
          wait(1.5)
          MODE[to():match("^%a+")](again)
        end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local good, err = coroutine.resume(co)
        if coroutine.status(co) == "dead" then
          co = nil
          T.log("KEYS release")
          if not good and err ~= "stop" then T.log("RESULT FAIL gta_home: %s", tostring(err)) end
          T.log("RESULT gta_home %s: %d failed, draw error %s, map error %s", to(), failed, tostring(places().lastError), tostring(places().mapError))
          T.quit()
        end
      end },
  }
  steps.menuTick = function(_, frame)
    if frame % 30 == 0 then T.log("gta_home: menu, frame %d", frame) end
  end
  scenarios.gta_home = steps
end

return F
