-- Modtown Madness 2: police work (police-work branch).
--
-- In a police car, no stars, the siren on (sirenKey, siren.lua): you're on
-- duty, and a call comes in: a suspect, a traffic car some way off
-- (quarry.lua: it's marked, on the HUD map and on line 2). Within
-- policeFleeAt m it runs. Shoot it, ram it or box it in until it stops (or
-- let it crash with you behind it):
-- policePay, policePayStep more for each one in a row (at most policePayMax),
-- and the next call after policeNextDelay s. One that gets away pays
-- nothing; the row goes on. Off duty the row ends: the siren off, out of
-- the car, stars, busted, wasted, a mission started. Out of the car within
-- policeFootNear m of the suspect you have policeFootTime s: stop it on
-- foot, or get back in and put the siren on again.
-- Ramming or shooting the suspect is no crime (it isn't a traffic car any
-- more); everything else you do still is.
-- On duty the other jobs make no offers, as while a mission runs.
--
-- jobs.lua calls init / update / lineText / mapTarget / respawning / stop.

local P = {}
local K = require("scripts/ModtownMadness/jobkit")
local hudline = require("scripts/ModtownMadness/hudline")
local career = require("scripts/ModtownMadness/persist")
local siren = require("scripts/ModtownMadness/siren")
local quarry = require("scripts/ModtownMadness/quarry")

local cfg, log, H, session, hud
local S = nil

local function on() return cfg and cfg.carJobs and cfg.policeWork and true or false end

function P.init(config, logger, hooks, sessionTable, hudFn)
  cfg, log, H, session, hud = config, logger, hooks, sessionTable, hudFn
  S = { t = 0, duty = false, call = nil, row = 0, earned = 0, nextIn = 0, lineDirty = false,
        stats = { calls = 0, stopped = 0, gone = 0, ended = 0, mapDraws = 0 } }
end

function P.pay(row)
  return math.min(cfg.policePayMax or 1000, (cfg.policePay or 250) + (cfg.policePayStep or 75) * (row - 1))
end

-- the longest of these that fits line 1
local function first(list)
  local max = hudline.lineMax(cfg.jobLineMax or 40)
  for _, t in ipairs(list) do if #t <= max then return t end end
  return list[#list]
end

local function call()
  local c = quarry.pick()
  if not c then
    S.nextIn = 3.0
    if not S.quietSaid then S.quietSaid = true; hud("All quiet. Keep driving", 3.0, "info", "police") end
    return
  end
  S.quietSaid = nil
  S.stats.calls = S.stats.calls + 1
  S.call = { n = S.stats.calls, label = c.label, model = c.model, at = S.t, pay = P.pay(S.row + 1) }
  S.lineDirty = true
  log("police: call #%d: a '%s', %.0f m off, pays %s", S.call.n, c.model, quarry.dist(), K.money(S.call.pay))
  local name = c.label:sub(1, 1):upper() .. c.label:sub(2)
  hud(first({ string.format("Suspect: %s (%s)", name, K.money(S.call.pay)), "Suspect: " .. name, name }), 4.0, nil, "police")
end

local function offDuty(why, text)
  local had = S.call ~= nil
  if had then quarry.release() end
  if S.duty then log("police: off duty (%s), %d in a row, %s", why, S.row, K.money(S.earned)) end
  S.stats.ended = S.stats.ended + 1
  if text and S.row > 0 then
    text = first({ string.format("Off duty: %d stopped, %s", S.row, K.money(S.earned)), "Off duty: " .. K.money(S.earned) })
  elseif not had then text = nil end
  if text then hud(text, 3.0, "info", "police") end
  S.duty, S.call, S.row, S.earned, S.lineDirty, S.lastWhy, S.quietSaid = false, nil, 0, 0, true, why, nil
  S.footLeft = nil
end

local function finish(text)
  quarry.release()
  S.call, S.nextIn, S.lineDirty = nil, cfg.policeNextDelay or 6.0, true
  hud(text, 4.0, nil, "police")
end

local function updateCall()
  local c = S.call
  local st = quarry.state()
  if st == "stopped" then
    S.row = S.row + 1
    S.earned = S.earned + c.pay
    S.stats.stopped = S.stats.stopped + 1
    session.cash = session.cash + c.pay
    S.paid = { n = c.n, pay = c.pay, row = S.row, why = quarry.why(), after = S.t - c.at }
    log("police: call #%d done (%s) after %.0f s: %s, %d in a row", c.n, tostring(quarry.why()), S.t - c.at, K.money(c.pay), S.row)
    career.earn("police", c.pay)
    finish(S.row > 1 and string.format("Got them! %s (%d in a row)", K.money(c.pay), S.row) or "Got them! " .. K.money(c.pay))
  elseif st == "gone" or st == "none" then
    S.stats.gone = S.stats.gone + 1
    log("police: call #%d: got away (%s) after %.0f s", c.n, tostring(quarry.why()), S.t - c.at)
    finish("Suspect got away")
  elseif not quarry.fleeing() then
    if quarry.dist() < (cfg.policeFleeAt or 70) then
      if quarry.flee("your siren") then S.lineDirty = true; hud("They're running! Stop them", 3.0, nil, "police") end
    end
  elseif not c.ran then c.ran = true; S.lineDirty = true end
end

-- busy: another job is running (a getaway, a mission)
function P.update(dt, busy)
  if not S then return end
  S.t = S.t + dt
  -- out of the car by the suspect: a while to stop it on foot, or to get back in and G
  if H.onFoot() and S.call and not S.footLeft and (quarry.dist() or 1e9) < cfg.policeFootNear then S.footLeft = cfg.policeFootTime end
  if S.footLeft then
    S.footLeft = S.footLeft - dt
    if S.footLeft <= 0 or siren.isOn() and not H.onFoot() then S.footLeft = nil end
  end
  local why, text
  if not on() then why = "switched off"
  elseif S.footLeft then if H.wanted() > 0 then why = "wanted" elseif busy then why = "another job" end
  elseif H.onFoot() then why, text = "out of the car", "Call dropped"
  elseif not siren.isOn() then why, text = "siren off", "Call dropped"
  elseif H.wanted() > 0 then why = "wanted"
  elseif busy then why = "another job" end
  if why then
    if S.duty then offDuty(why, text) end
    return
  end
  if not S.duty then
    S.duty, S.nextIn, S.lineDirty = true, cfg.policeCallDelay or 1.5, true
    log("police: on duty in '%s'", tostring(H.carModel()))
  end
  if S.call then updateCall() return end
  if S.footLeft then return end  -- (no new call before you're back)
  S.nextIn = S.nextIn - dt
  if S.nextIn <= 0 then call() end
end

-- on duty: no offers from the other jobs
function P.active() return S ~= nil and S.duty end

function P.lineText(here, place, direction)
  if not P.active() then return nil end
  local c = S.call
  if not c then return S.row > 0 and string.format("On duty: %d stopped, %s", S.row, K.money(S.earned)) or "On duty: waiting for a call" end
  local p = quarry.pos()
  if not p or quarry.state() == "gone" then return "Suspect got away" end
  local d = quarry.dist()
  if d < (cfg.policeLineNear or 120) then
    local w = direction(p)
    return string.format("Suspect: %d m%s", math.floor(d / 5 + 0.5) * 5, w and " " .. w or "")
  end
  return place(quarry.navTarget(), "", "Suspect")
end

function P.takeLineRefresh()
  if not S or not S.duty then
    if S and S.lineDirty then S.lineDirty = false return true end
    return false
  end
  -- (a moving target: the near line often)
  if S.lineDirty or (S.call and S.t - (S.lineAt or 0) > 0.2 and (quarry.dist() or 1e9) < (cfg.policeLineNear or 120)) then
    S.lineDirty, S.lineAt = false, S.t
    return true
  end
  return false
end

function P.mapTarget() return S and S.call and quarry.mapTarget() or nil end
function P.countDraw() if S then S.stats.mapDraws = S.stats.mapDraws + 1 end end
-- a mission starts, busted, wasted
function P.withdraw(why) if S and S.duty then offDuty(why or "withdrawn") end end
function P.respawning(kind) P.withdraw(kind) end
function P.stop()
  if S and S.call then quarry.release() end
  S = nil
end

-- tests
function P.state() return S end
P.quarry = quarry

return P
