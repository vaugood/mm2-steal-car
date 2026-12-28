-- Modtown Madness 2 autotest: saved progress and the pay-off
-- (save-progress branch; the mod's persist.lua and payoff.lua).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
-- Test runs keep the career in memory unless the scenario picks a file:
-- these use the mod's saveFileTest (modtown_save_test.txt in the test bed),
-- never the player's modtown_save.txt (checked: unchanged).
--
--   save_progress to=write
--       First game launch. Deletes the test save (and its .bak / .tmp /
--       .corrupt), picks it before the mod's level start: a missing file
--       must give a fresh career. Then: two payouts through persist.earn
--       (car $1200, fare $345: the real payout calls are one line in each
--       job module, checked in the job scenarios' logs) and the file must
--       say cash=1545 at once; 1 star with no cops about and a 2.5 s
--       escape timer: an escape and its time must be saved; out of the car
--       (api.exitCar), 3 s of walking (virtual input), a traffic car taken
--       (api.enterCar: cars stolen +1), busted (api.forceRespawn: saved at
--       once). HUD line 2 must read "Cash $1545 (2 jobs)" (no car order:
--       carJobFirstDelay 600; shot sp_line2). Then the level is ended
--       (Game:BeDone): the scenario writes what the career is at the
--       state end (modtown_save_test_expect.txt), the mod saves, the Lua
--       reloads, the autotest starts Cruise again, and the reloaded mod must
--       read the same values back from the file (not from memory).
--   save_progress to=read[,nopay]
--       The next game launch (run it right after to=write, in the same
--       batch). Picks the test save before the level start: every value
--       must match what to=write's level ended with; the start line ("Cash
--       $1545, 2 jobs (P: stats)", shot sp_start) must show. The real P key:
--       the stats pages (shots sp_stats1, sp_stats2). Then the pay-off with
--       real B presses: 2 stars (busts held off, payoffCopRange 0 so a
--       passing cop can't refuse it), B away from any garage (refused, "only
--       at a garage"), the car put at a garage (the price shows, shot
--       sp_hint), B at $5000 a star (refused: not enough cash, shot
--       sp_nocash), B at $500 a star: the stars go (lostBy "pay-off", not an
--       escape), cash 1545 - 1000 = 545 in memory and in the file, shot
--       sp_paid, then line 2 "Cash $545 (2 jobs)" (shot sp_cash545).
--       `nopay` (payoff false) is the control: must FAIL.
--   save_corrupt
--       File handling, in Lua: (a) no version line + a good .bak: the .bak
--       is used, the bad file kept as .corrupt; (b) the same without a .bak:
--       a fresh career; (c) version line, a bad value, a junk line and an
--       unknown key: the good values load, the unknown key is written back;
--       (d) a file in a folder that doesn't exist: saving fails quietly,
--       the cash still counts in memory; (e) memory only (useFile(false)):
--       nothing written; the player's save untouched throughout.

local F = {}
local T, H

local FLAG = "modtown_save_flag.txt"
local EXPECT = "modtown_save_test_expect.txt"

local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function payoff() return require("scripts/ModtownMadness/payoff") end
local function jobs() return require("scripts/ModtownMadness/jobs") end
local function testFile() return H.modCfg.saveFileTest or "modtown_save_test.txt" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

local function readAll(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end
local function writeAll(path, text)
  local f = io.open(path, "wb")
  if not f then return false end
  f:write(text)
  f:close()
  return true
end
local function removeSave(path)
  for _, s in ipairs({ "", ".bak", ".tmp", ".corrupt" }) do os.remove(path .. s) end
end
-- key=value lines of a save text (not the comment and "saved" lines)
local function values(text)
  local t = {}
  for k, v in (text or ""):gmatch("([%w_]+)=([^\r\n]*)") do
    if k ~= "saved" then t[k] = v end
  end
  return t
end
-- the differences between two save texts ("" when they agree)
local function diff(a, b)
  local va, vb, out = values(a), values(b), {}
  for k, v in pairs(va) do if vb[k] ~= v then out[#out + 1] = string.format("%s %s/%s", k, v, tostring(vb[k])) end end
  for k, v in pairs(vb) do if va[k] == nil then out[#out + 1] = string.format("%s -/%s", k, v) end end
  table.sort(out)
  return table.concat(out, ", ")
end
local function brief(d)
  return string.format("cash %d, earned %d, spent %d, jobs car/fare/delivery/getaway %d/%d/%d/%d, stolen %d, escapes %d (best %.1f s), busted %d, wasted %d, payoffs %d, on foot %.0f m",
    d.cash, d.earned, d.spent, d.jobs_car, d.jobs_fare, d.jobs_delivery, d.jobs_getaway, d.cars_stolen, d.escapes,
    d.best_escape, d.busted, d.wasted, d.payoffs, d.foot_m)
end

local function readFlag()
  local s = readAll(FLAG)
  if not s then return nil end
  local phase, t = s:match("^(%S+) (%d+)")
  t = tonumber(t)
  if not phase or not t or os.time() - t > 600 then os.remove(FLAG); return nil end
  return phase
end
local function writeFlag(phase) writeAll(FLAG, string.format("%s %d\n", phase, os.time())) end

-- the player's own save in the test bed: must never change
local PLAYER_COPY = "modtown_save_test_player.txt"  -- (what it was at the start, for after a level restart)
local playerSave = nil
local function notePlayerSave()
  playerSave = readAll(H.modCfg.saveFile or "modtown_save.txt") or "(none)"
  writeAll(PLAYER_COPY, playerSave)
end
local function checkPlayerSave(T)
  playerSave = playerSave or readAll(PLAYER_COPY)
  local now = readAll(H.modCfg.saveFile or "modtown_save.txt") or "(none)"
  T.log("RESULT %s the player's save ('%s') untouched by the test (%s)", now == playerSave and "ok" or "FAIL",
        H.modCfg.saveFile or "modtown_save.txt", now == "(none)" and "there is none" or "same content")
end

-- jobs: no car order, getaway or other offer on line 2 (it shows the cash then)
local function quietJobs()
  local c = H.modCfg
  c.carJobFirstDelay = 600
  c.getaways, c.deliveries, c.taxiFares = false, false, false
end

-------------------------------------------------------------------------------
-- save_progress to=write
-------------------------------------------------------------------------------
local W = nil

local function nearestTraffic(pos)
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb.Instance.Flags ~= 0 then
      local d = amb:GetMatrix():GetRow(3):Dist(pos)
      if best == nil or d < best.dist then best = { amb = amb, index = i, dist = d } end
    end
  end
  return best
end

local function writeSteps()
  local steps = {
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 60, run = function(T)
        local p = persist()
        p.earn("car", 1200)
        p.earn("fare", 345)
        local v = values(readAll(testFile()))
        T.log("after two payouts: %s; file cash=%s jobs_car=%s jobs_fare=%s", brief(p.data()), tostring(v.cash),
              tostring(v.jobs_car), tostring(v.jobs_fare))
        T.log("RESULT %s saved at the payout: file cash=%s (want 1545), jobs_car=%s, jobs_fare=%s",
              (v.cash == "1545" and v.jobs_car == "1" and v.jobs_fare == "1") and "ok" or "FAIL",
              tostring(v.cash), tostring(v.jobs_car), tostring(v.jobs_fare))
        -- an escape: 1 star, no cops sent, lost after 2.5 s of driving about
        local c = H.modCfg
        c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
        c.escapeDistance, c.escapeTime, c.bustTime = 0, 2.5, 999
        W.escapes0 = p.data().escapes
        api().raiseWanted("test")
        W.wantedAt = os.clock()
        T.log("wanted %d: waiting for the escape", api().getWanted())
        T.log("KEYS down UP")
      end },
    { from = 61, to = 1200, each = function(T, f)
        if not W.wantedAt or W.escaped then return end
        if api().getWanted() == 0 and not W.goneAt then W.goneAt = f end
        if W.goneAt and f >= W.goneAt + 3 then
          W.escaped = true
          T.log("KEYS release")
          T.log("KEYS down DOWN")
          W.brakeUntil = f + 90
          local d = persist().data()
          local v = values(readAll(testFile()))
          T.log("RESULT %s escape counted: escapes %d (was %d), best %.1f s (%.1f s by the test's clock), lostBy %s; file escapes=%s best_escape=%s",
                (d.escapes == W.escapes0 + 1 and d.best_escape > 1.5 and v.escapes == tostring(d.escapes)) and "ok" or "FAIL",
                d.escapes, W.escapes0, d.best_escape, os.clock() - W.wantedAt, tostring(api().wantedInfo().lostBy),
                tostring(v.escapes), tostring(v.best_escape))
        elseif os.clock() - W.wantedAt > 20 then
          W.escaped = true
          T.log("KEYS release")
          T.log("RESULT FAIL no escape in 20 s")
        end
      end },
    { from = 61, to = 1200, each = function(T, f)
        if W.brakeUntil and f >= W.brakeUntil then W.brakeUntil = nil; T.log("KEYS release") end
      end },
    { at = 900, run = function(T)
        if not W.escaped then T.log("RESULT FAIL still wanted at frame 900") end
        T.log("KEYS release")
      end },
    -- out of the car once it has stopped (DOWN held meanwhile)
    { from = 901, to = 1020, each = function(T, f)
        if W.outAt or not W.escaped then return end
        if T.carSpeed() > 1.0 then
          if not W.braking then W.braking = true; T.log("KEYS down DOWN") end
          return
        end
        if W.braking then W.braking = false; T.log("KEYS release"); return end
        local ok = api().exitCar()
        T.log("exit at frame %d: %s", f, tostring(ok))
        if ok then W.outAt = f; W.foot0 = persist().data().foot_m end
      end },
    { at = 1040, run = function(T)
        if not W.outAt then T.log("KEYS release"); T.log("RESULT FAIL couldn't get out of the car"); return end
        api().setVirtualInput({ throttle = 1, brake = 0, steering = 0, run = false })
      end },
    { at = 1220, run = function(T)
        api().setVirtualInput(nil)
        local d = persist().data()
        T.log("RESULT %s walked on foot: %.1f m counted", (d.foot_m - W.foot0) > 1 and "ok" or "FAIL", d.foot_m - W.foot0)
      end },
    { at = 1250, run = function(T)
        W.stolen0 = persist().data().cars_stolen
        local t = api().isOnFoot() and nearestTraffic(api().getPosition())
        if not t then T.log("no traffic car to take"); return end
        local m = t.amb:GetMatrix()
        api().placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
        W.entered = api().enterCar()
        T.log("took '%s' (%.0f m off): %s", tostring(t.amb.Instance:GetName()), t.dist, tostring(W.entered))
      end },
    { at = 1270, run = function(T)
        local d = persist().data()
        if W.entered then
          T.log("RESULT %s car stolen counted: %d (was %d)", d.cars_stolen == W.stolen0 + 1 and "ok" or "FAIL", d.cars_stolen, W.stolen0)
        else
          T.log("RESULT no car taken (none in reach): cars stolen %d", d.cars_stolen)
        end
        W.busted0 = d.busted
        api().forceRespawn("busted")
      end },
    { at = 1280, run = function(T)
        local d = persist().data()
        local v = values(readAll(testFile()))
        T.log("RESULT %s bust counted and saved at once: busted %d (was %d), file busted=%s",
              (d.busted == W.busted0 + 1 and v.busted == tostring(d.busted)) and "ok" or "FAIL", d.busted, W.busted0, tostring(v.busted))
      end },
    { at = 1600, run = function(T)
        local st = jobs().state()
        -- (the bust's bail: $254 with the stolen car's star, nothing without)
        local d = persist().data()
        local bail = d.cars_stolen > (W.stolen0 or 0) and require("scripts/ModtownMadness/config").bustFee and 254 or 0
        local want = string.format("Cash $%d (2 jobs)", 1545 - bail)
        T.log("RESULT %s HUD line 2 '%s' (want '%s'); cashText '%s'", st and st.line == want and "ok" or "FAIL",
              tostring(st and st.line), want, persist().cashText())
        T.log("SHOT sp_line2")
      end },
    { at = 1640, run = function(T)
        T.log("career before the level end: %s", brief(persist().data()))
        writeFlag("ended")
        T.log("save_progress: ending the level (Game:BeDone)")
        Game:BeDone()
      end },
    { at = 60 * 120, done = true },
  }
  steps.gameBegins = function(T)
    if readFlag() == "ended" then
      -- the second level: the mod's Lua is new; the career must come from the file
      os.remove(FLAG)
      local p = persist()
      local d = p.data()  -- (reads it now: the test's file carried over the reload)
      local how = p.stats().lastLoad or "?"
      local got, want = p.render(), readAll(EXPECT)
      local dd = diff(want, got)
      T.log("next level: file '%s', loaded from %s: %s", tostring(p.file()), how, brief(d))
      T.log("RESULT %s level restart: read back from the file (%s), %s", (how:find("^file") and want and dd == "") and "ok" or "FAIL",
            how, not want and "no expectation written" or (dd == "" and "all values as saved at the state end" or ("differs: " .. dd)))
      checkPlayerSave(T)
      T.quit()
      return true
    end
    os.remove(FLAG)
    notePlayerSave()
    W = {}
    removeSave(testFile())
    os.remove(EXPECT)
    local p = persist()
    local d = p.useFile(testFile())
    T.log("save_progress write: test save '%s' removed and picked: %s; %s", testFile(), tostring(p.stats().lastLoad), brief(d))
    T.log("RESULT %s missing file: a fresh career (%s, cash %d)", (d.cash == 0 and d.earned == 0 and (p.stats().lastLoad or ""):find("^fresh")) and "ok" or "FAIL",
          tostring(p.stats().lastLoad), d.cash)
    quietJobs()
    return false
  end
  -- the level ends (autotest's onStateEnd runs before the mod's, which saves)
  steps.stateEnd = function(T)
    if Game == nil or readFlag() ~= "ended" then return end
    writeAll(EXPECT, persist().render())
    T.log("save_progress: at the state end: %s (expectation written)", brief(persist().data()))
  end
  steps.menuTick = function(T, frame)
    if frame % 30 == 0 then T.log("save_progress: menu heartbeat frame %d", frame) end
  end
  return steps
end

-------------------------------------------------------------------------------
-- save_progress to=read[,nopay]
-------------------------------------------------------------------------------
local R = nil

local function keyTap(name) T.log("KEYS tap %s", name) end

local function readSteps()
  local steps = {
    { at = 70, run = function(T)
        local st = persist().state()
        local line = st and st.lastText or ""
        T.log("RESULT %s start line '%s'", line:find("^Cash %$1545, 2 jobs") and "ok" or "FAIL", line)
        T.log("SHOT sp_start")
      end },
    { at = 200, run = function(T) keyTap("P") end },
    { at = 230, run = function(T)
        local st = persist().state()
        T.log("RESULT %s stats key: page %s '%s'", (st.pages and st.page == 1) and "ok" or "FAIL", tostring(st.page), tostring(st.lastText))
        T.log("SHOT sp_stats1")
      end },
    { at = 400, run = function(T)
        local st = persist().state()
        T.log("stats page %s '%s'", tostring(st.page), tostring(st.lastText))
        T.log("SHOT sp_stats2")
      end },
    { at = 900, run = function(T)
        local c = H.modCfg
        c.bustTime, c.payoffCopRange = 999, 0
        c.payoffPerStar = 500
        api().raiseWanted("test")
        api().raiseWanted("test")
        R.stars = api().getWanted()
        local g = jobs().garages()[1]
        local d = g and flat(T.carPos(), g.pos) or -1
        T.log("pay-off: %d star(s), payoff %s, nearest garage check: first garage '%s' %.0f m off", R.stars,
              tostring(c.payoff), g and g.name or "none", d)
        R.garage = g
      end },
    { at = 930, run = function(T) R.notHere0 = payoff().stats().notHere; keyTap("B") end },
    { at = 960, run = function(T)
        local s = payoff().stats()
        T.log("RESULT %s B away from a garage: refused (%d), wanted %d", s.notHere == R.notHere0 + 1 and "ok" or "FAIL", s.notHere, api().getWanted())
      end },
    { at = 980, run = function(T)
        local g = R.garage
        if not g then T.log("RESULT FAIL no garage"); return end
        local lane, dir = H.CJ.approachLine(g)
        H.CJ.placeCar(lane, dir)
        T.log("car put at the '%s' garage (%.1f m from its kerb)", g.name, flat(T.carPos(), g.pos))
      end },
    { at = 1040, run = function(T)
        local st = payoff().state()
        T.log("RESULT %s at the garage: the price shown '%s' (at %s)", (st and st.at == R.garage.name) and "ok" or "FAIL",
              tostring(st and st.lastText), tostring(st and st.at))
        T.log("SHOT sp_hint")
        H.modCfg.payoffPerStar = 5000
        R.cash0 = persist().cash()
        R.cashRefused0 = payoff().stats().refusedCash
      end },
    { at = 1060, run = function(T) keyTap("B") end },
    { at = 1090, run = function(T)
        local s = payoff().stats()
        T.log("RESULT %s B without the cash ($%d for %d stars, $%d in hand): refused %d, wanted %d, '%s'",
              (s.refusedCash == R.cashRefused0 + 1 and api().getWanted() == R.stars) and "ok" or "FAIL",
              H.modCfg.payoffPerStar * R.stars, R.stars, persist().cash(), s.refusedCash, api().getWanted(), tostring(payoff().state().lastText))
        T.log("SHOT sp_nocash")
        H.modCfg.payoffPerStar = 500
        R.escapes0 = persist().data().escapes
        R.paid0 = payoff().stats().paid
      end },
    { at = 1150, run = function(T) keyTap("B") end },
    { at = 1185, run = function(T)
        local d = persist().data()
        local v = values(readAll(testFile()))
        local want = R.cash0 - 500 * R.stars
        local ok = payoff().stats().paid == R.paid0 + 1 and api().getWanted() == 0 and d.cash == want
                   and v.cash == tostring(want) and d.payoffs >= 1 and d.escapes == R.escapes0
                   and api().wantedInfo().lostBy == "pay-off"
        T.log("RESULT %s paid off: wanted %d, cash %d (want %d), file cash=%s payoffs=%s, escapes %d (was %d), lostBy %s, '%s'",
              ok and "ok" or "FAIL", api().getWanted(), d.cash, want, tostring(v.cash), tostring(v.payoffs), d.escapes, R.escapes0,
              tostring(api().wantedInfo().lostBy), tostring(payoff().state().lastText))
        T.log("SHOT sp_paid")
      end },
    { at = 1500, run = function(T)
        local st = jobs().state()
        local want = string.format("Cash $%d (2 jobs)", persist().cash())
        T.log("RESULT %s HUD line 2 '%s' (want '%s')", st and st.line == want and "ok" or "FAIL", tostring(st and st.line), want)
        T.log("SHOT sp_cash545")
        checkPlayerSave(T)
      end },
    { at = 1530, done = true },
  }
  steps.gameBegins = function(T)
    notePlayerSave()
    R = {}
    local p = persist()
    local d = p.useFile(testFile())
    local want = readAll(EXPECT)
    local dd = want and diff(want, p.render()) or nil
    T.log("save_progress read: '%s' loaded from %s: %s", testFile(), tostring(p.stats().lastLoad), brief(d))
    T.log("RESULT %s new game launch: %s", (want and dd == "" and (p.stats().lastLoad or ""):find("^file")) and "ok" or "FAIL",
          not want and ("no " .. EXPECT .. ": run save_progress to=write first") or
          (dd == "" and "every value as the last launch saved it" or ("differs: " .. dd)))
    quietJobs()
    if to():find("nopay") then H.modCfg.payoff = false; T.log("control: payoff off (must FAIL)") end
    return false
  end
  return steps
end

-------------------------------------------------------------------------------
-- save_corrupt
-------------------------------------------------------------------------------
local function corruptSteps()
  return {
    { at = 30, run = function(T)
        notePlayerSave()
        local p = persist()
        local f = testFile()
        local good = "version=1\ncash=777\njobs_car=4\n"
        -- (a) broken file, good backup
        removeSave(f)
        writeAll(f, "this is not a save\n\0\1\2 garbage\n")
        writeAll(f .. ".bak", good)
        local d = p.useFile(f)
        local kept = readAll(f .. ".corrupt") or ""
        T.log("RESULT %s (a) no version line, a good .bak: %s; cash %d jobs_car %d; .corrupt kept %s",
              (d.cash == 777 and d.jobs_car == 4 and kept:find("not a save") and (p.stats().lastLoad or ""):find("^backup")) and "ok" or "FAIL",
              tostring(p.stats().lastLoad), d.cash, d.jobs_car, kept ~= "" and "yes" or "no")
        -- (b) broken file, no backup
        removeSave(f)
        writeAll(f, "cash=99999\n")  -- (no version line)
        d = p.useFile(f)
        T.log("RESULT %s (b) no version line, no .bak: %s; cash %d", (d.cash == 0 and (p.stats().lastLoad or ""):find("^fresh")) and "ok" or "FAIL",
              tostring(p.stats().lastLoad), d.cash)
        -- (c) partly bad: a bad value, a junk line, a key from a later version
        removeSave(f)
        writeAll(f, "# hand edited\r\nversion=1\r\ncash=abc\r\njobs_fare=3\r\nnonsense line\r\nfuture_key=xyz\r\nbusted=-5\r\nfoot_m=1e400\r\n")
        d = p.useFile(f)
        p.earn("car", 10)
        local v = values(readAll(f))
        T.log("RESULT %s (c) partly bad file: %s; cash %d (bad -> 0, +10), jobs_fare %d, busted %d (negative -> 0), foot_m %d (inf -> 0); written back: future_key=%s cash=%s",
              (d.cash == 10 and d.jobs_fare == 3 and d.busted == 0 and d.foot_m == 0 and v.future_key == "xyz" and v.cash == "10") and "ok" or "FAIL",
              tostring(p.stats().lastLoad), d.cash, d.jobs_fare, d.busted, d.foot_m, tostring(v.future_key), tostring(v.cash))
        removeSave(f)
        -- (d) can't write there
        local errs0 = p.stats().saveErrors
        d = p.useFile("no_such_folder_modtown/save.txt")
        p.earn("fare", 50)
        T.log("RESULT %s (d) unwritable path: save errors %d (was %d), cash %d in memory",
              (p.stats().saveErrors > errs0 and d.cash == 50) and "ok" or "FAIL", p.stats().saveErrors, errs0, d.cash)
        -- (e) memory only: nothing written
        d = p.useFile(false)
        p.earn("car", 20)
        T.log("RESULT %s (e) memory only: cash %d, no test file %s", (d.cash == 20 and not readAll(f) and p.file() == nil) and "ok" or "FAIL",
              d.cash, readAll(f) and "written!" or "(none)")
        T.log("SHOT sc_line")
      end },
    { at = 120, run = function(T) checkPlayerSave(T) end },
    { at = 130, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  local mode = to()
  scenarios.save_progress = mode:find("read") and readSteps() or writeSteps()
  scenarios.save_corrupt = corruptSteps()
end

return F
