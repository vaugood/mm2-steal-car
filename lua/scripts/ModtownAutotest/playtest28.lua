-------------------------------------------------------------------------------
-- Play-test 28 scenarios (playtest-28 branch, 2026-12-19): 0.3.8's chase
-- changes (sightLoseOffRoad, copFootCloseIn, starNeedsChase).
--
--   pt28_probe [to=<x>,<z>,<r>,<step>]
--       (also logs PATH lines: the AI paths through the area. sf pool:
--       path 388 runs over the sculpture at y 18, so roadDistance, which is
--       flat, reads 0-14 m in most of the pool, -000258)
--       a height map around a point (default the sf Ferry Building sculpture
--       pool, -160, -25, r 50, step 4): per row, the ground height (first
--       hit from 30 m down) and whether the cell is "off the road network"
--       (copsight.roadDistance > sightOffRoadDistance). Logs PROBE lines.
--
--   pt28_hide to=<stars>_<place>[_pin]
--       hiding on foot where cars can't go (sightLoseOffRoad). The car is
--       put by the place's start (a road spot in view), the ped gets out
--       (real E), is put at the start, the wanted level raised to <stars>;
--       once a chasing cop has seen it, the ped runs (real UP + SPACE,
--       heading set by the test) along the place's waypoints to its hiding
--       spot and stands there. Every second: sight, the lose count
--       (copsight lostFor), searched or not, the off-road time, the
--       nearest chasing cop, the bust timer, the stars. RESULT: how it
--       ended and the s unseen it took. Design: lost after sightLoseTime x
--       escapeScale / sightLoseOffRoad s unseen = 20 / 25 / 30 s at 1-3
--       stars, if no cop reaches where they last saw you. RESULT FAIL when
--       busted in the hiding spot or still wanted 2 x design + 10 s after
--       reaching it. _pin: the stars can't go up (maxWanted). _hold: busts
--       off, and once out of sight in the hiding spot every police car is
--       held where it is (isolates the lose rule: nobody comes, nobody
--       sees you; with the rule a held cop "gives up" on the last known
--       position after its re-routes, which counts as searched and stops
--       the off-road count while you stand where they last saw you). RESULT
--       ... lose count frozen: the longest run of seconds unseen off the
--       road with the count not growing. Control: cfg=sightLoseOffRoad:false.
--       Places: lot (sf place #11 from the east), park (London place #7,
--       city=london), pool (the sf sculpture pool).
--       Runs (logs in the playtest-28 worktree): park 1 star lost 20.7 s
--       after last seen, off-road count 20 s (-000310); park 1 star FROZEN
--       35 s, then busted (-000053: cop #10 235 m off "gives up" on the
--       last known position = searched); park _hold 1 / 3 stars FROZEN 39 /
--       62 s, still wanted (-001759, -001941); control park 1 star
--       sightLoseOffRoad:false frozen 28 s (-001559); park 1-3 stars busted
--       on the way in 3 of 6 (-000403, -001435, -001526); pool 2 / 3 stars
--       BUSTED in the pool 1.9 / 2.5 s after arriving, the cop drove in
--       (-001234, -001334), 1 star lost with the cop parked in the pool 15 m
--       off (-001009); lot 1-3 stars lost before arriving (normal search).
--
--   pt28_foot_dodge to=<tactic>[_<stars>][_london]
--       running from a cop in the open (copFootCloseIn): sf Ferry Building
--       plaza (London: a road spot by place #7), N stars (default 1),
--       wait for a chasing cop within 45 m that sees you, then run (real
--       UP + SPACE) with the heading set by the tactic, up to 60 s:
--         away   straight away from the nearest chasing cop
--         zig    away +-70 deg, switching every 2 s
--         juke   away; when the cop is within 9 m, 100 deg to one side for 1.2 s
--         stop   stand still (the control: bustDistanceFoot)
--       Runs into a wall (under 1 m in 1.5 s) turn 90 deg. RESULT: how it
--       ended (BUSTED / LOST / STILL WANTED) and when, cop distance median /
--       min, s seen, bust timer max, star changes, s of close-in steering,
--       the longest shadow (seen, 8-20 m). Measurement, no verdict.
--       Runs, 1 star: sf away STILL WANTED 60 s, cop on the plaza above
--       the pool 15-19 m off and seen for 22 s (-002649); sf away WASTED in
--       the bay at 40 s, the close-in cop overshot and was routed 300-470 m
--       off, you unseen 28 s and still wanted (-004422); sf zig BUSTED
--       28.4 s (hit by the cop, -002838); sf juke BUSTED 25.2 s at a wall
--       (-002954); sf stop BUSTED 6.8 s (-003109); London away STILL WANTED
--       60 s (close-in 33 s, -004524); London zig BUSTED 12.7 s (-004705);
--       London juke STILL WANTED 60 s, 6 jukes, bust timer max 1.91
--       (-004758). "Still running" 1 -> 2 at 39-41 s in all three 60 s runs.
--       (foot-chase-3) HIT lines say whether a cop (the nearest chasing one
--       within 6 m) or traffic hit you, and for a cop its speed, its speed
--       cap and your speed towards it the frame before; RESULT "hits N (by
--       cops M)".
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local function nearestChaser(c)
  local best
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit and not cop.IsDamagedOut then
      local p = cop.Car:GetICS():GetPosition()
      local d = p:Dist(c)
      if not best or d < best.d then best = { i = i, cop = cop, d = d, p = p } end
    end
  end
  return best
