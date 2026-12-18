-------------------------------------------------------------------------------
-- Modtown Madness 2 autotest: on-foot feel (foot-feel branch, 2026-12-17):
-- the exit shot's blend into the on-foot camera and turning on foot.
-- Registered from main.lua. Real keys throughout.
--
--   ff_blend [to=move|wall]
--       Your car on the open road, real E out (the exit shot), then the
--       camera is read every frame from the shot's end for 1 s: its real
--       position (CurrentCamera), the step since the frame before, whether
--       it is ever inside the car's box, the blend's state. RESULT FAIL
--       unless the blend ran and ended 'done', the biggest camera step over
--       the hand-over is under 1.0 m (the old cut: one step of 5 m+), the
--       camera never went inside the car, and 1 s on it is the on-foot
--       camera 3-7 m from the ped. cfg=exitCamBlend:false is the control:
--       RESULT FAIL unless there was no blend and one step of 2 m+ (today's
--       cut). to=move: UP and LEFT held from the end of the shot: RESULT
--       FAIL unless the blend still ends 'done' and the ped walked 0.4 m+
--       and turned during it. to=wall: a spot (searched with the mod's own
--       exitPlan / blendCheck) where the shot is clear but the blend's
--       curve meets a wall or a car: RESULT FAIL unless the blend was
--       refused and the camera cut (a step of 2 m+). Shots ffb_<tag>_mid
--       (~0.1-0.2 s into the blend), ffb_<tag>_after (1 s on).
--   ff_turn
--       Out with the api (no shot), then real keys: LEFT tapped 3 times
--       standing, LEFT held ~1 s standing, then running (UP SPACE): LEFT
--       tapped twice and held ~1 s. Per part: the heading change, how long
--       the game saw the key (ioKeyboard.GetKey frames), the rate. The
--       first frames of each hold log Input:GetSteering (does the keyboard
--       ramp by itself?). The body's facing against the heading at the end
--       of the standing hold and 0.3 s after. Then a standing U-turn: LEFT
--       held until the heading has turned 180 degrees (the time from the
--       key being seen). RESULT FAIL (footTurnFeel on) when a standing tap
--       turns 5.5 degrees+ (old ~7), a 1 s hold (standing or running, scaled
--       to 1 s of key) under 140 degrees (old ~145), the U-turn takes over
--       1.35 s (old 1.40), or (footTurnBody) the body is 10 degrees+ off the
--       heading after the standing hold.
--       cfg=footTurnFeel:false,footTurnBody:false gives the old numbers.
--   ff_corner
--       Out with the api, run (UP SPACE) 1.5 s along the road, then hold
--       the key that turns across the road ahead of the car until the
--       heading has turned 90 degrees. RESULT FAIL when that takes over
--       0.9 s from the key being seen or the run's sideways reach before
--       facing the new way is over 5.5 m (a corner you couldn't take).
--       cfg=footTurnFeel:false for the old numbers. Shot ffc_turn.
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function ec() return api().entryCam() end
local function mod() return modsystem.getMod("modtownmadness") end
local function persist() return require("scripts/ModtownMadness/persist") end
local function okf(c) return c and "ok" or "FAIL" end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.2f, %.2f, %.2f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function dist3(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function deg(r) return r * 180 / math.pi end
local function wrap(a)
  while a > math.pi do a = a - 2 * math.pi end
  while a < -math.pi do a = a + 2 * math.pi end
  return a
end

local function quiet()
  local c = H.modCfg
  c.carJobFirstDelay = 999
  c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
  c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
  c.bustTime, c.escapeTime = 999, 999
  c.payoffCopRange = 0
end

local function camNow()
  local view = Player.CamView
  local name = "other"
  for _, n in ipairs({ "NearCam", "FarCam", "IndCam", "XCam", "PovCam", "DashCam", "FreeCam", "PointCam" }) do
    local ok, yes = pcall(function() return view:IsCurrentCamera(Player[n]) end)
    if ok and yes then name = n; break end
  end
  local ok, p = pcall(function() return view.CurrentCamera:GetMatrix():GetRow(3) end)
  return name, ok and p or nil
end

-- inside the player car's box (its matrix, CarSim.Size), grown by `gap`?
local function inCarBox(p, gap)
  local m = Player.Car.Instance:GetMatrix()
  local s = Player.Car.CarSim.Size
  local d = p - m:GetRow(3)
  local function along(r) return d.x * r.x + d.y * r.y + d.z * r.z end
  return math.abs(along(m:GetRow(0))) < s.x / 2 + gap and math.abs(along(m:GetRow(1))) < s.y / 2 + gap
     and math.abs(along(m:GetRow(2))) < s.z / 2 + gap
end

-- a tiny step machine: steps = { function(T, S) -> nil (next) | "wait" (call again next frame) | seconds (wait) }
local function machine(steps, opts)
  local S = { k = 1, wait = 0 }
  opts = opts or {}
  return {
    gameBegins = function(T)
      S = { k = 1, wait = 0 }
      persist().useFile(false)
      quiet()
      if opts.begins then opts.begins(T, S) end
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { from = 60, to = 1e9, each = function(T)
        if opts.each then opts.each(T, S) end
        if S.quit then return end
        if os.clock() < S.wait then return end
        local f = steps[S.k]
        if not f then S.quit = true; T.log("%s: done", opts.name or "footfeel"); T.quit(); return end
        local ok, r = pcall(f, T, S)
        if not ok then T.log("RESULT FAIL %s: step %d error: %s", opts.name or "footfeel", S.k, tostring(r)); r = "stop" end
        if r == "wait" then return end
        if r == "stop" then S.quit = true; T.quit(); return end
        S.k = S.k + 1
        if type(r) == "number" then S.wait = os.clock() + r end
      end },
    { at = 1e9, done = true },
    paused = opts.paused,  -- (onUpdateGame runs while ROOT.Paused: the blend's screenshots)
  }
end

-- out of the car with the api (no shot), once it stands still; "wait" until then
local function apiExit(T, S)
  S.exitFrom = S.exitFrom or os.clock()
  if not api().isOnFoot() then
    if os.clock() - S.exitFrom > 6 then T.log("RESULT FAIL set-up: couldn't get out (car speed %.1f m/s)", T.carSpeed()); return "stop" end
    if T.carSpeed() > 0.3 then return "wait" end
    api().exitCar()
    if not api().isOnFoot() then return "wait" end
  end
  return nil
end

-------------------------------------------------------------------------------
-- ff_blend
-------------------------------------------------------------------------------
-- where updateCamera would put the orbit camera for a ped at `p` facing `fw`
local function predictOrbit(p, fw)
  local c = H.modCfg
  local target = p + v(0, c.camLookHeight, 0)
  local dist, height = c.camDistance, c.camHeight - c.camLookHeight
  local hit = PHYS:Collide(target, target + v(0, height, 0) - fw * dist)
  if hit then dist = dist * math.max(0.1, hit.NormalizedDistance - 0.05) end
  return target + v(0, height, 0) - fw * dist
end

local function carMatrix(c, f)
  local r = v(-f.z, 0, f.x)
  return Matrix34(r.x, 0, r.z, 0, 1, 0, -f.x, 0, -f.z, c.x, c.y, c.z)
end

local function groundNear(p, y0)
  local hit = PHYS:Collide(v(p.x, y0 + 4, p.z), v(p.x, y0 - 6, p.z))
  return hit and hit.Point.y or nil
end

-- what the mod would do on E for a car at `m`: "blend", "refused: why" or "no shot: why"
local function outcome(m)
  local size = Player.Car.CarSim.Size
  local spot, side = require("scripts/ModtownMadness/world").exitSpot(m)
  if not spot then return "no exit" end
  local plan, why = ec().exitPlan(m, size, spot, side)
  if not plan then return "no shot: " .. tostring(why) end
  local b = predictOrbit(plan.goal, plan.fw)
  local ctl, no = ec().blendCheck(plan, plan.cam, b)
  if ctl then return "blend" end
  return "refused: " .. tostring(no), plan
end

-- the wall search: a few candidates a frame (rays are short, there are many)
local function wallSearch(WS)
  local start = WS.start
  local size = Player.Car.CarSim.Size
  WS.cands = WS.cands or {}
  if not WS.built then
    WS.built = true
    for r = 6, 120, 3 do
      local n = math.max(8, math.floor(r * 0.6))
      for k = 0, n - 1 do
        local a = 2 * math.pi * k / n
        for h = 0, 7 do WS.cands[#WS.cands + 1] = { r = r, a = a, h = h * math.pi / 4 } end
      end
    end
    WS.i = 0
  end
  -- (a time budget a frame: each candidate's blend check looks at every traffic car)
  local stop = os.clock() + 0.01
  while os.clock() < stop do
    WS.i = WS.i + 1
    local c = WS.cands[WS.i]
    if not c then return false end
    local x, z = start.x + math.cos(c.a) * c.r, start.z + math.sin(c.a) * c.r
    local g = groundNear(v(x, 0, z), start.y)
    if g and math.abs(g - start.y) < 6 then
      local f = v(math.sin(c.h), 0, math.cos(c.h))
      local cpos = v(x, g + 0.6, z)
      local gf, gb = groundNear(cpos + f * (size.z / 2), g), groundNear(cpos - f * (size.z / 2), g)
      local level = gf and gb and math.abs(gf - g) < 0.25 and math.abs(gb - g) < 0.25
      -- the car's own box clear of the city
      local k0 = v(x, g + 0.8, z)
      local r0 = v(-f.z, 0, f.x)
      local free = level and not PHYS:Collide(k0 - f * (size.z / 2 + 0.3), k0 + f * (size.z / 2 + 0.3))
                   and not PHYS:Collide(k0 - r0 * (size.x / 2 + 0.2), k0 + r0 * (size.x / 2 + 0.2))
      if free then
        WS.tries = (WS.tries or 0) + 1
        local m = carMatrix(cpos, f)
        local got, plan = outcome(m)
        WS.seen = WS.seen or {}
        local key = got:gsub(" %(.*", "")
        WS.seen[key] = (WS.seen[key] or 0) + 1
        -- (traffic passing by refuses a curve for a moment: not what this looks for)
        if got:find("^refused") and not got:find("another car") then
          -- the same with the car settled a little off (0.25 m, 4 degrees)
          local same = true
          local function turned(d)
            local a = math.rad(d)
            return v(f.x * math.cos(a) - f.z * math.sin(a), 0, f.x * math.sin(a) + f.z * math.cos(a))
          end
          for _, alt in ipairs({ { f * 0.25, f }, { f * -0.25, f }, { r0 * 0.25, f }, { r0 * -0.25, f },
                                 { v(0, 0, 0), turned(4) }, { v(0, 0, 0), turned(-4) } }) do
            if same then same = outcome(carMatrix(cpos + alt[1], alt[2])):find("^refused") ~= nil end
          end
          if same and not (WS.bad and WS.bad(cpos)) then
            WS.found, WS.why, WS.plan = m, got, plan
            return true
          end
        end
      end
    end
  end
  return nil  -- (more next frame)
end

local function blendScenario()
  local mode = (to():find("move") and "move") or (to():find("wall") and "wall") or "open"
  -- to=..._shots: the game is paused (ROOT.Paused) at 0.12 s and 0.25 s into
  -- the blend for a screenshot each (a shot taken while it runs lands after
  -- it: the runner's 30-100 ms plus the capture); the camera steps aren't
  -- judged then (the pauses make big frames)
  local shots = to():find("shots") ~= nil
  local B = {}
  -- (cfg=exitCamBlendMaxLift:-1: no lift allowed, so a curve that must go over
  -- the roof is refused: the fallback cut on demand)
  local function forced() return (H.modCfg.exitCamBlendMaxLift or 2) < 0 end
  local function blendWanted() return H.modCfg.exitCamBlend ~= false and mode ~= "wall" and not forced() end
  local tag = "ffb_" .. mode  -- (+ "_off" with exitCamBlend false: set when the game begins, after cfg= overrides)

  -- each frame from E: the camera and the blend
  local function watch(T, S)
    if not B.eAt then return end
    local now = os.clock()
    if B.pausedUntil then
      if now < B.pausedUntil then return end
      B.pausedUntil = nil
      ROOT.Paused = false
      B.lastCam = nil  -- (the step over the pause isn't a frame's)
      return
    end
    local e = ec()
    local st, bl = e.state(), e.blending()
    local name, at = camNow()
    if st and st.kind == "exit" then
      B.sawShot = true
      B.shotLen, B.shotT = st.len, st.t
      if mode == "move" and not B.keysDown and st.t >= st.len - 0.05 then
        B.keysDown = true
        T.log("KEYS down UP")
        T.log("KEYS down LEFT")
        T.log("%s: UP and LEFT down at %.2f s into the shot", tag, st.t)
      end
    elseif B.sawShot and not B.shotEnd then
      B.shotEnd = now
      if bl then
        T.log("%s: car roof %.2f m over the road, curve control point %s (%.2f m over the road), from %s to %s", tag,
              bl.plan.roof - bl.plan.road, vs(bl.ctl), bl.ctl.y - bl.plan.road, vs(bl.a), vs(bl.b0))
      end
      B.pos0, B.h0 = api().getPosition(), api().getHeading()
      B.blendSeen = bl ~= nil
      B.lastStats = e.stats().blend.last
      T.log("%s: shot ended '%s' after %.2f s; blend %s", tag, tostring(e.stats().last and e.stats().last.ended),
            B.shotT or -1, bl and string.format("running (%.2f s, %s)", bl.len, bl.lifted and "over the roof" or "straight")
            or ("none" .. (B.lastStats and B.lastStats.refused and (": refused '" .. B.lastStats.refused .. "'") or "")))
    end
    if bl then
      B.blendSeen = true
      B.blendLast = bl
      B.blendFrames = (B.blendFrames or 0) + 1
      B.shotIdx = B.shotIdx or 1
      local at1 = ({ 0.12, 0.25 })[B.shotIdx]
      if shots and at1 and bl.t >= at1 then
        B.shotIdx = B.shotIdx + 1
        ROOT.Paused = true
        B.pausedUntil = now + 0.7
        T.log("SHOT %s_mid%d", tag, B.shotIdx - 1)
        T.log("%s mid-blend (%.2f s of %.2f, eased %.2f): camera %s at %s, planned (last frame) %s, look %s; ped %s",
              tag, bl.t, bl.len, bl.k or -1, name, vs(at), vs(bl.pos), vs(bl.look), vs(api().getPosition()))
      end
    end
    -- the camera's steps from the last shot frame on (the camera reads as drawn last frame)
    if at and (B.sawShot) then
      if B.lastCam and B.shotEnd and now - B.shotEnd <= 0.8 then
        local d = dist3(at, B.lastCam)
        if d > (B.maxStep or 0) then B.maxStep, B.maxStepAt = d, now - B.shotEnd end
        if inCarBox(at, 0) then B.inCar = (B.inCar or 0) + 1 end
        B.steps = B.steps or {}
        if #B.steps < 40 then B.steps[#B.steps + 1] = string.format("%.2f", d) end
      end
      B.lastCam = at
    end
    if B.shotEnd and not B.endedLogged and not bl and B.blendSeen then
      B.endedLogged = true
      B.blendEnded = B.blendLast and B.blendLast.ended
      B.pos1, B.h1 = api().getPosition(), api().getHeading()
      T.log("%s: blend ended '%s' %.2f s after the shot; ped moved %.2f m, turned %.1f deg during it", tag, tostring(B.blendEnded),
            now - B.shotEnd, flat(B.pos1, B.pos0), deg(wrap(B.h1 - B.h0)))
    end
  end

  local steps = {
    function(T, S)
      if mode ~= "wall" then return end
      -- find a spot whose blend is refused
      local WS = B.WS or { start = Player.Car.Instance:GetMatrix():GetRow(3), bad = function(p)
        for _, q in ipairs(B.badSpots or {}) do if flat(p, q) < 1.5 then return true end end
        return false
      end }
      B.WS = WS
      local r = wallSearch(WS)
      if r == nil then return "wait" end
      if r == false then
        local t = {}
        for k, n in pairs(WS.seen or {}) do t[#t + 1] = k .. " " .. n end
        T.log("RESULT ff_blend wall search: no spot within 120 m where a wall or the car refuses the blend (%d car placements: %s); the cut is checked with cfg=exitCamBlendMaxLift:-1",
              WS.tries or 0, table.concat(t, ", "))
        return "stop"
      end
      T.log("%s: spot %s after %d tries: %s", tag, vs(WS.found:GetRow(3)), WS.tries or 0, WS.why)
      local ics = Player.Car:GetICS()
      ics:SetMatrix(WS.found)
      ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
      return 1.5
    end,
    function(T, S)
      if mode ~= "wall" then return end
      local m = Player.Car.Instance:GetMatrix()
      local moved = flat(m:GetRow(3), B.WS.found:GetRow(3))
      local got = outcome(m)
      T.log("%s: settled %.2f m off the spot; now: %s", tag, moved, got)
      if not got:find("^refused") then
        B.badSpots = B.badSpots or {}
        B.badSpots[#B.badSpots + 1] = B.WS.found:GetRow(3)
        if #B.badSpots > 4 then T.log("RESULT FAIL set-up: the car settled off 5 spots"); return "stop" end
        B.WS.found = nil
        S.k = 0  -- (search again from where it stopped)
        return
      end
      T.log("SHOT %s_car", tag)
      return 0.5
    end,
    function(T, S)
      if T.carSpeed() > 0.3 then return "wait" end
      tag = "ffb_" .. mode .. (H.modCfg.exitCamBlend == false and "_off" or "") .. (forced() and "_forced" or "")
      B.presses0 = api().inputStats().presses
      B.eAt = os.clock()
      T.log("%s: E (exitCamBlend %s, %.2f s)", tag, tostring(H.modCfg.exitCamBlend), H.modCfg.exitCamBlendTime or -1)
      T.log("KEYS tap E")
    end,
    function(T, S)
      if os.clock() - B.eAt > 6 then T.log("RESULT FAIL %s: no shot and no swap in 6 s", tag); return "stop" end
      if not B.shotEnd or ec().blending() or B.pausedUntil then return "wait" end
      return shots and 0.6 or (1.0 - (os.clock() - B.shotEnd))
    end,
    function(T, S)
      if B.keysDown then T.log("KEYS up UP"); T.log("KEYS up LEFT") end
      local name, at = camNow()
      local p = api().getPosition()
      local camPed = at and p and flat(at, p) or -1
      T.log("SHOT %s_after", tag)
      T.log("%s 1 s on: camera %s %.2f m from the ped; steps from the shot's end: %s", tag, name, camPed,
            table.concat(B.steps or {}, " "))
      local foot = api().isOnFoot() and name == "XCam" and camPed > 3 and camPed < 7
      local bs = ec().stats().blend
      local refusedWhy = B.lastStats and B.lastStats.refused
      T.log("%s blend stats: started %d, refused %s, ended %s", tag, bs.started,
            (function() local t = {} for k, n in pairs(bs.refused) do t[#t + 1] = k .. "=" .. n end return table.concat(t, ", ") end)(),
            (function() local t = {} for k, n in pairs(bs.ended) do t[#t + 1] = k .. "=" .. n end return table.concat(t, ", ") end)())
      if not B.sawShot then
        T.log("RESULT FAIL %s: no exit shot (%s)", tag, tostring(ec().stats().last and ec().stats().last.skipped))
        return
      end
      if blendWanted() then
        local ok = B.blendSeen and B.blendEnded == "done" and ((B.maxStep or 99) < 1.0 or shots) and not B.inCar and foot
        T.log("RESULT %s %s: blend %s, ended '%s', biggest camera step %.2f m (at %.2f s), inside the car %d frames, on-foot camera after: %s",
              okf(ok), tag, B.blendSeen and ((B.blendLast and B.blendLast.lifted) and "over the roof" or "straight") or "NONE",
              tostring(B.blendEnded), B.maxStep or -1, B.maxStepAt or -1, B.inCar or 0, tostring(foot))
        if mode == "move" then
          local moved = B.pos1 and flat(B.pos1, B.pos0) or 0
          local turned = B.h1 and deg(wrap(B.h1 - B.h0)) or 0
          T.log("RESULT %s %s: under control during the blend: walked %.2f m, turned %.1f deg, blend ended '%s'",
                okf(moved >= 0.4 and math.abs(turned) >= 3 and B.blendEnded == "done"), tag, moved, turned, tostring(B.blendEnded))
        end
      else
        local ok = not B.blendSeen and (B.maxStep or 0) >= 2.0 and foot and not B.inCar
        T.log("RESULT %s %s: a cut expected (%s): blend %s%s, biggest camera step %.2f m, inside the car %d frames, on-foot camera after: %s",
              okf(ok), tag, (mode == "wall" or forced()) and "blend refused" or "exitCamBlend off", B.blendSeen and "RAN" or "none",
              refusedWhy and (" (refused '" .. refusedWhy .. "')") or "", B.maxStep or -1, B.inCar or 0, tostring(foot))
        if mode == "wall" or forced() then
          T.log("RESULT %s %s: refused for '%s' (search said '%s')", okf(refusedWhy ~= nil), tag, tostring(refusedWhy), tostring(B.WS and B.WS.why))
        end
      end
      return 0.8
    end,
  }
  return machine(steps, { name = "ff_blend", each = watch, paused = shots, begins = function()
    tag = "ffb_" .. mode .. (H.modCfg.exitCamBlend == false and "_off" or "") .. (forced() and "_forced" or "")
  end })
end

-------------------------------------------------------------------------------
-- ff_turn / ff_corner
-------------------------------------------------------------------------------
-- the angle between the ped's body (faces -Z) and its heading, degrees
local function bodyOff()
  local ped = api().getPed()
  local f = ped:GetMatrix():GetRow(2) * -1.0
  return math.abs(deg(wrap(math.atan(f.x, f.z) - api().getHeading())))
end

local function turnScenario()
  local R = {}
  local feel = function() return H.modCfg.footTurnFeel ~= false end
  -- heading unwrapped, key frames, steering log
  local function each(T, S)
    if not R.h then return end
    local h = api().getHeading()
    R.acc = R.acc + wrap(h - R.h)
    R.h = h
    local dt = R.lastT and (os.clock() - R.lastT) or 0
    R.lastT = os.clock()
    local down = ioKeyboard.GetKey(DIK_LEFT)
    if down then R.held = R.held + dt end
    if R.logSteer and R.logSteer > 0 and (down or R.steerStarted) then
      R.steerStarted = true
      R.logSteer = R.logSteer - 1
      local ft = mod().footturn
      local hold = ft and ft.held() or -1
      local l = ft and ft.last or {}
      T.log("STEER %s: GetSteering %.2f, key %s, ramp held %.3f s (mod saw %s, running %s, k %s), heading %+.1f deg", R.part, Input:GetSteering(),
            tostring(down), hold, tostring(l.steer), tostring(l.running), tostring(l.k), deg(R.acc))
    end
  end
  local function begin(part, logSteer)
    R.part, R.acc, R.held, R.logSteer, R.steerStarted = part, 0, 0, logSteer or 0, false
  end
  local parts = {}
  local function finish(T, part)
    local d = deg(R.acc)
    parts[part] = { d = d, held = R.held }
    T.log("TURN %s: turned %.1f deg, key seen %.3f s (%.0f deg/s while held)", part, d, R.held, R.held > 0 and math.abs(d) / R.held or 0)
  end
  local steps = {
    function(T, S) return apiExit(T, S) end,
    function(T)
      T.log("ff_turn: footTurnFeel %s (rate %s, run %s, start %s, ramp %s / %s), turnRate %s, footTurnBody %s",
            tostring(H.modCfg.footTurnFeel), tostring(H.modCfg.footTurnRate), tostring(H.modCfg.footTurnRunRate),
            tostring(H.modCfg.footTurnStart), tostring(H.modCfg.footTurnRamp), tostring(H.modCfg.footTurnRunRamp),
            tostring(H.modCfg.turnRate), tostring(H.modCfg.footTurnBody))
      R.h, R.acc, R.held, R.part = api().getHeading(), 0, 0, "start"
      return 1.0
    end,
  }
  local function add(f) steps[#steps + 1] = f end
  for i = 1, 3 do
    add(function(T) begin("stand_tap" .. i, 8); T.log("KEYS tap LEFT") end)
    add(function() return 0.9 end)
    add(function(T) finish(T, "stand_tap" .. i) end)
  end
  add(function(T) begin("stand_hold", 14); T.log("KEYS down LEFT"); return 1.0 end)
  add(function(T)
    R.bodyHold = bodyOff()
    T.log("KEYS up LEFT")
    T.log("SHOT fft_stand_hold")
    T.log("ff_turn: body %.1f deg off the heading at the end of the standing hold", R.bodyHold)
    return 0.4
  end)
  add(function(T)
    finish(T, "stand_hold")
    R.bodyAfter = bodyOff()
    T.log("ff_turn: body %.1f deg off the heading 0.4 s after", R.bodyAfter)
    begin("stand_uturn", 0)
    R.uSent = os.clock()
    T.log("KEYS down LEFT")
  end)
  add(function(T)
    if R.held == 0 then
      if os.clock() - R.uSent > 2 then T.log("ff_turn: U-turn key never seen"); R.uturn = 99; return end
      return "wait"
    end
    if math.abs(R.acc) < math.pi and R.held < 3 then return "wait" end
    R.uturn = R.held
    T.log("KEYS up LEFT")
    T.log("TURN stand_uturn: 180 deg after %.3f s of the key", R.uturn)
    return 0.5
  end)
  add(function(T)
    T.log("KEYS down UP")
    T.log("KEYS down SPACE")
    return 1.2
  end)
  for i = 1, 2 do
    add(function(T) begin("run_tap" .. i, 8); T.log("KEYS tap LEFT") end)
    add(function() return 0.9 end)
    add(function(T) finish(T, "run_tap" .. i) end)
  end
  add(function(T) begin("run_hold", 10); T.log("KEYS down LEFT"); return 1.0 end)
  add(function(T) T.log("KEYS up LEFT"); T.log("SHOT fft_run_hold"); return 0.4 end)
  add(function(T)
    finish(T, "run_hold")
    T.log("KEYS release")
    local function avgTap(prefix, n)
      local s, c = 0, 0
      for i = 1, n do local p = parts[prefix .. i]; if p then s, c = s + math.abs(p.d), c + 1 end end
      return c > 0 and s / c or -1
    end
    local st, rt = avgTap("stand_tap", 3), avgTap("run_tap", 2)
    local sh, rh = parts.stand_hold, parts.run_hold
    -- per second of key held (the hold is ~1 s but the game sees it 30-100 ms late / short)
    local shd = sh and math.abs(sh.d) or 0
    local rhd = rh and math.abs(rh.d) or 0
    T.log("RESULT turn summary (footTurnFeel %s): standing tap %.1f deg, standing 1 s hold %.1f deg (key %.2f s), running tap %.1f deg, running 1 s hold %.1f deg (key %.2f s); body off %.1f deg at the end of the standing hold, %.1f after",
          tostring(feel()), st, shd, sh and sh.held or -1, rt, rhd, rh and rh.held or -1, R.bodyHold or -1, R.bodyAfter or -1)
    if feel() then
      -- (scaled to a 1.0 s hold: the key is seen for a little less or more)
      local function per1(p) return p and p.held > 0.2 and math.abs(p.d) * (1.0 / p.held) or 0 end
      -- (old, footTurnFeel false: taps 5-8 degrees, holds ~150 degrees per 1 s)
      T.log("RESULT %s ff_turn standing tap: %.1f deg (under 5.5 wanted: finer than the old ~7)", okf(st > 0 and st < 5.5), st)
      T.log("RESULT %s ff_turn standing hold: %.1f deg per 1 s held (140+ wanted: no slower than the old ~150)", okf(per1(sh) >= 140), per1(sh))
      T.log("RESULT %s ff_turn running hold: %.1f deg per 1 s held (140+ wanted)", okf(per1(rh) >= 140), per1(rh))
      T.log("RESULT %s ff_turn standing U-turn: %.2f s (1.35 s at most wanted: the old rate took 1.40)", okf((R.uturn or 99) <= 1.35), R.uturn or -1)
    else
      T.log("RESULT ff_turn standing U-turn (old): %.2f s", R.uturn or -1)
    end
    if H.modCfg.footTurnBody ~= false then
      T.log("RESULT %s ff_turn body follows standing: %.1f deg off at the end of the hold, %.1f after",
            okf((R.bodyHold or 99) < 10 and (R.bodyAfter or 99) < 10), R.bodyHold or -1, R.bodyAfter or -1)
    end
    return 0.5
  end)
  return machine(steps, { name = "ff_turn", each = each })
end

local function cornerScenario()
  local C = {}
  local steps = {
    function(T, S) return apiExit(T, S) end,
    function(T)
      C.side = api().inputStats().exitSide
      -- turn across the road ahead of the car (away from the car: the ped is beside it)
      C.key = (C.side == "right") and "LEFT" or "RIGHT"
      T.log("ff_corner: out on the %s; footTurnFeel %s; will turn with %s", tostring(C.side), tostring(H.modCfg.footTurnFeel), C.key)
      return 1.0
    end,
    function(T) T.log("KEYS down UP"); T.log("KEYS down SPACE"); return 1.5 end,
    function(T)
      C.p0, C.h0, C.f0 = api().getPosition(), api().getHeading(), nil
      C.speed0 = nil
      T.log("KEYS down %s", C.key)
      C.sentAt = os.clock()
    end,
    function(T)
      local dik = C.key == "LEFT" and DIK_LEFT or DIK_RIGHT
      local now = os.clock()
      if not C.seenAt then
        if ioKeyboard.GetKey(dik) then
          C.seenAt = now
          C.pSeen, C.hSeen = api().getPosition(), api().getHeading()
          C.fSeen = v(math.sin(C.hSeen), 0, math.cos(C.hSeen))
          C.acc, C.hLast = 0, C.hSeen
        elseif now - C.sentAt > 2 then T.log("RESULT FAIL ff_corner: the turn key never reached the game"); return "stop"
        else return "wait" end
      end
      local h = api().getHeading()
      C.acc = C.acc + wrap(h - C.hLast)
      C.hLast = h
      local p = api().getPosition()
      local d = p - C.pSeen
      C.reachAhead = d.x * C.fSeen.x + d.z * C.fSeen.z
      C.reachSide = math.abs(d.x * C.fSeen.z - d.z * C.fSeen.x)
      if math.abs(C.acc) >= math.pi / 2 then
        C.took = now - C.seenAt
        T.log("KEYS up %s", C.key)
        T.log("SHOT ffc_turn")
        return
      end
      if now - C.seenAt > 3 then C.took = 99; T.log("KEYS up %s", C.key); return end
      return "wait"
    end,
    function(T) return 1.0 end,
    function(T)
      T.log("KEYS release")
      local ok = C.took <= 0.9 and (C.reachAhead or 99) <= 5.5
      T.log("RESULT %s ff_corner (footTurnFeel %s): 90 deg in %.2f s of the key, %.2f m on and %.2f m across while turning (running from %.2f m in 1.5 s)",
            okf(ok), tostring(H.modCfg.footTurnFeel), C.took, C.reachAhead or -1, C.reachSide or -1, flat(C.pSeen, C.p0))
      return 0.5
    end,
  }
  return machine(steps, { name = "ff_corner" })
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.ff_blend = blendScenario()
  scenarios.ff_turn = turnScenario()
  scenarios.ff_corner = cornerScenario()
end

return P
