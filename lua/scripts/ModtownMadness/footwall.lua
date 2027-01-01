-- Modtown Madness 2: walls on foot, for the walk and the on-foot camera
-- (play-fixes-5 branch, 2026-12-17).
--
-- Play-test 25: running along the shop fronts at a shallow angle, the ped
-- went half into the building and stopped dead, and the camera behind it
-- sat in the wall (half the frame was the city seen from inside). The walk
-- was stopped only by one ray straight ahead (wallCheckDistance 0.8 m from
-- the centre): at 3 degrees off a wall that ray meets it only once the body
-- is in it, and there was no sliding. The camera had one pull-in ray from
-- the look point to the camera, which runs along the face.
--
-- The walk (footWall):
--   * a ring of footWallRays short rays round the body at wallCheckHeight
--     (pedRadius + footWallReach long) finds the walls near it, as planes
--     (a point and a flat normal); one more ray straight ahead catches a
--     post between the ring's rays;
--   * a step into a wall the body touches (closer than pedRadius +
--     footWallContact) has its part into the wall taken out, so it slides
--     along it; nearly head-on (less than footWallSlideMin of the step
--     left) or into an inside corner (the slide runs into another wall) it
--     stops;
--   * after the step: the way the centre went is checked (a ray from where
--     it was), and anything closer than pedRadius is pushed back out along
--     its normal (the ped's own walk turns gradually, so it doesn't always
--     go where it was sent).
-- The camera (camWall): three pull-in rays (to the camera and to either
-- side of it, camSideProbe), the camera camWallGap short of what they hit,
-- then pushed off any wall closer than camWallGap round it; pulled in
-- nearer the ped than camMinDistance (its back to a wall) it rises by
-- camNearLift per m missing and looks down; after a pull-in it eases back
-- out at camGrowRate. camProps: the pull-in rays also see the city's props
-- (PHYS:CollideMask with the banger flag: lamp posts, signs...).
-- (cam-polish, 2026-12-19) camSwing: with its back to a wall the camera
-- had no room, rose and looked ahead, and the ped left the frame (a short
-- first-person view). Now it swings round the ped to where there is room
-- (along the wall: over the shoulder), or in an alcove goes high and looks
-- down at it; both ease back when the ped walks off (FW.camera).
-- Every ray is short (a few metres at most: long probes overran the city's
-- vertex buffer, PLAN.md "Crash hunt").

local FW = {}

local cfg = nil
local log = function() end

local function v(x, y, z) return Vector3(x, y, z) end
local function flatDot(a, b) return a.x * b.x + a.z * b.z end

local stats = nil
local walls = {}      -- the planes the last ring found: { p = point, n = flat normal }
local camDist = nil   -- the camera's distance last frame (eases back out)

local function newStats()
  return { slides = 0, stops = 0, corners = 0, pushes = 0, sweeps = 0, maxPush = 0, camPulls = 0, camPushes = 0,
           camProps = 0, camLifts = 0, camSwung = 0, camHigh = 0, last = nil }
end

function FW.init(config, logFn)
  cfg = config
  log = logFn or log
  stats = newStats()
  walls, camDist = {}, nil
end

function FW.reset() walls, camDist = {}, nil; FW.resetCamera() end
function FW.stats() return stats end
function FW.walls() return walls end

function FW.walkOn() return cfg and cfg.footWall ~= false end
function FW.camOn() return cfg and cfg.camWall ~= false end

-- a hit's flat normal (nil: a floor, a ramp or a ceiling, not a wall)
local function wallNormal(hit)
  local n = hit.Normal
  if not n or math.abs(n.y) > 0.7 then return nil end
  local l = math.sqrt(n.x * n.x + n.z * n.z)
  if l < 1e-4 then return nil end
  return v(n.x / l, 0, n.z / l)
end

-- distance from `o` to the plane of wall `w` (flat; negative: behind it)
local function gap(o, w) return flatDot(o - w.p, w.n) end