end

local function median(t)
  if #t == 0 then return -1 end
  local s = {}
  for k, x in ipairs(t) do s[k] = x end
  table.sort(s)
  return s[math.floor((#s + 1) / 2)]
end

local function groundY(x, z, top, bottom)
  for y = top or 30, (bottom or -10), -4 do
    local hit = PHYS:Collide(v(x, y, z), v(x, y - 4, z))
    if hit then return hit.Point.y end
  end
  return nil
end

-------------------------------------------------------------------------------
-- pt28_probe
-------------------------------------------------------------------------------
local PR = nil
local function probe()
  return {
    { at = 30, run = function(T)
        local a = {}
        for w in to():gmatch("[^,]+") do a[#a + 1] = tonumber(w) end
        PR = { x = a[1] or -160, z = a[2] or -25, r = a[3] or 50, step = a[4] or 4 }
        PR.row = PR.z - PR.r
        T.log("probe around (%.0f, %.0f) r %.0f step %.0f; columns x from %.0f", PR.x, PR.z, PR.r, PR.step, PR.x - PR.r)
        -- the AI map's paths through the area (what copsight.roadDistance measures to)
        for i = 0, AIMAP.NumPaths - 1 do
          local path = AIMAP:Path(i)
          local n = path and path.NumVerts or 0
          local near = false
          for k = 0, n - 1 do
            local q = path:GetCenterVertex(k)
            if flat(q, v(PR.x, 0, PR.z)) < PR.r then near = true end
          end
          if near then
            local pts = {}
            for k = 0, n - 1 do pts[#pts + 1] = vs(path:GetCenterVertex(k)) end
            T.log("PATH %d lanes %d/%d verts %d: %s", i, path:GetLaneCount(0), path:GetLaneCount(1), n, table.concat(pts, " "))
          end
        end
      end },
    { from = 31, to = 1e9, each = function(T, frame)
        if not PR or PR.done then return end
        local a = api()
        local hs, rs = {}, {}
        for x = PR.x - PR.r, PR.x + PR.r, PR.step do
          local y = groundY(x, PR.row)
          hs[#hs + 1] = y and string.format("%3.0f", y) or "  ."
          local okR, rd = pcall(a.copsight.roadDistance, v(x, y or 0, PR.row))
          rs[#rs + 1] = okR and string.format("%3.0f", rd) or "  ?"
        end
        T.log("PROBE z %6.1f h %s", PR.row, table.concat(hs, ""))
        T.log("PROBE z %6.1f r %s", PR.row, table.concat(rs, ""))
        PR.row = PR.row + PR.step
        if PR.row > PR.z + PR.r then PR.done = true; T.log("RESULT probe done"); PR.quitAt = frame + 30 end
      end },
    { from = 32, to = 1e9, each = function(T, frame) if PR and PR.quitAt and frame >= PR.quitAt then T.quit() end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt28_hide
-------------------------------------------------------------------------------
-- start: a road spot in view; car: where the car is put (on the road), its
-- heading; route: waypoints to the hiding spot (the last one); jump = true
-- on a waypoint taps LSHIFT there
local PLACES = {
  -- sf place #11 from the east (foot_seen_lost's passage): 90 m, the end
  -- 40 m from a lane
  lot = { city = "sf", start = v(-358.58, 23.46, 897.58), car = v(-352.0, 23.5, 903.0),
          route = { v(-446.85, 18.07, 880.02) } },
  -- London place #7 from the north (foot_seen_lost's passage): 95 m
  park = { city = "london", start = v(421.28, -0.15, 586.01), car = v(428.0, 0.0, 590.0),
           route = { v(421.28, 0.0, 491.01) } },
  -- sf Ferry Building sculpture pool (play-test 27's hiding place), from
  -- the plaza south-east of it: up the grass slope and down into the
  -- pool (play, logs\20261220-000624-play p6-p8), then its west part
  -- (copsight.roadDistance 19 m: path 388 runs over the sculpture)
  pool = { city = "sf", start = v(-125.0, 5.13, -53.0), car = v(-110.0, 3.0, -63.2),
           route = { v(-175.0, 5.15, -44.0), v(-186.0, 5.15, -36.0) } },
}

local HD = nil

-- (_hold) every police car held where it is (as pt27_star_unseen)
local function holdCops()
  HD.copAt = HD.copAt or {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local cics = cop.Car:GetICS()
      if not HD.copAt[i] then
        local m = cics:GetMatrix()
        local a, b, c, d = m:GetRow(0), m:GetRow(1), m:GetRow(2), m:GetRow(3)
        HD.copAt[i] = Matrix34(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, d.x, d.y, d.z)
      end
      cics:SetMatrix(HD.copAt[i])
      cics.Velocity, cics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
    end
  end
end

local function hdTick(T, frame)
  local a = api()
  local now = os.clock()
  local here = a.isOnFoot() and a.getPosition() or T.carPos()
  local w = a.wantedInfo()
  local c = nearestChaser(here)
  local st = a.copsight.state()
  local sstats = a.copsight.stats()
  if HD.phase == "wait" then
    if tostring(w.sight) == "seen" and c and c.d < 70 then
      T.log("seen: cop #%d chasing %.0f m off; run to the hiding spot (%d waypoints)", c.i, c.d, #HD.place.route)
      T.log("SHOT hd_seen")
      T.log("KEYS down SPACE")
      T.log("KEYS down UP")
      HD.phase, HD.t0, HD.wp, HD.next, HD.lastP, HD.lastPt = "run", now, 1, now + 1, here, now
    elseif now - HD.t > 75 then
      T.log("RESULT FAIL not seen by a chasing cop within 70 m in 75 s (wanted %d, nearest %s)", a.getWanted(),
            c and string.format("%.0f m", c.d) or "none")
      HD.phase, HD.quitAt = "end", frame + 30
    elseif a.getWanted() == 0 or a.respawnPending() then
      T.log("RESULT FAIL the chase ended before the run (%s)", tostring(a.respawnPending() or "lost"))
      HD.phase, HD.quitAt = "end", frame + 30
    end
    return
  end
  if HD.phase == "run" then
    local wp = HD.place.route[HD.wp]
    if flat(here, wp) < 2.0 then
      if HD.place.jumpAt == HD.wp then T.log("KEYS tap LSHIFT") end
      if HD.wp == #HD.place.route then
        T.log("KEYS release")
        T.log("at the hiding spot %s after %.1f s of running (road %.0f m); sight %s", vs(here), now - HD.t0,
              a.copsight.roadDistance(here), tostring(w.sight))
        T.log("SHOT hd_arrived")
        HD.phase, HD.t1, HD.next = "hide", now, now
        HD.ds, HD.maxBust, HD.lastSeenAt, HD.arrivedSeen = {}, 0, (tostring(w.sight) == "seen") and now or nil, tostring(w.sight)
        HD.offRoad0 = sstats.offRoadLose or 0
        return
      end
      HD.wp = HD.wp + 1
      wp = HD.place.route[HD.wp]
    end
    if a.isOnFoot() then a.setHeading(math.atan(wp.x - here.x, wp.z - here.z)) end
    if now - HD.lastPt >= 2 then
      if flat(here, HD.lastP) < 1.0 then
        T.log("KEYS release")
        T.log("RESULT FAIL stuck at %s on the way (waypoint %d, %.1f m off)", vs(here), HD.wp, flat(here, wp))
        T.log("SHOT hd_stuck")
        HD.phase, HD.quitAt = "end", frame + 60
        return
      end
      HD.lastP, HD.lastPt = here, now
    end
    if a.respawnPending() or a.getWanted() == 0 then
      T.log("KEYS release")
      T.log("RESULT FAIL the chase ended on the way in after %.1f s (%s, wanted %d)", now - HD.t0, tostring(a.respawnPending() or "lost"),
            a.getWanted())
      T.log("SHOT hd_runend")
      HD.phase, HD.quitAt = "end", frame + 60
    end
    if now >= HD.next then
      HD.next = now + 1
      T.log("run t %.0f at %s sight %s bust %.2f | nearest chasing %s", now - HD.t0, vs(here), tostring(w.sight), w.bustedFor or 0,
            c and string.format("#%d %.1f m", c.i, c.d) or "none")
    end
    return
  end
  if HD.phase == "hide" then
    local t = now - HD.t1
    if HD.hold and (HD.holding or tostring(w.sight) ~= "seen") then
      if not HD.holding then
        T.log("hold: out of sight at hide t %.1f, every police car held where it is from now (nearest chasing %s)", t,
              c and string.format("%.0f m", c.d) or "none")
        HD.holding = true
      end
      holdCops()
    end
    if tostring(w.sight) == "seen" then HD.lastSeenAt = now; HD.seenHidden = (HD.seenHidden or 0) + (now - (HD.prevT or now)) end
    HD.prevT = now
    if (w.bustedFor or 0) > HD.maxBust then HD.maxBust = w.bustedFor end
    if a.getWanted() > HD.stars then
      T.log("STAR %d -> %d at hide t %.1f: sight %s, nearest chasing %s", HD.stars, a.getWanted(), t, tostring(w.sight),
            c and string.format("%.0f m", c.d) or "none")
      HD.starUp = (HD.starUp or "") .. string.format(" %d->%d at %.0f s (%s)", HD.stars, a.getWanted(), t, tostring(w.sight))
      HD.stars = a.getWanted()
    end
    if now >= HD.next then
      HD.next = now + 1
      if c then HD.ds[#HD.ds + 1] = c.d end
      -- the lose count standing still while unseen off the road network
      local lf = st.lostFor or 0
      if tostring(w.sight) ~= "seen" and a.copsight.roadDistance(here) > (H.modCfg.sightOffRoadDistance or 15)
         and HD.prevLost and lf <= HD.prevLost + 0.01 then
        HD.frozen = (HD.frozen or 0) + 1
        HD.maxFrozen = math.max(HD.maxFrozen or 0, HD.frozen)
      else
        HD.frozen = 0
      end
      HD.prevLost = lf
      T.log("hide t %.0f stars %d sight %s | lostFor %.1f searched %s offRoadLose %.1f | road %.0f m | bust %.2f/%.2f | nearest chasing %s%s",
            t, a.getWanted(), tostring(w.sight), st.lostFor or -1, tostring(st.searched), (sstats.offRoadLose or 0) - HD.offRoad0,
            a.copsight.roadDistance(here), w.bustedFor or 0, w.bustTime or 0,
            c and string.format("#%d %.1f m", c.i, c.d) or "none", c and string.format(" at %s", vs(c.p)) or "")
      if math.floor(t) == 10 or math.floor(t) == 25 then T.log("SHOT hd_hide_%d", math.floor(t)) end
    end
    local design = H.modCfg.sightLoseTime * (H.modCfg.escapeScale[math.min(HD.stars0, 5)] or 1) /
                   (tonumber(H.modCfg.sightLoseOffRoad) or 0.5) -- (the control, false: the same limit)
    local ended = a.getWanted() == 0 or a.respawnPending() ~= nil
    if ended or t > 2 * design + 10 then
      local how = a.respawnPending() == "busted" and "BUSTED" or (a.getWanted() == 0 and ("LOST THEM (" .. tostring(w.lostBy) .. ")") or "STILL WANTED")
      local unseen = HD.lastSeenAt and (now - HD.lastSeenAt) or t
      T.log("SHOT hd_end")
      T.log("RESULT pt28_hide %s %d star(s): %s %.1f s after reaching the spot, %.1f s after last seen (design %.0f s unseen); seen %.1f s while hidden (on arrival: %s); searched %s; off-road count %.1f s; nearest chasing median %.0f m; bust timer max %.2f; stars %d -> %d%s",
            HD.name, HD.stars0, how, t, unseen, design, HD.seenHidden or 0, tostring(HD.arrivedSeen), tostring(st.searched),
            (sstats.offRoadLose or 0) - HD.offRoad0, median(HD.ds), HD.maxBust, HD.stars0, a.getWanted(), HD.starUp or "")
      T.log("RESULT pt28_hide lose count frozen: longest %d s unseen off the road with lostFor not growing", HD.maxFrozen or 0)
      if how == "BUSTED" then
        T.log("RESULT FAIL pt28_hide busted in the hiding spot %.0f m off the road", a.copsight.roadDistance(here))
      elseif how == "STILL WANTED" then
        T.log("RESULT FAIL pt28_hide still wanted %.0f s after reaching the hiding spot (design %.0f s unseen)", t, design)
      else
        T.log("RESULT ok pt28_hide lost them")
      end
      HD.phase, HD.quitAt = "end", frame + 60
    end
    return
  end
  if HD.phase == "end" and frame >= HD.quitAt then T.quit() end
end

local function hide()
  return {
    { at = 30, run = function(T)
        local stars = tonumber(to():match("^(%d)")) or 1
        local name = to():match("^%d_(%a+)") or "lot"
        local place = PLACES[name]
        if not place then T.log("RESULT FAIL no place '%s'", name); T.quit(); return end
        HD = { stars0 = stars, stars = stars, name = name, place = place }
        if to():find("pin") then H.modCfg.maxWanted = stars; T.log("stars pinned at %d", stars) end
        if to():find("hold") then
          -- isolates the lose rule: no busts, and once you're out of sight
          -- in the hiding spot no cop moves (none comes, none sees you)
          HD.hold = true
          H.modCfg.bustTime = 999
          T.log("hold: busts off; police held once you're out of sight in the hiding spot")
        end
        local first = place.route[1]
        local h = math.atan(place.start.x - place.car.x, place.start.z - place.car.z)
        local gy = groundY(place.car.x, place.car.z, place.car.y + 20, place.car.y - 20) or place.car.y
        pcall(H.CJ.placeCar, v(place.car.x, gy + 0.5, place.car.z), v(math.sin(h), 0, math.cos(h)))
        T.log("pt28_hide %s at %d star(s): car put at %s; start %s, hiding spot %s (%.0f m)", name, stars, vs(place.car),
              vs(place.start), vs(place.route[#place.route]), flat(place.start, place.route[#place.route]))
        HD.h0 = math.atan(first.x - place.start.x, first.z - place.start.z)
      end },
    { at = 70, run = function(T) T.log("KEYS tap E") end },
    { at = 130, run = function(T)
        local a = api()
        if not a.isOnFoot() then T.log("RESULT FAIL not on foot after E"); T.quit(); return end
        a.placePed(HD.place.start, HD.h0)
        for _ = 1, HD.stars0 do a.raiseWanted("test") end
        HD.stars = a.getWanted()
        T.log("ped at %s (road %.0f m), wanted %d; hiding spot road distance %.0f m", vs(a.getPosition()),
              a.copsight.roadDistance(a.getPosition()), a.getWanted(), a.copsight.roadDistance(HD.place.route[#HD.place.route]))
        HD.phase, HD.t = "wait", os.clock()
      end },
    { from = 131, to = 1e9, each = function(T, frame) if HD and HD.phase then hdTick(T, frame) end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt28_foot_dodge
-------------------------------------------------------------------------------
local DG = nil
local DG_START = { sf = v(-81.1, 0.6, 27.4), london = v(421.28, -0.15, 586.01) }
local DG_CAR = { sf = { v(-75.4, 0.9, 28.7), v(-0.82, 0, 0.57) }, london = { v(428.0, 0.5, 590.0), v(-0.8, 0, -0.6) } }

local function dgTick(T, frame)
  local a = api()
  local now = os.clock()
  local here = a.isOnFoot() and a.getPosition() or T.carPos()
  local w = a.wantedInfo()
  local c = nearestChaser(here)
  if DG.phase == "wait" then
    if c and c.d < 45 and tostring(w.sight) == "seen" then
      T.log("cop #%d chasing %.0f m off, seen: tactic %s for up to 60 s", c.i, c.d, DG.tactic)
      T.log("SHOT dg_spotted")
      if DG.tactic ~= "stop" then T.log("KEYS down SPACE"); T.log("KEYS down UP") end
      DG.phase, DG.t0, DG.next, DG.lastP, DG.lastPt = "run", now, now + 1, here, now
      DG.ds, DG.seenAt, DG.seen, DG.maxBust, DG.stars0, DG.zig, DG.zigAt, DG.turnAdd = {}, {}, 0, 0, w.stars, 1, now + 2, 0
    elseif now - DG.t > 60 or a.getWanted() == 0 then
      T.log("RESULT FAIL no chasing cop within 45 m that sees you in 60 s (wanted %d, nearest %s)", a.getWanted(),
            c and string.format("%.0f m", c.d) or "none")
      DG.phase, DG.quitAt = "end", frame + 30
    end
    return
  end
  if DG.phase == "run" then
    local t = now - DG.t0
    if DG.tactic ~= "stop" and a.isOnFoot() then
      local h = a.getHeading()
      if c then h = math.atan(here.x - c.p.x, here.z - c.p.z) end
      if DG.tactic == "zig" then
        if now >= DG.zigAt then DG.zig, DG.zigAt = -DG.zig, now + 2 end
        h = h + DG.zig * math.rad(70)
      elseif DG.tactic == "juke" then
        if c and c.d < 9 and not DG.jukeUntil and now > (DG.jukeNext or 0) then
          DG.jukeUntil, DG.jukeSide, DG.jukes = now + 1.2, -(DG.jukeSide or -1), (DG.jukes or 0) + 1
          DG.jukeH = h + DG.jukeSide * math.rad(100)
        end
        if DG.jukeUntil then
          h = DG.jukeH
          if now > DG.jukeUntil then DG.jukeUntil, DG.jukeNext = nil, now + 1.5 end
        end
      end
      if now - DG.lastPt >= 1.5 then
        if flat(here, DG.lastP) < 1.0 then DG.turnAdd = DG.turnAdd + math.rad(90); DG.walls = (DG.walls or 0) + 1 end
        DG.lastP, DG.lastPt = here, now
      end
      a.setHeading(h + DG.turnAdd)
    end
    if (w.bustedFor or 0) > DG.maxBust then DG.maxBust = w.bustedFor end
    -- (foot-chase-2) hits: the health drops (mm2.log is cut short at quit,
    -- so its "hit by" lines can be missing; seen in a screenshot, Health 79)
    local okH, hp = pcall(a.getHealth)
    if okH and type(hp) == "number" then
      if DG.hp and hp < DG.hp - 0.5 then
        DG.hits = (DG.hits or 0) + 1
        -- (foot-chase-3) by a cop (nearest chasing within 6 m) or traffic;
        -- the cop's speed, its speed cap, and your speed towards it
        local extra = ""
        if c and c.d < 6 then
          DG.copHits = (DG.copHits or 0) + 1
          local okV, cv = pcall(function() return c.cop.Car:GetICS().Velocity end)
          local okC, cap = pcall(function() return c.cop.SpeedCap end)
          -- (the frame before: the hit knocks you back)
          local fv = DG.lastP2 and DG.curP2 and DG.curT2 > DG.lastT2 and
                     v((DG.curP2.x - DG.lastP2.x) / (DG.curT2 - DG.lastT2), 0, (DG.curP2.z - DG.lastP2.z) / (DG.curT2 - DG.lastT2)) or nil
          local tw = 0
          if fv then tw = (fv.x * (c.p.x - here.x) + fv.z * (c.p.z - here.z)) / math.max(0.1, c.d) end
          extra = string.format(" (cop: speed %.1f m/s, cap %s; you %.1f m/s towards it)",
                                okV and math.sqrt(cv.x * cv.x + cv.z * cv.z) or -1, okC and string.format("%.1f", cap) or "?", tw)
        end
        T.log("HIT at t %.1f: health %.0f -> %.0f; nearest chasing %s%s", t, DG.hp, hp, c and string.format("#%d %.1f m", c.i, c.d) or "none", extra)
      end
      DG.hp = hp
      DG.lastP2, DG.lastT2 = DG.curP2, DG.curT2
      DG.curP2, DG.curT2 = here, now
    end
    if now >= DG.next then
      DG.next = now + 1
      if c then DG.ds[#DG.ds + 1] = c.d; DG.seenAt[#DG.ds] = tostring(w.sight) == "seen" end
      if tostring(w.sight) == "seen" then DG.seen = DG.seen + 1 end
      if a.getWanted() ~= (DG.lastStars or DG.stars0) then
        DG.starLog = (DG.starLog or "") .. string.format(" %d->%d at %.0f s", DG.lastStars or DG.stars0, a.getWanted(), t)
        DG.lastStars = a.getWanted()
      end
      -- close-in steering this second (copSteerStats.footClose: frames a cop was sent past you)
      local okS, ss = pcall(a.copSteerStats)
      local fc = okS and ss and ss.footClose or 0
      local dfc = fc - (DG.fc or fc)
      DG.fc = fc
      if dfc > 0 then DG.closeSecs = (DG.closeSecs or 0) + 1 end
      T.log("t %.0f at %s (road %.0f m) wanted %d sight %s bust %.2f/%.2f speed %.1f | nearest chasing %s%s | close-in frames %d", t, vs(here),
            a.copsight.roadDistance(here), w.stars, tostring(w.sight), w.bustedFor or 0, w.bustTime or 0, w.footSpeed or 0,
            c and string.format("#%d %.1f m", c.i, c.d) or "none", c and string.format(" at %s", vs(c.p)) or "", dfc)
      if DG.seen == 3 or math.floor(t) == 10 then T.log("SHOT dg_run_%d", math.floor(t)) end
    end
    local ended = a.getWanted() == 0 or a.respawnPending() ~= nil
    if ended or t > 60 then
      T.log("KEYS release")
      local how = a.respawnPending() == "busted" and "BUSTED" or (a.getWanted() == 0 and ("LOST THEM (" .. tostring(w.lostBy) .. ")") or "STILL WANTED")
      local mn = 1e9
      for _, d in ipairs(DG.ds) do mn = math.min(mn, d) end
      local sh, shMax = 0, 0
      for k, d in ipairs(DG.ds) do
        if d >= 8 and d <= 20 and DG.seenAt[k] then sh = sh + 1; shMax = math.max(shMax, sh) else sh = 0 end
      end
      T.log("RESULT pt28_foot_dodge %s %s %d star(s): %s after %.1f s; nearest chasing median %.1f m, min %.1f; seen %d s; bust timer max %.2f; walls %d; jukes %d; close-in %d s; longest shadow (seen, 8-20 m) %d s; hits %d (by cops %d) (health %.0f); stars%s",
            DG.city, DG.tactic, DG.stars0, how, t, median(DG.ds), mn == 1e9 and -1 or mn, DG.seen, DG.maxBust, DG.walls or 0, DG.jukes or 0,
            DG.closeSecs or 0, shMax, DG.hits or 0, DG.copHits or 0, DG.hp or -1, DG.starLog or " unchanged")
      T.log("SHOT dg_end")
      DG.phase, DG.quitAt = "end", frame + 60
    end
    return
  end
  if DG.phase == "end" and frame >= DG.quitAt then T.quit() end
end

local function dodge()
  return {
    { at = 30, run = function(T)
        local city = to():find("london") and "london" or "sf"
        DG = { tactic = to():match("^(%a+)") or "away", stars = tonumber(to():match("_(%d)")) or 1, city = city }
        if DG.tactic == "london" then DG.tactic = "away" end
        local cp = DG_CAR[city]
        local gy = groundY(cp[1].x, cp[1].z, cp[1].y + 20, cp[1].y - 20) or cp[1].y
        pcall(H.CJ.placeCar, v(cp[1].x, gy + 0.5, cp[1].z), cp[2])
        T.log("pt28_foot_dodge %s tactic %s, %d star(s)", city, DG.tactic, DG.stars)
      end },
    { at = 70, run = function(T) T.log("KEYS tap E") end },
    { at = 130, run = function(T)
        local a = api()
        if not a.isOnFoot() then T.log("RESULT FAIL not on foot after E"); T.quit(); return end
        a.placePed(DG_START[DG.city], 0)
        for _ = 1, DG.stars do a.raiseWanted("test") end
        T.log("ped at %s, wanted %d", vs(a.getPosition()), a.getWanted())
        DG.phase, DG.t = "wait", os.clock()
      end },
    { from = 131, to = 1e9, each = function(T, frame) if DG and DG.phase then dgTick(T, frame) end end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pt28_probe = probe()
  scenarios.pt28_hide = hide()
  scenarios.pt28_foot_dodge = dodge()
end

return P
