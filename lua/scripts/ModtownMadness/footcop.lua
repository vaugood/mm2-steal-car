-- Modtown Madness 2: a cop on foot (foot-cops branch, 2026-12-22, prototype)
--
-- While you're wanted and on foot, a chasing cop that has stopped near you
-- and sees you gets out: an officer (pedScriptedPed, the stock man in the
-- outfit footCopOutfit) appears at the driver's door and runs after you.
-- One officer at a time. His car is held where it is until he's back.
--
-- * Where he goes: straight to you over open flat ground, else along your
--   own trail (you walked it, so it has no walls in it). He only knows
--   where you are while a cop, or he, sees you (copsight.lua: he is a pair
--   of eyes for his car); unseen he runs to where you were last seen, looks
--   round, and goes back.
-- * Bust: wanted.lua's timer and message. Within footCopBust m he counts
--   like a cop car right on you (F.reach).
-- * He goes back to his car when he loses you, you get in a car, the chase
--   ends, he is footCopLeash m from it or footCopTime s out; gets in, and
--   the car drives on. Out of your sight he's put away at once. His car
--   stolen or wrecked: he stands by, and is put away out of your sight.
-- * A car driving into him knocks him down (the stock dive), he gets up.
--
-- main.lua calls init / reset per level and update every frame; wanted.lua
-- calls tag (who gets out, and which chaser is held) and reach.
-- Tunables: footCop* in config.lua.

local F = {}
local cfg, log = nil, function() end
local carjack = require("scripts/ModtownMadness/carjack")
local copsight = require("scripts/ModtownMadness/copsight")
local world = require("scripts/ModtownMadness/world")
local D = {}            -- main.lua's: onFoot(), wanted(), respawn(), stolen(), side(), forEachCarNear, carContact, parked()
local o = nil           -- the officer out: { i, cop, phase, t, life, pos, ... }
local entry = nil       -- his ped { p, name }
local keepAlive = {}    -- (never released: their level instance stays)
local waitIn = 0        -- s before the next one may get out
local stillFor = {}     -- cop index -> s its car has stood near you, seeing you
local crumbs = {}       -- your trail on foot: { x, y, z, t, known }
local stats = {}
local around = nil      -- car bodies near him, gathered once a frame while he's out
local hiddenSpot = Vector3(9000, -200, 9040)
local DIVE_MOVE_TIME, DIVE_TOTAL_TIME = 34 / 30, (24 + 10 + 44) / 30  -- (as carjack.lua)

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function unit(x, z)
  local l = math.sqrt(x * x + z * z)
  if l < 1e-6 then return v(0, 0, 1) end
  return v(x / l, 0, z / l)
