-- Modtown Madness 2: things that happen without you (the gta-street branch).
--
-- One at a time, streetGap s apart, only while you have no stars, no mission
-- and aren't on duty. Nobody tells you about one until you're within
-- streetNear m of it, ignoring it costs nothing, and it ends by itself:
--
--   snatch   somebody runs off along the pavement with a handbag, its owner
--            shouting after them. Run into them, dive into them or shoot:
--            they drop the bag. Pick it up on foot: a little cash if you keep
--            it, more if you take it back to its owner.
--   hotcar   an exotic at a kerb with its alarm going. Take it: hotCarStars,
--            and hotCarTime s to get it to any garage.
--   chase    a runaway with a police car after it comes past you: two cars of
--            quarry.lua's driving (its own second and third instance: police
--            work and the missions keep theirs). Stop the first: chasePay.
--
-- main.lua calls init / attach (level start), update (every frame) and stop
-- (level end, reset); jobs.lua asks for the hot car's line 2 and its garage
-- on the map, and stops an event when a mission or police work starts.
--   L.busy()     you're in the hot car: line 2 and the garages are this
--                module's, the other jobs wait
--   L.stop(why)  whatever runs is over (its people walk off, its cars drive on)
--   L.listen(name, fn(kind, e))  "returned", "kept", "sold", "stopped" (for chatter.lua)
--   L.force(kind) tests: that one now -> bool; L.state(), L.stats()

local L = {}
local quarry = require("scripts/ModtownMadness/quarry")
local carjack = require("scripts/ModtownMadness/carjack")
local pickups = require("scripts/ModtownMadness/pickups")
local chatter = require("scripts/ModtownMadness/chatter")
local career = require("scripts/ModtownMadness/persist")
local gun = require("scripts/ModtownMadness/gun")
local missions = require("scripts/ModtownMadness/missions")
local police = require("scripts/ModtownMadness/police")
local taxi = require("scripts/ModtownMadness/taxi")
local delivery = require("scripts/ModtownMadness/delivery")
local getaway = require("scripts/ModtownMadness/getaway")
local kit = require("scripts/ModtownMadness/jobkit")
local rampage = require("scripts/ModtownMadness/rampage")

local cfg, log, D = nil, function() end, {}
local S = nil
local node = nil
local keepAlive = {}
local listeners = {}
local sounds = {}
local BAG = "street-bag"
local FALL_MOVE, FALL_TIME = 34 / 30, (24 + 10 + 44) / 30  -- (the stock dive, as carjack.lua)

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function between(t) return t[1] + math.random() * (t[2] - t[1]) end
local function round10(x) return math.floor(x / 10 + 0.5) * 10 end

function L.listen(name, fn) listeners[name] = fn end
local function tell(kind, e)
  for _, fn in pairs(listeners) do pcall(fn, kind, e or {}) end
end

-- a message of an event you're in: shown like any other of the mod's
local function event(text, secs) D.hud(text, secs or 4.0, "event", "street") end

local function pay(what, amount)
  career.earn("street", amount)
  S.stats.paid = S.stats.paid + amount
  log("street: %s, $%d", what, amount)
end

-- out of your sight, or so far off that nobody notices
local function unseen(p, here, far)
  local d = flat(p, here)
  if d > (far or 150) then return true end
  return d > 25 and not carjack.seen(here, p)
end

