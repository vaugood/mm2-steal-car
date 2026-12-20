-------------------------------------------------------------------------------
-- Modtown Madness 2 autotest: play-test 27 leftovers (play-fixes-6 branch,
-- 2026-12-19). Each scenario repeats a finding from play-test 27 ("Found
-- in play, not scripted", logs\20261219-*-play in the playtest-27
-- worktree) and says RESULT ok / RESULT FAIL; each fix has a config.lua
-- switch, and the scenario run with it off (cfg=<flag>:false) is the
-- control that must FAIL. Registered from main.lua.
--
--   pf6_offer_line
--       sf: a car order, then a getaway offer; the car is parked on the
--       contact's approach lane 120 m before it (the order's garage much
--       farther), line 2 read every 0.5 s for 30 s: RESULT FAIL unless the
--       offer's line is shown in 60 % of the samples from 8 s on and the
--       order's in some (play: parked 156 m off, 34 s of the order's line
--       only; the order still gets 3 s of every 12). Then the order's
--       garage is moved 50 m behind the car (nearer than the contact): 8 s,
--       RESULT FAIL unless the order's line is shown in 80 % (the order not
--       buried). Control cfg=carJobOfferKeep:false. Shots ol_offer, ol_order.
--   pf6_contact (city=london)
--       A getaway offer with its contact moved to the play-test's kerb
--       (-62.5, 419); the car put on its approach lane 50, 35, 27, 20, 15 m
--       before it, held still 2.5 s each, line 2 read. RESULT FAIL when
--       within 40 m it says "Turn round" / "U-turn" or a number more than
--       10 m off the straight distance (play: "Turn round - getaway job 280
--       m" at 10-27 m). Then the car is stopped in the lane 11.5 m from
--       the kerb, 3 s: RESULT FAIL unless the job starts (play: 10-12 m off
--       nothing; it started at 7 m). Controls cfg=jobLineNearBack:false
--       (the line) and cfg=getawayPickupReach:false (the stop). Shots
--       ct_<m>, ct_stop.
--   pf6_enter_hint
--       sf: out of the car (real E), the ped put beside the car's left side
--       2.5 m from its body (3.4 m from its centre, play: E did nothing at
--       3.7-5 m from the centre, 2.1-2.6 m from the body), real E: RESULT
--       FAIL unless line 1 says something (in the car is fine too). Then
--       1.2 m from the body, real E: RESULT FAIL unless you get in. Control
--       cfg=enterHint:false. Shots eh_far, eh_near.
--   pf6_pier_e [to=<delay s>[,<speed>[,nodip]]]
--       sf pier: the car put 12 m along it and rolled off its end (real UP
--       until <speed> m/s, default 5, then coasting); once it tips over the
--       edge (nodip: nose down past the lip before its origin dips; else
--       tipped or dipped) real E after <delay> s (default 0.3). Every 0.25
--       s: on foot, the car, the exit check's refusal. RESULT FAIL unless
--       within 1.5 s you're out on dry ground (alive 2 s later), or still in
--       with a mod line-1 message posted after the car's dip (the game's
--       "Sleep with the fishes!" comes with the dip and covered the mod's
--       "No dry ground to get out on" in play). Over 3 m/s E is refused
--       for speed (silent, as anywhere). Shots pe_tip, pe_e1, pe_e2.
--       Control cfg=exitWaterSayAgain:false. (Doesn't discriminate: the
--       play case, E refused at the lip just before the dip, needs E under
--       3 m/s as the nose tips; rolled at 2.5-5 m/s the tip comes at
--       3.3-3.5 m/s (refused for speed), braked it stops short of the end.
--       Fix seen in to=1.0,9: "No dry ground to get out on" on screen.)
--   pf6_wanted_label
--       sf: a getaway started (stopped at its contact), then the route is
--       made "Keep right in 260 m, 1570 m" (route.forceGuide): the stars
--       line read for 3 s: RESULT FAIL when the part after the stars has
--       no label (play: "WANTED **---  Keep right 260 m - 1570 m").
--       Control cfg=jobLineShortLabel:false. Shot wl_line.
--   pf6_water_hud
--       sf pier: driven off the end, left in the water until the game's
--       reset (waterHudMsgTime 8 s here: in play the car bobbed and dipped
--       again, restarting that wait, so the reset came within it); real E
--       as soon as the reset is seen. RESULT FAIL unless the mod's
--       HUD fix (line 2 back at the bottom) runs within 1.4 s of the reset
--       (play: mid-screen ~2-3 s after E, the wait stood still during the
--       exit shot). Control cfg=waterHudInShot:false. Shots wh_<n>.
--   pf6_pier_bust
--       sf pier, 3 stars: the car rolled off the end (real UP to 9 m/s),
--       then the nearest chasing cop held on the pier ~9 m behind it; the
--       car hangs nose-down / floats by the end until the game's reset.
--       Every 0.1 s the bust timer. RESULT FAIL when it reaches 0.5 s (or
--       busted) while the car's origin is past the pier's end (25.5 m along;
--       perched on the lip it can drive back and busts count: set-up FAIL)
--       (play: 1.62 of 1.8 s).
--       Control cfg=bustWaterPause:false. Shots pb_hang, pb_reset.
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.2f, %.2f, %.2f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function okf(c) return c and "ok" or "FAIL" end

