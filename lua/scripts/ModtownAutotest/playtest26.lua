-------------------------------------------------------------------------------
-- Play-test 26 scenarios (playtest-26 branch, 2026-12-19). Each repeats a
-- finding from play (logs\20261219-*-play in the playtest-26 worktree).
--
--   pt26_order_census [to=<seconds per spot>]
--       Play (sf, session 1): the first order was "a hot delivery truck"
--       ('va_wedelivertruck_f', "3 in traffic"); in ~6 minutes of driving
--       round the waterfront and downtown none came within 120 m (the play
--       tool lists the 4 nearest; ~60 lists, taxis, sedans, vans, SUVs).
--       jobs.lua's postOrder picks uniformly among the models that are in
--       traffic at all, not by how many there are, so a model with 3 cars
--       in the whole city is as likely as one with 30. The scenario puts
--       the car on each garage's approach lane and at the open-road start
--       (to=<s> each, default 25), and every second counts the ambient
--       cars by model: in the whole city and within 120 m of the player.
--       Logs per model: cars in the city (mean), share of samples with one
--       within 120 m, and what a uniform pick means: the chance that the
--       ordered model is within 120 m at a random moment, averaged over
--       the models an order can name. RESULT lines are measurements; RESULT
--       FAIL only when no traffic was seen at all.
--
--   pt26_corner_cam [to=<right hold s>]
--       London play (session 2, p71-p77): the ped put at (-60, 0, 76)
--       facing (-0.63, 0.78) (goto -60 76 -39), ran (UP+SPACE 3 s) into the
--       courtyard's far wall, turned LEFT (0.3 s) into the inside corner,
--       ran 2 s (stuck in the corner), then held RIGHT 0.85 s: facing out
--       of the corner with the walls behind and beside her. The camera
--       then showed a brick wall filling the frame and no ped, standing
--       still for 1.5 s+ (p75, p76); walking 2 m out of it fixed it (p77).
--       The scenario repeats the keys (to=<s>: the RIGHT hold) and logs
--       every 0.1 s the camera (distance to the ped, nearest wall within
--       0.3 m), whether the ped's look point is in the camera's sight (no
--       wall on the line) and in front of it (within 40 degrees of where
--       the camera looks). RESULT FAIL when, standing still after the
--       turn (the last 1.5 s), the ped is hidden or out of the view on
--       more than half the samples. Shots cc_corner (facing the corner),
--       cc_turned, cc_settled.
--
--   pt26_wall_spin [to=coast]
--       sf play (session 3, p31-p36, logs\20261219-011409-play): at 2 stars
--       the car got wedged nose-first against a wall at (65, 0.1, 61) facing
--       (-0.5, -0.87). Holding UP, the wheels spun (the play tool read 4-5
--       m/s) while the car crept ~2 m in 15 s; the escape count ran 0 ->
--       12.5 s and "You lost the cops" came without going anywhere.
--       main.lua's playerStill() is false while throttle is held above
--       bustSpeed, so a car pinned against a wall counts as "moving". The
--       scenario puts the car there, adds 2 stars (raiseWanted twice: the
--       count rule is what is under test, not the crime), holds UP 20 s and
--       logs the count (calmFor), the car's physics speed and how far it
--       moved, plus the nearest chasing cop and the bust timer. Two RESULT
--       lines: escape FAIL when the stars clear (or the count grows 5 s+)
--       while the car moves less than 3 m; bust FAIL when a chasing cop is
--       within 15 m (bustDistance) for 8 s+ and no bust comes. to=coast: no
--       throttle (sitting still must neither lose the cops nor dodge them).
--       (chase-fixes) London: nose-in at the shop front at (181.7, 174.0)
--       (pf5_wall's wall), facing (-1, 0); the log line adds the nearest
--       chasing cop's speed, sight, goal, the bust rate and "still".
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local function basename(amb)
  local name = amb.Instance:GetName()
  return name and string.lower((name:gsub("_[Bb][Oo][Dd][Yy]$", ""):gsub("^([Vv][Pp].-)_[Aa][Mm][Bb]$", "%1"))) or nil
end

-------------------------------------------------------------------------------
-- pt26_order_census
-------------------------------------------------------------------------------
local OC = nil
local NEAR = 120

local function ocSample(T)
  local here = T.carPos()
  local city, near = {}, {}
  local total = 0
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 then
      local b = basename(amb)
      if b then
        total = total + 1
        city[b] = (city[b] or 0) + 1
        if amb:GetMatrix():GetRow(3):Dist(here) < NEAR then near[b] = true end
      end
    end
  end
  local s = OC.stats
  s.samples = s.samples + 1
  s.total = s.total + total
  -- (chase-fixes) the mod's own pick right now: the chance of each model
  local okP, ch = pcall(function() return api().jobs.pickChances and api().jobs.pickChances() end)
  if okP and ch then
    s.pickN = s.pickN + 1
    for b, p in pairs(ch) do s.pick[b] = (s.pick[b] or 0) + p end
  end
  for b, n in pairs(city) do
    local m = s.models[b] or { city = 0, present = 0, near = 0 }
    m.city, m.present = m.city + n, m.present + 1
    if near[b] then m.near = m.near + 1 end
    s.models[b] = m
  end
end

local function ocReport(T)
  local s = OC.stats
  if s.samples == 0 or s.total == 0 then T.log("RESULT FAIL no traffic seen"); return end
  local cfg = H.modCfg
  local rows = {}
  for b, m in pairs(s.models) do rows[#rows + 1] = { b = b, m = m } end
  table.sort(rows, function(a, b) return a.m.city > b.m.city end)
  local orderable, sumNear, ordTotal, never = 0, 0, 0, {}
  for b, m in pairs(s.models) do if cfg.carJobModels and cfg.carJobModels[b] then ordTotal = ordTotal + m.city end end
  local weighted = 0
  for _, r in ipairs(rows) do
    local m = r.m
    local ord = cfg.carJobModels and cfg.carJobModels[r.b] and true or false
    T.log("model %-22s %s: %.1f in the city (%.1f%% of traffic), in traffic %d%% of samples, within %d m %d%% of samples",
          r.b, ord and "orderable" or "-        ", m.city / s.samples, 100 * m.city / s.total, math.floor(100 * m.present / s.samples + 0.5),
          NEAR, math.floor(100 * m.near / s.samples + 0.5))
    if ord then
      orderable = orderable + 1
      sumNear = sumNear + m.near / s.samples
      weighted = weighted + (m.city / math.max(1, ordTotal)) * (m.near / s.samples)
      if m.near == 0 then never[#never + 1] = r.b end
    end
  end
  local ord = api().jobs.state().order
  T.log("RESULT city %s: %d samples, %.1f ambient cars on average, %d orderable models seen",
        tostring(MMSTATE.CityName), s.samples, s.total / s.samples, orderable)
  T.log("RESULT uniform order pick (today): the ordered model is within %d m of you %.0f%% of the time on average; a pick weighted by cars in the city would give %.0f%%",
        NEAR, 100 * sumNear / math.max(1, orderable), 100 * weighted)
  T.log("RESULT %d of %d orderable models never came within %d m at any spot (%.0f%% of uniform picks): %s",
        #never, orderable, NEAR, 100 * #never / math.max(1, orderable), table.concat(never, ", "))
  -- (chase-fixes) the mod's pick as it is (jobs.lua pickChances, sampled
  -- with the census: carJobPickWeighted and the seen-near filter)
  if s.pickN > 0 then
    local exp, neverShare, pickable, neverPickable = 0, 0, 0, {}
    for b, sum in pairs(s.pick) do
      local p = sum / s.pickN
      local m = s.models[b]
      local nearShare = m and m.near / s.samples or 0
      exp = exp + p * nearShare
      if p > 0 then
        pickable = pickable + 1
        if not m or m.near == 0 then neverShare = neverShare + p; neverPickable[#neverPickable + 1] = string.format("%s %.1f%%", b, 100 * p) end
      end
    end
    T.log("RESULT the mod's pick now (carJobPickWeighted %s): the ordered model is within %d m of you %.0f%% of the time on average",
          tostring(cfg.carJobPickWeighted), NEAR, 100 * exp)
    T.log("RESULT the mod's pick now: %d models could be named; %d of them never came within %d m (%.1f%% of picks): %s",
          pickable, #neverPickable, NEAR, 100 * neverShare, table.concat(neverPickable, ", "))
  end
  if ord then T.log("current order: %s (%s), %d in traffic when posted", tostring(ord.label), tostring(ord.model), ord.inTraffic or -1) end
end

local function ocTick(T)
  local now = os.clock()
  if OC.phase == "hop" then
    local spot = OC.spots[OC.k]
    if not spot then ocReport(T); OC.phase, OC.t = "end", now; return end
    pcall(H.CJ.placeCar, spot.pos, spot.dir)
    T.log("spot %d (%s): car put at %s", OC.k, spot.name, vs(spot.pos))
    OC.phase, OC.t, OC.next = "wait", now, now + 3 -- let traffic fill in first
  elseif OC.phase == "wait" then
    -- keep the car where it is (traffic may push it)
    if now >= OC.next then
      OC.next = now + 1
      ocSample(T)
    end
    if now - OC.t > OC.per then
      T.log("SHOT oc_%d", OC.k)
      OC.k = OC.k + 1
      OC.phase = "hop"
    end
  elseif OC.phase == "end" then
    if now - OC.t > 1.5 then T.quit() end
  end
end

local function orderCensus()
  return {
    gameBegins = function(T)
      OC = { stats = { samples = 0, total = 0, models = {}, pick = {}, pickN = 0 }, k = 1, per = tonumber(to()) or 25 }
      persist().useFile(false)
      local c = H.modCfg
      c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
      c.taxiFares, c.deliveries, c.getaways = false, false, false
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T)
        OC.spots = { { name = "start", pos = T.carPos(), dir = (function()
          local f = Player.Car.Instance:GetMatrix():GetRow(2)
          local l = math.sqrt(f.x * f.x + f.z * f.z)
          return v(-f.x / l, 0, -f.z / l)
        end)() } }
        for _, g in ipairs(api().jobs.garages() or {}) do
          local lane, dir = H.CJ.approachLine(g)
          if lane then OC.spots[#OC.spots + 1] = { name = tostring(g.name), pos = lane - dir * 40, dir = dir } end
        end
        OC.phase, OC.t = "hop", os.clock()
      end },
    { from = 91, to = 1e9, each = function(T) if OC.phase then ocTick(T) end end },
    { at = 1e9, done = true },
  }
end


-------------------------------------------------------------------------------
-- timed real-key scripts (a play sequence replayed)
-------------------------------------------------------------------------------
local function camMatrix()
  local ok, m = pcall(function() return Player.CamView.CurrentCamera:GetMatrix() end)
  return ok and m or nil
end

-- the camera against the ped: distance, ped in sight (no wall between),
-- ped in front (angle off the camera's view), nearest wall within 0.3 m
local function camCheck()
  local a = api()
  local p, m = a.getPosition(), camMatrix()
  if not p or not m then return nil end
  local c = m:GetRow(3)
  local look = p + v(0, H.modCfg.camLookHeight or 1.2, 0)
  local blocked = PHYS:Collide(c, look) ~= nil
  local back = m:GetRow(2) -- the camera looks along -row 2
  local d = look - c
  local len = math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)
  local cosA = len > 0.01 and -(d.x * back.x + d.y * back.y + d.z * back.z) / len or 1
  local off = math.deg(math.acos(math.max(-1, math.min(1, cosA))))
  local wall = 99
  for _, dir in ipairs({ v(1, 0, 0), v(-1, 0, 0), v(0, 0, 1), v(0, 0, -1), v(0, 1, 0) }) do
    local hit = PHYS:Collide(c, c + dir * 0.3)
    if hit and hit.NormalizedDistance * 0.3 < wall then wall = hit.NormalizedDistance * 0.3 end
  end
  return { cam = c, ped = p, dist = flat(c, p), blocked = blocked, off = off, wall = wall,
           hidden = blocked or off > 40 }
end

-- script: list of { t = seconds from the start, keys = "down UP" | "up UP" | "release", shot = name }
local function keyScript(S, T, now)
  while S.script[S.si] and now - S.t0 >= S.script[S.si].t do
    local e = S.script[S.si]
    if e.keys then T.log("KEYS %s", e.keys) end
    if e.shot then T.log("SHOT %s", e.shot) end
    if e.mark then S.marks[e.mark] = now end
    S.si = S.si + 1
  end
  return S.script[S.si] == nil
end

-------------------------------------------------------------------------------
-- pt26_corner_cam
-------------------------------------------------------------------------------
local CC = nil

local function ccTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - CC.t
  local function go(ph) CC.phase, CC.t = ph, now end
  if CC.phase == "exit" then
    if a.isOnFoot() and not a.entryCam().busy() then go("place")
    elseif not a.isOnFoot() and T.carSpeed() < 1 and (not CC.tapAt or now - CC.tapAt > 1.0) then T.log("KEYS tap E"); CC.tapAt = now
    elseif dt > 10 then T.log("RESULT FAIL never got out of the car"); go("end") end
  elseif CC.phase == "place" then
    a.placePed(CC.start, CC.heading)
    if dt > 1.0 then
      a.placePed(CC.start, CC.heading)
      T.log("ped placed at %s heading %.0f deg", vs(a.getPosition()), math.deg(CC.heading))
      go("wait")
    end
  elseif CC.phase == "wait" then
    if dt > 0.8 then CC.t0, CC.si, CC.marks, CC.next = now, 1, {}, now; go("keys") end
  elseif CC.phase == "keys" then
    local done = keyScript(CC, T, now)
    if now >= CC.next then
      CC.next = now + 0.1
      local c = camCheck()
      if c then
        local h = a.getHeading()
        T.log("t %.1f ped %s facing (%.2f, %.2f) | cam %s %.2f m off, wall %s, sight %s, ped %.0f deg off the view",
              now - CC.t0, vs(c.ped), math.sin(h), math.cos(h), vs(c.cam), c.dist,
              c.wall < 99 and string.format("%.2f m", c.wall) or "-", c.blocked and "BLOCKED" or "clear", c.off)
        if CC.marks.settle then
          CC.n = CC.n + 1
          if c.hidden then CC.hidden = CC.hidden + 1 end
          if c.wall < CC.minWall then CC.minWall = c.wall end
        end
      end
    end
    if done then
      T.log("RESULT %s ped in view standing in the corner after the turn: hidden or off the view on %d of %d samples (last 1.5 s), camera's nearest wall %.2f m",
            (CC.hidden * 2 <= CC.n and CC.n > 0) and "ok" or "FAIL", CC.hidden, CC.n, CC.minWall < 99 and CC.minWall or -1)
      go("end")
    end
  elseif CC.phase == "end" then
    if dt > 1.5 then T.quit() end
  end
end

local function cornerCam()
  return {
    gameBegins = function(T)
      local hold = tonumber(to()) or 0.85
      CC = { start = v(-60, 0.0, 76), heading = math.rad(-39), n = 0, hidden = 0, minWall = 99 }
      CC.script = {
        { t = 0.0, keys = "down UP" }, { t = 0.0, keys = "down SPACE" },
        { t = 3.0, keys = "release" },
        { t = 3.2, keys = "down LEFT" }, { t = 3.5, keys = "up LEFT" },
        { t = 3.7, keys = "down UP" }, { t = 3.7, keys = "down SPACE" },
        { t = 5.4, shot = "cc_corner" },
        { t = 5.7, keys = "release" },
        { t = 6.0, keys = "down RIGHT" }, { t = 6.0 + hold, keys = "up RIGHT" },
        { t = 6.3 + hold, shot = "cc_turned" },
        { t = 6.5 + hold, mark = "settle" },
        { t = 8.0 + hold, shot = "cc_settled" },
        { t = 8.4 + hold },
      }
      persist().useFile(false)
      local c = H.modCfg
      c.carJobFirstDelay = 999
      c.taxiFares, c.deliveries, c.getaways = false, false, false
      c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T) CC.phase, CC.t = "exit", os.clock() end },
    { from = 91, to = 1e9, each = function(T) if CC.phase then ccTick(T) end end },
    { at = 1e9, done = true },
  }
end


-------------------------------------------------------------------------------
-- pt26_wall_spin
-------------------------------------------------------------------------------
local WS = nil

-- nearest police car (any) and nearest one in pursuit, from the player's car
local function copDists(T)
  local here, nAll, nChase, chasing, ci = T.carPos(), 1e9, 1e9, 0, nil
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(here)
      if d < nAll then nAll = d end
      if cop.InPursuit then chasing = chasing + 1; if d < nChase then nChase, ci = d, i end end
    end
  end
  return nAll, nChase, chasing, ci
end

-- (chase-fixes) what the nearest chasing cop is doing: speed, copsight's
-- view of it (sees, line blocked where, its goal) and the blocker
local function copWhy(ci)
  if not ci then return "-" end
  local cop = AIMAP:Police(ci)
  local sp = 0
  pcall(function() local vel = cop.Car:GetICS().Velocity; sp = math.sqrt(vel.x * vel.x + vel.z * vel.z) end)
  local info = api().copsight.copInfo and api().copsight.copInfo(ci)
  local _, blk = api().copblock.stats()
  return string.format("#%d %.1f m/s sees %s hitAt %s goal %s%s", ci, sp, tostring(info and info.sees),
                       info and info.hitAt and string.format("%.1f", info.hitAt) or "-", tostring(info and info.key),
                       (blk and string.format(" blocker #%s %s", tostring(blk.i), tostring(blk.phase)) or "") .. string.format(" noRoom %s closeIn %s resent %s", tostring(api().copblock.stats().noRoom),
                         tostring((api().copSteerStats() or {}).closeIn), tostring(api().wantedStats().resent)))
end

local function wsTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - WS.t
  local function go(ph) WS.phase, WS.t = ph, now end
  if WS.phase == "place" then
    -- (chase-fixes) London: nose-in at the shop front pf5_wall found at
    -- (181.7, 174.0), its face looking +x
    if Level.Name == "london" and not WS.london then
      WS.london, WS.pos, WS.dir = true, v(184.4, 0.1, 174.1), v(-1, 0, -0.04)
    end
    pcall(H.CJ.placeCar, WS.pos, WS.dir)
    if dt > 1.0 then
      pcall(H.CJ.placeCar, WS.pos, WS.dir)
      a.raiseWanted("pt26 test"); a.raiseWanted("pt26 test")
      T.log("car put at %s facing (%.2f, %.2f); wanted %d", vs(T.carPos()), WS.dir.x, WS.dir.z, a.getWanted())
      go("settle")
    end
  elseif WS.phase == "settle" then
    if dt > 1.5 then
      WS.start = T.carPos()
      WS.calm0 = a.wantedInfo().calmFor
      if not WS.coast then T.log("KEYS down UP") end
      T.log("SHOT ws_start")
      WS.next = now
      go("hold")
    end
  elseif WS.phase == "hold" then
    local w = a.wantedInfo()
    if now >= WS.next then
      WS.next = now + 1
      local p = T.carPos()
      local nAll, nChase, chasing, ci = copDists(T)
      T.log("t %.0f car %s moved %.1f m, physics speed %.1f m/s | stars %d calm %.1f/%.1f escDist %.0f sight %s | cops: nearest %.0f m, nearest chasing %.0f m (%d chasing) | bust %.1f x%.2f still %s | %s",
            dt, vs(p), flat(p, WS.start), T.carSpeed(), w.stars, w.calmFor or -1, w.escapeTime, w.escapeDistance,
            tostring(w.sight), nAll, nChase, chasing, w.bustedFor or 0, w.bustRate or 1, tostring(w.still), copWhy(ci))
      if w.calmFor and w.calmFor > WS.maxCalm then WS.maxCalm = w.calmFor end
      if (w.bustedFor or 0) > WS.maxBusted then WS.maxBusted = w.bustedFor end
      WS.bustTime = w.bustTime
      if nChase < WS.closeRange then WS.copClose = WS.copClose + 1 end
    end
    if dt > 10 and not WS.shot then WS.shot = true; T.log("SHOT ws_mid") end
    if w.stars == 0 and not WS.lostAt then
      WS.lostAt = dt; WS.lostMoved = flat(T.carPos(), WS.start)
      WS.lostBy = w.lostBy
      T.log("stars cleared after %.1f s: lostBy %s", dt, tostring(w.lostBy))
      T.log("SHOT ws_lost")
    end
    if dt > 20 or WS.lostAt then
      if not WS.coast then T.log("KEYS up UP") end
      local moved = WS.lostMoved or flat(T.carPos(), WS.start)
      local grew = WS.maxCalm - (WS.calm0 or 0)
      local escaped = WS.lostAt and WS.lostBy ~= nil -- (a bust also clears the stars, with no lostBy)
      local bad = (escaped or grew >= 5) and moved < 3
      T.log("RESULT %s escape while %s against the wall: %s, car moved %.1f m",
            bad and "FAIL" or "ok", WS.coast and "sitting still (no throttle)" or "holding the throttle",
            escaped and string.format("\"You lost the cops\" after %.1f s (%s)", WS.lostAt, tostring(WS.lostBy))
              or WS.lostAt and string.format("stars cleared after %.1f s (busted?)", WS.lostAt)
              or string.format("escape count grew %.1f s, stars kept", grew), moved)
      local busted = WS.lostAt and not escaped
      local bustBad = WS.copClose >= 8 and not busted and moved < 3
      T.log("RESULT %s bust with a chasing cop within %d m for %d s while the car moved %.1f m: bust timer peaked at %.1f s of %.1f, %s",
            bustBad and "FAIL" or "ok", WS.closeRange, WS.copClose, moved, WS.maxBusted, WS.bustTime or -1, busted and "busted" or "not busted")
      go("end")
    end
  elseif WS.phase == "end" then
    if dt > 1.5 then T.quit() end
  end
end

local function wallSpin()
  return {
    gameBegins = function(T)
      WS = { pos = v(65.5, 0.1, 61.0), dir = v(-0.5, 0, -0.866), coast = to() == "coast", maxCalm = 0,
             maxBusted = 0, copClose = 0, closeRange = 15 }
      persist().useFile(false)
      local c = H.modCfg
      c.carJobFirstDelay = 999
      c.taxiFares, c.deliveries, c.getaways = false, false, false
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T) WS.phase, WS.t = "place", os.clock() end },
    { from = 91, to = 1e9, each = function(T) if WS.phase then wsTick(T) end end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pt26_order_census = orderCensus()
  scenarios.pt26_corner_cam = cornerCam()
  scenarios.pt26_wall_spin = wallSpin()
end

return P
