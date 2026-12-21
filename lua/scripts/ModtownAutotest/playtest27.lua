-------------------------------------------------------------------------------
-- Play-test 27 scenarios (playtest-27 branch, 2026-12-19). Each repeats a
-- finding from play (logs\20261219-*-play in the playtest-27 worktree).
--
--   pt27_foot_open [to=<seconds of running>]
--       sf play (logs\20261219-123915-play p57-p66): on foot at the Ferry
--       Building police respawn (-81, 0.6, 27), 1 star; a chasing cop
--       came, the ped sprinted (UP + SPACE) across the open plaza to the
--       south-west. The cop drove over the plaza after it and sat 11-14 m
--       behind for 20 s+: never close enough to bust a running ped
--       (bustDistanceFootMoving 7 m), never out of sight, so the chase
--       could only end when the ped stopped (bust) or reached the
--       sculpture (a cop can't follow). The scenario puts the ped there,
--       raises 1 star, waits for a chasing cop within 45 m that sees it,
--       then runs (real UP + SPACE, heading set by the test) back and
--       forth between two points on the plaza for to= s (default 30),
--       logging every second the nearest chasing cop, sight, bust timer,
--       stars. Route: south-west across the plaza and on (straight; a first
--       version ran back and forth, and turning back ran into the cop:
--       busted at once, -130444). RESULT lines: how it ended, median / min /
--       max distance to the nearest chasing cop, seconds seen, the longest
--       run of seconds "shadowed" (seen, cop 8-20 m off). RESULT FAIL when
--       shadowed 8 s+ in a row: too far to bust a running ped
--       (bustDistanceFootMoving 7 m), too near and in view to lose.
--       Runs: BUG 18 / 10 / 18 s (-131407, -131528, -134627); control
--       cfg=bustDistanceFootMoving:15 busted 26 s in, 6 s (-140429).
--       (pt27-fixes: RESULT FAIL / ok; the fix is copFootCloseIn, control
--       cfg=copFootCloseIn:false)
--       (foot-chase-3) the per-second lines also give your speed, the
--       nearest chasing cop's position and close-in frames that second; the
--       RESULT your median speed (the man runs ~7.2 m/s, the woman ~5.7)
--
--   pt27_star_unseen [to=seen]
--       (to=seen, pt27-fixes: the other side of the rule: the car stays
--       where it is, the cops come and stay by it, busts held off; RESULT
--       FAIL unless a star is added within 80 s: the first cop takes ~15 s to come)
--       sf play (logs\20261219-133118-play p63-p84): a getaway (2 stars),
--       the car put near its drop-off with `near getaway drop` (1.1 km from
--       the cops, none within 300 m), stopped there: unseen 15 s, then
--       "Still running" and a third star (p84). main.lua adds a star after
--       starEvery (40 s) at one level whatever happens: seen or not, cops
--       near or not. On foot too: hidden in the sculpture's pool, unseen,
--       1 -> 2 stars ("Still running", -123915-play p68). So any escape that
--       takes over 40 s ends at a higher level, and losing them gets
--       longer (escape and lose times x1.25 / x1.5). The scenario: sf open
--       road, 1 star; once a cop chases, the car is put 1.1 km off at
--       (-1301.9, 50.9, -155.4) and held there (velocity zeroed every frame),
--       every police car held where it was then (so none comes near or sees
--       you: this checks the star rule alone), 55 s. Every second: stars,
--       sight, nearest chasing cop. RESULT FAIL when a star is added while
--       unseen for 10 s+ with no chasing cop within 200 m. Control
--       cfg=starEvery:1000 (no star added). Runs: BUG -134757 (1 -> 2 at
--       40.1 s, unseen 40 s), control ok -135328. (pt27-fixes: RESULT FAIL /
--       ok; the fix is starNeedsChase, control cfg=starNeedsChase:false)
--
--   pt27_pick_dist [to=taxi]
--       Play: the line 2 distance to a waiting contact or fare is 15-30 m
--       more than the way there when you are close: London taxi (-131738-
--       play p15-p19) "Fare waiting 40 m ahead" with the fare 26 m ahead,
--       "30 m ahead left" at 14-15 m, "30 m ahead" at 10 m; London getaway
--       (-132246-play p7) "Turn round - getaway job 280 m" with the contact
--       27 m ahead on your side of the road; sf getaway (-133118-play
--       p57-p60) "Getaway job 50 m ahead" at 19 m, "40 m ahead" at 10-11 m
--       (route total 41 m, the car "13.9 m off" its edge). You stop where
--       the line says 40 m and are already past. The scenario waits for an
--       offer (offerNow; to=taxi: a fare, run it with car=vpcab
--       city=london), then puts the car on the
--       contact's approach lane (as play.ps1's `near`) 100, 70, 50, 35, 25
--       and 15 m before the kerb, held still 2 s at each, and reads line 2.
--       RESULT per spot: the number shown, the straight distance to the
--       kerb. Then driven in as in play: from 120 m (real UP), braking (real
--       DOWN) from 35 m, line 2 read every 0.25 s (DRIVE lines). RESULT FAIL
--       (pt27-fixes; was BUG at 15 m+ over) when, within 50 m, the shown
--       number is more than PD_TOL (8) m off the distance
--       along the lane, or the line says "Turn round"/"U-turn" on the
--       approach lane. (Placed and held still the number is 5-10 m over:
--       rounded up, -135705 / -135848; at 50 m line 2 is the car order's,
--       the offer has it within carJobOfferNear 40 m.) Runs: sf getaway
--       BUG driving in (30 m: "50 m ahead", -140105); London getaway ok
--       (-140226); London taxi BUG parked +15 m at every spot and 41 m
--       driving in read "70 m ahead left" (-140333).
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

