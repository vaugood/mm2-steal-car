-- Modtown Madness 2: "lose the tail" getaway jobs (job-types branch).
--
-- In any car, not wanted and on no other job, a getaway job is offered
-- every so often at a kerb 60-250 m ahead ("Getaway job 150 m ahead left",
-- HUD line 2, taking turns with the car order's line; a cyan map
-- triangle). Stop there in a car: the job starts with getawayStars (2-3)
-- stars at once ("Getaway! Lose the cops, then the drop-off") and a
-- drop-off getawayMin..Max m off (on the map; HUD line 2 after the stars:
-- "WANTED ***-- drop-off 640 m ahead"). The rule: you're paid only if you
-- arrive with no stars. Lose the cops anywhere on the way (or at the
-- drop-off itself: while you're wanted it refuses, "Lose the cops first",
-- and pays once you've lost them). Stop at the drop-off (in a car, or on
-- foot) with no stars: paid getawayBase + getawayPerKm x the road
-- distance (roads.lua) + getawayPerStar x the stars you started with.
-- Busted or wasted fails it, and so does taking longer than getawayTime.
-- Changing cars on the way is fine.
--
-- jobs.lua drives it: init / update / lineText / wantedText / mapTarget /
-- stop. Tunables getaway* in config.lua; `getaways = false` turns it off.

local G = {}
local K = require("scripts/ModtownMadness/jobkit")
local roads = require("scripts/ModtownMadness/roads")
local hudline = require("scripts/ModtownMadness/hudline") -- (a refusal dropped once it no longer holds)

local cfg, log, H, session, rnd, hud
local S = nil
local flat, money = K.flat, K.money

local function on() return cfg and cfg.carJobs and cfg.getaways and true or false end

-- (play-fixes-6, play-test 27) how close to the contact's kerb a stop
-- starts the job: getawayPickupReach (London: stopped in the lane 10-12 m
-- from it, beside you, nothing happened), else getawayPickupRadius
function G.pickupRadius()
  return tonumber(cfg.getawayPickupReach) or cfg.getawayPickupRadius or 10
end

local function endJob(why, text)
  local j = S.job
  if not j then return end
  S.job = nil
  S.nextIn = cfg.getawayNextDelay or 45.0
  S.last = { n = j.n, why = why, phase = j.phase, text = text, t = S.t }
  S.lineDirty = true
  if why ~= "paid" then
    if j.phase == "run" then
      S.stats.failed = S.stats.failed + 1
      session.getawaysFailed = (session.getawaysFailed or 0) + 1
    else
      S.stats.dropped = S.stats.dropped + 1
    end
    log("getaway #%d %s (%s)", j.n, why, j.phase)
  end
  if text then hud(text, 3.0) end
end

local function makeOffer()
  local s = K.spotAhead(H, cfg.getawayOfferAhead or 150, cfg.getawayOfferMin or 60, cfg.getawayOfferMax or 250)
  if not s then return false end
  S.jobs = S.jobs + 1
  S.job = { n = S.jobs, phase = "offer", spot = s, offeredAt = S.t }
  S.stats.offers = S.stats.offers + 1
  log("getaway #%d offered at %.1f, %.1f, %.1f (%.0f m from you)", S.jobs, s.kerb.x, s.kerb.y, s.kerb.z, flat(s.kerb, H.playerPos()))
  hud(cfg.getawayOfferText or "Getaway job: meet the contact", 3.0)
  S.lineDirty = true
  return true
end

local function start(j, here)
  j.dest = K.destination(H, rnd, here, cfg.getawayMin or 600, cfg.getawayMax or 1500, cfg.getawayDestTries or 8,
                         cfg.jobDestSnapMax or 200)
  if not j.dest then return endJob("no drop-off", "Getaway: never mind") end
  local lo, hi = (cfg.getawayStars or { 2, 3 })[1] or 2, (cfg.getawayStars or { 2, 3 })[2] or 3
  j.stars = lo + rnd(hi - lo + 1) - 1
  j.phase, j.startedAt, j.startPos = "run", S.t, here
  local straight = flat(here, j.dest.kerb)
  j.route, j.routeBy = nil, "straight"
  if cfg.getawayRoad ~= false then
    local rd, info = roads.distance(here, j.dest.kerb, roads.carHeading())
    if rd then j.route, j.routeBy = rd, "road"
    else log("getaway: no road distance (%s): paid by the straight line", tostring(info and info.why)) end
  end
  j.wasWanted = false
  S.stats.started = S.stats.started + 1
  log("getaway #%d started: %d star(s); drop-off at %.1f, %.1f, %.1f, %.0f m (try %d; by road %s), %.0f s to do it",
      j.n, j.stars, j.dest.kerb.x, j.dest.kerb.y, j.dest.kerb.z, straight, j.dest.tries or 0,
      j.route and string.format("%.0f m", j.route) or "-", cfg.getawayTime or 300)
  if H.setWanted then H.setWanted(j.stars, "getaway", cfg.getawayStartText or "Getaway! Lose the cops, then the drop-off") end
  S.lineDirty = true
