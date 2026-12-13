-- Modtown Madness 2 autotest: crash hunt (crash-hunt branch, 2026-12-13).
-- Registered from main.lua.
--
--   break_eject [to=<n>] (London)
--       Crash B: Guru Meditation at dgBangerInstance::Draw+0x4E (or the
--       hook's dgBangerInstanceHandler::DrawGlow+0x59) after hard crashes
--       in London traffic. Logs `BANGERDATA` lines first: the banger data
--       index the game has for each breakable part of the player-car
--       traffic copies (dgBangerDataManager:AddBangerDataEntry(model, part)
--       returns the index of a name already loaded, -1 for one whose
--       tune/banger file was missing). Then rams the traffic cars that have
--       breakable parts (vpcoop_amb: break0/1, vpcab_amb: break2) with your
--       car: the nearest one with room is held (SetSpeedCap(0)), your car
--       put 25 m behind it and given 30 m/s at it, the free camera on it
--       for 2.5 s after the hit; `n` cars (default 6), each rammed twice.
--       RESULT ok when it got through all the hits (a crash ends the run:
--       run-batch says CRASH/KILLED). Shots be_hit<n>.
--   water_probe [to=drop|drop_cops|rays] (sf)
--       Crash A: "CollideSegment: Primitive too large" then a Guru
--       Meditation at vglBegin+0x45, in cop_yield _at301 runs, each time
--       after your car (parked on the pavement of path 301) had been
--       shoved into the bay there. drop: your car is dropped into the bay
--       at the three spots it went in in those runs, 3 times each (the
--       game's own splash, camera and reset each time), no stars.
--       drop_cops: the same with 1 star and the cops chasing (as in
--       cop_yield: no busts). rays: no drop; a grid of the cop steering
--       probe's rays (siren.lua probeSide: a ground probe, then level rays
--       at 0.08 and 0.7 m, 9 m long, 8 directions) over the waterfront,
--       a `RAYS` line before each point, so an `Error:` line in mm2.log
--       names the point. RESULT lines count the drops / points done.

local F = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function api() return H.onfootApi() end

local function carMatrix(pos, f)
  return Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, pos.x, pos.y, pos.z)
end
local function groundAt(p)
  local hit = PHYS:Collide(v(p.x, p.y + 4, p.z), v(p.x, p.y - 6, p.z))
  return hit and hit.Point.y or nil
end
local function modelOf(amb)
  local ok, n = pcall(function() return amb.Instance:GetName() end)
  if not ok or not n then return "?" end
  return string.lower((tostring(n):gsub("_[Bb][Oo][Dd][Yy]$", "")))
end

-------------------------------------------------------------------------------
-- break_eject
-------------------------------------------------------------------------------
local BREAKERS = { vpcoop_amb = true, vpcab_amb = true }
local BE

