-- Modtown Madness 2 autotest: hidden packages and first-aid kits (pickups
-- branch, pickups.lua). Registered from main.lua.
--
--   pickups to=<mode> [city=london]
--         reach_<a>-<b>  packages a to b: a way on foot found from each to a
--                  road with short probes (footing, walls and props, open
--                  sky, dry), then the last part of it walked with real UP:
--                  the package must be picked up; a shot of each on the way
--         way_<a>-<b>    the same, the whole way from the road run
--         aid_<a>-<b>    the same for the first-aid kits, with 40 health
--         foot     on foot: +$200 once, nothing for the same spot again
--         car      real UP over one in the car, a second one
--         last     19 found already: the last pays $10200, both messages,
--                  the P stats page; nothing again after
--         kit      at full health it stays; hurt it heals, is gone, comes
--                  back; in a car
--         kitcar   the car on a kit, hurt: nothing
--         save     found ones written to the test save, an old save without
--                  them, read back; then the level ended and begun again
--         hint     the hint near one: a few times only
--         bust     no pick-up while busted, after the respawn all works
--         view     shots at 6, 20, 50, 75 m, behind a wall; _night: at night
--         cost     frame time and drawing time with 0 and 12 in view
--         off      control, cfg pickups:false: nothing there, no pay

local F = {}
local T, H, co
local world = require("scripts/ModtownMadness/world")
local persist = require("scripts/ModtownMadness/persist")
local FLAG = "modtown_pickups_flag.txt"

local function v(x, y, z) return Vector3(x, y, z) end
local function api() return H.onfootApi() end
local function P() return api().pickups() end
local function st() return P().state() end
local function to() return os.getenv("MODTOWN_TEST_TO") or "foot" end
local failed = 0
local function check(c, fmt, ...)
  if not c then failed = failed + 1 end
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  return c
end
local function need(c, fmt, ...) if not check(c, fmt, ...) then error("stop", 0) end end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do
    if fn() then return os.clock() - t end
    coroutine.yield()
  end
end
local function shot(n) T.log("SHOT pk_%s", n); wait(0.45) end
local function flat(a, b) local dx, dz = a.x - b.x, a.z - b.z; return math.sqrt(dx * dx + dz * dz) end
local texts = {}
local function said(s) for _, t in ipairs(texts) do if t:find(s, 1, true) then return true end end return false end
local function heading(a, b) return math.atan(b.x - a.x, b.z - a.z) end

-------------------------------------------------------------------------------
-- a way on foot from a spot to a road
-------------------------------------------------------------------------------
local STEP = 1.0
local lastBreath = 0
local function breathe() if os.clock() - lastBreath > 0.03 then coroutine.yield(); lastBreath = os.clock() end end
local function clearRay(a, b)
  if PHYS:Collide(a, b) then return false end
  local ok, h = pcall(function() return PHYS:CollideMask(a, b, 2, 8) end)
  return not (ok and h)
end
local function drop(x, y, z)
  local h = PHYS:Collide(v(x, y + 1.3, z), v(x, y - 1.6, z))
  if h and h.Normal.y > 0.6 then return h.Point.y end
