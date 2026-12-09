-- Modtown Madness 2 autotest: how a stolen car's cameras frame it
-- (traffic-feel branch).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   cam_view [to=<car>[+<car>..]]
--       For each car in turn (default vpbullet+va_compact_s+va_bus_f+
--       va_wedelivertruck_f+va_eurovan_f; the start car, vpbullet, is the
--       stock control; the others are rebuilt with Player:ReInit as a stolen
--       traffic car is), on the city's open road: real UP for 1.5 s, then
--       DOWN to stop, then the game's own change-view key (real C) is tapped
--       until the cameras come round to the first one again (at most 6).
--       Per camera a `CAM` line (which camera: NearCam, FarCam, IndCam,
--       DashCam, PovCam, other; its offset and look-at point where the hook
--       exposes them; where it is relative to the car) and a screenshot
--       `cv_<car>_<n>_<camera>`. No verdict: look at the shots.

local F = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local CAMS = { "NearCam", "FarCam", "IndCam", "DashCam", "PovCam", "XCam", "FreeCam" }

local function currentCam()
  local view = Player.CamView
  for _, name in ipairs(CAMS) do
    local ok, yes = pcall(function() return view:IsCurrentCamera(Player[name]) end)
    if ok and yes then return name, Player[name] end
  end
  return "other", nil
end

local function vecStr(a) return a and string.format("(%.2f, %.2f, %.2f)", a.x, a.y, a.z) or "-" end

local function describe(name, cam)
  local parts = {}
  if cam then
    local ok, off = pcall(function() return cam.Offset end)
    if ok and off then parts[#parts + 1] = "offset " .. vecStr(off) end
    local ok2, m = pcall(function() return cam:GetMatrix() end)
    if ok2 and m then
      local car = Player.Car:GetICS():GetMatrix()
      local d = m:GetRow(3) - car:GetRow(3)
      parts[#parts + 1] = string.format("at %.1f m behind, %.1f m up, %.1f m right of the car's centre",
        dot(d, car:GetRow(2)), dot(d, car:GetRow(1)), dot(d, car:GetRow(0)))
    end
  end
  return table.concat(parts, ", ")
end

local C

local function setup()
  local cars = {}
  for c in to():gmatch("[^+]+") do cars[#cars + 1] = c end
  if #cars == 0 then cars = { "vpbullet", "va_compact_s", "va_bus_f", "va_wedelivertruck_f", "va_eurovan_f" } end
  C = { cars = cars, ci = 0, phase = "car" }
end

local function tick(T, frame)
  if not C or C.done then return end
  local now = os.clock()
  if C.phase == "car" then
    C.ci = C.ci + 1
    local name = C.cars[C.ci]
    if not name then C.phase, C.t = "end", now; return end
    if name ~= tostring(Player.Car.CarDamage.Name) then T.reinit(name, true) end
    H.placeOnOpenRoad(T)
    Player.CamView:SetCam(Player.NearCam)
    C.car, C.phase, C.t = name, "drive", now
    T.log("KEYS down UP")
  elseif C.phase == "drive" then
    if now - C.t > 1.5 then
      T.log("KEYS up UP"); T.log("KEYS down DOWN")
      C.phase, C.t = "brake", now
    end
  elseif C.phase == "brake" then
    if now - C.t > 1.2 then
      T.log("KEYS release")
      C.phase, C.t, C.n, C.first = "shoot", now, 0, nil
    end
  elseif C.phase == "shoot" then
    if now - C.t > 1.2 then
      local name, cam = currentCam()
      if C.n > 0 and name == C.first then
        T.log("CAM %s: back to %s after %d taps of C", C.car, name, C.n)
        C.phase = "car"
        return
      end
      C.first = C.first or name
      T.log("CAM %s #%d %s: %s", C.car, C.n, name, describe(name, cam))
      T.log("SHOT cv_%s_%d_%s", C.car, C.n, name)
      C.phase, C.t = "tap", now
    end
  elseif C.phase == "tap" then
    if now - C.t > 0.6 then
      if C.n >= 6 then C.phase = "car"; return end
      C.n = C.n + 1
      T.log("KEYS tap C")
      C.phase, C.t = "shoot", now
    end
  elseif C.phase == "end" then
    if now - C.t > 1.0 then C.done = true; T.quit() end
  end
end

local function camView()
  return {
    { at = 30, run = function(T)
        setup()
        T.log("cam_view: cars %s", table.concat(C.cars, ", "))
      end },
    { from = 60, to = 1e9, each = function(T, frame) tick(T, frame) end },
    { at = 60 * 600, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.cam_view = camView()
end

return F
