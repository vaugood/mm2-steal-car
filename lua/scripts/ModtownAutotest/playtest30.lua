-------------------------------------------------------------------------------
-- Play-test 30 scenarios (playtest-30 branch, 2026-12-20): 0.3.10 played by
-- hand (on-foot and car chases, jobs, HUD).
--
--   pt30_rechase [to=<mode>]
--       Do cops come for you on foot? In play (sf, logs\20261220-171318-play
--       p10-p27, p34-p41) wanted 2-3 stars on foot with idle cops 100-220 m
--       off: nobody chased for 60-120 s ("0 chasing"; the stars never went,
--       standing still), while in the car a cop was recruited at once. The
--       log then had "cop #10 sent as backup (registered on cop #0's car),
--       534 m off" every second, the nearer cops never sent.
--       Out of the car (real E) on the open road; then unless `nobust`: 1 star,
--       stand still until a cop busts you (the real bust; forced at 90 s if
--       none did), wait for the respawn. Then `far`: the ped put on a road
--       600-700 m from your car (the sf "downtown" garage's approach). Then
--       1 star (to=..._2: 2 stars), stand still 40 s, logging every 2 s the
--       chasing cops (InPursuit), the police force's chasers on your car
--       (GetNumChasers), the nearest cop and the wanted stats.
--       RESULT FAIL when no cop was in pursuit for 5 s in all and none came
--       within 40 m; RESULT ok otherwise. Shots rc_first (the first bust),
--       rc_wait (20 s into the watch), rc_end.
--       to=bust (default), nobust (control), bust_far, nobust_far,
--       nobust_far_withcar (control: your car moved 15 m from the far spot
--       too, the same cops).
--
--   pt30_stand_off [to=<stars>[_road]] [city=london]
--       Standing in plain view just off the road isn't a bust. In play
--       (London, logs\20261220-173304-play p44-p52) 3 stars, standing on
--       the grass of the park by Parliament at (421, 575), 16 m from the
--       road: two cops pulled up on the road 19 and 24 m off, saw you the
--       whole time ("sight seen"), and nothing happened for 52 s: bust
--       timer 0.00, no stars, no cop came closer. The ped is put there
--       (London only; your car left where the game started it, as in
--       play), <stars> (default 3) raised, and stands still 60 s. Logs
--       every 3 s the sight state, the nearest chasing cop and the bust
--       timer.
--       RESULT FAIL when not busted after 60 s though seen for 30 s+ with a
--       chasing cop within 30 m; RESULT ok when busted (or never seen that
--       close). Shots so_seen (20 s), so_end.
--       _road: control, the ped on the pavement by the road (421, 592).
--
--   pt30_open_blind [to=<metres>]
--       A cop in plain view on the open Ferry Building apron (sf) doesn't
--       see you. In play (logs\20261220-174607-play p40-p43) 1 star, a cop
--       7 m off; running 10 s east along the apron north of the Ferry
--       Building: "copsight: out of sight at -31, -70 (28 m off the road,
--       sight range 20 m): cop #1 24 m off, out of range (20 m)" with
--       nothing between (p40/p41: flat paving, "Out of sight"); the cop
--       searched elsewhere and the chase was lost 20 s later without a
--       wall or corner. sightRangeDeep (20 m, foot-chase-3, for the
--       sculpture pool) applies to any ground 28 m+ from a lane. The ped
--       stands at (-31, -70); once a cop chases (1 star, busts off), the
--       nearest chasing cop is held <metres> (default 24) off towards the
--       apron's south-west, facing you, for 10 s. Logs every second the
--       sight state, the distance, your distance from a lane and whether
--       the line from the cop's eye to your head is clear.
--       RESULT FAIL when the line was clear and you were unseen 8 s of the
--       10; RESULT ok otherwise. Shots ob_view (the ped turned to face the
--       cop, 5 s in), ob_end. to=16: control inside sightRangeDeep.
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local function groundY(x, z, top, bottom)
  for y = top or 30, (bottom or -10), -4 do
    local hit = PHYS:Collide(v(x, y, z), v(x, y - 4, z))
    if hit then return hit.Point.y end
  end
  return nil
end

-------------------------------------------------------------------------------
-- pt30_rechase
-------------------------------------------------------------------------------
local R = nil

