-- Modtown Madness 2: the arm held out to aim, and a pistol to see (aim-arm).
--
-- The hook bends the right arm of a pedScriptedPed over whatever its legs do
-- (Aim, Gun: docs/lua-api-notes.md) and draws the pistol; this says when:
--   * you, with the gun out: the arm points at the crosshair and jumps with
--     each shot. Running without shooting it hangs and swings, the pistol in
--     the hand; so too in the air, diving and knocked down;
--   * the officer on foot (footcop.lua): the pistol in his hand from
--     aimCopStars stars, pointed at you while the police see you, within aimCopRange.
--     Only for show: he never shoots.
-- Looks only. aimArm = false in config.lua: as before.

local A = {}
local cfg, log, D = nil, function() end, {}
local arms = {}      -- by who: { p, share, kick, way }
local shots, since = 0, 99

local function v(x, y, z) return Vector3(x, y, z) end

-- (a hook without them)
local able = nil
local function can(p)
  if able == nil then
    able = pcall(function() p.Gun = false; p:Aim(v(0, 0, 1), 0, 0) end)
    if not able then log("aimarm: this hook has no Aim: no arm, no pistol") end
  end
  return able
end

local function drop(who)
  local a = arms[who]
  if a then a.p.Gun = false; a.p:Aim(v(0, 0, 1), 0, 0); arms[who] = nil end
end

-- `p` holds a pistol; `at`: what it points at (nil: the arm comes down);
-- `fired`: a shot just now
local function hold(who, p, dt, at, fired)
  if arms[who] and arms[who].p ~= p then drop(who) end
  if not can(p) then return end
  local a = arms[who] or { p = p, share = 0, kick = 0, way = v(0, 0, 1) }
  arms[who] = a
  local m = p:GetMatrix()
  local s, back = m:GetRow(3), m:GetRow(2)
  if at then
    -- (nothing further round than an arm goes: it would jump from side to side)
    local x, z = at.x - s.x, at.z - s.z
    if x * back.x + z * back.z > 0.5 * math.sqrt(x * x + z * z) then at = nil end
  end
  a.up = a.share >= 0.9  -- (as last drawn)
  local step = dt / (at and cfg.aimArmUp or cfg.aimArmDown)
  a.share = at and math.min(1, a.share + step) or math.max(0, a.share - step)
  a.kick = math.max(0, a.kick - dt * cfg.aimArmKick / 0.18)
  if fired and at then a.share, a.kick = 1, cfg.aimArmKick end
  if at then
    a.way = v(at.x - s.x, at.y - (s.y + cfg.aimArmHeight), at.z - s.z)
  end
  p.Gun = true
  -- (slow at both ends)
  p:Aim(a.way, a.share * a.share * (3 - 2 * a.share), a.kick)
end

function A.reset()
  pcall(drop, "you"); pcall(drop, "officer"); arms = {}
  shots, since = 0, 99
end

-- deps: ped() (yours), pos(), running(), gun() (gun.lua's state), hold() (footgun.lua's: no
-- shooting just now), officer() (footcop.lua's), officerPed(), stars(), sees()
function A.init(config, logger, deps)
  arms = {}
  cfg, log, D = config, logger or log, deps
  shots, since = 0, 99
end

local function you(dt)
  local s, p = D.gun(), D.ped()
  if not p or not s or not s.out or not s.foot then shots, since = s and s.shots or 0, 99; return drop("you") end
  since = since + dt
  local fired = s.shots > shots
  shots = s.shots
  if fired then since = 0 end
  local at = s.aim
  if D.hold() or (D.running() and since > cfg.aimArmRun) then at = nil end
  hold("you", p, dt, at, fired)
end

local function officer(dt)
  local o, p = D.officer(), D.officerPed()
  if not o or not p or D.stars() < cfg.aimCopStars then return drop("officer") end
  local at, h = nil, D.pos()
  if (o.phase == "out" or o.phase == "chase" or o.phase == "stand") and D.onFoot() and o.pos:Dist(h) < cfg.aimCopRange and D.sees() then
    at = v(h.x, h.y + 1.2, h.z)
  end
  hold("officer", p, dt, at)
end

-- every frame, after gun.lua's and footcop.lua's
function A.update(dt)
  if not cfg then return end
  if cfg.aimArm == false then if next(arms) then A.reset() end return end
  you(dt)
  officer(dt)
end

-- the end of your pistol's barrel, for the shot's flash (nil: arm not up)
function A.muzzle()
  local a = arms.you
  if not a or not a.up or a.share < 0.9 then return nil end
  local m = a.p.Muzzle
  if m:Dist(D.pos() + v(0, cfg.aimArmHeight, 0)) < 1.6 then return m end
end

-- tests
function A.arms() return arms end

return A
