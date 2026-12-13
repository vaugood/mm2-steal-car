-- Modtown Madness 2 autotest: hook-yield branch scenarios.
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   car_size [to=<model>[+<model>..]]
--       vehCarSim.Size after a steal (docs/lua-api-notes.md, "Player car and
--       car swapping"). The start car first, then for each model in turn
--       (sf default va_bus_f+va_compact_s+va_taxi_f, London
--       va_ddbus_l+va_compact_s+va_cab_l): real E out of the car, the
--       nearest traffic car of that model (it may take a while to show up)
--       is held still (SetSpeedCap(0)), the ped is put 1 m beside it facing
--       it, real E (the carjack); once you drive it, `SIZE` line: CarSim.Size
--       against its collision bound's real extents (Instance:GetBound(0)
--       Max - Min). FAILs if any car's Size is over 5 cm off its bound
--       (with the hook before hook-yield it is the previous car's) or no
--       model could be stolen. Shots `size_<model>`.
--
--   siren_yield [to=off|nokey|nopull|light]
--       Traffic pulling over for your siren (siren.lua, cfg.sirenYield;
--       modtown hook SetSpeedCap + SetSideOffset). In sf / London on the
--       open road the player car is rebuilt as the police model (vpcop),
--       put 28 m behind a kerb-lane traffic car doing 6 m/s+ on a straight
--       lane (140 m on, 90 after 15 s) at its speed, and follows it with real UP / DOWN pulses
--       (no steering: the lane is straight). After 2 s of following, real
--       G: siren on. `YIELD` lines every 0.25 s: its speed, its shift off its
--       lane line, its SideOffset, the gap to you, its phase. After 7 s real
--       G again: siren off, and it must drive on. RESULT: its mean speed in
--       the 2 s before G and 3-7 s after, when it stopped and how far it
--       slid over (lane line offset before and stopped; what the mod aimed
--       for), how long after the siren went off it was back over 4 m/s and
--       in its lane. FAILs unless it yielded, stopped within 7 s, ended at
--       least 0.4 m over (where the mod aimed at least that) and drove on
--       within 10 s of the siren going off, towards its own kerb. Controls (must FAIL): `to=off`
--       (sirenYield false), `to=nokey` (no G). `to=nopull` (sirenPullMax 0:
--       slows and stops in its lane). `to=light`: 90 m at once (sf: a van
--       stopped short of a red light; it never set off again before the hook's RestartAfterCap). Shots `sy_before`, `sy_yield`,
--       `sy_over` (from above), `sy_stopped`, `sy_resume`.

local F = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function flatDist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function city() return tostring(MMSTATE.CityName) end

local function carMatrix(pos, f)
  return Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, pos.x, pos.y, pos.z)
end

local function flatFwd(m)
  local f = m:GetRow(2)
  local l = math.sqrt(f.x * f.x + f.z * f.z)
  return v(-f.x / l, 0, -f.z / l)  -- cars face -Z
end

-------------------------------------------------------------------------------
-- car_size
-------------------------------------------------------------------------------
local S  -- run state

local function boundSize()
  local ok, b = pcall(function() return Player.Car.Instance:GetBound(0) end)
  if not ok or b == nil then return nil end
  local mn, mx = b.Min, b.Max
  return v(mx.x - mn.x, mx.y - mn.y, mx.z - mn.z)
end

local function checkSize(T, label)
  local s, b = Player.Car.CarSim.Size, boundSize()
  local name = tostring(Player.Car.CarDamage.Name)
  if not b then
    T.log("SIZE %s '%s': no bound", label, name)
    S.results[#S.results + 1] = { name = name, bad = true, why = "no bound" }
    return
  end
  local err = math.max(math.abs(s.x - b.x), math.abs(s.y - b.y), math.abs(s.z - b.z))
  T.log("SIZE %s '%s': CarSim.Size (%.2f, %.2f, %.2f), bound extents (%.2f, %.2f, %.2f), off by %.2f m%s",
        label, name, s.x, s.y, s.z, b.x, b.y, b.z, err, err > 0.05 and " -- STALE" or "")
  S.results[#S.results + 1] = { name = name, bad = err > 0.05, err = err, size = s, bound = b }
end

local function findModel(T, model)
  local here = Player.Car:GetICS():GetPosition()
  local api = H.onfootApi()
  if api.isOnFoot() then here = api.getPosition() end
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 and not amb.InAccident then
      local name = tostring(amb.Instance:GetName()):lower()
      if name:find(model, 1, true) == 1 then
        local p = amb:GetMatrix():GetRow(3)
        local d = p:Dist(here)
        -- E prefers your own cars and takes the nearest body: keep away from
        -- the car you're in / left (15 m) and from other traffic (8 m)
        local clear = p:Dist(Player.Car:GetICS():GetPosition()) > 15
        for _, pk in ipairs(api.getParkedCars()) do
          if clear and pk.car:GetICS():GetPosition():Dist(p) < 15 then clear = false end
        end
        for j = 0, AIMAP.NumAmbientVehicles - 1 do
          local o = AIMAP:Vehicle(j)
          if clear and j ~= i and o and o.Instance.Flags ~= 0 and o:GetMatrix():GetRow(3):Dist(p) < 8 then clear = false end
        end
        if clear and (not best or d < best.d) then best = { i = i, amb = amb, d = d, name = name } end
      end
    end
  end
  return best
end

local function sizeTick(T, f)
  local now = os.clock()
  local api = H.onfootApi()
  if S.phase == "next" then
    S.mi = S.mi + 1
    S.model = S.models[S.mi]
    if not S.model then S.phase, S.tEnd = "end", now; return end
    S.phase, S.t0, S.tries = "out", now, 0
    if not api.isOnFoot() then T.log("KEYS tap E") end
  elseif S.phase == "out" then
    if api.isOnFoot() then
      S.phase, S.t0 = "find", now
    elseif now - S.t0 > 2.5 then
      S.t0 = now; T.log("KEYS tap E")
    end
  elseif S.phase == "find" then
    local c = findModel(T, S.model)
    if c then
      S.target, S.phase, S.t0 = c, "hold", now
      T.log("car_size: %s is traffic #%d '%s', %.0f m off, %.1f m/s", S.model, c.i, c.name, c.d, c.amb.Speed)
    elseif now - S.t0 > 25 then
      T.log("car_size: no traffic %s within 25 s, skipped", S.model)
      S.skipped = S.skipped + 1
      S.phase = "next"
    end
  elseif S.phase == "hold" then
    local amb = AIMAP:Vehicle(S.target.i)
    amb:SetSpeedCap(0)
    if amb.Instance.Flags == 0 then S.phase, S.t0 = "find", now; return end
    if amb.Speed < 0.3 or now - S.t0 > 5 then
      local m = amb:GetMatrix()
      local side, half = m:GetRow(0), math.max(amb.LSideDistance, amb.RSideDistance)
      local spot = m:GetRow(3) - v(side.x, 0, side.z) * (half + 1.0)
      local face = v(side.x, 0, side.z)  -- towards the car
      api.placePed(spot, math.atan(face.x, face.z))
      S.phase, S.t0 = "placed", now
    end
  elseif S.phase == "placed" then
    AIMAP:Vehicle(S.target.i):SetSpeedCap(0)
    if now - S.t0 > 0.5 then
      S.tries = S.tries + 1
      T.log("KEYS tap E")
      S.phase, S.t0 = "jack", now
    end
  elseif S.phase == "jack" then
    local amb = AIMAP:Vehicle(S.target.i)
    if amb.Instance.Flags ~= 0 then amb:SetSpeedCap(0) end
    local name = tostring(Player.Car.CarDamage.Name):lower()
    if not api.isOnFoot() and name:find(S.model, 1, true) == 1 then
      S.phase, S.t0 = "measure", now
    elseif now - S.t0 > 3.0 then
      if S.tries < 3 and api.isOnFoot() then S.phase, S.t0 = "hold", now
      else
        T.log("car_size: couldn't take the %s (on foot %s, car '%s')", S.model, tostring(api.isOnFoot()), name)
        S.skipped = S.skipped + 1
        S.phase = "next"
      end
    end
  elseif S.phase == "measure" then
    if now - S.t0 > 1.0 then
      checkSize(T, "stolen")
      T.log("SHOT size_%s", S.model)
      S.phase = "next"
    end
  elseif S.phase == "end" then
    if now - S.tEnd > 1.0 then
      local bad, names = 0, {}
      for _, r in ipairs(S.results) do
        if r.bad then bad = bad + 1 end
        names[#names + 1] = string.format("%s %.2f", r.name, r.err or -1)
      end
      local stolen = #S.results - 1
      T.log("RESULT %scar_size: %d cars checked (%d stolen, %d skipped), %d with a stale Size (off by: %s)",
            (bad > 0 or stolen < 1) and "FAIL " or "", #S.results, stolen, S.skipped, bad, table.concat(names, ", "))
      S.phase = "done"
      T.quit()
    end
  end
end

local function carSize()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local spec = to()
        local models = {}
        for m in spec:gmatch("[^+]+") do models[#models + 1] = m:lower() end
        if #models == 0 then
          models = city() == "london" and { "va_ddbus_l", "va_compact_s", "va_cab_l" }
                   or { "va_bus_f", "va_compact_s", "va_taxi_f" }
        end
        S = { models = models, mi = 0, results = {}, skipped = 0, phase = "wait" }
        T.log("car_size: models %s", table.concat(models, ", "))
      end },
    { at = 90, run = function(T) checkSize(T, "start"); S.phase = "next" end },
    { from = 91, to = 1e9, each = function(T, f) sizeTick(T, f) end },
    { at = 60 * 300, done = true },
  }
end

-------------------------------------------------------------------------------
-- siren_yield
-------------------------------------------------------------------------------
local Y  -- run state

local function lineOffsetSigned(L, p, fwd)
  -- signed distance of p from lane line L (+ = to the right of fwd)
  local best, bs = math.huge, 0
  for k = 1, #L.pts - 1 do
    local a, b = L.pts[k], L.pts[k + 1]
    local dx, dz = b.x - a.x, b.z - a.z
    local len2 = dx * dx + dz * dz
    local t = len2 > 0 and math.max(0, math.min(1, ((p.x - a.x) * dx + (p.z - a.z) * dz) / len2)) or 0
    local ex, ez = p.x - (a.x + dx * t), p.z - (a.z + dz * t)
    local d = math.sqrt(ex * ex + ez * ez)
    if d < best then best, bs = d, (ex * -fwd.z + ez * fwd.x) end
  end
  return bs >= 0 and best or -best
end

-- A traffic car to stage a test round: doing minSpeed+ in its lane, the
-- spot `back` m straight behind it on the ground with no wall in between
-- and no other car within 7 m. o: { back, need (m of straight lane ahead),
-- anyLane, maxDist, minSpeed, accept(amb, hit, fwd, p, i) -> ok, why }. st
-- collects why cars were rejected (st.why).
local function findCar(T, st, o)
  H.ensureLanes()
  local here = Player.Car:GetICS():GetPosition()
  local best
  st.why = st.why or {}
  local pre = ""  -- (bend-side0) o.tag(hit): a prefix for the rejections of some cars
  local function no(why) why = pre .. why; st.why[why] = (st.why[why] or 0) + 1 end
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Speed > (o.minSpeed or 6) and amb.Instance.Flags ~= 0 and not amb.InAccident then
      local m = amb:GetMatrix()
      local p, fwd = m:GetRow(3), flatFwd(m)
      local d = p:Dist(here)
      if d < (o.maxDist or 700) and (not best or d < best.d) then
        local hit = H.laneOf(p, fwd, 1.0)
        pre = (hit and o.tag and o.tag(hit)) or ""
        -- the kerb lane (only cars there pull over; anyLane: any lane)
        local want = o.inner and hit and hit.line.lanes - 2 or (hit and hit.line.lanes - 1)
        -- (the mod's own idea of its lane where it has one: London numbers
        -- its kerb lane 0)
        local api = H.onfootApi()
        local inLane = hit and hit.line.lane == want
        if hit and api.siren and api.siren.laneRole then inLane = api.siren.laneRole(amb) == (o.inner and "inner" or "kerb") end
        local ok = hit and (o.anyLane or inLane) and H.aheadInLane(hit, fwd, 10.0, o.need)
        -- and its AI is in that lane (not changing lanes: sf picked a van
        -- 3.5 m off its own lane line that then stood there)
        if ok and (amb.CurrentRoadId ~= hit.line.path or amb.CurrentLane ~= hit.line.lane) then
          ok = false; no("changing")
        end
        local okA, whyA = true, nil
        if ok and o.accept then okA, whyA = o.accept(amb, hit, fwd, p, i) end
        if ok and not okA then ok = false; no(whyA or "accept") end
        -- the spot straight back (it may be the previous road: only no
        -- wall in between and ground there)
        local spot = ok and (p - fwd * o.back)
        if spot and not PHYS:Collide(spot + v(0, 3, 0), spot - v(0, 5, 0)) then spot = nil end
        local why = not hit and "lane" or (not ok and okA) and "straight" or (ok and not spot) and "ground" or nil
        -- (bend-side0: for tagged cars, which part: not the kerb lane / changing / its lane not straight ahead)
        if why == "straight" and pre ~= "" then why = (not (o.anyLane or inLane)) and "not kerb lane" or "straight" end
        if why then no(why) end
        if spot then
          -- nothing else near where you'd be put
          local clear = true
          for j = 0, AIMAP.NumAmbientVehicles - 1 do
            local oc = AIMAP:Vehicle(j)
            if j ~= i and oc and oc.Instance.Flags ~= 0 and oc:GetMatrix():GetRow(3):Dist(spot) < 7 then clear = false end
          end
          local wall = PHYS:Collide(p + v(0, 1.0, 0), spot + v(0, 1.0, 0))
          if not clear then no("traffic") end
          if wall then no("wall") end
          if clear and not wall then best = { i = i, amb = amb, d = d, spot = spot, fwd = fwd, lane = hit } end
        end
      end
    end
  end
  return best
end

local function findTarget(T)
  -- 140 m of its lane straight ahead keeps the next junction out of the
  -- way (stopped by the cap short of a red light's stop line, an AI car
  -- may never set off again: siren_yield sf, a van stood 10 s after the
  -- cap went, 3 runs out of 3, until the hook's RestartAfterCap); London's roads are shorter: 90 m after 15 s
  Y.findStart = Y.findStart or os.clock()
  local need = (Y.mode ~= "light" and os.clock() - Y.findStart < 15) and 140.0 or 90.0
  return findCar(T, Y, { back = 28.0, need = need, anyLane = Y.mode == "any", inner = Y.mode:find("^inner") ~= nil })
end
local function placeBehind(T, t)
  local g = PHYS:Collide(t.spot + v(0, 3, 0), t.spot - v(0, 5, 0))
  local pos = v(t.spot.x, (g and g.Point.y or t.spot.y) + 0.4, t.spot.z)
  local sim = Player.Car.CarSim
  local r = sim.ResetPosition
  local keep = v(r.x, r.y, r.z)
  sim.ResetPosition = pos
  Player.Car:Reset()
  sim.ResetPosition = keep
  Player.Car:GetICS():SetMatrix(carMatrix(pos, t.fwd))
  Player.Car:GetICS().Velocity = t.fwd * t.amb.Speed
end

local function keyState(T, name, down)
  if (Y.keys[name] or false) ~= down then
    Y.keys[name] = down
    T.log("KEYS %s %s", down and "down" or "up", name)
  end
end

-- follow the target with UP / DOWN pulses (no steering)
local function follow(T, gap, mySpeed, itsSpeed)
  if gap > 16 and mySpeed < itsSpeed + 4 then
    keyState(T, "DOWN", false); keyState(T, "UP", true)
  elseif gap < 10 and mySpeed > 0.5 then
    keyState(T, "UP", false); keyState(T, "DOWN", mySpeed > itsSpeed or gap < 7)
  else
    keyState(T, "UP", gap > 13 and mySpeed < itsSpeed); keyState(T, "DOWN", false)
  end
end

local function yieldTick(T, f)
  local now = os.clock()
  local api = H.onfootApi()
  if Y.phase == "find" then
    if f % 10 ~= 0 then return end
    local t = findTarget(T)
    if t then
      Y.t, Y.phase, Y.t0 = t, "follow", now
      placeBehind(T, t)
      T.log("siren_yield: behind traffic #%d '%s' doing %.1f m/s, 28 m back, lane path %d side %d lane %d of %d (%s)",
            t.i, tostring(t.amb.Instance:GetName()), t.amb.Speed, t.lane.line.path, t.lane.line.side,
            t.lane.line.lane, t.lane.line.lanes, city())
    elseif now - Y.t0 > (Y.mode:find("^inner") and 80 or 40) then
      local w = {}; for k, n in pairs(Y.why or {}) do w[#w + 1] = k .. " " .. n end
      T.log("RESULT FAIL siren_yield: no traffic car on a straight lane found in %.0f s (rejected: %s)", now - Y.t0, table.concat(w, ", "))
      Y.phase, Y.tEnd = "end", now
    end
    return
  end
  if not Y.t then
    -- (no car found: still quit)
    if Y.phase == "end" and now - Y.tEnd > 1.2 then Y.phase = "done"; T.log("KEYS release"); T.quit() end
    return
  end
  local t = Y.t
  local amb = AIMAP:Vehicle(t.i)
  local m = amb:GetMatrix()
  local p = m:GetRow(3)
  local my = Player.Car:GetICS():GetMatrix()
  local myFwd = flatFwd(my)
  local mySpeed = T.carSpeed()
  local gap = dot(p - my:GetRow(3), myFwd) - amb.BackBumperDistance - 2.6
  local lat = lineOffsetSigned(t.lane.line, p, t.fwd)
  local e = api.siren.yielding()[t.i]
  local since = now - Y.t0
  if Y.phase ~= "end" and Y.phase ~= "done" then
    if Y.phase == "resume" and Y.passing then
      -- after the siren is off: stay put behind it
      -- (forward speed: DOWN on a stopped car reverses it)
    keyState(T, "UP", false); keyState(T, "DOWN", dot(Player.Car:GetICS().Velocity, flatFwd(my)) > 0.3)
    else
      follow(T, gap, mySpeed, amb.Speed)
    end
    -- samples
    Y.samples[#Y.samples + 1] = { t = since, v = amb.Speed, lat = lat, off = e and e.off or 0, phase = Y.phase }
    if f % 15 == 0 then
      local so = 0
      pcall(function() so = amb.SideOffset or 0 end)
      T.log("YIELD %5.2fs %-7s car #%d %.1f m/s, %.2f m off its lane line (SideOffset %.2f, mod %s), gap %.1f m, you %.1f m/s, siren %s, AI state %s cap %s; junction %s, held %s",
            since, Y.phase, t.i, amb.Speed, lat, so, e and string.format("%s off %.2f aim %.2f (%s)", e.phase, e.off, e.target, tostring(e.why)) or "-",
            gap, mySpeed, tostring(api.siren.isOn()), tostring(amb.State), tostring(amb.SpeedCap),
            (function() local ok, k, l, d = pcall(function() return amb:GetJunctionAhead() end)
                        return ok and string.format("type %s light %s %.1f m", tostring(k), tostring(l), d or -1) or "?" end)(),
            tostring(select(2, pcall(function() return amb.HeldForLight end))))
    end
    if amb.Instance.Flags == 0 or p:Dist(Y.lastP or p) > 15 then
      T.log("RESULT FAIL siren_yield: the car was recycled / hidden mid-test")
      Y.phase, Y.tEnd = "end", now
      return
    end
    Y.lastP = p
  end
  if Y.phase == "follow" then
    if since > 1.0 and since < 1.05 then T.log("SHOT sy_before") end
    if since >= 2.0 then
      Y.latBefore = lat
      Y.vBefore = 0
      local n = 0
      for _, s in ipairs(Y.samples) do if s.t >= since - 2 then Y.vBefore, n = Y.vBefore + s.v, n + 1 end end
      Y.vBefore = n > 0 and Y.vBefore / n or 0
      if Y.mode ~= "nokey" then T.log("KEYS tap G") end
      Y.phase, Y.tG = "siren", now
    end
  elseif Y.phase == "siren" then
    local s = now - Y.tG
    if e and not Y.aim then Y.aim = e.target; Y.yieldAt = s end
    -- (an inner-lane car aims 0 until the kerb lane beside it is clear)
    if e and math.abs(e.target) > math.abs(Y.aim or 0) then Y.aim = e.target end
    -- the nearest other traffic car (centres), while it may be moving over
    for j = 0, AIMAP.NumAmbientVehicles - 1 do
      local o = j ~= t.i and AIMAP:Vehicle(j)
      if o and o.Instance.Flags ~= 0 then
        local dj = flatDist(o:GetMatrix():GetRow(3), p)
        if dj < (Y.nearest or 99) then Y.nearest, Y.nearestI = dj, j end
      end
    end
    if not Y.stopAt and amb.Speed < 0.3 then Y.stopAt, Y.latStop = s, lat end
    if s > 1.5 and not Y.shotYield then Y.shotYield = true; T.log("SHOT sy_yield") end
    if s > 4.5 and s < 5.5 then
      local mid = (p + my:GetRow(3)) * 0.5
      local r = my:GetRow(0)
      H.aimFreecam(mid + v(r.x, 0, r.z) * 10 + v(0, 14, 0), mid)
      if not Y.shotOver and s > 5.0 then Y.shotOver = true; T.log("SHOT sy_over") end
    elseif s >= 5.5 and not Y.camBack then
      Y.camBack = true
      Player.CamView:SetCam(Player.NearCam)
    end
    if s > 6.5 and not Y.shotStopped then Y.shotStopped = true; T.log("SHOT sy_stopped") end
    if s >= 7.0 then
      Y.latEnd = lat
      local sum, n = 0, 0
      for _, x in ipairs(Y.samples) do if x.t >= (Y.tG - Y.t0) + 3 then sum, n = sum + x.v, n + 1 end end
      Y.vAfter = n > 0 and sum / n or 0
      if Y.mode ~= "nokey" then T.log("KEYS tap G") end
      Y.phase, Y.tOff, Y.passing = "resume", now, true
    end
  elseif Y.phase == "resume" then
    local s = now - Y.tOff
    if not Y.goAt and amb.Speed > 4 then Y.goAt = s end
    if not Y.inLaneAt and math.abs(lat - (Y.latBefore or 0)) < 0.25 and amb.Speed > 1 then Y.inLaneAt = s end
    if s > 3 and not Y.shotResume then Y.shotResume = true; T.log("SHOT sy_resume") end
    if not Y.capGone and amb.SpeedCap < 0 then Y.capGone = s end
    if s >= 10.0 or (Y.goAt and Y.inLaneAt and s > Y.goAt + 1.5) then
      keyState(T, "UP", false); keyState(T, "DOWN", false)
      local moved = (Y.latStop or Y.latEnd or 0) - (Y.latBefore or 0)
      T.log("RESULT siren_yield %s (%s): speed %.1f m/s before G, %.1f m/s 3-7 s after; yield started %s s; stopped %s s after G; lane line offset %.2f m before, %.2f m stopped (slid %.2f m; mod aimed %.2f); after G off: speed cap gone %s s, over 4 m/s %s s, back in lane %s s; siren stats: yielding started %d, stopped %d, done %d",
            Y.mode == "" and "default" or Y.mode, city(), Y.vBefore or -1, Y.vAfter or -1,
            Y.yieldAt and string.format("%.2f", Y.yieldAt) or "never",
            Y.stopAt and string.format("%.1f", Y.stopAt) or "never", Y.latBefore or 0, Y.latStop or Y.latEnd or 0,
            moved, Y.aim or 0, Y.capGone and string.format("%.1f", Y.capGone) or "never", Y.goAt and string.format("%.1f", Y.goAt) or "never",
            Y.inLaneAt and string.format("%.1f", Y.inLaneAt) or "never",
            api.siren.stats().yieldStarted or 0, api.siren.stats().yieldStopped or 0, api.siren.stats().yieldDone or 0)
      local st = api.siren.stats()
      T.log("RESULT siren_yield lanes: target in lane %d of %d; inner-lane moves %d, waits %d, stopped mid-move %d, cars braked behind one %d; nearest other traffic car %.1f m (#%s) during the siren",
            t.lane.line.lane, t.lane.line.lanes, st.innerShifts or 0, st.innerWaits or 0, st.innerFrozen or 0, st.innerGuarded or 0,
            Y.nearest or -1, tostring(Y.nearestI))
      local why = {}
      if not Y.yieldAt then why[#why + 1] = "never yielded" end
      if not Y.stopAt then why[#why + 1] = "never stopped" end
      if (Y.aim or 0) and math.abs(Y.aim or 0) >= 0.4 and math.abs(moved) < 0.4 then why[#why + 1] = "didn't pull over" end
      if Y.aim and Y.aim * moved < 0 and math.abs(moved) >= 0.2 then why[#why + 1] = "pulled the wrong way" end
      if not Y.goAt then why[#why + 1] = "didn't drive on" end
      local keep = city() == "london" and -1 or 1  -- the kerb: right in sf (row0 +), left in London
      if Y.aim and Y.aim * keep < 0 then why[#why + 1] = "aimed across the road, away from its kerb" end
      if #why > 0 then T.log("RESULT FAIL siren_yield: %s", table.concat(why, ", "))
      else T.log("RESULT ok siren_yield: yielded, stopped %.1f s after G, %.2f m over, drove on %.1f s after the siren went off",
                 Y.stopAt, moved, Y.goAt) end
      Y.phase, Y.tEnd = "end", now
    end
  elseif Y.phase == "end" then
    if now - Y.tEnd > 1.2 then Y.phase = "done"; T.log("KEYS release"); T.quit() end
  end
end

local function sirenYield()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        Y = { mode = to(), phase = "wait", samples = {}, keys = {} }
        local c = H.modCfg
        c.wantedStars = false
        if Y.mode == "off" then c.sirenYield = false end
        if Y.mode == "nopull" then c.sirenPullMax = 0 end
        if Y.mode == "inner_off" then c.sirenInnerShift = false end
        T.log("siren_yield: mode '%s', sirenYield %s, sirenPullMax %.1f", Y.mode, tostring(c.sirenYield), c.sirenPullMax)
        T.reinit("vpcop", true)
      end },
    { at = 90, run = function(T)
        local api = H.onfootApi()
        T.log("siren_yield: car '%s', has siren %s", tostring(Player.Car.CarDamage.Name), tostring(api.siren.hasSiren()))
        Y.phase, Y.t0 = "find", os.clock()
      end },
    { from = 91, to = 1e9, each = function(T, f) yieldTick(T, f) end },
    { at = 60 * 120, done = true },
  }
end

-------------------------------------------------------------------------------
-- cop_yield
-------------------------------------------------------------------------------
local C  -- run state

local function placeCar(car, pos, f, speed)
  local g = PHYS:Collide(pos + v(0, 3, 0), pos - v(0, 5, 0))
  local p = v(pos.x, (g and g.Point.y or pos.y) + 0.5, pos.z)
  local ics = car:GetICS()
  ics:SetMatrix(carMatrix(p, f))
  ics.Velocity = f * speed
  ics.AngVelocity = v(0, 0, 0)
  pcall(function()
    local r = Level:FindRoomId(p, car.Instance.CurrentRoom or 0)
    if r and r > 0 then Level:MoveToRoom(car.Instance, r) end
  end)
  return p
end

local function placePlayerCar(pos, f)
  local g = PHYS:Collide(pos + v(0, 3, 0), pos - v(0, 5, 0))
  local p = v(pos.x, (g and g.Point.y or pos.y) + 0.4, pos.z)
  local sim = Player.Car.CarSim
  local r = sim.ResetPosition
  local keep = v(r.x, r.y, r.z)
  sim.ResetPosition = p
  Player.Car:Reset()
  sim.ResetPosition = keep
  Player.Car:GetICS():SetMatrix(carMatrix(p, f))
  Player.Car:GetICS().Velocity = v(0, 0, 0)
end

-- (cop-steer-2) Walks a car's lane (hit from H.laneOf) on from where it is,
-- whatever its shape: the point `dist` m on, the lane's direction there and
-- how far it has turned (deg, signed sum of the pieces' turns) between
-- `from` and `dist` m on; nil when the path (road) ends first.
local function walkLane(hit, dist, from)
  local pts, dir = hit.line.pts, hit.dir
  local a, b = pts[hit.k], pts[hit.k + 1]
  local seg0 = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
  local pos = a + (b - a) * (hit.along / seg0)
  local idx = (dir == 1) and hit.k + 1 or hit.k
  local travelled, turn, prev, step = 0, 0, nil, 0
  from = from or 0
  while idx >= 1 and idx <= #pts do
    local nxt = pts[idx]
    local dx, dz = nxt.x - pos.x, nxt.z - pos.z
    local seg = math.sqrt(dx * dx + dz * dz)
    if seg > 0.3 then
      local ux, uz = dx / seg, dz / seg
      if prev and travelled >= from then
        local d = math.deg(math.atan(prev.x * uz - prev.z * ux, prev.x * ux + prev.z * uz))
        turn, step = turn + d, math.max(step, math.abs(d))
      end
      prev = { x = ux, z = uz }
      if travelled + seg >= dist then
        return pos + (nxt - pos) * ((dist - travelled) / seg), v(ux, 0, uz), turn, step
      end
      travelled = travelled + seg
    end
    pos = nxt
    idx = idx + dir
  end
  return nil
end

-- (cop-steer-2) staged parked car (cop_yield to=parked...): a level parked
-- car (giz_pcar banger instance) moved to `pos` facing `f`, checked with a
-- CollideMask ray; when that doesn't take (or to=..._standin), one of the
-- mod's own stand-ins (a vehCar, like the cars you leave behind), put in
-- its parked list so the mod treats it as one. Returns a record or nil.
local function stagePCar(T, pos, f, standin)
  local g = PHYS:Collide(pos + v(0, 3, 0), pos - v(0, 5, 0))
  local p = v(pos.x, g and g.Point.y or pos.y, pos.z)
  local function check(halfW)
    -- a level ray across where it stands, at bonnet height
    local r = v(-f.z, 0, f.x)
    local from, to = p + v(0, 0.7, 0) - r * (halfW + 3), p + v(0, 0.7, 0) + r * (halfW + 3)
    local okB, hb = pcall(function() return PHYS:CollideMask(from, to, 2, 8) end)
    return okB and hb ~= nil
  end
  if not standin then
    local here = Player.Car:GetICS():GetPosition()
    local best
    for r = 1, Level.NumRooms - 1 do
      local okR, info = pcall(function() return Level:GetRoomInfo(r) end)
      if okR and info then
        for _, getter in ipairs({ "GetInstances", "GetStaticInstances" }) do
          pcall(function()
            for inst in info[getter](info) do
              local n = tostring(inst:GetName())
              if n:lower():find("pcar") then
                local d = flatDist(inst:GetPosition(), here)
                -- (not one in sight: the nearest beyond 150 m)
                if d > 150 and (not best or d < best.d) then best = { inst = inst, n = n, d = d } end
              end
            end
          end)
        end
      end
    end
    if best then
      local okM, err = pcall(function()
        local m = best.inst:GetMatrix()
        local y = m:GetRow(3).y
        best.from = m:GetRow(3)
        -- its model sits on the ground at its own height: keep that offset
        local gy = PHYS:Collide(best.from + v(0, 3, 0), best.from - v(0, 5, 0))
        local lift = gy and (y - gy.Point.y) or 0
        best.inst:SetMatrix(Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, p.x, p.y + lift, p.z))
        Level:Reparent(best.inst)
      end)
      local hit = okM and check(1.0)
      T.log("cop_yield: staged parked car: level '%s' moved %.0f m (%s), CollideMask sees it there: %s",
            best.n, best.d, okM and "ok" or tostring(err), tostring(hit))
      if hit then return { kind = "banger", inst = best.inst, name = best.n, pos = p, half = 1.0, f = f } end
    else
      T.log("cop_yield: no level parked car to move")
    end
  end
  local api = H.onfootApi()
  local basename = tostring(Player.Car.CarDamage.Name)
  local okC, car = pcall(function()
    local c = vehCar()
    c:Init(basename, 0, 0, false, false)
    c.CarSim.ResetPosition = p + v(0, 0.5, 0)
    c:Reset()
    c:GetICS():SetMatrix(carMatrix(p + v(0, 0.5, 0), f))
    Level:Reparent(c.Instance)
    return c
  end)
  if not okC then T.log("cop_yield: stand-in failed: %s", tostring(car)); return nil end
  local e = { car = car, basename = basename }
  table.insert(api.getParkedCars(), e)
  C.keep = e  -- (kept referenced)
  local sz = car.CarSim.Size
  T.log("cop_yield: staged parked car: a stand-in '%s' (%.2f m wide)", basename, sz and sz.x or -1)
  return { kind = "standin", car = car, name = basename, pos = p, half = (sz and sz.x > 1) and sz.x / 2 or 1.0, f = f }
end

local function copYieldTick(T, f)
  local now = os.clock()
  local api = H.onfootApi()
  if C.phase == "wanted" then
    local best
    local here = Player.Car:GetICS():GetPosition()
    for i = 0, AIMAP.NumPolice - 1 do
      local cop = AIMAP:Police(i)
      if cop and cop.Car and cop.InPursuit and not cop.IsDamagedOut then
        local d = cop.Car:GetICS():GetPosition():Dist(here)
        if not best or d < best.d then best = { i = i, cop = cop, d = d } end
      end
    end
    if best then
      C.copI, C.phase, C.t0 = best.i, "find", now
      T.log("cop_yield: cop #%d chases you, %.0f m off", best.i, best.d)
    elseif now - C.t0 > 30 then
      T.log("RESULT FAIL cop_yield: no cop chasing 30 s after the wanted level")
      C.phase, C.tEnd = "end", now
    end
    return
  end
  if C.phase == "find" and C.mode:find("bendscan") then
    -- (bend-side0) to=bendscan: which paths have a bend to=curve could take,
    -- going by the centre line both ways: a point from which the road turns
    -- 20 deg+ between `from` and `to` m on (no vertex 30 deg+) and goes on
    -- `on` m, on the same path (sf 12/60/80, London 8/45/55); then the same
    -- with the road going on only to the bend's end. BEND lines, best first
    local ldn = city() == "london"
    local from, to, on = ldn and 8 or 12, ldn and 45 or 60, ldn and 55 or 80
    local found, foundShort, rows = 0, 0, {}
    for id = 0, AIMAP.NumPaths - 1 do
      local okP, path = pcall(function() return AIMAP:Path(id) end)
      if okP and path and path.NumVerts >= 2 then
        local c = {}
        for k = 0, path.NumVerts - 1 do c[#c + 1] = path:GetCenterVertex(k) end
        local len = 0
        for k = 2, #c do len = len + flatDist(c[k], c[k - 1]) end
        local best
        for _, dir in ipairs({ 1, -1 }) do
          local pts = {}
          if dir == 1 then pts = c else for k = #c, 1, -1 do pts[#pts + 1] = c[k] end end
          -- start points every 2 m along the line
          local cum = { 0 }
          for k = 2, #pts do cum[k] = cum[k - 1] + flatDist(pts[k], pts[k - 1]) end
          local function at(sx)
            for k = 2, #pts do
              if cum[k] >= sx then
                local seg = cum[k] - cum[k - 1]
                local f = seg > 0 and (sx - cum[k - 1]) / seg or 0
                return pts[k - 1] + (pts[k] - pts[k - 1]) * f, k
              end
            end
            return nil
          end
          for s0 = 0, len - 1, 2 do
            -- headings at from and to m on, and the biggest step between
            local p0, k0 = at(s0 + from)
            local p1, k1 = at(s0 + to)
            if p0 and p1 then
              local function hd(k) local a, b = pts[k - 1], pts[k]; return math.atan(b.z - a.z, b.x - a.x) end
              local turn, step = 0, 0
              for k = k0 + 1, k1 do
                local d = math.deg(hd(k) - hd(k - 1))
                while d > 180 do d = d - 360 end
                while d < -180 do d = d + 360 end
                if flatDist(pts[k], pts[k - 1]) > 0.3 then turn, step = turn + d, math.max(step, math.abs(d)) end
              end
              if math.abs(turn) >= 20 and step <= 30 then
                local goesOn = len - s0
                if not best or (goesOn >= on and not best.ok) or (goesOn >= on) == best.ok and math.abs(turn) > math.abs(best.turn) then
                  best = { turn = turn, s0 = s0, dir = dir, ok = goesOn >= on, goesOn = goesOn }
                end
              end
            end
          end
        end
        if best then
          if best.ok then found = found + 1 else foundShort = foundShort + 1 end
          rows[#rows + 1] = { id = id, b = best, len = len, w = path.Width or 0 }
        end
      end
    end
    table.sort(rows, function(a, b) if a.b.ok ~= b.b.ok then return a.b.ok end return math.abs(a.b.turn) > math.abs(b.b.turn) end)
    for n = 1, math.min(25, #rows) do
      local r = rows[n]
      T.log("BEND path %d: %.0f m long, %.0f m wide, turns %.0f deg %d-%d m past %.0f m (%s way), goes on %.0f m: %s", r.id, r.len, r.w,
            r.b.turn, from, to, r.b.s0, r.b.dir == 1 and "vertex" or "reverse", r.b.goesOn, r.b.ok and "ok" or "road ends")
    end
    T.log("RESULT cop_yield bendscan (%s): %d paths, %d with a bend to=curve takes (%d-%d m on, going on %d m), %d more where the road ends sooner",
          city(), AIMAP.NumPaths, found, from, to, on, foundShort)
    C.phase, C.tEnd = "end", now
    return
  end
  if C.phase == "find" then
    -- (bend-side1) to=..._at<path>: your car waits on the pavement beside
    -- that path's middle while a car is looked for: the game makes its
    -- traffic around you, so cars come along that road far more often (sf
    -- 301 is the side-1 bend: one car in 2-4 minutes from the open road).
    -- Nothing else changes: the car, the cop and you are then placed as
    -- in every other run
    local atPath = C.mode:match("at(%d+)")
    if atPath and not C.placedAt then
      C.placedAt = true
      local okA, err = pcall(function()
        local path = AIMAP:Path(tonumber(atPath))
        local k = math.floor(path.NumVerts / 2)
        local c, c2 = path:GetCenterVertex(k), path:GetCenterVertex(k + 1)
        local w = path:GetSidewalkVertex(k, 0, 0)
        local f = v(c2.x - c.x, 0, c2.z - c.z)
        local l = math.sqrt(f.x * f.x + f.z * f.z)
        placePlayerCar(w, f * (1 / math.max(l, 1e-3)))
        T.log("cop_yield: your car waits on the pavement of path %d at (%.1f, %.1f), %.1f m from its centre line", tonumber(atPath),
              w.x, w.z, flatDist(w, c))
      end)
      if not okA then T.log("cop_yield: couldn't wait beside path %s: %s", atPath, tostring(err)) end
    end
    if f % 10 ~= 0 then return end
    local need = (now - C.t0 < 15) and 130.0 or 90.0
    local curve = C.mode:find("curve") ~= nil
    if curve then need = 15.0 end  -- (straight only where it's picked)
    local t = findCar(T, C, { back = C.back, need = need, minSpeed = 6,
      -- (bend-side0) with _at<path>_side<n>: that lane's cars' rejections are tagged "at: "
      tag = function(hit) local ap, sd = C.mode:match("at(%d+)"), C.mode:match("side(%d)")
        return ap and hit.line.path == tonumber(ap) and (not sd or hit.line.side == tonumber(sd)) and "at: " or nil end,
      accept = function(amb, hit, fwd, p, ci)
        -- the cop's spot on the road too
        local cs = p - fwd * C.copBack
        if not PHYS:Collide(cs + v(0, 3, 0), cs - v(0, 5, 0)) then return false, "cop ground" end
        -- to=wide...: a wide car (truck, bus, van) for the first 40 s
        if C.mode:find("wide") and now - C.t0 < 40 and amb.LSideDistance + amb.RSideDistance < 2.15 then return false, "narrow" end
        -- (cop-yield-fix) to=..._side0 / _side1: only a car on that side of its path
        local wantSide = C.mode:match("side(%d)")
        if wantSide and hit.line.side ~= tonumber(wantSide) then return false, "path side" end
        -- (cop-steer-2) to=curve...: the lane bends 20 deg+ between 12 and
        -- 60 m on (where the car stops and the cop passes it), the road
        -- going on 80 m+ (no junction; London's roads are short)
        if curve then
          -- (London's roads are short: 8-45 m, on 55 m)
          local ldn = city() == "london"
          local okW, pt, d, turn, step = pcall(walkLane, hit, ldn and 45.0 or 60.0, ldn and 8.0 or 12.0)
          if not (okW and pt) then return false, "curve: road ends" end
          if not walkLane(hit, ldn and 55.0 or 80.0) then return false, "curve: road ends" end
          if math.abs(turn) < 20 then return false, "curve: too straight" end
          -- (a bend, not a street corner: no vertex turns 30 deg+; sf path 299,
          -- a 90 deg corner, was picked every time)
          if step > 30 then return false, "curve: a corner" end
          C.curveTurns = C.curveTurns or {}
          C.curveTurns[ci] = turn
        end
        -- (bend-side0) and no slow car just ahead of that spot: the cop is
        -- put there at the car's speed + 6 m/s (-161844 of bend-side1: a
        -- taxi stopped 5 m ahead of it, hit 0.3 s in, "the cop hit another car")
        for j = 0, AIMAP.NumAmbientVehicles - 1 do
          local o = j ~= ci and AIMAP:Vehicle(j)
          if o and o.Instance.Flags ~= 0 then
            local om = o:GetMatrix()
            local d = om:GetRow(3) - cs
            local a, s = dot(d, fwd), d.x * -fwd.z + d.z * fwd.x
            if a > -6 and a < 15 and math.abs(s) < 2.0 and math.abs(d.y) < 4 and o.Speed < amb.Speed
               and dot(flatFwd(om), fwd) > 0.5 then
              return false, "cop spot: a car ahead of it"
            end
          end
        end
        return true
      end })
    -- (bend-side1) a cop still chasing: after a long search the first one
    -- may have given up (-003234 of cop-yield-fix: pursuit false from the
    -- start, standing 145 m back; the run read "never yielded")
    local c0 = t and AIMAP:Police(C.copI)
    if t and not (c0 and c0.Car and c0.InPursuit and not c0.IsDamagedOut) then
      local best
      for i = 0, AIMAP.NumPolice - 1 do
        local cop = AIMAP:Police(i)
        if cop and cop.Car and cop.InPursuit and not cop.IsDamagedOut then
          local d = cop.Car:GetICS():GetPosition():Dist(t.amb:GetMatrix():GetRow(3))
          if not best or d < best.d then best = { i = i, d = d } end
        end
      end
      if best then
        T.log("cop_yield: cop #%d stopped chasing: cop #%d (%.0f m off) is used", C.copI, best.i, best.d)
        C.copI = best.i
      else
        if not C.noCopLogged then C.noCopLogged = true; T.log("cop_yield: cop #%d stopped chasing and no other cop chases: waiting", C.copI) end
        t = nil
      end
    end
    if t then
      C.t, C.phase, C.tRun = t, "run", now
      local cop = AIMAP:Police(C.copI)
      placePlayerCar(t.spot, t.fwd)
      C.copStart = placeCar(cop.Car, t.amb:GetMatrix():GetRow(3) - t.fwd * C.copBack, t.fwd, t.amb.Speed + 6)
      local ahead = H.aheadInLane(t.lane, t.fwd, need - 10, need - 5)
      if curve then
        ahead = walkLane(t.lane, 110.0)
        C.curveTurn = C.curveTurns and C.curveTurns[t.i]
        T.log("cop_yield: the lane turns %.0f deg between 12 and 60 m ahead of the car", C.curveTurn or 0)
      end
      C.target = ahead or (t.amb:GetMatrix():GetRow(3) + t.fwd * (need - 10))
      C.lat0 = lineOffsetSigned(t.lane.line, t.amb:GetMatrix():GetRow(3), t.fwd)
      C.v0 = t.amb.Speed
      -- (where it was picked: a car recycled at once counts as recycled;
      -- cop_yield to=wide sf, the van was 293 m off from the first sample)
      C.lastP = t.amb:GetMatrix():GetRow(3)
      T.nodeTick = function()
        local c = AIMAP:Police(C.copI)
        if C.target and c and C.phase == "run" then pcall(function() c:SetChaseTarget(C.target) end) end
      end
      T.log("cop_yield: traffic #%d '%s' doing %.1f m/s (path %d side %d lane %d of %d, %s); your car %.0f m behind it, cop #%d %.0f m behind it at %.1f m/s, sent to a point %.0f m ahead of it",
            t.i, tostring(t.amb.Instance:GetName()), t.amb.Speed, t.lane.line.path, t.lane.line.side, t.lane.line.lane,
            t.lane.line.lanes, city(), C.back, C.copI, C.copBack, t.amb.Speed + 6, need - 10)
    elseif now - C.t0 > (C.mode:match("side%d") and (C.mode:match("at%d") and 200 or 120) or 45) then
      -- (a bend car on one given side is rare: the _side modes look longer;
      -- _at<path>: 200 s, bend-side0 lost 2 of 6 runs at 120 s)
      local w = {}; for k, n in pairs(C.why or {}) do w[#w + 1] = k .. " " .. n end
      T.log("RESULT FAIL cop_yield: no traffic car on a straight lane found in %.0f s (rejected: %s)", now - C.t0, table.concat(w, ", "))
      C.phase, C.tEnd = "end", now
    end
    return
  end
  if C.phase == "run" then
    local t = C.t
    local amb = AIMAP:Vehicle(t.i)
    local m = amb:GetMatrix()
    local p = m:GetRow(3)
    local cop = AIMAP:Police(C.copI)
    local cm = cop.Car:GetICS():GetMatrix()
    local cp = cm:GetRow(3)
    -- (cop-steer-2: across the car's heading now, not where it was picked:
    -- the same on a straight, right on a bend)
    local fwdNow = flatFwd(m)
    local along = dot(cp - p, fwdNow)           -- the cop's centre ahead (+) / behind (-) of the car's
    local right = v(-fwdNow.z, 0, fwdNow.x)
    local side = dot(cp - p, right)
    local copV = T.carSpeed(cop.Car)
    local lat = lineOffsetSigned(t.lane.line, p, fwdNow)
    local e = api.siren.yielding()[t.i]
    local s = now - C.tRun
    if e and not C.yieldAt then
      C.yieldAt, C.yieldSrc, C.aim, C.yieldGap = s, tostring(e.src), e.target, -along
    end
    -- the cop's point moves on with a car that keeps driving (to=wide sf: a
    -- van that couldn't pull over drove on at 17 m/s and the cop stopped at
    -- the fixed point 9 m behind it)
    -- (and stays 40 m+ ahead of the cop once past it: a cop that reached
    -- its point stopped in front of the van, which ran into it)
    if amb.Speed > 3 and C.mode:find("curve") then
      -- (on a bend: along its lane, once it's within 60 m of the point)
      if flatDist(p, C.target) < 60 then
        local hitNow = H.laneOf(p, fwdNow, 2.5)
        local pt = hitNow and walkLane(hitNow, math.max(50, along + 40))
        if pt then C.target = pt end
      end
    elseif amb.Speed > 3 then
      local ahead = p + t.fwd * 50
      if dot(cp - p, t.fwd) > 10 then ahead = p + t.fwd * (dot(cp - p, t.fwd) + 40) end
      if dot(ahead - C.target, t.fwd) > 0 then C.target = ahead end
    end
    -- (cop-steer-2) to=parked...: once the car has stopped (the cop still
    -- 20 m+ back), a parked car beside it on the side the cop passes on,
    -- its inner side 3.0 m (parked_tight: 2.2 m; the cop is ~1.9 m wide)
    -- from the car's
    if C.mode:find("parked") and not C.staged and e and amb.Speed < 1.0 then
      if along > -20 then
        C.staged = "late"
        T.log("cop_yield: too late to stage the parked car (cop %.1f m behind)", -along)
      else
        local kerb = (e.target ~= 0 and e.target or e.off) >= 0 and 1 or -1
        local cr = m:GetRow(0)
        local crf = v(cr.x, 0, cr.z) * (1 / math.max(1e-4, math.sqrt(cr.x * cr.x + cr.z * cr.z)))
        local clear = C.mode:find("tight") and 2.2 or 3.0
        local half = math.max(amb.LSideDistance, amb.RSideDistance)
        local pos = p + crf * (-kerb * (half + clear + 1.0)) + fwdNow * 1.0
        C.pk = stagePCar(T, pos, fwdNow, C.mode:find("standin") ~= nil)
        C.staged = C.pk and C.pk.kind or "failed"
        if C.pk then
          C.pk.start = C.pk.kind == "banger" and C.pk.inst:GetPosition() or C.pk.car:GetICS():GetPosition()
          T.log("cop_yield: parked car (%s) %.2f m from the car's side, on its %s (away from its kerb); cop %.1f m behind",
                C.pk.kind, clear, kerb > 0 and "left" or "right", -along)
        end
      end
    end
    if C.pk then
      local pp = C.pk.kind == "banger" and C.pk.inst:GetPosition() or C.pk.car:GetICS():GetPosition()
      C.pkMoved = math.max(C.pkMoved or 0, flatDist(pp, C.pk.start))
      local pf = C.pk.f
      local pr = v(-pf.z, 0, pf.x)
      local pa, ps = dot(cp - pp, pf), dot(cp - pp, pr)
      if math.abs(pa) < 2.5 + 2.6 then
        local g = math.abs(ps) - C.pk.half - (C.copHalf or 1.0)
        if not C.pkGap or g < C.pkGap then C.pkGap = g end
      end
    end
    if along > -30 and along < 0 then C.vMin = math.min(C.vMin or 99, amb.Speed) end
    C.slidMax = math.max(C.slidMax or 0, math.abs(lat - C.lat0))
    -- side by side: the gap between the bodies (centres across less both
    -- half widths; the cop's from its CarSim.Size)
    C.half = C.half or math.max(amb.LSideDistance, amb.RSideDistance)
    if not C.copHalf then
      local okZ, sz = pcall(function() return cop.Car.CarSim.Size end)
      C.copHalf = (okZ and sz and sz.x > 1 and sz.x < 3) and sz.x / 2 or 1.0
    end
    local len = math.max(amb.FrontBumperDistance, amb.BackBumperDistance)
    if math.abs(along) < len + 2.6 then
      local gap = math.abs(side) - C.half - C.copHalf
      if not C.gapMin or gap < C.gapMin then C.gapMin, C.sideMin = gap, side end
    end
    -- (cop-steer) crab: the angle between the cop's heading and where it's
    -- going, while it's within 25 m of the car (along) at over 5 m/s
    local cvel = cop.Car:GetICS().Velocity
    local hx, hz = -cm.m20, -cm.m22
    local hl, vl = math.sqrt(hx * hx + hz * hz), math.sqrt(cvel.x * cvel.x + cvel.z * cvel.z)
    local crab = 0
    if hl > 0.1 and vl > 5 and hx * cvel.x + hz * cvel.z > 0 then  -- (forward only: not backing up)
      local c = math.max(-1, math.min(1, (hx * cvel.x + hz * cvel.z) / (hl * vl)))
      crab = math.deg(math.acos(c))
      if math.abs(along) < len + 25 then
        C.crabMax = math.max(C.crabMax or 0, crab)
        C.crabSum, C.crabN = (C.crabSum or 0) + crab, (C.crabN or 0) + 1
      end
    end
    local okSO, so2 = pcall(function() return cop.SteerOffset end)
    if okSO and type(so2) == "number" then C.steerOffMax = math.max(C.steerOffMax or 0, math.abs(so2)) end
    -- (cop-steer-2) the cop's steering within 25 m of the car: most, the
    -- biggest change in a frame, frames over 0.5 (sharp), and what the hook did
    if math.abs(along) < len + 25 then
      local okW, sw = pcall(function() return cop.Car.CarSim.Steering end)
      if okW and type(sw) == "number" then
        C.steerMax = math.max(C.steerMax or 0, math.abs(sw))
        if C.steerPrev then C.steerJump = math.max(C.steerJump or 0, math.abs(sw - C.steerPrev)) end
        if math.abs(sw) > 0.5 then C.steerSharp = (C.steerSharp or 0) + 1 end
        C.steerPrev = sw
      end
      local okR, rs = pcall(function() return cop.SteerResult end)
      if okR and rs then C.results = C.results or {}; C.results[rs] = (C.results[rs] or 0) + 1 end
    else
      C.steerPrev = nil
    end
    -- (bend-side1) another traffic car going into an accident within 8 m of
    -- the cop (held out across the bend, a cop could hit a car in the other
    -- lane: -151014's shots show a van knocked askew by it)
    C.accPrev = C.accPrev or {}
    if f % 3 == 0 and not C.otherHit then
      for j = 0, AIMAP.NumAmbientVehicles - 1 do
        local o = j ~= t.i and AIMAP:Vehicle(j)
        if o and o.Instance.Flags ~= 0 then
          local acc = o.InAccident == true
          if acc and C.accPrev[j] == false and flatDist(o:GetMatrix():GetRow(3), cp) < 8 then
            C.otherHit = string.format("traffic #%d '%s' %.1f s in", j, tostring(o.Instance:GetName()), s)
            C.otherCam = { j = j, untilT = now + 1.5 }  -- (bend-side0) the camera goes to it for the shot
            T.log("cop_yield: traffic #%d in an accident %.1f s in, %.1f m from the cop (%.1f m/s)", j, s,
                  flatDist(o:GetMatrix():GetRow(3), cp), copV)
            T.log("SHOT cy_other")
          end
          C.accPrev[j] = acc
        end
      end
    end
    -- (bend-side0) oncoming cars yielding (stopped at their kerb) that the
    -- cop goes by after the car: the closest body gap while side by side
    -- (across the oncoming car's heading), and a shot `cy_onc` of the
    -- first one it comes alongside (between the two, from above)
    for j, oe in pairs(api.siren.yielding()) do
      local o = oe.oncoming and j ~= t.i and AIMAP:Vehicle(j)
      if o and o.Instance.Flags ~= 0 and dot(cp - p, fwdNow) > 0 then
        local om = o:GetMatrix()
        local of = flatFwd(om)
        local d = cp - om:GetRow(3)
        local oa, os_ = dot(d, of), d.x * -of.z + d.z * of.x
        if math.abs(oa) < math.max(o.FrontBumperDistance, o.BackBumperDistance) + 2.6 and math.abs(d.y) < 4 then
          local g = math.abs(os_) - math.max(o.LSideDistance, o.RSideDistance) - (C.copHalf or 1.0)
          if g < 4 and (not C.oncGap or g < C.oncGap) then C.oncGap, C.oncCar = g, j end
          if g < 4 and not C.oncShot then
            C.oncShot = true
            C.otherCam = { j = j, untilT = now + 1.0 }
            T.log("cop_yield: the cop goes by oncoming traffic #%d (stopped at its kerb %.2f m over), %.2f m between the bodies, %.1f m/s",
                  j, oe.off, g, copV)
            T.log("SHOT cy_onc")
          end
        end
      end
    end
    -- knocked about: an accident state, or shoved sideways past where the
    -- mod put it
    if amb.InAccident and not C.crash then
      C.crash = s
      local cf = flatFwd(cm)
      T.log("cop_yield: traffic #%d in an accident (state %s) %.1f s in; cop #%d %.1f m %s, %.1f m to the side, %.1f m/s, heading %.0f deg off the car's; the car %.2f m off its lane line, phase %s",
            t.i, tostring(amb.State), s, C.copI, math.abs(along), along < 0 and "behind" or "ahead", side, copV,
            math.deg(math.acos(math.max(-1, math.min(1, dot(cf, fwdNow))))), lat, e and e.phase or "-")
      T.log("SHOT cy_hit")
    end
    local want = e and e.off or 0
    C.shoveMax = math.max(C.shoveMax or 0, math.abs((lat - C.lat0) - want))
    -- watched from the side and above
    -- (cop-yield-fix: from nearly overhead; from the side, 16 m up, sf
    -- rooftops hid the road in to=wide's shots)
    local look = p + fwdNow * -6
    local camAt = look + right * 5 + v(0, 28, 0)
    -- (bend-side0) for a while after the cop hits another car: between
    -- the two, higher up (cy_other showed the test car's spot, not the hit)
    if C.otherCam and now < C.otherCam.untilT then
      local o = AIMAP:Vehicle(C.otherCam.j)
      if o then
        look = (o:GetMatrix():GetRow(3) + cp) * 0.5
        camAt = look + right * 4 + v(0, 34, 0)
      end
    end
    H.aimFreecam(camAt, look)
    if f % 15 == 0 then
      local so = 0
      pcall(function() so = amb.SideOffset or 0 end)
      -- (bend-side1) where the other cars near the cop are, from the car (along,
      -- beside, heading off its, speed, what the mod has them doing)
      local near = {}
      for j = 0, AIMAP.NumAmbientVehicles - 1 do
        local o = j ~= t.i and AIMAP:Vehicle(j)
        if o and o.Instance.Flags ~= 0 then
          local om = o:GetMatrix()
          local q = om:GetRow(3)
          if flatDist(q, cp) < 45 then
            local oe = api.siren.yielding()[j]
            local hd = math.deg(math.acos(math.max(-1, math.min(1, dot(flatFwd(om), fwdNow)))))
            near[#near + 1] = string.format("#%d %.0f/%.1f %.0fdeg %.0fm/s %s", j, dot(q - p, fwdNow), dot(q - p, right), hd, o.Speed,
                                            oe and ((oe.oncoming and "onc " or "") .. oe.phase .. string.format(" %.2f", oe.off)) or "-")
          end
        end
      end
      if #near > 0 then T.log("COPNEAR %5.2fs %s", s, table.concat(near, "; ")) end
      local okS, sirenOn = pcall(function() return cop.Car.Siren.Active end)
      local cf = flatFwd(cm)
      local tgt = C.target and dot(C.target - cp, cf)
      T.log("COPYIELD %5.2fs car #%d %.1f m/s, %.2f m off its lane line (SideOffset %.2f, mod %s), cop #%d %.1f m %s, %.1f m to the side, %.1f m/s, pursuit %s, siren %s, cap %s; cop crab %.1f deg, steer offset %s, cop cap %s; cop heading %.0f deg off the car's, state %s, its point %s m ahead of it",
            s, t.i, amb.Speed, lat, so, e and string.format("%s from %s off %.2f aim %.2f", e.phase, tostring(e.src), e.off, e.target) or "-",
            C.copI, math.abs(along), along < 0 and "behind" or "ahead", side, copV, tostring(cop.InPursuit),
            okS and tostring(sirenOn) or "?", tostring(amb.SpeedCap), crab,
            okSO and string.format("%.2f", so2 or 0) or "-", tostring(cop.SpeedCap),
            math.deg(math.acos(math.max(-1, math.min(1, dot(cf, fwdNow))))), tostring(cop.State),
            tgt and string.format("%.0f", tgt) or "-")
      pcall(function()
        local dbg = cop.SteerDebug
        T.log("COPSTEER %5.2fs result %s, AI steer %.3f, ours %.3f, target %.1f m ahead, state %s, car steering %.3f, off its line %.2f m",
              s, tostring(cop.SteerResult), dbg.x, dbg.y, dbg.z, tostring(cop.State), cop.Car.CarSim.Steering, cop.SteerLine or 0)
        local sst = api.siren.copSteer()["cop" .. C.copI]
        if sst then
          T.log("COPSTEER %5.2fs mod: car #%s%s%s, line %.2f, wants %.2f, sets %.2f (applied %.2f), probe room %s %s, blocked %s; side %s%s, flips %d, follow %s (%.1f s); road %s",
                s, tostring(sst.car), sst.also and string.format(" (further out for #%s)", tostring(sst.also)) or "",
                sst.atCar and " at the car" or "", sst.line or 0, sst.off or 0, sst.eff or 0, cop.SteerOffset or 0, tostring(sst.room), tostring(sst.what), tostring(sst.blocked),
                tostring(sst.side), sst.switched and " (switched)" or "", sst.flips or 0, tostring(sst.follow), sst.followT or 0,
                tostring(select(2, pcall(function() local r = cop.SteerRoad; return string.format("%d at %.1f of %.0f m, lane %.2f", cop.SteerPath, r.x, r.y, r.z) end))))
        end
      end)
    end
    if amb.Instance.Flags == 0 or p:Dist(C.lastP or p) > 15 then
      T.log("RESULT FAIL cop_yield: the car was recycled / hidden mid-test")
      C.phase, C.tEnd = "end", now
      return
    end
    C.lastP = p
    if s > 0.4 and not C.shotStart then C.shotStart = true; T.log("SHOT cy_start") end
    if not C.passAt and along >= 0 then
      C.passAt, C.vPass, C.latPass, C.sidePass, C.copVPass = s, amb.Speed, lat - C.lat0, side, copV
      -- (cop-yield-fix) pulled over the wrong way: nearer the other side's
      -- lane line of its own road than any other (cop_yield to=curve sf: a
      -- side-0 car read the far pavement as its kerb and pulled 3.5 m out
      -- into the oncoming lane)
      local h = H.laneOf(p, fwdNow, 3.0)
      if h and h.line.path == t.lane.line.path and h.line.side ~= t.lane.line.side then
        C.wrongWay = string.format("on path %d side %d lane %d, %.2f m off its line", h.line.path, h.line.side, h.line.lane, h.off)
      end
      T.log("SHOT cy_pass")
    end
    if C.passAt then
      local after = s - C.passAt
      if not C.goAt and amb.Speed > 4 then C.goAt = after end
      if not C.inLaneAt and math.abs(lat - C.lat0) < 0.25 and amb.Speed > 1 then C.inLaneAt = after end
      if after > 2.5 and not C.shotAfter then C.shotAfter = true; T.log("SHOT cy_after") end
    end
    local done = (C.passAt and (s - C.passAt >= 12 or (C.goAt and C.inLaneAt and C.shotAfter
                   and s - C.passAt > math.max(C.goAt, C.inLaneAt) + 1.5)))
                 or s > 30
    if done then
      local st = api.siren.stats()
      local avg = (st.copScans or 0) > 0 and st.copScanTime / st.copScans * 1000 or 0
      T.log("RESULT cop_yield %s (%s): traffic %.1f m/s at the start; yielded %s (to %s, cop %s m behind, aim %.2f m); slowest %.1f m/s with the cop 0-30 m behind; cop passed %s s in at %.1f m/s, %.1f m to the side: traffic then %.1f m/s, %.2f m off its lane line (most %.2f m); after the pass: over 4 m/s %s s, back in lane %s s; siren stats: started %d (%d for cops), stopped %d, done %d, no-pull skips %d; cop scans %d, %d distance checks, %.3f ms avg, %.3f ms max",
            C.mode == "" and "default" or C.mode, city(), C.v0 or -1,
            C.yieldAt and string.format("%.2f s in", C.yieldAt) or "never", tostring(C.yieldSrc),
            C.yieldGap and string.format("%.0f", C.yieldGap) or "-", C.aim or 0, C.vMin or -1,
            C.passAt and string.format("%.1f", C.passAt) or "never", C.copVPass or -1, C.sidePass or 0, C.vPass or -1,
            C.latPass or 0, C.slidMax or 0, C.goAt and string.format("%.1f", C.goAt) or "never",
            C.inLaneAt and string.format("%.1f", C.inLaneAt) or "never",
            st.yieldStarted or 0, st.yieldStartedCop or 0, st.yieldStopped or 0, st.yieldDone or 0, st.copSkippedNoPull or 0,
            st.copScans or 0, st.copScanChecks or 0, avg, (st.copScanMax or 0) * 1000)
      T.log("RESULT cop_yield pass (%s): car %.2f m half width, cop %.2f m; closest body gap %.2f m (centres %.2f m apart across); accident %s; most off where the mod put it %.2f m; copSirenMinPull %.2f, copSirenSteer %s (cop steered %d frames)",
            city(), C.half or 0, C.copHalf or 0, C.gapMin or -99, math.abs(C.sideMin or 0),
            C.crash and string.format("%.1f s in", C.crash) or "none", C.shoveMax or 0, H.modCfg.copSirenMinPull,
            tostring(H.modCfg.copSirenSteer), st.copSteered or 0)
      local _, offHook = api.siren.copSteer()
      T.log("RESULT cop_yield steer (%s): mode %s (hook offset %s); cop crab angle within 25 m of the car: max %.1f deg, avg %.1f deg (%d samples); steer offset max %.2f m; episodes %d, probe-limited %d, blocked frames %d; at the car %s, watch %s, other cars on its side %s (%d times), near aim %s (%d frames), oncoming %s (%d episodes)",
            city(), tostring(H.modCfg.copSirenSteerMode), tostring(offHook), C.crabMax or 0,
            (C.crabN or 0) > 0 and C.crabSum / C.crabN or 0, C.crabN or 0, C.steerOffMax or 0,
            st.copSteerEpisodes or 0, st.copSteerLimited or 0, st.copSteerBlockedFrames or 0,
            tostring(H.modCfg.copSirenSteerAtCar), tostring(H.modCfg.copSirenSteerWatch),
            tostring(H.modCfg.copSirenSteerLatchOthers), st.copSteerAlso or 0, tostring(H.modCfg.copSirenSteerNearAim), st.copSteerNearAim or 0,
            tostring(H.modCfg.copSirenSteerOncoming), st.copSteerOnc or 0)
      local rs = {}
      for k, n in pairs(C.results or {}) do rs[#rs + 1] = string.format("%s:%d", tostring(k), n) end
      table.sort(rs)
      T.log("RESULT cop_yield steer2 (%s): line mode %s, side latch %s; cop steering within 25 m: max %.2f, biggest frame change %.2f, frames over 0.5: %d; hook results %s; side flips %d, side switches %d, follows %d (%d frames)%s",
            city(), tostring(H.modCfg.copSirenSteerLine), tostring(H.modCfg.copSirenSteerSideLatch), C.steerMax or 0, C.steerJump or 0,
            C.steerSharp or 0, table.concat(rs, " "), st.copSteerSideFlips or 0, st.copSteerSideSwitches or 0, st.copSteerFollows or 0,
            st.copSteerFollowFrames or 0, C.curveTurn and string.format("; the lane turns %.0f deg 12-60 m past where the car was picked", C.curveTurn) or "")
      T.log("RESULT cop_yield oncoming (%s): closest body gap to an oncoming car yielding past the car %s; copSirenSteerOncoming %s, skew %s, corridor %s (steered round one %d times, kept between one and the car %d times)",
            city(), C.oncGap and string.format("%.2f m (#%d)", C.oncGap, C.oncCar) or "- (none alongside)", tostring(H.modCfg.copSirenSteerOncoming),
            tostring(H.modCfg.copSirenSteerOncomingSkew), tostring(H.modCfg.copSirenSteerOncomingCorridor),
            (api.siren.stats().copSteerOnc or 0), (api.siren.stats().copSteerBetween or 0))
      if C.mode:find("parked") then
        T.log("RESULT cop_yield parked (%s): staged %s; closest cop body gap to the parked car %s m, parked car moved %.2f m (contact %s)",
              city(), tostring(C.staged), C.pkGap and string.format("%.2f", C.pkGap) or "-", C.pkMoved or 0,
              tostring((C.pkMoved or 0) > 0.3))
      end
      local why = {}
      if C.crash then why[#why + 1] = "clipped (accident)" end
      if C.otherHit then why[#why + 1] = "the cop hit another car (" .. C.otherHit .. ")" end
      -- (bend-side0) bodies overlapping beside an oncoming car stopped at its kerb, with no accident state (-012421: -0.45 m, shot cy_onc)
      if not C.otherHit and C.oncGap and C.oncGap < 0 then why[#why + 1] = string.format("the cop touched oncoming traffic #%d (body gap %.2f m)", C.oncCar, C.oncGap) end
      -- (cop-yield-fix) bodies overlapping side by side: they touched, even
      -- with no accident state (the wrong-way pulls on a bend: -0.09 m)
      if C.gapMin and C.gapMin < 0 then why[#why + 1] = string.format("the cop touched it (closest body gap %.2f m)", C.gapMin) end
      if C.wrongWay then why[#why + 1] = "pulled into the oncoming lane (" .. C.wrongWay .. ")" end
      if not C.yieldAt then why[#why + 1] = "never yielded"
      elseif not tostring(C.yieldSrc):find("^cop") then why[#why + 1] = "yielded to " .. tostring(C.yieldSrc) .. ", not a cop" end
      if not C.passAt then why[#why + 1] = "the cop never passed it" end
      if C.passAt and C.vPass > 2.0 and math.abs(C.latPass) < 0.4 then
        why[#why + 1] = string.format("in the cop's way as it passed (%.1f m/s, %.2f m over)", C.vPass, C.latPass)
      end
      if C.passAt and not C.goAt then why[#why + 1] = "didn't drive on" end
      if C.mode:find("parked") and not (C.pk) then why[#why + 1] = "parked car not staged (" .. tostring(C.staged) .. ")" end
      if (C.pkMoved or 0) > 0.3 then why[#why + 1] = string.format("hit the parked car (moved %.2f m)", C.pkMoved) end
      if #why > 0 then T.log("RESULT FAIL cop_yield: %s", table.concat(why, ", "))
      else T.log("RESULT ok cop_yield: pulled over for the cop (%.1f m/s, %.2f m over as it passed), drove on %.1f s after", C.vPass, C.latPass, C.goAt) end
      C.phase, C.tEnd = "end", now
      Player.CamView:SetCam(Player.NearCam)
    end
    return
  end
  if C.phase == "end" then
    if now - C.tEnd > 1.2 then C.phase = "done"; T.nodeTick = nil; T.log("KEYS release"); T.quit() end
  end
end

local function copYield()
  local sc = {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        C = { mode = to(), phase = "wait", back = 70.0, copBack = 45.0 }
        local c = H.modCfg
        c.copSirenYield = C.mode ~= "off"
        -- a chase that stays a chase: no busts, no re-sends, the cop not
        -- braked or sent elsewhere by the mod (it's sent along the road)
        c.bustTime, c.copStallTime, c.carSight, c.copsBrake, c.copsBlock = 999, 999, false, false, false
        -- (cop-steer-2) controls: legacy = the hook's v2 line (mode 0),
        -- line1 = the target line (mode 1), nolatch = the side worked out
        -- each frame and squeezing when blocked (no follow), noprobe = no
        -- side probe; line2 = the road's centre line (mode 2: the config
        -- default is 0 until mode 2 is proven)
        if C.mode:find("legacy") then c.copSirenSteerLine = 0 end
        if C.mode:find("line1") then c.copSirenSteerLine = 1 end
        if C.mode:find("line2") then c.copSirenSteerLine = 2 end
        if C.mode:find("nolatch") then c.copSirenSteerSideLatch = false end
        if C.mode:find("noprobe") then c.copSirenSteerProbe = false end
        -- staged parked car: the cop starts further back (it's put there
        -- once the car has stopped)
        if C.mode:find("parked") then C.copBack, C.back = 80.0, 100.0 end
        T.log("cop_yield: mode '%s', copSirenYield %s, steer line %s, side latch %s, probe %s", C.mode, tostring(c.copSirenYield),
              tostring(c.copSirenSteerLine), tostring(c.copSirenSteerSideLatch), tostring(c.copSirenSteerProbe))
      end },
    { at = 60, run = function(T)
        H.onfootApi().raiseWanted("test")
        C.phase, C.t0 = "wanted", os.clock()
      end },
    { from = 61, to = 1e9, each = function(T, f) copYieldTick(T, f) end },
    -- (bend-side0: 240, for the _at<path> modes' 200 s search; give run-batch -TimeoutSec 360)
    { at = 60 * 240, done = true },
  }
  sc.node = true
  return sc
end

-------------------------------------------------------------------------------
-- red_hold
-------------------------------------------------------------------------------
local R  -- run state

local function junctionAhead(amb)
  local ok, kind, light, d, appr, entering = pcall(function() return amb:GetJunctionAhead() end)
  if not ok then return nil end
  return { kind = kind, light = light, d = d, approach = appr, entering = entering }
end

-- the intersection at the end of its road ahead (the nearer one ahead)
local function intersectionAhead(amb, p, fwd)
  local path = AIMAP:Path(amb.CurrentRoadId)
  local best, bd
  for n = 0, 1 do
    local ok, it = pcall(function() return path:GetIntersection(n) end)
    if ok and it then
      local c = it.Center
      local d = dot(c - p, fwd)
      if d > 0 and (not bd or d < bd) then best, bd = it, d end
    end
  end
  return best
end

local function redHoldTick(T, f)
  local now = os.clock()
  local api = H.onfootApi()
  if R.phase == "find" then
    if f % 10 ~= 0 then return end
    local t = findCar(T, R, { back = 28.0, need = 20.0, anyLane = true, minSpeed = 5,
      accept = function(amb, hit, fwd, p, i)
        local j = junctionAhead(amb)
        if not j then return false, "no GetJunctionAhead (old hook)" end
        if j.kind ~= 1 then return false, "no light ahead" end
        if j.light == 3 then return false, "green" end
        if j.d < R.dMin or j.d > R.dMax then return false, "distance" end
        if not H.aheadInLane(hit, fwd, 1.0, j.d - 6) then return false, "not straight to the light" end
        if R.tried[i] then return false, "tried" end
        return true
      end })
    if t then
      R.tries = R.tries + 1
      R.tried[t.i] = true
      R.t, R.phase, R.t0 = t, "follow", now
      local j = junctionAhead(t.amb)
      local it = intersectionAhead(t.amb, t.amb:GetMatrix():GetRow(3), t.fwd)
      R.lights = it and it.TrafficLightSet
      if R.lights then
        R.oldCycle = R.lights.CycleTime
        R.lights.CycleTime = 60  -- keep its light red long enough for the test
      end
      placeBehind(T, t)
      T.log("red_hold: try %d: traffic #%d '%s' doing %.1f m/s, %.1f m from its stop line, light %s (approach %.0f m), lane %d of %d (%s); intersection %s, light cycle %s s -> 60 s",
            R.tries, t.i, tostring(t.amb.Instance:GetName()), t.amb.Speed, j.d, tostring(j.light), j.approach or -1,
            t.lane.line.lane, t.lane.line.lanes, city(), it and tostring(it.ID) or "?", tostring(R.oldCycle))
    elseif now - R.t0 > 60 then
      local w = {}; for k, n in pairs(R.why or {}) do w[#w + 1] = k .. " " .. n end
      T.log("RESULT FAIL red_hold: no traffic car short of a red light found in 60 s (rejected: %s)", table.concat(w, ", "))
      R.phase, R.tEnd = "end", now
    end
    return
  end
  if not R.t or R.phase == "end" or R.phase == "done" then
    if R.phase == "end" and now - R.tEnd > 1.2 then
      R.phase = "done"
      if R.lights and R.oldCycle then pcall(function() R.lights.CycleTime = R.oldCycle end) end
      T.log("KEYS release"); T.quit()
    end
    return
  end
  local t = R.t
  local amb = AIMAP:Vehicle(t.i)
  local m = amb:GetMatrix()
  local p = m:GetRow(3)
  local my = Player.Car:GetICS():GetMatrix()
  local mySpeed = T.carSpeed()
  local gap = dot(p - my:GetRow(3), flatFwd(my)) - amb.BackBumperDistance - 2.6
  local j = junctionAhead(amb) or {}
  local s = now - R.t0
  if amb.Instance.Flags == 0 or p:Dist(R.lastP or p) > 15 then
    T.log("RESULT FAIL red_hold: the car was recycled / hidden mid-test")
    R.phase, R.tEnd = "end", now
    return
  end
  R.lastP = p
  local held = false
  pcall(function() held = amb.HeldForLight end)
  local e = api.siren.yielding()[t.i]
  if f % 15 == 0 then
    T.log("REDHOLD %5.2fs %-8s car #%d %.1f m/s, stop line %.2f m (road %d, light %s, cleared %s, approach %.0f), held %s, mod %s, cap %s, gap %.1f m, you %.1f m/s",
          s, R.phase, t.i, amb.Speed, j.d or -1, amb.CurrentRoadId, tostring(j.light), tostring(j.entering), j.approach or -1,
          tostring(held), e and string.format("%s off %.2f", e.phase, e.off) or "-", tostring(amb.SpeedCap), gap, mySpeed)
  end
  if R.phase == "follow" then
    follow(T, gap, mySpeed, amb.Speed)
    if s > 0.5 and not R.gOn then R.gOn = true; T.log("KEYS tap G"); R.tG = now end
    if R.gOn and now - R.tG > 0.8 and not R.shotYield then R.shotYield = true; T.log("SHOT rh_yield") end
    if amb.Speed < 0.3 then R.stillFor = (R.stillFor or 0) + (now - (R.lastNow or now)) else R.stillFor = 0 end
    if R.gOn and (R.stillFor or 0) > 1.0 then
      -- stopped: must be short of a light that's still red, within the
      -- AI's approach (25 m), or this car doesn't test the hold
      if j.light == 3 or not j.d or j.d > 24 or j.d < 2 or j.entering then
        T.log("red_hold: try %d no good: stopped %.1f m from the line, light %s: siren off, next car", R.tries, j.d or -1, tostring(j.light))
        T.log("KEYS tap G")
        if R.lights and R.oldCycle then pcall(function() R.lights.CycleTime = R.oldCycle end) end
        R.t, R.phase, R.t0, R.gOn, R.shotYield, R.stillFor = nil, "find", now, nil, nil, 0
        keyState(T, "UP", false); keyState(T, "DOWN", false)
        if R.tries >= 6 then
          T.log("RESULT FAIL red_hold: inconclusive: no car stopped short of a red light in 6 tries")
          R.phase, R.tEnd = "end", now
        end
      else
        R.dStop, R.lightStop, R.roadStop, R.pStop = j.d, j.light, amb.CurrentRoadId, p
        T.log("SHOT rh_stopped")
        T.log("KEYS tap G")  -- siren off: the car is let go
        R.phase, R.tOff = "released", now
        R.dMinRed, R.redFor = j.d, 0
        T.log("red_hold: stopped %.2f m short of the stop line, light %s: siren off", j.d, tostring(j.light))
      end
    end
  elseif R.phase == "released" then
    -- (forward speed: DOWN on a stopped car reverses it)
    keyState(T, "UP", false); keyState(T, "DOWN", dot(Player.Car:GetICS().Velocity, flatFwd(my)) > 0.3)
    local after = now - R.tOff
    if not R.capGone and amb.SpeedCap < 0 then R.capGone = after end
    if held and not R.heldAt then R.heldAt = after end
    local red = j.light ~= 3
    if red and not R.greenAt then
      R.redFor = after
      local onRoad = amb.CurrentRoadId == R.roadStop
      if onRoad and j.d then R.dMinRed = math.min(R.dMinRed, j.d) end
      if not onRoad or (j.d and j.d < 0) then R.crossed = true end
      -- along its heading only (sliding back into its lane is sideways)
      R.movedRed = math.max(R.movedRed or 0, math.abs(dot(p - R.pStop, flatFwd(m))))
      R.vMaxRed = math.max(R.vMaxRed or 0, amb.Speed)
      -- after 8 s of red the light gets its own cycle back (it turns soon)
      if after > 8 and not R.cycleBack then
        R.cycleBack = true
        if R.lights and R.oldCycle then pcall(function() R.lights.CycleTime = R.oldCycle end) end
      end
      if after > 3 and not R.shotRed then R.shotRed = true; T.log("SHOT rh_red") end
    elseif not R.greenAt then
      R.greenAt = after
      T.log("red_hold: light green %.1f s after the siren went off", after)
    end
    if R.greenAt then
      local g = after - R.greenAt
      if not R.goAt and amb.Speed > 2 then R.goAt = g end
      if g > 2 and not R.shotGo then R.shotGo = true; T.log("SHOT rh_green") end
    end
    if (R.greenAt and (after - R.greenAt > 6 or (R.goAt and R.shotGo and after - R.greenAt > R.goAt + 2))) or after > 45 then
      T.log("RESULT red_hold %s (%s): stopped %.2f m short of the stop line (light %s), siren off: cap gone %s s, held by the hook %s; red for %.1f s after: moved %.2f m along its heading, fastest %.1f m/s, closest to the line %.2f m, crossed %s; green %s s after, drove on %s s after green",
            R.mode == "" and "default" or R.mode, city(), R.dStop, tostring(R.lightStop),
            R.capGone and string.format("%.1f", R.capGone) or "never", R.heldAt and string.format("%.1f s", R.heldAt) or "never",
            R.redFor or 0, R.movedRed or 0, R.vMaxRed or 0, R.dMinRed or -1, tostring(R.crossed == true),
            R.greenAt and string.format("%.1f", R.greenAt) or "never", R.goAt and string.format("%.1f", R.goAt) or "never")
      local why = {}
      if R.crossed then why[#why + 1] = "crossed the stop line on red" end
      if (R.movedRed or 0) > 1.0 then why[#why + 1] = string.format("rolled %.1f m on red (to %.1f m from the line)", R.movedRed, R.dMinRed) end
      if R.greenAt and not R.goAt then why[#why + 1] = "didn't drive on after green" end
      if not R.greenAt then why[#why + 1] = "the light never turned green" end
      if #why > 0 then T.log("RESULT FAIL red_hold: %s", table.concat(why, ", "))
      else T.log("RESULT ok red_hold: waited %.1f s on red where it stopped (moved %.2f m), drove on %.1f s after green", R.redFor, R.movedRed or 0, R.goAt) end
      R.phase, R.tEnd = "end", now
    end
  end
  R.lastNow = now
end

local function redHold()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        R = { mode = to(), phase = "wait", keys = {}, tries = 0, tried = {}, dMin = 28, dMax = 45 }
        Y = R  -- (follow / keyState keep their keys in Y.keys)
        local c = H.modCfg
        c.wantedStars = false
        c.trafficRedLightHold = R.mode ~= "off"
        T.log("red_hold: mode '%s', trafficRedLightHold %s", R.mode, tostring(c.trafficRedLightHold))
        T.reinit("vpcop", true)
      end },
    { at = 90, run = function(T)
        local okH, hold = pcall(function() return aiVehicleSpline.GetRedLightHold() end)
        T.log("red_hold: car '%s', has siren %s, hook red-light hold %s", tostring(Player.Car.CarDamage.Name),
              tostring(H.onfootApi().siren.hasSiren()), okH and tostring(hold) or "not in this hook")
        R.phase, R.t0 = "find", os.clock()
      end },
    { from = 91, to = 1e9, each = function(T, f) redHoldTick(T, f) end },
    { at = 60 * 200, done = true },
  }
end

-------------------------------------------------------------------------------
-- oncoming_yield
-------------------------------------------------------------------------------
local O  -- run state

-- The lane line across the centre from the car's lane, `dist` m ahead of
-- it: the other side's lane of the same path nearest to that point. Returns
-- the point on it, or nil and why.
local function oppositeSpot(hit, fwd, dist)
  local q = H.aheadInLane(hit, fwd, dist, dist + 25)
  if not q then return nil, "straight" end
  local path = AIMAP:Path(hit.line.path)
  local other = 1 - hit.line.side
  local lanes = path:GetLaneCount(other)
  if lanes < 1 then return nil, "one-way" end
  local best, bd = nil, math.huge
  for l = 0, lanes - 1 do
    for s = 0, path.NumVerts - 2 do
      local a, b = path:GetLaneVertex(s, l, other), path:GetLaneVertex(s + 1, l, other)
      local dx, dz = b.x - a.x, b.z - a.z
      local len2 = dx * dx + dz * dz
      local k = len2 > 0 and math.max(0, math.min(1, ((q.x - a.x) * dx + (q.z - a.z) * dz) / len2)) or 0
      local p = v(a.x + dx * k, a.y + (b.y - a.y) * k, a.z + dz * k)
      local d = flatDist(p, q)
      if d < bd then best, bd = p, d end
    end
  end
  if not best or bd > 12 or bd < 2 then return nil, "no lane across" end
  return best
end

local function oncomingTick(T, f)
  local now = os.clock()
  local api = H.onfootApi()
  local copMode = O.mode:find("^cop") ~= nil
  if O.phase == "wanted" then
    local best
    local here = Player.Car:GetICS():GetPosition()
    for i = 0, AIMAP.NumPolice - 1 do
      local cop = AIMAP:Police(i)
      if cop and cop.Car and cop.InPursuit and not cop.IsDamagedOut then
        local d = cop.Car:GetICS():GetPosition():Dist(here)
        if not best or d < best.d then best = { i = i, d = d } end
      end
    end
    if best then
      O.copI, O.phase, O.t0 = best.i, "find", now
      T.log("oncoming_yield: cop #%d chases you, %.0f m off", best.i, best.d)
    elseif now - O.t0 > 30 then
      T.log("RESULT FAIL oncoming_yield: no cop chasing 30 s after the wanted level")
      O.phase, O.tEnd = "end", now
    end
    return
  end
  if O.phase == "find" then
    if f % 10 ~= 0 then return end
    O.spots, O.dists = {}, {}
    local early = now - O.t0 < 20
    local t = findCar(T, O, { back = 0.5, need = 20, minSpeed = 5,
      accept = function(amb, hit, fwd, p, i)
        local spot, why = oppositeSpot(hit, fwd, early and O.dist or O.dist2)
        if not spot then return false, why end
        if not PHYS:Collide(spot + v(0, 3, 0), spot - v(0, 5, 0)) then return false, "ground across" end
        if PHYS:Collide(p + v(0, 1.0, 0), spot + v(0, 1.0, 0)) then return false, "wall across" end
        for j = 0, AIMAP.NumAmbientVehicles - 1 do
          local o = AIMAP:Vehicle(j)
          if j ~= i and o and o.Instance.Flags ~= 0 and o:GetMatrix():GetRow(3):Dist(spot) < 12 then return false, "traffic across" end
        end
        -- (the first 20 s: a kerb-lane car only, the mod's own idea of it)
        if early and api.siren.laneRole and api.siren.laneRole(amb) ~= "kerb" then return false, "not kerb lane" end
        O.spots[i], O.dists[i] = spot, early and O.dist or O.dist2
        return true
      end })
    if t then
      O.t, O.phase, O.tRun = t, "run", now
      local spot = O.spots[t.i]
      O.spot = spot
      O.distUsed = O.dists[t.i]
      O.fwd = t.fwd
      O.right = v(-t.fwd.z, 0, t.fwd.x)
      O.lat0 = lineOffsetSigned(t.lane.line, t.amb:GetMatrix():GetRow(3), t.fwd)
      O.v0 = t.amb.Speed
      O.lastP = t.amb:GetMatrix():GetRow(3)
      O.half = math.max(t.amb.LSideDistance, t.amb.RSideDistance)
      O.len = math.max(t.amb.FrontBumperDistance, t.amb.BackBumperDistance)
      O.sideOff = dot(spot - t.amb:GetMatrix():GetRow(3), O.right)
      if copMode then
        local cop = AIMAP:Police(O.copI)
        O.sirenCar = cop.Car
        O.start = placeCar(cop.Car, spot, t.fwd * -1, O.speed)
        -- sent along its lane, past the car, 60 m beyond it
        O.target = spot - t.fwd * (O.distUsed + 60)
        -- you: out of the way, well behind the cop
        placePlayerCar(spot + t.fwd * 40, t.fwd * -1)
        T.nodeTick = function()
          local c = AIMAP:Police(O.copI)
          if O.target and c and O.phase == "run" then pcall(function() c:SetChaseTarget(O.target) end) end
        end
      else
        O.sirenCar = Player.Car
        placePlayerCar(spot, t.fwd * -1)
        Player.Car:GetICS().Velocity = t.fwd * -O.speed
      end
      T.log("oncoming_yield: traffic #%d '%s' doing %.1f m/s (path %d side %d lane %d of %d, %s, %.2f m half width); %s put %.0f m ahead of it across the centre line (%.1f m to its side), facing it at %.0f m/s",
            t.i, tostring(t.amb.Instance:GetName()), t.amb.Speed, t.lane.line.path, t.lane.line.side, t.lane.line.lane,
            t.lane.line.lanes, city(), O.half, copMode and ("cop #" .. O.copI) or "your siren car", O.distUsed, O.sideOff, O.speed)
    elseif now - O.t0 > 50 then
      local w = {}; for k, n in pairs(O.why or {}) do w[#w + 1] = k .. " " .. n end
      T.log("RESULT FAIL oncoming_yield: no traffic car with a lane across found in 50 s (rejected: %s)", table.concat(w, ", "))
      O.phase, O.tEnd = "end", now
    end
    return
  end
  if O.phase == "run" then
    local t = O.t
    local amb = AIMAP:Vehicle(t.i)
    local m = amb:GetMatrix()
    local p = m:GetRow(3)
    local sm = O.sirenCar:GetICS():GetMatrix()
    local sp = sm:GetRow(3)
    local along = dot(sp - p, O.fwd)       -- the siren's centre ahead (+) / behind (-) of the car's
    local side = dot(sp - p, O.right)
    local sv = T.carSpeed(O.sirenCar)
    local lat = lineOffsetSigned(t.lane.line, p, O.fwd)
    local e = api.siren.yielding()[t.i]
    local s = now - O.tRun
    if not copMode then
      -- your car: siren on at once, UP pulses to hold O.speed, no steering
      if s > 0.3 and not O.gOn then O.gOn = true; T.log("KEYS tap G") end
      if not O.passAt then
        keyState(T, "UP", sv < O.speed - 1); keyState(T, "DOWN", false)
      else
        keyState(T, "UP", false); keyState(T, "DOWN", sv > 3)
      end
      -- and LEFT / RIGHT pulses to keep to its lane (sf: a hill crest threw
      -- an unsteered car across the road)
      local rl = O.right * -1  -- the right of your way (you drive along -fwd)
      local myF = flatFwd(sm)
      local u = -(0.2 * dot(sp - O.spot, rl) + 1.5 * dot(myF, rl))
      keyState(T, "RIGHT", not O.passAt and u > 0.08)
      keyState(T, "LEFT", not O.passAt and u < -0.08)
    end
    if e and not O.yieldAt then
      O.yieldAt, O.yieldSrc, O.aim, O.yieldGap, O.yieldOnc = s, tostring(e.src), e.target, along, e.oncoming
    end
    if not O.passAt and along > 0 then O.vMin = math.min(O.vMin or 99, amb.Speed) end
    local shift = lat - O.lat0
    O.slidMax = math.max(O.slidMax or 0, math.abs(shift))
    -- side by side: the gap between the two bodies (centres across, less
    -- both half widths; 1.0 m for the siren car)
    if math.abs(along) < O.len + 2.6 then
      local gap = math.abs(side) - O.half - 1.0
      if not O.gapMin or gap < O.gapMin then O.gapMin, O.sideMin = gap, side end
    end
    if amb.InAccident and not O.crash then O.crash = s; T.log("oncoming_yield: traffic #%d in an accident (state %s) %.1f s in", t.i, tostring(amb.State), s) end
    -- (from high above the middle of the road: a side view had buildings in it)
    local look = p + O.fwd * 6 + O.right * (O.sideOff * 0.5)
    H.aimFreecam(look - O.fwd * 10 + v(0, 26, 0), look)
    if f % 15 == 0 then
      local so = 0
      pcall(function() so = amb.SideOffset or 0 end)
      T.log("ONCOMING %5.2fs car #%d %.1f m/s, %.2f m off its lane line (SideOffset %.2f, mod %s), siren %.1f m %s, %.1f m to the side, %.1f m higher, %.1f m/s, cap %s",
            s, t.i, amb.Speed, lat, so, e and string.format("%s from %s off %.2f aim %.2f%s", e.phase, tostring(e.src), e.off, e.target, e.oncoming and " oncoming" or "") or "-",
            math.abs(along), along > 0 and "ahead" or "behind", side, sp.y - p.y, sv, tostring(amb.SpeedCap))
    end
    if amb.Instance.Flags == 0 or p:Dist(O.lastP or p) > 15 then
      T.log("RESULT FAIL oncoming_yield: the car was recycled / hidden mid-test")
      O.phase, O.tEnd = "end", now
      return
    end
    O.lastP = p
    if s > 0.4 and not O.shotStart then O.shotStart = true; T.log("SHOT oy_start") end
    if e and not O.shotYield and s - (O.yieldAt or s) > 1.2 then O.shotYield = true; T.log("SHOT oy_yield") end
    if not O.passAt and along <= 0 then
      O.passAt, O.vPass, O.shiftPass, O.svPass = s, amb.Speed, shift, sv
      T.log("SHOT oy_pass")
    end
    if O.passAt then
      local after = s - O.passAt
      if not O.goAt and amb.Speed > 4 then O.goAt = after end
      if not O.inLaneAt and math.abs(shift) < 0.25 and amb.Speed > 1 then O.inLaneAt = after end
      if after > 3 and not O.shotAfter then O.shotAfter = true; T.log("SHOT oy_after") end
    end
    local done = (O.passAt and (s - O.passAt >= 10 or (O.goAt and O.inLaneAt and O.shotAfter
                   and s - O.passAt > math.max(O.goAt, O.inLaneAt) + 1.5)))
                 or s > 30
    if done then
      keyState(T, "UP", false); keyState(T, "DOWN", false); keyState(T, "LEFT", false); keyState(T, "RIGHT", false)
      local st = api.siren.stats()
      T.log("RESULT oncoming_yield %s (%s): traffic %.1f m/s at the start, %.2f m half width; yielded %s (to %s, siren %s m ahead, aim %.2f m%s); slowest %.1f m/s before the pass; siren passed %s s in at %.1f m/s: traffic then %.1f m/s, %.2f m off its line (most %.2f m); closest body gap %.2f m (centres %.2f m apart across); accident %s; after the pass: over 4 m/s %s s, back in lane %s s; siren stats: started %d (oncoming %d), stopped %d, done %d",
            O.mode == "" and "default" or O.mode, city(), O.v0 or -1, O.half or 0,
            O.yieldAt and string.format("%.2f s in", O.yieldAt) or "never", tostring(O.yieldSrc),
            O.yieldGap and string.format("%.0f", O.yieldGap) or "-", O.aim or 0, O.yieldOnc and ", oncoming" or "",
            O.vMin or -1, O.passAt and string.format("%.1f", O.passAt) or "never", O.svPass or -1, O.vPass or -1,
            O.shiftPass or 0, O.slidMax or 0, O.gapMin or -99, math.abs(O.sideMin or 0),
            O.crash and string.format("%.1f s in", O.crash) or "none",
            O.goAt and string.format("%.1f", O.goAt) or "never", O.inLaneAt and string.format("%.1f", O.inLaneAt) or "never",
            st.yieldStarted or 0, st.yieldOncoming or 0, st.yieldStopped or 0, st.yieldDone or 0)
      local why = {}
      if not O.yieldAt then why[#why + 1] = "never yielded"
      elseif not O.yieldOnc then why[#why + 1] = "yielded, but not as oncoming" end
      if not O.passAt then why[#why + 1] = "the siren never passed it" end
      if O.passAt and O.vPass > math.max(3.0, 0.5 * (O.v0 or 0)) then why[#why + 1] = string.format("still %.1f m/s as the siren passed", O.vPass) end
      local keep = city() == "london" and -1 or 1
      if O.aim and math.abs(O.aim) >= 0.4 and (O.shiftPass or 0) * keep < 0.3 then
        why[#why + 1] = string.format("didn't move over (%.2f m as the siren passed, aimed %.2f)", O.shiftPass or 0, O.aim)
      end
      if O.passAt and not O.goAt then why[#why + 1] = "didn't drive on" end
      if #why > 0 then T.log("RESULT FAIL oncoming_yield: %s", table.concat(why, ", "))
      else T.log("RESULT ok oncoming_yield: slowed to %.1f m/s and moved %.2f m over as the siren passed, drove on %.1f s after", O.vPass, O.shiftPass, O.goAt) end
      O.phase, O.tEnd = "end", now
      Player.CamView:SetCam(Player.NearCam)
    end
    return
  end
  if O.phase == "end" then
    if now - O.tEnd > 1.2 then O.phase = "done"; T.nodeTick = nil; T.log("KEYS release"); T.quit() end
  end
end

local function oncomingYield()
  local sc = {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        O = { mode = to(), phase = "wait", keys = {}, dist = 110.0, dist2 = 80.0, speed = 14.0 }
        Y = O  -- (keyState keeps its keys in Y.keys)
        local c = H.modCfg
        if O.mode:find("off$") then c.sirenOncoming = false end
        local copMode = O.mode:find("^cop") ~= nil
        if copMode then
          O.speed = 20.0
          c.bustTime, c.copStallTime, c.carSight, c.copsBrake, c.copsBlock = 999, 999, false, false, false
        else
          c.wantedStars = false
          T.reinit("vpcop", true)
        end
        T.log("oncoming_yield: mode '%s', sirenOncoming %s", O.mode, tostring(c.sirenOncoming))
      end },
    { at = 60, run = function(T)
        if O.mode:find("^cop") then
          H.onfootApi().raiseWanted("test")
          O.phase, O.t0 = "wanted", os.clock()
        end
      end },
    { at = 90, run = function(T)
        if not O.mode:find("^cop") then
          T.log("oncoming_yield: car '%s', has siren %s", tostring(Player.Car.CarDamage.Name), tostring(H.onfootApi().siren.hasSiren()))
          O.phase, O.t0 = "find", os.clock()
        end
      end },
    { from = 61, to = 1e9, each = function(T, f) if O.phase ~= "wait" then oncomingTick(T, f) end end },
    { at = 60 * 150, done = true },
  }
  sc.node = true
  return sc
end

-------------------------------------------------------------------------------
-- steer_probe (cop-steer): what the steering probe's rays see. The parked
-- cars (giz_pcar instances, bangers) and a traffic car nearest you: rays
-- at 0.08 and 0.7 m over the ground from 6 m off in 8 directions at each,
-- with PHYS:Collide and PHYS:CollideMask (bangers 2, skip vehicles 8; 2;
-- vehicles 8; all). RESULT: how many parked cars each kind of ray found.
-------------------------------------------------------------------------------
local function steerProbe()
  local P = {}
  local function rays(T, label, c)
    local g = PHYS:Collide(c + v(0, 3, 0), c - v(0, 4, 0))
    local gy = g and g.Point.y or c.y
    local found = {}
    for k = 0, 7 do
      local a = k * math.pi / 4
      local dir = v(math.cos(a), 0, math.sin(a))
      for _, h in ipairs({ 0.08, 0.7 }) do
        local to = v(c.x, gy + h, c.z)
        local from = to - dir * 6
        local function d(hit) return hit and string.format("%.2f", hit.NormalizedDistance * 6) or "-" end
        local w = PHYS:Collide(from, to)
        local okM = pcall(function() return PHYS.CollideMask end)
        local m28, m2, m8, mall = nil, nil, nil, nil
        if okM and PHYS.CollideMask then
          m28 = PHYS:CollideMask(from, to, 2, 8)
          m2 = PHYS:CollideMask(from, to, 2, 0)
          m8 = PHYS:CollideMask(from, to, 8, 0)
          mall = PHYS:CollideMask(from, to, 0xFFFF, 0)
        end
        T.log("PROBE %s dir %d h %.2f: world %s, banger-not-vehicle %s, banger %s, vehicle %s, all %s", label, k, h,
              d(w), d(m28), d(m2), d(m8), d(mall))
        if m28 and m28.NormalizedDistance * 6 < 5.5 and not (w and w.NormalizedDistance <= m28.NormalizedDistance + 0.01) then found.b28 = true end
        if m2 and m2.NormalizedDistance * 6 < 5.5 then found.b2 = true end
        if m8 and m8.NormalizedDistance * 6 < 5.5 then found.v8 = true end
        if w and w.NormalizedDistance * 6 < 5.5 then found.w = true end
      end
    end
    return found
  end
  local sc = {
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T)
        local here = Player.Car:GetICS():GetPosition()
        local list = {}
        for r = 1, Level.NumRooms - 1 do
          local okR, info = pcall(function() return Level:GetRoomInfo(r) end)
          if okR and info then
            for _, getter in ipairs({ "GetInstances", "GetStaticInstances" }) do
              pcall(function()
                for inst in info[getter](info) do
                  local n = tostring(inst:GetName())
                  if n:lower():find("pcar") then
                    local p = inst:GetPosition()
                    list[#list + 1] = { n = n, p = p, d = flatDist(p, here), flags = inst.Flags, room = r }
                  end
                end
              end)
            end
          end
        end
        table.sort(list, function(a, b) return a.d < b.d end)
        T.log("steer_probe: %d parked-car instances in the level; nearest %s", #list,
              list[1] and string.format("'%s' %.0f m off (flags 0x%x, room %d)", list[1].n, list[1].d, list[1].flags, list[1].room) or "none")
        P.list = list
      end },
    { at = 100, run = function(T)
        -- next to the nearest one, if it's far (rooms around you are the
        -- ones loaded)
        local e = P.list[1]
        if e and e.d > 60 then
          local sim = Player.Car.CarSim
          local r = sim.ResetPosition
          local keep = v(r.x, r.y, r.z)
          sim.ResetPosition = e.p + v(0, 3, 0)
          Player.Car:Reset()
          sim.ResetPosition = keep
          T.log("steer_probe: moved next to '%s'", e.n)
        end
      end },
    { at = 220, run = function(T)
        local n, nb28, nb2, nw = 0, 0, 0, 0
        local here = Player.Car:GetICS():GetPosition()
        table.sort(P.list, function(a, b) return flatDist(a.p, here) < flatDist(b.p, here) end)
        for k = 1, math.min(4, #P.list) do
          local e = P.list[k]
          local f = rays(T, string.format("parked '%s' (flags 0x%x, %.0f m off)", e.n, e.flags, flatDist(e.p, here)), e.p)
          n = n + 1
          if f.b28 then nb28 = nb28 + 1 end
          if f.b2 then nb2 = nb2 + 1 end
          if f.w then nw = nw + 1 end
        end
        P.n, P.nb28, P.nb2, P.nw = n, nb28, nb2, nw
      end },
    { at = 240, run = function(T)
        local here = Player.Car:GetICS():GetPosition()
        local best, bd
        for j = 0, AIMAP.NumAmbientVehicles - 1 do
          local o = AIMAP:Vehicle(j)
          if o and o.Instance.Flags ~= 0 then
            local d = flatDist(o:GetMatrix():GetRow(3), here)
            if d > 15 and (not bd or d < bd) then best, bd = o, d end
          end
        end
        local tv = best and rays(T, string.format("traffic (flags 0x%x)", best.Instance.Flags), best:GetMatrix():GetRow(3)) or {}
        T.log("RESULT steer_probe (%s): %d parked cars probed: world rays hit %d, CollideMask bangers (not vehicles) %d, bangers %d; a traffic car %s: world %s, vehicle mask %s, banger mask %s",
              city(), P.n or 0, P.nw or 0, P.nb28 or 0, P.nb2 or 0, bd and string.format("%.0f m off", bd) or "none",
              tostring(tv.w or false), tostring(tv.v8 or false), tostring(tv.b2 or false))
      end },
    { at = 300, done = true },
  }
  return sc
end

function F.register(scenarios, t, helpers)
  scenarios.steer_probe = steerProbe()
  T, H = t, helpers
  scenarios.car_size = carSize()
  scenarios.siren_yield = sirenYield()
  scenarios.cop_yield = copYield()
  scenarios.red_hold = redHold()
  scenarios.oncoming_yield = oncomingYield()
end

return F
