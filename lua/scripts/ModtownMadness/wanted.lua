-- Modtown Madness 2: the wanted level, crimes and the cops' chase
-- (main-split branch, 2026-12-19: moved out of main.lua as it was, which
-- had reached Lua's 200-local limit; no change in behaviour).
--
-- main.lua calls init once (what it needs of main.lua: its helpers, and the
-- on-foot state through getters, P), reset at each level start, and
-- updateCrimeWatch / update / updateStarsHud each frame; everything else
-- goes through the functions at the end.

local W = {}
local cfg = require("scripts/ModtownMadness/config")
local log = function() end
local reactions = require("scripts/ModtownMadness/reactions")
local copsight = require("scripts/ModtownMadness/copsight")
local copblock = require("scripts/ModtownMadness/copblock")
local jobs = require("scripts/ModtownMadness/jobs")
local world = require("scripts/ModtownMadness/world")
local copunstick = require("scripts/ModtownMadness/copunstick") -- stuck chasing cops moved to a lane (cop-unstick)
local footcop = require("scripts/ModtownMadness/footcop") -- an officer gets out and runs after you (foot-cops)
-- main.lua's (init)
local M, hudMessage, v, dot, carSpeed, readInput, carContact, forEachCarNear, forEachCop, playerPosition
local P -- main.lua's on-foot state: onFoot(), moving(), copStolen(), respawn(), setRespawn(r)

function W.init(c, l, deps)
  cfg, log = c, l
  M, hudMessage, v, dot, carSpeed = deps.M, deps.hudMessage, deps.v, deps.dot, deps.carSpeed
  readInput, carContact, forEachCarNear = deps.readInput, deps.carContact, deps.forEachCarNear
  forEachCop, playerPosition = deps.forEachCop, deps.playerPosition
  P = deps
end

-------------------------------------------------------------------------------
-- wanted level
-------------------------------------------------------------------------------
-- Crimes raise a wanted level (stars). While wanted, cops within a range
-- that grows with each star are sent after the player's car with the game's
-- own police AI. Stay far from every chasing cop long enough to lose them;
-- let one catch you stopped (or on foot) and you're busted. Afterwards the
-- cops ignore you for a while: the game's own cruise police would otherwise
-- pick the chase straight back up.
local wanted = 0
local calmFor = 0          -- s with no chasing cop near
local bustedFor = 0        -- s with a cop on top of us while stopped
local chaseTime = 0        -- s at the current star
local recruitIn = 0        -- s until we look for more cops
local copsCooling = {}     -- cop index -> s left ignoring the player
local copRange = {}        -- cop index -> its own ChaseRange, while we widen it
local copProgress = {}     -- cop index -> { best = closest distance, t = s since it got closer }
local copBackupOf = {}     -- backup cop index -> index of the cop whose car it's registered on (sendCop)
local justSent = {}        -- cop index -> { t, d, carD, range } for 2 s after sendCop (foot-chase-4: dropped at once?)
local chaseRange = 250     -- m; the current star's alert range
local resendCop            -- (defined below)
-- (pt27-fixes) on foot: your velocity (flat, smoothed) and where you were
-- the frame before; cops closing in on a running ped match it
local footVel, footLast = nil, nil
local footShadow = {}       -- cop index -> s it has been near you, seeing you, while you run (copFootShadowTime)
local footSide = {}         -- cop index -> which side of you a close-in cop is aimed at (copFootCloseInSide)

-- How many cops may chase one car: mm2hook.ini MaximumCopsLimit (0 means
-- unlimited). ChaseVehicle refuses any more.
local function maxChasers()
  local ok, n = pcall(function() return HookConfig.Get("MaximumCopsLimit") end)
  n = ok and tonumber(n) or 3
  if n == nil or n <= 0 then return 99 end
  return n
end

local function stars(n) return string.rep("*", n) end
local function flat2(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

-- counters for tests (recruit passes, ChaseVehicle calls, accepted chases)
local wantedStats = { passes = 0, tries = 0, accepted = 0, dispatched = 0, resent = 0, backup = 0 }

-- Stars (cfg.wantedStars): crimes add heat (api.crime / crime below), the
-- heat thresholds cfg.starHeat give 1-5 stars. Stars only go up while you're
-- wanted; losing the cops (or being busted) clears them. How hard the cops
-- come for you scales with the stars: how many chase you (cfg.starCops,
-- past the hook's MaximumCopsLimit as "backup"), how far off they're
-- alerted (alertRange), whether they ram your car (copRamFrom), the bust
-- timer (bustTimeScale) and how long/far you need to get away
-- (escapeScale). Off (wantedStars = false): the old wanted level.
local heat = 0
local function starsOn() return cfg.wantedStars ~= false end
local function maxStars()
  if not starsOn() then return math.min(cfg.maxWanted, 3) end
  return math.min(cfg.maxWanted, #cfg.starHeat)
end
-- tbl[stars] (clamped), or tbl itself when it's a number
local function perStar(tbl, n)
  if type(tbl) ~= "table" then return tbl end
  n = n or wanted
  return tbl[math.max(1, math.min(n, #tbl))]
end
-- a per-star scale factor (1 with stars off)
local function starScale(tbl)
  if not starsOn() or tbl == nil then return 1.0 end
  return perStar(tbl)
end
local function starsForHeat(h)
  local n = 0
  for i, need in ipairs(cfg.starHeat) do if h >= need then n = i end end
  return math.min(n, maxStars())
end

-- The wanted level on the HUD. mmHUD has two message lines: SetMessage (the
-- mod's hudMessage) shows a timed message on the first and blanks the
-- second; when its time runs out both are blanked. SetMessage2 sets the
-- second line with no timer of its own: it stays until the next of those
-- (game disassembly, mmHUD::SetMessage 0x42E1F0 / Update 0x42DBC0). So the
-- stars go on the second line and are put back often.
local starsShown = nil      -- what we last put on the second line
local starsHudIn = 0
local function starsText(n)
  if n <= 0 then return "" end
  -- (a running job's target after the stars: a getaway's drop-off, a hot order's garage; jobs.lua)
  local job = jobs.wantedText()
  -- on foot and hurt: your health, where the crimes' messages on line 1
  -- can't cover it (in place of the job's target only just after a hit)
  local health, ago = nil, nil
  if cfg.healthByStars then health, ago = P.hurt() end
  if health and (not job or ago < cfg.healthByStars) then job = "Health " .. health end
  -- (the small HUD map on: no room for the word, play-test 22)
  local word = (job and M.hudline.lineMax(40) < 40) and "" or "WANTED "
  return word .. string.rep("*", n) .. string.rep("-", math.max(0, maxStars() - n)) .. (job and ("  " .. job) or "")
end
local function showStars(force)
  if not cfg.starsHud or not starsOn() then return end
  local hud = Player and Player.HUD
  if not hud then return end
  local text = starsText(wanted)
  if text == "" and starsShown == "" and not force then return end -- (don't keep blanking other mods' lines)
  -- (gta-hud) with the stars and your health drawn (hudbar.lua) the line is a job's target's
  local line = text
  if M.hudbar.on() then line = (text ~= "" and jobs.wantedText() or ""):gsub("^%l", string.upper) end  -- (nothing before it)
  W.line2 = line  -- (tests)
  pcall(function() hud:SetMessage2(M.hudline.pad(line)) end)  -- (clear of the HUD map)
  starsShown = text
end
local function updateStarsHud(dt)
  starsHudIn = starsHudIn - dt
  if starsHudIn <= 0 or starsShown ~= starsText(wanted) then
    starsHudIn = cfg.starsHudRefresh or 0.5
    showStars()
  end
end
W.refreshStarsHud = function() if wanted > 0 then showStars(true) end end

-- A wanted level begins: cops still cooling down from the last one may
-- chase you again (a fresh crime).
local copsCoolingEnd -- (defined below)

local function setStars(n, reason, label)
  local before = wanted
  if n <= wanted then return end
  if before == 0 and copsCoolingEnd then copsCoolingEnd() end
  if before == 0 then wantedStats.lostBy = nil end
  wanted = n
  if cfg.starHeat[n] and heat < cfg.starHeat[n] then heat = cfg.starHeat[n] end
  chaseTime, calmFor, recruitIn = 0, 0, 0
  log("wanted %d (%s), heat %.0f", wanted, reason, heat)
  if cfg.starsHud and starsOn() then
    -- (one key for the wanted messages: the newest replaces the rest, or
    -- "BUSTED!" waited behind the crimes' and never showed; footgun to=bustmsg)
    hudMessage(label or reason, 3.0, "event", "wanted")  -- (the stars are on the line below)
  else
    hudMessage(string.format("%s  WANTED %s", label or reason, stars(wanted)), 3.0, "event", "wanted")
  end
end

local function raiseWanted(reason)
  if wanted >= maxStars() then return end
  setStars(wanted + 1, reason)
end

-- adds `amount` heat for a crime; the stars follow
local function addHeat(amount, label)
  if maxStars() <= 0 then return end
  heat = heat + amount
  local n = starsForHeat(heat)
  if n > wanted then
    setStars(n, label)
  else
    log("heat %.0f (+%.0f, %s), wanted %d", heat, amount, label, wanted)
    if wanted > 0 then hudMessage(label, 2.0, "event", "wanted") end
  end
end

-------------------------------------------------------------------------------
-- crimes
-------------------------------------------------------------------------------
-- crime(kind, pos): something the player did at pos. It counts (adds its
-- cfg.crimes heat) only when a cop sees it: one within crimeWitnessRange
-- with a clear line from its car to pos (copsight's sight line, probed in
-- short pieces), or within crimeWitnessAlways. Serious crimes (witness =
-- "always") count anyway. Also api.crime, for other features (carjacking).
local crimeStats = { committed = 0, seen = 0, unseen = 0, repeats = 0, byKind = {}, last = nil, list = {} }
local crimeLog = {}         -- tests (carjack): { kind, seen, copDist }, every crime
local crimeLast = {}       -- kind -> os.clock() it last happened

-- the nearest cop that can see `pos`: { i, d, how } or nil
local function crimeWitness(pos)
  local cands = {}
  forEachCop(function(i, cop)
    if cop.IsDamagedOut then return end
    local p = cop.Car.Instance:GetMatrix():GetRow(3)
    local d = p:Dist(pos)
    if d <= cfg.crimeWitnessRange then cands[#cands + 1] = { i = i, d = d, p = p } end
  end)
  table.sort(cands, function(a, b) return a.d < b.d end)
  for _, c in ipairs(cands) do
    if c.d <= cfg.crimeWitnessAlways then return { i = c.i, d = c.d, how = "close" } end
    local eye = v(c.p.x, c.p.y + cfg.sightEyeHeight, c.p.z)
    local head = v(pos.x, pos.y + cfg.sightTargetHeight, pos.z)
    local clear, at = copsight.lineClear(eye, head)
    if clear then return { i = c.i, d = c.d, how = "line of sight" } end
    c.blockedAt = at
  end
  return nil, #cands
end

local function crime(kind, pos)
  kind = tostring(kind)
  local c = cfg.crimes and cfg.crimes[kind]
  if not starsOn() then
    -- the old wanted level: only taking a car counts, seen or not
    if kind == "car_steal" or kind == "carjack" then raiseWanted(c and c.label or "Car stolen!") return true end
    return false
  end
  if M.rampage.free(kind) then return false end  -- (gta-rampage: what the run asks for)
  c = c or { heat = cfg.crimeDefaultHeat, witness = "cop", label = kind }
  local now = os.clock()
  if crimeLast[kind] and now - crimeLast[kind] < cfg.crimeRepeat then
    crimeStats.repeats = crimeStats.repeats + 1
    return false
  end
  crimeLast[kind] = now
  pos = pos or playerPosition()
  local copDist = math.huge
  forEachCop(function(_, cop)
    if not cop.IsDamagedOut then copDist = math.min(copDist, cop.Car.Instance:GetMatrix():GetRow(3):Dist(pos)) end
  end)
  local w, near = nil, 0
  if c.witness == "always" then w = { how = "always" } else w, near = crimeWitness(pos) end
  if not w and cfg.crimeNeedsWitness == false then w = { how = "no witness needed" } end
  crimeLog[#crimeLog + 1] = { kind = kind, seen = w ~= nil, copDist = copDist }
  crimeStats.committed = crimeStats.committed + 1
  local k = crimeStats.byKind[kind] or { committed = 0, seen = 0 }
  crimeStats.byKind[kind] = k
  k.committed = k.committed + 1
  local rec = { kind = kind, at = now, pos = pos, seen = w ~= nil, how = w and w.how, cop = w and w.i, d = w and w.d,
                copsNear = near, wantedBefore = wanted }
  crimeStats.last = rec
  table.insert(crimeStats.list, rec)
  if #crimeStats.list > 20 then table.remove(crimeStats.list, 1) end
  if not w then
    crimeStats.unseen = crimeStats.unseen + 1
    log("crime %s at %.0f, %.0f: nobody saw it (%d cops within %.0f m)", kind, pos.x, pos.z, near or 0, cfg.crimeWitnessRange)
    return false
  end
  crimeStats.seen = crimeStats.seen + 1
  k.seen = k.seen + 1
  log("crime %s at %.0f, %.0f: seen (%s%s)", kind, pos.x, pos.z, w.how,
      w.i and string.format(", cop #%d %.0f m off", w.i, w.d) or "")
  addHeat(c.heat * (kind == "cop_car_steal" and M.perks.scale("copcar") or 1), c.label or kind)
  rec.wantedAfter = wanted
  return true
end

-- Crimes in a car, watched each frame: crashing into a cop car or (hard)
-- into traffic, and hitting a pedestrian. A crash is a jolt (the car's
-- velocity changed by crashJolt m/s in one frame) or a damage step, with a
-- car's centre within crashReach of our car's body; it's ours when we drove
-- at it (our speed towards it the frame before), so a cop ramming us isn't,
-- and the jolt has to push us away from that car (a cop ramming us from
-- behind into a car ahead jolts us towards the car ahead: not our crash).
local crimeWatch = { vel = nil, dmg = nil, peds = nil, pedScanIn = 0, pedHit = {},
                     pedHits = { ours = 0, others = 0, slow = 0, notDriven = 0 } }
local pedStateOk = nil     -- aiPedestrian.State (modtown hook) readable?

local function checkCrash(lastVel, dv, jolt, ddmg)
  local m = Player.Car.Instance:GetMatrix()
  local me = m:GetRow(3)
  local size = Player.Car.CarSim.Size  -- full width, height, length
  local best = nil
  local function consider(kind, idx, p, otherVel, block)
    -- distance from our body (a box) to its centre
    local d = p - me
    local lx, lz = dot(d, m:GetRow(0)), dot(d, m:GetRow(2))
    local ex, ez = math.max(0, math.abs(lx) - size.x / 2), math.max(0, math.abs(lz) - size.z / 2)
    local reach = math.sqrt(ex * ex + ez * ez)
    if reach > cfg.crashReach then return end
    if best and reach >= best.reach then return end
    local fl = math.sqrt(d.x * d.x + d.z * d.z)
    if fl < 0.01 then return end
    local dir = v(d.x / fl, 0, d.z / fl)
    -- a jolt from this car pushes us away from it
    local push = jolt >= cfg.crashJolt and dot(dv, dir) / jolt or nil
    if push and push > -(cfg.crashPushAway or 0) then return end
    best = { kind = kind, i = idx, reach = reach, mine = dot(lastVel, dir), theirs = dot(otherVel, dir), p = p, push = push, block = block }
  end
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb.Instance.Flags ~= 0 then
      local am = amb:GetMatrix()
      local p = am:GetRow(3)
      if p:Dist(me) < 12 then consider("traffic", i, p, am:GetRow(2) * -reactions.speedOf(i, amb)) end
    end
  end
  forEachCop(function(i, cop)
    local p = cop.Car.Instance:GetMatrix():GetRow(3)
    -- (foot-chase-4, copRamShare: its velocity the frame before, as ours)
    if p:Dist(me) < 12 then consider("cop", i, p, crimeWatch.copVel and crimeWatch.copVel[i] or cop.Car:GetICS().Velocity) end
  end)
  -- (the car you're chasing, quarry.lua: hitting it is no crime)
  -- (gta-street) nor hitting a runaway; the police car after it is a police car
  for n = 0, 2 do
    local q
    if n == 0 then q = M.quarry.car() else q = M.streetlife.car(n) end
    if q and q.Instance:GetMatrix():GetRow(3):Dist(me) < 12 then
      consider(n == 2 and "cop" or "quarry", -n, q.Instance:GetMatrix():GetRow(3), q:GetICS().Velocity)
    end
  end
  -- (a roadblock's cars, heat.lua: standing police cars)
  M.heat.eachBlockCar(function(k, p) if p:Dist(me) < 12 then consider("cop", -k, p, v(0, 0, 0), true) end end)
  if not best then return end
  if best.kind == "traffic" and M.quarry.isTraffic(best.i) then M.quarry.flee("hit") return end
  crimeWatch.lastCrash = { kind = best.kind, i = best.i, mine = best.mine, closing = best.mine - best.theirs,
                           jolt = jolt, damage = ddmg, push = best.push, at = os.clock() }
  log("crash into %s #%d: %.1f m/s towards it (closing %.1f), jolt %.1f m/s (%s), damage +%.0f",
      best.kind, best.i, best.mine, best.mine - best.theirs, jolt,
      best.push and string.format("%.2f away from it", -best.push) or "-", ddmg)
  -- (foot-chase-4, copRamShare) a cop that drove into you isn't your ram:
  -- your speed towards it must be at least that share of the closing speed
  -- (reversing at 8 m/s, a patrol car drove into the cab at 15 m/s: "Rammed
  -- a cop!", 2 stars, busted 3 s later; play-test 30)
  if best.kind == "traffic" then M.rampage.hit("car", best.i, best.p, best.mine) end
  local share = tonumber(cfg.copRamShare)
  local theirs = math.max(0, -best.theirs)
  local ramShort = share and best.kind == "cop" and best.mine >= cfg.copRamSpeed
                   and best.mine < share * (best.mine + theirs)
  if ramShort then
    crimeWatch.ramNotOurs = (crimeWatch.ramNotOurs or 0) + 1
    log("crash into cop #%d: it drove into you (%.1f m/s towards you, yours %.1f): not a ram", best.i, theirs, best.mine)
  elseif best.kind == "cop" and best.mine >= cfg.copRamSpeed then
    if best.block then M.heat.blockHit() end
    crime("cop_ram", me)
  elseif best.kind == "traffic" and best.mine >= cfg.trafficHitSpeed then
    crime("traffic_hit", me)
  end
end

-- Pedestrians hit by your car. The game marks a ped hit (aiPedestrian.State
-- 3, modtown hook) whatever car hit it, and cops chasing you run peds over
-- all the time (ped_dodge_cops: a dozen in a minute, right next to you when
-- they box you in). So a hit is yours only when, the frame it happened,
-- your car's body is the nearest car body to the ped (where it stood the
-- frame before, or where it is now) and within pedHitBodyReach of it, and
-- your car was doing pedHitMinSpeed. Peds within pedHitScan of the car are
-- watched every frame; the list is rebuilt every pedHitScanEvery s.
-- (Until 2026-12-07 any ped the game marked hit within 10 m of your car's
-- centre counted, polled every 0.1 s: a cop's hit next to you was yours.
-- cfg.pedHitRule = "radius" brings that back, for tests.)
local function pedHitCheck(i, prev, now, speed, driven, final)
  local m = Player.Car.Instance:GetMatrix()
  local size = Player.Car.CarSim.Size
  local function bodyDist(pm, front, back, side)
    local a = carContact(prev, pm, front, back, side) or math.huge
    local b = carContact(now, pm, front, back, side) or math.huge
    return math.min(a, b)
  end
  local ours = bodyDist(m, size.z / 2, size.z / 2, size.x / 2)
  local other, otherD = nil, math.huge
  forEachCarNear(prev, cfg.pedHitScan, function(key, cm, _, front, back, side)
    local d = bodyDist(cm, front, back, side)
    if d < otherD then other, otherD = key, d end
  end)
  local centre = math.min(prev:Dist(m:GetRow(3)), now:Dist(m:GetRow(3)))
  -- the game can mark a ped hit before any car touches it (sf: your car
  -- 7.5 m off, at 15 m/s): no car within reach yet, wait for one (pedHitWait)
  local reach = cfg.pedHitBodyReach
  if cfg.pedHitRule ~= "radius" and not final and ours > reach and otherD > reach then return false end
  local rec = { i = i, at = os.clock(), ours = ours, other = other, otherD = otherD, speed = speed,
                centre = centre, driven = driven }
  crimeWatch.lastPedHit = rec
  crimeWatch.pedHitList = crimeWatch.pedHitList or {}
  table.insert(crimeWatch.pedHitList, rec)
  if #crimeWatch.pedHitList > 20 then table.remove(crimeWatch.pedHitList, 1) end
  local hits = crimeWatch.pedHits
  local mine
  if cfg.pedHitRule == "radius" then
    mine = centre <= cfg.pedHitReach  -- the old rule
  else
    mine = ours <= cfg.pedHitBodyReach and ours <= otherD
  end
  rec.mine = mine
  if not mine then
    hits.others = hits.others + 1
    if centre <= cfg.pedHitReach then
      log("ped #%d hit %.1f m from your car, not by it (your body %.1f m off, %s %.1f m)", i, centre,
          math.min(ours, 99), tostring(other), math.min(otherD, 99))
    end
    return true
  end
  if speed < cfg.pedHitMinSpeed then hits.slow = hits.slow + 1 return true end
  if not driven then hits.notDriven = hits.notDriven + 1 return true end
  hits.ours = hits.ours + 1
  rec.counted = true
  log("ped #%d hit by your car at %.1f m/s (body %.1f m off; nearest other car %s %.1f m)", i, speed, ours,
      tostring(other), math.min(otherD, 99))
  M.rampage.hit("ped", i, now, speed)
  crime("ped_hit", now)
  return true
end

local function watchPeds(dt, here, speed, driven)
  if pedStateOk == nil then
    if AIMAP.NumPedestrians <= 0 then return end
    local ok, s = pcall(function() return AIMAP:Pedestrian(0).State end)
    pedStateOk = ok and type(s) == "number"
    log("ped hits: %s", pedStateOk and "watched (aiPedestrian.State)" or "not watched (no aiPedestrian.State: stock hook)")
  end
  if not pedStateOk then return end
  local peds = crimeWatch.peds or {}
  crimeWatch.peds = peds
  -- the frame's states: a hit is State turning 3
  for i, w in pairs(peds) do
    local ped = AIMAP:Pedestrian(i)
    if ped == nil then
      peds[i] = nil
    else
      local s, p = ped.State, ped.Position
      if s == 3 and w.state ~= 3 then
        if not pedHitCheck(i, w.pos, p, speed, driven, false) then
          w.pending = { prev = w.pos, t = os.clock(), speed = speed, driven = driven }
        end
      elseif w.pending then
        local pd = w.pending
        local final = os.clock() - pd.t >= cfg.pedHitWait
        if pedHitCheck(i, pd.prev, p, math.max(pd.speed, speed), pd.driven or driven, final) then w.pending = nil end
      end
      w.state, w.pos = s, p
    end
  end
  crimeWatch.pedScanIn = crimeWatch.pedScanIn - dt
  if crimeWatch.pedScanIn > 0 then return end
  crimeWatch.pedScanIn = cfg.pedHitScanEvery
  -- rebuild the list: new ones start from their state now (no hit on first sight)
  local r = cfg.pedHitScan
  for i = 0, AIMAP.NumPedestrians - 1 do
    local ped = AIMAP:Pedestrian(i)
    if ped ~= nil then
      local p = ped.Position
      if math.abs(p.x - here.x) < r and math.abs(p.z - here.z) < r and p:Dist(here) < r then
        if not peds[i] then peds[i] = { state = ped.State, pos = p } end
      else
        peds[i] = nil
      end
    end
  end
end

local function updateCrimeWatch(dt)
  if not starsOn() or P.onFoot() or P.respawn() then
    crimeWatch.vel, crimeWatch.dmg, crimeWatch.peds = nil, nil, nil
    return
  end
  local car = Player.Car
  local vel = car:GetICS().Velocity
  vel = v(vel.x, vel.y, vel.z)  -- (a copy)
  -- only what you do counts: a car the cops shove into someone isn't
  -- driven (no throttle / reverse in the last crimeDrivenWithin s)
  local inp = readInput()
  local now = os.clock()
  if (inp.throttle or 0) >= 0.1 or (inp.brake or 0) >= 0.1 then crimeWatch.drove = now end
  local driven = crimeWatch.drove ~= nil and now - crimeWatch.drove <= cfg.crimeDrivenWithin
  local dmg = car.CarDamage.DamageAmount
  local last = crimeWatch.vel
  if driven and last then
    local dv = vel - last
    local jolt = math.sqrt(dot(dv, dv))
    local ddmg = dmg - (crimeWatch.dmg or dmg)
    if jolt >= cfg.crashJolt or ddmg >= cfg.crashDamage then checkCrash(last, dv, jolt, ddmg) end
  end
  crimeWatch.vel, crimeWatch.dmg = vel, dmg
  -- (foot-chase-4, copRamShare) cops' velocities this frame (within 40 m),
  -- for the next frame's crash check: after a hit its velocity has changed
  if cfg.copRamShare then
    local me = car.Instance:GetMatrix():GetRow(3)
    local cv = {}
    forEachCop(function(i, cop)
      local p = cop.Car.Instance:GetMatrix():GetRow(3)
      if math.abs(p.x - me.x) < 40 and math.abs(p.z - me.z) < 40 then
        local cvel = cop.Car:GetICS().Velocity
        cv[i] = v(cvel.x, cvel.y, cvel.z)
      end
    end)
    crimeWatch.copVel = cv
  else
    crimeWatch.copVel = nil
  end
  -- (the speed before this frame: a hit slows the car)
  local sv = last or vel
  watchPeds(dt, car.Instance:GetMatrix():GetRow(3), math.sqrt(sv.x * sv.x + sv.z * sv.z), driven)
end

-- How chasing cops drive near the player (needs the modtown hook:
-- aiPoliceOfficer SetChaseTarget / SetSpeedCap, both set every frame and
-- let go by themselves a few frames after we stop). The game's own
-- FollowPerpetrator aims at the player's *car* and charges in flat out
-- (docs/lua-api-notes.md), so:
--   * on foot, cops drive to you (the ped), not to the car you left;
--   * when you're on foot or your car is slow, they brake along a braking
--     curve and stop a few metres off: boxed in, not rammed.
local MPH = 0.44704        -- vehCarSim.Speed (Lua) is in mph
local copHook = nil        -- nil = not checked yet
local copSteerStats = { targeted = 0, capped = 0 }

local function hasCopHook(cop)
  if copHook == nil then
    local ok, v = pcall(function() return cop.SpeedCap end)
    copHook = ok and type(v) == "number"
    log("cop chase hook: %s", tostring(copHook))
  end
  return copHook
end

-- Speed (m/s) a cop `d` m from what it chases may drive at and still stop
-- `stop` m short of it.
local function copApproachSpeed(d, stop)
  return math.sqrt(2 * cfg.copBrakeDecel * math.max(0, d - stop))
end

-- (foot-chase-2, copFootKeepToRoad) where a cop goes instead of a point
-- `t` off the road network: a point copFootRoadEdge m off the road (the
-- outer lane line) towards t, at the road near t on the cop's side (the
-- road point nearest t, or nearest points 15 / 30 m from t towards the cop
-- at cp, whichever is nearest t plus half its distance to the cop: the
-- road nearest t alone was across a park from the cop, which drove
-- straight through the park past you to it). No road within 80 m: where
-- the cop is (it holds there; with 40 m, a ped 40 m into London's park had
-- none and the cop was sent straight at him: busted).
local function roadEdge(t, cp)
  local best, bestScore = nil, math.huge
  local dx, dz = cp.x - t.x, cp.z - t.z
  local l = math.max(0.1, math.sqrt(dx * dx + dz * dz))
  for _, k in ipairs({ 0, 15, 30 }) do
    if k < l then
      local q = copsight.nearestRoad(v(t.x + dx / l * k, t.y, t.z + dz / l * k), 80)
      -- (foot-chase-3, sightSearchAvoidDeep) not a road point the cop would
      -- cross a place deep off the road to get to (the sf pool: stuck in it)
      if q and cfg.sightSearchAvoidDeep and copsight.crossesDeep(cp, q) then q = nil end
      if q then
        local score = flat2(q, t) + 0.5 * flat2(q, cp)
        if score < bestScore then best, bestScore = q, score end
      end
    end
  end
  if not best then return cp end
  local ex, ez = t.x - best.x, t.z - best.z
  local el = math.sqrt(ex * ex + ez * ez)
  local f = el > 0.1 and math.min(cfg.copFootRoadEdge or 4, el) / el or 0
  return v(best.x + ex * f, best.y, best.z + ez * f)
end

-- (foot-chase-4, copChaseRangeFoot) on foot: cop c's ChaseRange covers its
-- way to t (where it's sent this frame) plus the margin. The hook drops a
-- cop farther than ChaseRange from its chase target; the range was set
-- from its distance to you when it was recruited, and a last known
-- position or road point farther than that (you walked off unseen) had
-- every cop recruited near you dropped the next frame
local function footRange(c, t)
  local margin = tonumber(cfg.copChaseRangeFoot)
  if not margin then return end
  local need = flat2(c.cop.Car.Instance:GetMatrix():GetRow(3), t) + margin
  if c.cop.ChaseRange < need then
    if not copRange[c.i] then copRange[c.i] = c.cop.ChaseRange end
    local logged = copSteerStats.footRangeCops or {}
    copSteerStats.footRangeCops = logged
    if not logged[c.i] then
      logged[c.i] = true
      log("cop #%d: ChaseRange %.0f -> %.0f m (sent %.0f m off it, you %.0f m)", c.i, c.cop.ChaseRange, need, need - margin, c.d)
    end
    c.cop.ChaseRange = need
    copSteerStats.footRange = (copSteerStats.footRange or 0) + 1
  end
end

-- (foot-chase-4, copFootStandOff) does cop c drive up to you though you're
-- off the road? You stand still within copFootStandOff m of a lane (roadD),
-- it sees you from within copFootStandRange m, and its way to you is flat
-- open ground (copsight.flatWay; kept 0.5 s while you stay within 2 m).
-- Standing on the grass 16 m from a lane, cops watched from the road 21-24
-- m off for a minute and nobody busted you (pt30_stand_off)
local standCache = {}       -- cop index -> { t, x, z, ok }
local function standOff(c, here, roadD)
  local lim = tonumber(cfg.copFootStandOff)
  if not lim or roadD > lim or P.moving() ~= nil or c.backup then return false end
  if c.d > (tonumber(cfg.copFootStandRange) or 40) or not copsight.isActive() then return false end
  local info = copsight.copInfo(c.i)
  if not (info and info.sees) then return false end
  local now = os.clock()
  local sc = standCache[c.i]
  if sc and now - sc.t < 0.5 and math.abs(sc.x - here.x) + math.abs(sc.z - here.z) < 2 then return sc.ok end
  local ok, why = copsight.flatWay(c.cop.Car.Instance:GetMatrix():GetRow(3), here, tonumber(cfg.copFootStandFlat) or 1.5)
  if not sc or sc.ok ~= ok then
    log("cop #%d %s: you stand %.0f m from a lane, %.0f m from it (%s)", c.i, ok and "drives up to you" or "keeps to the road",
        roadD, c.d, why)
  end
  standCache[c.i] = { t = now, x = here.x, z = here.z, ok = ok }
  return ok
end

local steerDt = 1 / 60
local function steerCops(chasers, here)
  if #chasers == 0 or not hasCopHook(chasers[1].cop) then return end
  -- (foot-cops) a cop whose officer is out on foot isn't steered: its car
  -- is held where it is (footcop.lua), kept in the chase by its target
  local rest = {}
  for _, c in ipairs(chasers) do
    if c.officer then
      c.aim = false
      footRange(c, here)
      c.cop:SetChaseTarget(here)
    else
      rest[#rest + 1] = c
    end
  end
  chasers = rest
  local speed = carSpeed(Player.Car)
  -- slow, or not driving at all (no throttle / reverse): a car the cops
  -- shove along is fast without the player doing anything, and unbraked
  -- they went on shoving it at 25-35 m/s for half a minute (stars_climb)
  local inp = readInput()
  local driving = (inp.throttle or 0) >= 0.1 or (inp.brake or 0) >= 0.1
  local slowCar = speed < cfg.copBrakeBelow
  local slow = P.onFoot() or slowCar or not driving
  local stop = P.onFoot() and cfg.copStopDistanceFoot or cfg.copStopDistance
  -- at copRamFrom stars cops chasing your car drive the game's own chase
  -- (no braking, boxing in or blocking): they ram it
  local ram = starsOn() and not P.onFoot() and wanted >= (cfg.copRamFrom or 99)
  -- in a slow car, one of them drives round and stops in front of it
  -- (copblock.lua); it steers that one itself
  local blocking = nil
  -- (a blocker holding its spot keeps holding while you drive into it)
  if cfg.copsBlock and cfg.copsBrake and not P.onFoot() and not ram
     and (slowCar or (copblock.holding() and speed < cfg.copBlockHoldBelow)) then
    blocking = copblock.steer(chasers, Player.Car, steerDt)
  else
    copblock.release(P.onFoot() and "on foot" or (ram and "ramming" or "not slow"))
  end
  -- in a car with carSight: while no cop sees you they drive to where they
  -- last saw you / search around it (copsight sets c.target); seen, the
  -- game's own chase follows the car
  local carUnseen = not P.onFoot() and copsight.isActive() and not copsight.state().seen
  -- (chase-fixes) your car stopped where they last saw it: closing in
  -- (copCloseIn) goes on unseen too, they know where it is (a cop 16-21 m
  -- off lost sight of the wedged car by a wall and drove off to search)
  local closeIn = cfg.copCloseIn and not P.onFoot() and M.chasefix.carStill()
  if closeIn and carUnseen then
    local lkp = copsight.state().lkp
    closeIn = lkp ~= nil and math.sqrt((here.x - lkp.x) ^ 2 + (here.z - lkp.z) ^ 2) < (cfg.carSightStillAway or 40)
  end
  -- (pt27-fixes, play-test 27) on foot and moving, a cop that sees you
  -- closes in: sent to you, the game stopped it ~12.5 m short of you (its
  -- route's target speed is the distance less 12.5 m) and the braking
  -- curve to a standing ped (copStopDistanceFoot) held it ~9 m back from a
  -- sprinting one: it shadowed you 12-14 m off, seeing you, for good. Now
  -- it's sent copFootCloseInLead m past you (a carrot, as copblock's) and
  -- capped at your own speed plus a braking curve to copFootCloseInStop m:
  -- it keeps right behind you, inside bustDistanceFootMoving
  local footSpeed = footVel and math.sqrt(footVel.x * footVel.x + footVel.z * footVel.z) or 0
  -- Off the road network (farther than copFootCloseInRoad m from a lane)
  -- only a cop that has shadowed you (within copFootShadowNear m, seeing
  -- you) for copFootShadowTime s: closing in there at once, it drove in
  -- after you at speed into the places you run to hide (foot_hide sf,
  -- foot_seen_lost London: busted there 2-7 s after you got in)
  local footClose = P.onFoot() and cfg.copsChaseOnFoot and cfg.copFootCloseIn and P.moving() ~= nil
                    and (not copsight.isActive() or copsight.state().seen)
  local footRoadD = P.onFoot() and copsight.roadDistance(here) or 0
  local footOnRoad = footClose and (not cfg.copFootCloseInRoad or footRoadD <= cfg.copFootCloseInRoad)
  -- (foot-chase-2, play-test 28) off the road network, farther than
  -- copFootKeepToRoad m from a lane, cops aren't sent in after you: a cop
  -- that sees you there drives to the road's edge nearest you (at most
  -- copFootRoadEdge m off the lane) and looks from there; closing in needs
  -- you within copFootCloseInRoad m of a lane (no shadow gate), and its
  -- carrot is kept within copFootKeepToRoad m of one. They drove into the
  -- sf sculpture's pool and London's park after you and busted you there
  local keepRoad = P.onFoot() and tonumber(cfg.copFootKeepToRoad) or nil
  -- your velocity (flat); close-in cops match only its part away from them
  local fvx, fvz = footVel and footVel.x or 0, footVel and footVel.z or 0
  for _, c in ipairs(chasers) do
    c.footClose = nil
    -- (cop-unstick) where it's sent this frame (copunstick.lua: stuck only
    -- while trying to get somewhere); the game's own chase: your car
    c.aim = here
    local near = footClose and not c.backup and c.d < (cfg.copFootShadowNear or 20)
    footShadow[c.i] = near and (footShadow[c.i] or 0) + steerDt or nil
    local shadowed = not keepRoad and (footShadow[c.i] or 0) >= (cfg.copFootShadowTime or 5)
    local carrot = nil
    if footClose and not (blocking and blocking[c.i]) and not c.backup and c.d < (cfg.copFootCloseInRange or 40)
       and (footOnRoad or shadowed) and (c.target == nil or rawequal(c.target, here)) then
      local cp = c.cop.Car.Instance:GetMatrix():GetRow(3)
      local dx, dz = here.x - cp.x, here.z - cp.z
      local l = math.max(0.1, math.sqrt(dx * dx + dz * dz))
      -- (foot-chase-2) aimed copFootCloseInSide m beside you (on the side
      -- it's already on, of your running line), so it drives up alongside,
      -- not through you (it ran you over from behind, health -21..-38)
      local side = tonumber(cfg.copFootCloseInSide) or 0
      local ax, az = here.x, here.z
      if side > 0 then
        local s = footSide[c.i]
        -- (you moving sideways across its line, over 2 m/s: the side you're
        -- moving away from, so it passes behind you; aimed at the side you
        -- swerved into, it knocked you down, pt28_foot_dodge to=zig)
        local lat = (-fvx * dz + fvz * dx) / l
        if lat > 2 then s = -1 elseif lat < -2 then s = 1 end
        footSide[c.i] = s
        if not s then
          -- (your running line, else its line to you)
          local rx, rz = fvx, fvz
          if rx * rx + rz * rz < 1 then rx, rz = dx, dz end
          s = (rx * (cp.z - here.z) - rz * (cp.x - here.x)) >= 0 and 1 or -1
          footSide[c.i] = s
        end
        -- perpendicular to its line to you
        ax, az = here.x - dz / l * side * s, here.z + dx / l * side * s
        dx, dz = ax - cp.x, az - cp.z
        l = math.max(0.1, math.sqrt(dx * dx + dz * dz))
      end
      local lead = cfg.copFootCloseInLead or 15
      while lead >= 0 do
        local q = v(ax + dx / l * lead, here.y, az + dz / l * lead)
        if not keepRoad or copsight.roadDistance(q) <= keepRoad then carrot = q; break end
        lead = lead - 5
      end
    else
      footSide[c.i] = nil
    end
    if blocking and blocking[c.i] then
      -- steered by copblock
      c.aim = false
    elseif carrot then
      c.cop:SetChaseTarget(carrot)
      c.aim = carrot
      c.footClose = true
      copSteerStats.footClose = (copSteerStats.footClose or 0) + 1
    elseif P.onFoot() and cfg.copsChaseOnFoot then
      -- c.target: where they last saw you / search (copsight), else you
      local t = c.target or here
      -- (foot-chase-4, copFootStandOff) standing in its view just off the
      -- road, on flat open ground: it drives up to you
      c.standOff = keepRoad and footRoadD > keepRoad and standOff(c, here, footRoadD) or nil
      if c.standOff then
        t = here
        c.td = c.d
        copSteerStats.standOff = (copSteerStats.standOff or 0) + 1
      end
      if keepRoad and not c.standOff and (rawequal(t, here) and footRoadD or copsight.roadDistance(t)) > keepRoad then
        -- (you, or where they last saw you, off the road: the road's edge
        -- by it, on the cop's side)
        local cp = c.cop.Car.Instance:GetMatrix():GetRow(3)
        -- (a cop off the road itself, e.g. one that cut across the sf pool
        -- on AI path 388 to a search point, holds where it is: sent to the
        -- edge, it drove on past you, 2.3 m off. Unseen, copsight finds it
        -- stuck and re-routes it to a road point, which isn't held)
        local e = nil
        if copsight.roadDistance(cp) > keepRoad then
          e = cp
          -- (foot-chase-3) ...or, copFootOffRoadBack, goes back to the road:
          -- the road point nearest a point that far beyond it, away from
          -- you. Held there, a cop that had followed you up the sf pool's
          -- slope (or crossed it to a search point) sat 11-17 m off, seeing
          -- you, for a minute and more (pt28_hide to=2_pool)
          local back = tonumber(cfg.copFootOffRoadBack)
          if back then
            local ax, az = cp.x - t.x, cp.z - t.z
            local al = math.max(0.1, math.sqrt(ax * ax + az * az))
            e = copsight.nearestRoad(v(cp.x + ax / al * back, cp.y, cp.z + az / al * back), 80) or cp
            copSteerStats.footBack = (copSteerStats.footBack or 0) + 1
          end
        else
          e = roadEdge(t, cp)
        end
        if e then
          t = e
          c.td = flat2(cp, t)
          copSteerStats.footEdge = (copSteerStats.footEdge or 0) + 1
        end
      end
      footRange(c, t)
      c.cop:SetChaseTarget(t)
      c.aim = t
      copSteerStats.targeted = copSteerStats.targeted + 1
    elseif closeIn and not c.backup and c.d > (cfg.copCloseInFrom or 12) and c.d < (cfg.copCloseInRange or 40) then
      -- (chase-fixes) your car has stopped: the game's own chase stopped
      -- 16-18 m off it (by a wall) and sat there. Sent to a point
      -- copCloseInPast m beyond your car instead; the braking cap below
      -- still stops it copStopDistance m off
      local cp = c.cop.Car.Instance:GetMatrix():GetRow(3)
      local dx, dz = here.x - cp.x, here.z - cp.z
      local l = math.max(0.1, math.sqrt(dx * dx + dz * dz))
      local past = cfg.copCloseInPast or 3
      c.cop:SetChaseTarget(v(here.x + dx / l * past, here.y, here.z + dz / l * past))
      copSteerStats.closeIn = (copSteerStats.closeIn or 0) + 1
    elseif carUnseen and c.target then
      c.cop:SetChaseTarget(c.target)
      c.aim = c.target
      copSteerStats.targeted = copSteerStats.targeted + 1
      copSteerStats.unseenTargeted = (copSteerStats.unseenTargeted or 0) + 1
    elseif c.backup then
      -- backup cops follow a chasing cop's car as far as the game knows
      -- (sendCop): they're sent to you
      c.cop:SetChaseTarget(here)
      copSteerStats.targeted = copSteerStats.targeted + 1
    end
    if c.footClose then
      -- (your speed, plus a braking curve to copFootCloseInStop m off you)
      -- (foot-chase-2, copFootCloseInAlong: only your speed away from it; a
      -- ped turning across or back towards it had it come on at its full
      -- speed plus the curve and hit him, pt28_foot_dodge to=zig)
      local match = footSpeed
      if cfg.copFootCloseInAlong then
        local cp = c.cop.Car.Instance:GetMatrix():GetRow(3)
        local dx, dz = here.x - cp.x, here.z - cp.z
        local l = math.max(0.1, math.sqrt(dx * dx + dz * dz))
        match = math.max(0, (fvx * dx + fvz * dz) / l)
      end
      local cap = match + copApproachSpeed(c.d, cfg.copFootCloseInStop or 5)
      -- (foot-chase-3) within copFootCloseInBrake m of a ped running at it
      -- (over copFootCloseInBrakeTowards m/s of his speed towards it): full
      -- brake. Swerving into it, the curve still let it come on at 5 m/s
      -- and it hit you (pt28_foot_dodge to=zig, -12). nil: off
      local brakeNear = tonumber(cfg.copFootCloseInBrake)
      if brakeNear and c.d < brakeNear then
        local cp = c.cop.Car.Instance:GetMatrix():GetRow(3)
        local dx, dz = cp.x - here.x, cp.z - here.z
        local l = math.max(0.1, math.sqrt(dx * dx + dz * dz))
        -- (or within copFootCloseInBrakeNear m whatever you do: a cop at
        -- 3.3 m/s, capped to 2.5, bumped a ped going 2.2 m/s, -14)
        if (fvx * dx + fvz * dz) / l > (cfg.copFootCloseInBrakeTowards or 1.5)
           or c.d < (tonumber(cfg.copFootCloseInBrakeNear) or 0) then
          cap = 0
          copSteerStats.footBrake = (copSteerStats.footBrake or 0) + 1
        end
      end
      c.cop:SetSpeedCap(cap)
      copSteerStats.capped = copSteerStats.capped + 1
    elseif ram and slow and not c.backup and cfg.copRamCap and c.d < cfg.copRamCapWithin then
      -- (uncapped they came in at 45 m/s: one hit did 15000 damage)
      c.cop:SetSpeedCap(cfg.copRamCap)
      copSteerStats.capped = copSteerStats.capped + 1
    elseif cfg.copsBrake and slow and not (blocking and blocking[c.i]) and not (ram and not c.backup) then
      -- (c.td: the distance to its copsight target, when it drives to one)
      -- (chase-fixes: closing in on your stopped car, from its distance to it)
      local cap = copApproachSpeed(((P.onFoot() or (carUnseen and not closeIn)) and c.td) or c.d, stop)
      if cap < cfg.copBrakeFrom then
        c.cop:SetSpeedCap(cap)
        copSteerStats.capped = copSteerStats.capped + 1
      end
    elseif not slow and starsOn() and cfg.copChaseOver then
      -- you're driving away: no faster than you plus a margin per star.
      -- Uncapped, the game's chase (with its rubber band) kept cops 5-14 m
      -- behind a car doing 15-30 m/s whatever the stars (stars_run: never
      -- 120 m off for 10 s, even at 1 star) and rammed it at up to 40 m/s
      -- (farther than copChaseFar: copChaseFarOver, no catching up from far off)
      -- (copChaseFarOver per star, negative: far cops drop back slowly)
      -- (nitro: as fast as you were before it, for a while; upgrades.lua)
      local speed = M.upgrades.chaseSpeed(speed)
      local over = perStar(cfg.copChaseOver)
      if cfg.copChaseNear and cfg.copChaseNearOver and c.d < cfg.copChaseNear then over = perStar(cfg.copChaseNearOver) end
      local cap = math.max(cfg.copChaseMinCap or 0, speed + over)
      if cfg.copChaseFar and c.d > cfg.copChaseFar and cfg.copChaseFarOver then
        cap = math.min(cap, math.max(cfg.copChaseMinCap or 0, speed + perStar(cfg.copChaseFarOver)))
      end
      c.cop:SetSpeedCap(cap)
      copSteerStats.chaseCapped = (copSteerStats.chaseCapped or 0) + 1
    end
  end
end

-- On foot with copSight: cops only know where you are while one sees you
-- (copsight.lua). Needs SetChaseTarget (modtown hook) to send them to the
-- last known position; without it the old rule applies.
-- In a car with carSight the same (escape-tuning): unseen, they go where
-- they last saw the car.
local function sightMode()
  local want = (P.onFoot() and cfg.copSight and cfg.copsChaseOnFoot) or (not P.onFoot() and cfg.carSight)
  if not want then return false end
  if copHook == nil and AIMAP.NumPolice > 0 then hasCopHook(AIMAP:Police(0)) end
  return copHook == true
end

-- Call every cop off and have them ignore the player for a while.
local function clearWanted(message)
  forEachCop(function(i, cop)
    if copHook then pcall(function() cop:ClearChaseTarget(); cop:ClearSpeedCap() end) end
    if cop.InPursuit then cop:CancelPursuit(); cop:StopSiren() end
    cop.ChasePlayers = false
    copsCooling[i] = cfg.copCooldown
    if copRange[i] then cop.ChaseRange = copRange[i]; copRange[i] = nil end
  end)
  wanted, heat, calmFor, bustedFor, copProgress, copBackupOf = 0, 0, 0, 0, {}, {}
  justSent = {}
  copsight.stop()
  copblock.release("wanted cleared")
  copunstick.chaseOver()
  log("wanted cleared: %s", message)
  hudMessage(message, 3.0, "event", "wanted")
end

function copsCoolingEnd()
  for i in pairs(copsCooling) do
    local cop = AIMAP:Police(i)
    if cop and not P.copStolen()[i] then cop.ChasePlayers = true end
  end
  copsCooling = {}
end

-- Is the player sitting still, not trying to get away? On foot: not
-- walking. In a car: slow, or not pressing throttle/reverse. The cops' own
-- AI drives into a stopped car (FollowPerpetrator aims at the car itself
-- with "avoid players" off) and shoves it along at 5-25 m/s for as long as
-- they're on it, so the car's speed alone says nothing about the player.
local function playerStill()
  if P.onFoot() then return P.moving() == nil end
  -- (chase-fixes) gone nowhere for a while: still, whatever the wheels do
  -- (wedged against a wall with the throttle held, chasefix.lua)
  if M.chasefix.carStill() then return true end
  local speed = carSpeed(Player.Car)
  if speed < cfg.bustSpeed then return true end
  -- (coasting fast isn't sitting still: off the throttle at 20 m/s ran the
  -- bust timer with a cop alongside, stars_run. Cops braking / ram-capping
  -- on a car nobody drives keep a shove under this.)
  if cfg.bustCoastSpeed and speed >= cfg.bustCoastSpeed then return false end
  local inp = readInput()
  return (inp.throttle or 0) < 0.1 and (inp.brake or 0) < 0.1
end

-- Send cop `c` ({ i, cop, d }) after the player's car. A cop gives up
-- beyond its own ChaseRange (250 m in the stock cities); widen it while it
-- chases us, or a far recruit drops out the next frame (restored in
-- clearWanted). ChaseVehicle can refuse (chaser limit, wrecked cop); it then
-- leaves the cop without a target car, and StartSiren reads that target: a
-- null-pointer crash (seen in London). Only sound accepted chases.
--
-- Backup (more cops than MaximumCopsLimit, at higher stars): the police
-- force lets only that many cops (3) register on one perp car, and Lua
-- can't change the limit (aiPoliceForce::s_MaxCops is read from mm2hook.ini
-- once). But it keeps 16 perps of 3 cops each, and a cop given a chase
-- target (modtown hook SetChaseTarget) drives to that point whatever car it
-- follows. So a backup cop is registered on the car of a cop that already
-- chases you (ChaseVehicle(thatCop.Car)) and is sent to you every frame
-- (steerCops; c.backup). If its target ever lapses it follows that cop car,
-- which is chasing you anyway.
local function policeForceChasers(car)
  local ok, n = pcall(function() return AIMAP.PoliceForce:GetNumChasers(car) end)
  return ok and tonumber(n) or 0
end

-- a chasing cop (not a backup one, not `notI`) whose car has room for
-- another chaser: index and cop, or nil
-- (more-cops, copBackupChain) with no such cop, a backup cop's car will do:
-- 3 cops on your car with 3 backup each was the most there could be (12),
-- and one of the three dropping out took its room with it
local function backupPerp(notI)
  local limit = maxChasers()
  local found, foundCop, chain, chainCop = nil, nil, nil, nil
  forEachCop(function(i, cop)
    if found or i == notI or not cop.InPursuit or cop.IsDamagedOut then return end
    if policeForceChasers(cop.Car) >= limit then return end
    if not copBackupOf[i] then found, foundCop = i, cop
    elseif not chain and cfg.copBackupChain and copBackupOf[i] ~= notI then chain, chainCop = i, cop end
  end)
  if found then return found, foundCop end
  return chain, chainCop
end

local function sendCop(c, range, backup)
  local cop = c.cop
  local perpCar, perpI = Player.Car, nil
  copBackupOf[c.i] = nil
  if backup then
    local pi, pcop = backupPerp(c.i)
    if not pi then return false, "no perp" end
    perpCar, perpI = pcop.Car, pi
  end
  if not copRange[c.i] then copRange[c.i] = cop.ChaseRange end
  cop.ChaseRange = math.max(copRange[c.i], range + 100, c.d + 100)
  wantedStats.tries = wantedStats.tries + 1
  if cop:ChaseVehicle(perpCar) and cop.FollowedCar ~= nil then
    wantedStats.accepted = wantedStats.accepted + 1
    copBackupOf[c.i] = perpI
    if backup then
      wantedStats.backup = wantedStats.backup + 1
      -- straight to you from the first frame
      pcall(function() cop:SetChaseTarget(playerPosition()) end)
      log("cop #%d sent as backup (registered on cop #%d's car), %.0f m off", c.i, perpI, c.d)
    elseif P.onFoot() and tonumber(cfg.copChaseRangeFoot) then
      -- (foot-chase-4, copChaseRangeFoot) on foot: to you from the first
      -- frame. Until its first chase target the hook measures ChaseRange
      -- to the car it follows, your parked car: 686 m off, every cop sent
      -- was dropped the next frame (pt30_rechase to=nobust_far)
      pcall(function() cop:SetChaseTarget(playerPosition()) end)
    end
    -- (a cop out of the chase the next frame: logged once, wantedStats.quickDrop)
    local cp = cop.Car.Instance:GetMatrix():GetRow(3)
    justSent[c.i] = { t = os.clock(), d = c.d, carD = flat2(cp, Player.Car.Instance:GetMatrix():GetRow(3)),
                      range = cop.ChaseRange }
    cop:StartSiren()
    return true
  end
  cop.ChaseRange = copRange[c.i]
  copRange[c.i] = nil
  -- (more-cops) why: a refused cop used to be tried again every pass, and
  -- as backup it ended the pass (the 5-star count stuck at 3-5)
  wantedStats.refused = (wantedStats.refused or 0) + 1
  if wantedStats.refused <= 10 then
    log("cop #%d refused the chase (%s, PoliceState %s, %.0f m off)", c.i, backup and "backup" or "your car",
        tostring(cop.PoliceState), c.d)
  end
  return false
end

-- copsight: re-send a cop it found wedged (CancelPursuit + a fresh
-- ChaseVehicle, as for a cop stalled near a still player below), or
-- (drop) call it off for the cool-down so another one is recruited
function resendCop(c, drop)
  c.cop:CancelPursuit()
  if drop then
    pcall(function() c.cop:ClearChaseTarget(); c.cop:ClearSpeedCap() end)
    c.cop:StopSiren()
    c.cop.ChasePlayers = false
    copsCooling[c.i] = cfg.copCooldown
    if copRange[c.i] then c.cop.ChaseRange = copRange[c.i]; copRange[c.i] = nil end
    wantedStats.dropped = (wantedStats.dropped or 0) + 1
    log("cop #%d dropped by copsight (wedged)", c.i)
    -- (cop-unstick) ...and moved to a lane once out of your view
    copunstick.dropped(c)
    return
  end
  local ok = sendCop(c, chaseRange, c.backup)
  wantedStats.resent = wantedStats.resent + 1
  log("cop #%d re-sent by copsight (%s)", c.i, tostring(ok))
end

-- (cop-unstick) what copunstick.lua needs of the chase's bookkeeping
local function unstickDeps()
  return {
    forEachCarNear = forEachCarNear,
    stolen = function(i) return P.copStolen()[i] ~= nil end,
    -- out of the chase for now (as copsight's drop): another is recruited
    release = function(c)
      pcall(function() c.cop:ClearChaseTarget(); c.cop:ClearSpeedCap() end)
      if c.cop.InPursuit then c.cop:CancelPursuit() end
      pcall(function() c.cop:StopSiren() end)
      c.cop.ChasePlayers = false
      copsCooling[c.i] = cfg.copCooldown
      if copRange[c.i] then c.cop.ChaseRange = copRange[c.i]; copRange[c.i] = nil end
      copBackupOf[c.i] = nil
    end,
    -- not recruited while it waits to be moved
    hold = function(i) copsCooling[i] = math.max(copsCooling[i] or 0, 1.0) end,
    -- moved: back on duty (keepCool: its cool-down runs out first)
    rejoin = function(i, cop, keepCool)
      if keepCool then return end
      copsCooling[i] = nil
      if not P.copStolen()[i] then cop.ChasePlayers = true end
    end,
    -- moved while chasing (Reset left it idle): after you again at once
    resend = function(c)
      copBackupOf[c.i] = nil
      local ok = sendCop(c, chaseRange, c.backup)
      wantedStats.unstuck = (wantedStats.unstuck or 0) + 1
      log("cop #%d back in the chase after being moved (%s)", c.i, tostring(ok))
    end,
    -- its per-cop chase state starts over
    forget = function(i)
      copsight.forget(i)
      copProgress[i], footShadow[i], footSide[i] = nil, nil, nil
    end,
  }
end

local function updateWanted(dt)
  -- (chase-fixes) where the car has been (still by displacement), the
  -- game's resets of it (no bust just after one): chasefix.lua
  M.chasefix.update(dt, not P.onFoot(), (not P.onFoot()) and Player.Car.Instance:GetMatrix():GetRow(3) or nil,
                    world.carWaterStats().resets)
  -- cops whose cool-down is over go back to normal duty
  for i, left in pairs(copsCooling) do
    left = left - dt
    if left <= 0 then
      local cop = AIMAP:Police(i)
      if cop and not P.copStolen()[i] then cop.ChasePlayers = true end
      copsCooling[i] = nil
    else
      copsCooling[i] = left
    end
  end
  -- (cop-unstick) stuck cops called off in your view: moved once out of it
  copunstick.tick(dt, playerPosition(), wanted > 0)
  -- (play-test 24) At 0 stars the game's own police still chase you for its
  -- own traffic offences (DetectPerpetrator: speeding, the wrong way or
  -- reversing in a cop's view, off the road). The stars don't know of such
  -- a chase, so nothing ended it: no bust, no escape, and the cop stays
  -- inside its 250 m ChaseRange. It rammed you, then sat beside you with
  -- its siren on for minutes while traffic stayed pulled over for it. Those
  -- offences aren't crimes here (a ram at copRamSpeed+ is: cop_ram, stars),
  -- so after stockChaseEnd s the cop is called off and cools down.
  if wanted == 0 then
    local sc = wantedStats.stockChase or {}
    wantedStats.stockChase = sc
    local limit = cfg.stockChaseEnd
    if limit and limit >= 0 then
      local carAt = Player.Car.Instance:GetMatrix():GetRow(3)
      forEachCop(function(i, cop)
        local fc = cop.InPursuit and cop.FollowedCar or nil
        local onYou = false
        if fc ~= nil then
          local ok, d = pcall(function() return fc:GetICS():GetPosition():Dist(carAt) end)
          onYou = ok and d < 1.0
        end
        if not onYou then sc[i] = nil return end
        sc[i] = (sc[i] or 0) + dt
        if sc[i] >= limit then
          sc[i] = nil
          if copHook then pcall(function() cop:ClearChaseTarget(); cop:ClearSpeedCap() end) end
          cop:CancelPursuit()
          pcall(function() cop:StopSiren() end)
          cop.ChasePlayers = false
          copsCooling[i] = cfg.stockChaseCooldown or cfg.copCooldown
          if copRange[i] then cop.ChaseRange = copRange[i]; copRange[i] = nil end
          wantedStats.stockEnded = (wantedStats.stockEnded or 0) + 1
          log("cop #%d: the game's own chase at 0 stars called off after %.1f s", i, limit)
        end
      end)
    end
    return
  end
  wantedStats.stockChase = nil

  local here = playerPosition()
  -- (pt27-fixes) your velocity on foot (smoothed over ~0.3 s; a jump of
  -- 5 m+ in a frame, a teleport, starts over)
  if P.onFoot() and footLast and dt > 0 and flat2(here, footLast) < 5 then
    local k = math.min(1, dt / 0.3)
    local vx, vz = (here.x - footLast.x) / dt, (here.z - footLast.z) / dt
    footVel = footVel or { x = 0, z = 0 }
    footVel.x, footVel.z = footVel.x + (vx - footVel.x) * k, footVel.z + (vz - footVel.z) * k
  else
    footVel = nil
  end
  footLast = P.onFoot() and v(here.x, here.y, here.z) or nil
  local still = playerStill()
  local range = perStar(cfg.alertRange)
  chaseRange = range
  recruitIn = recruitIn - dt
  local nearest, chasing, idle, chasers = math.huge, 0, {}, {}
  local nowC = os.clock()
  forEachCop(function(i, cop)
    local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(here)
    -- (foot-chase-4) a cop sent in the last 2 s that is out of the chase again
    local js = justSent[i]
    if js and (cop.InPursuit and nowC - js.t > 2) then justSent[i] = nil end
    if js and not cop.InPursuit then
      justSent[i] = nil
      wantedStats.quickDrop = (wantedStats.quickDrop or 0) + 1
      if (wantedStats.quickDrop or 0) <= 20 then
        log("cop #%d out of the chase %.1f s after being sent (%.0f m from you, %.0f m from your car, ChaseRange %.0f; %s)",
            i, nowC - js.t, js.d, js.carD, js.range, P.onFoot() and "on foot" or "in the car")
      end
    end
    if cop.InPursuit then
      chasing = chasing + 1
      if d < nearest then nearest = d end
      chasers[#chasers + 1] = { i = i, cop = cop, d = d, backup = copBackupOf[i] ~= nil }
    else
      copBackupOf[i] = nil
      -- (more-cops, copSkipOut) not one put out of action without being
      -- wrecked: in the water (PoliceState 12, Incapacitated) it refuses
      -- every chase, and was tried first every pass (sf cop #0, 100 m off)
      if not copsCooling[i] and not cop.IsDamagedOut and d < cfg.dispatchRange
         and not (cfg.copSkipOut and cop.PoliceState == 12) then
        table.insert(idle, { i = i, cop = cop, d = d })
      end
    end
  end)
  -- nobody left who could come for us (all wrecked or cooling down)
  local noneLeft = chasing == 0 and #idle == 0
  if recruitIn <= 0 then
    wantedStats.passes = wantedStats.passes + 1
    -- Nearest first, and only up to the limit: recruiting past it is
    -- refused, and far cops taking the slots kept the near ones out.
    table.sort(idle, function(a, b) return a.d < b.d end)
    local hookLimit = maxChasers()
    local limit = hookLimit
    -- stars: starCops per star; past the hook's limit as backup (needs
    -- SetChaseTarget, modtown hook)
    local canBackup = false
    if starsOn() then
      -- (a roadblock's cars count inside the most the city has at once)
      limit = math.min(perStar(cfg.starCops), perStar(cfg.starCops, 5) - M.heat.blockCars())
      if copHook == nil and AIMAP.NumPolice > 0 then hasCopHook(AIMAP:Police(0)) end
      canBackup = cfg.copBackup and copHook == true
      if not canBackup then limit = math.min(limit, hookLimit) end
    end
    local onPlayer = policeForceChasers(Player.Car)
    -- (more-cops, copReinforceRange) while a cop sees you (or without cop
    -- sight) and the star's count isn't reached, cops this far off come too:
    -- sf has 7 cops within 850 m of the open road, London 9
    local reach = range
    local rr = starsOn() and tonumber(perStar(cfg.copReinforceRange)) or nil
    if rr and rr > range and chasing > 0 and chasing < limit and (not copsight.isActive() or copsight.state().seen) then
      reach = rr
    end
    for _, c in ipairs(idle) do
      if chasing >= limit then break end
      -- in range, or (dispatch) the nearest one when nobody chases a
      -- player who sits still: otherwise you "lost the cops" in places
      -- with no cop within range (London) without having moved
      local dispatch = c.d >= reach and chasing == 0 and still
      if c.d >= reach and not dispatch then break end
      local backup = canBackup and onPlayer >= hookLimit
      local ok, why = sendCop(c, range, backup)
      if ok then
        if c.d >= range and not dispatch then
          wantedStats.reinforced = (wantedStats.reinforced or 0) + 1
          log("cop #%d sent from %.0f m (reinforcement, %d chasing)", c.i, c.d, chasing + 1)
        end
        chasing = chasing + 1
        if not backup then onPlayer = onPlayer + 1 end
        if c.d < nearest then nearest = c.d end
        if dispatch then
          wantedStats.dispatched = wantedStats.dispatched + 1
          log("dispatched cop #%d from %.0f m", c.i, c.d)
        end
      elseif backup and (why == "no perp" or not cfg.copRefusedGoOn) then
        break -- (no chasing cop's car to register on yet)
      end
    end
  end
  if recruitIn <= 0 then recruitIn = 1.0 end
  -- (foot-cops) an officer gets out of a cop stopped near you
  footcop.tag(dt, chasers, here, wanted)
  -- on foot: cops go where they last saw you (copsight.lua)
  local sight = sightMode()
  if sight then
    if not copsight.isActive() then copsight.start(here) end
    local opts = nil
    if not P.onFoot() then
      opts = { range = perStar(cfg.carSightRange), targetHeight = cfg.carSightTargetHeight,
               spotRange = cfg.carSpotRange and perStar(cfg.carSpotRange) or nil, always = cfg.carSightAlways }
      -- (chase-fixes) sitting still where they last saw you doesn't count
      -- towards losing them by sight, as for the distance rule below: the
      -- count holds until you've moved carSightStillAway m off that spot
      local lkp = copsight.state().lkp
      if cfg.carSightStillHold and still and not noneLeft and lkp
         and math.sqrt((here.x - lkp.x) ^ 2 + (here.z - lkp.z) ^ 2) < (cfg.carSightStillAway or 40) then
        opts.holdLost = true
      end
    end
    copsight.update(dt, here, chasers, still, noneLeft, opts)
  elseif copsight.isActive() then
    copsight.stop()
  end
  steerDt = dt
  steerCops(chasers, here)
  -- (cop-unstick) a chasing cop going nowhere for copUnstickTime s while
  -- trying to: moved to a lane out of your view (copunstick.lua)
  copunstick.update(dt, chasers, here)

  -- Chasing cops get stuck (backing up and re-routing in a loop, seen
  -- ~180 m off for 10 s+). While the player sits still, re-send any that
  -- haven't got 10 m closer for a while: a fresh ChaseVehicle routes anew.
  -- (On foot with copSight they're sent where they last saw you, not to
  -- you, so getting closer to you isn't the measure: copsight re-routes.)
  local ownStall = sight and P.onFoot() and cfg.sightReroute
  for _, c in ipairs(chasers) do
    local p = copProgress[c.i]
    if ownStall or not still or c.officer or c.d <= cfg.bustDistance then
      copProgress[c.i] = nil
    elseif not p or c.d < p.best - 10 then
      copProgress[c.i] = { best = c.d, t = 0 }
    else
      p.t = p.t + dt
      if p.t >= cfg.copStallTime then
        c.cop:CancelPursuit()
        local ok = sendCop(c, range, c.backup)
        wantedStats.resent = wantedStats.resent + 1
        log("cop #%d stalled %.0f m off: re-sent (%s)", c.i, c.d, tostring(ok))
        copProgress[c.i] = { best = c.d, t = 0 }
      end
    end
  end

  -- lose them: no chasing cop near while you keep moving. Sitting still
  -- doesn't count (it holds the count): cops that are slow to arrive, or
  -- stuck, used to let a parked player "lose" them without moving.
  -- (more stars: longer / farther, escapeScale)
  local escape = starScale(cfg.escapeScale)
  if sight and P.onFoot() then
    -- on foot: unseen long enough after they searched where you were
    -- (foot-chase-3) ...and unseen at least sightLoseMinUnseen s x escapeScale
    -- in all: arriving unseen at London's park, the search had started on
    -- the way and they were lost 3-5 s after you got there. nil: no minimum
    local minUnseen = (tonumber(cfg.sightLoseMinUnseen) or 0) * escape
    if copsight.lost(cfg.sightLoseTime * escape) and copsight.state().unseenFor >= minUnseen then
      wantedStats.lostBy = "sight (on foot)"; clearWanted("You lost the cops") return
    end
  else
    -- in a car: out of sight (carSight) long enough after they searched,
    -- with nobody close...
    -- (only once a cop has had you in sight: never seen, the distance rule)
    -- (M.heat.need: less once you've changed cars unseen)
    if sight and copsight.everSeen() and copsight.lost(M.heat.need(cfg.carSightLoseTime * escape, "sight"))
       and nearest > (cfg.carSightMinDistance or 0) then
      wantedStats.lostBy = "sight (car)"
      clearWanted("You lost the cops")
      return
    end
    -- ...or far from every chasing cop long enough
    if nearest > cfg.escapeDistance * starScale(cfg.escapeDistanceScale or cfg.escapeScale) then
      if not still or noneLeft then calmFor = calmFor + dt end
      if calmFor >= M.heat.need(cfg.escapeTime * escape, "calm") then wantedStats.lostBy = "distance"; clearWanted("You lost the cops") return end
    elseif cfg.calmDecay and nearest >= (cfg.calmResetDistance or 0) then
      -- a cop back inside the distance: the count runs down, not to 0
      calmFor = math.max(0, calmFor - dt * cfg.calmDecay)
    else
      calmFor = 0
    end
  end

  -- busted: a cop right on us while we sit still (or are on foot). On foot
  -- while you move only a cop right on you counts, slowly
  -- (bustDistanceFootMoving / bustFootMovingRate); in a slow car while
  -- you press throttle or reverse (pinned, at a wall) at bustStruggleRate.
  local stopped = P.onFoot() or still
  local bustD, bustRate = cfg.bustDistance, 1.0
  if P.onFoot() then
    bustD = cfg.bustDistanceFoot
    if not still then
      bustD, bustRate = cfg.bustDistanceFootMoving or bustD, cfg.bustFootMovingRate or 1.0
    end
  elseif still and carSpeed(Player.Car) < cfg.bustSpeed and not M.chasefix.carStill() then
    -- (chase-fixes: a car that has gone nowhere for stillWindow s is
    -- caught at the full rate, wheels spinning or not)
    local inp = readInput()
    if (inp.throttle or 0) >= 0.1 or (inp.brake or 0) >= 0.1 then bustRate = cfg.bustStruggleRate or 1.0 end
  end
  wantedStats.bustRate, wantedStats.still = bustRate, still
  -- (chase-fixes) just after the game put the car back (its water reset,
  -- maybe on a kerb beside the cops): no bust starts for bustResetGrace s
  if not P.onFoot() and M.chasefix.graceLeft() > 0 then stopped, bustedFor = false, 0 end
  -- (play-fixes-6, play-test 27) nor while the car is in the water or
  -- tipped over it (nose-down off the sf pier's end, before the reset)
  if not P.onFoot() and cfg.bustWaterPause ~= false and world.carOverWater(Player.Car) then
    if stopped and nearest < bustD then wantedStats.waterPaused = (wantedStats.waterPaused or 0) + dt end
    stopped, bustedFor = false, 0
  end
  -- (foot-chase-3) on foot and moving, a close-in cop (steered alongside
  -- you at your speed) counts out to bustDistanceFootAlong m: it pulls up
  -- 3 m beside you and its centre sat 5-8 m off, in and out of the 7 m
  -- (pt27_foot_open), and the timer runs at bustFootAlongRate then (a
  -- sprinting man with it beside him for 6 s got to 1.25 of 2.0 at 0.35/s
  -- and ran off the plaza). nil: bustDistanceFootMoving for it too
  local inBust = nearest < bustD
  if P.onFoot() and not still and cfg.bustDistanceFootAlong then
    for _, c in ipairs(chasers) do
      if c.footClose and c.d < cfg.bustDistanceFootAlong then
        inBust = true
        bustRate = math.max(bustRate, tonumber(cfg.bustFootAlongRate) or bustRate)
      end
    end
  end
  -- (foot-cops) the officer on foot within footCopBust m of you: the same
  -- timer, at the full rate when you stand, footCopBustRate when you run
  local officerD = P.onFoot() and footcop.reach(here) or nil
  if officerD and officerD < (cfg.footCopBust or 2.5) then
    inBust = true
    if not still then bustRate = math.max(bustRate, cfg.footCopBustRate or 0.6) end
  end
  -- (gta-hud) shooting it out on foot: somebody has to reach you first (outcome.lua)
  local fair = M.outcome.fairBust(dt, wanted, chasers, here, officerD)
  if fair ~= nil then inBust, bustRate = fair, still and 1.0 or (cfg.footCopBustRate or 0.6) end
  wantedStats.bustRate = bustRate
  -- (the store: out of the door with the bag)
  if P.onFoot() and M.chasefix.footGraceLeft() > 0 then inBust, bustedFor = false, 0 end
  if inBust and stopped then
    bustedFor = bustedFor + dt * bustRate
    if bustedFor >= cfg.bustTime * starScale(cfg.bustTimeScale) then
      clearWanted("BUSTED!")
      P.setRespawn({ kind = "busted", t = 0 })
      return
    end
  else
    -- (foot-chase-3) on foot with a cop that sees you still close by, the
    -- timer runs down at bustFootDecay, not 1/s: a cop keeping pace beside
    -- a straight runner slipped out of bustDistanceFootMoving now and then
    -- and the 0.35/s timer was gone again (1.96 of 2.0, still wanted,
    -- pt27_foot_open). Breaking away past bustFootDecayNear m, or out of
    -- its sight, still clears it at 1/s. nil: 1/s (the old way)
    local decay = 1.0
    if P.onFoot() and cfg.bustFootDecay and math.min(nearest, officerD or math.huge) < (cfg.bustFootDecayNear or 15)
       and (not copsight.isActive() or copsight.state().seen) then
      decay = cfg.bustFootDecay
    end
    wantedStats.bustDecay = decay
    bustedFor = math.max(0, bustedFor - dt * decay)
  end

  -- a long chase makes it worse
  -- (pt27-fixes, play-test 27) only while they're on to you: a cop sees you
  -- (copsight) or a chasing cop is within starChaseNear m. It used to count
  -- every second at a level, so hidden and alone (no cop within 300 m,
  -- unseen 15-40 s) "Still running" still added a star, and any escape
  -- over starEvery s ended a level up. The count holds while they aren't.
  -- starNeedsChase false: every second counts (the old way)
  local onYou = true
  if cfg.starNeedsChase ~= false then
    local seenNow = copsight.isActive() and copsight.state().seen
    onYou = nearest < (cfg.starChaseNear or 60) or seenNow
    -- (foot-chase-3) on foot, unseen, deep off the road network: a cop
    -- waiting at the road's edge isn't on to you (hidden in the sf pool, a
    -- cop parked 25 m off at the plaza's edge added a star, 2 -> 3)
    if onYou and not seenNow and cfg.starHiddenDeep and P.onFoot()
       and copsight.roadDistance(here) >= (cfg.sightDeepOffRoad or 28) then
      onYou = false
    end
  end
  wantedStats.chaseTime, wantedStats.chaseOnYou = chaseTime, onYou
  if onYou then chaseTime = chaseTime + dt end
  if chaseTime >= cfg.starEvery and wanted < math.min(maxStars(), cfg.chaseStarsMax or 3) then raiseWanted("Still running") end
end

-------------------------------------------------------------------------------
-- for main.lua and the other features
-------------------------------------------------------------------------------
-- a level starts (main.lua onStateBegin)
function W.reset()
  wanted, calmFor, bustedFor, chaseTime, recruitIn, copsCooling, copRange, copProgress = 0, 0, 0, 0, 0, {}, {}, {}
  heat, copBackupOf, crimeLast, starsShown, starsHudIn = 0, {}, {}, nil, 0
  crimeWatch = { vel = nil, dmg = nil, peds = nil, pedScanIn = 0, pedHit = {},
                 pedHits = { ours = 0, others = 0, slow = 0, notDriven = 0 } }
  pedStateOk = nil
  footVel, footLast, footShadow, footSide = nil, nil, {}, {}
  justSent, standCache = {}, {}
  copunstick.init(cfg, log, unstickDeps())
  copunstick.reset()
end

-- a cop whose car is being stolen (main.lua retireCop): out of the chase's
-- bookkeeping
function W.forgetCop(i, cop)
  copsCooling[i], copProgress[i], copBackupOf[i] = nil, nil, nil
  if copRange[i] then cop.ChaseRange = copRange[i]; copRange[i] = nil end
  -- backup cops registered on its car follow that car: call them off (they
  -- are recruited anew on a chasing cop's car)
  for j, perp in pairs(copBackupOf) do
    if perp == i then
      local o = AIMAP:Police(j)
      if o and o.InPursuit then o:CancelPursuit(); pcall(function() o:StopSiren() end) end
      copBackupOf[j] = nil
    end
  end
end

-- one star less (a respray); the last one calls the cops off as losing them does
function W.lowerStars(message)
  if wanted <= 1 then
    if wanted > 0 then wantedStats.lostBy = "respray"; clearWanted(message) end
    return 0
  end
  wanted = wanted - 1
  heat = math.min(heat, cfg.starHeat[wanted] or heat)
  chaseTime, recruitIn = 0, 0
  log("wanted %d (respray), heat %.0f", wanted, heat)
  hudMessage(message, 3.0)
  showStars(true)
  return wanted
end

-- the wanted level's rules right now (for tests and other mods)
function W.info()
  return { stars = wanted, heat = heat, maxStars = maxStars(), starsOn = starsOn(), hud = starsShown,
           cops = starsOn() and perStar(cfg.starCops) or maxChasers(), alertRange = perStar(cfg.alertRange),
           ram = starsOn() and not P.onFoot() and wanted >= (cfg.copRamFrom or 99),
           escapeTime = cfg.escapeTime * starScale(cfg.escapeScale),
           escapeDistance = cfg.escapeDistance * starScale(cfg.escapeDistanceScale or cfg.escapeScale),
           sightLoseTime = cfg.sightLoseTime * starScale(cfg.escapeScale),
           bustTime = cfg.bustTime * starScale(cfg.bustTimeScale), calmFor = calmFor, backupOf = copBackupOf,
           bustedFor = bustedFor, bustRate = wantedStats.bustRate or 1.0, lostBy = wantedStats.lostBy,
           carSightLoseTime = (cfg.carSightLoseTime or 0) * starScale(cfg.escapeScale),
           still = wantedStats.still, moved = M.chasefix.moved(), grace = M.chasefix.graceLeft(),
           graceStats = M.chasefix.stats(),
           waterPaused = wantedStats.waterPaused or 0, overWater = world.carOverWater(Player.Car),
           chaseTime = chaseTime, chaseOnYou = wantedStats.chaseOnYou, footSpeed = footVel and math.sqrt(footVel.x ^ 2 + footVel.z ^ 2) or 0,
           sight = copsight.isActive() and copsight.status() or "off" }
end

-- the escape right now (heat.lua): seen, everSeen, unseenFor, lostFor, calmFor,
-- progress = 0..1 of the count nearest its end (always the same table)
local esc = {}
function W.escape()
  local escape, on = starScale(cfg.escapeScale), copsight.isActive()
  esc.calmFor, esc.lostFor, esc.unseenFor = calmFor, 0, calmFor
  esc.seen, esc.everSeen = calmFor <= 0, true
  esc.progress = calmFor / math.max(0.1, M.heat.need(cfg.escapeTime * escape, "calm"))
  if not on then return esc end
  local st, p = copsight.state(), 0
  if P.onFoot() then
    p = st.lostFor / math.max(0.1, cfg.sightLoseTime * escape)
    local most = (tonumber(cfg.sightLoseMinUnseen) or 0) * escape
    if most > 0 then p = math.min(p, st.unseenFor / most) end
  else
    if copsight.everSeen() then p = st.lostFor / math.max(0.1, M.heat.need(cfg.carSightLoseTime * escape, "sight")) end
    p = math.max(p, esc.progress)
  end
  esc.seen, esc.everSeen, esc.unseenFor, esc.lostFor, esc.progress = st.seen, copsight.everSeen(), st.unseenFor, st.lostFor, p
  return esc
end

-- n of the chasing cops farthest from you, minD m or more off, sent home (a
-- roadblock's cars take their places in the cap: heat.lua). dry: only asks.
function W.callOffFar(n, minD, dry)
  local here, far = playerPosition(), {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.InPursuit then
      local d = cop.Car:GetICS():GetPosition():Dist(here)
      if d >= minD then far[#far + 1] = { i = i, cop = cop, d = d } end
    end
  end
  if #far < n then return false end
  if dry then return true end
  table.sort(far, function(a, b) return a.d > b.d end)
  for k = 1, n do
    if copHook then pcall(function() far[k].cop:ClearChaseTarget(); far[k].cop:ClearSpeedCap() end) end
    far[k].cop:CancelPursuit()
    pcall(function() far[k].cop:StopSiren() end)
    log("cop #%d called off at %.0f m: a roadblock takes its place", far[k].i, far[k].d)
  end
  return true
end

W.wanted = function() return wanted end
W.heat = function() return heat end
W.calmFor = function() return calmFor end
W.stats = function() return wantedStats end
W.crimes = function() return crimeLog end
W.crimeStats = function() return crimeStats, crimeWatch end
W.copSteerStats = function() return copSteerStats, copHook end
W.maxStars = maxStars
W.setStars = setStars
W.raiseWanted = raiseWanted
W.crime = crime
W.clearWanted = clearWanted
W.resendCop = resendCop
W.unstick = copunstick
W.update = updateWanted
W.updateCrimeWatch = updateCrimeWatch
W.updateStarsHud = updateStarsHud

return W