local function carMatrix(pos, f)
  return Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, pos.x, pos.y, pos.z)
end

local function holdCar()
  local ics = Player.Car:GetICS()
  ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
end

local function line2() return tostring(api().jobs.state().line or "") end

-- the nearest chasing cop: { i, cop, d } or nil
local function nearestChaser(c)
  local best
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit and not cop.IsDamagedOut then
      local d = cop.Car:GetICS():GetPosition():Dist(c)
      if not best or d < best.d then best = { i = i, cop = cop, d = d } end
    end
  end
  return best
end

-- a step machine: steps = { function(T, S) -> nil (next) | "wait" | seconds | "stop" }
local function machine(steps, opts)
  local S = { k = 1, wait = 0 }
  opts = opts or {}
  return {
    gameBegins = function(T)
      persist().useFile(false)
      local c = H.modCfg
      c.carJobHot, c.taxiFares, c.deliveries = false, false, false
      c.carJobFirstDelay, c.getawayFirstDelay = 999, 999
      c.payoffCopRange = 0
      if opts.begins then opts.begins(T, S, c) end
      return false
    end,
    { at = 30, run = function(T) if not opts.noPlace then H.placeOnOpenRoad(T) end end },
    { from = 60, to = 1e9, each = function(T)
        if opts.each then pcall(opts.each, T, S) end
        if S.quit then return end
        if os.clock() < S.wait then return end
        S.at = S.at or os.clock()
        local f = steps[S.k]
        if not f then S.quit = true; T.log("%s: done", opts.name); T.log("KEYS release"); T.quit(); return end
        local ok, r = pcall(f, T, S)
        if not ok then T.log("RESULT FAIL %s: step %d error: %s", opts.name, S.k, tostring(r)); r = "stop" end
        if r == "wait" then return end
        if r == "stop" then S.quit = true; T.log("KEYS release"); T.quit(); return end
        S.k = S.k + 1
        S.at = os.clock()
        if type(r) == "number" then S.wait = os.clock() + r end
      end },
    { at = 1e9, done = true },
  }
end

local function since(S) return os.clock() - (S.at or os.clock()) end

-- a getaway offer now (in the car): "wait" until there is one
local function offerStep(T, S)
  local g = api().jobs.getaway
  local st = g.state()
  local j = st and st.job
  if j and j.phase == "offer" then
    S.job = j
    T.log("getaway offer #%d at %s (%.0f m)", j.n, vs(j.spot.kerb), flat(j.spot.kerb, T.carPos()))
    return nil
  end
  if not S.asked or os.clock() - S.asked > 1.0 then
    S.asked = os.clock()
    local ok, made = pcall(g.offerNow)
    T.log("asked for a getaway offer: %s %s", tostring(ok), tostring(made))
  end
  if since(S) > 20 then T.log("RESULT FAIL set-up: no getaway offer in 20 s"); return "stop" end
  return "wait"
end

local function approach(j)
  local s = j.spot
  return H.CJ.approachLine({ pos = s.kerb, fwd = s.fwd, walk = s.walk })
end

