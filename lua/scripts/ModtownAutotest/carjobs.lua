-- Modtown Madness 2 autotest: car-theft orders (car-jobs branch, jobs.lua).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   car_job [to=one|off|nowanted|nodamage|vp]
--       The whole loop with real keys. The order is posted (shot jo_order);
--       get out (E), find a traffic car of the ordered model with a clear
--       way to its driver's door (held still with SetSpeedCap(0), as
--       carjack_light to=held; if none turns up in 15 s the test re-posts
--       the order for a model that has one, logged), walk to the door (UP),
--       carjack it (E). The stolen car gets 30 % damage (vehCarDamage:
--       AddDamage, the game's own), is put on the outer lane 35 m before
--       the garage, facing so the kerb is on the traffic side, and driven
--       in with real UP / DOWN, stopping beside the garage. Just before it
--       stops the test makes you wanted (api.raiseWanted): the garage must
--       refuse (shot jo_refused); then the cops are called off
--       (api.clearWanted) and it must take the car: you're on foot at the
--       garage, paid the base less the damage (shot jo_delivered). Then a
--       new order (shot jo_next; the HUD map is switched on: jo_map). Second
--       round (not with to=one): the next car is stolen the same way; the
--       delivered car, a stand-in by then, must be put away once you're
--       40 m off; delivered undamaged it must pay in full. Shots jo_drive
--       (on the way, HUD line 2), jo_jacked.
--       RESULT lines: order, refused, delivered (pay, damage), next order,
--       put away, totals. FAILs on any missing step.
--       to=off (carJobs false) is the control: no order, and a car driven
--       into the garage stays yours, nothing paid; it FAILs if anything
--       happened (and the normal checks would all fail).
--       to=nowanted / nodamage skip those steps.
--       to=vp (one round): the order is for a stock player car in traffic
--       (make-player-traffic.ps1's "vpbug_amb" copies): the models an order
--       can name must include vp cars (RESULT vp models), and the order is
--       re-posted by the test for the nearest one with a clear door, then
--       stolen and delivered as usual: the HUD must name it as the car menu
--       does (carJobModels) and the car you drive must be the player car.
--   job_probe
--       What the display looks like: a garage put 80 m ahead, then 80 m to
--       the right, the HUD map switched on; shots in the car and on foot.
--   job_spots
--       Candidate garage spots: kerbs near a sample of the AI map's
--       intersections (main.lua's respawn kerb finder), with the straight
--       clear road to each side, the slope and the nearest cop. `SPOT`
--       lines, best first; shots of the best four (from the road, from
--       above).

local F = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function api() return H.onfootApi() end
local function jobs() return api().jobs end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function vs(a) return a and string.format("(%.1f, %.1f, %.1f)", a.x, a.y, a.z) or "-" end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function unit(a) local l = math.sqrt(a.x * a.x + a.z * a.z); return v(a.x / l, 0, a.z / l) end
local function city() return string.lower(tostring(MMSTATE.CityName)) end
local function ground(p)
  local g = PHYS:Collide(p + v(0, 3, 0), p - v(0, 8, 0))
  return g and g.Point.y
end

local function jobState(label)
  local st = jobs().state()
  local o = st and st.order
  local s = jobs().session()
  T.log("JOB %s: order %s, garage %s, zone %s, spent %s, line '%s', map %s draws; cash %d, delivered %d, refused %d, wrong %d",
        label, o and string.format("#%d %s (%s) $%d", o.n, o.label, o.model, o.pay) or "none",
        o and vs(o.garage.pos) or "-",
        st and st.zone and string.format("in=%s still=%.1f", tostring(st.zone.inside), st.zone.still) or "-",
        st and st.spent and st.spent.model or "-", tostring(st and st.line),
        tostring(st and st.stats and st.stats.mapDraws), s.cash, s.delivered, s.refused, s.wrongCar)
end

local function setMap(mode)
  local ok, err = pcall(function() Player.HUD.Map:SetMapMode(mode) end)
  if not ok then T.log("map mode %d: %s", mode, tostring(err)) end
end

-------------------------------------------------------------------------------
-- traffic cars to steal
-------------------------------------------------------------------------------
local function driverSide()
  local s = H.modCfg.carjackDriverSide or {}
  return s[city()] or s.default or -1
end
local function half(amb) return math.max(amb.LSideDistance, amb.RSideDistance) end
-- flat distance from p to a car's body (cars face -Z)
local function bodyDist(p, amb)
  local m = amb:GetMatrix()
  local d = p - m:GetRow(3)
  local fwd = m:GetRow(2) * -1.0
  local along, side = dot(d, fwd), math.abs(dot(d, m:GetRow(0)))
  local dx = math.max(0, side - half(amb))
  local dz = along > 0 and math.max(0, along - amb.FrontBumperDistance) or math.max(0, -along - amb.BackBumperDistance)
  return math.sqrt(dx * dx + dz * dz)
end
local function trafficNear(p, skip, r)
  local n = 0
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if i ~= skip and amb and amb.Instance.Flags ~= 0 and amb:GetMatrix():GetRow(3):Dist(p) < r then n = n + 1 end
  end
  return n
end
local function basename(amb)
  local n = amb.Instance:GetName()
  -- (a player car in traffic is its copy "vpbug_amb", the mod's "vpbug")
  return n and string.lower((n:gsub("_[Bb][Oo][Dd][Yy]$", ""):gsub("^([Vv][Pp].-)_[Aa][Mm][Bb]$", "%1"))) or ""
end
-- the driver's door and a spot 3.5 m out to walk in from, or nil
local function approach(amb, i)
  local m = amb:GetMatrix()
  local door, out = api().carjack.doorSpot(m, half(amb), driverSide())
  local start = door + out * 3.5
  if PHYS:Collide(start + v(0, 1, 0), door + v(0, 1, 0)) then return nil end
  local gs, gd = ground(start), ground(door)
  if not gs or not gd or math.abs(gs - gd) > 0.4 then return nil end
  if trafficNear(door, i, 6) > 0 or trafficNear(start, i, 5) > 0 then return nil end
  return { door = door, start = v(start.x, gs, start.z) }
end
-- the nearest car of `model` (nil: any; "vp*": any stock player car) with a clear door, alone within 12
-- m, at least `away` m from point `avoid` (if given)
local function findCar(model, from, bad, avoid, away)
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 and not amb.InAccident and not bad[i]
       and (not model or basename(amb) == model or (model == "vp*" and basename(amb):match("^vp"))) then
      local c = amb:GetMatrix():GetRow(3)
      if trafficNear(c, i, 12) == 0 and not (avoid and flat(c, avoid) < away) and approach(amb, i) then
        local d = flat(c, from)
        if not best or d < best.d then best = { amb = amb, i = i, d = d, model = basename(amb) } end
      end
    end
  end
  return best
end

-------------------------------------------------------------------------------
-- the garage approach: the outer lane 35 m before it, kerb on the traffic side
-------------------------------------------------------------------------------
local function approachLine(g)
  local u = unit(g.walk - g.pos)                   -- road -> pavement
  local d = unit(g.fwd)
  local right = v(-d.z, 0, d.x)
  local want = driverSide() < 0 and 1 or -1        -- sf: drive on the right (kerb to your right)
  if dot(right, u) * want < 0 then d = d * -1.0 end
  -- the lane: about 1.5 m further from the pavement than the kerb spot
  local lane = g.pos - u * 1.5
  return lane, d
end

local function placeCar(pos, d)
  local y = ground(pos + v(0, 2, 0)) or pos.y
  local r = v(-d.z, 0, d.x)
  local m = Matrix34(r.x, 0, r.z, 0, 1, 0, -d.x, 0, -d.z, pos.x, y + 0.6, pos.z)
  local ics = Player.Car:GetICS()
  ics:SetMatrix(m)
  ics.Velocity = v(0, 0, 0)
  ics.AngVelocity = v(0, 0, 0)
end

-------------------------------------------------------------------------------
-- car_job
-------------------------------------------------------------------------------
local C

local function keys(want)
  -- want: nil / "UP" / "DOWN"
  if want == C.held then return end
  if C.held then T.log("KEYS up %s", C.held) end
  if want then T.log("KEYS down %s", want) end
  C.held = want
end

local function fail(fmt, ...)
  keys(nil)
  T.log("RESULT FAIL " .. fmt, ...)
  C.phase, C.t = "end", os.clock()
end

local function go(phase) C.phase, C.t = phase, os.clock(); C.f0 = C.frame end

local function wantModel()
  if C.off then return C.anyModel end
  local o = jobs().order()
  return o and o.model
end

local function carJobTick(T, frame)
  if not C or C.done then return end
  C.frame = frame
  local now = os.clock()
  local dt = now - C.t
  local a = api()

  if C.hold and C.phase ~= "drive" then pcall(function() C.hold.amb:SetSpeedCap(0) end) end

  if C.phase == "start" then
    if C.off then
      if dt > 6 then
        local o = jobs().order()
        if o then return fail("control: an order was posted with carJobs off (#%d %s)", o.n, o.model) end
        T.log("RESULT ok control: no order in 6 s with carJobs off; line %s", tostring(jobs().state() and jobs().state().line))
        T.log("SHOT jo_off_start")
        go("exit")
      end
      return
    end
    local o = jobs().order()
    if o and C.vp and not C.vpPosted then
      C.vpPosted = true
      local list = jobs().modelsInTraffic()
      local vps = {}
      for _, m in ipairs(list) do if m:match("^vp") then vps[#vps + 1] = m end end
      T.log("RESULT %svp models an order can name: %d (%s) of %d (%s)", #vps > 0 and "" or "FAIL ", #vps,
            table.concat(vps, " "), #list, table.concat(list, " "))
      local c = findCar("vp*", Player.Car:GetICS():GetPosition(), C.bad, o.garage.pos, 60)
      if not c then return fail("no stock player car with a clear door in traffic") end
      T.log("to=vp: the test re-posts the order for the nearest player car, '%s' (#%d, %.0f m off; was '%s')", c.model, c.i, c.d, o.model)
      jobs().postOrder(c.model)
      o = jobs().order()
      local want = H.modCfg.carJobModels[c.model]
      T.log("RESULT %svp order: '%s' labelled '%s' (carJobModels '%s'), pays $%d", (o.model == c.model and o.label == want) and "" or "FAIL ",
            o.model, o.label, tostring(want), o.pay)
    end
    if o then
      C.order1 = o
      T.log("RESULT ok order posted after %.1f s: #%d a %s ('%s', %d in traffic) to the %s at %s (nearest-%s of %d garages), pays $%d; seed %s",
            dt, o.n, o.label, o.model, o.inTraffic, o.garage.name, vs(o.garage.pos), tostring(jobs().state().garageRank),
            #jobs().garages(), o.pay, tostring(jobs().state().seed))
      if (jobs().state().garageRank or 99) > (H.modCfg.carJobGarageChoices or 2) then
        return fail("the order's garage is not one of the %d nearest", H.modCfg.carJobGarageChoices or 2)
      end
      jobState("order")
      go("order_shot")
    elseif dt > 15 then
      return fail("no order posted in 15 s")
    end
  elseif C.phase == "order_shot" then
    if dt > 0.8 then T.log("SHOT jo_order"); jobState("order shot"); go("exit") end
  elseif C.phase == "exit" then
    if a.isOnFoot() then T.log("got out (E)"); go("find")
    elseif T.carSpeed() < 1 and (not C.tapAt or now - C.tapAt > 0.6) then T.log("KEYS tap E"); C.tapAt = now
    elseif dt > 10 then return fail("never got out of the car") end
  elseif C.phase == "find" then
    local model = wantModel()
    -- (60 m+ from the garage: the delivered car there is put away once you're 40 m off)
    local o = jobs().order()
    local gp = (not C.off and o and o.garage.pos) or (C.garage and C.garage.pos)
    local best = findCar(model, a.getPosition(), C.bad, gp, 60)
    if not best and dt > 15 and not C.off then
      -- the ordered model has no car we can walk up to: order one that has
      local any = findCar(nil, a.getPosition(), C.bad, gp, 60)
      if any then
        T.log("no '%s' with a clear door in 15 s: the test re-posts the order for '%s'", tostring(model), any.model)
        jobs().postOrder(any.model)
        C.reordered = (C.reordered or 0) + 1
        best = any
      end
    end
    if C.off and not best then best = findCar(nil, a.getPosition(), C.bad, gp, 60) end
    if best then
      C.hold = best
      T.log("target: traffic #%d '%s', %.0f m off; held with SetSpeedCap(0)", best.i, best.model, best.d)
      go("hold_wait")
    elseif dt > 40 then
      return fail("no traffic car of '%s' to steal in 40 s", tostring(model))
    end
  elseif C.phase == "hold_wait" then
    local amb = C.hold.amb
    if amb.Speed < 0.1 and dt > 0.5 then
      local ap = approach(amb, C.hold.i)
      if ap then C.ap = ap; go("place")
      else C.bad[C.hold.i] = true; C.hold = nil; go("find") end
    elseif dt > 6 then
      C.bad[C.hold.i] = true; C.hold = nil; go("find")
    end
  elseif C.phase == "place" then
    local ap = approach(C.hold.amb, C.hold.i) or C.ap
    a.placePed(ap.start, math.atan(ap.door.x - ap.start.x, ap.door.z - ap.start.z))
    go("walk_wait")
  elseif C.phase == "walk_wait" then
    if dt > 0.6 then keys("UP"); go("walk") end
  elseif C.phase == "walk" then
    local d = bodyDist(a.getPosition(), C.hold.amb)
    if d < 0.75 or dt > 3.5 then keys(nil); go("tap_wait") end
  elseif C.phase == "tap_wait" then
    if dt > 0.35 then
      local d = bodyDist(a.getPosition(), C.hold.amb)
      if d > H.modCfg.enterReach or C.hold.amb.Instance.Flags == 0 then
        T.log("target moved off before the E (%.2f m from its body)", d)
        C.bad[C.hold.i] = true; C.hold = nil; go("find"); return
      end
      C.want = C.hold.model
      T.log("KEYS tap E")
      go("jack_wait")
    end
  elseif C.phase == "jack_wait" then
    if not a.isOnFoot() then
      local name = string.lower(tostring(a.getCarName()))
      if dt > 0.3 then
        if name ~= C.want then return fail("E got you a '%s', not the '%s'", name, C.want) end
        C.hold = nil
        C.round = C.round + 1
        C.tries, C.damaged = 0, false
        T.log("RESULT ok round %d: carjacked a '%s' with real E (car switches %d)", C.round, name, a.carSwitches())
        if a.getWanted() > 0 then a.clearWanted("test: the carjack was seen"); T.log("wanted after the carjack: cleared by the test") end
        T.log("SHOT jo_jacked_%d", C.round)
        go("damage")
      end
    elseif dt > 5 then
      C.taps = (C.taps or 0) + 1
      if C.taps > 3 then return fail("the carjack never happened") end
      T.log("not in the car 5 s after E: again"); go("find")
    end
  elseif C.phase == "damage" then
    if dt > 1.2 then
      local dmg = Player.Car.CarDamage
      local frac = 0
      if C.round == 1 and not C.noDamage then
        frac = 0.3
        if not C.damaged then pcall(function() dmg:AddDamage(dmg.MaxDamage * frac) end) end
        C.damaged = true
      end
      C.applied = frac
      T.log("damage: %.1f of %.1f (applied %.0f %%)", dmg.DamageAmount, dmg.MaxDamage, frac * 100)
      -- to the garage's approach
      C.g = C.off and C.garage or jobs().order().garage
      C.lane, C.dir = approachLine(C.g)
      C.tries = (C.tries or 0) + 1
      placeCar(C.lane - C.dir * 35, C.dir)
      T.log("car put 35 m before the garage on its lane, facing %s (try %d)", vs(C.dir), C.tries)
      go("settle")
    end
  elseif C.phase == "settle" then
    if dt > 1.0 then
      T.log("SHOT jo_drive_%d", C.round)
      C.wantedRaised, C.stillFor = false, 0
      go("drive")
    end
  elseif C.phase == "drive" then
    local p = Player.Car:GetICS():GetPosition()
    local s = dot(C.g.pos - p, C.dir)
    local speed = T.carSpeed()
    -- (signed: DOWN held while braking turns into reverse once stopped)
    local fwd = dot(Player.Car:GetICS().Velocity, C.dir)
    if not C.wantedRaised and C.round == 1 and not C.noWanted and not C.off and s < 18 then
      a.raiseWanted("test: wanted at the garage")
      C.wantedRaised = true
      -- line 1 from here on (the pay-off's hint and the garage's refusal
      -- used to take turns; one combined message now)
      C.line1 = {}
      if a.watchHud then
        a.watchHud(function(text) C.line1[#C.line1 + 1] = { t = os.clock(), text = tostring(text) } end)
      end
      T.log("made wanted %.0f m before the garage: %d star(s)", s, a.getWanted())
    end
    if a.respawnPending() or string.lower(tostring(a.getCarName())) ~= C.want then
      return fail("busted or out of the car on the way to the garage (respawn %s, car '%s')", tostring(a.respawnPending()),
                  tostring(a.getCarName()))
    end
    -- throttle until the braking distance (+1 m), then brake to a stop; no
    -- throttle again once within 5 m (it used to hunt UP / DOWN at the line
    -- and never count as stopped: busted there once)
    local brake = speed * speed / (2 * 5) + 2
    if s > brake + 1 and s > 5 then
      keys(speed < 9 and "UP" or nil)
    elseif fwd > 0.5 then
      keys("DOWN")
    else
      keys(nil)
    end
    if speed < 0.3 and s < brake + 3 then C.stillFor = C.stillFor + (1 / 60) else C.stillFor = 0 end
    if C.stillFor > 0.3 then
      keys(nil)
      T.log("stopped %.1f m before the garage, %.1f m from it (lane %.1f m), %.1f s after setting off", s, flat(p, C.g.pos),
            flat(p, C.g.pos), dt)
      C.stopAt = now
      go(C.off and "off_wait" or (C.wantedRaised and "refuse_wait" or "deliver_wait"))
      C.deliveredBefore = jobs().session().delivered
      C.refusedBefore = jobs().session().refused
    elseif dt > 20 or s < -10 or (speed < 0.3 and dt > 6 and s > brake + 3) then
      keys(nil)
      if C.tries >= 3 then return fail("never stopped at the garage (%.0f m before it, %.1f m/s)", s, speed) end
      T.log("drive failed (%.0f m before the garage, %.1f m/s after %.0f s): again", s, speed, dt)
      C.phase = "damage"; C.t = now - 2
    end
  elseif C.phase == "refuse_wait" then
    local se = jobs().session()
    if se.delivered > C.deliveredBefore then return fail("delivered while wanted (%d stars)", a.getWanted()) end
    if se.refused > C.refusedBefore then
      if not C.refusedAt then
        C.refusedAt = now
        T.log("RESULT ok refused while wanted (%d star(s)) %.1f s after stopping: '%s'", a.getWanted(), dt,
              tostring(jobs().state().lastText))
      end
      if now - C.refusedAt > 0.5 and not C.refusedShot then
        T.log("SHOT jo_refused"); jobState("refused"); C.refusedShot = now
      end
      if C.refusedShot and now - C.refusedShot > 0.6 and now - C.refusedAt > 4.6 then
        -- what line 1 said at the garage while wanted (the refusal repeats
        -- every carJobRefuseRepeat s, the pay-off's price every payoffHintEvery s)
        if a.watchHud then a.watchHud(nil) end
        local kinds, said = {}, {}
        for _, m in ipairs(C.line1 or {}) do
          if m.text:find("cops") or m.text:find("[Pp]ay") then
            if not kinds[m.text] then kinds[m.text] = true; said[#said + 1] = "'" .. m.text .. "'" end
          end
        end
        local shown = 0
        for _, m in ipairs(C.line1 or {}) do if m.text:find("cops") or m.text:find("[Pp]ay") then shown = shown + 1 end end
        T.log("RESULT %s line 1 at the garage while wanted: %d different message(s) in %d shown over %.1f s: %s",
              #said == 1 and "ok" or "FAIL", #said, shown, now - (C.line1[1] and C.line1[1].t or now), table.concat(said, ", "))
        a.clearWanted("test: lost them")
        T.log("wanted cleared by the test: %d star(s)", a.getWanted())
        go("deliver_wait")
      end
    elseif dt > 5 then
      return fail("not refused in 5 s while wanted (%d stars, in zone %s)", a.getWanted(),
                  tostring(jobs().state().zone and jobs().state().zone.inside))
    end
  elseif C.phase == "deliver_wait" then
    local se = jobs().session()
    if se.delivered > C.deliveredBefore then
      local L = se.last
      local footD = flat(a.getPosition(), C.g.pos)
      T.log("RESULT ok round %d: delivered a %s %.1f s after the stop: base $%d, damage %.0f %% (applied %.0f %%), cut $%d, paid $%d; total $%d; on foot %s, %.1f m from the garage",
            C.round, L.label, now - C.stopAt, L.base, L.damage * 100, C.applied * 100, L.cut, L.pay, se.cash, tostring(a.isOnFoot()), footD)
      if not a.isOnFoot() then return fail("still in the car after the delivery") end
      if footD > 8 then return fail("on foot %.1f m from the garage", footD) end
      local want = math.floor(L.base * L.damage + 0.5)
      if math.abs(L.cut - want) > 1 or L.pay ~= L.base - L.cut then return fail("pay sums wrong (cut %d, expected %d)", L.cut, want) end
      if C.applied > 0 and L.cut < math.floor(L.base * C.applied) - 1 then return fail("damage cut %d below the %.0f %% applied", L.cut, C.applied * 100) end
      if C.applied == 0 and L.damage > 0.05 then T.log("note: %.0f %% damage from the drive itself", L.damage * 100) end
      C.paid = (C.paid or 0) + L.pay
      if se.cash ~= C.cash0 + C.paid then return fail("total $%d, expected $%d", se.cash, C.cash0 + C.paid) end
      C.delivered = (C.delivered or 0) + 1
      C.lastOrder = L.n
      C.shotAt = now
      C.gDone = C.gDone or {}
      C.gDone[C.round] = C.g
      go("delivered_shot")
    elseif dt > 4 then
      return fail("not delivered within 4 s of %s (in zone %s, wanted %d)", C.refusedAt and "the cops being called off" or "stopping",
                  tostring(jobs().state().zone and jobs().state().zone.inside), a.getWanted())
    end
  elseif C.phase == "delivered_shot" then
    if dt > 0.5 then T.log("SHOT jo_delivered_%d", C.round); jobState("delivered"); go("next_wait") end
  elseif C.phase == "next_wait" then
    local o = jobs().order()
    if o and o.n > C.lastOrder then
      T.log("RESULT ok next order #%d %.1f s after the delivery: a %s ('%s') to the %s (nearest-%s, the last was the %s), pays $%d",
            o.n, dt + 0.5, o.label, o.model, o.garage.name, tostring(jobs().state().garageRank), C.g and C.g.name or "-", o.pay)
      if #jobs().garages() > 1 and o.garage == C.g then return fail("the next order came from the same garage") end
      jobState("next")
      go("next_shot")
    elseif dt > (H.modCfg.carJobNextDelay or 4) + 4 then
      return fail("no next order in %.0f s", dt)
    end
  elseif C.phase == "next_shot" then
    if dt > 1.0 and not C.nextShot then T.log("SHOT jo_next_%d", C.round); C.nextShot = true; setMap(1) end
    if dt > 2.0 then
      T.log("SHOT jo_map_%d", C.round); jobState("map")
      C.nextShot = nil
      if C.round >= C.rounds then go("summary") else C.putAway0 = jobs().state().stats.putAway; go("find2") end
    end
  elseif C.phase == "find2" then
    if dt > 0.5 then setMap(0); C.bad = {}; go("find") end
  elseif C.phase == "off_wait" then
    if dt > 4 then
      local se = jobs().session()
      local st = jobs().state()
      T.log("SHOT jo_off_stopped")
      jobState("control")
      if se.delivered ~= 0 or se.cash ~= C.cash0 or jobs().order() or (st and st.line) then
        return fail("control: something happened with carJobs off (delivered %d, cash %d, order %s, line %s)", se.delivered, se.cash,
                    tostring(jobs().order()), tostring(st and st.line))
      end
      if a.isOnFoot() then return fail("control: put on foot at the garage with carJobs off") end
      T.log("RESULT ok control: stopped in the garage's zone with carJobs off: still in the car, nothing paid, no order, no line")
      go("end")
    end
  elseif C.phase == "summary" then
    local se = jobs().session()
    local st = jobs().state()
    T.log("RESULT car_job summary: %d delivered, total $%d, refused %d, wrong car %d, put away %d, re-ordered by the test %d, map icon draws %d",
          se.delivered, se.cash, se.refused, se.wrongCar, st.stats.putAway, C.reordered or 0, st.stats.mapDraws)
    if C.rounds > 1 and st.stats.putAway < 1 then return fail("the first delivered car was never put away") end
    if st.stats.mapDraws < 1 then return fail("the garage was never drawn on the HUD map") end
    go("end")
  elseif C.phase == "end" then
    keys(nil)
    if dt > 1.0 then C.done = true; T.quit() end
  end

  -- the delivered car put away (second round, once you're in another car)
  if C.round >= 2 and C.putAway0 and not C.putAwaySeen and jobs().state().stats.putAway > C.putAway0 then
    C.putAwaySeen = true
    T.log("RESULT ok the first delivered car was put away (you're %.0f m from the %s)", flat(a.getPosition(), C.gDone[1].pos), C.gDone[1].name)
  end
end

local function carJob()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local t = to()
        C = { phase = "start", t = os.clock(), bad = {}, round = 0, rounds = (t:find("one") or t == "vp") and 1 or 2, vp = t == "vp",
              off = t:find("off") ~= nil, noWanted = t:find("nowanted") ~= nil, noDamage = t:find("nodamage") ~= nil }
        -- the carjacks add no heat (the wanted step is the test's own)
        H.modCfg.crimes.carjack = { heat = 0, witness = "cop", label = "Carjacking!" }
        if C.off then H.modCfg.carJobs = false end
        -- (hot orders and taxi fares have their own scenarios: hot_order, taxi_fare)
        H.modCfg.carJobHot = false
        H.modCfg.taxiFares = false
        H.modCfg.deliveries, H.modCfg.getaways = false, false  -- (delivery_job, getaway_job)
        local g = jobs().garages()[1]
        C.garage = g
        C.cash0 = jobs().session().cash
        T.log("car_job (to=%s): carJobs %s, city %s, garage %s (road %s), radius %.1f m, %d round(s)", t, tostring(H.modCfg.carJobs),
              city(), g and vs(g.pos) or "none", g and g.fwd and vs(g.fwd) or "-", H.modCfg.carJobRadius, C.rounds)
        if not g then T.log("RESULT FAIL no garage in %s", city()); T.quit() end
      end },
    { from = 31, to = 1e9, each = function(T, f) carJobTick(T, f) end },
    { at = 60 * 600, done = true },
  }
end

-------------------------------------------------------------------------------
-- job_probe
-------------------------------------------------------------------------------
local P
local function probe()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        H.modCfg.getaways = false  -- (its offer would take turns with the order on line 2)
        P = { real = jobs().garages() }
        for i, g in ipairs(P.real) do T.log("config garage %d '%s' at %s, road %s", i, g.name, vs(g.pos), g.fwd and vs(g.fwd) or "-") end
        local list, seen = jobs().modelsInTraffic()
        local parts = {}
        for _, m in ipairs(list) do parts[#parts + 1] = m .. "=" .. seen[m] end
        T.log("models in traffic: %s", table.concat(parts, ", "))
      end },
    { at = 100, run = function(T)
        local m = Player.Car:GetICS():GetMatrix()
        jobs().setGarage(m:GetRow(3) + m:GetRow(2) * -80.0, "garage")
        if not jobs().order() then T.log("post: %s", tostring(jobs().postOrder(nil))) end
        jobState("ahead")
      end },
    { at = 160, run = function(T) jobState("in car"); T.log("SHOT jp_car") end },
    -- the camera turned 90 degrees to the right of the car: the garage is
    -- still "ahead" of the car (carJobDirFromCar), "left" of the camera
    { at = 200, run = function(T)
        local m = Player.Car:GetICS():GetMatrix()
        local c = m:GetRow(3)
        local right = m:GetRow(0)
        api().setCameraOverride(true)
        H.aimFreecam(c + v(0, 3, 0) - right * 6.0, c + right * 40.0 + v(0, 1, 0))
      end },
    { at = 250, run = function(T)
        local st = jobs().state()
        local line = tostring(st and st.line)
        jobState("camera turned right")
        T.log("SHOT jp_cam_side")
        local fromCar = H.modCfg.carJobDirFromCar ~= false
        local ahead = line:find("ahead$") ~= nil
        if fromCar == ahead then
          T.log("RESULT ok direction with the camera turned 90 degrees right: '%s' (from the %s)", line, fromCar and "car" or "camera")
        else
          T.log("RESULT FAIL direction with the camera turned 90 degrees right: '%s' (carJobDirFromCar %s)", line, tostring(fromCar))
        end
      end },
    { at = 280, run = function(T) Player.CamView:SetCam(Player.NearCam); api().setCameraOverride(false) end },
    { at = 300, run = function(T) jobState("in car later"); T.log("SHOT jp_car_line") end },
    { at = 320, run = function(T) setMap(1) end },
    { at = 360, run = function(T) T.log("SHOT jp_map") end },
    { at = 380, run = function(T) T.log("KEYS tap E") end },
    { at = 460, run = function(T) jobState("on foot"); T.log("SHOT jp_foot") end },
    { at = 480, run = function(T)
        local m = Player.Car:GetICS():GetMatrix()
        jobs().setGarage(m:GetRow(3) + m:GetRow(0) * 80, "garage")
      end },
    { at = 540, run = function(T) jobState("right"); T.log("SHOT jp_right") end },
    { at = 560, run = function(T)
        setMap(0)
        api().setCameraOverride(true)
        local g = P.real and P.real[1]
        if g then H.aimFreecam(g.pos + v(0, 35, 0) + (g.fwd or v(1, 0, 0)) * -10, g.pos); T.log("SHOT jp_garage_top") end
      end },
    { at = 600, run = function(T)
        local g = P.real and P.real[1]
        if g and g.fwd then H.aimFreecam(g.pos - g.fwd * 30 + v(0, 4, 0), g.pos); T.log("SHOT jp_garage_road") end
      end },
    { at = 650, done = true },
  }
end

-------------------------------------------------------------------------------
-- job_spots
-------------------------------------------------------------------------------
local function clearAlong(p, d, max)
  local o = p + v(0, 1.2, 0)
  local hit = PHYS:Collide(o, o + d * max)
  return hit and hit.NormalizedDistance * max or max
end

local SP
local function spots()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        H.modCfg.carJobs = false
        local saved = H.modCfg.carJobGarages
        if to() == "config" then
          -- the configured garages (as snapped), each with its approach checks
          local found = {}
          local cops = {}
          for i = 0, AIMAP.NumPolice - 1 do
            local cop = AIMAP:Police(i)
            if cop and cop.Car then cops[#cops + 1] = cop.Car.Instance:GetMatrix():GetRow(3) end
          end
          for k, g in ipairs(jobs().garages()) do
            local lane, d = approachLine(g)
            local copD = math.huge
            for _, p in ipairs(cops) do copD = math.min(copD, flat(p, g.pos)) end
            local e = { pos = g.pos, lane = lane, dir = d, anchor = g.anchor, back = clearAlong(lane, d * -1.0, 60),
                        ahead = clearAlong(lane, d, 30), copD = copD, name = g.name }
            T.log("GARAGE %d '%s': kerb %s (config %s, %.1f m off), clear %.0f m before / %.0f m after on the lane, nearest cop %.0f m, top surface %s",
                  k, g.name, vs(g.pos), vs(g.anchor), flat(g.pos, g.anchor), e.back, e.ahead, copD,
                  tostring(api().onTopSurface(g.walk or g.pos)))
            if e.back < 40 then T.log("RESULT FAIL garage '%s': only %.0f m of clear lane before it", g.name, e.back) end
            found[#found + 1] = e
          end
          SP = { list = found, k = 0 }
          return
        end
        local cops = {}
        for i = 0, AIMAP.NumPolice - 1 do
          local cop = AIMAP:Police(i)
          if cop and cop.Car then cops[#cops + 1] = cop.Car.Instance:GetMatrix():GetRow(3) end
        end
        local found = {}
        local n = AIMAP.NumIntersections
        local step = math.max(1, math.floor(n / 60))
        for i = 0, n - 1, step do
          local c = AIMAP:Intersection(i).Center
          local g = jobs().setGarage(c, "probe", true)
          -- (not the city's far corners)
          if g and g.fwd and math.abs(g.pos.x) < 1500 and math.abs(g.pos.z) < 1500 then
            local dup = false
            for _, e in ipairs(found) do if flat(e.pos, g.pos) < 25 then dup = true break end end
            if not dup then
              local lane, d = approachLine(g)
              local copD = math.huge
              for _, p in ipairs(cops) do copD = math.min(copD, flat(p, g.pos)) end
              local e = { pos = g.pos, fwd = g.fwd, walk = g.walk, back = clearAlong(lane, d * -1.0, 60), ahead = clearAlong(lane, d, 30),
                          copD = copD, anchor = c, lane = lane, dir = d }
              e.score = math.min(e.back, 60) + math.min(e.ahead, 30) + math.min(copD, 200) / 10
              found[#found + 1] = e
            end
          end
        end
        H.modCfg.carJobGarages = saved
        table.sort(found, function(x, y) return x.score > y.score end)
        for k, e in ipairs(found) do
          T.log("SPOT %d: kerb %s (from intersection %s), clear %.0f m before / %.0f m after on the lane, nearest cop %.0f m, score %.1f",
                k, vs(e.pos), vs(e.anchor), e.back, e.ahead, e.copD, e.score)
        end
        SP = { list = found, k = 0 }
      end },
    -- each candidate: the car put on its lane 25 m before it, the car's own camera
    { from = 60, to = 1e9, each = function(T, f)
        if not SP or SP.done then return end
        if (f - 60) % 90 ~= 0 then return end
        local idx = math.floor((f - 60) / 90) + 1
        local e = SP.list[idx]
        if not e or idx > (tonumber(to()) or 8) then SP.done = true; T.quit(); return end
        if e.name then T.log("shot js_%d: the '%s' garage, the car 25 m before it", idx, e.name) end
        api().setCameraOverride(false)
        placeCar(e.lane - e.dir * 25, e.dir)
        Player.CamView:SetCam(Player.NearCam)
        SP.shotAt = f + 45
        SP.idx = idx
      end },
    { from = 60, to = 1e9, each = function(T, f)
        if SP and SP.shotAt == f then T.log("SHOT js_%d", SP.idx) end
      end },
    { at = 60 * 120, done = true },
  }
end

-- for taxijobs.lua
F.h = { findCar = function(...) return findCar(...) end, approach = function(...) return approach(...) end,
        approachLine = function(g) return approachLine(g) end, placeCar = function(p, d) return placeCar(p, d) end,
        bodyDist = function(p, amb) return bodyDist(p, amb) end, jobState = function(l) return jobState(l) end,
        setMap = function(m) return setMap(m) end, driverSide = function() return driverSide() end }

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.car_job = carJob()
  scenarios.job_probe = probe()
  scenarios.job_spots = spots()
end

return F
