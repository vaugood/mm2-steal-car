-- Modtown Madness 2: BUSTED and WASTED (gta-hud branch): a short scene, a
-- bill, and a fairer arrest on foot.
--
-- * The scene (bustScene): the big word lands, the picture goes dark behind
--   it with the price underneath, black for the cut to the police station or
--   the hospital, then it fades in. respawnDelay as before (2.5 / 2.0 s)
--   plus bustFadeIn: under 4 s. The word isn't written on HUD line 1 as well
--   then (tests still see it there: M.hudWatch).
--   The black can't stay: screen.black has to be asked for every frame.
-- * The bill: bail (bustFee) and the hospital (wastedFee): so much a star
--   (bail) or flat (hospital) plus a share of your cash, both with a top.
--   Never more than you have. Half in a mission: failing it is the penalty.
--   Drowning is free. No stars (a test's bust): no bail. The money goes at
--   the cut, and line 1 says for what: a joke that fits the last crime a
--   cop saw, or what put you in hospital.
-- * A fairer arrest (bustFair): from bustFairStars stars with your gun out
--   on foot, a police car across the road doesn't arrest you any more:
--   somebody has to reach you, the officer on foot or a car right beside
--   you, and has to stay bustFairGrace s before the usual timer starts.
--   Without the gun, or with fewer stars, as before.
--
-- main.lua: init, update (every frame, first), begin (the respawn starts),
-- released (the cut), stop. wanted.lua: fairBust.

local O = {}

local cfg, log, D = nil, function() end, {}
local screen = require("scripts/ModtownMadness/screen")
local S = nil

-- line 1 after it, at most 30 characters with "Bail $1500: " / "Hospital $600: "
local BAIL = {
  car_steal = "borrowed a car", carjack = "unscheduled taxi", ped_hit = "failed to yield",
  traffic_hit = "creative parking", cop_ram = "hugged a cop car", cop_car_steal = "kept the siren on",
  shooting = "noise complaint", cop_shot = "annoyed the police", ped_shot = "rude to a stranger",
  explosion = "loud car repairs",
  robbery = "forgot to pay", robbery_late = "forgot to pay", holdup = "bad customer",
}
local BAIL_ANY = "general mischief"
local HOSPITAL = { car = "look both ways", shot = "duck next time", blast = "mind the bang" }
local HOSPITAL_ANY = "nice bandages"
O.BAIL, O.HOSPITAL = BAIL, HOSPITAL

function O.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps or {}
  S = { stars = 0, mission = false, scene = nil, near = 0, away = 0, bills = 0 }
end

-- what `kind` costs now: dollars, half price?
function O.bill(kind, stars, mission, cash)
  local n
  if kind == "busted" then
    if not cfg.bustFee or stars <= 0 then return 0, false end
    n = (cfg.bustFeeStar or 100) * stars + math.min(cfg.bustFeeShareMax or 1000, cash * (cfg.bustFeeShare or 0.1))
  else
    if not cfg.wastedFee then return 0, false end
    n = (cfg.wastedFeeFlat or 100) + math.min(cfg.wastedFeeShareMax or 500, cash * (cfg.wastedFeeShare or 0.05))
  end
  if mission then n = n * (cfg.billMission or 0.5) end
  return math.floor(math.max(0, math.min(cash, n))), mission
end

-- the last crime a cop saw
local function lastCrime()
  local list = D.crimes().list
  for k = #list, 1, -1 do if list[k].seen then return list[k].kind end end
end

local function because(kind, by)
  if kind == "busted" then return BAIL[lastCrime() or ""] or BAIL_ANY end
  return HOSPITAL[by or ""] or HOSPITAL_ANY
end

-- the respawn starts (its first frame). by: "car", "shot", "blast", "water"
function O.begin(kind, by, delay)
  if not S then return end
  local c = { kind = kind, by = by, t = 0, delay = delay, stars = S.stars, mission = S.mission }
  c.bill, c.half = 0, false
  if by ~= "water" then c.bill, c.half = O.bill(kind, c.stars, c.mission, D.cash()) end
  S.scene = c
  log("outcome: %s%s, %d star(s)%s, $%d of $%d", kind, by and (" by " .. by) or "", c.stars, c.mission and ", in a mission" or "",
      c.bill, D.cash())
  if cfg.bustScene == false then return end
  local sub
  if by == "water" then sub = "The swim was free"
  elseif c.bill > 0 then
    sub = string.format("%s $%d", kind == "busted" and "Bail" or "Hospital bill", c.bill)
  end
  -- (line 1 says so too, but in the dark)
  if c.mission then sub = "Mission failed" .. (sub and ". " .. sub or "") end
  screen.title(kind == "busted" and "BUSTED" or "WASTED", sub, delay, kind == "busted" and "blue" or "red",
               { dark = cfg.bustDark or 0.6, darkIn = 1.0, hold = true })
end

-- the cut: the bill is paid. Returns line 1's text, or nil (the old one)
function O.released(kind)
  local c = S and S.scene
  if not c then return nil end
  c.released, c.t = true, 0
  screen.clearTitle()
  if c.by == "water" and (cfg.wastedFee or cfg.bustScene ~= false) then return "Fished out, no charge" end
  local n = math.min(c.bill, math.floor(D.cash()))
  if n <= 0 or not D.spend(kind == "busted" and "bail" or "hospital", n) then return nil end
  S.bills = S.bills + 1
  c.paid = n
  return string.format("%s $%d: %s", kind == "busted" and "Bail" or "Hospital", n, because(kind, c.by))
end

local BLACK_IN, BLACK_HOLD = 0.4, 0.12

function O.update(dt)
  if not S then return end
  local c = S.scene
  if not c then
    -- (what a bust would cost: noted before it, the stars are gone by then)
    if not D.respawn() then S.stars, S.mission = D.wanted(), D.inMission() end
    return
  end
  c.t = c.t + dt
  if not c.released then
    -- (dropped: the game's reset, the level's end)
    if not D.respawn() then
      S.scene = nil
      if cfg.bustScene ~= false then screen.clearTitle(); screen.black(0) end
      return
    end
    if cfg.bustScene ~= false and c.t > c.delay - BLACK_IN then screen.black((c.t - c.delay + BLACK_IN) / BLACK_IN * 1.15) end
    return
  end
  local fade = cfg.bustFadeIn or 0.8
  if cfg.bustScene == false or c.t >= BLACK_HOLD + fade then
    S.scene = nil
    if cfg.bustScene ~= false then screen.black(0) end
    return
  end
  screen.black(1 - math.max(0, c.t - BLACK_HOLD) / fade)
end

-- the scene is on (to the end of the fade in)
function O.scene() return S ~= nil and S.scene ~= nil and cfg.bustScene ~= false end
-- line 1's text is on the screen in big letters already
function O.covers(text) return S ~= nil and cfg.bustScene ~= false and (text == "BUSTED!" or text == "WASTED") end

function O.stop()
  S = nil
  screen.stop()
end

-------------------------------------------------------------------------------
-- the arrest on foot (wanted.lua, every frame while wanted)
-------------------------------------------------------------------------------
-- somebody at hand: the officer within footCopBust m, or a police car whose
-- body is within bustFairCar m of you
local function atHand(chasers, here, officerD)
  if officerD and officerD < (cfg.footCopBust or 2.5) then return "officer" end
  for _, c in ipairs(chasers) do
    if c.d < 8 and not c.cop.IsDamagedOut then
      local m, s = c.cop.Car.Instance:GetMatrix(), c.cop.Car.CarSim.Size
      local dx, dy, dz = here.x - m.m30, here.y - m.m31, here.z - m.m32
      local side = math.max(0, math.abs(dx * m.m00 + dy * m.m01 + dz * m.m02) - s.x / 2)
      local along = math.max(0, math.abs(dx * m.m20 + dy * m.m21 + dz * m.m22) - s.z / 2)
      S.gap = math.sqrt(side * side + along * along)  -- (tests)
      if S.gap < (cfg.bustFairCar or 2.2) then return "car" end
    end
  end
end

-- nil: the usual rules. Else: may the timer run?
function O.fairBust(dt, stars, chasers, here, officerD)
  if not S or cfg.bustFair == false or stars < (cfg.bustFairStars or 3) or not D.onFoot() or not D.gunOut() then
    if S then S.near, S.away = 0, 0 end
    return nil
  end
  local who = atHand(chasers, here, officerD)
  if who then
    if S.near == 0 then log("outcome: a stand-off, the %s reached you", who) end
    S.near, S.away = S.near + dt, 0
  else
    -- (a step back doesn't start the grace again; getting away does)
    S.away = S.away + dt
    if S.away > (cfg.bustFairForget or 2.0) then S.near = 0 end
    return false
  end
  S.who = who
  return S.near > (cfg.bustFairGrace or 4.0)
end

-- tests
function O.state() return S end

return O