end
-- the nearest way (cells of STEP m, half steps checked) from p to within 4 m of
-- a lane at its height: { points from p out }, or nil and how many cells
local function wayOut(p, reach)
  local cells, q, head = {}, {}, 1
  local N = math.floor((reach or 110) / STEP)
  local function key(i, j) return i * 4096 + j end
  q[1] = { i = 0, j = 0, x = p.x, y = drop(p.x, p.y, p.z) or p.y, z = p.z, d = 0 }
  cells[0] = true
  while head <= #q do
    breathe()
    local e = q[head]; head = head + 1
    if e.d > 3 and api().copsight.roadDistance(v(e.x, e.y, e.z)) < 4 and world.openAbove(v(e.x, e.y, e.z), 40) then
      local lane = nil
      -- (a road under or over us is no road: a lane point at our height)
      for i = 0, AIMAP.NumPaths - 1 do
        local a = AIMAP:Path(i)
        for s = 0, (a and a.NumVerts or 0) - 2 do
          local c, d = a:GetCenterVertex(s), a:GetCenterVertex(s + 1)
          local lx, lz = d.x - c.x, d.z - c.z
          local f = math.max(0, math.min(1, ((e.x - c.x) * lx + (e.z - c.z) * lz) / math.max(0.01, lx * lx + lz * lz)))
          local y = c.y + (d.y - c.y) * f
          if (c.x + lx * f - e.x) ^ 2 + (c.z + lz * f - e.z) ^ 2 < 400 and math.abs(y - e.y) < 2.5 then lane = i; break end
        end
        if lane then break end
      end
      if lane then
        local way = {}
        while e do way[#way + 1] = e; e = e.from end
        local out = {}
        for k = #way, 1, -1 do out[#out + 1] = way[k] end
        return out, #q
      end
    end
    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
      local i, j = e.i + d[1], e.j + d[2]
      if math.abs(i) <= N and math.abs(j) <= N and not cells[key(i, j)] then
        local x, z = p.x + i * STEP, p.z + j * STEP
        local mx, mz = (x + e.x) / 2, (z + e.z) / 2
        local my = drop(mx, e.y, mz)
        local y = my and math.abs(my - e.y) < 0.45 and drop(x, my, z)
        if y and math.abs(y - my) < 0.45 and clearRay(v(e.x, e.y + 0.9, e.z), v(x, y + 0.9, z))
           -- (and lower: a balustrade's end stopped the ped where 0.9 m was clear)
           and clearRay(v(e.x, e.y + 0.5, e.z), v(x, y + 0.5, z))
           and clearRay(v(x, y + 0.5, z), v(x + d[2] * 0.5, y + 0.5, z + d[1] * 0.5))
           and clearRay(v(x, y + 0.5, z), v(x - d[2] * 0.5, y + 0.5, z - d[1] * 0.5))
           -- (room for the body beside the way: along a corner it stuck)
           and clearRay(v(x, y + 0.9, z), v(x + d[2] * 0.5, y + 0.9, z + d[1] * 0.5))
           and clearRay(v(x, y + 0.9, z), v(x - d[2] * 0.5, y + 0.9, z - d[1] * 0.5))
           and clearRay(v(x, y + 0.9, z), v(x + d[1] * 0.5, y + 0.9, z + d[2] * 0.5)) then
          cells[key(i, j)] = true
          q[#q + 1] = { i = i, j = j, x = x, y = y, z = z, d = e.d + STEP, from = e }
        end
      end
    end
  end
  return nil, #q
end

-- the ped `n` cells up the way, then run down it with real UP + SPACE (the heading
-- set each frame): true when `done()`
local function walkIn(way, n, name, done)
  local k = math.min(#way, n)
  local e = way[k]
  api().placePed(v(e.x, e.y, e.z), heading(e, way[math.max(1, k - 3)]))
  wait(0.7)
  T.log("KEYS down UP"); T.log("KEYS down SPACE")
  local shotAt, moved, last = nil, 0, api().getPosition()
  local got = untilTrue(6 + n * 0.8, function()
    local me = api().getPosition()
    moved, last = moved + flat(me, last), me
    while k > 1 and flat(way[k], me) < 0.7 do k = k - 1 end
    api().setHeading(heading(me, way[k]))
    if name and not shotAt and k <= 7 then shotAt = true; T.log("SHOT pk_%s", name) end
    return done()
  end)
  T.log("KEYS up UP"); T.log("KEYS up SPACE")
  local me = api().getPosition()
  T.log("%s: walked %.0f m, %.1f m from it, at %.1f, %.1f, %.1f", tostring(name), moved, flat(me, way[1]), me.x, me.y, me.z)
  if not got and name then
    for j = math.min(#way, k + 3), math.max(1, k - 4), -1 do
      T.log("  way[%d]%s %.1f, %.2f, %.1f", j, j == k and " (next)" or "", way[j].x, way[j].y, way[j].z)
    end
    shot(name .. "_stuck")
  end
  return got
end

-- ("nothing there" only counts when the ped got there)
local function onSpot(got) check(got, "the ped is on the spot") end

local function onFootNow()
  if api().isOnFoot() then return end
  T.log("KEYS tap E")
  need(untilTrue(8, function() return api().isOnFoot() and not api().entryCam().busy() end), "on foot")
  wait(0.5)
end

local function spotCheck(name, s)
  local p = v(s[1], s[2], s[3])
  local g = world.groundAt(p)
  local room = api().copsight.roadDistance(p)
  local a = {}
  for k = 0, 3 do a[#a + 1] = v(math.sin(k * math.pi / 2), 0, math.cos(k * math.pi / 2)) end
  local wet = world.wetSpot(p, a)
  local tight = 9
  for k = 0, 7 do
    local r = v(math.sin(k * math.pi / 4), 0, math.cos(k * math.pi / 4))
    for d = 0.3, 1.2, 0.3 do if d < tight and not clearRay(p + v(0, 0.8, 0), p + v(0, 0.8, 0) + r * d) then tight = d end end
  end
  return check(g and math.abs(g - p.y) < 0.15 and world.openAbove(p, 40) and not wet and tight > 0.6,
        "%s at %.1f, %.1f, %.1f: ground %.2f, open above %s, wet %s, nearest wall %s, %.0f m from a lane", name, p.x, p.y, p.z, g or -999,
        tostring(world.openAbove(p, 40)), tostring(wet), tight < 9 and string.format("%.1f m", tight) or "over 1.2 m", room)
end

local MODE = {}

local function reach(kind, list, a, b, full)
  onFootNow()
  -- (all of them near the ped at first: the city round it is loaded as it goes)
  for i = a, math.min(b, #list) do
    local s = list[i]
    local name = string.format("%s%02d", kind, i)
    api().placePed(v(s[1], s[2], s[3]) + v(3, 0, 0), 0)  -- (its room; moved up the way below)
    local before = persist.cash()
    if kind == "aid" then api().setHealth(40) end
    spotCheck(name, s)
    local way, cells = wayOut(v(s[1], s[2], s[3]))
    if check(way ~= nil, "%s '%s': %s", name, tostring(s[4]), way and string.format("%d m on foot from a road", #way) or string.format("no way out (%d cells)", cells)) then
      -- (picked up already by being put next to it? it has to be the walk)
      T.log("way out ends at %.1f, %.1f, %.1f", way[#way].x, way[#way].y, way[#way].z)
      if kind == "package" then persist.setExtra("packages_" .. st().city, "0") else
        api().setHealth(40)
        for _, e in ipairs(st().all) do if e.kind == "aid" then e.back = 0 end end
      end
      before = persist.cash()
      local got = walkIn(way, full and #way or 14, name, function()
        -- (and at the spot: run over on the way, one wakes up healthy at a hospital)
        if flat(api().getPosition(), v(s[1], s[2], s[3])) > 3 then return false end
        if kind == "aid" then return api().getHealth() > 40 end
        return persist.cash() > before
      end)
      check(got, "%s picked up walking there%s", name, got and string.format(" (%.1f s)", got) or "")
    end
  end
end
function MODE.reach(a, b) reach("package", P().spots(st().city).packages, a, b) end
function MODE.way(a, b) reach("package", P().spots(st().city).packages, a, b, true) end
function MODE.aid(a, b) reach("aid", P().spots(st().city).firstaid, a, b) end

-- the package `i`, and a way to it
local function package(i) local s = P().spots(st().city).packages[i]; return v(s[1], s[2], s[3]) end

function MODE.foot()
  onFootNow()
  local p = package(1)
  local way = wayOut(p)
  need(way, "a way to package 1")
  local cash = persist.cash()
  need(walkIn(way, 14, "foot", function() return persist.cash() > cash end), "picked up")
  shot("foot_got")
  check(persist.cash() == cash + 200 and P().found(st().city) == 1, "cash +%d, found %d", persist.cash() - cash, (P().found(st().city)))
  check(said("Package 1 of 20: $200"), "the message: %s", table.concat(texts, " | "))
  wait(2)
  local e = way[math.min(#way, 10)]
  api().placePed(v(e.x, e.y, e.z), heading(e, p)); wait(0.5)
  onSpot(walkIn(way, 10, "foot_again", function() return flat(api().getPosition(), p) < 0.5 end))
  wait(1); shot("foot_none")
  check(persist.cash() == cash + 200 and P().found(st().city) == 1, "the same spot again: nothing (cash +%d)", persist.cash() - cash)
end

-- a level, clear run-up of `d` m to some spot of `list`
local function runUp(list, d)
  for i, s in ipairs(list) do
    local p = v(s[1], s[2], s[3])
    for k = 0, 15 do
      local a = k * math.pi / 8
      local r = v(math.sin(a), 0, math.cos(a))
      local q, good, y = p + r * d, true, p.y
      for m = 2, d + 6, 2 do
        local x, z = p.x + r.x * m, p.z + r.z * m
        local g = PHYS:Collide(v(x, y + 1.0, z), v(x, y - 1.0, z))
        if not g or math.abs(g.Point.y - y) > 0.5 then good = false; break end
        y = g.Point.y
        if m == d then q = v(x, y, z) end
      end
      for _, side in ipairs({ -1.3, 0, 1.3 }) do
        if good then
          local o = v(-r.z * side, 0.7, r.x * side)
          local prev = p + o
          for m = 1, math.ceil((d + 6) / 8) do
            local f = math.min(1, m * 8 / (d + 6))
            local nx = v(p.x + r.x * (d + 6) * f, p.y + (y - p.y) * f, p.z + r.z * (d + 6) * f) + o
            if not clearRay(prev, nx) then good = false; break end
            prev = nx
          end
        end
      end
      breathe()
      if good then return i, p, q, v(-r.x, 0, -r.z) end
    end
  end
end

local function driveOver(p, q, dir, name, done)
  H.CJ.placeCar(q, dir)
  wait(1.2)
  T.log("SHOT pk_%s", name)
  T.log("KEYS down UP")
  local got = untilTrue(8, done)
  local speed = T.carSpeed()
  T.log("KEYS up UP"); T.log("KEYS down SPACE")
  wait(0.3); T.log("SHOT pk_%s_got", name); wait(1.2)
  T.log("KEYS up SPACE")
  T.log("%s: %.1f m/s, car %.1f m from it", name, speed, flat(T.carPos(), p))
  return got
end

function MODE.car()
  -- (the one on a lawn: the probes miss some models, like Marble Arch)
  local lawn
  for i, s in ipairs(P().spots(st().city).packages) do if s[4]:find("lawn") then lawn = { s }; T.log("the car's package: #%d", i) end end
  local i, p, q, dir = runUp(lawn, 25)
  need(i, "a run-up for the car")
  local cash = persist.cash()
  check(driveOver(p, q, dir, "car", function() return persist.cash() > cash end), "picked up in the car")
  check(persist.cash() == cash + 200 and said("Package 1 of 20: $200"), "cash +%d, '%s'", persist.cash() - cash, table.concat(texts, " | "))
  check(not driveOver(p, q, dir, "car2", function() return persist.cash() > cash + 200 end), "over the spot again: nothing")
end

function MODE.last()
  onFootNow()
  local city = st().city
  persist.setExtra("packages_" .. city, "ffffe")
  check(P().found(city) == 19, "19 found")
  local cash, way = persist.cash(), wayOut(package(1))
  need(way and walkIn(way, 12, "last", function() return persist.cash() > cash end), "the last one picked up")
  check(persist.cash() == cash + 10200, "cash +%d", persist.cash() - cash)
  wait(0.5); shot("last_1")
  need(untilTrue(4, function() return said("All 20 packages! $10000") end), "both messages: %s", table.concat(texts, " | "))
  wait(0.3); shot("last_2")
  check(said("Package 20 of 20: $200"), "the package's own message")
  local e = way[8]
  api().placePed(v(e.x, e.y, e.z), heading(e, way[1])); wait(0.5)
  onSpot(walkIn(way, 8, nil, function() return flat(api().getPosition(), way[1]) < 0.5 end)); wait(0.5)
  check(persist.cash() == cash + 10200, "again: nothing (cash +%d)", persist.cash() - cash)
  texts = {}
  wait(4)
  T.log("KEYS tap P")
  need(untilTrue(20, function() return said("Packages SF") end), "P shows them: %s", table.concat(texts, " | "))
  wait(0.3); shot("last_stats")
end

function MODE.kit()
  onFootNow()
  H.modCfg.firstAidBack = 9
  local s = P().spots(st().city).firstaid[1]
  local p = v(s[1], s[2], s[3])
  local way = wayOut(p)
  need(way, "a way to kit 1")
  walkIn(way, 10, "kit", function() return flat(api().getPosition(), p) < 0.6 end)
  wait(0.5); shot("kit_full")
  local e = st().all[21]
  check(e.kind == "aid" and e.back == 0 and said("Health is full already"), "at full health it stays: %s", table.concat(texts, " | "))
  api().setHealth(30.4)
  walkIn(way, 10, nil, function() return api().getHealth() > 31 end)
  check(math.abs(api().getHealth() - 80.4) < 0.01 and said("First aid: health 80"), "health %.1f: %s", api().getHealth(), table.concat(texts, " | "))
  shot("kit_used")
  api().setHealth(30)
  wait(4)
  check(api().getHealth() == 30, "used: standing there does nothing (%.0f)", api().getHealth())
  check(untilTrue(8, function() return api().getHealth() > 30 end), "back after %d s: health %.0f", H.modCfg.firstAidBack, api().getHealth())
  api().setHealth(90); untilTrue(12, function() return api().getHealth() > 90 end)
  check(api().getHealth() == 100, "never over full: %.0f", api().getHealth())
end

function MODE.kitcar()
  local s = P().spots(st().city).firstaid[4]  -- (level ground)
  api().setHealth(40)
  H.CJ.placeCar(v(s[1], s[2], s[3]), v(0, 0, 1)); wait(2)
  shot("kitcar")
  check(not api().isOnFoot() and flat(T.carPos(), v(s[1], s[2], s[3])) < 1.5 and api().getHealth() == 40,
        "in the car on kit 4 (%.1f m): health %.0f", flat(T.carPos(), v(s[1], s[2], s[3])), api().getHealth())
end

function MODE.save()
  local f = "modtown_save_pickups_test.txt"
  -- (the level begun again, a new Lua state: what the first part left)
  local flag = io.open(FLAG, "r")
  if flag then
    flag:close(); os.remove(FLAG)
    persist.useFile(f)
    local a, b = P().found("sf"), P().found("london")
    check(a + b == 9 and P().found(st().city) == 1 and persist.cash() == 700, "level begun again: %s: sf %d, london %d, cash %d",
          tostring(persist.stats().lastLoad), a, b, persist.cash())
    onFootNow()
    local way = wayOut(package(2))
    onSpot(walkIn(way, 12, "save_again", function() return flat(api().getPosition(), way[1]) < 0.5 end))
    wait(1)
    check(persist.cash() == 700, "the found one isn't there any more: cash %d", persist.cash())
    return
  end
  local city = st().city
  local function text() local h = io.open(f, "rb"); if not h then return "" end; local s = h:read("a"); h:close(); return s end
  local h = io.open(f, "wb"); h:write("version=1\ncash=500\nearned=700\nsome_later_key=x y\n"); h:close()
  local d = persist.useFile(f)
  check(d.cash == 500 and P().found(city) == 0, "an older save: cash %d, %d packages", d.cash, (P().found(city)))
  onFootNow()
  local way = wayOut(package(2))
  need(way and walkIn(way, 12, "save", function() return persist.cash() > 500 end), "package 2 picked up")
  check(text():find("packages_" .. city .. "=2\n", 1, true) and text():find("cash=700", 1, true) and text():find("some_later_key=x y", 1, true) ~= nil,
        "in the file at once: %s", (text():gsub("\n", " ")))
  persist.setExtra("packages_" .. (city == "sf" and "london" or "sf"), "ff")
  persist.save()
  persist.useFile(f)
  local a, b = P().found("sf"), P().found("london")
  check(a + b == 9 and P().found(city) == 1 and persist.cash() == 700, "read again: sf %d, london %d, cash %d", a, b, persist.cash())
  wait(1); shot("save_gone")
  local g = io.open(FLAG, "w"); g:write("ended"); g:close()
  T.log("ending the level (Game:BeDone)")
  Game:BeDone()
  wait(60)
end

function MODE.hint()
  onFootNow()
  H.modCfg.packageHintEvery = 2
  local n = 0
  for i = 1, 5 do
    local p = package(i)
    texts = {}
    api().placePed(p + v(3.5, 0.2, 0), 0)
    local up = untilTrue(8, function() return said("A package is hidden near here") end)
    if up then n = n + 1; if n == 1 then wait(0.4); shot("hint") end end
    T.log("package %d: hint %s", i, tostring(up))
  end
  check(n == 3 and persist.extra("package_hints") == "3", "%d hints for 5 packages, %s kept", n, tostring(persist.extra("package_hints")))
end

function MODE.bust()
  onFootNow()
  local cash, p = persist.cash(), package(1)
  local way = wayOut(p)
  local e = way[6]
  api().placePed(v(e.x, e.y, e.z), 0); wait(0.5)
  api().forceRespawn("busted"); wait(0.3)
  api().placePed(p, 0); wait(1)
  check(persist.cash() == cash and api().respawnPending() == "busted", "busted on top of it: nothing yet")
  need(untilTrue(12, function() return not api().respawnPending() end), "back"); wait(2)
  check(persist.cash() == cash, "still nothing"); shot("bust")
  need(walkIn(way, 8, "bust2", function() return persist.cash() > cash end), "afterwards it can be picked up")
  api().forceRespawn("wasted"); wait(8)
  shot("wasted")
  local near = 0
  for _, q in ipairs(st().all) do if q.kind == "aid" and q.d and q.d < 30 then near = near + 1 end end
  check(near > 0, "a first-aid kit within 30 m of the hospital")
end

-- twelve of them in front of the camera (made up, not in the career)
local function row(n, dist)
  local me, h = api().getPosition(), api().getHeading()
  local f = v(math.sin(h), 0, math.cos(h))
  local all = {}
  for i = 1, n do
    local d, side = dist + math.floor((i - 1) / 4) * 4, ((i - 1) % 4 - 1.5) * 1.8
    local x, z = me.x + f.x * d + f.z * side, me.z + f.z * d - f.x * side
    all[i] = { kind = i % 2 == 1 and "package" or "aid", i = i, x = x, y = world.groundAt(v(x, me.y, z)) or me.y, z = z, back = 0 }
  end
  st().all, st().lookIn = all, 0
end

function MODE.view()
  onFootNow()
  -- (on a lawn: no traffic in the way)
  for _, s in ipairs(P().spots(st().city).packages) do
    if s[4]:find("lawn") then api().placePed(v(s[1], s[2], s[3]), 0) end
  end
  wait(1)
  local me = api().getPosition()
  local best, far = 0, 0
  for k = 0, 23 do
    local a = k * math.pi / 12
    local _, at = api().copsight.lineClear(me + v(0, 1.2, 0), me + v(math.sin(a) * 90, 1.2, math.cos(a) * 90))
    if (at or 90) > far then best, far = a, at or 90 end
  end
  api().setHeading(best); wait(1.5)
  for _, d in ipairs({ 5, 20, 50, 74 }) do
    if d < far then row(2, d); wait(0.4); shot("view" .. d) end
  end
  -- one behind the nearest wall, one in front of it
  local w, wd = 0, 99
  for k = 0, 23 do
    local a = k * math.pi / 12
    local _, at = api().copsight.lineClear(me + v(0, 1.2, 0), me + v(math.sin(a) * 60, 1.2, math.cos(a) * 60))
    if at and at > 5 and at < wd then w, wd = a, at end
  end
  api().setHeading(w); wait(1)
  local f = v(math.sin(w), 0, math.cos(w))
  st().all = { { kind = "package", i = 1, x = me.x + f.x * (wd + 3), y = me.y, z = me.z + f.z * (wd + 3) } }
  wait(0.5)
  T.log("behind the wall: %d near, wall %.1f m off", #st().near, wd); shot("view_wall")
  st().all[2] = { kind = "package", i = 2, x = me.x + f.x * (wd - 1.5), y = me.y, z = me.z + f.z * (wd - 1.5) }
  wait(0.5); shot("view_wall2")
end

function MODE.cost()
  onFootNow()
  for _, n in ipairs({ 0, 12, 0, 12 }) do
    row(n, 6); wait(1)
    if n == 12 then shot("cost") end
    local spent, draws, frames, t0, worst = 0, 0, 0, os.clock(), 0
    P().timing = function(s) spent, draws = spent + s, draws + 1 end
    local last = t0
    while os.clock() - t0 < 6 do
      coroutine.yield()
      local now = os.clock()
      frames, worst, last = frames + 1, math.max(worst, now - last), now
    end
    P().timing = nil
    T.log("COST %d in view: %.2f ms a frame (worst %.1f), drawing %.3f ms a frame (%d draws, %d frames), near %d", n,
          (os.clock() - t0) * 1000 / frames, worst * 1000, spent * 1000 / frames, draws, frames, #st().near)
  end
end

function MODE.off()
  need(st() == nil, "control: no state with pickups off")
  onFootNow()
  local s = P().spots(string.lower(tostring(MMSTATE.CityName))).packages[1]
  local p, cash = v(s[1], s[2], s[3]), persist.cash()
  local way = wayOut(p)
  onSpot(walkIn(way, 12, "off", function() return flat(api().getPosition(), p) < 0.5 end))
  wait(1); shot("off2")
  check(persist.cash() == cash and persist.extra("packages_sf") == nil, "walked over package 1's spot: nothing")
  local pages = table.concat(persist.statsPages(), " | ")
  check(not pages:find("Packages"), "no stats page: %s", pages)
end

F.wayOut, F.walkIn = wayOut, walkIn  -- (missions2.lua)

function F.register(scenarios, t, h)
  T, H = t, h
  local steps = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways, c.missions = false, false, false, false, false, false
        H.placeOnOpenRoad(T)
        api().watchHud(function(text) texts[#texts + 1] = text end)
        local name, a, b = to():match("^(%a+)_(%d+)%-(%d+)")
        name = name or to():match("^%a+")
        co = coroutine.create(function() wait(2.0); MODE[name](tonumber(a), tonumber(b)) end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local good, err = coroutine.resume(co)
        if coroutine.status(co) == "dead" then
          co = nil
          T.log("KEYS release")
          if not good and err ~= "stop" then T.log("RESULT FAIL pickups: %s", tostring(err)) end
          T.log("RESULT pickups %s: %d failed, draw error %s, time of day %s", to(), failed, tostring(P().lastError), tostring(MMSTATE.TimeOfDay))
          T.quit()
        end
      end },
  }
  -- (the runs skip the menu: it's here that the level's time of day is set)
  steps.menuLoaded = function()
    if to():find("night") then MMSTATE.TimeOfDay = 3 end
  end
  steps.menuTick = function(_, frame)
    if frame % 30 == 0 then T.log("pickups: menu, frame %d", frame) end
  end
  scenarios.pickups = steps
end

return F
