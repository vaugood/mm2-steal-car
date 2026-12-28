-- Modtown Madness 2: where you are in the city's geometry.
--
--   * the ground under a spot, and whether a spot is on the city's top
--     surface (respawn spots: London's AI map has pavements on Tube
--     platforms and in the void under the streets);
--   * deep water (drowning on foot).
--
-- Vertical probes are kept short (one long vertical PHYS:Collide can crash
-- the renderer in some rooms: docs/lua-api-notes.md, "Ped ground snap").

local W = {}

local cfg = nil
local log = function() end

local function v(x, y, z) return Vector3(x, y, z) end

function W.init(config, logFn)
  cfg = config
  log = logFn or log
end

-- Ground height under `p` (nil if none within reach): 4 m up to 20 m down.
function W.groundAt(p)
  local hit = PHYS:Collide(p + v(0, 4, 0), p - v(0, 20, 0))
  return hit and hit.Point.y or nil
end

-- Nothing solid from `height` m above `p` down to 1.5 m above it, in
-- probes of respawnProbeStep. False under a street, a bridge or a roof.
function W.openAbove(p, height)
  local step = cfg.respawnProbeStep or 20
  local top = p.y + height
  local bottom = p.y + 1.5
  while top > bottom do
    local low = math.max(bottom, top - step)
    if PHYS:Collide(v(p.x, top, p.z), v(p.x, low, p.z)) then return false end
    top = low
  end
  return true
end

-- A spot on the city's top surface: ground right under it, within
-- respawnGroundGap of the spot's own height, and open sky above.
function W.onTopSurface(p)
  local g = W.groundAt(p)
  if g == nil or math.abs(g - p.y) > (cfg.respawnGroundGap or 1.5) then return false end
  return W.openAbove(v(p.x, g, p.z), cfg.respawnOpenAbove or 40)
end

