-- Modtown Madness 2 autotest: fair busts on foot (escape-tuning branch).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   foot_alongside [to=stand|old]
--       a cop pulls up right beside you while you sprint: not busted at
--       once; once you stop: busted. Get out (E) on the open road, stand
--       (1 star; a standing player gets the nearest cop dispatched), and
--       once a cop chases you sprint (real UP + SPACE) along the road. 1 s
--       into the run the nearest chasing cop is held 4 m beside you, level
--       with you and at your speed (its matrix and velocity set every frame
--       from the test's node, after the mod), for 3.5 s: FAILs if you're
--       busted then (the old rule busted you in bustTime, 2 s). Then the
--       keys are let go with the cop still beside you: FAILs unless busted
--       within 4 s of stopping. to=stand: you never run (the cop is held
--       beside a standing player): busted in the first phase, must FAIL.
--       to=old: the rule before escape-tuning (bustDistanceFoot and the full
--       rate while you run): must FAIL. BUST lines every 0.5 s (bust timer,
--       rate, nearest cop, running). Shots fa_start, fa_alongside,
--       fa_stopped, fa_busted.

local F = {}
local T, H

local function api() return H.onfootApi() end
local function cfg() return H.modCfg end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local function carMatrix(pos, f)
  return Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, pos.x, pos.y, pos.z)
end

local function groundAt(p)
  local hit = PHYS:Collide(v(p.x, p.y + 4, p.z), v(p.x, p.y - 6, p.z))
  return hit and hit.Point.y or nil
end

local function nearestChaser(p)
  local best, bd = nil, math.huge
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then
      local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(p)
      if d < bd then best, bd = { i = i, cop = cop }, d end
    end
  end
  return best, bd
end

local fa
local HOLD = 3.5     -- s the cop is held beside a running player
local STOP_WAIT = 4.0 -- s to be busted once stopped

local function faNode(T)
  if not fa or not fa.cop or fa.released then return end
  local p = api().getPosition()
  local pos = p + fa.side * 4.0
  local gy = groundAt(pos) or p.y
  pos = v(pos.x, gy + 0.6, pos.z)
  local ics = fa.cop.cop.Car:GetICS()
  ics:SetMatrix(carMatrix(pos, fa.fwd))
  ics.Velocity = fa.fwd * (fa.pedSpeed or 0)
end

local function finish(T, verdictFail, text)
  if fa.done then return end
  fa.done, fa.released = os.clock(), true
  T.log("RESULT %sfoot_alongside: %s", verdictFail and "FAIL " or "", text)
  T.log("KEYS release")
end