-------------------------------------------------------------------------------
-- people: two scripted peds, kept for the level
-------------------------------------------------------------------------------
local function takePed(role)
  local e = S.peds[role]
  if not e then
    local city = AIMAP.CityData
    local p = pedScriptedPed()
    local name = city:GetGoodWeatherPedName(math.random(0, city.NumPedTypes - 1))
    p:Init(name)
    if carjack.walks.ownSnap(p) then p.SnapToGround = false end
    keepAlive[#keepAlive + 1] = p
    e = { p = p, name = name }
    S.peds[role] = e
  end
  pcall(function() if e.p.VariantCount > 1 then e.p.Variant = math.random(0, e.p.VariantCount - 1) end end)
  e.out = true
  return e
end

local function hide(e)
  if not e or not e.out then return end
  e.p:Stop()
  e.p:SetPosition(carjack.walks.hidden)
  e.out = false
end

local function putDown(e, pos, dir)
  e.p:Stop()
  e.p:SetMatrix(carjack.faceMatrix(pos, dir))
  carjack.place(e.p, pos)
  e.p:Update()
  e.pos, e.dir = e.p:GetMatrix():GetRow(3), dir
end

-- one step towards `target` at `scale` of the stock pace; true: there; nil: walled in
local function step(e, target, run, scale)
  if flat(e.pos, target) < 0.9 then return true end
  local dir = carjack.walks.clear(e.pos, carjack.walks.unit(target - e.pos), cfg.wallCheckDistance)
  if not dir then e.p:Stop(); e.p:Update(); return nil end
  e.p:TravelTo(e.pos + dir * 2.0, run)
  e.p:Update()
  local m = e.p:GetMatrix():GetRow(3)
  carjack.place(e.p, v(e.pos.x + (m.x - e.pos.x) * scale, m.y, e.pos.z + (m.z - e.pos.z) * scale))
  e.pos, e.dir = e.p:GetMatrix():GetRow(3), dir
  return false
end

-- along the pavement: e.line, e.k (the point it makes for), e.way (+1 / -1)
local function along(e, run, scale, from)
  local to = e.hop or e.line.pts[e.k]
  local there = step(e, to, run, scale)
  if there == false then return end
  if there and e.hop then e.hop = nil return end
  local nxt = e.line.pts[e.k + e.way]
  if there and nxt and flat(nxt, e.line.pts[e.k]) < cfg.carjackKerbMaxSeg then e.k = e.k + e.way return end
  if there then
    local n = carjack.walks.next(e.line, e.k, e.pos, e.dir, from, true)
    if n then e.line, e.k, e.way, e.hop = n.line, n.idx, n.dir, n.start return end
  end
  -- the end of it (or a wall): back the way they came
  e.hop, e.way = nil, -e.way
  e.k = math.max(1, math.min(#e.line.pts, e.k + e.way))
end

local function wave(e, at)  -- on the spot, arms up, turned to `at`
  e.p:Stop()
  e.p:SetMatrix(carjack.faceMatrix(e.pos, carjack.walks.unit(at - e.pos)))
  carjack.place(e.p, e.pos)
  e.p:PlayAnimation("STAND_ANTIC", false)
end

-------------------------------------------------------------------------------
-- the purse snatcher
-------------------------------------------------------------------------------
local snatch = {}

function snatch.start(here)
  local near = carjack.walks.near(here, cfg.snatchFrom[2])
  local best, bestS
  local no = { d = 0, y = 0, short = 0, ground = 0 }  -- (why not: for the log)
  for _ = 1, math.min(60, #near) do
    local c = near[math.random(#near)]
    local a, b = c.line.pts[c.k], c.line.pts[c.k + 1]
    local mid = a + (b - a) * 0.5
    local d = flat(mid, here)
    if d < cfg.snatchFrom[1] or d > cfg.snatchFrom[2] then no.d = no.d + 1
    elseif math.abs(mid.y - here.y) > 10 then no.y = no.y + 1
    elseif flat(a, b) < 3 then no.short = no.short + 1
    elseif not PHYS:Collide(v(mid.x, mid.y + 2, mid.z), v(mid.x, mid.y - 3, mid.z)) then no.ground = no.ground + 1
    else
      local s = (carjack.seen(here, mid) and 100 or 0) + d
      if not bestS or s < bestS then best, bestS = { line = c.line, k = c.k, a = a, b = b, mid = mid }, s end
    end
  end
  if not best then
    log("street: no pavement for a snatcher (%d near: %d too near or far, %d too high or low, %d short, %d no ground)", #near, no.d, no.y, no.short, no.ground)
    return nil
  end
  -- past you, not away from you
  local to = carjack.walks.unit(best.b - best.a)
  local way = ((here.x - best.mid.x) * to.x + (here.z - best.mid.z) * to.z) >= 0 and 1 or -1
  local dir = to * way
  local ev = { phase = "run", thief = takePed("thief"), victim = takePed("victim") }
  for _, e in ipairs({ ev.thief, ev.victim }) do
    e.line, e.k, e.way, e.hop = best.line, way > 0 and best.k + 1 or best.k, way, nil
  end
  putDown(ev.thief, best.mid, dir)
  putDown(ev.victim, best.mid - dir * 4.0, dir)
  ev.p = ev.thief.pos
  log("street: a purse snatcher (%s) at %.0f, %.0f, %.0f m from you", ev.thief.name, best.mid.x, best.mid.z, flat(best.mid, here))
  return ev
end

local function fall(ev, from, why)
  local t = ev.thief
  ev.phase, ev.t, ev.why, ev.fallT = "down", 0, why, 0
  local away = carjack.walks.unit(t.pos - from)
  away = carjack.walks.clear(t.pos, away, 2.5) or t.dir
  ev.from, ev.away = t.pos, away
  t.p:Stop()
  t.p:SetMatrix(carjack.faceMatrix(t.pos, v(-away.z, 0, away.x)))  -- (the fall goes to its left)
  carjack.place(t.p, t.pos)
  t.p:PlayAnimation("WALK_LDIVE", false)
  local at = t.pos + away * 3.0  -- (flung ahead of them: not picked up in the same step)
  local g = PHYS:Collide(v(at.x, at.y + 1.5, at.z), v(at.x, at.y - 3, at.z))
  at = g and v(at.x, g.Point.y, at.z) or t.pos
  ev.bag, ev.cash = v(at.x, at.y, at.z), round10(between(cfg.snatchBag))
  pickups.show(BAG, ev.bag, function()
    ev.phase, ev.t = "carry", 0
    event("The bag! Take it back?", 4.0)
  end, "bag")
  S.stats.caught = S.stats.caught + 1
  log("street: the snatcher is down (%s)", why)
  chatter.say("They dropped the bag!", 3.0)
end

-- your car against them
local function carHit(p)
  if D.onFoot() or D.carSpeed() < 1 then return false end
  local s = Player.Car.CarSim.Size
  local d = D.carContact(p, Player.Car.Instance:GetMatrix(), s.z / 2, s.z / 2, s.x / 2)
  return d ~= nil and d < 0.4
end

function snatch.update(dt, ev, here)
  local t, o = ev.thief, ev.victim
  if ev.phase == "run" then
    along(t, true, ev.t < cfg.snatchFresh and cfg.snatchSpeed or cfg.snatchTired, here)
  elseif ev.fallT then  -- (to its end, the bag picked up meanwhile or not)
    ev.fallT = ev.fallT + dt
    if ev.fallT < FALL_TIME then
      local k = math.min(1, ev.fallT / FALL_MOVE)
      carjack.place(t.p, ev.from + ev.away * (2.0 * (1 - (1 - k) * (1 - k))))
      t.p:Update()
      t.pos = t.p:GetMatrix():GetRow(3)
    else
      ev.fallT = nil
      if ev.phase == "down" then ev.phase, ev.t = "bag", 0 end
      t.p:Stop()
    end
  elseif t.out then  -- (off without it, until nobody sees them)
    along(t, true, cfg.snatchSpeed, here)
    if unseen(t.pos, here, 70) then hide(t) end
  end
  ev.p = ev.phase == "run" and t.pos or ev.phase == "carry" and o.pos or ev.bag or t.pos

  -- its owner: after them a while, then on the spot, waving
  if o.out then
    if ev.age < 9 and ev.phase == "run" then along(o, true, 0.8, here)
    elseif not o.still then
      if ev.bag and flat(o.pos, ev.bag) > 14 and ev.age < 40 then
        if step(o, ev.bag, true, 0.7) == nil then o.still = true end
      else o.still = true end
      if o.still then wave(o, here); o.waveIn = 4 end
    else
      o.waveIn = o.waveIn - dt
      if o.waveIn < 0 and ev.phase ~= "done" then wave(o, here); o.waveIn = 5 end
      o.p:Update()
    end
  end

  if ev.phase == "run" then
    if ev.near and not ev.shout then ev.shout = chatter.say('"Stop! Thief!"', 3.0, "info") end
    if D.onFoot() and D.moving() and flat(t.pos, here) < cfg.snatchReach and math.abs(t.pos.y - here.y) < 1.5 then return fall(ev, here, "you ran into them") end
    if carHit(t.pos) then return fall(ev, here, "your car") end
    if ev.t > cfg.snatchTime or flat(t.pos, here) > 130 then ev.over = "got away" end
  elseif ev.phase == "bag" then
    if ev.t > cfg.snatchReturn or flat(ev.bag, here) > 120 then ev.over = "bag left" end
  elseif ev.phase == "carry" then
    -- (not at once: the owner may stand right by the bag, and keeping it is up to you)
    if D.onFoot() and ev.t > cfg.snatchChoice and flat(o.pos, here) < 2.2 and math.abs(o.pos.y - here.y) < 3 then
      local n = round10(between(cfg.snatchReward))
      pay("the bag returned", n)
      event(string.format('"Bless you!" +$%d', n), 4.0)
      S.stats.returned = S.stats.returned + 1
      tell("returned", { pay = n })
      ev.over = "returned"
    elseif ev.t > cfg.snatchReturn or flat(o.pos, here) > 120 then
      pay("the bag kept", ev.cash)
      event(string.format("Finders keepers: +$%d", ev.cash), 4.0)
      S.stats.kept = S.stats.kept + 1
      tell("kept", { pay = ev.cash })
      ev.over = "kept"
    end
  end
end

function snatch.finish(ev)
  pickups.hide(BAG)
  ev.bag = nil
  if ev.victim.still ~= true and ev.victim.out then ev.victim.p:Stop() end
end

-- the last of it: put away once nobody sees them; true when there's nothing left
function snatch.tidy(dt, ev, here, now)
  for _, e in ipairs({ ev.thief, ev.victim }) do
    if e.out then
      if now or unseen(e.pos, here, 60) or ev.t > 60 then hide(e) else along(e, e == ev.thief, 0.8, here) end
    end
    if not e.out then e.still = nil end
  end
  return not ev.thief.out and not ev.victim.out
end

function snatch.marks(ev, draw)
  if ev.phase == "run" then draw(ev.thief.pos, 2.4, 1)
  elseif ev.phase == "carry" then draw(ev.victim.pos, 2.4, 2) end
end

-------------------------------------------------------------------------------
-- the hot car
-------------------------------------------------------------------------------
local hotcar = {}

local function listed(entry)
  for _, e in ipairs(D.parked()) do if e == entry then return true end end
  return false
end

function hotcar.start(here)
  local models = {}
  for _, m in ipairs(cfg.hotCars) do if D.canDrive(m) and m ~= D.carModel() then models[#models + 1] = m end end
  if #models == 0 or #D.garages() == 0 then return nil end
  local a = math.random() * 2 * math.pi
  local far = cfg.hotCarFrom
  local spot = D.kerbSpot(v(here.x + math.cos(a) * far * 1.3, here.y, here.z + math.sin(a) * far * 1.3), here, far)
  if not spot or flat(spot.kerb, here) > far * 3 or not unseen(spot.kerb, here, 110) or not D.kerbClear(spot.kerb) then return nil end
  local model = models[math.random(#models)]
  local f, k = spot.fwd, spot.kerb
  local entry = D.parkCar(model, 0, Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, k.x, k.y + 0.6, k.z))
  if not entry then return nil end
  entry.keep = true
  log("street: a hot %s at %.0f, %.0f, %.0f m from you", model, k.x, k.z, flat(k, here))
  return { phase = "wait", entry = entry, model = model, p = k, label = cfg.carJobModels[model] or "car" }
end

local function alarm(ev, dt, d)
  local s = sounds.alarm
  ev.beat = ((ev.beat or 0) + dt) % 0.8
  ev.lit = ev.beat < 0.4
  if not s then return end
  local vol = (cfg.hotCarVolume or 1) * math.max(0, 1 - d / 90)
  if ev.lit and not ev.wasLit and vol > 0.02 then
    s:PlayOnce(vol, 1.0)
    S.stats.honks = S.stats.honks + 1
  end
  ev.wasLit = ev.lit
end

local function nearestGarage(here)
  local best, bestD
  for _, g in ipairs(D.garages()) do
    local d = flat(g.pos, here)
    if not bestD or d < bestD then best, bestD = g, d end
  end
  return best, bestD
end

function hotcar.update(dt, ev, here)
  if ev.phase == "wait" then
    if listed(ev.entry) then
      ev.p = ev.entry.car:GetICS():GetPosition()
      alarm(ev, dt, flat(ev.p, here))
      if ev.near and not ev.said then ev.said = chatter.say("Car alarm. Nobody cares.", 3.0) end
      if ev.t > cfg.hotCarWait or flat(ev.p, here) > 300 then ev.over = "nobody took it" end
      return
    end
    ev.entry = nil
    if D.onFoot() or D.carModel() ~= ev.model then ev.over = "gone" return end
    ev.phase, ev.t = "taken", 0
    ev.garage = nearestGarage(here)
    S.stats.taken = S.stats.taken + 1
    log("street: you have the hot %s: %d s to a garage", ev.model, cfg.hotCarTime)
    -- (as many stars already: setWanted says nothing)
    if D.wanted() < cfg.hotCarStars then D.setWanted(cfg.hotCarStars, "hot car", "Hot car! Get it to a garage")
    else event("Hot car! Get it to a garage", 4.0) end
  elseif ev.phase == "taken" then
    ev.p = here
    ev.driving = not D.onFoot() and D.carModel() == ev.model
    if ev.driving and ev.t < 5 then alarm(ev, dt, 0) else ev.lit = false end
    -- in another car, or far from it on foot: over, or the other jobs would wait for the rest of hotCarTime
    local left = not ev.driving and (not D.onFoot() or flat(Player.Car:GetICS():GetPosition(), here) > cfg.hotCarAway)
    ev.leftFor = left and (ev.leftFor or 0) + dt or 0
    if ev.leftFor > cfg.hotCarLeave then
      event("Hot car left: deal's off", 3.0)
      ev.over = "left it"
      return
    end
    if ev.t > cfg.hotCarTime then
      event("Buyer gave up. Keep the car.", 4.0)
      ev.over = "too late"
      return
    end
    local g, d = nearestGarage(here)
    -- (the garage aimed at stays until another is a good deal nearer)
    if g ~= ev.garage and d < flat(ev.garage.pos, here) - 120 then ev.garage = g end
    if ev.driving and d < cfg.carJobRadius and math.abs(g.pos.y - here.y) < 4 then
      if kit.stoppedFor(ev, dt, D.carSpeed(), cfg.carJobStopSpeed, cfg.carJobStopTime) then
        if D.wanted() > 0 then
          if not ev.refused or ev.t - ev.refused > 4 then ev.refused = ev.t; event("Lose the cops first", 3.0) end
          return
        end
        local n = round10((cfg.carJobPay[ev.model] or cfg.carJobPay.default) * cfg.hotCarPay * math.max(0, 1 - kit.carDamage()))
        pay("the hot " .. ev.model .. " sold", n)
        D.deliverCar(ev.model, ev.garage.walk)
        event(string.format("Sold, no questions: +$%d", n), 4.0)
        S.stats.sold = S.stats.sold + 1
        tell("sold", { pay = n, label = ev.label })
        ev.over = "sold"
      end
    else ev.still = 0 end
  end
end

function hotcar.finish(ev) ev.lit, ev.driving = false, false end

function hotcar.tidy(_, ev, here, now)
  local e = ev.entry
  if not e then return true end
  if not listed(e) then ev.entry = nil return true end  -- (you took it after all: it's just a car)
  if now or unseen(e.car:GetICS():GetPosition(), here, 150) then
    e.keep = nil
    D.removeParked(e)
    ev.entry = nil
    return true
  end
  return false
end

function hotcar.marks(ev, _, light)  -- its indicators
  if not ev.lit then return end
  local car = ev.entry and ev.entry.car or Player.Car
  local m, s = car.Instance:GetMatrix(), car.CarSim.Size
  local c, r, u, b = m:GetRow(3), m:GetRow(0), m:GetRow(1), m:GetRow(2)
  local h = s.y * 0.45
  for _, x in ipairs({ -0.42, 0.42 }) do
    for _, z in ipairs({ -0.51, 0.51 }) do
      light(c.x + r.x * x * s.x + b.x * z * s.z + u.x * h, c.y + r.y * x * s.x + b.y * z * s.z + u.y * h,
            c.z + r.z * x * s.x + b.z * z * s.z + u.z * h)
    end
  end
end

-------------------------------------------------------------------------------
-- the chase
-------------------------------------------------------------------------------
local chase = {}
local cars = {}  -- quarry.lua instances: 1 the runaway, 2 the police car

-- the police car's model here (the one the city's own drive)
local function copModel()
  local ok, name = pcall(function() return string.lower(tostring(AIMAP:Police(0).Car.CarDamage.Name)) end)
  return ok and name or "vpcop"
end

local function yours()  -- your car, for them to go round
  if D.onFoot() then return nil end
  local ics = Player.Car:GetICS()
  local vel = ics.Velocity
  S.yours = S.yours or { {} }
  local c = S.yours[1]
  c.pos, c.vel, c.half = ics:GetPosition(), v(vel.x, vel.y, vel.z), 1.0
  return S.yours
end

function chase.start(here)
  if cars[1].debug().q or #cars[1].debug().olds > 0 or #cars[2].debug().olds > 0 then return nil end
  local way = cars[1].approach(here, between(cfg.chaseFrom), cfg.chaseGap)
  if not way or not way.k2 or not unseen(way.at, here, 160) or not unseen(way.at2, here, 160) then return nil end
  local models = {}
  for _, m in ipairs(cfg.chaseCars) do if D.canDrive(m) then models[#models + 1] = m end end
  if #models == 0 then return nil end
  if not cars[1].spawn({ model = models[math.random(#models)], legs = way.legs, k = way.k2, at = way.at2, speed = cfg.chaseSpeed, avoid = yours }) then return nil end
  return { phase = "run", way = way, p = way.at2, nearest = 1e9 }
end

function chase.update(dt, ev, here)
  local a, b = cars[1], cars[2]
  if ev.t > 0.25 and not ev.cop then
    ev.cop = b.spawn({ model = copModel(), legs = ev.way.legs, k = 1, at = ev.way.at, speed = cfg.chaseSpeed, lead = a, gap = 14, avoid = yours })
    if ev.cop then
      ev.lights = b.car()
      b.debug().q.entry.police = true  -- (taking it is a crime, whatever became of it: main.lua)
      pcall(function() ev.lights.Siren.Active = true end)
    else ev.cop, ev.alone = true, true; log("street: no police car: the runaway alone") end
  end
  local st = a.state()
  if a.pos() then ev.p = a.pos() end
  local d = flat(ev.p, here)
  ev.nearest = math.min(ev.nearest, d)
  -- the siren, by distance
  local s = sounds.siren
  if s and b.car() then
    local vol = (cfg.chaseSirenVolume or 1) * math.max(0, 1 - flat(b.pos(), here) / 160) ^ 1.5
    if not ev.siren then s:PlayLoop(vol, 1.0); ev.siren = true else s:SetVolume(vol) end
  end
  if ev.near and not ev.said and st ~= "stopped" then ev.said = chatter.say("A police chase. Not yours!", 3.0) end
  if st == "stopped" then
    if not ev.stoppedAt then
      ev.stoppedAt = ev.t
      local why = a.why()
      local q = a.debug().q
      ev.you = why == "rammed" or why == "shot" or why == "boxed in" or q.ram > 0 or q.hits > 0
      log("street: the runaway stopped (%s)%s", why, ev.you and ": you did it" or "")
      if ev.you then
        pay("the runaway stopped", cfg.chasePay)
        event(string.format("You stopped him: +$%d", cfg.chasePay), 4.0)
        S.stats.stopped = S.stats.stopped + 1
        tell("stopped", { pay = cfg.chasePay })
      elseif ev.near then chatter.say("He stopped himself. Badly.", 3.0) end
    elseif ev.t - ev.stoppedAt > 8 then ev.over = "stopped" end
  elseif st == "gone" or st == "none" then ev.over = "gone: " .. tostring(a.why())
  elseif ev.t > cfg.chaseTime or (ev.t > 20 and d > 220) then ev.over = "went by" end
end

function chase.finish(ev)
  if ev.siren and sounds.siren then pcall(function() sounds.siren:Stop() end) end
  if ev.lights then pcall(function() ev.lights.Siren.Active = false end) end
  ev.siren = nil
  cars[1].release()
  cars[2].release()
end

-- (they drive on until they're out of the way: quarry.lua's updateOld)
function chase.tidy(_, ev, here, now)
  if now then
    for n = 1, 2 do
      local S2 = cars[n].debug()
      for _, q in ipairs(S2.olds) do
        if q.entry then q.entry.driver, q.entry.keep = nil, nil; pcall(D.removeParked, q.entry); q.entry, q.car = nil, nil end
      end
      S2.olds = {}
    end
    return true
  end
  -- the stopped one is a car like any you left; once nobody sees it, it goes
  local left = 0
  for n = 1, 2 do
    for _, q in ipairs(cars[n].debug().olds) do
      if q.entry and q.done and listed(q.entry) and flat(q.p, here) > 60 and unseen(q.p, here, 100) then D.removeParked(q.entry) end
      left = left + 1
    end
  end
  -- (still in your sight: something else may happen meanwhile, quarry.lua puts it away later)
  return left == 0 or ev.t > 60
end

function chase.marks() end

-- main.lua's and wanted.lua's car lists: 1 the runaway, 2 the police car after it
function L.car(n)
  local s = cars[n] and cars[n].debug()
  if not s then return nil end
  local q = s.q or s.olds[1]
  return q and q.car or nil
end

-- for gun.lua: police work's car, or else the runaway (which nothing else
-- gives way to: guard, isTraffic stay police work's)
function L.target(first)
  local function which() return first.matrix() == nil and first.state() == "none" and cars[1] and cars[1].debug() and cars[1] or first end
  return {
    matrix = function() return which().matrix() end, state = function() return which().state() end, hit = function() which().hit() end,
    guard = function() return first.guard() end, isTraffic = function(i) return first.isTraffic(i) end,
  }
end

-------------------------------------------------------------------------------
-- one at a time
-------------------------------------------------------------------------------
local KINDS = { snatch = snatch, hotcar = hotcar, chase = chase }

local function quiet()
  return D.wanted() == 0 and not missions.active() and not police.active() and not taxi.busy() and not delivery.busy() and not getaway.busy()
         and not rampage.busy()
end

local function begin(kind, here)
  local ok, ev = pcall(KINDS[kind].start, here)
  if not ok then log("street: %s: %s", kind, tostring(ev)); S.err = tostring(ev) return false end
  if not ev then S.stats.noRoom = S.stats.noRoom + 1 return false end
  ev.kind, ev.t, ev.age = kind, 0, 0
  S.ev, S.last, S.stats[kind] = ev, kind, (S.stats[kind] or 0) + 1
  return true
end

local function over(why)
  local ev = S.ev
  if not ev or ev.closing then return end
  log("street: %s over: %s (%.0f s)", ev.kind, why, ev.age)
  S.stats.ended = S.stats.ended + 1
  S.lastWhy = why
  local ok, err = pcall(KINDS[ev.kind].finish, ev)
  if not ok then log("street: %s: %s", ev.kind, tostring(err)); S.err = tostring(err) end
  ev.closing, ev.phase, ev.t = true, "done", 0
  S.nextIn = between(cfg.streetGap)
end

local function pick()
  local total = 0
  for k in pairs(KINDS) do if k ~= S.last then total = total + (cfg.streetKinds[k] or 0) end end
  local r = math.random() * total
  for k in pairs(KINDS) do
    if k ~= S.last then
      r = r - (cfg.streetKinds[k] or 0)
      if r <= 0 and (cfg.streetKinds[k] or 0) > 0 then return k end
    end
  end
end

function L.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  S = { t = 0, nextIn = cfg.streetFirst, ev = nil, peds = {},
        stats = { ended = 0, noRoom = 0, paid = 0, caught = 0, returned = 0, kept = 0, taken = 0, sold = 0, stopped = 0, honks = 0, ms = 0, msMax = 0, frames = 0, drawn = 0 } }
  for n = 1, 2 do
    cars[n] = cars[n] or quarry.new()
    cars[n].init(cfg, log, { live = D.live, playerPos = D.playerPos, canDrive = D.canDrive, parkCar = D.parkCar, parked = D.parked,
                             removeParked = D.removeParked, smoke = D.smoke, label = function() return nil end })
  end
  chatter.streetBusy = L.busy
  L.listen("chatter", function(kind) chatter.did(kind) end)
  gun.extra = cfg.streetLife and {
    pos = function() local e = S and S.ev; return e and e.kind == "snatch" and e.phase == "run" and e.thief.pos or nil end,
    hit = function(from)
      local e = S and S.ev
      if not (e and e.kind == "snatch" and e.phase == "run") then return end
      D.crime("ped_shot", e.thief.pos)
      fall(e, from, "shot")
    end,
  } or nil
end

function L.busy() local ev = S and S.ev; return ev ~= nil and ev.kind == "hotcar" and ev.phase == "taken" and not ev.closing end

function L.stop(why, now)
  if not S or not S.ev then return end
  over(why)
  if now then
    pcall(KINDS[S.ev.kind].tidy, 0, S.ev, D.playerPos(), true)
    S.ev = nil
  end
end

function L.force(kind)
  if not S or S.ev then return false end
  return begin(kind, D.playerPos())
end

function L.update(dt, down)
  if not S or not cfg.streetLife and not S.ev then return end
  local t0 = os.clock()
  S.t = S.t + dt
  cars[1].update(dt)
  cars[2].update(dt)
  local here = D.playerPos()
  local ev = S.ev
  if ev then
    ev.t, ev.age = ev.t + dt, ev.age + dt
    local ok, err = pcall(function()
      if down and not ev.closing then over(down) end
      if not cfg.streetLife then over("off") end
      if ev.closing then
        if KINDS[ev.kind].tidy(dt, ev, here) then S.ev = nil; log("street: %s put away", ev.kind) end
        return
      end
      if not ev.near and flat(ev.p, here) < cfg.streetNear then ev.near = true end
      KINDS[ev.kind].update(dt, ev, here)
      if ev.over then over(ev.over) end
    end)
    if not ok then
      log("street: %s: error: %s", ev.kind, tostring(err))
      S.err = tostring(err)
      L.stop("error", true)
    end
  elseif not down and not L.hold and quiet() then  -- (hold: you're in the store)
    S.nextIn = S.nextIn - dt
    if S.nextIn <= 0 then
      S.nextIn = 5  -- (no room for it here: again shortly, maybe another kind)
      -- (at speed you're past it before you've seen it)
      local kind = pick()
      if kind and (kind ~= "snatch" or D.carSpeed() < 18 or D.onFoot()) then begin(kind, here) end
    end
  end
  local st, ms = S.stats, (os.clock() - t0) * 1000
  st.ms, st.frames, st.msMax = st.ms + ms, st.frames + 1, math.max(st.msMax, ms)
end

-------------------------------------------------------------------------------
-- line 2 and the map (jobs.lua)
-------------------------------------------------------------------------------
local function clock(ev)
  local left = math.max(0, math.ceil(cfg.hotCarTime - ev.t))
  return string.format("%d:%02d ", left // 60, left % 60)
end
function L.lineText(here, place)
  if not L.busy() then return nil end
  local ev = S.ev
  if not ev.driving then return "Hot car: get back in it" end
  local t = clock(ev)
  return place(ev.garage.pos, t, ev.garage.name, nil, t)
end
function L.wantedText(here, place, room)
  if not L.busy() or not S.ev.driving then return nil end
  return place(S.ev.garage.pos, "", S.ev.garage.name, room)
end
function L.mapTarget() return L.busy() and S.ev.garage.pos or nil end

-------------------------------------------------------------------------------
-- drawing: an arrow over the snatcher and the owner, the hot car's lights
-------------------------------------------------------------------------------
local COLORS = nil
local cam = { x = 0, y = 0, z = 0 }

local function arrow(p, up, colour)
  local d = math.sqrt((p.x - cam.x) ^ 2 + (p.y - cam.y) ^ 2 + (p.z - cam.z) ^ 2)
  if d < 2 or d > 120 then return end
  local k = math.max(0.22, d * 0.016)
  local h = p.y + up + 0.12 * math.sin(S.t * 6)
  local rx, rz = cam.rx * k, cam.rz * k
  for pass = 1, 2 do
    local e = pass == 1 and 0.22 or 0
    rglSetColor(pass == 1 and COLORS[0] or COLORS[colour])
    vglVertex(p.x, h - e * 1.6 * k, p.z)
    vglVertex(p.x - rx * (0.8 + e * 1.5), h + (1 + e) * k, p.z - rz * (0.8 + e * 1.5))
    vglVertex(p.x + rx * (0.8 + e * 1.5), h + (1 + e) * k, p.z + rz * (0.8 + e * 1.5))
  end
end

local function light(x, y, z)
  local s = 0.09
  local rx, rz, ux, uy, uz = cam.rx * s, cam.rz * s, cam.ux * s, cam.uy * s, cam.uz * s
  rglSetColor(COLORS[3])
  vglVertex(x - rx - ux, y - uy, z - rz - uz); vglVertex(x + rx - ux, y - uy, z + rz - uz); vglVertex(x + rx + ux, y + uy, z + rz + uz)
  vglVertex(x - rx - ux, y - uy, z - rz - uz); vglVertex(x + rx + ux, y + uy, z + rz + uz); vglVertex(x - rx + ux, y + uy, z - rz + uz)
end

local function draw()
  local ev = S and S.ev
  if not ev or ev.closing or ev.kind == "chase" or S.t == S.drawnAt then return end
  if ev.kind == "snatch" and not ev.near or ev.kind == "hotcar" and not ev.lit then return end
  S.drawnAt = S.t
  COLORS = COLORS or { [0] = Vector4(0, 0, 0, 1), Vector4(1, 0.35, 0.1, 1), Vector4(1, 0.85, 0.15, 1), Vector4(1, 0.6, 0.05, 1) }
  local m = Player.CamView.CurrentCamera:GetMatrix()
  local c, r, u = m:GetRow(3), m:GetRow(0), m:GetRow(1)
  cam.x, cam.y, cam.z, cam.rx, cam.rz, cam.ux, cam.uy, cam.uz = c.x, c.y, c.z, r.x, r.z, u.x, u.y, u.z
  rglWorldIdentity()
  vglUnbindTexture()
  local cull, depth = rglEnableDisable(RGL_CULL_FACE, false), rglEnableDisable(RGL_DEPTH_TEST, true)
  vglBegin(DRAWMODE_TRIANGLELIST, 0)
  KINDS[ev.kind].marks(ev, arrow, light)
  vglEnd()
  rglEnableDisable(RGL_CULL_FACE, cull)
  rglEnableDisable(RGL_DEPTH_TEST, depth)
  S.stats.drawn = S.stats.drawn + 1
end

local function load(what, name)
  if not name then return end
  local ok, err = pcall(function()
    local s = AudSoundBase(AudSoundBase.Get2DFlags(), 2)
    local got = s:Load(name, 0)
    log("street: sound %s loaded: %s", name, tostring(got))
    if got then sounds[what] = s end
  end)
  if not ok then log("street: sound error %s", tostring(err)) end
end

-- One stand-in of every model an event may need, built while the level loads:
-- the first of a model takes 5-25 ms, 19-28 for a chase's two, in one frame
local function warm()
  local t0, had, n = os.clock(), {}, 0
  local list = { (cfg.streetKinds.chase or 0) > 0 and copModel() or nil }
  if #list > 0 then for _, m in ipairs(cfg.chaseCars) do list[#list + 1] = m end end
  if (cfg.streetKinds.hotcar or 0) > 0 then for _, m in ipairs(cfg.hotCars) do list[#list + 1] = m end end
  local p, made = D.playerPos(), {}
  for _, m in ipairs(list) do
    if not had[m] and D.canDrive(m) then
      had[m] = true
      n = n + 1
      local t = os.clock()
      local ok, e = pcall(D.parkCar, m, 0, Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, p.x + 6 * n, p.y + 60, p.z))
      if ok and e then made[#made + 1] = e else log("street: '%s' not built: %s", m, tostring(e)) end
      log("street: '%s' ready in %.0f ms", m, (os.clock() - t) * 1000)
    end
  end
  for _, e in ipairs(made) do D.removeParked(e) end
  log("street: %d cars ready in %.0f ms", #made, (os.clock() - t0) * 1000)
end

-- from the mod's onStateBegin, after init: our node joins this game's, and
-- the sounds (only now: loading one mid-game froze the game)
function L.attach()
  sounds = {}
  if Game == nil or not cfg.streetLife then return end
  if node == nil then
    node = luaNode("modtownStreet")  -- kept for good, as gun.lua's
    node.AutoDeclareCullable = true
    node.Cull = function()
      local ok, err = pcall(draw)
      if not ok and not L.lastError then L.lastError = tostring(err); log("street draw error: %s", L.lastError) end
    end
  end
  Game:AddChild(node)
  load("alarm", cfg.hotCarSound)
  load("siren", cfg.chaseSiren and cfg.chaseSiren[D.city()])
  warm()
end

function L.state() return S end
function L.stats() return S and S.stats end
function L.cars() return cars end
function L.sounds() return sounds end

return L
