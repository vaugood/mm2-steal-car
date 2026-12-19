-------------------------------------------------------------------------------
-- Play-test 26 fixes (chase-fixes branch, 2026-12-19). The wall spin and
-- the order census are in playtest26.lua; these two are new.
--
--   cf_water_grace
--       sf, 3 stars: the car is dropped into the bay (as water_reset) with
--       the nearest chasing cop held on the kerb ~9 m from the reset spot
--       the mod chose, until the game's water reset puts the car there.
--       Then 9 s parked (no keys), logging every 0.25 s the bust timer, the
--       grace left and the nearest chasing cop. RESULT FAIL when the bust
--       timer starts within 3 s of the reset (the play-test: busted ~2 s
--       after it); a second RESULT line says whether the cop was within
--       bustDistance after the reset (else the run shows nothing). Control:
--       cfg=bustResetGrace:0 must FAIL. Shots wg_water, wg_reset, wg_end.
--
--   cf_wanted_line
--       The stars line with a job route (play-test 26: "WANTED ***--  Left
--       80 m - drop-off", "Sharp right now - drop-off": no distance). A hot
--       order for the car you drive (its garage is named after the stars),
--       busts and escapes off (to=<garage>: the order's garage, default
--       downtown, the longest sf name); the car is put at the start and on each
--       garage's approach (far from the ordered garage) and driven 4 s
--       (real UP) at each, the line read every 0.25 s; the last spot again
--       with the small HUD map on. RESULT FAIL when a line names the garage
--       with no distance after it although the shortest form with it (bare
--       turn word, name, distance) fits the room after the stars. Control:
--       cfg=jobLineKeepDist:false.
--       Shots wl_<n> (one per spot).
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

local function carMatrix(pos, f)
  return Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, pos.x, pos.y, pos.z)
end

-- the nearest chasing cop: { i, cop, d } or nil
local function nearestChaser(c)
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

-------------------------------------------------------------------------------
-- cf_water_grace
-------------------------------------------------------------------------------
local WG = nil
local DROP = v(-575, 1.0, -835)

local function holdCop(cop, pos, f)
  local ics = cop.Car:GetICS()
  ics:SetMatrix(carMatrix(pos, f))
  ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
  pcall(function()
    local r = Level:FindRoomId(pos, cop.Car.Instance.CurrentRoom or 0)
    if r and r > 0 then Level:MoveToRoom(cop.Car.Instance, r) end
  end)
end

