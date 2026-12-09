-- Modtown Madness 2 autotest: a real chase at 4-5 stars (crime-verdicts
-- branch).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   stars_run [to=<stars>[_noram][_tuned...]]
--       4 stars (to=5: 5) and the cops come; once the first one is within
--       120 m, drive away with real keys (UP / DOWN / LEFT / RIGHT) along
--       the AI map's roads: an autopilot below follows the road centre
--       lines, picks a way at every junction (straight on preferred, away
--       from the nearest cop), slows for turns, and backs out when stuck.
--       Up to 150 s. Logs a CHASE line every second (stars, the escape
--       count against the escape time, nearest chasing cop, speed, damage)
--       and every cop contact (CONTACT: jolt, who drove at whom, damage,
--       how far the car was thrown off its line in 1 s, spin). RESULT lines:
--       how it ended (lost them / busted / still wanted, and when), time
--       spent beyond the escape distance, contacts, damage, flips and
--       launches. FAILs only on a flip (roof below the horizon for 1 s+) or
--       a launch (2.5 m+ above the ground, or 8 m/s+ upwards): ramming has
--       to stay sane. Whether escaping is possible is read off the RESULT.
--       _noram: copRamFrom off (cops brake and box in as at 1-3 stars),
--       for comparison; _nocap: copChaseOver off (the game's own chase,
--       rubber band and all, while you drive away); _old: the chase tuning
--       before escape-tuning (no car sight, calm count reset, old alert
--       ranges / caps / bust and escape scales); _nosight: carSight off.
--       Shots run_start, run_<n> every 20 s, run_end.
--
-- Driving with real keys has the runner's lag (keys go out up to ~0.3 s
-- after the line is logged), so the autopilot looks ahead far and steers
-- on the heading it will have by then.

local F = {}
local T, H

local function api() return H.onfootApi() end
local function cfg() return H.modCfg end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function unit(a)
  local l = math.sqrt(a.x * a.x + a.z * a.z)
  if l < 1e-6 then return v(0, 0, 0), 0 end
  return v(a.x / l, 0, a.z / l), l
end
local function fdot(a, b) return a.x * b.x + a.z * b.z end