end
local function perStar(t, n)
  if type(t) ~= "table" then return t end
  return t[math.max(1, math.min(n, #t))]
end
-- the stock run of a ped model, m/s (the woman's is a fifth slower)
local function runOf(model) return (cfg.footCopRuns or {})[model] or 7.1 end
-- his part of the stock run, so that he runs footCopSpeed x as fast as you do
local function runScale(stars)
  local f = perStar(cfg.footCopSpeed, stars) or 1.0
  return f * runOf(D.you()) / runOf(cfg.footCopModel or "pedmodel_man")
end
local function carM(cop) return cop.Car.Instance:GetMatrix() end

function F.init(c, l, deps) cfg, log, D = c, l or log, deps or D end

local function newStats()
  return { out = 0, back = 0, away = 0, awaySeen = 0, falls = 0, lost = 0, leash = 0, stuck = 0, trail = 0, ran = 0, ranT = 0 }
end

function F.reset()
  o, entry, around, waitIn, stillFor, crumbs, stats = nil, nil, nil, 0, {}, {}, newStats()
end

-------------------------------------------------------------------------------
-- his ped
-------------------------------------------------------------------------------
local function takePed()
  if not entry then
    local t0 = os.clock()
    local p = pedScriptedPed()
    p:Init(cfg.footCopModel or "pedmodel_man")
    log("footcop: officer's ped made in %.0f ms", (os.clock() - t0) * 1000)
    if cfg.ownGroundSnap then pcall(function() p.SnapToGround = false end) end
    entry = { p = p }
    keepAlive[#keepAlive + 1] = p
  end
  pcall(function() entry.p.Variant = cfg.footCopOutfit or 0 end)
  return entry.p
end

local function release()
  if o and o.cop and not (D.stolen and D.stolen()[o.i]) then pcall(function() o.cop:ClearSpeedCap() end) end
end

local function putAway(why)
  if not o then return end
  if entry then entry.p:Stop(); entry.p:SetPosition(hiddenSpot); entry.p:Update() end
  release()
  log("footcop: officer of cop #%d put away (%s) after %.1f s, ran %.0f m", o.i, why, o.life, o.ran)
  stats.lastEnd = why
  stats.lastRan, stats.lastRanT = o.ran, o.ranT
  waitIn = cfg.footCopAgain or 6
  o, around = nil, nil
end
F.putAway = putAway

local function go(phase, why)
  if o.phase == phase then return end
  log("footcop: officer of cop #%d: %s -> %s%s", o.i, o.phase, phase, why and (" (" .. why .. ")") or "")
  o.phase, o.t, o.why = phase, 0, why
  o.goalIn, o.stuckT, o.mark = 0, 0, nil
end

-- traffic within 20 m of him: a sixteenth of it looked at each frame
local near, scanAt = {}, 0
local function scanTraffic()
  local n = AIMAP.NumAmbientVehicles
  if n == 0 then near = {} return end
  local first = scanAt
  local last = math.min(n - 1, first + math.floor(n / 16))
  scanAt = last + 1 >= n and 0 or last + 1
  local keep = {}
  for _, i in ipairs(near) do if (i < first or i > last) and i < n then keep[#keep + 1] = i end end
  for i = first, last do
    local amb = AIMAP:Vehicle(i)
    if amb and amb:GetMatrix():GetRow(3):Dist(o.pos) < 20 then keep[#keep + 1] = i end
  end
  near = keep
end

-- car bodies round `pos`: his own, yours, the ones you left, traffic and cops
local function gather(pos)
  local list = {}
  local function sized(m, s)
    if flat(m:GetRow(3), pos) < 9 then list[#list + 1] = { m = m, front = s.z / 2, back = s.z / 2, side = s.x / 2, speed = 0 } end
  end
  sized(Player.Car.Instance:GetMatrix(), Player.Car.CarSim.Size)
  for _, e in ipairs(D.parked()) do sized(e.car:GetICS():GetMatrix(), e.car.CarSim.Size) end
  -- (a police car being stolen, still there: forEachCarNear leaves it out)
  for i, r in pairs(D.stolen()) do
    local cop = not r.hidden and AIMAP:Police(i)
    if cop and cop.Car then sized(cop.Car.Instance:GetMatrix(), cop.Car.CarSim.Size) end
  end
  D.forEachCarNear(pos, 9, function(name, m, speed, front, back, side)
    -- (police: their real size, not main.lua's 4.8 x 2 m: he ran through a bonnet)
    local i = tonumber(string.match(name, "^police #(%d+)"))
    if i then local s = AIMAP:Police(i).Car.CarSim.Size; front, back, side = s.z / 2, s.z / 2, s.x / 2 end
    list[#list + 1] = { m = m, front = front, back = back, side = side, speed = speed, own = o ~= nil and i == o.i }
  end, o and near or nil)
  return list
end
local function bodies(pos, fn)
  for _, b in ipairs(around or gather(pos)) do fn(b.m, b.front, b.back, b.side, b.speed) end
end

-- `q` moved out of any car body it's in
local function pushOut(q)
  bodies(q, function(m, front, back, side)
    local dist, n = D.carContact(q, m, front, back, side)
    if dist and dist < cfg.pedRadius then q = q + n * (cfg.pedRadius - dist) end
  end)
  return q
end

-- the ground under p, no more than a step down or up from y: its height, or nil
local function ground(p, y)
  local up, down = cfg.footCopStepUp or 0.8, cfg.footCopStepDown or 1.2
  local hit = PHYS:Collide(v(p.x, y + up + 0.2, p.z), v(p.x, y - down, p.z))
  return hit and hit.Point.y or nil
end

local function open(pos, dir)
  local o1 = pos + v(0, cfg.wallCheckHeight, 0)
  if PHYS:Collide(o1, o1 + dir * cfg.wallCheckDistance) then return false end
  local low = pos + v(0, 0.45, 0)
  if PHYS:Collide(low, low + dir * 0.6) and not ground(pos + dir * 0.7, pos.y) then return false end
  return ground(pos + dir * 0.7, pos.y) ~= nil
end

-- the way to go towards `target`: round car bodies he touches, then off walls and drops
local function heading(target)
  local dir = unit(target.x - o.pos.x, target.z - o.pos.z)
  local want = dir
  local touch = cfg.pedRadius + cfg.carContactMargin + 0.15
  bodies(o.pos, function(m, front, back, side)
    local dist, n = D.carContact(o.pos, m, front, back, side)
    if dist and dist < touch then
      local into = dir.x * n.x + dir.z * n.z
      if into < 0 then
        local tx, tz = dir.x - n.x * into, dir.z - n.z * into
        if tx * tx + tz * tz < 0.35 then
          -- (nearly head on: along the side, the way that keeps going; kept for a while)
          if not o.round or o.life > o.roundTill then
            o.round = (want.x * -n.z + want.z * n.x) >= 0 and 1 or -1
          end
          o.roundTill = o.life + 1.5
          tx, tz = -n.z * o.round, n.x * o.round
        end
        dir = unit(tx + n.x * 0.15, tz + n.z * 0.15)
      end
    end
  end)
  for _, a in ipairs({ 0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6 }) do
    local c, s = math.cos(a), math.sin(a)
    local d = v(dir.x * c + dir.z * s, 0, -dir.x * s + dir.z * c)
    if open(o.pos, d) then return d end
  end
  return nil
end

-- one step at `scale` x the stock run (or the stock walk); false when boxed in
local function step(target, run, scale, dt)
  local p = entry.p
  local dir = heading(target)
  if not dir then
    if o.going then p:Stop(); o.going = false end
    p:Update()
    return false
  end
  p:TravelTo(o.pos + dir * 2.0, run)
  o.going = true
  p:Update()
  local m = p:GetMatrix():GetRow(3)
  local dx, dz = (m.x - o.pos.x) * scale, (m.z - o.pos.z) * scale
  local q = v(o.pos.x + dx, m.y, o.pos.z + dz)
  q = pushOut(q)
  -- (the ped turns in an arc, a car may push him: never through a wall)
  local up = v(0, cfg.wallCheckHeight, 0)
  if flat(q, o.pos) > 0.005 and PHYS:Collide(o.pos + up, q + up) then
    q = o.pos
    p:SetMatrix(carjack.faceMatrix(o.pos, dir))
  end
  carjack.place(p, q)
  local now = p:GetMatrix():GetRow(3)
  local moved = flat(now, o.pos)
  o.pos, o.dir = now, dir
  o.ran, o.ranT = o.ran + moved, o.ranT + dt
  return true
end

local function stand(face)
  local p = entry.p
  if o.going then p:Stop(); o.going = false end
  if face then
    local f = unit(face.x - o.pos.x, face.z - o.pos.z)
    if not o.dir or f.x * o.dir.x + f.z * o.dir.z < 0.96 then
      p:SetMatrix(carjack.faceMatrix(o.pos, f))
      carjack.place(p, o.pos)
      o.dir = f
    end
  end
  p:Update()
  local q = pushOut(o.pos)
  if flat(q, o.pos) > 0.01 then carjack.place(p, q); o.pos = p:GetMatrix():GetRow(3) end
end

-- the way round the cars standing between him and `target`: the first corner
-- to make for (nil: nothing in the way). Shortest way over the corners of
-- the bodies near him; two cars nearly touching leave no way between them.
local function roundCars(target)
  local from, boxes = o.pos, {}
  bodies(from, function(m, front, back, side, speed)
    if math.abs(speed or 0) < cfg.hitMinSpeed then
      local c, r, b = m:GetRow(3), unit(m:GetRow(0).x, m:GetRow(0).z), unit(m:GetRow(2).x, m:GetRow(2).z)
      boxes[#boxes + 1] = { x = c.x, z = c.z, rx = r.x, rz = r.z, bx = b.x, bz = b.z, side = side, len = math.max(front, back) }
    end
  end)
  if #boxes == 0 then return nil end
  local function hits(ax, az, bx, bz, grow)
    for _, k in ipairs(boxes) do
      local px, pz, dx, dz = ax - k.x, az - k.z, bx - ax, bz - az
      local t0, t1 = 0, 1
      for axis = 1, 2 do
        local ux, uz = k.rx, k.rz
        local e = k.side + grow
        if axis == 2 then ux, uz, e = k.bx, k.bz, k.len + grow end
        local p, d = px * ux + pz * uz, dx * ux + dz * uz
        if math.abs(d) < 1e-6 then
          if math.abs(p) > e then t0 = 2 end
        else
          local s0, s1 = (-e - p) / d, (e - p) / d
          if s0 > s1 then s0, s1 = s1, s0 end
          t0, t1 = math.max(t0, s0), math.min(t1, s1)
        end
      end
      if t0 < t1 then return true end
    end
    return false
  end
  local r = cfg.pedRadius - 0.05  -- (he's kept pedRadius off the bodies)
  if not hits(from.x, from.z, target.x, target.z, r) then return nil end
  local nodes = { { x = from.x, z = from.z, d = 0 } }
  for _, k in ipairs(boxes) do
    for _, s in ipairs({ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
      local e, l = s[1] * (k.side + cfg.pedRadius + 0.2), s[2] * (k.len + cfg.pedRadius + 0.2)
      local x, z = k.x + k.rx * e + k.bx * l, k.z + k.rz * e + k.bz * l
      if not hits(x, z, x + 0.01, z, r) then nodes[#nodes + 1] = { x = x, z = z, d = math.huge } end
    end
  end
  nodes[#nodes + 1] = { x = target.x, z = target.z, d = math.huge }
  local goal = nodes[#nodes]
  while true do
    local n = nil
    for _, q in ipairs(nodes) do if not q.done and q.d < (n and n.d or math.huge) then n = q end end
    if not n or n == goal then break end
    n.done = true
    for _, q in ipairs(nodes) do
      if not q.done then
        local d = n.d + math.sqrt((q.x - n.x) ^ 2 + (q.z - n.z) ^ 2)
        if d < q.d and not hits(n.x, n.z, q.x, q.z, r) then
          -- (his first leg, not into a wall either)
          local h = v(0, 1.0, 0)
          if n ~= nodes[1] or not PHYS:Collide(from + h, v(q.x, from.y, q.z) + h) then q.d, q.from = d, n end
        end
      end
    end
  end
  if goal.d == math.huge then return nil end
  local n = goal
  while n.from and n.from ~= nodes[1] do n = n.from end
  if n == goal then return nil end
  stats.round = (stats.round or 0) + 1
  return v(n.x, from.y, n.z)
end

-- can he run straight from a to b?
local function way(a, b)
  if flat(a, b) > 45 then return false end
  return (copsight.flatWay(a, b, cfg.footCopFlat or 1.5))
end

local function seenByYou(here)
  return carjack.seen(here, o.pos)
end

-------------------------------------------------------------------------------
-- where he runs
-------------------------------------------------------------------------------
-- the newest point of `list` he can run straight to (list: { x, y, z }), or nil
local function trailPoint(list, usable)
  local tries = 0
  local n = #list
  local gap = math.max(1, math.floor(n / 12))
  local k = n
  while k >= 1 and tries < 14 do
    local c = list[k]
    if usable == nil or usable(c) then
      tries = tries + 1
      if math.abs(c.y - o.pos.y) < 6 and flat(c, o.pos) < 45 then
        local h = v(0, 0.9, 0)
        if copsight.lineClear(o.pos + h, v(c.x, c.y, c.z) + h) then return k end
      end
    end
    k = k - gap
  end
  return nil
end

local function chaseGoal(goal, knownTill)
  if way(o.pos, goal) then o.follow = nil; return goal end
  local k = trailPoint(crumbs, function(c) return c.t <= knownTill end)
  if k then
    if not o.follow then stats.trail = stats.trail + 1 end
    o.follow = true
    -- (there already: the next one on)
    local c = crumbs[k]
    if flat(c, o.pos) < 1.0 and crumbs[k + 1] and crumbs[k + 1].t <= knownTill then c = crumbs[k + 1] end
    return v(c.x, c.y, c.z)
  end
  return goal
end

local function doorOf(cop)
  local s = cop.Car.CarSim.Size
  return (carjack.doorSpot(carM(cop), s.x / 2, o and o.side or D.side()))
end

local function backGoal(door)
  if way(o.pos, door) then return door end
  local k = trailPoint(o.path)  -- newest first: his own way out, walked backwards
  if k then
    for n = #o.path, k + 1, -1 do o.path[n] = nil end
    if flat(o.path[k], o.pos) < 1.2 and k > 1 then o.path[k] = nil; k = k - 1 end
    return v(o.path[k].x, o.path[k].y, o.path[k].z)
  end
  return door
end

-- not getting on for footCopStuck s: true
local function stuck(dt)
  if not o.mark or flat(o.mark, o.pos) > 1.0 then o.mark, o.stuckT = o.pos, 0; return false end
  o.stuckT = o.stuckT + dt
  return o.stuckT > (cfg.footCopStuck or 3)
end

-- a car driving into him: down he goes
local function knocked(dt)
  local hit = nil
  local function check(m, front, back, side, speed)
    if hit or math.abs(speed) < cfg.hitMinSpeed then return end
    local dist = D.carContact(o.pos, m, front, back, side)
    if dist and dist < cfg.pedRadius then hit = unit(m:GetRow(2).x * -speed, m:GetRow(2).z * -speed) end
  end
  for _, b in ipairs(around) do
    if not b.own then check(b.m, b.front, b.back, b.side, b.speed) end  -- (his own car, rolling to a stop, doesn't)
  end
  if not hit and not D.onFoot() then
    local m, s = Player.Car.Instance:GetMatrix(), Player.Car.CarSim.Size
    local vel = Player.Car:GetICS().Velocity
    check(m, s.z / 2, s.z / 2, s.x / 2, -(vel.x * m:GetRow(2).x + vel.z * m:GetRow(2).z))
  end
  if hit then F.knock(hit, "knocked down by a car") end
end

-- down he goes, along `hit` (flat unit), lying `lie` s longer than the dive;
-- he gets up and goes on with what he was doing (`after`: this instead)
function F.knock(hit, why, lie, after)
  stats.falls = stats.falls + 1
  local dist, at = 2.5, o.pos + v(0, cfg.wallCheckHeight, 0)
  local w = PHYS:Collide(at, at + hit * 3.0)
  if w then dist = math.max(0, w.NormalizedDistance * 3.0 - 0.5) end
  local p = entry.p
  p:Stop()
  p:SetMatrix(carjack.faceMatrix(o.pos, v(-hit.z, 0, hit.x)))
  carjack.place(p, o.pos)
  p:PlayAnimation("WALK_LDIVE", false)
  o.after, o.lie = after or o.phase, lie or 0
  o.from, o.away, o.dist, o.going, o.dir = o.pos, hit, dist, false, nil
  go("fall", why)
end

-- for gun.lua, on foot (footgun.lua): where he is and his car's index while
-- he can be shot at; a shot from (dirX, dirZ)'s other end: down he goes
function F.target() if o and o.phase ~= "fall" then return o.pos, o.i end end
function F.shot(dirX, dirZ)
  if not o or o.phase == "fall" then return false end
  o.shots = (o.shots or 0) + 1
  -- (had enough: back to his car)
  local quit = o.shots >= (cfg.footGunOfficerQuit or 3) and o.phase ~= "stand"
  F.knock(unit(dirX, dirZ), "shot", cfg.footGunOfficerDown or 0, quit and "back" or nil)
  return true
end

-------------------------------------------------------------------------------
-- every frame
-------------------------------------------------------------------------------
function F.update(dt, here)
  if not cfg then return end
  waitIn = math.max(0, waitIn - dt)
  -- your trail, while you're wanted on foot
  if D.onFoot() and D.wanted() > 0 and cfg.footCop then
    local last = crumbs[#crumbs]
    if last and flat(last, here) > 8 then crumbs, last = {}, nil end  -- (put somewhere else)
    if not last or flat(last, here) > 1.2 then
      crumbs[#crumbs + 1] = { x = here.x, y = here.y, z = here.z, t = os.clock() }
      if #crumbs > 90 then table.remove(crumbs, 1) end
    end
  elseif not o then crumbs = {} end
  if not o then return end

  if D.wanted() > o.stars then o.stars = D.wanted(); o.speed = runScale(o.stars) end
  local p, cop = entry.p, o.cop
  o.t, o.life = o.t + dt, o.life + dt
  local respawning = D.respawn()
  local dYou = flat(o.pos, here)
  -- you're somewhere else (a respawn, a drive): he's put away
  if (o.busted and not respawning) or dYou > (cfg.footCopForget or 90) then
    putAway(o.busted and "you were taken away" or "far from you")
    return
  end
  local gone = (D.stolen()[o.i] ~= nil) or cop.IsDamagedOut
  if gone and o.phase == "back" then go("stand", "no car to go back to") end
  if gone and o.phase == "chase" and not D.onFoot() then go("stand", "his car is gone") end
  if not D.stolen()[o.i] then pcall(function() cop:SetSpeedCap(0) end) end  -- (his car waits)

  scanTraffic()
  around = gather(o.pos)
  if o.phase ~= "fall" then knocked(dt) end
  if o.phase == "fall" then
    local k = math.min(1, o.t / DIVE_MOVE_TIME)
    carjack.place(p, o.from + o.away * (o.dist * (1 - (1 - k) * (1 - k))))
    -- (lying there: the animation stands still without Update)
    if o.t < DIVE_MOVE_TIME or o.t > DIVE_MOVE_TIME + o.lie then p:Update() end
    o.pos = p:GetMatrix():GetRow(3)
    if respawning and respawning.kind == "busted" then o.busted = true end
    if o.t >= DIVE_TOTAL_TIME + o.lie then p:Stop(); go(o.after == "fall" and "chase" or o.after, "up again") end
    return
  end
  if respawning then
    if respawning.kind == "busted" then o.busted = true end
    stand(here)
    return
  end

  -- his way back, when he needs it
  local lastP = o.path[#o.path]
  if o.phase ~= "back" and (not lastP or flat(lastP, o.pos) > 1.5) then
    o.path[#o.path + 1] = { x = o.pos.x, y = o.pos.y, z = o.pos.z }
  end

  local chasing = o.phase == "out" or o.phase == "chase" or o.phase == "look"
  if chasing then
    local why = nil
    if D.wanted() == 0 then why = "the chase is over"
    elseif not D.onFoot() then why = "you're in a car"
    elseif not gone and flat(o.pos, carM(cop):GetRow(3)) > (cfg.footCopLeash or 60) then why = "too far from his car"; stats.leash = stats.leash + 1
    elseif o.life > (cfg.footCopTime or 45) then why = "out long enough" end
    if why then go(gone and "stand" or "back", why) end
  end

  if o.phase == "out" then
    stand(here)
    if o.t >= (cfg.footCopOutTime or 0.4) then go("chase") end
  elseif o.phase == "chase" or o.phase == "look" then
    local st = copsight.state()
    local seen = not st.active or st.seen
    if seen then o.seenAt = os.clock(); o.lkp = v(here.x, here.y, here.z) end
    local goal = o.lkp or here
    if o.phase == "look" then
      stand(nil)
      if seen then go("chase", "sees you")
      elseif o.t > (cfg.footCopLook or 3) then stats.lost = stats.lost + 1; go("back", "lost you") end
      return
    end
    local d = flat(o.pos, goal)
    local stop = (cfg.footCopStop or 1.2) + (o.going and 0 or 0.6)
    if d < stop and math.abs(goal.y - o.pos.y) < 1.5 then
      stand(seen and here or nil)
      o.mark = nil
      if not seen then go("look", "where you were last seen") end
      return
    end
    o.goalIn = o.goalIn - dt
    if o.goalIn <= 0 or not o.to or flat(o.via or o.to, o.pos) < (o.via and 0.3 or 0.8) then
      o.goalIn = 0.25
      o.to = chaseGoal(goal, (o.seenAt or os.clock()) + 0.5)
      o.via = roundCars(o.to)
    end
    step(o.via or o.follow and o.to or (flat(o.to, goal) < 5 and goal) or o.to, true, o.speed, dt)
    if stuck(dt) then
      stats.stuck = stats.stuck + 1
      go("back", "can't get to you")
    end
  elseif o.phase == "back" then
    local door = doorOf(cop)
    if flat(o.pos, door) < 1.0 and math.abs(o.pos.y - door.y) < 2.5 then
      stats.back = stats.back + 1
      putAway("back in his car")
      return
    end
    o.goalIn = o.goalIn - dt
    if o.goalIn <= 0 or not o.to or flat(o.via or o.to, o.pos) < (o.via and 0.3 or 0.8) then
      o.goalIn = 0.25
      o.to = backGoal(door)
      o.via = roundCars(o.to)
    end
    step(o.via or o.to, true, cfg.footCopBackSpeed or 1.0, dt)
    -- out of your sight: he's back at once, the car drives on
    o.lookIn = (o.lookIn or 1) - dt
    if o.lookIn <= 0 then
      o.lookIn = 0.5
      if dYou > (cfg.footCopHide or 25) and not seenByYou(here) then stats.away = stats.away + 1; putAway("out of your sight") return end
    end
    if stuck(dt) or o.t > (cfg.footCopBackTime or 25) then
      stats.awaySeen = stats.awaySeen + 1
      putAway("couldn't get back to his car")
    end
  else -- stand: no car to go back to
    stand(dYou < 30 and here or nil)
    o.lookIn = (o.lookIn or 1) - dt
    if o.lookIn <= 0 then
      o.lookIn = 0.5
      if o.t > 120 or (dYou > (cfg.footCopHide or 25) and not seenByYou(here)) then stats.away = stats.away + 1; putAway("no car, out of your sight") end
    end
  end
end

-------------------------------------------------------------------------------
-- for wanted.lua
-------------------------------------------------------------------------------
local function getOut(c, stars)
  local m, s = carM(c.cop), c.cop.Car.CarSim.Size
  local side, door = D.side(), nil
  local at = m:GetRow(3) + v(0, 0.3, 0)
  for _, k in ipairs({ side, -side }) do
    local q = carjack.doorSpot(m, s.x / 2, k)
    local y = ground(q, m:GetRow(3).y - 0.3)
    local clear = y and not PHYS:Collide(at, v(q.x, at.y, q.z))
    if clear then
      bodies(q, function(cm, front, back, sd)
        if flat(cm:GetRow(3), m:GetRow(3)) > 0.5 then
          local dist = D.carContact(q, cm, front, back, sd)
          if dist and dist < cfg.pedRadius then clear = false end
        end
      end)
    end
    if clear then door, side = v(q.x, y, q.z), k; break end
  end
  if not door then return false end
  local p = takePed()
  local here = c.you
  p:Stop()
  p:SetMatrix(carjack.faceMatrix(door, unit(here.x - door.x, here.z - door.z)))
  carjack.place(p, door)
  p:Update()
  o = { i = c.i, cop = c.cop, phase = "out", t = 0, life = 0, pos = p:GetMatrix():GetRow(3), side = side, path = {},
        ran = 0, ranT = 0, goalIn = 0, stuckT = 0, speed = runScale(stars), stars = stars }
  near, scanAt = {}, 0
  D.forEachCarNear(o.pos, 20, function(name)
    local i = tonumber(string.match(name, "^traffic #(%d+)"))
    if i then near[#near + 1] = i end
  end)
  stats.out = stats.out + 1
  log("footcop: officer of cop #%d gets out %.0f m from you at %.1f, %.1f, %.1f (%d star(s), you a %s; he runs %.1f m/s)", c.i, c.d,
      door.x, door.y, door.z, stars, tostring(D.you()), o.speed * runOf(cfg.footCopModel or "pedmodel_man"))
  return true
end

-- The chasers ({ i, cop, d }) this frame, before cop sight and steering:
-- the one whose officer is out gets c.officer (his position); else a cop
-- that has stood near you, seeing you, long enough sends one.
function F.tag(dt, chasers, here, stars)
  if o then
    for _, c in ipairs(chasers) do if c.i == o.i then c.officer = o.pos end end
    return
  end
  if not cfg.footCop or not D.onFoot() or waitIn > 0 or stars < (cfg.footCopFrom or 1) or D.respawn() then return end
  local best, now = nil, {}
  for _, c in ipairs(chasers) do
    if c.d < (cfg.footCopRange or 35) and not c.cop.IsDamagedOut then
      local vel, m = c.cop.Car:GetICS().Velocity, carM(c.cop)
      local info = copsight.copInfo(c.i)
      if vel.x * vel.x + vel.z * vel.z < 1.0 and m:GetRow(1).y > 0.8 and (not copsight.isActive() or (info and info.sees)) then
        now[c.i] = (stillFor[c.i] or 0) + dt
        if now[c.i] >= (cfg.footCopStill or 0.7) and (not best or c.d < best.d) then best = c end
      end
    end
  end
  stillFor = now
  if not best then return end
  -- (cop sight says "seen" within sightAlways m whatever is in the way: he needs a clear line)
  local cp = carM(best.cop):GetRow(3)
  if not copsight.lineClear(v(cp.x, cp.y + cfg.sightEyeHeight, cp.z), v(here.x, here.y + cfg.sightTargetHeight, here.z)) then
    stillFor[best.i] = 0
    return
  end
  best.you = here
  if getOut(best, stars) then best.officer = o.pos; stillFor = {} else stillFor[best.i] = 0 end
end

-- m from you to the officer while he's after you (nothing between you), or nil
function F.reach(here)
  if not o or (o.phase ~= "chase" and o.phase ~= "out") then return nil end
  if math.abs(o.pos.y - here.y) > 1.5 then return nil end
  local d = flat(o.pos, here)
  if d > (cfg.footCopBust or 2.5) * 2 then return d end
  local h = v(0, 1.0, 0)
  if d > 0.3 and PHYS:Collide(o.pos + h, here + h) then return nil end
  return d
end

-- is cop i's officer out of his car?
function F.isOut(i) return o ~= nil and o.i == i end

-- tests
function F.state() return o end
function F.ped() return o and entry and entry.p end
function F.stats() return stats end

return F
