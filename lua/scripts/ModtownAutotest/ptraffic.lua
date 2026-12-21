-- Modtown Madness 2 autotest: stock player cars in ambient traffic
-- (player-traffic branch; tools/make-player-traffic.ps1). Registered from
-- main.lua.
--
--   player_traffic [to=none]
--       Census: the city's and the race data's ambient tables as the game
--       read them (AIMAP.CityData / AIMAP.RaceData:GetAmbientType) and
--       every ambient car's model and paint (AIMAP:Vehicle(i), the whole
--       pool: models are fixed at level load). `PT census` line: player
--       models (vp*) and their share, per model the count and the paints
--       seen. FAILs with no player model, or a share outside 5-45 %; the
--       paints check FAILs if any copy wears a reward paint (REWARD below:
--       make-player-traffic.ps1 -SkipPaints keeps them out).
--       Driving: 30 s at the open-road spot, every 0.25 s each active
--       ambient within 150 m: speed, distance from its lane line (laneOf),
--       height over the lane line, its up vector. `PT drive` lines per
--       class (player models vs stock traffic): cars seen, samples, mean
--       speed, share of samples moving, median lane offset, median height,
--       flips (up.y < 0.7), sunk samples (0.5 m under the stock median).
--       FAILs if no player car was seen moving, any flipped or sank, or
--       their lane offset / height / moving share is far off stock traffic's.
--       Shots from the chase camera, your car put 9 m behind: `pt_close`,
--       the nearest player-model car; `pt_close2`, a moving one of another
--       model if any.
--       Steal: real E out, the nearest player-model car (clear of others)
--       held (SetSpeedCap(0)), the ped put beside it, real E (the carjack):
--       you must drive that model in the ambient car's paint (shot
--       `pt_stolen`), and real UP must move it 5 m+ (`pt_driving`).
--   to=none: the control, for a test bed without the generated files
--       (make-player-traffic.ps1 -Remove): RESULT ok only with 0 player
--       models in traffic; it still watches traffic 30 s (PT perf, the
--       frame rate without the feature).
--   player_traffic mode=<blitz|checkpoint|circuit|crashcourse> [race=<n>]
--       In a race (the mod is off there): the census only, then a shot of
--       the race's traffic (`pt_race`) and quit. RESULT ok only with 0
--       player models: the feature is for Cruise, races keep stock traffic.

local F = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function ok(c) return c and "ok" or "FAIL" end
local function base(amb)
  local n = amb.Instance:GetName()
  return n and string.lower((tostring(n):gsub("_[Bb][Oo][Dd][Yy]$", ""):gsub("^([Vv][Pp].-)_[Aa][Mm][Bb]$", "%1"))) or "?"
end
local function isPlayerModel(name) return name:match("^vp") ~= nil end
-- the first reward paint (tune/<car>.info Colors) of the cars that have one:
-- Spoon!, Bathtub Floral, Big Kitty, Scorcher, Classic Chrome
local REWARD = { vpcoop = 4, vpcab = 1, vpauditt = 4, vpdb7 = 4, vpbullet = 4,
                 -- (all-traffic: No Nukes!, Gumdrop, Groovy, Meow, Secret Shadow)
                 vp4x4 = 4, vpcoop2k = 4, vpddbus = 3, vpdune = 4, vppanozgt = 4 }
local function mode() return string.lower(os.getenv("MODTOWN_TEST_MODE") or "cruise") end
local function flatFwd(m)
  local f = m:GetRow(2)
  local l = math.sqrt(f.x * f.x + f.z * f.z)
  if l < 1e-4 then return v(0, 0, -1) end
  return v(-f.x / l, 0, -f.z / l)  -- cars face -Z
