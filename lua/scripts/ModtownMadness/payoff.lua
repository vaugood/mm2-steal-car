-- Modtown Madness 2: something to spend the cash on (save-progress
-- branch): paying the cops off at a garage.
--
-- While you're wanted, at any of the car-order garages (cfg.carJobGarages,
-- within payoffRadius of its kerb, in a car going slower than
-- payoffMaxSpeed or on foot), press payoffKey (B): the garage's people
-- square it with the cops for payoffPerStar x your stars, and all the
-- stars go (main.lua's clearWanted: the cops are called off as when you
-- lose them; wantedStats.lostBy = "pay-off", so it isn't counted as an
-- escape). Arriving there shows the price; refused with a chasing cop
-- within payoffCopRange ("Not with the cops this close") or without the
-- cash ("Pay-off $1000: you have $300").
--
-- (Since gta-hud there is a bail as well: outcome.lua, cfg.bustFee.)
-- Chosen over a bail fee on BUSTED (losing a share of the cash): that is
-- a penalty, not a use, and it would make every bust scenario's result
-- depend on the cash. A pay-off is a choice the player makes, reuses the
-- garages that are already on the map and the wanted level's own "lost
-- them" path, and is one key. Switch: cfg.payoff. Hot orders and getaways
-- accept a pay-off as losing the cops (the garage takes a hot car once the
-- stars are gone, a getaway pays at its drop-off when you arrive clean).
--
-- At a garage that won't take your car order while you're wanted, line 1
-- used to take turns between this hint and the garage's "Lose the cops
-- first" (polish-release): now both say the one combined message,
-- payoffRefuseText ("Lose the cops or B: pay off $1000"): the hint here
-- when you're in the ordered car at its garage, and jobs.lua's refusal
-- through Y.refuseText(). payoffRefuseText = false: the old two messages.
--
-- main.lua: init (level start, with hooks), update (every frame).

local Y = {}
local persist = require("scripts/ModtownMadness/persist")
local hudline = require("scripts/ModtownMadness/hudline")  -- (drop a queued hint that no longer holds)

local cfg, log, H
local S = nil
local stats = { hints = 0, paid = 0, refusedCash = 0, refusedCops = 0, refusedSpeed = 0, notHere = 0, last = nil }

local function money(n) return string.format("$%d", math.floor((n or 0) + 0.5)) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function on() return cfg and cfg.payoff and true or false end

local function hud(text, seconds, kind, key)
  if H and H.hud then H.hud(text, seconds or 3.0, kind, key) end
  if S then S.lastText = text end
end

-- the nearest garage within payoffRadius, or nil (and the nearest distance)
local function garageHere(here)
  local ok, list = pcall(function() return require("scripts/ModtownMadness/jobs").garages() end)
  if not ok or type(list) ~= "table" then return nil end
  local best, bd = nil, math.huge
  for _, g in ipairs(list) do
    local d = flat(here, g.pos)
    if d < bd then best, bd = g, d end
  end
  if best and bd <= (cfg.payoffRadius or 15) then return best, bd end
  return nil, bd
end

-- a chasing cop within payoffCopRange of `here`: its distance, or nil
local function copClose(here)
  local r = cfg.payoffCopRange or 40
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

local perks = require("scripts/ModtownMadness/perks")  -- (getaways done: cheaper)
local function price(stars) return math.floor(stars * (cfg.payoffPerStar or 500) * perks.scale("payoff") + 0.5) end

-- the combined message, or nil (switched off)
local function combined(cost)
  local f = cfg.payoffRefuseText
  if f == false then return nil end
  return string.format(f or "Lose the cops or B: pay off %s", money(cost))
end

-- jobs.lua, at a garage that refuses your car order while you're wanted:
-- the message to show instead of "Lose the cops first" when a pay-off is
-- on offer right here (nil: none). It also restarts the hint's own timer,
-- so the two don't take turns on line 1.
function Y.refuseText()
  if not S or not on() or not S.at or not S.cost then return nil end
  -- (play-fixes-8) not offered when you can't pay it: "Lose the cops first"
  if cfg.payoffHintCheck ~= false and persist.cash() < S.cost then return nil end
  local t = combined(S.cost)
  if not t then return nil end
  S.hintIn = cfg.payoffHintEvery or 8.0
  S.lastText = t
  stats.combined = (stats.combined or 0) + 1
  return t
end

function Y.init(config, logger, hooks)
  cfg, log, H = config, logger, hooks
  S = { t = 0, at = nil, hintIn = 0, lastText = nil }
end

