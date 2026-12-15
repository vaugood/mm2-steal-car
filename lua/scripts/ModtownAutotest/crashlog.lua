-- Modtown Madness 2 autotest: crash logging (crash-log branch, 2026-12-14).
-- Registered from main.lua.
--
--   crashlog_probe [to=lua|cam|none] (sf)
--       Checks the hook's "Primitive too large" report (modtown crash-log
--       hook): sets off the error on purpose where it is known to fire, a
--       1505 m vertical probe at (-509, -613) in sf (docs/lua-api-notes.md,
--       "Renderer crash"). lua (default): PHYS:Collide from y 1500 to -5
--       there, once. cam: the old unsafe free-camera switch there
--       (camAICS::MakeActive's probe; crashed every time before). none: the
--       control, the same frames with no probe. Then 6 s in the car, shots
--       cl_before / cl_after. The report goes to mm2.log (`[crashlog]`
--       lines); this scenario only logs what it did and RESULT ok when it
--       got to the end (a crash ends the run first).

local F = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local SPOT = v(-509, 0, -613)
local CL

local function crashlogProbe()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        CL = { mode = to() ~= "" and to() or "lua" }
        T.log("crashlog_probe: mode '%s'", CL.mode)
      end },
    { at = 60, run = function(T) T.log("SHOT cl_before") end },
    { at = 90, run = function(T)
        if CL.mode == "lua" then
          local hit = PHYS:Collide(v(SPOT.x, 1500, SPOT.z), v(SPOT.x, -5, SPOT.z))
          T.log("crashlog_probe: PHYS:Collide 1505 m down at (%.0f, %.0f): %s", SPOT.x, SPOT.z,
                hit and string.format("hit at y %.2f", hit.Point.y) or "no hit")
        elseif CL.mode == "cam" then
          local cam = Player.FreeCam
          cam.Speed, cam.RotationSpeed = 0, 0
          cam:SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, SPOT.x, 20, SPOT.z))
          Player.CamView:SetCam(cam)
          T.log("crashlog_probe: free camera switched to at (%.0f, 20, %.0f)", SPOT.x, SPOT.z)
        else
          T.log("crashlog_probe: no probe (control)")
        end
      end },
    { at = 100, run = function(T)
        if CL.mode == "cam" then Player.CamView:SetCam(Player.NearCam); T.log("crashlog_probe: back to NearCam") end
      end },
    { at = 300, run = function(T) T.log("SHOT cl_after") end },
    { at = 450, run = function(T) T.log("RESULT ok crashlog_probe %s: the game still running 6 s after", CL.mode) end },
    { at = 460, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.crashlog_probe = crashlogProbe()
end

return F
