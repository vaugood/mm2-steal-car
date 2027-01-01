-- Modtown Madness 2 autotest: taxi fares and hot orders (more-jobs branch:
-- taxi.lua, jobs.lua). Registered from main.lua after carjobs.lua, whose
-- helpers it uses (finding a car to steal, the garage approach).
--
--   taxi_fare [to=one|off]   (car=vpcab: start in the London Cab, no carjack)
--       In your own car (not a taxi) for 6 s: no fare may be offered. E
--       out, carjack a taxi of the city (va_taxi_f / va_cab_l; held with
--       SetSpeedCap(0), real UP to its door, real E). A fare must be
--       offered within the delay + 10 s (shot tf_offer_<n>); the car is put
--       on the lane 35 m before the waiting ped and driven in with real UP /
--       DOWN (tf_approach_<n>), stopping beside them: they must walk to the
--       car and get in (tf_boarding_<n>, tf_aboard_<n>), the drop-off must
--       be 240-1380 m off, and HUD line 2's direction word must match the
--       car's heading. Round 1: 10 % damage, the car is put 35 m before
--       the drop-off and driven in: paid base - round(base x damage x 2),
--       the passenger gets out and walks off (tf_paid_1, tf_walkoff_1; the
--       HUD map on: tf_map). Round 2: picked up, then made wanted: the fare
--       must be cancelled (tf_cancel_wanted); the cops are called off.
--       Round 3: picked up, then real E: cancelled, you're on foot
--       (tf_cancel_exit). to=one: round 1 only. to=off (taxiFares false):
--       the control: no offer in 12 s in the taxi (FAILs if one comes).
--   hot_order [to=off]
--       carJobHotChance 1: the first order must be hot (pay = base x
--       carJobHotBonus; shot ho_order). Steal the ordered model (as above;
--       none in 15 s: the test re-posts a hot order for a model it can
--       steal): within 2 s you must be wanted (ho_hot). Busts held off. Put
--       35 m before the garage, driven in: refused while wanted
--       (ho_refused); the cops are called off (api.clearWanted, standing in
--       for losing them): delivered, paid the bonus (ho_delivered); not
--       wanted again within 3 s on foot. to=off (carJobHot false) is the
--       control: the order isn't hot, the steal brings no stars, delivered
--       at once at the base pay.

local X = {}
local T, H, CJ

local function v(x, y, z) return Vector3(x, y, z) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function api() return H.onfootApi() end
local function jobs() return api().jobs end
local function taxi() return jobs().taxi end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function vs(a) return a and string.format("(%.1f, %.1f, %.1f)", a.x, a.y, a.z) or "-" end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function city() return string.lower(tostring(MMSTATE.CityName)) end

-------------------------------------------------------------------------------
-- keys, stealing a car, driving up to a kerb
-------------------------------------------------------------------------------
local K = { held = nil }
local function keys(want)
  if want == K.held then return end
  if K.held then T.log("KEYS up %s", K.held) end
  if want then T.log("KEYS down %s", want) end
  K.held = want
end