local function bangerData()
  local mgr = dgBangerDataManager and dgBangerDataManager.Instance
  if not mgr then T.log("BANGERDATA no dgBangerDataManager binding"); return end
  -- (the ambient car's parts are break0-3, aiVehicleInstance::InitBreakable;
  -- a name the game hasn't seen is loaded now, which is what a car would do)
  for _, m in ipairs({ "vpcoop_amb", "vpcab_amb", "vpauditt_amb", "vpdb7_amb" }) do
    local row = {}
    for _, part in ipairs({ "break0", "break1", "break2", "break3" }) do
      local ok, idx = pcall(function() return mgr:AddBangerDataEntry(m, part) end)
      row[#row + 1] = string.format("%s %s", part, ok and tostring(idx) or ("error " .. tostring(idx)))
    end
    T.log("BANGERDATA %s: %s", m, table.concat(row, ", "))
  end
  for _, n in ipairs({ { "vpcoop", "BREAK0" }, { "va_taxi_f", "WHL0" } }) do
    local ok, idx = pcall(function() return mgr:AddBangerDataEntry(n[1], n[2]) end)
    T.log("BANGERDATA (stock) %s_%s: %s", n[1], n[2], ok and tostring(idx) or tostring(idx))
  end
end

local function bePick()
  local here = T.carPos()
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb.Instance.Flags ~= 0 and not BE.skip[i] and BREAKERS[modelOf(amb)] then
      local m = amb:GetMatrix()
      local p = m:GetRow(3)
      local d = flat(p, here)
      if best == nil or d < best.d then best = { i = i, amb = amb, d = d, model = modelOf(amb) } end
    end
  end
  return best
end

local function beTick()
  if not BE or BE.done then return end
  local now = os.clock()
  local t = BE.try
  if not t then
    if BE.n >= BE.want then
      BE.done = true
      T.log("RESULT ok break_eject: %d cars rammed (%d hits at 20 m/s+), the game still running", BE.n, BE.hits)
      T.quit()
      return
    end
    local pick = bePick()
    if not pick then
      BE.wait = BE.wait + 1
      if BE.wait % 300 == 1 then T.log("no vpcoop_amb / vpcab_amb in traffic yet (%d skipped)", BE.n) end
      if BE.wait > 3600 then BE.done = true; T.log("RESULT FAIL break_eject: no car with breakable parts found (%d rammed)", BE.n); T.quit() end
      return
    end
    BE.skip[pick.i] = true
    BE.n = BE.n + 1
    BE.try = { pick = pick, t = now, phase = "hold", ram = 0 }
    T.log("car %d: traffic #%d '%s' %.0f m off: held", BE.n, pick.i, pick.model, pick.d)
    return
  end
  local amb = t.pick.amb
  pcall(function() amb:SetSpeedCap(0) end)
  local m = amb:GetMatrix()
  local p = m:GetRow(3)
  local back = m:GetRow(2)
  local b = v(back.x, 0, back.z)
  local bl = math.max(1e-3, math.sqrt(b.x * b.x + b.z * b.z))
  b = b * (1 / bl)
  H.aimFreecam(p + b * 12 + v(0, 7, 0) + v(b.z, 0, -b.x) * 8, p)
  if t.phase == "hold" then
    if (math.abs(amb.Speed) < 0.3 and now - t.t > 0.5) or now - t.t > 6 then
      -- your car behind it (or in front, the second time), 25 m off, aimed at it
      local side = t.ram == 0 and 1 or -1
      local start = p + b * (25 * side)
      local gy = groundAt(start) or p.y
      local fwd = b * -side
      local ics = Player.Car:GetICS()
      ics:SetMatrix(carMatrix(v(start.x, gy + 0.6, start.z), fwd))
      ics.Velocity = fwd * 30
      t.phase, t.pt, t.fwd = "ram", now, fwd
      t.ram = t.ram + 1
      T.log("car %d ram %d: your car at %s, 30 m/s at it", BE.n, t.ram, T.vecStr(start))
    end
  elseif t.phase == "ram" then
    local d = flat(T.carPos(), p)
    if d > 6 and now - t.pt < 1.5 then Player.Car:GetICS().Velocity = t.fwd * 30 end
    if d < 6 and not t.hitAt then
      t.hitAt = now
      BE.hits = BE.hits + 1
      T.log("car %d ram %d: hit at %.1f m/s (your car %.1f m from its centre)", BE.n, t.ram, T.carSpeed(), d)
    end
    if (t.hitAt and now - t.hitAt > 0.4 and not t.shot) then
      t.shot = true
      T.log("SHOT be_hit%d_%d", BE.n, t.ram)
    end
    if (t.hitAt and now - t.hitAt > 2.5) or now - t.pt > 5 then
      if not t.hitAt then T.log("car %d ram %d: no hit", BE.n, t.ram) end
      if t.ram < 2 then
        t.phase, t.t, t.hitAt, t.shot = "hold", now, nil, nil
      else
        pcall(function() amb:ClearSpeedCap() end)
        BE.try = nil
      end
    end
  end
end

local function breakEject()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local c = H.modCfg
        c.bustTime, c.starEvery = 999, 1e9
        BE = { skip = {}, n = 0, hits = 0, wait = 0, want = tonumber(to():match("^(%d+)")) or 6 }
        bangerData()
      end },
    { from = 90, to = 1e9, each = function() beTick() end },
    { at = 60 * 280, done = true },
  }
end

-------------------------------------------------------------------------------
-- water_probe
-------------------------------------------------------------------------------
-- where the car went into the bay in -012554, -024148, -003610 (bend-side0)
local WATER_SPOTS = { v(-295.4, 1.0, -778.6), v(-308.3, 1.0, -780.6), v(-286.3, 1.0, -776.9) }
local WP

local function waterRoom(p)
  local room = Level:FindRoomId(p, -1)
  local info = room and room > 0 and Level:GetRoomInfo(room)
  local wet = info and (info.Flags & 4) ~= 0
  return room, wet, wet and Level:GetWaterLevel(room) or nil
end

local function dropCar(p)
  local sim = Player.Car.CarSim
  local r = sim.ResetPosition
  local keep = v(r.x, r.y, r.z)
  sim.ResetPosition = p
  Player.Car:Reset()
  sim.ResetPosition = keep
  Player.Car:GetICS():SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, p.x, p.y, p.z))
end