end
local function median(t)
  if #t == 0 then return nil end
  local c = {}
  for i, x in ipairs(t) do c[i] = x end
  table.sort(c)
  return c[math.floor((#c + 1) / 2)]
end
local function fmt(x, p) return x and string.format("%." .. (p or 2) .. "f", x) or "-" end

local S

-------------------------------------------------------------------------------
-- census
-------------------------------------------------------------------------------
local function census()
  local types = {}
  pcall(function()
    local cd = AIMAP.CityData
    for i = 0, cd.NumAmbientTypes - 1 do
      local t = cd:GetAmbientType(i)
      types[#types + 1] = string.format("%s %.3f", t.Name, t.SpawnChance)
    end
  end)
  T.log("PT ambient table (%d types): %s", #types, table.concat(types, ", "))
  local race = {}
  pcall(function()
    local rd = AIMAP.RaceData
    for i = 0, rd.NumAmbientTypes - 1 do
      local t = rd:GetAmbientType(i)
      race[#race + 1] = string.format("%s %.3f", t.Name, t.SpawnChance)
    end
  end)
  T.log("PT race data's ambient table (%d types, used when not 0): %s", #race, table.concat(race, ", "))
  local n, np, per, paints, reward = AIMAP.NumAmbientVehicles, 0, {}, {}, {}
  for i = 0, n - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb then
      local b = base(amb)
      per[b] = (per[b] or 0) + 1
      if isPlayerModel(b) then
        np = np + 1
        paints[b] = paints[b] or {}
        local var = amb.Instance.Variant
        paints[b][var] = (paints[b][var] or 0) + 1
        if REWARD[b] and var >= REWARD[b] then reward[#reward + 1] = string.format("#%d %s paint %d", i, b, var) end
      end
    end
  end
  local parts = {}
  for b, c in pairs(per) do
    local p = ""
    if paints[b] then
      local vs = {}
      for var, k in pairs(paints[b]) do vs[#vs + 1] = string.format("%d:%d", var, k) end
      table.sort(vs)
      p = " paints {" .. table.concat(vs, " ") .. "}"
    end
    parts[#parts + 1] = string.format("%s %d%s", b, c, p)
  end
  table.sort(parts)
  local share = n > 0 and np / n or 0
  T.log("PT census: %d ambient cars, %d player models (%.1f %%): %s", n, np, share * 100, table.concat(parts, ", "))
  S.n, S.np, S.share, S.reward = n, np, share, reward
  local models = 0
  for b in pairs(paints) do models = models + 1 end
  S.models = models
end

-------------------------------------------------------------------------------
-- driving
-------------------------------------------------------------------------------
local function newClass()
  return { cars = {}, ncars = 0, samples = 0, speed = 0, moving = 0, offs = {}, dys = {}, flips = 0, flipCars = {}, low = {} }
end

local function sample(T)
  local here = T.carPos()
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 then
      local m = amb:GetMatrix()
      local p = m:GetRow(3)
      if flat(p, here) < 150 then
        local b = base(amb)
        local c = isPlayerModel(b) and S.vp or S.va
        local car = c.cars[i]
        if not car then
          car = { name = b, start = p, maxSpeed = 0, far = 0 }
          c.cars[i] = car; c.ncars = c.ncars + 1
        end
        local sp = amb.Speed
        car.maxSpeed = math.max(car.maxSpeed, sp)
        car.far = math.max(car.far, flat(p, car.start))
        c.samples = c.samples + 1
        c.speed = c.speed + sp
        if sp > 1.0 then c.moving = c.moving + 1 end
        local up = m:GetRow(1).y
        if up < 0.7 then
          c.flips = c.flips + 1
          if not c.flipCars[i] then
            c.flipCars[i] = true
            T.log("PT flip: #%d %s up.y %.2f at %s, %.1f m/s", i, b, up, T.vecStr(p), sp)
          end
        end
        if sp > 1.0 then
          local hit = H.laneOf(p, flatFwd(m), 3.0)
          if hit then
            local pts = hit.line.pts
            local a, bb = pts[hit.k], pts[hit.k + 1]
            local len = math.sqrt((bb.x - a.x) ^ 2 + (bb.z - a.z) ^ 2)
            local y = a.y + (bb.y - a.y) * (hit.along / len)
            c.offs[#c.offs + 1] = hit.off
            c.dys[#c.dys + 1] = p.y - y
            c.low[#c.low + 1] = { i = i, name = b, dy = p.y - y, p = p }
          end
        end
      end
    end
  end
end

local function report(label, c)
  local moved, names = 0, {}
  for _, car in pairs(c.cars) do
    if car.far > 20 then moved = moved + 1 end
    names[car.name] = (names[car.name] or 0) + 1
  end
  local nl = {}
  for n, k in pairs(names) do nl[#nl + 1] = n .. " " .. k end
  table.sort(nl)
  c.movedCars = moved
  c.meanSpeed = c.samples > 0 and c.speed / c.samples or 0
  c.movingShare = c.samples > 0 and c.moving / c.samples or 0
  c.medOff, c.medDy = median(c.offs), median(c.dys)
  T.log("PT drive %s: %d cars seen (%d moved 20 m+), %d samples, mean %.1f m/s, moving %.0f %%, lane offset median %s m (%d in lane), height over the lane %s m, flips %d | %s",
        label, c.ncars, moved, c.samples, c.meanSpeed, c.movingShare * 100, fmt(c.medOff), #c.offs, fmt(c.medDy),
        c.flips, table.concat(nl, ", "))
end

local function driveVerdict()
  local vp, va = S.vp, S.va
  report("player models", vp)
  report("stock traffic", va)
  local sunk = 0
  if va.medDy then
    for _, s in ipairs(vp.low) do
      if s.dy < va.medDy - 0.5 then
        sunk = sunk + 1
        if sunk <= 3 then T.log("PT sunk: #%d %s %.2f m over the lane line (stock median %.2f) at %s", s.i, s.name, s.dy, va.medDy, T.vecStr(s.p)) end
      end
    end
  end
  local okSeen = vp.movedCars > 0
  local okFlip = vp.flips == 0
  local okLane = vp.medOff ~= nil and va.medOff ~= nil and vp.medOff <= va.medOff + 0.6
  local okDy = vp.medDy ~= nil and va.medDy ~= nil and math.abs(vp.medDy - va.medDy) <= 0.35 and sunk == 0
  local okMove = vp.movingShare >= 0.5 * va.movingShare
  T.log("RESULT %splayer_traffic drive: player cars moved 20 m+ %d (%s), flips %d (%s), lane offset %s vs stock %s (%s), height %s vs %s, sunk %d (%s), moving %.0f %% vs %.0f %% (%s)",
        (okSeen and okFlip and okLane and okDy and okMove) and "" or "FAIL ",
        vp.movedCars, ok(okSeen), vp.flips, ok(okFlip), fmt(vp.medOff), fmt(va.medOff), ok(okLane),
        fmt(vp.medDy), fmt(va.medDy), sunk, ok(okDy), vp.movingShare * 100, va.movingShare * 100, ok(okMove))
end

-------------------------------------------------------------------------------
-- close-up shots
-------------------------------------------------------------------------------
local function nearestPlayerModel(here, except, moving)
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 and not amb.InAccident then
      local b = base(amb)
      if isPlayerModel(b) and not (except and except[b]) and (not moving or amb.Speed > 2) then
        local d = flat(amb:GetMatrix():GetRow(3), here)
        if d < 200 and (not best or d < best.d) then best = { i = i, amb = amb, d = d, name = b } end
      end
    end
  end
  return best
end

-------------------------------------------------------------------------------
-- steal
-------------------------------------------------------------------------------
local function findTarget()
  local api = H.onfootApi()
  local here = api.isOnFoot() and api.getPosition() or T.carPos()
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 and not amb.InAccident then
      local name = base(amb)
      if isPlayerModel(name) then
        local p = amb:GetMatrix():GetRow(3)
        local d = p:Dist(here)
        local clear = p:Dist(T.carPos()) > 15
        for _, pk in ipairs(api.getParkedCars()) do
          if clear and pk.car:GetICS():GetPosition():Dist(p) < 15 then clear = false end
        end
        for j = 0, AIMAP.NumAmbientVehicles - 1 do
          local o = AIMAP:Vehicle(j)
          if clear and j ~= i and o and o.Instance.Flags ~= 0 and o:GetMatrix():GetRow(3):Dist(p) < 5.5 then clear = false end
        end
        if clear and (not best or d < best.d) then best = { i = i, amb = amb, d = d, name = name } end
      end
    end
  end
  return best
end

local function stealTick(T, f)
  local now = os.clock()
  local api = H.onfootApi()
  local s = S.steal
  if s.phase == "out" then
    if api.isOnFoot() then s.phase, s.t0 = "find", now
    elseif now - s.t0 > 2.5 then s.t0 = now; T.log("KEYS tap E") end
  elseif s.phase == "find" then
    local c = findTarget()
    if c then
      s.target, s.phase, s.t0 = c, "hold", now
      T.log("player_traffic: steal %s, traffic #%d, %.0f m off, %.1f m/s, paint %d", c.name, c.i, c.d, c.amb.Speed, c.amb.Instance.Variant)
    elseif now - s.t0 > 60 then
      s.phase, s.why = "end", "no player-model car to steal within 60 s"
    end
  elseif s.phase == "hold" then
    local amb = AIMAP:Vehicle(s.target.i)
    amb:SetSpeedCap(0)
    if amb.Instance.Flags == 0 then s.phase, s.t0 = "find", now; return end
    if amb.Speed < 0.3 or now - s.t0 > 5 then
      local m = amb:GetMatrix()
      local side, half = m:GetRow(0), math.max(amb.LSideDistance, amb.RSideDistance)
      local spot = m:GetRow(3) - v(side.x, 0, side.z) * (half + 1.0)
      local face = v(side.x, 0, side.z)
      api.placePed(spot, math.atan(face.x, face.z))
      s.variant = amb.Instance.Variant
      s.phase, s.t0 = "placed", now
    end
  elseif s.phase == "placed" then
    AIMAP:Vehicle(s.target.i):SetSpeedCap(0)
    if now - s.t0 > 0.5 then
      s.tries = s.tries + 1
      T.log("KEYS tap E")
      s.phase, s.t0 = "jack", now
    end
  elseif s.phase == "jack" then
    local amb = AIMAP:Vehicle(s.target.i)
    if amb.Instance.Flags ~= 0 then amb:SetSpeedCap(0) end
    local name = tostring(Player.Car.CarDamage.Name):lower()
    if not api.isOnFoot() and name == s.target.name then
      s.phase, s.t0 = "inside", now
    elseif now - s.t0 > 3.0 then
      if s.tries < 3 and api.isOnFoot() then s.phase, s.t0 = "hold", now
      else s.phase, s.why = "end", string.format("couldn't take the %s (on foot %s, car '%s')", s.target.name, tostring(api.isOnFoot()), name) end
    end
  elseif s.phase == "inside" then
    if now - s.t0 > 1.2 then
      s.carName = tostring(Player.Car.CarDamage.Name):lower()
      s.carVariant = Player.Car.Instance.Variant
      s.tuning = Player.Car.CarSim.Mass
      T.log("player_traffic: driving '%s' paint %s (traffic paint %s), CarSim.Mass %.0f, Size %s",
            s.carName, tostring(s.carVariant), tostring(s.variant), s.tuning, T.vecStr(Player.Car.CarSim.Size))
      T.log("SHOT pt_stolen")
      s.phase, s.t0 = "drive", now
    end
  elseif s.phase == "drive" then
    if not s.driving and now - s.t0 > 0.6 then
      s.driving, s.from = true, T.carPos()
      T.log("KEYS down UP")
    elseif s.driving and now - s.t0 > 3.0 then
      T.log("KEYS up UP")
      s.moved = T.carPos():Dist(s.from)
      T.log("SHOT pt_driving")
      s.phase = "end"
    end
  elseif s.phase == "end" then
    if not s.tEnd then
      s.tEnd = now
      local okModel = s.carName ~= nil and s.target ~= nil and s.carName == s.target.name
      local okPaint = s.carVariant ~= nil and s.carVariant == s.variant
      local okDrive = (s.moved or 0) > 5
      T.log("RESULT %splayer_traffic steal: %s with real E (%s), paint %s = traffic's %s (%s), drove %.1f m with real UP (%s)%s",
            (okModel and okPaint and okDrive) and "" or "FAIL ",
            tostring(s.target and s.target.name), ok(okModel), tostring(s.carVariant), tostring(s.variant), ok(okPaint),
            s.moved or 0, ok(okDrive), s.why and (": " .. s.why) or "")
    elseif now - s.tEnd > 1.5 then
      s.phase = "done"
      T.quit()
    end
  end
end

-------------------------------------------------------------------------------
-- the scenario
-------------------------------------------------------------------------------
local function playerTraffic()
  return {
    { at = 30, run = function(T)
        S = { vp = newClass(), va = newClass(), frames = 0 }
        H.placeOnOpenRoad(T)
        H.ensureLanes()
        census()
        if mode() ~= "cruise" then
          T.log("RESULT %splayer_traffic race (%s, race %s): %d player models in %d ambient cars (must be 0)",
                S.np == 0 and "" or "FAIL ", mode(), tostring(MMSTATE.RaceId), S.np, S.n)
          S.race = true
          return
        end
        if to() == "none" then
          T.log("RESULT %splayer_traffic control: %d player models in traffic (must be 0)", S.np == 0 and "" or "FAIL ", S.np)
          S.control = true
          return
        end
        local okShare = S.np > 0 and S.share >= 0.05 and S.share <= 0.45
        T.log("RESULT %splayer_traffic census: %d of %d ambient cars are player models (%.1f %%, %d models)",
              okShare and "" or "FAIL ", S.np, S.n, S.share * 100, S.models)
        T.log("RESULT %splayer_traffic paints: %d player-model cars in a reward paint%s",
              #S.reward == 0 and "" or "FAIL ", #S.reward, #S.reward > 0 and (": " .. table.concat(S.reward, ", ", 1, math.min(#S.reward, 8))) or "")
      end },
    { at = 90, run = function(T) S.t0, S.f0 = os.clock(), 90 end },
    -- in a race: a look at its traffic, then quit
    { at = 400, run = function(T) if S.race then T.log("SHOT pt_race") end end },
    { at = 460, run = function(T) if S.race then S.phase = "done"; T.quit() end end },
    -- 30 s watching traffic go by (the frame rate too)
    { from = 91, to = 1e9, each = function(T, f)
        if S.phase or S.race then return end
        local now = os.clock()
        if f % 15 == 0 then sample(T) end
        if now - S.t0 > 30 then
          local fps = (f - S.f0) / (now - S.t0)
          T.log("PT perf: %.1f fps over %.0f s watching traffic, Lua memory %.0f kB", fps, now - S.t0, collectgarbage("count"))
          if S.control then report("stock traffic", S.va); S.phase = "done"; T.quit(); return end
          driveVerdict()
          S.phase, S.t1 = "shots", now
        end
      end },
    -- close-up shots
    { from = 92, to = 1e9, each = function(T, f)
        if S.phase ~= "shots" then return end
        local now = os.clock()
        local t = now - S.t1
        if not S.close then
          S.close = nearestPlayerModel(T.carPos())
          if not S.close then
            T.log("player_traffic: no player car near for a close-up")
            S.phase, S.steal = "steal", { phase = "out", t0 = now, tries = 0 }
            T.log("KEYS tap E")
            return
          end
          T.log("player_traffic: close-up of #%d %s, paint %d, %.0f m off, %.1f m/s", S.close.i, S.close.name,
                S.close.amb.Instance.Variant, S.close.d, S.close.amb.Speed)
        end
        -- The shots come from the car's own chase camera: the player car is
        -- put 9 m behind the player-model car, facing the same way. (The free
        -- camera, aimed at the car from 7 m, showed some other place in every
        -- try, also with OneShot, though it reported the right position.)
        local function behind(c)
          local m = c.amb:GetMatrix()
          local f = flatFwd(m)
          local p = m:GetRow(3) - f * (9 + c.amb.BackBumperDistance) + v(0, 0.6, 0)
          local a, b, d = m:GetRow(0), m:GetRow(1), m:GetRow(2)
          Player.CamView:SetCam(Player.NearCam)
          Player.Car:GetICS():SetMatrix(Matrix34(a.x, a.y, a.z, b.x, b.y, b.z, d.x, d.y, d.z, p.x, p.y, p.z))
        end
        if not S.p1 then S.p1 = true; behind(S.close)
        elseif t > 0.6 and not S.shot1 then
          S.shot1 = true; T.log("SHOT pt_close")
          T.log("player_traffic: your car %.1f m from the %s", T.carPos():Dist(S.close.amb:GetMatrix():GetRow(3)), S.close.name)
        elseif t > 1.5 and S.close2 == nil then
          S.close2 = nearestPlayerModel(T.carPos(), { [S.close.name] = true }, true) or false
          if S.close2 then
            T.log("player_traffic: second close-up #%d %s, paint %d, %.1f m/s", S.close2.i, S.close2.name, S.close2.amb.Instance.Variant, S.close2.amb.Speed)
            behind(S.close2)
            S.t2 = t
          end
        elseif S.close2 and not S.shot3 and t > S.t2 + 0.6 then
          S.shot3 = true; T.log("SHOT pt_close2")
        elseif t < 3.0 then
          -- (wait)
        else
          Player.CamView:SetCam(Player.NearCam)
          S.phase, S.steal = "steal", { phase = "out", t0 = now, tries = 0 }
          T.log("KEYS tap E")
        end
      end },
    { from = 93, to = 1e9, each = function(T, f) if S.phase == "steal" then stealTick(T, f) end end },
    { at = 60 * 200, run = function(T) T.log("RESULT FAIL player_traffic: out of time (phase %s)", tostring(S and S.phase)) end },
    { at = 60 * 200 + 60, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.player_traffic = playerTraffic()
end

return F
