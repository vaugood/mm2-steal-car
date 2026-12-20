-- Modtown Madness 2: traffic reacting to the player on foot.
--
-- Traffic cars brake for a pedestrian player standing in their lane, wait,
-- honk, and drive on when the way is clear; cars behind queue up.
--
-- How (see docs/lua-api-notes.md, "Traffic reactions"): Lua can't brake a
-- traffic car. Its AI moves it along a rail every frame and Lua has no
-- speed control. But aiVehicle:GetMatrix() returns a live reference to the
-- matrix the game draws and collides it with, and Lua's onUpdate runs after
-- the AI has written it. So for a car that should yield we record the
-- positions its AI drives through (its path) and show it at a point that
-- lags behind along that path: slowing, stopping, then driving on as its AI
-- drove (a little faster) until it's back where its AI is, or far enough
-- from the player that jumping to its AI isn't seen.
-- Progressive: the AI itself never slows, so other traffic doesn't queue
-- behind it on its own (we hold those back too).
--
-- With the modtown hook (aiVehicleSpline:SetSpeedCap, PlayAvoidanceHorn)
-- and cfg.yieldUseHook, none of that is needed: we cap the AI's own speed
-- (it brakes on its rail, cars behind queue by themselves) and honk with
-- the car's real horn. The lag replay stays as the fallback for the stock
-- hook.

local R = {}

local cfg = nil
local log = function() end

