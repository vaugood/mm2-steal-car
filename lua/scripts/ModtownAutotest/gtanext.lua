-- Modtown Madness 2 autotest: what the seven gta branches do to each other
-- (gta-next branch). Registered from main.lua.
--
--   gta_next to=<mode>[+<mode>...] [city=london]
--     found by the reviewers
--         shoptwice  U again right after an upgrade, and U before any offer: nothing bought unseen
--         swapcop    (car=vpcop) your police car swapped for a roadblock's: yours isn't one of the block's
--         runsame    (car=vpbullet) a stopped runaway like your own car taken: yours stays
--         shells     a wreck's stand-in used again for a car you left: the next wreck doesn't take it
--         forgotten  a traffic car blown up with no room for a wreck, left 200 m behind: an ordinary car again
--         ownwreck   your burnt-out (and your burning) car left for another: it still is a wreck
--         spared     a tough body's share isn't carried into the next car; knocks past 100 % still count
--         hintidle   at home in a car while line 1 is busy: no files opened every frame
--         hotleave   the hot car left for another one: the job is over
--         hotstar    the hot car taken with a star already: line 1 says so
--         copcar     a street chase's crashed police car taken: a crime
--         bagfall    the bag picked up while the thief still falls: the fall goes on
--         firstcar   the longest frame when an event's first cars are put out
--         hotparts   what putting out a hot car spends its time on
--     only there once the branches are together
--         flash      a cop sees you, then nobody: hudbar's stars flash and its bar fills by heat.lost()
--         gear       vest, health, nitro gauge and a perk's title on the real screen.lua
--         bill       a real bust, then shot: the kept car back, the vest gone, the bill paid
--         streetheat stars during a purse snatching and a street chase; none begins while wanted
--         burnheat   3 stars and your car burning: out with E, the bang, still wanted
--         nextmarks  a mission (real M) beside a garage's and home's marker
--   (needs no save file: the career is in memory only)

local F = {}
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function api() return H.onfootApi() end
local function cfg() return H.modCfg end
local function L() return api().streetlife() end
local function U() return api().upgrades() end
local function BM() return api().boom() end
local function Q() return api().heat end
local function save() return api().persist end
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
local function shot(n) T.log("SHOT gn_%s", n); wait(0.45) end
local keys = {}
local function key(k, on)
  if (keys[k] or false) ~= on then keys[k] = on; T.log("KEYS %s %s", on and "down" or "up", k) end
end
local function noKeys() for k in pairs(keys) do key(k, false) end end
local function tap(k) T.log("KEYS tap %s", k) end
local hud = {}
local function said(text, since) for _, h in ipairs(hud) do if h.at >= (since or 0) and h.text:find(text, 1, true) then return h end end end
local function city() return string.lower(tostring(MMSTATE.CityName)) end
local function ground(p, up) local g = PHYS:Collide(v(p.x, p.y + (up or 2), p.z), v(p.x, p.y - 5, p.z)); return v(p.x, g and g.Point.y or p.y, p.z) end
local function listed(e) for _, q in ipairs(api().getParkedCars()) do if q == e then return true end end return false end
local function carAt(car, p) return flat(car:GetICS():GetPosition(), p) end
local function parkedNear(p, r, model)
  for _, e in ipairs(api().getParkedCars()) do
    if e.basename == model and carAt(e.car, p) < r then return e end
  end
end
local function here3() local p = T.carPos(); return v(p.x, p.y, p.z) end

local function quietCops()
  local c = cfg()
  c.alertRange, c.dispatchRange, c.copReinforceRange = { 0, 0, 0, 0, 0 }, 0, nil
  c.bustTime, c.starEvery, c.escapeTime, c.carSightLoseTime, c.sightLoseTime = 1e9, 1e9, 1e9, 1e9, 1e9
end
local function stars(n) for _ = 1, 10 do if api().getWanted() < n then api().raiseWanted("test") end end end

local function getOut()
  if api().isOnFoot() then return end
  Player.Car:GetICS().Velocity = v(0, 0, 0)
  tap("E")
  need(untilTrue(8, function() return api().isOnFoot() and not api().entryCam().busy() end), "E: out of the car")
  wait(0.3)
end
-- beside car `car` (default: yours) on its left, facing it, then real E
local function getIn(car, name)
  car = car or Player.Car
  local m = car:GetICS():GetMatrix()
  local r, c = m:GetRow(0), m:GetRow(3)
  local side = car.CarSim.Size.x / 2 + 1.0
  local k = -1
  if PHYS:Collide(c + v(0, 1.2, 0), c + v(0, 1.2, 0) - r * (side + 0.5)) then k = 1 end
  api().placePed(ground(c + r * (side * k)), math.atan(-r.x * k, -r.z * k))
  wait(0.5)
  local n = api().carSwitches()
  tap("E")
  local t = untilTrue(8, function() return not api().isOnFoot() and not api().entryCam().busy() end)
  need(t, "E: in %s ('%s', %d changes)", name or "the car", tostring(api().getCarName()), api().carSwitches() - n)
