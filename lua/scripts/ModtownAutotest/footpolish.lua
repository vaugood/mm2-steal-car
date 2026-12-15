-- Modtown Madness 2 autotest: on-foot route and HUD polish (foot-polish
-- branch, open items of play-test 23). Registered from main.lua.
--
--   foot_route_word
--       The route word on foot while you stand still (play-test 23 p26 /
--       p27: "Left now", "Turn round", "U-turn now" standing still). A car
--       order (other jobs off, no cops), out of the car with real E, the ped
--       put mid-road on a road 100 m+ long whose word facing one way is
--       "Turn round" and the other way isn't, facing the way that isn't.
--       Then three parts with real keys: turn round (LEFT held until the
--       ped has turned ~180 degrees), turn back (RIGHT), a quarter turn
--       (LEFT) and 2.5 s walk (UP) off the road; then from the first spot
--       again LEFT tapped 0.6 s (play p26), and running (UP SPACE) with
--       LEFT for 1.5 s (play p23). After each (the camera's lag behind the
--       ped's heading is logged), standing
--       still 5 s: the guidance's own answer (route.peek: before the
--       hold) is sampled every frame and line 2 is read. RESULT FAIL per
--       part when the answer changes while you stand still, line 2 flips
--       back (A, B, A), or line 2 at the end isn't the answer for the way
--       the ped faces; and when turning round didn't change the word.
--       Shots frw_<part>_a (0.3 s still), frw_<part>_b (4.5 s).
--       Control: cfg=jobRouteFootHeading:false (the camera's facing).
--   offer_line
--       Line 2 with a getaway offer and a car order both on (play-test 23:
--       the two took turns every 4 s, 220 m / 920 m, each with its own
--       word). In the car on the open road, an order posted, then a getaway
--       offer (getaway.offerNow). Line 2 is read every frame for 16 s.
--       RESULT FAIL when the offer isn't on line 2 within 1.5 s, or line 2
--       changes job more than once (offer -> order), or the order isn't on
--       it steadily for the last 8 s. Then the car is put 25 m before the
--       contact: RESULT FAIL unless the offer is on line 2 within 1.5 s
--       (you're going for it). Shots ol_offer, ol_order, ol_late, ol_near.
--       Control: cfg=carJobOfferLine:false.
--   refusal_drop
--       A refusal waiting for line 1 once its reason is gone (garage_shop
--       gs_offer4: "Lose the cops first" came up after the stars were
--       cleared). At the city's first garage. Part 1, on foot (real E):
--       1 star, a test event up, real U: the shop's "Lose the cops first"
--       waits in the queue; the stars are cleared and real N pressed. Part
--       2, back in the car at the garage with an order for that car and 1
--       star: the garage's refusal waits behind a test event; the stars are
--       cleared (the car is then delivered). RESULT FAIL per part when the
--       refusal never queued, or a "Lose the cops" text is put on line 1
--       after the stars were cleared; part 1 also FAILs unless the offer N
--       moved to is put up within 3.5 s (behind the test's own clear message).
--       Shots rd_offer, rd_delivered.
--       Control: cfg=hudRefuseDrop:false.

local P = {}
local T, H

local function api() return H.onfootApi() end
local function jobs() return api().jobs end
local function rt() return api().jobs.route end
local function persist() return require("scripts/ModtownMadness/persist") end
local function shop() return require("scripts/ModtownMadness/shop") end
local function okf(c) return c and "ok" or "FAIL" end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end
local function line() return tostring(jobs().state() and jobs().state().line or "") end

local function quiet()
  local c = H.modCfg
  c.carJobFirstDelay = 999
  c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
  c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
  c.bustTime, c.escapeTime = 999, 999
  c.payoffCopRange = 0
end

-- the instruction part of a line 2 text: "Left now", "Turn round", "Left in 80 m" -> "Left in"
local function instrOf(l)
  local w = l:match("^[^:]*: (.-) %- ") or l:match("^(.-) %- ")
  if not w then return "(no turn)" end
  return (w:gsub(" ?%d+ m$", ""):gsub(" in$", ""):gsub("^%l", string.upper))
end

local function isRound(sig) return sig ~= nil and sig:find("^round") ~= nil end

-------------------------------------------------------------------------------
-- foot_route_word
-------------------------------------------------------------------------------
local FR = nil
local PARTS = {
  { name = "turn round", key = "LEFT", deg = 180 },
  { name = "turn back", key = "RIGHT", deg = 180 },
  { name = "off the road", key = "LEFT", deg = 90, walk = 2.5 },
  -- (as in play-test 23 p26: LEFT tapped 0.6 s standing; p23: running with RIGHT 1.5 s)
  { name = "tap left", key = "LEFT", time = 0.6, reset = true },
  { name = "run and turn", key = "LEFT", time = 1.5, run = true, reset = true },
}

-- the camera's facing against the ped's heading, degrees
local function camLag()
  local ok, d = pcall(function()
    local b = Player.CamView.CurrentCamera:GetMatrix():GetRow(2)
    local h = api().getHeading()
    local fx, fz = -b.x, -b.z
    local px, pz = math.sin(h), math.cos(h)
    return math.deg(math.abs(math.atan(fx * pz - fz * px, fx * px + fz * pz)))
  end)
  return ok and d or -1
end

local function wrap(a)
  while a > math.pi do a = a - 2 * math.pi end
  while a < -math.pi do a = a + 2 * math.pi end
  return a
end

-- the answer facing heading h at p, with the ped's heading (the selection
-- only: the control's camera hasn't caught up with a placed ped)
local function answerAt(p, h, target)
  local c = H.modCfg
  local keep = c.jobRouteFootHeading
  c.jobRouteFootHeading = true
  api().placePed(p, h)
  api().setHeading(h)
  local a = rt().peek(target)
  c.jobRouteFootHeading = keep
  return a and a.sig or "none"
end

-- a road 100 m+ long, 250 m+ from the garage, near you, where one way is
-- "Turn round" and the other isn't: the spot, the heading that isn't
local function frPick(target)
  local graph = jobs().roads.graph()
  local here = api().getPosition()
  local cands = {}
  for _, e in ipairs(graph.edges) do
    if e.len >= 100 then
      local k = 1
      while k < #e.pts - 1 and e.cum[k + 1] < e.len / 2 do k = k + 1 end
      local a, b = e.pts[k], e.pts[k + 1]
      local mid = v((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2)
      local d = flat(mid, here)
      if d < 600 and flat(mid, target) > 250 then cands[#cands + 1] = { e = e, p = mid, a = a, b = b, d = d } end
    end
  end
  table.sort(cands, function(x, y) return x.d < y.d end)
  for i = 1, math.min(#cands, 12) do
    local c = cands[i]
    local h = math.atan(c.b.x - c.a.x, c.b.z - c.a.z)
    local p = v(c.p.x, c.p.y + 0.2, c.p.z)
    local s1 = answerAt(p, h, target)
    local s2 = answerAt(p, h + math.pi, target)
    T.log("candidate path %d (%.0f m, %.0f m off) at %s: '%s' one way, '%s' the other", c.e.id, c.e.len, c.d, vs(c.p), s1, s2)
    if isRound(s1) ~= isRound(s2) then
      if isRound(s1) then h = h + math.pi end
      return p, h, c.e.id
    end
  end
  return nil
end

local function frTick()
  local S = FR
  if not S or S.done then return end
  local now = os.clock()
  local a = api()
  local l = line()
  if l ~= S.lastLine then S.lastLine = l; T.log("LINE '%s'", l) end
  if a.getWanted() > 0 then a.clearWanted("test: not about the cops") end
  if S.phase == "setup" then
    if not jobs().order() then
      if now - (S.postAt or 0) > 1 then S.postAt = now; jobs().postOrder(nil, { hot = false }) end
      return
    end
    if not a.isOnFoot() then
      if now - (S.tapAt or 0) > 1.5 then S.tapAt = now; T.log("KEYS tap E") end
      return
    end
    local o = jobs().order()
    S.target = o.garage.pos
    T.log("order: a %s to the %s at %s; jobRouteFootHeading %s", o.label, o.garage.name, vs(S.target), tostring(H.modCfg.jobRouteFootHeading))
    local p, h, id = frPick(S.target)
    if not p then T.log("RESULT FAIL no road found where one way is 'Turn round' and the other isn't"); S.done = true; T.quit(); return end
    a.placePed(p, h)
    a.setHeading(h)
    S.spot, S.h0 = p, h
    T.log("ped put mid-road on path %d at %s, heading %.0f degrees", id, vs(p), math.deg(h))
    S.i, S.phase, S.at, S.results = 1, "settle", now, {}
  elseif S.phase == "settle" then
    local part = PARTS[S.i]
    if part.reset and not S.reset then S.reset = true; a.placePed(S.spot, S.h0); a.setHeading(S.h0) end
    if now - S.at < 3.0 then return end
    S.reset = nil
    S.part = { before = (rt().peek(S.target) or {}).sig, beforeLine = l, turned = 0, lastH = a.getHeading() }
    T.log("PART %d '%s': before: answer '%s', line 2 '%s'", S.i, part.name, tostring(S.part.before), l)
    if S.i == 1 then T.log("SHOT frw_before") end
    if part.run then T.log("KEYS down UP"); T.log("KEYS down SPACE") end
    T.log("KEYS down %s", part.key)
    S.phase, S.at = "turn", now
  elseif S.phase == "turn" then
    local part, P = PARTS[S.i], S.part
    local h = a.getHeading()
    P.turned = P.turned + wrap(h - P.lastH)
    P.lastH = h
    if (part.deg and math.abs(math.deg(P.turned)) >= part.deg - 12) or (part.time and now - S.at >= part.time) or now - S.at > 4 then
      T.log("KEYS up %s", part.key)
      if part.run then T.log("KEYS up UP"); T.log("KEYS up SPACE") end
      if part.walk then T.log("KEYS down UP"); S.phase, S.at = "walk", now
      else S.phase, S.at = "stop", now end
    end
  elseif S.phase == "walk" then
    local P = S.part
    local h = a.getHeading()
    P.turned = P.turned + wrap(h - P.lastH)
    P.lastH = h
    if now - S.at >= PARTS[S.i].walk then T.log("KEYS up UP"); S.phase, S.at = "stop", now end
  elseif S.phase == "stop" then
    -- still: the heading and the feet unchanged for 0.1 s (the keys arrive 30-100 ms late)
    local P = S.part
    local h, p = a.getHeading(), a.getPosition()
    P.turned = P.turned + wrap(h - P.lastH)
    P.lastH = h
    if P.sh and math.abs(wrap(h - P.sh)) < 1e-4 and flat(p, P.sp) < 0.05 then
      if now - P.sAt >= 0.1 then
        P.watchAt, P.raw, P.rawSeq, P.lines, P.instrSeq = now, nil, {}, {}, {}
        P.lag0, P.lagMax, P.lagOk = camLag(), 0, nil
        T.log("PART %d still: turned %.0f degrees, at %s; the camera %.0f degrees off the ped's heading", S.i, math.deg(P.turned), vs(p), P.lag0)
        S.phase = "watch"
      end
    else
      P.sh, P.sp, P.sAt = h, p, now
    end
    if now - S.at > 6 then T.log("RESULT FAIL part %d: the ped never stood still", S.i); S.done = true; T.quit() end
  elseif S.phase == "watch" then
    local P = S.part
    local dt = now - P.watchAt
    local pk = rt().peek(S.target)
    local sig = pk and pk.sig or "none"
    local lag = camLag()
    if lag > P.lagMax then P.lagMax = lag end
    if not P.lagOk and lag >= 0 and lag < 10 then P.lagOk = dt end
    if sig ~= P.raw then
      P.raw = sig
      P.rawSeq[#P.rawSeq + 1] = string.format("%.2fs %s", dt, sig)
    end
    local ins = instrOf(l)
    if ins ~= P.instrLast then
      P.instrLast = ins
      P.instrSeq[#P.instrSeq + 1] = { t = dt, ins = ins, text = l }
    end
    if dt > 0.3 and not P.shotA then P.shotA = true; T.log("SHOT frw_%d_a", S.i) end
    if dt > 4.5 and not P.shotB then P.shotB = true; T.log("SHOT frw_%d_b", S.i) end
    if dt >= 5.0 then
      local part = PARTS[S.i]
      local rawChanges = #P.rawSeq - 1
      local flips = 0
      for k = 3, #P.instrSeq do if P.instrSeq[k].ins == P.instrSeq[k - 2].ins then flips = flips + 1 end end
      local shownSig = rt().state().shownSig
      local match = shownSig == sig
      local texts = {}
      for _, e in ipairs(P.instrSeq) do texts[#texts + 1] = string.format("%.1fs '%s'", e.t, e.text) end
      T.log("part %d: the camera was %.0f degrees off the ped's heading when it stopped (at most %.0f), within 10 degrees after %s",
            S.i, P.lag0, P.lagMax, P.lagOk and string.format("%.2f s", P.lagOk) or "never")
      T.log("RESULT %s part %d '%s' (turned %.0f degrees): standing still 5 s the answer changed %d time(s) [%s]; line 2 changed %d time(s), %d flip-back(s) [%s]; at the end line 2 '%s' (%s) is the answer for the way the ped faces ('%s'): %s",
            okf(rawChanges == 0 and flips == 0 and match), S.i, part.name, math.deg(P.turned), rawChanges, table.concat(P.rawSeq, ", "),
            #P.instrSeq - 1, flips, table.concat(texts, ", "), l, tostring(shownSig), sig, match and "yes" or "no")
      if part.deg == 180 then
        local changed = isRound(sig) ~= isRound(P.before)
        T.log("RESULT %s part %d: turning round changed the word: before '%s', after '%s'", okf(changed), S.i, tostring(P.before), sig)
      end
      S.i = S.i + 1
      if not PARTS[S.i] then
        local st = rt().state().stats
        T.log("RESULT route stats: %d guides, %d held back by the hold", st.calls, st.held or 0)
        S.done = true
        S.endAt = now
        return
      end
      S.phase, S.at = "settle", now
    end
  end
end

local function footRouteWord()
  return {
    gameBegins = function(T)
      FR = { phase = "setup" }
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        T.log("foot_route_word: jobRouteFootHeading %s, jobRouteHold %s", tostring(H.modCfg.jobRouteFootHeading), tostring(H.modCfg.jobRouteHold))
      end },
    { from = 60, to = 1e9, each = function(T, f)
        if FR.done then
          if FR.endAt and os.clock() - FR.endAt > 1.5 and not FR.quit then FR.quit = true; T.quit() end
          return
        end
        local ok, err = pcall(frTick)
        if not ok then T.log("RESULT FAIL foot_route_word error: %s", tostring(err)); FR.done = true; T.quit() end
      end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- offer_line
-------------------------------------------------------------------------------
local OL = nil

local function kindOf(l)
  if l:lower():find("getaway", 1, true) then return "offer" end
  if l == "" then return "blank" end
  return "order"
end

local function olTick()
  local S = OL
  if not S or S.done then return end
  local now = os.clock()
  local l = line()
  if l ~= S.lastLine then S.lastLine = l; T.log("LINE %s '%s'", S.offerAt and string.format("+%.1fs", now - S.offerAt) or "", l) end
  local ga = jobs().getaway
  if S.phase == "setup" then
    if not jobs().order() then
      if now - (S.postAt or 0) > 1 then S.postAt = now; jobs().postOrder(nil, { hot = false }) end
      return
    end
    if now - (S.postAt or now) < 3 then return end
    if ga.offerNow() then
      S.offerAt, S.phase, S.seq = now, "watch", {}
      local j = ga.state().job
      T.log("getaway offered at %s, %.0f m off; the order: a %s to the %s, %.0f m off", vs(j.spot.kerb), flat(j.spot.kerb, Player.Car:GetICS():GetPosition()),
            jobs().order().label, jobs().order().garage.name, flat(jobs().order().garage.pos, Player.Car:GetICS():GetPosition()))
    elseif now - S.postAt > 15 then
      T.log("RESULT FAIL no getaway offer could be made"); S.done = true; T.quit()
    end
  elseif S.phase == "watch" then
    local dt = now - S.offerAt
    local k = kindOf(l)
    if k ~= "blank" and k ~= S.lastKind then
      S.lastKind = k
      S.seq[#S.seq + 1] = { t = dt, kind = k, text = l }
    end
    if dt > 2.0 and not S.s1 then S.s1 = true; T.log("SHOT ol_offer") end
    if dt > 9.0 and not S.s2 then S.s2 = true; T.log("SHOT ol_order") end
    if dt > 15.0 and not S.s3 then S.s3 = true; T.log("SHOT ol_late") end
    if dt >= 16.0 then
      local first = S.seq[1]
      local switches = #S.seq - 1
      local lastOffer = 0
      for _, e in ipairs(S.seq) do if e.kind == "offer" then lastOffer = e.t end end
      local steadyFrom = 0
      for _, e in ipairs(S.seq) do steadyFrom = e.t end
      local tl = {}
      for _, e in ipairs(S.seq) do tl[#tl + 1] = string.format("%.1fs %s '%s'", e.t, e.kind, e.text) end
      T.log("line 2 by job: %s", table.concat(tl, ", "))
      T.log("RESULT %s the offer on line 2 at first: '%s' at +%.1f s", okf(first and first.kind == "offer" and first.t < 1.5),
            tostring(first and first.text), first and first.t or -1)
      T.log("RESULT %s line 2 changed job %d time(s) in 16 s (at most 1: the offer, then the order)", okf(switches <= 1), switches)
      local last = S.seq[#S.seq]
      T.log("RESULT %s the order's route steady on line 2 for the last 8 s: last change at +%.1f s to %s", okf(last and last.kind == "order" and steadyFrom <= 8.0),
            steadyFrom, tostring(last and last.kind))
      -- going for it: 25 m before the contact
      local j = ga.state().job
      if not j or j.phase ~= "offer" then
        T.log("RESULT FAIL the offer is gone (%s)", tostring(ga.state().last and ga.state().last.why)); S.done = true; S.endAt = now; return
      end
      local lane, d = H.CJ.approachLine({ pos = j.spot.kerb, walk = j.spot.walk, fwd = j.spot.fwd })
      H.CJ.placeCar(lane - d * 25, d)
      S.phase, S.nearAt = "near", now
      T.log("car put 25 m before the contact at %s", vs(lane - d * 25))
    end
  elseif S.phase == "near" then
    local dt = now - S.nearAt
    if dt < 0.5 then
      local p = Player.Car:GetICS():GetPosition()
      local j = ga.state().job
      if j and flat(p, j.spot.kerb) > 30 then
        local lane, d = H.CJ.approachLine({ pos = j.spot.kerb, walk = j.spot.walk, fwd = j.spot.fwd })
        H.CJ.placeCar(lane - d * 25, d)
      end
    end
    if kindOf(l) == "offer" and not S.nearOk then S.nearOk = dt end
    if dt > 1.5 and not S.s4 then S.s4 = true; T.log("SHOT ol_near") end
    if dt >= 2.0 then
      local j = ga.state().job
      T.log("RESULT %s 25 m before the contact (%.0f m off) the offer is on line 2: %s ('%s')", okf(S.nearOk ~= nil and S.nearOk < 1.5),
            j and flat(Player.Car:GetICS():GetPosition(), j.spot.kerb) or -1, S.nearOk and string.format("after %.1f s", S.nearOk) or "no", l)
      S.done, S.endAt = true, now
    end
  end
end

local function offerLine()
  return {
    gameBegins = function(T)
      OL = { phase = "setup" }
      persist().useFile(false)
      quiet()
      H.modCfg.getaways = true
      return false
    end,
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        jobs().getaway.setNextIn(999)
        T.log("offer_line: carJobOfferLine %s, carJobLineCycle %s", tostring(H.modCfg.carJobOfferLine), tostring(H.modCfg.carJobLineCycle))
      end },
    { from = 60, to = 1e9, each = function(T, f)
        if OL.done then
          if OL.endAt and os.clock() - OL.endAt > 1.5 and not OL.quit then OL.quit = true; T.quit() end
          return
        end
        local ok, err = pcall(olTick)
        if not ok then T.log("RESULT FAIL offer_line error: %s", tostring(err)); OL.done = true; T.quit() end
      end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- refusal_drop
-------------------------------------------------------------------------------
local RD = nil

local function atGarage(g)
  local _, d = H.CJ.approachLine(g)
  H.CJ.placeCar(g.pos, d)
end

local function queued(pat)
  for _, t in ipairs((api().hudLine() or {}).queue or {}) do if tostring(t):find(pat, 1, true) then return true end end
  return false
end

-- line-1 texts with "Lose the cops" put up after t0
local function staleAfter(t0)
  local bad = {}
  for _, m in ipairs(RD.hud) do
    if m.t >= t0 and m.text:find("Lose the cops", 1, true) then bad[#bad + 1] = string.format("+%.1f s '%s' (%d stars)", m.t - t0, m.text, m.stars) end
  end
  return bad
end

local function rdTick()
  local S = RD
  if not S or S.done then return end
  local now = os.clock()
  local a = api()
  if S.phase == "out" then
    if a.isOnFoot() then S.phase, S.at = "offer", now
    elseif now - S.at > 1.5 then S.at = now; T.log("KEYS tap E") end
  elseif S.phase == "offer" then
    -- part 1: the offer up, 1 star, a test event, U
    if S.offerUp and now - S.offerUp > 1.0 then
      a.raiseWanted("test")
      S.phase, S.at = "wanted1", now
    elseif now - S.at > 15 then T.log("RESULT FAIL no offer on foot at the garage"); S.done = true; T.quit() end
  elseif S.phase == "wanted1" then
    if now - S.at > 2.0 then
      T.log("part 1: %d star(s); a test event, then U", a.getWanted())
      a.hudMessage("Test event: the line is busy", 3.0)
      T.log("KEYS tap U")
      S.phase, S.at = "u", now
    end
  elseif S.phase == "u" then
    if queued("Lose the cops") then
      S.q1 = true
      local hl = a.hudLine()
      T.log("part 1: the refusal waits: line 1 '%s', queue [%s]; the stars cleared", tostring(hl.cur and hl.cur.text), table.concat(hl.queue, " | "))
      S.before1 = shop().state().offer
      a.clearWanted("test: lost them")
      S.clear1 = now
      S.phase, S.at = "n", now
    elseif now - S.at > 2.0 then
      T.log("part 1: the refusal never waited in the queue (refusedWanted %d)", shop().stats().refusedWanted or 0)
      a.clearWanted("test: lost them")
      S.clear1 = now
      S.phase, S.at = "n", now
    end
  elseif S.phase == "n" then
    if now - S.at > 0.3 and not S.nTap then S.nTap = now; T.log("KEYS tap N") end
    if S.nTap and now - S.nTap > 3.0 and not S.shot1 then S.shot1 = true; T.log("SHOT rd_offer") end
    if now - S.at > 6.0 then
      local bad = staleAfter(S.clear1)
      local o = shop().offer(shop().state().offer)
      local last = nil
      for _, m in ipairs(S.hud) do if S.nTap and m.t >= S.nTap and m.t <= S.nTap + 3.5 then last = m.text end end
      T.log("RESULT %s part 1 (shop, on foot): the refusal waited in the queue %s; 'Lose the cops' put up after the stars were cleared: %d (%s)",
            okf(S.q1 and #bad == 0), tostring(S.q1 == true), #bad, table.concat(bad, ", "))
      T.log("RESULT %s part 1: N moved the offer %s -> %s '%s'; the last line-1 text within 3.5 s of N: '%s'",
            okf(o ~= nil and last ~= nil and last:find(o.label, 1, true) ~= nil and shop().state().offer ~= S.before1),
            tostring(S.before1), tostring(shop().state().offer), tostring(o and o.label), tostring(last))
      a.enterCar()
      S.phase, S.at = "car", now
    end
  elseif S.phase == "car" then
    -- part 2: in the ordered car at its garage, 1 star, the refusal behind a test event
    if now - S.at < 1.0 then return end
    if a.isOnFoot() then T.log("RESULT FAIL part 2: not back in the car"); S.done = true; T.quit(); return end
    local model = string.lower(tostring(MMSTATE.VehicleName))
    a.raiseWanted("test")
    jobs().postOrder(model, { hot = false })
    local o = jobs().order()
    T.log("part 2: in the car '%s', order for '%s' to the %s garage, %d star(s)", model, tostring(o and o.model), tostring(o and o.garage.name), a.getWanted())
    jobs().setGarage(S.g.pos, S.g.name, false)
    S.ref0 = jobs().state().stats.refused
    atGarage(S.g)
    S.phase, S.at = "zone", now
  elseif S.phase == "zone" then
    local cp = Player.Car:GetICS():GetPosition()
    if flat(cp, S.g.pos) > 4 then atGarage(S.g) end
    -- keep line 1 busy with fresh test events so the refusal must wait
    if not S.evAt or now - S.evAt > 1.0 then S.evAt = now; a.hudMessage(string.format("Test event %.0f: busy", now - S.at), 2.5) end
    -- (the garage's own refusal: the pay-off's hint says "Lose the cops or B" too)
    if jobs().state().stats.refused > S.ref0 and queued("Lose the cops") then
      S.q2 = true
      local hl = a.hudLine()
      T.log("part 2: the refusal waits: line 1 '%s', queue [%s]; the stars cleared", tostring(hl.cur and hl.cur.text), table.concat(hl.queue, " | "))
      a.clearWanted("test: lost them")
      S.clear2 = now
      S.phase, S.at = "after", now
    elseif now - S.at > 12 then
      T.log("part 2: the refusal never waited in the queue (refused %d)", jobs().state().stats.refused)
      a.clearWanted("test: lost them")
      S.clear2 = now
      S.phase, S.at = "after", now
    end
  elseif S.phase == "after" then
    if now - S.at > 3.0 and not S.shot2 then S.shot2 = true; T.log("SHOT rd_delivered") end
    if now - S.at > 7.0 then
      local bad = staleAfter(S.clear2)
      local d = jobs().state().stats.delivered
      T.log("RESULT %s part 2 (car order at its garage): the refusal waited in the queue %s; 'Lose the cops' put up after the stars were cleared: %d (%s); delivered %d",
            okf(S.q2 and #bad == 0), tostring(S.q2 == true), #bad, table.concat(bad, ", "), d)
      local st = a.hudLine().stats
      T.log("RESULT hudline: %d queued refusal(s) dropped as no longer so", st.refusalsDropped or 0)
      S.done, S.endAt = true, now
    end
  end
end

local function refusalDrop()
  return {
    gameBegins = function(T)
      RD = { hud = {}, phase = "wait" }
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T)
        local g = jobs().garages()[1]
        if not g then T.log("RESULT FAIL no garage"); RD.done = true; T.quit(); return end
        RD.g = g
        persist().data().cash = 20000
        api().watchHud(function(text)
          text = tostring(text)
          local a = api()
          RD.hud[#RD.hud + 1] = { t = os.clock(), text = text, stars = a.getWanted() }
          T.log("HUD line 1: '%s' (%d stars)", text, a.getWanted())
          if text:find("U buy", 1, true) and not RD.offerUp then RD.offerUp = os.clock() end
        end)
        atGarage(g)
        T.log("refusal_drop at the %s garage; hudRefuseDrop %s", g.name, tostring(H.modCfg.hudRefuseDrop))
      end },
    { at = 120, run = function(T) T.log("KEYS tap E"); RD.phase, RD.at = "out", os.clock() end },
    { from = 121, to = 1e9, each = function(T, f)
        if RD.done then
          if RD.endAt and os.clock() - RD.endAt > 1.5 and not RD.quit then RD.quit = true; T.quit() end
          return
        end
        local ok, err = pcall(rdTick)
        if not ok then T.log("RESULT FAIL refusal_drop error: %s", tostring(err)); RD.done = true; T.quit() end
      end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.foot_route_word = footRouteWord()
  scenarios.offer_line = offerLine()
  scenarios.refusal_drop = refusalDrop()
end

return P
