-------------------------------------------------------------------------------
-- Play-test 25 scenarios (playtest-25 branch, 2026-12-17). Each repeats a
-- finding from play (logs\20261217-*-play in the playtest-25 worktree).
--
--   pt25_foot_cam_wall [to=<x>,<z>,<heading deg>]
--       sf play (session 1, p30-p33): running (UP+SPACE) east along the
--       shop fronts at (-406, 17, -650), the ped ran into the building's
--       corner and stuck there; the on-foot camera sat in the building:
--       half the frame showed the city from inside the walls (back faces
--       culled). The scenario puts the ped at that spot facing the same way,
--       holds the real UP+SPACE for 8 s and every 0.25 s logs the ped, the
--       camera, and short rays (0.3 m) from the camera along the four flat
--       directions and up, plus the ray the mod's pull-in uses (the look
--       point to the camera) and the same ray backwards. RESULT FAIL when a
--       sample has the camera within camWallGap (0.3 m) of a wall or a wall
--       between the camera and the look point that the mod's ray (from
--       the look point) doesn't see. Shots fc_run_<n> every 2 s.
--
--   pt25_pier_hud [to=inland|<dz>]
--       sf play (session 3, p13-p21): stopped (0.6 m/s) at the end of the
--       waterfront pier at (-646, -1.6, -824) facing the bay, E: the
--       parked car tipped its nose over the edge, its origin went under
--       the bay's water level (-1.9) and the game's water message moved the
--       HUD lines mid-screen; the car didn't sink (no reset), so the mod's
--       fix (hudFix, run only after the game's reset jump, in a car) never
--       ran: line 2 stayed mid-screen, on foot and after driving off. The
--       scenario puts the car there with 0.6 m/s forward (to=<dz>: moved dz
--       m along its heading; to=inland: 8 m back, the control), taps the
--       real E, logs the parked car (position, up, depth under the water
--       level) for 8 s, gets back in with E and reverses off the pier
--       (real DOWN). The play log had "water: the car is 0.00 m under at
--       -646.3, -1.9, -824.9" and shot p13 "Sleep with the fishes!" with
--       both lines mid-screen. RESULT FAIL when the car went under the
--       water level and no HUD fix followed (carWaterStats().hudFixed unchanged) by
--       4 s after reversing off. Shots ph_water (in the car, before E),
--       ph_foot (on foot), ph_back (driving off): look where line 2 is.
--       Also RESULT FAIL when the ped dies on foot (getting out at the
--       pier's end: the exit spot on the pier's lip at y -2.0 is 0.1 m
--       under the bay's level -1.9; "DROWNED" with to=0.5).
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function okf(c) return c and "ok" or "FAIL" end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.2f, %.2f, %.2f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local function quiet()
  local c = H.modCfg
  c.carJobFirstDelay = 999
  c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
  c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
  c.bustTime, c.escapeTime = 999, 999
  c.payoffCopRange = 0
end

local function camPos()
  local ok, p = pcall(function() return Player.CamView.CurrentCamera:GetMatrix():GetRow(3) end)
  return ok and p or nil
end

-------------------------------------------------------------------------------
-- pt25_foot_cam_wall
-------------------------------------------------------------------------------
local FC = nil
local CAM_WALL_GAP = 0.3

local function fcStart()
  local x, z, hd = to():match("^([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)$")
  if x then return v(tonumber(x), 17.0, tonumber(z)), math.rad(tonumber(hd)) end
  -- play p30: (-406.28, 17.01, -649.88) facing (1.00, 0.05)
  return v(-406.28, 17.01, -649.88), math.atan(1.0, 0.05)
end

local function fcSample(T, now)
  local a = api()
  local p = a.getPosition()
  local c = camPos()
  if not p or not c then return end
  local look = p + v(0, H.modCfg.camLookHeight or 1.2, 0)
  local near, nearDir = 99, "-"
  local dirs = { { "+x", v(1, 0, 0) }, { "-x", v(-1, 0, 0) }, { "+z", v(0, 0, 1) }, { "-z", v(0, 0, -1) }, { "up", v(0, 1, 0) } }
  for _, d in ipairs(dirs) do
    local hit = PHYS:Collide(c, c + d[2] * CAM_WALL_GAP)
    if hit then
      local dist = hit.NormalizedDistance * CAM_WALL_GAP
      if dist < near then near, nearDir = dist, d[1] end
    end
  end
  -- the ped's own clearance to its sides (the mod stops it only by one ray ahead)
  local h = a.getHeading()
  local side = v(math.cos(h), 0, -math.sin(h))
  local mid = p + v(0, H.modCfg.wallCheckHeight or 1.0, 0)
  local pedGap = 99
  for _, sgn in ipairs({ 1, -1 }) do
    local hit = PHYS:Collide(mid, mid + side * (0.6 * sgn))
    if hit and hit.NormalizedDistance * 0.6 < pedGap then pedGap = hit.NormalizedDistance * 0.6 end
  end
  if pedGap < FC.samples.minPedGap then FC.samples.minPedGap = pedGap end
  local fwdHit = PHYS:Collide(look, c)     -- the mod's pull-in ray
  local backHit = PHYS:Collide(c, look)    -- the same line, from the camera
  local hidden = backHit ~= nil and fwdHit == nil
  local s = FC.samples
  s.n = s.n + 1
  if near < CAM_WALL_GAP then s.close = s.close + 1; if near < s.minNear then s.minNear, s.minAt = near, string.format("%s %s", vs(c), nearDir) end end
  if hidden then s.hidden = s.hidden + 1; s.hiddenAt = s.hiddenAt or vs(c) end
  T.log("t %.2f ped %s heading %.0f, wall %s to its side | cam %s %.2f m from the ped | wall within %.2f m: %s | look->cam %s, cam->look %s",
        now - FC.runAt, vs(p), math.deg(a.getHeading()), pedGap < 99 and string.format("%.2f m", pedGap) or "none", vs(c), flat(p, c),
        CAM_WALL_GAP, near < 99 and string.format("%.2f m (%s)", near, nearDir) or "none",
        fwdHit and string.format("hit %.2f", fwdHit.NormalizedDistance) or "clear",
        backHit and string.format("hit %.2f", backHit.NormalizedDistance) or "clear")
end

local function fcTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - FC.t
  local function go(ph) FC.phase, FC.t = ph, now end
  if FC.phase == "exit" then
    if a.isOnFoot() and not a.entryCam().busy() then T.log("on foot"); go("place")
    elseif not a.isOnFoot() and T.carSpeed() < 1 and (not FC.tapAt or now - FC.tapAt > 1.0) then T.log("KEYS tap E"); FC.tapAt = now
    elseif dt > 10 then T.log("RESULT FAIL never got out of the car"); go("end") end
  elseif FC.phase == "place" then
    a.placePed(FC.start, FC.heading)
    if dt > 1.0 then
      a.placePed(FC.start, FC.heading)
      T.log("ped placed at %s heading %.0f deg (camDistance %.1f)", vs(a.getPosition()), math.deg(FC.heading), H.modCfg.camDistance or -1)
      T.log("SHOT fc_start")
      go("wait")
    end
  elseif FC.phase == "wait" then
    if dt > 0.6 then
      T.log("KEYS down UP"); T.log("KEYS down SPACE")
      FC.runAt, FC.nextSample, FC.nextShot, FC.shotN = now, now + 0.25, now + 2.0, 0
      go("run")
    end
  elseif FC.phase == "run" then
    if now >= FC.nextSample then FC.nextSample = now + 0.25; fcSample(T, now) end
    if now >= FC.nextShot then
      FC.nextShot = now + 2.0
      FC.shotN = FC.shotN + 1
      T.log("SHOT fc_run_%d", FC.shotN)
    end
    if now - FC.runAt > 8.2 then
      T.log("KEYS release")
      local s = FC.samples
      local p = a.getPosition()
      T.log("ran %.1f m from %s to %s in 8 s", flat(FC.start, p), vs(FC.start), vs(p))
      T.log("RESULT %s the ped's body against the wall: closest %.2f m from its centre to a wall beside it (pedRadius %.2f)",
            okf(s.minPedGap >= (H.modCfg.pedRadius or 0.35) - 0.05), s.minPedGap < 99 and s.minPedGap or -1, H.modCfg.pedRadius or -1)
      T.log("RESULT %s on-foot camera while running along the wall: %d of %d samples within %.2f m of a wall (closest %.2f m at %s), %d with a wall between the camera and the ped the pull-in ray misses (first at %s)",
            okf(s.close == 0 and s.hidden == 0), s.close, s.n, CAM_WALL_GAP, s.minNear < 99 and s.minNear or -1, tostring(s.minAt),
            s.hidden, tostring(s.hiddenAt))
      go("end")
    end
  elseif FC.phase == "end" then
    if dt > 1.5 then T.quit() end
  end
end

local function footCamWall()
  return {
    gameBegins = function(T)
      FC = { samples = { n = 0, close = 0, hidden = 0, minNear = 99, minPedGap = 99 } }
      FC.start, FC.heading = fcStart()
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T) FC.phase, FC.t = "exit", os.clock() end },
    { from = 91, to = 1e9, each = function(T) if FC.phase then fcTick(T) end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt25_pier_hud
-------------------------------------------------------------------------------
local PH = nil

-- water over `p` (nil: not a water room), as world.lua's carDepth
local function waterDepth(p)
  local ok, depth = pcall(function()
    local room = Level:FindRoomId(p, -1)
    if not room or room <= 0 then return nil end
    local info = Level:GetRoomInfo(room)
    if info == nil or (info.Flags & 4) == 0 then return nil end
    return Level:GetWaterLevel(room) - p.y
  end)
  return ok and depth or nil
end

local function phCar(T, label)
  local m = Player.Car.Instance:GetMatrix()
  local p, up = m:GetRow(3), m:GetRow(1)
  local d = waterDepth(p)
  local fwd = m:GetRow(2) * -1.0
  local nose = p + fwd * 2.2
  local dn = waterDepth(nose)
  local okh, hl = pcall(function() return require("scripts/ModtownMadness/hudline").state() end)
  if not okh then hl = nil end
  T.log("%s: car %s up %.2f speed %.1f m/s, water over its origin %s, over its nose %s (%.2f) | on foot %s | hud pos %s | water stats entered %d resets %d hudFixed %d",
        label, vs(p), up.y, T.carSpeed(), d and string.format("%.2f m", d) or "none", dn and string.format("%.2f m", dn) or "none", nose.y, tostring(api().isOnFoot()),
        hl and tostring(hl.pos) or "?", PH.ws().entered, PH.ws().resets, PH.ws().hudFixed)
  return p, d
end

local function phTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - PH.t
  local function go(ph) PH.phase, PH.t = ph, now end
  if PH.phase == "place" then
    local dz = tonumber(to()) or 0
    if to() == "inland" then dz = -8 end
    local dir = v(0.07, 0, -0.99)
    local l = math.sqrt(dir.x * dir.x + dir.z * dir.z)
    dir = v(dir.x / l, 0, dir.z / l)
    PH.dir = dir
    local pos = v(-645.97, -1.58, -824.16) + dir * dz
    H.CJ.placeCar(pos, dir)
    T.log("car put at %s facing (%.2f, %.2f) (to=%s)", vs(pos), dir.x, dir.z, to())
    go("roll")
  elseif PH.phase == "roll" then
    if not PH.nextR or now >= PH.nextR then
      PH.nextR = now + 0.5
      local p, d = phCar(T, string.format("in the car +%.1f s", dt))
      if d and d > 0 then PH.under = PH.under or string.format("%.2f m under at %s, in the car", d, vs(p)) end
    end
    if dt > 1.4 and not PH.shotIn then PH.shotIn = true; T.log("SHOT ph_water") end
    if dt > 3.0 then
      Player.Car:GetICS().Velocity = PH.dir * 0.6
      phCar(T, "before E")
      T.log("KEYS tap E")
      PH.fixed0 = PH.ws().hudFixed
      go("foot")
    end
  elseif PH.phase == "foot" then
    if a.isOnFoot() and not PH.exitAt then local q = a.getPosition(); PH.exitAt = v(q.x, q.y, q.z) end
    if not PH.nextS or now >= PH.nextS then
      PH.nextS = now + 0.5
      local p, d = phCar(T, string.format("on foot +%.1f s", dt))
      if d and d > 0 then PH.under = PH.under or string.format("%.2f m under at %s, %.1f s after E", d, vs(p), dt) end
      if not PH.first then PH.first = p end
      if flat(p, PH.first) > 40 then PH.reset = true end
      if a.getHealth() <= 0 and not PH.dead then
        PH.dead = string.format("health 0 %.1f s after getting out, ped at %s", dt, vs(a.getPosition()))
        T.log("ped died: %s", PH.dead)
      end
    end
    if dt > 2.5 and not PH.shotFoot then PH.shotFoot = true; T.log("SHOT ph_foot") end
    if dt > 8 then
      if not a.isOnFoot() then T.log("RESULT FAIL never got out"); go("end"); return end
      T.log("KEYS tap E")
      go("in")
    end
  elseif PH.phase == "in" then
    if dt > 2.0 then
      phCar(T, "back in")
      T.log("KEYS down DOWN")
      go("back")
    end
  elseif PH.phase == "back" then
    if dt > 1.5 and not PH.up then PH.up = true; T.log("KEYS up DOWN") end
    if dt > 4.0 then
      local p = phCar(T, "reversed off")
      T.log("SHOT ph_back")
      local fixed = PH.ws().hudFixed - PH.fixed0
      local exitPos = PH.exitAt and vs(PH.exitAt) or "?"
      T.log("RESULT %s getting out at the pier's end: %s (got out at %s)", okf(not PH.dead), PH.dead or "alive", exitPos)
      if not PH.under and PH.ws().entered > 0 then PH.under = string.format("the mod's own check: %d time(s)", PH.ws().entered) end
      if PH.under then
        T.log("RESULT %s the parked car went under the water level (%s); game reset %s; HUD fixes since %d",
              okf(fixed > 0), PH.under, tostring(PH.reset or false), fixed)
      else
        T.log("RESULT ok the parked car stayed dry (control); HUD fixes %d", fixed)
      end
      go("end")
    end
  elseif PH.phase == "end" then
    if dt > 1.5 then T.quit() end
  end
end

local function pierHud()
  return {
    gameBegins = function(T)
      PH = { ws = function() return api().carWaterStats() end }
      persist().useFile(false)
      quiet()
      -- a car order, so HUD line 2 shows its route (where the lines are)
      H.modCfg.carJobFirstDelay = 1.0
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T) PH.phase, PH.t = "place", os.clock() end },
    { from = 91, to = 1e9, each = function(T) if PH.phase then phTick(T) end end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pt25_foot_cam_wall = footCamWall()
  scenarios.pt25_pier_hud = pierHud()
end

return P