local function faTick(T, frame)
  if not fa or (fa.done and os.clock() - fa.done > 2.0) then
    if fa and fa.done and not fa.quit then fa.quit = true; T.quit() end
    return
  end
  if fa.done then return end
  local a = api()
  local now = os.clock()
  local here = a.getPosition()
  -- the ped's speed (for the cop held beside it)
  if fa.lastPos and fa.lastT and now > fa.lastT then
    local s = flat(here, fa.lastPos) / (now - fa.lastT)
    fa.pedSpeed = (fa.pedSpeed or s) * 0.8 + s * 0.2
  end
  fa.lastPos, fa.lastT = here, now
  local info = a.wantedInfo()
  local _, nd = nearestChaser(here)
  if not fa.nextLog or now >= fa.nextLog then
    fa.nextLog = now + 0.5
    T.log("BUST %s | wanted %d | bust timer %.2f/%.2f (rate %.2f) | nearest chasing cop %.1f m | running %s, %.1f m/s | %s",
          fa.phase, a.getWanted(), info.bustedFor or 0, info.bustTime, info.bustRate or 1, nd, tostring(a.isRunning()),
          fa.pedSpeed or 0, a.respawnPending() or "-")
  end
  local busted = a.respawnPending() == "busted"
  if fa.phase == "wait" then
    -- a chasing cop first (standing still brings the nearest one)
    local cop = nearestChaser(here)
    if cop then
      fa.phase, fa.t = "run", now
      if not fa.stand then T.log("KEYS down SPACE"); T.log("KEYS down UP") end
      T.log("%s: cop #%d chasing, %.0f m off", fa.stand and "standing" or "sprinting", cop.i, nd)
      T.log("SHOT fa_start")
    elseif now - fa.t > 40 then
      finish(T, true, "no cop came in 40 s")
    end
  elseif fa.phase == "run" then
    if busted then finish(T, true, string.format("busted before the cop was put beside you (%.1f s into the run)", now - fa.t)); return end
    if now - fa.t >= 1.0 then
      local cop = nearestChaser(here)
      if not cop then finish(T, true, "no chasing cop"); return end
      local h = a.getHeading()
      fa.fwd = v(math.sin(h), 0, math.cos(h))
      -- the side with room (a clear line 5 m out)
      local right = v(-fa.fwd.z, 0, fa.fwd.x)
      local up = v(0, 1.0, 0)
      fa.side = PHYS:Collide(here + up, here + right * 5 + up) == nil and right or right * -1
      fa.cop, fa.phase, fa.t, fa.minTimer = cop, "alongside", now, 0
      T.log("cop #%d held 4 m beside you (%s), you %s at %.1f m/s", cop.i, fa.side == right and "right" or "left",
            a.isRunning() and "running" or (fa.stand and "standing" or "not running"), fa.pedSpeed or 0)
    end
  elseif fa.phase == "alongside" then
    fa.runningAll = (fa.runningAll ~= false) and (fa.stand or a.isRunning())
    fa.maxTimer = math.max(fa.maxTimer or 0, info.bustedFor or 0)
    if now - fa.t > 1.5 and not fa.shot1 then fa.shot1 = true; T.log("SHOT fa_alongside") end
    if busted then
      finish(T, true, string.format("BUSTED %.1f s after a cop pulled up 4 m beside you while you %s (bust time %.2f s, rate %.2f)",
                                    now - fa.t, fa.stand and "stood" or "sprinted", info.bustTime, info.bustRate or 1))
      T.log("SHOT fa_busted")
      return
    end
    if now - fa.t >= HOLD then
      T.log("RESULT ok foot_alongside: not busted in %.1f s with a cop 4 m beside you while you sprinted (%.1f m/s; bust timer up to %.2f of %.2f s, rate %.2f)",
            HOLD, fa.pedSpeed or 0, fa.maxTimer, info.bustTime, info.bustRate or 1)
      fa.phase, fa.t = "stopped", now
      T.log("KEYS release")
    end
  elseif fa.phase == "stopped" then
    if now - fa.t > 0.3 and not fa.shot2 then fa.shot2 = true; T.log("SHOT fa_stopped") end
    if busted then
      T.log("SHOT fa_busted")
      finish(T, false, string.format("stopped with the cop beside you: BUSTED %.1f s later (bust time %.2f s); while sprinting the timer reached %.2f s",
                                     now - fa.t, info.bustTime, fa.maxTimer or 0))
      return
    end
    if now - fa.t > STOP_WAIT then
      finish(T, true, string.format("stopped with a cop 4 m beside you and not busted in %.0f s (timer %.2f)", STOP_WAIT, info.bustedFor or 0))
    end
  end
end

local function footAlongside()
  return {
    node = true,
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local c = cfg()
        c.starEvery = 1e9
        local mode = to()
        fa = { phase = "setup", stand = mode == "stand" }
        if mode == "old" then
          c.bustDistanceFootMoving, c.bustFootMovingRate = c.bustDistanceFoot, 1.0
          T.log("old foot bust rule (control): %.0f m, full rate while you run", c.bustDistanceFoot)
        end
        if fa.stand then T.log("standing (control): you never run") end
        T.nodeTick = function(T) faNode(T) end
      end },
    { at = 60, run = function(T) T.log("KEYS tap E") end },
    { at = 110, run = function(T)
        local a = api()
        T.log("on foot after E: %s", tostring(a.isOnFoot()))
        -- 10 m ahead of the car, facing along the road
        local m = Player.Car.Instance:GetMatrix()
        local f = m:GetRow(2) * -1.0
        local fl = math.sqrt(f.x * f.x + f.z * f.z)
        f = v(f.x / fl, 0, f.z / fl)
        local p = m:GetRow(3) + f * 10
        a.placePed(v(p.x, groundAt(p) or p.y, p.z), math.atan(f.x, f.z))
      end },
    { at = 140, run = function(T)
        api().raiseWanted("test crime")
        fa.phase, fa.t = "wait", os.clock()
        T.log("wanted %d; waiting for a chasing cop", api().getWanted())
      end },
    { from = 141, to = 1e9, each = function(T, frame) faTick(T, frame) end },
    { at = 6000, run = function(T) if fa and not fa.done then finish(T, true, "timed out in phase " .. tostring(fa.phase)) end end },
    { at = 6200, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.foot_alongside = footAlongside()
end

return F
