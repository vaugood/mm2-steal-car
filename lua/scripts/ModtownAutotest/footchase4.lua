-------------------------------------------------------------------------------
-- Foot chase 4 scenarios (foot-chase-4 branch, 2026-12-20).
--
--   fc4_ram_reverse
--       A cop driving into your reversing car isn't your ram (copRamShare).
--       Play-test 30 (sf, logs\20261220-175532-play p5-p7): reversing in a
--       cab at 8 m/s, a patrol car drove into the back of it at ~15 m/s:
--       "crash into cop #0: 8.0 m/s towards it (closing 23.0)", cop_ram,
--       2 stars, busted 3 s later. Your car is put on the open road, the
--       nearest idle cop 25 m behind it facing it, held there 2 s; then
--       real DOWN (reverse, held to the touch); once you reverse at 4 m/s
--       the cop is driven at you at 15 m/s (its velocity set each frame, kept on
--       the line) until 10 m apart, then let go: the cars touch with you at
--       9-10 m/s. 4 s later: the crimes. RRF lines frame by frame
--       within 12 m (your and its speed along the line, damage, the crash).
--       RESULT FAIL when a cop_ram counted (the cop did most of the
--       closing). Control: cfg=copRamShare:false (must FAIL). A ram on a
--       still cop still counts: stars_climb (it rams stopped cops). (A
--       to=still mode here was dropped: an idle cop held still, or crept at
--       1 m/s by its velocity, isn't simulated, and your car went straight
--       through it.) Shots rr_before, rr_hit, rr_after.
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local RR = nil

local function rrKeys(want)
  if want == RR.held then return end
  if RR.held then T.log("KEYS up %s", RR.held) end
  if want then T.log("KEYS down %s", want) end
  RR.held = want
end

local function rrShot(name)
  T.log("SHOT %s", name)
end

local function holdCop(vel)
  local ics = RR.cop.Car:GetICS()
  if vel then
    -- kept on the line behind your car, facing it, moving at `vel`
    local p = ics:GetPosition()
    local along = (p.x - RR.base.x) * RR.d.x + (p.z - RR.base.z) * RR.d.z
    local m = RR.m
    m.m30, m.m31, m.m32 = RR.base.x + RR.d.x * along, RR.copY, RR.base.z + RR.d.z * along
    ics:SetMatrix(m)
    ics.Velocity, ics.AngVelocity = v(RR.d.x * vel, 0, RR.d.z * vel), v(0, 0, 0)
  else
    ics:SetMatrix(RR.m0)
    ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
  end
end

