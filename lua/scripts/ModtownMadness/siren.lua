-- Modtown Madness 2: the siren of the police car you drive.
--
-- sirenKey toggles the light bar (vehSiren.Active: its lights spin and
-- glow) and the siren sound (the police audio's StartSiren / StopSiren) of
-- the player car, if it has a light bar: the police model, i.e. a stolen
-- police car. That's what the game itself does for the horn key in a police
-- car (mmGame::UpdateHorn 0x4145B0: flips vehSiren.Active, then the audio
-- container's StartSiren / StopSiren), so the two keys agree. The sound is
-- only touched through vehPoliceCarAudio: the container's StartSiren
-- (0x4D18B0) reads the police audio pointer without a null check.
--
-- With sirenYield on, a traffic car going your way in a strip ahead of your
-- car pulls over while the siren is on: it brakes (the AI's own speed cap),
-- slides towards its kerb (aiVehicleSpline:SetSideOffset, modtown hook
-- hook-yield: the AI's solved matrix shifted sideways) to where the mod
-- parks cars at a kerb, stops there, and once you're past it, gone, or the
-- siren is off, slides back into its lane and drives on. Both the cap and
-- the offset let go by themselves a few AI updates after we stop setting
-- them. Only normal traffic (aiGoalRandomDrive) takes them. On a hook
-- without SetSideOffset it only slows and stops.

local S = {}

local cfg = nil
local log = function() end

local stats = nil
local capped = {}  -- [traffic index] = true: slowed for the siren this frame
-- yielding[traffic index] = { cap = m/s, off = m shown sideways, target = m,
--   phase = "over" / "back", lastPos = Vector3, t = s in this phase,
--   behindFor = s since you were last behind it }
local yielding = {}
local hookOk = nil  -- the traffic cars have SetSideOffset (modtown hook, hook-yield)
local lastClock = nil

local function newStats()
  return { toggles = 0, refused = 0, capped = 0, offOnExit = 0, offOnSwitch = 0, last = nil }
end
stats = newStats()

function S.init(config, logFn)
  cfg = config
  log = logFn or log
end

function S.reset()
  stats = newStats()
  capped = {}
  yielding, hookOk, lastClock = {}, nil, nil
end

local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end

-- the player car's vehSiren, if it has a light bar
local function playerSiren()
  local ok, s = pcall(function() return Player.Car.Siren end)
  if ok and s ~= nil then
    local okL, lights = pcall(function() return s.HasLights end)
    if okL and lights then return s end
  end
  return nil
end

local function activeAudio()
  local ok, a = pcall(function() return Player.Car.Audio:GetActiveAudio() end)
  if ok then return a end
  return nil
end

local function policeAudio()
  local a = activeAudio()
  if a ~= nil and tostring(a.___type) == "class<vehPoliceCarAudio>" then return a end
  return nil
end

function S.hasSiren() return playerSiren() ~= nil end

function S.isOn()
  local s = playerSiren()
  return s ~= nil and s.Active == true
end

-- what the siren is doing now, for logs and tests (the sound's own state
-- isn't readable from Lua: `sound` is what we last told it)
function S.state()
  local s = playerSiren()
  local a = activeAudio()
  return { hasLights = s ~= nil, active = s ~= nil and s.Active == true, lights = s and s.LightCount or 0,
           audio = a ~= nil and tostring(a.___type) or "none", policeAudio = policeAudio() ~= nil,
           sound = stats.last and stats.last.audio and stats.last.on or false,
           toggles = stats.toggles, refused = stats.refused, capped = stats.capped }
end

function S.stats() return stats end
function S.capped() return capped end

function S.set(on, why)
  local s = playerSiren()
  if not s then
    stats.refused = stats.refused + 1
    log("siren: '%s' has no light bar (%s)", tostring(Player.Car.CarDamage.Name), why)
    return false
  end
  s.Active = on
  local audio = policeAudio()
  if audio then
    if on then audio:StartSiren(0) else audio:StopSiren() end
  end
  stats.last = { on = on, why = why, audio = audio ~= nil, clock = os.clock() }
  log("siren %s (%s; sound %s)", on and "on" or "off", why, audio and (on and "started" or "stopped") or "none: no police audio")
  return true
end

-- the siren key
function S.toggle(why)
  stats.toggles = stats.toggles + 1
  local s = playerSiren()
  return S.set(not (s and s.Active), why or "siren key")
end

-- off (before the player car is rebuilt or left); true if it was on
function S.off(why, counter)
  if not S.isOn() then return false end
  S.set(false, why)
  if counter then stats[counter] = (stats[counter] or 0) + 1 end
  return true
end

-------------------------------------------------------------------------------
-- traffic pulling over for the siren (cfg.sirenYield; modtown hook)
-------------------------------------------------------------------------------
local function lerp(a, b, k) return a + (b - a) * k end

-- Where this car would stop at its kerb, as an offset along its own X row
-- (m:GetRow(0)); nil when its road has no kerb we can read. Its road is
-- AIMAP:Path(CurrentRoadId), its lane CurrentLane on one of the path's two
-- sides (the side whose lane line it's on); the stop point is between that
-- side's outer lane line and its pavement line (sirenPullKerb).
local function kerbOffset(amb, m, shifted)
  local ok, path = pcall(function() return AIMAP:Path(amb.CurrentRoadId) end)
  if not ok or path == nil then return nil, "no path" end
  local n = path.NumVerts
  if not n or n < 2 then return nil, "no verts" end
  local lane = amb.CurrentLane
  -- (less the side offset it's shown with: its rail stays where it was)
  local pos = m:GetRow(3) - m:GetRow(0) * (shifted or 0)
  local best, bs, bside, bk = math.huge, nil, nil, 0
  for side = 0, 1 do
    if path:GetLaneCount(side) > lane then
      for s = 0, n - 2 do
        local a, b = path:GetLaneVertex(s, lane, side), path:GetLaneVertex(s + 1, lane, side)
        local abx, abz = b.x - a.x, b.z - a.z
        local len2 = abx * abx + abz * abz
        local k = len2 > 0 and math.max(0, math.min(1, ((pos.x - a.x) * abx + (pos.z - a.z) * abz) / len2)) or 0
        local px, pz = a.x + abx * k - pos.x, a.z + abz * k - pos.z
        local d = px * px + pz * pz
        if d < best then best, bs, bside, bk = d, s, side, k end
      end
    end
  end
  if not bs then return nil, "lane not on path" end
  if best > 1.5 * 1.5 then return nil, string.format("%.1f m off its lane line (changing lanes)", math.sqrt(best)) end
  local lanes = path:GetLaneCount(bside)
  if lane < lanes - 1 then return nil, string.format("lane %d of %d: not the kerb lane", lane, lanes) end
  local outer = lerp(path:GetLaneVertex(bs, lanes - 1, bside), path:GetLaneVertex(bs + 1, lanes - 1, bside), bk)
  -- the pavement on the same side of the road's centre line as its lane
  -- (siren_yield London: the side's own sidewalk row was across the road,
  -- and a car was pulled into the oncoming lane)
  local centre = lerp(path:GetCenterVertex(bs), path:GetCenterVertex(bs + 1), bk)
  local outx, outz = outer.x - centre.x, outer.z - centre.z
  local walk, wd = nil, math.huge
  for side = 0, 1 do
    if path:GetSidewalkCount(side) > 0 then
      local w = lerp(path:GetSidewalkVertex(bs, 0, side), path:GetSidewalkVertex(bs + 1, 0, side), bk)
      local d = (w.x - outer.x) ^ 2 + (w.z - outer.z) ^ 2
      if (w.x - centre.x) * outx + (w.z - centre.z) * outz > 0 and d < wd then walk, wd = w, d end
    end
  end
  if not walk then return nil, "no pavement on its side" end
  local stop = lerp(outer, walk, cfg.sirenPullKerb)
  return dot(stop - pos, m:GetRow(0))
end

local function hasHook(amb)
  if hookOk == nil then
    local ok, f = pcall(function() return amb.SetSideOffset end)
    hookOk = ok and f ~= nil
    log("siren yield: %s", hookOk and "hook speed cap + side offset" or "no SetSideOffset (older hook): slowing only")
  end
  return hookOk
end

local function approach(x, target, step)
  if x < target then return math.min(target, x + step) end
  return math.max(target, x - step)
end

local function letGo(amb)
  pcall(function() amb:ClearSpeedCap() end)
  if hookOk then pcall(function() amb:ClearSideOffset() end) end
end

-- every frame while driving (and on foot, to let go of yielding cars)
function S.update(onFoot)
  capped = {}
  local now = os.clock()
  local dt = lastClock and math.min(math.max(now - lastClock, 0), 0.1) or (1 / 60)
  lastClock = now
  local sirenOn = cfg.sirenYield and not onFoot and S.isOn()
  if not sirenOn and next(yielding) == nil then return end
  local m = Player.Car:GetICS():GetMatrix()
  local here, fwd, right = m:GetRow(3), m:GetRow(2) * -1.0, m:GetRow(0)
  -- cars ahead going your way start yielding
  if sirenOn then
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local amb = AIMAP:Vehicle(i)
      if amb and yielding[i] == nil and amb.Instance.Flags ~= 0 and not amb.InAccident then
        local am = amb:GetMatrix()
        local d = am:GetRow(3) - here
        local ahead, side = dot(d, fwd), dot(d, right)
        if ahead > 0 and ahead < cfg.sirenYieldRange and math.abs(side) < cfg.sirenYieldWidth and math.abs(d.y) < 6
           and dot(am:GetRow(2) * -1.0, fwd) > cfg.sirenYieldHeading then
          local target, k, why = 0, nil, "no hook side offset"
          if hasHook(amb) then
            k, why = kerbOffset(amb, am)
            if k then
              target, why = k, "to the kerb"
              if math.abs(k) > cfg.sirenPullMax then
                target, why = k > 0 and cfg.sirenPullMax or -cfg.sirenPullMax, string.format("towards the kerb (%.2f m off)", k)
              end
              -- never into anything: a level ray from its centre that way
              -- (a kerb face, a wall: the city only, not other cars)
              local half = math.max(amb.LSideDistance, amb.RSideDistance)
              local dir = am:GetRow(0) * (target > 0 and 1 or -1)
              local c = am:GetRow(3)
              local g = PHYS:Collide(c + Vector3(0, 2, 0), c - Vector3(0, 3, 0))
              local from = Vector3(c.x, (g and g.Point.y or c.y) + 0.08, c.z)  -- below a 0.15 m kerb's top
              local reach = math.abs(target) + half + cfg.sirenPullClear
              local hit = PHYS:Collide(from, from + dir * reach)
              if hit then
                local room = hit.NormalizedDistance * reach - half - cfg.sirenPullClear
                if room < math.abs(target) then
                  target = math.max(0, room) * (target > 0 and 1 or -1)
                  why = string.format("%s, %.2f m to a kerb face", why, hit.NormalizedDistance * reach)
                end
              end
            end
          end
          yielding[i] = { cap = amb.Speed, off = 0, target = target, phase = "over", t = 0, behindFor = 0,
                          lastPos = am:GetRow(3), speed0 = amb.Speed, kerb = k, why = why }
          stats.yieldStarted = (stats.yieldStarted or 0) + 1
          log("siren: traffic #%d yields (%.0f m ahead, %.1f m/s, lane %d, pull %.2f m)", i, ahead, amb.Speed,
              amb.CurrentLane, target)
        end
      end
    end
  end
  -- yielding cars: over to the kerb and stopped while you're behind them;
  -- then back into the lane and on
  for i, e in pairs(yielding) do
    local amb = AIMAP:Vehicle(i)
    local am = amb and amb:GetMatrix()
    local p = am and am:GetRow(3)
    if not amb or amb.Instance.Flags == 0 or amb.InAccident or p:Dist(e.lastPos) > 15 then
      -- gone, hidden (stolen), crashed or recycled: let go
      if amb then letGo(amb) end
      yielding[i] = nil
      stats.yieldDropped = (stats.yieldDropped or 0) + 1
    else
      e.lastPos = p
      e.t = e.t + dt
      local d = p - here
      local ahead = dot(d, fwd)
      local behind = sirenOn and ahead > -cfg.sirenYieldPassed and ahead < cfg.sirenYieldRange + 10
                     and math.abs(dot(d, right)) < cfg.sirenYieldWidth + 3
      e.behindFor = behind and 0 or e.behindFor + dt
      if e.phase == "over" and e.behindFor > (sirenOn and cfg.sirenYieldHold or 0.3) then
        e.phase, e.t = "back", 0
        log("siren: traffic #%d drives on (%.2f m over, %.0f m from you)", i, e.off, p:Dist(here))
      end
      local want
      if e.phase == "over" then
        e.off = approach(e.off, e.target, cfg.sirenPullRate * dt)
        local over = math.abs(e.target - e.off) < 0.05
        -- a car caught changing lanes creeps on until it's on a lane line:
        -- stopped mid-change, the AI never set off again (siren_yield sf,
        -- a van 3.5 m off its lane: still standing 4 s after the cap went)
        e.recheck = (e.recheck or 0) - dt
        if e.recheck <= 0 then
          e.recheck = 0.25
          local _, w = kerbOffset(amb, am, hookOk and e.target ~= 0 and e.off or 0)
          local was = e.changing
          e.changing = w ~= nil and w:find("changing lanes", 1, true) ~= nil
          if e.changing ~= was then log("siren: traffic #%d %s", i, e.changing and "is changing lanes: creeps on" or "is in its lane") end
        end
        want = (over and not e.changing) and 0 or cfg.sirenYieldSpeed
        if over and amb.Speed < 0.3 and not e.stoppedAt then
          e.stoppedAt = e.t
          stats.yieldStopped = (stats.yieldStopped or 0) + 1
          log("siren: traffic #%d stopped %.2f m over after %.1f s (from %.1f m/s)", i, e.off, e.t, e.speed0)
        end
      else
        want = cfg.sirenResumeSpeed
        e.off = approach(e.off, 0, cfg.sirenPullRate * dt)
      end
      e.cap = math.max(want, math.min(e.cap, amb.Speed) - cfg.sirenYieldDecel * dt)
      if e.phase == "back" and e.off == 0 then
        letGo(amb)
        yielding[i] = nil
        stats.yieldDone = (stats.yieldDone or 0) + 1
      else
        if pcall(function() amb:SetSpeedCap(e.cap) end) then
          capped[i] = true
          stats.capped = stats.capped + 1
        end
        if hookOk and e.target ~= 0 then pcall(function() amb:SetSideOffset(e.off) end) end
      end
    end
  end
end

-- tests: the cars yielding now
function S.yielding() return yielding end

return S
