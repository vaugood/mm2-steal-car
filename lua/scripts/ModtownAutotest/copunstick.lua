-------------------------------------------------------------------------------
-- Cop unstick scenarios (cop-unstick branch, 2026-12-20): a chasing cop car
-- stuck in the sf Ferry Building sculpture pool's basin (copUnstick*,
-- ModtownMadness/copunstick.lua).
--
--   cop_unstick [to=away|watch]   (sf)
--       The police car nearest the basin is put where foot-chase-3 runs
--       had one stuck for a minute ((-197.3, 6.7, -41.0), pt28_hide
--       -150917) with the game's own reset (CarSim reset spot + Reset), the
--       wanted level raised to 1 (pinned; busts and losing them off, one
--       chasing cop, alert range 85 m) so that cop is the one sent after
--       you (forced with ChaseVehicle if the mod picked another).
--         away   you stand on the plaza road 73 m east of it, facing away
--                (the camera doesn't see the basin): it should be moved to
--                a lane and come after you.
--         watch  you stand where probes find a clear line to where it got
--                stuck in `away` (STUCK, the foot of the grass slope under
--                path 388's end; picked: (-155, 5, 5), the pool's north
--                part), facing the cop for 35 s (in view: called off, not
--                moved), then turn away (moved).
--       Every second: the cop's position, how far from where it was put,
--       its distance to a lane, chasing or not, copunstick's counters;
--       MOVED / CALLED OFF lines when copunstick acts (with its view
--       verdict). RESULT ok with copUnstick on when the cop was moved and
--       got within 25 m of you (away), or was moved at all (watch); with
--       copUnstick off (the control, cfg=copUnstick:false) when it never got
--       within 25 m in 60 s; RESULT FAIL otherwise. Shots: cu_planted,
--       cu_t12, cu_t25, cu_moved, cu_called_off, cu_recovered, cu_end_basin
--       (facing STUCK), cu_end_cop (facing the cop).
--       Runs (cop-unstick worktree): away control stuck at (-157, -26) to
--       the end, never nearer than 40 m (-172643); away fix moved out of view
--       and at you 22.7 / 24.0 s (-173934, -174328); watch fix called off in
--       view 44 m off, moved 7 s after you turned away (-174203); the watch
--       control didn't get stuck (drove through the pool to you, -174532).
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function headingTo(from, p) return math.atan(p.x - from.x, p.z - from.z) end

local PLANT = v(-197.3, 6.7, -41.0)          -- in the pool basin (a cop sat here 40 s+, -150917)
local STUCK = v(-158.5, 5.5, -28.5)          -- where it then sat, at the foot of the grass slope (-172248, -172327)
local CAR = v(-110.0, 3.0, -63.2)            -- your car, on the plaza road
local SPOTS = { away = v(-125.0, 5.13, -53.0) }

-- (watch) a spot within 15 m of a lane with a clear line to STUCK, 18-60 m off
local function watchSpot(a)
  local best, bestD, n = nil, math.huge, 0
  for x = -175, -100, 5 do
    for z = -75, 15, 5 do
      local g = nil
      for y = 26, -2, -4 do  -- (short probes: docs/lua-api-notes.md)
        local hit = PHYS:Collide(v(x, y, z), v(x, y - 4, z))
        if hit then g = hit.Point.y; break end
      end
      if g then
        local p = v(x, g, z)
        local d = flat(p, STUCK)
        if d >= 18 and d <= 60 and a.copsight.roadDistance(p) < 15
           and a.copsight.lineClear(v(x, g + 2.5, z), v(STUCK.x, STUCK.y + 1.5, STUCK.z)) then
          n = n + 1
          local score = math.abs(d - 30)
          if score < bestD then best, bestD = p, score end
        end
      end
    end
  end
  T.log("watch spots with a view of %s: %d", vs(STUCK), n)
  return best
end

local CU = nil

local function unstick() return require("scripts/ModtownMadness/copunstick") end

local function plant(i, cop)
  local sim = cop.Car.CarSim
  local keepP, keepR = sim.ResetPosition, sim.ResetRotation
  local ok, err = pcall(function()
    sim.ResetPosition = PLANT
    sim.ResetRotation = math.atan(1, 0)  -- (facing west, into the basin: 0 faces -Z)
    cop:Reset()
  end)
  pcall(function() sim.ResetPosition = keepP; sim.ResetRotation = keepR end)
  return ok, err
end

local function tick(T, frame)
  local a = api()
  local now = os.clock()
  local t = now - CU.t0
  local cop = AIMAP:Police(CU.i)
  local here = a.isOnFoot() and a.getPosition() or T.carPos()
  local cp = cop.Car:GetICS():GetPosition()
  local u = unstick().stats()
  if CU.phase == "end" then
    if CU.shotAt and now >= CU.shotAt and CU.shots < 2 then
      CU.shots = CU.shots + 1
      T.log(CU.shots == 1 and "SHOT cu_end_basin" or "SHOT cu_end_cop")
      if CU.shots == 1 then CU.face = headingTo(here, cp) end
      CU.shotAt = now + 2.0
    end
    if CU.face then a.setHeading(CU.face) end
    if frame >= CU.quitAt then T.quit() end
    return
  end
  -- the planted cop has to be the one chasing you
  if not cop.InPursuit and not CU.forced and t > 2.5 and not CU.everChased then
    local ok = cop:ChaseVehicle(Player.Car)
    if ok then pcall(function() cop:StartSiren() end) end
    CU.forced = true
    T.log("cop #%d not sent by the mod: ChaseVehicle forced (%s)", CU.i, tostring(ok))
  end
  if cop.InPursuit then CU.everChased = true end
  -- where you look
  local h = CU.awayH
  if CU.mode == "watch" and t < 35 then h = headingTo(here, cp) end
  a.setHeading(h)
  if CU.mode == "watch" and t >= 35 and not CU.turned then
    CU.turned = true
    T.log("turned away from the cop at t %.1f", t)
  end
  local fromPlant = flat(cp, PLANT)
  local road = a.copsight.roadDistance(cp)
  -- the longest the cop stayed within 8 m of one spot
  if not CU.anchor or flat(cp, CU.anchor) > 8 then CU.anchor, CU.anchorT = cp, t end
  if t - CU.anchorT > (CU.still or 0) then CU.still, CU.stillAt = t - CU.anchorT, CU.anchor end
  -- recovered: it got to you (a chasing cop on open road comes within 25 m)
  local dYou = flat(cp, here)
  if not CU.recoveredAt and dYou < 25 then
    CU.recoveredAt = t
    T.log("RECOVERED at t %.1f: cop #%d at %s, %.0f m from you, %.0f m from where it was put, %.1f m from a lane",
          t, CU.i, vs(cp), dYou, fromPlant, road)
    T.log("SHOT cu_recovered")
  end
  CU.minD = math.min(CU.minD or 1e9, dYou)
  local u2 = unstick().stats()
  if (u2.moved + u2.movedLater) > (CU.movesSeen or 0) then
    CU.movesSeen = u2.moved + u2.movedLater
    local ls = u2.lastStuck
    T.log("MOVED by copunstick at t %.1f: cop #%d now at %s, %.0f m from you, road %.1f m (when found stuck: %s, %s)", t, CU.i, vs(cp),
          dYou, road, ls and (ls.view and "in view" or "out of view") or "-", ls and ls.why or "-")
    T.log("SHOT cu_moved")
  end
  if (u2.released or 0) > (CU.relSeen or 0) then
    CU.relSeen = u2.released
    local ls = u2.lastStuck
    T.log("CALLED OFF by copunstick at t %.1f: cop #%d at %s, %.0f m from you, chasing %s (%s)", t, CU.i, vs(cp), dYou,
          tostring(cop.InPursuit), ls and ls.why or "-")
    T.log("SHOT cu_called_off")
  end
  if now >= CU.next then
    CU.next = now + 1
    local w = unstick().watched(CU.i)
    local pd = unstick().pending()[CU.i]
    T.log("t %.0f cop #%d at %s, %.1f m from where put, road %.1f m, %.0f m from you, chasing %s, siren-chase %s | stuck-watch %.1f s%s | unstick stuck %d moved %d called off %d moved later %d dropped %d | sight %s | wanted %d",
          t, CU.i, vs(cp), fromPlant, road, flat(cp, here), tostring(cop.InPursuit), tostring(cop.InPursuit and cop.FollowedCar ~= nil),
          w and w.t or 0, pd and string.format(" (called off %.0f s)", pd.t) or "",
          u.stuck, u.moved, u.released, u.movedLater, u.dropped or 0, tostring(a.wantedInfo().sight), a.getWanted())
    local ts = math.floor(t + 0.5)
    if ts == 3 then T.log("SHOT cu_planted") elseif ts == 12 then T.log("SHOT cu_t12") elseif ts == 25 then T.log("SHOT cu_t25") end
  end
  if CU.movesSeen and not CU.movedAt then CU.movedAt = t end
  local done = t >= 60 or (CU.recoveredAt and t >= CU.recoveredAt + 5) or a.getWanted() == 0 or a.respawnPending()
               or (CU.mode == "watch" and CU.movedAt and t >= CU.movedAt + 5)
  if not done then return end
  local on = H.modCfg.copUnstick == true
  local last = u.last
  T.log("RESULT cop_unstick %s (copUnstick %s): %s; longest within 8 m of one spot %.0f s at %s; cop #%d at %s, %.0f m from where it was put, %.1f m from a lane, chasing %s, %.0f m from you (nearest %.0f m); copunstick stuck %d, moved %d, called off %d, moved later %d, dropped %d%s; forced chase %s; wanted %d",
        CU.mode, tostring(on), CU.recoveredAt and string.format("got to you (25 m) at t %.1f", CU.recoveredAt) or string.format("never got within 25 m of you in %.0f s", t),
        CU.still or 0, vs(CU.stillAt), CU.i, vs(cp), fromPlant, road, tostring(cop.InPursuit), flat(cp, here), CU.minD or -1,
        u.stuck, u.moved, u.released, u.movedLater, u.dropped or 0,
        last and string.format(" (last move %.0f m, to %.0f m from you, %.1f m off its spot)", last.moved, last.you, last.off) or "",
        tostring(CU.forced or false), a.getWanted())
  local movedN = u.moved + u.movedLater
  if on and CU.recoveredAt and movedN > 0 then
    T.log("RESULT ok cop_unstick: the stuck cop was moved and got to you")
  elseif on and movedN > 0 and CU.mode == "watch" then
    T.log("RESULT ok cop_unstick: the stuck cop was called off in view and moved once out of view")
  elseif on then
    T.log("RESULT FAIL cop_unstick: %s", CU.recoveredAt and "it got to you without being moved (no repro)" or "the cop is still stuck")
  elseif CU.recoveredAt then
    T.log("RESULT FAIL cop_unstick control: the cop got to you by itself (no repro)")
  else
    T.log("RESULT ok cop_unstick control: the cop stayed stuck (%.0f s within 8 m of one spot)", CU.still or 0)
  end
  CU.phase, CU.shots, CU.shotAt, CU.quitAt = "end", 0, now + 2.0, frame + 400
  -- face where it was stuck for the first shot
  CU.face = headingTo(here, STUCK)
end

local function scenario()
  return {
    { at = 30, run = function(T)
        CU = { mode = (to() == "watch") and "watch" or "away" }
        local spot = SPOTS.away
        local h = math.atan(spot.x - CAR.x, spot.z - CAR.z)
        pcall(H.CJ.placeCar, CAR, v(math.sin(h), 0, math.cos(h)))
        -- one chasing cop, never busted, never lost, 1 star
        H.modCfg.maxWanted, H.modCfg.bustTime, H.modCfg.sightLoseTime = 1, 999, 999
        H.modCfg.starCops, H.modCfg.alertRange = 1, 85
        T.log("cop_unstick %s: copUnstick %s (time %s s, moved %s m, near %s m)", CU.mode, tostring(H.modCfg.copUnstick),
              tostring(H.modCfg.copUnstickTime), tostring(H.modCfg.copUnstickMoved), tostring(H.modCfg.copUnstickNear))
      end },
    { at = 70, run = function(T) T.log("KEYS tap E") end },
    { at = 130, run = function(T)
        local a = api()
        if not a.isOnFoot() then T.log("RESULT FAIL not on foot after E"); T.quit(); return end
        -- the police car nearest the basin
        local best, bestD = nil, math.huge
        for i = 0, AIMAP.NumPolice - 1 do
          local cop = AIMAP:Police(i)
          if cop and cop.Car and not cop.IsDamagedOut and not a.stolenCops()[i] then
            local d = cop.Car:GetICS():GetPosition():Dist(PLANT)
            if d < bestD then best, bestD = i, d end
          end
        end
        if not best then T.log("RESULT FAIL no police car"); T.quit(); return end
        CU.i = best
        local cop = AIMAP:Police(best)
        local ok, err = plant(best, cop)
        local cp = cop.Car:GetICS():GetPosition()
        T.log("cop #%d (was %.0f m off) put in the basin: %s, now at %s (%.1f m off), road %.1f m", best, bestD,
              ok and "reset" or tostring(err), vs(cp), cp:Dist(PLANT), a.copsight.roadDistance(cp))
        local spot = SPOTS[CU.mode]
        if CU.mode == "watch" then
          spot = watchSpot(a)
          if not spot then T.log("RESULT FAIL no spot with a view of %s", vs(STUCK)); T.quit(); return end
          T.log("watch spot %s, %.0f m from %s", vs(spot), flat(spot, STUCK), vs(STUCK))
          spot = v(spot.x, spot.y + 0.2, spot.z)
        end
        CU.awayH = headingTo(STUCK, spot)  -- (facing away from the pool)
        a.placePed(spot, CU.mode == "watch" and headingTo(spot, STUCK) or CU.awayH)
        a.raiseWanted("test")
        T.log("ped at %s (road %.0f m, %.0f m from the cop), wanted %d", vs(a.getPosition()),
              a.copsight.roadDistance(a.getPosition()), flat(a.getPosition(), cp), a.getWanted())
        CU.t0, CU.next, CU.phase = os.clock(), os.clock(), "run"
      end },
    { from = 131, to = 1e9, each = function(T, frame) if CU and CU.phase then tick(T, frame) end end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.cop_unstick = scenario()
end

return P