-- AIMAP index -> {
--   hist = { {s = distance along path, m = Matrix34}, ... }, first = index,
--   s = distance shown, v = speed shown (m/s), lastTrue = Vector3,
--   blockedFor = s stopped for the player, honkIn = s until next honk,
--   byPed = bool (the player is what it's waiting for) }
local tracked = {}
local stats = { started = 0, released = 0, far = 0, dropped = 0, honks = 0, maxLag = 0, roomMoves = 0 }
local playerPed = nil -- the on-foot player's position (nil while driving)
local lastClock = nil
local attached = false -- our node is in this game (see R.attach)
-- hook mode: AIMAP index -> { cap = m/s, blockedFor = s, honkIn = s }
local capped = {}
local hookMode = nil -- nil: not checked yet

local function hasMember(obj, name)
  local ok, v = pcall(function() return obj[name] end)
  return ok and v ~= nil
end

local function v3(x, y, z) return Vector3(x, y, z) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

local function copyMatrix(m)
  return Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12,
                  m.m20, m.m21, m.m22, m.m30, m.m31, m.m32)
end

function R.init(config, logFn)
  cfg = config
  log = logFn or log
end

function R.reset()
  tracked = {}
  capped, hookMode = {}, nil
  playerPed, lastClock, attached = nil, nil, false
  stats = { started = 0, released = 0, far = 0, dropped = 0, honks = 0, maxLag = 0, roomMoves = 0 }
end

-------------------------------------------------------------------------------
-- the path a tracked car's AI has driven, and where along it we show the car
-------------------------------------------------------------------------------
local function pushHistory(e, m, speed)
  local p = m:GetRow(3)
  local last = e.hist[#e.hist]
  local s = last.s + p:Dist(last.m:GetRow(3))
  if s - last.s > 0.01 then table.insert(e.hist, { s = s, m = copyMatrix(m), v = speed }) end
end

-- the AI's speed when it drove through distance s
local function speedAt(e, s)
  local h = e.hist
  local i = e.first
  while i < #h and h[i + 1].s <= s do i = i + 1 end
  return h[math.min(i + 1, #h)].v
end

local function trueDistance(e) return e.hist[#e.hist].s end

-- Matrix at distance s along the recorded path (position interpolated,
-- orientation of the nearer sample).
local function matrixAt(e, s)
  local h = e.hist
  local i = e.first
  while i < #h and h[i + 1].s <= s do i = i + 1 end
  e.first = i
  local a, b = h[i], h[math.min(i + 1, #h)]
  local k = (b.s > a.s) and math.min(1, math.max(0, (s - a.s) / (b.s - a.s))) or 0
  local near = (k < 0.5) and a.m or b.m
  local pa, pb = a.m:GetRow(3), b.m:GetRow(3)
  return Matrix34(near.m00, near.m01, near.m02, near.m10, near.m11, near.m12,
                  near.m20, near.m21, near.m22,
                  pa.x + (pb.x - pa.x) * k, pa.y + (pb.y - pa.y) * k, pa.z + (pb.z - pa.z) * k)
end

-- forget path samples we've driven past (keep one behind)
local function trimHistory(e)
  if e.first > 64 then
    local h = {}
    for j = e.first, #e.hist do h[#h + 1] = e.hist[j] end
    e.hist, e.first = h, 1
  end
end

-------------------------------------------------------------------------------
-- what's in front of a car
-------------------------------------------------------------------------------
-- Highest speed at which a car can still stop `gap` metres short of
-- something: v^2 = 2 a d.
local function speedCap(gap)
  return math.sqrt(2 * cfg.yieldDecel * math.max(0, gap))
end

-- Free road (m) ahead of a car shown at matrix m to the nearest obstacle
-- in its lane, and whether that obstacle is the player. Obstacles: the
-- player's pedestrian and the cars we're holding back.
local function gapAhead(index, m, front, halfWidth, pedPos)
  local pos = m:GetRow(3)
  local fwd = m:GetRow(2) * -1.0  -- cars face -Z
  local side = m:GetRow(0)
  local up = m:GetRow(1)
  local best, byPed = math.huge, false
  -- side: its half-width across our lane; depth: how far it reaches back
  -- towards us
  local function consider(p, sideR, depth, isPed)
    local d = p - pos
    -- height in the car's own frame, so hills don't hide you
    if math.abs(dot(d, up)) > 4 then return end
    local lz = dot(d, fwd)
    if lz <= 0 or lz > cfg.yieldLookAhead then return end
    if math.abs(dot(d, side)) > halfWidth + sideR then return end
    local gap = lz - front - depth - (isPed and cfg.yieldStopGap or cfg.yieldQueueGap)
    if gap < best then best, byPed = gap, isPed end
  end
  if pedPos then consider(pedPos, cfg.yieldPedRadius, cfg.yieldPedRadius, true) end
  for j, e in pairs(tracked) do
    if j ~= index and e.shown then consider(e.shown:GetRow(3), e.halfWidth * 0.5, e.back, false) end
  end
  return best, byPed
end

-------------------------------------------------------------------------------
-- horn
-------------------------------------------------------------------------------
-- Silent for now: a traffic car's own horn (aiVehicleSpline::PlayHorn)
-- isn't bound, and loading the ambient horn wave through AudSoundBase froze
-- the game (horn_probe). The moment is logged and counted, ready for a
-- sound once one can be played safely.
-- With the modtown hook the car's own horn plays (the game's avoidance
-- horn; it stays quiet if audio is off or the car has no sound slot).
-- PlayAvoidanceHorn returns false while the car's last horn is still
-- playing or it has no sound slot this moment; then it's tried again each
-- frame for up to yieldHonkRetry s (e.hornRetry). The modtown hook's
-- HornState (hook-yield) says when a horn really sounds: counted as
-- stats.hornHeard.
local function honk(i, dist, waited, amb, e)
  -- (play-test 22) not the car you're taking: it honked at you all through
  -- the carjack ("traffic #291 honks at the player"); R.ignore is main.lua's
  if R.ignore and cfg.yieldIgnoreJacked ~= false and R.ignore(i) then
    stats.ignored = (stats.ignored or 0) + 1
    return
  end
  stats.honks = stats.honks + 1
  stats.lastHonk = i
  local played = false
  if hookMode and amb then
    played = amb:PlayAvoidanceHorn()
    if played then stats.hornPlays = (stats.hornPlays or 0) + 1
    elseif e then e.hornRetry = cfg.yieldHonkRetry or 0 end
  end
  log("traffic #%d honks at the player (%.0f m, waited %.1f s, horn %s)", i, dist, waited, tostring(played))
end

local function hornTick(i, e, amb, dt)
  if e.hornRetry and e.hornRetry > 0 then
    e.hornRetry = e.hornRetry - dt
    if amb:PlayAvoidanceHorn() then
      e.hornRetry = nil
      stats.hornPlays = (stats.hornPlays or 0) + 1
      log("traffic #%d horn played on retry", i)
    end
  end
  local ok, hs = pcall(function() return amb.HornState end)
  if ok and hs ~= nil then
    if hs == 2 and e.lastHorn ~= 2 then stats.hornHeard = (stats.hornHeard or 0) + 1 end
    e.lastHorn = hs
  end
end

-------------------------------------------------------------------------------
-- hook mode: cap the AI's own speed
-------------------------------------------------------------------------------
local function releaseCapped(i, amb, why)
  if amb then amb:ClearSpeedCap() end
  capped[i] = nil
  if why == "clear" then stats.released = stats.released + 1 else stats.dropped = stats.dropped + 1 end
end

local function updateHook(dt, pedPos, playerPos)
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil then
      local e = capped[i]
      local active = amb.Instance.Flags ~= 0 and not amb.InAccident
      local m = amb:GetMatrix()
      local near = active and pedPos and playerPos and m:GetRow(3):Dist(playerPos) < cfg.yieldScanRadius
      local gap, byPed = math.huge, false
      if near then
        gap, byPed = gapAhead(i, m, amb.FrontBumperDistance, math.max(amb.LSideDistance, amb.RSideDistance), pedPos)
      end
      local want = speedCap(gap)
      if e then
        if not active then
          releaseCapped(i, amb, "dropped")
        elseif want > e.cap + 0.5 then
          -- nothing in the way any more: its AI pulls away by itself
          releaseCapped(i, amb, "clear")
        else
          -- brake along the planned curve, but no harder than yieldMaxDecel
          e.cap = math.max(want, e.cap - cfg.yieldMaxDecel * dt)
          amb:SetSpeedCap(e.cap)
          if byPed and amb.Speed < 0.5 then
            e.blockedFor = e.blockedFor + dt
            e.honkIn = e.honkIn - dt
            if e.honkIn <= 0 then
              e.honkIn = cfg.yieldHonkRepeat
              honk(i, playerPos and m:GetRow(3):Dist(playerPos) or 0, e.blockedFor, amb, e)
            end
          else
            e.blockedFor, e.honkIn = 0, cfg.yieldHonkDelay
          end
          hornTick(i, e, amb, dt)
        end
      elseif near and amb.Speed > 0.5 and want < amb.Speed then
        e = { cap = amb.Speed, blockedFor = 0, honkIn = cfg.yieldHonkDelay, front = amb.FrontBumperDistance }
        capped[i] = e
        stats.started = stats.started + 1
        e.cap = math.max(want, e.cap - cfg.yieldMaxDecel * dt)
        amb:SetSpeedCap(e.cap)
      end
    end
  end
end

-------------------------------------------------------------------------------
-- per-car update
-------------------------------------------------------------------------------
local function startTracking(i, amb, m)
  local e = {
    hist = { { s = 0, m = copyMatrix(m), v = amb.Speed } }, first = 1,
    s = 0, v = amb.Speed, lastTrue = m:GetRow(3),
    front = amb.FrontBumperDistance, back = amb.BackBumperDistance,
    halfWidth = math.max(amb.LSideDistance, amb.RSideDistance),
    blockedFor = 0, honkIn = cfg.yieldHonkDelay, byPed = false,
  }
  tracked[i] = e
  stats.started = stats.started + 1
  return e
end

-- The level draws an instance only with the room it's filed under, so a car
-- shown away from its AI must be filed under the room it's shown in (else
-- it vanishes: screenshots). The AI files it by its own position.
local function fileUnderRoom(amb, pos)
  local inst = amb.Instance
  local room = Level:FindRoomId(pos, inst.CurrentRoom)
  if room and room > 0 and room ~= inst.CurrentRoom then
    Level:MoveToRoom(inst, room)
    stats.roomMoves = stats.roomMoves + 1
  end
end

local function release(i, why)
  local amb = AIMAP:Vehicle(i)
  if amb and amb.Instance.Flags ~= 0 then fileUnderRoom(amb, amb:GetMatrix():GetRow(3)) end
  tracked[i] = nil
  if why == "caught up" then stats.released = stats.released + 1
  elseif why == "far" then stats.far = stats.far + 1
  else stats.dropped = stats.dropped + 1 end
end

-- One frame for a car we're holding back: m is the live matrix the AI just
-- wrote. Returns false once the car is let go.
local function updateTracked(i, e, amb, m, dt, pedPos, playerPos)
  local truePos = m:GetRow(3)
  -- A stopped AI doesn't rewrite its matrix, so we'd read back what we
  -- showed last frame: then its AI is still where we last saw it.
  local rewritten = not (e.shown and truePos:Dist(e.shown:GetRow(3)) < 1e-4)
  if rewritten then
    -- recycled or teleported by the game: let go
    if truePos:Dist(e.lastTrue) > cfg.yieldJump then release(i, "dropped") return false end
    e.lastTrue = truePos
    pushHistory(e, m, amb.Speed)
    trimHistory(e)
  end
  -- crashed, or hidden (stolen): let go
  if amb.InAccident or amb.Instance.Flags == 0 then
    release(i, "dropped")
    return false
  end

  local lag = trueDistance(e) - e.s
  if lag > stats.maxLag then stats.maxLag = lag end
  if lag > cfg.yieldMaxLag then release(i, "dropped") return false end

  local shownNow = matrixAt(e, e.s)
  local gap, byPed = gapAhead(i, shownNow, e.front, e.halfWidth, pedPos)
  -- drive on as its AI drove (its recorded speed at this point), a bit
  -- faster while it's behind, so it slowly catches up with its AI
  local want = speedAt(e, e.s)
  if lag > cfg.yieldReleaseLag then
    want = want * (1 + math.min(cfg.yieldCatchUpBoost, lag / cfg.yieldCatchUpDist)) + cfg.yieldCatchUpMin
  end
  local cap = speedCap(gap)
  local limited = cap < want
  if limited then want = cap end
  if want < e.v then
    e.v = math.max(want, e.v - cfg.yieldMaxDecel * dt)
  else
    e.v = math.min(want, e.v + cfg.yieldAccel * dt)
  end
  e.s = math.min(trueDistance(e), e.s + e.v * dt)

  -- waiting for the player: honk now and then
  e.byPed = limited and byPed
  if e.byPed and e.v < 0.5 then
    e.blockedFor = e.blockedFor + dt
    e.honkIn = e.honkIn - dt
    if e.honkIn <= 0 then
      e.honkIn = cfg.yieldHonkRepeat
      honk(i, playerPos and e.shown and e.shown:GetRow(3):Dist(playerPos) or 0, e.blockedFor, nil)
    end
  elseif not e.byPed then
    e.blockedFor, e.honkIn = 0, cfg.yieldHonkDelay
  end

  -- back where its AI is, with nothing in the way: let go
  if not limited and trueDistance(e) - e.s < cfg.yieldReleaseLag then
    release(i, "caught up")
    return false
  end
  e.shown = matrixAt(e, e.s)
  -- far from the player and driving on: let it jump to its AI (hardly seen)
  if not limited and playerPos and e.v > 1 and e.shown:GetRow(3):Dist(playerPos) > cfg.yieldLetGoDistance then
    release(i, "far")
    return false
  end
  m:Set(e.shown)
  fileUnderRoom(amb, e.shown:GetRow(3))
  return true
end

-- Every frame. pedPos: the on-foot player's position, or nil while driving
-- (cars already held back still queue and catch up).
local function update(dt, pedPos)
  if not cfg or not cfg.trafficYields then return end
  local playerPos = pedPos or (Player and Player.Car and Player.Car.Instance:GetMatrix():GetRow(3))
  if hookMode == nil and AIMAP.NumAmbientVehicles > 0 then
    local amb = AIMAP:Vehicle(0)
    if amb then
      hookMode = cfg.yieldUseHook and hasMember(amb, "SetSpeedCap") and hasMember(amb, "PlayAvoidanceHorn") or false
      log("traffic reactions: %s", hookMode and "hook speed cap + horn" or "lag replay")
    end
  end
  if hookMode then
    updateHook(dt, pedPos, playerPos)
    return
  end
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil then
      local e = tracked[i]
      local m = amb:GetMatrix()  -- live: writing it moves the car
      if e then
        updateTracked(i, e, amb, m, dt, pedPos, playerPos)
      elseif amb.Instance.Flags ~= 0 and not amb.InAccident and amb.Speed > 0.5
             and playerPos and m:GetRow(3):Dist(playerPos) < cfg.yieldScanRadius then
        local gap = gapAhead(i, m, amb.FrontBumperDistance,
                             math.max(amb.LSideDistance, amb.RSideDistance), pedPos)
        if speedCap(gap) < amb.Speed then
          updateTracked(i, startTracking(i, amb, m), amb, m, dt, pedPos, playerPos)
        end
      end
    end
  end
end

-- Timing matters. The mods' onUpdate runs from mm2hook's node, which joins
-- the game before the AI map does (at game pre-init), so the AI rewrites
-- the cars' matrices after it. So we add our own node to the game once the
-- AI is in it: its Update runs after the AI and before the frame is drawn.
-- There the live matrix is the AI's own (the true position we record) and
-- what we write stays until the next frame's AI update (traffic_yield
-- counts it), so the mod's hit checks see the car where it's drawn.
local node = nil

local function frame()
  local now = os.clock()
  local dt = lastClock and math.min(now - lastClock, 0.1) or (1 / 60)
  lastClock = now
  if dt <= 0 then return end
  update(dt, playerPed)
end

-- From the mod's onStateBegin: hook into this game's update.
function R.attach()
  if Game == nil then return false end
  if node == nil then
    node = luaNode("modtownReactions")  -- kept for good, like mm2hook's own node
    node.Update = function()
      local ok, err = pcall(frame)
      if not ok and not R.lastError then R.lastError = err; log("reactions error: %s", tostring(err)) end
    end
  end
  Game:AddChild(node)
  attached = true
  log("traffic reactions attached to the game")
  return true
end

-- From the mod's onUpdate: where the on-foot player is (nil while driving).
-- Also counts whether the held cars are still where we put them (nothing
-- rewrote them between our node and here, so that's what was drawn).
function R.setPlayer(pedPos)
  playerPed = pedPos
  if not attached then R.attach() end
  for i, e in pairs(tracked) do
    local amb = e.shown and AIMAP:Vehicle(i)
    if amb then
      if amb:GetMatrix():GetRow(3):Dist(e.shown:GetRow(3)) < 1e-3 then
        stats.keptShown = (stats.keptShown or 0) + 1
      else
        stats.overwritten = (stats.overwritten or 0) + 1
      end
    end
  end
end

-- (play-fixes-7, play-test 29) A traffic car that is in the world: shown
-- and driven. The game files the ambients it isn't running (its pool: the
-- cars far from you at the start, ~23 in sf) under room 0, as it does the
-- pedestrians on its free list: not drawn, not collided, frozen where they
-- were, with their last Speed (3-4 m/s) and Flags as usual (0x2D8). After
-- a bust put you beside one, it knocked the ped down "at 4 m/s" with
-- nothing there (pt29_ghost: 23 of 23 frozen cars in room 0, every moving
-- one in the room found at its spot). trafficGhostSkip false: every car
-- with Flags set counts, as before.
function R.live(amb)
  if amb == nil or amb.Instance.Flags == 0 then return false end
  if cfg and cfg.trafficGhostSkip == false then return true end
  return amb.Instance.CurrentRoom ~= 0
end

-- The speed a traffic car is shown moving at (for getting hit).
function R.speedOf(i, amb)
  local e = tracked[i]
  if e then return e.v end
  return amb.Speed
end

-- for tests
function R.isHeld(i) return tracked[i] ~= nil or capped[i] ~= nil end
function R.mode() return hookMode end
function R.heldCars()
  local list = {}
  for i, e in pairs(capped) do
    local amb = AIMAP:Vehicle(i)
    local p = amb and amb:GetMatrix():GetRow(3)
    list[#list + 1] = { index = i, speed = amb and amb.Speed or 0, lag = 0, byPed = true, waited = e.blockedFor,
                        pos = p, aiPos = p }
  end
  for i, e in pairs(tracked) do
    list[#list + 1] = { index = i, speed = e.v, lag = trueDistance(e) - e.s, byPed = e.byPed, waited = e.blockedFor,
                        pos = e.shown and e.shown:GetRow(3), aiPos = e.hist[#e.hist].m:GetRow(3) }
  end
  return list
end
function R.stats() return stats end

return R