local function rrTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - RR.t
  local function go(p) RR.phase, RR.t = p, now end
  -- frame by frame around the touch: your velocity along the line, damage, the crash the mod logged
  if RR.cop and RR.phase ~= "end" and RR.phase ~= "pick" and RR.phase ~= "settle" then
    local gap = flat(Player.Car.Instance:GetMatrix():GetRow(3), RR.cop.Car.Instance:GetMatrix():GetRow(3))
    if gap < 12 and (RR.phase == "close" or dt < 1.5) then
      local vel, cv = Player.Car:GetICS().Velocity, RR.cop.Car:GetICS().Velocity
      local lc = select(2, a.crimeStats()).lastCrash
      T.log("RRF gap %.2f, you %.1f m/s along the line, cop %.1f, damage %.0f, crash %s, wanted %d", gap,
            vel.x * RR.d.x + vel.z * RR.d.z, cv.x * RR.d.x + cv.z * RR.d.z, Player.Car.CarDamage.DamageAmount,
            (lc and lc ~= RR.crash0) and string.format("%s #%s yours %.1f closing %.1f jolt %.1f dmg %.0f", tostring(lc.kind), tostring(lc.i),
              lc.mine or -1, lc.closing or -1, lc.jolt or -1, lc.damage or -1) or "-", a.getWanted())
    end
  end
  if RR.phase == "pick" then
    local car = Player.Car.Instance:GetMatrix()
    local here = car:GetRow(3)
    local f = car:GetRow(2) * -1.0
    local fl = math.sqrt(f.x * f.x + f.z * f.z)
    RR.d = v(f.x / fl, 0, f.z / fl)
    local best
    for i = 0, AIMAP.NumPolice - 1 do
      local c = AIMAP:Police(i)
      if c and c.Car and not c.InPursuit and not c.IsDamagedOut then
        local d = c.Car.Instance:GetMatrix():GetRow(3):Dist(here)
        if not best or d < best.d then best = { i = i, cop = c, d = d } end
      end
    end
    if not best then T.log("RESULT FAIL set-up: no idle cop"); go("end") return end
    RR.i, RR.cop = best.i, best.cop
    -- 40 m behind your car, facing the way it faces (at its rear)
    RR.base = v(here.x - RR.d.x * 25, here.y, here.z - RR.d.z * 25)
    RR.copY = here.y
    local r = v(-RR.d.z, 0, RR.d.x)
    RR.m0 = Matrix34(r.x, 0, r.z, 0, 1, 0, -RR.d.x, 0, -RR.d.z, RR.base.x, RR.copY, RR.base.z)
    RR.m = Matrix34(r.x, 0, r.z, 0, 1, 0, -RR.d.x, 0, -RR.d.z, RR.base.x, RR.copY, RR.base.z)
    holdCop(nil)
    T.log("cop #%d (%.0f m off) put 25 m behind your car at %s, facing it; your car at %s", best.i, best.d, vs(RR.base), vs(here))
    go("settle")
  elseif RR.phase == "settle" then
    holdCop(nil)
    if dt > 2.0 and not RR.held then
      rrShot("rr_before")
      RR.crash0 = select(2, a.crimeStats()).lastCrash
      rrKeys("DOWN")
    end
    -- (the cop sets off once you reverse at 4 m/s: about 8-10 m/s at the touch)
    if RR.held and T.carSpeed() >= 4 then
      T.log("reversing at %.1f m/s (DOWN held to the touch), the cop %s", T.carSpeed(), "drives at you at 15 m/s")
      go("close")
    end
  elseif RR.phase == "close" then
    local gap = flat(Player.Car.Instance:GetMatrix():GetRow(3), RR.cop.Car.Instance:GetMatrix():GetRow(3))
    local lc = select(2, a.crimeStats()).lastCrash
    local hit = lc ~= nil and lc ~= RR.crash0
    if not hit and gap > 4.5 and dt < 5 then
      -- (held on its line until 10 m off, then let go at 15 m/s: forced
      -- through the touch, the cars overlapped and no crash was logged)
      if gap > 10 then holdCop(15) end
      if now - (RR.logAt or 0) > 0.25 then
        RR.logAt = now
        T.log("RR gap %.1f m, your car %.1f m/s, cop %.1f m/s", gap, T.carSpeed(), T.carSpeed(RR.cop.Car))
      end
    else
      T.log("contact: gap %.1f m, crash logged %s (%s), your car %.1f m/s, cop %.1f m/s", gap, tostring(hit),
            lc and string.format("cop? %s #%s, yours %.1f towards it, closing %.1f", tostring(lc.kind), tostring(lc.i),
                                  lc.mine or -1, lc.closing or -1) or "-", T.carSpeed(), T.carSpeed(RR.cop.Car))
      rrShot("rr_hit")
      go("after")
    end
  elseif RR.phase == "after" then
    if dt > 0.5 then rrKeys(nil) end
    if dt > 4.0 then
      rrShot("rr_after")
      local rams = 0
      for _, c in ipairs(a.crimes()) do if c.kind == "cop_ram" and c.seen then rams = rams + 1 end end
      local cs, cw = a.crimeStats()
      local lc = cw.lastCrash
      local detail = string.format("cop_ram counted %d, stars %d, crash: yours %.1f m/s towards it, closing %.1f, not-ours %d (copRamShare %s)",
                                   rams, a.getWanted(), lc and lc.mine or -1, lc and lc.closing or -1, cw.ramNotOurs or 0,
                                   tostring(H.modCfg.copRamShare))
      if not lc or lc == RR.crash0 then
        T.log("RESULT FAIL set-up: no crash with the cop logged (%s)", detail)
      else
        T.log("RESULT %s a cop driving into your reversing car: %s", rams == 0 and "ok" or "FAIL", detail)
      end
      go("end")
    end
  elseif RR.phase == "end" then
    rrKeys(nil)
    if dt > 1.0 then T.quit() end
  end
end

local function ramReverse()
  return {
    gameBegins = function(T)
      RR = {}
      local c = H.modCfg
      c.carJobFirstDelay = 999
      c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 60, run = function(T) RR.phase, RR.t = "pick", os.clock() end },
    { from = 61, to = 1e9, each = function(T) if RR.phase then rrTick(T) end end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.fc4_ram_reverse = ramReverse()
end

return P