-------------------------------------------------------------------------------
-- getting out of a car
-------------------------------------------------------------------------------
-- (play-test 23) Where you appear when you get out of a car with matrix
-- `m`. It used to be always exitSideOffset to the car's left (its -X): a
-- car on its side against a building has its left pointing down, so the
-- ped went to the car's own spot, through the wall and 0.8 m under the
-- road, inside the block. Now each side is checked in turn: left, right,
-- then (a car on its side) the roof side and the underside, ahead, behind;
-- a side counts only when its direction is mostly level. A spot is taken
-- when a ray at exitCheckHeight above the road from the car's centre to
-- 0.4 m past it hits nothing (PHYS:Collide sees the city, not cars) and
-- the ground there is within exitMaxStep of the road under the car.
-- An upright car whose left is clear gives the old spot exactly.
-- (play-fixes-5) A spot must also be dry: see W.wetSpot. A car with no
-- road under it (its nose over a pier's edge) still gets the old spot if
-- that is dry; else the sides are tried from the car's own height. No dry
-- spot at all: nil (main.lua's exitCar refuses to get out).
-- Returns the spot (or nil), which side, and the sides refused (text).
-- toward: a point (a garage's pavement): the door on that side is tried first
function W.exitSpot(m, toward)
  local c = m:GetRow(3)
  local x, up, z = m:GetRow(0), m:GetRow(1), m:GetRow(2)
  local side = cfg.exitSideOffset or 2.2
  local old = c - x * side
  if cfg.exitSafeSpot == false then return old, "left (unchecked)", "" end
  local function level(a, s)
    local dx, dz = a.x * s, a.z * s
    local l = math.sqrt(dx * dx + dz * dz)
    if l < 0.5 then return nil end
    return v(dx / l, 0, dz / l)
  end
  local fw, ax = level(z, -1), level(x, 1)
  -- around a spot: out from the car, along it (the exit shot's step
  -- ahead) and across it (the ped may step any way)
  local function around(d)
    return { d, fw, fw and v(-fw.x, 0, -fw.z) or nil, ax, ax and v(-ax.x, 0, -ax.z) or nil }
  end
  local tried = {}
  local road
  local under = PHYS:Collide(c + v(0, 1.0, 0), c - v(0, 4, 0))
  if under then
    road = under.Point.y
  else
    local g = PHYS:Collide(old + v(0, 1.0, 0), old - v(0, 3, 0))
    local wet = W.wetSpot(g and v(old.x, g.Point.y + 0.05, old.z) or old, around(level(x, -1)), c)
    if not wet then return old, "left (no road under the car)", "" end
    tried[#tried + 1] = "no road under the car, left: " .. wet
    road = c.y - (cfg.exitNoRoadDrop or 0.5)
  end
  local ends = cfg.exitEndOffset or 3.2
  local cands = {
    { "left", level(x, -1), side }, { "right", level(x, 1), side },
    { "roof side", level(up, 1), side }, { "underside", level(up, -1), side },
    { "ahead", level(z, -1), ends }, { "behind", level(z, 1), ends },
  }
  if toward and (toward.x - c.x) * x.x + (toward.z - c.z) * x.z > 0 then cands[1], cands[2] = cands[2], cands[1] end
  local h = cfg.exitCheckHeight or 0.8
  for _, k in ipairs(cands) do
    local name, d, dist = k[1], k[2], k[3]
    if d then
      local why = nil
      -- (cam-polish) No road under the car: the side's ray started at the
      -- car's height less exitNoRoadDrop, and a car sitting a little under
      -- a ledge (slid off the sf pier's lip, its top ~0.3 m over the car's
      -- centre) hit the ledge's edge: "wall at 3.2 m", every side refused.
      -- Now the ground at the spot, when it is over that height and no
      -- higher than the car's centre + exitLedgeRise (a short ray down from
      -- there), is where the ray starts (exitCheckHeight over it). A wall
      -- still meets that ray (it stands higher); a ledge higher than that
      -- is a wall as before. With a road under the car: as before.
      local base = road
      if not under and cfg.exitLedge ~= false then
        local q = v(c.x + d.x * dist, 0, c.z + d.z * dist)
        local top = c.y + (cfg.exitLedgeRise or 0.6)
        local lg = PHYS:Collide(v(q.x, top, q.z), v(q.x, road, q.z))
        if lg and lg.Normal and lg.Normal.y > 0.7 and lg.Point.y > road then base = lg.Point.y end
      end
      local from = v(c.x, base + h, c.z)
      local wall = PHYS:Collide(from, from + d * (dist + 0.4))
      if wall then
        local w = wall.Point
        why = string.format("wall at %.1f m", math.sqrt((w.x - c.x) ^ 2 + (w.z - c.z) ^ 2))
      else
        local p = v(c.x + d.x * dist, base, c.z + d.z * dist)
        local g = PHYS:Collide(p + v(0, h, 0), p - v(0, 3, 0))
        if not g then why = "no ground"
        elseif math.abs(g.Point.y - road) > (cfg.exitMaxStep or 1.0) then
          why = string.format("ground %+.1f m", g.Point.y - road)
        else
          local spot = v(p.x, g.Point.y + 0.05, p.z)
          why = W.wetSpot(spot, around(d), c)
          if not why then
            if name == "left" and up.y >= 0.7 and under then return old, name, table.concat(tried, "; ") end
            return spot, name, table.concat(tried, "; ")
          end
        end
      end
      tried[#tried + 1] = name .. ": " .. why
    end
  end
  -- (play-fixes-5) nothing clear: the old spot as before, unless it's in the water
  local wet = W.wetSpot(old, around(level(x, -1)), c)
  if wet then return nil, "none dry", table.concat(tried, "; ") end
  return old, "left (none clear)", table.concat(tried, "; ")
end

-- (play-fixes-5) The water level of the room at `p` (nil: not a water
-- room). Its own lookup with no room hint: the hints below belong to the
-- ped and the car.
local function roomWater(p)
  local ok, lvl = pcall(function()
    local room = Level:FindRoomId(p, -1)
    if not room or room <= 0 then return nil end
    local info = Level:GetRoomInfo(room)
    if info == nil or (info.Flags & 4) == 0 then return nil end
    return Level:GetWaterLevel(room)
  end)
  return ok and lvl or nil
end

-- (play-fixes-5, play-test 25) Is a getting-out spot `p` (the feet) wet?
-- The sf pier's lip is 0.05-0.1 m under the bay's level (-1.9) and the
-- ped drowns there ("DROWNED": main.lua drowns you after drownTime with
-- the feet under a HasWater room's level, W.updateWater, the same test
-- the game uses for a car). The room under a spot right at the edge can
-- be the pier's (not flagged) while the bay's is a step further on, so
-- the highest water level of the rooms at `p`, exitWaterProbe m round it
-- along `dirs` (out from the car, along it and across it: the ped may step
-- any way) and at `extra` (the car) counts for all of them; the ground
-- at each point (a short ray) must be exitWaterMargin over it. Returns why
-- not (text) or nil when dry. exitDry false: never wet (the old way).
function W.wetSpot(p, dirs, extra)
  if cfg.exitDry == false then return nil end
  local r = cfg.exitWaterProbe or 0.6
  local pts = { p }
  for _, d in pairs(dirs or {}) do pts[#pts + 1] = v(p.x + d.x * r, p.y, p.z + d.z * r) end
  local lvl = nil
  local function look(q) local l = roomWater(q); if l and (lvl == nil or l > lvl) then lvl = l end end
  for _, q in ipairs(pts) do look(q) end
  if extra then look(extra) end
  if lvl == nil then return nil end
  local margin = cfg.exitWaterMargin or 0.3
  for i, q in ipairs(pts) do
    local g = PHYS:Collide(q + v(0, 1.5, 0), q - v(0, 3, 0))
    if not g then return string.format("no ground by the water (level %.2f)", lvl) end
    if g.Point.y < lvl + margin then
      return string.format("water (ground %.2f%s, water level %.2f)", g.Point.y, i > 1 and string.format(" %.1f m off", r) or "", lvl)
    end
  end
  return nil
end

-------------------------------------------------------------------------------
-- deep water
-------------------------------------------------------------------------------
-- The ped's ground snap stands it on the sea bed (sf bay: a flat floor at
-- y -2 under the water), so you could walk out across the bay and lose any
-- wanted level. The game resets a car that ends up below the water level
-- of a room flagged HasWater (mmSingleRoam::EscapeDeepWater: a splash,
-- then back on the road); on foot that's drowning (main.lua: WASTED, the
-- normal wasted respawn). Room and water level from the level itself:
-- Level:FindRoomId, GetRoomInfo(room).Flags & 4 (HasWater),
-- Level:GetWaterLevel(room).
local water = nil
local function newWater()
  return { room = nil, level = nil, depth = nil, inFor = 0, drowned = 0, checkIn = 0 }
end
water = newWater()

function W.reset() water = newWater() end
function W.waterStats() return water end

-- Water depth over the feet at `p` (nil: not in a water room).
function W.waterDepth(p)
  local ok, depth = pcall(function()
    local room = Level:FindRoomId(p, water.room or -1)
    water.room = (room and room > 0) and room or nil
    if not water.room then return nil end
    local info = Level:GetRoomInfo(room)
    if info == nil or (info.Flags & 4) == 0 then water.level = nil; return nil end
    water.level = Level:GetWaterLevel(room)
    return water.level - p.y
  end)
  water.depth = ok and depth or nil
  return water.depth
end

-- Each frame on foot. True once you've been in water deeper than
-- drownDepth for drownTime: drowned. `paused` (in the air, respawning)
-- resets the timer.
function W.updateWater(dt, pos, paused)
  if not cfg.drown or paused or pos == nil then water.inFor = 0; return false end
  if water.inFor == 0 then  -- dry: look every 0.2 s; in the water: every frame
    water.checkIn = water.checkIn - dt
    if water.checkIn > 0 then return false end
    water.checkIn = 0.2
  end
  local depth = W.waterDepth(pos)
  if not (depth and depth > cfg.drownDepth) then water.inFor = 0; return false end
  water.inFor = water.inFor + dt
  if water.inFor < cfg.drownTime then return false end
  water.inFor = 0
  water.drowned = water.drowned + 1
  log("DROWNED at %.1f, %.1f, %.1f (water level %.2f, %.2f m deep)", pos.x, pos.y, pos.z, water.level or -1, depth)
  return true
end

-------------------------------------------------------------------------------
-- a car in deep water
-------------------------------------------------------------------------------
-- In a car the game handles the water itself: "Sleep with the fishes!",
-- then (mmSingleRoam::HitWaterHandler -> EscapeDeepWater, mm2hook) the
-- player's mmPlayer::Reset puts the car back at vehCarSim.ResetPosition /
-- ResetRotation (vehCarSim::Reset 0x4CBA70: the matrix made from a turn
-- about Y by ResetRotation, at ResetPosition). The game sets that spot
-- once, where Cruise starts you; Player:ReInit (stealing, buying, the
-- busted / wasted respawn) sets it to the world origin, so after any
-- rebuild the water put you on a gravel lot at (0, 0.1, 0.15) among the
-- traffic cars parked there (play-test 2026-12-10; water_reset).
-- main.lua now leaves the spot where it puts a rebuilt car; here, as soon
-- as the car is under a water room's level, the spot becomes the kerb of
-- the road nearest to where it went in (`findSpot`: main.lua's
-- sidewalkSpot). The game's message also moves the HUD's two message
-- lines up to mid-screen (mmHUD +0xA20, the `position` of SetMessage;
-- mmHUD::Update 0x42DBC0), and the mod's own lines (the stars, the job
-- line) only ever set line 2, so they stayed there: after the reset
-- `hudFix` puts the lines back at the bottom.
local carWater = nil
function W.resetCar()
  carWater = { checkIn = 0, dry = nil, wet = false, wetFor = 0, last = nil, hudIn = nil,
               stats = { entered = 0, spots = 0, resets = 0, origin = 0, hudFixed = 0, lastSpot = nil, lastReset = nil } }
end
W.resetCar()
function W.carWaterStats() return carWater.stats end

-- (play-fixes-6) the car is in the water (its origin under a water room's
-- level), or tipped over it: its origin over a water room and its up
-- vector's height under bustWaterTiltCos (hanging nose-down off the sf
-- pier's end). From the last water check (W.updateCar: every frame over a
-- water room).
function W.carOverWater(car)
  local cw = carWater
  if cw.wet then return true end
  if not cw.waterRoom then return false end
  -- (afloat: bobbing up, the origin is a little over the level)
  if cw.depth and cw.depth > -(cfg.bustWaterAbove or 1.0) then return true end
  local ok, up = pcall(function() return car:GetICS():GetMatrix():GetRow(1) end)
  return ok and up ~= nil and up.y < (cfg.bustWaterTiltCos or 0.94)
end

local function flat(a, b) local dx, dz = a.x - b.x, a.z - b.z; return math.sqrt(dx * dx + dz * dz) end

-- Water over the car's origin at `p` (nil: not a water room). Its own room
-- hint: the on-foot one above belongs to the ped.
local function carDepth(p)
  carWater.waterRoom = false
  local ok, depth = pcall(function()
    local room = Level:FindRoomId(p, carWater.room or -1)
    carWater.room = (room and room > 0) and room or nil
    if not carWater.room then return nil end
    local info = Level:GetRoomInfo(room)
    carWater.waterRoom = info ~= nil and (info.Flags & 4) ~= 0
    if not carWater.waterRoom then return nil end
    return Level:GetWaterLevel(room) - p.y
  end)
  if not ok then carWater.waterRoom = false end
  return ok and depth or nil
end

-- The reset spot: `pos`, facing `fwd` (flat). ResetRotation is the turn
-- about Y: 0 faces -Z (an identity matrix), so the angle is atan2(-x, -z).
function W.setResetSpot(car, pos, fwd)
  local sim = car.CarSim
  sim.ResetPosition = pos
  if fwd then sim.ResetRotation = math.atan(-fwd.x, -fwd.z) end
end

-- (play-fixes-5, play-test 25) The car's origin can dip under the level
-- for a moment without sinking (its nose over the sf pier's edge, rocking
-- on the lip, in the car or parked after you got out): the game shows its
-- message and moves the lines up, but there is no reset, so the fix above
-- never came and line 2 stayed mid-screen for good, on foot too. With
-- waterHudWatch every dip the mod sees (checked each frame while the car
-- is over a water room) puts the lines back waterHudMsgTime s later, once
-- the game's message is gone (its own timer: there is no way to read the
-- HUD's position from Lua), reset or not, in the car or on foot. A later
-- dip starts the wait again.
local function hudWatch() return cfg.waterHudWatch ~= false end

-- Seconds since the car last dipped under a water level (nil: none in the
-- last 20 s, or the game reset it since). The hook's EscapeDeepWater,
-- ~4.9 s after a dip that ended dry, puts the car's camera back with
-- CamView:SetCam even while you're on foot (waterCamKeep, main.lua).
function W.sinceDip()
  local t = carWater.wetFor
  if t and t > 0 then return t end
  return nil
end

-- Each frame in a car (with waterHudWatch on foot too: the car you left).
-- `hooks`: findSpot(p) -> { kerb, fwd } or nil, hudFix() puts the HUD's
-- lines back at the bottom.
function W.updateCar(dt, car, hooks)
  local cw = carWater
  local p = car:GetICS():GetPosition()
  -- the game's reset: a jump after the water
  -- (play-fixes-7, play-test 29) or a shorter jump onto the reset spot set
  -- below: the kerb can be nearer than waterResetJump (sf Embarcadero, 26
  -- m: the reset went unseen and line 2 stayed mid-screen ~2-3 s, until
  -- the dip's own wait ran out)
  local jump = cw.last and flat(p, cw.last) or 0
  local atSpot = tonumber(cfg.waterResetAtSpot)
  local spot = cw.stats.lastSpot
  local toSpot = atSpot and spot and jump > (cfg.waterResetSpotJump or 5) and flat(p, spot) < atSpot
  if cw.last and cw.wetFor > 0 and (jump > (cfg.waterResetJump or 40) or toSpot) then
    if toSpot and jump <= (cfg.waterResetJump or 40) then cw.stats.nearResets = (cw.stats.nearResets or 0) + 1 end
    local s = cw.stats
    s.resets = s.resets + 1
    local atOrigin = math.sqrt(p.x * p.x + p.z * p.z) < 5
    if atOrigin then s.origin = s.origin + 1 end
    s.lastReset = { from = cw.last, to = v(p.x, p.y, p.z) }
    log("water: the game reset the car from %.1f, %.1f, %.1f to %.1f, %.1f, %.1f (%.0f m)%s", cw.last.x, cw.last.y, cw.last.z,
        p.x, p.y, p.z, flat(p, cw.last), atOrigin and ": the world origin" or "")
    cw.wet, cw.wetFor, cw.hudIn = false, 0, cfg.waterHudFixDelay or 1.0
  end
  cw.last = v(p.x, p.y, p.z)
  if cw.hudIn then
    cw.hudIn = cw.hudIn - dt
    if cw.hudIn <= 0 then
      cw.hudIn = nil
      cw.stats.hudFixed = cw.stats.hudFixed + 1
      if hooks.hudFix then pcall(hooks.hudFix) end
    end
  end
  if cw.wetFor > 0 then cw.wetFor = cw.wetFor + dt; if cw.wetFor > 20 then cw.wetFor = 0 end end
  cw.checkIn = cw.checkIn - dt
  if cw.checkIn > 0 then return end
  local depth = carDepth(p)
  cw.depth = depth
  -- (over a water room: every frame, a dip can be short)
  cw.checkIn = (cw.waterRoom and hudWatch()) and 0 or (cfg.waterCheckEvery or 0.25)
  if not (depth and depth > 0) then
    -- dry: where it went in from, if it does
    local up = car:GetICS():GetMatrix():GetRow(1)
    if up.y > 0.8 then cw.dry = v(p.x, p.y, p.z) end
    cw.wet = false
    return
  end
  if cw.wet then return end
  cw.wet, cw.wetFor = true, dt
  local s = cw.stats
  s.entered = s.entered + 1
  local from = cw.dry or p
  log("water: the car is %.2f m under at %.1f, %.1f, %.1f (went in from %.1f, %.1f)", depth, p.x, p.y, p.z, from.x, from.z)
  if hudWatch() then
    -- the lines back once the game's message is gone, reset or not
    cw.hudIn = cfg.waterHudMsgTime or 4.0
    s.hudTimed = (s.hudTimed or 0) + 1
  end
  if not cfg.waterResetToRoad or not hooks.findSpot then return end
  local ok, spot = pcall(hooks.findSpot, from)
  if not ok or not spot then log("water: no kerb found near %.0f, %.0f: the reset spot stays", from.x, from.z); return end
  local kerb = spot.kerb
  local g = W.groundAt(kerb)
  kerb = v(kerb.x, (g or kerb.y) + 0.6, kerb.z)
  -- along the road, the way that leads away from the water
  local fwd = spot.fwd
  local away = v(kerb.x - p.x, 0, kerb.z - p.z)
  if fwd.x * away.x + fwd.z * away.z < 0 then fwd = v(-fwd.x, 0, -fwd.z) end
  W.setResetSpot(car, kerb, fwd)
  s.spots = s.spots + 1
  s.lastSpot, s.lastFwd, s.lastFrom = kerb, fwd, from
  log("water: reset spot set to the kerb at %.1f, %.1f, %.1f (%.0f m from where the car went in)", kerb.x, kerb.y, kerb.z, flat(kerb, from))
end

return W
