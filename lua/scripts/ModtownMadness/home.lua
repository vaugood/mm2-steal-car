-- Modtown Madness 2: home (gta-home branch). One a city, free, at a kerb by
-- a house (cfg.homeSpots), marked by places.lua.
--
--   * On foot, or stopped in a car, with no stars: health back to full.
--     While wanted: "Not with cops on your tail".
--   * Your car: the one you bought at a garage (or resprayed), or the one
--     you stop in at home and keep with U. One a city, its model and paint
--     in the career file (car_sf = "vpbug:3"). It stands at the kerb outside
--     home when Cruise starts, and it is the car a bust or a hospital gives
--     back. Damage isn't kept.
--   * You: the first pedestrian you are is kept in the career file
--     (you = "pedmodel_man:12"). At home on foot N changes the clothes, U the
--     person. cfg.newPedEachExit true: a random one at each exit, as before.
--
-- N and U are the garage shop's keys too (shop.lua): homes are over 60 m
-- from the garages, and the shop says nothing about them at home.

local H = {}

local persist = require("scripts/ModtownMadness/persist")
local hudline = require("scripts/ModtownMadness/hudline")
local places = require("scripts/ModtownMadness/places")

local cfg, log, D = nil, function() end, {}
local S = nil
local ID = "home"

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function lower(s) return string.lower(tostring(s or "")) end
local function carsOn() return cfg.home ~= false and cfg.homeKeepCar ~= false end

-- chatter: only on a free line, never in the queue
local function lineFree()
  local s = hudline.state()
  return s ~= nil and #s.queue == 0 and not (s.cur and s.cur.up)
end
local function chat(text, secs)
  if not lineFree() then return false end
  D.hud(text, secs or 3.0, "hint", "home")
  return true
end
local function say(text, secs) D.hud(text, secs or 2.5, "event", "home") end

-- "model:number" -> model, number (nil: not that)
local function pair(text)
  local m, n = tostring(text or ""):match("^([%w_]+):(%d+)$")
  if m then return m, tonumber(n) end
end

-------------------------------------------------------------------------------
-- you
-------------------------------------------------------------------------------
local YOU = "you"  -- (the same person in both cities: they have the same two models)

-- who you are: pedestrian model and outfit, or nil (nobody yet: the first
-- one you are is kept). A name this city doesn't have isn't used.
function H.look()
  local m, n = pair(persist.extra(YOU))
  if not m then return nil end
  for _, name in ipairs(H.people()) do if lower(name) == lower(m) then return name, n end end
  return nil
end

