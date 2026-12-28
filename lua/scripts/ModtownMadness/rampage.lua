-- Modtown Madness 2: rampages (gta-rampage branch). A marker in the road,
-- U in your car, and a clock:
--
--   skittles    knock people over: they go flying, get up and walk on
--   demolition  wreck cars: run into them hard, or blow them up
--
-- The spots are rampagespots.lua's. The goal pays once; after that, and after
-- the goal, it's for your best score, which is kept (career file: ramp_<id> =
-- "<best> <paid>"). U once more, during a run or rampageAgainFor s after it:
-- back at the start, and the clock runs again.
--
-- None starts with stars or during a mission, police work or a job; while one
-- runs nothing else starts (jobs.lua). Stars don't end a run, a bust, WASTED,
-- the game's reset and the level's end do.
--
-- Nothing here looks for people or cars: wanted.lua tells of every person and
-- every car your own car hits (R.hit), boom.lua of what you blow up.
--
-- main.lua: init, update (every frame), stop (level end, reset).
--   R.busy()      a run is on
--   R.here()      U is a rampage's right now (shop.lua)
--   R.near(p)     within rampageClear m of a spot (jobs keep off)
--   R.free(kind)  a crime that doesn't count now (rampageFree)

local R = {}

local career = require("scripts/ModtownMadness/persist")
local hudline = require("scripts/ModtownMadness/hudline")
local places = require("scripts/ModtownMadness/places")
local screen = require("scripts/ModtownMadness/screen")
local boom = require("scripts/ModtownMadness/boom")
local missions = require("scripts/ModtownMadness/missions")
local police = require("scripts/ModtownMadness/police")
local taxi = require("scripts/ModtownMadness/taxi")
local delivery = require("scripts/ModtownMadness/delivery")
local getaway = require("scripts/ModtownMadness/getaway")
local SPOTS = require("scripts/ModtownMadness/rampagespots")

local cfg, log, D = nil, function() end, {}
local S = nil

local KIND = {
  skittles = { name = "Skittles", hits = "ped", marker = "skittle", colour = "orange", verb = "down", row = "STRIKE!" },
  demolition = { name = "Demolition", hits = "car", marker = "bomb", colour = "red", verb = "wrecked", row = "CRUNCH!" },
}

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function on() return cfg ~= nil and cfg.rampage ~= false and cfg.wantedStars ~= false end  -- (without stars nobody tells of hits)
local function key() return cfg.rampageKeyName or "U" end

local function working()
  return missions.active() or police.active() or taxi.busy() or delivery.busy() or getaway.busy() or D.working()
end

-- best score so far (0: none), paid already?
local function record(spot)
  local n, paid = tostring(career.extra("ramp_" .. spot.id) or ""):match("^(%d+) (%d)$")
  return tonumber(n) or 0, paid == "1"
end
local function keep(spot, best, paid) career.setExtra("ramp_" .. spot.id, string.format("%d %d", best, paid and 1 or 0)) end

-------------------------------------------------------------------------------
-- a run
-------------------------------------------------------------------------------
-- up at once: it answers a key
local function answer(text, secs) D.hud(text, secs or 2.5, "event", "rampage", true) end

local function refused()
  if working() then answer("Finish your job first") return true end
  if D.wanted() > 0 then answer(cfg.carJobRefuseText or "Lose the cops first") return true end
  return false
end

-- the car at the spot's start, or a little before it if something stands there
local function toStart(spot)
  for _, back in ipairs({ 0, 9, 18 }) do
    local p = v(spot.at.x - spot.dir.x * back, spot.at.y, spot.at.z - spot.dir.z * back)
    local g = PHYS:Collide(v(p.x, p.y + 2.5, p.z), v(p.x, p.y - 3, p.z))
    if g and D.clear(p, 5) then
      D.placeCar(v(p.x, g.Point.y + 0.6, p.z), spot.dir)
      return true
    end
  end
  return false
end

-- dmg: a run again begins with the damage the first one did
local function start(spot, again, dmg)
  if again and not toStart(spot) then log("rampage: no room at the start of %s: from here", spot.id) end
  D.makeRoom("rampage")
  local d = Player.Car.CarDamage
  if dmg and d.DamageAmount > dmg then d.DamageAmount = dmg end
  local k = KIND[spot.kind]
  local best, paid = record(spot)
  S.run = { spot = spot, k = k, at = S.t, left = spot.time, hold = cfg.rampageHold or 3, n = 0, dmg = dmg or d.DamageAmount, best = best, paid = paid, done = false, seen = {}, row = {} }
  S.last, S.flying = nil, {}
  S.stats.started = S.stats.started + 1
  hudline.drop("rampage")
  screen.title(k.name, string.format("%d in %d seconds!", spot.goal, spot.time), 2.0, k.colour)
  log("rampage: %s (%s) begins%s: %d in %d s, best %d%s", k.name, spot.id, again and " again" or "", spot.goal, spot.time, best, paid and ", paid before" or "")
end