-- St = { phase, t, bad, model, avoid, reorder(anyModel) }; returns "done" or nil, St.fail on failure
local function stealTick(St)
  local now = os.clock()
  local dt = now - St.t
  local a = api()
  local function go(p) St.phase, St.t = p, now end
  if St.hold and St.phase ~= "done" then pcall(function() St.hold.amb:SetSpeedCap(0) end) end
  if St.phase == "exit" then
    if a.isOnFoot() then T.log("got out (E)"); go("find")
    elseif T.carSpeed() < 1 and (not St.tapAt or now - St.tapAt > 0.6) then T.log("KEYS tap E"); St.tapAt = now
    elseif dt > 10 then St.fail = "never got out of the car" end
  elseif St.phase == "find" then
    local best = CJ.findCar(St.model, a.getPosition(), St.bad, St.avoid, 60)
    if not best and dt > 20 and St.model then
      -- (none alone in 12 m: any of the model with a clear door)
      local from = a.getPosition()
      for i = 0, AIMAP.NumAmbientVehicles - 1 do
        local amb = AIMAP:Vehicle(i)
        if amb and amb.Instance.Flags ~= 0 and not amb.InAccident and not St.bad[i] then
          local n = amb.Instance:GetName()
          n = n and string.lower((n:gsub("_[Bb][Oo][Dd][Yy]$", ""))) or ""
          local c = amb:GetMatrix():GetRow(3)
          if n == St.model and not (St.avoid and flat(c, St.avoid) < 60) and CJ.approach(amb, i) then
            local d = flat(c, from)
            if not best or d < best.d then best = { amb = amb, i = i, d = d, model = n } end
          end
        end
      end
      if best and not St.loose then St.loose = true; T.log("no lone '%s' in 20 s: taking one with other traffic near", St.model) end
    end
    if not best and dt > 15 and St.reorder then
      local any = CJ.findCar(nil, a.getPosition(), St.bad, St.avoid, 60)
      if any then
        T.log("no '%s' with a clear door in 15 s: the test re-posts the order for '%s'", tostring(St.model), any.model)
        St.reorder(any.model)
        St.model = any.model
        St.reordered = (St.reordered or 0) + 1
        best = any
      end
    end
    if best then
      St.hold = best
      T.log("target: traffic #%d '%s', %.0f m off; held with SetSpeedCap(0)", best.i, best.model, best.d)
      go("hold_wait")
    elseif dt > 45 then
      St.fail = string.format("no traffic car of '%s' to steal in 45 s", tostring(St.model))
    end
  elseif St.phase == "hold_wait" then
    local amb = St.hold.amb
    if amb.Speed < 0.1 and dt > 0.5 then
      local ap = CJ.approach(amb, St.hold.i)
      if ap then St.ap = ap; go("place") else St.bad[St.hold.i] = true; St.hold = nil; go("find") end
    elseif dt > 6 then
      -- (far off a car isn't driven and its Speed never drops: go there once)
      St.went = St.went or {}
      local ap = not St.went[St.hold.i] and CJ.approach(amb, St.hold.i)
      St.went[St.hold.i] = true
      if ap then
        T.log("target #%d doesn't stop from here: going to it", St.hold.i)
        a.placePed(ap.start, math.atan(ap.door.x - ap.start.x, ap.door.z - ap.start.z)); St.t = now
      else St.bad[St.hold.i] = true; St.hold = nil; go("find") end
    end
  elseif St.phase == "place" then
    local ap = CJ.approach(St.hold.amb, St.hold.i) or St.ap
    a.placePed(ap.start, math.atan(ap.door.x - ap.start.x, ap.door.z - ap.start.z))
    go("walk_wait")
  elseif St.phase == "walk_wait" then
    if dt > 0.6 then keys("UP"); go("walk") end
  elseif St.phase == "walk" then
    if CJ.bodyDist(a.getPosition(), St.hold.amb) < 0.75 or dt > 3.5 then keys(nil); go("tap_wait") end
  elseif St.phase == "tap_wait" then
    if dt > 0.35 then
      local d = CJ.bodyDist(a.getPosition(), St.hold.amb)
      if d > H.modCfg.enterReach or St.hold.amb.Instance.Flags == 0 then
        T.log("target moved off before the E (%.2f m from its body)", d)
        St.bad[St.hold.i] = true; St.hold = nil; go("find"); return
      end
      St.want = St.hold.model
      T.log("KEYS tap E")
      go("jack_wait")
    end
  elseif St.phase == "jack_wait" then
    if not a.isOnFoot() then
      if dt > 0.3 then
        local name = string.lower(tostring(a.getCarName()))
        if name ~= St.want then St.fail = string.format("E got you a '%s', not the '%s'", name, St.want) return end
        St.hold = nil
        St.got = name
        go("done")
        return "done"
      end
    elseif dt > 5 then
      St.taps = (St.taps or 0) + 1
      if St.taps > 3 then St.fail = "the carjack never happened" return end
      T.log("not in the car 5 s after E: again"); go("find")
    end
  elseif St.phase == "done" then
    return "done"
  end
end

-- D = { g = { pos, fwd, walk }, lane, dir, phase, t, tries, label }; returns "stopped" or nil, D.fail on failure
local function driveStart(pos, fwd, walk, label)
  local g = { pos = pos, fwd = fwd, walk = walk }
  local lane, dir = CJ.approachLine(g)
  return { g = g, lane = lane, dir = dir, phase = "place", t = os.clock(), tries = 0, label = label }
end

-- (loose-ends) the road `dist` m back from `from` along -dir, followed in
-- 1 m steps from the kerb's height (each step looks 2 m up and down from
-- the last): on a hill it climbs or drops with the road, on a
-- split-level road it stays on the kerb's deck. nil where the road ends.
local function traceBack(from, dir, dist)
  local hit = PHYS:Collide(from + v(0, 2.0, 0), from - v(0, 3.0, 0))
  if not hit then return nil, string.format("no ground at the lane %s", vs(from)) end
  local y = hit.Point.y
  -- (1 m steps, 2 m up or down each; a step with no ground is skipped, up
  -- to 6 in a row, the next looking 1 m further up and down per step
  -- missed: sf's (-301, -448) hill has a ~4 m gap in the road's
  -- collision at its crest, nothing even 18 m down)
  local n, miss = math.ceil(dist), 0
  for k = 1, n do
    local q = from - dir * (dist * k / n)
    local h = PHYS:Collide(v(q.x, y + 2.0 + miss, q.z), v(q.x, y - 2.0 - miss, q.z))
    if h then
      y, miss = h.Point.y, 0
    else
      miss = miss + 1
      if miss > 6 or k == n then
        -- (the ground along the way, first hit from 8 m above to 10 m below the kerb, every 2 m)
        local prof = {}
        for s = 0, dist, 2 do
          local p = from - dir * s
          local g = PHYS:Collide(v(p.x, from.y + 8, p.z), v(p.x, from.y - 10, p.z))
          prof[#prof + 1] = string.format("%d:%s", s, g and string.format("%.1f", g.Point.y - from.y) or "-")
        end
        return nil, string.format("no road %.1f m back (from y %.1f); ground vs the lane: %s", dist * k / n, y, table.concat(prof, " "))
      end
    end
  end
  local q = from - dir * dist
  return v(q.x, y, q.z)
end

-- the car on the traced road (CJ.placeCar takes the first ground from 5 m
-- above: on a split-level road maybe the deck below)
local function placeAt(p, d)
  local r = v(-d.z, 0, d.x)
  local ics = Player.Car:GetICS()
  ics:SetMatrix(Matrix34(r.x, 0, r.z, 0, 1, 0, -d.x, 0, -d.z, p.x, p.y + 0.6, p.z))
  ics.Velocity = v(0, 0, 0)
  ics.AngVelocity = v(0, 0, 0)
end

-- The approach: 35 m back along the road's way, else 35 m from the other
-- way (the drop-off only asks for a stop within its radius), then 15 m
-- each way; D.way is the first to try (a failed drive moves it on: sf's
-- (-301, -448) by Coit Tower is a road end, the way in from one side is a
-- grass bank up to barriers). None traced, or testTraceApproach false
-- (the control run): the old placing, 35 m back from the kerb's height.
local WAYS = { { 1, 35 }, { -1, 35 }, { 1, 15 }, { -1, 15 } }
local function placeApproach(D)
  D.at = nil
  D.dir0 = D.dir0 or D.dir
  if H.modCfg.testTraceApproach ~= false then
    for i = D.way or 1, #WAYS do
      local d, back = D.dir0 * WAYS[i][1], WAYS[i][2]
      local at, why = traceBack(D.lane, d, back)
      if at then
        D.way, D.dir, D.back, D.at = i, d, back, at
        T.log("approach traced: %.0f m back %s, %.1f m %s the kerb", back, WAYS[i][1] > 0 and "along the road" or "from the other way",
              math.abs(at.y - D.g.pos.y), at.y < D.g.pos.y and "below" or "above")
        placeAt(at, d)
        return
      end
      T.log("approach %d not traced: %s", i, tostring(why))
    end
  end
  D.dir, D.back = D.dir0, 35
  CJ.placeCar(D.lane - D.dir * 35, D.dir)
end

local function driveTick(D, wantCar)
  local now = os.clock()
  local dt = now - D.t
  local a = api()
  if D.phase == "place" then
    D.tries = D.tries + 1
    placeApproach(D)
    T.log("car put %d m before the %s on its lane, facing %s (try %d)%s", D.back or 35, D.label, vs(D.dir), D.tries,
          D.at and string.format(", on the road traced from the kerb (%.1f m %s it)", math.abs(D.at.y - D.g.pos.y),
                                 D.at.y < D.g.pos.y and "below" or "above") or "")
    D.phase, D.t, D.replaced = "settle", now, false
  elseif D.phase == "settle" then
    -- (placed again once there: far from where it was, the ground under it
    -- may not have been there to find yet; a drop-off on the Golden Gate
    -- bridge put the car in the bay below)
    if dt > 0.4 and not D.replaced then D.replaced = true; placeApproach(D) end
    if dt > 1.2 then
      -- (fell off: a kerb spot whose pavement line is on the road side, as
      -- on the Golden Gate bridge, puts "the lane" outside the railing:
      -- the other side of the kerb spot instead)
      -- (loose-ends: measured from the traced road, not the kerb: on a hill
      -- 35 m back is 4-6 m below the kerb, and that sent the car to "the
      -- other side", onto the pavement: taxi_fare failed ~1 run in 2)
      local p = Player.Car:GetICS():GetPosition()
      local wantY = D.at and D.at.y or D.g.pos.y
      if D.at then T.log("car %.1f m from the traced road after placing", p.y - D.at.y) end
      if math.abs(p.y - wantY) > 3 and not D.mirrored then
        D.mirrored = true
        D.lane = v(2 * D.g.pos.x - D.lane.x, D.lane.y, 2 * D.g.pos.z - D.lane.z)
        T.log("car %.1f m below the %s's kerb after placing: the lane on its other side", D.g.pos.y - p.y, D.label)
        D.phase = "place"
        return
      end
      if D.tries == 1 and D.shot then T.log("SHOT %s", D.shot) end
      D.phase, D.t, D.stillFor = "drive", now, 0
    end
  elseif D.phase == "drive" then
    local p = Player.Car:GetICS():GetPosition()
    local s = dot(D.g.pos - p, D.dir)
    local speed = T.carSpeed()
    local fwd = dot(Player.Car:GetICS().Velocity, D.dir)
    if a.respawnPending() or a.isOnFoot() or (wantCar and string.lower(tostring(a.getCarName())) ~= wantCar) then
      keys(nil)
      D.fail = string.format("busted or out of the car on the way to the %s (respawn %s, car '%s')", D.label,
                             tostring(a.respawnPending()), tostring(a.getCarName()))
      return
    end
    local brake = speed * speed / (2 * 5) + 2
    if s > brake + 1 and s > 5 then keys(speed < 9 and "UP" or nil)
    elseif fwd > 0.5 then keys("DOWN")
    else keys(nil) end
    if speed < 0.3 and s < brake + 4 then D.stillFor = D.stillFor + (1 / 60) else D.stillFor = 0 end
    if D.stillFor > 0.3 then
      keys(nil)
      D.stopS, D.stopDist = s, flat(p, D.g.pos)
      T.log("stopped %.1f m before the %s, %.1f m from it, %.1f s after setting off", s, D.label, D.stopDist, dt)
      D.phase = "stopped"
      return "stopped"
    elseif dt > 20 or s < -10 or (speed < 0.3 and dt > 6 and s > brake + 4) then
      keys(nil)
      if D.tries >= (D.at and #WAYS or 3) then D.fail = string.format("never stopped at the %s (%.0f m before it, %.1f m/s)", D.label, s, speed) return end
      T.log("drive failed (%.0f m before the %s, %.1f m/s after %.0f s): again", s, D.label, speed, dt)
      -- (loose-ends: traced, the next way in)
      if D.at then D.way = (D.way or 1) + 1 end
      D.phase = "place"
    end
  elseif D.phase == "stopped" then
    return "stopped"
  end
end

-- the direction word the HUD should show for p from the car's heading
local SECTORS = { "ahead", "ahead right", "right", "behind right", "behind", "behind left", "left", "ahead left" }
local function carSector(p)
  local m = Player.Car:GetICS():GetMatrix()
  local back, right, c = m:GetRow(2), m:GetRow(0), m:GetRow(3)
  local dx, dz = p.x - c.x, p.z - c.z
  local ang = math.atan(dx * right.x + dz * right.z, -(dx * back.x + dz * back.z))
  local x = ang / (2 * math.pi) * 8
  local k = math.floor(x + 0.5) % 8
  local edge = math.abs((x + 0.5) - math.floor(x + 0.5) - 0.5) > 0.38 -- within ~5 degrees of a boundary
  return SECTORS[k + 1], edge, math.deg(ang)
end
-- a route guidance line (job-routes: "Left in 80 m - drop-off 640 m"):
-- the direction word is replaced by the next turn (checked by job_route)
local function isRouteLine(line)
  -- (loose-ends: the cargo's condition before the way, "75%: u-turn - drop-off 830 m")
  line = line:gsub("^Fragile ", ""):gsub("^%d+%%: ", "")
  return line:find("%a %d+ m %- ") ~= nil or line:find("now %- ") ~= nil or line:find("[Tt]urn round %- ") ~= nil
         -- (chase-fixes: the turn word cut to keep the distance, "Right - drop-off 1250 m")
         or line:find("^[%a%-]+ ?[%a%-]* %- [%a%- ]+ %d+ m$") ~= nil
end
local function lineWord(line)
  if isRouteLine(line) then return "route" end
  for _, w in ipairs({ "ahead right", "ahead left", "behind right", "behind left", "ahead", "behind", "right", "left" }) do
    if line:sub(-#w) == w then return w end
  end
  return nil
end

-------------------------------------------------------------------------------
-- taxi_fare
-------------------------------------------------------------------------------
local C

local function fail(fmt, ...)
  keys(nil)
  T.log("RESULT FAIL " .. fmt, ...)
  C.phase, C.t = "end", os.clock()
end
local function go(phase) C.phase, C.t = phase, os.clock() end

local function taxiModel()
  for m in pairs(H.modCfg.taxiModels or {}) do
    -- the city's own: sf _f, London _l
    if m:sub(1, 3) == "va_" and (city() == "london") == (m:sub(-2) == "_l") then return m end
  end
end

local function fareState(label)
  local st = taxi().state()
  local f = st and st.fare
  local se = jobs().session()
  local js = jobs().state()
  T.log("FARE %s: fare %s, ped %s, dest %s, line '%s', walkers %d, stats offers %d boarded %d picked %d paid %d cancelled %d walked-off %d map %d; cash %d, fares %d",
        label, f and string.format("#%d %s", f.n, f.phase) or "none", vs(st and st.pedPos),
        f and f.dest and vs(f.dest.kerb) or "-", tostring(js and js.line), st and #st.walkers or 0,
        st.stats.offers, st.stats.boarded, st.stats.pickedUp, st.stats.paid, st.stats.cancelled, st.stats.walkedOff,
        st.stats.mapDraws, se.cash, se.fares or 0)
end

local function fareTick()
  if not C or C.done then return end
  local now = os.clock()
  local dt = now - C.t
  local a = api()
  local st = taxi().state()
  local f = st and st.fare

  if C.phase == "start" then
    if dt > 1.0 then
      local name = string.lower(tostring(a.getCarName()))
      if taxi().isTaxi(name) then
        -- started in a taxi (car=vpcab): no steal
        T.log("RESULT ok started in a taxi ('%s'): no carjack needed", name)
        C.model = name
        C.inTaxiAt = now
        go(C.off and "off_wait" or "offer_wait")
      else
        go("notaxi")
      end
    end
  elseif C.phase == "notaxi" then
    if f then return fail("a fare was offered in a '%s' (not a taxi)", tostring(a.getCarName())) end
    if dt > 6 then
      T.log("RESULT ok no fare in 6 s in your own '%s' (not a taxi)", tostring(a.getCarName()))
      local list, seen = jobs().modelsInTraffic()
      local parts = {}
      for _, m in ipairs(list) do parts[#parts + 1] = m .. "=" .. seen[m] end
      T.log("models in traffic: %s", table.concat(parts, ", "))
      C.St = { phase = "exit", t = now, bad = {}, model = C.model }
      go("steal")
    end
  elseif C.phase == "steal" then
    local r = stealTick(C.St)
    if C.St.fail then return fail("%s", C.St.fail) end
    if r == "done" then
      T.log("RESULT ok carjacked a '%s' (a taxi: %s) with real E", C.St.got, tostring(taxi().isTaxi(C.St.got)))
      if a.getWanted() > 0 then a.clearWanted("test: the carjack was seen"); T.log("wanted after the carjack: cleared by the test") end
      T.log("SHOT tf_jacked")
      C.inTaxiAt = now
      go(C.off and "off_wait" or "offer_wait")
    end
  elseif C.phase == "off_wait" then
    if f then return fail("control: a fare was offered with taxiFares off") end
    if dt > 12 then
      fareState("control")
      T.log("SHOT tf_off")
      T.log("RESULT ok control: no fare in 12 s in the taxi with taxiFares off; line '%s'", tostring(jobs().state().line))
      go("end")
    end
  elseif C.phase == "offer_wait" then
    if f and f.phase == "offer" then
      C.round = C.round + 1
      C.fare = f
      local d = flat(Player.Car:GetICS():GetPosition(), f.spot.walk)
      T.log("RESULT ok round %d: fare #%d offered %.1f s after %s: '%s' waiting %.0f m from the taxi at %s",
            C.round, f.n, dt, C.round == 1 and "getting in" or "the last fare", f.model, d, vs(f.spot.walk))
      go("offer_shot")
    elseif dt > (C.round == 0 and (H.modCfg.taxiFirstDelay or 3) or (H.modCfg.taxiNextDelay or 5)) + 10 then
      return fail("no fare offered in %.0f s in the taxi (err %s)", dt, tostring(st and st.err))
    end
  elseif C.phase == "offer_shot" then
    if dt > 0.9 then
      local line = tostring(jobs().state().line)
      T.log("SHOT tf_offer_%d", C.round)
      fareState("offer")
      if not (line:find("^Fare waiting") or (isRouteLine(line) and line:find("fare waiting"))) then return fail("HUD line 2 is '%s', not 'Fare waiting ...'", line) end
      local want, edge, deg = carSector(C.fare.spot.walk)
      local got = lineWord(line)
      T.log("RESULT %s offer line '%s': from the car's heading the ped is %s (%.0f deg)%s", (got == want or edge or got == "route") and "ok" or "FAIL",
            line, want, deg, got == "route" and " (route guidance)" or (edge and ", near a sector edge" or ""))
      C.D = driveStart(C.fare.spot.kerb, C.fare.spot.fwd, C.fare.spot.walk, "waiting fare")
      C.D.shot = "tf_approach_" .. C.round
      go("to_pickup")
    end
  elseif C.phase == "to_pickup" then
    if not f then return fail("the fare went away before the pick-up (%s)", tostring(st.last and st.last.why)) end
    local r = driveTick(C.D, C.model)
    if C.D.fail then return fail("%s", C.D.fail) end
    if r == "stopped" then C.stopAt = now; go("board_wait") end
  elseif C.phase == "board_wait" then
    if not f then return fail("the fare went away while getting in (%s)", tostring(st.last and st.last.why)) end
    if f.phase == "boarding" and not C.boardSeen then
      C.boardSeen = now
      T.log("RESULT ok round %d: they start to get in %.1f s after the stop (taxi %.1f m from the kerb spot)", C.round,
            now - C.stopAt, flat(Player.Car:GetICS():GetPosition(), f.spot.kerb))
    end
    if C.boardSeen and not C.boardShot and now - C.boardSeen > 0.8 and f.phase == "boarding" then
      C.boardShot = true
      T.log("SHOT tf_boarding_%d", C.round)
      fareState("boarding")
    end
    if f.phase == "aboard" then
      local d = flat(f.pickup, f.dest.kerb)
      T.log("RESULT ok round %d: aboard %.1f s after the stop (walked %.1f m); drop-off %s, %.0f m off (expected %.0f s)",
            C.round, now - C.stopAt, f.walkedIn or -1, vs(f.dest.kerb), d, f.expected)
      if d < 240 or d > 1380 then return fail("drop-off %.0f m off, outside 240-1380 m", d) end
      C.boardSeen, C.boardShot = nil, nil
      if C.round == 1 then CJ.setMap(1) end
      go("aboard_shot")
    elseif dt > 12 then
      return fail("not aboard 12 s after the stop (phase %s)", f.phase)
    end
  elseif C.phase == "aboard_shot" then
    if dt > 0.9 then
      local line = tostring(jobs().state().line)
      T.log("SHOT tf_aboard_%d", C.round)
      fareState("aboard")
      -- (with the small HUD map a long route line drops its label: "Keep left in 200 m - 1340 m", foot-polish)
      if not (line:find("^Drop%-off") or (isRouteLine(line) and line:find("drop%-off"))
              or (isRouteLine(line) and #line <= (H.modCfg.hudMapLineMax or 30))) then return fail("HUD line 2 is '%s', not 'Drop-off ...'", line) end
      local want, edge, deg = carSector(f.dest.kerb)
      local got = lineWord(line)
      if got == want or edge or got == "route" then
        T.log("RESULT ok drop-off line '%s': from the car's heading it's %s (%.0f deg)%s", line, want, deg,
              got == "route" and " (route guidance)" or (edge and ", near a sector edge" or ""))
      else
        return fail("drop-off line '%s' says '%s', from the car's heading it's %s (%.0f deg)", line, tostring(got), want, deg)
      end
      if C.round == 1 then
        T.log("SHOT tf_map")
        go("damage")
      elseif C.round == 2 then go("cancel_wanted")
      else go("cancel_exit") end
    end
  elseif C.phase == "damage" then
    if not C.damaged then
      local dmg = Player.Car.CarDamage
      pcall(function() dmg:AddDamage(dmg.MaxDamage * 0.1) end)
      C.damaged = true
      T.log("damage: %.1f of %.1f (10 %% added after the pick-up)", dmg.DamageAmount, dmg.MaxDamage)
    end
    if dt > 0.5 then
      CJ.setMap(0)
      C.cash0 = jobs().session().cash
      C.D = driveStart(f.dest.kerb, f.dest.fwd, f.dest.walk, "drop-off")
      C.D.shot = "tf_dropoff_approach"
      go("to_drop")
    end
  elseif C.phase == "to_drop" then
    if not f and st.last and st.last.why == "paid" and st.last.n == C.fare.n then
      -- (the mod counted the stop before the test did)
      keys(nil); C.stopAt = now; go("pay_wait"); return
    end
    if not f then return fail("the fare ended on the way to the drop-off (%s)", tostring(st.last and st.last.why)) end
    local r = driveTick(C.D, C.model)
    if C.D.fail then return fail("%s", C.D.fail) end
    if r == "stopped" then C.stopAt = now; go("pay_wait") end
  elseif C.phase == "pay_wait" then
    local P = st.paid
    if P and P.n == C.fare.n then
      local se = jobs().session()
      T.log("RESULT ok round 1: paid %.1f s after the stop: %.0f m, base $%d, damage %.1f %% (-$%d), %.0f s of %.0f expected (-$%d), paid $%d; total $%d",
            now - C.stopAt, P.dist, P.base, P.damage * 100, P.dmgCut, P.elapsed, P.expected, P.lateCut, P.pay, se.cash)
      local wantCut = math.floor(P.base * P.damage * (H.modCfg.taxiFareDamageCut or 2) + 0.5)
      if math.abs(P.dmgCut - wantCut) > 1 then return fail("damage cut $%d, expected $%d", P.dmgCut, wantCut) end
      if P.damage < 0.09 then return fail("damage since the pick-up %.1f %%, the test added 10 %%", P.damage * 100) end
      if P.pay ~= P.base - P.cut then return fail("pay $%d is not base $%d - cut $%d", P.pay, P.base, P.cut) end
      if se.cash ~= C.cash0 + P.pay then return fail("total $%d, expected $%d", se.cash, C.cash0 + P.pay) end
      local want = math.floor((H.modCfg.taxiFareBase or 100) + (H.modCfg.taxiFarePerKm or 600) * P.dist / 1000 + 0.5)
      if math.abs(P.base - want) > 1 then return fail("base $%d, expected $%d for %.0f m", P.base, want, P.dist) end
      -- paid by the road distance (job-types; to=straight: the straight line, taxiFareRoad off)
      local rs = jobs().roads.stats()
      T.log("RESULT %s fare distance: paid for %.0f m by %s, straight line %.0f m (x%.2f); road graph %d paths (%d skipped), built in %.0f ms, %d routes, %d fallbacks",
            "ok", P.dist, tostring(P.by), P.straight or -1, P.dist / math.max(1, P.straight or 1), rs.edges, rs.skipped, rs.ms, rs.routes,
            rs.fallbacks)
      if C.straight then
        if P.by ~= "straight" or math.abs(P.dist - P.straight) > 0.5 then return fail("taxiFareRoad off, but paid by %s (%.0f m)", tostring(P.by), P.dist) end
      else
        if P.by ~= "road" then return fail("paid by %s, not the road distance", tostring(P.by)) end
        if P.dist < P.straight * 0.97 or P.dist > P.straight * 3 then
          return fail("road distance %.0f m against a straight line of %.0f m: outside x0.97-3", P.dist, P.straight)
        end
      end
      go("paid_shot")
    elseif dt > 4 then
      return fail("not paid within 4 s of stopping at the drop-off (%.1f m from it; phase %s)", C.D.stopDist or -1, f and f.phase or "none")
    end
  elseif C.phase == "paid_shot" then
    if dt > 0.7 and not C.paidShot then C.paidShot = true; T.log("SHOT tf_paid_1"); fareState("paid") end
    if dt > 3.0 then
      local w = st.walkers[1]
      local walked = w and w.walked or (st.lastWalker and st.lastWalker.walked) or 0
      T.log("SHOT tf_walkoff_1")
      if walked < 1.5 then return fail("the passenger walked only %.1f m in 3 s", walked) end
      T.log("RESULT ok the passenger got out and walked %.1f m in 3 s", walked)
      C.paidShot = nil
      if C.rounds == 1 then go("summary") else go("offer_wait") end
    end
  elseif C.phase == "cancel_wanted" then
    if not C.raised then
      C.walkers0 = #st.walkers
      a.raiseWanted("test: wanted with a fare aboard")
      C.raised = now
      T.log("made wanted with the fare aboard: %d star(s)", a.getWanted())
    end
    if not f and st.last and st.last.n == C.fare.n and not C.cancelSeen then
      C.cancelSeen = now
      T.log("RESULT %s round 2: fare cancelled %.2f s after getting wanted (%s): '%s'; passenger out %s",
            st.last.why == "wanted" and "ok" or "FAIL", now - C.raised, st.last.why, tostring(st.last.text),
            tostring(#st.walkers > C.walkers0))
    end
    if C.cancelSeen and now - C.cancelSeen > 0.5 and not C.cancelShot then C.cancelShot = true; T.log("SHOT tf_cancel_wanted") end
    if C.cancelShot and now - C.cancelSeen > 1.2 then
      a.clearWanted("test: lost them")
      C.cancelSeen, C.cancelShot, C.raised = nil, nil, nil
      go("offer_wait")
    elseif not C.cancelSeen and dt > 3 then
      return fail("the fare wasn't cancelled within 3 s of getting wanted")
    end
  elseif C.phase == "cancel_exit" then
    if not C.tapped then C.tapped = now; C.walkers0 = #st.walkers; T.log("KEYS tap E") end
    if a.isOnFoot() and not f and not C.cancelSeen then
      C.cancelSeen = now
      local ok = st.last and st.last.n == C.fare.n and st.last.why == "left the taxi"
      T.log("RESULT %s round 3: out of the taxi (E): fare cancelled (%s): '%s'; passenger out %s",
            ok and "ok" or "FAIL", tostring(st.last and st.last.why), tostring(st.last and st.last.text),
            tostring(#st.walkers > C.walkers0))
    end
    if C.cancelSeen and now - C.cancelSeen > 0.8 then T.log("SHOT tf_cancel_exit"); fareState("cancelled"); go("summary") end
    if not C.cancelSeen and dt > 5 then
      return fail("E didn't end the fare in 5 s (on foot %s, fare %s)", tostring(a.isOnFoot()), f and f.phase or "none")
    end
  elseif C.phase == "summary" then
    local s = st.stats
    local se = jobs().session()
    T.log("RESULT taxi_fare summary: offers %d, got in %d, picked up %d, paid %d, cancelled %d, walked off %d, map draws %d; fares %d, cash $%d",
          s.offers, s.boarded, s.pickedUp, s.paid, s.cancelled, s.walkedOff, s.mapDraws, se.fares or 0, se.cash)
    if s.mapDraws < 1 then return fail("the fare was never drawn on the HUD map") end
    go("end")
  elseif C.phase == "end" then
    keys(nil)
    if dt > 1.0 then C.done = true; T.quit() end
  end
end

local function taxiFare()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local t = to()
        C = { phase = "start", t = os.clock(), round = 0, rounds = t:find("one") and 1 or 3, off = t:find("off") ~= nil,
              model = taxiModel() }
        H.modCfg.crimes.carjack = { heat = 0, witness = "cop", label = "Carjacking!" }
        H.modCfg.carJobHot = false  -- (a hot taxi order would make you wanted when you steal one)
        H.modCfg.deliveries, H.modCfg.getaways = false, false  -- (delivery_job, getaway_job)
        if C.off then H.modCfg.taxiFares = false end
        C.straight = t:find("straight") ~= nil
        if C.straight then H.modCfg.taxiFareRoad = false end
        T.log("taxi_fare (to=%s): taxiFares %s, carJobs %s, city %s, taxi model '%s', %d round(s)", t,
              tostring(H.modCfg.taxiFares), tostring(H.modCfg.carJobs), city(), tostring(C.model), C.rounds)
      end },
    { from = 31, to = 1e9, each = function(T, f) fareTick() end },
    { at = 60 * 600, done = true },
  }
end

-------------------------------------------------------------------------------
-- hot_order
-------------------------------------------------------------------------------
local O

local function ofail(fmt, ...)
  keys(nil)
  T.log("RESULT FAIL " .. fmt, ...)
  O.phase, O.t = "end", os.clock()
end
local function ogo(phase) O.phase, O.t = phase, os.clock() end

local function hotTick()
  if not O or O.done then return end
  local now = os.clock()
  local dt = now - O.t
  local a = api()
  local o = jobs().order()

  if O.phase == "start" then
    if o then
      O.order = o
      local base = o.base or o.pay
      T.log("RESULT %s order #%d posted after %.1f s: a %s%s ('%s') to the %s, pays $%d (base $%d); '%s'",
            (o.hot == not O.off) and "ok" or "FAIL", o.n, dt, o.hot and "HOT " or "", o.label, o.model, o.garage.name, o.pay, base,
            tostring(jobs().state().lastText))
      local want = O.off and base or math.floor(base * (H.modCfg.carJobHotBonus or 1.5) + 0.5)
      if o.pay ~= want then return ofail("pays $%d, expected $%d", o.pay, want) end
      ogo("order_shot")
    elseif dt > 15 then
      return ofail("no order posted in 15 s")
    end
  elseif O.phase == "order_shot" then
    if dt > 0.8 then
      T.log("SHOT ho_order")
      O.St = { phase = "exit", t = now, bad = {}, model = o.model, avoid = o.garage.pos,
               reorder = function(m) jobs().postOrder(m, { hot = not O.off }) end }
      ogo("steal")
    end
  elseif O.phase == "steal" then
    local r = stealTick(O.St)
    if O.St.fail then return ofail("%s", O.St.fail) end
    if r == "done" then
      o = jobs().order()
      O.order = o
      T.log("RESULT ok carjacked the ordered '%s' with real E (order #%d, hot %s; re-posted by the test %d)", O.St.got, o.n,
            tostring(o.hot), O.St.reordered or 0)
      ogo("heat_wait")
    end
  elseif O.phase == "heat_wait" then
    local w = a.getWanted()
    if not O.off then
      if w > 0 and not O.heatSeen then
        O.heatSeen = now
        T.log("RESULT ok hot: wanted %d star(s) %.2f s after getting in (order says %s); '%s'", w, dt, tostring(o.stars),
              tostring(jobs().state().lastText))
      end
      if O.heatSeen and now - O.heatSeen > 0.8 then T.log("SHOT ho_hot"); ogo("drive_start") end
      if not O.heatSeen and dt > 2 then return ofail("not wanted within 2 s of getting into the hot car") end
    else
      if w > 0 then return ofail("control: wanted (%d) after stealing a car for an order with carJobHot off", w) end
      if dt > 3 then T.log("RESULT ok control: not wanted 3 s after stealing the ordered car"); T.log("SHOT ho_off_stolen"); ogo("drive_start") end
    end
  elseif O.phase == "drive_start" then
    O.D = driveStart(o.garage.pos, o.garage.fwd, o.garage.walk, "garage")
    O.D.shot = "ho_drive"
    O.se0 = { delivered = jobs().session().delivered, refused = jobs().session().refused, cash = jobs().session().cash }
    ogo("drive")
  elseif O.phase == "drive" then
    local r = driveTick(O.D, O.St.got)
    if O.D.fail then return ofail("%s", O.D.fail) end
    if r == "stopped" then O.stopAt = now; ogo(O.off and "deliver_wait" or "refuse_wait") end
  elseif O.phase == "refuse_wait" then
    local se = jobs().session()
    if se.delivered > O.se0.delivered then return ofail("delivered while wanted (%d stars)", a.getWanted()) end
    if se.refused > O.se0.refused then
      if not O.refusedAt then
        O.refusedAt = now
        T.log("RESULT ok refused while wanted (%d star(s)) %.1f s after stopping: '%s'", a.getWanted(), dt, tostring(jobs().state().lastText))
      end
      if now - O.refusedAt > 0.5 and not O.refusedShot then T.log("SHOT ho_refused"); O.refusedShot = now end
      if O.refusedShot and now - O.refusedShot > 0.6 then
        a.clearWanted("test: lost them")
        T.log("wanted cleared by the test: %d star(s)", a.getWanted())
        ogo("deliver_wait")
      end
    elseif a.getWanted() == 0 then
      return ofail("not wanted any more at the garage (lost them on the way?)")
    elseif dt > 5 then
      return ofail("not refused in 5 s while wanted")
    end
  elseif O.phase == "deliver_wait" then
    local se = jobs().session()
    if se.delivered > O.se0.delivered then
      local L = se.last
      local want = O.off and L.unhot or math.floor(L.unhot * (H.modCfg.carJobHotBonus or 1.5) + 0.5)
      T.log("RESULT ok delivered %.1f s after %s: hot %s, base $%d, order pays $%d, damage %.0f %%, cut $%d, paid $%d; total $%d, hot deliveries %d",
            dt, O.off and "stopping" or "the cops were called off", tostring(L.hot), L.unhot, L.base, L.damage * 100, L.cut, L.pay,
            se.cash, se.hot or 0)
      if L.base ~= want then return ofail("the order paid $%d, expected $%d", L.base, want) end
      if L.pay ~= L.base - L.cut then return ofail("pay sums wrong") end
      if (L.hot and true or false) == O.off then return ofail("delivered order hot %s with carJobHot %s", tostring(L.hot), tostring(not O.off)) end
      ogo("delivered_shot")
    elseif dt > 4 then
      return ofail("not delivered within 4 s (wanted %d, in zone %s)", a.getWanted(), tostring(jobs().state().zone and jobs().state().zone.inside))
    end
  elseif O.phase == "delivered_shot" then
    if dt > 0.5 and not O.dShot then O.dShot = true; T.log("SHOT ho_delivered") end
    if a.getWanted() > 0 then return ofail("wanted again (%d) after the delivery", a.getWanted()) end
    if dt > 3.5 then
      T.log("RESULT ok not wanted in the 3.5 s after the delivery (on foot %s)", tostring(a.isOnFoot()))
      T.log("RESULT hot_order summary: heated %d, refused %d, delivered %d, hot deliveries %d, cash $%d",
            jobs().state().stats.heated, jobs().session().refused, jobs().session().delivered, jobs().session().hot or 0,
            jobs().session().cash)
      ogo("end")
    end
  elseif O.phase == "end" then
    keys(nil)
    if dt > 1.0 then O.done = true; T.quit() end
  end
end

local function hotOrder()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local t = to()
        O = { phase = "start", t = os.clock(), off = t:find("off") ~= nil }
        H.modCfg.crimes.carjack = { heat = 0, witness = "cop", label = "Carjacking!" }
        H.modCfg.taxiFares = false
        H.modCfg.deliveries, H.modCfg.getaways = false, false  -- (delivery_job, getaway_job)
        H.modCfg.bustTime = 999  -- (busts held off: the cops are called off by the test at the garage)
        if O.off then H.modCfg.carJobHot = false else H.modCfg.carJobHotChance = 1.0 end
        T.log("hot_order (to=%s): carJobHot %s, chance %s, stars %s-%s, bonus %s, city %s", t, tostring(H.modCfg.carJobHot),
              tostring(H.modCfg.carJobHotChance), tostring(H.modCfg.carJobHotStars[1]), tostring(H.modCfg.carJobHotStars[2]),
              tostring(H.modCfg.carJobHotBonus), city())
      end },
    { from = 31, to = 1e9, each = function(T, f) hotTick() end },
    { at = 60 * 600, done = true },
  }
end

-- for jobtypes.lua (delivery_job, getaway_job)
X.h = { stealTick = function(St) return stealTick(St) end, keys = function(k) return keys(k) end,
        driveStart = function(...) return driveStart(...) end, driveTick = function(D, w) return driveTick(D, w) end,
        carSector = function(p) return carSector(p) end, lineWord = function(l) return lineWord(l) end,
        isRouteLine = function(l) return isRouteLine(l) end }

function X.register(scenarios, t, helpers)
  T, H = t, helpers
  CJ = helpers.CJ
  scenarios.taxi_fare = taxiFare()
  scenarios.hot_order = hotOrder()
end

return X
