-- Modtown Madness 2 autotest: police work and the car that runs
-- (police-work branch: police.lua, quarry.lua). Registered from main.lua.
--
--   police car=vpcop to=<mode> [city=london]
--         speed    what traffic drives at and what the suspect does: 25 s each
--         ram      G, a call, real UP / LEFT / RIGHT after it: rammed until it stops
--         shoot    the same with F: shot until it stops
--         row      two in a row (shot): the second pays more
--         lost     it's left to drive off: "Suspect got away", no pay, a new call
--         crimes   a cop near while the suspect is shot: no stars; then a shot at traffic: stars
--         exit, siren, wanted, bust, mission   what ends a call
--         quiet    on duty: no offers from the other jobs; the siren off: they're back
--         yield    a car behind it with the siren on: other traffic pulls over, it doesn't
--         recycle  its traffic car taken by the game before it ran: ours takes over
--         stock    not in a police car: no calls
--         off      control, cfg policeWork false: the siren gives no call
--         cost     the time it takes a frame, running
--         aim      F held with the suspect ahead but out of the gun's reach of it: nobody else is hit
--         hold     F held whenever it's on the side you face and near, 1 s longer than it takes to stop it: no crime (control: cfg=quarryShotAfter:0)
--         wasted, water   what else ends a call, and what doesn't
--         ramcop   rammed with a police car watching: no stars
--         steal    (car=vpbullet) a police car stolen with E, the siren on with stars: no call; stars lost: a call
--         box      your car against it, both still: boxed in

local F = {}
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function api() return H.onfootApi() end
local function Q() return api().quarry() end
local function P() return require("scripts/ModtownMadness/police") end
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then error("stop", 0) end
end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function clampOne(x) return math.max(-1, math.min(1, x)) end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do
    if fn() then return os.clock() - t end
    coroutine.yield()
  end
end
local function shot(n) T.log("SHOT %s", n); wait(0.4) end
local function cash() return api().persist.cash() end
local function jobsDone() return api().persist.data().jobs_police or 0 end

-- driving after it with real keys, along the places it has been
local crumbs, drive, keys = {}, nil, {}
local function key(k, on)
  if (keys[k] or false) ~= on then keys[k] = on; T.log("KEYS %s %s", on and "down" or "up", k) end
end
local function stopDriving()
  drive = nil
  for k in pairs(keys) do key(k, false) end
