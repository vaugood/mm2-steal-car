-------------------------------------------------------------------------------
-- Modtown Madness 2 autotest: play-test 29 fixes (play-fixes-7 branch,
-- 2026-12-20). Each scenario repeats a finding of play-test 29 (PLAN.md
-- "Play-test 29", logs\20261220-*-play in the playtest-29 worktree) and
-- says RESULT ok / RESULT FAIL; each fix has a config.lua switch, and the
-- scenario run with it off (cfg=<flag>:false) is the control that must
-- FAIL. The ghost traffic hits are pt29_ghost's (playtest29.lua; control
-- cfg=trafficGhostSkip:false). Registered from main.lua.
--
--   pf7_drop_side (sf)
--       A car order whose garage is moved to the play-test's taxi drop-off
--       kerb (-641.8, 35.3, 221.3); the car is put at 7 spots where play
--       read "Turn round - drop-off 15-35 m" (the drop-off 13-27 m beside /
--       behind, logs\20261220-122317-play p220-p235), held still 1.5 s
--       each; line 2 (the order's line, real HUD) and route.place's text
--       for "Drop-off" (as taxi.lua asks it) read. RESULT FAIL when within
--       40 m either says "Turn round" / "U-turn" or gives a number more
--       than 10 m off the straight distance. Control
--       cfg=jobLineNearSide:false. Shots ds_<n>.
--   pf7_order_car (city=london)
--       An order for a Euro saloon (va_euro_l); out (real E), a US sedan
--       (va_sedans_s; any other model if none) carjacked with real keys;
--       line 2 read every 0.25 s for 5 s: RESULT FAIL unless it says "Not
--       the ..." (play: "Saloon: turn round - mall 430 m" in a sedan). Then
--       the order is re-posted for the model you sit in (no note: you were
--       in it), out (real E) and back in (real E): RESULT FAIL unless line
--       2 says "Right car". Control cfg=carJobCarNote:false. Shots
--       oc_wrong, oc_right.
--   pf7_respray (sf docks garage)
--       2 stars at the garage, stopped; a chasing cop held 150 m off or 9 m
--       behind the car. Line 1 watched 5 s each: $0, cop far: RESULT FAIL
--       on an "N: respray" hint; $10000, cop near: the same; $10000, cop
--       far: RESULT FAIL unless the hint shows. Then the cop near, real N
--       ("Not with the cops this close"), 0.4 s later busted (as a real
--       bust: clearWanted "BUSTED!" + the respawn): RESULT FAIL unless
--       "BUSTED!" is on line 1 within 0.5 s (play: 1.3 s behind the
--       refusal). Controls cfg=shopResprayHintCheck:false (hints) and
--       cfg=hudRefuseCut:false (BUSTED). Shots rs_<n>.
--   pf7_water_short (sf)
--       The car put in the shallows by the Embarcadero (-291, -778) where
--       in play it dipped and the game reset it to the kerb 26-32 m off
--       (under waterResetJump 40 m: the reset went unseen, line 2 stayed
--       mid-screen 2-3 s, p13-p14). RESULT FAIL unless the HUD fix runs
--       within 1.4 s of the reset. Control cfg=waterResetAtSpot:false.
--       Shots wr_<n>.
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function okf(c) return c and "ok" or "FAIL" end
local function unit(x, z) local l = math.sqrt(x * x + z * z); return v(x / l, 0, z / l) end

local function holdCar()
  local ics = Player.Car:GetICS()
  ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
end

local function line2() return (tostring(api().jobs.state().line or ""):gsub("%s+$", "")) end

-- a step machine: steps = { function(T, S) -> nil (next) | "wait" | seconds | "stop" }
local function machine(steps, opts)
  local S = { k = 1, wait = 0 }
  opts = opts or {}
  return {
    gameBegins = function(T)
      persist().useFile(false)
      local c = H.modCfg
      c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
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

-------------------------------------------------------------------------------
-- pf7_drop_side
-------------------------------------------------------------------------------
local DROP = v(-641.8, 35.3, 221.3)
-- where the car was in play when line 2 said "Turn round - drop-off ..": position, facing (x, z)
local DS_SPOTS = {
  { -655.75, 35.15, 224.81, -0.06, 0.99 },
  { -656.10, 34.73, 230.15, -0.07, 0.99 },
  { -657.04, 33.59, 244.37, -0.07, 0.99 },
  { -654.18, 34.97, 227.10, 0.24, 0.97 },
  { -648.31, 34.49, 233.11, 0.73, 0.68 },
  { -645.00, 34.25, 236.18, 0.73, 0.68 },
  { -649.62, 34.41, 234.15, 1.00, 0.06 },
}

local function shownNumber(l)
  local n = nil
  for x in l:gmatch("(%d+) m") do n = tonumber(x) end
  return n
end

local function dropSide()
  local steps = {
    function(T, S)
      if Level.Name ~= "sf" then T.log("RESULT FAIL pf7_drop_side is sf only (%s)", tostring(Level.Name)); return "stop" end
      local j = api().jobs
      if not j.order() then
        if since(S) > 20 then T.log("RESULT FAIL set-up: no order in 20 s"); return "stop" end
        pcall(j.postOrder)
        return "wait"
      end
      local g = j.setGarage(DROP, "drop", false)
      T.log("order: %s, its garage moved to the play-test's drop-off %s", j.order().label, vs(g.pos))
      S.n, S.bugs = 1, {}
      return nil
    end,
    function(T, S)
      local e = DS_SPOTS[S.n]
      if not S.placed then
        H.CJ.placeCar(v(e[1], e[2], e[3]), unit(e[4], e[5]))
        S.placed, S.pt = true, os.clock()
      end
      holdCar()
      if os.clock() - S.pt < 1.5 then return "wait" end
      local j = api().jobs
      local here = T.carPos()
      local straight = flat(here, DROP)
      local l = line2()
      local direct = tostring(j.route.place(DROP, "", "Drop-off", j.direction))
      T.log("RESULT spot %d %s facing (%.2f, %.2f): straight %.1f m; line 2 '%s'; taxi's text '%s'", S.n, vs(here), e[4], e[5],
            straight, l, direct)
      T.log("SHOT ds_%d", S.n)
      if straight < 40 then
        for _, t in ipairs({ l, direct }) do
          local n = shownNumber(t)
          if t:find("Turn round") or t:find("U%-turn") or t:find("turn round") then
            S.bugs[#S.bugs + 1] = string.format("%d: %.0f m off: '%s'", S.n, straight, t)
          elseif n and math.abs(n - straight) > 10 and not t:find("stop here") then
            S.bugs[#S.bugs + 1] = string.format("%d: %.0f m off, says %d: '%s'", S.n, straight, n, t)
          end
        end
      end
      S.placed = nil
      S.n = S.n + 1
      if DS_SPOTS[S.n] then return "wait" end
      if #S.bugs > 0 then
        T.log("RESULT FAIL pf7_drop_side: %s (jobLineNearSide %s)", table.concat(S.bugs, "; "), tostring(H.modCfg.jobLineNearSide))
      else
        T.log("RESULT ok pf7_drop_side: no 'Turn round' and the distance right at %d spots within 40 m of the drop-off (jobLineNearSide %s)",
              #DS_SPOTS, tostring(H.modCfg.jobLineNearSide))
      end
      return 0.5
    end,
  }
  return machine(steps, { name = "pf7_drop_side", noPlace = true, begins = function(T, S, c) c.carJobFirstDelay = 1.0 end })
end

-------------------------------------------------------------------------------
-- pf7_order_car
-------------------------------------------------------------------------------
local function orderCar()
  local function sample(T, S, want, shot)
    holdCar()
    local t = os.clock() - S.t0
    if not S.next or os.clock() >= S.next then
      S.next = os.clock() + 0.25
      local l = line2()
      if l ~= S.lastL then T.log("LINE %.2f s: '%s'", t, l); S.lastL = l end
      if l:find(want) and not S.seenAt then S.seenAt = t; S.seenText = l end
    end
    if t > 1.0 and not S.shot then S.shot = true; T.log("SHOT %s", shot) end
    if t > 2.5 and not S.shot2 then S.shot2 = true; T.log("SHOT %s_2", shot) end
    return t
  end
  local steps = {
    function(T, S)
      if Level.Name ~= "london" then T.log("RESULT FAIL pf7_order_car is London only (%s)", tostring(Level.Name)); return "stop" end
      local j = api().jobs
      j.postOrder("va_euro_l")
      local o = j.order()
      if not o then T.log("RESULT FAIL set-up: no order"); return "stop" end
      T.log("order: '%s' ('%s') to the %s; you're in '%s'", o.label, o.model, o.garage.name, tostring(api().getCarName()))
      S.St = { phase = "exit", t = os.clock(), bad = {}, model = "va_sedans_s",
               reorder = function(m) T.log("(no va_sedans_s with a clear door: a '%s' instead; the order stays)", m) end }
      return nil
    end,
    function(T, S)
      local r = H.TJ.stealTick(S.St)
      if S.St.fail then T.log("RESULT FAIL set-up: %s", S.St.fail); return "stop" end
      if r ~= "done" then return "wait" end
      T.log("in '%s' (carjacked with real keys); the order is '%s'", tostring(S.St.got), api().jobs.order().model)
      if S.St.got == "va_euro_l" then T.log("RESULT FAIL set-up: got the ordered model itself"); return "stop" end
      S.t0, S.seenAt, S.shot, S.next = os.clock(), nil, nil, nil
      return nil
    end,
    function(T, S)
      local t = sample(T, S, "Not the", "oc_wrong")
      if t < 5 then return "wait" end
      T.log("RESULT %s pf7_order_car wrong car: in a '%s' with an order for a '%s': %s (carJobCarNote %s)", okf(S.seenAt ~= nil),
            tostring(S.St.got), api().jobs.order().label,
            S.seenAt and string.format("'%s' at %.2f s", S.seenText, S.seenAt) or "no 'Not the ...' on line 2",
            tostring(H.modCfg.carJobCarNote))
      -- the order for this car (posted while in it: no note), then out and back in
      api().jobs.postOrder(S.St.got)
      T.log("order re-posted for '%s'", tostring(S.St.got))
      return 1.0
    end,
    function(T, S)
      holdCar()
      if api().isOnFoot() then return 1.0 end
      if not S.outTap or os.clock() - S.outTap > 1.0 then S.outTap = os.clock(); T.log("KEYS tap E") end
      if since(S) > 8 then T.log("RESULT FAIL set-up: not out in 8 s"); return "stop" end
      return "wait"
    end,
    function(T, S)
      if not api().isOnFoot() then
        T.log("back in '%s'", tostring(api().getCarName()))
        S.t0, S.seenAt, S.shot, S.shot2, S.next, S.lastL = os.clock(), nil, nil, nil, nil, nil
        return nil
      end
      if not S.inTap or os.clock() - S.inTap > 1.5 then S.inTap = os.clock(); T.log("KEYS tap E") end
      if since(S) > 8 then T.log("RESULT FAIL set-up: not back in within 8 s"); return "stop" end
      return "wait"
    end,
    function(T, S)
      local t = sample(T, S, "Right car", "oc_right")
      if t < 5 then return "wait" end
      T.log("RESULT %s pf7_order_car right car: back in the ordered '%s': %s", okf(S.seenAt ~= nil), tostring(api().getCarName()),
            S.seenAt and string.format("'%s' at %.2f s", S.seenText, S.seenAt) or "no 'Right car' on line 2")
      return 0.5
    end,
  }
  return machine(steps, { name = "pf7_order_car", begins = function(T, S, c) c.carJobFirstDelay = 999 end })
end

-------------------------------------------------------------------------------
-- pf7_respray
-------------------------------------------------------------------------------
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

local function respray()
  local R = { line1 = {} }
  local function shop() return require("scripts/ModtownMadness/shop") end
  local function holdCop(S)
    local cop = S.copI and AIMAP:Police(S.copI)
    if not cop or not cop.Car or not S.copAt then return end
    local p = S.copAt
    local g = PHYS:Collide(p + v(0, 6, 0), p - v(0, 6, 0))
    local ics = cop.Car:GetICS()
    ics:SetMatrix(Matrix34(-S.dir.z, 0, S.dir.x, 0, 1, 0, -S.dir.x, 0, -S.dir.z, p.x, (g and g.Point.y or p.y) + 0.4, p.z))
    ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
  end
  local function hintSince(t0)
    for _, e in ipairs(R.line1) do
      if e.t >= t0 and e.text:find("^N: lose a star") then return e end
    end
    return nil
  end
  local function phase(name, cash, near, wantHint, shot)
    return function(T, S)
      if not S.pt then
        S.pt = os.clock()
        persist().data().cash = cash
        S.copAt = near and (S.carAt - S.dir * 9) or (S.carAt - S.dir * 150)
        T.log("%s: cash $%d, the chasing cop #%d held %s", name, cash, S.copI, near and "9 m behind the car" or "150 m off")
      end
      holdCar()
      local t = os.clock() - S.pt
      if t > 2.5 and not S.shot then S.shot = true; T.log("SHOT %s", shot) end
      if t < 5.5 then return "wait" end
      local e = hintSince(S.pt)
      local st = shop().stats()
      T.log("RESULT %s pf7_respray %s: wanted %d, the respray hint %s (want %s); held %d, poor %d (shopResprayHintCheck %s)",
            okf((e ~= nil) == wantHint), name, api().getWanted(), e and string.format("'%s' at +%.1f s", e.text, e.t - S.pt) or "not shown",
            wantHint and "shown" or "none", st.hintsHeld or 0, st.hintsPoor or 0, tostring(H.modCfg.shopResprayHintCheck))
      S.pt, S.shot = nil, nil
      return nil
    end
  end
  local steps = {
    function(T, S)
      local g = require("scripts/ModtownMadness/jobs").garages()[1]
      if not g then T.log("RESULT FAIL no garage"); return "stop" end
      local _, d = H.CJ.approachLine(g)
      H.CJ.placeCar(g.pos, d)
      S.g, S.dir = g, d
      S.carAt = T.carPos()
      api().watchHud(function(text) R.line1[#R.line1 + 1] = { t = os.clock(), text = tostring(text) } end)
      local a = api()
      a.raiseWanted("test"); a.raiseWanted("test")
      T.log("at the %s garage %s, wanted %d", g.name, vs(S.carAt), a.getWanted())
      return 0.5
    end,
    function(T, S)
      holdCar()
      local c = nearestChaser(T.carPos())
      if c then S.copI = c.i; T.log("cop #%d chasing, %.0f m off", c.i, c.d); return nil end
      if since(S) > 25 then T.log("RESULT FAIL set-up: no cop chased in 25 s"); return "stop" end
      return "wait"
    end,
    phase("$0, cop far", 0, false, false, "rs_1"),
    phase("cash, cop near", 10000, true, false, "rs_2"),
    phase("cash, cop far", 10000, false, true, "rs_3"),
    function(T, S)
      -- the cop near, N: refused; then busted while the refusal is up
      if not S.pt then
        S.pt = os.clock()
        S.copAt = S.carAt - S.dir * 9
        T.log("the cop 9 m behind; real N in 1.5 s")
      end
      holdCar()
      local t = os.clock() - S.pt
      if t >= 1.5 and not S.tapped then S.tapped = os.clock(); T.log("KEYS tap N") end
      if S.tapped and not S.refusedAt then
        for _, e in ipairs(R.line1) do
          if e.t >= S.tapped and e.text:find("^Not with the cops") then S.refusedAt = e.t; T.log("refusal up: '%s'", e.text) end
        end
      end
      if S.refusedAt and not S.bustAt and os.clock() - S.refusedAt >= 0.4 then
        S.bustAt = os.clock()
        T.log("BUST now (clearWanted BUSTED! + the respawn, as a real bust)")
        api().clearWanted("BUSTED!")
        api().forceRespawn("busted")
      end
      if S.bustAt then
        local seen
        for _, e in ipairs(R.line1) do if e.t >= S.bustAt and e.text == "BUSTED!" then seen = e.t - S.bustAt; break end end
        if os.clock() - S.bustAt > 0.3 and not S.shot then S.shot = true; T.log("SHOT rs_bust") end
        if (seen and S.shot) or os.clock() - S.bustAt > 3 then
          T.log("RESULT %s pf7_respray bust: 'BUSTED!' on line 1 %s after the bust, the refusal up %.1f s before it (hudRefuseCut %s)",
                okf(seen ~= nil and seen <= 0.5), seen and string.format("%.2f s", seen) or "not within 3 s", S.bustAt - S.refusedAt,
                tostring(H.modCfg.hudRefuseCut))
          S.copAt = nil
          return 2.0
        end
        return "wait"
      end
      if t > 6 then T.log("RESULT FAIL set-up: N wasn't refused for the cop (%s)", tostring(R.line1[#R.line1] and R.line1[#R.line1].text)); return "stop" end
      return "wait"
    end,
  }
  return machine(steps, {
    name = "pf7_respray", noPlace = true,
    each = function(T, S) holdCop(S) end,
    begins = function(T, S, c)
      c.bustTime, c.escapeTime, c.starEvery = 999, 999, 1e9
      c.carSightLoseTime, c.sightLoseTime = 999, 999
      c.shopResprayUnseen = 0
    end,
  })
end

-------------------------------------------------------------------------------
-- pf7_water_short
-------------------------------------------------------------------------------
local WS_SPOT, WS_FWD = v(-291.0, -1.9, -778.0), unit(0.96, -0.27)

local function waterShort()
  local steps = {
    function(T, S)
      if Level.Name ~= "sf" then T.log("RESULT FAIL pf7_water_short is sf only"); return "stop" end
      H.CJ.placeCar(WS_SPOT, WS_FWD)
      S.ws0 = api().carWaterStats()
      S.entered0, S.fix0 = S.ws0.entered, S.ws0.hudFixed
      T.log("car put in the shallows at %s (play: dipped there, reset 26-32 m to the kerb)", vs(T.carPos()))
      S.last = T.carPos()
      return nil
    end,
    function(T, S)
      local ws = api().carWaterStats()
      local c = T.carPos()
      if ws.entered > S.entered0 and not S.dipAt then S.dipAt = os.clock(); T.log("dip seen at %s (entered %d)", vs(c), ws.entered) end
      if flat(c, S.last) > 8 then
        S.resetAt, S.fixN = os.clock(), ws.hudFixed
        T.log("the game reset the car %.1f s after the dip: %s -> %s (%.1f m; resets %d, near-spot resets %s, the spot %s)",
              S.dipAt and os.clock() - S.dipAt or -1, vs(S.last), vs(c), flat(c, S.last), ws.resets, tostring(ws.nearResets),
              vs(ws.lastSpot))
        return nil
      end
      S.last = c
      if since(S) > 20 then T.log("RESULT FAIL set-up: no water reset in 20 s (dip %s)", tostring(S.dipAt ~= nil)); return "stop" end
      return "wait"
    end,
    function(T, S)
      local t = os.clock() - S.resetAt
      local ws = api().carWaterStats()
      if ws.hudFixed > S.fixN and not S.fixAt then S.fixAt = t; T.log("HUD fix ran %.2f s after the reset", t) end
      S.n = S.n or 0
      if t >= (S.n + 1) * 0.6 and S.n < 5 then S.n = S.n + 1; T.log("SHOT wr_%d", S.n); T.log("shot wr_%d at +%.2f s (fixed %s)", S.n, t, tostring(S.fixAt ~= nil)) end
      if t < 4.0 then return "wait" end
      T.log("RESULT %s pf7_water_short: the HUD fix %s after the game's reset (waterResetAtSpot %s)", okf(S.fixAt ~= nil and S.fixAt <= 1.4),
            S.fixAt and string.format("%.2f s", S.fixAt) or "not within 4 s", tostring(H.modCfg.waterResetAtSpot))
      return 0.5
    end,
  }
  return machine(steps, { name = "pf7_water_short", noPlace = true, begins = function(T, S, c) c.carJobFirstDelay = 1.0 end })
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pf7_drop_side = dropSide()
  scenarios.pf7_order_car = orderCar()
  scenarios.pf7_respray = respray()
  scenarios.pf7_water_short = waterShort()
end

return P
