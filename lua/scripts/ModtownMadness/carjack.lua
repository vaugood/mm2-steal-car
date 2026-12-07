-- Modtown Madness 2: the driver of a carjacked car
--
-- When you take a traffic car on foot (main.lua, "carjack"), its driver
-- gets out: a stock pedestrian (pedScriptedPed, a random model and outfit)
-- appears at the driver's door, stands there shocked for a moment, either
-- falls (the stock dive, moved by us: animations play in place) or not,
-- then runs off away from the car and you, and walks on. Once it's far from
-- you it is put away (scripted peds can't be removed, so they're pooled).
--
-- Ground: the peds' own (hook) snap stays off, as for the player's ped: it
-- probes with an unbounded radius and crashes the game in some rooms
-- (docs/lua-api-notes.md, "Ped ground snap"). Feet go on the ground with a
-- short PHYS:Collide here (groundSnapAbove / groundSnapBelow).
--
-- The officer of a police car you steal (main.lua, "stealing police cars")
-- gets out the same way; with copStealOfficer = "stay" it doesn't run: it
-- backs off a few metres and stands, turned to face you (eject's opts).
--
-- Tunables: carjackDriver* (and copStealOfficer*) in config.lua.

local C = {}

local cfg, log = nil, function() end
local pool = {}       -- { p = pedScriptedPed, name = ..., busy = bool }
local drivers = {}    -- active drivers, oldest first
local keepAlive = {}  -- peds are never released (their level instance stays)
local stats = { spawned = 0, falls = 0, hidden = 0, recycled = 0, blocked = 0 }
local hiddenSpot = Vector3(9000, -200, 9000)

-- the stock dive (anim/pedmodel_*.csv, 30 fps): WALK_xDIVE 24 frames +
-- xDIVE_GROUNDx 10 move the body, GROUND_STANDx 44 gets up (as main.lua)
local DIVE_MOVE_TIME = 34 / 30
local DIVE_TOTAL_TIME = (24 + 10 + 44) / 30

local function v(x, y, z) return Vector3(x, y, z) end

local function flatUnit(a)
  local len = math.sqrt(a.x * a.x + a.z * a.z)
  if len < 1e-6 then return v(0, 0, 1) end
  return v(a.x / len, 0, a.z / len)
end

local function rotate(d, a)  -- about y
  local c, s = math.cos(a), math.sin(a)
  return v(d.x * c + d.z * s, 0, -d.x * s + d.z * c)
end

local function prop(p, name)
  local ok, val = pcall(function() return p[name] end)
  if ok then return val end
  return nil
end

-- body facing `dir` (peds face -Z, like cars)
local function faceMatrix(pos, dir)
  local back = v(-dir.x, 0, -dir.z)
  local side = v(back.z, 0, -back.x)  -- up x back
  return Matrix34(side.x, side.y, side.z, 0, 1, 0, back.x, back.y, back.z, pos.x, pos.y, pos.z)
end

local function ownSnap(p) return cfg.ownGroundSnap and prop(p, "SnapToGround") ~= nil end

-- feet at `pos`, on the ground below it (keeps the height where there's none)
local function place(p, pos)
  if not ownSnap(p) then p:SetPosition(pos) return end
  local hit = PHYS:Collide(pos + v(0, cfg.groundSnapAbove, 0), pos - v(0, cfg.groundSnapBelow, 0))
  local y = hit and hit.Point.y or pos.y
  p:SetPosition(v(pos.x, y, pos.z))
end

local function wallAhead(pos, dir, dist)
  local o = pos + v(0, cfg.wallCheckHeight, 0)
  return PHYS:Collide(o, o + dir * dist) ~= nil
end

-------------------------------------------------------------------------------
-- the ped pool
-------------------------------------------------------------------------------
local function hide(d)
  d.entry.p:Stop()
  d.entry.p:SetPosition(hiddenSpot)
  d.entry.busy = false
  stats.hidden = stats.hidden + 1
end

local function takePed()
  local city = AIMAP.CityData
  local name = city:GetGoodWeatherPedName(math.random(0, city.NumPedTypes - 1))
  local entry = nil
  for _, e in ipairs(pool) do
    if not e.busy and e.name == name then entry = e break end
  end
  if entry == nil and #pool < cfg.carjackDriverPool then
    local p = pedScriptedPed()
    p:Init(name)
    -- a new ped starts with the hook's snap on: off before it's ever placed
    if ownSnap(p) then p.SnapToGround = false end
    entry = { p = p, name = name }
    table.insert(pool, entry)
    table.insert(keepAlive, p)
  end
  if entry == nil then
    -- none free of that model: any free one, else the oldest driver's
    for _, e in ipairs(pool) do
      if not e.busy then entry = e break end
    end
    if entry == nil and #drivers > 0 then
      local old = table.remove(drivers, 1)
      hide(old)
      stats.recycled = stats.recycled + 1
      entry = old.entry
    end
  end
  if entry == nil then return nil end
  entry.busy = true
  local count = prop(entry.p, "VariantCount")
  if count and count > 1 then entry.p.Variant = math.random(0, count - 1) end
  return entry
end

-------------------------------------------------------------------------------
-- drivers
-------------------------------------------------------------------------------

-- Where the driver's door is for a car at matrix `m` (cars face -Z, row 0
-- is the car's right), `half` its half width; side -1 = left.
function C.doorSpot(m, half, side)
  local right = flatUnit(m:GetRow(0))
  local fwd = flatUnit(m:GetRow(2)) * -1.0
  return m:GetRow(3) + right * (side * (half + cfg.carjackDoorGap)) + fwd * cfg.carjackDoorForward, right * side
end

-- The driver of the car at matrix `m` gets out at its door. `half`: the
-- car's half width, `side`: -1 left / 1 right, `playerPos`: where you are.
-- `fall`: true / false, or nil for the configured chance. `opts` (optional):
--   stay    after the shock it backs off `backOff` m from the car and then
--           stands, turned to face you (a police officer whose car you took)
--   life    s before it's put away (default carjackDriverLife)
--   officer marks it (tests)
-- Returns the driver record (or nil if no ped could be had).
function C.eject(m, half, side, playerPos, fall, opts)
  opts = opts or {}
  local entry = takePed()
  if entry == nil then return nil end
  local door, out = C.doorSpot(m, half, side)
  -- you're standing in the doorway: it gets out a little further forward
  if playerPos and math.sqrt((door.x - playerPos.x) ^ 2 + (door.z - playerPos.z) ^ 2) < cfg.carjackDoorClear then
    door = door + flatUnit(m:GetRow(2)) * -cfg.carjackDoorClear  -- (row 2 points backwards)
  end
  if fall == nil then fall = math.random() < cfg.carjackDriverFallChance end
  -- away from the car (its door side), and away from you
  local away = out
  if playerPos then
    local fromYou = flatUnit(door - playerPos)
    away = flatUnit(out + fromYou * cfg.carjackFleeFromPlayer)
  end
  local p = entry.p
  local faceYou = playerPos and flatUnit(playerPos - door) or out * -1.0
  p:Stop()
  p:SetMatrix(faceMatrix(door, faceYou))
  place(p, door)
  p:PlayAnimation("STAND_ANTIC", false)  -- chains into ANTIC: shocked, hands up
  p:Update()
  local d = { entry = entry, door = door, carPos = m:GetRow(3), away = away, fall = fall, phase = "shock", t = 0,
              life = 0, pos = p:GetMatrix():GetRow(3), ran = 0, walked = 0, model = entry.name,
              variant = prop(p, "Variant"), stay = opts.stay, backOff = opts.backOff or 4.0,
              maxLife = opts.life or cfg.carjackDriverLife, officer = opts.officer }
  table.insert(drivers, d)
  stats.spawned = stats.spawned + 1
  log("carjack: %s '%s' (outfit %s) out at %.1f, %.1f, %.1f (%s)", opts.officer and "officer" or "driver", entry.name,
      tostring(d.variant), door.x, door.y, door.z, opts.stay and "stays" or (fall and "falls" or "runs"))
  return d
end

-- a free direction near `dir` (no wall within `dist`), or nil
local function freeDir(pos, dir, dist)
  for _, a in ipairs({ 0, 0.6, -0.6, 1.2, -1.2, 1.9, -1.9 }) do
    local d = rotate(dir, a)
    if not wallAhead(pos, d, dist) then return d end
  end
  return nil
end

local function startFall(d)
  local p = d.entry.p
  local dist = cfg.carjackFallDistance
  local o = d.pos + v(0, cfg.wallCheckHeight, 0)
  local hit = PHYS:Collide(o, o + d.away * (dist + 0.5))
  if hit then dist = math.max(0, hit.NormalizedDistance * (dist + 0.5) - 0.5) end
  -- body side-on, the fall going to its left (LDIVE)
  local bodyFwd = v(-d.away.z, 0, d.away.x)
  p:Stop()
  p:SetMatrix(faceMatrix(d.pos, bodyFwd))
  place(p, d.pos)
  p:PlayAnimation("WALK_LDIVE", false)  -- chains into lying down and getting up
  d.phase, d.t, d.from, d.dist = "fall", 0, d.pos, dist
  stats.falls = stats.falls + 1
end

local function startMoving(d, phase)
  d.phase, d.t = phase, 0
end

-- one frame for a driver; false once it's put away
local function updateDriver(d, dt, playerPos)
  local p = d.entry.p
  d.t, d.life = d.t + dt, d.life + dt
  if d.phase == "shock" then
    if d.t >= cfg.carjackDriverShock then
      if d.stay then startMoving(d, "backoff")
      elseif d.fall then startFall(d) else startMoving(d, "run") end
    end
    p:Update()
  elseif d.phase == "backoff" then
    -- (an officer) a few steps back from the car, then it stands and watches
    local dir = freeDir(d.pos, d.away, cfg.wallCheckDistance)
    if dir == nil or d.walked >= d.backOff or d.t > 6 then
      p:Stop()
      d.phase, d.t = "watch", 0
      d.faced = nil
    else
      d.away = dir
      p:TravelTo(d.pos + dir * 2.0, false)
      p:Update()
      local m = p:GetMatrix():GetRow(3)
      place(p, m)
      d.walked = d.walked + math.sqrt((m.x - d.pos.x) ^ 2 + (m.z - d.pos.z) ^ 2)
    end
  elseif d.phase == "watch" then
    -- turned to face you (re-turned when you've moved round it)
    if playerPos then
      local to = flatUnit(playerPos - d.pos)
      if d.faced == nil or (to.x * d.faced.x + to.z * d.faced.z) < 0.94 then
        p:SetMatrix(faceMatrix(d.pos, to))
        place(p, d.pos)
        d.faced = to
      end
    end
    p:Update()
  elseif d.phase == "fall" then
    local k = math.min(1, d.t / DIVE_MOVE_TIME)
    local eased = 1 - (1 - k) * (1 - k)
    place(p, d.from + d.away * (d.dist * eased))
    p:Update()
    if d.t >= DIVE_TOTAL_TIME then p:Stop(); startMoving(d, "run") end
  elseif d.phase == "run" or d.phase == "walk" then
    local dir = freeDir(d.pos, d.away, cfg.wallCheckDistance)
    if dir == nil then
      -- boxed in: stand (and turn round a little later)
      if d.phase ~= "stuck" then stats.blocked = stats.blocked + 1 end
      p:Stop()
      d.phase, d.t = "stuck", 0
    else
      d.away = dir
      local run = d.phase == "run"
      p:TravelTo(d.pos + dir * 2.0, run)
      p:Update()
      local m = p:GetMatrix():GetRow(3)
      place(p, m)
      local step = math.sqrt((m.x - d.pos.x) ^ 2 + (m.z - d.pos.z) ^ 2)
      if run then d.ran = d.ran + step else d.walked = d.walked + step end
      if run and d.ran >= cfg.carjackFleeRun then d.phase = "walk" end
      if not run and d.walked >= cfg.carjackFleeWalk then p:Stop(); d.phase = "stand" end
    end
  elseif d.phase == "stuck" then
    p:Update()
    if d.t > 1.0 then d.away = d.away * -1.0; startMoving(d, "walk") end
  else -- stand
    p:Update()
  end
  d.pos = p:GetMatrix():GetRow(3)
  -- far from you (or old): put away
  local far = playerPos and math.sqrt((d.pos.x - playerPos.x) ^ 2 + (d.pos.z - playerPos.z) ^ 2) > cfg.carjackDriverForget
  if far or d.life > (d.maxLife or cfg.carjackDriverLife) then
    hide(d)
    return false
  end
  return true
end

-------------------------------------------------------------------------------
-- module
-------------------------------------------------------------------------------
function C.init(config, logFn)
  cfg, log = config, logFn or log
end

-- new level: the old peds went with it (kept alive, unused)
function C.reset()
  pool, drivers = {}, {}
end

function C.update(dt, playerPos)
  if #drivers == 0 then return end
  local keep = {}
  for _, d in ipairs(drivers) do
    local ok, alive = pcall(updateDriver, d, dt, playerPos)
    if not ok then
      log("carjack driver error: %s", tostring(alive))
      pcall(hide, d)
    elseif alive then
      keep[#keep + 1] = d
    end
  end
  drivers = keep
end

-- tests: the active drivers { pos, door, carPos, phase, fall, life, model, variant }
function C.drivers() return drivers end
function C.stats() return stats end

return C
