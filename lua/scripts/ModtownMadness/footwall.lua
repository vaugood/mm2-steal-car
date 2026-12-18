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
           camProps = 0, last = nil }
end

function FW.init(config, logFn)
  cfg = config
  log = logFn or log
  stats = newStats()
  walls, camDist = {}, nil
end

function FW.reset() walls, camDist = {}, nil end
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
-- the share of a -> b that is clear (1: all of it); `both`: also the
-- other way (a face is solid only from its front) and the props
local function clearShare(a, b, both)
  local hit = PHYS:Collide(a, b)
  local k = hit and hit.NormalizedDistance or 1
  if both then
    local back = PHYS:Collide(b, a)
    if back then k = math.min(k, 1 - back.NormalizedDistance) end
    if cfg.camProps then
      -- bangers (INST_BANGER 2: lamp posts, signs), not vehicles (8)
      local ok, prop = pcall(function() return PHYS:CollideMask(a, b, 2, 8) end)
      if ok and prop and prop.NormalizedDistance < k then
        k = prop.NormalizedDistance
        stats.camProps = stats.camProps + 1
      end
    end
  end
  return k
end

-- The orbit camera for the look point `target`, behind `fwd` (flat unit)
-- at `dist`, `height` above the look point. Returns the camera's position
-- and the point it looks at (`target`, or ahead of it with the ped's back
-- to a wall). dt: the frame (the ease back out).
function FW.camera(target, fwd, dist, height, dt)
  local back = v(-fwd.x, 0, -fwd.z)
  local side = v(fwd.z, 0, -fwd.x)
  local want = target + back * dist + v(0, height, 0)
  local wallGap = cfg.camWallGap or 0.4
  local spread = cfg.camSideProbe or 0.4
  -- the pull-in: the nearest of three rays (to the camera and either side)
  local k = clearShare(target, want, true)
  k = math.min(k, clearShare(target, want + side * spread, false), clearShare(target, want - side * spread, false))
  local allowed = dist
  if k < 1 then
    -- (the wall first: with the ped's back to a wall there is no room
    -- behind it at all; the camera then goes up over its head instead)
    allowed = math.max(0.2, dist * k - wallGap)
    stats.camPulls = stats.camPulls + 1
  end
  -- ease back out after a pull-in (in at once)
  local d = allowed
  if camDist and allowed > camDist then d = math.min(allowed, camDist + (cfg.camGrowRate or 4.0) * (dt or 0)) end
  camDist = d
  local h = height
  local near = cfg.camMinDistance or 0.6
  local look = target
  if d < near then
    -- closer than camMinDistance (the orbit camera itself won't come
    -- nearer its target than ~0.5 m): the look point moves ahead of the
    -- ped by what's missing, so the camera stays where it may be, and it
    -- rises by camNearLift per m missing, looking down over the head
    local missing = near - d
    local shift = missing
    local ahead = PHYS:Collide(target, target + fwd * (shift + 0.2))
    if ahead then shift = math.max(0, ahead.NormalizedDistance * (shift + 0.2) - 0.2) end
    look = target + fwd * shift
    d = d + shift
    local up = look + back * d + v(0, height + missing * (cfg.camNearLift or 1.5), 0)
    if not PHYS:Collide(look, up) and not PHYS:Collide(up, look) and not PHYS:Collide(target, up) then
      h = up.y - look.y
      stats.camLifts = (stats.camLifts or 0) + 1
    end
  end
  local cam = look + back * d + v(0, h, 0)
  -- off any wall closer than camWallGap round it
  local push = v(0, 0, 0)
  for a = 0, 5 do
    local ang = a * math.pi / 3
    local dir = v(math.sin(ang), 0, math.cos(ang))
    local hit = PHYS:Collide(cam, cam + dir * wallGap)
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
  -- (tests: how it got there)
  stats.lastCam = { target = target, look = look, cam = cam, k = k, allowed = allowed, d = d, h = h, push = pl }
  return cam, look
end

return FW