end
-- into a `model` 8 m on, your car left where it stood: its entry
local function changeTo(model)
  local was, old = {}, nil
  for _, e in ipairs(api().getParkedCars()) do was[e] = true end
  api().jobs.missions.spareCar(model); wait(1.2)
  for _, e in ipairs(api().getParkedCars()) do if not was[e] then old = e end end
  need(old and api().getCarName() == model, "in a '%s', your '%s' left behind", tostring(api().getCarName()), tostring(old and old.basename))
  return old
end
-- a traffic car near enough to see, not yet used; its index
local function traffic(near, far, model)
  local p, best, bd = T.carPos(), nil, nil
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local a = AIMAP:Vehicle(i)
    if a and api().reactions.live(a) and not BM().hot("traffic", i) then
      local name = string.lower((a.Instance:GetName():gsub("_[Bb][Oo][Dd][Yy]$", ""):gsub("^([Vv][Pp].-)_[Aa][Mm][Bb]$", "%1")))
      local d = a:GetMatrix():GetRow(3):Dist(p)
      if d > near and d < far and (not model or model == name) and (not bd or d < bd) then best, bd = i, d; F.model = name end
    end
  end
  return best
end
local function blowUp(i)
  local n = BM().state().stats.blasts
  for _ = 1, 40 do
    if BM().hot("traffic", i) then break end
    BM().moreHit("traffic", i)
  end
  return untilTrue(6, function() AIMAP:Vehicle(i):SetSpeedCap(0); return BM().state().stats.blasts > n end)
end
local function force(kind, s)
  local t = untilTrue(s or 20, function() return L().force(kind) end)
  need(t, "a %s after %.1f s of trying", kind, t or -1)
  return L().state().ev
end

local MODE = {}