end

local function pay(j)
  local straight = flat(j.startPos, j.dest.kerb)
  local dist = j.route or straight
  local p = math.floor((cfg.getawayBase or 300) + (cfg.getawayPerKm or 500) * dist / 1000
                       + (cfg.getawayPerStar or 250) * j.stars + 0.5)
  session.cash = session.cash + p
  require("scripts/ModtownMadness/persist").earn("getaway", p)  -- (kept between sessions)
  session.getaways = (session.getaways or 0) + 1
  S.stats.paid = S.stats.paid + 1
  S.paid = { n = j.n, dist = dist, straight = straight, by = j.routeBy, stars = j.stars, pay = p, total = session.cash,
             elapsed = S.t - j.startedAt, lostAt = j.lostAt and (j.lostAt - j.startedAt) or nil, lostBy = j.lostBy }
  log("getaway #%d paid: %.0f m (%s; straight %.0f m), %d star(s), %.0f s (lost them at %s s, %s): %s; total %s",
      j.n, dist, j.routeBy, straight, j.stars, S.paid.elapsed, S.paid.lostAt and string.format("%.0f", S.paid.lostAt) or "-",
      tostring(j.lostBy), money(p), money(session.cash))
  endJob("paid", string.format("Clean getaway! %s", money(p)))
end

local function updateJob(dt, here)
  local j = S.job
  local w = H.wanted()
  if j.phase == "offer" then
    local d = flat(here, j.spot.kerb)
    if S.t - j.offeredAt > (cfg.getawayOfferTime or 90) or d > (cfg.getawayOfferDrop or 400) then
      return endJob("gave up", nil)
    end
    if w > 0 then return endJob("wanted", nil) end -- (already hot: the contact keeps away)
    if H.onFoot() then j.still = 0 return end
    local near = d < G.pickupRadius() and math.abs(here.y - j.spot.kerb.y) < 4
    if not near then j.still = 0 return end
    if K.stoppedFor(j, dt, H.carSpeed(), cfg.getawayStopSpeed or 0.8, cfg.getawayStopTime or 0.6) then
      j.still = 0
      return start(j, here)
    end
  elseif j.phase == "run" then
    if S.t - j.startedAt > (cfg.getawayTime or 300) then
      return endJob("too slow", cfg.getawaySlowText or "Getaway failed: too slow")
    end
    if w > 0 then j.wasWanted = true
    elseif j.wasWanted and not j.lostAt then
      j.lostAt, j.lostBy = S.t, H.lostBy and H.lostBy() or nil
      log("getaway #%d: the cops are lost after %.0f s (%s), %.0f m from the drop-off", j.n, S.t - j.startedAt, tostring(j.lostBy),
          flat(here, j.dest.kerb))
      S.lineDirty = true
    end
    local d = flat(here, j.dest.kerb)
    local inside = d < (cfg.getawayDropRadius or 12) and math.abs(here.y - j.dest.kerb.y) < 4
    if inside ~= j.inZone then
      j.inZone = inside
      if inside then log("getaway #%d: at the drop-off (%.1f m, wanted %d)", j.n, d, w) end
    end
    if not inside then j.still = 0 return end
    local speed = H.onFoot() and 0 or H.carSpeed()
    if not K.stoppedFor(j, dt, speed, cfg.getawayStopSpeed or 0.8, cfg.getawayStopTime or 0.6) then return end
    if w > 0 then
      if not j.refusedAt or S.t - j.refusedAt >= (cfg.carJobRefuseRepeat or 4.0) then
        j.refusedAt = S.t
        S.stats.refused = S.stats.refused + 1
        log("getaway #%d: at the drop-off with %d star(s): refused", j.n, w)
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
function G.init(config, logger, hooks, sessionTable, rndFn, hudFn)
  cfg, log, H, session, rnd, hud = config, logger, hooks, sessionTable, rndFn, hudFn
  S = { t = 0, job = nil, jobs = 0, nextIn = cfg.getawayFirstDelay or 20.0, lineDirty = false,
        stats = { offers = 0, started = 0, paid = 0, failed = 0, dropped = 0, refused = 0, mapDraws = 0 } }
