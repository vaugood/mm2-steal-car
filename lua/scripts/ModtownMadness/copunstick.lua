-- Modtown Madness 2: chasing cops that are stuck for good (cop-unstick
-- branch, 2026-12-20).
--
-- A chasing AI cop car that drops into the sf Ferry Building sculpture's
-- pool basin can't drive out, and one wedged off the road (on a ledge, nose
-- against a wall) can stay put for the rest of the chase: copsight's
-- re-routes and re-sends don't free it (docs/lua-api-notes.md, "Why chasing
-- cops get stuck"), and one that sees you is never even counted as stuck.
--
-- Here: a chasing cop that is trying to move (farther than copUnstickNear m
-- from where it's sent, copUnstickOffRoad m or more off the road network,
-- or re-routed by copsight to a road point it hasn't reached) but stays within copUnstickMoved m of one spot for copUnstickTime
-- s is stuck. Out of your view (outside the camera's cone, the line from the
-- camera to it blocked, or farther than copUnstickViewRange) it's put on the
-- nearest lane on its own level (copsight.nearestRoad) that is out of view
-- too, copUnstickMinPlayer m or more from you and clear of other cars
-- (aiPoliceOfficer:Reset with its CarSim reset spot moved there for the
-- call: no physics sweep), and sent after you again. In view, it's called
-- off the chase (copUnstickRelease: cool-down, another cop is recruited) and
-- moved the same way once it's out of view, then back on duty.
-- copUnstick false / nil: off (the old way).
--
-- wanted.lua calls init/reset, tick(dt, here, wanted) every frame (before
-- the wanted level's own early return) and update(dt, chasers, here) after
-- steering the cops (c.aim: where each was sent; false: steered by copblock).

local U = {}
local cfg, log = nil, function() end
local copsight = require("scripts/ModtownMadness/copsight")
local world = require("scripts/ModtownMadness/world")
local D = {}        -- wanted.lua's: forEachCarNear, release(c), hold(i), rejoin(i, cop, keepCool), resend(c), forget(i), stolen(i)

local watch = {}    -- cop index -> { x, z, t }: s it has stayed within copUnstickMoved m of (x, z) while trying to move
local pending = {}  -- cop index -> { t, check, at, keepCool }: released in view, to be moved once out of view
local moves = {}    -- cop index -> times moved in this chase
local stats = nil

local function newStats()
  return { stuck = 0, moved = 0, movedLater = 0, released = 0, freed = 0, noSpot = 0, inView = 0, last = nil, list = {} }
end
stats = newStats()

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) local dx, dz = a.x - b.x, a.z - b.z; return math.sqrt(dx * dx + dz * dz) end
local function on() return cfg ~= nil and cfg.copUnstick == true end

function U.init(c, l, deps)
  cfg, log, D = c, l or log, deps or {}
end

function U.reset()
  watch, pending, moves = {}, {}, {}
  stats = newStats()
end

-- the chase ended (busted, lost): per-chase counts start over; cops still
-- waiting to be moved stay on the list
function U.chaseOver() watch, moves = {}, {} end

-- Can the player see a car at `p` (its centre about road height)? In the
-- camera's cone (copUnstickViewAngle off its facing), within
-- copUnstickViewRange, and a clear line from the camera to any of nine
-- points of the car (its middle at three heights, its four ends and sides);
-- in the cone within copUnstickViewNear m: in view, lines or not. No camera
-- to ask: in view (the safe answer).
-- (Two points first, the middle and the roof: a cop 30 m off whose light
-- bar showed between the sf sculpture's legs counted as out of view, and
-- was moved while you looked at it, -173219.)
local function inView(p)
  local ok, cam, fwd = pcall(function()
    local m = Player.CamView.CurrentCamera:GetMatrix()
    local back = m:GetRow(2)
    return m:GetRow(3), v(-back.x, -back.y, -back.z)
  end)
  if not ok or not cam then return true, "no camera" end
  local dx, dy, dz = p.x - cam.x, p.y - cam.y, p.z - cam.z
  local d = math.sqrt(dx * dx + dy * dy + dz * dz)
  if d > (cfg.copUnstickViewRange or 150) then return false, string.format("%.0f m from the camera", d) end
  if d < 3 then return true, "at the camera" end
  local fl = math.sqrt(fwd.x * fwd.x + fwd.y * fwd.y + fwd.z * fwd.z)
  local cosA = (dx * fwd.x + dy * fwd.y + dz * fwd.z) / (d * math.max(fl, 1e-3))
  local ang = math.deg(math.acos(math.max(-1, math.min(1, cosA))))
  if ang > (cfg.copUnstickViewAngle or 70) then return false, string.format("%.0f deg off the camera", ang) end
  if d < (cfg.copUnstickViewNear or 25) then return true, string.format("%.0f m, %.0f deg, near", d, ang) end
  local pts = { { 0, 0.6, 0 }, { 0, 1.4, 0 }, { 0, 2.2, 0 },
                { 2.5, 1.2, 0 }, { -2.5, 1.2, 0 }, { 0, 1.2, 2.5 }, { 0, 1.2, -2.5 }, { 1.5, 0.8, 1.5 }, { -1.5, 0.8, -1.5 } }
  for _, o in ipairs(pts) do
    if copsight.lineClear(cam, v(p.x + o[1], p.y + o[2], p.z + o[3])) then
      return true, string.format("%.0f m, %.0f deg, clear line", d, ang)
    end
  end
  return false, string.format("%.0f m, %.0f deg, every line blocked", d, ang)
end
U.inView = inView

-- Where to put stuck cop `i` (at cp): a lane point on its level (nearestRoad
-- with roadPointLevel, from points around it), out of view, far enough from
-- you and clear of other cars, nearest the cop first. Returns the spot (y:
-- the ground) or nil and why.
local function spotFor(i, cp, here)
  local search = cfg.copUnstickSearch or 60
  local cands, seen = {}, {}
  local function add(q)
    local p = copsight.nearestRoad(v(q.x, cp.y, q.z), 40)
    if not p then return end
    local k = math.floor(p.x * 2 + 0.5) .. ":" .. math.floor(p.z * 2 + 0.5)
    if seen[k] then return end
    seen[k] = true
    cands[#cands + 1] = { p = p, d = flat(p, cp) }
  end
  add(cp)
  for r = 20, search, 20 do
    for k = 0, 7 do
      local a = k * math.pi / 4
      add(v(cp.x + math.sin(a) * r, cp.y, cp.z + math.cos(a) * r))
    end
  end
  table.sort(cands, function(a, b) return a.d < b.d end)
  local why = { level = 0, near = 0, ground = 0, cars = 0, view = 0 }
  local minPlayer = cfg.copUnstickMinPlayer or 30
  local clearR = cfg.copUnstickClear or 7
  local level = tonumber(cfg.copUnstickLevel)
  local tried = 0
  for _, c in ipairs(cands) do
    local p = c.p
    if level and math.abs(p.y - cp.y) > level then
      -- (a lane above or below: put on the raised road west of the sf pool
      -- (10 m up), a cop drove straight back down into it, -172859)
      why.level = why.level + 1
    elseif flat(p, here) < minPlayer then
      why.near = why.near + 1
    else
      local g = world.groundAt(v(p.x, p.y + 1, p.z))
      if not g or math.abs(g - p.y) > 3 then
        why.ground = why.ground + 1
      else
        local spot = v(p.x, g, p.z)
        local busy = false
        local mine = "police #" .. i
        if D.forEachCarNear then
          D.forEachCarNear(spot, clearR, function(key) if key ~= mine then busy = true end end)
        end
        local pc = Player.Car.Instance:GetMatrix():GetRow(3)
        if flat(pc, spot) < clearR and math.abs(pc.y - spot.y) < 4 then busy = true end
        if busy then
          why.cars = why.cars + 1
        else
          tried = tried + 1
          if not inView(spot) then return spot, c.d end
          why.view = why.view + 1
          if tried >= 16 then break end
        end
      end
    end
  end
  return nil, string.format("%d lane points: %d off its level, %d near you, %d no ground, %d cars, %d in view",
                            #cands, why.level, why.near, why.ground, why.cars, why.view)
end

-- Put cop `i` at a spot (see spotFor), idle (aiPoliceOfficer:Reset puts it at
-- its CarSim reset spot: that is moved there for the call and put back, so
-- the respawn's Reset still sends it to its post). Returns true / false, text.
local function place(i, cop, here)
  local cp = cop.Car.Instance:GetMatrix():GetRow(3)
  local spot, how = spotFor(i, cp, here)
  if not spot then return false, how end
  local sim = cop.Car.CarSim
  local keepP, keepR = sim.ResetPosition, sim.ResetRotation
  local dx, dz = here.x - spot.x, here.z - spot.z
  local ok, err = pcall(function()
    sim.ResetPosition = v(spot.x, spot.y + (cfg.copUnstickLift or 0.5), spot.z)
    sim.ResetRotation = math.atan(-dx, -dz)  -- (facing you: 0 faces -Z)
    cop:Reset()
  end)
  pcall(function() sim.ResetPosition = keepP; sim.ResetRotation = keepR end)
  if not ok then return false, "Reset failed: " .. tostring(err) end
  pcall(function()
    local ics = cop.Car:GetICS()
    ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
  end)
  local np = cop.Car:GetICS():GetPosition()
  local off = flat(np, spot)
  local rec = { i = i, from = cp, to = np, spot = spot, off = off, moved = flat(np, cp), you = flat(np, here),
                road = copsight.roadDistance(np), at = os.clock() }
  stats.last = rec
  stats.list[#stats.list + 1] = rec
  if #stats.list > 20 then table.remove(stats.list, 1) end
  log("copunstick: cop #%d moved from (%.0f, %.0f, %.0f) to the lane at (%.0f, %.0f, %.0f), %.0f m, %.0f m from you (%.1f m off the spot)",
      i, cp.x, cp.y, cp.z, np.x, np.y, np.z, rec.moved, rec.you, off)
  return off < 5, string.format("%.1f m off the spot", off)
end

local function stuck(c, cp, here, w)
  local i = c.i
  stats.stuck = stats.stuck + 1
  local n = moves[i] or 0
  local view, viewWhy = inView(cp)
  log("copunstick: cop #%d stuck %.1f s within %.0f m at (%.0f, %.0f, %.0f), %.0f m off the road, %.0f m from where it's sent, %.0f m from you; %s (%s)",
      i, w.t, cfg.copUnstickMoved or 8, cp.x, cp.y, cp.z, copsight.roadDistance(cp), c.aim and flat(cp, c.aim) or -1,
      flat(cp, here), view and "in view" or "out of view", viewWhy)
  if view then stats.inView = stats.inView + 1 end
  stats.lastStuck = { i = i, view = view, why = viewWhy, at = cp, you = flat(cp, here) }
  if not view and n < (cfg.copUnstickMax or 2) then
    local ok, why = place(i, c.cop, here)
    if ok then
      moves[i] = n + 1
      stats.moved = stats.moved + 1
      if D.forget then D.forget(i) end
      if D.resend then D.resend(c) end
      return
    end
    stats.noSpot = stats.noSpot + 1
    log("copunstick: cop #%d not moved: %s", i, why)
  end
  if cfg.copUnstickRelease then
    stats.released = stats.released + 1
    if D.release then D.release(c) end
    if D.forget then D.forget(i) end
    pending[i] = { t = 0, check = 0.5, at = cp, keepCool = n >= (cfg.copUnstickMax or 2) }
    log("copunstick: cop #%d called off the chase (%s); moved once out of view", i,
        view and "in view" or (n >= (cfg.copUnstickMax or 2) and "moved too often" or "no lane point for it"))
  end
end

-- Every frame, before the wanted level's early return: released cops are
-- moved once out of view (wanted: a chase is on, they go back on duty).
function U.tick(dt, here, wanted)
  if not on() then return end
  for i, pd in pairs(pending) do
    local cop = AIMAP:Police(i)
    if not cop or not cop.Car or (D.stolen and D.stolen(i)) or cop.InPursuit then
      pending[i] = nil
    else
      pd.t = pd.t + dt
      if D.hold then D.hold(i) end
      pd.check = pd.check - dt
      if pd.check <= 0 then
        pd.check = 0.5
        local cp = cop.Car.Instance:GetMatrix():GetRow(3)
        if flat(cp, pd.at) > 15 then
          pending[i] = nil
          stats.freed = stats.freed + 1
          log("copunstick: called-off cop #%d got out by itself (%.0f m)", i, flat(cp, pd.at))
          if D.rejoin then D.rejoin(i, cop, true) end
        elseif not inView(cp) then
          local ok, why = place(i, cop, here)
          if ok then
            pending[i] = nil
            stats.movedLater = stats.movedLater + 1
            if D.forget then D.forget(i) end
            if D.rejoin then D.rejoin(i, cop, pd.keepCool or not wanted) end
          else
            pd.why = why
          end
        end
      end
    end
  end
end

-- copsight dropped cop `c` from the chase as wedged (its re-send didn't free
-- it): it would sit there and, once its cool-down ran out, be the nearest
-- cop again. Moved like a released one, once out of view.
function U.dropped(c)
  if not on() or pending[c.i] then return end
  local cp = c.cop.Car.Instance:GetMatrix():GetRow(3)
  stats.dropped = (stats.dropped or 0) + 1
  watch[c.i] = nil
  pending[c.i] = { t = 0, check = 0, at = cp, keepCool = false }
  log("copunstick: cop #%d dropped by copsight (wedged) at (%.0f, %.0f, %.0f): moved once out of view", c.i, cp.x, cp.y, cp.z)
end

-- After the cops are steered (c.aim set): watch the chasing ones.
function U.update(dt, chasers, here)
  if not on() then return end
  local near = cfg.copUnstickNear or 16
  local movedR = cfg.copUnstickMoved or 8
  local offRoad = tonumber(cfg.copUnstickOffRoad)
  local seen = {}
  for _, c in ipairs(chasers) do
    local i = c.i
    seen[i] = true
    local cp = c.cop.Car.Instance:GetMatrix():GetRow(3)
    local trying = false
    if c.aim and not c.footClose and not c.cop.IsDamagedOut then
      trying = flat(cp, c.aim) > near
      -- (foot-chase-4) not a cop driving up to a ped standing just off the
      -- road (wanted.lua, copFootStandOff): it's meant to be off the road
      if not trying and offRoad and not c.standOff and copsight.roadDistance(cp) >= offRoad then trying = true end
      -- (copsight re-routed it to a road point and it hasn't got there: at
      -- the foot of the sf pool's grass slope, under path 388's end, a cop
      -- sat 19 m short of its road point up the slope)
      if not trying then
        local info = copsight.isActive() and copsight.copInfo(i) or nil
        if info and info.detour and not info.reached then trying = true end
      end
    end
    local w = watch[i]
    if not trying then
      watch[i] = nil
    elseif not w or flat(cp, w) > movedR then
      watch[i] = { x = cp.x, z = cp.z, t = 0 }
    else
      w.t = w.t + dt
      if w.t >= (cfg.copUnstickTime or 10) then
        watch[i] = nil
        stuck(c, cp, here, w)
      end
    end
  end
  for i in pairs(watch) do if not seen[i] then watch[i] = nil end end
end

-- tests: counters, the cops waiting to be moved, s each watched cop has stood
function U.stats() return stats end
function U.pending() return pending end
function U.watched(i) return watch[i] end

return U