-- why: nil when the clock ran out
local function over(why)
  local r = S.run
  S.run, S.flying = nil, {}
  if not r then return end
  local new = r.n > r.best
  if new then keep(r.spot, r.n, r.paid); career.save("rampage") end
  S.stats.ended = S.stats.ended + 1
  S.lastOver = { id = r.spot.id, n = r.n, why = why, done = r.done, best = math.max(r.best, r.n) }
  log("rampage: %s over (%s): %d of %d%s", r.spot.id, why or "time", r.n, r.spot.goal, new and ", a new best" or "")
  if why then return end
  -- (the clock runs out with you at speed on the pavement, and wanted.lua takes
  -- a moment to tell whose hit it was)
  S.freeTill = S.t + (cfg.rampageFreeAfter or 2)
  S.last = { spot = r.spot, dmg = r.dmg, till = S.t + (cfg.rampageAgainFor or 15), sayIn = 3.2 }
  local sub = new and "New best!" or "Best: " .. r.best
  if D.wanted() == 0 then sub = sub .. "  " .. key() .. ": again" end
  screen.title(r.n >= r.spot.goal and string.format("%d %s!", r.n, r.k.verb) or string.format("%d of %d", r.n, r.spot.goal), sub, 3.0,
               r.n >= r.spot.goal and "green" or "white")
end

local function score(r)
  r.n = r.n + 1
  S.dirty = true
  -- (three within rampageRow s: a word for it)
  table.insert(r.row, 1, S.t)
  r.row[4] = nil
  if not r.done and r.n >= r.spot.goal then
    r.done = true
    local pay = not r.paid and r.spot.pay or 0
    r.paid = true
    keep(r.spot, math.max(r.best, r.n), true)
    if pay > 0 then career.earn("rampage", pay); S.stats.paid = S.stats.paid + pay else career.save("rampage") end
    log("rampage: %s done with %.1f s left, $%d", r.spot.id, r.left, pay)
    screen.title(pay > 0 and "$" .. pay or "Done it!", "Now go for the record", 1.6, "green")
  elseif r.row[3] and S.t - r.row[3] < (cfg.rampageRow or 2.5) then
    r.row = {}
    screen.title(r.k.row, nil, 0.8, "yellow")
  end
end

-- into the air: the knocked-over person's ragdoll, once the game has given
-- them one (it has 16)
local function fling()
  for n = #S.flying, 1, -1 do
    local f = S.flying[n]
    local ok, ent = pcall(function() return AIMAP:Pedestrian(f.i).Instance:GetEntity() end)
    if ok and ent then
      local good, err = pcall(function()
        local ics = ent:GetICS()
        ics.Velocity = f.vel
        ics.AngVelocity = f.spin
      end)
      if good then S.stats.flung = S.stats.flung + 1 elseif not S.err then S.err = tostring(err); log("rampage: %s", S.err) end
      table.remove(S.flying, n)
    elseif S.t > f.till then table.remove(S.flying, n) end
  end
end

