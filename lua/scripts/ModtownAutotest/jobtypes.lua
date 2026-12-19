-- Modtown Madness 2 autotest: fragile deliveries and getaway jobs
-- (job-types branch: delivery.lua, getaway.lua, roads.lua). Registered from
-- main.lua after taxijobs.lua, whose helpers it uses (stealing a car with
-- real keys, driving up to a kerb with real UP / DOWN, the direction word).
--
--   delivery_job [to=off]
--       6 s in your own car: no cargo may be offered. E out, carjack a
--       delivery-type vehicle of the city's traffic (deliveryModels; the
--       one most often in traffic; held with SetSpeedCap(0), real UP to its
--       door, real E). Cargo must be offered within the delay + 10 s, HUD
--       line 2 "Cargo waiting N m <dir>" with the right word (dj_offer_<n>);
--       the vehicle is put 35 m before the kerb and driven in (UP / DOWN):
--       loading must start, then the drop-off 320-1600 m off, line 2
--       "Fragile 100%: drop-off ..." (dj_loaded_<n>). Round 1: 5 % damage
--       (the limit is 20 %): "Careful! Cargo 75%" and line 2 "Fragile 75%"
--       (dj_knock; HUD map on: dj_map); driven to the drop-off: paid base x
--       the condition, base = deliveryBase + deliveryPerKm x the road
--       distance, by road (dj_paid). Round 2: loaded, 25 % damage: smashed,
--       failed (dj_smashed). Round 3: loaded, real E: lost (dj_lost).
--       to=off (deliveries false): no offer in 12 s in the vehicle.
--   getaway_job [to=off]
--       In your own car, E out (real E): no offer on foot in 5 s; E back in:
--       a getaway offer within getawayFirstDelay (4 s here) + 10 s, line 2
--       "Getaway job N m <dir>" (taking turns with the car order: both must
--       show within 10 s; gj_offer_1). Driven to the contact's kerb: 2-3
--       stars within 1 s, a drop-off 480-1700 m off, the stars line's
--       suffix "drop-off N m <dir>" (gj_started_<n>). Round 1 (busts held
--       off; HUD map on: gj_map): driven to the drop-off while wanted:
--       refused ("Lose the cops first", gj_refused); the cops called off
--       (api.clearWanted, standing in for losing them): paid getawayBase +
--       getawayPerKm x road km + getawayPerStar x stars (gj_paid). Round 2:
--       started, then getawayTime cut short: failed "too slow"
--       (gj_slow). Round 3: started, then busted (the real respawn path,
--       api.forceRespawn): failed "busted" (gj_busted). to=off (getaways
--       false): no offer in 15 s in the car.

local X = {}
local T, H, CJ, TJ

local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function api() return H.onfootApi() end
local function jobs() return api().jobs end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function vs(a) return a and string.format("(%.1f, %.1f, %.1f)", a.x, a.y, a.z) or "-" end
local function city() return string.lower(tostring(MMSTATE.CityName)) end
local function line() return tostring(jobs().state().line) end
local function lastText() return tostring(jobs().state().lastText) end

-- the direction word on `l` against the car's heading to `p`: ok, text
local function wordCheck(l, p)
  local want, edge, deg = TJ.carSector(p)
  local got = TJ.lineWord(l)
  return got == want or edge or got == "route", string.format("'%s': from the car's heading it's %s (%.0f deg)%s", l, want, deg,
                                            got == "route" and " (route guidance)" or (edge and ", near a sector edge" or ""))
end

-------------------------------------------------------------------------------
-- delivery_job
-------------------------------------------------------------------------------
local C

local function fail(fmt, ...)
  TJ.keys(nil)
  T.log("RESULT FAIL " .. fmt, ...)
  C.phase, C.t = "end", os.clock()
end
local function go(phase) C.phase, C.t = phase, os.clock() end
local function dl() return jobs().delivery end

local function jobState(label)
  local st = dl().state()
  local j = st.job
  local se = jobs().session()
  T.log("DELIVERY %s: job %s, dest %s, condition %s, line '%s', last text '%s', stats offers %d loaded %d paid %d failed %d dropped %d knocks %d map %d; cash %d, deliveries %d, failed %d",
        label, j and string.format("#%d %s", j.n, j.phase) or "none", j and j.dest and vs(j.dest.kerb) or "-",
        st.condition and string.format("%.0f %%", st.condition * 100) or "-", line(), lastText(), st.stats.offers, st.stats.loaded,
        st.stats.paid, st.stats.failed, st.stats.dropped, st.stats.knocks, st.stats.mapDraws, se.cash, se.deliveries or 0,
        se.deliveriesFailed or 0)
end

