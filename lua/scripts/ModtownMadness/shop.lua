-- Modtown Madness 2: more to spend the saved cash on at the car-order
-- garages (garage-shop branch). Same garages and radius as the pay-off
-- (payoff.lua); everything is paid from persist.lua's wallet (saved at
-- once) and counted in the career (repairs, cars_bought, resprays).
--
--   * Repair (shopRepair): stopped at a garage in a damaged car, U
--     (shopKey) pays shopRepairPerPoint per damage point (1 % of the car's
--     MaxDamage; the game's units are huge, vpbullet's max is 343750; at least
--     shopRepairMin) and vehCar:ClearDamage() fixes it all: the damage
--     amount (engine smoke, the wreck threshold), the texel / 3D body
--     damage and broken lights / parts (docs/lua-api-notes.md "Car damage").
--   * Buy a car (shopBuy): on foot at a garage, not wanted, the HUD shows a
--     car for sale ("Mustang GT $4500: U buy, N next"); N (shopNextKey)
--     shows the next of shopCars, U buys it. The player car is rebuilt as
--     that model at a clear spot on the garage's kerb (main.lua's
--     switchPlayerCar, the takeover path: the car you had is left parked
--     where it stood) and stays parked until you get in with E. Not a theft:
--     no crime, no cars_stolen.
--   * Respray (shopRespray): wanted, stopped at a garage in a car, and no
--     cop has seen you for shopResprayUnseen s (copsight's unseen time; no
--     chasing cop near when that isn't running), N pays shopResprayPrice:
--     the car gets the model's next paint and the wanted level drops one
--     star (the last one: the cops are called off as when you lose them,
--     lostBy "respray", not counted as an escape).
--
-- Refused with a HUD line: no cash ("Mustang GT $4500: you have $1200"),
-- wanted (buying), moving ("Stop at the garage first"), a chasing cop
-- within shopCopRange (repair, respray), seen too lately (respray), no
-- clear kerb spot (buying), nothing to repair.
--
-- (gta-money) every offer says what you have for it, "U: Mustang GT $4500 of
-- $12400", or what's missing, "Mustang GT $4500: $3375 short" (shopShowCash),
-- and before the cars come the upgrades you don't have yet (upgrades.lua).
--
-- main.lua: init (level start, with hooks), update (every frame, after
-- payoff.update).

local Sh = {}
local persist = require("scripts/ModtownMadness/persist")
local upgrades = require("scripts/ModtownMadness/upgrades")  -- (sold here too: gta-money)
local perks = require("scripts/ModtownMadness/perks")        -- (free repairs)
local hudline = require("scripts/ModtownMadness/hudline")  -- (drop a queued hint that no longer holds)

local cfg, log, H
local S = nil
local stats = { hints = 0, repairs = 0, bought = 0, resprays = 0, offers = 0, notHere = 0,
                refusedCash = 0, refusedWanted = 0, refusedSpeed = 0, refusedCops = 0, refusedSeen = 0,
                refusedRoom = 0, refusedNoDamage = 0, refusedNotWanted = 0, lastRepair = nil, lastBuy = nil,
                lastRespray = nil, lastRefusal = nil }

local function v(x, y, z) return Vector3(x, y, z) end
local function money(n) return string.format("$%d", math.floor((n or 0) + 0.5)) end
-- (gta-money) your cash as short as it goes: $12400, $123k
local function cashNow()
  local n = persist.cash()
  return n >= 100000 and string.format("$%dk", math.floor(n / 1000)) or money(n)
end
local function short(cost) return money(math.ceil(cost - persist.cash())) .. " short" end
-- "U: Mustang GT $4500 of $12400", or "Mustang GT $4500: $3375 short"
local function against(key, what, cost)
  if persist.cash() + 1e-6 < cost then return string.format("%s %s: %s", what:gsub("^%l", string.upper), money(cost), short(cost)) end
  return string.format("%s: %s %s of %s", key, what, money(cost), cashNow())
end
-- U without the cash (not the line that's up already)
local function tooDear(what, cost)
  if cfg.shopShowCash == false then return string.format("%s %s: you have %s", what, money(cost), money(persist.cash())) end
  return "Not enough: " .. short(cost)
end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function unit(a)
  local l = math.sqrt(a.x * a.x + a.z * a.z)
  if l < 1e-6 then return v(0, 0, 1) end
  return v(a.x / l, 0, a.z / l)
end
local function on() return cfg and cfg.shop and true or false end

-- (play-test 23) a shop hint waiting for line 1 whose condition is gone is
-- dropped, as the pay-off's is: "N: respray $750, one star less" showed
-- after the respray had taken the last star, and on foot 280 m off after a
-- bust (it had waited behind BUSTED). The one up stays.
local function dropHint(why)
  if cfg.shopHintFresh == false then return end
  local n = hudline.drop("shop")
  if n > 0 then
    stats.hintsDropped = (stats.hintsDropped or 0) + n
    log("shop: dropped %d queued hint(s) (%s)", n, why)
  end
end

local function hud(text, seconds, kind, key, now)
  if H and H.hud then H.hud(text, seconds or 3.0, kind, key, now) end
  if S then S.lastText, S.lastTextAt = text, S.t end
end

-- holds: (foot-polish) the refusal's reason, checked while it waits for
-- line 1; dropped once it's gone (hudline.when: "Lose the cops first"
-- came up after the stars were cleared, over the offer, gs_offer4)
local function refuse(kind, text, seconds, holds)
  stats[kind] = (stats[kind] or 0) + 1
  stats.lastRefusal = { kind = kind, text = text }
  log("shop: refused (%s): %s", kind, text)
  hud(text, seconds or 2.5, nil, holds and hudline.when("shop-" .. kind, holds) or nil)
end

-- the reasons, for refuse()
local function isWanted() return H.wanted() > 0 end
local function notWanted() return H.wanted() <= 0 end
local function tooFast() return not H.onFoot() and H.carSpeed() > (cfg.shopMaxSpeed or 2.0) end

-- the nearest garage within shopRadius, or nil (and the distance)
local function garageHere(here)
  local ok, list = pcall(function() return require("scripts/ModtownMadness/jobs").garages() end)
  if not ok or type(list) ~= "table" then return nil end
  local best, bd = nil, math.huge
  for _, g in ipairs(list) do
    local d = flat(here, g.pos)
    if d < bd then best, bd = g, d end
  end
  if best and bd <= (cfg.shopRadius or 15) then return best, bd end
  return nil, bd
end

local function copClose(here)
  local r = cfg.shopCopRange or 40
  local near = nil
  pcall(function()
    for i = 0, AIMAP.NumPolice - 1 do
      local cop = AIMAP:Police(i)
      if cop and cop.InPursuit then
        local d = cop.Car:GetICS():GetPosition():Dist(here)
        if d < r and (not near or d < near) then near = d end
      end
    end
  end)
  return near
end

-------------------------------------------------------------------------------
-- repair
-------------------------------------------------------------------------------
-- the car's damage in points (1 % of MaxDamage each), and the game's raw
-- DamageAmount / MaxDamage
local function damage()
  local ok, amount, max = pcall(function()
    local d = Player.Car.CarDamage
    return d.DamageAmount, d.MaxDamage
  end)
  if not ok or not amount or not max or max <= 0 then return 0, 0, 0 end
  return 100 * amount / max, amount, max
end

-- (play-test 22: whole points, rounded up, as config.lua says; the dollars
-- used to be rounded instead, 98.9 points $2472; shopRepairWholePoints false)
local function repairPrice(points)
  local per = (cfg.shopRepairPerPoint or 25) * perks.scale("repair")
  if per <= 0 then return 0 end
  if cfg.shopRepairWholePoints == false then return math.max(cfg.shopRepairMin or 0, math.ceil(points * per - 1e-6)) end
  return math.max(cfg.shopRepairMin or 0, math.ceil(points - 0.01) * per)  -- (the game's floats: 90.0004 is 90)
end

local function needsRepair()
  return cfg.shopRepair and damage() >= (cfg.shopRepairFrom or 0.5)
end

local function repair(g, here)
  if not cfg.shopRepair then return end
  local amount, raw, max = damage()
  if amount < (cfg.shopRepairFrom or 0.5) then
    return refuse("refusedNoDamage", cfg.shopNoDamageText or "Nothing to repair", nil,
                  function() return not H.onFoot() and damage() < (cfg.shopRepairFrom or 0.5) end)
  end
  if H.carSpeed() > (cfg.shopMaxSpeed or 2.0) then
    return refuse("refusedSpeed", "Stop at the garage first", nil, tooFast)
  end
  if H.wanted() > 0 and copClose(here) then
    return refuse("refusedCops", "Not with the cops this close", nil, function() return isWanted() and copClose(H.playerPos()) ~= nil end)
  end
  local cost = repairPrice(amount)
  if not persist.spend("repair", cost) then
    return refuse("refusedCash", tooDear("Repair", cost), 3.0)
  end
  local ok, err = pcall(function() Player.Car:ClearDamage() end)
  local after = damage()
  if after > 0.01 then
    -- (fallback: the damage node alone)
    pcall(function() Player.Car.CarDamage:Reset() end)
    after = damage()
  end
  stats.repairs = stats.repairs + 1
  stats.lastRepair = { garage = g.name, damage = amount, raw = raw, max = max, cost = cost, after = after, ok = ok,
                       err = not ok and tostring(err) or nil, cash = persist.cash(), t = S.t }
  log("shop: repaired at the %s garage: damage %.1f %% (%.0f of %.0f) -> %.2f %% for %s (ClearDamage %s); cash %s",
      g.name, amount, raw, max, after, money(cost), ok and "ok" or tostring(err), money(persist.cash()))
  dropHint("repaired")  -- (before the message that would send it back into the queue)
  hud(cost > 0 and string.format("Repaired: -%s", money(cost)) or "Repaired, on the house", 3.0)
  S.hintIn = cfg.shopHintEvery or 8.0
end

-------------------------------------------------------------------------------
-- buying a car
-------------------------------------------------------------------------------
-- (the upgrades first: { up = "nitro" })
local function carList()
  if not S or not cfg.upgrades then return cfg.shopCars or {} end
  if not S.list then
    S.list = {}
    for _, id in ipairs(upgrades.list()) do S.list[#S.list + 1] = { up = id } end
    for _, c in ipairs(cfg.shopCars or {}) do S.list[#S.list + 1] = c end
  end
  return S.list
end

local function offer(i)
  local list = carList()
  if #list == 0 then return nil end
  i = ((i - 1) % #list) + 1
  local c = list[i]
  if c.up then
    local label, price = upgrades.offer(c.up)
    return { index = i, up = c.up, basename = c.up, label = label or c.up, class = "upgrade", price = price or 0, owned = not label }
  end
  local basename, label, class = c[1] or c.basename, c[2] or c.label, c[3] or c.class
  local prices = cfg.shopClassPrice or {}
  local price = c.price or prices[class or ""] or prices.default or 3000
  if not label then
    pcall(function() label = VehicleList:GetVehicleInfo(basename).Description end)
  end
  return { index = i, basename = basename, label = label or basename, class = class, price = price }
end

-- (play-test 22) a car you have isn't offered: the one you drive (or left
-- parked to walk in), and your own (bought) car: from offer i on, the
-- first you don't have (i itself when you have them all). Right after
-- buying the Mustang the shop offered "Mustang GT $4500" again.
local function lower(s) return string.lower(tostring(s or "")) end
local function haveIt(basename)
  if cfg.shopSkipOwned == false then return false end
  local b = lower(basename)
  return (H.carModel and lower(H.carModel()) == b) or (H.homeCar and lower(H.homeCar()) == b)
end
local function firstNotOwned(i)
  local n = #carList()
  if n == 0 then return i end
  for k = 0, n - 1 do
    local j = ((i - 1 + k) % n) + 1
    local c = carList()[j]
    local have
    if c.up then have = upgrades.offer(c.up) == nil else have = haveIt(c[1] or c.basename) end
    if not have then return j end
  end
  return i
end

local function offerText(o)
  if cfg.shopShowCash ~= false then return against("U", o.label, o.price) end
  return string.format(cfg.shopOfferText or "%s %s: U buy, N next", o.label, money(o.price))
end

-- the number of paints a stock player car has (VehicleList Colors, one name
-- per "|"); nil when it isn't in the list (traffic models)
local function paints(basename)
  local n = nil
  pcall(function()
    local info = VehicleList:GetVehicleInfo(basename)
    local c = info and info.Colors
    if type(c) == "string" and c ~= "" then
      n = 0
      for part in (c .. "|"):gmatch("([^|]*)|") do
        if part:match("%S") then n = n + 1 end
      end
    end
  end)
  return (n and n > 0) and n or nil
end

local function driverSide()
  local s = cfg.carjackDriverSide or {}
  return s[H.city and H.city() or ""] or s.default or -1
end

-- cars near p (the player car, cars left parked, traffic, cops): the
-- nearest one's distance
local function nearestCar(p)
  local best = math.huge
  local function see(q) if q then local d = flat(p, q); if d < best then best = d end end end
  pcall(function() see(Player.Car:GetICS():GetPosition()) end)
  pcall(function()
    for _, e in ipairs(H.parked and H.parked() or {}) do see(e.car:GetICS():GetPosition()) end
  end)
  pcall(function()
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local amb = AIMAP:Vehicle(i)
      if amb and require("scripts/ModtownMadness/reactions").live(amb) then see(amb:GetMatrix():GetRow(3)) end
    end
  end)
  pcall(function()
    for i = 0, AIMAP.NumPolice - 1 do
      local cop = AIMAP:Police(i)
      if cop then see(cop.Car:GetICS():GetPosition()) end
    end
  end)
  return best
end

-- a clear spot on the garage's kerb, facing the way traffic drives on
-- that side: the car's matrix, or nil
local function kerbSpot(g, here)
  if not g.fwd or not g.walk then return nil end
  local u = unit(g.walk - g.pos)                 -- road -> pavement
  local d = unit(g.fwd)
  local right = v(-d.z, 0, d.x)
  local want = driverSide() < 0 and 1 or -1      -- sf: the kerb on your right; London: left
  if (right.x * u.x + right.z * u.z) * want < 0 then d = d * -1.0 end
  local world = require("scripts/ModtownMadness/world")
  local tried = {}
  for _, s in ipairs(cfg.shopKerbAhead or { 10 }) do
    local p = g.pos + d * s
    local hit = PHYS:Collide(p + v(0, 3, 0), p - v(0, 6, 0))
    local why = nil
    if not hit then why = "no ground"
    else
      p = v(p.x, hit.Point.y, p.z)
      local top = true
      pcall(function() top = world.onTopSurface(p) end)
      local near = nearestCar(p)
      if not top then why = "not the top surface"
      elseif near < (cfg.shopKerbClear or 6.5) then why = string.format("a car %.1f m off", near)
      elseif here and flat(p, here) < 3.0 then why = "you're standing there" end
    end
    tried[#tried + 1] = string.format("%+.0f m: %s", s, why or "clear")
    if not why then
      local r = v(-d.z, 0, d.x)
      local m = Matrix34(r.x, 0, r.z, 0, 1, 0, -d.x, 0, -d.z, p.x, p.y + 0.6, p.z)
      return m, s, table.concat(tried, "; ")
    end
  end
  return nil, nil, table.concat(tried, "; ")
end

local function sameOffer(a, b) return a ~= nil and a.index == b.index and a.label == b.label and a.price == b.price end

-- why "asked": U before it was on the line: up at once
local function showOffer(why)
  S.offer = firstNotOwned(S.offer or 1)
  local o = offer(S.offer)
  if not o then return end
  stats.offers = stats.offers + 1
  o.text, o.read = offerText(o), sameOffer(S.shown, o) and S.shown.read or 0
  S.shown = o
  log("shop: offer (%s) %d: %s '%s' (%s) %s", why, o.index, o.label, o.basename, tostring(o.class), money(o.price))
  hud(o.text, 4.0, why == "arrived" and "hint" or "event", "shop", why == "asked")
end

local function nextCar()
  if not cfg.shopBuy then return end
  if H.wanted() > 0 then return refuse("refusedWanted", cfg.shopWantedText or "Lose the cops first", nil, isWanted) end
  S.tellNext = false
  S.offer = (S.offer or 0) % math.max(1, #carList()) + 1
  showOffer("next")
  S.hintIn = cfg.shopHintEvery or 8.0
end

local function buy(g, here)
  if not cfg.shopBuy then return end
  if H.wanted() > 0 then return refuse("refusedWanted", cfg.shopWantedText or "Lose the cops first", nil, isWanted) end
  local o = offer(S.offer or 1)
  if not o then return end
  if o.up and o.owned or not o.up and haveIt(o.basename) then return showOffer("next") end  -- (you have that one: the next is shown instead)
  -- (not yet on the line: a second U right after a purchase bought the next
  -- offer, thousands of dollars, unseen)
  if not (sameOffer(S.shown, o) and S.shown.read >= (cfg.shopReadTime or 0.3)) then S.hintIn = cfg.shopHintEvery or 8.0; return showOffer("asked") end
  if persist.cash() + 1e-6 < o.price then
    return refuse("refusedCash", tooDear(o.label, o.price), 3.0)
  end
  if o.up then
    -- (marked first: spend saves the file)
    local text = upgrades.buy(o.up)
    persist.spend("upgrade", o.price)
    stats.upgrades = (stats.upgrades or 0) + 1
    log("shop: '%s' (%s) for %s at the %s garage; cash %s", o.up, o.label, money(o.price), g.name, money(persist.cash()))
    hud(text, 3.5, "event", "shop")
    S.offer, S.hintIn = firstNotOwned(S.offer or 1), cfg.shopHintEvery or 8.0
    return
  end
  if H.canDrive and not H.canDrive(o.basename) then
    return refuse("refusedRoom", string.format("No %s here today", o.label))
  end
  local m, along, tried = kerbSpot(g, here)
  if not m then
    log("shop: no clear kerb spot at the %s garage (%s)", g.name, tostring(tried))
    return refuse("refusedRoom", cfg.shopNoRoomText or "No room at the kerb: try again")
  end
  if not persist.spend("car", o.price) then
    return refuse("refusedCash", tooDear(o.label, o.price), 3.0)
  end
  local n = paints(o.basename)
  local variant = n and (math.random(n) - 1) or 0
  local old = H.keptCar and H.keptCar()
  local ok, err = pcall(H.buyCar, o.basename, variant, m)
  stats.bought = stats.bought + 1
  stats.lastBuy = { garage = g.name, basename = o.basename, label = o.label, price = o.price, variant = variant,
                    paints = n, along = along, pos = m:GetRow(3), ok = ok, err = not ok and tostring(err) or nil,
                    cash = persist.cash(), t = S.t }
  log("shop: bought '%s' (%s) for %s at the %s garage: at the kerb %+.0f m along (%s), paint %d of %s%s; cash %s",
      o.basename, o.label, money(o.price), g.name, along, tried, variant, tostring(n),
      ok and "" or (", ERROR " .. tostring(err)), money(persist.cash()))
  dropHint("bought")
  hud(string.format("Bought the %s: -%s", o.label, money(o.price)), 3.5)
  -- (one car a city is kept: say so, play-test 31)
  if old and lower(old) ~= lower(o.basename) then
    local label = H.carLabel(old) or "old car"
    local text = string.format("It replaces your %s", label)
    hud(#text <= 30 and text or "It replaces your old car", 3.0, "event", "shop-replaced")
  end
  S.offer = firstNotOwned(S.offer or 1)  -- (not the one you've just bought)
  S.hintIn = cfg.shopHintEvery or 8.0
end

-------------------------------------------------------------------------------
-- respray
-------------------------------------------------------------------------------
local function unseen()
  return H.unseenFor and H.unseenFor() or 0
end

local function respray(g, here)
  if not cfg.shopRespray then return end
  local stars = H.wanted()
  if stars <= 0 then return refuse("refusedNotWanted", cfg.shopNoHeatText or "No heat on this car", nil, notWanted) end
  if H.carSpeed() > (cfg.shopMaxSpeed or 2.0) then return refuse("refusedSpeed", "Stop at the garage first", nil, tooFast) end
  if copClose(here) then
    return refuse("refusedCops", "Not with the cops this close", nil, function() return isWanted() and copClose(H.playerPos()) ~= nil end)
  end
  local need, have = cfg.shopResprayUnseen or 10, unseen()
  if have < need then
    return refuse("refusedSeen", string.format("They saw you: wait %.0f s", math.max(1, math.ceil(need - have))), nil,
                  function() return isWanted() and unseen() < need end)
  end
  local cost = cfg.shopResprayPrice or 750
  if not persist.spend("respray", cost) then
    return refuse("refusedCash", tooDear("Respray", cost), 3.0)
  end
  local model = H.carModel and H.carModel() or ""
  local n = paints(model)
  local before, after = nil, nil
  pcall(function() before = Player.Car.Instance.Variant end)
  if n and n > 1 and before then
    pcall(function() Player.Car.Instance.Variant = (before + 1) % n end)
    pcall(function() after = Player.Car.Instance.Variant end)
    -- (play-test 22) your own car keeps the paint you paid for: a bust or
    -- wasted respawn rebuilds it in this paint, not the one it was bought in
    if after and H.repainted then pcall(H.repainted, model, after) end
  end
  dropHint("resprayed")  -- (the hint cut short by "Resprayed" would come back)
  local left = H.lowerStars(string.format(stars > 1 and "Resprayed: -%s, one star less" or "Resprayed: -%s, they lost you", money(cost)))
  stats.resprays = stats.resprays + 1
  stats.lastRespray = { garage = g.name, stars = stars, left = left, cost = cost, unseen = have, model = model,
                        paints = n, before = before, after = after, cash = persist.cash(), t = S.t }
  log("shop: respray at the %s garage: %d -> %d star(s) after %.1f s unseen, paint %s -> %s of %s, %s; cash %s",
      g.name, stars, left or -1, have, tostring(before), tostring(after), tostring(n), money(cost), money(persist.cash()))
  if S then S.lastText, S.lastTextAt = "respray", S.t end
  S.hintIn = cfg.shopHintEvery or 8.0
end

-------------------------------------------------------------------------------
-- hints
-------------------------------------------------------------------------------
local function hint(g)
  local stars = H.wanted()
  if H.onFoot() then
    if cfg.shopBuy and stars <= 0 then
      -- (no room for "N next" on the offer: said once a visit, after it)
      if S.tellNext == 2 and cfg.shopShowCash ~= false then
        S.tellNext = false
        hud(string.format("N: next offer (%d of %d)", S.offer or 1, #carList()), 3.0, "hint", "shop")
        return true
      end
      showOffer("arrived")
      if S.tellNext then S.tellNext = 2 end
      stats.hints = stats.hints + 1
      return true
    end
    return false
  end
  if H.carSpeed() > (cfg.shopMaxSpeed or 2.0) then return nil end  -- (when you've stopped)
  if stars > 0 then
    if cfg.shopRespray then
      -- (play-fixes-7, play-test 29) not when N would be refused for it:
      -- "N: respray $750, one star less" with $0 and a chasing cop 8-10 m
      -- off (then N: "Not with the cops this close"). With a cop close the
      -- hint waits (checked again in 0.5 s); without the cash, none (also
      -- checked again)
      if cfg.shopResprayHintCheck ~= false then
        local here = H.playerPos()
        if here and copClose(here) then stats.hintsHeld = (stats.hintsHeld or 0) + 1; return nil end
        if persist.cash() < (cfg.shopResprayPrice or 750) then
          if not S.poorLogged then S.poorLogged = true; log("shop: no respray hint: %s, it costs %s", money(persist.cash()), money(cfg.shopResprayPrice or 750)) end
          stats.hintsPoor = (stats.hintsPoor or 0) + 1
          return nil  -- (looked at again in 0.5 s: the hint once you have the cash)
        end
      end
      stats.hints = stats.hints + 1
      local cost = cfg.shopResprayPrice or 750
      hud(cfg.shopShowCash ~= false and string.format("N: lose a star, %s of %s", money(cost), cashNow())
          or string.format(cfg.shopResprayHintText or "N: respray %s, one star less", money(cost)), 3.0, "hint", "shop")
      log("shop: at the %s garage, wanted %d: respray hint (unseen %.1f s)", g.name, stars, unseen())
      return true
    end
    return false
  end
  if needsRepair() then
    local amount = damage()
    stats.hints = stats.hints + 1
    local cost = repairPrice(amount)
    hud(cost <= 0 and "U: repair, on the house" or cfg.shopShowCash ~= false and against("U", "repair", cost)
        or string.format(cfg.shopRepairHintText or "U: repair %s", money(cost)), 3.0, "hint", "shop")
    log("shop: at the %s garage: damage %.1f %%, repair hint %s", g.name, amount, money(repairPrice(amount)))
    return true
  end
  return false
end

-------------------------------------------------------------------------------
-- module interface
-------------------------------------------------------------------------------
function Sh.init(config, logger, hooks)
  cfg, log, H = config, logger, hooks
  S = { t = 0, at = nil, ctx = nil, hintIn = 0, offer = 1, shown = nil, lastText = nil, lastTextAt = nil }
end

function Sh.update(dt)
  if not S then return end
  S.t = S.t + dt
  local keyPay = persist.pressed(cfg.shopKey)
  local keyNext = persist.pressed(cfg.shopNextKey)
  if not on() then return end
  if H.respawning() or (H.busy and H.busy()) then
    if S.at or H.respawning() then dropHint("busted or busy") end
    S.at = nil; return
  end
  local here = H.playerPos()
  if not here then return end
  local g, d = garageHere(here)
  if not g then
    if S.at then dropHint("left the garage") end
    S.at = nil
    if (keyPay or keyNext) and not (H.atHome and H.atHome()) then  -- (home.lua's keys there)
      stats.notHere = stats.notHere + 1
      hud(cfg.shopNotHereText or "Only at a garage", 2.0, nil,
          hudline.when("shop-notHere", function() return H.playerPos() ~= nil and garageHere(H.playerPos()) == nil end))
    end
    return
  end
  local foot = H.onFoot()
  local ctx = (foot and "foot" or "car") .. (H.wanted() > 0 and "+wanted" or "")
  if S.at ~= g.name or S.ctx ~= ctx then
    -- arriving (or getting out / in, or wanted / not): the hint after a
    -- moment; while wanted after the pay-off's own (3 s)
    if S.at then dropHint("now " .. ctx) end
    S.at, S.ctx, S.tellNext, S.shown = g.name, ctx, foot, nil
    S.hintIn = (cfg.shopHintDelay or 1.0) + (H.wanted() > 0 and 2.5 or 0)
    log("shop: at the %s garage (%.1f m), %s", g.name, d, ctx)
  end
  if S.shown then
    local cur = hudline.state().cur
    if cur and cur.text == S.shown.text then S.shown.read = S.shown.read + dt end
  end
  S.hintIn = S.hintIn - dt
  if S.hintIn <= 0 and not keyPay and not keyNext then
    local shown = hint(g)
    S.hintIn = (shown == nil) and 0.5 or S.tellNext == 2 and shown and cfg.shopShowCash ~= false and 4.0 or (cfg.shopHintEvery or 8.0)
  end
  if keyNext then
    if foot then nextCar() else respray(g, here) end
  end
  if keyPay then
    if foot then buy(g, here) else repair(g, here) end
  end
end

-- tests and other mods
function Sh.stats() return stats end
function Sh.state() return S end
function Sh.offer(i) return offer(i or (S and S.offer) or 1) end
function Sh.repairPrice(amount) return repairPrice(amount or damage()) end
function Sh.paints(basename) return paints(basename) end
function Sh.kerbSpot(g, here) return kerbSpot(g, here) end

return Sh
