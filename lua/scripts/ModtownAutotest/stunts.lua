-- Modtown Madness 2 autotest: stunts (stunts branch, ModtownMadness/stunts.lua).
-- Registered from main.lua.
--
--   stunts to=<mode> [city=london]
--         drive    the autopilot (real keys) at 20 m/s for 50 s: every flight
--                  and every pass with its numbers, and what was paid
--         fast     the same at 35 m/s
--         hills    the city's steepest drops from a junction at a steady 20 m/s
--         crests   the same flat out, from 25 and 35 m/s: air times
--         combo    three police cars rolling, passed at half a metre: x2 or x3
--         still, lane, touch   the same standing, a lane off, scraped: nothing
--         quiet    combo in a mission (real M): told once at its end
--         shots    4 stars, the cops' shots made quick and sure: a hit is no bump
--         hurt     combo with a shot's damage every 0.3 s, a star after the first
--                  one: still paid, told once at its end
--         shoved   hop with a police car leaning on you till the take-off: nothing
--         hung     1.1 s with no wheel down but falling at 8 m/s2 (a car tipped
--                  or hung up in a crash): nothing; control cfg=stuntFallMin:5
--         busted   busted, then E pressed, in the air: nothing paid; back in the
--                  car (real E) a jump pays again
--         chase    three stars, the autopilot at 30 m/s for 45 s: what a chase pays
--         jump     a crest four times: full pay, then less; the save, the P page
--         hop      thrown up on a flat road: a paid jump anywhere
--         tele     moved in the air, sliding on the roof: nothing
--         water    sf, off the pier into the bay: nothing
--         off      control, run with cfg=stunts:false

local F = {}
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end
local function api() return H.onfootApi() end
local function X() return api().stunts() end
local function st() return X().state() end
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then error("stop", 0) end
end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do
    if fn() then return os.clock() - t end
    coroutine.yield()
  end
end
local function shot(n) T.log("SHOT %s", n); wait(0.4) end

