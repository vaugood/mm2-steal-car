-- Modtown Madness 2: the moves of a carjack (carjack-anim).
--
-- E at a car somebody drives (main.lua startJack): you run to the door,
-- reach in, pull the driver out and climb in. MM2's cars have no doors that
-- open; the few that doors.lua cuts one for (`o.door`, its shape) get it
-- opened first, and you also get into your own car and out of it here
-- (J.startOut: climbing in, backwards). The hook turns bones and puts hands on points
-- over whatever the body does (Turn, Reach: docs/lua-api-notes.md); every
-- pose and time is here.
--   * At the driver's door: reach, pull, climb. The driver sits in the car,
--     comes out sideways through the window's height and is let go beside
--     it (carjack.lua's release: then it falls or stumbles, as before).
--   * At the other side: you climb in there and the driver gets out by himself.
--   * At 1+ stars all of it fits in the old pause (carjackPause), so a chase
--     gets no harder. Without stars it takes jackAnimTime and the run there.
--   * Without stars, E or a fresh press of the accelerator: in at once.
-- The camera stands on the door's side (entrycam.lua's checks); no clear spot,
-- or stars: the camera on foot.
-- jackAnim = false in config.lua, or a hook without Turn: as before.

local J = {}
local cfg, log, H = nil, function() end, {}
local able = nil
local loose = {}   -- drivers let go: their pose eases out { p, t, turns }

