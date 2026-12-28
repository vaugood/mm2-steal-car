-- Modtown Madness 2: pedestrians get out of the player's way.
--
-- The world's pedestrians dodge the player's *car* by themselves (their AI,
-- aiPedestrian::AvoidPlayer, reads the player's vehCar), but they can't see
-- the on-foot player. So while you sprint at one, it dives aside with its
-- own stock dive (or braces first, if it was standing), like it does for a
-- car. Lua can't steer an AI ped; it can only start one of its animation
-- sequences (modtown hook: pedAnimationInstance:StartSequence). The dive
-- sequence's own sideways motion moves the ped (about 2-4 m), then the
-- game's sequence chain gets it up and walking again, so nothing snaps.
-- Cops chasing you are threats too: the stock peds only watch the player's
-- car, so they'd stand in a speeding cop's way.
--
-- Needs the modtown mm2hook build (aiPedestrian.Position/Heading/State,
-- LookupSequence/StartSequence); on the stock hook it switches itself off.
-- Costs nothing while nothing is coming at them: peds are only scanned
-- (10 times a second) while you sprint or a cop chases you.

local P = {}

local cfg = nil
local log = function() end

local supported = nil      -- nil: not checked yet
local lastPos, velX, velZ = nil, 0, 0
local scanIn = 0
local cooldown = {}        -- ped index -> os.clock() before which it won't react again
local active = {}          -- ped index -> { phase = "brace"/"dive", side = "L"/"R", t0, pos }
local startles = {}        -- pending reactions to a carjack: { i, at, from, cx, cz, mode }
local lastActive = 0       -- os.clock() of the last updateActive
local stats = nil

local function newStats()
  return { dives = 0, braces = 0, braceDives = 0, overridden = 0, busy = 0, takenOver = 0, walled = 0, stuck = 0, recycled = 0, finished = 0,
           scans = 0, scanned = 0, scanTime = 0, maxScanTime = 0, maxReactTime = 0, longestDive = 0, lastDive = nil,
           byKind = {}, -- reactions per threat kind ("sprint", "car", "cop")
           startled = 0, startleDives = 0, startleBraces = 0, startleSkipped = 0, startleCalls = 0, lastStartle = nil,
           -- startled peds that run off (pedStartleRun): started, stopped by us
           -- (far enough / long enough), ended by their own AI (a crossing,
           -- a corner), metres run in all
           startleRuns = 0, runsDone = 0, runsEnded = 0, runDist = 0 }
end
stats = newStats()

local function hasMember(obj, name)
  local ok, v = pcall(function() return obj[name] end)
  return ok and v ~= nil
end

function P.init(config, logFn)
  cfg = config
  log = logFn or log
end

function P.reset()
  supported, lastPos, velX, velZ, scanIn = nil, nil, 0, 0, 0
  cooldown, active, startles = {}, {}, {}
  stats = newStats()
end

-- sequence names (pedmodel_man / pedmodel_woman share them)
local WALKING = { "WALK", "STAND_WALK", "RUN", "RUN_WALK", "ANTIC_WALK", "BACKUP_WALK" }
local DIVING = { "WALK_LDIVE", "WALK_RDIVE", "ANTIC_LDIVE", "ANTIC_RDIVE", "LDIVE", "RDIVE",
                 "LDIVE_GROUNDL", "RDIVE_GROUNDR", "GROUND_STANDL", "GROUND_STANDL2",
                 "GROUND_STANDR", "GROUND_STANDR2", "STAND_ANTIC", "ANTIC", "WALK_ANTIC" }

local function isOneOf(anim, state, names)
  for _, n in ipairs(names) do
    if anim:LookupSequence(n) == state then return true end
  end
  return false
end

-- tests: a function(fmt, ...) that gets every sequence we start
P.trace = nil
local function note(fmt, ...)
  log(fmt, ...)
  if P.trace then P.trace(fmt, ...) end
end

local function start(anim, name)
  local idx = anim:LookupSequence(name)
  if P.trace then P.trace("peddodge: start %s (%d) from %d, frame %d", name, idx, anim.State, anim.Frame) end
  local ok = idx >= 0 and anim:StartSequence(idx)
  if P.trace then P.trace("peddodge: started %s: %s", name, tostring(ok)) end
  return ok
end

local function checkSupport()
  if AIMAP.NumPedestrians <= 0 then return end
  local p = AIMAP:Pedestrian(0)
  if not p then return end
  local anim = p.Instance and p.Instance.AnimationInstance
  supported = hasMember(p, "Position") and hasMember(p, "Heading") and hasMember(p, "State")
              and anim ~= nil and hasMember(anim, "StartSequence") and hasMember(anim, "LookupSequence") or false
  log("pedestrian dodging: %s", supported and "on" or "off (needs the modtown hook)")
end

-- Is there a wall within `dist` of the ped's chest along (dx, dz)?
local function wallAt(pos, dx, dz, dist)
  local from = Vector3(pos.x, pos.y + 1.0, pos.z)
  return PHYS:Collide(from, Vector3(from.x + dx * dist, from.y, from.z + dz * dist)) ~= nil
end

-- Make ped i react to a threat moving along (dirX, dirZ); lat is the ped's
-- signed distance from that line (+ = on the line's left). braceFirst =
-- "only": it only braces and walks on (startled by a carjack further off).
local function react(i, ped, lat, dirX, dirZ, now, braceFirst)
  local anim = ped.Instance.AnimationInstance
  local state = anim.State
  if isOneOf(anim, state, DIVING) then return end -- already diving or braced (stock or ours)
  local pos = ped.Position
  local h = ped.Heading
  local fx, fz = math.sin(h), math.cos(h)
  local lx, lz = fz, -fx -- the ped's left (forward = (sin h, cos h), y up)
  -- escape: straight away from the threat's line
  local s = (lat >= 0) and 1 or -1
  local ex, ez = dirZ * s, -dirX * s
  local dl = lx * ex + lz * ez
  local left
  if math.abs(dl) >= 0.4 then
    left = dl > 0
  else
    -- crossing the threat's path: its left/right run along the path, so
    -- dive the way the threat is going (more time; its walk carries it out)
    left = (lx * dirX + lz * dirZ) >= 0
  end
  -- don't dive into a wall: try the other side, else only brace
  local reach = cfg.pedDodgeWallCheck
  local function blocked(isLeft)
    local k = isLeft and 1 or -1
    return wallAt(pos, lx * k, lz * k, reach)
  end
  local braceOnly = braceFirst == "only"
  if blocked(left) then
    if not blocked(not left) then left = not left else braceOnly = true end
    stats.walled = stats.walled + 1
  end
  local side = left and "L" or "R"
  local walking = isOneOf(anim, state, WALKING)
  local ok
  if walking and not braceOnly then
    ok = start(anim, side == "L" and "WALK_LDIVE" or "WALK_RDIVE")
    if ok then
      active[i] = { phase = "dive", side = side, t0 = now, pos = pos }
      stats.dives = stats.dives + 1
    end
  else
    -- standing (or nowhere to dive): brace first, like the stock reaction
    ok = start(anim, walking and "WALK_ANTIC" or "STAND_ANTIC")
    if ok then
      active[i] = { phase = "brace", side = side, t0 = now, pos = pos, braceOnly = braceOnly }
      stats.braces = stats.braces + 1
    end
  end
  if ok then
    cooldown[i] = now + cfg.pedDodgeCooldown
    stats.lastDive = { index = i, side = side, phase = active[i].phase, from = pos, anim = state, at = now }
    if cfg.pedDodgeShout and ped.Audio then ped.Audio:PlayAvoidanceReaction(1.0) end
    note("ped #%d %s %s (anim %d, %.1f m off your line)", i, active[i].phase == "dive" and "dives" or "braces",
        side == "L" and "left" or "right", state, lat)
  end
end

-- Follow the peds we made react: a braced ped dives once it's in its brace
-- pose; a diving ped is done once it walks or stands again. One stuck for
-- too long is stood up.
local function updateActive(now)
  lastActive = now
  for i, e in pairs(active) do
    local ped = AIMAP:Pedestrian(i)
    if not ped then
      active[i] = nil
    else
      local pos = ped.Position
      local anim = ped.Instance.AnimationInstance
      local state = anim.State
      local age = now - e.t0
      if pos:Dist(e.pos) > cfg.pedDodgeRecycleJump then
        -- recycled into a new ped somewhere else
        active[i] = nil
        stats.recycled = stats.recycled + 1
      elseif e.phase == "run" then
        -- (startled, running off along its own way: the RUN sequence's speed
        -- moves it and its AI steers it; we only end the run)
        local ran = math.sqrt((pos.x - e.from.x) ^ 2 + (pos.z - e.from.z) ^ 2)
        e.pos = pos
        if ped.State ~= 0 or state ~= anim:LookupSequence("RUN") then
          -- its AI took over (a crossing to wait at, avoiding your car, hit)
          active[i] = nil
          stats.runsEnded = stats.runsEnded + 1
          stats.runDist = stats.runDist + ran
          note("ped #%d: run ended by its AI after %.1f m (state %d, anim %d)", i, ran, ped.State, state)
        elseif ran >= e.dist or age > cfg.pedStartleRunTime then
          start(anim, "RUN_WALK")  -- (chains into WALK)
          active[i] = nil
          stats.runsDone = stats.runsDone + 1
          stats.runDist = stats.runDist + ran
          note("ped #%d ran %.1f m in %.1f s, walks on", i, ran, age)
        end
      elseif ped.State ~= 0 then
        -- the game's own logic has it now (hit by a car, or avoiding yours):
        -- never start anything on it again
        active[i] = nil
        stats.takenOver = stats.takenOver + 1
        note("ped #%d taken over by its AI (state %d, anim %d)", i, ped.State, state)
      elseif e.phase == "brace" then
        if state == anim:LookupSequence("ANTIC") then
          if e.braceOnly then
            start(anim, "ANTIC_WALK")
            active[i] = { phase = "dive", side = e.side, t0 = e.t0, pos = pos }
          elseif start(anim, e.side == "L" and "ANTIC_LDIVE" or "ANTIC_RDIVE") then
            e.phase, e.pos = "dive", pos
            stats.braceDives = stats.braceDives + 1
          end
        elseif not isOneOf(anim, state, DIVING) and not e.retried and not e.braceOnly and age < 0.5 then
          -- its AI restarted its own sequence over the brace (seen once on a
          -- ped waiting at a crossing): dive straight from where it is
          e.retried = true
          stats.overridden = stats.overridden + 1
          local walking = isOneOf(anim, state, WALKING)
          local name = (walking and "WALK_" or "ANTIC_") .. (e.side == "L" and "LDIVE" or "RDIVE")
          if start(anim, name) then
            e.phase, e.pos = "dive", pos
            note("ped #%d: brace overridden (anim %d), %s instead", i, state, name)
          end
        elseif age > cfg.pedDodgeBraceTime or not isOneOf(anim, state, DIVING) then
          -- the game took it over (or the brace never reached ANTIC)
          e.phase = "dive"
        end
      else
        e.pos = pos -- (the dive moves it; the recycle check is per frame)
        if not isOneOf(anim, state, DIVING) then
          active[i] = nil
          stats.finished = stats.finished + 1
          if age > stats.longestDive then stats.longestDive = age end
          if P.trace then P.trace("peddodge: ped #%d done (anim %d) after %.1f s", i, state, age) end
        elseif age > cfg.pedDodgeStuckTime then
          start(anim, "STAND")
          active[i] = nil
          stats.stuck = stats.stuck + 1
          note("ped #%d stuck in sequence %d for %.1f s: stood up", i, state, age)
        end
      end
    end
  end
end

-- A threat moving at (vx, vz) m/s from pos, as the scan wants it; nil if
-- too slow to matter.
local function threat(pos, vx, vz, kind)
  local speed = math.sqrt(vx * vx + vz * vz)
  local car = kind ~= "sprint"
  if speed < (car and cfg.pedDodgeCarMinSpeed or cfg.pedDodgeMinSpeed) then return nil end
  local ahead = speed * (car and cfg.pedDodgeCarWarnTime or cfg.pedDodgeWarnTime)
  local width = car and cfg.pedDodgeCarWidth or cfg.pedDodgeWidth
  return { x = pos.x, y = pos.y, z = pos.z, dirX = vx / speed, dirZ = vz / speed, ahead = ahead, width = width,
           box = ahead + width, kind = kind }
end

-- One pass over the city's peds against every threat.
local function scan(threats, now)
  local t0 = os.clock()
  local n = AIMAP.NumPedestrians
  for i = 0, n - 1 do
    if not active[i] and (cooldown[i] or 0) <= now then
      local ped = AIMAP:Pedestrian(i)
      if ped then
        local pp = ped.Position
        for _, th in ipairs(threats) do
          local rx, rz = pp.x - th.x, pp.z - th.z
          if math.abs(rx) < th.box and math.abs(rz) < th.box and math.abs(pp.y - th.y) < 2.5 then
            local along = rx * th.dirX + rz * th.dirZ
            local lat = rx * th.dirZ - rz * th.dirX -- + = left of the line (left of (x, z) is (z, -x))
            local inPath = along > 0 and along < th.ahead and math.abs(lat) < th.width
            if inPath and ped.State ~= 0 then
              -- the stock AI has it (avoiding your car, or hit): leave it
              stats.busy = stats.busy + 1
            elseif inPath then
              local r0 = os.clock()
              react(i, ped, lat, th.dirX, th.dirZ, now)
              local took = os.clock() - r0
              if took > stats.maxReactTime then stats.maxReactTime = took end
              if active[i] then
                stats.byKind[th.kind] = (stats.byKind[th.kind] or 0) + 1
                stats.lastDive.kind = th.kind
              end
              break
            end
          end
        end
      end
    end
  end
  local spent = os.clock() - t0
  stats.scans = stats.scans + 1
  stats.scanned = stats.scanned + n
  stats.scanTime = stats.scanTime + spent
  if spent > stats.maxScanTime then stats.maxScanTime = spent end
end

-- Every frame. pos: the player (on-foot ped, or car while driving);
-- kind: "sprint" (on foot and running), "car" (driving) or nil (no threat:
-- walking, diving, in the air, stopped). others: more threats, e.g. cops
-- chasing you, as { pos = Vector3, vel = Vector3 } (kind "cop").
function P.update(dt, pos, kind, others)
  if not cfg or not cfg.pedDodge or dt <= 0 then return end
  if supported == nil then checkSupport() end
  if not supported then return end
  local now = os.clock()
  if next(active) then updateActive(now) end

  -- the player's own measured velocity (flat), smoothed
  if pos and lastPos then
    local ix, iz = (pos.x - lastPos.x) / dt, (pos.z - lastPos.z) / dt
    if ix * ix + iz * iz > 60 * 60 then ix, iz = 0, 0 end -- teleported
    local k = math.min(1, dt * 10)
    velX, velZ = velX + (ix - velX) * k, velZ + (iz - velZ) * k
  else
    velX, velZ = 0, 0
  end
  lastPos = pos

  scanIn = scanIn - dt
  if scanIn > 0 then return end
  local threats = {}
  if pos and kind and (kind ~= "car" or cfg.pedDodgeCars) then
    threats[#threats + 1] = threat(pos, velX, velZ, kind)
  end
  if others then
    for _, o in ipairs(others) do
      threats[#threats + 1] = threat(o.pos, o.vel.x, o.vel.z, "cop")
    end
  end
  if #threats == 0 then return end -- (nothing to scan: try again next frame)
  scanIn = cfg.pedDodgeScanInterval
  scan(threats, now)
end
-------------------------------------------------------------------------------
-- startled by a carjack
-------------------------------------------------------------------------------
-- Peds within `radius` of `center` (a carjacked car) react to it, each after
-- a random delay up to `delay` s: walking ones within `diveRadius` dive away
-- from it (standing ones brace first, then dive), the rest brace and walk
-- on (STAND_ANTIC / WALK_ANTIC, then ANTIC_WALK). At most `max` of them,
-- nearest first. Returns how many were queued.
-- `vary` (boom.lua): fn(d) says what one d m off does: "run" (as those
-- walking to or from it do anyway), "dive" or "brace", whichever way it walks.
function P.startle(center, radius, diveRadius, max, delay, vary)
  if not cfg or not center then return 0 end
  if supported == nil then checkSupport() end
  if not supported then return 0 end
  stats.startleCalls = stats.startleCalls + 1
  local now = os.clock()
  local cands = {}
  for i = 0, AIMAP.NumPedestrians - 1 do
    local ped = AIMAP:Pedestrian(i)
    if ped then
      local pp = ped.Position
      local dx, dz = pp.x - center.x, pp.z - center.z
      local d = math.sqrt(dx * dx + dz * dz)
      if d < radius and math.abs(pp.y - center.y) < 3.0 then cands[#cands + 1] = { i = i, d = d, pos = pp } end
    end
  end
  table.sort(cands, function(a, b) return a.d < b.d end)
  local n = 0
  for _, c in ipairs(cands) do
    if n >= max then break end
    if not active[c.i] and (cooldown[c.i] or 0) <= now then
      n = n + 1
      local how = vary and vary(c.d) or nil
      startles[#startles + 1] = { i = c.i, at = now + math.random() * delay, from = c.pos, cx = center.x, cz = center.z,
                                  mode = how and how ~= "run" and how or c.d < diveRadius and "dive" or "brace", d = c.d,
                                  stay = how ~= nil and how ~= "run" }
    end
  end
  stats.lastStartle = { queued = n, near = #cands, at = now }
  return n
end

-- Every frame (also from carjack.lua: main's update skips peddodge while
-- you're at the car's door): start the startles that are due.
function P.updateStartles()
  local now = os.clock()
  -- (the runs end in updateActive: also here while P.update doesn't run it)
  if next(active) and supported and now - lastActive > 0.05 then updateActive(now) end
  if #startles == 0 then return end
  local keep = {}
  for _, s in ipairs(startles) do
    if now < s.at then
      keep[#keep + 1] = s
    else
      local ped = AIMAP:Pedestrian(s.i)
      local ok = false
      if ped and ped.State == 0 and not active[s.i] then
        local pp = ped.Position
        if pp:Dist(s.from) < cfg.pedDodgeRecycleJump then
          -- the threat line runs across the ped, so its escape is straight away from the car
          local rx, rz = pp.x - s.cx, pp.z - s.cz
          local len = math.sqrt(rx * rx + rz * rz)
          if len < 1e-3 then rx, rz, len = 1, 0, 1 end
          rx, rz = rx / len, rz / len
          -- walking away from it already: it runs off (its RUN, along its own way)
          local anim = ped.Instance.AnimationInstance
          local h = ped.Heading
          local away = math.sin(h) * rx + math.cos(h) * rz
          local walking = anim.State == anim:LookupSequence("WALK") and not s.stay
          -- walking towards it: turned round first (modtown hook TurnAround:
          -- reverses its walk; its AI brings it round), then it runs off too
          local turned = false
          if cfg.pedStartleRun and cfg.pedStartleTurn and walking and -away >= cfg.pedStartleTurnToward
             and hasMember(ped, "TurnAround") then
            local ok, r = pcall(function() return ped:TurnAround(cfg.pedStartleTurnInstant and true or false) end)
            turned = ok and r == true
            if not turned then stats.turnRefused = (stats.turnRefused or 0) + 1 end
          end
          if cfg.pedStartleRun and walking and (away >= cfg.pedStartleRunAway or turned)
             and start(anim, "RUN") then
            active[s.i] = { phase = "run", t0 = now, pos = pp, from = pp, dist = cfg.pedStartleRunDist, turned = turned }
            cooldown[s.i] = now + cfg.pedDodgeCooldown
            stats.startleRuns = stats.startleRuns + 1
            if turned then stats.startleTurns = (stats.startleTurns or 0) + 1 end
            stats.lastDive = { index = s.i, phase = "run", from = pp, at = now }
            if cfg.pedDodgeShout and ped.Audio then ped.Audio:PlayAvoidanceReaction(1.0) end
            note("ped #%d %s (%.1f m from the car)", s.i, turned and "turns round and runs off" or "runs off", len)
          else
            react(s.i, ped, 1.0, -rz, rx, now, s.mode == "brace" and "only" or "first-if-standing")
          end
          if active[s.i] then
            ok = true
            stats.startled = stats.startled + 1
            if active[s.i].phase == "run" then -- (counted above)
            elseif s.mode == "dive" then stats.startleDives = stats.startleDives + 1
            else stats.startleBraces = stats.startleBraces + 1 end
            stats.byKind.carjack = (stats.byKind.carjack or 0) + 1
            stats.lastDive.kind = "carjack"
          end
        end
      end
      if not ok then stats.startleSkipped = stats.startleSkipped + 1 end
    end
  end
  startles = keep
end
function P.pendingStartles() return #startles end

-- for tests
-- make ped i react as if a threat came along (dirX, dirZ), lat m to its side
function P.forceReact(i, lat, dirX, dirZ)
  local ped = AIMAP:Pedestrian(i)
  if ped then react(i, ped, lat, dirX, dirZ, os.clock()) end
  return active[i] ~= nil
end
-- shot at (gun.lua): ped i dives as if something came along (dirX, dirZ),
-- and gets up again; true when it did
function P.knock(i, dirX, dirZ)
  if supported == nil then checkSupport() end
  local ped = supported and AIMAP:Pedestrian(i)
  if not ped then return false end
  react(i, ped, math.random() < 0.5 and -1 or 1, dirX, dirZ, os.clock())
  return active[i] ~= nil
end
function P.stats() return stats end
function P.isActive(i) return active[i] ~= nil end
function P.activeList()
  local list = {}
  for i, e in pairs(active) do list[#list + 1] = { index = i, phase = e.phase, side = e.side, age = os.clock() - e.t0 } end
  return list
end
function P.supported() return supported end
function P.ready() if supported == nil then checkSupport() end return supported end

return P