local function carPos() return Player.Car.Instance:GetMatrix():GetRow(3) end

local function copCensus(here)
  local chasing, nearest, nd, nearChasing = 0, nil, 1e9, 1e9
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(here)
      if cop.InPursuit then
        chasing = chasing + 1
        if d < nearChasing then nearChasing = d end
      end
      if d < nd then nearest, nd = i, d end
    end
  end
  local onCar = -1
  pcall(function() onCar = AIMAP.PoliceForce:GetNumChasers(Player.Car) end)
  return chasing, nearest, nd, nearChasing, onCar
end

local function rechaseTick(T, frame)
  local a = api()
  local now = os.clock()
  local here = a.isOnFoot() and a.getPosition() or carPos()
  if R.phase == "first" then
    if now >= R.nextLog then
      R.nextLog = now + 3
      local c, n, nd, nc, oc = copCensus(here)
      T.log("FIRST t %.0f s, wanted %d, chasing %d (nearest chasing %.0f m), nearest cop #%s %.0f m, chasers on your car %s",
            now - R.t0, a.getWanted(), c, nc, tostring(n), nd, tostring(oc))
    end
    if a.getWanted() == 0 or a.respawnPending() then
      R.firstBy = a.respawnPending() and "bust" or "cleared"
      T.log("first chase over after %.1f s (%s), lostBy %s", now - R.t0, R.firstBy, tostring(a.wantedInfo().lostBy))
      T.log("SHOT rc_first")
      R.phase = "respawn"
      return
    end
    if now - R.t0 > 90 then
      T.log("no bust in 90 s: forcing one (clearWanted BUSTED + forceRespawn busted)")
      a.clearWanted("BUSTED!")
      a.forceRespawn("busted")
      R.firstBy = "forced"
      R.phase = "respawn"
    end
  elseif R.phase == "respawn" then
    if not a.respawnPending() and a.isOnFoot() then
      R.phase, R.at = "settle", now
      local c, n, nd, nc, oc = copCensus(here)
      T.log("after the respawn: ped at %s, car at %s (%.0f m), chasing %d, chasers on your car %s, nearest cop #%s %.0f m",
            vs(here), vs(carPos()), flat(here, carPos()), c, tostring(oc), tostring(n), nd)
    elseif not a.respawnPending() and not a.isOnFoot() and now - (R.outAt or 0) > 3 then
      R.outAt = now
      T.log("in the car after the respawn: KEYS tap E")
      T.log("KEYS tap E")
    end
  elseif R.phase == "settle" then
    if R.far and not R.placed then
      R.placed = true
      local best, bd
      for _, g in ipairs(a.jobs.garages() or {}) do
        local lane = H.CJ.approachLine(g)
        local d = flat(lane, carPos())
        if d > 450 and (not best or math.abs(d - 650) < math.abs(bd - 650)) then best, bd, R.garage = lane, d, g end
      end
      if best then
        local gy = groundY(best.x, best.z, best.y + 20, best.y - 20) or best.y
        if R.withCar then
          -- control: your car brought along (15 m back along the lane)
          local _, dir = H.CJ.approachLine(R.garage)
          H.CJ.placeCar(v(best.x - dir.x * 15, gy + 0.5, best.z - dir.z * 15), dir)
        end
        a.placePed(v(best.x, gy, best.z), 0)
        T.log("ped put on a road %.0f m from where your car was at %s%s", bd, vs(v(best.x, gy, best.z)),
              R.withCar and " (your car moved 15 m from it)" or "")
      else
        T.log("RESULT FAIL setup: no road 450 m+ from the car")
        R.phase, R.quitAt = "end", frame + 30
        return
      end
    end
    if now - R.at > 3 then
      for _ = 1, R.stars do a.raiseWanted("test") end
      R.phase, R.t1, R.nextLog, R.pursuit, R.closest, R.last = "watch", now, 0, 0, 1e9, now
      local c, n, nd, nc, oc = copCensus(a.getPosition())
      T.log("watch: wanted %d on foot at %s, %.0f m from your car; chasing %d, chasers on your car %s, nearest cop #%s %.0f m",
            a.getWanted(), vs(a.getPosition()), flat(a.getPosition(), carPos()), c, tostring(oc), tostring(n), nd)
    end
  elseif R.phase == "watch" then
    local dt = now - R.last
    R.last = now
    local c, n, nd, nc, oc = copCensus(here)
    if c > 0 then R.pursuit = R.pursuit + dt end
    if nd < R.closest then R.closest = nd end
    if a.getWanted() == 0 then
      T.log("wanted cleared during the watch after %.1f s (lostBy %s)", now - R.t1, tostring(a.wantedInfo().lostBy))
      R.endWhy = "cleared"
    end
    if now >= R.nextLog then
      R.nextLog = now + 2
      local s = a.wantedStats()
      T.log("WATCH t %.0f s, wanted %d, chasing %d (nearest chasing %.0f m), nearest cop #%s %.0f m, chasers on your car %s, ped-car %.0f m, tries %d accepted %d backup %d dispatched %d, sight %s",
            now - R.t1, a.getWanted(), c, nc, tostring(n), nd, tostring(oc), flat(here, carPos()),
            s.tries or 0, s.accepted or 0, s.backup or 0, s.dispatched or 0, tostring(a.wantedInfo().sight))
    end
    if not R.midShot and now - R.t1 >= 20 then R.midShot = true; T.log("SHOT rc_wait") end
    if now - R.t1 >= 40 or R.endWhy or a.respawnPending() then
      T.log("SHOT rc_end")
      local why = R.endWhy or (a.respawnPending() and "busted") or "time"
      if R.pursuit < 5 and R.closest > 40 and why == "time" then
        T.log("RESULT FAIL %s: %d star(s) on foot, standing still %.0f m from your car for 40 s: a cop in pursuit %.1f s in all, the nearest came to %.0f m (first chase: %s)",
              R.mode, R.stars, flat(here, carPos()), R.pursuit, R.closest, tostring(R.firstBy))
      else
        T.log("RESULT ok %s: watch ended by %s after %.1f s; a cop in pursuit %.1f s, nearest %.0f m (first chase: %s)",
              R.mode, why, now - R.t1, R.pursuit, R.closest, tostring(R.firstBy))
      end
      R.phase, R.quitAt = "end", frame + 90
    end
  elseif R.phase == "end" and frame >= R.quitAt then
    T.quit()
  end