-------------------------------------------------------------------------------
-- found by the reviewers
-------------------------------------------------------------------------------
function MODE.shoptwice()
  quietCops()
  cfg().carJobs = false
  local d = save().data()
  save().setExtra("up_nitro", "1"); save().setExtra("up_body", nil)
  d.cash = 30000
  getOut()
  local g = api().jobs.garages()[1]
  api().placePed(g.walk, math.atan(g.pos.x - g.walk.x, g.pos.z - g.walk.z))
  need(untilTrue(12, function() return said("U: Tough body") end), "the first offer")
  wait(0.5); tap("U")
  need(untilTrue(2, function() return said("Tough body fitted") end), "U: the tough body, $%d left", d.cash)
  wait(0.35)
  tap("U"); wait(0.6)
  shot("shoptwice")
  ok(d.cash == 25000, "U again %.1f s later: $%d left, line 1 '%s'", 0.35, d.cash, tostring(hud[#hud].text))
  ok(untilTrue(6, function() return said("U: Tank body") end), "the next offer is shown")
  wait(0.4); tap("U"); wait(0.6)
  ok(d.cash == 15000 and U().carDamageScale() == cfg().bodyScale[2], "U with it on the line: the tank body, $%d left", d.cash)
  -- before any offer is up
  api().placePed(g.walk + g.fwd * 60, 0); wait(1.5)
  local t0 = os.clock()
  api().placePed(g.walk, 0); wait(0.35)
  tap("U"); wait(0.5)
  ok(d.cash == 15000, "U %.1f s after coming back: $%d left, line 1 '%s'", 0.35, d.cash, tostring(hud[#hud].text))
  ok(untilTrue(8, function() return said("U: Vest", t0) end), "the vest offered")
  d.cash = 0
end

function MODE.swapcop()
  quietCops()
  cfg().roadBlockCities = { [city()] = true }
  need(api().getCarName():lower():find("cop"), "you drive a '%s'", tostring(api().getCarName()))
  stars(3)
  -- a block right here: a road with room
  local spot
  local best
  for _, e in ipairs(api().jobs.roads.graph().edges) do
    local sp = e.len > 120 and Q().spotAt(e, e.ab, e.len / 2)
    local d = sp and flat(sp.p, T.carPos())
    if d and math.abs(sp.p.y - T.carPos().y) < 25 and (not best or d < best) then spot, best = sp, d end
  end
  need(spot, "a place for a block")
  local p = ground(spot.p - spot.u * 25, 6)
  H.CJ.placeCar(p, spot.u); wait(1)
  untilTrue(15, function() return Q().roomToStop(spot) end)
  need(Q().place(spot, "test"), "a block 25 m ahead")
  wait(0.8)
  getOut()
  local old = here3()
  local b = Q().state().block
  local e = b.entries[1]
  getIn(e.car, "one of its cars")
  wait(0.3)
  local mine = parkedNear(old, 6, "vpcop")
  need(mine, "your old car stands where you left it")
  ok(not mine.keep, "it isn't marked to be kept for good")
  b = Q().state().block
  local inIt = false
  for _, q in ipairs(b and b.entries or {}) do if carAt(q.car, old) < 6 then inIt = true end end
  ok(not inIt and Q().blockCars() == 1, "the block has %d cars, your old one %s", Q().blockCars(), inIt and "among them" or "isn't")
  local lit = mine.car.Siren.Active
  ok(not lit, "its lights are %s", lit and "on" or "off")
  shot("swapcop")
  Q().clearBlock("test"); wait(0.3)
  ok(parkedNear(old, 6, "vpcop"), "the block gone: your old car %s", parkedNear(old, 6, "vpcop") and "still there" or "gone with it")
  api().clearWanted("test")
end

function MODE.runsame()
  quietCops()
  cfg().chaseCars = { "vpbullet" }
  need(api().getCarName() == "vpbullet", "you drive a '%s'", tostring(api().getCarName()))
  local ev = force("chase")
  wait(2)
  local a = L().cars()[1]
  for _ = 1, 40 do if a.state() ~= "stopped" then a.hit() end end
  need(untilTrue(3, function() return a.state() == "stopped" end), "the runaway is stopped: %s", tostring(a.why()))
  local q = a.debug().q
  local c = q.car:GetICS():GetPosition()
  local f = q.car:GetICS():GetMatrix():GetRow(2)
  H.CJ.placeCar(ground(c + f * 14, 3), v(-f.x, 0, -f.z)); wait(1)
  getOut()
  need(untilTrue(15, function() return ev.closing end), "over: %s", tostring(L().state().lastWhy))
  local old = here3()
  getIn(q.car, "the runaway")
  need(parkedNear(old, 6, "vpbullet"), "your own car is where you left it")
  shot("runsame_left")
  H.placeOnOpenRoad(T); wait(2.5)
  local far = flat(T.carPos(), old)
  ok(parkedNear(old, 8, "vpbullet"), "%.0f m away: your own car %s", far, parkedNear(old, 8, "vpbullet") and "still stands there" or "is gone")
end

function MODE.shells()
  quietCops()
  cfg().boomFuse, cfg().boomShells, cfg().maxParkedCars = 0.6, 1, #api().getParkedCars() + 1
  local i = traffic(8, 120)
  need(i, "a traffic car: #%s '%s'", tostring(i), tostring(F.model))
  local model = F.model
  need(blowUp(i), "it blew up"); wait(0.5)
  local e = BM().state().shells[1]
  need(e and e.burnt and listed(e), "its wreck stands there")
  changeTo(model)
  need(not listed(e), "one car left: the wreck made room for it")
  cfg().maxParkedCars = 9
  local mine = changeTo(model == "vpford" and "vpbug" or "vpford")
  need(mine and mine.car == e.car and not mine.burnt, "a '%s' you left, out of the pool: the wreck's own stand-in, no wreck now", model)
  local j = traffic(8, 200)
  need(j and blowUp(j), "another one blew up"); wait(0.5)
  ok(listed(mine), "the '%s' you left %s", model, listed(mine) and "stands there" or "was taken for the old wreck")
end

function MODE.forgotten()
  quietCops()
  cfg().boomFuse, cfg().maxParkedCars = 0.6, 0
  local i = traffic(8, 120)
  need(i and blowUp(i), "traffic #%s blew up", tostring(i))
  local at = AIMAP:Vehicle(i):GetMatrix():GetRow(3)
  at = v(at.x, at.y, at.z)
  ok(BM().hot("traffic", i) and #BM().state().shells == 0, "no wreck of the mod's own: the traffic car is toast")
  -- 230 m off, not so far that the game takes the car away
  local best, bd
  for _, e in ipairs(api().jobs.roads.graph().edges) do
    for _, q in ipairs(e.pts) do
      local d = math.abs(flat(q, at) - 215)
      if math.abs(q.y - at.y) < 12 and (not bd or d < bd) then best, bd = q, d end
    end
  end
  H.CJ.placeCar(ground(best, 5), v(0, 0, 1)); wait(2)
  local a = AIMAP:Vehicle(i)
  local live = a and api().reactions.live(a)
  local p = live and a:GetMatrix():GetRow(3)
  T.log("%.0f m off: the car is %s, %.0f m from where it blew up, %.1f m/s", flat(T.carPos(), at), live and "live" or "pooled", p and flat(p, at) or -1, live and a.Speed or -1)
  ok(live, "the game still has it")
  ok(not BM().hot("traffic", i), "it is an ordinary car again: %s", tostring(not BM().hot("traffic", i)))
end

local function share(car) local d = car.CarDamage; return d.DamageAmount / d.MaxDamage end
function MODE.ownwreck()
  quietCops()
  cfg().boomOwnFuse, cfg().boomOwnCalm = 3, 0
  for _, when in ipairs({ "burnt out", "burning" }) do
    local other = changeTo(when == "burning" and "vpford" or "vpbug")
    getOut()
    if when == "burning" then cfg().boomOwnFuse = 9 end
    local d = Player.Car.CarDamage
    d:AddDamage(d.MaxDamage * 1.02)
    need(untilTrue(3, function() return BM().burning() end), "your car burns")
    local n = BM().state().stats.blasts
    api().placePed(ground(T.carPos() + v(14, 0, 0)), 0)
    if when == "burnt out" then need(untilTrue(6, function() return BM().state().stats.blasts > n end), "and goes off"); wait(2.5) end
    local old, name = here3(), api().getCarName()
    getIn(other.car, "another car")
    if when == "burning" then need(untilTrue(12, function() return BM().state().stats.blasts > n end), "the one you left goes off") end
    wait(1.5)
    local e = parkedNear(old, 12, name)
    need(e, "the '%s' you left is there", name)
    local eye = e.car:GetICS():GetPosition()
    H.aimFreecam(eye + v(7, 3.5, 7), eye); wait(0.3); shot("ownwreck_" .. when:gsub(" ", "")); Player.CamView:SetCam(Player.NearCam)
    ok(e.burnt and share(e.car) > 0.9, "left %s: burnt %s, damage %.2f", when, tostring(e.burnt), share(e.car))
    if when == "burnt out" then Player.Car:ClearDamage(); H.placeOnOpenRoad(T); wait(2) end
  end
end

function MODE.spared()
  local K = require("scripts/ModtownMadness/jobkit")
  quietCops()
  save().setExtra("up_body", "2")
  local other = changeTo("vpford")
  local d = Player.Car.CarDamage
  d:AddDamage(d.MaxDamage * 0.2); wait(0.2)
  local before, spared = K.carDamage(), U().spared()
  need(spared > 0.1, "a knock of 20 %%: the car has %.2f, %.2f was spared, cargo feels %.2f", share(Player.Car), spared, before)
  -- another car, and what a mission reads in the same frame
  getOut()
  local m = other.car:GetICS():GetMatrix()
  api().placePed(ground(m:GetRow(3) - m:GetRow(0) * 1.9), 0); wait(0.4)
  api().enterCar()
  need(api().getCarName() == other.basename, "in the '%s'", tostring(api().getCarName()))
  ok(K.carDamage() < 0.001, "in the same frame the new car's damage reads %.3f", K.carDamage())
  wait(0.5)
  -- a car that took more than a wreck's worth
  d = Player.Car.CarDamage
  local sum = 0
  for _ = 1, 5 do d:AddDamage(d.MaxDamage * 0.22); sum = sum + 0.22; wait(0.1) end
  local a = K.carDamage()
  d:AddDamage(d.MaxDamage * 0.1); wait(0.1)
  local b = K.carDamage()
  ok(b - a > 0.08, "%.2f of knocks taken (the car has %.2f); 0.10 more: cargo feels %.3f -> %.3f", sum, share(Player.Car), a, b)
end

function MODE.hintidle()
  quietCops()
  save().setExtra("car_" .. city(), "vpbug:2")
  changeTo("vpford")
  api().setHealth(50)
  local h = api().home()
  local s = h.state().spot
  local n, frames, real = 0, 0, io.open
  H.CJ.placeCar(s.kerb, s.fwd)
  need(untilTrue(5, function() return said("Home. Good as new") end), "home, and hurt")
  local t0 = os.clock()
  io.open = function(f, ...) if tostring(f):find("vehcarsim") then n = n + 1 end; return real(f, ...) end
  untilTrue(2.4, function() frames = frames + 1 end)
  io.open = real
  ok(n <= 4, "line 1 busy for %.1f s: %d files looked at in %d frames", os.clock() - t0, n, frames)
  ok(untilTrue(8, function() return said("U: keep this car", t0) end), "then the offer")
end

local function takeHot()
  F.mine = api().getCarName()
  getOut()
  local ev = force("hotcar")
  getIn(ev.entry.car, "the hot car")
  need(untilTrue(3, function() return ev.phase == "taken" end), "you have the hot '%s'", ev.model)
  return ev
end
function MODE.hotleave()
  quietCops()
  local ev = takeHot()
  api().clearWanted("test"); wait(1)
  getOut(); wait(2)
  ok(L().busy(), "out of it: still on; line 2 '%s'", tostring(api().jobs.state().line))
  local other
  for _, e in ipairs(api().getParkedCars()) do if e.basename == F.mine and not e.burnt then other = e end end
  getIn(other.car, "the car you came in")
  local t = untilTrue(25, function() return ev.closing end)
  ok(t, "in another car: over after %.1f s ('%s'), line 1 '%s'", t or -1, tostring(L().state().lastWhy), tostring(hud[#hud].text))
  ok(not L().busy(), "the other jobs go on")
  shot("hotleave")
end
function MODE.hotstar()
  quietCops()
  getOut()
  local ev = force("hotcar")
  stars(1); wait(3)
  local t0 = os.clock()
  getIn(ev.entry.car, "the hot car")
  ok(untilTrue(5, function() return said("Hot car!", t0) end), "with %d star(s) already: line 1 '%s'", api().getWanted(), (said("Hot car!", t0) or hud[#hud]).text)
  shot("hotstar")
end

function MODE.copcar()
  quietCops()
  local ev = force("chase")
  need(untilTrue(5, function() return L().cars()[2].debug().q end), "a police car after it"); wait(1)
  local b = L().cars()[2]
  local q = b.debug().q
  local car = q.car
  -- on its side beside you for a moment: crashed
  local m = Player.Car:GetICS():GetMatrix()
  local p = m:GetRow(3) - m:GetRow(2) * 14
  local t = untilTrue(6, function()
    car:GetICS():SetMatrix(Matrix34(0, 1, 0, -1, 0, 0, 0, 0, 1, p.x, p.y + 1, p.z)); car:GetICS().Velocity = v(0, 0, 0)
    return b.state() == "stopped"
  end)
  need(t, "it crashed: %s", tostring(b.why()))
  car:GetICS():SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, p.x, p.y + 0.3, p.z))
  L().stop("test"); wait(1.5)
  getOut()
  local k0 = (api().crimeStats().byKind.cop_car_steal or { committed = 0 }).committed
  getIn(car, "the police car"); wait(0.5)
  local c = api().crimeStats().byKind.cop_car_steal
  ok(api().getCarName():lower():find("cop") and c and c.committed > k0 and api().getWanted() > 0, "in a '%s': %d stars, a police car stolen: %s", tostring(api().getCarName()),
     api().getWanted(), tostring(c ~= nil and c.committed > k0))
  shot("copcar")
end

function MODE.bagfall()
  quietCops()
  getOut()
  local ev = force("snatch")
  local th = ev.thief
  api().placePed(ground(th.pos + th.dir * 3), math.atan(-th.dir.x, -th.dir.z))
  local t = untilTrue(12, function()
    local p, me = th.pos, api().getPosition()
    if ev.phase ~= "run" then return true end
    api().setHeading(math.atan(p.x - me.x, p.z - me.z)); key("UP", true)
    if flat(p, me) > 12 then api().placePed(ground(p + th.dir * 3), 0) end
  end)
  need(t and ev.phase == "down", "they fall")
  local from = v(th.pos.x, 0, th.pos.z)
  local t0 = os.clock()
  noKeys()
  api().placePed(ground(ev.bag), 0)
  need(untilTrue(1, function() return ev.phase == "carry" end), "the bag picked up %.2f s into the fall", os.clock() - t0)
  local most = 0
  untilTrue(1.6 - (os.clock() - t0), function() most = math.max(most, flat(th.pos, from)) end)
  shot("bagfall")
  ok(most < 2.6, "1.6 s after they fell they are %.1f m away (the fall itself is 2 m)", most)
  wait(2.5)
  ok(flat(th.pos, from) > 3, "then up and off: %.1f m", flat(th.pos, from))
end

-- the longest frame and the frame's place when each event's cars are first put out
function MODE.firstcar()
  quietCops()
  getOut(); wait(2)
  for _, kind in ipairs({ "chase", "hotcar" }) do
    local most, last, own = 0, os.clock(), 0
    untilTrue(3, function() local t = os.clock(); most = math.max(most, t - last); last = t end)
    local before = most
    local t = untilTrue(20, function() last = os.clock(); local got = L().force(kind); own = os.clock() - last; return got end)
    most = 0
    untilTrue(1.5, function() local n = os.clock(); most = math.max(most, n - last); last = n end)
    T.log("RESULT ok first %s (%.1f s of trying): %.0f ms to put out; longest frame %.0f ms, %.0f ms before it", kind, t or -1, own * 1000, most * 1000, before * 1000)
    L().stop("test", true); wait(1)
  end
end

-- the hot car's parts: the module's own hooks timed (its first car, then others)
function MODE.hotparts()
  quietCops()
  local D
  for i = 1, 60 do
    local n, val = debug.getupvalue(L().init, i)
    if n == "D" then D = val end
  end
  need(D and D.kerbSpot, "streetlife's hooks")
  local spent, calls, real = {}, {}, {}
  for _, n in ipairs({ "kerbSpot", "kerbClear", "parkCar", "canDrive" }) do
    real[n] = D[n]
    D[n] = function(...)
      local t = os.clock()
      local r = table.pack(real[n](...))
      spent[n], calls[n] = (spent[n] or 0) + os.clock() - t, (calls[n] or 0) + 1
      return table.unpack(r, 1, r.n)
    end
  end
  local worst = 0
  for k = 1, 8 do
    local got, own, frame, tries = false, 0, 0, 0
    untilTrue(20, function()
      spent, calls, tries = {}, {}, tries + 1
      local t = os.clock()
      got = L().force("hotcar"); own = os.clock() - t
      return got
    end)
    local last = os.clock()
    coroutine.yield(); frame = os.clock() - last
    worst = math.max(worst, own)
    local p = {}
    for n, s in pairs(spent) do p[#p + 1] = string.format("%s %.1f (%d)", n, s * 1000, calls[n]) end
    table.sort(p)
    T.log("hot car %d (%s, try %d): %.0f ms in all: %s; the frame %.0f ms", k, got and L().state().ev.model or "none", tries, own * 1000, table.concat(p, ", "), frame * 1000)
    L().stop("test", true); wait(0.8)
  end
  for n, f in pairs(real) do D[n] = f end
  -- the search by itself, from all over
  local t, p = os.clock(), T.carPos()
  for k = 1, 20 do api().home().spotAt(v(p.x + 60 * math.sin(k) * k, p.y, p.z + 60 * math.cos(k) * k)) end
  local each = (os.clock() - t) / 20
  ok(each < 0.005, "a kerb found in %.1f ms (20 searches)", each * 1000)
  ok(worst < 0.03, "a hot car put out in %.0f ms at most", worst * 1000)
end

-------------------------------------------------------------------------------
-- together
-------------------------------------------------------------------------------
local function bar() return api().hudBar.state() end
-- police car #i standing at p, nose along f
local function copAt(i, p, f)
  local cop = AIMAP:Police(i)
  local g = ground(p, 4)
  cop.Car.CarSim.ResetPosition = v(g.x, g.y + 0.5, g.z)
  cop.Car.CarSim.ResetRotation = math.atan(-f.x, -f.z)
  cop:Reset()
  return cop
end
local function released() return untilTrue(12, function() return not api().respawnPending() and not api().outcome.scene() end) end

function MODE.flash()
  local c = cfg()
  c.bustTime, c.starEvery = 1e9, 1e9
  stars(3)
  local m = Player.Car:GetICS():GetMatrix()
  local p, b = m:GetRow(3), m:GetRow(2)
  local cop
  for _ = 1, 4 do
    cop = copAt(0, p - b * 25, b)
    if untilTrue(3, function() return api().copsight.state().seen end) then break end
  end
  wait(0.5)
  need(api().copsight.state().seen and Q().lost() == nil and bar().lost == nil, "a cop sees you: no flashing"); shot("flash_seen")
  -- nobody left to see you
  c.alertRange, c.dispatchRange, c.copReinforceRange = 0, 0, nil
  for i = 0, AIMAP.NumPolice - 1 do
    local x = AIMAP:Police(i)
    if x.InPursuit then x:CancelPursuit() end
    x.ChasePlayers = false
    local at = AIMAP:Path(i):GetCenterVertex(0)
    if flat(at, p) < 300 then at = p + v(900, 0, 0) end
    x.Car:GetICS():SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, at.x, at.y + 0.5, at.z))
    x.Car:GetICS().Velocity = v(0, 0, 0)
  end
  local worst, n, top, shots, t0 = 0, 0, 0, 0, os.clock()
  local t = untilTrue(70, function()
    local a, h = bar().lost, Q().lost()
    -- to and fro, so that it doesn't look parked
    local up = math.floor((os.clock() - t0) / 1.5) % 2 == 0
    key("UP", up); key("DOWN", not up)
    if a and h then n = n + 1; worst = math.max(worst, math.abs(a - h)); top = math.max(top, a) end
    if a and a > 0.3 and shots < 4 and (not F.shotAt or os.clock() - F.shotAt > 0.45) then F.shotAt = os.clock(); shots = shots + 1; T.log("SHOT gn_flash%d", shots) end
    return api().getWanted() == 0
  end)
  noKeys()
  ok(t and n > 60 and worst < 0.15 and top > 0.8, "unseen: the bar followed heat.lost() in %d frames (at most %.2f apart), up to %.2f; stars gone after %.1f s", n, worst, top, t or -1)
  wait(0.5)
  ok(bar().lost == nil, "no stars: no bar")
end

function MODE.gear()
  quietCops()
  save().setExtra("up_vest", "50"); save().setExtra("up_nitro", "1")
  wait(0.4)
  key("UP", true); key("LSHIFT", true); wait(1.0); shot("gear_nitro")
  local ch = U().state().charge
  ok(U().state().burning and ch < cfg().nitroTime and U().nitroLeft(), "nitro burning: %.2f s left", ch)
  noKeys(); key("SPACE", true); wait(1.5)
  shot("gear_gauge"); noKeys()
  for _ = 1, 5 do save().earn("fare", 1) end
  local s
  local t = untilTrue(8, function() s = api().screen.state(); return s.title and s.title.text end)
  need(t, "the title '%s' / '%s'", tostring(s.title and s.title.text), tostring(s.title and s.title.sub))
  wait(0.5); shot("gear_title"); wait(3.6)
  getOut()
  api().setHealth(70); stars(2); wait(0.6)
  ok(math.abs((bar().armour or 0) - 1) < 0.01 and math.abs(bar().health - 0.7) < 0.03, "armour bar %.2f, health bar %.2f", bar().armour or -1, bar().health); shot("gear_armour")
  api().copgunHurt(20, 0); wait(0.5)
  ok(math.abs((bar().armour or 0) - 0.6) < 0.02 and bar().health > 0.69, "shot for 20: armour bar %.2f, health bar %.2f", bar().armour or -1, bar().health); shot("gear_shot")
end

function MODE.bill()
  local c = cfg()
  c.starEvery = 1e9
  local d = save().data()
  changeTo("vpbug")
  local s = api().home().state().spot
  H.CJ.placeCar(s.kerb, s.fwd); key("SPACE", true)
  need(untilTrue(10, function() return said("U: keep this car") end), "home: the offer")
  tap("U"); noKeys(); wait(0.6)
  need(save().extra("car_" .. city()), "kept: %s", tostring(save().extra("car_" .. city())))
  local paint = Player.Car.Instance.Variant
  -- in another car: a real bust, a police car at your nose
  H.placeOnOpenRoad(T); wait(1.5)
  changeTo("vpford")
  save().setExtra("up_vest", "50"); d.cash = 5000
  local m = Player.Car:GetICS():GetMatrix()
  copAt(0, m:GetRow(3) - m:GetRow(2) * 14, m:GetRow(2))
  stars(2); key("SPACE", true)
  need(untilTrue(30, function() return api().respawnPending() end), "%s", tostring(api().respawnPending())); noKeys()
  wait(1); shot("bill_bust")
  need(released(), "released"); wait(0.6); shot("bill_after")
  ok(api().getCarName() == "vpbug" and Player.Car.Instance.Variant == paint, "the kept car: %s:%d", api().getCarName(), Player.Car.Instance.Variant)
  ok(d.cash == 5000 - 700 and U().armourPoints() == 0, "bail $%d, vest %d, '%s'", 5000 - d.cash, U().armourPoints(), tostring((said("Bail") or {}).text))
  -- shot on foot, a vest on
  quietCops(); wait(4)
  getOut()
  d.cash = 4000; save().setExtra("up_vest", "10"); api().setHealth(15); stars(1); wait(0.4)
  api().copgunHurt(10, 0); wait(0.3)
  ok(not api().respawnPending() and api().getHealth() > 14, "the vest takes the first: health %.0f, vest %d", api().getHealth(), U().armourPoints())
  save().setExtra("up_vest", "5"); api().copgunHurt(30, 0)
  need(untilTrue(2, function() return api().respawnPending() end), "%s", tostring(api().respawnPending()))
  wait(1); shot("bill_wasted")
  need(released(), "discharged"); wait(0.6); shot("bill_wasted_after")
  ok(api().getCarName() == "vpbug" and U().armourPoints() == 0 and d.cash == 4000 - 300 and api().getHealth() == 100, "%s, vest %d, hospital $%d, health %.0f, '%s'",
     api().getCarName(), U().armourPoints(), 4000 - d.cash, api().getHealth(), tostring((said("Hospital") or {}).text))
end

function MODE.streetheat()
  quietCops()
  local st = L().state()
  stars(1); wait(0.5)
  st.nextIn = 0; wait(2.5)
  ok(st.ev == nil, "a star: nothing begins"); st.nextIn = 1e9
  api().clearWanted("test"); wait(0.5)
  -- a chase coming past, you wanted meanwhile
  local ev = force("chase")
  stars(3); wait(3); shot("streetheat_chase")
  local a = L().cars()[1]
  for _ = 1, 40 do if a.state() ~= "stopped" then a.hit() end end
  local cash = save().cash()
  ok(untilTrue(14, function() return ev.closing end), "stopped with 3 stars: over ('%s'), +$%d, %d stars", tostring(st.lastWhy), save().cash() - cash, api().getWanted())
  wait(1); ok(api().getWanted() == 3, "still %d stars", api().getWanted())
  api().clearWanted("test")
  untilTrue(20, function() return st.ev == nil end); L().stop("test", true)
  -- a thief, you wanted meanwhile
  H.placeOnOpenRoad(T); wait(1)
  getOut()
  ev = force("snatch"); stars(2)
  local th = ev.thief
  local t = untilTrue(15, function()
    if ev.phase ~= "run" then return true end
    local me = api().getPosition()
    api().setHeading(math.atan(th.pos.x - me.x, th.pos.z - me.z)); key("UP", true)
    if flat(th.pos, me) > 8 then api().placePed(ground(th.pos + th.dir * 3), 0) end
  end)
  noKeys()
  need(t and ev.phase == "down", "caught with 2 stars"); wait(0.4); shot("streetheat_thief")
  untilTrue(5, function() return ev.phase == "bag" end)
  api().placePed(ground(ev.bag), 0)
  need(untilTrue(2, function() return ev.phase == "carry" end), "the bag"); shot("streetheat_bag")
  cash = save().cash()
  ok(untilTrue(12, function() return save().cash() > cash end), "its owner pays: +$%d with %d stars", save().cash() - cash, api().getWanted())
end

function MODE.burnheat()
  cfg().bustTime, cfg().starEvery = 1e9, 1e9
  local m = Player.Car:GetICS():GetMatrix()
  copAt(0, m:GetRow(3) + m:GetRow(2) * 30, m:GetRow(2) * -1)
  stars(3); key("UP", true); wait(2.5)
  local d = Player.Car.CarDamage
  d:AddDamage(d.MaxDamage * 1.02)
  need(untilTrue(1, function() return BM().burning() end), "3 stars, your car burns"); wait(0.8); shot("burnheat_drive")
  local n = BM().state().stats.blasts
  noKeys(); tap("E")
  need(untilTrue(4, function() return api().isOnFoot() end), "E: out, %.0f m/s", T.carSpeed())
  T.log("KEYS down LCTRL"); keys.LCTRL = true; key("UP", true)
  ok(untilTrue(10, function() return BM().state().stats.blasts > n end), "the bang, health %.0f", api().getHealth())
  T.log("SHOT gn_burnheat_bang"); wait(0.6); noKeys(); shot("burnheat_after")
  local dead = api().respawnPending()
  ok(dead or api().getWanted() >= 3, "%d stars, %d marks, %s", api().getWanted(), bar().n, tostring(dead))
  ok(BM().hot("own"), "the car is toast")
  if dead then released() end
end

function MODE.nextmarks()
  quietCops()
  local c = cfg()
  c.missions = true
  getOut()
  local g = api().jobs.garages()[1]
  api().placePed(g.walk - g.fwd * 14, math.atan(g.pos.x - g.walk.x + g.fwd.x * 14, g.pos.z - g.walk.z + g.fwd.z * 14)); wait(1.5)
  shot("marks_before")
  tap("M")
  local ms = api().jobs.missions
  need(untilTrue(5, function() return ms.active() end), "M: a mission"); wait(1.5); shot("marks_garage")
  local tgt = ms.mapTarget()
  local gone = 0
  for _, q in ipairs(api().jobs.garages()) do
    local e = api().places().get("garage:" .. q.name)
    local d = tgt and flat(q.kerb or q.pos, tgt) or -1
    T.log("garage %s: %.0f m from the mission's stop, marker %s", q.name, d, tostring(e and e.near))
    if tgt and d < 15 and e and e.near then gone = gone + 1 end
  end
  ok(gone == 0, "no garage marker on the mission's own kerb")
  Player.HUD.Map:SetMapMode(1); wait(0.8); shot("marks_map"); Player.HUD.Map:SetMapMode(0)
  local s = api().home().state().spot
  api().placePed(s.walk and ground(s.walk - s.fwd * 14) or ground(s.kerb - s.fwd * 14), math.atan(s.fwd.x, s.fwd.z)); wait(1.5); shot("marks_home")
  tap("U"); wait(1)
  ok(ms.active(), "at home the mission goes on; line 1 '%s', line 2 '%s'", tostring(hud[#hud] and hud[#hud].text), tostring(api().jobs.state() and api().jobs.state().line))
end

-------------------------------------------------------------------------------
function F.register(scenarios, t, h)
  T, H = t, h
  -- (more modes: playtest31.lua)
  F.MODE = MODE
  F.h = { v = v, flat = flat, api = api, cfg = cfg, save = save, ok = ok, need = need, wait = wait, untilTrue = untilTrue, shot = shot, key = key,
          tap = tap, said = said, city = city, ground = ground, parkedNear = parkedNear, quietCops = quietCops, stars = stars, getOut = getOut,
          getIn = getIn, changeTo = changeTo, traffic = traffic, hud = function() return hud end, H = h, T = t }
  scenarios.gta_next = {
    gameBegins = function()
      local p = require("scripts/ModtownMadness/persist")
      p.useFile(false)
      pcall(function() p.setExtra("you", "nobody:0"); p.setExtra("home_hint", "1") end)  -- (their lines hold line 1)
      return false
    end,
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways = true, false, false, false, false
        c.streetFirst, c.news, c.remarks, c.districtNames = 1e9, false, false, false
        H.placeOnOpenRoad(T)
        api().watchHud(function(text) hud[#hud + 1] = { text = tostring(text), at = os.clock() }; T.log("HUD '%s'", tostring(text)) end)
        local st = L() and L().state()
        if st then st.nextIn = 1e9 end
        co = coroutine.create(function()
          wait(1.5)
          local kept = {}
          for k, x in pairs(cfg()) do kept[k] = x end
          for mode in (os.getenv("MODTOWN_TEST_TO") or ""):gmatch("[^+]+") do
            T.log("gta_next: %s", mode)
            if F.ran then
              if L().state().ev then L().stop("next", true) end
              api().clearWanted("next"); Q().clearBlock("next")
              for k, x in pairs(kept) do cfg()[k] = x end
              for _, k in ipairs({ "up_nitro", "up_body", "up_vest", "car_" .. city() }) do save().setExtra(k, nil) end
              save().data().cash = 0
              untilTrue(8, function() return not api().respawnPending() end)
              Player.Car:ClearDamage()
              if api().isOnFoot() then pcall(getIn) end
              Player.CamView:SetCam(Player.NearCam)
              api().setHealth(100)
              H.placeOnOpenRoad(T); wait(2)
              hud, fails = {}, 0
            end
            F.ran = true
            if not MODE[mode] then T.log("RESULT FAIL no mode '%s'", mode) return end
            local good, err = pcall(MODE[mode])
            noKeys()
            if not good and err ~= "stop" then fails = fails + 1; T.log("RESULT FAIL error: %s", tostring(err)) end
            local errs = {}
            for name, e in pairs({ street = L().state().err, street_draw = L().lastError, heat = Q().state().err, boom_draw = BM().lastError, boom = BM().state().err,
                                   screen = api().screen.lastError, places = api().places().lastError, upgrades = U().lastError }) do errs[#errs + 1] = name .. ": " .. tostring(e) end
            ok(#errs == 0, "no errors in the modules (%s)", table.concat(errs, "; "))
            T.log("RESULT %s gta_next %s: %d failed", fails == 0 and "ok" or "FAIL", mode, fails)
          end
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
