-- Modtown Madness 2: shooting on foot (foot-gun branch).
--
-- The gun itself is gun.lua's: F draws it, then shoots; crosshair, hits,
-- smoke, crimes, sound, drawing. This is what's different on foot, handed to
-- it every frame (gun.lua's `foot`):
--   * on: you're on foot and in control (not getting in or out, busted,
--     wasted); hold: in the air, diving, knocked down or drowning: the gun stays out,
--     but no crosshair and no shots;
--   * where shots come from (the chest, so a wall in front of you stops
--     them) and where they're seen to come from (the hand), and the way you
--     face, tilted with the ground ahead (up a hill the shots go up it);
--   * the traffic and pedestrians near you: a list kept from frame to frame,
--     a sixteenth of them looked at each frame (all of them: 1 ms);
--   * the officer on foot (footcop.lua) as a target: hit, he goes down for
--     a few seconds, gets up and carries on; after footGunOfficerQuit hits
--     he goes back to his car;
--   * the third-person camera moves a little to the right while the gun is
--     out (footGunShoulder): straight behind you, you stood in front of what
--     you aimed at;
--   * standing, a shot turns your body the way you face (after a dive it
--     lay crosswise).
-- The arm held out and the pistol: aimarm.lua (the stock sequences with the
-- arms up are all of fright: footgun_poses).
-- Left Ctrl is still the dive: no looking back on foot.
-- Tunables: footGun* in config.lua; footGun = false: F on foot does nothing.

local F = { on = false, hold = false }
local cfg, log, D = nil, function() end, {}

local function v(x, y, z) return Vector3(x, y, z) end

function F.reset()
  F.on, F.hold = false, false
  F.traffic, F.peds, F.listAt = nil, nil, nil
  F.slope, F.slopeIn, F.side = 0, 0, 0
  F.room = nil  -- (the store, while you're in it: gunTarget(), shot(); main.lua)
end

-- (feel) with the mouse (footcam.lua) the shots go to the middle of the picture,
-- and targets are taken closer to it: F.point, F.cone, F.pedCone.
-- deps: mouse(from) (footcam.lua's aim(), nil without the mouse), face() (the body turned to the heading), moving(), pos(), fwd() (flat unit), firstPerson(), out() (gun.lua's: drawn?),
-- officer() (footcop.lua's target()), shootOfficer(dirX, dirZ)
function F.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps or {}
  F.reset()
end

-- where the shots leave from (the chest) and the way they go
function F.aim()
  local p, f = D.pos(), D.fwd()
  local from = v(p.x, p.y + cfg.footGunHeight, p.z)
  local way, point = nil, nil
  F.eye, F.look = nil, nil
  if D.mouse then way, point, F.eye, F.look = D.mouse(from) end
  F.point = point
  F.cone, F.pedCone = way and cfg.footMouseCone or nil, way and cfg.footMousePedCone or nil
  if way then F.slope = way.y; return from, way end
  return from, v(f.x, F.slope, f.z)
end

-- is `p` within `cone` degrees of the way you face, seen from above? (In the
-- store: a step from the clerk the camera over your shoulder looks past them.)
function F.faces(p, cone)
  local a, f = D.pos(), D.fwd()
  local x, z = p.x - a.x, p.z - a.z
  local l = math.sqrt(x * x + z * z)
  return l > 0.1 and math.abs(F.slope) < 0.6 and (x * f.x + z * f.z) / l > math.cos(math.rad(cone))
end

-- where they're seen to: the right hand, held out
function F.hand()
  local p, f = D.pos(), D.fwd()
  local fp = D.firstPerson()
  local m = D.muzzle and D.muzzle()  -- (the pistol's, where it's drawn)
  if m then return m, fp end
  local a, s, h = cfg.footGunAhead, cfg.footGunSide, cfg.footGunHeight
  if fp then a, s, h = cfg.footGunEyeAhead, cfg.footGunEyeSide, cfg.footGunEyeHeight end
  return v(p.x + f.x * a - f.z * s, p.y + h + F.slope * a, p.z + f.z * a + f.x * s), fp
end

-- the officer on foot, if he can be aimed at: his position, his car's index
function F.officer() return D.officer() end
function F.shootOfficer(dx, dz) return D.shootOfficer(dx, dz) end

-- indices of `n` things within `range` m of `here`: `list` brought up to
-- date for a sixteenth of them (all of them without one)
local function near(list, n, range, here, at)
  local first = list and math.floor(n * at / 16) or 0
  local last = (list and math.floor(n * (at + 1) / 16) or n) - 1
  local keep = {}
  for _, i in ipairs(list or keep) do if i < n and (i < first or i > last) then keep[#keep + 1] = i end end
  for i = first, last do
    local p = at and here(i)
    if p and p:Dist(D.pos()) < range then keep[#keep + 1] = i end
  end
  return keep
end
local function trafficAt(i) local a = AIMAP:Vehicle(i); return a and a:GetMatrix():GetRow(3) end
local function pedAt(i) local p = AIMAP:Pedestrian(i); return p and p.Position end

local function lists()
  local p = D.pos()
  -- (put somewhere else: from the start)
  if F.listAt and p:Dist(F.listAt) > 5 then F.traffic, F.peds = nil, nil end
  F.listAt = p
  F.turn = ((F.turn or 0) + 1) % 16
  -- (30 m more than they're aimed at: what they move in 16 frames)
  F.traffic = near(F.traffic, AIMAP.NumAmbientVehicles, cfg.footGunRange + 30, trafficAt, F.turn)
  F.peds = near(F.peds, AIMAP.NumPedestrians, cfg.footGunPedRange + 15, pedAt, F.turn)
end

-- the ground's slope over the next 8 m
local function slope()
  local p, f = D.pos(), D.fwd()
  local x, z = p.x + f.x * 8, p.z + f.z * 8
  local hit = PHYS:Collide(v(x, p.y + 3, z), v(x, p.y - 4, z))
  if not hit then return 0 end
  return math.max(-0.35, math.min(0.35, (hit.Point.y - p.y) / 8))
end

-- a shot (gun.lua)
function F.fired() if not D.moving() then D.face() end end

-- how far the third-person camera is moved (main.lua's updateCamera; a
-- vector, or nil: not at all), kept off a wall beside you
function F.shoulder(look, dt)
  local want = F.on and not F.hold and D.out() and cfg.footGunShoulder or 0
  if want == 0 and F.side == 0 then return nil end
  local f = D.fwd()
  local rx, rz = -f.z, f.x
  if want > 0 then
    local hit = PHYS:Collide(look, v(look.x + rx * (want + 0.4), look.y, look.z + rz * (want + 0.4)))
    if hit then want = math.max(0, hit.NormalizedDistance * (want + 0.4) - 0.4) end
  end
  F.side = F.side + (want - F.side) * math.min(1, dt * 8)
  if want == 0 and F.side < 0.01 then F.side = 0 end
  return v(rx * F.side, 0, rz * F.side)
end

-- every frame, before gun.lua's update. `on`, `hold`: above
function F.update(dt, on, hold)
  F.on, F.hold = cfg.footGun ~= false and cfg.gun ~= false and on, hold
  if cfg.footGun == false then return end
  local out = F.on and D.out()
  if not out then F.traffic, F.peds = nil, nil end
  if F.room then F.slope = 0 end
  if out and not hold and not F.room then
    lists()
    F.slopeIn = F.slopeIn - dt
    if F.slopeIn <= 0 and not F.point then F.slopeIn = 0.1; F.slope = slope() end
  end
end

return F