-- A ray from `o` hit a wall: a contact { p, n }. When the ray met the face
-- near square on (its normal within ~25 degrees of the way back to `o`),
-- the face's own plane; else the hit point itself, pushing straight back
-- towards `o`: a ray that met a face far off square is near the face's end
-- (a building's corner: its side face, as an endless plane, would stop a
-- ped walking past the corner, PLAN.md "Play-test 25 fixes").
local function addWall(list, hit, o)
  local n = wallNormal(hit)
  if not n then return end
  local p = hit.Point
  local back = v(o.x - p.x, 0, o.z - p.z)
  local d = math.sqrt(back.x * back.x + back.z * back.z)
  if d > 1e-4 and flatDot(back, n) / d < 0.9 then n = back * (1 / d) end
  -- the same plane twice (two rays on one face): keep one
  for _, w in ipairs(list) do
    if flatDot(w.n, n) > 0.98 and math.abs(flatDot(p - w.p, n)) < 0.05 then return end
  end
  list[#list + 1] = { p = v(p.x, p.y, p.z), n = n }
end

-- the ring round `feet` (and nothing else): the walls near the body
local function scan(feet, ahead)
  local o = feet + v(0, cfg.wallCheckHeight or 1.0, 0)
  local len = (cfg.pedRadius or 0.35) + (cfg.footWallReach or 0.45)
  local n = cfg.footWallRays or 8
  local list = {}
  for k = 0, n - 1 do
    local a = k * 2 * math.pi / n
    local hit = PHYS:Collide(o, o + v(math.sin(a) * len, 0, math.cos(a) * len))
    if hit then addWall(list, hit, o) end
  end
  if ahead then
    local hit = PHYS:Collide(o, o + ahead * len)
    if hit then addWall(list, hit, o) end
  end
  return list
end

-- The way to walk from `feet` for the wanted way `dir` (flat, unit): `dir`,
-- the same slid along the walls the body touches, or nil (head-on, an
-- inside corner). Also what happened ("free", "slide", "stop", "corner").
function FW.walkDir(feet, dir)
  local o = feet + v(0, cfg.wallCheckHeight or 1.0, 0)
  walls = scan(feet, dir)
  local touch = (cfg.pedRadius or 0.35) + (cfg.footWallContact or 0.15)
  local d = v(dir.x, 0, dir.z)
  local touched = {}
  for _, w in ipairs(walls) do
    if gap(o, w) < touch and flatDot(d, w.n) < 0 then
      touched[#touched + 1] = w
      local into = flatDot(d, w.n)
      d = d - w.n * into
    end
  end
  if #touched == 0 then return dir, "free" end
  local len = math.sqrt(d.x * d.x + d.z * d.z)
  if len < (cfg.footWallSlideMin or 0.3) then
    stats.stops = stats.stops + 1
    stats.last = "stop"
    return nil, "stop"
  end
  d = v(d.x / len, 0, d.z / len)
  -- the slide must not run into another wall it touches (an inside corner)
  for _, w in ipairs(walls) do
    if gap(o, w) < touch and flatDot(d, w.n) < -0.05 then
      stats.corners = stats.corners + 1
      stats.last = "corner"
      return nil, "corner"
    end
  end
  stats.slides = stats.slides + 1
  stats.last = "slide"
  return d, "slide"
end

-- After the step from `from` to `feet` (both the feet): where the body
-- should be so its centre didn't cross a wall and nothing is closer than
-- pedRadius; nil when it is fine where it is.
function FW.keepOut(from, feet)
  local h = v(0, cfg.wallCheckHeight or 1.0, 0)
  local r = cfg.pedRadius or 0.35
  local p = feet
  local moved = false
  local a, b = from + h, feet + h
  local dx, dz = b.x - a.x, b.z - a.z
  if dx * dx + dz * dz > 1e-6 then
    local hit = PHYS:Collide(a, b)
    local n = hit and wallNormal(hit)
    if n then
      -- the centre went through the face: back to this side of it
      local q = hit.Point + n * r
      p = v(q.x, feet.y, q.z)
      moved = true
      stats.sweeps = stats.sweeps + 1
    end
  end
  -- the ring again from where it is now: out of anything closer than r
  local list = scan(p, nil)
  walls = list
  local o = p + h
  -- the deepest contact each way (two rays on one face don't push twice)
  local near = {}
  for _, w in ipairs(list) do
    local g = gap(o, w)
    if g < r and g > -r then near[#near + 1] = { w = w, g = g } end
  end
  table.sort(near, function(a, b) return a.g < b.g end)
  local push = v(0, 0, 0)
  local used = {}
  for _, c in ipairs(near) do
    local same = false
    for _, u in ipairs(used) do if flatDot(u, c.w.n) > 0.5 then same = true; break end end
    if not same then
      used[#used + 1] = c.w.n
      push = push + c.w.n * (r - c.g)
    end
  end
  local pl = math.sqrt(push.x * push.x + push.z * push.z)
  if pl > 0.005 then
    -- (never more than a body's width in one frame)
    if pl > r then push = push * (r / pl); pl = r end
    p = p + push
    moved = true
    stats.pushes = stats.pushes + 1
    if pl > stats.maxPush then stats.maxPush = pl end
  end
  if moved then return p end
  return nil
end

-------------------------------------------------------------------------------
-- the camera
-------------------------------------------------------------------------------
-- (cam-polish) the swing round the ped (radians, signed: + one way round,
-- - the other; eased) and the side it last went to (1, -1, 0: none)
local swing, swingSide = 0, 0
function FW.resetCamera() swing, swingSide = 0, 0 end

-- (play-fixes-8, play-test 30) Car bodies for the camera. BUSTED on foot
-- with the cop car pulled up right behind you, the camera sat inside its
-- bodywork for the whole beat before the respawn (the pull-in rays see
-- the city and its props, never vehicles: INST_VEHICLE is masked out).
-- While `bodies` is on (main.lua: the busted / wasted beat, camCarBodies),
-- the cars near the ped are boxes the pull-in rays stop at: cops, traffic,
-- your car and the cars you left. A box: the car's flat frame (side and
-- length from its size), from the ground under it to camCarHeight over
-- it (or its own height, + camCarTopExtra for a light bar).
local bodies = nil   -- this frame's boxes, or nil (off)
local bodiesOn = false

function FW.carBodies(on) bodiesOn = on and true or false; if not bodiesOn then bodies = nil end end

local function collectBodies(target, radius, nearOnly)
  local list = {}
  local function add(m, front, back, side, height)
    local o = m:GetRow(3)
    if math.abs(o.x - target.x) > radius or math.abs(o.z - target.z) > radius then return end
    local g = PHYS:Collide(o + v(0, 1.5, 0), o - v(0, 3.0, 0))
    local gy = g and g.Point.y or (o.y - 0.5)
    local r0, r2 = m:GetRow(0), m:GetRow(2)
    list[#list + 1] = { o = o, sx = v(r0.x, 0, r0.z), sz = v(r2.x, 0, r2.z), front = front, back = back, side = side,
                        lo = gy - 0.2, hi = gy + (height or cfg.camCarHeight or 1.7) + (cfg.camCarTopExtra or 0.2) }
  end
  local function sized(car, key)
    local ok, sz = pcall(function() return car.CarSim.Size end)
    local m = car.Instance:GetMatrix()
    if ok and sz and sz.x > 1 and sz.x < 4 and sz.z > 2 and sz.z < 16 then
      add(m, sz.z / 2, sz.z / 2, sz.x / 2, (sz.y > 0.8 and sz.y < 5) and sz.y or nil)
    else
      add(m, 2.5, 2.5, 1.05)
    end
  end
  pcall(sized, Player.Car)
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then pcall(sized, cop.Car) end
  end
  local only = nearOnly and FW.nearTraffic and FW.nearTraffic(target)  -- (feel: every frame, so not all 300)
  for k = 0, (only and #only or AIMAP.NumAmbientVehicles) - 1 do
    local amb = AIMAP:Vehicle(only and only[k + 1] or k)
    if amb and amb.Instance.Flags ~= 0 then
      pcall(function()
        local high = nil
        if nearOnly then  -- (feel: its real height; all as high as a van, every car beside you was in the camera's way)
          local ok, sz = pcall(function() return amb.Instance:GetData().Size end)
          if ok and sz and sz.y > 0.8 and sz.y < 6 then high = sz.y end
        end
        add(amb:GetMatrix(), amb.FrontBumperDistance, amb.BackBumperDistance, math.max(amb.LSideDistance, amb.RSideDistance), high)
      end)
    end
  end
  for _, e in ipairs(FW.parked and FW.parked() or {}) do pcall(sized, e.car) end
  return list
end

-- where a -> b first enters box `b` (0..1), or nil (misses it, or a is inside)
local function boxEntry(box, a, b)
  local function loc(p)
    local d = p - box.o
    return d.x * box.sx.x + d.z * box.sx.z, p.y, d.x * box.sz.x + d.z * box.sz.z
  end
  local ax, ay, az = loc(a)
  local bx, by, bz = loc(b)
  local t0, t1 = 0, 1
  for _, s in ipairs({ { ax, bx, -box.side, box.side }, { ay, by, box.lo, box.hi }, { az, bz, -box.front, box.back } }) do
    local p0, p1, lo, hi = s[1], s[2], s[3], s[4]
    local d = p1 - p0
    if math.abs(d) < 1e-6 then
      if p0 < lo or p0 > hi then return nil end
    else
      local ta, tb = (lo - p0) / d, (hi - p0) / d
      if ta > tb then ta, tb = tb, ta end
      if ta > t0 then t0 = ta end
      if tb < t1 then t1 = tb end
      if t0 > t1 then return nil end
    end
  end
  if t0 <= 0 then return nil end  -- (starts inside: the ped against the car; nothing to pull in to)
  return t0
end

-- the share of a -> b that is clear (1: all of it); `both`: also the
-- other way (a face is solid only from its front) and the props (also
-- the trees: they are bangers too, cam-polish); `count`: count the props
-- that pulled it in (stats)
local function clearShare(a, b, both, count)
  local hit = PHYS:Collide(a, b)
  local k = hit and hit.NormalizedDistance or 1
  if bodies then
    for _, box in ipairs(bodies) do
      local t = boxEntry(box, a, b)
      if t and t < k then
        k = t
        if count then stats.camCars = (stats.camCars or 0) + 1 end
      end
    end
  end
  if both then
    local back = PHYS:Collide(b, a)
    if back then k = math.min(k, 1 - back.NormalizedDistance) end
    if cfg.camProps then
      -- bangers (INST_BANGER 2: lamp posts, signs), not vehicles (8)
      local ok, prop = pcall(function() return PHYS:CollideMask(a, b, 2, 8) end)
      if ok and prop and prop.NormalizedDistance < k then
        k = prop.NormalizedDistance
        if count then stats.camProps = stats.camProps + 1 end
      end
    end
  end
  return k
end

-- (feel, footcam.lua) the share of a -> b with no wall, prop or car on it
-- (FW.room: in the store, whose walls the game doesn't know: store.lua's own clear and reach)
function FW.clear(a, b)
  if FW.room then return FW.room.clear(a, b) end
  return clearShare(a, b, true)
end

-- is point `p` in box `b`, or nearer to it than `m`
local function inBox(b, p, m)
  local d = p - b.o
  local x, z = d.x * b.sx.x + d.z * b.sx.z, d.x * b.sz.x + d.z * b.sz.z
  return math.abs(x) < b.side + m and z > -b.front - m and z < b.back + m and p.y > b.lo and p.y < b.hi + m * 0.5
end

-- (feel, footcam.lua) how far from `look` along unit `back` (any way) the
-- mouse's camera may be, `far` at most: in front of the city, its own width
-- clear too (`right`: flat unit across the picture). Then the same for what
-- it can see past, posts, trees and cars (never more than the first), and
-- whether the camera would be in one of those.
function FW.reach(look, back, far, right)
  if FW.room then return FW.room.reach(look, back, far) end
  local gap, side = cfg.camWallGap or 0.4, cfg.camSideProbe or 0.4
  if cfg.footMouseCars ~= false then
    local ok, list = pcall(collectBodies, look, far + 6, true)
    bodies = ok and list or nil
  end
  local want = look + back * (far + gap)
  local boxes = bodies
  bodies = nil
  local k = 1
  local hit = PHYS:Collide(look, want)
  if hit then k = hit.NormalizedDistance end
  hit = PHYS:Collide(want, look)
  if hit then k = math.min(k, 1 - hit.NormalizedDistance) end
  for _, o in ipairs({ right * side, right * -side, v(0, side * 0.7, 0), v(0, -side * 0.7, 0) }) do
    hit = PHYS:Collide(look, want + o)
    if hit then k = math.min(k, hit.NormalizedDistance) end
  end
  local function room(share) return share >= 1 and far or math.max(0.25, share * (far + gap) - gap) end
  local hard = room(k)
  if k < 1 then stats.camPulls = stats.camPulls + 1 end
  local soft, inIt = k, false
  local cam = look + back * hard
  for _, box in ipairs(boxes or {}) do
    local t = boxEntry(box, look, want)
    if t and t < soft then soft = t; stats.camCars = (stats.camCars or 0) + 1 end
    if t and inBox(box, cam, 0.3) then inIt = true end
  end
  if cfg.camProps then
    local ok, prop = pcall(function() return PHYS:CollideMask(look, want, 2, 8) end)
    if ok and prop and prop.NormalizedDistance < soft then
      soft = prop.NormalizedDistance
      stats.camProps = stats.camProps + 1
      if hard - soft * (far + gap) < 0.5 then inIt = true end
    end
  end
  return hard, math.min(hard, room(soft)), inIt
end

-- flat unit `d` turned by `a` radians
local function turned(d, a)
  local c, s = math.cos(a), math.sin(a)
  return v(d.x * c - d.z * s, 0, d.x * s + d.z * c)
end

-- The room for the camera from `target` along flat unit `dir`, `dist` out
-- and `height` up: the distance it may sit at (camWallGap short of what's
-- there; `dist` when clear) and the share clear. `full`: also the rays
-- camSideProbe to either side (the camera's own width).
local function room(target, dir, dist, height, full)
  local want = target + dir * dist + v(0, height, 0)
  local k = clearShare(target, want, true, full)
  if full then
    local side = v(dir.z, 0, -dir.x)
    local spread = cfg.camSideProbe or 0.4
    k = math.min(k, clearShare(target, want + side * spread, false), clearShare(target, want - side * spread, false))
  end
  if k >= 1 then return dist, k end
  return math.max(0.2, dist * k - (cfg.camWallGap or 0.4)), k
end

-- (cam-polish) How far out and how high the camera sits swung by `a`
-- radians: from dist / height behind to camSwingDist / + camSwingLift at
-- 90 degrees (and beyond); f: the share of that (0..1).
local function swungShape(a, dist, height)
  local f = math.min(1, math.abs(a) / (math.pi / 2))
  return dist + ((cfg.camSwingDist or 2.2) - dist) * f, height + (cfg.camSwingLift or 0.3) * f, f
end

-- (cam-polish) The swing wanted: none with camSwingRoom of room behind
-- (camSwingBackRoom more once swung, so it doesn't flicker at the edge);
-- else the smallest swing, in camSwingStep steps up to camSwingMax either
-- way, with that much room for the camera and its width (the three
-- pull-in rays; the side it's already on first, the other side only when
-- it is a step nearer); nowhere with that much room (an alcove, a
-- doorway): the most room, when that beats behind by 0.3 m. Five short
-- rays per way tried, only while the room behind is short.
local function wantSwing(target, back, dist, height)
  local need = cfg.camSwingRoom or 1.5
  local r0 = room(target, back, dist, height, true)
  if r0 >= need + (swing ~= 0 and (cfg.camSwingBackRoom or 0.5) or 0) then return 0 end
  local step = math.rad(cfg.camSwingStep or 15)
  local maxA = math.rad(cfg.camSwingMax or 105)
  local sides = (swingSide < 0) and { -1, 1 } or { 1, -1 }
  local found = {}
  local best, bestRoom = 0, r0
  for i, s in ipairs(sides) do
    local a = step
    while a <= maxA + 1e-3 do
      local far, h = swungShape(a, dist, height)
      local r = room(target, turned(back, s * a), far, h, true)
      if r >= math.min(need, far) then found[i] = s * a; break end
      if r > bestRoom then best, bestRoom = s * a, r end
      a = a + step
    end
  end
  if found[1] and found[2] then
    if math.abs(found[2]) + step <= math.abs(found[1]) then return found[2] end
    return found[1]
  end
  if found[1] or found[2] then return found[1] or found[2] end
  if bestRoom > r0 + 0.3 then return best end
  return 0
end

-- the swing eased towards `want` at camSwingRate rad/s (camSwingFast
-- times that while the camera has no room where it is: it was nearer than
-- camMinDistance last frame, so it doesn't linger high over the ped)
local function easeSwing(want, dt)
  local rate = cfg.camSwingRate or 3.0
  if camDist and camDist < (cfg.camMinDistance or 0.6) then rate = rate * (cfg.camSwingFast or 3.0) end
  local maxStep = rate * (dt or 0)
  local d = want - swing
  if d > maxStep then d = maxStep elseif d < -maxStep then d = -maxStep end
  swing = swing + d
  if math.abs(swing) < 1e-3 then swing = 0 end
  swingSide = (swing > 0 and 1) or (swing < 0 and -1) or 0
end

-- The orbit camera for the look point `target`, behind `fwd` (flat unit)
-- at `dist`, `height` above the look point. Returns the camera's position
-- and the point it looks at. dt: the frame (the eases).
-- (cam-polish, camSwing) With no room behind the ped (its back to a wall,
-- a pole right behind it) the camera swings round it to where there is
-- room (wantSwing; along the wall: an over-the-shoulder view), and as it
-- swings it comes in to camSwingDist, rises camSwingLift and looks
-- camSwingLook ahead of the ped (all in full at 90 degrees). Still nearer
-- than camMinDistance (an alcove, a doorway): it goes high (up to
-- camHighLift) and looks down at the ped, the look point just ahead of
-- it and lowered (camHighDrop). Walking away, the swing eases back at
-- camSwingRate and the distance at camGrowRate.
-- camSwing false: play-fixes-5's camera (no swing; under camMinDistance the
-- look point moves ahead and the camera rises camNearLift per m missing).
function FW.camera(target, fwd, dist, height, dt)
  local back = v(-fwd.x, 0, -fwd.z)
  bodies = nil
  if bodiesOn then
    local ok, list = pcall(collectBodies, target, dist + (cfg.camSwingDist or 2.2) + 6)
    bodies = ok and list or nil
  end
  local swingOn = cfg.camSwing ~= false
  if swingOn then easeSwing(wantSwing(target, back, dist, height), dt) else swing, swingSide = 0, 0 end
  local dir = swing ~= 0 and turned(back, swing) or back
  local far, h, f = swungShape(swing, dist, height)
  if f > 0 then stats.camSwung = stats.camSwung + 1 end
  -- the pull-in: the nearest of three rays (to the camera and either side)
  local allowed, k = room(target, dir, far, h, true)
  if k < 1 then stats.camPulls = stats.camPulls + 1 end
  -- ease back out after a pull-in (in at once)
  local d = allowed
  if camDist and allowed > camDist then d = math.min(allowed, camDist + (cfg.camGrowRate or 4.0) * (dt or 0)) end
  camDist = d
  local near = cfg.camMinDistance or 0.6
  local look = target
  local cam
  local tilt = 0  -- (the share of the way down to the look point the camera pitches)
  if swingOn then
    -- (over the shoulder: the look point a little ahead of the ped)
    if f > 0 then look = target + fwd * ((cfg.camSwingLook or 0.5) * f); tilt = (cfg.camSwingTilt or 0.6) * f end
    cam = target + dir * d + v(0, h, 0)
    local highFrom = cfg.camHighFrom or 1.2
    if d < highFrom then
      -- so near the ped's head it reads as first person (and under ~0.5 m
      -- the orbit camera won't go): high over the ped, looking down at it;
      -- the look point ahead by what's under camMinDistance (not into a
      -- wall) and lowered; m: how far into that (0..1, at 0.2 m)
      local m = math.min(1, (highFrom - d) / math.max(0.05, highFrom - 0.2))
      local shift = math.max(0, near - d)
      if shift > 0 then
        local ahead = PHYS:Collide(target, target - dir * (shift + 0.2))
        if ahead then shift = math.max(0, ahead.NormalizedDistance * (shift + 0.2) - 0.2) end
      end
      local lift = (cfg.camHighLift or 1.5) * m
      local low = look - dir * shift - v(0, (cfg.camHighDrop or 0.8) * m, 0)
      -- (as high as the space above allows: a doorway's lintel, a balcony)
      for _ = 1, 3 do
        local up = cam + v(0, lift, 0)
        -- (and not up into a tree's leaves: trees are bangers whose bound
        -- widens from ~2.5 m up, cam-polish)
        local okL, leaf = pcall(function() return PHYS:CollideMask(cam, up, 2, 8) end)
        if not PHYS:Collide(target, up) and not PHYS:Collide(up, target) and not (okL and leaf) then
          cam, look = up, low
          tilt = math.max(tilt, m)
          stats.camHigh = stats.camHigh + 1
          break
        end
        lift = lift * 0.5
      end
    end
  else
    local hh = height
    if d < near then
      local missing = near - d
      local shift = missing
      local ahead = PHYS:Collide(target, target + fwd * (shift + 0.2))
      if ahead then shift = math.max(0, ahead.NormalizedDistance * (shift + 0.2) - 0.2) end
      look = target + fwd * shift
      d = d + shift
      local up = look + back * d + v(0, height + missing * (cfg.camNearLift or 1.5), 0)
      if not PHYS:Collide(look, up) and not PHYS:Collide(up, look) and not PHYS:Collide(target, up) then
        hh = up.y - look.y
        stats.camLifts = stats.camLifts + 1
      end
    end
    cam = look + back * d + v(0, hh, 0)
  end
  -- off any wall closer than camWallGap round it
  local wallGap = cfg.camWallGap or 0.4
  local push = v(0, 0, 0)
  for a = 0, 5 do
    local ang = a * math.pi / 3
    local rd = v(math.sin(ang), 0, math.cos(ang))
    local hit = PHYS:Collide(cam, cam + rd * wallGap)
    if hit then
      local n = wallNormal(hit)
      if n then
        local g = flatDot(cam - hit.Point, n)
        if g < wallGap then push = push + n * (wallGap - g) end
      end
    end
  end
  local pl = math.sqrt(push.x * push.x + push.z * push.z)
  if pl > 0.005 then
    if pl > wallGap then push = push * (wallGap / pl) end
    local moved = cam + push
    -- only if the ped is still in sight from there
    if not PHYS:Collide(look, moved) and not PHYS:Collide(moved, look) and not PHYS:Collide(target, moved) then
      cam = moved
      stats.camPushes = stats.camPushes + 1
    end
  end
  -- (cam-polish) the orbit camera's pitch comes from Incline only (Height
  -- raises it level: docs/lua-api-notes.md): looking down at the ped from
  -- high needs an incline, `tilt` of the way to the look point
  local incline = 0
  if tilt > 0 then
    local fl = math.sqrt((cam.x - look.x) ^ 2 + (cam.z - look.z) ^ 2)
    incline = tilt * math.atan(cam.y - look.y, math.max(0.05, fl))
  end
  if swingOn then
    -- and at least enough that the ped's chest (the target) is no lower in
    -- the picture than camKeepInFrame of its half height (the camera's
    -- FOV, camBaseCS.FOV, is the vertical one: 50 degrees)
    local okF, fov = pcall(function() return Player.XCam.FOV end)
    if not okF or type(fov) ~= "number" or fov < 10 or fov > 170 then fov = 50 end
    local fl = math.sqrt((cam.x - target.x) ^ 2 + (cam.z - target.z) ^ 2)
    local need = math.atan(cam.y - target.y, math.max(0.05, fl)) - math.atan((cfg.camKeepInFrame or 0.5) * math.tan(math.rad(fov / 2)))
    if need > incline then incline = need end
  end
  return cam, look, incline
end

-- (cam-polish) the swing now, in degrees (tests and logs)
function FW.camSwing() return math.deg(swing) end

return FW
