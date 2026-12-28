-- Modtown Madness 2: progress kept between game sessions (save-progress
-- branch).
--
-- Cash and a few career stats live in one plain key=value text file in the
-- game folder (cfg.saveFile, default modtown_save.txt: the game's working
-- folder, where it writes mm2.log; the hook's Lua has the standard io / os
-- libraries). It's read once per Lua load (every level start: the hook
-- reloads all Lua at each level end) and written only on events: a payout,
-- a spend, a bust / wasted / escape, and the level's end. Never per frame.
--
-- Robust to a missing or broken file: a missing file starts a fresh
-- career; a file without its "version=" line is renamed to
-- <file>.corrupt and the previous save (<file>.bak, kept by every write)
-- is used instead, else a fresh career. Lines that don't parse are
-- skipped, unknown keys are kept and written back. A write goes to
-- <file>.tmp first, then the old file becomes <file>.bak and the new one
-- takes its name (a crash between the two leaves the .bak, which is read
-- when the file is missing).
--
-- cfg.saveProgress = false: nothing is read or written; the cash and
-- stats still carry across level loads within one game session (main.lua's
-- serialize). Test runs (MODTOWN_TEST set) also keep it in memory only,
-- unless the scenario calls P.useFile(path) (default cfg.saveFileTest), so
-- tests stay repeatable and never touch a player's save.
--
-- What's kept (FIELDS below): cash (what you have; jobs add, pay-offs
-- spend), earned / spent totals, jobs done per type, cars stolen, escapes
-- and the best (shortest) escape time, busts, wasteds, pay-offs, metres
-- walked / run on foot, what the garages sold you (shop.lua: repairs,
-- cars bought, resprays), and the best stunts (stunts.lua).
--
-- On screen: jobs.lua's "Cash $X (N jobs)" line (HUD line 2 between car
-- orders) shows this cash (P.cashText); a short stats line on the first
-- line at Cruise start ("Cash $12400, 14 jobs (P: stats)") and five pages
-- of stats on cfg.statsKey (P).

--
-- main.lua: init (level start), update (every frame, also while
-- respawning), stop (level end: saves), count("carsStolen") at a theft,
-- snapshot / restore in serialize / deserialize. The job modules call
-- P.earn(kind, amount) once per payout.

local P = {}
local hudline = require("scripts/ModtownMadness/hudline")

local VERSION = 1
-- the file's keys, in the order they're written, with what they count
local FIELDS = {
  { "cash", "cash you have ($)" },
  { "earned", "all job pay ($)" },
  { "spent", "all spending ($)" },
  { "jobs_car", "car orders delivered" },
  { "jobs_fare", "taxi fares" },
  { "jobs_delivery", "fragile deliveries" },
  { "jobs_getaway", "getaways" },
  { "cars_stolen", "cars stolen (carjacks, takeovers, police cars)" },
  { "escapes", "times you lost the cops" },
  { "best_escape", "shortest time from the first star to losing them (s, 0 = none yet)" },
  { "busted", "busted" },
  { "wasted", "wasted" },
  { "payoffs", "times you paid the cops off" },
  { "repairs", "repairs paid for at a garage" },
  { "cars_bought", "cars bought at a garage" },
  { "resprays", "resprays (a star less) at a garage" },
  { "foot_m", "metres on foot" },
  { "missions", "missions done (the next one is this + 1)" },
  { "jobs_police", "suspects stopped in a police car" },
  { "best_jump", "longest jump (m, stunts.lua)" },
  { "best_combo", "most near misses in a row" },
  { "stunt_cash", "all stunt pay ($)" },
}
local KNOWN = {}
for _, f in ipairs(FIELDS) do KNOWN[f[1]] = true end
-- P.earn kinds -> their counter
local JOB_KEY = { car = "jobs_car", fare = "jobs_fare", delivery = "jobs_delivery", getaway = "jobs_getaway", police = "jobs_police" }
-- P.spend kinds -> their counter (shop.lua: repair, car, respray)
local SPEND_KEY = { payoff = "payoffs", repair = "repairs", car = "cars_bought", respray = "resprays" }
local MAX_VALUE = 1e12

local cfg, log, H
local data = nil      -- the career: { cash = .., ... , extra = { [key] = "text" } }
local file = nil      -- the file in use, or nil (memory only)
local chosen = false  -- a scenario picked the file (P.useFile)
local carried = nil   -- main.lua's deserialize: the career as it was at the last level end
local stats = { loads = 0, saves = 0, saveErrors = 0, lastLoad = nil, lastSave = nil, lastError = nil }
local S = nil         -- this level

