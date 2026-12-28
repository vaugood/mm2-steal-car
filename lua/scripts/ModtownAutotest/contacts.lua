-- Modtown Madness 2 autotest: who the missions come from, passengers' words
-- (gta-contacts branch, contacts.lua). Registered from main.lua.
--
--   contacts to=<mode>[+<mode>...] [city=london]
--         texts    every line there is: 30 characters at most, for every mission
--         offer    the hint for mission 1, then its contact, then the job; one real M takes it
--         ask      M at once: told about it, nothing started; M again starts it
--                  (control cfg=contactAsk:false: must FAIL)
--         ride     mission 1 with real keys to the pay: a line at the kerb, some on the
--                  way with the clock on line 2, one after the pay; the same pay
--         over     real M (an instruction) while a contact's line is up: over it at
--                  once, and the line doesn't come back; a line due while an
--                  instruction is up is dropped, the instruction keeps its time
--                  (control cfg=contactsRude:true: must FAIL)
--         hot      mission 3 with real keys: nothing with stars; a line once they're lost
--         big      mission 5 with real keys (busts held off): lines on the way to the bank
--                  and in it, none with stars, one after "they've lost you", then the next hint
--         failed   mission 1, the clock cut short: a line after the hint to try again
--         busted   mission 1 failed by a bust: no line about it
--         all      each mission started (M, M), its first line, given up (M, M), the line for that
--         fare     (car=vpcab) a passenger with real keys: lines on the way, one after a jolt
--         off      with cfg=contacts:false: M starts it at once, no line in 45 s
--   Every mode ends with the module's cost. The career is in memory only.

local F = {}
local T, H, co

local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function api() return H.onfootApi() end
local function cfg() return H.modCfg end
local function C() return api().contacts() end
local function Q() return api().jobs.missions end
local function st() return Q().state() end
local function save() return api().persist end
local function line() return tostring(api().jobs.state().line) end
local fails = 0
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then fails = fails + 1 end
  return c
end
local function need(c, ...) if not ok(c, ...) then error("stop", 0) end end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do
    if fn() then return os.clock() - t end
    coroutine.yield()
  end
end
local function shot(n) T.log("SHOT ct_%s", n); wait(0.45) end
local function tapM() T.log("KEYS tap M") end
local hud = {}
local function said(text, since) for _, h in ipairs(hud) do if h.at >= (since or 0) and h.text:find(text, 1, true) then return h end end end
local ours = nil  -- every line of the module, as put on the HUD
local function all()
  if ours then return ours end
  ours = {}
  for n, c in ipairs(C().CAST) do
    ours[C().jobText(n)] = true
    for _, k in ipairs({ "offer", "done", "failed", "quit" }) do ours[C().voice(n, c[k])] = true end
    for _, part in pairs(c.say) do for _, l in ipairs(part) do ours[C().voice(n, l[2])] = true end end
  end
  for _, list in pairs(C().FARE) do for _, t in ipairs(list) do ours[t] = true end end
  return ours
end
local function spoken(since) for _, h in ipairs(hud) do if h.at >= since and all()[h.text] then return h end end end
local function up() local c = api().hudLine().cur; return c and c.up and c.text or nil end
local function expect(text, secs, name, since)
  local h
  untilTrue(secs, function() h = said(text, since) return h ~= nil end)
  need(h, "%s: '%s' (line 2: '%s')", name, text, line())
  shot(name)
  return h
end
local function driveTo(spot, label)
  local D = H.TJ.driveStart(spot.kerb, spot.fwd, spot.walk, label)
  local model = string.lower(tostring(api().getCarName()))
  while true do
    local r = H.TJ.driveTick(D, model)
    if r == "stopped" then break end
    if D.fail then
      if st().last and st().m == nil then break end
      need(false, "drive to the %s: %s", label, D.fail)
    end
    coroutine.yield()
  end
  H.TJ.keys(nil)
end
-- mission n running, by real M: told first, then taken
local function begin(n)
  save().data().missions = n - 1
  tapM(); wait(0.8)
  if not st().m then tapM() end
  need(untilTrue(4, function() return st().m ~= nil end) and st().m.n == n, "mission %d started", n)
  return st().m
end