end
local function crumb()
  local p = Q().pos()
  if not p or Q().state() == "gone" then return end
  local l = crumbs[#crumbs]
  if l and flat(l, p) > 60 then crumbs = {}; l = nil end
  if not l or flat(l, p) > 2 then crumbs[#crumbs + 1] = { x = p.x, y = p.y, z = p.z, s = Q().speed() } end
end
local function steer()
  local m = Player.Car:GetICS():GetMatrix()
  local p, b = m:GetRow(3), m:GetRow(2)
  local s = T.carSpeed()
  local near, nearD = 1, 1e9
  for i = 1, math.min(20, #crumbs) do local d = flat(crumbs[i], p); if d < nearD then near, nearD = i, d end end
  for _ = 1, near - 1 do table.remove(crumbs, 1) end
  local look, k = 6 + s * 0.45, 1
  while k < #crumbs and flat(crumbs[k], p) < look do k = k + 1 end
  local c = crumbs[k]
  local d = Q().dist()
  if (d and d < 14 or not c) and Q().pos() then local at = Q().pos(); c = { x = at.x, y = at.y, z = at.z, s = Q().speed() } end
  if not c then return end
  local dx, dz = c.x - p.x, c.z - p.z
  local side = m:GetRow(0)
  local err = math.atan(side.x * dx + side.z * dz, -(b.x * dx + b.z * dz))  -- (+: to the right)
  local a, right = math.abs(err), err > 0
  key("RIGHT", a > 0.05 and right)
  key("LEFT", a > 0.05 and not right)
  -- as fast as it went there, and more with a gap
  local want = c.s + drive.over + math.min(8, #crumbs * 0.12)
  if a > 0.5 then want = math.min(want, 9) end
  if drive.keep and #crumbs * 2 < drive.keep then want = math.min(want, c.s - 2) end
  key("UP", s < want)
  key("DOWN", s > want + 4)
  -- stuck: back off a little
  drive.still = s < 1 and (drive.still or 0) + 1 or 0
  if drive.still > 90 then drive.backTill = os.clock() + 1.2; drive.still = 0 end
  if drive.backTill and os.clock() < drive.backTill then key("UP", false); key("DOWN", true) end
end

local function siren() T.log("KEYS tap G"); wait(0.5) end

-- a call by a real G; you put on the suspect's way, `back` m behind it
local function getCall()
  siren()
  ok(api().siren.isOn(), "G: the siren is on in '%s'", tostring(MMSTATE.VehicleName))
  local s = untilTrue(25, function() return P().state().call end)
  local c = P().state().call
  ok(c, "a call %.1f s later: '%s', %.0f m off, pays $%d, line 1 '%s'", s or -1, c and c.label or "-", Q().dist() or -1, c and c.pay or 0, tostring(F.hud))
end
local function behindIt(back)
  crumbs = {}
  untilTrue(25, function()
    if Q().state() ~= "far" then return true end
    local d = 0
    for i = 2, #crumbs do d = d + flat(crumbs[i - 1], crumbs[i]) end
    return d >= back
  end)
  ok(#crumbs > 3, "a way to it (%d places)", #crumbs)
  local a, b = crumbs[1], crumbs[3]
  local l = math.max(0.1, flat(a, b))
  H.CJ.placeCar(v(a.x, a.y, a.z), v((b.x - a.x) / l, 0, (b.z - a.z) / l))
  T.log("put %.0f m behind it", Q().dist())
end

-- (for missions2.lua) the driver above: tick every frame; go(over, keep) after it,
-- from the place of its way nearest you if you're by it; halt(); behindIt(m)
F.chaser = {
  tick = function() crumb(); if drive then steer() end end,
  go = function(over, keep)
    local p, near, nearD = T.carPos(), nil, 40
    for i = 1, #crumbs do local d = flat(crumbs[i], p); if d < nearD then near, nearD = i, d end end
    if not near then crumbs = {} else for _ = 1, near - 1 do table.remove(crumbs, 1) end end
    drive = { over = over, keep = keep }
  end,
  halt = stopDriving, behindIt = behindIt, key = key,
}

local MODE = {}

-- line of speeds: every second
local function measure(seconds, get)
  local t0, list, nextAt = os.clock(), {}, 0
  while os.clock() - t0 < seconds do
    if os.clock() - t0 >= nextAt then
      nextAt = nextAt + 1
      local x = get()
      if x then list[#list + 1] = x end
    end
    coroutine.yield()
  end
  return list
end
local function stats(list)
  local s, m = 0, 0
  for _, x in ipairs(list) do s = s + x; m = math.max(m, x) end
  return #list > 0 and s / #list or 0, m
end

function MODE.speed()
  H.modCfg.quarryLost, H.modCfg.quarryEaseFrom = 5000, 5000
  H.modCfg.policeWork = true
  -- traffic: its own speed and how far it really goes
  local all, net, best, last = {}, {}, 0, {}
  measure(12, function()
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local amb = AIMAP:Vehicle(i)
      if amb and api().reactions.live(amb) then
        local p = amb:GetMatrix():GetRow(3)
        local q = last[i]
        last[i] = { p = v(p.x, p.y, p.z), t = os.clock() }
        if q then
          local s = p:Dist(q.p) / (os.clock() - q.t)
          if s < 32 then net[#net + 1] = s end
          if s > 2 and s < 32 then all[#all + 1] = s; best = math.max(best, s) end
        end
      else last[i] = nil end
    end
  end)
  local av = stats(all)
  T.log("RESULT traffic: %.1f m/s average of %d moving, %.1f with the waiting ones, %.1f the fastest", av, #all, (stats(net)), best)
  local c = Q().pick()
  ok(c, "picked a '%s' %.0f m off", c and c.label or "-", Q().dist() or -1)
  ok(Q().flee("the test"), "it runs")
  local lastP = Q().pos()
  local far = 0
  local list = measure(25, function()
    local p = Q().pos()
    local d = p:Dist(lastP)
    lastP = p
    far = far + d
    local q = Q().debug().q
    T.log("suspect %.1f m/s, went %.1f m, at %.0f %.1f %.0f, %.0f m off, off line %.1f, want %.1f, bend %.0f, slow %s, state %s", Q().speed(), d, p.x, p.y, p.z, Q().dist(),
          q.off or 0, q.want or 0, q.bend or 0, tostring(q.slow), Q().state())
    return d
  end)
  table.remove(list, 1)
  local a, m = stats(list)
  local s = Q().debug().stats
  T.log("RESULT suspect: %.1f m/s average over %d s (%.0f m), %.1f the fastest; %d time(s) put back; %.2f ms a frame, %.2f worst", a, #list, far, m, s.unstuck, s.ms / math.max(1, s.frames), s.msMax)
  T.log("RESULT %s faster than traffic: %.1f against %.1f m/s", a > av * 1.15 and "ok" or "note, not", a, av)
  ok(not Q().debug().err, "no error (%s)", tostring(Q().debug().err))
end

local function chase(name, seconds, over, keep, each)
  local gapMin, gapMax, t0, n = 1e9, 0, os.clock(), 0
  drive = { over = over, keep = keep }
  local fled
  local s = untilTrue(seconds, function()
    local d = Q().dist()
    if Q().fleeing() then
      if not fled then fled = os.clock(); T.log("it ran at %.0f m", d) end
      gapMin, gapMax = math.min(gapMin, d), math.max(gapMax, d)
      if n < 1 and os.clock() - fled > 1.0 then n = 1; T.log("SHOT %s_run", name) end
      if n < 2 and os.clock() - fled > 6.0 then n = 2; T.log("SHOT %s_run2", name) end
      if n < 3 and d < 18 then n = 3; T.log("SHOT %s_near", name) end
    end
    if os.clock() - (drive.logAt or 0) > 1 then
      drive.logAt = os.clock()
      T.log("gap %.0f m, it %.1f m/s, you %.1f, stars %d; %s", d or -1, Q().speed(), T.carSpeed(), api().getWanted(), tostring((Q().debug().q or {}).why2))
    end
    if each then each() end
    return not P().state().call or Q().state() == "stopped" or Q().state() == "gone"
  end)
  T.log("RESULT chase: %.0f s, gap %.0f-%.0f m, stars %d, ended %s", fled and os.clock() - fled or -1, gapMin, gapMax, api().getWanted(), tostring(P().state().lastWhy))
  return s
end

local function paidCheck(name, cash0, done0)
  wait(0.4)
  T.log("SHOT %s_done", name)
  local p = P().state().paid
  ok(p, "paid: call #%s, $%s, '%s', %.0f s", tostring(p and p.n), tostring(p and p.pay), tostring(p and p.why), p and p.after or -1)
  ok(cash() - cash0 == p.pay, "cash +$%d, line 1 '%s', %d in the career", cash() - cash0, tostring(F.hud), jobsDone())
  stopDriving()
  key("SPACE", true)
  wait(2.0)
  shot(name .. "_after")
  key("SPACE", false)
end

function MODE.ram()
  local c0 = cash()
  getCall()
  shot("pol_call")
  behindIt(85)
  local s = chase("pol_ram", 75, 7, nil)
  ok(s and P().state().stats.stopped > 0, "rammed to a stop (%s, %d rams)", tostring(Q().why() or (P().state().paid or {}).why), Q().debug().stats.rams)
  paidCheck("pol_ram", c0)
end

local function shootIt(name)
  behindIt(85)
  local held = false
  T.log("KEYS tap F")
  local s = chase(name, 60, 4, 16, function()
    local t = api().gun().state().target
    local on = t ~= nil and t.kind == "quarry"
    -- (the gun goes away by itself: out again)
    if not api().gun().state().out and Q().dist() < 60 and os.clock() - (F.outAt or 0) > 1 then F.outAt = os.clock(); T.log("KEYS tap F") end
    if on ~= held then held = on; key("F", on) end
  end)
  key("F", false)
  return s
end
function MODE.shoot()
  local c0 = cash()
  getCall()
  local s = shootIt("pol_shoot")
  ok(s and P().state().stats.stopped > 0, "shot to a stop (%d hits, stars %d)", Q().debug().stats.hits, api().getWanted())
  paidCheck("pol_shoot", c0)
  ok(api().getWanted() == 0, "no stars for it")
end
function MODE.row()
  getCall()
  local c0 = cash()
  behindIt(40)
  wait(0.5)
  for _ = 1, 10 do Q().hit() wait(0.2) end
  paidCheck("pol_row1", c0)
  c0 = cash()
  H.CJ.setMap(1)
  local s = untilTrue(25, function() return P().state().call end)
  wait(0.7); shot("pol_map")
  T.log("RESULT ok small map on: line 1 '%s'", tostring(F.hud))
  H.CJ.setMap(2); wait(0.5); shot("pol_map2")
  H.CJ.setMap(0)
  local c = P().state().call
  ok(c and c.pay > P().state().paid.pay, "call 2 after %.0f s pays $%d", s or -1, c and c.pay or 0)
  behindIt(40)
  wait(0.5)
  for _ = 1, 10 do Q().hit() wait(0.2) end
  paidCheck("pol_row2", c0)
  T.log("KEYS tap P"); wait(0.5)
  ok(P().state().row == 2 and jobsDone() == 2, "%d in a row, %d in the career", P().state().row, jobsDone())
  siren(); wait(0.3)
  ok(P().state().row == 0 and not P().active(), "siren off: off duty, line 1 '%s'", tostring(F.hud))
  shot("pol_row_off")
end

function MODE.lost()
  local c0 = cash()
  H.modCfg.quarryNear, H.modCfg.quarryFar = 80, 200
  getCall()
  ok(Q().flee("the test"), "it runs, you stand")
  local at = 0
  local s = untilTrue(50, function()
    if os.clock() - at > 1 then
      at = os.clock()
      local p, q = Q().pos(), Q().debug().q
      if p and q then T.log("suspect %.0f m off at %.0f %.1f %.0f, %.1f m/s, %d put back; line y %.1f up %.2f %s", Q().dist(), p.x, p.y, p.z, Q().speed(), Q().debug().stats.unstuck, q.lineY or 0, q.upY or 0, tostring(q.why2)) end
    end
    return P().state().stats.gone > 0
  end)
  ok(s, "got away after %.0f s, line 1 '%s'", s or -1, tostring(F.hud))
  shot("pol_lost")
  ok(cash() == c0, "no pay")
  local n = untilTrue(25, function() return P().state().call end)
  ok(n, "a new call %.1f s later", n or -1)
end

local function begin(back)
  getCall()
  behindIt(back or 50)
  Q().flee("the test")
  wait(1.5)
end
function MODE.exit()
  begin()
  T.log("KEYS down SPACE"); wait(2.5); T.log("KEYS tap E"); wait(1.5); T.log("KEYS up SPACE"); wait(1.0)
  ok(api().isOnFoot(), "E: on foot")
  ok(not P().active() and Q().state() == "none", "the call is dropped, line 1 '%s'", tostring(F.hud))
  shot("pol_exit")
  wait(3)
  ok(not P().active() and #Q().debug().olds <= 1, "still none on foot (%d driving off)", #Q().debug().olds)
  T.log("KEYS tap E"); wait(3)
  ok(not api().isOnFoot() and not P().active(), "back in with the siren off: no call")
  siren()
  ok(untilTrue(25, function() return P().state().call end), "G again: a call")
end
function MODE.siren()
  begin()
  local e = Q().debug().q.entry
  siren()
  ok(not api().siren.isOn() and not P().active(), "G: off duty, line 1 '%s'", tostring(F.hud))
  ok(#Q().debug().olds == 1, "the car drives off")
  shot("pol_siren_off")
  ok(untilTrue(45, function() return #Q().debug().olds == 0 end), "and is put away (driver %s)", tostring(e.driver))
end
function MODE.wanted()
  begin()
  api().raiseWanted("test")
  wait(0.5)
  ok(api().getWanted() > 0 and not P().active(), "stars: the call is dropped (%s), line 1 '%s'", tostring(P().state().lastWhy), tostring(F.hud))
  shot("pol_wanted")
end
function MODE.bust()
  begin()
  api().forceRespawn("busted")
  wait(0.5)
  ok(not P().active() and Q().state() == "none", "busted: off duty (%s)", tostring(P().state().lastWhy))
  ok(untilTrue(20, function() return api().respawnPending() == nil end), "respawned")
  wait(2)
  ok(not P().active(), "no call after it")
end
function MODE.mission()
  begin()
  T.log("KEYS tap M"); wait(1.5)
  ok(api().jobs.missions.active(), "M starts a mission, line 1 '%s'", tostring(F.hud))
  ok(not P().active() and Q().state() == "none", "the call is dropped (%s)", tostring(P().state().lastWhy))
  shot("pol_mission")
  wait(4)
  ok(not P().active(), "no calls while it runs")
end
-- the level ends in the middle of a chase; the next one works as ever
local FLAG = "modtown_police_test.flag"
function MODE.level()
  local f = io.open(FLAG, "r")
  if f then
    f:close(); os.remove(FLAG)
    ok(not P().active() and Q().state() == "none", "the next level: off duty, no suspect")
    getCall()
    ok(Q().flee("the test"), "and it runs")
    wait(5)
    ok(Q().state() == "far" or Q().state() == "near", "%s, %.0f m/s, error %s", Q().state(), Q().speed(), tostring(Q().debug().err))
    return
  end
  begin()
  f = io.open(FLAG, "w"); f:write("1"); f:close()
  T.log("ending the level (Game:BeDone)")
  Game:BeDone()
  wait(60)
end
function MODE.quiet()
  local c = H.modCfg
  c.carJobs = true
  siren()
  ok(untilTrue(25, function() return P().state().call end), "on duty")
  T.log("orders posted so far: %s", tostring(api().jobs.order() and api().jobs.order().label))
  local l2 = tostring(api().jobs.state() and api().jobs.state().line)
  wait(12)
  ok(P().active() and Q().state() ~= "none", "line 2 is '%s'", l2)
  shot("pol_quiet")
  siren()
  wait(3)
  T.log("RESULT ok siren off: line 2 '%s'", tostring(api().jobs.state() and api().jobs.state().line))
  shot("pol_quiet_off")
end
function MODE.recycle()
  getCall()
  local q = Q().debug().q
  q.amb.Instance.Flags = 0
  local s = untilTrue(3, function() return q.car end)
  ok(s, "ours takes over %.1f s later, %.0f m off, state %s", s or -1, Q().dist(), Q().state())
  local p0 = Q().pos()
  local list = measure(8, function() return Q().speed() end)
  local a, m = stats(list)
  ok(flat(p0, Q().pos()) > 20 and Q().state() ~= "gone", "it drives calmly on: %.1f m/s, %.1f the fastest, state %s", a, m, Q().state())
end
-- the roads' lanes: rows of points that aren't by the road
function MODE.paths()
  local bad, rows = 0, 0
  for _, e in ipairs(api().jobs.roads.graph().edges) do
    local path = AIMAP:Path(e.id)
    for side = 0, 1 do
      for l = 0, path:GetLaneCount(side) - 1 do
        rows = rows + 1
        for s = 0, path.NumVerts - 1 do
          local p, d = path:GetLaneVertex(s, l, side), 1e9
          for k = 1, #e.pts do d = math.min(d, flat(p, e.pts[k])) end
          if d > 40 then
            bad = bad + 1
            if bad < 30 then T.log("path %d side %d lane %d point %d of %d at %.0f %.0f %.0f, %.0f m from the centre line", e.id, side, l, s, path.NumVerts, p.x, p.y, p.z, d) end
          end
        end
      end
    end
  end
  T.log("RESULT ok %d lanes, %d points off their road", rows, bad)
end
-- one after the other all over town, you standing: how they get on
function MODE.soak()
  local c = H.modCfg
  c.quarryLost, c.quarryEaseFrom, c.quarryNear, c.quarryFar = 5000, 5000, 100, 800
  local d = Q().debug()
  local all, m, stuck = 0, 0, 0
  for n = 1, 9 do
    local got = Q().pick()
    if got and Q().flee("the test") then
      local last, km, puts, slow, t0 = Q().pos(), 0, d.stats.unstuck, 0, os.clock()
      untilTrue(9, function()
        local p = Q().pos()
        local s = flat(p, last)
        if s < 15 then km = km + s end
        last = p
        if d.lastPut then T.log("  %s", d.lastPut); d.lastPut = nil end
        if Q().speed() < 2 and os.clock() - t0 > 2 then slow = slow + 1 end
        return Q().state() == "gone" or Q().state() == "stopped"
      end)
      local p = Q().pos()
      T.log("suspect %d: %-22s %4.0f m in %.0f s, %d put back, %d slow frames, now at %.0f %.0f, %s %s", n, got.model, km, os.clock() - t0, d.stats.unstuck - puts, slow, p.x, p.z, Q().state(), tostring(Q().why()))
      all, m = all + km, m + 1
      if km < 60 then stuck = stuck + 1 end
      Q().release()
    end
  end
  T.log("RESULT %s %d suspects, %.0f m on average in 9 s, %d under 60 m, %d put back, error %s", stuck <= 1 and "ok" or "FAIL", m, all / math.max(1, m), stuck, d.stats.unstuck, tostring(d.err))
end
-- thrown round to face the wrong way, off its line: how it gets back
function MODE.turn()
  H.modCfg.quarryLost, H.modCfg.quarryEaseFrom = 5000, 5000
  Q().pick(); Q().flee("the test")
  wait(5)
  local q = Q().debug().q
  local m = q.car:GetICS():GetMatrix()
  local r, u, b, p = m:GetRow(0), m:GetRow(1), m:GetRow(2), m:GetRow(3)
  q.car:GetICS():SetMatrix(Matrix34(-r.x, -r.y, -r.z, u.x, u.y, u.z, -b.x, -b.y, -b.z, p.x, p.y + 0.3, p.z))
  q.car:GetICS().Velocity = v(0, 0, 0)
  local n = 0
  local s = untilTrue(10, function()
    n = n + 1
    if n % 8 == 0 then T.log("turn: %.1f m/s, spin %.2f of %.2f, %s", Q().speed(), q.spin or 0, q.rate or 0, tostring(q.why2)) end
    return n > 60 and Q().speed() > 12
  end)
  ok(s, "back up to speed %.1f s later", s or -1)
end
function MODE.crimes()
  getCall()
  H.modCfg.policeFleeAt = 0
  behindIt(25)
  T.log("KEYS tap F"); wait(0.5)  -- (not before: the gun goes away by itself after 8 s)
  -- a police car behind you, watching
  local cop = AIMAP:Police(0)
  local m = Player.Car.Instance:GetMatrix()
  local p, b = m:GetRow(3), m:GetRow(2)
  local sim = cop.Car.CarSim
  sim.ResetPosition = v(p.x + b.x * 12, p.y + b.y * 12 + 0.3, p.z + b.z * 12)
  sim.ResetRotation = math.atan(b.x, b.z)
  cop:Reset()
  cop.ChasePlayers = false
  drive = { over = 3, keep = 20 }  -- (it drives on: after it, or it's out of the gun's reach)
  local s = untilTrue(15, function() local t = api().gun().state().target return t and t.kind == "quarry" end)
  ok(s, "the crosshair is on it, %.0f m off", Q().dist())
  key("F", true)
  T.log("SHOT pol_crimes")
  local at = 0
  untilTrue(12, function()
    -- (kept about 15 m behind you, watching)
    if os.clock() - at > 1.0 then
      at = os.clock()
      local cm = Player.Car.Instance:GetMatrix()
      local cp, cb = cm:GetRow(3), cm:GetRow(2)
      sim.ResetPosition = v(cp.x + cb.x * 15, cp.y + cb.y * 15 + 0.3, cp.z + cb.z * 15)
      sim.ResetRotation = math.atan(cb.x, cb.z)
      cop:Reset()
      cop.ChasePlayers = false
    end
    return Q().debug().stats.hits >= 5
  end)
  key("F", false)
  local d = cop.Car.Instance:GetMatrix():GetRow(3):Dist(T.carPos())
  stopDriving()
  wait(0.5)
  local seen = {}
  for _, c in ipairs(api().crimes()) do seen[#seen + 1] = c.kind .. (c.seen and " seen" or "") end
  ok(Q().debug().stats.hits > 0 and api().getWanted() == 0, "%d hits, the cop %.0f m off: %d star(s), crimes: %s", Q().debug().stats.hits, d, api().getWanted(), table.concat(seen, ", "))
  Q().release()
  P().withdraw("test")
  H.modCfg.policeWork = false
  api().getWanted()
  local near = api().crime and api().crime("shooting", T.carPos())
  wait(0.5)
  ok(near and api().getWanted() > 0, "control: a 'shooting' crime there now: %d star(s) (%s)", api().getWanted(), tostring(near))
end
function MODE.yield()
  getCall()
  behindIt(35)
  H.modCfg.policeFleeAt = 5  -- (it stays the traffic car it was)
  drive = { over = 2, keep = 24 }
  local caps, i = 0, Q().debug().q.i
  local list = measure(10, function()
    if api().siren.yielding()[i] then caps = caps + 1 end
    return Q().speed()
  end)
  shot("pol_yield")
  stopDriving()
  local a, m = stats(list)
  T.log("RESULT ok behind it with the siren: it does %.1f m/s on average, %.1f the fastest, %d s yielding", a, m, caps)
  ok(caps == 0, "it didn't pull over")
end
-- F held after a suspect that's in front of you but further off than quarryAimRange
function MODE.aim()
  H.modCfg.quarryStopHits, H.modCfg.quarryRamStop, H.modCfg.quarryEaseFrom = 999, 999, 40
  getCall()
  T.log("KEYS tap F")
  behindIt(60)
  Q().flee("the test")
  local hits, kinds, frames, held = 0, {}, 0, false
  local g = api().gun().state()
  local h0 = g.hits
  local q0 = Q().debug().stats.hits
  chase("pol_aim", 40, 4, 56, function()
    local p = Q().pos()
    if not p then return end
    local m = Player.Car:GetICS():GetMatrix()
    local me, b = m:GetRow(3), m:GetRow(2)
    local dx, dz = p.x - me.x, p.z - me.z
    local d = math.max(0.1, flat(p, me))
    local off = math.deg(math.acos(clampOne(-(dx * b.x + dz * b.z) / d)))
    local on = d > 47 and d < 100 and off < 18
    if on then
      frames = frames + 1
      local t = g.target
      if t then kinds[t.kind] = (kinds[t.kind] or 0) + 1 end
    end
    if on ~= held then held = on; key("F", on) end
  end)
  key("F", false)
  stopDriving()
  local list = {}
  for k, n in pairs(kinds) do list[#list + 1] = k .. " " .. n end
  hits = (g.hits - h0) - (Q().debug().stats.hits - q0)
  T.log("%d stars, %s", api().getWanted(), P().active() and "still on duty" or "off duty (" .. tostring(P().state().lastWhy) .. ")")
  ok(hits == 0, "%d shots hit someone else (aimed at: %s)", hits, table.concat(list, ", "))
  ok(frames > 60, "%d frames of F with the suspect ahead, 47-100 m off; aimed at: %s", frames, table.concat(list, ", "))
end
function MODE.hold()
  getCall()
  T.log("KEYS tap F")
  behindIt(25)
  Q().flee("the test")
  local n0 = #api().crimes()
  local g = api().gun().state()
  local s = chase("pol_hold", 40, 4, 25, function()
    -- (behind you or a long way off, what you shoot is a crime as ever)
    local p = Q().pos()
    if not p or not P().state().call then return end
    local m = Player.Car:GetICS():GetMatrix()
    local me, b = m:GetRow(3), m:GetRow(2)
    local d = math.max(0.1, flat(p, me))
    key("F", d < 110 and -((p.x - me.x) * b.x + (p.z - me.z) * b.z) / d > 0.2)
  end)
  local at = g.shots
  untilTrue(1.0, function() return false end)
  key("F", false)
  stopDriving()
  local more = {}
  for k, c in ipairs(api().crimes()) do if k > n0 and (c.kind == "shooting" or c.kind:find("shot")) then more[#more + 1] = c.kind end end
  ok(s and P().state().stats.stopped > 0, "stopped (%s), %d shots after it", tostring((P().state().paid or {}).why), g.shots - at)
  ok(g.shots > at and #more == 0, "%d shooting crimes: %s", #more, table.concat(more, ", "))
end
function MODE.wasted()
  begin()
  api().forceRespawn("wasted")
  wait(0.5)
  ok(not P().active() and Q().state() == "none", "wasted: off duty (%s)", tostring(P().state().lastWhy))
  ok(untilTrue(20, function() return api().respawnPending() == nil end), "respawned")
  wait(2)
  ok(not P().active() and not Q().debug().err, "no call after it, error %s", tostring(Q().debug().err))
end
-- into the bay (sf, as water_reset): the game puts the car back on a road
function MODE.water()
  begin()
  local p = v(-575, 1.0, -835)
  local sim = Player.Car.CarSim
  local r = sim.ResetPosition
  local keep = v(r.x, r.y, r.z)
  sim.ResetPosition = p
  Player.Car:Reset()
  sim.ResetPosition = keep
  Player.Car:GetICS():SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, p.x, p.y, p.z))
  T.log("in the bay, the suspect %.0f m off", Q().dist())
  local s = untilTrue(20, function() local c = T.carPos() return c:Dist(p) > 20 and c.y > -0.5 end)
  ok(s, "put back on land after %.1f s, siren %s", s or -1, tostring(api().siren.isOn()))
  wait(1); shot("pol_water")
  T.log("on duty %s, call %s, %s %.0f m off, line 1 '%s'", tostring(P().active()), tostring(P().state().call ~= nil), Q().state(), Q().dist() or -1, tostring(F.hud))
  if not api().siren.isOn() then siren() end
  ok(untilTrue(30, function() return P().state().call and Q().state() ~= "gone" end), "a call is on again, %s, error %s", Q().state(), tostring(Q().debug().err))
end
-- rammed with a police car watching
function MODE.ramcop()
  getCall()
  behindIt(40)
  Q().flee("the test")
  local cop = AIMAP:Police(0)
  -- (thrown at it from behind, the police car 15 m behind you each time)
  local n, at = 0, 0
  local stop0 = P().state().stats.stopped
  untilTrue(30, function()
    if P().state().stats.stopped > stop0 or api().getWanted() > 0 then return true end
    if os.clock() - at < 2.5 or not Q().debug().q or not Q().debug().q.car then return end
    at, n = os.clock(), n + 1
    local qi = Q().debug().q.car:GetICS()
    local qm, w = qi:GetMatrix(), qi.Velocity
    local qp, qb = qm:GetRow(3), qm:GetRow(2)
    H.CJ.placeCar(v(qp.x + qb.x * 9, qp.y, qp.z + qb.z * 9), v(-qb.x, 0, -qb.z))
    Player.Car:GetICS().Velocity = v(w.x - qb.x * 9, w.y, w.z - qb.z * 9)
    if n == 2 then T.log("SHOT pol_ramcop") end
    local m = Player.Car:GetICS():GetMatrix()
    local p, b = m:GetRow(3), m:GetRow(2)
    cop.Car.CarSim.ResetPosition = v(p.x + b.x * 15, p.y + b.y * 15 + 0.3, p.z + b.z * 15)
    cop.Car.CarSim.ResetRotation = math.atan(b.x, b.z)
    cop:Reset()
    cop.ChasePlayers = false
  end)
  local seen, bad = {}, 0
  for _, c in ipairs(api().crimes()) do
    seen[#seen + 1] = c.kind .. (c.seen and " seen" or "")
  end
  local q = P().state().paid
  T.log("%d tries, paid %s (%s)", n, tostring(q and q.pay), tostring(q and q.why))
  ok(Q().debug().stats.rams > 1 and api().getWanted() == 0, "%d rams with a cop about; stars %d, crimes: %s", Q().debug().stats.rams, api().getWanted(), table.concat(seen, ", "))
end
function MODE.steal()
  local c = H.modCfg
  c.bustTime, c.escapeDistance, c.escapeTime, c.sightLoseTime = 999, 0, 2.0, 0.5
  T.log("KEYS tap E"); wait(2.5)
  ok(api().isOnFoot(), "E: out of the '%s'", tostring(MMSTATE.VehicleName))
  local list, here = {}, T.carPos()
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and not cop.InPursuit and cop.Car:GetICS().Velocity:Mag() < 0.5 then
      local m = cop.Car:GetICS():GetMatrix()
      list[#list + 1] = { m = m, d = m:GetRow(3):Dist(here) }
    end
  end
  table.sort(list, function(a, b) return a.d < b.d end)
  for k = 1, math.min(4, #list) do
    for _, side in ipairs({ 1, -1 }) do
      if api().isOnFoot() then
        local p, r = list[k].m:GetRow(3), list[k].m:GetRow(0)
        api().placePed(v(p.x + r.x * side * 1.7, p.y, p.z + r.z * side * 1.7), math.atan(-r.x * side, -r.z * side))
        wait(0.6)
        T.log("KEYS tap E"); wait(5)
      end
    end
  end
  ok(not api().isOnFoot() and api().getWanted() >= 2, "E: in a stolen police car, %d stars", api().getWanted())
  shot("pol_stolen")
  siren()
  wait(3)
  ok(api().siren.isOn() and not P().active(), "siren on with %d stars: no call", api().getWanted())
  c.alertRange, c.dispatchRange = 0, 0
  local n, at = 0, 0
  local s = untilTrue(40, function()
    if os.clock() - at > 1.5 then at, n = os.clock(), n + 1; key("UP", n % 2 == 1); key("DOWN", n % 2 == 0) end
    return api().getWanted() == 0
  end)
  stopDriving()
  ok(s, "stars gone after %.0f s", s or -1)
  if not api().siren.isOn() then siren() end
  ok(untilTrue(15, function() return P().state().call end), "a call, line 1 '%s'", tostring(F.hud))
  shot("pol_steal_call")
end
-- your car across its nose, both standing
function MODE.box()
  getCall()
  H.modCfg.quarryWedged, H.modCfg.quarryRamStop, H.modCfg.quarryHurtSlow = 60, 9999, 0
  behindIt(40)
  Q().flee("the test")
  wait(3.5)
  H.modCfg.quarrySpeed, H.modCfg.quarryEaseSpeed = 0, 0  -- (it stands: held in by traffic, say)
  untilTrue(8, function() return Q().speed() < 1 end)
  key("SPACE", true)
  local c0, at = P().state().stats.stopped, 0
  local s = untilTrue(25, function()
    if os.clock() - at > 1.2 and P().state().call and Q().dist() > 7 then
      at = os.clock()
      local m = Q().debug().q.car:GetICS():GetMatrix()
      local p, b, r = m:GetRow(3), m:GetRow(2), m:GetRow(0)
      H.CJ.placeCar(v(p.x - b.x * 5, p.y, p.z - b.z * 5), v(r.x, 0, r.z))
    end
    return P().state().stats.stopped > c0
  end)
  key("SPACE", false)
  local p = P().state().paid
  ok(s, "stopped after %.1f s: %s (%d rams)", s or -1, tostring(p and p.why), Q().debug().stats.rams)
  shot("pol_box")
end
function MODE.cost()
  begin(60)
  drive = { over = 3, keep = 40 }
  wait(12)
  stopDriving()
  local s = Q().debug().stats
  T.log("RESULT ok cost: %.3f ms a frame, %.2f ms worst, over %d frames; the swap %.1f ms", s.ms / s.frames, s.msMax, s.frames, s.swapMs or -1)
end
function MODE.stock()
  siren(); wait(6)
  ok(not P().active() and Q().state() == "none", "G in a '%s': no call", tostring(MMSTATE.VehicleName))
end
function MODE.off()
  siren()
  ok(api().siren.isOn(), "the siren is on")
  wait(10)
  local s = Q().debug()
  ok(not P().active() and Q().state() == "none" and s.stats.frames == 0 and s.stats.picked == 0, "control: policeWork off: no call in 10 s, nothing ran (%d frames)", s.stats.frames)
  shot("pol_off")
end

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.police = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways = true, false, false, false, false
        local mode = os.getenv("MODTOWN_TEST_TO") or "ram"
        -- (the driver here isn't careful: people it runs over aren't what's tested)
        c.pedHitMinSpeed = 999
        if mode == "off" then c.policeWork = false end
        H.placeOnOpenRoad(T)
        api().watchHud(function(text) F.hud = text; T.log("HUD '%s'", tostring(text)) end)
        co = coroutine.create(function() wait(2.0); MODE[mode]() end)
      end },
    { from = 31, to = 1e9, each = function()
        crumb()
        if drive then steer() end
        if not co then return end
        local good, err = coroutine.resume(co)
        if coroutine.status(co) == "dead" then
          co = nil
          stopDriving()
          T.log("KEYS release")
          if not good and err ~= "stop" then T.log("RESULT FAIL police: %s", tostring(err)) end
          local s = Q().debug()
          T.log("quarry: %d picked, %d ran, %d stopped, %d gone, %d rams, %d hits, %d put back, %d recycled, marker drawn %d, error %s / %s", s.stats.picked, s.stats.fled,
                s.stats.stopped, s.stats.gone, s.stats.rams, s.stats.hits, s.stats.unstuck, s.stats.recycled or 0, s.drawn or 0, tostring(s.err), tostring(Q().lastError))
          T.quit()
        end
      end },
  }
end

return F