local SEAT = 0.42     -- m the hips are over the road in a seat (a two-seater's roof is at 1.15 m)
local SEAT_OPEN, KNEE_OPEN, HIP_OPEN = 0.52, 0.1, 0.12  -- a car you can look into: higher, the knees this share as bent, the thighs (rad) up: feet on its floor
local FLOOR = 1.147  -- m from the feet to the hips, standing (anim/pedmodel_*.skel)
local PARTS = { reach = 0.30, pull = 0.45, climb = 0.60 }  -- s at full length
local WHOLE = PARTS.reach + PARTS.pull + PARTS.climb

local function v(x, y, z) return Vector3(x, y, z) end
local function clamp(x, a, b) return math.max(a, math.min(b, x)) end
local function ease(x) x = clamp(x, 0, 1); return x * x * (3 - 2 * x) end
local function mix(a, b, k) return a + (b - a) * k end
local function part(x, a, b) return ease((x - a) / (b - a)) end
local function flatUnit(a)
  local l = math.sqrt(a.x * a.x + a.z * a.z)
  return l > 1e-6 and v(a.x / l, 0, a.z / l) or v(0, 0, 1)
end

local function facing(pos, dir)  -- (peds face -Z)
  local b = flatUnit(v(-dir.x, 0, -dir.z))
  return Matrix34(b.z, 0, -b.x, 0, 1, 0, b.x, 0, b.z, pos.x, pos.y, pos.z)
end

function J.can(p)
  if able == nil then
    able = pcall(function() p:Straight() end)
    if not able then log("jackanim: this hook has no Turn: carjacks as before") end
  end
  return able
end

-- a van, a bus or a lorry: tall (a pickup is as long as a van, a limo longer)
local function hasCab(high) return (high or 0) > (cfg.jackAnimTall or 2.1) end

-- where the driver sits, m ahead of the car's centre: in the cab, if it has
-- one, and at a limo's front door
function J.along(front, back, high, door)
  if door and door.seat then return door.seat end
  if hasCab(high) then return front - (cfg.jackAnimCab or 1.7) end
  if front + back > (cfg.jackAnimLong or 6.5) then return front - (cfg.jackAnimLimo or 2.9) end
  return cfg.jackAnimForward or -0.15
end

function J.init(config, logFn, hooks) cfg, log, H = config, logFn or log, hooks end

local function straight(p) if p and able then pcall(function() p:Straight() end) end end

-- turns = { bone = { x, y, z } }, all of them at `share`
local function pose(p, turns, share)
  for bone, t in pairs(turns) do p:Turn(bone, t[1] * share, t[2] * share, t[3] * share) end
end

-- the points of the car: `out` m from its middle line on `side`, `along` m to its front, `up` m over the road
local function point(s, side, out, along, up)
  local p = s.c + s.ax * (side * out) + s.fw * along
  return v(p.x, s.road + up, p.z)
end

local function carNow(s)
  local m = s.o.matrix()
  s.c, s.ax, s.fw = m:GetRow(3), flatUnit(m:GetRow(0)), flatUnit(m:GetRow(2) * -1.0)
end

-- o = { ped, pos, matrix = function() -> the car's matrix, front, back, half,
-- driverSide, driver (carjack.lua's record, phase "pulled", or nil),
-- limit = s it may take in all (nil: its own time) }
function J.start(o)
  local s = { o = o, p = o.ped, t = 0, at = 0, phase = "run", driver = o.driver }
  carNow(s)
  s.doorF = J.along(o.front, o.back, o.high, o.door)
  s.seat = o.door and (o.door.sit or SEAT_OPEN) or hasCab(o.high) and SEAT + 0.45 or SEAT
  -- (the road under the seat, not the centre: on a hill a bus's cab is far above or below that)
  local cab = s.c - o.matrix():GetRow(2) * s.doorF
  local under = PHYS:Collide(cab + v(0, 1.0, 0), cab - v(0, 3.0, 0))
  s.road = under and under.Point.y or o.pos.y
  s.side = H.doorSide(o.matrix(), o.half, o.pos)
  s.pull = s.driver ~= nil and s.side == o.driverSide
  s.stand = point(s, s.side, o.half + 0.62, o.door and H.doors.standAt(o.door, 0.62) or s.doorF - 0.25, 0)
  -- (the ground beside the car isn't always as high as the road under it: pavements, hills)
  local g = PHYS:Collide(s.stand + v(0, 1.0, 0), s.stand - v(0, 2.0, 0))
  s.ground = g and g.Point.y or s.road
  s.stand = v(s.stand.x, s.ground, s.stand.z)
  s.pos = o.pos
  -- round the corner from in front of the car or behind it
  local d = o.pos - s.c
  local along, out = d.x * s.fw.x + d.z * s.fw.z, (d.x * s.ax.x + d.z * s.ax.z) * s.side
  if out < o.half + 0.3 then s.via = point(s, s.side, o.half + 0.6, along, s.ground - s.road) end
  s.len = o.len or cfg.jackAnimTime or WHOLE
  local way = (s.via and s.pos:Dist(s.via) + s.via:Dist(s.stand) or s.pos:Dist(s.stand))
  if o.limit then s.len = math.max(0.3, o.limit - way / 7.0) end
  s.runMax = math.max(1.2, way / 5.0 + 0.8)
  s.p:Stop()
  straight(s.p)
  if o.camera then
    s.cam = H.camera(o.matrix(), o.front, o.back, o.half, s.side, s.doorF, o.door ~= nil)
  end
  J.state = s
  J.driver(s, 0)
  log("jackanim: %s, %.1f m to the door, %.2f s there%s", s.pull and "pull" or "climb", way, s.len, s.cam and ", camera " .. s.cam.name or "")
  return s
end

-- the driver, `q` of the way out of the car (0: in the seat)
function J.driver(s, q)
  local d = s.driver
  if not d or d.phase ~= "pulled" then return end
  local side, half = s.o.driverSide, s.o.half
  local p = d.entry.p
  local lat = mix(half * 0.38, half + 0.95, q * q)
  local hip = mix(s.seat, FLOOR - 0.1, part(q, 0.15, 1.0))
  -- (an open door is just ahead of him: out a little to the back)
  local at = point(s, side, lat, s.doorF - 0.05 + (s.door and -0.25 or 0.15) * q, hip - FLOOR)
  if q > 0.6 then at = v(at.x, mix(at.y, s.ground - 0.1, part(q, 0.6, 1)), at.z) end
  p:SetMatrix(facing(at, s.fw))
  local sit = 1 - part(q, 0.25, 0.9)
  local lean = part(q, 0.0, 0.55)
  local knee = -1.4 * (s.o.door and KNEE_OPEN or 1)
  local thigh = 1.5 + (s.o.door and HIP_OPEN or 0)
  d.turns = {
    root = { 0, 0, -side * 1.0 * lean },
    hip_l = { thigh * sit + 0.3 * lean, 0, 0 }, hip_r = { thigh * sit - 0.2 * lean, 0, 0 },
    knee_l = { knee * sit - 0.6 * lean, 0, 0 }, knee_r = { knee * sit - 0.3 * lean, 0, 0 },
    shoulder_l = { 0.9, -0.5 * sit, -0.5 * lean }, shoulder_r = { 0.9, 0.5 * sit, 0.5 * lean },
    spine = { 0.35 * sit, 0, 0 }, head = { -0.3 * sit, 0, side * 0.4 * lean },
  }
  pose(p, d.turns, 1)
  d.chest = v(at.x, at.y, at.z) + v(0, FLOOR, 0) + s.ax * (side * 0.35 * lean) + v(0, 0.38 - 0.2 * lean, 0)
  d.pos = v(at.x, s.ground, at.z)
end

local function letGo(s)
  local d = s.driver
  s.driver = nil
  if not d or d.phase ~= "pulled" then return end
  local at = point(s, s.o.driverSide, s.o.half + 0.95, s.doorF + (s.door and -0.30 or 0.1), s.ground - s.road)
  loose[#loose + 1] = { p = d.entry.p, t = 0, turns = d.turns or {} }
  H.release(d, at, flatUnit(s.ax * s.o.driverSide + s.fw * (s.door and -0.7 or 0.35)))
end

-- drivers let go: up out of the pose (every frame, whatever else goes on)
function J.after(dt)
  for i = #loose, 1, -1 do
    local l = loose[i]
    l.t = l.t + dt
    local left = 1 - ease(l.t / 0.22)
    if left <= 0 then straight(l.p); table.remove(loose, i) else pose(l.p, l.turns, left) end
  end
end

local function run(s, dt)
  local goal = s.via or s.stand
  local d = v(goal.x - s.pos.x, 0, goal.z - s.pos.z)
  local far = math.sqrt(d.x * d.x + d.z * d.z)
  if far < 0.12 or s.at > s.runMax then
    if s.via and s.at <= s.runMax then s.via = nil; return end
    s.phase, s.at = "door", 0
    s.p:Stop()
    s.ran = s.pos
    if s.o.door then
      -- (as fast as the rest of it: with stars it's over in a third of a second)
      local whole = s.pull and WHOLE or PARTS.reach + PARTS.climb
      s.door = H.doors.to(s.o.inst, s.side, 1, 0.34 / whole * s.len) and s.o.door or nil
    end
    return
  end
  s.p:TravelTo(v(goal.x, s.pos.y, goal.z), far > 0.5)
  s.p:Update()
  local q = s.p:GetMatrix():GetRow(3)
  local g = PHYS:Collide(q + v(0, 1.0, 0), q - v(0, 2.0, 0))
  s.pos = v(q.x, g and g.Point.y or q.y, q.z)
  s.p:SetPosition(s.pos)
end

-- the legs, back and way you face on the way in (c 0..1) or, `out`, on the way out (c 1..0)
local function climb(s, c, out, r, q)
  local p, side = s.p, s.side
  -- the way you face: at the door, then round to the front as you sit down
  local turn = part(c, 0.25, 0.95)
  local look = flatUnit(s.ax * (-side * (1 - turn)) + s.fw * (0.15 + 0.85 * turn))
  if out then look = flatUnit(s.ax * (side * 0.9 * math.sin(math.pi * part(c, 0.0, 1.0))) + s.fw) end
  p:SetMatrix(facing(s.pos, look))

  -- the near leg goes in first
  local first, second = part(c, 0.0, 0.5), part(c, 0.4, 0.95)
  local lift = 0
  if s.o.door and not out then  -- (over the sill before you sit)
    second = part(c, 0.25, 0.72)
    lift = HIP_OPEN * part(c, 0.6, 1) + 0.5 * math.sin(math.pi * clamp((c - 0.3) / 0.5, 0, 1))
  end
  local near, other = side < 0 and "r" or "l", side < 0 and "l" or "r"
  local strain = part(q, 0, 0.5) * (1 - part(c, 0, 0.3))
  local duck = math.sin(math.pi * part(c, 0, 1))
  -- (bent to get in, then out straight under the dashboard)
  local knee = -1.4 * (s.o.door and mix(1, KNEE_OPEN, part(c, 0.6, 1)) or 1)
  p:Turn("root", 0.18 * strain, 0, 0)
  p:Turn("spine", -0.40 * r * (1 - part(q, 0.0, 0.6)) + 0.18 * strain - 0.75 * duck + 0.35 * second, side * 0.5 * part(q, 0.4, 1) * (1 - first), 0)
  p:Turn("head", 0.25 * duck, 0, 0)
  p:Turn("hip_" .. near, (1.5 + (s.o.door and HIP_OPEN * part(c, 0.6, 1) or 0)) * first - 0.25 * strain, 0, 0)
  p:Turn("knee_" .. near, knee * first, 0, 0)
  p:Turn("hip_" .. other, (1.5 + lift) * second + 0.35 * strain, 0, 0)
  p:Turn("knee_" .. other, knee * second - 0.35 * strain, 0, 0)
  return look
end

-- between `from` (on the road beside the car) and the seat
local function between(s, from, c)
  local seat = point(s, s.side, s.o.half * 0.45, s.doorF - 0.05, 0)
  local k, down = part(c, 0.05, 0.9), s.o.door and not s.out and part(c, 0.35, 0.95) or part(c, 0.2, 0.9)
  s.pos = v(mix(from.x, seat.x, k), mix(s.ground, s.road + s.seat - FLOOR, down), mix(from.z, seat.z, k))
end

-- what you hold on to: the window's edge, or the roof over an open door
local function gripAt(s)
  if s.door then return point(s, s.side, s.o.half - 0.28, s.doorF - 0.15, (s.door.top or 1.325) - 0.045) end
  return point(s, s.side, s.o.half - 0.02, s.doorF, 0.56 + s.seat)
end

-- reach, pull, climb: `t` s into them
local function atDoor(s)
  local p, side, half = s.p, s.side, s.o.half
  local whole = s.pull and WHOLE or PARTS.reach + PARTS.climb
  local t = s.at / s.len * whole
  local r = ease(t / PARTS.reach)
  local q = s.pull and clamp((t - PARTS.reach) / PARTS.pull, 0, 1) or 0
  local c = clamp((t - whole + PARTS.climb) / PARTS.climb, 0, 1)

  -- the driver: pulled, or out at his own side while you climb in
  local out = s.pull and q or clamp((t - PARTS.reach * 0.5) / PARTS.pull, 0, 1)
  J.driver(s, out)
  local chest = s.driver and s.driver.chest
  if out >= 1 then letGo(s) end

  -- where you are: at the door, a step back with the driver, then into the seat
  local back = 0.30 * part(q, 0.1, 0.9) * (1 - part(c, 0, 0.3))
  local from = v(s.stand.x, 0, s.stand.z) + s.ax * (side * back) - s.fw * (0.25 * back / 0.30)
  if s.at < 0.12 then from = v(mix(s.ran.x, from.x, s.at / 0.12), 0, mix(s.ran.z, from.z, s.at / 0.12)) end
  s.foot = v(from.x, s.ground, from.z)  -- (the camera on foot stays there)
  between(s, from, c)
  local look = climb(s, c, false, r, q)

  -- the hands: the window's edge, the driver, the wheel
  local grip = gripAt(s)
  local right = v(-look.z, 0, look.x)
  local at = grip
  if s.pull and chest then
    local g = part(t, PARTS.reach * 0.6, PARTS.reach * 1.1)
    at = grip + (chest - grip) * g
  end
  local wheel = point(s, side, half * 0.45, s.doorF + 0.45, 0.53 + s.seat)
  local w = part(c, 0.5, 0.9)
  local hold = r * (1 - (s.pull and part(q, 0.85, 1) or 0))
  if c > 0 then at, hold = grip + (wheel - grip) * w, s.pull and part(c, 0, 0.2) or 1 end
  -- (an open door: one hand pulls it by its rear edge till it's half open)
  local pullDoor = s.door and c <= 0 and 1 - part(t, 0.20, 0.32) or 0
  if pullDoor > 0 then
    local o, a = H.doors.edge(s.door, half, H.doors.share(), s.door.reach - 0.12)
    local handle = point(s, side, o, a, 0.80)
    local outer = side < 0  -- (the hand on the car's front side)
    p:Reach(outer, handle, r * pullDoor)
    p:Reach(not outer, at + right * (outer and 0.15 or -0.15), hold * (1 - pullDoor))
  else
    p:Reach(false, at + right * 0.15, hold)
    p:Reach(true, at - right * 0.15, hold)
  end
  p:Update()
  return t >= whole
end

-- getting out of a car whose door opens: o as for J.start, without a driver,
-- plus `side` and check(from, to): may you stand there? false: no room
function J.startOut(o)
  local s = { o = o, p = o.ped, t = 0, at = 0, phase = "door", out = true, side = o.side }
  carNow(s)
  s.doorF, s.seat = J.along(o.front, o.back, o.high, o.door), o.door.sit or SEAT_OPEN
  local under = PHYS:Collide(s.c + v(0, 1.0, 0), s.c - v(0, 3.0, 0))
  s.road = under and under.Point.y or o.pos.y
  s.along = H.doors.standAt(o.door, 0.62)
  s.stand = point(s, s.side, o.half + 0.62, s.along, 0)
  local g = PHYS:Collide(s.stand + v(0, 1.0, 0), s.stand - v(0, 2.0, 0))
  if not g or not o.check(o.pos, v(s.stand.x, g.Point.y, s.stand.z)) then return false end
  s.ground = g.Point.y
  s.len = cfg.doorExitTime or 1.0
  if not H.doors.to(o.inst, s.side, 1, 0.3 * s.len) then return false end
  s.door = o.door
  s.p:Stop()
  straight(s.p)
  if o.camera then s.cam = H.camera(o.matrix(), o.front, o.back, o.half, s.side, s.doorF, true) end
  J.state = s
  J.update(0)
  log("jackanim: out on side %d, %.2f s%s", s.side, s.len, s.cam and ", camera " .. s.cam.name or "")
  return s
end

local function getOut(s)
  local p = s.p
  local t = s.at / s.len
  local c = 1 - clamp((t - 0.12) / 0.85, 0, 1)
  -- (the car may still roll)
  s.stand = point(s, s.side, s.o.half + 0.62, s.along, s.ground - s.road)
  s.foot = v(s.stand.x, s.ground, s.stand.z)
  between(s, s.stand, c)
  local look = climb(s, c, true, 0, 0)
  local right = v(-look.z, 0, look.x)
  -- the wheel, then the roof over the door
  local wheel = point(s, s.side, s.o.half * 0.45, s.doorF + 0.45, 0.53 + s.seat)
  local w = part(c, 0.55, 0.95)
  local grip = gripAt(s)
  local hold = part(c, 0.15, 0.55)
  p:Reach(s.side > 0, grip + (wheel - grip) * w, hold)
  p:Reach(s.side < 0, wheel - right * (s.side * 0.15), w)
  p:Update()
  return t >= 1
end

-- each frame; true: get in now
function J.update(dt)
  local s = J.state
  if not s then return true end
  s.t, s.at = s.t + dt, s.at + dt
  carNow(s)
  if s.out then return getOut(s) end
  if s.phase == "run" then
    run(s, dt)
    J.driver(s, 0)
    if s.phase == "run" then return (s.o.limit and s.t >= s.o.limit) or false end
  end
  return atDoor(s) or (s.o.limit ~= nil and s.t >= s.o.limit) or s.t > s.len + s.runMax + 0.8
end

-- where you stand, for the camera on foot and the checks (feet on the ground)
function J.standing()
  local s = J.state
  return s and (s.phase == "run" and v(s.pos.x, s.pos.y, s.pos.z) or s.foot or s.stand)
end

-- over: in the car (or not: `where` to stand)
function J.stop()
  local s = J.state
  if not s then return end
  J.state = nil
  letGo(s)
  straight(s.p)
  if s.phase == "door" then s.pos = s.stand end
  return s.pos
end

-- tests: is there a clear spot for the camera?
function J.canFilm(m, front, back, half, side, high)
  return H.camera(m, front, back, half, side, J.along(front, back, high)) ~= nil
end

function J.reset()
  local s = J.state
  J.state = nil
  if s then straight(s.p); if s.driver then straight(s.driver.entry.p) end end
  for _, l in ipairs(loose) do straight(l.p) end
  loose = {}
end

return J
