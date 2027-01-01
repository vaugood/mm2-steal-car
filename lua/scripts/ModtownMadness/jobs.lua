-- Modtown Madness 2: car-theft orders (car-jobs branch).
--
-- A garage in each city posts an order for a car type that drives in the
-- city's traffic ("Order: bring a taxi"). Steal one (the carjack / get-in
-- flow), drive it to the garage and stop inside its zone: it's delivered.
-- You get out at the garage (the car stays parked in the bay and is put
-- away once you've gone off in another car), the payout (less the car's
-- damage) goes on a running total kept for the whole game session (also
-- across level loads: main.lua's serialize / deserialize), and after a few
-- seconds the next order is posted. While you're wanted the garage won't
-- take it ("Lose the cops first").
--
-- On screen, with what the game and hook offer (docs/lua-api-notes.md,
-- "Car jobs"):
--   * the game's HUD messages: the order, the delivery and its pay, refusals
--     (line 1, mmHUD:SetMessage);
--   * the HUD's second line, while you're not wanted (the wanted stars use
--     it then): what's wanted and where the garage is, "Taxi to garage:
--     420 m, ahead left" (relative to the camera), or the total between
--     orders;
--   * the garage as a triangle on the HUD map (when the map is shown),
--     drawn with the map's own DrawIcon from the hook's onRenderHudmap.
-- (The race HUD's 3D arrow, mmHUD.Arrow:SetInterest, takes a point in
-- Cruise but nothing is drawn; ImGui overlays only draw while the F10 menu
-- is open: not used.)
--
-- more-jobs branch:
--   * several garages per city (carJobGarages); each order comes from one
--     of the carJobGarageChoices nearest to you, not the last one if
--     there's a choice;
--   * hot orders (carJobHot, carJobHotChance): once you drive the ordered
--     model the cops are tipped off (carJobHotStars); the garage takes it
--     only once you've lost them; it pays carJobHotBonus x;
--   * taxi fares (taxi.lua, taxiFares): driving a taxi, pick up a waiting
--     pedestrian and drop them off; shares the total and HUD line 2;
--   * "ahead left" is relative to the car's heading when you drive (the
--     camera's on foot);
--   * picks come from the module's own generator, seeded per level from
--     the clock and an address (the hook seeds math.random with os.time()
--     only, and the game shares that C rand() state); carJobSeed fixes it.
--
-- job-types branch:
--   * fragile deliveries (delivery.lua, deliveries): in a delivery-type
--     vehicle, load cargo at a kerb and take it to a drop-off; pay falls
--     with the damage, past deliveryDamageLimit it's smashed;
--   * getaway jobs (getaway.lua, getaways): stop at a contact's kerb, get
--     2-3 stars and a drop-off; paid only if you get there with no stars;
--   * taxi fares, deliveries and getaways are paid by the distance along
--     the roads (roads.lua);
--   * one job at a time besides the car order: a job running blocks the
--     others' offers; HUD line 2 shows the running job, else the offer
--     (a getaway offer and the car order took turns, carJobLineCycle s;
--     foot-polish: the order keeps it, carJobOfferLine);
--     while you're wanted the line after the stars names a getaway's
--     drop-off or a hot order's garage (main.lua's starsText asks
--     J.wantedText).
--
-- job-routes branch:
--   * every destination's line gives the next turn on the way along the
--     roads, "Left in 80 m - drop-off 640 m" (route.lua, jobRoutes; the
--     texts are built with place(target, pre, label), cut to fit the
--     line); the next turn is drawn on the HUD map.
--
-- main.lua calls init (each level), update (each frame, in the normal
-- flow), stop (level end), renderMap (hook onRenderHudmap) and
-- save/loadSession, and hands in what it owns through `H` (onStateBegin).

local street = require("scripts/ModtownMadness/streetlife")
local J = {}
local taxi = require("scripts/ModtownMadness/taxi")
local delivery = require("scripts/ModtownMadness/delivery")
local getaway = require("scripts/ModtownMadness/getaway")
local roads = require("scripts/ModtownMadness/roads")
local route = require("scripts/ModtownMadness/route")
local missions = require("scripts/ModtownMadness/missions")
local police = require("scripts/ModtownMadness/police")
local rampage = require("scripts/ModtownMadness/rampage") -- (gta-rampage)
local kit = require("scripts/ModtownMadness/jobkit")
local career = require("scripts/ModtownMadness/persist") -- cash kept between sessions (save-progress)
local payoff = require("scripts/ModtownMadness/payoff")   -- one message with its offer at a refusing garage
local hudline = require("scripts/ModtownMadness/hudline") -- line 2 clear of the HUD map (play-test 22)
local reactions = require("scripts/ModtownMadness/reactions") -- (play-fixes-7) live(amb): not the game's frozen pool

local cfg, log, H
-- for the whole game session: the running total (main.lua serializes it
-- across the Lua reload at each level end)
local session = { cash = 0, delivered = 0, refused = 0, wrongCar = 0, hot = 0, fares = 0, faresCancelled = 0, last = nil,
                  deliveries = 0, deliveriesFailed = 0, getaways = 0, getawaysFailed = 0 }
-- this level
local S = nil

local function v(x, y, z) return Vector3(x, y, z) end

-- the module's own random numbers (a 64-bit LCG, Lua 5.3 integers wrap):
-- rnd() in [0, 1), rnd(n) an integer 1..n
local rngState, rngSeed = nil, nil
local function seedRng(seed)
  if not seed then
    local addr = tonumber((tostring({}):match("(%x+)$")) or "0", 16) or 0
    seed = os.time() * 1000003 + math.floor((os.clock() * 1e6) % 1e9) + addr
  end
  rngSeed = math.floor(seed)
  rngState = rngSeed
  for _ = 1, 4 do rngState = rngState * 6364136223846793005 + 1442695040888963407 end