local function wgTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - WG.t
  local function go(ph) WG.phase, WG.t = ph, now end
  if WG.phase == "wanted" then
    a.raiseWanted("test"); a.raiseWanted("test"); a.raiseWanted("test")
    T.log("3 stars (wanted %d); car at %s", a.getWanted(), vs(T.carPos()))
    go("cop")
  elseif WG.phase == "cop" then
    local c = nearestChaser(T.carPos())
    if c then T.log("cop #%d chasing, %.0f m off", c.i, c.d); go("drop")
    elseif dt > 20 then T.log("RESULT FAIL no cop chased in 20 s"); go("end") end
  elseif WG.phase == "drop" then
    -- (a vehCar:Reset at the spot, the reset spot put back after: water_reset)
    local sim = Player.Car.CarSim
    local r = sim.ResetPosition
    local keep = v(r.x, r.y, r.z)
    sim.ResetPosition = DROP
    Player.Car:Reset()
    sim.ResetPosition = keep
    Player.Car:GetICS():SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, DROP.x, DROP.y, DROP.z))
    T.log("car dropped into the bay at %s", vs(DROP))
    WG.last = T.carPos()
    go("sink")
  elseif WG.phase == "sink" then
    local c = T.carPos()
    local st = a.carWaterStats()
    if st.lastSpot and not WG.spot then
      WG.spot, WG.fwd = st.lastSpot, st.lastFwd
      local c0 = nearestChaser(c)
      WG.copI = c0 and c0.i
      T.log("the mod's reset spot %s facing (%.2f, %.2f); cop #%s held 9 m along the kerb from it", vs(WG.spot), WG.fwd.x, WG.fwd.z,
            tostring(WG.copI))
    end
    if WG.spot and WG.copI then
      -- held on the kerb ahead of the spot, facing it, until the reset
      local cop = AIMAP:Police(WG.copI)
      if cop and cop.Car then holdCop(cop, WG.spot + WG.fwd * 9 + v(0, 0.1, 0), WG.fwd * -1) end
    end
    if dt > 1.5 and not WG.shotWater then WG.shotWater = true; T.log("SHOT wg_water") end
    if WG.last and flat(c, WG.last) > 30 then
      WG.resetAt, WG.next, WG.maxEarly, WG.firstBust, WG.minD = now, now, 0, nil, 1e9
      T.log("the game reset the car after %.1f s: from %s to %s (%.1f m from the mod's spot)", dt, vs(WG.last), vs(c),
            WG.spot and flat(c, WG.spot) or -1)
      go("watch")
      return
    end
    WG.last = c
    if dt > 15 then T.log("RESULT FAIL no water reset within 15 s"); go("end") end
  elseif WG.phase == "watch" then
    local w = a.wantedInfo()
    local since = now - WG.resetAt
    local c = nearestChaser(T.carPos())
    local d = c and c.d or 1e9
    if since < 3.0 and d < WG.minD then WG.minD = d end
    if (w.bustedFor or 0) > 0 and since < 3.0 and (w.bustedFor or 0) > WG.maxEarly then WG.maxEarly = w.bustedFor end
    if a.respawnPending() == "busted" and not WG.firstBust then
      WG.firstBust = since
      T.log("BUSTED %.1f s after the reset", since)
    end
    if now >= WG.next then
      WG.next = now + 0.25
      T.log("t %.2f wanted %d bust %.2f x%.2f grace %.1f still %s | nearest chasing %s", since, w.stars, w.bustedFor or 0, w.bustRate or 1,
            w.grace or 0, tostring(w.still), c and string.format("#%d %.1f m", c.i, c.d) or "none")
    end
    if since > 0.7 and not WG.shotReset then WG.shotReset = true; T.log("SHOT wg_reset") end
    if since > 9 or (WG.firstBust and since > WG.firstBust + 1.5) then
      T.log("SHOT wg_end")
      local early = WG.maxEarly > 0 or (WG.firstBust and WG.firstBust < 3.0)
      T.log("RESULT %s no bust in the first 3 s after the water reset: bust timer peaked at %.2f s then%s (bustResetGrace %s, grace runs %s)",
            early and "FAIL" or "ok", WG.maxEarly, WG.firstBust and string.format(", BUSTED %.1f s after the reset", WG.firstBust) or ", not busted",
            tostring(H.modCfg.bustResetGrace), tostring(a.wantedInfo().graceStats and a.wantedInfo().graceStats.graces))
      T.log("RESULT %s setup: nearest chasing cop %.1f m from the car in the first 3 s (bustDistance %.0f)",
            WG.minD < H.modCfg.bustDistance and "ok" or "FAIL", WG.minD, H.modCfg.bustDistance)
      go("end")
    end
  elseif WG.phase == "end" then
    if dt > 1.5 then T.quit() end
  end
end

