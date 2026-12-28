-- Modtown Madness 2 autotest: play-test 22 fixes (play-fixes-2 branch).
-- Registered from main.lua. Scratch scenarios from the play-test
-- (pt_dist, pt_overshoot_drive, pt_pbust) made into checks.
--
--   route_dist [to=<seed>]
--       The route guidance's distance against the pay distance
--       (roads.distance, what jobs pay by). 40 samples: the car put in the
--       middle (by length) of a random road 40 m+ long, facing a legal way
--       along it (a one-way street: its way; two-way: either), a target
--       400-1400 m off on another road; 3 frames later both numbers from
--       there (route.guideNow, fresh). RESULT FAIL when a one-way street
--       driven the legal way says "Turn round", or when the guidance's
--       total is off the pay distance by more than 5 m + 2 % on a one-way
--       street (both go the same legal way), or on a two-way street is
--       shorter than it, or longer by more than jobRouteUturn + 10 m (it
--       may keep going ahead when turning round is less than that
--       shorter). Control: cfg=jobRouteWrongWay:true (0.3.1).
--   route_overshoot
--       sf's Cruise spawn, in the junction of the TOWER boulevard facing -Z;
--       an order to the docks garage: "Right now" there. Real UP straight
--       on through the junction, DOWN from 35 m past it to a stop. Every
--       0.1 s: metres past the junction's centre, speed, line 2, the shown
--       guide. RESULT FAIL unless line 2 stops offering the turn behind you
--       ("Right now" with the junction 12 m+ behind) by 22 m past, while
--       still at speed. Shots ro_past10, ro_past20, ro_stopped. Control:
--       cfg=jobRoutePastCentre:false,jobRoutePassed:false (0.3.1).
--   stats_now [to=control]
--       P (real key) during an event message shows the stats at once. 1:
--       busted (api.forceRespawn); 0.8 s after "Released on bail" goes up,
--       real P: the first page must be on line 1 within 0.5 s of the key
--       (it waited ~4 s behind the event and was dropped). 2: in the car,
--       an event (api.hudMessage, 4 s), real P 0.6 s later: the same. 3:
--       the start: cash $9000 in memory, the start line on line 1 must not
--       come with line 2 saying the same cash (careerLineNoRepeat). Shots
--       sn_bail, sn_event, sn_start. Controls: cfg=hudAskedNow:false (1, 2
--       FAIL), cfg=careerLineNoRepeat:false (3 FAILs).
--   hud_map [to=probe]
--       The HUD map (mode 1, bottom right) and the text lines: line 1 a
--       long message, line 2 a job line (to the city's first garage) and
--       the stars' line. With the map on the mod keeps both lines clear of
--       it (hudMapAvoid); the lines are read back (api.hudLine, jobs
--       state) and shot (hm_*). to=probe: raw SetMessage / SetMessage2 with
--       padding and the mid-screen position, shots only.
--   shop_fixes
--       At the city's first garage, real U / N / E / B keys, memory career.
--       Repair at 37.3 % damage: hint and price a whole number of $25
--       points. The pay-off hint's price: an event holds line 1, 1 star at
--       the garage (the hint waits), then 2 stars: every "B: pay off" shown
--       with 2 stars must say $1000. Buying the Mustang (N to it, U), then
--       the shop must not offer it again (5 x N). Respray of the bought car
--       (2 stars, unseen 7 s, N), then busted: the car you get back must be
--       the Mustang in the new paint. Shots sf_*. Controls (each FAILs its
--       part): cfg=shopRepairWholePoints:false, payoffHintFresh:false,
--       shopSkipOwned:false, shopKeepPaint:false.
--   jack_honk
--       A traffic car stopped by the ped standing in its lane (reactions
--       hold it and it honks), then real E at its door: no honk from that
--       car during the carjack. yieldHonkRepeat 0.4 s so the control
--       (cfg=yieldIgnoreJacked:false) honks for sure.

local F = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function shop() return require("scripts/ModtownMadness/shop") end
local function jobs() return require("scripts/ModtownMadness/jobs") end
local function roads() return require("scripts/ModtownMadness/roads") end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function okf(c) return c and "ok" or "FAIL" end
local function tap(k) T.log("KEYS tap %s", k) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end

-- the mod's config, the jobs quiet (no offers, no first order), no cops sent
local function quietJobs()
  local c = H.modCfg
  c.carJobFirstDelay = 999
  c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
  c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
  c.bustTime, c.escapeTime = 999, 999
end

-------------------------------------------------------------------------------
-- route_dist
-------------------------------------------------------------------------------
local RD = nil

-- a point at `s` m along edge e (its A end first), and the segment's direction
local function along(e, s)
  for k = 1, #e.pts - 1 do
    if e.cum[k + 1] >= s or k == #e.pts - 1 then
      local a, b = e.pts[k], e.pts[k + 1]
      local l = math.max(1e-6, e.cum[k + 1] - e.cum[k])
      local t = math.max(0, math.min(1, (s - e.cum[k]) / l))
      local dx, dz = b.x - a.x, b.z - a.z
      local dl = math.max(1e-6, math.sqrt(dx * dx + dz * dz))
      return v(a.x + dx * t, a.y + (b.y - a.y) * t, a.z + dz * t), dx / dl, dz / dl
    end
  end
  return e.pts[1], 1, 0
end

local function routeDistTick(T, f)
  local P = RD
  if not P or P.finished then return end
  local a = api()
  if P.phase == "place" then
    if P.i >= P.n then
      T.log("RESULT %s route_dist turn round on a one-way street driven the legal way: %d of %d one-way samples",
            okf(P.badBack == 0), P.badBack, P.oneWay)
      T.log("RESULT %s route_dist guidance total against the pay distance: %d of %d samples off (one-way %d, two-way %d)",
            okf(P.badDist == 0), P.badDist, P.done, P.badOne, P.badTwo)
      T.log("route_dist: %d samples, %d one-way, %d said 'Turn round', %d in a junction", P.done, P.oneWay, P.backs, P.inJ)
      P.finished = true
      T.quit()
      return
    end
    P.i = P.i + 1
    local q, tries = nil, 0
    repeat
      tries = tries + 1
      local e = P.g.edges[math.random(#P.g.edges)]
      local e2 = P.g.edges[math.random(#P.g.edges)]
      if e ~= e2 and e.len > 40 and e2.len > 20 then
        local p = along(e, e.len / 2)
        local t = along(e2, e2.len / 2)
        local d = flat(p, t)
        if d > 400 and d < 1400 then q = { e = e, e2 = e2, p = p, t = t } end
      end
    until q or tries > 500
    if not q then P.i = P.n; return end
    local e = q.e
    local _, dx, dz = along(e, e.len / 2)
    -- facing a legal way: one-way streets their way, two-way either
    local towardB
    if e.ab and not e.ba then towardB = true
    elseif e.ba and not e.ab then towardB = false
    else towardB = math.random(2) == 1 end
    if not towardB then dx, dz = -dx, -dz end
    q.towardB, q.oneWay = towardB, e.ab ~= e.ba
    -- (the car faces -Z at heading 0: forward = (-sin h, -cos h))
    local h = math.atan(-dx, -dz)
    local c, sn = math.cos(h), math.sin(h)
    Player.Car:GetICS():SetMatrix(Matrix34(c, 0, -sn, 0, 1, 0, sn, 0, c, q.p.x, q.p.y + 0.6, q.p.z))
    pcall(function() local ics = Player.Car:GetICS(); ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0) end)
    P.cur, P.phase, P.at = q, "wait", f
  elseif P.phase == "wait" and f - P.at >= 3 then
    local q = P.cur
    local here = T.carPos()
    local pay, info = roads().distance(here, q.t, roads().carHeading())  -- (as the jobs pay)
    local g = a.jobs.route.guideNow(q.t)
    local tot = g and g.total
    local word = g and g.word or "-"
    local back = g and g.back
    local bad, why = false, ""
    if pay and tot then
      P.done = P.done + 1
      if q.oneWay then P.oneWay = P.oneWay + 1 end
      if back then P.backs = P.backs + 1 end
      if g.inJunction then P.inJ = P.inJ + 1 end
      local diff = tot - pay
      if q.oneWay then
        if back then P.badBack = P.badBack + 1; bad, why = true, "TURN ROUND on a one-way street" end
        if math.abs(diff) > 5 + 0.02 * pay then P.badDist = P.badDist + 1; P.badOne = P.badOne + 1; bad = true; why = why .. " DIST" end
      else
        local uturn = H.modCfg.jobRouteUturn or 60
        if diff < -(5 + 0.02 * pay) or diff > uturn + 10 + 0.02 * pay then
          P.badDist = P.badDist + 1; P.badTwo = P.badTwo + 1; bad = true; why = why .. " DIST"
        end
      end
    end
    T.log("RD %d: %s lanes %d/%d, path %d facing %s; target path %d (%.0f, %.0f): pay %s (from path %s), route %s (on path %s, off %.1f m)%s, word %s%s%s",
          P.i, q.oneWay and "ONE-WAY" or "two-way", q.e.lanes0, q.e.lanes1, q.e.id, q.towardB and "A->B" or "B->A", q.e2.id, q.t.x, q.t.z,
          pay and string.format("%.0f", pay) or "nil", tostring(info and info.fromPath), tot and string.format("%.0f", tot) or "nil",
          tostring(g and g.edge), g and g.off or -1, back and " (turn round)" or "", tostring(word), g and g.inJunction and " IN JUNCTION" or "",
          bad and ("  <-- BAD" .. why) or "")
    P.phase = "place"
  end
end

local function routeDist()
  return {
    gameBegins = function(T) quietJobs(); return false end,
    { at = 60, run = function(T)
        local g = roads().graph()
        local seed = tonumber(to()) or 4242
        math.randomseed(seed)
        RD = { g = g, i = 0, n = 40, done = 0, oneWay = 0, backs = 0, inJ = 0, badBack = 0, badDist = 0, badOne = 0, badTwo = 0,
               phase = "place" }
        T.log("route_dist: %d edges, seed %d, jobRouteWrongWay %s, jobRouteUturn %s", #g.edges, seed,
              tostring(H.modCfg.jobRouteWrongWay), tostring(H.modCfg.jobRouteUturn))
      end },
    { from = 61, to = 100000, each = routeDistTick },
    { at = 100001, done = true },
  }
end

-------------------------------------------------------------------------------
-- route_overshoot
-------------------------------------------------------------------------------
local RO = nil

local function roTick(T, f)
  local P = RO
  if not P or P.done then return end
  local now = os.clock()
  local here = T.carPos()
  local past = (here.x - P.spot.x) * P.fwd.x + (here.z - P.spot.z) * P.fwd.z
  local speed = T.carSpeed()
  if P.phase == "go" and past >= 35 then T.log("KEYS up UP"); T.log("KEYS down DOWN"); P.phase = "brake" end
  if P.phase == "brake" and speed < 0.5 then T.log("KEYS up DOWN"); P.phase = "still"; P.stopAt = now end
  if past >= 10 and not P.s10 then P.s10 = true; T.log("SHOT ro_past10") end
  if past >= 20 and not P.s20 then P.s20 = true; T.log("SHOT ro_past20") end
  if now < P.next then return end
  P.next = now + 0.1
  local rs = api().jobs.route.state()
  local g = rs and rs.shown
  local line = tostring(jobs().state().line)
  local l = line:lower()
  -- the passed turn still offered: a side word "now" for a junction behind you
  local jb = nil
  if g and g.turnAt then
    local tx, tz = g.turnAt.x - here.x, g.turnAt.z - here.z
    local d = math.sqrt(tx * tx + tz * tz)
    local fw = Player.Car.Instance:GetMatrix():GetRow(2) * -1.0
    local ang = math.deg(math.acos(math.max(-1, math.min(1, (tx * fw.x + tz * fw.z) / math.max(0.01, d)))))
    jb = { d = d, ang = ang }
  end
  local offering = l:find("now") and (l:find("left") or l:find("right")) and not l:find("round")
  local behind = offering and jb and jb.d > 12 and jb.ang > 110
  if past > 0 and not offering and P.offered and not P.leftAt then P.leftAt, P.leftSpeed = past, speed end
  if offering then P.offered = true end
  if behind then P.behindMax = math.max(P.behindMax or 0, past) end
  T.log("RO %.1f m past, %.1f m/s: line '%s' | word %s back %s edge %s turn %s%s", past, speed, line, tostring(g and g.word),
        tostring(g and g.back), tostring(g and g.edge), jb and string.format("%.0f m at %.0f deg", jb.d, jb.ang) or "-",
        behind and "  <-- PASSED TURN STILL OFFERED" or "")
  if P.phase == "still" and now - P.stopAt >= 1.5 then
    T.log("SHOT ro_stopped")
    T.log("RESULT %s route_overshoot: the passed turn left line 2 at %s m past (%s m/s; want by 22 m); offered with the junction behind you until %s m past; stopped %.1f m past: '%s'",
          okf(P.leftAt and P.leftAt <= 22 and (P.behindMax or 0) <= 22), P.leftAt and string.format("%.1f", P.leftAt) or "never",
          P.leftSpeed and string.format("%.1f", P.leftSpeed) or "-", P.behindMax and string.format("%.1f", P.behindMax) or "-", past, line)
    T.log("RESULT %s route_overshoot stopped past the junction: no side word for it ('%s')", okf(not behind), line)
    local st = api().jobs.route.state().stats
    T.log("route stats: held %d, waited %d, passed behind %s, in junction %d", st.held, st.waited, tostring(st.passedBehind), st.inJunction)
    P.done = true
    T.log("KEYS release")
    P.quitAt = now + 1.0
  end
end

local function routeOvershoot()
  return {
    gameBegins = function(T) quietJobs(); return false end,
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local js = jobs()
        local g = nil
        for _, gg in ipairs(js.garages()) do if gg.name == "docks" then g = gg end end
        if not g then T.log("RESULT FAIL no docks garage (sf only)"); T.quit(); return end
        g = js.setGarage(g.pos, g.name, false)
        js.postOrder(nil, { hot = false })
        local m = Player.Car.Instance:GetMatrix()
        local fw = m:GetRow(2) * -1.0
        local l = math.sqrt(fw.x * fw.x + fw.z * fw.z)
        local p = T.carPos()
        RO = { spot = v(p.x, p.y, p.z), fwd = v(fw.x / l, 0, fw.z / l), next = 0, phase = "wait" }
        T.log("route_overshoot: docks garage at %s, spawn %s; jobRoutePastCentre %s, jobRoutePassed %s", vs(g.pos), vs(p),
              tostring(H.modCfg.jobRoutePastCentre), tostring(H.modCfg.jobRoutePassed))
      end },
    { at = 120, run = function(T)
        T.log("at the start: line '%s'", tostring(jobs().state().line))
        T.log("SHOT ro_start")
        RO.phase = "go"
        T.log("KEYS down UP")
      end },
    { from = 121, to = 1e9, each = function(T, f)
        roTick(T, f)
        if RO and RO.quitAt and os.clock() > RO.quitAt then RO.quitAt = nil; T.quit() end
        if RO and RO.phase == "go" and f > 121 + 60 * 15 then T.log("RESULT FAIL never got 35 m past"); T.log("KEYS release"); T.quit() end
      end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- stats_now
-------------------------------------------------------------------------------
local SN = nil

local function isPage(text)
  return text:find("^Cash %$%d+, %d+ jobs? done") ~= nil
end

local function snCheck(T, label, tapAt)
  local first = nil
  for _, m in ipairs(SN.hud) do
    if m.t >= tapAt - 0.05 and isPage(m.text) then first = m.t - tapAt; break end
  end
  T.log("RESULT %s stats_now %s: page 1 on line 1 %s after the P key (want under 0.5 s)", okf(first and first < 0.5), label,
        first and string.format("%.2f s", first) or "never (in 4 s)")
end

local function statsNow()
  return {
    gameBegins = function(T)
      SN = { hud = {} }
      persist().useFile(false)
      quietJobs()
      return false
    end,
    { at = 1, run = function(T)
        persist().earn("test", 9000)
        T.log("stats_now: cash %d, hudAskedNow %s, careerLineNoRepeat %s", persist().cash(), tostring(H.modCfg.hudAskedNow),
              tostring(H.modCfg.careerLineNoRepeat))
        api().watchHud(function(text) SN.hud[#SN.hud + 1] = { t = os.clock(), text = tostring(text) } end)
      end },
    -- 3. the start line and line 2 (the start line goes up at 0.5 s)
    { at = 75, run = function(T)
        local s = api().hudLine()
        local l1 = s and s.cur and s.cur.up and s.cur.text or ""
        local l2 = tostring(jobs().state().line or "")
        local dup = l1:find("Cash %$") and l2:find("Cash %$")
        T.log("RESULT %s stats_now start: line 1 '%s', line 2 '%s' (the cash once)", okf(l1:find("Cash %$") and not dup), l1, l2)
        T.log("SHOT sn_start")
      end },
    { at = 200, run = function(T)
        H.placeOnOpenRoad(T)
        api().raiseWanted("test")
        api().forceRespawn("busted")
        T.log("busted (api.forceRespawn)")
      end },
    { from = 201, to = 1400, each = function(T, f)
        if SN.tap1 then
          if not SN.shot1 and os.clock() - SN.tap1 > 0.45 then SN.shot1 = true; T.log("SHOT sn_bail"); local s = api().hudLine()
            T.log("0.45 s after P: line 1 '%s' (%s)", tostring(s and s.cur and s.cur.text), tostring(s and s.cur and s.cur.kind)) end
          return
        end
        local bail = nil
        for _, m in ipairs(SN.hud) do if m.text == "Released on bail" or m.text:find("^Bail %$") then bail = m.t end end
        if bail and os.clock() - bail >= 0.8 then SN.tap1 = os.clock(); tap("P") end
      end },
    { at = 1410, run = function(T)
        if not SN.tap1 then T.log("RESULT FAIL stats_now bail: never saw 'Released on bail'") else snCheck(T, "after the bail", SN.tap1) end
        if persist().state().pages then tap("P") end  -- (stop the pages)
      end },
    -- 2. an event message, then P
    { at = 1700, run = function(T)
        api().hudMessage("Test event: four seconds", 4.0)
        T.log("event posted")
      end },
    { at = 1736, run = function(T) SN.tap2 = os.clock(); tap("P") end },
    { at = 1765, run = function(T)
        local s = api().hudLine()
        T.log("0.5 s after P: line 1 '%s' (%s), queue [%s]", tostring(s and s.cur and s.cur.text), tostring(s and s.cur and s.cur.kind),
              table.concat(s and s.queue or {}, " | "))
        T.log("SHOT sn_event")
      end },
    { at = 1980, run = function(T)
        snCheck(T, "during an event", SN.tap2)
        local parts = {}
        for _, m in ipairs(SN.hud) do if m.t >= SN.tap2 - 1 then parts[#parts + 1] = string.format("+%.1f '%s'", m.t - SN.tap2, m.text) end end
        T.log("line 1 from the event on: %s", table.concat(parts, ", "))
      end },
    { at = 2000, done = true },
  }
end

-------------------------------------------------------------------------------
-- hud_map
-------------------------------------------------------------------------------
local HM = nil

local function mapMode() local ok, m = pcall(function() return Player.HUD.Map:GetCurrentMapMode() end); return ok and m or nil end
local function setMap(n) pcall(function() Player.HUD.Map:SetMapMode(n) end) end

local function hudMapProbe()
  local L1 = "Getaway! Lose the cops, then the drop-off"
  local L2 = "WANTED **---  Turn round - 1130 m"
  local function raw(a, b, pos) pcall(function() Player.HUD:SetMessage(a, 5.0, pos or 0); Player.HUD:SetMessage2(b) end) end
  local sp = string.rep(" ", 12)
  local nb = string.rep("\160", 12)
  local steps = {
    { "plain", function() raw(L1, L2) end },
    { "pad_spaces", function() raw("Lose the cops, then drop-off" .. sp, "WANTED **--- Turn round 1130 m" .. sp) end },
    { "pad_nbsp", function() raw("Lose the cops, then drop-off" .. nb, "WANTED **--- Turn round 1130 m" .. nb) end },
    { "short22", function() raw("Lose cops, then drop", "**--- Turn round 1130m") end },
    { "pad_short", function() raw("Lose the cops first" .. string.rep(" ", 10), "Right in 80 m - 640 m" .. string.rep(" ", 10)) end },
    { "mid", function() raw(L1, L2, 1) end },
    { "map2", function() setMap(2); raw(L1, L2, 0) end },
  }
  local s = {
    gameBegins = function(T) quietJobs(); H.modCfg.carJobHudLine = false; return false end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T); setMap(1) end },
  }
  for i, st in ipairs(steps) do
    local f0 = 60 + i * 60
    s[#s + 1] = { at = f0, run = function(T) st[2](); T.log("probe %s: map mode %s", st[1], tostring(mapMode())) end }
    s[#s + 1] = { at = f0 + 30, run = function(T) T.log("SHOT hm_probe_%s", st[1]) end }
  end
  s[#s + 1] = { at = 60 + (#steps + 1) * 60, done = true }
  return s
end

local function hudMap()
  if to() == "probe" then return hudMapProbe() end
  local LONG = "Getaway! Lose the cops, then the drop-off"
  local SHORT = "Lose the cops first"
  local function state(T, label)
    local s = api().hudLine()
    local l1 = tostring(s and s.cur and s.cur.up and s.cur.text or "")
    local l2 = tostring(jobs().state().line or "")
    local st = tostring(api().wantedInfo().hud or "")
    T.log("%s (map mode %s): line 1 '%s' [%d] position %s, line 2 '%s' [%d], stars line '%s' [%d]", label, tostring(mapMode()),
          l1, #l1, tostring(s and s.pos), l2, #l2, st, #st)
    return { l1 = l1, l2 = l2, st = st, pos = s and s.pos }
  end
  local max = function() return H.modCfg.hudMapLineMax or 30 end
  return {
    gameBegins = function(T) quietJobs(); H.modCfg.carJobFirstDelay = 600; return false end,
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        jobs().postOrder(nil, { hot = false })
        HM = {}
        T.log("hud_map: order to the %s garage; hudMapAvoid %s, hudMapLineMax %s", tostring(jobs().order() and jobs().order().garage.name),
              tostring(H.modCfg.hudMapAvoid), tostring(H.modCfg.hudMapLineMax))
      end },
    -- map off: the lines as they always were
    { at = 150, run = function(T) setMap(0); api().hudMessage(LONG, 3.0) end },
    { at = 200, run = function(T) HM.off = state(T, "map off, long message"); T.log("SHOT hm_off") end },
    -- the small map: a short message and the job line left of it
    { at = 260, run = function(T) setMap(1); api().hudMessage(SHORT, 3.0) end },
    { at = 320, run = function(T)
        local s = state(T, "small map, short message"); T.log("SHOT hm_small_short")
        T.log("RESULT %s hud_map small map: short line 1 at the bottom (position %s), line 2 %d chars (max %d)",
              okf(s.pos == 0 and s.l1 == SHORT and #s.l2 > 0 and #s.l2 <= max()), tostring(s.pos), #s.l2, max())
      end },
    { at = 340, run = function(T) api().hudMessage(LONG, 3.0) end },
    { at = 400, run = function(T)
        local s = state(T, "small map, long message"); T.log("SHOT hm_small_long")
        T.log("RESULT %s hud_map small map: a %d-char line 1 goes mid-screen (position %s)", okf(s.pos == 1 and s.l1 == LONG), #LONG, tostring(s.pos))
      end },
    -- the message runs out: back at the bottom
    { at = 600, run = function(T)
        local s = state(T, "small map, message gone"); T.log("SHOT hm_small_after")
        T.log("RESULT %s hud_map small map: back at the bottom when the message is gone (position %s)", okf(s.pos == 0), tostring(s.pos))
      end },
    -- wanted: the stars' line with the job after it
    { at = 620, run = function(T)
        -- (a hot order for the car you drive: its garage goes after the stars)
        H.modCfg.carJobHot = true
        T.log("hot order for '%s': %s", api().getCarName(), tostring(jobs().postOrder(string.lower(api().getCarName()), { hot = true })))
        api().raiseWanted("test"); api().raiseWanted("test")
      end },
    { at = 900, run = function(T)
        local s = state(T, "small map, wanted"); T.log("SHOT hm_small_wanted")
        T.log("RESULT %s hud_map small map: the stars' line %d chars (max %d)", okf(#s.st > 0 and #s.st <= max()), #s.st, max())
      end },
    -- the big map: mid-screen
    { at = 920, run = function(T) api().clearWanted("test"); setMap(2); api().hudMessage(SHORT, 3.0) end },
    { at = 980, run = function(T)
        local s = state(T, "big map"); T.log("SHOT hm_big")
        T.log("RESULT %s hud_map big map: lines mid-screen (position %s)", okf(s.pos == 1), tostring(s.pos))
      end },
    -- (2 -> 1 -> 0 as the map key cycles. Either way SetMapMode out of 2
    -- leaves the lower half stale: shot hm_off_again shows old text over
    -- the big map; only the RESULT counts here, docs/lua-api-notes.md)
    { at = 1000, run = function(T) setMap(1) end },
    { at = 1010, run = function(T) setMap(0); api().hudMessage(LONG, 3.0) end },
    { at = 1060, run = function(T)
        local s = state(T, "map off again"); T.log("SHOT hm_off_again")
        T.log("RESULT %s hud_map map off: line 1 at the bottom as before (position %s), line 2 '%s'", okf(s.pos == 0 and s.l1 ~= ""),
              tostring(s.pos), s.l2)
        local st = api().hudLine().stats
        T.log("hudline map stats: padded %s, mid %s, moves %s", tostring(st.mapPadded), tostring(st.mapMid), tostring(st.mapMoves))
      end },
    { at = 1100, done = true },
  }
end
-------------------------------------------------------------------------------
-- shop_fixes
-------------------------------------------------------------------------------
local SF = nil

local function sfText() local s = shop().state(); return tostring(s and s.lastText) end
local function sfCash(n) persist().data().cash = n end

local function sfPlace(reset)
  local g = SF.g
  local _, d = H.CJ.approachLine(g)
  if reset then
    local sim = Player.Car.CarSim
    local r = sim.ResetPosition
    local keep = v(r.x, r.y, r.z)
    sim.ResetPosition = g.pos + v(0, 0.6, 0)
    Player.Car:Reset()
    sim.ResetPosition = keep
  end
  H.CJ.placeCar(g.pos, d)
  SF.placedAt = T.carPos()
end

local function sfWatch(T, f)
  if not SF.placedAt or api().isOnFoot() then return end
  if not SF.hb then SF.hb = true; T.log("KEYS down SPACE") end
  if SF.track then
    local d, w = flat(T.carPos(), SF.placedAt), T.carSpeed()
    SF.track.off, SF.track.fast = math.max(SF.track.off, d), math.max(SF.track.fast, w)
    if w > 2 then SF.track.n = SF.track.n + 1 end
  end
  if flat(T.carPos(), SF.placedAt) > 4 then
    T.log("the car was pushed %.1f m off: put back", flat(T.carPos(), SF.placedAt))
    sfPlace(true)
  end
end

local function variant() local ok, n = pcall(function() return Player.Car.Instance.Variant end); return ok and n or nil end

local function shopFixes()
  local s = {
    gameBegins = function(T)
      SF = { hud = {} }
      persist().useFile(false)
      quietJobs()
      H.modCfg.carJobFirstDelay = 600
      H.modCfg.payoffCopRange = 0
      H.modCfg.upgrades = false  -- (they come before the cars: gta_money to=shop)
      return false
    end,
    { at = 30, run = function(T)
        local g = jobs().garages()[1]
        if not g then T.log("RESULT FAIL no garage"); T.quit(); return end
        SF.g = g
        api().watchHud(function(text) SF.hud[#SF.hud + 1] = { t = os.clock(), text = tostring(text), stars = api().getWanted() } end)
        sfPlace(true)
        sfCash(20000)
        local d = Player.Car.CarDamage
        pcall(function() d:AddDamage(d.MaxDamage * 0.373) end)
        T.log("shop_fixes at the %s garage: damage %.2f %%", g.name, 100 * d.DamageAmount / d.MaxDamage)
      end },
    { from = 31, to = 1999, each = function(T, f) if SF.placedAt and not SF.out then sfWatch(T, f) end end },
    -- 1. repair price: whole $25 points
    { at = 150, run = function(T)
        local d = Player.Car.CarDamage
        local pts = 100 * d.DamageAmount / d.MaxDamage
        local price = shop().repairPrice(pts)
        local t = sfText()
        T.log("RESULT %s repair price $%d for %.2f points: a whole number of $%d points (hint '%s')",
              okf(price % (H.modCfg.shopRepairPerPoint or 25) == 0 and t:find(string.format("^U: repair %%$%d of %%$%%d+$", price))), price, pts,
              H.modCfg.shopRepairPerPoint or 25, t)
        local bad = {}
        for _, p in ipairs({ 0.6, 1.0, 12.34, 37.3, 50.01, 89.99, 90.0004, 98.9, 100 }) do
          local pr = shop().repairPrice(p)
          if pr % (H.modCfg.shopRepairPerPoint or 25) ~= 0 then bad[#bad + 1] = string.format("%.4g:$%d", p, pr) end
        end
        T.log("RESULT %s repair prices of other damages all whole points (%s)", okf(#bad == 0), #bad == 0 and "all" or table.concat(bad, " "))
        T.log("SHOT sf_repair_hint")
        SF.cash0 = persist().cash()
        SF.price = price
      end },
    { at = 170, run = function(T) tap("U") end },
    { at = 210, run = function(T)
        local paid = SF.cash0 - persist().cash()
        T.log("RESULT %s repaired for $%d (hint said $%d)", okf(paid == SF.price and paid % 25 == 0), paid, SF.price)
      end },
    -- 2. the pay-off hint's price: the line held by an event, 1 star (the hint waits), then 2 stars
    { at = 240, run = function(T)
        api().hudMessage("Test event: holding line 1", 4.0)
        api().raiseWanted("test")
        SF.t1 = os.clock()
        T.log("1 star at the garage with line 1 held: pay-off price $%d", api().payoff.price(api().getWanted()))
      end },
    { at = 300, run = function(T)
        api().raiseWanted("test")
        SF.t2 = os.clock()
        T.log("now %d stars: price $%d", api().getWanted(), api().payoff.price(api().getWanted()))
      end },
    { at = 380, run = function(T) T.log("SHOT sf_payoff_hint") end },
    { at = 560, run = function(T)
        local shown, stale = {}, 0
        for _, m in ipairs(SF.hud) do
          if m.t >= SF.t1 and m.text:find("pay off") then
            shown[#shown + 1] = string.format("+%.1f '%s' (%d stars)", m.t - SF.t1, m.text, m.stars)
            local want = "$" .. tostring(api().payoff.price(m.stars))
            if not m.text:find(want, 1, true) then stale = stale + 1 end
          end
        end
        T.log("pay-off hints shown: %s", table.concat(shown, ", "))
        T.log("RESULT %s pay-off hint price current when shown: %d stale of %d", okf(#shown > 0 and stale == 0), stale, #shown)
        api().clearWanted("test")
        T.log("KEYS up SPACE"); SF.hb = false
      end },
    -- 3. buying the Mustang, then it isn't offered again
    { at = 600, run = function(T) SF.out = true; tap("E") end },
    { at = 700, run = function(T)
        T.log("on foot %s, offer '%s' (%d)", tostring(api().isOnFoot()), sfText(), shop().state().offer or -1)
        shop().state().offer = 3  -- (the cab; N shows the Mustang)
      end },
    { at = 710, run = function(T) tap("N") end },
    { at = 750, run = function(T)
        T.log("offer '%s'", sfText())
        sfCash(20000)
      end },
    { at = 760, run = function(T) tap("U") end },
    { at = 820, run = function(T)
        local b = shop().stats().lastBuy or {}
        SF.bought, SF.paint0 = b.basename, variant()
        local o = shop().offer(shop().state().offer)
        T.log("RESULT %s bought '%s' (car '%s', paint %s); the offer now %d '%s'", okf(b.basename == "vpmustang99" and api().getCarName() == "vpmustang99"),
              tostring(b.basename), tostring(api().getCarName()), tostring(SF.paint0), shop().state().offer, tostring(o and o.label))
        SF.offers = { o and o.basename }
      end },
    { at = 840, run = function(T) tap("N") end },
    { at = 880, run = function(T) SF.offers[#SF.offers + 1] = shop().state().shown and shop().state().shown.basename; tap("N") end },
    { at = 920, run = function(T) SF.offers[#SF.offers + 1] = shop().state().shown and shop().state().shown.basename; tap("N") end },
    { at = 960, run = function(T) SF.offers[#SF.offers + 1] = shop().state().shown and shop().state().shown.basename; tap("N") end },
    { at = 1000, run = function(T) SF.offers[#SF.offers + 1] = shop().state().shown and shop().state().shown.basename; tap("N") end },
    { at = 1040, run = function(T)
        SF.offers[#SF.offers + 1] = shop().state().shown and shop().state().shown.basename
        local again = 0
        for _, b in ipairs(SF.offers) do if b == "vpmustang99" then again = again + 1 end end
        T.log("RESULT %s the bought Mustang not offered again: offers after buying %s", okf(again == 0), table.concat(SF.offers, ", "))
        T.log("SHOT sf_offer_after")
      end },
    -- 4. in the bought car: respray, then busted
    { at = 1060, run = function(T)
        local m = Player.Car:GetICS():GetMatrix()
        api().placePed(m:GetRow(3) - m:GetRow(0) * 2.2)
      end },
    { at = 1080, run = function(T) tap("E") end },
    { at = 1140, run = function(T)
        T.log("in the car %s ('%s')", tostring(not api().isOnFoot()), api().getCarName())
        SF.out = false
        -- (the car left behind stands in the same place: the two pushed each
        -- other about at up to 6 m/s, and N with the car over 2 m/s was
        -- refused, "Stop at the garage first": 1 run in 17)
        local _, d = H.CJ.approachLine(SF.g)
        for _, e in ipairs(api().getParkedCars()) do
          local ics = e.car:GetICS()
          local p = ics:GetPosition()
          if flat(p, SF.g.pos) < 12 then
            local m = ics:GetMatrix()
            m.m30, m.m32 = p.x - d.x * 25, p.z - d.z * 25
            ics:SetMatrix(m)
          end
        end
        sfPlace(true)
        api().raiseWanted("test"); api().raiseWanted("test")
        SF.paint1 = variant()
        T.log("2 stars in the bought car at the garage, paint %s", tostring(SF.paint1))
        SF.track = { off = 0, fast = 0, n = 0 }
      end },
    { at = 1640, run = function(T)
        local near = 1e9
        for _, e in ipairs(api().getParkedCars()) do near = math.min(near, flat(e.car:GetICS():GetPosition(), T.carPos())) end
        T.log("at N: %.1f m/s, %.1f m from where it was put; since then at most %.1f m/s, %.1f m, %d frames over 2 m/s; the car left behind %.1f m off",
              T.carSpeed(), flat(T.carPos(), SF.placedAt), SF.track.fast, SF.track.off, SF.track.n, near)
        SF.track = nil
        tap("N")
      end },
    { at = 1700, run = function(T)
        local r = shop().stats().lastRespray or {}
        SF.paint2 = variant()
        T.log("RESULT %s resprayed the bought car: paint %s -> %s, stars %d", okf(r.after ~= nil and r.after ~= r.before and api().getWanted() == 1),
              tostring(r.before), tostring(SF.paint2), api().getWanted())
        T.log("SHOT sf_resprayed")
        T.log("KEYS up SPACE"); SF.hb = false; SF.out = true
        api().forceRespawn("busted")
        SF.t3 = os.clock()
      end },
    { at = 2100, run = function(T)
        local name, p = api().getCarName(), variant()
        T.log("RESULT %s after a bust your car is '%s' in paint %s (want vpmustang99 in the resprayed %s, bought in %s)",
              okf(name == "vpmustang99" and p == SF.paint2), tostring(name), tostring(p), tostring(SF.paint2), tostring(SF.paint1))
        local me, c = api().getPosition(), T.carPos()
        if me then api().setHeading(math.atan(c.x - me.x, c.z - me.z)) end
      end },
    { at = 2140, run = function(T) T.log("SHOT sf_bust_paint")
        local late = {}
        for _, m in ipairs(SF.hud) do
          if SF.t3 and m.t > SF.t3 + 1.0 and m.text:find("pay off") and m.stars == 0 then late[#late + 1] = m.text end
        end
        T.log("RESULT %s no pay-off hint with no stars after the bust: %d (%s)", okf(#late == 0), #late, table.concat(late, ", "))
      end },
    { at = 2170, done = true },
  }
  return s
end

-------------------------------------------------------------------------------
-- jack_honk
-------------------------------------------------------------------------------
local JH = nil

local function reactions() return require("scripts/ModtownMadness/reactions") end

local function jhTick(T, f)
  local P = JH
  if not P or P.done then return end
  local a = api()
  local now = os.clock()
  if P.phase == "find" then
    if not a.isOnFoot() then return end
    local me = a.getPosition()
    local best, bd = nil, nil
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local amb = AIMAP:Vehicle(i)
      if amb and amb.Instance.Flags ~= 0 and amb.Speed > 4 and not amb.InAccident then
        local d = amb:GetMatrix():GetRow(3):Dist(me)
        if d > 30 and d < 150 and (not bd or d < bd) then best, bd = i, d end
      end
    end
    if not best then return end
    P.i, P.phase, P.at = best, "stand", now
    T.log("jack_honk: traffic #%d, %.0f m off", best, bd)
  elseif P.phase == "stand" then
    -- stand in its lane 30 m ahead until it has stopped for you and honked
    local amb = AIMAP:Vehicle(P.i)
    local m = amb:GetMatrix()
    local fw = m:GetRow(2) * -1.0
    if not P.spot then
      P.spot = m:GetRow(3) + fw * 30
      a.placePed(P.spot, math.atan(-fw.x, -fw.z))
      P.honks0 = reactions().stats().honks
    end
    if reactions().stats().honks > P.honks0 and amb.Speed < 0.3 then
      -- just ahead of its bumper (still in its way, within reach), then E:
      -- as in the play-test, where E was pressed standing in front of it
      local spot = m:GetRow(3) + fw * (amb.FrontBumperDistance + 1.0)
      a.placePed(spot, math.atan(-fw.x, -fw.z))
      P.phase, P.at = "door", now
      T.log("jack_honk: #%d stopped and honked (%d honks); just ahead of it", P.i, reactions().stats().honks)
      T.log("SHOT jh_stopped")
    elseif now - P.at > 12 then
      T.log("jack_honk: #%d didn't stop for the ped (%.1f m/s, held %s): next car", P.i, amb.Speed, tostring(reactions().isHeld(P.i)))
      P.phase, P.spot = "find", nil
      P.tries = (P.tries or 0) + 1
      if P.tries > 4 then T.log("RESULT FAIL jack_honk: no car stopped for the ped"); P.done = true; T.quit() end
    end
  elseif P.phase == "door" and now - P.at > 0.3 then
    P.h0, P.i0 = reactions().stats().honks, reactions().stats().ignored or 0
    tap("E")
    P.phase, P.at = "jack", now
  elseif P.phase == "jack" then
    local st = reactions().stats()
    if st.honks ~= (P.hSeen or P.h0) then
      local n = st.honks - (P.hSeen or P.h0)
      P.hSeen = st.honks
      if a.jackInProgress() then P.during = (P.during or 0) + n end
      T.log("jack_honk: honk by #%s (the jacked car #%d), carjack %s, on foot %s", tostring(st.lastHonk), P.i, tostring(a.jackInProgress()), tostring(a.isOnFoot()))
    end
    if a.jackInProgress() and not P.jackSeen then P.jackSeen = now; T.log("SHOT jh_jack") end
    if not a.isOnFoot() or now - P.at > 6 then
      local honks = P.during or 0  -- (while the carjack is on: E's own latency can leave one before it)
      local ign = (reactions().stats().ignored or 0) - P.i0
      T.log("RESULT %s jack_honk: in the car %s ('%s'), carjack seen %s, honks during the carjack %d, ignored %d",
            okf(P.jackSeen and not a.isOnFoot() and honks == 0), tostring(not a.isOnFoot()), a.getCarName(), tostring(P.jackSeen ~= nil), honks, ign)
      P.done = true
      T.quit()
    end
  end
end

local function jackHonk()
  return {
    gameBegins = function(T)
      quietJobs()
      H.modCfg.yieldHonkRepeat = 0.4
      H.modCfg.yieldHonkDelay = 0.4
      H.modCfg.carjackPause = math.max(H.modCfg.carjackPause or 0, 1.5)
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 60, run = function(T) tap("E") end },
    { at = 120, run = function(T) JH = { phase = "find" } end },
    { from = 121, to = 1e9, each = jhTick },
    { at = 1e9, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.route_dist = routeDist()
  scenarios.route_overshoot = routeOvershoot()
  scenarios.stats_now = statsNow()
  scenarios.hud_map = hudMap()
  scenarios.shop_fixes = shopFixes()
  scenarios.jack_honk = jackHonk()
end

return F
