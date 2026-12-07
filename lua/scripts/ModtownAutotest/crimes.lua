-- Modtown Madness 2 autotest: crime verdicts (crime-verdicts branch).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   ped_hit_cop [to=old]
--       a cop runs a pedestrian over next to your moving car: no crime.
--       A walking ped is picked with clear ground along its path and to one
--       side; your car is put 6 m to that side, a little behind, and driven
--       on with the real UP key; 0.3 s later the nearest cop (not chasing:
--       the test moves it, 0 stars) is put 20 m behind the ped on its path
--       and moved along it at 14 m/s (its matrix and velocity set every
--       frame from the test's node, after the mod), through the ped. Tried
--       with up to 6 peds until one is hit while your car is within
--       pedHitReach (10 m) and you're driving. FAILs if that hit made a
--       ped_hit crime (or none was hit near you). to=old (pedHitRule =
--       "radius", the rule before 2026-12-07: any ped hit within 10 m of
--       your car's centre) is the control: must FAIL. Shots phc_before,
--       phc_hit, phc_after (from above).
--   ped_hit_car [to=nokeys]
--       you run a pedestrian over: a ped_hit crime. Your car is put 12 m
--       behind a walking ped on its path, facing it, with real UP held and
--       a running start (velocity 11 m/s set once); up to 6 peds. FAILs
--       unless a ped was hit by your car and a ped_hit crime came of it.
--       to=nokeys (no UP: not driving, as when the cops shove you into
--       someone) is the control: must FAIL. Shots phk_before, phk_hit.
--   traffic_hit [to=slow|pushed]
--       you drive (real UP) into a traffic car the test holds still
--       (SetSpeedCap(0)) from 30 m behind it: a traffic_hit crime (8 m/s+
--       towards it). FAILs unless that car (not another) was hit and it counted. Controls (must FAIL): to=slow
--       starts 14 m back and keeps to ~6 m/s with UP (hits it under 8 m/s); to=pushed gives the car
--       14 m/s with no key held (not driving). Shots th_before, th_hit.
--
-- Verdicts count crimes committed (crimeStats().byKind), seen or not: who
-- saw it is crime()'s witness rule, tested by stars_unseen.

local F = {}
local T, H

local function api() return H.onfootApi() end
local function cfg() return H.modCfg end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

-- a car's matrix at pos facing fwd (flat unit; cars face -Z)
local function carMatrix(pos, f)
  return Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, pos.x, pos.y, pos.z)
end

local function groundAt(p)
  local hit = PHYS:Collide(v(p.x, p.y + 4, p.z), v(p.x, p.y - 6, p.z))
  return hit and hit.Point.y or nil
end

local function clear(a, b)
  return PHYS:Collide(a, b) == nil
end

local function crimeCount(kind)
  local k = api().crimeStats().byKind[kind]
  return k and k.committed or 0, k and k.seen or 0
end

-- walking peds (State 0, sequence WALK) within `r` m of `here`, nearest first
local function walkingPeds(here, r, used)
  local out = {}
  for i = 0, AIMAP.NumPedestrians - 1 do
    local ped = AIMAP:Pedestrian(i)
    if ped and not used[i] and ped.State == 0 then
      local okA, seq = pcall(function() return ped.Instance.AnimationInstance.State end)
      local p = ped.Position
      local d = flat(p, here)
      if d < r and (not okA or seq == 3) then out[#out + 1] = { i = i, ped = ped, d = d } end
    end
  end
  table.sort(out, function(a, b) return a.d < b.d end)
  return out
end

local function pedFwd(ped)
  local h = ped.Heading
  return v(math.sin(h), 0, math.cos(h))
end

local function nearestCop(p)
  local best, bd = nil, math.huge
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and not cop.IsDamagedOut and not cop.InPursuit then
      local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(p)
      if d < bd then best, bd = { i = i, cop = cop }, d end
    end
  end
  return best, bd
end

local function filmFrom(p, f, side)
  -- above and off to the far side, looking at the spot
  -- (high: lower down a roof was in the way)
  local cam = p + side * -6 + v(0, 30, 0) - f * 6
  H.aimFreecam(cam, p + v(0, 0.5, 0))
end

local function nearCam() pcall(function() Player.CamView:SetCam(Player.NearCam) end) end

-------------------------------------------------------------------------------
-- ped_hit_cop
-------------------------------------------------------------------------------
local pc
-- a ped with room: its path clear 22 m back and 10 m on (for the cop), and
-- 9 m clear to one side with a clear lane there (for your car)
local function pcSetup(p, f)
  local up = v(0, 1.0, 0)
  if not clear(p - f * 22 + up, p + f * 10 + up) then return nil, "path" end
  local left = v(f.z, 0, -f.x)
  for _, s in ipairs({ left, left * -1 }) do
    local c = p + s * 6
    if clear(p + up, p + s * 9 + up) and clear(c - f * 12 + up, c + f * 6 + up) then
      local gy = groundAt(c - f * 8)
      local cy = groundAt(p - f * 20)
      if gy and cy and math.abs(gy - p.y) < 1.5 and math.abs(cy - p.y) < 1.5 then
        return { side = s, carPos = v(c.x - f.x * 8, gy + 0.6, c.z - f.z * 8), copPos = v(p.x - f.x * 20, cy + 0.6, p.z - f.z * 20) }
      end
    end
  end
  return nil, "side"
end

local function pcTry(T)
  local here = T.carPos()
  local cands = walkingPeds(here, 140, pc.used)
  for _, c in ipairs(cands) do
    pc.used[c.i] = true
    local p, f = c.ped.Position, pedFwd(c.ped)
    local s, why = pcSetup(p, f)
    if s then
      local cop, cd = nearestCop(p)
      if not cop then T.log("no free cop"); return false end
      pc.try = { n = (pc.try and pc.try.n or 0) + 1, i = c.i, ped = c.ped, p0 = p, f = f, side = s.side, cop = cop,
                 copPos = s.copPos, t = os.clock(), state = c.ped.State, phase = "drive" }
      local m = carMatrix(s.carPos, f)
      Player.Car:GetICS():SetMatrix(m)
      Player.Car:GetICS().Velocity = v(0, 0, 0)
      T.log("try %d: ped #%d at %s heading (%.2f, %.2f), %.0f m from the car; your car 6 m to its %s, 8 m back; cop #%d (%.0f m off) runs it over",
            pc.try.n, c.i, T.vecStr(p), f.x, f.z, c.d, s.side.x * f.z - s.side.z * f.x > 0 and "left" or "right", cop.i, cd)
      T.log("KEYS down UP")
      return true
    end
  end
  return false
end

local function pcNode(T)
  local t = pc and pc.try
  if not t or not t.copT then return end
  local age = os.clock() - t.copT
  if age > 3.0 then return end
  local speed = 14
  local pos = t.copPos + t.f * (speed * age)
  local ics = t.cop.cop.Car:GetICS()
  ics:SetMatrix(carMatrix(pos, t.f))
  ics.Velocity = t.f * speed
end

local function pcTick(T, frame)
  if not pc or pc.done then return end
  local now = os.clock()
  local t = pc.try
  local a = api()
  if not t then
    if not pcTry(T) then
      pc.wait = (pc.wait or 0) + 1
      if pc.wait > 600 then
        pc.done = true
        T.log("RESULT FAIL ped_hit_cop: no ped with room found (%d looked at)", (function() local n = 0 for _ in pairs(pc.used) do n = n + 1 end return n end)())
        T.quit()
      end
    end
    return
  end
  local age = now - t.t
  filmFrom(t.p0, t.f, t.side)
  if age > 0.15 and not t.shot0 then t.shot0 = true; T.log("SHOT phc_before") end
  if age >= 0.3 and not t.copT then
    t.copT = now
    T.log("cop #%d moved 20 m behind the ped; your car %.1f m/s", t.cop.i, T.carSpeed())
  end
  -- the ped's state: a hit
  local st = t.ped.State
  if st == 3 and t.state ~= 3 and not t.hit then
    local _, watch = a.crimeStats()
    local here = T.carPos()
    local copP = t.cop.cop.Car.Instance:GetMatrix():GetRow(3)
    t.hit = { at = now, carD = flat(t.ped.Position, here), copD = flat(t.ped.Position, copP), speed = T.carSpeed(),
              driven = watch.drove ~= nil and now - watch.drove <= cfg().crimeDrivenWithin }
    T.log("ped #%d HIT (AI state 3) %.2f s in: your car %.1f m off doing %.1f m/s (driving %s), cop #%d %.1f m off",
          t.i, now - t.copT, t.hit.carD, t.hit.speed, tostring(t.hit.driven), t.cop.i, t.hit.copD)
    T.log("SHOT phc_hit")
  end
  t.state = st
  if t.hit and now - t.hit.at > 1.0 and not t.shot2 then t.shot2 = true; T.log("SHOT phc_after") end
  if age > 3.6 or (t.hit and now - t.hit.at > 1.5) then
    T.log("KEYS up UP")
    nearCam()
    local _, watch = a.crimeStats()
    local lp = watch.lastPedHit
    local n = crimeCount("ped_hit")
    T.log("try %d done: ped hit %s; ped_hit crimes %d; mod's last ped hit: %s", t.n, tostring(t.hit ~= nil), n,
          lp and string.format("#%d mine %s counted %s (your body %.1f m, nearest other %s %.1f m, centre %.1f m, %.1f m/s, driven %s)",
          lp.i, tostring(lp.mine), tostring(lp.counted), math.min(lp.ours, 99), tostring(lp.other), math.min(lp.otherD, 99),
          lp.centre, lp.speed, tostring(lp.driven)) or "none")
    -- hits near you by another car (the mod's own record of each hit: the
    -- car body nearest the ped), while you drove fast enough to count
    local near = nil
    for _, r in ipairs(watch.pedHitList or {}) do
      if r.at >= t.t and r.centre <= cfg().pedHitReach and r.driven and r.speed >= cfg().pedHitMinSpeed
         and r.otherD < r.ours and (not near or r.centre < near.centre) then near = r end
    end
    if near or n > 0 then
      pc.done = true
      local hits = watch.pedHits
      local r = near or lp
      T.log("RESULT %sped_hit_cop: ped #%d hit %.1f m from your car's centre (your body %.1f m off, %s's %.1f m; you driving at %.1f m/s); the cop moved through ped #%d: %s; ped_hit crimes %d, stars %d; mod: peds hit by you %d, by other cars %d (rule %s)",
            n == 0 and near and "" or "FAIL ", r and r.i or -1, r and r.centre or -1, r and math.min(r.ours, 99) or -1,
            r and tostring(r.other) or "-", r and math.min(r.otherD, 99) or -1, r and r.speed or -1, t.i,
            t.hit and string.format("hit, cop %.1f m from it", t.hit.copD) or "not hit", n, a.getWanted(), hits.ours, hits.others,
            tostring(cfg().pedHitRule))
      T.quit()
      return
    end    if t.n >= 12 then
      pc.done = true
      T.log("RESULT FAIL ped_hit_cop: no ped hit next to your moving car in %d tries", t.n)
      T.quit()
      return
    end
    pc.try = nil
  end
end

local function pedHitCop()
  return {
    node = true,
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local c = cfg()
        c.pedDodge, c.bustTime, c.starEvery = false, 999, 1e9
        if to() == "old" then c.pedHitRule = "radius"; T.log("pedHitRule radius (control: the old rule)") end
        pc = { used = {} }
        T.nodeTick = function(T) pcNode(T) end
      end },
    { from = 120, to = 1e9, each = function(T, frame) pcTick(T, frame) end },
    { at = 9000, done = true },
  }
end

-------------------------------------------------------------------------------
-- ped_hit_car
-------------------------------------------------------------------------------
local pk
local function pkTry(T)
  local here = T.carPos()
  for _, c in ipairs(walkingPeds(here, 140, pk.used)) do
    pk.used[c.i] = true
    local p, f = c.ped.Position, pedFwd(c.ped)
    local up = v(0, 1.0, 0)
    local start = p - f * 12
    local gy = groundAt(start)
    if gy and math.abs(gy - p.y) < 1.5 and clear(start - f * 3 + up, p + f * 4 + up) then
      pk.n = (pk.n or 0) + 1
      pk.try = { n = pk.n, i = c.i, ped = c.ped, p0 = p, f = f, start = v(start.x, gy + 0.6, start.z),
                 t = os.clock(), state = c.ped.State, side = v(f.z, 0, -f.x) }
      if not pk.nokeys then T.log("KEYS down UP") end
      T.log("try %d: ped #%d at %s, your car 12 m behind it on its path", pk.try.n, c.i, T.vecStr(p))
      return true
    end
  end
  return false
end

local function pkTick(T, frame)
  if not pk or pk.done then return end
  local now = os.clock()
  local t = pk.try
  local a = api()
  if not t then
    if not pkTry(T) then
      pk.wait = (pk.wait or 0) + 1
      if pk.wait > 600 then pk.done = true; T.log("RESULT FAIL ped_hit_car: no ped with room found"); T.quit() end
    end
    return
  end
  local age = now - t.t
  filmFrom(t.p0, t.f, t.side)
  -- the running start once UP is down (keys arrive ~0.3 s late)
  if age >= 0.4 and not t.placed then
    t.placed = now
    local ics = Player.Car:GetICS()
    ics:SetMatrix(carMatrix(t.start, t.f))
    ics.Velocity = t.f * 11
    T.log("car placed 12 m behind ped #%d at 11 m/s", t.i)
  end
  if t.placed and now - t.placed > 0.1 and not t.shot0 then t.shot0 = true; T.log("SHOT phk_before") end
  local st = t.ped.State
  if st == 3 and t.state ~= 3 and not t.hit then
    t.hit = { at = now, carD = flat(t.ped.Position, T.carPos()), speed = T.carSpeed() }
    T.log("ped #%d HIT (AI state 3): your car %.1f m off doing %.1f m/s", t.i, t.hit.carD, t.hit.speed)
    T.log("SHOT phk_hit")
  end
  t.state = st
  if age > 3.0 or (t.hit and now - t.hit.at > 1.2) then
    T.log("KEYS up UP")
    nearCam()
    local _, watch = a.crimeStats()
    local lp = watch.lastPedHit
    local n, seen = crimeCount("ped_hit")
    T.log("try %d done: ped hit %s; ped_hit crimes %d; mod's last ped hit: %s", t.n, tostring(t.hit ~= nil), n,
          lp and string.format("#%d mine %s counted %s (your body %.1f m, nearest other %s %.1f m, %.1f m/s, driven %s)",
          lp.i, tostring(lp.mine), tostring(lp.counted), math.min(lp.ours, 99), tostring(lp.other), math.min(lp.otherD, 99),
          lp.speed, tostring(lp.driven)) or "none")
    -- a ped hit by your car in this run (the mod's record; maybe not the one
    -- aimed at, and maybe from an earlier try: the mod waits up to pedHitWait
    -- for a car to reach a ped, so the crime can land after that try ended)
    local mine = nil
    for _, r in ipairs(watch.pedHitList or {}) do
      if r.at >= pk.t0 and r.mine then mine = r end
    end
    if t.hit or mine or n > 0 then
      pk.done = true
      local hits = watch.pedHits
      local ok = n > 0 and (t.hit ~= nil or mine ~= nil)
      if mine and not t.hit then
        T.log("ped #%d (not the one aimed at) hit by your car: body %.1f m off at %.1f m/s, counted %s", mine.i,
              math.min(mine.ours, 99), mine.speed, tostring(mine.counted))
        t.i = mine.i
        t.hit = { speed = mine.speed }
      end
      T.log("RESULT %sped_hit_car: ped #%d hit by your car at %.1f m/s: ped_hit crimes %d (seen %d), stars %d; mod: peds hit by you %d (counted), by other cars %d, yours but not driving %d, too slow %d",
            ok and "" or "FAIL ", t.i, t.hit and t.hit.speed or -1, n, seen, a.getWanted(), hits.ours, hits.others,
            hits.notDriven, hits.slow)
      T.quit()
      return
    end
    if t.n >= 12 then
      pk.done = true
      T.log("RESULT FAIL ped_hit_car: no ped hit in %d tries", t.n)
      T.quit()
      return
    end
    pk.try = nil
  end
end

local function pedHitCar()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local c = cfg()
        c.pedDodge, c.bustTime, c.starEvery = false, 999, 1e9
        pk = { used = {}, nokeys = to() == "nokeys", t0 = os.clock() }
        if pk.nokeys then T.log("no keys (control: not driving)") end
      end },
    { from = 120, to = 1e9, each = function(T, frame) pkTick(T, frame) end },
    { at = 9000, done = true },
  }