local function waterGrace()
  return {
    gameBegins = function(T)
      WG = {}
      persist().useFile(false)
      local c = H.modCfg
      c.carJobFirstDelay = 999
      c.taxiFares, c.deliveries, c.getaways = false, false, false
      c.starEvery = 1e9
      c.escapeTime, c.carSightLoseTime = 999, 999 -- (no escape: the bust is under test)
      return false
    end,
    { at = 30, run = function(T)
        if Level.Name ~= "sf" then T.log("RESULT FAIL cf_water_grace is sf only (the bay)"); T.quit(); return end
        H.placeOnOpenRoad(T)
      end },
    { at = 90, run = function(T) WG.phase, WG.t = "wanted", os.clock() end },
    { from = 91, to = 1e9, each = function(T) if WG.phase then wgTick(T) end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- cf_wanted_line
-------------------------------------------------------------------------------
local WL = nil

-- the job's part of the stars line ("" when none)
local function jobPart(line)
  line = (line or ""):gsub("%s+$", "")
  local rest = line:match("^[A-Z ]*[%*%-]+%s%s(.*)$")
  return rest or ""
end

local function wlCheck(T, line)
  local job = jobPart(line)
  if job == "" then return end
  WL.n = WL.n + 1
  if WL.seen[job] then return end
  WL.seen[job] = true
  local label = WL.label
  local named = label and job:lower():find(label:lower(), 1, true)
  local withDist = job:find("%d+ m$") or job:find("here$")
  local bad = named and not withDist
  local why = ""
  if bad then
    -- (no room even so: the small HUD map on, a long name; not a fail)
    -- the shortest line with the distance: the bare turn word, the name, the
    -- distance of the guide shown (route.lua), against the room after the stars
    local ok, minLen, room = pcall(function()
      local g = api().jobs.route.state().shown
      local max = require("scripts/ModtownMadness/hudline").lineMax(H.modCfg.jobLineMax or 40)
      local room = max - (max < (H.modCfg.jobLineMax or 40) and 7 or 14)
      local w = tostring(g and g.word or "Left"):gsub("^Sharp (%a)", string.upper):gsub("^Slight (%a)", string.upper)
      if w == "Turn round" then w = "U-turn" end
      local dist = string.format("%d m", math.floor((g and g.total or 0) / 10 + 0.5) * 10)
      return #(w .. " - " .. label .. " " .. dist), room
    end)
    if ok and minLen > room then bad, why = false, string.format(" (no room: %d characters needed, %d left)", minLen, room); WL.noRoom = WL.noRoom + 1 end
  end
  T.log("line '%s' (%d characters): %s%s", line:gsub("%s+$", ""), #line:gsub("%s+$", ""), bad and "NO DISTANCE" or "ok", why)
  if bad then WL.bad[#WL.bad + 1] = job else WL.good = WL.good + 1 end
end

local function wlTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - WL.t
  local function go(ph) WL.phase, WL.t = ph, now end
  if WL.phase == "order" then
    local model = string.lower(tostring(a.getCarName()))
    local ok = a.jobs.postOrder(model, { hot = true })
    local o = a.jobs.order()
    -- the garage named after the stars: to=<name> (default "downtown", the
    -- longest name in sf; London's own when it has none of that name)
    local want = os.getenv("MODTOWN_TEST_TO") or ""
    if want == "" then want = "downtown" end
    for _, g in ipairs(a.jobs.garages() or {}) do if o and g.name == want then o.garage = g end end
    WL.label = o and o.garage and o.garage.name
    T.log("hot order for %s posted (%s): garage '%s'", model, tostring(ok), tostring(WL.label))
    go("stars")
  elseif WL.phase == "stars" then
    if a.getWanted() > 0 then
      T.log("wanted %d", a.getWanted())
      WL.spots = { { name = "start", pos = WL.start, dir = WL.startDir } }
      for _, g in ipairs(a.jobs.garages() or {}) do
        if g.name ~= WL.label then
          local lane, dir = H.CJ.approachLine(g)
          if lane then WL.spots[#WL.spots + 1] = { name = g.name, pos = lane - dir * 40, dir = dir } end
        end
      end
      local last = WL.spots[#WL.spots]
      WL.spots[#WL.spots + 1] = { name = last.name .. " (map on)", pos = last.pos, dir = last.dir, map = true }
      WL.k = 1
      go("hop")
    elseif dt > 5 then T.log("RESULT FAIL no stars 5 s after the hot order"); go("end") end
  elseif WL.phase == "hop" then
    local s = WL.spots[WL.k]
    if not s then
      T.log("RESULT %s stars line names the garage with its distance: %d distinct lines ok (%d with no room for it), %d without the distance where it fit (%d samples)%s",
            #WL.bad == 0 and WL.good > 0 and "ok" or "FAIL", WL.good, WL.noRoom, #WL.bad, WL.n,
            #WL.bad > 0 and (": " .. table.concat(WL.bad, " | ")) or "")
      H.CJ.setMap(0)
      go("end")
      return
    end
    H.CJ.setMap(s.map and 1 or 0)
    pcall(H.CJ.placeCar, s.pos, s.dir)
    T.log("spot %d (%s): car at %s", WL.k, s.name, vs(T.carPos()))
    WL.next = now
    go("settle")
  elseif WL.phase == "settle" then
    if dt > 1.5 then T.log("KEYS down UP"); go("drive") end
  elseif WL.phase == "drive" then
    if now >= WL.next then WL.next = now + 0.25; wlCheck(T, a.wantedInfo().hud) end
    if dt > 2.5 and not WL.shot then WL.shot = true; T.log("SHOT wl_%d", WL.k) end
    if dt > 4 then
      T.log("KEYS up UP")
      WL.k, WL.shot = WL.k + 1, false
      go("hop")
    end
  elseif WL.phase == "end" then
    if dt > 1.5 then T.quit() end
  end
end

local function wantedLine()
  return {
    gameBegins = function(T)
      WL = { n = 0, seen = {}, bad = {}, good = 0, noRoom = 0 }
      persist().useFile(false)
      local c = H.modCfg
      c.carJobFirstDelay = 999
      c.taxiFares, c.deliveries, c.getaways = false, false, false
      c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
      c.starEvery, c.bustTime = 1e9, 999
      c.escapeTime, c.carSightLoseTime, c.sightLoseTime = 999, 999, 999
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T)
        WL.start = T.carPos()
        local f = Player.Car.Instance:GetMatrix():GetRow(2)
        local l = math.sqrt(f.x * f.x + f.z * f.z)
        WL.startDir = v(-f.x / l, 0, -f.z / l)
        WL.phase, WL.t = "order", os.clock()
      end },
    { from = 91, to = 1e9, each = function(T) if WL.phase then wlTick(T) end end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.cf_water_grace = waterGrace()
  scenarios.cf_wanted_line = wantedLine()
end

return P
