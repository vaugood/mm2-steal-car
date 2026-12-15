-- Modtown Madness 2 autotest: crash logging (crash-log branch, 2026-12-14).
-- Registered from main.lua.
--
--   crashlog_probe [to=lua|side|cam|none] (sf)
--       Checks the hook's "Primitive too large" report (modtown crash-log
--       hook): sets off the error on purpose where it is known to fire, a
--       1505 m vertical probe at (-509, -613) in sf (docs/lua-api-notes.md,
--       "Renderer crash"). lua (default): PHYS:Collide from y 1500 to -5
--       there, once. cam: the old unsafe free-camera switch there
--       (camAICS::MakeActive's probe; crashed every time before). none: the
--       control, the same frames with no probe. side: the 115 m sideways
--       probes a cop's steering (siren.lua) made in water_probe run
--       20261214-200712, six of them, which set off the error six times
--       there and spoilt texture-table entries 300, 309, 310 (crash A).
--       Then 6 s in the car, shots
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
        elseif CL.mode == "side" then
          local segs = {
            { v(-375.46, 65.20, -510.84), v(-382.99, 65.20, -625.67) },
            { v(-375.46, 65.82, -510.84), v(-382.99, 65.82, -625.67) },
            { v(-379.45, 64.60, -511.16), v(-379.25, 64.60, -626.24) },
            { v(-379.45, 65.22, -511.16), v(-379.25, 65.22, -626.24) },
            { v(-372.62, 66.25, -511.15), v(-372.41, 66.25, -626.23) },
            { v(-372.62, 65.63, -511.15), v(-372.41, 65.63, -626.23) },
          }
          local hits = 0
          for _, s in ipairs(segs) do
            if PHYS:Collide(s[1], s[2]) then hits = hits + 1 end
          end
          T.log("crashlog_probe: %d sideways 115 m probes at y ~65 by (-375, -510) (as siren.lua's), %d hit", #segs, hits)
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
