-------------------------------------------------------------------------------
-- Modtown Madness 2 autotest: play-test 30 fixes (play-fixes-8 branch,
-- 2026-12-20). Each scenario repeats a finding of play-test 30 (PLAN.md
-- "Play-test 30", logs\20261220-*-play in the playtest-30 worktree) and
-- says RESULT ok / RESULT FAIL; each fix has a config.lua switch, and the
-- scenario run with it off (cfg=<flag>:false) is the control that must
-- FAIL. Registered from main.lua.
--
--   pf8_payoff (sf docks garage)
--       2 stars, stopped at the garage (no busts). $0 for 6 s: RESULT FAIL
--       on any "B: pay off" (or "Lose the cops or B") on line 1 (play: "B:
--       pay off the cops ($1000)" with $0). Then $1500: RESULT FAIL unless
--       the hint shows within 6 s. Control cfg=payoffHintCheck:false.
--       Shots po_poor, po_rich.
--   pf8_wrong_car (sf)
--       An order for a van (va_eurovan_f) while you sit in your own car;
--       line 2 read every 0.25 s from 5 s (after the 4 s "Not the van"
--       note) to 9 s: RESULT FAIL when it gives the way to the garage (its
--       name or a distance; play: "Van: downtown 30 m ahead" in the cab,
--       "Box truck: right in 60 m - mall 980 m" in the Mustang). Then the
--       order re-posted for the car you're in: RESULT FAIL unless line 2
--       gives the garage's way. Control cfg=carJobWrongCarText:false.
--       Shots wc_wrong, wc_right.
--   pf8_bust_cam (sf)
--       Out (real E); the ped stood where play busted it (sf (-499, -700),
--       facing south down the hill), a police car held crosswise <to> m
--       (default 3) behind it, up the hill (where play had the cop),
--       then BUSTED (clearWanted "BUSTED!" + the respawn, the real path).
--       Through the 2.5 s beat the camera's spot (api.orbit) is checked
--       against the cop car's box (its CarSim.Size, from the ground): RESULT
--       FAIL when the camera is in it, or the car is between it and the
--       ped's chest, for more than a third of the beat (play: the camera in
--       the cop car's bodywork, the ped hidden). Control
--       cfg=camCarBodies:false. Shots bc_1, bc_2.
--   pf8_shove (sf)
--       Out (real E) on the open road; the ped put 14 m ahead of the car,
--       1 star; the first chasing cop is put <to> m (default 15) behind
--       the car in its line, facing it at 10 m/s, and the ped runs on (real UP + SPACE,
--       6 s). RESULT FAIL when the car (empty, parked) is moved more than
--       3 m in 15 s (play: pushed 24 m at up to 7 m/s), and when the cop
--       never gets past the car (held behind it, the chase over). Shots
--       from the free camera above the road beside the car. Control
--       cfg=copShoveGuard:false. Shots sh_1, sh_2, sh_end.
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
local function ground(p)
  local g = PHYS:Collide(p + v(0, 3, 0), p - v(0, 6, 0))
  return g and g.Point.y or p.y
end

local function holdCar()
  local ics = Player.Car:GetICS()
  ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
end

local function line2() return (tostring(api().jobs.state().line or ""):gsub("%s+$", "")) end

-- the car's flat forward (cars face -Z)
local function carFwd()
  local r2 = Player.Car.Instance:GetMatrix():GetRow(2)
  return unit(-r2.x, -r2.z)
end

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

-- a car matrix at p facing flat unit f (rows: side, up, back)
local function carMatrix(p, f)
  return Matrix34(-f.z, 0, f.x, 0, 1, 0, -f.x, 0, -f.z, p.x, p.y, p.z)
end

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

-- out of the car with real E
local function getOut(T, S)
  holdCar()
  if api().isOnFoot() then return nil end
  if not S.outTap or os.clock() - S.outTap > 1.2 then S.outTap = os.clock(); T.log("KEYS tap E") end
  if since(S) > 8 then T.log("RESULT FAIL set-up: not out in 8 s"); return "stop" end
  return "wait"
end

-------------------------------------------------------------------------------
-- pf8_payoff
-------------------------------------------------------------------------------
local function payoffHint()
  local R = { line1 = {} }
  local function hintSince(t0)
    for _, e in ipairs(R.line1) do
      if e.t >= t0 and (e.text:find("^B: pay off") or e.text:find("^Lose the cops or B")) then return e end
    end
    return nil
  end
  local steps = {
    function(T, S)
      local g = require("scripts/ModtownMadness/jobs").garages()[1]
      if not g then T.log("RESULT FAIL no garage"); return "stop" end
      local _, d = H.CJ.approachLine(g)
      H.CJ.placeCar(g.pos, d)
      persist().data().cash = 0
      api().watchHud(function(text) R.line1[#R.line1 + 1] = { t = os.clock(), text = tostring(text) } end)
      local a = api()
      a.raiseWanted("test"); a.raiseWanted("test")
      S.t0 = os.clock()
      T.log("at the %s garage %s, wanted %d, cash $%d, pay-off $%d", g.name, vs(T.carPos()), a.getWanted(), persist().cash(),
            a.payoff.price(a.getWanted()))
      return nil
    end,
    function(T, S)
      holdCar()
      local t = os.clock() - S.t0
      if t > 2.5 and not S.shot then S.shot = true; T.log("SHOT po_poor") end
      if t < 6.0 then return "wait" end
      local e = hintSince(S.t0)
      local st = api().payoff.stats()
      T.log("RESULT %s pf8_payoff $0: wanted %d, pay-off $%d, the hint %s (want none); hints %d, poor %d (payoffHintCheck %s)",
            okf(e == nil), api().getWanted(), api().payoff.price(api().getWanted()),
            e and string.format("'%s' at +%.1f s", e.text, e.t - S.t0) or "not shown", st.hints or 0, st.hintsPoor or 0,
            tostring(H.modCfg.payoffHintCheck))
      persist().data().cash = 1500
      S.t1 = os.clock()
      T.log("cash now $%d", persist().cash())
      return nil
    end,
    function(T, S)
      holdCar()
      local t = os.clock() - S.t1
      local e = hintSince(S.t1)
      if e and not S.shotAt then S.shotAt = os.clock() + 0.4 end
      if S.shotAt and os.clock() >= S.shotAt and not S.shot2 then S.shot2 = true; T.log("SHOT po_rich") end
      if t < 6.0 and not (S.shot2 and e) then return "wait" end
      if t < 1.0 then return "wait" end
      T.log("RESULT %s pf8_payoff $1500: the hint %s (want it within 6 s)", okf(e ~= nil),
            e and string.format("'%s' at +%.1f s", e.text, e.t - S.t1) or "not shown in 6 s")
      return 1.0
    end,
  }
  return machine(steps, {
    name = "pf8_payoff", noPlace = true,
    begins = function(T, S, c)
      c.bustTime, c.escapeTime, c.starEvery = 999, 999, 1e9
      c.carSightLoseTime, c.sightLoseTime = 999, 999
    end,
  })
end

-------------------------------------------------------------------------------
-- pf8_wrong_car
-------------------------------------------------------------------------------
local function wrongCar()
  local function sample(T, S, from, to, shot)
    holdCar()
    local t = os.clock() - S.t0
    if t >= from and (not S.next or os.clock() >= S.next) then
      S.next = os.clock() + 0.25
      local l = line2()
      if l ~= S.lastL then T.log("LINE %.2f s: '%s'", t, l); S.lastL = l end
      S.lines[#S.lines + 1] = l
    end
    if t > from + 1.0 and not S.shot then S.shot = true; T.log("SHOT %s", shot) end
    return t >= to
  end
  local steps = {
    function(T, S)
      if Level.Name ~= "sf" then T.log("RESULT FAIL pf8_wrong_car is sf only (%s)", tostring(Level.Name)); return "stop" end
      local j = api().jobs
      j.postOrder("va_eurovan_f", { hot = false })
      local o = j.order()
      if not o then T.log("RESULT FAIL set-up: no order"); return "stop" end
      S.o = o
      T.log("order: '%s' ('%s') to the %s garage, %.0f m off; you're in '%s'", o.label, o.model, o.garage.name,
            flat(T.carPos(), o.garage.pos), tostring(api().getCarName()))
      S.t0, S.lines, S.shot, S.next, S.lastL = os.clock(), {}, nil, nil, nil
      return nil
    end,
    function(T, S)
      if not sample(T, S, 5.0, 9.0, "wc_wrong") then return "wait" end
      local bad, need = nil, nil
      for _, l in ipairs(S.lines) do
        if l:find(S.o.garage.name, 1, true) or l:find("%d+ m") then bad = bad or l end
        if l:find("Need") then need = need or l end
      end
      T.log("RESULT %s pf8_wrong_car wrong car: in '%s' with an order for a %s, 5-9 s: %s (carJobWrongCarText %s)",
            okf(bad == nil and need ~= nil), tostring(api().getCarName()), S.o.label,
            bad and ("the garage's way: '" .. bad .. "'") or ("'" .. tostring(need) .. "'"), tostring(H.modCfg.carJobWrongCarText))
      local m = string.lower(tostring(api().getCarName()))
      api().jobs.postOrder(m, { hot = false })
      S.o = api().jobs.order()
      T.log("order re-posted for '%s': %s to the %s garage", m, tostring(S.o and S.o.model), tostring(S.o and S.o.garage.name))
      S.t0, S.lines, S.shot, S.next, S.lastL = os.clock(), {}, nil, nil, nil
      return nil
    end,
    function(T, S)
      if not sample(T, S, 1.0, 5.0, "wc_right") then return "wait" end
      local way, need = nil, nil
      for _, l in ipairs(S.lines) do
        if l:find(S.o.garage.name, 1, true) then way = way or l end
        if l:find("Need") then need = need or l end
      end
      T.log("RESULT %s pf8_wrong_car right car: in the ordered '%s': %s", okf(way ~= nil and need == nil), tostring(S.o.model),
            way and ("'" .. way .. "'") or ("no garage way (" .. tostring(S.lines[#S.lines]) .. ")"))
      return 0.5
    end,
  }
  return machine(steps, { name = "pf8_wrong_car" })
end

-------------------------------------------------------------------------------
-- pf8_bust_cam
-------------------------------------------------------------------------------
local function bustCam()
  -- the cop car's box: { o, side, back, hw, hl, lo, hi }
  local function copBox(car)
    local m = car.Instance:GetMatrix()
    local sz = car.CarSim.Size
    local o = m:GetRow(3)
    local gy = ground(o)
    local r0, r2 = m:GetRow(0), m:GetRow(2)
    return { o = o, side = unit(r0.x, r0.z), back = unit(r2.x, r2.z), hw = sz.x / 2, hl = sz.z / 2, lo = gy, hi = gy + sz.y + 0.1,
             size = sz, gy = gy }
  end
  local function inside(b, p)
    local d = p - b.o
    local lx, lz = d.x * b.side.x + d.z * b.side.z, d.x * b.back.x + d.z * b.back.z
    return math.abs(lx) <= b.hw and math.abs(lz) <= b.hl and p.y >= b.lo and p.y <= b.hi
  end
  local function blocked(b, a, c)
    for k = 0, 20 do
      if inside(b, a + (c - a) * (k / 20)) then return true end
    end
    return false
  end
  local function holdCop(S)
    if not S.copI or not S.copM then return end
    local cop = AIMAP:Police(S.copI)
    if not cop or not cop.Car then return end
    local ics = cop.Car:GetICS()
    ics:SetMatrix(S.copM)
    ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
  end
  local steps = {
    getOut,
    function(T, S)
      -- the ped where play busted it (sf -171318 p7: (-499, -700), running
      -- south down the hill; the cop came from up the hill behind), facing
      -- south; elsewhere 8 m ahead of the car
      local f = carFwd()
      local c = T.carPos()
      local p = c + f * 8
      if Level.Name == "sf" then p, f = v(-499, c.y, -700), v(0, 0, -1) end
      p = v(p.x, ground(p), p.z)
      api().placePed(p, math.atan(f.x, f.z))
      S.pedAt, S.f = p, f
      -- the nearest cop (any) put crosswise 2.6 m behind the ped
      local best, bd
      for i = 0, AIMAP.NumPolice - 1 do
        local cop = AIMAP:Police(i)
        if cop and cop.Car then
          local d = cop.Car:GetICS():GetPosition():Dist(p)
          if not bd or d < bd then best, bd = i, d end
        end
      end
      if not best then T.log("RESULT FAIL set-up: no cop"); return "stop" end
      local q = p - f * (tonumber(os.getenv("MODTOWN_TEST_TO") or "") or 3.0)
      local side = v(f.z, 0, -f.x)  -- (the cop faces across the road)
      local gy = ground(q)
      S.copI, S.copM = best, carMatrix(v(q.x, gy + 0.6, q.z), side)
      holdCop(S)
      T.log("ped at %s facing (%.2f, %.2f); cop #%d (%.0f m off) held crosswise at %s; the ground 4.5 m behind the ped %.2f m higher",
            vs(p), f.x, f.z, best, bd, vs(q), ground(p - f * 4.5) - p.y)
      return 1.0
    end,
    function(T, S)
      local cop = AIMAP:Police(S.copI)
      local b = copBox(cop.Car)
      local o = api().orbit()
      T.log("cop car: origin %s, ground %.2f (origin %.2f over it), size (%.2f, %.2f, %.2f); camera before %s",
            vs(b.o), b.gy, b.o.y - b.gy, b.size.x, b.size.y, b.size.z, vs(o and o.cam))
      api().raiseWanted("test")
      T.log("BUST now (clearWanted BUSTED! + the respawn, as a real bust)")
      api().clearWanted("BUSTED!")
      api().forceRespawn("busted")
      S.t0, S.n, S.bad, S.inCar = os.clock(), 0, 0, 0
      return nil
    end,
    function(T, S)
      local t = os.clock() - S.t0
      if not api().respawnPending() or t > 2.3 then
        T.log("RESULT %s pf8_bust_cam: the camera in the cop car or the car between it and the ped %d of %d frames of the beat (%d in it) (camCarBodies %s)",
              okf(S.n > 10 and S.bad <= S.n / 3), S.bad, S.n, S.inCar, tostring(H.modCfg.camCarBodies))
        S.copM = nil
        return 3.0
      end
      if t > 0.3 then
        local o = api().orbit()
        local cop = AIMAP:Police(S.copI)
        if o and o.cam and o.target and cop and cop.Car then
          local b = copBox(cop.Car)
          local inC = inside(b, o.cam)
          local bl = inC or blocked(b, o.target, o.cam)
          S.n = S.n + 1
          if bl then S.bad = S.bad + 1 end
          if inC then S.inCar = S.inCar + 1 end
          if S.n % 20 == 1 then
            T.log("beat %.2f s: camera %s, look %s: %s", t, vs(o.cam), vs(o.target), inC and "IN the cop car" or (bl and "the cop car in the way" or "clear"))
          end
        end
      end
      if t > 0.8 and not S.s1 then S.s1 = true; T.log("SHOT bc_1") end
      if t > 1.8 and not S.s2 then S.s2 = true; T.log("SHOT bc_2") end
      return "wait"
    end,
  }
  return machine(steps, {
    name = "pf8_bust_cam",
    each = function(T, S) holdCop(S) end,
    begins = function(T, S, c) c.bustTime, c.escapeTime = 999, 999 end,
  })
end

-------------------------------------------------------------------------------
-- pf8_shove
-------------------------------------------------------------------------------
local function shove()
  local steps = {
    getOut,
    function(T, S)
      local f = carFwd()
      local c = T.carPos()
      S.car0, S.f = c, f
      local p = c + f * 14
      p = v(p.x, ground(p), p.z)
      api().placePed(p, math.atan(f.x, f.z))
      api().raiseWanted("test")
      T.log("car at %s facing (%.2f, %.2f); ped put at %s, 1 star", vs(c), f.x, f.z, vs(p))
      return nil
    end,
    function(T, S)
      local c = nearestChaser(api().getPosition())
      if c then
        S.copI = c.i
        local back = tonumber(os.getenv("MODTOWN_TEST_TO") or "") or 15
        local q = S.car0 - S.f * back
        local gy = ground(q)
        local ics = c.cop.Car:GetICS()
        ics:SetMatrix(carMatrix(v(q.x, gy + 0.6, q.z), S.f))
        ics.Velocity, ics.AngVelocity = S.f * 10, v(0, 0, 0)
        T.log("cop #%d chasing (%.0f m off): put %.0f m behind the car in its line at %s, 10 m/s at it", c.i, c.d, back, vs(q))
        T.log("KEYS down UP"); T.log("KEYS down SPACE")
        S.t0, S.maxMove, S.maxV, S.copNear = os.clock(), 0, 0, 1e9
        return nil
      end
      if since(S) > 25 then T.log("RESULT FAIL set-up: no cop chased in 25 s"); return "stop" end
      return "wait"
    end,
    function(T, S)
      local t = os.clock() - S.t0
      if t > 6 and not S.released then S.released = true; T.log("KEYS release") end
      -- (shots from above the road beside the car: the cop and the car in view)
      if not S.camOn then S.camOn = true; api().setCameraOverride(true) end
      local side = v(-S.f.z, 0, S.f.x)
      H.aimFreecam(S.car0 + side * 9 + v(0, 11, 0) - S.f * 2, S.car0 - S.f * 4)
      local c = T.carPos()
      local mv = flat(c, S.car0)
      if mv > S.maxMove then S.maxMove = mv end
      local vel = Player.Car:GetICS().Velocity
      local sp = math.sqrt(vel.x * vel.x + vel.z * vel.z)
      if sp > S.maxV then S.maxV = sp end
      local cop = AIMAP:Police(S.copI)
      local cd = cop and cop.Car and flat(cop.Car:GetICS():GetPosition(), c) or 1e9
      if cd < S.copNear then S.copNear = cd end
      -- (the cop past the car, on after you: its position along the road)
      if cop and cop.Car then
        local cpp = cop.Car:GetICS():GetPosition() - S.car0
        local along = cpp.x * S.f.x + cpp.z * S.f.z
        if along > 4 and not S.pastAt then S.pastAt = t; T.log("cop #%d past the car at %.1f s", S.copI, t) end
        local pd = flat(cop.Car:GetICS():GetPosition(), api().getPosition())
        if pd < (S.pedNear or 1e9) then S.pedNear = pd end
      end
      if not S.nextLog or os.clock() >= S.nextLog then
        S.nextLog = os.clock() + 1.0
        local gs = api().shoveGuard().stats()
        T.log("%.1f s: car moved %.1f m (%.1f m/s), cop #%d %.1f m from it (in pursuit %s), ped %.0f m off; guard capped %d",
              t, mv, sp, S.copI, cd, tostring(cop and cop.InPursuit), flat(api().getPosition(), c), gs.capped)
      end
      if t > 2.0 and not S.s1 then S.s1 = true; T.log("SHOT sh_1") end
      if t > 4.5 and not S.s2 then S.s2 = true; T.log("SHOT sh_2") end
      if t < 15 then return "wait" end
      T.log("SHOT sh_end")
      local gs = api().shoveGuard().stats()
      T.log("RESULT %s pf8_shove: the parked car moved %.1f m (top %.1f m/s); the cop came within %.1f m of it; guard capped %d frames, %d at a stop, %d pass(es) (copShoveGuard %s)",
            okf(S.maxMove <= 3.0), S.maxMove, S.maxV, S.copNear, gs.capped, gs.stops, gs.passes or 0, tostring(H.modCfg.copShoveGuard))
      T.log("RESULT %s pf8_shove chase: the cop %s, came within %.1f m of you", okf(S.pastAt ~= nil),
            S.pastAt and string.format("got past the car at %.1f s", S.pastAt) or "never got past the car", S.pedNear or -1)
      return 1.0
    end,
  }
  return machine(steps, {
    name = "pf8_shove",
    begins = function(T, S, c) c.bustTime, c.escapeTime, c.starEvery = 999, 999, 1e9; c.carSightLoseTime, c.sightLoseTime = 999, 999 end,
  })
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pf8_payoff = payoffHint()
  scenarios.pf8_wrong_car = wrongCar()
  scenarios.pf8_bust_cam = bustCam()
  scenarios.pf8_shove = shove()
end

return P
