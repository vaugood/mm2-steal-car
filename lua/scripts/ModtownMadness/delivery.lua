-- Modtown Madness 2: fragile deliveries (job-types branch).
--
-- Driving a delivery-type vehicle (cfg.deliveryModels: sf's delivery
-- truck and van, the box truck, London's lorry), cargo is offered a few
-- seconds later at a kerb 40-250 m ahead ("Cargo waiting 120 m ahead",
-- HUD line 2; an orange map triangle). Stop there (within
-- deliveryPickupRadius) and wait deliveryLoadTime s ("Loading cargo...";
-- drive off and it stops). Then the drop-off: a kerb deliveryMin..Max m
-- off ("Fragile 100%: drop-off 640 m ahead right"). The cargo's condition
-- is 100 % less the damage the vehicle takes after loading as a share of
-- deliveryDamageLimit (damage = DamageAmount / MaxDamage): the pay falls
-- with it, and at 0 % the cargo is smashed and the job fails. Stop at the
-- drop-off: paid (deliveryBase + deliveryPerKm x the road distance,
-- roads.lua) x the condition. The drop-off won't take it while you're
-- wanted ("Lose the cops first"). Leaving the vehicle loses the job.
--
-- jobs.lua drives it like taxi.lua: init / update / lineText / mapTarget /
-- stop; it shares the session total and HUD line 2. Tunables delivery* in
-- config.lua; `deliveries = false` turns it off.

local D = {}
local K = require("scripts/ModtownMadness/jobkit")
local roads = require("scripts/ModtownMadness/roads")
local hudline = require("scripts/ModtownMadness/hudline") -- (a refusal dropped once it no longer holds)

local cfg, log, H, session, rnd, hud
local S = nil
local flat, money = K.flat, K.money

local function on() return cfg and cfg.carJobs and cfg.deliveries and true or false end

local function isDeliveryCar(model)
  return model and cfg.deliveryModels and cfg.deliveryModels[string.lower(tostring(model))] and true or false
end

-- the cargo's condition 0..1 from the damage since loading
local function condition(j)
  local dmg = math.max(0, K.carDamage() - (j.dmg0 or 0))
  local limit = cfg.deliveryDamageLimit or 0.2
  return math.max(0, 1 - dmg / limit), dmg
end

local function endJob(why, text)
  local j = S.job
  if not j then return end
  S.job = nil
  S.nextIn = cfg.deliveryNextDelay or 5.0
  S.last = { n = j.n, why = why, phase = j.phase, text = text }
  S.lineDirty = true
  if why ~= "paid" then
    if j.phase == "loaded" then
      S.stats.failed = S.stats.failed + 1
      session.deliveriesFailed = (session.deliveriesFailed or 0) + 1
    else
      S.stats.dropped = S.stats.dropped + 1
    end
    log("delivery #%d %s (%s)", j.n, why, j.phase)
  end
  if text then hud(text, 3.0) end
end

local function makeOffer()
  local s = K.spotAhead(H, cfg.deliveryOfferAhead or 120, cfg.deliveryOfferMin or 40, cfg.deliveryOfferMax or 250)
  if not s then return false end
  local c = H.playerPos()
  S.jobs = S.jobs + 1
  S.job = { n = S.jobs, phase = "offer", spot = s, offeredAt = S.t, model = string.lower(tostring(H.carModel())) }
  S.stats.offers = S.stats.offers + 1
  log("delivery #%d offered: cargo at %.1f, %.1f, %.1f (%.0f m from you, in a '%s')", S.jobs, s.kerb.x, s.kerb.y, s.kerb.z,
      flat(s.kerb, c), S.job.model)
  hud(cfg.deliveryOfferText or "Fragile cargo to deliver: pick it up", 3.0)
  S.lineDirty = true
  return true
end

local function pay(j)
  local cond, dmg = condition(j)
  local straight = flat(j.loadPos, j.dest.kerb)
  local dist = j.route or straight
  local base = math.floor((cfg.deliveryBase or 200) + (cfg.deliveryPerKm or 800) * dist / 1000 + 0.5)
  local cut = math.floor(base * (1 - cond) + 0.5)
  local p = base - cut
  session.cash = session.cash + p
  require("scripts/ModtownMadness/persist").earn("delivery", p)  -- (kept between sessions)
  session.deliveries = (session.deliveries or 0) + 1
  S.stats.paid = S.stats.paid + 1
  S.paid = { n = j.n, dist = dist, straight = straight, by = j.routeBy, base = base, damage = dmg, condition = cond, cut = cut,
             pay = p, total = session.cash, elapsed = S.t - j.loadedAt }
  log("delivery #%d paid: %.0f m (%s; straight %.0f m), base %s, damage %.1f %% since loading (cargo %.0f %%): -%s, paid %s; total %s",
      j.n, dist, j.routeBy, straight, money(base), dmg * 100, cond * 100, money(cut), money(p), money(session.cash))
  endJob("paid", cut > 0 and string.format("Delivered! %s (-%s damage)", money(p), money(cut))
                 or string.format("Delivered! %s", money(p)))
end

local function updateJob(dt, here, inTruck)
  local j = S.job
  if not inTruck then
    return endJob("left the vehicle", j.phase == "loaded" and (cfg.deliveryLostText or "Delivery lost: you left the vehicle") or nil)
  end
  local speed = H.carSpeed()
  if j.phase == "offer" then
    local d = flat(here, j.spot.kerb)
    if S.t - j.offeredAt > (cfg.deliveryOfferTime or 120) or d > (cfg.deliveryOfferDrop or 400) then
      return endJob("gave up", "The cargo went with someone else")
    end
    if H.wanted() > 0 then return endJob("wanted", "Cargo pick-up off: cops!") end
    local near = d < (cfg.deliveryPickupRadius or 10) and math.abs(here.y - j.spot.kerb.y) < 4
    if not near then j.still = 0 end
    if near and K.stoppedFor(j, dt, speed, cfg.deliveryStopSpeed or 0.8, cfg.deliveryStopTime or 0.6) then
      j.phase, j.loadStart, j.stopPos, j.still = "loading", S.t, here, 0
      S.stats.loading = S.stats.loading + 1
      log("delivery #%d loading (%.1f m from the spot)", j.n, d)
      S.lineDirty = true
    end
  elseif j.phase == "loading" then
    if flat(here, j.stopPos) > 3.0 then
      j.phase, j.still = "offer", 0
      log("delivery #%d: drove off while loading", j.n)
      hud("Wait for the loading", 2.0)
      S.lineDirty = true
      return
    end
    if S.t - j.loadStart >= (cfg.deliveryLoadTime or 2.5) then
      j.dest = K.destination(H, rnd, here, cfg.deliveryMin or 400, cfg.deliveryMax or 1400, cfg.deliveryDestTries or 8,
                         cfg.jobDestSnapMax or 200)
      if not j.dest then return endJob("no drop-off", "Delivery: never mind") end
      j.phase, j.loadedAt, j.loadPos, j.dmg0, j.warnedAt = "loaded", S.t, here, K.carDamage(), 1.0
      local straight = flat(here, j.dest.kerb)
      j.route, j.routeBy = nil, "straight"
      if cfg.deliveryRoad ~= false then
        local rd, info = roads.distance(here, j.dest.kerb, roads.carHeading())
        if rd then j.route, j.routeBy = rd, "road"
        else log("delivery: no road distance (%s): paid by the straight line", tostring(info and info.why)) end
      end
      S.stats.loaded = S.stats.loaded + 1
      log("delivery #%d loaded (damage %.1f %%); drop-off at %.1f, %.1f, %.1f, %.0f m (try %d; by road %s)", j.n, j.dmg0 * 100,
          j.dest.kerb.x, j.dest.kerb.y, j.dest.kerb.z, straight, j.dest.tries or 0,
          j.route and string.format("%.0f m", j.route) or "-")
      hud(string.format("Fragile! Drop-off %.0f m", j.route or straight), 3.0)
      S.lineDirty = true
    end
  elseif j.phase == "loaded" then
    local cond, dmg = condition(j)
    if cond <= 0 then
      log("delivery #%d: cargo smashed (damage %.1f %% since loading, limit %.1f %%)", j.n, dmg * 100,
          (cfg.deliveryDamageLimit or 0.2) * 100)
      j.smashed = dmg
      S.smashed = { n = j.n, damage = dmg }
      return endJob("smashed", cfg.deliverySmashedText or "Cargo smashed! Delivery failed")
    end
    -- a word when it takes a knock
    if j.warnedAt - cond >= (cfg.deliveryWarnStep or 0.1) then
      j.warnedAt = cond
      S.stats.knocks = S.stats.knocks + 1
      hud(string.format("Careful! Cargo %d%%", math.floor(cond * 100 + 0.5)), 2.0, "info", "cargo")
      S.lineDirty = true
    end
    local d = flat(here, j.dest.kerb)
    local inside = d < (cfg.deliveryDropRadius or 12) and math.abs(here.y - j.dest.kerb.y) < 4
    if inside ~= j.inZone then
      j.inZone = inside
      if inside then log("delivery #%d: at the drop-off (%.1f m)", j.n, d) end
    end
    if not inside then j.still = 0 return end
    if not K.stoppedFor(j, dt, speed, cfg.deliveryStopSpeed or 0.8, cfg.deliveryStopTime or 0.6) then return end
    if H.wanted() > 0 then
      if not j.refusedAt or S.t - j.refusedAt >= (cfg.carJobRefuseRepeat or 4.0) then
        j.refusedAt = S.t
        S.stats.refused = S.stats.refused + 1
        log("delivery #%d: refused, wanted %d", j.n, H.wanted())
        hud(cfg.carJobRefuseText or "Lose the cops first", 3.0, nil, hudline.when("job-wanted", function() return H.wanted() > 0 end))
      end
      return
    end
    j.dropDist = d
    pay(j)
  end
end

-------------------------------------------------------------------------------
-- module interface (jobs.lua)
-------------------------------------------------------------------------------
function D.init(config, logger, hooks, sessionTable, rndFn, hudFn)
  cfg, log, H, session, rnd, hud = config, logger, hooks, sessionTable, rndFn, hudFn
  S = { t = 0, job = nil, jobs = 0, nextIn = cfg.deliveryFirstDelay or 3.0, lineDirty = false,
        stats = { offers = 0, loading = 0, loaded = 0, paid = 0, failed = 0, dropped = 0, refused = 0, knocks = 0, mapDraws = 0 } }
end

-- blocked: another job is running (no new offer)
function D.update(dt, here, blocked)
  if not S then return end
  S.t = S.t + dt
  if not on() then
    if S.job then endJob("switched off", nil) end
    return
  end
  local inTruck = not H.onFoot() and isDeliveryCar(H.carModel())
  if S.job then
    local ok, err = pcall(updateJob, dt, here, inTruck)
    if not ok then log("delivery: error: %s", tostring(err)); S.err = tostring(err); S.job = nil end
    return
  end
  if not inTruck or H.wanted() > 0 or blocked then
    S.nextIn = math.max(S.nextIn, cfg.deliveryFirstDelay or 3.0)
    return
  end
  S.nextIn = S.nextIn - dt
  if S.nextIn <= 0 then
    local ok, made = pcall(makeOffer)
    if not ok then log("delivery: offer error: %s", tostring(made)); S.err = tostring(made) end
    if not (ok and made) then S.nextIn = 2.0 end
  end
end

-- HUD line 2 (nil: no job)
function D.lineText(here, place)
  local j = S and S.job
  if not j then return nil end
  if j.phase == "loading" then return cfg.deliveryLoadingText or "Loading cargo..." end
  local target = j.phase == "offer" and j.spot.kerb or j.dest.kerb
  local d = flat(here, target)
  if j.phase == "offer" then
    if d < (cfg.deliveryPickupRadius or 10) then return "Cargo: stop here" end
    return place(target, "", "Cargo waiting")
  end
  local cond = math.floor(condition(j) * 100 + 0.5)
  if d < (cfg.deliveryDropRadius or 12) then return string.format("Fragile %d%%: stop here", cond) end
  -- (loose-ends) a long route line dropped "Fragile 75%: " and the
  -- condition with it; jobLineKeepCargo keeps "75%: " on the line instead
  local keep = cfg.jobLineKeepCargo ~= false and string.format("%d%%: ", cond) or nil
  return place(target, string.format("Fragile %d%%: ", cond), "drop-off", nil, keep)
end

function D.takeLineRefresh()
  if S and S.lineDirty then S.lineDirty = false return true end
  return false
end

function D.withdraw() if S and S.job then endJob("withdrawn", nil) end end

-- cargo loading or aboard (the garage won't take the vehicle then)
function D.busy() return S and S.job and S.job.phase ~= "offer" or false end
function D.active() return S and S.job ~= nil or false end

function D.mapTarget()
  local j = S and S.job
  if not j then return nil end
  if j.phase == "loaded" then return j.dest.kerb end
  return j.spot.kerb
end
function D.countDraw() if S then S.stats.mapDraws = S.stats.mapDraws + 1 end end

function D.stop() S = nil end

-- tests
function D.state()
  if not S then return nil end
  local j = S.job
  return { job = j, phase = j and j.phase, stats = S.stats, paid = S.paid, last = S.last, nextIn = S.nextIn, err = S.err,
           smashed = S.smashed, condition = j and j.phase == "loaded" and condition(j) or nil }
end
function D.isDeliveryCar(model) return isDeliveryCar(model) end

return D