-- the delivery model most often in traffic now (the city's own first on a tie)
local function deliveryModel()
  local list, seen = jobs().modelsInTraffic()
  local best, n = nil, 0
  for m in pairs(H.modCfg.deliveryModels or {}) do
    local c = seen[m] or 0
    if c > n then best, n = m, c end
  end
  return best, n
end

local function addDamage(share)
  local d = Player.Car.CarDamage
  pcall(function() d:AddDamage(d.MaxDamage * share) end)
  T.log("damage: %.1f of %.1f (%.0f %% added)", d.DamageAmount, d.MaxDamage, share * 100)
end

local function deliveryTick()
  if not C or C.done then return end
  local now = os.clock()
  local dt = now - C.t
  local a = api()
  local st = dl().state()
  local j = st and st.job

  if C.phase == "start" then
    if j then return fail("cargo offered in a '%s' (not a delivery vehicle)", tostring(a.getCarName())) end
    if dt > 6 then
      T.log("RESULT ok no cargo in 6 s in your own '%s'", tostring(a.getCarName()))
      local list, seen = jobs().modelsInTraffic()
      local parts = {}
      for _, m in ipairs(list) do parts[#parts + 1] = m .. "=" .. seen[m] end
      T.log("models in traffic: %s", table.concat(parts, ", "))
      local m, n = deliveryModel()
      if not m then
        if dt < 30 then return end -- (wait for one to come into traffic)
        return fail("no delivery-type vehicle in traffic in 30 s")
      end
      T.log("target model '%s' (%d in traffic)", m, n)
      C.model = m
      C.St = { phase = "exit", t = now, bad = {}, model = m }
      go("steal")
    end
  elseif C.phase == "steal" then
    local r = TJ.stealTick(C.St)
    if C.St.fail then return fail("%s", C.St.fail) end
    if r == "done" then
      T.log("RESULT ok carjacked a '%s' (a delivery vehicle: %s) with real E", C.St.got, tostring(dl().isDeliveryCar(C.St.got)))
      if a.getWanted() > 0 then a.clearWanted("test: the carjack was seen"); T.log("wanted after the carjack: cleared by the test") end
      C.model = C.St.got
      T.log("SHOT dj_jacked")
      go(C.off and "off_wait" or "offer_wait")
    end
  elseif C.phase == "off_wait" then
    if j then return fail("control: cargo offered with deliveries off") end
    if dt > 12 then
      jobState("control")
      T.log("SHOT dj_off")
      T.log("RESULT ok control: no cargo in 12 s in the '%s' with deliveries off; line '%s'", C.model, line())
      go("end")
    end
  elseif C.phase == "offer_wait" then
    if j and j.phase == "offer" then
      C.round = C.round + 1
      C.job = j
      T.log("RESULT ok round %d: cargo #%d offered %.1f s after %s, %.0f m from you at %s", C.round, j.n, dt,
            C.round == 1 and "getting in" or "the last job", flat(Player.Car:GetICS():GetPosition(), j.spot.kerb), vs(j.spot.kerb))
      go("offer_shot")
    elseif dt > (C.round == 0 and (H.modCfg.deliveryFirstDelay or 3) or (H.modCfg.deliveryNextDelay or 5)) + 10 then
      return fail("no cargo offered in %.0f s (err %s)", dt, tostring(st.err))
    end
  elseif C.phase == "offer_shot" then
    if dt > 0.9 then
      local l = line()
      T.log("SHOT dj_offer_%d", C.round)
      jobState("offer")
      if not (l:find("^Cargo waiting") or (TJ.isRouteLine(l) and l:find("cargo waiting"))) then return fail("HUD line 2 is '%s', not 'Cargo waiting ...'", l) end
      local ok, txt = wordCheck(l, C.job.spot.kerb)
      if not ok then return fail("offer line %s", txt) end
      T.log("RESULT ok offer line %s", txt)
      C.D = TJ.driveStart(C.job.spot.kerb, C.job.spot.fwd, C.job.spot.walk, "cargo")
      C.D.shot = "dj_approach_" .. C.round
      go("to_pickup")
    end
  elseif C.phase == "to_pickup" then
    if not j then
      -- (the test's teleport went wrong, e.g. a kerb by the Thames put the
      -- lorry in the river and the game's reset took it far off: another offer)
      C.redo = (C.redo or 0) + 1
      if C.redo > 2 then return fail("the cargo went away before the pick-up (%s), 3 times", tostring(st.last and st.last.why)) end
      TJ.keys(nil)
      T.log("the cargo went away before the pick-up (%s; the car is at %s): the test waits for another offer", tostring(st.last and st.last.why),
            vs(Player.Car:GetICS():GetPosition()))
      C.round = C.round - 1
      go("offer_wait")
      return
    end
    local r = TJ.driveTick(C.D, C.model)
    if C.D.fail then return fail("%s", C.D.fail) end
    if r == "stopped" or j.phase ~= "offer" then TJ.keys(nil); C.stopAt = now; go("load_wait") end
  elseif C.phase == "load_wait" then
    if not j then return fail("the cargo went away while loading (%s)", tostring(st.last and st.last.why)) end
    if j.phase == "loading" and not C.loadSeen then
      C.loadSeen = now
      T.log("RESULT ok round %d: loading %.1f s after the stop; line '%s'", C.round, now - C.stopAt, line())
    end
    if j.phase == "loaded" then
      local d = flat(j.loadPos, j.dest.kerb)
      T.log("RESULT ok round %d: loaded %.1f s after the stop; drop-off %s, %.0f m off (by road %s)", C.round, now - C.stopAt,
            vs(j.dest.kerb), d, j.route and string.format("%.0f m", j.route) or "-")
      if d < 320 or d > 1600 then return fail("drop-off %.0f m off, outside 320-1600 m", d) end
      C.loadSeen = nil
      go("loaded_shot")
    elseif dt > (H.modCfg.deliveryLoadTime or 2.5) + 4 then
      return fail("not loaded %.0f s after the stop (phase %s)", dt, j.phase)
    end
  elseif C.phase == "loaded_shot" then
    if dt > 0.9 then
      local l = line()
      T.log("SHOT dj_loaded_%d", C.round)
      jobState("loaded")
      -- (chase-fixes: play-test 24's jobLineKeepName drops the "Fragile 100%: "
      -- when the line with it is over 40 characters, "Turn round - drop-off 1880 m";
      -- loose-ends: jobLineKeepCargo keeps "100%: " then, only off may it go)
      local short = TJ.isRouteLine(l) and l:find("^100%%: ")
      if short then T.log("line 2 '%s': 'Fragile ' cut, the condition kept (%d characters with it)", l, #("Fragile " .. l)) end
      local dropped = H.modCfg.jobLineKeepCargo == false and TJ.isRouteLine(l) and #("Fragile 100%: " .. l) > (H.modCfg.jobLineMax or 40)
      if not (l:find("^Fragile 100%%: drop%-off") or (TJ.isRouteLine(l) and l:find("^Fragile 100%%: ")) or short or dropped) then return fail("HUD line 2 is '%s', not 'Fragile 100%%: drop-off ...' (or '100%%: ...')", l) end
      local ok, txt = wordCheck(l, j.dest.kerb)
      if not ok then return fail("loaded line %s", txt) end
      T.log("RESULT ok loaded line %s", txt)
      if C.round == 1 then go("knock") elseif C.round == 2 then go("smash") else go("lose") end
    end
  elseif C.phase == "knock" then
    if not C.knocked then addDamage(0.05); C.knocked = now end
    if dt > 1.0 and not C.knockChecked then
      C.knockChecked = true
      local cond = dl().state().condition or -1
      local l, msg = line(), lastText()
      T.log("SHOT dj_knock")
      jobState("knock")
      if cond < 0.70 or cond > 0.76 then return fail("condition %.0f %% after 5 %% damage (limit 20 %%), expected 75 %%", cond * 100) end
      if not msg:find("^Careful! Cargo 7%d%%") then return fail("no 'Careful! Cargo 75%%' message (last '%s')", msg) end
      -- (chase-fixes: as above, the "Fragile 75%: " goes when the line with it is too long)
      -- (loose-ends: jobLineKeepCargo keeps "75%: " instead)
      local short = TJ.isRouteLine(l) and l:find("^7%d%%: ")
      if short then T.log("line 2 '%s': 'Fragile ' cut, the condition kept (%d characters with it)", l, #("Fragile " .. l)) end
      local dropped = H.modCfg.jobLineKeepCargo == false and TJ.isRouteLine(l) and #("Fragile 75%: " .. l) > (H.modCfg.jobLineMax or 40)
      if dropped then T.log("line 2 '%s': 'Fragile 75%%: ' dropped (%d characters with it)", l, #("Fragile 75%: " .. l)) end
      if not (l:find("^Fragile 7%d%%") or short or dropped) then return fail("HUD line 2 is '%s', not 'Fragile 75%% ...' (or '75%%: ...')", l) end
      T.log("RESULT ok knock: condition %.0f %%, message '%s', line '%s'", cond * 100, msg, l)
      CJ.setMap(1)
    end
    if dt > 2.0 and not C.mapShot then
      C.mapShot = true
      T.log("SHOT dj_map")
    end
    if dt > 3.0 then go("drive_drop") end
  elseif C.phase == "drive_drop" then
    if dt > 0.1 then
      CJ.setMap(0)
      C.cash0 = jobs().session().cash
      C.D = TJ.driveStart(j.dest.kerb, j.dest.fwd, j.dest.walk, "drop-off")
      C.D.shot = "dj_drop_approach"
      go("to_drop")
    end
  elseif C.phase == "to_drop" then
    if not j and st.last and st.last.why == "paid" and st.last.n == C.job.n then TJ.keys(nil); C.stopAt = now; go("pay_wait") return end
    if not j then return fail("the job ended on the way to the drop-off (%s)", tostring(st.last and st.last.why)) end
    local r = TJ.driveTick(C.D, C.model)
    if C.D.fail then return fail("%s", C.D.fail) end
    if r == "stopped" then C.stopAt = now; go("pay_wait") end
  elseif C.phase == "pay_wait" then
    local P = st.paid
    if P and P.n == C.job.n then
      local se = jobs().session()
      T.log("RESULT ok round 1: paid %.1f s after the stop: %.0f m (%s; straight %.0f m), base $%d, damage %.1f %% (cargo %.0f %%), cut $%d, paid $%d; total $%d",
            now - C.stopAt, P.dist, tostring(P.by), P.straight, P.base, P.damage * 100, P.condition * 100, P.cut, P.pay, se.cash)
      local want = math.floor((H.modCfg.deliveryBase or 200) + (H.modCfg.deliveryPerKm or 800) * P.dist / 1000 + 0.5)
      if math.abs(P.base - want) > 1 then return fail("base $%d, expected $%d for %.0f m", P.base, want, P.dist) end
      local wantCut = math.floor(P.base * (1 - P.condition) + 0.5)
      if math.abs(P.cut - wantCut) > 1 then return fail("cut $%d, expected $%d at %.0f %%", P.cut, wantCut, P.condition * 100) end
      -- (at most 75 %: the test's 5 %; less if the drive in knocked it: a
      -- London lorry came in at 44 %, real damage on the way)
      if P.condition > 0.76 then return fail("cargo %.0f %% at the drop-off after 5 %% damage of a 20 %% limit", P.condition * 100) end
      if P.damage > 0.051 then T.log("RESULT ok the drive in added %.1f %% damage (cargo %.0f %%)", (P.damage - 0.05) * 100, P.condition * 100) end
      if P.pay ~= P.base - P.cut then return fail("pay sums wrong") end
      if se.cash ~= C.cash0 + P.pay then return fail("total $%d, expected $%d", se.cash, C.cash0 + P.pay) end
      if P.by ~= "road" then return fail("paid by %s, not the road distance", tostring(P.by)) end
      if P.dist < P.straight * 0.97 or P.dist > P.straight * 3 then return fail("road %.0f m against straight %.0f m", P.dist, P.straight) end
      T.log("RESULT ok delivery distance: %.0f m by road, %.0f m straight (x%.2f)", P.dist, P.straight, P.dist / P.straight)
      go("paid_shot")
    elseif dt > 4 then
      return fail("not paid within 4 s of stopping at the drop-off (%.1f m from it; phase %s)", C.D.stopDist or -1, j and j.phase or "none")
    end
  elseif C.phase == "paid_shot" then
    if dt > 0.7 then
      T.log("SHOT dj_paid")
      jobState("paid")
      if not lastText():find("^Delivered!") then return fail("message '%s', not 'Delivered! ...'", lastText()) end
      if C.rounds == 1 then go("summary") else go("offer_wait") end
    end
  elseif C.phase == "smash" then
    if not C.smashed then C.failed0 = jobs().session().deliveriesFailed or 0; addDamage(0.25); C.smashed = now end
    if not j then
      local why = st.last and st.last.why
      T.log("RESULT %s round 2: %s %.2f s after 25 %% damage: '%s'; failed %d (was %d)", why == "smashed" and "ok" or "FAIL",
            tostring(why), now - C.smashed, lastText(), jobs().session().deliveriesFailed or 0, C.failed0)
      if why ~= "smashed" then return fail("ended '%s', not smashed", tostring(why)) end
      if (jobs().session().deliveriesFailed or 0) ~= C.failed0 + 1 then return fail("failed count not raised") end
      go("smash_shot")
    elseif dt > 2 then
      return fail("not smashed 2 s after 25 %% damage (condition %s)", tostring(st.condition))
    end
  elseif C.phase == "smash_shot" then
    if dt > 0.6 then T.log("SHOT dj_smashed"); jobState("smashed"); C.smashed = nil; go("offer_wait") end
  elseif C.phase == "lose" then
    -- (E again every 1.5 s while still in: a tap was once not taken, London, mm2.log cut off at the quit)
    if not C.tapped or (not a.isOnFoot() and now - C.tapped > 1.5) then
      if C.tapped then T.log("still in the vehicle %.1f s after E (%.1f m/s): E again", now - C.tapped, T.carSpeed()) end
      C.tapped = now; T.log("KEYS tap E")
    end
    if a.isOnFoot() and not j and not C.lostSeen then
      C.lostSeen = now
      local why = st.last and st.last.why
      T.log("RESULT %s round 3: out of the vehicle (E): '%s': '%s'", why == "left the vehicle" and "ok" or "FAIL", tostring(why), lastText())
      if why ~= "left the vehicle" then return fail("ended '%s'", tostring(why)) end
    end
    if C.lostSeen and now - C.lostSeen > 0.6 then T.log("SHOT dj_lost"); jobState("lost"); go("summary") end
    if not C.lostSeen and dt > 5 then return fail("E didn't end the job in 5 s (on foot %s)", tostring(a.isOnFoot())) end
  elseif C.phase == "summary" then
    local s = st.stats
    local se = jobs().session()
    T.log("RESULT delivery_job summary: offers %d, loaded %d, paid %d, failed %d, dropped %d, knocks %d, map draws %d; deliveries %d, failed %d, cash $%d",
          s.offers, s.loaded, s.paid, s.failed, s.dropped, s.knocks, s.mapDraws, se.deliveries or 0, se.deliveriesFailed or 0, se.cash)
    if s.mapDraws < 1 then return fail("the cargo was never drawn on the HUD map") end
    go("end")
  elseif C.phase == "end" then
    TJ.keys(nil)
    if dt > 1.0 then C.done = true; T.quit() end
  end
end

local function deliveryJob()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local t = to()
        C = { phase = "start", t = os.clock(), round = 0, rounds = t:find("one") and 1 or 3, off = t:find("off") ~= nil }
        H.modCfg.crimes.carjack = { heat = 0, witness = "cop", label = "Carjacking!" }
        H.modCfg.carJobHot = false
        H.modCfg.taxiFares, H.modCfg.getaways = false, false
        if C.off then H.modCfg.deliveries = false end
        T.log("delivery_job (to=%s): deliveries %s, carJobs %s, city %s, limit %.2f, base $%d + $%d/km, %d round(s)", t,
              tostring(H.modCfg.deliveries), tostring(H.modCfg.carJobs), city(), H.modCfg.deliveryDamageLimit or -1,
              H.modCfg.deliveryBase or -1, H.modCfg.deliveryPerKm or -1, C.rounds)
      end },
    { from = 31, to = 1e9, each = function(T, f) deliveryTick() end },
    { at = 60 * 600, done = true },
  }
end

-------------------------------------------------------------------------------
-- getaway_job
-------------------------------------------------------------------------------
local G

local function gfail(fmt, ...)
  TJ.keys(nil)
  T.log("RESULT FAIL " .. fmt, ...)
  G.phase, G.t = "end", os.clock()
end
local function ggo(phase) G.phase, G.t = phase, os.clock() end
local function ga() return jobs().getaway end

local function gState(label)
  local st = ga().state()
  local j = st.job
  local se = jobs().session()
  T.log("GETAWAY %s: job %s, dest %s, stars %s, wanted %d, line '%s', wanted text '%s', last text '%s', stats offers %d started %d paid %d failed %d dropped %d refused %d map %d; cash %d, getaways %d, failed %d",
        label, j and string.format("#%d %s", j.n, j.phase) or "none", j and j.dest and vs(j.dest.kerb) or "-", tostring(j and j.stars),
        api().getWanted(), line(), tostring(jobs().wantedText()), lastText(), st.stats.offers, st.stats.started, st.stats.paid,
        st.stats.failed, st.stats.dropped, st.stats.refused, st.stats.mapDraws, se.cash, se.getaways or 0, se.getawaysFailed or 0)
end

local function getawayTick()
  if not G or G.done then return end
  local now = os.clock()
  local dt = now - G.t
  local a = api()
  local st = ga().state()
  local j = st and st.job

  if G.phase == "start" then
    if dt > 1.0 then T.log("KEYS tap E"); ggo("out") end
  elseif G.phase == "out" then
    if a.isOnFoot() and not G.outAt then G.outAt = now; T.log("got out (E)") end
    if j then return gfail("a getaway was offered on foot") end
    if G.outAt and now - G.outAt > 5 then
      T.log("RESULT ok no getaway offered in 5 s on foot")
      T.log("KEYS tap E")
      ggo("in")
    elseif not G.outAt and dt > 4 then
      return gfail("E didn't get you out")
    end
  elseif G.phase == "in" then
    if not a.isOnFoot() then
      T.log("back in the '%s' (E)", tostring(a.getCarName()))
      if G.off then ggo("off_wait") else ggo("offer_wait") end
    elseif dt > 4 then
      return gfail("E didn't get you back in")
    end
  elseif G.phase == "off_wait" then
    if j then return gfail("control: a getaway was offered with getaways off") end
    if dt > 15 then
      gState("control")
      T.log("SHOT gj_off")
      T.log("RESULT ok control: no getaway in 15 s in a car with getaways off; line '%s'", line())
      ggo("end")
    end
  elseif G.phase == "offer_wait" then
    if j and j.phase == "offer" then
      G.round = G.round + 1
      G.job = j
      G.seen = {}
      T.log("RESULT ok round %d: getaway #%d offered %.1f s after %s, %.0f m from you at %s; message '%s'", G.round, j.n, dt,
            G.round == 1 and "getting back in" or "the last one", flat(Player.Car:GetICS():GetPosition(), j.spot.kerb), vs(j.spot.kerb),
            lastText())
      ggo(G.round == 1 and "offer_lines" or "drive_contact")
    elseif dt > (H.modCfg.getawayFirstDelay or 4) + 10 then
      return gfail("no getaway offered in %.0f s (err %s)", dt, tostring(st.err))
    end
  elseif G.phase == "offer_lines" then
    -- the offer and the car order take turns on line 2
    local l = line()
    if l:find("^Getaway job") or (TJ.isRouteLine(l) and l:find("getaway job")) then
      if not G.seen.offer then
        G.seen.offer = now
        local ok, txt = wordCheck(l, j.spot.kerb)
        T.log("RESULT %s offer line %s", ok and "ok" or "FAIL", txt)
        if not ok then return gfail("offer line %s", txt) end
        G.shotAt = now + 0.3
      end
    elseif l ~= "" and l ~= "nil" and not G.seen.order then
      G.seen.order = now
      G.orderLine = l
    end
    if G.shotAt and now > G.shotAt then G.shotAt = nil; T.log("SHOT gj_offer_1"); gState("offer") end
    if G.seen.offer and G.seen.order then
      T.log("RESULT ok line 2 takes turns: the getaway offer and the car order ('%s'), %.1f s apart", G.orderLine,
            math.abs(G.seen.offer - G.seen.order))
      ggo("drive_contact")
    elseif dt > 10 then
      return gfail("in 10 s line 2 didn't show both the offer and the order (offer %s, order %s)", tostring(G.seen.offer), tostring(G.seen.order))
    end
  elseif G.phase == "drive_contact" then
    if dt > 0.5 and not G.shotAt then
      G.car = string.lower(tostring(a.getCarName()))
      G.D = TJ.driveStart(j.spot.kerb, j.spot.fwd, j.spot.walk, "contact")
      G.D.shot = "gj_approach_" .. G.round
      ggo("to_contact")
    end
  elseif G.phase == "to_contact" then
    if not j then
      -- (a teleport gone wrong, as in delivery_job: another offer)
      G.redo = (G.redo or 0) + 1
      if G.redo > 2 then return gfail("the offer went away (%s), 3 times", tostring(st.last and st.last.why)) end
      TJ.keys(nil)
      T.log("the offer went away (%s; the car is at %s): the test waits for another", tostring(st.last and st.last.why),
            vs(Player.Car:GetICS():GetPosition()))
      G.round = G.round - 1
      ga().setNextIn(2.0)
      ggo("offer_wait")
      return
    end
    local r = TJ.driveTick(G.D, G.car)
    if G.D.fail then return gfail("%s", G.D.fail) end
    if r == "stopped" or j.phase == "run" then TJ.keys(nil); G.stopAt = now; ggo("start_wait") end
  elseif G.phase == "start_wait" then
    if not j then return gfail("the offer went away at the contact (%s)", tostring(st.last and st.last.why)) end
    if j.phase == "run" and a.getWanted() > 0 then
      local d = flat(j.startPos, j.dest.kerb)
      T.log("RESULT ok round %d: started %.2f s after the stop: %d star(s) (job %d), drop-off %s %.0f m off (by road %s); message '%s'",
            G.round, now - G.stopAt, a.getWanted(), j.stars, vs(j.dest.kerb), d, j.route and string.format("%.0f m", j.route) or "-",
            lastText())
      if j.stars < 2 or j.stars > 3 then return gfail("%d stars, not 2-3", j.stars) end
      if d < 480 or d > 1700 then return gfail("drop-off %.0f m off, outside 480-1700 m", d) end
      ggo("started_shot")
    elseif dt > 2 then
      return gfail("not started 2 s after stopping at the contact (phase %s, wanted %d)", j.phase, a.getWanted())
    end
  elseif G.phase == "started_shot" then
    if dt > 1.0 then
      T.log("SHOT gj_started_%d", G.round)
      gState("started")
      local wt = tostring(jobs().wantedText())
      if not (wt:find("^drop%-off") or TJ.isRouteLine(wt)) then return gfail("the stars line's job text is '%s', not 'drop-off ...'", wt) end
      local ok, txt = wordCheck(wt, j.dest.kerb)
      if not ok then return gfail("stars line %s", txt) end
      T.log("RESULT ok stars line job text %s", txt)
      if G.round == 1 then ggo("map_shot")
      elseif G.round == 2 then ggo("slow")
      else ggo("bust") end
    end
  elseif G.phase == "map_shot" then
    -- (the HUD map on for the drive to the drop-off: shot gj_map near it)
    if dt > 0.1 then
      CJ.setMap(1)
      G.D = TJ.driveStart(j.dest.kerb, j.dest.fwd, j.dest.walk, "drop-off")
      G.D.shot = "gj_drop_approach"
      G.cash0 = jobs().session().cash
      ggo("to_drop")
    end
  elseif G.phase == "to_drop" then
    if not j then return gfail("the getaway ended on the way (%s)", tostring(st.last and st.last.why)) end
    local r = TJ.driveTick(G.D, G.car)
    if G.D.fail then return gfail("%s", G.D.fail) end
    if G.D.phase == "drive" and not G.mapShot then G.mapShot = true; T.log("SHOT gj_map") end
    if r == "stopped" then
      G.stopAt = now
      CJ.setMap(0)
      if a.getWanted() == 0 then
        -- (the mod's own escape cleared the stars on the way: the drive is a teleport far from the cops)
        T.log("RESULT ok lost the cops on the way (the mod's escape: %s): no refusal to check", tostring(a.wantedStats().lostBy))
        ggo("pay_wait")
      else
        ggo("refuse_wait")
      end
    end
  elseif G.phase == "refuse_wait" then
    if not j then return gfail("the getaway ended at the drop-off while wanted (%s)", tostring(st.last and st.last.why)) end
    if st.stats.refused > 0 then
      if not G.refusedAt then
        G.refusedAt = now
        T.log("RESULT ok refused at the drop-off with %d star(s), %.1f s after the stop: '%s'", a.getWanted(), dt, lastText())
      end
      if now - G.refusedAt > 0.5 and not G.refusedShot then G.refusedShot = now; T.log("SHOT gj_refused"); gState("refused") end
      if G.refusedShot and now - G.refusedShot > 0.6 then
        a.clearWanted("test: lost them")
        T.log("wanted cleared by the test (standing in for losing the cops): %d star(s)", a.getWanted())
        ggo("pay_wait")
      end
    elseif dt > 5 then
      return gfail("not refused in 5 s at the drop-off while wanted (%.1f m from it)", flat(Player.Car:GetICS():GetPosition(), j.dest.kerb))
    end
  elseif G.phase == "pay_wait" then
    local P = st.paid
    if P and P.n == G.job.n then
      local se = jobs().session()
      T.log("RESULT ok round 1: paid %.1f s after the cops were called off: %.0f m (%s; straight %.0f m), %d star(s), %.0f s: $%d; total $%d; message '%s'",
            dt, P.dist, tostring(P.by), P.straight, P.stars, P.elapsed, P.pay, se.cash, lastText())
      local want = math.floor((H.modCfg.getawayBase or 300) + (H.modCfg.getawayPerKm or 500) * P.dist / 1000
                              + (H.modCfg.getawayPerStar or 250) * P.stars + 0.5)
      if P.pay ~= want then return gfail("paid $%d, expected $%d", P.pay, want) end
      if se.cash ~= G.cash0 + P.pay then return gfail("total $%d, expected $%d", se.cash, G.cash0 + P.pay) end
      if P.by ~= "road" then return gfail("paid by %s, not the road distance", tostring(P.by)) end
      if P.dist < P.straight * 0.97 or P.dist > P.straight * 3 then return gfail("road %.0f m against straight %.0f m", P.dist, P.straight) end
      T.log("RESULT ok getaway distance: %.0f m by road, %.0f m straight (x%.2f)", P.dist, P.straight, P.dist / P.straight)
      ggo("paid_shot")
    elseif dt > 4 then
      return gfail("not paid within 4 s of losing the cops at the drop-off (phase %s)", j and j.phase or "none")
    end
  elseif G.phase == "paid_shot" then
    if a.getWanted() > 0 then return gfail("wanted again after the getaway was paid") end
    if dt > 0.8 and not G.paidShot then G.paidShot = true; T.log("SHOT gj_paid"); gState("paid") end
    if dt > 1.5 then
      G.paidShot = nil
      if G.rounds == 1 then ggo("summary") else ga().setNextIn(2.0); ggo("offer_wait") end
    end
  elseif G.phase == "slow" then
    if not G.cut then
      G.cut = now
      G.failed0 = jobs().session().getawaysFailed or 0
      G.time0 = H.modCfg.getawayTime
      H.modCfg.getawayTime = (now - G.stopAt) + 1.0
      T.log("getawayTime cut to %.1f s by the test", H.modCfg.getawayTime)
    end
    if not j then
      local why = st.last and st.last.why
      H.modCfg.getawayTime = G.time0
      T.log("RESULT %s round 2: '%s' %.1f s after the cut: '%s'; failed %d (was %d)", why == "too slow" and "ok" or "FAIL", tostring(why),
            now - G.cut, lastText(), jobs().session().getawaysFailed or 0, G.failed0)
      if why ~= "too slow" then return gfail("ended '%s', not 'too slow'", tostring(why)) end
      if (jobs().session().getawaysFailed or 0) ~= G.failed0 + 1 then return gfail("failed count not raised") end
      G.cut = nil
      ggo("slow_shot")
    elseif dt > 3 then
      return gfail("not failed 3 s after the time limit")
    end
  elseif G.phase == "slow_shot" then
    if dt > 0.6 and not G.slowShot then G.slowShot = true; T.log("SHOT gj_slow"); gState("slow") end
    if dt > 1.2 then
      G.slowShot = nil
      a.clearWanted("test: lost them")
      ga().setNextIn(2.0)
      ggo("offer_wait")
    end
  elseif G.phase == "bust" then
    if not G.busted then
      G.busted = now
      G.failed0 = jobs().session().getawaysFailed or 0
      a.forceRespawn("busted")
      T.log("busted by the test (api.forceRespawn: the real respawn path)")
    end
    if not j and not G.bustSeen then
      G.bustSeen = now
      local why = st.last and st.last.why
      T.log("RESULT %s round 3: '%s' %.2f s after the bust: '%s'; failed %d (was %d)", why == "busted" and "ok" or "FAIL", tostring(why),
            now - G.busted, lastText(), jobs().session().getawaysFailed or 0, G.failed0)
      if why ~= "busted" then return gfail("ended '%s', not 'busted'", tostring(why)) end
      if (jobs().session().getawaysFailed or 0) ~= G.failed0 + 1 then return gfail("failed count not raised") end
    end
    if G.bustSeen and now - G.bustSeen > 0.4 and not G.bustShot then G.bustShot = true; T.log("SHOT gj_busted"); gState("busted") end
    if G.bustShot and not a.respawnPending() and now - G.bustSeen > 2 then ggo("summary") end
    if not G.bustSeen and dt > 3 then return gfail("not failed 3 s after the bust") end
    if dt > 25 then return gfail("the respawn never finished") end
  elseif G.phase == "summary" then
    local s = st.stats
    local se = jobs().session()
    T.log("RESULT getaway_job summary: offers %d, started %d, paid %d, failed %d, dropped %d, refused %d, map draws %d; getaways %d, failed %d, cash $%d",
          s.offers, s.started, s.paid, s.failed, s.dropped, s.refused, s.mapDraws, se.getaways or 0, se.getawaysFailed or 0, se.cash)
    if s.mapDraws < 1 then return gfail("the getaway was never drawn on the HUD map") end
    ggo("end")
  elseif G.phase == "end" then
    TJ.keys(nil)
    if dt > 1.0 then G.done = true; T.quit() end
  end
end

local function getawayJob()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local t = to()
        G = { phase = "start", t = os.clock(), round = 0, rounds = t:find("one") and 1 or 3, off = t:find("off") ~= nil }
        H.modCfg.carJobHot = false
        H.modCfg.taxiFares, H.modCfg.deliveries = false, false
        H.modCfg.bustTime = 999  -- (busts held off: the test calls the cops off at the drop-off)
        H.modCfg.getawayFirstDelay = 4.0
        if G.off then H.modCfg.getaways = false end
        ga().setNextIn(4.0)
        T.log("getaway_job (to=%s): getaways %s, carJobs %s, city %s, stars %d-%d, base $%d + $%d/km + $%d/star, %d round(s)", t,
              tostring(H.modCfg.getaways), tostring(H.modCfg.carJobs), city(), H.modCfg.getawayStars[1], H.modCfg.getawayStars[2],
              H.modCfg.getawayBase, H.modCfg.getawayPerKm, H.modCfg.getawayPerStar, G.rounds)
      end },
    { from = 31, to = 1e9, each = function(T, f) getawayTick() end },
    { at = 60 * 600, done = true },
  }
end

function X.register(scenarios, t, helpers)
  T, H = t, helpers
  CJ = helpers.CJ
  TJ = helpers.TJ
  scenarios.delivery_job = deliveryJob()
  scenarios.getaway_job = getawayJob()
end

return X