-------------------------------------------------------------------------------
-- pf6_offer_line
-------------------------------------------------------------------------------
local function offerLine()
  local function sampler(S, want)
    return function(T)
      holdCar()
      if not S.next or os.clock() >= S.next then
        S.next = os.clock() + 0.5
        local l = line2()
        local t = os.clock() - S.t0
        local isOffer = l:find("etaway") ~= nil
        T.log("LINE %.1f s: '%s' (%s)", t, l, isOffer and "offer" or "order")
        if t >= S.from then
          S.n = S.n + 1
          if (want == "offer") == isOffer then S.good = S.good + 1 end
        end
      end
    end
  end
  local steps = {
    function(T, S)
      local o = api().jobs.order()
      if not o then
        if since(S) > 20 then T.log("RESULT FAIL set-up: no order in 20 s"); return "stop" end
        return "wait"
      end
      T.log("order: %s to the %s at %s", o.label, o.garage.name, vs(o.garage.pos))
      return nil
    end,
    offerStep,
    function(T, S)
      S.lane, S.dir = approach(S.job)
      H.CJ.placeCar(S.lane - S.dir * 120, S.dir)
      return 0.3
    end,
    function(T, S)
      local here, o = T.carPos(), api().jobs.order()
      local dc, dg = flat(here, S.job.spot.kerb), flat(here, o.garage.pos)
      T.log("car parked 120 m before the contact on its lane: contact %.0f m, the order's garage %.0f m (offer %.0f s old)", dc, dg,
            os.clock() - S.at)
      if dg <= dc + 20 then T.log("RESULT FAIL set-up: the garage (%.0f m) isn't farther than the contact (%.0f m)", dg, dc); return "stop" end
      S.t0, S.from, S.n, S.good = os.clock(), 8, 0, 0
      return nil
    end,
    function(T, S)
      S.tick = S.tick or sampler(S, "offer")
      S.tick(T)
      local t = os.clock() - S.t0
      if t > 15 and not S.shot1 then S.shot1 = true; T.log("SHOT ol_offer") end
      if t < 30 then return "wait" end
      local share = S.n > 0 and S.good / S.n or 0
      T.log("RESULT %s pf6_offer_line: parked %.0f m from the contact (the garage farther), the offer's line in %d of %d samples from 8 s to 30 s (%.0f %%; carJobOfferKeep %s), the order's in the rest",
            okf(share >= 0.6 and S.good < S.n), flat(T.carPos(), S.job.spot.kerb), S.good, S.n, share * 100, tostring(H.modCfg.carJobOfferKeep))
      S.tick, S.next = nil, nil
      return nil
    end,
    function(T, S)
      -- the order's garage 50 m behind the car: nearer than the contact
      local here = T.carPos()
      local gp = here - S.dir * 50
      api().jobs.setGarage(v(gp.x, here.y, gp.z), "test garage", false)
      T.log("the order's garage moved to %s (50 m behind the car; contact %.0f m)", vs(gp), flat(here, S.job.spot.kerb))
      S.t0, S.from, S.n, S.good = os.clock(), 1.5, 0, 0
      return nil
    end,
    function(T, S)
      S.tick = S.tick or sampler(S, "order")
      S.tick(T)
      local t = os.clock() - S.t0
      if t > 4 and not S.shot2 then S.shot2 = true; T.log("SHOT ol_order") end
      if t < 9 then return "wait" end
      local share = S.n > 0 and S.good / S.n or 0
      T.log("RESULT %s pf6_offer_line order: the garage nearer (50 m) than the contact, the order's line in %d of %d samples (%.0f %%)",
            okf(share >= 0.8), S.good, S.n, share * 100)
      return 1.0
    end,
  }
  return machine(steps, { name = "pf6_offer_line", begins = function(T, S, c) c.carJobFirstDelay = 1.0 end })
end

-------------------------------------------------------------------------------
-- pf6_contact
-------------------------------------------------------------------------------
local CT_SPOT = v(-62.5, -0.1, 419.0)
local CT_BACKS = { 50, 35, 27, 20, 15 }

local function shownNumber(l)
  if not l:find("etaway") then return nil end
  if l:find("stop here") then return 0 end
  -- the last number (the distance to the contact)
  local n = nil
  for x in l:gmatch("(%d+) m") do n = tonumber(x) end
  return n
end