end

-------------------------------------------------------------------------------
-- traffic_hit
-------------------------------------------------------------------------------
local th
local function thPick(T)
  local here = T.carPos()
  local best = nil
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb.Instance.Flags ~= 0 and not th.skip[i] then
      local m = amb:GetMatrix()
      local p = m:GetRow(3)
      local d = flat(p, here)
      local back = m:GetRow(2)  -- cars face -Z: row 2 points backwards
      local b = v(back.x, 0, back.z)
      local bl = math.sqrt(b.x * b.x + b.z * b.z)
      b = b * (1 / bl)
      local up = v(0, 1.0, 0)
      local start = p + b * th.back
      local gy = groundAt(start)
      if d < 200 and gy and math.abs(gy - p.y) < 1.5 and clear(p + b * 3 + up, start + b * 3 + up) then
        if best == nil or d < best.d then best = { i = i, amb = amb, d = d, b = b, start = v(start.x, gy + 0.6, start.z) } end
      end
    end
  end
  return best
end

local function thTick(T, frame)
  if not th or th.done then return end
  local now = os.clock()
  local a = api()
  local t = th.try
  if not t then
    local pick = thPick(T)
    if not pick then
      th.wait = (th.wait or 0) + 1
      if th.wait > 900 then th.done = true; T.log("RESULT FAIL traffic_hit: no traffic car with room"); T.quit() end
      return
    end
    th.skip[pick.i] = true
    th.try = { n = (th.n or 0) + 1, pick = pick, t = now, phase = "hold" }
    th.n = th.try.n
    T.log("try %d: traffic #%d '%s' %.0f m off: held, your car %.0f m behind it", th.n, pick.i,
          tostring(pick.amb.Instance:GetName()), pick.d, th.back)
    return
  end
  local amb = t.pick.amb
  pcall(function() amb:SetSpeedCap(0) end)
  local p = amb:GetMatrix():GetRow(3)
  local fwd = t.pick.b * -1
  if t.phase == "hold" then
    if math.abs(amb.Speed) < 0.3 and now - t.t > 0.5 then
      -- (it may have moved while braking: place the car behind where it stopped)
      local start = p + t.pick.b * th.back
      local gy = groundAt(start) or p.y
      local ics = Player.Car:GetICS()
      ics:SetMatrix(carMatrix(v(start.x, gy + 0.6, start.z), fwd))
      ics.Velocity = v(0, 0, 0)
      t.phase, t.pt = "settle", now
      t.dmg0 = Player.Car.CarDamage.DamageAmount
      t.n0, t.s0 = crimeCount("traffic_hit")
    elseif now - t.t > 8 then
      T.log("traffic #%d didn't stop (speed %.1f, AI state %s)", t.pick.i, amb.Speed, tostring(amb.State))
      th.try = nil
    end
    return
  end
  H.aimFreecam(p + t.pick.b * (th.back * 0.5) + v(0, 9, 0) + v(fwd.z, 0, -fwd.x) * 12, p)
  if t.phase == "settle" and now - t.pt > 0.6 then
    T.log("SHOT th_before")
    t.phase, t.pt = "drive", now
    if th.mode == "pushed" then
      Player.Car:GetICS().Velocity = fwd * 14
      T.log("car given 14 m/s, no keys (control: not driving)")
    else
      T.log("KEYS down UP")
    end
  elseif t.phase == "drive" then
    local _, watch = a.crimeStats()
    local lc = watch.lastCrash
    -- slow: keep it at about 5 m/s with UP (still driving)
    if th.mode == "slow" then
      local s = T.carSpeed()
      if s > 6.5 and t.up ~= false then t.up = false; T.log("KEYS up UP")
      elseif s < 5.5 and t.up == false then t.up = true; T.log("KEYS down UP") end
    end
    local hit = lc and lc.at >= t.pt and lc.kind == "traffic" and lc.i == t.pick.i
    if lc and lc.at >= t.pt and not hit and not t.otherLogged then
      t.otherLogged = true
      T.log("crash into %s #%d (not the held car) at %.1f m/s: this try doesn't count", lc.kind, lc.i, lc.mine)
      T.log("KEYS release")
      pcall(function() amb:ClearSpeedCap() end)
      if th.n < 5 then th.try = nil; return end
    end
    -- pushed: shoved along (velocity set each frame) until it's close
    if th.mode == "pushed" and flat(T.carPos(), p) > 9 then Player.Car:GetICS().Velocity = fwd * 14 end
    if hit and not t.hitAt then
      t.hitAt = now
      T.log("crash %.2f s in: into %s #%d at %.1f m/s (closing %.1f), jolt %.1f, damage +%.0f", now - t.pt, lc.kind, lc.i,
            lc.mine, lc.closing, lc.jolt, lc.damage)
      T.log("SHOT th_hit")
    end
    -- the test's own contact check (the mod sees no crash while you don't drive)
    local vel = Player.Car:GetICS().Velocity
    if t.vel then
      local j = math.sqrt((vel.x - t.vel.x) ^ 2 + (vel.y - t.vel.y) ^ 2 + (vel.z - t.vel.z) ^ 2)
      -- touching: our centre within its box grown by our half length / width
      local am = amb:GetMatrix()
      local d = T.carPos() - p
      local r0, r2 = am:GetRow(0), am:GetRow(2)
      local lx = math.abs(d.x * r0.x + d.z * r0.z)
      local lz = d.x * r2.x + d.z * r2.z
      local touching = lx < math.max(amb.LSideDistance, amb.RSideDistance) + 1.2
                       and lz < amb.BackBumperDistance + 2.6 and lz > -amb.FrontBumperDistance - 2.6
      if (j >= 1.5 and flat(T.carPos(), p) < 7 or touching) and not t.joltAt then
        t.joltAt = now
        T.log("contact with the held car %.2f s in: jolt %.1f m/s at %.1f m/s", now - t.pt, j, math.sqrt(t.vel.x ^ 2 + t.vel.z ^ 2))
        if not t.hitAt then T.log("SHOT th_hit") end
      end
    end
    t.vel = v(vel.x, vel.y, vel.z)
    local dmg = Player.Car.CarDamage.DamageAmount - t.dmg0
    if not t.hitAt and dmg > 1 and not t.dmgAt and flat(T.carPos(), p) < 7 then
      t.dmgAt = now
      T.log("damage +%.0f %.2f s in at %.1f m/s, %.1f m from the traffic car's centre (no crash seen by the mod)", dmg,
            now - t.pt, T.carSpeed(), flat(T.carPos(), p))
      T.log("SHOT th_hit")
    end
    if (t.hitAt and now - t.hitAt > 1.0) or (t.dmgAt and now - t.dmgAt > 1.0) or (t.joltAt and now - t.joltAt > 1.0) or now - t.pt > 10 then
      T.log("KEYS release")
      nearCam()
      pcall(function() amb:ClearSpeedCap() end)
      local n, seen = crimeCount("traffic_hit")
      n, seen = n - t.n0, seen - t.s0
      local touched = t.hitAt ~= nil or t.dmgAt ~= nil or t.joltAt ~= nil
      if not touched and th.n < 4 then
        T.log("try %d: never touched it; again", th.n)
        th.try = nil
        return
      end
      th.done = true
      local ok = n > 0 and touched
      T.log("RESULT %straffic_hit: drove into traffic #%d (%s): last crash %s; contact %s; traffic_hit crimes in this try %d (seen %d), damage +%.0f",
            ok and "" or "FAIL ", t.pick.i, th.mode == "" and "from 30 m, real UP" or th.mode .. string.format(" from %.0f m", th.back),
            lc and string.format("%s #%d at %.1f m/s towards it, jolt %.1f (%.2f away)", lc.kind, lc.i, lc.mine, lc.jolt,
            lc.push and -lc.push or 0) or "none", tostring(touched), n, seen, dmg)
      T.quit()
    end
  end
end

local function trafficHit()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local c = cfg()
        c.bustTime, c.starEvery = 999, 1e9
        th = { skip = {}, mode = to(), back = to() == "slow" and 14 or 30 }
        if th.mode ~= "" then T.log("traffic_hit control: %s", th.mode) end
      end },
    { from = 90, to = 1e9, each = function(T, frame) thTick(T, frame) end },
    { at = 9000, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.ped_hit_cop = pedHitCop()
  scenarios.ped_hit_car = pedHitCar()
  scenarios.traffic_hit = trafficHit()
end

return F