local RAY_DIRS = {}
for k = 0, 7 do local a = k * math.pi / 4; RAY_DIRS[#RAY_DIRS + 1] = v(math.cos(a), 0, math.sin(a)) end

local function wpRays()
  -- grid over the waterfront by path 301, 2.5 m apart, 4 points a frame
  for _ = 1, 4 do
    local g = WP.grid
    if g.x > -255 then g.x = -335; g.z = g.z + 2.5 end
    if g.z > -735 then
      WP.done = true
      T.log("RESULT ok water_probe %s: %d points, %d rays", WP.mode, WP.points, WP.rays)
      T.quit()
      return
    end
    local c = v(g.x, 2.0, g.z)
    g.x = g.x + 2.5
    WP.points = WP.points + 1
    T.log("RAYS %d at (%.1f, %.1f)", WP.points, c.x, c.z)
    if WP.mode == "long" then
      -- the free camera's probe (camAICS::SetMatrix / MakeActive): y 1500 down to -5
      PHYS:Collide(v(c.x, 1500, c.z), v(c.x, -5, c.z))
      WP.rays = WP.rays + 1
      return
    end
    local hit = PHYS:Collide(c + v(0, 3, 0), c - v(0, 4, 0))
    local gy = hit and hit.Point.y or (c.y - 0.5)
    WP.rays = WP.rays + 1
    for _, h in ipairs({ 0.08, 0.7 }) do
      for _, d in ipairs(RAY_DIRS) do
        local from = v(c.x, gy + h, c.z)
        PHYS:Collide(from, from + d * 9)
        WP.rays = WP.rays + 1
      end
    end
  end
end

-- push / near: the cop_yield _at301 prelude (your car on path 301's pavement
-- with a cop chasing) where the cop shoved the car into the bay
local KERB = v(-283.7, 0.4, -749.8)
local function pavement301()
  local path = AIMAP:Path(301)
  local k = math.floor(path.NumVerts / 2)
  local c, c2 = path:GetCenterVertex(k), path:GetCenterVertex(k + 1)
  local w = path:GetSidewalkVertex(k, 0, 0)
  local f = v(c2.x - c.x, 0, c2.z - c.z)
  local l = math.max(math.sqrt(f.x * f.x + f.z * f.z), 1e-3)
  return w, f * (1 / l)
end
local function placeAt(car, pos, f)
  local g = groundAt(pos)
  local p = v(pos.x, (g or pos.y) + 0.5, pos.z)
  local ics = car:GetICS()
  ics:SetMatrix(carMatrix(p, f))
  ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
  pcall(function()
    local r = Level:FindRoomId(p, car.Instance.CurrentRoom or 0)
    if r and r > 0 then Level:MoveToRoom(car.Instance, r) end
  end)
end
local function copsNear(c)
  local out = {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local p = cop.Car:GetICS():GetPosition()
      if p:Dist(c) < 80 then out[#out + 1] = string.format("#%d %.0f m y %.1f %s", i, p:Dist(c), p.y, cop.InPursuit and "pursuit" or "-") end
    end
  end
  return #out > 0 and table.concat(out, "; ") or "none within 80 m"
end
local function nearestCop(c)
  local best
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit and not cop.IsDamagedOut then
      local d = cop.Car:GetICS():GetPosition():Dist(c)
      if not best or d < best.d then best = { i = i, cop = cop, d = d } end
    end
  end
  return best
end

local function wpPush(now)
  local c = T.carPos()
  if WP.phase == "drop" then
    if WP.n >= WP.want or now > WP.tEnd then
      WP.done = true
      T.log("RESULT ok water_probe %s: %d times into the bay by path 301 (%d placed), %d game resets, the game still running", WP.mode, WP.wet, WP.n, WP.resets)
      T.quit()
      return
    end
    if api().getWanted() < 1 then api().raiseWanted("test") end
    WP.n = WP.n + 1
    local w, f = pavement301()
    if WP.mode == "near" then
      -- the car straight into the water, a chasing cop at the kerb above it
      local best = nearestCop(c)
      local p = WATER_SPOTS[(WP.n - 1) % #WATER_SPOTS + 1]
      if best then placeAt(best.cop.Car, KERB, v(-0.6, 0, -0.8)) end
      dropCar(p)
      T.log("near %d: car into the bay at %s, cop %s at the kerb", WP.n, T.vecStr(p), best and ("#" .. best.i) or "none")
      WP.phase, WP.t, WP.wetAt, WP.last = "wet", now, nil, T.carPos()
    else
      placeAt(Player.Car, w, f)
      if WP.mode == "shove" then
        -- shoved off the pavement into the bay, as the cop did (sideways, 15 m/s)
        local d = WATER_SPOTS[(WP.n - 1) % #WATER_SPOTS + 1] - w
        d = v(d.x, 0, d.z) * (1 / math.sqrt(d.x * d.x + d.z * d.z))
        Player.Car:GetICS().Velocity = d * 15
      end
      T.log("%s %d: car on the pavement of path 301 at %s; cops: %s", WP.mode, WP.n, T.vecStr(w), copsNear(w))
      WP.phase, WP.t, WP.wetAt, WP.last = "wait", now, nil, T.carPos()
    end
    WP.shot = nil
    return
  end
  if WP.phase == "wait" then
    if c.y < -0.8 then
      T.log("%s %d: the car went into the water at %s after %.1f s; cops: %s", WP.mode, WP.n, T.vecStr(c), now - WP.t, copsNear(c))
      WP.phase, WP.t, WP.last = "wet", now, c
    elseif now - WP.t > (WP.mode == "shove" and 6 or 60) then
      T.log("%s %d: still dry after %d s (car at %s; cops: %s)", WP.mode, WP.n, WP.mode == "shove" and 6 or 60, T.vecStr(c), copsNear(c))
      WP.phase = "drop"
    end
    return
  end
  if WP.phase == "wet" then
    if not WP.wetAt then WP.wetAt = now; WP.wet = WP.wet + 1 end
    if now - WP.t > 1.5 and not WP.shot then WP.shot = true; T.log("SHOT wp_%s%d", WP.mode, WP.n) end
    if math.floor((now - WP.t) * 2) ~= math.floor((now - WP.t - 1 / 30) * 2) then
      T.log("  %s %d +%.1f s: car %s; cops: %s", WP.mode, WP.n, now - WP.t, T.vecStr(c), copsNear(c))
    end
    if WP.last and c:Dist(WP.last) > 12 then
      WP.resets = WP.resets + 1
      T.log("%s %d: the game reset the car after %.1f s, to %s", WP.mode, WP.n, now - WP.t, T.vecStr(c))
      WP.phase = "drop"
      return
    end
    WP.last = c
    if now - WP.t > 12 then WP.phase = "drop" end
  end
end

local function wpTick()
  if not WP or WP.done then return end
  if WP.mode == "rays" or WP.mode == "long" then wpRays(); return end
  local now = os.clock()
  if now < WP.at then return end
  if WP.mode == "push" or WP.mode == "shove" or WP.mode == "near" then wpPush(now); return end
  if WP.phase == "drop" then
    if WP.n >= #WATER_SPOTS * 3 then
      WP.done = true
      T.log("RESULT ok water_probe %s: %d drops into the bay by path 301, %d game resets, the game still running", WP.mode, WP.n, WP.resets)
      T.quit()
      return
    end
    WP.n = WP.n + 1
    local p = WATER_SPOTS[(WP.n - 1) % #WATER_SPOTS + 1]
    local room, wet, lvl = waterRoom(p)
    T.log("drop %d into the bay at %s: room %s, HasWater %s, level %s; wanted %d", WP.n, T.vecStr(p), tostring(room), tostring(wet),
          tostring(lvl), api().getWanted())
    dropCar(p)
    WP.phase, WP.at, WP.t, WP.last = "sink", now, now, T.carPos()
  elseif WP.phase == "sink" then
    local c = T.carPos()
    if now - WP.t > 1.5 and not WP.shot then WP.shot = true; T.log("SHOT wp_water%d", WP.n) end
    if WP.last and c:Dist(WP.last) > 12 then
      WP.resets = WP.resets + 1
      T.log("drop %d: the game reset the car after %.1f s, to %s", WP.n, now - WP.t, T.vecStr(c))
      WP.phase, WP.at, WP.shot = "drop", now + 3, nil
      return
    end
    WP.last = c
    if now - WP.t > 15 then
      T.log("drop %d: no reset within 15 s (car at %s)", WP.n, T.vecStr(c))
      WP.phase, WP.at, WP.shot = "drop", now + 1, nil
    end
  end
end

local function waterProbe()
  local sc = {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local mode = to() ~= "" and to() or "drop"
        WP = { mode = mode, phase = "drop", at = os.clock() + (mode == "shove" and 25 or 2), n = 0, resets = 0, points = 0, rays = 0, grid = { x = -335, z = -795 },
               wet = 0, want = 12, tEnd = os.clock() + 250 }
        local c = H.modCfg
        c.bustTime, c.copStallTime, c.carSight, c.copsBrake, c.copsBlock = 999, 999, false, false, false
        if mode:find("cops") or mode == "push" or mode == "shove" or mode == "near" then c.starEvery = 1e9 end
        T.log("water_probe: mode '%s'", mode)
      end },
    { at = 60, run = function(T)
        if WP.mode:find("cops") or WP.mode == "push" or WP.mode == "shove" or WP.mode == "near" then api().raiseWanted("test"); T.log("1 star: wanted %d", api().getWanted()) end
      end },
    { from = 90, to = 1e9, each = function() wpTick() end },
    { at = 60 * 280, done = true },
  }
  return sc
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.break_eject = breakEject()
  scenarios.water_probe = waterProbe()
end

return F
