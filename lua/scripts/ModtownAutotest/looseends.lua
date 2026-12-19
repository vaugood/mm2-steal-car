-------------------------------------------------------------------------------
-- Loose ends (loose-ends branch, 2026-12-19). Registered from main.lua after
-- taxijobs.lua and carjobs.lua, whose helpers it uses.
--
--   le_cargo_line [to=<n>]
--       A fragile delivery's line 2 when the route line is long (play-test
--       24's jobLineKeepName dropped "Fragile 75%: " whole, and the cargo's
--       condition with it: "Keep left 50 m - drop-off 830 m"). The car you
--       start in counts as a delivery vehicle for the run; once cargo is
--       offered the test makes it loaded (condition 75 %, the drop-off at
--       the farthest garage's kerb). The car is put at the start and on
--       every other garage's approach and driven 3 s (real UP), then the
--       same with the small HUD map on; line 2 is read every 0.25 s.
--       RESULT FAIL when a drop-off line has no condition ("NN%") on it.
--       Control: cfg=jobLineKeepCargo:false. Shots lc_<k> (map off),
--       lc_<k>_map (small map).
--
--   le_drop_drive [to=x,z;x,z...]
--       The taxi_fare / delivery_job test driver (taxijobs.lua driveTick)
--       on drop-off kerbs where it failed (sf: (-301, -448) on a hill,
--       (-989, -593); runs -035403 / -034423 in the main folder): each point
--       snapped to its kerb (jobs.setGarage, as the jobs' kerb finder), the
--       car put 35 m before it on its lane and driven in with real UP /
--       DOWN. RESULT FAIL when it never stops within 8 m of the kerb.
--       Control: cfg=testTraceApproach:false (the old placing). Shots
--       dd_<k> (the approach), dd_<k>_stop.
--
--   le_zero_chase [to=clear1|clear3|bust]
--       Play-test 26: a cop showed as chasing (InPursuit) at 0 stars, near
--       and standing. Stars (1, or 3 with backup cops) until cops chase and
--       one is within 60 m (or 40 s), then back to 0 stars: api.clearWanted
--       (clear1 / clear3, as losing them / paying off / a respray do), or
--       sit still until busted (bust). Then 30 s parked (no keys), every
--       0.5 s every cop within 400 m: InPursuit, what its FollowedCar is
--       (you, a cop's car, other), speed. RESULT FAIL when a cop is
--       InPursuit at 0 stars for longer than stockChaseEnd + 2 s in a row
--       (the game's own 0-star chase is allowed its stockChaseEnd).
--       Shots zc_chase, zc_zero (just after), zc_late (12 s).
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function okf(c) return c and "ok" or "FAIL" end

local function carDir()
  local f = Player.Car.Instance:GetMatrix():GetRow(2)
  local l = math.sqrt(f.x * f.x + f.z * f.z)
  return v(-f.x / l, 0, -f.z / l)
end

local function quietJobs(c)
  c.carJobFirstDelay = 999
  c.carJobHot, c.taxiFares, c.getaways = false, false, false
end

-------------------------------------------------------------------------------
-- le_cargo_line
-------------------------------------------------------------------------------
local LC = nil

local function lcCheck(T, line, map)
  if not line:find("drop%-off") then return end
  LC.n = LC.n + 1
  local key = line .. (map and " [map]" or "")
  if LC.seen[key] then return end
  LC.seen[key] = true
  local cond = line:match("(%d+)%%")
  local room = require("scripts/ModtownMadness/hudline").lineMax(H.modCfg.jobLineMax or 40)
  T.log("line 2 '%s' (%d characters, room %d%s): %s", line, #line, room, map and ", small map" or "",
        cond and ("condition " .. cond .. "%") or "NO CONDITION")
  if cond then LC.good = LC.good + 1 else LC.bad[#LC.bad + 1] = line end
end

local function lcTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - LC.t
  local function go(ph) LC.phase, LC.t = ph, now end
  local dl = a.jobs.delivery
  local st = dl.state()
  if LC.phase == "offer" then
    local j = st and st.job
    if j and j.phase == "offer" then
      -- the drop-off: the farthest garage's kerb (a long way: a 4-digit distance)
      local here = T.carPos()
      local far
      for _, g in ipairs(a.jobs.garages() or {}) do
        if not far or flat(g.pos, here) > flat(far.pos, here) then far = g end
      end
      local K = require("scripts/ModtownMadness/jobkit")
      j.phase, j.loadedAt, j.loadPos, j.warnedAt = "loaded", 0, here, 0.75
      j.dmg0 = K.carDamage() - 0.25 * (H.modCfg.deliveryDamageLimit or 0.2)
      j.dest = { kerb = far.pos, fwd = far.fwd, walk = far.walk }
      j.route, j.routeBy = 1000, "test"
      LC.far = far.name
      T.log("cargo #%d made loaded by the test: condition %.0f %%, drop-off at the %s garage %s, %.0f m off", j.n,
            (dl.state().condition or -1) * 100, far.name, vs(far.pos), flat(far.pos, here))
      LC.spots = { { name = "start", pos = LC.start, dir = LC.startDir } }
      for _, g in ipairs(a.jobs.garages() or {}) do
        if g.name ~= far.name then
          local lane, dir = H.CJ.approachLine(g)
          if lane then LC.spots[#LC.spots + 1] = { name = g.name, pos = lane - dir * 40, dir = dir } end
        end
      end
      local n = #LC.spots
      for k = 1, n do
        local s = LC.spots[k]
        LC.spots[#LC.spots + 1] = { name = s.name .. " (small map)", pos = s.pos, dir = s.dir, map = true, k = k }
      end
      LC.k = 1
      go("hop")
    elseif dt > 20 then
      T.log("RESULT FAIL set-up: no cargo offered in 20 s in the '%s' (err %s)", tostring(a.getCarName()), tostring(st and st.err))
      go("end")
    end
  elseif LC.phase == "hop" then
    local s = LC.spots[LC.k]
    local j = st and st.job
    if not s or not j then
      if not j then T.log("the job ended (%s): stopping early", tostring(st and st.last and st.last.why)) end
      H.CJ.setMap(0)
      T.log("RESULT %s cargo line keeps the condition: %d distinct drop-off lines with it, %d without (%d samples)%s",
            okf(#LC.bad == 0 and LC.good > 0), LC.good, #LC.bad, LC.n,
            #LC.bad > 0 and (": " .. table.concat(LC.bad, " | ")) or "")
      go("end")
      return
    end
    H.CJ.setMap(s.map and 1 or 0)
    pcall(H.CJ.placeCar, s.pos, s.dir)
    T.log("spot %d (%s): car at %s", LC.k, s.name, vs(T.carPos()))
    LC.next = now
    go("settle")
  elseif LC.phase == "settle" then
    if dt > 1.5 then T.log("KEYS down UP"); go("drive") end
  elseif LC.phase == "drive" then
    local s = LC.spots[LC.k]
    if now >= LC.next then LC.next = now + 0.25; lcCheck(T, tostring(a.jobs.state().line), s.map) end
    if dt > 1.5 and not LC.shot then
      LC.shot = true
      T.log("SHOT lc_%d%s", s.k or LC.k, s.map and "_map" or "")
      T.log("line 2 at the shot: '%s'", tostring(a.jobs.state().line))
    end
    if dt > 3 then
      T.log("KEYS up UP")
      LC.k, LC.shot = LC.k + 1, false
      go("hop")
    end
  elseif LC.phase == "end" then
    if dt > 1.5 then T.quit() end
  end
end

local function cargoLine()
  return {
    gameBegins = function(T)
      LC = { n = 0, seen = {}, bad = {}, good = 0 }
      persist().useFile(false)
      local c = H.modCfg
      quietJobs(c)
      c.deliveries, c.deliveryFirstDelay = true, 1.0
      c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T)
        local m = string.lower(tostring(api().getCarName()))
        H.modCfg.deliveryModels = H.modCfg.deliveryModels or {}
        H.modCfg.deliveryModels[m] = true
        LC.start, LC.startDir = T.carPos(), carDir()
        T.log("le_cargo_line: '%s' counts as a delivery vehicle; jobLineKeepCargo %s, jobLineKeepName %s, jobLineMax %s",
              m, tostring(H.modCfg.jobLineKeepCargo), tostring(H.modCfg.jobLineKeepName), tostring(H.modCfg.jobLineMax))
        LC.phase, LC.t = "offer", os.clock()
      end },
    { from = 91, to = 1e9, each = function(T) if LC.phase then lcTick(T) end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- le_drop_drive
-------------------------------------------------------------------------------
local DD = nil
local DD_POINTS = {
  sf = { { -301.2, 72.4, -448.3 }, { -989.4, 10.2, -592.6 } },
}

local function ddTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - DD.t
  local function go(ph) DD.phase, DD.t = ph, now end
  if DD.phase == "next" then
    DD.k = DD.k + 1
    local p = DD.points[DD.k]
    if not p then
      T.log("RESULT %s test driver stopped at %d of %d drop-off kerbs%s", okf(DD.ok == #DD.points and DD.ok > 0), DD.ok, #DD.points,
            #DD.bad > 0 and (": missed " .. table.concat(DD.bad, ", ")) or "")
      go("end")
      return
    end
    local g = a.jobs.setGarage(v(p[1], p[2] or 0, p[3]), "drop" .. DD.k, true)
    if not g or not g.fwd then
      T.log("point %d %s: no kerb found", DD.k, vs(v(p[1], p[2] or 0, p[3])))
      DD.bad[#DD.bad + 1] = "point " .. DD.k .. " (no kerb)"
      go("next")
      return
    end
    T.log("point %d: kerb %s, road along %s, pavement %s", DD.k, vs(g.pos), vs(g.fwd), vs(g.walk))
    DD.g = g
    DD.D = H.TJ.driveStart(g.pos, g.fwd, g.walk, "drop-off")
    DD.D.shot = "dd_" .. DD.k
    go("drive")
  elseif DD.phase == "drive" then
    local r = H.TJ.driveTick(DD.D, nil)
    if DD.D.fail then
      H.TJ.keys(nil)
      T.log("point %d: %s", DD.k, DD.D.fail)
      DD.bad[#DD.bad + 1] = string.format("point %d (%s)", DD.k, DD.D.fail)
      T.log("SHOT dd_%d_stop", DD.k)
      go("pause")
    elseif r == "stopped" then
      local d = DD.D.stopDist or 99
      T.log("point %d: stopped %.1f m from the kerb (car %s, kerb %s)", DD.k, d, vs(T.carPos()), vs(DD.g.pos))
      T.log("SHOT dd_%d_stop", DD.k)
      if d < 8 then DD.ok = DD.ok + 1 else DD.bad[#DD.bad + 1] = string.format("point %d (%.1f m off)", DD.k, d) end
      go("pause")
    end
  elseif DD.phase == "pause" then
    if dt > 1.0 then go("next") end
  elseif DD.phase == "end" then
    if dt > 1.5 then T.quit() end
  end
end

local function dropDrive()
  return {
    gameBegins = function(T)
      DD = { k = 0, ok = 0, bad = {} }
      persist().useFile(false)
      local c = H.modCfg
      quietJobs(c)
      c.deliveries = false
      c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T)
        local to = os.getenv("MODTOWN_TEST_TO") or ""
        local pts = {}
        for x, z in to:gmatch("(%-?[%d%.]+),(%-?[%d%.]+)") do pts[#pts + 1] = { tonumber(x), 0, tonumber(z) } end
        if #pts == 0 then pts = DD_POINTS[string.lower(tostring(MMSTATE.CityName))] or {} end
        DD.points = pts
        T.log("le_drop_drive: %d point(s), testTraceApproach %s", #pts, tostring(H.modCfg.testTraceApproach))
        DD.phase, DD.t = "next", os.clock()
      end },
    { from = 91, to = 1e9, each = function(T) if DD.phase then ddTick(T) end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- le_zero_chase
-------------------------------------------------------------------------------
local ZC = nil

-- what cop i follows: "you", "cop #n", "other", "none"
local function followed(cop)
  local fc = cop.FollowedCar
  if fc == nil then return "none" end
  local ok, p = pcall(function() return fc:GetICS():GetPosition() end)
  if not ok or not p then return "?" end
  if p:Dist(Player.Car.Instance:GetMatrix():GetRow(3)) < 1.0 then return "you" end
  for i = 0, AIMAP.NumPolice - 1 do
    local c = AIMAP:Police(i)
    if c and c.Car and c ~= cop and c.Car.Instance:GetMatrix():GetRow(3):Dist(p) < 1.0 then return "cop #" .. i end
  end
  return "other"
end

local function zcShot(name)
  local near
  local here = T.carPos()
  for i = 0, AIMAP.NumPolice - 1 do
    local c = AIMAP:Police(i)
    if c and c.Car then
      local d = c.Car.Instance:GetMatrix():GetRow(3):Dist(here)
      if not near or d < near.d then near = { d = d, p = c.Car.Instance:GetMatrix():GetRow(3) } end
    end
  end
  if H.aimFreecam and near and near.d < 80 then
    local mid = v((here.x + near.p.x) / 2, (here.y + near.p.y) / 2, (here.z + near.p.z) / 2)
    local d = v(here.x - near.p.x, 0, here.z - near.p.z)
    local l = math.max(0.1, math.sqrt(d.x * d.x + d.z * d.z))
    pcall(H.aimFreecam, mid + v(-d.z / l, 0, d.x / l) * 14 + v(0, 10, 0), mid)
  end
  T.log("SHOT %s", name)
end

local function zcTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - ZC.t
  local function go(ph) ZC.phase, ZC.t = ph, now end
  local here = T.carPos()
  if ZC.phase == "stars" then
    for _ = 1, ZC.stars do a.raiseWanted("test") end
    T.log("wanted %d (test)", a.getWanted())
    go("wait")
  elseif ZC.phase == "wait" then
    local n, nearest = 0, 1e9
    for i = 0, AIMAP.NumPolice - 1 do
      local c = AIMAP:Police(i)
      if c and c.Car and c.InPursuit then
        n = n + 1
        nearest = math.min(nearest, c.Car.Instance:GetMatrix():GetRow(3):Dist(here))
      end
    end
    if now - (ZC.logAt or 0) >= 2 then ZC.logAt = now; T.log("waiting: %d chasing, nearest %.0f m, stars %d", n, nearest, a.getWanted()) end
    if a.respawnPending() or (ZC.mode ~= "bust" and a.getWanted() == 0) then
      T.log("RESULT FAIL set-up: %s before the cops came", a.respawnPending() and "busted" or "the stars went")
      go("end")
      return
    end
    if n >= ZC.need and (nearest < 60 or dt > 40) then
      ZC.chasers = n
      zcShot("zc_chase")
      T.log("%d cop(s) chasing, nearest %.0f m, %.0f s after the stars", n, nearest, dt)
      if ZC.mode == "bust" then
        H.modCfg.bustTime = ZC.bustTime
        go("bust")
      else
        a.clearWanted("test: back to 0 stars")
        T.log("api.clearWanted: stars %d", a.getWanted())
        ZC.zeroAt = now
        go("watch")
      end
    elseif dt > 60 then
      T.log("RESULT FAIL set-up: %d cop(s) chasing after 60 s (wanted %d)", n, ZC.need)
      go("end")
    end
  elseif ZC.phase == "bust" then
    if a.getWanted() == 0 then
      T.log("stars 0 (%s), respawn %s", tostring(a.wantedStats().lostBy), tostring(a.respawnPending()))
      ZC.zeroAt = now
      go("watch")
    elseif dt > 60 then
      T.log("RESULT FAIL set-up: not busted in 60 s")
      go("end")
    end
  elseif ZC.phase == "watch" then
    local s = now - ZC.zeroAt
    if not ZC.shotZero and s > 1.0 then ZC.shotZero = true; zcShot("zc_zero") end
    if not ZC.shotLate and s > 12 then ZC.shotLate = true; zcShot("zc_late") end
    if now >= (ZC.next or 0) then
      ZC.next = now + 0.5
      local parts = {}
      local w = a.getWanted()
      for i = 0, AIMAP.NumPolice - 1 do
        local c = AIMAP:Police(i)
        if c and c.Car then
          local p = c.Car.Instance:GetMatrix():GetRow(3)
          local d = p:Dist(here)
          if c.InPursuit and w == 0 then
            ZC.on[i] = (ZC.on[i] or 0) + 0.5
            if ZC.on[i] > (ZC.max[i] or 0) then ZC.max[i] = ZC.on[i] end
          else
            ZC.on[i] = nil
          end
          if d < 400 and (c.InPursuit or d < 120) then
            parts[#parts + 1] = string.format("#%d %.0f m %s%s %.1f m/s", i, d, c.InPursuit and "PURSUIT on " or "idle",
                                              c.InPursuit and followed(c) or "", T.carSpeed(c.Car))
          end
        end
      end
      if now - (ZC.logAt or 0) >= 2 then
        ZC.logAt = now
        T.log("ZC +%.1fs stars %d, car %.1f m/s at %s | %s", s, w, T.carSpeed(), vs(here), #parts > 0 and table.concat(parts, "; ") or "no cop near")
      end
    end
    if s > 30 then
      local limit = (H.modCfg.stockChaseEnd or 6) + 2
      local worst, wi = 0, nil
      for i, m in pairs(ZC.max) do if m > worst then worst, wi = m, i end end
      local ws = a.wantedStats()
      T.log("RESULT %s 30 s at 0 stars after %s (%d chasing before): longest 0-star pursuit %.1f s%s (limit %.0f: stockChaseEnd %s + 2); stock chases called off %d",
            okf(worst <= limit), ZC.mode, ZC.chasers or 0, worst, wi and (" (cop #" .. wi .. ")") or "", limit,
            tostring(H.modCfg.stockChaseEnd), ws.stockEnded or 0)
      go("end")
    end
  elseif ZC.phase == "end" then
    if dt > 1.5 then T.quit() end
  end
end

local function zeroChase()
  return {
    gameBegins = function(T)
      local to = os.getenv("MODTOWN_TEST_TO") or ""
      if to == "" then to = "clear1" end
      ZC = { mode = to:match("^clear") and "clear" or to, stars = to == "clear3" and 3 or (to == "bust" and 2 or 1),
             need = to == "clear3" and 2 or 1, on = {}, max = {} }
      persist().useFile(false)
      local c = H.modCfg
      quietJobs(c)
      c.deliveries = false
      ZC.bustTime = c.bustTime
      c.bustTime = 999
      c.escapeTime, c.carSightLoseTime, c.sightLoseTime = 999, 999, 999
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T)
        T.log("le_zero_chase (%s): %d star(s), stockChaseEnd %s, copCooldown %s", ZC.mode, ZC.stars,
              tostring(H.modCfg.stockChaseEnd), tostring(H.modCfg.copCooldown))
        ZC.phase, ZC.t = "stars", os.clock()
      end },
    { from = 91, to = 1e9, each = function(T) if ZC.phase then zcTick(T) end end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.le_cargo_line = cargoLine()
  scenarios.le_drop_drive = dropDrive()
  scenarios.le_zero_chase = zeroChase()
end

return P
