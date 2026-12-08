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
-- With sirenYield on, traffic in a strip ahead of your car is held to
-- sirenYieldSpeed while the siren is on (the AI's own speed cap, modtown
-- hook: it lets go by itself a few AI updates after we stop setting it), so
-- it crawls and you can get past. Only normal traffic (aiGoalRandomDrive)
-- takes the cap.

local S = {}

local cfg = nil
local log = function() end

local stats = nil
local capped = {}  -- [traffic index] = true: slowed for the siren this frame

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

-- every frame while driving
function S.update(onFoot)
  capped = {}
  if not cfg.sirenYield or onFoot or not S.isOn() then return end
  local m = Player.Car:GetICS():GetMatrix()
  local here, fwd, right = m:GetRow(3), m:GetRow(2) * -1.0, m:GetRow(0)
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 then
      local d = amb:GetMatrix():GetRow(3) - here
      local ahead, side = dot(d, fwd), dot(d, right)
      if ahead > 0 and ahead < cfg.sirenYieldRange and math.abs(side) < cfg.sirenYieldWidth and math.abs(d.y) < 6 then
        if pcall(function() amb:SetSpeedCap(cfg.sirenYieldSpeed) end) then
          capped[i] = true
          stats.capped = stats.capped + 1
        end
      end
    end
  end
end

return S