-- every flight and pass the module sees, whatever it makes of them
local seen = nil
local function watch()
  seen = { flights = {}, passes = {}, bumps = 0, shotBumps = 0, landings = {}, faults = {} }
  X().trace = function(kind, e)
    if kind == "flight" then
      seen.flights[#seen.flights + 1] = e
      if e.air > 0.25 then
        T.log("FLIGHT %.2f s, %.1f m, %+.1f m, from %.1f m/s, fell at %.1f m/s2: %s", e.air, e.dist, e.to.y - e.from.y, e.speed, e.fall, tostring(e.fault))
      end
    elseif kind == "landing" then
      seen.landings[#seen.landings + 1] = e
      T.log("LANDING %s (up %.2f, %.1f m/s, damage +%.2f)", tostring(e.fault or "clean"), e.up, e.speed, e.damage)
    elseif kind == "pass" then
      seen.passes[#seen.passes + 1] = e
      local k = e.fault or "paid"
      seen.faults[k] = (seen.faults[k] or 0) + 1
      T.log("PASS-BY %s gap %.2f m, %.1f m/s, closing %.1f, theirs %.1f: %s", e.key, e.gap, e.speed, e.closing, e.theirs, k)
    elseif kind == "bump" then
      seen.bumps = seen.bumps + 1
      if e.jolt < 0.3 and math.abs(e.damage - Player.Car.CarDamage.MaxDamage * H.modCfg.copGunCarHit) < 3 then seen.shotBumps = seen.shotBumps + 1 end
      T.log("BUMP jolt %.1f m/s, damage +%.0f", e.jolt, e.damage)
    elseif kind == "combo" then T.log("COMBO x%d $%d", e.n, e.cash)
    else T.log("%s %.1f m (could %.1f)", kind, e.moved or -1, e.could or -1) end
  end
end
local function quantiles(list, key)
  local t = {}
  for _, e in ipairs(list) do t[#t + 1] = e[key] end
  table.sort(t)
  if #t == 0 then return "none" end
  local function q(f) return t[math.max(1, math.ceil(#t * f))] end
  return string.format("n %d, median %.2f, 90%% %.2f, 95%% %.2f, max %.2f", #t, q(0.5), q(0.9), q(0.95), t[#t])
end
local function summary(what)
  local s, f = st().stats, {}
  for k, n in pairs(seen.faults) do f[#f + 1] = k .. " " .. n end
  table.sort(f)
  T.log("RESULT %s: jumps paid %d, near misses paid %d, cash $%d, bumps %d", what, s.jumps, s.misses, s.cash, seen.bumps)
  T.log("RESULT %s: air time (s) %s", what, quantiles(seen.flights, "air"))
  T.log("RESULT %s: gap passing (m) %s; %s", what, quantiles(seen.passes, "gap"), table.concat(f, ", "))
end

local MODE = {}

local function drive(secs, vmax)
  if not H.pilot.start(false) then T.log("(autopilot: no route yet)") end
  local t0, last, km, p0 = os.clock(), os.clock(), 0, T.carPos()
  while os.clock() - t0 < secs do
    local now = os.clock()
    H.pilot.tick(now - last, vmax)
    last = now
    local p = T.carPos()
    if p:Dist(p0) < 10 then km = km + p:Dist(p0) / 1000 end
    p0 = v(p.x, p.y, p.z)
    coroutine.yield()
  end
  H.pilot.stop()
  T.log("KEYS release")
  T.log("RESULT drove %.2f km in %.0f s", km, secs)
end

-- the crests: where a road drops away from a junction (sf's hills), with a
-- straight run-up of RUN m through the junction: { p (run-up's start), d, top, drop }
local RUN = 50
local function groundNear(x, y, z)
  local hit = PHYS:Collide(v(x, y + 4, z), v(x, y - 6, z))
  return hit and hit.Point.y
end
local function crests(n)
  local list = {}
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local k = path and path.NumVerts or 0
    for side = 0, 1 do
      if k >= 2 and path:GetLaneCount(side) > 0 then
        for _, from in ipairs({ 0, k - 1 }) do
          local step = from == 0 and 1 or -1
          local a, s, l, b = path:GetLaneVertex(from, 0, side), from, 0, nil
          while l < 20 and s + step >= 0 and s + step < k do
            s = s + step
            b = path:GetLaneVertex(s, 0, side)
            l = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
          end
          if l >= 20 and l < 200 and (a.y - b.y) / l > 0.1 then
            list[#list + 1] = { drop = (a.y - b.y) / l, top = v(a.x, a.y, a.z), d = v((b.x - a.x) / l, 0, (b.z - a.z) / l), path = i }
          end
        end
      end
    end
  end
  table.sort(list, function(a, b) return a.drop > b.drop end)
  T.log("%d roads drop away from a junction", #list)
  local out = {}
  for _, c in ipairs(list) do
    local good = true
    for _, o in ipairs(out) do if o.top:Dist(c.top) < 60 then good = false end end
    local q = c.top
    for s = 10, RUN, 10 do
      if not good then break end
      local x, z = c.top.x - c.d.x * s, c.top.z - c.d.z * s
      local y = groundNear(x, q.y, z)
      local nq = y and v(x, y, z)
      good = nq ~= nil and math.abs(y - q.y) < 2.5 and api().copsight.lineClear(v(q.x, q.y + 1.2, q.z), v(x, y + 1.2, z))
      q = nq
    end
    if good then
      local before = groundNear(c.top.x - c.d.x * (RUN - 8), q.y, c.top.z - c.d.z * (RUN - 8))
      c.p, c.d = q, v(c.d.x, before and (before - q.y) / 8 or 0, c.d.z)
      out[#out + 1] = c
    end
    if #out >= n then break end
    if #out % 3 == 0 then coroutine.yield() end
  end
  return out
end
-- how long X.update takes, from here on: { n, sum, max, saves, saveMax } (s),
-- less this test's own logging in it (trace) and the save file, timed apart
local cost = nil
local function timed()
  cost = { n = 0, sum = 0, max = 0, saves = 0, saveMax = 0 }
  local apart = 0
  local mod, P = X(), api().persist
  local inner, trace, save = mod.update, mod.trace, P.save
  mod.trace = function(...) local t = os.clock(); trace(...); apart = apart + os.clock() - t end
  P.save = function(...)
    local t = os.clock()
    local res = save(...)
    t = os.clock() - t
    apart, cost.saves, cost.saveMax = apart + t, cost.saves + 1, math.max(cost.saveMax, t)
    return res
  end
  mod.update = function(...)
    apart = 0
    local kb, t = collectgarbage("count"), os.clock()
    inner(...)
    t = os.clock() - t
    if t > 0.004 then T.log("SLOW %.1f ms, %.1f of it logging or saving, memory %+.0f kB", 1000 * t, 1000 * apart, collectgarbage("count") - kb) end
    t = t - apart
    cost.n, cost.sum, cost.max = cost.n + 1, cost.sum + t, math.max(cost.max, t)
  end
end

-- on the road at p facing d (up the slope too), already going `speed`
local function launch(p, d, speed)
  local l = math.sqrt(d.x * d.x + d.z * d.z)
  H.CJ.placeCar(p, v(d.x / l, 0, d.z / l))
  local down = PHYS:Collide(v(p.x, p.y + 3, p.z), v(p.x, p.y - 5, p.z))
  local y = down and down.Point.y or p.y
  local bx, by, bz = -d.x, -d.y, -d.z
  local n = math.sqrt(bx * bx + by * by + bz * bz); bx, by, bz = bx / n, by / n, bz / n
  local rx, rz = bz * 1, -bx * 1
  local rl = math.sqrt(rx * rx + rz * rz); rx, rz = rx / rl, rz / rl
  -- up = back x right
  local ux, uy, uz = by * rz, bz * rx - bx * rz, -by * rx
  local ics = Player.Car:GetICS()
  ics:SetMatrix(Matrix34(rx, 0, rz, ux, uy, uz, bx, by, bz, p.x, y + 0.6, p.z))
  ics.Velocity = v(-bx * speed, -by * speed, -bz * speed)
  ics.AngVelocity = v(0, 0, 0)
end
local function crestRuns(what, speeds, keep)
  watch()
  local list = crests(7)
  ok(#list > 0, "%d crests", #list)
  for k, c in ipairs(list) do
    for _, speed in ipairs(speeds) do
      T.log("crest %d: path %d, slope %.2f at %s, %d m/s", k, c.path, c.drop, T.vecStr(c.top), speed)
      launch(c.p, c.d, speed)
      local t0, up, snapped = os.clock(), nil, false
      while os.clock() - t0 < (keep and 6 or 3) or (st().land and os.clock() - t0 < 8) do
        local want = not keep or T.carSpeed() < speed  -- (keep: held at that speed)
        if want ~= up then up = want; T.log("KEYS %s UP", up and "down" or "up") end
        if not snapped and st().fly and st().t - st().fly.at > 0.4 then snapped = true; T.log("SHOT stunts_crest%d_%d", k, speed) end
        coroutine.yield()
      end
      T.log("KEYS up UP")
    end
  end
  summary(what)
end
function MODE.crests() crestRuns("crests", { 25, 35 }) end
function MODE.hills() crestRuns("hills", { 20 }, true) end

function MODE.drive() watch(); timed(); drive(50, 20); summary("drive") end
function MODE.fast()
  local P = api().persist
  P.useFile()
  watch(); timed(); drive(50, 35); summary("fast")
  for _ = 1, 10 do P.save("test"); wait(0.2) end
  T.log("RESULT the save file: %d written, longest %.1f ms", cost.saves, 1000 * cost.saveMax)
  os.remove(P.file()); os.remove(P.file() .. ".bak")
  T.log("RESULT cost a frame: mean %.3f ms, max %.3f ms (%d frames)", 1000 * cost.sum / cost.n, 1000 * cost.max, cost.n)
end

-- three police cars 28, 44 and 60 m ahead, `off` m to your right (middle to
-- middle) rolling at `theirs` m/s; you pass them at 25 m/s with real UP
-- (held on that line by the test, beside wherever you are across the road)
local function convoy(off, theirs, vmax, each)
  H.placeOnOpenRoad(T); wait(0.5)
  local m = Player.Car.Instance:GetMatrix()
  local p, b, r = m:GetRow(3), m:GetRow(2), m:GetRow(0)
  local cars = {}
  for k = 0, 2 do
    local cop = AIMAP:Police(k)
    local d = 28 + 16 * k
    local sim = cop.Car.CarSim
    local x, z = p.x - b.x * d + r.x * off, p.z - b.z * d + r.z * off
    sim.ResetPosition = v(x, (groundNear(x, p.y - b.y * d, z) or p.y) + 0.6, z)
    sim.ResetRotation = math.atan(b.x, b.z)
    cop:Reset()
    cop.ChasePlayers = false
    cars[#cars + 1] = cop
  end
  wait(0.5)
  T.log("SHOT stunts_convoy")
  Player.Car:GetICS().Velocity = v(-b.x * 25, 0, -b.z * 25)
  local t0, up = os.clock(), nil
  while os.clock() - t0 < 6.5 do
    if each then each() end
    local me = Player.Car:GetICS():GetPosition()
    local side = (me.x - p.x) * r.x + (me.z - p.z) * r.z + off
    for _, cop in ipairs(cars) do
      local ics = cop.Car:GetICS()
      local q = ics:GetPosition()
      local mv = Player.Car:GetICS().Velocity
      local over = 6 * (side - (q.x - p.x) * r.x - (q.z - p.z) * r.z) + mv.x * r.x + mv.z * r.z
      over = math.max(-5, math.min(5, over))
      ics.Velocity = v(-b.x * theirs + r.x * over, ics.Velocity.y, -b.z * theirs + r.z * over)
      ics.AngVelocity = v(0, 0, 0)
    end
    local want = T.carSpeed() < (vmax or 27) and os.clock() - t0 < 4.5
    if want ~= up then up = want; T.log("KEYS %s UP", up and "down" or "up") end
    local n = st().stats.misses
    if n ~= F.shotAt and n > 0 then F.shotAt = n; T.log("SHOT stunts_miss%d", n) end
    coroutine.yield()
  end
  T.log("KEYS up UP")
end
local function cash() return api().persist.data().cash end
function MODE.combo()
  watch()
  local before = cash()
  convoy(2.7, 5)
  summary("combo")
  local s = st().stats
  local best = api().persist.data().best_combo
  ok(s.misses >= 2 and best == s.misses, "%d near misses in a row, best combo %d", s.misses, best)
  ok(cash() - before == s.cash and s.cash >= 25 and s.cash <= 115, "$%d for them", s.cash)
end
-- passed as near, but they stand still
function MODE.still()
  watch(); convoy(2.7, 0); summary("still")
  ok(#seen.passes >= 3 and st().stats.misses == 0, "%d passed standing: nothing", #seen.passes)
end
-- a lane further off
function MODE.lane()
  watch(); convoy(4.0, 5); summary("lane")
  ok(#seen.passes >= 3 and st().stats.misses == 0, "%d passed a lane off: nothing", #seen.passes)
end
-- scraped
function MODE.touch()
  watch(); convoy(1.6, 5); summary("touch")
  ok((seen.faults.touched or 0) + seen.bumps > 0 and st().stats.misses == 0, "touched: nothing")
end
-- the same as combo in a mission: only the finished combo is told, once line 1 is free
function MODE.quiet()
  watch()
  local lines = {}
  api().watchHud(function(t) lines[#lines + 1] = t; T.log("HUD '%s'", t); if t:find("near misses") then F.told = os.clock() end end)
  H.modCfg.carJobs = true
  wait(1); T.log("KEYS tap M"); wait(5)
  ok(require("scripts/ModtownMadness/missions").active(), "a mission runs")
  convoy(2.7, 5)
  untilTrue(4, function() return F.told end)
  shot("stunts_quiet"); wait(1)
  summary("quiet")
  local each, all = 0, 0
  for _, t in ipairs(lines) do
    if t:find("^Near miss") or t:find("^Best near") then each = each + 1 end
    if t:find("near misses") then all = all + 1 end
  end
  ok(st().stats.misses >= 2 and each == 0 and all == 1, "%d near misses, told one by one %d, as a combo %d", st().stats.misses, each, all)
end

-- shot at while passing them: the hits are damage, not bumps
function MODE.shots()
  local c = H.modCfg
  c.copGunFirst, c.copGunEvery, c.copGunEach, c.copGunCarAim, c.copGunRange, c.copGunCarHit = 0, 0.2, 0, 100, 150, 0.01
  watch()
  for _ = 1, 4 do api().raiseWanted("test") end
  convoy(4.0, 0)
  wait(5)
  shot("stunts_shots")
  summary("shots")
  local hits, one = api().copguns().state().hits, Player.Car.CarDamage.MaxDamage * c.copGunCarHit
  T.log("stars %d, hits on the car %d, bumps from a shot alone %d", api().getWanted(), hits, seen.shotBumps)
  ok(hits >= 3, "%d shots hit the car", hits)
  ok(seen.shotBumps == 0, "a shot (%.0f) taken for a bump %d times", one, seen.shotBumps)
end
function MODE.hurt()
  watch()
  local told, nextAt, one = nil, 0, 0.005
  api().watchHud(function(t) T.log("HUD '%s'", t); if t:find("near misses") then told = t end end)
  local starred = false
  convoy(2.7, 5, nil, function()
    -- (what copguns.lua does on a hit)
    if os.clock() >= nextAt then
      nextAt = os.clock() + 0.3
      local dmg, cg = Player.Car.CarDamage, api().copguns().state()
      dmg:AddDamage(dmg.MaxDamage * one)
      cg.car = cg.car + one
    end
    if st().stats.misses == 1 and not starred then starred = true; api().raiseWanted("test") end
  end)
  untilTrue(6, function() return told end)
  shot("stunts_hurt")
  summary("hurt")
  ok(st().stats.misses >= 2 and told ~= nil, "%d near misses while shot at, told '%s'", st().stats.misses, tostring(told))
end

-- up in the air at 25 m/s on the open road
local function hopNow(up, each)
  H.placeOnOpenRoad(T); wait(0.5)
  local b = Player.Car.Instance:GetMatrix():GetRow(2)
  Player.Car:GetICS().Velocity = v(-b.x * 25, 0, -b.z * 25)
  T.log("KEYS down UP")
  local t0 = os.clock()
  while os.clock() - t0 < 1.6 do if each then each() end; coroutine.yield() end
  Player.Car:GetICS().Velocity = v(-b.x * 25, up, -b.z * 25)
  return untilTrue(1, function() return st().fly and st().t - st().fly.at > 0.3 end)
end
function MODE.hung()
  watch()
  hopNow(6.5)
  local ics, t0 = Player.Car:GetICS(), os.clock() - 0.3
  untilTrue(3, function()
    local w = ics.Velocity
    ics.Velocity = v(w.x, 6.5 - 8 * (os.clock() - t0), w.z)
    return not st().fly
  end)
  wait(2); T.log("KEYS up UP"); shot("stunts_hung"); summary("hung")
  local f = seen.flights[#seen.flights]
  for _, e in ipairs(seen.flights) do if e.air > 0.9 then f = e end end
  ok(f and f.air > 0.9 and st().stats.jumps == 0, "%.2f s in the air falling at %.1f: %s", f and f.air or 0, f and f.fall or 0, f and tostring(f.fault) or "no flight")
end
function MODE.shoved()
  watch()
  local cop, placed = AIMAP:Police(0), false
  local good = hopNow(13, function()
    local m, mine = Player.Car.Instance:GetMatrix(), Player.Car:GetICS()
    local p, r, b = m:GetRow(3), m:GetRow(0), m:GetRow(2)
    if not placed then
      placed = true
      cop.Car.CarSim.ResetPosition = p + r * 2.4 + v(0, 0.4, 0)
      cop.Car.CarSim.ResetRotation = math.atan(b.x, b.z)
      cop:Reset(); cop.ChasePlayers = false
    end
    local w = mine.Velocity
    cop.Car:GetICS().Velocity = v(w.x - r.x * 1.5, w.y, w.z - r.z * 1.5)
  end)
  ok(good, "in the air")
  T.log("SHOT stunts_shoved")
  wait(3); T.log("KEYS up UP"); summary("shoved")
  local f
  for _, e in ipairs(seen.flights) do if e.air > 0.9 then f = e end end
  ok(f and f.fault == "shoved" and st().stats.jumps == 0, "%.2f s in the air: %s", f and f.air or 0, f and tostring(f.fault) or "no flight")
end
function MODE.busted()
  watch()
  -- E in the air
  ok(hopNow(14), "in the air")
  T.log("KEYS up UP"); T.log("KEYS tap E")
  wait(4)
  T.log("E in the air: on foot %s, jumps paid %d", tostring(api().isOnFoot()), st().stats.jumps)
  if api().isOnFoot() then T.log("KEYS tap E"); untilTrue(6, function() return not api().isOnFoot() and not api().entryCam().busy() end) end
  local n = st().stats.jumps
  ok(hopNow(14), "in the air")
  api().forceRespawn("busted")
  T.log("KEYS up UP"); shot("stunts_busted")
  ok(untilTrue(12, function() return api().isOnFoot() and not api().respawnPending() end), "released")
  wait(2)
  ok(st().stats.jumps == n and not st().fly and not st().land and not st().combo, "nothing paid, nothing left over")
  local m = Player.Car.Instance:GetMatrix()
  api().placePed(m:GetRow(3) + m:GetRow(0) * -1.8)
  wait(0.5); T.log("KEYS tap E")
  ok(untilTrue(10, function() return not api().isOnFoot() and not api().entryCam().busy() end), "in the car again")
  wait(1)
  ok(st().stats.jumps == n, "getting in paid nothing")
  -- (traffic can be in the way: three goes)
  for _ = 1, 3 do
    if hopNow(11) and untilTrue(4, function() return st().stats.jumps > n end) then break end
  end
  ok(st().stats.jumps > n, "a jump pays again")
  T.log("KEYS up UP"); shot("stunts_again"); summary("busted")
end

function MODE.chase()
  watch()
  for _ = 1, 3 do api().raiseWanted("test") end
  drive(45, 30); summary("chase"); T.log("stars %d", api().getWanted())
end

-- the best crest of the city jumped four times: full pay, half, a quarter, nothing
local function jumpOnce(c, speed)
  local n = st().stats.jumps
  F.tries = (F.tries or 0) + 1
  launch(c.p, c.d, speed)
  T.log("KEYS down UP")
  local t0, snapped = os.clock(), false
  local got = nil
  while os.clock() - t0 < 5 do
    if not snapped and st().fly and st().t - st().fly.at > 0.4 then snapped = true; T.log("SHOT stunts_air%d", F.tries) end
    if st().stats.jumps > n and not got then got = os.clock() end
    if got and os.clock() - got > 0.3 then break end
    coroutine.yield()
  end
  T.log("KEYS up UP")
  if got then shot("stunts_jump" .. F.tries) end
  return got ~= nil
end
function MODE.jump()
  local P = api().persist
  local file = H.modCfg.saveFileTest or "modtown_save_test.txt"
  os.remove(file); os.remove(file .. ".bak")
  P.useFile()
  watch()
  -- the first crest that pays, then the same one again and again: the share
  -- of a flight's full pay each time
  local got, tries, list = {}, 0, crests(7)
  for _, c in ipairs(list) do
    local here = 0
    while tries < 14 and #got < 4 do
      local before = st().stats.cash
      tries = tries + 1
      if jumpOnce(c, 35) then
        local full = 0
        for _, f in ipairs(seen.flights) do if not f.fault and not f.told then f.told = true; full = math.max(full, X().jumpPay(f.air)) end end
        got[#got + 1] = string.format("%.2f", (st().stats.cash - before) / full)
      else
        here = here + 1  -- (the first launch of a run is slower: two goes each)
        if #got == 0 and here >= 2 then break end
      end
    end
  end
  local shares = table.concat(got, " ")
  T.log("RESULT the same crest, %d tries, %d paid: shares of the full pay %s", tries, #got, shares)
  ok(#got == 4 and tonumber(got[1]) > 0.9 and math.abs(got[2] - 0.5) < 0.06 and math.abs(got[3] - 0.25) < 0.06 and tonumber(got[4]) == 0, "less each time")
  local best = 0
  for _, f in ipairs(seen.flights) do if not f.fault then best = math.max(best, math.floor(f.dist + 0.5)) end end
  T.log("best_jump %d (longest flight %d)", P.data().best_jump, best)
  local f = io.open(P.file(), "rb")
  local text = f and f:read("*a") or ""
  if f then f:close() end
  ok(text:find("best_jump=" .. P.data().best_jump, 1, true) and P.data().best_jump > 0, "best_jump=%d in the file", P.data().best_jump)
  wait(3)
  T.log("KEYS tap P")
  ok(untilTrue(22, function() return tostring((P.state() or {}).lastText):find("Best jump") end), "P: '%s'", tostring(P.state().lastText))
  shot("stunts_page")
  os.remove(P.file()); os.remove(P.file() .. ".bak")
end
-- thrown up at 10 m/s on the open road (a crest that pays is hard to find in
-- London): paid, told, saved
function MODE.hop()
  watch()
  local b = Player.Car.Instance:GetMatrix():GetRow(2)
  T.log("KEYS down UP")
  Player.Car:GetICS().Velocity = v(-b.x * 25, 0, -b.z * 25)
  wait(1.6)  -- (clear of the traffic at the start)
  Player.Car:GetICS().Velocity = v(-b.x * 25, 11, -b.z * 25)
  local before = cash()
  ok(untilTrue(5, function() return st().stats.jumps > 0 end), "a jump paid $%d", cash() - before)
  T.log("KEYS up UP"); shot("stunts_hop"); summary("hop")
end
-- in the air: put elsewhere; then sliding on the roof
function MODE.tele()
  watch()
  local list, moved = crests(4), 0
  for _, c in ipairs(list) do
    launch(c.p, c.d, 35)
    T.log("KEYS down UP")
    local air = untilTrue(4, function() return st().fly and st().t - st().fly.at > 0.6 end)
    T.log("KEYS up UP")
    if air then
      H.placeOnOpenRoad(T)
      wait(2)
      moved = moved + 1
      T.log("moved in the air (%s)", tostring(air))
    end
  end
  H.placeOnOpenRoad(T); wait(1)
  local ics = Player.Car:GetICS()
  local m = ics:GetMatrix()
  local x, b, p = m:GetRow(0), m:GetRow(2), m:GetRow(3)
  ics:SetMatrix(Matrix34(-x.x, -x.y, -x.z, 0, -1, 0, b.x, b.y, b.z, p.x, p.y + 1.0, p.z))
  ics.Velocity = v(-b.x * 25, 0, -b.z * 25)
  wait(1.2); shot("stunts_roof"); wait(4)
  summary("tele")
  ok(moved > 0, "%d times moved in the air", moved)
  ok(st().stats.jumps == 0, "no jump paid")
end
-- off sf's pier into the bay at full speed
function MODE.water()
  watch()
  H.CJ.placeCar(v(-665, -4, -770), v(0, 0, -1))
  local p = T.carPos()
  T.log("at %s", T.vecStr(p))
  Player.Car:GetICS().Velocity = v(0, 0, -30)
  T.log("KEYS down UP"); wait(1.5); shot("stunts_water"); wait(2); T.log("KEYS up UP"); wait(8); shot("stunts_water2")
  summary("water")
  ok(api().carWaterStats().entered > 0, "went in")
  ok(st().stats.jumps == 0, "no jump paid")
end
-- control, cfg stunts false: a convoy and a crest, and nothing of it
function MODE.off()
  local before = cash()
  convoy(2.7, 5)
  for _, c in ipairs(crests(2)) do launch(c.p, c.d, 35); T.log("KEYS down UP"); wait(4); T.log("KEYS up UP") end
  shot("stunts_off")
  ok(st().t == 0 and st().stats.misses == 0 and st().stats.jumps == 0 and cash() == before, "control: nothing ran, cash the same")
end

-- (for missions3.lua) three cars to pass a hair's breadth off; up in the air
F.convoy, F.hop = convoy, hopNow

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.stunts = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false, false
        H.placeOnOpenRoad(T)
        local mode = os.getenv("MODTOWN_TEST_TO") or "drive"
        co = coroutine.create(function() wait(2.0); MODE[mode]() end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local good, err = coroutine.resume(co)
        if coroutine.status(co) == "dead" then
          co = nil
          T.log("KEYS release")
          if not good and err ~= "stop" then T.log("RESULT FAIL stunts: %s", tostring(err)) end
          T.quit()
        end
      end },
  }
end

return F