-- the nearest chasing cop: { i, cop, d } or nil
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

-------------------------------------------------------------------------------
-- pt27_foot_open
-------------------------------------------------------------------------------
local FO = nil
local FO_START = v(-81.1, 0.6, 27.4)
local FO_ROUTE = { v(-95, 0, 8), v(-126, 0, -36), v(-150, 0, -70), v(-170, 0, -98) }

local function foTick(T, frame)
  local a = api()
  local now = os.clock()
  local here = a.isOnFoot() and a.getPosition() or T.carPos()
  local w = a.wantedInfo()
  local c = nearestChaser(here)
  if FO.phase == "wait" then
    if c and c.d < 45 and tostring(w.sight) == "seen" then
      T.log("cop #%d chasing %.0f m off, sight %s: run (UP + SPACE) for %.0f s", c.i, c.d, tostring(w.sight), FO.runFor)
      T.log("SHOT fo_spotted")
      T.log("KEYS down SPACE")
      T.log("KEYS down UP")
      FO.phase, FO.t0, FO.next, FO.wp = "run", now, now + 1, 1
      FO.ds, FO.seen, FO.n, FO.maxBust, FO.stars0 = {}, 0, 0, 0, w.stars
    elseif now - FO.t > 60 then
      T.log("RESULT FAIL no chasing cop within 45 m that sees you in 60 s (wanted %d, nearest %s)", a.getWanted(),
            c and string.format("%.0f m", c.d) or "none")
      FO.phase, FO.quitAt = "end", frame + 30
    end
    return
  end
  if FO.phase == "run" then
    local t = now - FO.t0
    local wp = FO_ROUTE[FO.wp]
    if flat(here, wp) < 3 then
      if FO.wp == #FO_ROUTE then FO.arrived = true end
      FO.wp = math.min(FO.wp + 1, #FO_ROUTE)
      wp = FO_ROUTE[FO.wp]
    end
    if a.isOnFoot() then a.setHeading(math.atan(wp.x - here.x, wp.z - here.z)) end
    if (w.bustedFor or 0) > FO.maxBust then FO.maxBust = w.bustedFor end
    if now >= FO.next then
      FO.next = now + 1
      FO.n = FO.n + 1
      if c then FO.ds[#FO.ds + 1] = c.d end
      -- shadowed: seen, a chasing cop 8-20 m off (too far to bust a running ped, too near to lose)
      if c and c.d >= 8 and c.d <= 20 and tostring(w.sight) == "seen" then
        FO.shadow = (FO.shadow or 0) + 1
        FO.maxShadow = math.max(FO.maxShadow or 0, FO.shadow)
      else
        FO.shadow = 0
      end
      if flat(here, FO.lastP or here) < 1.0 and t > 2 then FO.stuck = (FO.stuck or 0) + 1 else FO.stuck = 0 end
      FO.lastP = here
      if tostring(w.sight) == "seen" then FO.seen = FO.seen + 1 end
      local okR, road = pcall(function() return a.copsight.roadDistance(here) end)
      -- (foot-chase-3) your speed over the last second, the cop's position
      -- and close-in frames this second (copSteerStats.footClose)
      local spd = FO.prevP and flat(here, FO.prevP) or 0
      FO.prevP = here
      FO.spds = FO.spds or {}
      if t > 1.5 then FO.spds[#FO.spds + 1] = spd end
      local okS, ss = pcall(a.copSteerStats)
      local fc = okS and ss and ss.footClose or 0
      local dfc = fc - (FO.fc or fc)
      FO.fc = fc
      T.log("t %.0f at %s (road %s m) wanted %d sight %s bust %.2f/%.2f speed %.1f | nearest chasing %s%s | close-in frames %d", t, vs(here),
            okR and string.format("%.0f", road) or "?", w.stars, tostring(w.sight),
            w.bustedFor or 0, w.bustTime or 0, spd, c and string.format("#%d %.1f m", c.i, c.d) or "none",
            c and string.format(" at %s", vs(c.p)) or "", dfc)
      if FO.n == 5 or FO.n == 15 then T.log("SHOT fo_run_%d", FO.n) end
    end
    local ended = a.getWanted() == 0 or a.respawnPending() ~= nil or (FO.stuck or 0) >= 4
    if (FO.stuck or 0) >= 4 and not FO.saidStuck then FO.saidStuck = true; T.log("stuck at %s for 4 s (end of the open ground?)", vs(here)) end
    if FO.arrived and not ended then T.log("reached the end of the route (%s) after %.1f s", vs(here), t) end
    if ended or t > FO.runFor or FO.arrived then
      T.log("KEYS release")
      local how = a.respawnPending() == "busted" and "BUSTED" or (a.getWanted() == 0 and ("LOST THEM (" .. tostring(w.lostBy) .. ")") or "STILL WANTED")
      local med = median(FO.ds)
      local mn, mx = 1e9, 0
      for _, d in ipairs(FO.ds) do mn = math.min(mn, d); mx = math.max(mx, d) end
      T.log("RESULT pt27_foot_open: %s after %.1f s of running; nearest chasing cop median %.1f m (min %.1f, max %.1f); seen %d of %d s; bust timer max %.2f; stars %d -> %d; your speed median %.1f m/s",
            how, t, med, mn == 1e9 and -1 or mn, mx, FO.seen, FO.n, FO.maxBust, FO.stars0, a.getWanted(), median(FO.spds or {}))
      T.log("RESULT pt27_foot_open shadowed: longest %d s in a row seen with a chasing cop 8-20 m off while running", FO.maxShadow or 0)
      if (FO.maxShadow or 0) >= 8 then
        T.log("RESULT FAIL pt27_foot_open shadowed %d s: sprinting in the open, a cop sat 8-20 m behind, seeing you: too far to bust a running ped (%.0f m), never lost (%s at the end)",
              FO.maxShadow, H.modCfg.bustDistanceFootMoving or -1, how)
      else
        T.log("RESULT ok pt27_foot_open: no shadowing (longest %d s); %s after %.1f s", FO.maxShadow or 0, how, t)
      end
      T.log("SHOT fo_end")
      FO.phase, FO.quitAt = "end", frame + 60
    end
    return
  end
  if FO.phase == "end" and frame >= FO.quitAt then T.quit() end
end

local function footOpen()
  return {
    { at = 30, run = function(T)
        FO = { runFor = tonumber(to()) or 30 }
        pcall(H.CJ.placeCar, v(-75.4, 0.9, 28.7), v(-0.82, 0, 0.57))
        T.log("car put at the Ferry Building plaza; run %.0f s", FO.runFor)
      end },
    { at = 70, run = function(T) T.log("KEYS tap E") end },
    { at = 130, run = function(T)
        local a = api()
        if not a.isOnFoot() then T.log("RESULT FAIL not on foot after E"); T.quit(); return end
        a.placePed(FO_START, math.atan(FO_ROUTE[1].x - FO_START.x, FO_ROUTE[1].z - FO_START.z))
        a.raiseWanted("test")
        T.log("ped at %s, wanted %d", vs(a.getPosition()), a.getWanted())
        FO.phase, FO.t = "wait", os.clock()
      end },
    { from = 131, to = 1e9, each = function(T, frame) if FO and FO.phase then foTick(T, frame) end end },
    { at = 1e9, done = true },
  }
end


-------------------------------------------------------------------------------
-- pt27_star_unseen
-------------------------------------------------------------------------------
local SU = nil
local SU_FAR = v(-1301.9, 50.9, -155.4)

local function groundY(x, z, ref)
  for top = ref + 30, ref - 30, -4 do
    local hit = PHYS:Collide(v(x, top, z), v(x, top - 4, z))
    if hit then return hit.Point.y end
  end
  return ref
end

local function suHold()
  local ics = Player.Car:GetICS()
  ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
  if SU.seenMode then return end -- (to=seen: the cops come)
  -- (a first version let the cops come: the nearest one was sent to the
  -- still car and busted it 22 s in, -134233 / -134424; this isolates the
  -- star rule: every cop is held where it is, so none comes near or sees you)
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local cics = cop.Car:GetICS()
      SU.copAt = SU.copAt or {}
      if not SU.copAt[i] then
        local m = cics:GetMatrix()
        local a, b, c, d = m:GetRow(0), m:GetRow(1), m:GetRow(2), m:GetRow(3)
        SU.copAt[i] = Matrix34(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, d.x, d.y, d.z)
      end
      cics:SetMatrix(SU.copAt[i])
      cics.Velocity, cics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
    end
  end
end

local function suTick(T, frame)
  local a = api()
  local now = os.clock()
  local here = T.carPos()
  local w = a.wantedInfo()
  local c = nearestChaser(here)
  if SU.phase == "chase" then
    if c and SU.seenMode then
      -- (pt27-fixes) the other side: parked where you are, the cops come,
      -- see you and stay by you (busts held off): a star must still be
      -- added after starEvery s
      H.modCfg.bustTime = 999
      T.log("cop #%d chasing %.0f m off: the car stays here (busts held off), the cops come", c.i, c.d)
      SU.phase, SU.t0, SU.next, SU.stars = "hold", now, now + 1, a.getWanted()
    elseif c then
      local y = groundY(SU_FAR.x, SU_FAR.z, SU_FAR.y)
      pcall(H.CJ.placeCar, v(SU_FAR.x, y + 0.5, SU_FAR.z), v(0, 0, -1))
      T.log("cop #%d chasing %.0f m off: car put 1.1 km away at %s (ground %.1f), held there", c.i, c.d, vs(SU_FAR), y)
      SU.phase, SU.t0, SU.next, SU.stars = "hold", now, now + 1, a.getWanted()
    elseif now - SU.t > 25 then
      T.log("RESULT FAIL no cop chased in 25 s"); SU.phase, SU.quitAt = "end", frame + 30
    end
    return
  end
  if SU.phase == "hold" then
    suHold()
    local t = now - SU.t0
    local unseen = tonumber(tostring(w.sight):match("unseen ([%d%.]+)s")) or 0
    local stars = a.getWanted()
    if stars > SU.stars then
      T.log("STAR %d -> %d at t %.1f: sight %s, nearest chasing %s, hud '%s'", SU.stars, stars, t, tostring(w.sight),
            c and string.format("#%d %.0f m", c.i, c.d) or "none", tostring(w.hud))
      T.log("SHOT su_star")
      SU.rose = SU.rose or string.format("%d -> %d at %.1f s (sight %s, nearest chasing %s)", SU.stars, stars, t, tostring(w.sight),
                                         c and string.format("%.0f m", c.d) or "none")
      if unseen >= 10 and (not c or c.d > 200) then
        SU.bug = string.format("a star added (%d -> %d) %.0f s in while unseen %.1f s with the nearest chasing cop %s", SU.stars, stars, t,
                               unseen, c and string.format("%.0f m off", c.d) or "nowhere")
      end
      SU.stars = stars
    end
    if now >= SU.next then
      SU.next = now + 1
      T.log("t %.0f stars %d sight %s calm %.1f chase time %.1f (%s) | nearest chasing %s | car %s", t, stars, tostring(w.sight),
            w.calmFor or 0, w.chaseTime or -1, w.chaseOnYou == nil and "-" or (w.chaseOnYou and "on you" or "held"),
            c and string.format("#%d %.0f m", c.i, c.d) or "none", vs(here))
    end
    if stars == 0 or a.respawnPending() or t > (SU.seenMode and 80 or 55) then
      local how = a.respawnPending() == "busted" and "BUSTED" or (stars == 0 and ("LOST THEM (" .. tostring(w.lostBy) .. ")") or "STILL WANTED")
      T.log("RESULT pt27_star_unseen%s: %s after %.0f s parked %s; stars at the end %d", SU.seenMode and " seen" or "", how, t,
            SU.seenMode and "with the cops by you" or "1.1 km off", stars)
      if SU.seenMode then
        if SU.rose then T.log("RESULT ok pt27_star_unseen seen: a star added with the cops on you: %s", SU.rose)
        else T.log("RESULT FAIL pt27_star_unseen seen: no star added in %.0f s with the cops on you (starEvery %s s)", t, tostring(H.modCfg.starEvery)) end
      elseif SU.bug then T.log("RESULT FAIL pt27_star_unseen: %s (starEvery %s s, starNeedsChase %s)", SU.bug, tostring(H.modCfg.starEvery), tostring(H.modCfg.starNeedsChase))
      else T.log("RESULT ok pt27_star_unseen: no star added while unseen and alone") end
      T.log("SHOT su_end")
      SU.phase, SU.quitAt = "end", frame + 60
    end
    return
  end
  if SU.phase == "end" and frame >= SU.quitAt then T.quit() end
end

local function starUnseen()
  return {
    { at = 30, run = function(T)
        SU = { seenMode = to() == "seen" }
        H.placeOnOpenRoad(T)
      end },
    { at = 60, run = function(T)
        api().raiseWanted("test")
        T.log("1 star (wanted %d) at %s", api().getWanted(), vs(T.carPos()))
        SU.phase, SU.t = "chase", os.clock()
      end },
    { from = 61, to = 1e9, each = function(T, frame) if SU and SU.phase then suTick(T, frame) end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt27_pick_dist
-------------------------------------------------------------------------------
local PD = nil
local PD_BACKS = { 100, 70, 50, 35, 25, 15 }
-- (pt27-fixes) within 50 m the number shown must be within this of the
-- distance along the lane (5 m steps, ~0.1 s old, the kerb ~3-5 m off the lane)
local PD_TOL = 8

local function pdJob()
  local jobs = api().jobs
  if PD.kind == "taxi" then
    local st = jobs.taxi.state()
    return st and st.fare, st and st.phase or (st and st.fare and st.fare.phase)
  end
  local st = jobs.getaway.state()
  return st and st.job, st and st.job and st.job.phase
end

-- the number on the job's own line ("Getaway job 40 m ahead", "Fare
-- waiting 30 m left"; 0 for "stop here"); nil on another job's line
local function pdShown(line)
  if not (line:find("etaway") or line:find("[Ff]are")) then return nil end
  if line:find("stop") or line:find("here") then return 0 end
  return tonumber(line:match("(%d+) m"))
end

local function pdTick(T, frame)
  local a = api()
  local now = os.clock()
  if PD.phase == "offer" then
    local j, ph = pdJob()
    if not j and not PD.asked and now - PD.t > 1 then
      PD.asked = true
      local mod = PD.kind == "taxi" and a.jobs.taxi or a.jobs.getaway
      local ok, made = pcall(function() return mod.offerNow and mod.offerNow() end)
      T.log("asked for a %s offer now: %s %s", PD.kind, tostring(ok), tostring(made))
    end
    local s = j and j.spot
    if s and s.kerb and s.fwd and s.walk and tostring(j.phase) == "offer" then
      PD.lane, PD.dir = H.CJ.approachLine({ pos = s.kerb, fwd = s.fwd, walk = s.walk })
      PD.kerb = s.kerb
      T.log("%s offer: kerb %s, lane %s, approach (%.2f, %.2f)", PD.kind, vs(s.kerb), vs(PD.lane), PD.dir.x, PD.dir.z)
      PD.phase, PD.k, PD.t = "place", 1, now
    elseif now - PD.t > 60 then
      T.log("RESULT FAIL no %s offer in 60 s", PD.kind); PD.phase, PD.quitAt = "end", frame + 30
    end
    return
  end
  if PD.phase == "place" then
    local back = PD_BACKS[PD.k]
    pcall(H.CJ.placeCar, PD.lane - PD.dir * back, PD.dir)
    PD.phase, PD.t = "hold", now
    return
  end
  if PD.phase == "hold" then
    local ics = Player.Car:GetICS()
    ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
    if now - PD.t < 2.0 then return end
    local back = PD_BACKS[PD.k]
    local line = tostring(a.jobs.state().line)
    local shown = pdShown(line)
    local here = T.carPos()
    local straight = flat(here, PD.kerb)
    T.log("RESULT pt27_pick_dist %s %d m before (lane): line '%s' -> %s m; straight to the kerb %.1f m", PD.kind, back, line,
          shown and tostring(shown) or "(not the job's line)", straight)
    T.log("SHOT pd_%d", back)
    if shown and back <= 50 then
      PD.maxErr = math.max(PD.maxErr or 0, math.abs(shown - back))
      if math.abs(shown - back) > PD_TOL then
        PD.bugs[#PD.bugs + 1] = string.format("%d m before: '%s'", back, line)
      end
    end
    if line:find("Turn round") or line:find("U%-turn") then
      PD.bugs[#PD.bugs + 1] = string.format("%d m before, on the approach lane: '%s'", back, line)
    end
    local j = pdJob()
    if not j or tostring(j.phase) ~= "offer" then
      T.log("the offer is gone or started (%s): stop", j and tostring(j.phase) or "none")
      PD.k, PD.gone = #PD_BACKS, true
    end
    PD.k = PD.k + 1
    if PD.k > #PD_BACKS then
      if PD.gone then
        PD.phase = "verdict"
      else
        -- then as in play: driven in from 120 m (real UP), braking (real
        -- DOWN) from 35 m, the line read every 0.25 s
        pcall(H.CJ.placeCar, PD.lane - PD.dir * 120, PD.dir)
        T.log("drive-in from 120 m before (real UP, DOWN from 35 m)")
        T.log("KEYS down UP")
        PD.phase, PD.t, PD.next, PD.key = "drive", now, now + 0.25, "UP"
      end
    else
      PD.phase = "place"
    end
    return
  end
  if PD.phase == "drive" then
    local here = T.carPos()
    local along = (PD.lane.x - here.x) * PD.dir.x + (PD.lane.z - here.z) * PD.dir.z
    if PD.key == "UP" and along < 35 then T.log("KEYS up UP"); T.log("KEYS down DOWN"); PD.key = "DOWN" end
    if PD.key == "DOWN" and (T.carSpeed() < 0.8 or along < 5) then T.log("KEYS up DOWN"); PD.key = nil; PD.stopAt = now end
    if now >= PD.next then
      PD.next = now + 0.25
      local line = tostring(a.jobs.state().line)
      local shown = pdShown(line)
      T.log("DRIVE %.1f s: along the lane %.1f m, straight %.1f m, speed %.1f m/s, line '%s'", now - PD.t, along, flat(here, PD.kerb),
            T.carSpeed(), line)
      if shown and shown > 0 and along > 0 and along <= 50 then PD.driveErr = math.max(PD.driveErr or 0, math.abs(shown - along)) end
      if shown and shown > 0 and along > 0 and along <= 50 and math.abs(shown - along) > PD_TOL then
        PD.driveBug = PD.driveBug or { n = 0 }
        PD.driveBug.n = PD.driveBug.n + 1
        if not PD.driveBug.first or math.abs(shown - along) > PD.driveBug.worst then
          PD.driveBug.first = PD.driveBug.first or string.format("%.0f m along the lane: '%s'", along, line)
          PD.driveBug.worst = math.abs(shown - along)
          PD.driveBug.worstText = string.format("%.0f m along the lane (%.1f m/s): '%s'", along, T.carSpeed(), line)
          T.log("SHOT pd_drive_off")
        end
      end
    end
    local j = pdJob()
    if (PD.stopAt and now - PD.stopAt > 2.5) or now - PD.t > 20 or not j or tostring(j.phase) ~= "offer" then
      T.log("KEYS release")
      T.log("SHOT pd_drive_end")
      if PD.driveBug then
        PD.bugs[#PD.bugs + 1] = string.format("driving in: %d samples off by more than %d m, worst %s", PD.driveBug.n, PD_TOL, PD.driveBug.worstText)
      end
      PD.phase = "verdict"
    end
    return
  end
  if PD.phase == "verdict" then
    T.log("RESULT pt27_pick_dist %s: within 50 m the number was off the way along the lane by at most %.1f m placed, %.1f m driving in (jobLineTrue %s)",
          PD.kind, PD.maxErr or -1, PD.driveErr or -1, tostring(H.modCfg.jobLineTrue))
    if #PD.bugs > 0 then T.log("RESULT FAIL pt27_pick_dist %s: %s", PD.kind, table.concat(PD.bugs, "; "))
    else T.log("RESULT ok pt27_pick_dist %s: the distance shown is within %d m of the way along the lane", PD.kind, PD_TOL) end
    PD.phase, PD.quitAt = "end", frame + 60
    return
  end
  if PD.phase == "end" and frame >= PD.quitAt then T.quit() end
end

local function pickDist()
  return {
    { at = 30, run = function(T)
        PD = { kind = (to() == "taxi") and "taxi" or "getaway", bugs = {} }
        H.placeOnOpenRoad(T)
      end },
    { at = 60, run = function(T)
        T.log("pt27_pick_dist: waiting for a %s offer (car '%s')", PD.kind, tostring(Player.Car.CarDamage.Name))
        PD.phase, PD.t = "offer", os.clock()
      end },
    { from = 61, to = 1e9, each = function(T, frame) if PD and PD.phase then pdTick(T, frame) end end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pt27_foot_open = footOpen()
  scenarios.pt27_star_unseen = starUnseen()
  scenarios.pt27_pick_dist = pickDist()
end

return P