end
local function rnd(n)
  if not rngState then seedRng() end
  rngState = rngState * 6364136223846793005 + 1442695040888963407
  local r = ((rngState >> 11) & 0x1FFFFFFFFFFFFF) / 9007199254740992.0
  if n then return math.floor(r * n) + 1 end
  return r
end
local function flatDist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function on() return cfg and cfg.carJobs and true or false end

local function cityName() return string.lower(tostring(MMSTATE and MMSTATE.CityName or "")) end

local function trafficBasename(amb)
  local name = amb.Instance:GetName()
  -- (a player car in traffic is "vpbug_amb": make-player-traffic.ps1)
  return name and string.lower((name:gsub("_[Bb][Oo][Dd][Yy]$", ""):gsub("^([Vv][Pp].-)_[Aa][Mm][Bb]$", "%1"))) or nil
end

local function label(model)
  local l = cfg.carJobModels and cfg.carJobModels[model]
  return l or tostring(model)
end

local function capital(s) return s:sub(1, 1):upper() .. s:sub(2) end
local function aLabel(l)  -- ("an Audi TT"; "a Euro saloon", "a US sedan")
  local an = l:match("^[AEIOUaeiou]") and not l:match("^[Ee]u") and not l:match("^US")
  return (an and "an " or "a ") .. l
end

local function basePay(model)
  local p = cfg.carJobPay or {}
  return p[model] or p.default or 1000
end

local function money(n) return string.format("$%d", math.floor(n + 0.5)) end

local function hud(text, seconds, kind, key)
  if H and H.hud then H.hud(text, seconds or 3.0, kind, key) end
  if S then S.lastText, S.lastTextAt = text, S.t end
end