end

local function rechase()
  return {
    { at = 30, run = function(T)
        local m = to() ~= "" and to() or "bust"
        R = { mode = m, bust = not m:find("nobust"), far = m:find("far") ~= nil, withCar = m:find("withcar") ~= nil,
              stars = tonumber(m:match("_(%d)$")) or 1 }
        H.placeOnOpenRoad(T)
        T.log("pt30_rechase %s: car at %s (open road)", m, vs(carPos()))
      end },
    { at = 60, run = function(T) T.log("KEYS tap E") end },
    { at = 150, run = function(T)
        local a = api()
        if not a.isOnFoot() then T.log("RESULT FAIL setup: not on foot after E"); R.phase, R.quitAt = "end", 0; return end
        if R.bust then
          a.raiseWanted("test")
          T.log("first chase: wanted %d, standing still at %s", a.getWanted(), vs(a.getPosition()))
          R.phase, R.t0, R.nextLog = "first", os.clock(), 0
        else
          R.firstBy = "none"
          R.phase = "respawn"
        end
      end },
    { from = 151, to = 1e9, each = function(T, frame) if R and R.phase then rechaseTick(T, frame) end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt30_stand_off
-------------------------------------------------------------------------------
local SO = {
  london = { grass = v(421.0, 0.0, 575.0), road = v(421.0, 0.0, 592.0), h = 180 },
}
local S = nil

local function standTick(T, frame)
  local a = api()
  local now = os.clock()
  if S.phase == "watch" then
    local dt = now - S.last
    S.last = now
    local here = a.getPosition()
    local near = 1e9
    for i = 0, AIMAP.NumPolice - 1 do
      local cop = AIMAP:Police(i)
      if cop and cop.Car and cop.InPursuit then
        local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(here)
        if d < near then near = d end
      end
    end
    local seen = false
    pcall(function() seen = a.copsight.state().seen end)
    if seen and near < 30 then S.seenClose = S.seenClose + dt end
    if near < S.closest then S.closest = near end
    local info = a.wantedInfo()
    if (info.bustedFor or 0) > S.maxBust then S.maxBust = info.bustedFor end
    if now >= S.nextLog then
      S.nextLog = now + 3
      local rd = -1
      pcall(function() rd = a.copsight.roadDistance(here) end)
      T.log("STAND t %.0f s, wanted %d, sight %s, nearest chasing cop %.0f m, bust timer %.2f/%.2f, seen with a cop within 30 m %.1f s, you %.0f m from a lane",
            now - S.t0, a.getWanted(), tostring(info.sight), near, info.bustedFor or 0, info.bustTime or 0, S.seenClose, rd)
    end
    if not S.shot and now - S.t0 >= 20 then S.shot = true; T.log("SHOT so_seen") end
    local busted = a.respawnPending() or a.getWanted() == 0
    if busted or now - S.t0 >= 60 then
      T.log("SHOT so_end")
      if busted then
        T.log("RESULT ok %s: chase over after %.1f s (%s), seen close %.1f s, nearest %.0f m",
              S.mode, now - S.t0, a.respawnPending() and "busted" or tostring(info.lostBy), S.seenClose, S.closest)
      elseif S.seenClose >= 30 then
        T.log("RESULT FAIL %s: standing still in view 60 s: seen with a chasing cop within 30 m for %.1f s (nearest %.0f m), never busted (bust timer max %.2f), still %d star(s)",
              S.mode, S.seenClose, S.closest, S.maxBust, a.getWanted())
      else
        T.log("RESULT ok %s: not busted in 60 s but seen close only %.1f s (nearest %.0f m)", S.mode, S.seenClose, S.closest)
      end
      S.phase, S.quitAt = "end", frame + 90
    end
  elseif S.phase == "end" and frame >= S.quitAt then
    T.quit()
  end
end

local function standOff()
  return {
    { at = 30, run = function(T)
        local m = to() ~= "" and to() or "3"
        S = { mode = m, stars = tonumber(m:match("^(%d)")) or 3, road = m:find("road") ~= nil }
        H.placeOnOpenRoad(T)
      end },
    { at = 60, run = function(T) T.log("KEYS tap E") end },
    { at = 150, run = function(T)
        local a = api()
        if not a.isOnFoot() then T.log("RESULT FAIL setup: not on foot after E"); S.phase, S.quitAt = "end", 0; return end
        local city = os.getenv("MODTOWN_TEST_CITY") or "sf"
        local spot = SO[city]
        if not spot then T.log("RESULT FAIL setup: no stand-off spot for %s", city); S.phase, S.quitAt = "end", 0; return end
        local p = S.road and spot.road or spot.grass
        local gy = groundY(p.x, p.z, 20, -10) or p.y
        a.placePed(v(p.x, gy, p.z), math.rad(spot.h))
        T.log("pt30_stand_off %s: ped at %s, car %.0f m off", S.mode, vs(v(p.x, gy, p.z)), flat(p, carPos()))
      end },
    { at = 200, run = function(T)
        local a = api()
        for _ = 1, S.stars do a.raiseWanted("test") end
        T.log("wanted %d, standing still", a.getWanted())
        S.phase, S.t0, S.last, S.nextLog, S.seenClose, S.closest, S.maxBust = "watch", os.clock(), os.clock(), 0, 0, 1e9, 0
      end },
    { from = 201, to = 1e9, each = function(T, frame) if S and S.phase then standTick(T, frame) end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt30_open_blind
-------------------------------------------------------------------------------
local OB = nil

local function obTick(T, frame)
  local a = api()
  local now = os.clock()
  if OB.phase == "wait" then
    local best, bd
    for i = 0, AIMAP.NumPolice - 1 do
      local cop = AIMAP:Police(i)
      if cop and cop.Car and cop.InPursuit then
        local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(OB.p)
        if not best or d < bd then best, bd = i, d end
      end
    end
    if best and now - OB.t0 > 1 then
      OB.cop, OB.phase, OB.t1, OB.nextLog, OB.unseen, OB.clearN, OB.n = best, "hold", now, now + 1, 0, 0, 0
      T.log("cop #%d chasing, %.0f m off: held %.0f m from you at %s", best, bd, OB.dist, vs(OB.q))
    elseif now - OB.t0 > 30 then
      T.log("RESULT FAIL setup: no cop chasing in 30 s"); OB.phase, OB.quitAt = "end", frame + 30
    end
    return
  end
  if OB.phase == "hold" then
    local cop = AIMAP:Police(OB.cop)
    local ics = cop.Car:GetICS()
    ics:SetMatrix(OB.m)
    ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
    a.placePed(OB.p, OB.faceCop and OB.hCop or OB.h0)
    local seen = false
    pcall(function() seen = a.copsight.state().seen end)
    if now >= OB.nextLog then
      OB.nextLog = now + 1
      OB.n = OB.n + 1
      local cp = cop.Car.Instance:GetMatrix():GetRow(3)
      local clear = false
      pcall(function() clear = a.copsight.lineClear(v(cp.x, cp.y + 1.5, cp.z), v(OB.p.x, OB.p.y + 1.2, OB.p.z)) end)
      if clear then OB.clearN = OB.clearN + 1 end
      if not seen then OB.unseen = OB.unseen + 1 end
      local rd = -1
      pcall(function() rd = a.copsight.roadDistance(OB.p) end)
      T.log("HOLD t %.0f s: cop #%d %.1f m from you, sight %s, line eye->head clear %s, you %.0f m from a lane, wanted %d",
            now - OB.t1, OB.cop, flat(cp, OB.p), tostring(a.wantedInfo().sight), tostring(clear), rd, a.getWanted())
    end
    if not OB.faceCop and now - OB.t1 >= 5 then OB.faceCop = true end
    if not OB.shot and now - OB.t1 >= 5.5 then OB.shot = true; T.log("SHOT ob_view") end
    if now - OB.t1 >= 10.2 then
      T.log("SHOT ob_end")
      if OB.clearN >= 8 and OB.unseen >= 8 then
        T.log("RESULT FAIL cop %.0f m off on the open apron, line of sight clear %d of %d s, unseen %d of %d s (you %s)",
              OB.dist, OB.clearN, OB.n, OB.unseen, OB.n, tostring(a.wantedInfo().sight))
      else
        T.log("RESULT ok cop %.0f m off: line clear %d of %d s, unseen %d of %d s", OB.dist, OB.clearN, OB.n, OB.unseen, OB.n)
      end
      OB.phase, OB.quitAt = "end", frame + 90
    end
  elseif OB.phase == "end" and frame >= OB.quitAt then
    T.quit()
  end
end

local function openBlind()
  return {
    { at = 30, run = function(T)
        OB = { dist = tonumber(to():match("^(%d+)")) or 24 }
        local gy = groundY(-60, -90, 20, -10) or 0
        pcall(H.CJ.placeCar, v(-60, gy + 0.5, -90), v(-1, 0, 0))
        H.modCfg.bustTime = 999
        T.log("pt30_open_blind %.0f m: car at the Ferry Building apron (-60, -90)", OB.dist)
      end },
    { at = 60, run = function(T) T.log("KEYS tap E") end },
    { at = 150, run = function(T)
        local a = api()
        if not a.isOnFoot() then T.log("RESULT FAIL setup: not on foot after E"); OB.phase, OB.quitAt = "end", 0; return end
        local px, pz = -31, -70
        OB.p = v(px, groundY(px, pz, 20, -10) or 0, pz)
        local dx, dz = -60 - px, -88 - pz
        local l = math.sqrt(dx * dx + dz * dz)
        dx, dz = dx / l, dz / l
        local qx, qz = px + dx * OB.dist, pz + dz * OB.dist
        OB.q = v(qx, (groundY(qx, qz, 20, -10) or 0) + 0.6, qz)
        local fx, fz = -dx, -dz -- the cop faces you
        OB.m = Matrix34(fz, 0, -fx, 0, 1, 0, fx, 0, fz, OB.q.x, OB.q.y, OB.q.z)
        OB.h0 = math.atan(-dx, -dz)   -- running away from it, as in play
        OB.hCop = math.atan(dx, dz)   -- (5 s in) turned to face it, for the shot
        a.placePed(OB.p, OB.h0)
        a.raiseWanted("test")
        T.log("ped at %s, wanted %d", vs(OB.p), a.getWanted())
        OB.phase, OB.t0 = "wait", os.clock()
      end },
    { from = 151, to = 1e9, each = function(T, frame) if OB and OB.phase then obTick(T, frame) end end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pt30_rechase = rechase()
  scenarios.pt30_stand_off = standOff()
  scenarios.pt30_open_blind = openBlind()
end

return P
