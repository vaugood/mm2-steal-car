-- Modtown Madness 2: turning on foot (foot-feel branch, 2026-12-17).
--
-- Input:GetSteering on keys ramps by itself, but fast: standing, about
-- +0.13 a frame to full in ~0.12 s, and back to 0 over ~3 frames after the
-- key goes up (ff_turn STEER lines). With the old turnRate (2.6 rad/s) an
-- 80 ms tap turned the ped (and the camera locked behind it) 6-8 degrees
-- and a 1 s hold ~150. Now (footTurnFeel):
--   * the top rate (footTurnRate, footTurnRunRate running) a little over
--     the old turnRate, so a held turn is as quick as before (play-test
--     25: a U-turn with a cop on you must not get slower);
--   * a short ramp: a turn starts at footTurnStart x the top rate and
--     reaches the top rate after footTurnRamp s (footTurnRunRamp running)
--     of steering the same way, so a tap is a small, exact turn and a hold
--     still swings round quickly. Letting go or steering the other way
--     starts the ramp again.
-- footTurnFeel = false: the old constant turnRate.

local FT = {}

local hold, way = 0, 0   -- how long the steering has been held, and which way

-- The heading change (radians, + is left: main.lua subtracts steer) for
-- `steer` (-1..1, + right) over `dt`; `running`: the run key held while
-- moving forwards.
function FT.turn(cfg, steer, dt, running)
  if math.abs(steer) <= cfg.inputDeadzone then
    hold, way = 0, 0
    return 0
  end
  if cfg.footTurnFeel == false then return -steer * cfg.turnRate * dt end
  local sgn = steer > 0 and 1 or -1
  if sgn ~= way then hold, way = 0, sgn end
  local rate = running and (cfg.footTurnRunRate or cfg.turnRate) or (cfg.footTurnRate or cfg.turnRate)
  local ramp = running and (cfg.footTurnRunRamp or 0) or (cfg.footTurnRamp or 0)
  local k = 1
  if ramp > 0 then
    -- (the share over this frame: the middle of the frame's slice of the ramp)
    local start = cfg.footTurnStart or 0.25
    k = start + (1 - start) * math.min(1, (hold + dt / 2) / ramp)
  end
  hold = hold + dt
  FT.last = { steer = steer, running = running, k = k }
  return -steer * rate * k * dt
end

-- nothing held (in the air, knocked down, a respawn): the ramp starts again
function FT.reset() hold, way = 0, 0 end

-- tests: how long the steering has been held
function FT.held() return hold, way end

return FT