-- the garages of this city: { pos = Vector3 (the kerb, where the car
-- stops), fwd (along the road), walk (the pavement), name }. Each config
-- point is snapped to the nearest kerb (main.lua's respawn kerb finder:
-- between the outer lane and the pavement, away from junctions, flat
-- enough, on the city's top surface), once per level.
local function garagesHere()
  if S and S.garages and S.garagesCity == cityName() then return S.garages end
  local list = {}
  local t = cfg.carJobGarages and cfg.carJobGarages[cityName()]
  for _, g in ipairs(t or {}) do
    local x, z = g[1], g[2]
    -- (no long vertical probe for the height: in sf some 100 m+ probes
    -- corrupt memory and crash the game, docs/lua-api-notes.md; the kerb
    -- finder's AI-map points carry their own height)
    local p = v(x, g.y or 0, z)
    local spot = (g.snap ~= false and H.kerbSpot) and H.kerbSpot(p) or nil
    local e = { name = g.name or g[3] or "garage", anchor = p }
    if spot then
      e.pos, e.fwd, e.walk = spot.kerb, spot.fwd, spot.walk
      local gy = PHYS:Collide(e.pos + v(0, 3, 0), e.pos - v(0, 6, 0))
      if gy then e.pos = v(e.pos.x, gy.Point.y, e.pos.z) end
    else
      e.pos = p
    end
    log("car jobs: garage '%s' at %.1f, %.1f, %.1f (config %.1f, %.1f%s)", e.name, e.pos.x, e.pos.y, e.pos.z, x, z,
        spot and string.format(", snapped %.1f m to the kerb", flatDist(e.pos, p)) or "")
    list[#list + 1] = e
  end
  if S then S.garages, S.garagesCity = list, cityName() end
  return list
end

-------------------------------------------------------------------------------
-- the HUD's second line
-------------------------------------------------------------------------------
-- where `p` is from the car (its heading) when you drive, from the
-- camera on foot: "ahead", "ahead left", .. (8 sectors)
local SECTORS = { "ahead", "ahead right", "right", "behind right", "behind", "behind left", "left", "ahead left" }
local function direction(p)
  local ok, f, r, c = pcall(function()
    local m
    -- (foot-polish) on foot the ped's own heading, as route.lua's
    if H.onFoot() and cfg.jobRouteFootHeading ~= false and H.footFwd then
      local fw = H.footFwd()
      return fw, v(-fw.z, 0, fw.x), H.playerPos()
    end
    if cfg.carJobDirFromCar ~= false and not H.onFoot() then m = Player.Car.Instance:GetMatrix()
    else m = Player.CamView.CurrentCamera:GetMatrix() end
    local back = m:GetRow(2)
    return v(-back.x, 0, -back.z), v(m.m00, 0, m.m02), m:GetRow(3)
  end)
  if not ok or not f or (f.x * f.x + f.z * f.z) < 1e-4 then return nil end
  local dx, dz = p.x - c.x, p.z - c.z
  local ang = math.atan(dx * r.x + dz * r.z, dx * f.x + dz * f.z) -- 0 ahead, + right
  if S then S.angle = ang end
  local k = math.floor((ang / (2 * math.pi) * 8 + 0.5)) % 8
  return SECTORS[k + 1]
end

-- HUD line 2 for a target (route.lua: the next turn, or the old direction word)
-- (keep: route.place's short pre that stays, the cargo's "75%: ")
local function place(target, pre, label, maxLen, keep) return route.place(target, pre, label, direction, maxLen, keep) end

-- (play-test 23) line 2 at the order's garage in another car: cut to the
-- line's room as place() cuts the route lines ("Hot box truck: you're at
-- the downtown", 37 characters, ran under the small HUD map; 44 didn't
-- show at all), and the garage named as the garage ("the downtown
-- garage"). carJobHereFit false: the old text, uncut
local function hereText(what, name)
  if cfg.carJobHereFit == false then return string.format("%s: you're at the %s", what, name) end
  local max = hudline.lineMax(cfg.jobLineMax or 40)
  local list = {
    string.format("%s: you're at the %s garage", what, name),
    string.format("%s: at the %s garage", what, name),
    string.format("%s: you're here", what),
    string.format("%s: here", what),
    string.format("At the %s garage", name),
  }
  for _, t in ipairs(list) do if #t <= max then return t end end
  return list[#list]:sub(1, max)
end

-- (play-fixes-7, play-test 29) Getting into a car while an order is open,
-- line 2 says for carJobCarNote s whether it's the ordered model: "Not the
-- saloon they want" / "Right car: to the mall garage". London: a US sedan
-- (looks like a saloon) read "Saloon: turn round - mall 430 m" all the
-- way, nothing said it was the wrong car until the garage. false: no note
local function carKey()
  if H.onFoot() then return nil end
  -- (each time you get in: the car, the cars changed, the times you got out)
  return string.lower(tostring(H.carModel())) .. "#" .. tostring(H.switches and H.switches() or 0) .. "#" ..
         tostring(H.exits and H.exits() or 0)
end

local function carNote(o)
  local secs = tonumber(cfg.carJobCarNote)
  local key = carKey()
  if not secs or not key then S.carSeen = nil; return nil end
  local model = string.lower(tostring(H.carModel()))
  if S.carSeen ~= key then
    S.carSeen, S.carNoteUntil = key, S.t + secs
    S.carNoteRight = model == o.model
    S.stats.carNotes = (S.stats.carNotes or 0) + 1
    log("car jobs: in '%s' with an order for '%s': %s car", model, o.model, S.carNoteRight and "the right" or "the wrong")
  end
  if not S.carNoteUntil or S.t >= S.carNoteUntil then return nil end
  local max = hudline.lineMax(cfg.jobLineMax or 40)
  local list
  if S.carNoteRight then
    list = { string.format("Right car: to the %s garage", o.garage.name), string.format("Right car: to the %s", o.garage.name),
             "Right car!" }
  else
    list = { string.format("Not the %s they want", o.label), "Not the " .. o.label, "Wrong car" }
  end
  for _, t in ipairs(list) do if #t <= max then return t end end
  return list[#list]
end

local function orderText(here)
  local o = S.order
  if not o then return career.cashText() end  -- (the cash you have, all sessions: persist.lua)
  local d = flatDist(here, o.garage.pos)
  local what = (o.hot and "Hot " or "") .. (o.hot and o.label or capital(o.label))
  local wrong = cfg.carJobWrongCarText and string.lower(tostring(H.carModel())) ~= o.model and cfg.carJobWrongCarText
  if d < (cfg.carJobRadius or 6) and not (wrong and H.onFoot()) then return hereText(what, o.garage.name) end
  local note = carNote(o)
  if note then return note end
  -- (play-fixes-8, play-test 30) in a car that isn't the ordered one: what
  -- to find, not the way to the garage ("Box truck: right in 60 m - mall
  -- 980 m" in the Mustang after the 4 s "Not the box truck they want";
  -- "Van: downtown 30 m ahead" in the cab after a fare). On foot too
  -- (play-test 31: two testers walked to a garage that wanted nothing from
  -- them), unless the car you got out of is the one. carJobWrongCarText
  -- false: the garage's way
  if wrong then
    S.stats.wrongCarLines = (S.stats.wrongCarLines or 0) + 1
    local max = hudline.lineMax(cfg.jobLineMax or 40)
    local a = aLabel((o.hot and "hot " or "") .. o.label)
    for _, t in ipairs({ string.format(wrong, a), "Need " .. a, "Need: " .. o.label }) do
      if #t <= max then return t end
    end
    return ("Need: " .. o.label):sub(1, max)
  end
  return place(o.garage.pos, what .. ": ", o.garage.name)
end

-- what line 2 shows: a running job (or a taxi / cargo offer, made only in
-- that vehicle), else the car order, with a getaway offer only for a while.
-- (foot-polish) The offer and the order used to take turns every
-- carJobLineCycle s, each with its own turn word (220 m / 920 m): you
-- couldn't follow either. The order is the job you're on, so its route
-- keeps the line; the offer has it for carJobOfferLine s when it's made
-- (with its line-1 news), when you're within carJobOfferNear m of the
-- contact (going for it), and when there's no order. Its map triangle
-- stays all along.
-- (play-fixes-6, play-test 27) That made a nearby offer easy to miss: 6 s,
-- then only the order until you were within 40 m (parked 156 m from the
-- contact, 34 s of "Compact: turn round - docks 720 m"). It also has the
-- line while the contact is within carJobOfferKeep m and nearer than the
-- order's garage, unless you drive the ordered car (taking it there).
local function offerKept(here, dist)
  local keep = tonumber(cfg.carJobOfferKeep)
  local o = S.order
  if not keep or not o or not dist or dist >= keep then return false end
  if dist >= flatDist(here, o.garage.pos) then return false end
  if not H.onFoot() and string.lower(tostring(H.carModel())) == o.model then return false end
  return true
end

local function lineText(here)
  local t = missions.lineText(here, place)
  if t then return t end
  t = rampage.lineText()
  if t then return t end
  t = police.lineText(here, place, direction)
  if t then return t end
  t = street.lineText(here, place)  -- (gta-street: a hot car)
  if t then return t end
  t = taxi.lineText(here, place)
  if t then return t end
  t = delivery.lineText(here, place)
  if t then return t end
  local g, offer, age, dist = getaway.lineText(here, place)
  if g and not offer then return g end
  local o = orderText(here)
  if g and cfg.carJobOfferLine ~= false then
    if not S.order or (age or 0) < (tonumber(cfg.carJobOfferLine) or 6) or (dist or 1e9) < (cfg.carJobOfferNear or 40) then return g end
    if offerKept(here, dist) then
      -- (the order not buried: it has the line carJobOfferKeepOrder s of
      -- every carJobOfferKeepCycle s, starting when the 6 s rule ends)
      local per = tonumber(cfg.carJobOfferKeepCycle) or 12
      local k = ((age or 0) - (tonumber(cfg.carJobOfferLine) or 6)) % per
      if k < (tonumber(cfg.carJobOfferKeepOrder) or 3) then return o end
      return g
    end
    return o
  end
  if g and (o == "" or math.floor(S.t / (cfg.carJobLineCycle or 4.0)) % 2 == 0) then return g end
  return o
end

-- after the stars on line 2 while you're wanted (main.lua's starsText):
-- a getaway's drop-off, or a hot order's garage once you drive the car
function J.wantedText()
  if not S or not on() or not cfg.carJobHudLine then return nil end
  local here = H.playerPos()
  if not here then return nil end
  -- (after "WANTED ***--  ": the room left on the line)
  -- (the small HUD map on: fewer characters, and no "WANTED" before the stars)
  local max = hudline.lineMax(cfg.jobLineMax or 40)
  local room = max - (max < (cfg.jobLineMax or 40) and 7 or 14)
  local ok, t = pcall(function()
    local g = missions.wantedText(here, place, room) or rampage.lineText() or street.wantedText(here, place, room) or getaway.wantedText(here, place, room)
    if g then return g end
    local bag = H.loot and H.loot()  -- (store.lua: yours once the stars are gone)
    if bag then return string.format("Bag $%d", bag) end
    local o = not missions.active() and S.order
    if o and o.hot and not H.onFoot() and string.lower(tostring(H.carModel())) == o.model then
      return place(o.garage.pos, "", o.garage.name, room)
    end
    return nil
  end)
  if ok and t then route.shown(t); S.wantedLineAt = S.t end
  return ok and t or nil
end

-- the line as it is, on the screen again: every line-1 message blanks it
-- (main.lua's line2Back)
function J.putLine()
  if not S or not cfg.carJobHudLine or (S.line or "") == "" then return end
  S.linePut = os.clock()
  pcall(function() Player.HUD:SetMessage2(hudline.pad(S.line)) end)  -- (clear of the HUD map)
end

-- refreshed every carJobLineRefresh s, only while you're not wanted: then
-- the stars have the line
local function updateLine(dt, here)
  if not cfg.carJobHudLine then return end
  S.lineIn = (S.lineIn or 0) - dt
  if taxi.takeLineRefresh() then S.lineIn = 0 end
  if delivery.takeLineRefresh() then S.lineIn = 0 end
  if getaway.takeLineRefresh() then S.lineIn = 0 end
  if missions.takeLineRefresh() then S.lineIn = 0 end
  if police.takeLineRefresh() then S.lineIn = 0 end
  if rampage.takeLineRefresh() then S.lineIn = 0 end
  if S.lineIn > 0 then return end
  S.lineIn = cfg.carJobLineRefresh or 0.5
  if H.wanted() > 0 then
    S.line = nil
    -- (no job target after the stars: no way shown, so no turn on the
    -- map; it stayed on the last one before the stars, the play-test)
    if not S.wantedLineAt or S.t - S.wantedLineAt > 1.5 then route.shown(nil) end
    return
  end
  local text = lineText(here)
  -- (pt27-fixes) the last stretch to a target: more often (at 20 m/s the
  -- 0.5 s line was 10 m behind; route.nearShown: this text was one)
  if cfg.jobLineTrue ~= false and route.nearShown(0) then S.lineIn = math.min(S.lineIn, cfg.jobLineNearRefresh or 0.1) end
  route.shown(text)
  if text == "" and (S.line or "") == "" then return end
  S.line = text
  if text ~= "" then J.putLine() else pcall(function() Player.HUD:SetMessage2("") end) end
end

-------------------------------------------------------------------------------
-- orders
-------------------------------------------------------------------------------
-- models of the city's traffic right now that an order can name: labelled
-- in carJobModels, and drivable (the player tuning exists)
local function modelsInTraffic()
  local seen, list = {}, {}
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and reactions.live(amb) then  -- (play-fixes-7: cars driving, not the game's frozen pool)
      local b = trafficBasename(amb)
      if b and cfg.carJobModels and cfg.carJobModels[b] then
        if not seen[b] then
          seen[b] = 0
          if not H.canDrive or H.canDrive(b) then list[#list + 1] = b end
        end
        seen[b] = seen[b] + 1
      end
    end
  end
  table.sort(list)
  return list, seen
end

-- (chase-fixes, play-test 26) The order used to name any model in
-- traffic with the same chance, so one with 3 cars in the city came up as
-- often as one with 30: in sf 6 of 18 orderable models never came within
-- 120 m of the garages or the start (pt26_order_census). Now the models
-- seen within carJobSeenRange m of you are noted (every carJobSeenEvery
-- s), and the pick (carJobPickWeighted) is weighted by the cars of each
-- model in traffic, among the models seen near you in the last
-- carJobSeenWithin s (all of them while none was).
local function updateSeen(dt, here)
  S.seenIn = (S.seenIn or 0) - dt
  if S.seenIn > 0 then return end
  S.seenIn = cfg.carJobSeenEvery or 2.0
  local r = cfg.carJobSeenRange or 200
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 then
      local p = amb:GetMatrix():GetRow(3)
      if math.abs(p.x - here.x) < r and math.abs(p.z - here.z) < r and flatDist(p, here) < r and reactions.live(amb) then
        local b = trafficBasename(amb)
        if b then S.seenNear[b] = S.t end
      end
    end
  end
end

-- The chance of each model of `pick` (models in traffic now; `seen`:
-- cars of each), as a list of { model, w } and the weights' total.
local function pickWeights(pick, seen)
  local out, total = {}, 0
  if not cfg.carJobPickWeighted then
    for _, m in ipairs(pick) do out[#out + 1] = { m = m, w = 1 } end
    return out, #out
  end
  local within = cfg.carJobSeenWithin or 120
  local near = {}
  for _, m in ipairs(pick) do
    local at = S.seenNear[m]
    if at and S.t - at <= within then near[#near + 1] = m end
  end
  for _, m in ipairs(#near > 0 and near or pick) do
    local w = math.max(1, seen[m] or 0)
    out[#out + 1] = { m = m, w = w }
    total = total + w
  end
  return out, total
end

local function pickModel(pick, seen)
  local list, total = pickWeights(pick, seen)
  local r = rnd() * total
  for _, e in ipairs(list) do
    r = r - e.w
    if r < 0 then return e.m end
  end
  return list[#list].m
end

-- one of the carJobGarageChoices garages nearest to you (not the one
-- you last delivered to, if there's a choice)
local function pickGarage(garages)
  local here = H.playerPos() or garages[1].pos
  local list = {}
  for _, g in ipairs(garages) do list[#list + 1] = g end
  table.sort(list, function(a, b) return flatDist(a.pos, here) < flatDist(b.pos, here) end)
  local cands = {}
  for k = 1, math.min(#list, cfg.carJobGarageChoices or 2) do
    if list[k] ~= S.lastGarage or #list == 1 then cands[#cands + 1] = list[k] end
  end
  if #cands == 0 then cands = { list[1] } end
  local g = cands[rnd(#cands)]
  local rank = 0
  for k, e in ipairs(list) do if e == g then rank = k end end
  S.garageRank = rank
  return g
end

local function postOrder(model, why, opts)
  opts = opts or {}
  local garages = garagesHere()
  if #garages == 0 then
    if not S.noGarageLogged then log("car jobs: no garage for city '%s'", cityName()); S.noGarageLogged = true end
    return false
  end
  local list, seen = modelsInTraffic()
  if not model then
    -- not the one just delivered, nor the one you're driving (a player car
    -- in traffic: you may have started in one), if there's a choice
    local driving = string.lower(tostring(H.carModel and H.carModel() or ""))
    local pick = {}
    for _, m in ipairs(list) do
      if (m ~= S.lastModel and m ~= driving) or #list == 1 then pick[#pick + 1] = m end
    end
    if #pick == 0 then for _, m in ipairs(list) do if m ~= S.lastModel then pick[#pick + 1] = m end end end
    if #pick == 0 then return false end
    model = pickModel(pick, seen)
  end
  local g = pickGarage(garages)
  local hot = cfg.carJobHot and true or false
  if hot and opts.hot == nil then hot = rnd() < (cfg.carJobHotChance or 0.3) elseif hot then hot = opts.hot end
  S.orders = S.orders + 1
  local pay = basePay(model)
  if hot then pay = math.floor(pay * (cfg.carJobHotBonus or 1.5) + 0.5) end
  S.order = { model = model, label = label(model), pay = pay, base = basePay(model), garage = g, n = S.orders,
              postedAt = S.t, inTraffic = seen[model] or 0, hot = hot, heated = 0, heatSwitch = nil }
  S.zone = { inside = false, still = 0, warned = false, refusedAt = nil }
  S.carSeen, S.carNoteUntil = carKey(), nil  -- (the car you sit in now: no note; one you get into next, yes)
  S.lineIn = 0
  log("car jobs: order #%d (%s): %s%s ('%s', %d in traffic) to the %s at %.1f, %.1f (nearest-%d of %d), pays %s",
      S.orders, why or "new", hot and "a hot " or "", hot and S.order.label or aLabel(S.order.label), model, S.order.inTraffic, g.name, g.pos.x, g.pos.z,
      S.garageRank or 0, #garages, money(S.order.pay))
  hud(string.format("%s: %s (%s)", hot and "Hot order" or "New order", aLabel(S.order.label), money(S.order.pay)),
      cfg.carJobMessageTime or 4.0)
  return true
end

-- the car you're driving: damage 0..1
local function carDamage()
  local d = Player.Car.CarDamage
  local max = d.MaxDamage
  if not max or max <= 0 then return 0 end
  return math.max(0, math.min(1, d.DamageAmount / max))
end

local function deliver()
  local o = S.order
  local dmg = carDamage()
  local cut = math.min(o.pay, math.floor(o.pay * dmg * (cfg.carJobDamageCut or 1.0) + 0.5))
  local pay = o.pay - cut
  session.cash = session.cash + pay
  session.delivered = session.delivered + 1
  career.earn("car", pay)
  if o.hot then session.hot = (session.hot or 0) + 1 end
  session.last = { n = o.n, model = o.model, label = o.label, base = o.pay, damage = dmg, cut = cut, pay = pay,
                   total = session.cash, garage = o.garage.name, city = cityName(), hot = o.hot, unhot = o.base }
  S.stats.delivered = S.stats.delivered + 1
  log("car jobs: delivered order #%d: %s ('%s'), damage %.0f %%, base %s - %s = %s; total %s (%d delivered)",
      o.n, o.label, o.model, dmg * 100, money(o.pay), money(cut), money(pay), money(session.cash), session.delivered)
  -- you get out at the garage; the car stays in the bay (spent)
  local pos = Player.Car.Instance:GetMatrix():GetRow(3)
  local out = H.exitCar and H.exitCar(false, o.garage.walk)
  if not out then log("car jobs: couldn't get you out of the car (%.1f m/s)", H.carSpeed and H.carSpeed() or -1) end
  S.spent = { pos = pos, model = o.model, switches = H.switches and H.switches() or 0 }
  S.lastModel = o.model
  S.lastGarage = o.garage  -- (the next order goes elsewhere if there's a choice)
  S.order = nil
  S.nextIn = cfg.carJobNextDelay or 4.0
  S.lineIn = 0
  if cut > 0 then
    hud(string.format("Delivered! %s (-%s damage)", money(pay), money(cut)), cfg.carJobMessageTime or 4.0)
  else
    hud(string.format("Delivered! %s", money(pay)), cfg.carJobMessageTime or 4.0)
  end
end

-- The delivered car, once you've taken another (it's a stand-in then), is
-- put away when you're carJobClearDistance from it.
local function updateSpent(here)
  local sp = S.spent
  if not sp then return end
  local now = H.switches and H.switches() or 0
  if now == sp.switches then return end
  if not sp.entry then
    for _, e in ipairs(H.parked and H.parked() or {}) do
      if e.basename == sp.model and e.car:GetICS():GetPosition():Dist(sp.pos) < 14 then sp.entry = e break end
    end
    if not sp.entry then S.spent = nil return end -- (a respawn rebuilt it: gone already)
  end
  local p = sp.entry.car:GetICS():GetPosition()
  if flatDist(p, here) > (cfg.carJobClearDistance or 40) then
    if H.removeParked then H.removeParked(sp.entry) end
    S.stats.putAway = S.stats.putAway + 1
    log("car jobs: delivered '%s' put away (you're %.0f m off)", sp.model, flatDist(p, here))
    S.spent = nil
  end
end

-- in the zone: deliver, or say why not
local function updateZone(dt, here, onFoot)
  local o = S.order
  local z = S.zone
  local g = o.garage
  local inside = not onFoot and flatDist(here, g.pos) < (cfg.carJobRadius or 6) and math.abs(here.y - g.pos.y) < 4
  if inside ~= z.inside then
    z.inside, z.still, z.warned = inside, 0, false
    if inside then log("car jobs: in the zone of the %s in '%s'", g.name, tostring(H.carModel())) end
  end
  if not inside then return end
  local speed = H.carSpeed and H.carSpeed() or 0
  if speed < (cfg.carJobStopSpeed or 0.6) then z.still = z.still + dt else z.still = 0 end
  if z.still < (cfg.carJobStopTime or 1.0) then return end
  local model = string.lower(tostring(H.carModel()))
  local spent = S.spent and S.spent.switches == (H.switches and H.switches() or 0)
  if model ~= o.model and (taxi.active() or delivery.active() or getaway.active()) then
    return -- (picking up / dropping off a fare or cargo by the garage: not a delivery)
  elseif model == o.model and (taxi.busy() or delivery.busy()) then
    if not z.warned then
      z.warned = true
      log("car jobs: a taxi fare or cargo is aboard")
      hud(taxi.busy() and "Drop your fare off first" or "Drop your cargo off first", 3.0, nil,
          hudline.when("job-aboard", function() return taxi.busy() or delivery.busy() end))
    end
  elseif model ~= o.model then
    if not z.warned then
      z.warned = true
      session.wrongCar = session.wrongCar + 1
      S.stats.wrongCar = S.stats.wrongCar + 1
      log("car jobs: wrong car '%s' (the order is '%s')", model, o.model)
      -- (play-test 24: "Wrong car: they want a Ford Mustang Fastback", 44
      -- characters, wrapped and "Fastback" was drawn over line 2: the
      -- longest of these that fits line 1, jobLineMax)
      local text = string.format("Wrong car: they want %s", aLabel(o.label))
      if cfg.carJobWrongFit ~= false then
        local max = cfg.jobLineMax or 40
        for _, t in ipairs({ text, "Wrong car: they want " .. o.label, "Wrong car: want " .. o.label,
                             "Wrong car: " .. o.label, "Wrong car" }) do
          if #t <= max then text = t break end
        end
      end
      hud(text, 3.0)
    end
  elseif spent then
    if not z.warned then
      z.warned = true
      log("car jobs: that car was delivered already")
      hud("Already delivered: bring another", 3.0)
    end
  elseif H.wanted() > 0 then
    if not z.refusedAt or S.t - z.refusedAt >= (cfg.carJobRefuseRepeat or 4.0) then
      z.refusedAt = S.t
      session.refused = session.refused + 1
      S.stats.refused = S.stats.refused + 1
      log("car jobs: refused, wanted %d", H.wanted())
      -- (with the pay-off on offer here: "Lose the cops or B: pay off $500")
      -- (foot-polish: dropped while it waits for line 1 once the stars are
      -- gone; it came up over "Delivered!", hudline.when)
      hud(payoff.refuseText() or cfg.carJobRefuseText or "Lose the cops first", 3.0, nil,
          hudline.when("job-wanted", function() return H.wanted() > 0 end))
    end
  else
    deliver()
  end
end

-------------------------------------------------------------------------------
-- module interface (main.lua)
-------------------------------------------------------------------------------
function J.init(config, logger, hooks)
  cfg, log, H = config, logger, hooks
  S = { t = 0, orders = 0, order = nil, nextIn = cfg.carJobFirstDelay or 3.0, spent = nil, lastModel = nil, seenNear = {},
        stats = { refused = 0, putAway = 0, delivered = 0, wrongCar = 0, mapDraws = 0, heated = 0 }, active = false }
  seedRng(cfg.carJobSeed)
  log("car jobs: random seed %d%s", rngSeed, cfg.carJobSeed and " (carJobSeed)" or "")
  roads.reset()
  route.init(cfg, log, H)
  -- (fares, cargo and contacts not at a garage: its zone answers a stop
  -- there, "Wrong car", over their messages)
  kit.setAvoid(function(p)
    for _, g in ipairs(garagesHere()) do
      if flatDist(p, g.pos) < (cfg.jobGarageClear or 30) then return true end
    end
    if rampage.near(p) then return true end
    for _, at in ipairs({ H.home and H.home() or false, H.store and H.store() or false }) do  -- (home.lua, store.lua)
      if at and flatDist(p, at) < (cfg.jobGarageClear or 30) then return true end
    end
    return false
  end)
  taxi.init(cfg, log, H, session, rnd, hud)
  delivery.init(cfg, log, H, session, rnd, hud)
  getaway.init(cfg, log, H, session, rnd, hud)
  -- a mission's car delivered: you get out, and it's put away as an order's
  -- walk: the pavement there
  H.deliverCar = function(model, walk)
    local pos = Player.Car.Instance:GetMatrix():GetRow(3)
    if H.exitCar then H.exitCar(false, walk) end
    S.spent = { pos = pos, model = model, switches = H.switches and H.switches() or 0 }
  end
  H.direction = direction
  missions.init(cfg, log, H, rnd, hud)
  J.deliverCar, J.kerbClear = H.deliverCar, H.kerbClear
  J.makeRoom = function(why) street.stop(why); taxi.withdraw(); delivery.withdraw(); getaway.withdraw(); police.withdraw(why) end
  missions.onStart = function() J.makeRoom("mission") end
  police.init(cfg, log, H, session, hud)
end

-- a hot order: the cops are tipped off when you drive the ordered model
-- (again after each change of car: a bust takes it off you)
local function updateHot()
  local o = S.order
  if not o or not o.hot or H.onFoot() then return end
  local sw = H.switches and H.switches() or 0
  if o.heatSwitch == sw then return end
  if string.lower(tostring(H.carModel())) ~= o.model then return end
  if S.spent and S.spent.switches == sw then return end
  o.heatSwitch = sw
  o.heated = o.heated + 1
  S.stats.heated = S.stats.heated + 1
  local lo, hi = (cfg.carJobHotStars or { 1, 2 })[1] or 1, (cfg.carJobHotStars or { 1, 2 })[2] or 2
  local stars = lo + rnd(hi - lo + 1) - 1
  o.stars = stars
  log("car jobs: hot order #%d: you're in the %s: the cops are tipped off (%d star(s))", o.n, o.label, stars)
  if H.setWanted then H.setWanted(stars, "hot car", cfg.carJobHotText or "Hot car! Lose the cops") end
end

function J.update(dt)
  if not S then return end
  if not on() then
    if S.active then
      -- switched off: take the line back, drop the order
      S.active, S.order = false, nil
      taxi.update(dt, H.playerPos())
      delivery.update(dt, H.playerPos())
      getaway.update(dt, H.playerPos())
      missions.update(dt, H.playerPos())
      police.withdraw("jobs off")
      if (S.line or "") ~= "" and H.wanted() == 0 then pcall(function() Player.HUD:SetMessage2("") end) end
      S.line = nil
    end
    return
  end
  S.active = true
  S.t = S.t + dt
  route.update(dt)
  local here = H.playerPos()
  if not here then return end
  updateSpent(here)
  updateSeen(dt, here)
  missions.update(dt, here, taxi.busy() or delivery.busy() or getaway.busy() or rampage.busy())
  missions.quiet = police.active()  -- (no hint line on duty)
  police.update(dt, missions.active() or taxi.busy() or delivery.busy() or getaway.busy() or rampage.busy())
  if police.active() then street.stop("on duty") end
  local mission = missions.active() or police.active() or street.busy() or rampage.busy()  -- (the order waits, no offers)
  if mission then
    S.zone = { inside = false, still = 0, warned = false, refusedAt = nil }
    if police.active() then S.nextIn = math.max(S.nextIn, 4.0) end  -- (off duty: its own message first)
  elseif not S.order then
    S.nextIn = S.nextIn - dt
    if S.nextIn <= 0 and not postOrder(nil) then S.nextIn = 2.0 end -- (no traffic yet: again shortly)
  end
  if S.order and not mission then updateHot() end
  if S.order and not mission then updateZone(dt, here, H.onFoot()) end
  -- one job at a time (besides the car order): a running one blocks the others' offers
  taxi.update(dt, here, mission or delivery.active() or getaway.busy())
  delivery.update(dt, here, mission or taxi.active() or getaway.busy())
  getaway.update(dt, here, mission or taxi.active() or delivery.active())
  updateLine(dt, here)
end

-- busted / wasted: main.lua calls this every frame of the respawn (the
-- normal flow, and with it J.update, waits until it's done)
function J.respawning(kind)
  if not S or not on() then return end
  getaway.respawning(kind)
  missions.respawning(kind)
  police.respawning(kind)
end

function J.stop()
  route.stop()
  missions.stop()
  police.stop()
  taxi.stop()
  delivery.stop()
  getaway.stop()
  S = nil
end

-- the garage on the HUD map: from the hook's onRenderHudmap (called while
-- the map draws, after the player's icon), with the map's own DrawIcon (a
-- triangle in one of its icon colours, the hook's HudmapIconColors).
-- (Not RegisterOpponents: with opponents registered the hook's
-- DrawOpponents reads AIMAP:Opponent(i), which Cruise doesn't have: the
-- game froze as soon as the map was shown.)
local mapMtx = nil
function J.renderMap()
  if not S or not on() or not cfg.carJobMapIcon then return end
  local ok, err = pcall(function()
    if not mapMtx then mapMtx = Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0) end
    if S.order and not missions.active() and not police.active() and not street.busy() and not rampage.busy() then
      local g = S.order.garage.pos
      mapMtx.m30, mapMtx.m31, mapMtx.m32 = g.x, g.y, g.z
      Player.HUD.Map:DrawIcon(cfg.carJobMapIconIndex or 3, mapMtx)
      S.stats.mapDraws = S.stats.mapDraws + 1
    end
    local t = taxi.mapTarget()
    if t then
      mapMtx.m30, mapMtx.m31, mapMtx.m32 = t.x, t.y, t.z
      Player.HUD.Map:DrawIcon(cfg.taxiMapIconIndex or 2, mapMtx)
      taxi.countDraw()
    end
    t = delivery.mapTarget()
    if t then
      mapMtx.m30, mapMtx.m31, mapMtx.m32 = t.x, t.y, t.z
      Player.HUD.Map:DrawIcon(cfg.deliveryMapIconIndex or 6, mapMtx)
      delivery.countDraw()
    end
    t = getaway.mapTarget()
    if t then
      mapMtx.m30, mapMtx.m31, mapMtx.m32 = t.x, t.y, t.z
      Player.HUD.Map:DrawIcon(cfg.getawayMapIconIndex or 8, mapMtx)
      getaway.countDraw()
    end
    t = missions.mapTarget()
    if t then
      mapMtx.m30, mapMtx.m31, mapMtx.m32 = t.x, t.y, t.z
      Player.HUD.Map:DrawIcon(cfg.missionMapIconIndex or 2, mapMtx)
      missions.countDraw()
    end
    t = police.mapTarget()
    if t then
      mapMtx.m30, mapMtx.m31, mapMtx.m32 = t.x, t.y, t.z
      Player.HUD.Map:DrawIcon(cfg.policeMapIconIndex or 2, mapMtx)
      police.countDraw()
    end
    t = street.mapTarget()
    if t then
      mapMtx.m30, mapMtx.m31, mapMtx.m32 = t.x, t.y, t.z
      Player.HUD.Map:DrawIcon(cfg.carJobMapIconIndex or 3, mapMtx)
    end
    -- the next turn on the way shown on line 2, pointing the way to go
    local tp, td = route.mapTurn()
    if tp and td then
      local r = v(-td.z, 0, td.x)
      mapMtx.m00, mapMtx.m01, mapMtx.m02 = r.x, 0, r.z
      mapMtx.m20, mapMtx.m21, mapMtx.m22 = -td.x, 0, -td.z
      mapMtx.m30, mapMtx.m31, mapMtx.m32 = tp.x, tp.y, tp.z
      Player.HUD.Map:DrawIcon(cfg.jobRouteMapIconIndex or 9, mapMtx)
      route.countDraw()
      mapMtx.m00, mapMtx.m01, mapMtx.m02 = 1, 0, 0
      mapMtx.m20, mapMtx.m21, mapMtx.m22 = 0, 0, 1
    end
  end)
  if not ok and not S.mapErr then S.mapErr = tostring(err); log("car jobs: HUD map icon: %s", S.mapErr) end
end

-- the session total across the Lua reload at each level end (main.lua's
-- serialize / deserialize: the hook keeps it for the game's lifetime)
function J.saveSession()
  return { cash = session.cash, delivered = session.delivered, refused = session.refused, wrongCar = session.wrongCar,
           hot = session.hot, fares = session.fares, faresCancelled = session.faresCancelled,
           deliveries = session.deliveries, deliveriesFailed = session.deliveriesFailed, getaways = session.getaways,
           getawaysFailed = session.getawaysFailed }
end
function J.loadSession(d)
  if type(d) ~= "table" then return end
  session.cash = tonumber(d.cash) or session.cash
  session.delivered = tonumber(d.delivered) or session.delivered
  session.refused = tonumber(d.refused) or session.refused
  session.wrongCar = tonumber(d.wrongCar) or session.wrongCar
  session.hot = tonumber(d.hot) or session.hot
  session.fares = tonumber(d.fares) or session.fares
  session.faresCancelled = tonumber(d.faresCancelled) or session.faresCancelled
  session.deliveries = tonumber(d.deliveries) or session.deliveries
  session.deliveriesFailed = tonumber(d.deliveriesFailed) or session.deliveriesFailed
  session.getaways = tonumber(d.getaways) or session.getaways
  session.getawaysFailed = tonumber(d.getawaysFailed) or session.getawaysFailed
end

-------------------------------------------------------------------------------
-- tests and other mods
-------------------------------------------------------------------------------
-- the order now (or nil): { model, label, pay, garage = { pos, fwd, name }, n }
function J.order() return S and S.order end
function J.session() return session end
function J.state()
  if not S then return nil end
  return { order = S.order, zone = S.zone, spent = S.spent, stats = S.stats, nextIn = S.nextIn, line = S.line, linePut = S.linePut,
           lastText = S.lastText, mapErr = S.mapErr, angle = S.angle, seed = rngSeed, garageRank = S.garageRank }
end
-- tests: post an order for `model` now (nil: a random one from traffic);
-- opts.hot = true / false forces a hot order (with carJobHot on)
function J.postOrder(model, opts)
  if not S then return false end
  return postOrder(model, "test", opts)
end
-- tests: replace this city's garages with one at pos (snapped to a kerb if `snap`)
function J.setGarage(pos, name, snap)
  cfg.carJobGarages = cfg.carJobGarages or {}
  cfg.carJobGarages[cityName()] = { { pos.x, pos.z, y = pos.y, name = name or "garage", snap = snap or false } }
  if S then S.garages = nil end
  local g = garagesHere()[1]
  if S and S.order then S.order.garage = g end
  return g
end
function J.garages() return garagesHere() end
-- payoff.lua: are you in the ordered car at its garage `g` (which refuses
-- it while you're wanted)?
function J.orderCarAt(g)
  local o = S and S.order
  if not o or not g or o.garage.name ~= g.name or H.onFoot() then return false end
  return string.lower(tostring(H.carModel())) == o.model
end
function J.modelsInTraffic() return modelsInTraffic() end
-- tests (pt26_order_census): the chance the next order names each model,
-- model -> 0..1 (none of the exclusions for the last order or your car)
function J.pickChances()
  if not S then return {} end
  local list, seen = modelsInTraffic()
  local w, total = pickWeights(list, seen)
  local out = {}
  for _, e in ipairs(w) do out[e.m] = total > 0 and e.w / total or 0 end
  return out
end
J.taxi = taxi
J.missions = missions
J.delivery = delivery
J.getaway = getaway
J.roads = roads
J.route = route
-- tests: the direction word for a point, and the module's random numbers
function J.direction(p) return direction(p) end
function J.rnd(n) return rnd(n) end

return J
