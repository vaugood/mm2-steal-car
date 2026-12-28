-- Modtown Madness 2: cops shoot back (the shooting branch).
--
-- From copGunStars stars up, chasing police cars near you with a clear line
-- to you shoot now and then: one shot at a time for all of them together,
-- and many miss, more the further off and the faster you go.
-- In a car a hit costs copGunCarHit of the car's damage, but shots never
-- take it past copGunCarMax: only a crash can wreck it. On foot a hit costs
-- copGunFootHit health, no knock-down; at 0 you're WASTED.
-- They hold fire while a bust can't happen either (a mission's head start,
-- after a reset), while you get in or out, and once you're busted.
-- Drawing (tracers, flashes) and the sound are gun.lua's.

local C = {}
local cfg, log, D = nil, function() end, {}
local S = nil

local function v(x, y, z) return Vector3(x, y, z) end

function C.reset()
  S = { wait = 0, seenFor = 0, next = {}, shots = 0, hits = 0, blocked = 0, car = 0, foot = 0, perCop = {} }
end
function C.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  C.reset()
end

-- the chance a shot from d m hits you going `speed` m/s
function C.chance(d, speed, onFoot)
  local near = onFoot and cfg.copGunFootAim or cfg.copGunCarAim
  local k = 1 - 0.6 * math.min(1, d / cfg.copGunRange)
  local quick = 1 - 0.5 * math.min(1, speed / (onFoot and 6 or 35))
  return near * k * quick
end

local function pick(here, eye)
  local best
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit and not cop.IsDamagedOut and not D.stolen()[i] and not D.officerOut(i)
       and (S.next[i] or 0) <= S.t then
      local m = cop.Car.Instance:GetMatrix()
      local p, back = m:GetRow(3), m:GetRow(2)
      local d = p:Dist(here)
      if m:GetRow(1).y > 0.5 and d > 3 and d < cfg.copGunRange and (not best or d < best.d) then
        -- (out of the window: beside the car, not from its middle)
        local from = v(p.x - back.x * 0.5, p.y + 1.1, p.z - back.z * 0.5)
        if D.lineClear(from, eye) then best = { i = i, d = d, from = from } else S.blocked = S.blocked + 1 end
      end
    end
  end
  return best
end

local function shoot(c, eye, speed, onFoot)
  S.shots = S.shots + 1
  S.perCop[c.i] = (S.perCop[c.i] or 0) + 1
  S.next[c.i] = S.t + cfg.copGunEach * (0.7 + 0.6 * math.random())
  S.wait = cfg.copGunEvery * (0.7 + 0.6 * math.random())
  local hit = math.random() < C.chance(c.d, speed, onFoot)
  local to = eye
  if not hit then
    -- past you, to one side
    local dx, dz = eye.x - c.from.x, eye.z - c.from.z
    local l = math.max(0.1, math.sqrt(dx * dx + dz * dz))
    local side = (math.random() < 0.5 and -1 or 1) * ((onFoot and 0.8 or 1.6) + math.random())
    to = v(eye.x + dx / l * 4 - dz / l * side, eye.y - 0.2, eye.z + dz / l * 4 + dx / l * side)
  end
  D.tracer(c.from, to)
  if not S.told then S.told = true; D.hud("They're shooting at you!", 2.5, "event", "copguns") end
  if not hit then return end
  S.hits = S.hits + 1
  if onFoot then
    S.foot = S.foot + 1
    D.hurt(cfg.copGunFootHit, c.i)
  else
    local dmg = Player.Car.CarDamage
    local room = dmg.MaxDamage * cfg.copGunCarMax - dmg.DamageAmount
    if room > 0 then
      local add = math.min(room, dmg.MaxDamage * cfg.copGunCarHit * D.carScale())
      dmg:AddDamage(add)
      S.car = S.car + add / dmg.MaxDamage
    end
    pcall(function() dmg.Sparks:RadialBlast(8, to, v(0, 2, 0)) end)
  end
end

-- every frame. `can`: you can be shot at now
function C.update(dt, can, here, onFoot, speed, stars)
  if not S or not cfg.copGuns then return end
  S.t = (S.t or 0) + dt
  S.wait = math.max(0, S.wait - dt)
  if not can or stars < cfg.copGunStars then S.seenFor = 0; if stars == 0 then S.told = nil end; return end
  -- (a moment between the stars and the first shot)
  S.seenFor = S.seenFor + dt
  if S.seenFor < cfg.copGunFirst or S.wait > 0 then return end
  local eye = v(here.x, here.y + (onFoot and 1.1 or 0.7), here.z)
  local c = pick(here, eye)
  if c then shoot(c, eye, speed, onFoot) else S.wait = 0.2 end
end

function C.state() return S end

return C