function Y.update(dt)
  if not S then return end
  S.t = S.t + dt
  local key = persist.pressed(cfg.payoffKey)
  if not on() then return end
  local stars = H.wanted()
  if stars <= 0 or H.respawning() then
    if S.at and cfg.payoffHintFresh ~= false then hudline.drop("payoff") end  -- (no stale price after the stars)
    S.at, S.cost = nil, nil; return
  end
  local here = H.playerPos()
  if not here then return end
  local g, d = garageHere(here)
  if not g then
    if S.at then
      if cfg.payoffHintFresh ~= false then hudline.drop("payoff") end
      S.at, S.cost = nil, nil
    end
    if key then
      stats.notHere = stats.notHere + 1
      hud(cfg.payoffNotHereText or "Pay-offs only at a garage", 2.5, nil, hudline.when("payoff-notHere", function()
        return H.wanted() > 0 and H.playerPos() ~= nil and garageHere(H.playerPos()) == nil end))
    end
    return
  end
  local cost = price(stars)
  S.cost = cost
  -- arriving (and every payoffHintEvery s while you stay): the price
  S.hintIn = S.hintIn - dt
  -- (play-test 22) the stars changed since the hint was posted: post it
  -- again with the new price. It replaces the old one, up or still waiting
  -- for the line (it was shown "$500" with 2 stars after 3.5 s in the queue).
  local stale = cfg.payoffHintFresh ~= false and S.hintCost and S.hintCost ~= cost and S.at == g.name
  -- (play-fixes-8, play-test 30) no hint you can't afford: "B: pay off the
  -- cops ($1000)" with $0 (then B: "Pay-off $1000: you have $0"), while the
  -- shop's respray hint was already hidden without the cash. Looked at
  -- again every payoffPoorEvery s, so it shows once you have the cash.
  -- payoffHintCheck false: always shown (the old way)
  if (S.at ~= g.name or S.hintIn <= 0 or stale) and cfg.payoffHintCheck ~= false and persist.cash() < cost then
    if S.at ~= g.name or S.poorCost ~= cost then
      log("pay-off: at the %s garage, %d star(s): no hint, %s needed, %s in hand", g.name, stars, money(cost), money(persist.cash()))
      if S.at == g.name then hudline.drop("payoff") end  -- (a queued price you can no longer pay)
    end
    stats.hintsPoor = (stats.hintsPoor or 0) + 1
    S.at, S.hintIn, S.hintCost, S.poorCost = g.name, cfg.payoffPoorEvery or 0.5, nil, cost
  elseif S.at ~= g.name or S.hintIn <= 0 or stale then
    S.poorCost = nil
    if stale then stats.repriced = (stats.repriced or 0) + 1 end
    S.at, S.hintIn, S.hintCost = g.name, cfg.payoffHintEvery or 8.0, cost
    stats.hints = stats.hints + 1
    -- (in the ordered car at its garage, which won't take it while you're
    -- wanted: the same message as its refusal)
    local okJ, wants = pcall(function() return require("scripts/ModtownMadness/jobs").orderCarAt(g) end)
    local text = okJ and wants and combined(cost) or nil
    hud(text or string.format(cfg.payoffHintText or "B: pay off the cops (%s)", money(cost)), 3.0, "hint", "payoff")
    log("pay-off: at the %s garage (%.1f m), %d star(s): %s; cash %s", g.name, d, stars, money(cost), money(persist.cash()))
  end
  if not key then return end
  local speed = H.onFoot() and 0 or H.carSpeed()
  if speed > (cfg.payoffMaxSpeed or 2.0) then
    stats.refusedSpeed = stats.refusedSpeed + 1
    -- (foot-polish: these refusals are dropped while they wait for line 1
    -- once they no longer hold, the stars gone or stopped; hudline.when)
    hud("Stop at the garage first", 2.5, nil, hudline.when("payoff-speed", function()
      return H.wanted() > 0 and not H.onFoot() and H.carSpeed() > (cfg.payoffMaxSpeed or 2.0) end))
    return
  end
  local cop = copClose(here)
  if cop then
    stats.refusedCops = stats.refusedCops + 1
    log("pay-off refused: a chasing cop %.0f m away", cop)
    hud(cfg.payoffCopsText or "Not with the cops this close", 2.5, nil, hudline.when("payoff-cops", function()
      return H.wanted() > 0 and H.playerPos() ~= nil and copClose(H.playerPos()) ~= nil end))
    return
  end
  if not persist.spend("payoff", cost) then
    stats.refusedCash = stats.refusedCash + 1
    log("pay-off refused: %s needed, %s in hand", money(cost), money(persist.cash()))
    hud(string.format("Pay-off %s: you have %s", money(cost), money(persist.cash())), 3.0)
    return
  end
  stats.paid = stats.paid + 1
  stats.last = { garage = g.name, stars = stars, cost = cost, cash = persist.cash(), t = S.t }
  log("pay-off: %d star(s) for %s at the %s garage; cash %s", stars, money(cost), g.name, money(persist.cash()))
  H.payOff(string.format("Paid off the cops: -%s", money(cost)))
  S.at = nil
  if S then S.lastText = string.format("Paid off the cops: -%s", money(cost)) end
end

-- you're at a garage whose price you can pay (heat.lua leaves line 1 to it)
function Y.offering() return S ~= nil and S.at ~= nil and S.hintCost ~= nil end

-- tests and other mods
function Y.stats() return stats end
function Y.state() return S end
function Y.price(stars) return price(stars) end

return Y