local function say(fmt, ...)
  if log then log("career: " .. fmt, ...) end
end
local function money(n) return string.format("$%d", math.floor((n or 0) + 0.5)) end

local function fresh()
  local d = { extra = {} }
  for _, f in ipairs(FIELDS) do d[f[1]] = 0 end
  return d
end

local function copy(d)
  local c = fresh()
  for k in pairs(KNOWN) do c[k] = tonumber(d[k]) or 0 end
  for k, v in pairs(d.extra or {}) do c.extra[k] = v end
  return c
end

local function testRun()
  local n = os.getenv("MODTOWN_TEST")
  return n ~= nil and n ~= ""
end

-------------------------------------------------------------------------------
-- the file
-------------------------------------------------------------------------------
local function readAll(path)
  local f = io.open(path, "rb")
  if not f then return nil, "missing" end
  local text = f:read(65536) or ""
  f:close()
  return text
end

-- text -> career, or nil and why
local function parse(text)
  local d, n, bad, version = fresh(), 0, 0, nil
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    line = line:gsub("\r", ""):match("^%s*(.-)%s*$")
    if line ~= "" and line:sub(1, 1) ~= "#" then
      local k, val = line:match("^([%w_]+)%s*=%s*(.-)$")
      local x = val and tonumber(val)
      if k == "version" then
        version = x
      elseif k == "saved" then
        -- (when it was written: information only)
      elseif k and KNOWN[k] then
        if x and x == x and x > -MAX_VALUE and x < MAX_VALUE then
          d[k] = math.max(0, x)
          n = n + 1
        else
          bad = bad + 1
        end
      elseif k then
        d.extra[k] = val  -- (a later version's key: kept as it is)
      else
        bad = bad + 1
      end
    end
  end
  if not version then return nil, "no version line" end
  return d, string.format("version %s, %d value(s)%s", tostring(version), n,
                          bad > 0 and string.format(", %d bad line(s) skipped", bad) or "")
end

local function loadFrom(path)
  local text, why = readAll(path)
  if not text then return nil, why end
  return parse(text)
end

local function render(d)
  local out = {
    "# Modtown Madness 2 save: plain key=value text, written by the mod.",
    "# Edit it with the game closed; delete it to start over.",
    "version=" .. VERSION,
    "saved=" .. os.date("%Y-%m-%d %H:%M:%S"),
  }
  for _, f in ipairs(FIELDS) do
    local k, x = f[1], d[f[1]] or 0
    local s = (k == "best_escape") and string.format("%.1f", x) or string.format("%d", math.floor(x + 0.5))
    out[#out + 1] = string.format("%s=%s", k, s)
  end
  local keys = {}
  for k in pairs(d.extra or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do out[#out + 1] = string.format("%s=%s", k, tostring(d.extra[k])) end
  return table.concat(out, "\n") .. "\n"
end

-- the career for this Lua load: the file (or its .bak), else what main.lua
-- carried over the last level end, else a fresh one
local function load()
  stats.loads = stats.loads + 1
  if not file then
    data = carried and copy(carried) or fresh()
    stats.lastLoad = carried and "memory (carried over the level change)" or "memory (fresh)"
    say("no save file (%s): %s, cash %s", chosen and "chosen by a test" or ((cfg and cfg.saveProgress == false)
        and "saveProgress off" or "test run"), stats.lastLoad, money(data.cash))
    return
  end
  local d, why = loadFrom(file)
  if d then
    data = d
    stats.lastLoad = "file: " .. why
  else
    if why ~= "missing" then
      -- unreadable: keep it aside rather than overwrite it
      os.remove(file .. ".corrupt")
      local moved = os.rename(file, file .. ".corrupt")
      say("'%s' is unreadable (%s): %s", file, why, moved and ("kept as " .. file .. ".corrupt") or "couldn't rename it")
    end
    local b, bwhy = loadFrom(file .. ".bak")
    if b then
      data = b
      stats.lastLoad = string.format("backup (%s: %s): %s", file, why, bwhy)
    elseif carried then
      data = copy(carried)
      stats.lastLoad = string.format("memory (%s: %s, no backup)", file, why)
    else
      data = fresh()
      stats.lastLoad = string.format("fresh (%s: %s, no backup)", file, why)
    end
  end
  local dir = ""
  pcall(function() dir = " in " .. tostring(lfs.currentdir()) end)
  say("loaded '%s'%s: %s; cash %s", file, dir, stats.lastLoad, money(data.cash))
end

local function ensure()
  if not data then load() end
  return data
end

local function save(why)
  if not file or not data then return false end
  local tmp = file .. ".tmp"
  local f, err = io.open(tmp, "wb")
  if not f then
    stats.saveErrors = stats.saveErrors + 1
    stats.lastError = tostring(err)
    if stats.saveErrors <= 3 then say("can't write '%s' (%s): progress isn't saved", tmp, tostring(err)) end
    return false
  end
  f:write(render(data))
  f:close()
  os.remove(file .. ".bak")
  os.rename(file, file .. ".bak")  -- (nothing to keep the first time)
  local ok, rerr = os.rename(tmp, file)
  if not ok then
    stats.saveErrors = stats.saveErrors + 1
    stats.lastError = tostring(rerr)
    say("can't replace '%s' (%s)", file, tostring(rerr))
    os.rename(file .. ".bak", file)
    return false
  end
  stats.saves = stats.saves + 1
  stats.lastSave = why
  say("saved (%s): cash %s", why, money(data.cash))
  return true
end

-------------------------------------------------------------------------------
-- keys (an edge per key: the hook's press counter if it has one, else
-- GetKey's up -> down; sampled once a frame by the module that owns the key)
-------------------------------------------------------------------------------
local keyHeld, keyCount = {}, {}
-- (who: another module that reads the same key keeps its own count)
function P.pressed(k, who)
  if k == nil or not ioKeyboard then return false end
  local id = who and who .. k or k
  local okd, down = pcall(ioKeyboard.GetKey, k)
  down = okd and down or false
  local pressed = down and keyHeld[id] == false
  local okf, pc = pcall(function() return ioKeyboard.GetKeyPressCount end)
  if okf and type(pc) == "function" then
    local ok, n = pcall(pc, k)
    if ok and type(n) == "number" then
      pressed = keyCount[id] ~= nil and n ~= keyCount[id]
      keyCount[id] = n
    end
  end
  keyHeld[id] = down
  return pressed
end

-------------------------------------------------------------------------------
-- on screen
-------------------------------------------------------------------------------
local function totalJobs(d)
  return (d.jobs_car or 0) + (d.jobs_fare or 0) + (d.jobs_delivery or 0) + (d.jobs_getaway or 0) + (d.jobs_police or 0)
end

local function hud(text, seconds, kind, key, now)
  if H and H.hud then H.hud(text, seconds or 2.5, kind, key, now) end
  if S then S.lastText = text end
end

-- jobs.lua's line 2 between orders: the cash you have and your jobs done
-- (all sessions), "" before you have anything
function P.cashText()
  local d = ensure()
  local n = totalJobs(d)
  if d.cash < 0.5 and n == 0 then return "" end
  if S and S.cashUntil and S.t < S.cashUntil then return "" end  -- (line 1 says it right now)
  if n == 0 then return "Cash " .. money(d.cash) end  -- (missions only)
  return string.format("Cash %s (%d job%s)", money(d.cash), n, n == 1 and "" or "s")
end

-- the stats pages (statsKey), each one HUD line that fits: a page too long
-- for the line now (with the small map on it would jump mid-screen) goes on
-- as another one
function P.statsPages()
  local d = ensure()
  local n = totalJobs(d)
  local max = hudline.lineMax((cfg and cfg.jobLineMax) or 40)
  local pages = {}
  local function add(list)
    local line = nil
    for _, t in ipairs(list) do
      if line and #line + 2 + #t <= max then line = line .. "  " .. t
      else
        pages[#pages + 1] = line
        line = t:gsub("^%l", string.upper)
      end
    end
    pages[#pages + 1] = line
  end
  local f = string.format
  add({ f("Cash %s, %d job%s done", money(d.cash), n, n == 1 and "" or "s") })
  add({ f("orders %d", d.jobs_car), f("fares %d", d.jobs_fare), f("cargo %d", d.jobs_delivery), f("getaways %d", d.jobs_getaway) })
  add({ f("cars stolen %d", d.cars_stolen),
        (d.best_escape or 0) > 0 and f(d.best_escape < 10 and "best escape %.1f s" or "best escape %.0f s", d.best_escape) or "no escapes yet" })
  add({ f("busted %d", d.busted), f("wasted %d", d.wasted), f("on foot %.1f km", (d.foot_m or 0) / 1000) })
  add({ f("repairs %d", d.repairs), f("cars bought %d", d.cars_bought), f("resprays %d", d.resprays) })
  local more = {}
  if (d.missions or 0) > 0 then more[1] = f("missions done %d", d.missions) end
  if (d.jobs_police or 0) > 0 then more[#more + 1] = f("suspects stopped %d", d.jobs_police) end
  add(more)
  local best = {}
  if (d.best_jump or 0) > 0 then best[1] = f("best jump %d m", d.best_jump) end
  if (d.best_combo or 0) > 0 then best[#best + 1] = f("%s x%d", best[1] and "near miss" or "best near miss", d.best_combo) end
  add(best)
  local packages = H and H.packages and H.packages()  -- (pickups.lua)
  if packages then pages[#pages + 1] = packages end
  for _, list in ipairs(H and H.perks and H.perks() or {}) do add(list) end  -- (perks.lua)
  return pages
end

local function showPages(why)
  S.pages, S.page, S.pageIn, S.asked = P.statsPages(), 0, 0, why == "key"
  S.pageHeld, S.pageUp, S.pageAgain = 0, 0, nil
  say("stats shown (%s): %s", why, table.concat(S.pages, " | "))
end

-- line 1 says the cash for `secs` s: line 2 (jobs.lua's cashText between
-- orders) stays blank meanwhile, not the same figure twice (play-test 22)
local function cashOnLine1(secs)
  if cfg.careerLineNoRepeat ~= false then S.cashUntil = S.t + secs end
end

local function updatePages(dt)
  if not S.pages then return end
  -- other news on the line: the page waits for it (a job's message used to
  -- eat whole pages), but not for ever
  local c = hudline.state()
  c = c and c.cur
  if S.page > 0 and c and c.up and c.key ~= "stats" and c.kind ~= "hint" then
    S.pageHeld = (S.pageHeld or 0) + dt
    if S.pageHeld > (cfg.statsPageWait or 8) then S.pages = nil end
    return
  elseif c and c.up and c.key == "stats" then S.pageHeld, S.pageUp = 0, (S.pageUp or 0) + dt end
  S.pageIn = S.pageIn - dt
  if S.pageIn > 0 then return end
  -- (hardly seen: the same one again)
  if S.page > 0 and (S.pageUp or 0) < 1 and not S.pageAgain then S.page, S.pageAgain = S.page - 1, true else S.pageAgain = nil end
  S.pageUp = 0
  S.page = S.page + 1
  local text = S.pages[S.page]
  if not text then S.pages = nil; return end
  local secs = cfg.statsPageTime or 2.5
  -- (the first page answers the key: up at once, play-test 22)
  hud(text, secs, "info", "stats", S.asked and S.page == 1)
  if S.page == 1 then cashOnLine1(secs) end
  S.pageIn = secs
end

-------------------------------------------------------------------------------
-- counting
-------------------------------------------------------------------------------
-- a job paid `amount` (kind: "car", "fare", "delivery", "getaway")
function P.earn(kind, amount)
  local d = ensure()
  amount = math.floor(math.max(0, tonumber(amount) or 0) + 0.5)
  d.cash = d.cash + amount
  d.earned = d.earned + amount
  local k = JOB_KEY[kind]
  if k then d[k] = d[k] + 1 end
  say("+%s (%s): cash %s", money(amount), tostring(kind), money(d.cash))
  save(tostring(kind) .. " paid")
end

-- a stunt paid `amount` (stunts.lua): a jump of `jump` m, or a near miss,
-- the `combo`-th in a row. True when it beats an earlier best. Not saved here:
-- stunts.lua calls P.save when the combo is over.
function P.stunt(amount, jump, combo)
  local d = ensure()
  d.cash, d.stunt_cash = d.cash + amount, d.stunt_cash + amount
  local k, n = jump and "best_jump" or "best_combo", jump or combo
  local old = d[k]
  if n <= old then return false end
  d[k] = n
  return old > 0 and (jump ~= nil or n > 2)
end

-- mission `n` done, paid `amount` (missions.lua)
function P.missionDone(n, amount)
  local d = ensure()
  d.missions = math.max(d.missions or 0, n)
  P.earn("mission", amount)  -- (saves)
end

-- pay `amount` for `what` if there's enough cash: true when paid
function P.spend(what, amount)
  local d = ensure()
  amount = math.max(0, tonumber(amount) or 0)
  if d.cash + 1e-6 < amount then return false end
  d.cash = d.cash - amount
  d.spent = d.spent + amount
  local k = SPEND_KEY[what]
  if k then d[k] = d[k] + 1 end
  say("-%s (%s): cash %s", money(amount), tostring(what), money(d.cash))
  save(tostring(what))
  return true
end

-- one more of a counter (main.lua: "carsStolen"); saved with the next save
function P.count(what)
  local d = ensure()
  local k = (what == "carsStolen") and "cars_stolen" or what
  if KNOWN[k] then d[k] = d[k] + 1 end
end

function P.cash() return ensure().cash end

-- (pickups) a value of a key this file doesn't count, as text (nil: none);
-- setting one doesn't save: the next save (P.earn...) does
function P.extra(key) return ensure().extra[key] end
function P.setExtra(key, text) ensure().extra[key] = text end

-------------------------------------------------------------------------------
-- module interface (main.lua)
-------------------------------------------------------------------------------
function P.init(config, logger, hooks)
  cfg, log, H = config, logger, hooks
  if not chosen then
    file = (cfg.saveProgress ~= false and not testRun()) and (cfg.saveFile or "modtown_save.txt") or nil
  end
  ensure()
  S = { t = 0, wantedFor = nil, respawn = nil, foot = nil, startShown = false, lastText = nil,
        pages = nil, page = 0, pageIn = 0, escapes = 0 }
end

-- every frame (also while respawning)
function P.update(dt)
  if not S or not H then return end
  local d = ensure()
  S.t = S.t + dt
  -- the stats: at the start (only with something saved), and on the key
  if not S.startShown and S.t >= (cfg.careerStartDelay or 0.5) then
    S.startShown = true
    if cfg.careerStartLine ~= false and (d.cash >= 0.5 or totalJobs(d) > 0) then
      hud(string.format("Cash %s, %d jobs%s", money(d.cash), totalJobs(d),
          cfg.statsKey and (cfg.statsHint or " (P: stats)") or ""), cfg.careerStartTime or 2.0, "info", "stats")
      cashOnLine1(cfg.careerStartTime or 2.0)
      say("start line: %s", tostring(S.lastText))
    end
  end
  if P.pressed(cfg.statsKey) then
    if S.pages then S.pages = nil else showPages("key") end
  end
  updatePages(dt)
  -- busted / wasted: once per respawn
  local kind = H.respawnKind and H.respawnKind()
  if kind and S.respawn ~= kind then
    S.respawn = kind
    if kind == "busted" or kind == "wasted" then
      d[kind] = d[kind] + 1
      save(kind)
    end
  elseif not kind then
    S.respawn = nil
  end
  -- escapes: the time from the first star to losing them (not a bust, a
  -- pay-off, a respray or a test calling them off)
  local w = H.wanted and H.wanted() or 0
  if w > 0 then
    S.wantedFor = (S.wantedFor or 0) + dt
  elseif S.wantedFor then
    local by = H.lostBy and H.lostBy()
    if by and by ~= "pay-off" and by ~= "respray" then
      d.escapes = d.escapes + 1
      S.escapes = S.escapes + 1
      local best = d.best_escape or 0
      if best <= 0 or S.wantedFor < best then d.best_escape = S.wantedFor end
      say("escape (%s) after %.1f s; best %.1f s", tostring(by), S.wantedFor, d.best_escape)
      save("escape")
    end
    S.wantedFor = nil
  end
  -- on foot: the way walked (not teleports, respawns or jumps of the test)
  local here = (H.onFoot and H.onFoot() and not kind) and H.playerPos and H.playerPos() or nil
  if here and S.foot then
    local dx, dz = here.x - S.foot.x, here.z - S.foot.z
    local step = math.sqrt(dx * dx + dz * dz)
    if step < (cfg.footStepMax or 3.0) then d.foot_m = d.foot_m + step end
  end
  S.foot = here and Vector3(here.x, here.y, here.z) or nil
end

-- level end: save
function P.stop()
  if data then save("level end") end
  S = nil
end

-- main.lua's serialize / deserialize: carried across the Lua reload at the
-- level end (the file, when there is one, is read again and wins)
function P.snapshot()
  if not data then return nil end
  local c = copy(data)
  c.file = chosen and file or nil
  return c
end
function P.restore(d)
  if type(d) ~= "table" then return end
  carried = copy(d)
  for k in pairs(KNOWN) do carried[k] = tonumber(d[k]) or 0 end
  carried.extra = type(d.extra) == "table" and d.extra or {}
  if type(d.file) == "string" then file, chosen = d.file, true end  -- (a test's file)
  data = nil
end

-------------------------------------------------------------------------------
-- tests
-------------------------------------------------------------------------------
-- use `path` (nil: cfg.saveFileTest) from now on and read it now; false:
-- memory only
function P.useFile(path)
  if path == false then file = nil else file = path or (cfg and cfg.saveFileTest) or "modtown_save_test.txt" end
  chosen = true
  carried = nil
  data = nil
  load()
  return data
end
function P.file() return file end
function P.data() return ensure() end
function P.stats() return stats end
function P.state() return S end
function P.save(why) return save(why or "test") end
function P.render() return render(ensure()) end
P.FIELDS = FIELDS

return P