local MODE = {}
function MODE.texts()
  local n, long = 0, 0
  for t in pairs(all()) do
    n = n + 1
    if #t > 30 then long = long + 1; T.log("too long (%d): %s", #t, t) end
  end
  ok(n > 60 and long == 0, "%d lines, %d too long", n, long)
  ok(#C().CAST == #Q().LIST, "%d contacts for %d missions", #C().CAST, #Q().LIST)
end

function MODE.offer()
  H.CJ.setMap(1)
  local h = nil
  need(untilTrue(25, function() h = said("mission 1, Running late") return h end), "the hint for mission 1")
  expect(C().voice(1, C().CAST[1].offer), 8, "offer_who", h.at)
  expect(C().jobText(1), 8, "offer_job", h.at)
  wait(4)
  local t = os.clock()
  tapM()
  ok(untilTrue(2, function() return st().m ~= nil end), "one M takes it: '%s'", tostring(up()))
  ok(not said(C().jobText(1), t), "not told again")
end

function MODE.ask()
  H.CJ.setMap(1)
  untilTrue(9, function() return api().jobs.order() and not up() end)  -- (the first car order's news is over)
  local t = os.clock()
  tapM()
  ok(untilTrue(1, function() return said(C().jobText(1), t) end), "M: '%s'", tostring(up()))
  shot("ask_job")
  need(not st().m, "nothing started by it")
  expect(C().voice(1, C().CAST[1].offer), 7, "ask_who", t)
  ok(not st().m, "still nothing started")
  wait(1.0)
  tapM()
  ok(untilTrue(2, function() return st().m ~= nil end) and st().m.n == 1, "M again starts it: '%s'", tostring(up()))
  shot("ask_taken")
end

function MODE.ride()
  H.CJ.setMap(1)
  local t0 = os.clock()
  local m = begin(1)
  expect(C().voice(1, C().CAST[1].say.meet[1][2]), 16, "ride_meet", t0)
  driveTo(m.spot, "passenger")
  need(untilTrue(12, function() return m.phase == "ride" end), "aboard: %.0f s for it", m.time or -1)
  local t1, time = os.clock(), m.time
  ok(math.abs(m.time - (m.road / cfg().missionRideSpeed + cfg().missionRideGrace)) < 0.1, "the clock is mission 1's own: %.1f s", m.time)
  expect(C().voice(1, C().CAST[1].say.ride[1][2]), 14, "ride_1", t1)
  ok(line():find("^%d+:%d+") or line():find("^Time"), "the clock on line 2 meanwhile: '%s'", line())
  expect(C().voice(1, C().CAST[1].say.ride[2][2]), 24, "ride_2", t1)
  ok(math.abs((time - m.left) - (os.clock() - t1)) < 1.5, "the clock kept running: %.1f s of %.1f gone", time - m.left, os.clock() - t1)
  local cash, t2 = save().cash(), os.clock()
  driveTo(m.dest, "drop-off")
  need(untilTrue(4, function() return st().m == nil end) and st().last.why == "done", "done: '%s'", tostring(up()))
  ok(save().cash() - cash == cfg().missionPay[1], "paid $%d", save().cash() - cash)
  shot("ride_paid")
  expect(C().voice(1, C().CAST[1].done), 11, "ride_done", t2)
  local h = nil
  need(untilTrue(10, function() h = said("mission 2, ", t2) return h end), "the hint for mission 2")
  expect(C().voice(2, C().CAST[2].offer), 8, "next_who", h.at)
  expect(C().jobText(2), 8, "next_job", h.at)
end

function MODE.over()
  H.CJ.setMap(1)
  local t0 = os.clock()
  begin(1)
  local text, ask = C().voice(1, C().CAST[1].say.meet[1][2]), "again: give up"
  need(untilTrue(16, function() return said(text, t0) end), "the line is up: '%s'", tostring(up()))
  local t1 = os.clock()
  tapM()
  local d = untilTrue(1, function() return (up() or ""):find(ask, 1, true) end)
  ok(d and d < 0.4, "the instruction goes over it after %.2f s: '%s'", d or -1, tostring(up()))
  shot("over")
  wait(5)
  local n = 0
  for _, h in ipairs(hud) do if h.at > t1 and all()[h.text] then n = n + 1 end end
  ok(n == 0, "the line didn't come back (%d)", n)
  -- a line due while an instruction is up
  C().state().once, C().state().partAt = {}, C().state().t - 12 + 1.0
  local dropped, t2 = C().state().stats.dropped, os.clock()
  tapM()
  need(untilTrue(1, function() return (up() or ""):find(ask, 1, true) end), "an instruction is up: '%s'", tostring(up()))
  wait(1.8)
  ok((up() or ""):find(ask, 1, true) and not spoken(t2), "it keeps line 1: '%s'", tostring(up()))
  shot("over_due")
  wait(5)
  ok(not spoken(t2) and C().state().stats.dropped == dropped + 1, "the line due then was dropped, not kept for later (%d)", C().state().stats.dropped - dropped)
end

function MODE.hot()
  H.CJ.setMap(1)
  cfg().bustTime = 1e9
  local m = begin(3)
  driveTo(m.spot, "robber")
  need(untilTrue(12, function() return m.phase == "run" end), "they're in: %d stars", api().getWanted())
  local t = os.clock()
  untilTrue(12, function() return api().getWanted() == 0 end)
  ok(api().getWanted() > 0 and not spoken(t), "12 s with %d stars: not a word", api().getWanted())
  shot("hot")
  t = os.clock()
  api().clearWanted()
  expect(C().voice(3, C().CAST[3].say["run clear"][1][2]), 10, "hot_clear", t)
end

function MODE.big()
  H.CJ.setMap(1)
  cfg().bustTime = 1e9
  local cast = C().CAST[5]
  local m = begin(5)
  driveTo(m.spot, "partner")
  need(untilTrue(12, function() return m.phase == "bank" end), "aboard")
  expect(C().voice(5, cast.say.bank[1][2]), 13, "big_bank", os.clock())
  driveTo(m.job, "bank")
  need(untilTrue(3, function() return m.phase == "inside" end), "they go in")
  expect(C().voice(5, cast.say.inside[1][2]), 9, "big_inside", os.clock())
  need(untilTrue(30, function() return m.phase == "run" end), "out again, %d stars", api().getWanted())
  local t = os.clock()
  driveTo(m.dest, "hideout")
  need(untilTrue(4, function() return st().m == nil end) and st().last.why == "done", "done: '%s'", tostring(up()))
  ok(not spoken(t), "not a word with stars")
  local t2 = os.clock()
  expect(C().voice(5, cast.done), 12, "big_done", t2)
  ok(untilTrue(10, function() return said("mission 6, ", t2) end), "then the hint for mission 6")
end

function MODE.failed()
  H.CJ.setMap(1)
  local m = begin(1)
  driveTo(m.spot, "passenger")
  need(untilTrue(12, function() return m.phase == "ride" end), "aboard")
  m.left = 2
  need(untilTrue(5, function() return st().m == nil end), "failed: '%s'", tostring(up()))
  local t = os.clock()
  expect("try the mission again", 9, "failed_hint", t)
  expect(C().voice(1, C().CAST[1].failed), 9, "failed_line", t)
end

function MODE.busted()
  begin(1); wait(1)
  local t = os.clock()
  api().forceRespawn("busted")
  need(untilTrue(5, function() return st().m == nil end), "failed: %s", tostring(st().last.why))
  untilTrue(25, function() return said("try the mission again", t) end)
  wait(6)
  ok(not spoken(t), "nobody had a word to say about it")
end

function MODE.all()
  H.CJ.setMap(1)
  -- (6 and 10 first: they want a moving car 130-450 m off, and round a car that
  -- stood in the road for minutes there was none in sf)
  for _, n in ipairs({ 6, 10, 1, 2, 3, 4, 5, 7, 8, 9 }) do
    H.placeOnOpenRoad(T); wait(1.5)
    local t = os.clock()
    save().data().missions = n - 1
    tapM()
    ok(untilTrue(1.5, function() return said(C().jobText(n), t) end) and not st().m, "%d: '%s'", n, C().jobText(n))
    shot("all_" .. n .. "_job")
    -- (6 and 10 want a moving car near you: "No mission here", then M again)
    local tries, none = 0, 0
    repeat
      tries = tries + 1
      local t1 = os.clock()
      tapM()
      untilTrue(2.5, function() return st().m ~= nil end)
      if not st().m and said("No mission here", t1) and said(C().jobText(n), t1) then none = none + 1 end
    until st().m or tries == 8
    ok(none == 0, "%d: the job didn't come back over 'No mission here' (%d)", n, none)
    if not ok(st().m, "%d started, try %d (%s)", n, tries, tostring(up())) then goto next end
    t = os.clock()
    do
      -- the first line of the part it begins with
      local m, part = st().m, nil
      wait(0.6)
      part = C().state().part
      local l = part and C().CAST[n].say[part]
      if api().getWanted() > 0 then
        untilTrue(14, function() return false end)
        ok(not spoken(t + 2.5), "%d: %d stars at once: not a word", n, api().getWanted())
        api().clearWanted()
      elseif ok(l, "%d: something to say in '%s'", n, tostring(part)) then
        local h = untilTrue(l[1][1] + 3, function() return said(C().voice(n, l[1][2]), t) end)
        ok(h, "%d: '%s' (line 2: '%s')", n, C().voice(n, l[1][2]), line())
        shot("all_" .. n .. "_say")
      end
      if st().m ~= m then ok(false, "%d is over by itself: %s", n, tostring(st().last and st().last.why)) goto next end
      wait(3)
      local t2 = os.clock()
      tapM(); wait(0.6); tapM()
      need(untilTrue(2, function() return st().m == nil end), "%d given up", n)
      ok(untilTrue(9, function() return said(C().voice(n, C().CAST[n].quit), t2) end), "%d: '%s'", n, C().voice(n, C().CAST[n].quit))
      wait(3)
    end
    ::next::
  end
end

function MODE.fare()
  H.CJ.setMap(1)
  local X = api().jobs.taxi
  need(X.isTaxi(string.lower(tostring(api().getCarName()))), "in a taxi: '%s'", tostring(api().getCarName()))
  local f
  need(untilTrue(20, function() f = X.state().fare return f end), "a fare")
  driveTo(f.spot, "fare")
  need(untilTrue(12, function() return f.phase == "aboard" end), "aboard")
  local t = os.clock()
  local h
  ok(untilTrue(11, function() h = spoken(t) return h end), "on the way: '%s' (line 2: '%s')", tostring(h and h.text), line())
  shot("fare_ride")
  wait(4)
  -- rolling with real UP, then stopped dead
  t = os.clock()
  T.log("KEYS down UP"); wait(2.5)
  Player.Car:GetICS().Velocity = Vector3(0, 0, 0)
  T.log("KEYS up UP")
  h = nil
  untilTrue(3, function() h = spoken(t) return h end)
  local bump = false
  for _, l in ipairs(C().FARE.bump) do if h and l == h.text then bump = true end end
  ok(bump, "after a jolt: '%s'", tostring(h and h.text))
  shot("fare_bump")
  local paid = X.state().stats.paid
  driveTo(f.dest, "drop-off")
  need(untilTrue(4, function() return X.state().stats.paid == paid + 1 end), "paid $%d: '%s'", X.state().paid and X.state().paid.pay or -1, tostring(up()))
end

function MODE.off()
  local t = os.clock()
  tapM()
  ok(untilTrue(1, function() return st().m ~= nil end), "one M starts it: '%s'", tostring(up()))
  wait(45)
  local mine = spoken(t)
  ok(not mine and C().state().stats.frames == 0, "not a word in 45 s (%s), nothing worked out", tostring(mine and mine.text))
end

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.contacts = {
    gameBegins = function()
      local p = require("scripts/ModtownMadness/persist")
      p.useFile(false)
      pcall(function() p.setExtra("you", "nobody:0"); p.setExtra("home_hint", "1") end)  -- (their lines hold line 1)
      return false
    end,
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobHot, c.deliveries, c.getaways, c.streetFirst = false, false, false, 1e9
        c.districtNames, c.news, c.remarks = false, false, false
        H.placeOnOpenRoad(T)
        api().watchHud(function(text) hud[#hud + 1] = { text = tostring(text), at = os.clock() }; T.log("HUD '%s'", tostring(text)) end)
        co = coroutine.create(function()
          wait(1.5)
          for mode in (os.getenv("MODTOWN_TEST_TO") or "texts"):gmatch("[^+]+") do
            fails = 0
            T.log("contacts: %s", mode)
            if not MODE[mode] then T.log("RESULT FAIL no mode '%s'", mode) return end
            local good, err = pcall(MODE[mode])
            H.TJ.keys(nil)
            if not good and err ~= "stop" then fails = fails + 1; T.log("RESULT FAIL error: %s", tostring(err)) end
            local s = C().state()
            ok(not s.err and not st().err, "no errors (%s, %s)", tostring(s.err), tostring(st().err))
            T.log("RESULT %s contacts %s: %d failed; %d said, %d dropped; %.4f ms a frame, worst %.2f (%d frames)", fails == 0 and "ok" or "FAIL", mode, fails,
                  s.stats.said, s.stats.dropped, s.stats.ms / math.max(1, s.stats.frames), s.stats.msMax, s.stats.frames)
          end
        end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local good, err = coroutine.resume(co)
        if not good then T.log("RESULT FAIL error: %s", tostring(err)) end
        if coroutine.status(co) == "dead" then co = nil; T.log("KEYS release"); T.quit() end
      end },
  }
end

return F