end

-- blocked: another job is on (no new offer)
function G.update(dt, here, blocked)
  if not S then return end
  S.t = S.t + dt
  if not on() then
    if S.job then endJob("switched off", nil) end
    return
  end
  if S.job then
    local ok, err = pcall(updateJob, dt, here)
    if not ok then log("getaway: error: %s", tostring(err)); S.err = tostring(err); S.job = nil end
    return
  end
  -- offered only in a car, not wanted, no other job on (the count waits)
  if H.onFoot() or H.wanted() > 0 or blocked then return end
  S.nextIn = S.nextIn - dt
  if S.nextIn <= 0 then
    local ok, made = pcall(makeOffer)
    if not ok then log("getaway: offer error: %s", tostring(made)); S.err = tostring(made) end
    if not (ok and made) then S.nextIn = 3.0 end
  end
end

-- HUD line 2 while not wanted (nil: none); offer = true for an offer,
-- then the offer's age (s) and your distance from the contact (m)
function G.lineText(here, place)
  local j = S and S.job
  if not j then return nil end
  local target = j.phase == "offer" and j.spot.kerb or j.dest.kerb
  local d = flat(here, target)
  if j.phase == "offer" then
    if d < G.pickupRadius() then return "Getaway job: stop here", true, S.t - j.offeredAt, d end
    return place(target, "", "Getaway job"), true, S.t - j.offeredAt, d
  end
  if d < (cfg.getawayDropRadius or 12) then return "Getaway: stop here" end
  return place(target, "Getaway: ", "drop-off")
end

-- after the wanted stars (HUD line 2) while the job runs: "drop-off 640 m
-- ahead" (or "Left in 80 m - 640 m"), at most `room` characters
function G.wantedText(here, place, room)
  local j = S and S.job
  if not j or j.phase ~= "run" or not here then return nil end
  local d = flat(here, j.dest.kerb)
  if d < (cfg.getawayDropRadius or 12) then return "drop-off here" end
  return place(j.dest.kerb, "", "drop-off", room)
end

function G.takeLineRefresh()
  if S and S.lineDirty then S.lineDirty = false return true end
  return false
end

-- busted / wasted (jobs.lua, from main.lua's respawn): a running getaway fails
function G.respawning(kind)
  local j = S and S.job
  if not j then return end
  if j.phase ~= "run" then return endJob(kind, nil) end
  j.failedBy = kind
  endJob(kind, kind == "busted" and (cfg.getawayBustedText or "Getaway failed: busted")
               or (cfg.getawayWastedText or "Getaway failed: wasted"))
end

function G.withdraw() if S and S.job then endJob("withdrawn", nil) end end
function G.busy() return S and S.job and S.job.phase == "run" or false end
function G.active() return S and S.job ~= nil or false end

function G.mapTarget()
  local j = S and S.job
  if not j then return nil end
  if j.phase == "run" then return j.dest.kerb end
  return j.spot.kerb
end
function G.countDraw() if S then S.stats.mapDraws = S.stats.mapDraws + 1 end end

function G.stop() S = nil end

-- tests
function G.state()
  if not S then return nil end
  local j = S.job
  return { job = j, phase = j and j.phase, stats = S.stats, paid = S.paid, last = S.last, nextIn = S.nextIn, err = S.err }
end
-- tests: the offer's contact moved to the kerb spot nearest `p` (main.lua's
-- pavement finder); true if moved
function G.moveOfferNear(p)
  local j = S and S.job
  if not j or j.phase ~= "offer" or not H.kerbSpot then return false end
  local s = H.kerbSpot(p)
  if not s then return false end
  j.spot = s
  S.lineDirty = true
  log("getaway #%d: (test) contact moved to %.1f, %.1f, %.1f", j.n, s.kerb.x, s.kerb.y, s.kerb.z)
  return true
end
-- tests: the next offer in `s` seconds (of eligible time)
function G.setNextIn(s) if S then S.nextIn = s end end
-- tests: offer one now (in a car); true if made
function G.offerNow()
  if not S or S.job then return false end
  local ok, made = pcall(makeOffer)
  return ok and made
end

return G
