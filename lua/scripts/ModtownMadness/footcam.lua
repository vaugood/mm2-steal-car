-- Modtown Madness 2: the mouse on foot (feel branch).
--
-- The mouse turns the camera round you; it stays where you put it. The keys
-- mean directions in the picture: push one and you turn that way and go.
-- With the gun out, and in first person, you face the way the camera looks
-- instead and step sideways and backwards; left click shoots, as F does.
--
--   * The camera: an orbit round a point at your head, in front of walls, the
--     ground, props and cars (footwall.lua's rays), out again slowly. Near
--     your head it rises to look over it.
--   * Walking: main.lua's updateWalking asks steer() which way to face and to
--     go; walls, cars, the ground and speeds are main.lua's as before.
--   * Facing one way and going another: the stock peds have no sidestep. Our
--     hook turns the hips and legs of the walk and the run towards the way
--     you go (ped.Legs), and plays them backwards when that is behind you
--     (ped:Slide). Standing, the feet stay put until the body has turned
--     footLegsStand degrees, then step round.
--   * Nobody touches the mouse (S.used false, since the level began): the
--     camera comes round by itself, as you run and when you stop, and with
--     the gun out or in first person LEFT / RIGHT turn you as they always
--     did. The first real mouse movement ends that for the level.
--   * Aiming with the mouse: the shots go to the middle of the picture; a
--     target is taken within footMouseCone / footMousePedCone degrees of it
--     (footGunCone / footGunPedCone without the mouse).
--
-- Needs our hook (ioMouse.Hold, camOrbit.Ease, ped.Slide / Legs); without it
-- or with footMouse = false on() is false and everything is as before.

local C = {}

local cfg, log, D = nil, function() end, {}
local S = nil
local PI = math.pi

local function v(x, y, z) return Vector3(x, y, z) end
local function wrap(a) return (a + PI) % (2 * PI) - PI end
local function clamp(x, a, b) return x < a and a or x > b and b or x end
local function towards(x, to, step) return math.abs(to - x) <= step and to or x + (to > x and step or -step) end

function C.available()
  return type(ioMouse.Hold) == "function" and type(camOrbit) == "table" and type(camOrbit.Ease) == "function"
end
function C.on() return S ~= nil and S.ok and cfg.footMouse == true end
-- does left click shoot? Not with the game steered by mouse: that button is its
-- accelerator, so it walks
function C.clicks() return C.on() and cfg.footClick ~= false and ioKeyboard.Device ~= 0 end

function C.reset()
  S = { ok = C.available(), yaw = 0, pitch = math.rad(cfg.footMouseRest or 8), used = cfg.footMouseUsed == true, jitter = 0, still = 0, side = 0,
        legs = 0, back = false, clicked = false, firing = false, rayIn = 0, ray = 60, lastSide = 0 }
end

-- deps: out() (the gun is drawn), firstPerson(), lineClear(a, b), footwall
function C.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps or {}
  C.reset()
  if cfg.footMouse and not S.ok then log("footcam: this hook has none") end
end

-- you were put somewhere, facing `h`: the camera behind you
function C.place(h)
  if not S then return end
  S.yaw, S.pitch = h, math.rad(cfg.footMouseRest or 8)
  S.dist, S.lookY, S.legs, S.feet, S.still, S.off = nil, nil, 0, nil, 0, 0
end

-- facing the camera's way (else: the way you go)
function C.aiming() return S.aim end
function C.mouseAim() return C.on() and S.used end
function C.fwd() return v(math.sin(S.yaw), 0, math.cos(S.yaw)) end

-- every frame. active: on foot and in control of the camera; held: the mouse
-- is ours at all (mousecam.lua holds it, in the car too)
function C.update(dt, active, held)
  if not S then return end
  S.clicked, S.firing = false, false
  if not C.on() then return end
  S.aim = active and (D.out() or D.firstPerson())
  local dx, dy = 0, 0
  if held then
    local x, y, n = ioMouse.TotalX, ioMouse.TotalY, ioMouse.GetButtonPressCount(0)
    if S.x then dx, dy = x - S.x, y - S.y end
    if S.n and active and C.clicks() then S.clicked, S.firing = n ~= S.n, ioMouse.GetHeldButton(0) end
    S.x, S.y, S.n = x, y, n
  else
    S.x, S.n = nil, nil
  end
  -- (a desk that shakes isn't somebody using the mouse)
  S.jitter = math.min(80, math.max(0, S.jitter - dt * 40) + math.abs(dx) + math.abs(dy))
  if not S.used and S.jitter > 40 then S.used = true; log("footcam: the mouse is used: the camera stays where it is put") end
  if active and (dx ~= 0 or dy ~= 0) then
    local k = math.rad(cfg.mouseCamSpeed or 0.12) * (D.out() and cfg.footMouseAim or 1)
    S.yaw = wrap(S.yaw - dx * k)
    S.pitch = clamp(S.pitch + dy * k * (cfg.mouseCamInvertY and -1 or 1), math.rad(cfg.footMouseLow or -35), math.rad(cfg.footMouseHigh or 65))
  end
end

-- the keys as a push: sideways (+ right) and forwards, 0 below the deadzone
local function push(inp)
  local dz = cfg.inputDeadzone
  local t, b, s = inp.throttle or 0, inp.brake or 0, inp.steering or 0
  local f = (t > dz and t or 0) - (b > dz and b or 0)
  if math.abs(s) <= dz then s = 0 end
  -- (let go, the steering takes 3 frames back to 0: with nothing else held
  -- that isn't a push to the side)
  local a = math.abs(s)
  local falling = a < S.lastSide - 0.02 and a < 0.95
  S.lastSide = a
  if f == 0 and falling then s = 0 end
  return s, f
end

-- Which way to face and to go this frame: the new heading, and the heading to
-- go (nil: stand), a share of the stock speed, and whether to run.
-- turn(steer, dt, running): footturn.lua's old turning
function C.steer(dt, inp, heading, moving, turn)
  local s, f = push(inp)
  local run = inp.run and true or false
  if S.aim then
    if not S.used then
      S.yaw = wrap(S.yaw + turn(inp.steering or 0, dt, run and f > 0))
      s = 0
    end
    heading = wrap(heading + clamp(wrap(S.yaw - heading), -dt * 16, dt * 16))
    if s == 0 and f == 0 then return heading, nil, 1, run end
    local off = math.abs(math.atan(-s, f))
    local side, back = cfg.footAimSide or 0.75, cfg.footAimBack or 0.55
    local k = 1
    if run then k = off <= PI / 2 and 1 + (side - 1) * math.max(0, off - PI / 4) / (PI / 4) or side + (back - side) * math.min(1, (off - PI / 2) / (PI / 4)) end
    return heading, wrap(S.yaw + math.atan(-s, f)), k, run
  end
  if s == 0 and f == 0 then
    S.still = S.still + dt
    -- nobody at the mouse: the camera comes round behind you
    if not S.used and cfg.footFollow ~= false and S.still > (cfg.footFollowWait or 0.6) then
      local d = wrap(heading - S.yaw)
      S.yaw = wrap(S.yaw + clamp(d * 3 * dt, -3 * dt, 3 * dt))
    end
    return heading, nil, 1, run
  end
  S.still = 0
  local d = wrap(S.yaw + math.atan(-s, f) - heading)
  local rate = clamp(math.abs(d) * 14, 2, cfg.footTurnTo or 12)
  heading = wrap(heading + clamp(d, -rate * dt, rate * dt))
  -- ...and as you run to the side it follows; not when you come towards it
  if not S.used and cfg.footFollow ~= false and f >= 0 then
    S.yaw = wrap(S.yaw + math.sin(wrap(heading - S.yaw)) * (cfg.footFollow or 2.6) * dt)
  end
  -- from standing: round first, then off
  if not moving and math.abs(d) > math.rad(60) then return heading, nil, 1, run end
  return heading, heading, 1, run
end

-- the hips and legs for this frame's step: `way` the heading really gone (nil:
-- standing). Returns their angle from the body, whether they go backwards,
-- and (standing) whether the feet are stepping round
function C.legs(dt, heading, way)
  S.walked = true
  local want
  if not S.aim then
    -- (just put away: what is left of it eases out)
    S.legs = towards(S.legs, 0, dt * 10)
    S.feet, S.back, S.step = nil, false, false
    return S.legs, false, false
  end
  if way then
    local off = wrap(way - heading)
    if math.abs(off) > math.rad(100) then S.back = true elseif math.abs(off) < math.rad(80) then S.back = false end
    want = S.back and wrap(off + PI) or off
    S.legs = towards(S.legs, clamp(want, -1.75, 1.75), dt * 12)
    S.feet, S.step = wrap(heading + S.legs), false
    return S.legs, S.back, false
  end
  S.back = false
  S.feet = S.feet or heading
  local off = wrap(S.feet - heading)
  if math.abs(off) > math.rad(cfg.footLegsStand or 50) then S.step = true end
  if S.step then
    off = towards(clamp(off, -1.4, 1.4), 0, dt * 6)
    S.feet = wrap(heading + off)
    if off == 0 then S.step = false end
  end
  S.legs = off
  return off, false, S.step
end

-- the frame's end: the legs straight again when nothing walked (a dive, a
-- jump, getting in)
function C.done(ped)
  if not C.on() then return end
  if not S.walked and S.legs ~= 0 then S.legs, S.feet = 0, nil end
  if ped and ped.Legs ~= S.legs then ped.Legs = S.legs end
  S.walked = false
end
function C.keepLegs() S.walked = true end  -- (in the air: as they were)

-- Where the camera is for the feet at `p`: its place, the point it turns
-- round, and the way it looks (flat unit, rad down)
function C.camera(p, dt)
  local sy, cy = math.sin(S.yaw), math.cos(S.yaw)
  local cp, sp = math.cos(S.pitch), math.sin(S.pitch)
  local dir = v(sy * cp, -sp, cy * cp)
  if D.firstPerson() then
    S.dist, S.lookY = nil, nil
    local eye = p + v(sy * cfg.eyeForward, cfg.eyeHeight, cy * cfg.eyeForward)
    S.eye, S.dir, S.gone = eye, dir, 0
    return eye, eye + dir, S.yaw, S.pitch
  end
  -- (kerbs and steps: not a jolt)
  local y = p.y + (cfg.footMouseLook or 1.55)
  if S.lookY and math.abs(S.lookY - y) < 0.6 then S.lookY = S.lookY + (y - S.lookY) * (1 - math.exp(-18 * dt)) else S.lookY = y end
  local head = v(p.x, S.lookY, p.z)
  -- the gun out: over the shoulder, off a wall beside you
  local side = D.out() and cfg.footGunShoulder or 0
  local right = v(-cy, 0, sy)
  if side > 0 then
    local gap = cfg.footMouseBeside or 0.65
    local function room(way) return math.max(0, D.footwall.clear(head, head + right * (way * (side + gap))) * (side + gap) - gap) end
    -- (a wall there: over the other shoulder, or you stand in your own aim)
    local was = S.left and -1 or 1
    local here = room(was)
    if here < side * 0.6 then
      local there = room(-was)
      if there > here + 0.15 then S.left, here = not S.left, there end
    elseif S.left and room(1) >= side * 0.95 then S.left, here = false, side end
    side = S.left and -here or here
  end
  S.side = S.side + (side - S.side) * math.min(1, dt * 8)
  local look = head + right * S.side
  local far = cfg.camDistance
  local free, seen, inIt = D.footwall.reach(look, dir * -1.0, far, right)
  -- A post or a car between it and you: only when it stays there, and then not
  -- with a jump. (Running past a lamp post or beside traffic the picture
  -- jumped into your head and back.) At once if the camera would be in it.
  if seen < free then
    S.hidden = (S.hidden or 0) + dt
    if inIt then free = seen
    elseif S.hidden > (cfg.footMouseHidden or 0.35) then
      free = S.dist and math.max(seen, math.min(free, S.dist - 12 * dt)) or seen
    end
  else S.hidden = 0 end
  S.dist = S.dist and free > S.dist and math.min(free, S.dist + (cfg.camGrowRate or 4) * dt) or free
  local cam = look - dir * S.dist
  -- so near that your head fills the picture: over it
  local near = cfg.footMouseNear or 1.3
  if S.dist < near then
    local up = 0.5 * (1 - S.dist / near)
    up = math.max(0, D.footwall.clear(cam, cam + v(0, up + 0.3, 0)) * (up + 0.3) - 0.3)
    cam = cam + v(0, up, 0)
  end
  -- off a wall beside it: nearer than this the edge of the picture sees
  -- through the wall into the building
  local need, off = cfg.footMouseBeside or 0.65, 0
  local function wallAt(way)
    if D.footwall.room then return need end  -- (in the store: its reach keeps that distance)
    local hit = PHYS:Collide(cam, cam + right * (way * need))
    return hit and hit.NormalizedDistance * need or need
  end
  local r, l = wallAt(1), wallAt(-1)
  if r < need or l < need then off = r < need and l < need and (r - l) / 2 or r < need and r - need or need - l end
  S.off = (S.off or 0) + (off - (S.off or 0)) * (1 - math.exp(-20 * dt))
  cam = cam + right * S.off
  S.eye, S.dir, S.gone = cam, dir, S.dist
  return cam, look, S.yaw, S.pitch
end

-- Shooting with the mouse: from the chest `from` to what is in the middle of
-- the picture. Returns the way (unit), the point, and the line of sight there
-- (from, unit)
function C.aim(from, dt, range)
  if not S.eye then return nil end
  local a = S.eye + S.dir * S.gone  -- (not what is between the camera and you)
  S.rayIn = S.rayIn - dt
  if S.rayIn <= 0 then
    S.rayIn = 0.1
    local clear, at = D.lineClear(a, a + S.dir * range)
    S.ray = clear and range or math.max(2, at or range)
  end
  local to = a + S.dir * S.ray
  local d = to - from
  local l = math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)
  if l < 1.5 then return S.dir, to, a, S.dir end
  return d * (1 / l), to, a, S.dir
end

-- tests
function C.state() return S end

return C