local function contact()
  local steps = {
    function(T, S)
      if Level.Name ~= "london" then T.log("RESULT FAIL pf6_contact is London only"); return "stop" end
      return nil
    end,
    offerStep,
    function(T, S)
      local ok = api().jobs.getaway.moveOfferNear(CT_SPOT)
      local j = api().jobs.getaway.state().job
      T.log("contact moved near %s: %s, kerb %s (%.1f m from the play-test's)", vs(CT_SPOT), tostring(ok), vs(j.spot.kerb),
            flat(j.spot.kerb, CT_SPOT))
      if not ok or flat(j.spot.kerb, CT_SPOT) > 15 then T.log("RESULT FAIL set-up: contact not moved there"); return "stop" end
      S.job, S.k2, S.bugs = j, 1, {}
      S.lane, S.dir = approach(j)
      T.log("approach lane %s, way (%.2f, %.2f)", vs(S.lane), S.dir.x, S.dir.z)
      return nil
    end,
    function(T, S)
      local back = CT_BACKS[S.k2]
      if not S.placed then
        H.CJ.placeCar(S.lane - S.dir * back, S.dir)
        S.placed, S.pt = true, os.clock()
      end
      holdCar()
      if os.clock() - S.pt < 2.5 then return "wait" end
      local l = line2()
      local here = T.carPos()
      local straight = flat(here, S.job.spot.kerb)
      local n = shownNumber(l)
      T.log("RESULT pf6_contact %d m before (lane): line '%s', straight to the kerb %.1f m", back, l, straight)
      T.log("SHOT ct_%d", back)
      if straight < 40 then
        if l:find("Turn round") or l:find("U%-turn") then S.bugs[#S.bugs + 1] = string.format("%.0f m off, ahead: '%s'", straight, l)
        elseif n and math.abs(n - straight) > 10 then S.bugs[#S.bugs + 1] = string.format("%.0f m off: '%s'", straight, l) end
      end
      S.placed = nil
      S.k2 = S.k2 + 1
      if CT_BACKS[S.k2] then return "wait" end
      if #S.bugs > 0 then
        T.log("RESULT FAIL pf6_contact line: %s (jobLineNearBack %s)", table.concat(S.bugs, "; "), tostring(H.modCfg.jobLineNearBack))
      else
        T.log("RESULT ok pf6_contact line: no 'Turn round' and the distance right within 40 m of the contact ahead")
      end
      return nil
    end,
    function(T, S)
      -- stopped in the lane 11.5 m from the kerb
      local lat = flat(S.lane, S.job.spot.kerb)
      local back = math.sqrt(math.max(0, 11.5 ^ 2 - lat ^ 2))
      H.CJ.placeCar(S.lane - S.dir * back, S.dir)
      S.pt = os.clock()
      T.log("car stopped in the lane %.1f m before the kerb (%.1f m from it)", back, flat(S.lane - S.dir * back, S.job.spot.kerb))
      return nil
    end,
    function(T, S)
      holdCar()
      local st = api().jobs.getaway.state()
      local ph = st.job and st.job.phase or "none"
      if ph == "run" or os.clock() - S.pt > 3.0 then
        local d = flat(T.carPos(), S.job.spot.kerb)
        T.log("SHOT ct_stop")
        T.log("RESULT %s pf6_contact stop: stopped %.1f m from the contact's kerb for %.1f s: the job %s (line '%s'; getawayPickupReach %s, radius %s)",
              okf(ph == "run"), d, os.clock() - S.pt, ph == "run" and "started" or ("didn't start (" .. ph .. ")"), line2(),
              tostring(H.modCfg.getawayPickupReach), tostring(H.modCfg.getawayPickupRadius))
        return 1.5
      end
      return "wait"
    end,
  }
  return machine(steps, { name = "pf6_contact", begins = function(T, S, c) c.getaways = true end })
end

-------------------------------------------------------------------------------
-- pf6_enter_hint
-------------------------------------------------------------------------------
local function enterHint()
  local msgs = {}
  local function putBeside(T, S, gap)
    local m = Player.Car.Instance:GetMatrix()
    local c, ax = m:GetRow(3), m:GetRow(0)
    local l = math.sqrt(ax.x ^ 2 + ax.z ^ 2)
    ax = v(ax.x / l, 0, ax.z / l)
    local half = Player.Car.CarSim.Size.x / 2
    local p = v(c.x - ax.x * (half + gap), api().getPosition().y, c.z - ax.z * (half + gap))
    local g = PHYS:Collide(p + v(0, 2, 0), p - v(0, 3, 0))
    if g then p = v(p.x, g.Point.y, p.z) end
    api().placePed(p, math.atan(c.x - p.x, c.z - p.z))
    T.log("ped put %.1f m from the car's body (%.2f m from its centre), facing it", gap, flat(p, c))
  end
  local steps = {
    function(T, S) if T.carSpeed() > 0.3 then return "wait" end T.log("KEYS tap E"); return nil end,
    function(T, S)
      if not api().isOnFoot() or api().entryCam().busy() then
        if since(S) > 6 then T.log("RESULT FAIL set-up: not out of the car"); return "stop" end
        return "wait"
      end
      return 1.0
    end,
    function(T, S)
      putBeside(T, S, 2.5)
      api().watchHud(function(text) msgs[#msgs + 1] = { t = os.clock(), text = text } end)
      return 0.8
    end,
    function(T, S)
      S.eAt = os.clock()
      S.m0 = #msgs
      T.log("KEYS tap E")
      return nil
    end,
    function(T, S)
      local t = os.clock() - S.eAt
      if t > 0.6 and not S.shot1 then S.shot1 = true; T.log("SHOT eh_far") end
      if t < 1.5 then return "wait" end
      local said = {}
      for k = S.m0 + 1, #msgs do said[#said + 1] = "'" .. msgs[k].text .. "'" end
      local inCar = not api().isOnFoot()
      local ch = api().lastEnterChoice()
      T.log("RESULT %s pf6_enter_hint far: E 2.5 m from the body: %s; line 1: %s (own car %.2f m; enterHint %s)",
            okf(inCar or #said > 0), inCar and "in the car" or "still on foot", #said > 0 and table.concat(said, ", ") or "nothing",
            ch and ch.ownDist or -1, tostring(H.modCfg.enterHint))
      if inCar then return "stop" end
      return nil
    end,
    function(T, S) putBeside(T, S, 1.2); return 0.8 end,
    function(T, S) S.eAt = os.clock(); T.log("KEYS tap E"); return nil end,
    function(T, S)
      local t = os.clock() - S.eAt
      if api().isOnFoot() and t < 4 then return "wait" end
      T.log("SHOT eh_near")
      T.log("RESULT %s pf6_enter_hint near: E 1.2 m from the body: %s", okf(not api().isOnFoot()), api().isOnFoot() and "still on foot" or "in the car")
      api().watchHud(nil)
      return 1.0
    end,
  }
  return machine(steps, { name = "pf6_enter_hint" })
end

-------------------------------------------------------------------------------
-- the sf pier, driven off its end (pf6_pier_e, pf6_water_hud, pf6_pier_bust)
-------------------------------------------------------------------------------
local PIER_START = v(-645.5, 0, -800.0)
local PIER_FWD = (function() local f = v(0.07, 0, -0.99); local l = math.sqrt(f.x ^ 2 + f.z ^ 2); return v(f.x / l, 0, f.z / l) end)()

local function carUp() return Player.Car.Instance:GetMatrix():GetRow(1) end
local function roadUnder(c) return PHYS:Collide(c + v(0, 1.0, 0), c - v(0, 4, 0)) end

local function pierSteps(opts)
  return {
    function(T, S)
      if Level.Name ~= "sf" then T.log("RESULT FAIL %s is sf only (the pier)", opts.name); return "stop" end
      -- (a slow roll off the end, as in play: the car tips and hangs nose-down;
      -- at 13 m/s it flew off and floated flat)
      local s0 = PIER_START + PIER_FWD * (opts.startAlong or 12)
      local g = PHYS:Collide(s0 + v(0, 5, 0), s0 - v(0, 5, 0))
      local p = v(s0.x, g and g.Point.y or 0, s0.z)
      H.CJ.placeCar(p, PIER_FWD)
      T.log("car put on the pier at %s facing (%.2f, %.2f)", vs(p), PIER_FWD.x, PIER_FWD.z)
      return 1.5
    end,
    function(T, S)
      if opts.before then local r = opts.before(T, S); if r then return r end end
      S.ws0 = api().carWaterStats().entered
      T.log("KEYS down UP")
      S.up = true
      return nil
    end,
    function(T, S)
      local c = T.carPos()
      local along = (c.x - PIER_START.x) * PIER_FWD.x + (c.z - PIER_START.z) * PIER_FWD.z
      if S.up and (along > (opts.releaseAt or 22) or T.carSpeed() >= (opts.speed or 5)) then S.up = false; T.log("KEYS release"); T.log("released UP %.1f m along at %.1f m/s", along, T.carSpeed()) end
      local up = carUp()
      local dipped = api().carWaterStats().entered > S.ws0
      local tipped = up.y < 0.85 or dipped
      -- (noDip: over the edge, nose down, before the origin dips)
      if opts.noDip then tipped = (up.y < 0.98 and along > 23) or dipped end
      if tipped then
        S.tipAt = os.clock()
        S.tipPos = c
        T.log("TIP at %s (%.1f m along): up.y %.2f, dipped %s, road under %s, speed %.1f", vs(c), along, up.y, tostring(dipped),
              tostring(roadUnder(c) ~= nil), T.carSpeed())
        T.log("SHOT %s_tip", opts.shot)
        return nil
      end
      if since(S) > 10 then T.log("RESULT FAIL set-up: the car didn't go off the end in 10 s (%.1f m along)", along); return "stop" end
      return "wait"
    end,
  }
end

local function append(a, b) for _, x in ipairs(b) do a[#a + 1] = x end return a end

-------------------------------------------------------------------------------
-- pf6_pier_e
-------------------------------------------------------------------------------
local function pierE()
  local msgs = {}
  -- to=<delay>[,<speed>[,nodip]]
  local a1, a2, a3 = to():match("^([%d%.]*),?([%d%.]*),?(%a*)$")
  local delay = tonumber(a1) or 0.3
  local steps = pierSteps({ name = "pf6_pier_e", shot = "pe", speed = tonumber(a2) or 5, noDip = a3 == "nodip" })
  append(steps, {
    function(T, S)
      api().watchHud(function(text) msgs[#msgs + 1] = { t = os.clock(), text = text } end)
      -- what's round the car: the pier's top 1-4 m behind its centre
      local m = Player.Car.Instance:GetMatrix()
      local c, z = m:GetRow(3), m:GetRow(2)
      local l = math.sqrt(z.x ^ 2 + z.z ^ 2)
      local parts = {}
      for d = 1, 4 do
        local q = v(c.x + z.x / l * d, 0, c.z + z.z / l * d)
        local g = PHYS:Collide(v(q.x, c.y + 4, q.z), v(q.x, c.y - 4, q.z))
        parts[#parts + 1] = string.format("%d m: %s", d, g and string.format("%.2f", g.Point.y) or "none")
      end
      T.log("car %s up %s; ground behind the centre (car y %.2f): %s", vs(c), vs(m:GetRow(1)), c.y, table.concat(parts, ", "))
      return delay
    end,
    function(T, S)
      S.eAt = os.clock()
      S.m0 = #msgs
      T.log("KEYS tap E (%.2f s after the tip)", os.clock() - S.tipAt)
      return nil
    end,
    function(T, S)
      local t = os.clock() - S.eAt
      if not S.next or os.clock() >= S.next then
        S.next = os.clock() + 0.25
        local info = api().exitInfo()
        T.log("+%.2f s on foot %s | car %s up.y %.2f | exit %s / %s | water entered %d resets %d", t, tostring(api().isOnFoot()), vs(T.carPos()),
              carUp().y, tostring(info.side), tostring(info.refused), api().carWaterStats().entered, api().carWaterStats().resets)
      end
      if t > 0.5 and not S.s1 then S.s1 = true; T.log("SHOT pe_e1") end
      if t > 1.5 and not S.s2 then S.s2 = true; T.log("SHOT pe_e2") end
      if api().isOnFoot() and not S.outAt then
        S.outAt, S.outPos = os.clock(), api().getPosition()
        T.log("out at %s, %.2f s after E (%s)", vs(S.outPos), t, tostring(api().exitInfo().side))
      end
      if t < 3.5 then return "wait" end
      local said = {}
      for k = S.m0 + 1, #msgs do said[#said + 1] = string.format("'%s' at +%.2f s", msgs[k].text, msgs[k].t - S.eAt) end
      local out = S.outAt ~= nil and S.outAt - S.eAt <= 1.5
      local alive = api().respawnPending() == nil
      local resets = api().carWaterStats().resets
      T.log("RESULT pf6_pier_e: E %.2f s after the tip; %s; line 1: %s; respawn %s; water resets %d",
            S.eAt - S.tipAt, S.outAt and string.format("out at %s %.2f s after E", vs(S.outPos), S.outAt - S.eAt) or "never out",
            #said > 0 and table.concat(said, ", ") or "nothing", tostring(api().respawnPending()), resets)
      local ok
      if out then ok = alive
      else
        -- still in: a message from the mod after the game's water message
        -- (posted after the car's dip: the game's message comes with the dip
        -- and covers whatever was on line 1)
        local late = false
        for k = S.m0 + 1, #msgs do if S.dipAt and msgs[k].t >= S.dipAt + 0.05 then late = true end end
        T.log("the car's origin dipped %s", S.dipAt and string.format("%+.2f s from E", S.dipAt - S.eAt) or "never")
        ok = late
      end
      T.log("RESULT %s pf6_pier_e: %s", okf(ok), out and (alive and "got out on dry ground and alive" or "got out and died")
            or "not out within 1.5 s; a line-1 message after the game's: " .. tostring(ok))
      api().watchHud(nil)
      return 1.0
    end,
  })
  return machine(steps, { name = "pf6_pier_e", noPlace = true, each = function(T, S)
    if S.ws0 and not S.dipAt and api().carWaterStats().entered > S.ws0 then S.dipAt = os.clock() end
  end })
end

-------------------------------------------------------------------------------
-- pf6_water_hud
-------------------------------------------------------------------------------
local function waterHud()
  local steps = pierSteps({ name = "pf6_water_hud", shot = "wh" })
  append(steps, {
    function(T, S)
      local ws = api().carWaterStats()
      S.last = S.last or T.carPos()
      local c = T.carPos()
      if flat(c, S.last) > 30 then
        S.resetAt, S.fix0 = os.clock(), ws.hudFixed
        T.log("the game reset the car %.1f s after the tip: %s -> %s (resets %d); real E now", os.clock() - S.tipAt, vs(S.last), vs(c), ws.resets)
        T.log("KEYS tap E")
        return nil
      end
      S.last = c
      if os.clock() - S.tipAt > 12 then T.log("RESULT FAIL set-up: no water reset in 12 s"); return "stop" end
      return "wait"
    end,
    function(T, S)
      local t = os.clock() - S.resetAt
      local ws = api().carWaterStats()
      if ws.hudFixed > S.fix0 and not S.fixAt then
        S.fixAt = t
        T.log("HUD fix ran %.2f s after the reset (on foot %s, exit shot %s)", t, tostring(api().isOnFoot()), tostring(api().entryCam().busy()))
      end
      if api().isOnFoot() and not S.outAt then S.outAt = t; T.log("on foot %.2f s after the reset", t) end
      S.n = S.n or 0
      if t >= (S.n + 1) * 0.6 and S.n < 5 then S.n = S.n + 1; T.log("SHOT wh_%d", S.n); T.log("shot wh_%d at +%.2f s (fixed %s)", S.n, t, tostring(S.fixAt ~= nil)) end
      if t < 4.0 then return "wait" end
      T.log("RESULT %s pf6_water_hud: E at the game's water reset, out %s; the HUD fix %s (waterHudInShot %s, waterHudFixDelay %s)",
            okf(S.outAt ~= nil and S.fixAt ~= nil and S.fixAt <= 1.4), S.outAt and string.format("%.2f s after it", S.outAt) or "never",
            S.fixAt and string.format("%.2f s after it", S.fixAt) or "never", tostring(H.modCfg.waterHudInShot), tostring(H.modCfg.waterHudFixDelay))
      return 1.0
    end,
  })
  -- (play: the car bobbed and dipped again, each dip restarting the
  -- waterHudMsgTime wait, so the game's reset came within it and the
  -- after-reset wait (waterHudFixDelay) was the one that put the lines
  -- back; here one dip, ~4.8 s before the reset: the wait is made longer
  -- than that so the reset comes within it, as in play)
  return machine(steps, { name = "pf6_water_hud", noPlace = true, begins = function(T, S, c)
    c.carJobFirstDelay = 1.0
    c.waterHudMsgTime = 8.0
  end })
end

-------------------------------------------------------------------------------
-- pf6_pier_bust
-------------------------------------------------------------------------------
local function pierBust()
  local steps = pierSteps({
    name = "pf6_pier_bust", shot = "pb", speed = tonumber(to()) or 9,
    before = function(T, S)
      local a = api()
      if not S.raised then
        S.raised = os.clock()
        a.raiseWanted("test"); a.raiseWanted("test"); a.raiseWanted("test")
        T.log("3 stars (wanted %d)", a.getWanted())
      end
      local c = nearestChaser(T.carPos())
      if c then S.copI = c.i; T.log("cop #%d chasing, %.0f m off", c.i, c.d); return nil end
      if os.clock() - S.raised > 20 then T.log("RESULT FAIL set-up: no cop chased in 20 s"); return "stop" end
      return "wait"
    end,
  })
  -- (the cop held on the pier from the start of the drive, 9 m behind where the car tips)
  local HOLD = PIER_START + PIER_FWD * 17
  local function hold(S)
    local cop = S.copI and AIMAP:Police(S.copI)
    if not cop or not cop.Car then return end
    local g = PHYS:Collide(HOLD + v(0, 5, 0), HOLD - v(0, 5, 0))
    local p = v(HOLD.x, (g and g.Point.y or 0) + 0.3, HOLD.z)
    local ics = cop.Car:GetICS()
    ics:SetMatrix(carMatrix(p, PIER_FWD))
    ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
  end
  append(steps, {
    function(T, S)
      local a = api()
      local w = a.wantedInfo()
      local c = T.carPos()
      S.last = S.last or c
      local n = nearestChaser(c)
      -- (only past the pier's end, z -825.5: perched on its lip the car can drive back, busts count there)
      local along = (c.x - PIER_START.x) * PIER_FWD.x + (c.z - PIER_START.z) * PIER_FWD.z
      if along > 25.5 then S.over = (S.over or 0) + 1; S.max = math.max(S.max or 0, w.bustedFor or 0) end
      if n then S.minD = math.min(S.minD or 1e9, n.d) end
      if not S.next or os.clock() >= S.next then
        S.next = os.clock() + 0.1
        T.log("+%.1f s hang: bust %.2f/%.2f still %s grace %.1f overWater %s paused %.1f | up.y %.2f car %s | nearest chasing %s",
              os.clock() - S.tipAt, w.bustedFor or 0, w.bustTime or 0, tostring(w.still), w.grace or 0, tostring(w.overWater), w.waterPaused or 0,
              carUp().y, vs(c), n and string.format("#%d %.1f m", n.i, n.d) or "none")
      end
      if os.clock() - S.tipAt > 1.0 and not S.shot then S.shot = true; T.log("SHOT pb_hang") end
      local busted = a.respawnPending() == "busted"
      if flat(c, S.last) > 30 or busted or os.clock() - S.tipAt > 12 or (os.clock() - S.tipAt > 3 and not w.overWater and roadUnder(c)) then
        if not (flat(c, S.last) > 30 or busted) then T.log("the car is out of the water (on the pier's lip, not afloat): the end of the hang") end
        T.log("SHOT pb_reset")
        if not S.over then T.log("RESULT FAIL set-up: the car never went past the pier's end (perched on the lip)") end
        T.log("RESULT pf6_pier_bust: %s %.1f s after the tip; bust timer peaked at %.2f s (of %.2f) while the car hung there; nearest chasing cop %.1f m (bustDistance %.0f); bustWaterPause %s",
              busted and "BUSTED" or (flat(c, S.last) > 30 and "the game's water reset" or "no reset"), os.clock() - S.tipAt, S.max or 0,
              w.bustTime or 0, S.minD or -1, H.modCfg.bustDistance, tostring(H.modCfg.bustWaterPause))
        if (S.minD or 1e9) >= H.modCfg.bustDistance then
          T.log("RESULT FAIL set-up: no chasing cop within bustDistance while the car hung there")
        else
          T.log("RESULT %s pf6_pier_bust: the bust timer while hanging over the water peaked at %.2f s", okf((S.max or 0) < 0.5 and not (busted and S.over)), S.max or 0)
        end
        return 1.5
      end
      S.last = c
      return "wait"
    end,
  })
  local m = machine(steps, {
    name = "pf6_pier_bust", noPlace = true,
    begins = function(T, S, c)
      c.starEvery = 1e9
      c.escapeTime, c.carSightLoseTime, c.sightLoseTime = 999, 999, 999
    end,
    each = function(T, S)
      -- (held once the car tips: before, the car drives past that spot)
      if S.copI and S.tipAt then hold(S) end
    end,
  })
  return m
end

-------------------------------------------------------------------------------
-- pf6_wanted_label
-------------------------------------------------------------------------------
-- the job's part of the stars line ("" when none): after "WANTED **---  "
local function jobPart(line)
  line = (line or ""):gsub("%s+$", "")
  local rest = line:match("^[A-Z ]*[%*%-]+%s%s(.*)$")
  return rest or ""
end

local function wantedLabel()
  local steps = {
    offerStep,
    function(T, S)
      S.lane, S.dir = approach(S.job)
      H.CJ.placeCar(S.lane - S.dir * 4, S.dir)
      return nil
    end,
    function(T, S)
      holdCar()
      local st = api().jobs.getaway.state()
      if st.job and st.job.phase == "run" then
        T.log("getaway started: %d star(s), drop-off %s", api().getWanted(), vs(st.job.dest.kerb))
        S.dest = st.job.dest.kerb
        -- the way as in play: "Keep right in 260 m", 1570 m to go
        api().jobs.route.forceGuide({ word = "Keep right", turnDist = 260, total = 1570, back = false, nodes = {}, junctions = {}, key = "pf6" })
        S.t0, S.seen, S.bad, S.n = os.clock(), {}, {}, 0
        return nil
      end
      if since(S) > 5 then T.log("RESULT FAIL set-up: the getaway didn't start"); return "stop" end
      return "wait"
    end,
    function(T, S)
      holdCar()
      if not S.next or os.clock() >= S.next then
        S.next = os.clock() + 0.25
        local hud = tostring(api().wantedInfo().hud or "")
        local part = jobPart(hud)
        if part ~= "" then
          S.n = S.n + 1
          if not S.seen[part] then
            S.seen[part] = true
            local labelled = part:lower():find("drop") ~= nil
            T.log("STARS '%s' -> after the stars '%s' (%d characters): %s", (hud:gsub("%s+$", "")), part, #part, labelled and "labelled" or "NO LABEL")
            if not labelled then S.bad[#S.bad + 1] = "'" .. part .. "'" end
          end
        end
      end
      if os.clock() - S.t0 > 1.5 and not S.shot then S.shot = true; T.log("SHOT wl_line") end
      if os.clock() - S.t0 < 3.0 then return "wait" end
      local direct = api().jobs.route.place(S.dest, "", "drop-off", nil, 26)
      T.log("route.place(drop-off, room 26) now: '%s'", tostring(direct))
      api().jobs.route.forceGuide(nil)
      if S.n == 0 then T.log("RESULT FAIL pf6_wanted_label: no job text after the stars")
      else
        T.log("RESULT %s pf6_wanted_label: %d stars lines read; without a label: %s (jobLineShortLabel %s)", okf(#S.bad == 0), S.n,
              #S.bad > 0 and table.concat(S.bad, ", ") or "none", tostring(H.modCfg.jobLineShortLabel))
      end
      return 1.0
    end,
  }
  return machine(steps, {
    name = "pf6_wanted_label",
    begins = function(T, S, c)
      c.getaways = true
      c.bustTime, c.starEvery = 999, 1e9
      c.escapeTime, c.carSightLoseTime, c.sightLoseTime = 999, 999, 999
    end,
  })
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pf6_offer_line = offerLine()
  scenarios.pf6_contact = contact()
  scenarios.pf6_enter_hint = enterHint()
  scenarios.pf6_pier_e = pierE()
  scenarios.pf6_water_hud = waterHud()
  scenarios.pf6_pier_bust = pierBust()
  scenarios.pf6_wanted_label = wantedLabel()
end

return P
