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

local function findTarget(T)
  H.ensureLanes()
  local here = Player.Car:GetICS():GetPosition()
  local best
  -- 140 m of its lane straight ahead keeps the next junction out of the
  -- way (stopped by the cap short of a red light's stop line, an AI car
  -- may never set off again: siren_yield sf, a van stood 10 s after the
  -- cap went, 3 runs out of 3, until the hook's RestartAfterCap); London's roads are shorter: 90 m after 15 s
  Y.findStart = Y.findStart or os.clock()
  local need = (Y.mode ~= "light" and os.clock() - Y.findStart < 15) and 140.0 or 90.0
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Speed > 6 and amb.Instance.Flags ~= 0 and not amb.InAccident then
      local m = amb:GetMatrix()
      local p, fwd = m:GetRow(3), flatFwd(m)
      local d = p:Dist(here)
      if d < 700 and (not best or d < best.d) then
        local hit = H.laneOf(p, fwd, 1.0)
        -- the kerb lane (only cars there pull over; to=any: any lane)
        local ok = hit and (Y.mode == "any" or hit.line.lane == hit.line.lanes - 1) and H.aheadInLane(hit, fwd, 10.0, need)
        -- and its AI is in that lane (not changing lanes: sf picked a van
        -- 3.5 m off its own lane line that then stood there)
        if ok and (amb.CurrentRoadId ~= hit.line.path or amb.CurrentLane ~= hit.line.lane) then
          ok = false; Y.why = Y.why or {}; Y.why.changing = (Y.why.changing or 0) + 1
        end
        -- you go 28 m straight back (it may be the previous road: only no
        -- wall in between and ground there)
        local spot = ok and (p - fwd * 28.0)
        if spot and not PHYS:Collide(spot + v(0, 3, 0), spot - v(0, 5, 0)) then spot = nil end
        Y.why = Y.why or {}
        local why = not hit and "lane" or not ok and "straight" or not spot and "ground" or nil
        if why then Y.why[why] = (Y.why[why] or 0) + 1 end
        if spot then
          -- nothing else near where you'd be put
          local clear = true
          for j = 0, AIMAP.NumAmbientVehicles - 1 do
            local o = AIMAP:Vehicle(j)
            if j ~= i and o and o.Instance.Flags ~= 0 and o:GetMatrix():GetRow(3):Dist(spot) < 7 then clear = false end
          end
          local wall = PHYS:Collide(p + v(0, 1.0, 0), spot + v(0, 1.0, 0))
          if not clear then Y.why.traffic = (Y.why.traffic or 0) + 1 end
          if wall then Y.why.wall = (Y.why.wall or 0) + 1 end
          if clear and not wall then best = { i = i, amb = amb, d = d, spot = spot, fwd = fwd, lane = hit } end
        end
      end
    end
  end
  return best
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
    elseif now - Y.t0 > 40 then
      local w = {}; for k, n in pairs(Y.why or {}) do w[#w + 1] = k .. " " .. n end
      T.log("RESULT FAIL siren_yield: no traffic car on a straight lane found in 40 s (rejected: %s)", table.concat(w, ", "))
      Y.phase, Y.tEnd = "end", now
    end
    return
  end
  if not Y.t then return end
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
      keyState(T, "UP", false); keyState(T, "DOWN", mySpeed > 0.3)
    else
      follow(T, gap, mySpeed, amb.Speed)
    end
    -- samples
    Y.samples[#Y.samples + 1] = { t = since, v = amb.Speed, lat = lat, off = e and e.off or 0, phase = Y.phase }
    if f % 15 == 0 then
      local so = 0
      pcall(function() so = amb.SideOffset or 0 end)
      T.log("YIELD %5.2fs %-7s car #%d %.1f m/s, %.2f m off its lane line (SideOffset %.2f, mod %s), gap %.1f m, you %.1f m/s, siren %s, AI state %s cap %s",
            since, Y.phase, t.i, amb.Speed, lat, so, e and string.format("%s off %.2f aim %.2f (%s)", e.phase, e.off, e.target, tostring(e.why)) or "-",
            gap, mySpeed, tostring(api.siren.isOn()), tostring(amb.State), tostring(amb.SpeedCap))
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

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.car_size = carSize()
  scenarios.siren_yield = sirenYield()
end

return F