-------------------------------------------------------------------------------
-- road centre lines (AI map paths, GetCenterVertex)
-------------------------------------------------------------------------------
local lines
local function buildLines()
  lines = {}
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    if n >= 2 then
      local pts = {}
      for s = 0, n - 1 do
        local q = path:GetCenterVertex(s)
        pts[#pts + 1] = v(q.x, q.y, q.z)
      end
      if #pts >= 2 then lines[#lines + 1] = { id = i, pts = pts } end
    end
  end
end

-- the line nearest p running along fwd: line, segment k, dir
local function lineAt(p, fwd)
  local best
  for _, L in ipairs(lines) do
    local pts = L.pts
    for k = 1, #pts - 1 do
      local a, b = pts[k], pts[k + 1]
      local u, len = unit(b - a)
      if len > 0.5 and math.abs(p.y - a.y) < 5 then
        local along = (p.x - a.x) * u.x + (p.z - a.z) * u.z
        if along >= -2 and along <= len + 2 then
          local off = math.abs((p.x - a.x) * u.z - (p.z - a.z) * u.x)
          local c = fdot(u, fwd)
          local score = off + (1 - math.abs(c)) * 15
          if off < 15 and (not best or score < best.score) then
            best = { line = L, k = k, dir = c >= 0 and 1 or -1, score = score, off = off }
          end
        end
      end
    end
  end
  if best then return best end
  -- (in a junction no path runs under the car: the nearest vertex's line)
  local bd
  for _, L in ipairs(lines) do
    local pts = L.pts
    for k = 1, #pts - 1 do
      local d = flat(pts[k], p)
      if math.abs(p.y - pts[k].y) < 5 and (not bd or d < bd) then
        local u = unit(pts[k + 1] - pts[k])
        bd, best = d, { line = L, k = k, dir = fdot(u, fwd) >= 0 and 1 or -1, off = d }
      end
    end
  end
  return best
end

-------------------------------------------------------------------------------
-- the autopilot
-------------------------------------------------------------------------------
local ap
-- _turn: a driver who turns off the road at junctions (breaks the cops' line
-- of sight) instead of keeping straight on, once the nearest cop is 45 m+
-- behind (closer: straight on, to open the gap)
local turnMode = false
local function apKey(name, down)
  if (ap.keys[name] or false) == down then return end
  ap.keys[name] = down
  T.log("KEYS %s %s", down and "down" or "up", name)
end

-- route: points ahead; extended junction by junction
local function appendLine(L, dir, fromK)
  local pts = L.pts
  local n = #pts
  if dir == 1 then
    for k = fromK or 1, n do ap.route[#ap.route + 1] = pts[k] end
  else
    for k = fromK or n, 1, -1 do ap.route[#ap.route + 1] = pts[k] end
  end
  ap.cur = { line = L, dir = dir }
  ap.junctions = ap.junctions + 1
end

local function nearestChaser(p)
  local best, bd = nil, math.huge
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then
      local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(p)
      if d < bd then best, bd = cop, d end
    end
  end
  return best, bd
end

local function extendRoute()
  local n = #ap.route
  local E = ap.route[n]
  local D = n >= 2 and unit(ap.route[n] - ap.route[n - 1]) or ap.startDir
  local cop = nearestChaser(E)
  local toCop = cop and unit(cop.Car.Instance:GetMatrix():GetRow(3) - E) or nil
  local best
  for _, L in ipairs(lines) do
    if not ap.cur or L ~= ap.cur.line then
      local pts = L.pts
      for _, e in ipairs({ { p = pts[1], nx = pts[2], dir = 1 }, { p = pts[#pts], nx = pts[#pts - 1], dir = -1 } }) do
        local gap = flat(e.p, E)
        if gap < 22 and math.abs(e.p.y - E.y) < 4 then
          local Din = unit(e.nx - e.p)
          local c = fdot(Din, D)
          if c > -0.2 then
            local score = c * 1.0 + math.random() * 0.7 - gap * 0.02
            -- (_turn: a turn scores over straight on; a full U-turn never)
            -- (only with a gap to the nearest cop: turning slows you down, so a
            -- cop close behind catches up and never loses sight; then straight
            -- on to open the gap first)
            if turnMode and (not cop or flat(cop.Car.Instance:GetMatrix():GetRow(3), Player.Car.Instance:GetMatrix():GetRow(3)) > 45) then
              score = (1 - math.abs(c)) * 1.2 + math.random() * 0.5 - gap * 0.02
            end
            if toCop and flat(cop.Car.Instance:GetMatrix():GetRow(3), E) < 200 then score = score - fdot(Din, toCop) * 0.8 end
            if not best or score > best.score then best = { L = L, dir = e.dir, score = score } end
          end
        end
      end
    end
  end
  if best then
    appendLine(best.L, best.dir)
  elseif not ap.cur then
    return false
  else
    -- dead end: back the way we came
    appendLine(ap.cur.line, -ap.cur.dir)
    ap.deadEnds = ap.deadEnds + 1
  end
  return true
end

local function routeLength(from)
  local len, prev = 0, from
  for _, p in ipairs(ap.route) do len = len + flat(prev, p); prev = p end
  return len
end

-- the point `dist` m along the route from `from`, and the sharpest turn
-- within `look` m (radians)
local function alongRoute(from, dist, look)
  local prev, acc, target = from, 0, nil
  local maxTurn, lastDir = 0, nil
  for _, p in ipairs(ap.route) do
    local d, seg = unit(p - prev)
    if seg > 0.3 then
      if lastDir and acc < look then
        local c = math.max(-1, math.min(1, fdot(d, lastDir)))
        maxTurn = math.max(maxTurn, math.acos(c))
      end
      lastDir = d
      if not target and acc + seg >= dist then target = prev + d * (dist - acc) end
      acc = acc + seg
      if target and acc > look then break end
    end
    prev = p
  end
  return target or ap.route[#ap.route] or from, maxTurn
end

local function apStart(T)
  buildLines()
  local m = Player.Car.Instance:GetMatrix()
  local fwd = unit(m:GetRow(2) * -1)
  local here = m:GetRow(3)
  local at = lineAt(here, fwd)
  ap = { keys = {}, route = {}, junctions = 0, deadEnds = 0, stuckFor = 0, backing = nil, lastSteer = 0, lastYaw = nil,
         recoveries = 0 }
  -- first straight on, 20 m ahead (the car may stand at a junction), and
  -- join the road that starts there; else the road under the car
  ap.route, ap.startDir = { here + fwd * 20 }, fwd
  if extendRoute() then
    T.log("autopilot: %d road lines; straight on 20 m, then path %d", #lines, ap.cur.line.id)
    return true
  end
  ap.route = {}
  if not at then
    local nv, nearest = 0, math.huge
    for _, L in ipairs(lines) do for _, p in ipairs(L.pts) do nv = nv + 1; nearest = math.min(nearest, flat(p, here)) end end
    T.log("autopilot: no road under the car at %s (%d lines, %d points, nearest point %.1f m; NumPaths %s)", T.vecStr(here),
          #lines, nv, nearest, tostring(AIMAP.NumPaths))
    return false
  end
  appendLine(at.line, at.dir, at.dir == 1 and at.k + 1 or at.k)
  T.log("autopilot: %d road lines; starting on path %d (%.1f m off its centre), %s", #lines, at.line.id, at.off,
        at.dir == 1 and "along it" or "against it")
  return true
end

local function apStop()
  if not ap then return end
  for k, down in pairs(ap.keys) do if down then apKey(k, false) end end
end

local function apTick(T, dt, vmax)
  local m = Player.Car.Instance:GetMatrix()
  local here = m:GetRow(3)
  local fwd = unit(m:GetRow(2) * -1)
  local right = unit(m:GetRow(0))
  local speed = T.carSpeed()
  local now = os.clock()
  -- drop route points behind us
  while #ap.route > 1 do
    local p = ap.route[1]
    local d = p - here
    if flat(p, here) < 6 or fdot(d, fwd) < 0 and flat(p, here) < 25 then table.remove(ap.route, 1) else break end
  end
  if routeLength(here) < 120 then extendRoute() end
  -- yaw rate (rad/s, + to the right)
  local yaw = math.atan(fwd.x, -fwd.z)
  local yawRate = 0
  if ap.lastYaw then
    local dy = yaw - ap.lastYaw
    if dy > math.pi then dy = dy - 2 * math.pi elseif dy < -math.pi then dy = dy + 2 * math.pi end
    yawRate = dt > 0 and dy / dt or 0
  end
  ap.lastYaw = yaw
  -- backing out of a wedge
  if ap.backing then
    if now - ap.backing.t > 1.3 then
      apKey("DOWN", false); apKey(ap.backing.steer, false)
      ap.backing = nil
      ap.stuckFor = 0
    else
      apKey("UP", false); apKey("DOWN", true)
      apKey(ap.backing.steer == "LEFT" and "RIGHT" or "LEFT", false); apKey(ap.backing.steer, true)
      return
    end
  end
  local look = 10 + speed * 0.9
  local target, turn = alongRoute(here, look, 25 + speed * 2.2)
  local d = target - here
  local ang = math.atan(fdot(d, right), fdot(d, fwd))
  -- where the heading will be when the key arrives
  local pred = ang - yawRate * 0.3
  -- speed for the turn ahead
  local vt = math.max(9, vmax - (vmax - 9) * math.min(1, turn / (math.pi / 2)))
  if math.abs(ang) > 0.6 then vt = math.min(vt, 9) end
  if speed > vt + 4 and speed > 6 then
    apKey("UP", false); apKey("DOWN", true)
  elseif speed > vt then
    apKey("UP", false); apKey("DOWN", false)
  else
    apKey("DOWN", false); apKey("UP", true)
  end
  if now - ap.lastSteer > 0.08 then
    ap.lastSteer = now
    local band = 0.04
    if pred > band then apKey("LEFT", false); apKey("RIGHT", true)
    elseif pred < -band then apKey("RIGHT", false); apKey("LEFT", true)
    else apKey("LEFT", false); apKey("RIGHT", false) end
  end
  -- stuck: throttle held and not moving, or facing well off the road
  if speed < 3 and ap.keys.UP then ap.stuckFor = ap.stuckFor + dt else ap.stuckFor = 0 end
  if ap.stuckFor > 1.5 then
    ap.recoveries = ap.recoveries + 1
    ap.backing = { t = now, steer = ang > 0 and "LEFT" or "RIGHT" }
    T.log("autopilot: stuck at %s, backing out (%d)", T.vecStr(here), ap.recoveries)
  end
  ap.ang, ap.vt = ang, vt
end

-------------------------------------------------------------------------------
-- stars_run
-------------------------------------------------------------------------------
local sr
local function groundBelow(p)
  local hit = PHYS:Collide(v(p.x, p.y + 0.5, p.z), v(p.x, p.y - 30, p.z))
  return hit and hit.Point.y or nil
end

local function chasersNear(here)
  local n, nearest, list = 0, math.huge, {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then
      n = n + 1
      local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(here)
      nearest = math.min(nearest, d)
      list[#list + 1] = { i = i, cop = cop, d = d }
    end
  end
  return n, nearest, list
end

local function srEnd(T, how)
  if sr.ended then return end
  sr.ended = os.clock()
  apStop()
  T.log("KEYS release")
  local now = os.clock()
  local dur = sr.t0 and now - sr.t0 or 0
  local c = sr.contacts
  local maxJolt, maxOff, maxDmg, maxSpin = 0, 0, 0, 0
  local by = { mine = 0, theirs = 0 }
  for _, k in ipairs(c) do
    maxJolt = math.max(maxJolt, k.jolt)
    maxOff = math.max(maxOff, k.off or 0)
    maxDmg = math.max(maxDmg, k.dmg or 0)
    maxSpin = math.max(maxSpin, k.spin or 0)
    if k.mine >= k.theirs then by.mine = by.mine + 1 else by.theirs = by.theirs + 1 end
  end
  local dmg = Player.Car.CarDamage.DamageAmount - sr.dmg0
  local maxD = Player.Car.CarDamage.MaxDamage
  local info = api().wantedInfo()
  local ss = api().copsight.stats()
  T.log("RESULT stars_run escape: %s; lost by %s; sight: %d sightings, lost sight %d times (blocked %d, range %d), searches %d, longest unseen %.1f s; bust timer max %.2f s",
        how, tostring(info.lostBy), ss.sightings or 0, ss.lostSight or 0, ss.lostBlocked or 0, ss.lostRange or 0, ss.searches or 0,
        ss.maxUnseen or 0, sr.maxBusted or 0)
  T.log("RESULT stars_run %d stars%s: %s after %.1f s of driving; %.0f m driven, avg %.1f m/s, top %.1f m/s; beyond the escape distance (%.0f m) %.1f s in all, longest %.1f s (escape time %.1f s); nearest chasing cop: median %.0f m; most chasing %d",
        sr.stars, sr.noram and " (no ram)" or "", how, dur, sr.dist, dur > 0 and sr.dist / dur or 0, sr.top, sr.escD, sr.beyond,
        sr.beyondMax, sr.escT, (function()
          local t = {}
          for _, x in ipairs(sr.nearestSamples) do t[#t + 1] = x end
          table.sort(t)
          return t[math.max(1, math.floor(#t / 2))] or -1
        end)(), sr.mostChasing)
  T.log("RESULT stars_run contacts: %d with cops (%d you drove at, %d they drove at), max jolt %.1f m/s, max thrown off the line %.1f m in 1 s, max spin %.0f deg, max damage per contact +%.0f; damage +%.0f in all (max %.0f%s); busts held off none",
        #c, by.mine, by.theirs, maxJolt, maxOff, math.deg(maxSpin), maxDmg, dmg, maxD or -1,
        Player.IsMaxDamaged and ", wrecked" or "")
  local bad = sr.flipT >= 1.0 or sr.maxHeight > 2.5 or sr.maxVy > 8
  T.log("RESULT %sstars_run sanity: tilted (roof under the horizon) %.1f s, min up %.2f, max height above ground %.1f m, max upward speed %.1f m/s; autopilot: %d junctions, %d dead ends, %d times backed out",
        bad and "FAIL " or "", sr.flipT, sr.minUp, sr.maxHeight, sr.maxVy, ap and ap.junctions or 0, ap and ap.deadEnds or 0,
        ap and ap.recoveries or 0)
  T.log("SHOT run_end")
end

local function srTick(T, frame)
  if not sr or sr.ended then
    if sr and sr.ended and os.clock() - sr.ended > 1.5 and not sr.quit then sr.quit = true; T.quit() end
    return
  end
  local a = api()
  local now = os.clock()
  local dt = now - (sr.last or now)
  sr.last = now
  local here = T.carPos()
  local n, nearest, list = chasersNear(here)
  if not sr.t0 then
    -- waiting for the first cop to come near
    if frame % 60 == 0 then T.log("waiting: %d chasing, nearest %.0f m", n, nearest) end
    if nearest < 120 or now - sr.w0 > 40 then
      sr.t0, sr.lastPos, sr.dmg0 = now, here, Player.Car.CarDamage.DamageAmount
      local info = a.wantedInfo()
      sr.escD, sr.escT = info.escapeDistance, info.escapeTime
      T.log("chase starts: %d chasing, nearest %.0f m; escape: %.0f m for %.1f s, bust %.2f s, ram %s",
            n, nearest, sr.escD, sr.escT, info.bustTime, tostring(info.ram))
      if not apStart(T) then T.log("RESULT FAIL stars_run: the autopilot found no road"); srEnd(T, "no road"); return end
      T.log("SHOT run_start")
    end
    return
  end
  local pend = a.respawnPending()
  if pend then srEnd(T, string.upper(pend)); return end
  if a.getWanted() == 0 then srEnd(T, "LOST THEM"); return end
  if now - sr.t0 > 150 then srEnd(T, "STILL WANTED"); return end
  apTick(T, dt, sr.vmax)
  -- distance, speed
  sr.dist = sr.dist + flat(here, sr.lastPos)
  sr.lastPos = here
  local speed = T.carSpeed()
  sr.top = math.max(sr.top, speed)
  sr.mostChasing = math.max(sr.mostChasing, n)
  if nearest > sr.escD then
    sr.beyondRun = sr.beyondRun + dt
    sr.beyond = sr.beyond + dt
    sr.beyondMax = math.max(sr.beyondMax, sr.beyondRun)
  else
    sr.beyondRun = 0
  end
  -- attitude
  local m = Player.Car.Instance:GetMatrix()
  local up = m:GetRow(1)
  sr.minUp = math.min(sr.minUp, up.y)
  local function context()
    local best, bd = nil, math.huge
    for _, cc in ipairs(list) do if cc.d < bd then best, bd = cc, cc.d end end
    local lc = sr.lastContact
    return string.format("you %.1f m/s; nearest cop #%s %.1f m doing %.1f m/s; last contact %s", speed,
      best and best.i or "-", bd, best and T.carSpeed(best.cop.Car) or 0,
      lc and string.format("cop #%d %.1f s ago (jolt %.1f, cop %.1f m/s)", lc.cop, now - lc.at, lc.jolt, lc.copSpeed) or "none")
  end
  if up.y < 0.3 and not sr.tilted then
    sr.tilted = now
    T.log("TILT at +%.1f s: up %.2f; %s", now - sr.t0, up.y, context())
    T.log("SHOT run_tilt")
  elseif up.y > 0.8 and sr.tilted then
    T.log("TILT over after %.1f s", now - sr.tilted)
    sr.tilted = nil
  end
  if up.y < 0 then sr.flipT = sr.flipT + dt end
  local vel = Player.Car:GetICS().Velocity
  if vel.y > 6 and not (sr.launchAt and now - sr.launchAt < 2) then
    sr.launchAt = now
    T.log("LAUNCH at +%.1f s: %.1f m/s upwards; %s", now - sr.t0, vel.y, context())
  end
  sr.maxVy = math.max(sr.maxVy, vel.y)
  local stars = a.getWanted()
  if sr.lastStars and stars ~= sr.lastStars then
    local cs = a.crimeStats()
    local last = cs.last
    T.log("STARS %d -> %d at +%.1f s; last crime %s", sr.lastStars, stars, now - sr.t0,
          last and string.format("%s %.1f s ago (seen %s)", last.kind, now - last.at, tostring(last.seen)) or "none")
  end
  sr.lastStars = stars
  if frame % 10 == 0 then
    local g = groundBelow(here)
    if g then sr.maxHeight = math.max(sr.maxHeight, here.y - g - 0.6) end
  end
  -- cop contacts: a jolt with a cop body close
  if sr.vel then
    local dv = v(vel.x - sr.vel.x, vel.y - sr.vel.y, vel.z - sr.vel.z)
    local jolt = math.sqrt(dv.x * dv.x + dv.y * dv.y + dv.z * dv.z)
    if jolt >= 3 then
      local best, bd = nil, math.huge
      for _, c in ipairs(list) do if c.d < bd then best, bd = c, c.d end end
      if best and bd < 7 and (not sr.lastContact or now - sr.lastContact.at > 0.7) then
        local cp = best.cop.Car.Instance:GetMatrix():GetRow(3)
        local dir = unit(cp - here)
        local cv = best.cop.Car:GetICS().Velocity
        local k = { at = now, cop = best.i, jolt = jolt, mine = fdot(sr.vel, dir), theirs = -fdot(cv, dir),
                    speed = math.sqrt(sr.vel.x ^ 2 + sr.vel.z ^ 2), copSpeed = math.sqrt(cv.x ^ 2 + cv.z ^ 2),
                    pos = here, vel = v(sr.vel.x, 0, sr.vel.z), dmg0 = Player.Car.CarDamage.DamageAmount, yaw0 = math.atan(m:GetRow(2).x, m:GetRow(2).z) }
        sr.contacts[#sr.contacts + 1] = k
        sr.lastContact = k
        sr.pending[#sr.pending + 1] = k
      end
    end
  end
  sr.vel = v(vel.x, vel.y, vel.z)
  -- 1 s after a contact: how far off the line it would have taken, damage, spin
  for idx = #sr.pending, 1, -1 do
    local k = sr.pending[idx]
    if now - k.at >= 1.0 then
      table.remove(sr.pending, idx)
      local expect = k.pos + k.vel * (now - k.at)
      local dir = unit(k.vel)
      local off = here - expect
      k.off = math.abs(off.x * dir.z - off.z * dir.x)  -- sideways off the line it was on
      k.dmg = Player.Car.CarDamage.DamageAmount - k.dmg0
      local yaw1 = math.atan(m:GetRow(2).x, m:GetRow(2).z)
      local dy = math.abs(yaw1 - k.yaw0)
      if dy > math.pi then dy = 2 * math.pi - dy end
      k.spin = dy
      T.log("CONTACT %d cop #%d at %.1f s: jolt %.1f m/s, you %.1f m/s (%.1f towards it), cop %.1f m/s (%.1f towards you); 1 s later: thrown %.1f m off your line, turned %.0f deg, damage +%.0f",
            #sr.contacts, k.cop, k.at - sr.t0, k.jolt, k.speed, k.mine, k.copSpeed, k.theirs, k.off, math.deg(dy), k.dmg)
    end
  end
  local winfo = a.wantedInfo()
  sr.maxBusted = math.max(sr.maxBusted or 0, winfo.bustedFor or 0)
  if frame % 60 == 0 then
    local info = winfo
    sr.nearestSamples[#sr.nearestSamples + 1] = nearest
    T.log("CHASE +%.0fs %d stars calm %.1f/%.1f s | sight %s | bust %.2f/%.2f x%.2f | %d chasing, nearest %.0f m | car %.1f m/s (target %.0f), steer err %.0f deg, keys %s%s%s%s | damage +%.0f | route %d pts",
          now - sr.t0, info.stars, info.calmFor, info.escapeTime, tostring(info.sight), info.bustedFor or 0, info.bustTime,
          info.bustRate or 1, n, nearest, speed, ap.vt or 0, math.deg(ap.ang or 0),
          ap.keys.UP and "U" or "", ap.keys.DOWN and "D" or "", ap.keys.LEFT and "L" or "", ap.keys.RIGHT and "R" or "",
          Player.Car.CarDamage.DamageAmount - sr.dmg0, #ap.route)
  end
  local shotN = math.floor((now - sr.t0) / 20)
  if shotN > (sr.shots or 0) then sr.shots = shotN; T.log("SHOT run_%d", shotN) end
end

local function starsRun()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local mode = to()
        local stars = tonumber(mode:match("^(%d)")) or 4
        local c = cfg()
        sr = { stars = stars, noram = mode:find("noram") ~= nil, w0 = os.clock(), dist = 0, top = 0, beyond = 0, beyondRun = 0,
               beyondMax = 0, minUp = 1, flipT = 0, maxHeight = 0, maxVy = 0, contacts = {}, pending = {}, nearestSamples = {},
               mostChasing = 0, vmax = 30 }
        if sr.noram then c.copRamFrom = 99; T.log("copRamFrom off (comparison: cops brake and box in)") end
        if mode:find("nocap") then c.copChaseOver = nil; T.log("copChaseOver off (comparison: the game's own chase while you drive)") end
        if mode:find("old") then
          -- the tuning before escape-tuning (2026-12-07), for comparison
          c.carSight, c.calmDecay, c.bustStruggleRate = false, nil, 1.0
          c.alertRange = { 250, 450, 800, 1000, 1200 }
          c.copChaseOver, c.copChaseFarOver, c.copChaseMinCap, c.copChaseNear = { 3, 4, 5, 6, 8 }, 0.0, 0, nil
          c.bustCoastSpeed = nil
          c.bustTimeScale = { 1.0, 1.0, 0.85, 0.75, 0.6 }
          c.escapeDistanceScale = { 1.0, 1.1, 1.25, 1.4, 1.6 }
          T.log("old chase tuning (comparison: before escape-tuning)")
        end
        if mode:find("nosight") then c.carSight = false; T.log("carSight off (only the distance rule)") end
        -- _pin: the stars stay at the starting level (maxWanted): the
        -- autopilot's own crashes and the long-chase star otherwise raise
        -- them mid-run, so a "2 star" run was mostly a 3-4 star one
        if mode:find("pin") then c.maxWanted = stars; T.log("stars pinned at %d (maxWanted)", stars) end
        -- _nospot: London's carSpotRange off (the tuning before london-escape)
        if mode:find("nospot") then c.carSpotRange = nil; T.log("carSpotRange off (comparison)") end
        turnMode = mode:find("turn") ~= nil
        if turnMode then T.log("autopilot: turns off the road at junctions (_turn)") end
        math.randomseed(4242)
      end },
    { at = 60, run = function(T)
        for _ = 1, sr.stars do api().raiseWanted("test") end
        local info = api().wantedInfo()
        T.log("wanted %d stars: cops %d, alert %.0f m, ram %s, escape %.0f m / %.1f s, bust %.2f s", info.stars, info.cops,
              info.alertRange, tostring(info.ram), info.escapeDistance, info.escapeTime, info.bustTime)
        local sp = cfg().carSpotRange
        T.log("car sight %s m, spot again %s m (city '%s')", tostring(cfg().carSightRange[math.min(sr.stars, 5)]),
              type(sp) == "table" and tostring(sp[math.min(sr.stars, #sp)]) or tostring(sp), string.lower(tostring(Level.Name)))
      end },
    { from = 61, to = 1e9, each = function(T, frame) srTick(T, frame) end },
    { at = 20000, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.stars_run = starsRun()
end

return F