-- wanted.lua: your car hit person / traffic car number i ("ped" / "car"), at
-- `speed` m/s (towards it, for a car)
function R.hit(what, i, p, speed)
  local r = S and S.run
  -- (put back at the start, the car stops dead: a crash into whatever was beside it)
  if not r or r.k.hits ~= what or S.t - r.at < 0.5 then return end
  if what == "car" then
    if speed < (cfg.rampageWreck or 8) then return end
    -- (the same wreck once more, until the game has made another car of it)
    local was = r.seen[i]
    if was and flat(was, p) < 60 then return end
    r.seen[i] = v(p.x, p.y, p.z)
  elseif cfg.rampageFling ~= false then
    local w = Player.Car:GetICS().Velocity
    local up = (cfg.rampageFlingUp or 8) + math.random() * 2
    S.flying[#S.flying + 1] = { i = i, till = S.t + 0.5, vel = v(w.x * 0.8, up, w.z * 0.8), spin = v(math.random() * 8 - 4, 0, math.random() * 8 - 4) }
  end
  score(r)
end

local function blown(e)
  local r = S and S.run
  if not r or r.k.hits ~= "car" or not e.byPlayer or (e.what ~= "traffic" and e.what ~= "cop") then return end
  local id = e.what == "cop" and "cop" .. tostring(e.index) or e.index
  local was = r.seen[id]
  if was and flat(was, e.pos) < 60 then return end
  r.seen[id] = v(e.pos.x, e.pos.y, e.pos.z)
  score(r)
end

-------------------------------------------------------------------------------
-- between runs
-------------------------------------------------------------------------------
local function spotHere()
  -- (the markers themselves are hidden during a job: U says why. Once in one
  -- you're in it to twice as far: its hint is still up when you roll past)
  local p, r = D.playerPos(), cfg.rampageRadius or 7
  for _, s in ipairs(S.spots) do
    if flat(s.at, p) < (s == S.at and 2 * r or r) and math.abs(s.at.y - p.y) < 5 then return s end
  end
end

-- the last one can be run again from here (a garage's and home's U is theirs)
local function again()
  local l = S.last
  return l ~= nil and S.t < l.till and not D.taken(D.playerPos()) and l.spot or nil
end

local function lineFree()
  local s = hudline.state()
  return s ~= nil and #s.queue == 0 and not (s.cur and s.cur.up)
end

local function idle(dt, pressed, driving)
  local l = S.last
  if l and S.t >= l.till then S.last = nil; l = nil end
  -- ("U: Skittles again" up, and U is something else's by now: home, a garage)
  if l and l.said and not again() then l.said = nil; hudline.drop("rampage") end
  local spot = spotHere()
  if pressed then
    local s = spot or again()
    if s then
      if not driving then
        if D.onFoot() then answer("You need a car for this one") end
      elseif not refused() then start(s, spot == nil, spot == nil and l.dmg or nil) end
    end
    return
  end
  if l and l.sayIn and not spot then
    l.sayIn = l.sayIn - dt
    if l.sayIn <= 0 and D.wanted() == 0 and lineFree() then
      l.sayIn = nil
      l.said = again() ~= nil
      if l.said then D.hud(string.format("%s: %s again", key(), KIND[l.spot.kind].name), math.max(2, l.till - S.t - 1), "hint", "rampage") end
    end
  end
  if spot ~= S.at then
    if S.at then hudline.drop("rampage") end
    S.at, S.told = spot, nil
  end
  if spot and not S.told and D.wanted() == 0 and not working() and lineFree() then
    S.told = true
    local k = KIND[spot.kind]
    local best, paid = record(spot)
    local text = not driving and k.name .. ": bring a car"
                 or paid and string.format("%s: %s, best %d", key(), k.name, best)
                 or string.format("%s: %s, $%d", key(), k.name, spot.pay)
    D.hud(text, 5.0, "hint", "rampage")
  end
end

-------------------------------------------------------------------------------
-- module interface
-------------------------------------------------------------------------------
-- after places.lua's and boom.lua's init
function R.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  S = { t = 0, run = nil, last = nil, flying = {}, spots = {}, stats = { started = 0, ended = 0, paid = 0, flung = 0 } }
  if not on() then return end
  for _, e in ipairs(SPOTS[D.city()] or {}) do
    local s = { id = e.id, kind = e.kind, goal = e.goal, time = e.time, pay = e.pay, place = "rampage:" .. e.id,
                at = v(e.at[1], e.at[2], e.at[3]), dir = v(math.sin(math.rad(e.dir)), 0, math.cos(math.rad(e.dir))) }
    S.spots[#S.spots + 1] = s
    local k = KIND[s.kind]
    places.add({ id = s.place, kind = k.marker, pos = s.at, colour = k.colour, radius = cfg.rampageRadius or 7, map = cfg.rampageMapIconIndex or 6,
                 visible = function() return on() and S.run == nil and not working() end })
  end
  boom.listen("rampage", blown)
end

-- every frame. driving: you have the wheel; down: "busted", "wasted" or nil
function R.update(dt, driving, down)
  if not S then return end
  S.t = S.t + dt
  local pressed = career.pressed(cfg.rampageKey, "rampage")  -- (once a frame, wherever you are)
  if not on() then
    if S.run then over("switched off") end
    return
  end
  if down then
    if S.run then over(down) end
    S.last, S.at = nil, nil
    return
  end
  local r = S.run
  if not r then return idle(dt, pressed, driving) end
  if #S.flying > 0 then fling() end
  if pressed and driving and not refused() then
    over("again")
    return start(r.spot, true, r.dmg)
  end
  -- (the clock waits rampageHold s for you to get going)
  if r.hold > 0 and D.carSpeed() < 2 and r.n == 0 then r.hold = r.hold - dt return end
  r.hold = 0
  r.left = r.left - dt
  if r.left <= 0 then over() end
end

function R.busy() return S ~= nil and S.run ~= nil end
function R.here() return S ~= nil and on() and (S.run ~= nil or spotHere() ~= nil or again() ~= nil) end
function R.near(p)
  if S and on() then for _, s in ipairs(S.spots) do if flat(s.at, p) < (cfg.rampageClear or 30) then return true end end end
  return false
end
function R.free(kind) return S ~= nil and (S.run ~= nil or S.t < (S.freeTill or 0)) and cfg.rampageFree ~= false and (kind == "ped_hit" or kind == "traffic_hit") end

-- line 2 (jobs.lua)
function R.lineText()
  local r = S and S.run
  if not r then return nil end
  local left = math.max(0, math.ceil(r.left))
  local t = string.format("%d:%02d  ", left // 60, left % 60)
  if D.onFoot() then return t .. "Get back in a car!" end
  if r.done then return string.format("%s%d %s, best %d", t, r.n, r.k.verb, math.max(r.best, r.n)) end
  return string.format("%s%d of %d %s", t, r.n, r.spot.goal, r.k.verb)
end
function R.takeLineRefresh()
  local r = S and S.run
  local sec = r and math.ceil(r.left) or nil
  if not S or (sec == S.sec and not S.dirty) then return false end
  S.sec, S.dirty = sec, false
  return true
end

-- the game's reset, the level's end
function R.stop(why)
  if not S then return end
  if S.run then over(why) end
  S.last = nil
end

-- tests
function R.state() return S end
function R.record(id) return record({ id = id }) end

return R
