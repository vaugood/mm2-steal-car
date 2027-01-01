-- Modtown Madness 2: a fixed camera shot over getting in and out of cars
-- (enter-camera branch, 2026-12-16).
--
-- MM2 has no door animations, so the swap between the pedestrian and the
-- car is hidden the way classic driving games do it: for a moment the
-- camera cuts to a fixed shot from the far side of the car, low, so the
-- car's body covers the door side.
--
--   * Getting in (E on foot): the ped turns to the door on its side (the
--     driver's door when it stands in front of or behind the car) and steps
--     to it while the camera looks across the car from the other side;
--     then the swap (main.lua's own code) and the driving camera. A carjack
--     or a police car steal already has its pause (carjackPause): the shot
--     runs over that pause, no extra delay.
--   * Getting out (E in the car): the shot starts from the far side, the
--     ped appears at the door on the exit side (world.exitSpot's side) and
--     steps out to the exit spot, then the on-foot orbit camera.
--   * The camera spot must be clear: a short ray from over the car's centre
--     to just past the spot (no wall in between, room behind the camera),
--     ground under it near the road's height, a clear sight line to the car
--     and no other car there. The far side is tried first, then its front
--     and back corners; nothing clear: no shot (exactly as before).
--     Every ray is a few metres (long probes overrun the city's vertex
--     array: PLAN.md "Crash hunt").
--   * At 1+ wanted stars there's no shot (enterCamShotWantedTime 0), or a
--     shorter one. E (or a fresh press of the accelerator) ends a shot at
--     once and finishes the swap; a car that is taken away or moves during
--     it ends the shot early (in if it's still in reach, else cancelled).
--
-- The camera is the game's orbit camera (Player.XCam, the on-foot camera):
-- a fixed Target matrix (kept for good: camAppCS::Target is a pointer,
-- docs/lua-api-notes.md "Camera"), a fixed Azimuth / Distance / Height.
-- main.lua leaves the camera, the ped and the controls to this module while
-- busy() (no walking, no driving, can't be hit).

local EC = {}

local cfg = nil
local log = function() end
local H = nil        -- main.lua's hooks (EC.init)
local state = nil    -- the shot in progress
local stats = nil
local camTarget = nil
local keep = {}      -- the camera's target matrix, never released

local function v(x, y, z) return Vector3(x, y, z) end
local function flatUnit(a)
  local l = math.sqrt(a.x * a.x + a.z * a.z)
  if l < 1e-6 then return nil end
  return v(a.x / l, 0, a.z / l)
end
local function flatDist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end

local function newStats()
  return { enter = 0, exit = 0, jack = 0, done = 0, keySkips = 0, skipped = {}, ended = {}, last = nil, log = {},
           blend = { started = 0, refused = {}, ended = {}, last = nil } }
end

function EC.init(config, logFn, hooks)
  cfg, H = config, hooks
  log = logFn or log
  if stats == nil then stats = newStats() end
end

local function on() return cfg and cfg.enterCamShot == true end

-- the length of a shot of `kind` ("enter" / "exit") now, or nil (no shot) and why
local function shotLength(kind)
  if not on() then return nil, "off" end
  if H.cameraOverride() then return nil, "camera left to a test" end
  local len = (kind == "exit") and cfg.exitCamShotTime or cfg.enterCamShotTime
  if (H.wanted() or 0) > 0 then
    local w = cfg.enterCamShotWantedTime or 0
    if w <= 0 then return nil, "wanted" end
    len = math.min(len, w)
  end
  if not len or len <= 0 then return nil, "length 0" end
  return len
end

local function skip(kind, why)
  stats.skipped[why] = (stats.skipped[why] or 0) + 1
  stats.last = { kind = kind, skipped = why, clock = os.clock() }
  log("%s camera shot skipped: %s", kind, why)
  return false
end

-------------------------------------------------------------------------------
-- where the camera goes
-------------------------------------------------------------------------------
-- a segment hits the city either way (a face is only solid from its front:
-- a ray leaving a building's inside goes through its wall)
local function blocked(a, b) return PHYS:Collide(a, b) or PHYS:Collide(b, a) end

-- Is the camera spot `p` clear? (nil, or why not.) `from` is over the car's
-- centre at the camera's height, `look` the point it aims at, `ends` the
-- car's front and back at the same height, `road` the road's height under
-- the car, `carC` its centre. All rays a few metres at most.
local function spotProblem(p, from, look, ends, road, carC)
  local d = p - from
  local len = math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)
  local clear = cfg.enterCamClearance or 0.5
  -- a wall between the car and the spot, or right behind the spot
  local wall = blocked(from, from + d * ((len + clear) / len))
  if wall then return string.format("wall at %.1f m", flatDist(wall.Point, from)) end
  -- the same higher up (an overhang, an awning)
  local up = v(0, cfg.enterCamHighCheck or 1.4, 0)
  if blocked(from + up, p + up) then return "overhang" end
  -- ground under it, near the road's height (not over a drop, not in a bank)
  local g = PHYS:Collide(p + v(0, 1.0, 0), p - v(0, (cfg.enterCamHeight or 1.1) + (cfg.enterCamMaxStep or 1.0), 0))
  if not g then return "no ground" end
  if g.Point.y > p.y - 0.3 then return string.format("ground %.1f m up (inside something)", g.Point.y - road) end
  if math.abs(g.Point.y - road) > (cfg.enterCamMaxStep or 1.0) then return string.format("ground %+.1f m", g.Point.y - road) end
  -- room round the camera (a wall or a corner a hand's width off fills the view)
  local room = cfg.enterCamRoom or 0.8
  for k = 0, 5 do
    local a = k * math.pi / 3
    if blocked(p, p + v(math.sin(a) * room, 0, math.cos(a) * room)) then return "a wall right by it" end
  end
  -- it sees the door, the car's front and its back
  if blocked(p, look) then return "no sight of the door" end
  for _, e in ipairs(ends) do
    if blocked(p, e) then return "no sight of the whole car" end
  end
  -- no other car there, none in the way (the car being entered doesn't count)
  if H.carAt(p, cfg.enterCamCarGap or 1.2, carC) then return "a car there" end
  local to = look - p
  local n = math.max(2, math.floor(math.sqrt(to.x * to.x + to.z * to.z) / 0.5))
  for k = 1, n - 1 do
    if H.carAt(p + to * (k / n), cfg.enterCamCarLineGap or 0.2, carC) then return "a car in the way" end
  end
  return nil
end

-- The shot for the car at matrix `m` (half-sizes front, back, half) with
-- the door on `side` (car X: -1 left, 1 right): { cam, look, door, name,
-- tried } or nil and why.
-- `near`: from the door's own side, to see what goes on there (jackanim.lua),
-- the door this far ahead of the car's centre.
function EC.plan(m, front, back, half, side, near, open)
  local up = m:GetRow(1)
  if up.y < 0.7 then return nil, "car not upright" end
  local c = m:GetRow(3)
  local ax, fw = flatUnit(m:GetRow(0)), flatUnit(m:GetRow(2) * -1.0)
  if not ax or not fw then return nil, "car not upright" end
  local under = PHYS:Collide(c + v(0, 1.0, 0), c - v(0, 3.0, 0))
  if not under then return nil, "no road under the car" end
  local road = under.Point.y
  local h = cfg.enterCamHeight or 1.1
  local far = -side
  local function at(sideOut, along, y) local p = c + ax * sideOut + fw * along; return v(p.x, y, p.z) end
  local doorF = cfg.enterCamDoorForward or 0.3
  local door = at(side * (half + (cfg.enterCamDoorGap or 0.45)), doorF, road)
  local look = at(side * half * (cfg.enterCamLookSide or 0.5), doorF, road + (cfg.enterCamLookHeight or 1.0))
  local from = v(c.x, road + h, c.z)
  local dist, out = cfg.enterCamDistance or 3.5, cfg.enterCamCornerOut or 2.5
  local cornerAlong = cfg.enterCamCornerAlong or 1.5
  local cands = {
    { "far side", at(far * (half + dist), cfg.enterCamAlong or 1.0, road + h) },
    { "far front corner", at(far * (half + out), front + cornerAlong, road + h) },
    { "far back corner", at(far * (half + out), -(back + cornerAlong), road + h) },
  }
  local lh = road + (cfg.enterCamLookHeight or 1.0)
  local ends = { at(0, front, lh), at(0, -back, lh) }
  if near then
    doorF = near
    -- (heights from the road at that door: on a hill a bus's is far above or below the centre's)
    local b = m:GetRow(2)
    local rise = -b.y / math.sqrt(b.x * b.x + b.z * b.z)
    ends = { at(0, front, lh + rise * front), at(0, -back, lh - rise * back) }
    local cab = c - b * near
    local r = PHYS:Collide(cab + v(0, 1.0, 0), cab - v(0, 3.0, 0))
    if r then road = r.Point.y end
    local o, up = half + (cfg.jackAnimCamOut or 3.2), road + (cfg.jackAnimCamHeight or 1.5)
    cands = {
      { "door, from behind", at(side * o, doorF - 2.8, up) },
      { "door, from ahead", at(side * o, doorF + 2.8, up) },
      { "door", at(side * (o + 0.6), doorF, up) },
      { "behind", at(side * (half + 1.4), -(back + 2.2), up - rise * (near + back + 2.2)) },
    }
    -- (a door that opens: you stand behind it, in the way of the first two)
    if open then table.insert(cands, 1, { "door, straight on", at(side * (o + 0.6), doorF - 0.1, up) }) end
    look = at(side * (half + 0.2), doorF, road + 0.85)
  end
  local tried = {}
  for _, k in ipairs(cands) do
    local why = spotProblem(k[2], from, look, ends, road, c)
    if not why then
      return { cam = k[2], look = look, door = door, name = k[1], tried = table.concat(tried, "; "), road = road,
               side = side, fw = fw, ax = ax, c = c, front = front, back = back, half = half }
    end
    tried[#tried + 1] = k[1] .. ": " .. why
  end
  return nil, "no clear spot (" .. table.concat(tried, "; ") .. ")"
end

-- The orbit camera on the shot: Target at the look point, the camera at
-- the spot (Azimuth: it sits at (sin, cos) of it from the target).
local function aimAt(p, t, down)
  local cam = Player.XCam
  if camTarget == nil then
    camTarget = Matrix34()
    keep[#keep + 1] = camTarget
  end
  camTarget.m30, camTarget.m31, camTarget.m32 = t.x, t.y, t.z
  cam.Target = camTarget
  cam.AzimuthLock = true
  cam.Azimuth = math.atan(p.x - t.x, p.z - t.z)
  -- (feel) down: rad the picture looks down (the way to `t` doesn't tilt it)
  down = down or 0.0
  cam.Distance = flatDist(p, t) / math.cos(down)
  cam.Height = p.y - t.y - flatDist(p, t) * math.tan(down)
  cam.Incline = down
  local view = Player.CamView
  if not view:IsCurrentCamera(cam) then view:SetCam(cam) end
end
local function aim(plan) aimAt(plan.cam, plan.look) end
EC.aim = aim

-------------------------------------------------------------------------------
-- the exit shot's hand-over to the on-foot camera (foot-feel)
-------------------------------------------------------------------------------
-- Instead of a cut from the shot's spot to the orbit camera behind the ped,
-- the camera eases there over exitCamBlendTime: its position along a curve
-- from the shot's spot to where the orbit camera is this frame (lifted over
-- the car's roof when the straight way crosses the car: the shot looks
-- across the car, the orbit camera is on the ped's side), its aim from the
-- shot's look point to the orbit camera's. The ped is the player's all the
-- while; main.lua's updateCamera places the orbit camera as usual each frame
-- and EC.blendCamera then overrides it, so a ped that walks or turns moves
-- the blend's end with it and nothing fights. Checked before it starts (the
-- whole curve, short rays between its points): a wall, the car or another
-- car on the way gives the old hard cut. Checked again each frame (the
-- step since the last frame): a cut the moment it would go into something.
local blend = nil
local function blendOn() return cfg and cfg.exitCamBlend ~= false and (cfg.exitCamBlendTime or 0) > 0 end

-- inside the car's box (grown by `gap`), roof included?
local function inCar(plan, p, gap)
  local d = p - plan.c
  local lx = d.x * plan.ax.x + d.z * plan.ax.z
  local lz = d.x * plan.fw.x + d.z * plan.fw.z
  return math.abs(lx) < plan.half + gap and lz < plan.front + gap and lz > -(plan.back + gap) and p.y < plan.roof + gap
end

local function bez(a, p, b, e)
  local u = 1 - e
  return a * (u * u) + p * (2 * u * e) + b * (e * e)
end

-- the curve from `a` to `b` for the car in `plan`: its control point, or nil and why
local function blendCurve(plan, a, b)
  local gap = cfg.exitCamBlendCarGap or 0.6
  local n = 16
  local function carOnWay(p)
    for k = 1, n - 1 do
      local q = bez(a, p, b, k / n)
      if inCar(plan, q, gap) then return "the car" end
      if q.y < plan.road + 2.5 and H.carAt(q, gap, plan.c) then return "another car" end
    end
  end
  local mid = (a + b) * 0.5
  local ctl, why = mid, carOnWay(mid)
  if why == "the car" then
    -- over the roof: the curve's middle (0.25 a + 0.5 ctl + 0.25 b) this high
    local top = plan.roof + (cfg.exitCamBlendLift or 0.6)
    ctl = nil
    for extra = 0, (cfg.exitCamBlendMaxLift or 2.0), 0.5 do
      local c = v(mid.x, 2 * (top + extra) - mid.y, mid.z)
      why = carOnWay(c)
      if not why then ctl = c; break end
    end
    if not ctl then return nil, "the car in the way, even over its roof" end
  elseif why then
    return nil, why .. " in the way"
  end
  -- walls: short rays between the curve's points (a few metres in all)
  local last = a
  for k = 1, n do
    local q = bez(a, ctl, b, k / n)
    if blocked(last, q) then return nil, string.format("a wall on the way (%.0f%%)", 100 * k / n) end
    last = q
  end
  return ctl
end

local function blendEnd(how)
  local b = blend
  blend = nil
  if not b then return end
  stats.blend.ended[how] = (stats.blend.ended[how] or 0) + 1
  b.ended = how
  log("exit camera blend ended (%s) after %.2f s", how, b.t)
end

-- the exit shot is over and the orbit camera was just placed: blend to it
-- (true) or leave the cut (false)
local function startBlend(s)
  blend = nil
  if not blendOn() then return false end
  local o = H.orbit and H.orbit()
  local why
  if H.cameraOverride() then why = "camera left to a test"
  elseif not o or not o.cam then why = "no on-foot camera"
  elseif H.firstPerson and H.firstPerson() then why = "first person" end
  local ctl
  if not why then ctl, why = blendCurve(s.plan, s.plan.cam, o.cam) end
  if why then
    stats.blend.refused[why] = (stats.blend.refused[why] or 0) + 1
    stats.blend.last = { refused = why, clock = os.clock() }
    log("exit camera blend refused (%s): a cut", why)
    return false
  end
  blend = { t = 0, len = cfg.exitCamBlendTime, a = s.plan.cam, lookA = s.plan.look, ctl = ctl, b0 = o.cam,
            plan = s.plan, last = s.plan.cam, tick = os.clock(), lifted = ctl.y > (s.plan.cam.y + o.cam.y) / 2 + 0.05 }
  stats.blend.started = stats.blend.started + 1
  stats.blend.last = blend
  aimAt(s.plan.cam, s.plan.look)  -- (this frame still the shot: cameraBack put the orbit camera up)
  log("exit camera blend: %.2f s from %s to %s%s", blend.len, vs(blend.a), vs(o.cam), blend.lifted and " over the roof" or "")
  return true
end

-- main.lua, each frame on foot right after it placed the orbit camera
-- (not while a test owns the camera)
function EC.blendCamera(dt)
  local b = blend
  if not b then return end
  local now = os.clock()
  -- (frames skipped: in a car, respawning; the game paused counts too, so
  -- not too short: a pause shouldn't end it)
  if now - b.tick > 1.0 then blendEnd("stale"); return end
  if H.firstPerson and H.firstPerson() then blendEnd("first person"); return end
  b.tick = now
  b.t = b.t + dt
  local k = b.t / b.len
  if k >= 1 then blendEnd("done"); return end  -- (the orbit camera is up already)
  local o = H.orbit()
  if not o or not o.cam then blendEnd("no on-foot camera"); return end
  local e = k * k * (3 - 2 * k)
  -- the curve's end follows the orbit camera (the ped may walk or turn)
  local ctl = b.ctl + (o.cam - b.b0) * e
  local p = bez(b.a, ctl, o.cam, e)
  local look = b.lookA + (o.target - b.lookA) * e
  if blocked(b.last, p) then blendEnd("wall"); return end
  if inCar(b.plan, p, 0.1) then blendEnd("car"); return end
  b.last, b.pos, b.look, b.k = p, p, look, e
  -- (never straight above the look point: the orbit camera needs a direction)
  if flatDist(p, look) < 0.4 then
    local d = flatUnit(b.a - look) or v(0, 0, 1)
    look = v(p.x - d.x * 0.4, look.y, p.z - d.z * 0.4)
  end
  aimAt(p, look, (o.down or 0) * e)
end

function EC.blending() return blend end
-- main.lua: something else has the camera now (a carjack)
function EC.dropBlend(why) if blend then blendEnd(why) end end

-------------------------------------------------------------------------------
-- starting a shot
-------------------------------------------------------------------------------
local function begin(s)
  if blend then blendEnd("new shot") end
  state = s
  s.t = 0
  s.throttleHeld = (H.readInput().throttle or 0) > (cfg.inputDeadzone or 0.2)
  stats[s.kind] = stats[s.kind] + 1
  stats.last = { kind = s.kind, spot = s.plan.name, len = s.len, clock = os.clock(), car = s.what,
                 cam = s.plan.cam, look = s.plan.look, door = s.plan.door, tried = s.plan.tried }
  aim(s.plan)
  log("%s camera shot: %s for %.2f s, camera %s looking at %s, door %s%s", s.kind, s.plan.name, s.len,
      vs(s.plan.cam), vs(s.plan.look), vs(s.plan.door), s.plan.tried ~= "" and ("; refused " .. s.plan.tried) or "")
  return true
end

-- which door the ped goes to: the side it stands on, or the driver's
-- side when it's in front of or behind the car
local function doorSide(m, half, pos)
  local ax = flatUnit(m:GetRow(0))
  local d = pos - m:GetRow(3)
  local lx = d.x * ax.x + d.z * ax.z
  if math.abs(lx) < half * 0.8 then return H.driverSide() end
  return lx >= 0 and 1 or -1
end

EC.doorSide = doorSide

-- E on foot at a car. o = { what (text), matrix = function() -> the car's
-- matrix, front, back, half, finish = function() -> did the swap,
-- hold = function() (each frame: keep the car still), gone = function() ->
-- the car is no more, reach = function() -> still within reach }.
-- Returns true when a shot started (the swap waits for it), false: do the
-- swap now, as before.
function EC.startEnter(o)
  local len, why = shotLength("enter")
  if not len then return skip("enter", why) end
  local m = o.matrix()
  local side = doorSide(m, o.half, H.pedPos())
  local plan, no = EC.plan(m, o.front, o.back, o.half, side)
  if not plan then return skip("enter", no) end
  return begin({ kind = "enter", len = len, plan = plan, o = o, what = o.what, carAt = m:GetRow(3) })
end

-- A carjack / police car steal just started (main.lua startJack): a shot
-- over its pause. o = { what, matrix, front, back, half, driverSide }.
function EC.startJack(o)
  local len, why = shotLength("enter")
  if not len then return skip("jack", why) end
  local m = o.matrix()
  local side = doorSide(m, o.half, H.pedPos())
  local plan, no = EC.plan(m, o.front, o.back, o.half, side)
  if not plan then return skip("jack", no) end
  -- on the driver's side the driver gets out there: stand back a little
  if side == o.driverSide then
    local gap = cfg.enterCamJackDoorGap or 1.0
    local p = plan.c + plan.ax * side * (o.half + gap) + plan.fw * (cfg.enterCamDoorForward or 0.3)
    plan.door = v(p.x, plan.road, p.z)
  end
  return begin({ kind = "jack", len = o.pause or len, plan = plan, o = o, what = o.what, carAt = m:GetRow(3) })
end

-- E in the car (main.lua exitCar): `spot` / `sideName` from world.exitSpot.
-- Puts the ped at the door on that side and returns true (a shot started),
-- or false: place the ped at the spot as before.
-- the exit shot's plan for the car at `m` (CarSim.Size `size`), the exit
-- spot and side from world.exitSpot (plan.goal: where the ped steps to), or
-- nil and why. (Tests use it to find spots.)
function EC.exitPlan(m, size, spot, sideName)
  local side = (sideName == "left" and -1) or (sideName == "right" and 1) or nil
  if not side then return nil, "exit side '" .. tostring(sideName) .. "'" end
  local plan, no = EC.plan(m, size.z / 2, size.z / 2, size.x / 2, side)
  if not plan then return nil, no end
  -- the roof (the blend after the shot goes over it): from the body's
  -- centre or from the road, whichever is higher (where the car's origin
  -- sits in its box isn't known)
  plan.roof = math.max(plan.c.y + size.y / 2, plan.road + size.y)
  -- the ped's way out: from the door to the exit spot, a little ahead if clear
  local ahead = cfg.exitCamStepAhead or 0.6
  local goal = spot
  if ahead > 0 then
    local a = spot + plan.fw * ahead
    local k = v(0, cfg.exitCheckHeight or 0.8, 0)
    if not PHYS:Collide(spot + k, a + k) then goal = v(a.x, spot.y, a.z) end
    -- (play-fixes-5) not into the water: the exit spot was checked dry,
    -- the step ahead of it must be too (the pier's lip)
    if goal ~= spot then
      local okW, wet = pcall(function() return require("scripts/ModtownMadness/world").wetSpot(goal, { plan.fw }, nil) end)
      if okW and wet then
        goal = spot
        plan.goalWet = wet
      end
    end
  end
  plan.goal = goal
  plan.spot = spot
  return plan
end

-- tests: the blend's curve from `a` to `b` for an exit plan (its control point, or nil and why)
function EC.blendCheck(plan, a, b) return blendCurve(plan, a, b) end

function EC.startExit(m, size, spot, sideName)
  local len, why = shotLength("exit")
  if not len then return skip("exit", why) end
  local plan, no = EC.exitPlan(m, size, spot, sideName)
  if not plan then return skip("exit", no) end
  local s = { kind = "exit", len = len, plan = plan, what = "exit", carAt = m:GetRow(3) }
  begin(s)
  -- the ped at the door, facing the way out
  H.placePed(plan.door, math.atan(plan.goal.x - plan.door.x, plan.goal.z - plan.door.z))
  return true
end

-------------------------------------------------------------------------------
-- each frame
-------------------------------------------------------------------------------
function EC.busy() return state ~= nil end
function EC.state() return state end
function EC.stats() return stats end
-- a jack's shot drives the ped (main's updateJack doesn't Update it then)
function EC.ownsPed() return state ~= nil and state.kind == "jack" end

local function finished(how)
  local s = state
  state = nil
  stats.ended[how] = (stats.ended[how] or 0) + 1
  if stats.last then stats.last.ended, stats.last.t = how, s and s.t end
  log("%s camera shot ended (%s) after %.2f s", s and s.kind or "?", how, s and s.t or 0)
end

-- walk the ped towards `goal`; true once there
local function step(goal, stopAt)
  local ped = H.ped()
  local p = H.pedPos()
  if flatDist(p, goal) <= (stopAt or 0.15) then
    if H.moving() then ped:Stop(); H.setMoving(nil) end
    return true
  end
  ped:TravelTo(v(goal.x, p.y, goal.z), false)
  H.setMoving("walk")
  return false
end

local function faceCar(s)
  local p = H.pedPos()
  local to = s.plan.look - p
  H.placePed(p, math.atan(to.x, to.z))
  H.orient()
end

-- E or a fresh press of the accelerator: end the shot now
local function keySkip(s, ePressed)
  if cfg.enterCamSkipKeys == false then return false end
  local held = (H.readInput().throttle or 0) > (cfg.inputDeadzone or 0.2)
  local fresh = held and not s.throttleHeld
  s.throttleHeld = held
  if ePressed or fresh then
    stats.keySkips = stats.keySkips + 1
    log("%s camera shot skipped by %s", s.kind, ePressed and "E" or "the accelerator")
    return true
  end
  return false
end

-- the ped steps to the door (enter, jack); its Update and the feet
local function stepToDoor(s)
  local there = step(s.plan.door, 0.2)
  if there and not s.arrived then
    s.arrived = true
    faceCar(s)
    if s.kind == "jack" and cfg.carjackPlayerAnim then H.ped():PlayAnimation(cfg.carjackPlayerAnim, false) end
  end
  H.ped():Update()
  H.syncPed()
end

-- enter: the swap (or cancelled), the shot over
local function enterNow(s, how)
  finished(how)
  if s.o.finish() then
    stats.done = stats.done + 1
    return true
  end
  H.ped():Stop()
  H.setMoving(nil)
  H.cameraBack()
  return false
end

local function cancelEnter(s, how)
  finished(how)
  H.ped():Stop()
  H.setMoving(nil)
  H.cameraBack()
end

local function exitNow(s, how)
  finished(how)
  local p = s.plan
  local at = H.pedPos()
  -- skipped early: out at the spot at once (the camera cuts with it)
  if flatDist(at, p.goal) > 0.5 then at = p.goal end
  H.ped():Stop()
  H.setMoving(nil)
  H.placePed(at, math.atan(p.fw.x, p.fw.z))  -- facing the car's way, as before
  H.orient()
  H.cameraBack()
  startBlend(s)  -- (or the cut, as before)
end

-- Each frame while busy() (main.lua's onUpdate; for a jack before
-- updateJack). Returns true when a jack should finish now (key skip).
function EC.update(dt, ePressed)
  local s = state
  if not s then return false end
  s.t = s.t + dt
  aim(s.plan)  -- (every frame: the change-view key switches cameras)
  if s.kind == "jack" then
    if keySkip(s, ePressed) then return true end
    stepToDoor(s)
    return false
  end
  if s.kind == "exit" then
    if keySkip(s, ePressed) then exitNow(s, "key"); return false end
    if (H.wanted() or 0) > 0 and (cfg.enterCamShotWantedTime or 0) <= 0 then exitNow(s, "wanted"); return false end
    if s.t >= (cfg.exitCamWalkDelay or 0.15) then step(s.plan.goal, 0.1) end
    H.ped():Update()
    H.syncPed()
    if s.t >= s.len then exitNow(s, "time") end
    return false
  end
  -- enter
  local o = s.o
  if o.gone and o.gone() then cancelEnter(s, "car gone"); return false end
  if o.hold then o.hold() end
  local moved = flatDist(o.matrix():GetRow(3), s.carAt)
  if moved > (cfg.enterCamMoveLimit or 0.4) then
    if o.reach() then enterNow(s, string.format("car moved %.1f m", moved))
    else cancelEnter(s, string.format("car moved %.1f m, out of reach", moved)) end
    return false
  end
  if keySkip(s, ePressed) then enterNow(s, "key"); return false end
  if (H.wanted() or 0) > 0 and (cfg.enterCamShotWantedTime or 0) <= 0 then enterNow(s, "wanted"); return false end
  stepToDoor(s)
  if s.t >= s.len then enterNow(s, "time") end
  return false
end

-- A jack's shot ends with the jack (in, or aborted: the on-foot camera).
function EC.jackEnded(how)
  if state and state.kind == "jack" then
    local s = state
    finished(how)
    if how ~= "in" then H.cameraBack() end
    return s
  end
end

-- respawn, a reset, the level's end: drop the shot (the on-foot camera,
-- or whatever the caller puts up)
function EC.cancel(why)
  if blend then blendEnd(why or "cancelled") end
  if not state then return end
  local s = state
  finished(why or "cancelled")
  if s.kind == "exit" then
    local p = s.plan
    pcall(function() H.ped():Stop(); H.setMoving(nil); H.placePed(p.goal, math.atan(p.fw.x, p.fw.z)) end)
  end
end

function EC.reset()
  state, blend = nil, nil
  stats = newStats()
end

return EC
