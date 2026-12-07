-- Modtown Madness 2 autotest: wanted stars (wanted-stars branch).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   stars_climb [to=off]
--       crimes in view of a cop raise the stars 1 -> 2 -> 3: get out (E),
--       steal a traffic car that a cop can see (api.enterCar, the mod's own
--       steal path; the ped is put beside a car 15-60 m from a cop with a
--       clear line to it), then, in the stolen car, ram a chasing cop that
--       has stopped in front of the car (real UP) or behind it (real DOWN),
--       back off, and ram again. Busts and the long-chase star are held
--       off. Shots stars_1 / stars_2 / stars_3 (the HUD's "WANTED" line).
--       FAILs unless it reached 3 stars, every star coming with a crime
--       that a cop saw (or a serious one). to=off: the old wanted level
--       (wantedStars = false; only stealing counts), the control: must FAIL.
--   stars_unseen [to=seen|nowitness]
--       steal a traffic car (api.enterCar) 100 m+ from every cop: the crime
--       is logged, nobody saw it, no stars. FAILs if there are stars 3 s
--       later. Controls (must FAIL): to=seen steals a car a cop can see;
--       to=nowitness turns crimeNeedsWitness off.
--   stars_escape [to=flat]
--       how long it takes to lose them at 1 star and at 3 stars, driving to
--       and fro (real UP / DOWN, 1.5 s each: on the move, not "still") with
--       the escape distance set to 0 and no cop chasing at all (alert and
--       dispatch range 0, stock pursuits cancelled every frame: with cops,
--       4 of them boxed the car in at 3 stars and it stopped moving). So it measures the per-star escape timer in the
--       running loop, not how hard escaping is. FAILs unless 3 stars took at least 3 s
--       longer than 1 star (the config: 10 s vs 15 s). to=flat (escapeScale
--       all 1) is the control: must FAIL.
--   stars_cops [to=nobackup]
--       sit still in the car 30 s at 1 star, then 30 s at 5 stars (busts
--       held off): cops chasing at once (most seen, counted every second),
--       backup cops (past MaximumCopsLimit), how close they came, the car
--       shoved and damage (at 4-5 stars cops ram). FAILs unless 5 stars had
--       more cops chasing than 1 star, more than MaximumCopsLimit, and a
--       backup cop came within 60 m. to=nobackup (copBackup off) is the
--       control: must FAIL. Shots cops_1 / cops_5 (from above).

local F = {}
local T, H

local function api() return H.onfootApi() end
local function cfg() return H.modCfg end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local function hookLimit()
  local ok, n = pcall(function() return HookConfig.Get("MaximumCopsLimit") end)
  n = ok and tonumber(n) or 3
  if n == nil or n <= 0 then return 99 end
  return n
end

local function copPos(cop) return cop.Car.Instance:GetMatrix():GetRow(3) end

-- the cops chasing: list of { i, cop, d (to here), v, backup }
local function chasers(here)
  local out = {}
  local info = api().wantedInfo()
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then
      out[#out + 1] = { i = i, cop = cop, d = copPos(cop):Dist(here), v = T.carSpeed(cop.Car),
                        backup = info.backupOf[i] ~= nil }
    end
  end
  return out
end

local function wantedLine(label)
  local info = api().wantedInfo()
  local cs = api().crimeStats()
  T.log("%s: stars %d heat %.0f hud '%s' | cops %d range %.0f ram %s escape %.1f s / %.0f m bust %.2f s | crimes %d seen %d unseen %d",
        label, info.stars, info.heat, tostring(info.hud), info.cops, info.alertRange, tostring(info.ram),
        info.escapeTime, info.escapeDistance, info.bustTime, cs.committed, cs.seen, cs.unseen)
end

-- A traffic car to steal: `seen` = one a cop can see (15-60 m, clear line),
-- else one 100 m+ from every cop. Returns { amb, i, cop, d } or nil.
local function pickCar(seen, skip)
  local cops = {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and not cop.IsDamagedOut then cops[#cops + 1] = { i = i, p = copPos(cop) } end
  end
  local best = nil
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb.Instance.Flags ~= 0 and not (skip and skip[i]) then
      local p = amb:GetMatrix():GetRow(3)
      local nearest, nc = math.huge, nil
      for _, c in ipairs(cops) do
        local d = c.p:Dist(p)
        if d < nearest then nearest, nc = d, c end
      end
      if seen then
        if nearest >= 15 and nearest <= 75 and amb.Speed < 15 then
          local eye = v(nc.p.x, nc.p.y + 1.3, nc.p.z)
          local head = v(p.x, p.y + 1.4, p.z)
          if api().copsight.lineClear(eye, head) and (best == nil or nearest < best.d) then
            best = { amb = amb, i = i, cop = nc.i, d = nearest }
          end
        end
      elseif nearest >= 100 and (best == nil or nearest > best.d) then
        best = { amb = amb, i = i, cop = nc and nc.i or -1, d = nearest }
      end
    end
  end
  return best
end

-- Traffic only drives around the player's car, and in London no cop is
-- near the open road: then put the car on the road 30 m behind the nearest
-- cop (its own heading), so traffic and a cop are about together.
local function nearACop(T)
  local here, best = T.carPos(), nil
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and not cop.IsDamagedOut then
      local d = copPos(cop):Dist(here)
      if best == nil or d < best.d then best = { i = i, cop = cop, d = d } end
    end
  end
  if not best or best.d < 120 then
    T.log("nearest cop %s m off: car stays", best and string.format("%.0f", best.d) or "-")
    return
  end
  local m = best.cop.Car.Instance:GetMatrix()
  local back = m:GetRow(2)  -- cars face -Z: row 2 points backwards
  local p = m:GetRow(3) + v(back.x, 0, back.z) * 30
  Player.Car:GetICS():SetMatrix(Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22,
                                         p.x, p.y + 0.5, p.z))
  T.log("car moved 30 m behind cop #%d (it was %.0f m off), at %s", best.i, best.d, T.vecStr(p))
end

local function steal(pick)
  local m = pick.amb:GetMatrix()
  api().placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
  local ok = api().enterCar()
  T.log("steal traffic #%d '%s' (nearest cop #%d %.0f m off): %s", pick.i, tostring(pick.amb.Instance:GetName()),
        pick.cop, pick.d, tostring(ok))
  return ok and not api().isOnFoot()
end

-------------------------------------------------------------------------------
-- stars_climb
-------------------------------------------------------------------------------
local sc
local function climbCops()
  local m = Player.Car.Instance:GetMatrix()
  local f = m:GetRow(2)
  local fl = math.sqrt(f.x * f.x + f.z * f.z)
  local fwd = v(-f.x / fl, 0, -f.z / fl)  -- cars face -Z
  local right = v(-fwd.z, 0, fwd.x)
  local pos = m:GetRow(3)
  local out = {}
  for _, c in ipairs(chasers(pos)) do
    local r = copPos(c.cop) - pos
    c.lz, c.lx = r.x * fwd.x + r.z * fwd.z, r.x * right.x + r.z * right.z
    out[#out + 1] = c
  end
  return out
end

local function climbTick(T, frame)
  if not sc or sc.done then return end
  local now = os.clock()
  local a = api()
  local stars = a.getWanted()
  local dt = now - (sc.lastClock or now)
  sc.lastClock = now
  -- star changes, and the crime that came with each
  if stars ~= sc.stars then
    local cs = a.crimeStats()
    local last = cs.last
    local cause = (last and now - last.at < 1.0 and last.seen) and last.kind or nil
    sc.steps[#sc.steps + 1] = { from = sc.stars, to = stars, cause = cause, t = now - sc.t0 }
    T.log("STARS %d -> %d at %.1f s, crime %s (%s)", sc.stars, stars, now - sc.t0, tostring(cause),
          last and string.format("%s seen %s by %s, cop #%s %.0f m", last.kind, tostring(last.seen), tostring(last.how),
          tostring(last.cop), last.d or -1) or "none")
    wantedLine("stars " .. stars)
    sc.stars = stars
    sc.shotAt = frame + 30
  end
  if sc.shotAt and frame == sc.shotAt then T.log("SHOT stars_%d", sc.stars); sc.shotAt = nil end
  if (frame - sc.f0) % 60 == 0 then
    local parts = {}
    for _, c in ipairs(climbCops()) do
      parts[#parts + 1] = string.format("#%d ahead %.1f right %.1f %.1fm/s%s", c.i, c.lz, c.lx, c.v, c.backup and " B" or "")
    end
    local wc = a.crimeStats()
    T.log("CLIMB +%.0fs phase %s stars %d heat %.0f car %.1fm/s | %s", now - sc.t0, sc.phase, stars, a.getHeat(),
          T.carSpeed(), #parts > 0 and table.concat(parts, " | ") or "none chasing")
  end
  if stars >= 3 or now - sc.t0 > 110 then
    sc.done = frame
    T.log("KEYS release")
    local seq, ok = {}, stars >= 3
    for _, s in ipairs(sc.steps) do
      seq[#seq + 1] = string.format("%d->%d (%s, %.1f s)", s.from, s.to, tostring(s.cause), s.t)
      if s.to > s.from and not s.cause then ok = false end
    end
    local cs = a.crimeStats()
    local kinds = {}
    for k, n in pairs(cs.byKind) do kinds[#kinds + 1] = string.format("%s %d/%d", k, n.seen, n.committed) end
    T.log("RESULT %sstars_climb: reached %d stars in %.1f s: %s; rams tried %d; crimes seen/committed: %s",
          ok and "" or "FAIL ", stars, now - sc.t0, #seq > 0 and table.concat(seq, ", ") or "no change",
          sc.tries, table.concat(kinds, ", "))
    return
  end
  -- the ram loop
  if sc.phase == "wait" then
    local pick = nil
    for _, c in ipairs(climbCops()) do
      local cone = math.max(2.5, math.abs(c.lz) * math.tan(math.rad(25)))
      if c.v < 1.5 and math.abs(c.lx) <= cone and math.abs(c.lz) >= 7 and math.abs(c.lz) <= 22 then
        if pick == nil or math.abs(c.lz) < math.abs(pick.lz) then pick = c end
      end
    end
    sc.readyFor = pick and (sc.readyFor + dt) or 0
    if pick and sc.readyFor >= 0.5 then
      sc.key = pick.lz > 0 and "UP" or "DOWN"
      sc.phase, sc.pt, sc.rams0 = "drive", now, (a.crimeStats().byKind.cop_ram or { seen = 0 }).seen
      sc.tries = sc.tries + 1
      T.log("ram %d: cop #%d %.1f m %s (%.1f to the side), KEYS %s", sc.tries, pick.i, math.abs(pick.lz),
            pick.lz > 0 and "ahead" or "behind", pick.lx, sc.key)
      T.log("KEYS down %s", sc.key)
    end
  elseif sc.phase == "drive" then
    local rams = (a.crimeStats().byKind.cop_ram or { seen = 0 }).seen
    local _, watch = a.crimeStats()
    if rams > sc.rams0 or now - sc.pt > 3.5 then
      T.log("KEYS up %s", sc.key)
      local lc = watch.lastCrash
      T.log("ram %d: %s after %.1f s; last crash %s", sc.tries, rams > sc.rams0 and "counted" or "no ram counted",
            now - sc.pt, lc and string.format("into %s #%d at %.1f m/s (closing %.1f), jolt %.1f, damage +%.0f, %.1f s ago",
            lc.kind, lc.i, lc.mine, lc.closing, lc.jolt, lc.damage, now - lc.at) or "none")
      sc.phase, sc.pt = "back", now
      sc.backKey = sc.key == "UP" and "DOWN" or "UP"
      T.log("KEYS down %s", sc.backKey)
    end
  elseif sc.phase == "back" then
    if now - sc.pt > 1.5 and sc.backKey then
      T.log("KEYS up %s", sc.backKey)
      sc.backKey = nil
    end
    if now - sc.pt > 3.5 then sc.phase, sc.readyFor = "wait", 0 end
  end
end

local function starsClimb()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local c = cfg()
        c.bustTime, c.starEvery = 999, 1e9  -- busts and the long-chase star held off
        if to() == "off" then c.wantedStars = false; T.log("wantedStars OFF (control: the old wanted level)") end
        nearACop(T)
        wantedLine("start")
      end },
    { at = 60, run = function(T) T.log("KEYS tap E") end },
    -- steal a car a cop can see (retried while there's none)
    { from = 110, to = 3700, each = function(T, frame)
        if sc then return end
        if frame % 15 ~= 5 then return end
        if not api().isOnFoot() then return end
        sc = sc or nil
        local skip = T.skipCars or {}
        T.skipCars = skip
        local pick = pickCar(true, skip)
        if not pick then
          if frame % 300 == 5 then T.log("no traffic car in view of a cop yet") end
          return
        end
        if steal(pick) then
          sc = { t0 = os.clock(), f0 = frame, stars = 0, steps = {}, phase = "wait", readyFor = 0, tries = 0 }
          climbTick(T, frame)
        else
          skip[pick.i] = true
        end
      end },
    { from = 111, to = 8000, each = function(T, frame)
        climbTick(T, frame)
        if sc and sc.done and frame == sc.done + 30 then T.log("SHOT stars_%d_end", api().getWanted()) end
        if sc and sc.done and frame >= sc.done + 90 then T.quit() end
      end },
    { at = 3700, run = function(T) if not sc then T.log("RESULT FAIL stars_climb: never found a car in view of a cop to steal") ; T.quit() end end },
    { at = 8000, done = true },
  }
end

-------------------------------------------------------------------------------
-- stars_unseen
-------------------------------------------------------------------------------
local su
local function starsUnseen()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local mode = to()
        if mode == "nowitness" then cfg().crimeNeedsWitness = false; T.log("crimeNeedsWitness OFF (control)") end
        su = { seen = mode == "seen", skip = {} }
        if su.seen then nearACop(T) end
        wantedLine("start")
      end },
    { at = 60, run = function(T) T.log("KEYS tap E") end },
    { from = 110, to = 1900, each = function(T, frame)
        if su.stolen or frame % 15 ~= 5 or not api().isOnFoot() then return end
        local pick = pickCar(su.seen, su.skip)
        if not pick then
          if frame % 300 == 5 then T.log("no traffic car %s yet", su.seen and "in view of a cop" or "100 m+ from every cop") end
          return
        end
        if steal(pick) then
          su.stolen, su.f = os.clock(), frame
          wantedLine("stolen")
        else
          su.skip[pick.i] = true
        end
      end },
    { from = 111, to = 2200, each = function(T, frame)
        if not su.stolen or su.done then return end
        if frame == su.f + 30 then T.log("SHOT stolen") end
        if os.clock() - su.stolen >= 3.0 then
          su.done = true
          local a = api()
          local cs = a.crimeStats()
          local last = cs.last
          wantedLine("3 s later")
          local ok = a.getWanted() == 0 and last ~= nil and last.kind == "car_steal" and not last.seen
          T.log("RESULT %sstars_unseen: %d stars 3 s after the steal; crime %s, seen %s (%s), cops within %.0f m: %s",
                ok and "" or "FAIL ", a.getWanted(), last and last.kind or "none", tostring(last and last.seen),
                tostring(last and last.how), cfg().crimeWitnessRange, tostring(last and last.copsNear))
          T.log("SHOT after")
          T.quit()
        end
      end },
    { at = 1900, run = function(T) if not su.stolen then T.log("RESULT FAIL stars_unseen: no car to steal found") ; T.quit() end end },
    { at = 2300, done = true },
  }
end

-------------------------------------------------------------------------------
-- stars_escape
-------------------------------------------------------------------------------
local se
local function escapeTick(T, frame)
  if not se or se.done then return end
  local a = api()
  local now = os.clock()
  local dt = now - (se.last or now)
  se.last = now
  -- no cop chases at all, not even the game's own (it chases a speeding
  -- player): then the escape time is the rule's timer alone
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop then
      cop.ChasePlayers = false
      if cop.InPursuit then cop:CancelPursuit(); se.cancelled = (se.cancelled or 0) + 1 end
    end
  end
  if se.phase == "drive" then
    -- time on the move (what the escape rule counts: over bustSpeed, keys held)
    if T.carSpeed() >= cfg().bustSpeed then se.moving = se.moving + dt end
    -- to and fro: 1.5 s UP, 1.5 s DOWN
    local k = math.floor((now - se.t) / 1.5) % 2 == 0 and "UP" or "DOWN"
    if k ~= se.key then
      if se.key then T.log("KEYS up %s", se.key) end
      T.log("KEYS down %s", k)
      se.key = k
    end
    if frame % 60 == 0 then
      local info = a.wantedInfo()
      T.log("ESCAPE %d stars +%.1f s calm %.1f / %.1f s car %.1f m/s", info.stars, now - se.t, info.calmFor, info.escapeTime, T.carSpeed())
    end
    if a.getWanted() == 0 then
      local took = now - se.t
      T.log("KEYS release")
      se.key = nil
      se.times[se.level] = took
      T.log("RESULT escape at %d star%s: lost them after %.1f s of driving, %.1f s of it on the move", se.level, se.level > 1 and "s" or "", took, se.moving)
      if se.level == 1 then
        se.phase, se.t = "cool", now
      else
        se.done = true
        local d = se.times[3] - se.times[1]
        local need = 3.0
        T.log("RESULT %sstars_escape: 1 star %.1f s, 3 stars %.1f s (%.1f s longer; need %.1f)",
              d >= need and "" or "FAIL ", se.times[1], se.times[3], d, need)
        T.log("SHOT lost_3")
        T.quit()
      end
    elseif now - se.t > 45 then
      T.log("KEYS release")
      T.log("RESULT FAIL stars_escape: still wanted after 45 s of driving at %d stars", se.level)
      se.done = true
      T.quit()
    end
  elseif se.phase == "cool" then
    if now - se.t > 6 then  -- past the cool-down (4 s here)
      for _ = 1, 3 do a.raiseWanted("test") end
      se.level, se.phase, se.t, se.moving = a.getWanted(), "drive", now, 0
      wantedLine("3 stars")
      T.log("SHOT wanted_3")
    end
  end
end
local function starsEscape()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local c = cfg()
        c.copCooldown, c.escapeDistance, c.bustTime = 4.0, 0, 999
        -- no cops at all (they boxed the car in at 3 stars and it stopped moving):
        -- this measures the per-star escape timer in the running loop
        c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
        if to() == "flat" then c.escapeScale = { 1, 1, 1, 1, 1 }; T.log("escapeScale flat (control)") end
      end },
    { at = 60, run = function(T)
        api().raiseWanted("test crime")
        wantedLine("1 star")
        se = { level = 1, phase = "drive", t = os.clock(), times = {}, moving = 0 }
        T.log("SHOT wanted_1")
      end },
    { from = 61, to = 9000, each = function(T, frame) escapeTick(T, frame) end },
    { at = 9000, done = true },
  }
end

-------------------------------------------------------------------------------
-- stars_cops
-------------------------------------------------------------------------------
local cc
local function copsPhaseEnd(T, label)
  local p = cc.ph
  local here = T.carPos()
  local list = chasers(here)
  local parts, nearBackup = {}, 0
  for _, c in ipairs(list) do
    parts[#parts + 1] = string.format("#%d %.0fm%s", c.i, c.d, c.backup and " backup" or "")
    if c.backup and c.d < 60 then nearBackup = nearBackup + 1 end
  end
  p.nearBackup = math.max(p.nearBackup or 0, nearBackup)
  local st = api().wantedStats()
  T.log("RESULT cops at %s: most chasing at once %d (backup %d), now %d: %s; closest backup %s m; car shoved %.1f m, damage +%.0f; backup sent %d in all",
        label, p.most, p.mostBackup, #list, table.concat(parts, ", "),
        p.minBackup < 1e6 and string.format("%.0f", p.minBackup) or "-", p.shoved, Player.Car.CarDamage.DamageAmount - p.dmg0,
        st.backup or 0)
end
local function copsTick(T, frame)
  if not cc or cc.done then return end
  local now = os.clock()
  local p = cc.ph
  local here = T.carPos()
  local list = chasers(here)
  local nb = 0
  for _, c in ipairs(list) do
    if c.backup then
      nb = nb + 1
      if c.d < p.minBackup then p.minBackup = c.d end
    end
  end
  if #list > p.most then p.most = #list end
  if nb > p.mostBackup then p.mostBackup = nb end
  local moved = flat(here, p.start)
  if moved > p.shoved then p.shoved = moved end
  if frame % 60 == 0 then
    local parts = {}
    for _, c in ipairs(list) do
      parts[#parts + 1] = string.format("#%d %.0fm %.1fm/s%s", c.i, c.d, c.v, c.backup and " B" or "")
    end
    T.log("COPS %d stars +%.0fs chasing %d (backup %d) perps %d onPlayer %d | %s", api().getWanted(), now - p.t0, #list, nb,
          AIMAP.PoliceForce.NumPerps, AIMAP.PoliceForce:GetNumChasers(Player.Car), table.concat(parts, " | "))
  end
  -- overhead shot near the end of each phase
  if now - p.t0 > 27 and not p.shot then
    p.shot = true
    api().setCameraOverride(true)
    p.cam = true
  end
  if p.cam then
    H.aimFreecam(here + v(0.1, 45, 25), here)
    if not p.shotDone and now - p.t0 > 28 then p.shotDone = true; T.log("SHOT cops_%d", api().getWanted()) end
  end
  if now - p.t0 >= 30 then
    copsPhaseEnd(T, string.format("%d star%s", api().getWanted(), api().getWanted() > 1 and "s" or ""))
    Player.CamView:SetCam(Player.NearCam)
    if cc.level == 1 then
      cc.one = p
      for _ = 1, 4 do api().raiseWanted("test") end
      cc.level = api().getWanted()
      wantedLine("5 stars")
      cc.ph = { t0 = now, most = 0, mostBackup = 0, minBackup = math.huge, start = here, shoved = 0,
                dmg0 = Player.Car.CarDamage.DamageAmount }
    else
      cc.done = true
      local one, five, lim = cc.one, p, hookLimit()
      local ok = five.most > one.most and five.most > lim and (five.nearBackup or 0) >= 1
      T.log("RESULT %sstars_cops: 1 star %d cops at once, %d stars %d (backup %d, within 60 m at the end %d); MaximumCopsLimit %d",
            ok and "" or "FAIL ", one.most, cc.level, five.most, five.mostBackup, five.nearBackup or 0, lim)
      T.quit()
    end
  end
end
local function starsCops()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local c = cfg()
        c.bustTime, c.starEvery = 999, 1e9
        if to() == "nobackup" then c.copBackup = false; T.log("copBackup OFF (control)") end
      end },
    { at = 90, run = function(T)
        api().raiseWanted("test crime")
        wantedLine("1 star")
        cc = { level = 1, ph = { t0 = os.clock(), most = 0, mostBackup = 0, minBackup = math.huge, start = T.carPos(), shoved = 0,
                                 dmg0 = Player.Car.CarDamage.DamageAmount } }
      end },
    { from = 91, to = 9000, each = function(T, frame) copsTick(T, frame) end },
    { at = 9000, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.stars_climb = starsClimb()
  scenarios.stars_unseen = starsUnseen()
  scenarios.stars_escape = starsEscape()
  scenarios.stars_cops = starsCops()
end

return F