-- this city's pedestrian models, each once
function H.people()
  if S and S.people then return S.people end
  local list, had = {}, {}
  local city = AIMAP.CityData
  for i = 0, city.NumPedTypes - 1 do
    local name = city:GetGoodWeatherPedName(i)
    if name and not had[lower(name)] then had[lower(name)] = true; list[#list + 1] = name end
  end
  if S then S.people = list end
  return list
end

function H.keepLook(name, outfit)
  local text = string.format("%s:%d", name, outfit or 0)
  if persist.extra(YOU) == text then return end
  local first = persist.extra(YOU) == nil
  persist.setExtra(YOU, text)
  log("home: you are '%s'%s", text, first and " (from now on)" or "")
  persist.save("your look")
  if S and first then S.metIn = 1.5 end
end

local function change(person)
  local name, outfit, count = D.ped()
  if not name then return end
  S.worn[lower(name)] = outfit
  if person then
    local list = H.people()
    local i = 1
    for k, n in ipairs(list) do if lower(n) == lower(name) then i = k end end
    local to = list[i % #list + 1]
    D.wear(to, S.worn[lower(to)])  -- (as you left them, all the way round: play-test 31)
  else
    count = count or 1
    D.wear(name, count > 1 and ((outfit or 0) + 1) % count or 0)
  end
  S.changes = S.changes + 1
end

-------------------------------------------------------------------------------
-- your car
-------------------------------------------------------------------------------
local function carKey() return "car_" .. D.city() end

-- the car kept in this city, if it can be driven: model, paint
function H.kept()
  if not cfg or not carsOn() then return nil end
  local m, n = pair(persist.extra(carKey()))
  if not m then return nil end
  if not D.canDrive(m) then
    if S and not S.refusedLogged then S.refusedLogged = true; log("home: the kept '%s' can't be driven here: left out", m) end
    return nil
  end
  return m, n
end

-- the one standing outside (main.lua's parked-car entry), nil once it's gone from there
local function standing()
  local e = S and S.car
  if not e then return nil end
  if e.home then for _, p in ipairs(D.parked()) do if p == e then return e end end end
  S.car = nil
end
function H.parkedCar() return standing() end

local function takeAway(why)
  local e = standing()
  if not e then return end
  log("home: the '%s' outside is put away (%s)", e.basename, why)
  e.home, e.keep = nil, nil
  D.removeParked(e)
  S.car = nil
end

local function keep(model, paint, why)
  local old = persist.extra(carKey())
  local text = string.format("%s:%d", model, math.max(0, math.floor(paint or 0)))
  S.want = false  -- (it's with you, not outside: outside at the next start)
  if text ~= old then
    -- (one slot: the old one goes)
    takeAway("another one is kept")
    persist.setExtra(carKey(), text)
    persist.save("your car")
    log("home: your car in %s is '%s' now (%s; it was %s)", D.city(), text, why, tostring(old))
  end
  D.setCar(model, paint)
end

-- from the shop's buyCar and respray (main.lua)
function H.bought(model, paint)
  if S and carsOn() then keep(model, paint, "bought") end
end
function H.repainted(model, paint)
  if S and carsOn() and lower(H.kept()) == lower(model) then keep(model, paint, "resprayed") end
end

-- a clear place at the kerb outside: the car's matrix, facing as the traffic does
local function carSpot()
  local p, d, u = S.spot.kerb, S.spot.fwd, S.spot.walk - S.spot.kerb
  local right = u.x * -d.z + u.z * d.x > 0
  if right == (D.driverSide() > 0) then d = v(-d.x, 0, -d.z) end
  for _, a in ipairs(cfg.homeCarAhead or { 8, -8 }) do
    local q = v(p.x + d.x * a, p.y, p.z + d.z * a)
    local g = PHYS:Collide(q + v(0, 2, 0), q - v(0, 3, 0))
    if g and math.abs(g.Point.y - p.y) < 1.5 and D.clear(v(q.x, g.Point.y, q.z)) then
      return Matrix34(-d.z, 0, d.x, 0, 1, 0, -d.x, 0, -d.z, q.x, g.Point.y + 0.3, q.z), a
    end
  end
end

-- at the level's start your car is put outside (not in front of your eyes later)
local function putOut(dt, here)
  S.wantIn = S.wantIn - dt
  if S.wantIn > 0 then return end
  S.wantIn = 1.0
  if S.t > 3 and flat(here, S.spot.kerb) < 60 then return end
  local model, paint = H.kept()
  if not model then S.want = false; return end
  local m, a = carSpot()
  if not m then return end
  local ok, e = pcall(D.parkCar, model, paint, m)
  S.want = false
  if not ok or not e then log("home: couldn't park the '%s': %s", model, tostring(e)); return end
  e.keep, e.home = true, true  -- (never put away to make room; main.lua clears both on its next use)
  S.car = e
  log("home: your '%s' (paint %d) stands outside, %+d m along the kerb, %.0f m from you", model, paint, a, flat(here, S.spot.kerb))
end

local function keepThis()
  local model, paint = D.carModel(), D.carPaint()
  if D.working() then return say("Not in the middle of a job") end
  local m, n = H.kept()
  if m and lower(m) == lower(model) and n == paint then return say("It's yours already") end
  if not D.canDrive(model) then S.refused = S.refused + 1; return say("That one won't start again") end
  keep(model, paint, "kept at home")
  S.keeps = S.keeps + 1
  local label = D.label(model)
  local text = label and ("Yours now: " .. label) or "This one is yours now"
  say(#text <= 30 and text or "This one is yours now", 3.0)
end

-------------------------------------------------------------------------------
-- every frame
-------------------------------------------------------------------------------
local WANTED = "Not with cops on your tail"

local function atHome(here)
  if not places.inside(ID) then return false end
  return D.onFoot() or D.carSpeed() < (cfg.homeStopSpeed or 1.0)
end

local function heal()
  local before = D.health()
  D.heal(cfg.maxHealth)
  S.heals = S.heals + 1
  log("home: in, health %.0f -> %.0f", before, D.health())
  if D.health() - before >= 1 then say("Home. Good as new", 2.5)
  else chat("Home sweet home", 2.0) end
end

-- what you can do here, once a visit, when nothing else is up
local function hint()
  -- (line 1 first: the rest looks for the cars' files, not something for every frame)
  if D.working() or not lineFree() then return end
  local text
  if D.onFoot() then
    if not cfg.newPedEachExit then text = "N: clothes  U: someone else" end
  elseif carsOn() then
    local m, n = H.kept()
    local model = D.carModel()
    if not (m and lower(m) == lower(model) and n == D.carPaint()) and D.changedCar() and D.canDrive(model) then text = "U: keep this car" end
  end
  if text and not chat(text, 4.0) then return end
  S.hinted = D.onFoot() and "foot" or "car"
end

function H.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  S = { t = 0, visit = nil, heals = 0, changes = 0, worn = {}, keeps = 0, refused = 0, want = false, wantIn = 0.2 }
  local h = cfg.home ~= false and (cfg.homeSpots or {})[D.city()] or nil
  if h then
    local p = v(h[1], h[2], h[3])
    local spot = D.kerbSpot(p)
    if spot then
      local g = PHYS:Collide(spot.walk + v(0, 2, 0), spot.walk - v(0, 4, 0))
      S.spot, S.name = spot, h[4]
      S.pos = v(spot.walk.x, g and g.Point.y or spot.walk.y, spot.walk.z)
      places.add({ id = ID, kind = "home", pos = S.pos, colour = cfg.homeColour or "purple", radius = cfg.homeRadius or 8,
                   map = cfg.homeMapIconIndex or 7 })
      log("home: %s at %.1f, %.1f, %.1f (%.1f m from the config's point)", tostring(S.name), S.pos.x, S.pos.y, S.pos.z, flat(S.pos, p))
    else log("home: no kerb at %.0f, %.0f", p.x, p.z) end
  end
  local model, paint = H.kept()
  if model then D.setCar(model, paint) end  -- (the car a bust gives back)
  S.want = model ~= nil and S.spot ~= nil
end

function H.update(dt)
  if not S then return end
  S.t = S.t + dt
  -- (each key once a frame, wherever you are: persist.pressed)
  local keyLook = persist.pressed(cfg.homeLookKey, "home")
  local keyCar = persist.pressed(cfg.homeKey, "home")
  if S.metIn then
    S.metIn = S.metIn - dt
    if S.metIn <= 0 and D.wanted() == 0 then
      S.metIn = nil
      if cfg.home ~= false then chat("This is you. New look at home", 3.0) end
    end
  end
  if cfg.home == false or not S.spot then return end
  local here = D.playerPos()
  if not here then return end
  -- back from a bust in your own car: it isn't outside home as well
  if D.respawning() then S.respawned, S.visit = true, nil; return end
  if S.respawned then
    S.respawned = nil
    local m = H.kept()
    if m and lower(m) == lower(D.carModel()) then takeAway("it's with you again") end
    S.want = false
  end
  if S.want then putOut(dt, here) end
  -- once ever, on a quiet moment: where home is
  if not S.told and S.t > (cfg.homeHintDelay or 25) then
    if persist.extra("home_hint") then S.told = true
    elseif D.wanted() == 0 and not D.working() and chat("Home: purple arrow on the map", 4.0) then
      S.told = true
      persist.setExtra("home_hint", "1")
    end
  end
  if D.busy() then return end
  if not atHome(here) then
    if S.visit and not places.inside(ID) then S.visit, S.hinted = nil, nil; hudline.drop("home") end
    return
  end
  local wanted = D.wanted() > 0
  if wanted then
    if S.visit ~= "wanted" or keyLook or keyCar then say(WANTED) end
    S.visit = "wanted"
    return
  end
  if S.visit ~= "home" then
    hudline.drop("home")
    S.visit, S.hinted, S.hintIn = "home", nil, 1.0
    heal()
  end
  S.hintIn = S.hintIn - dt
  if D.onFoot() then
    if (keyLook or keyCar) and not cfg.newPedEachExit then
      change(keyCar)
      S.hinted = "foot"
      D.hud(keyCar and "Hello, stranger" or "Suits you", 1.5, "info", "home", true)
    end
  elseif keyCar and carsOn() then
    keepThis()
    S.hinted = "car"
  end
  if S.hintIn <= 0 and S.hinted ~= (D.onFoot() and "foot" or "car") then hint() end
end

-- are you at home (on foot or in a car, moving or not)? Where is it?
function H.here() return cfg ~= nil and cfg.home ~= false and places.inside(ID) end
function H.pos() return S and S.pos or nil end

-- tests
function H.state() return S end
function H.spotAt(p) return D.kerbSpot(p) end

return H
