-------------------------------------------------------------------------------
-- Play-test 24 scenarios (playtest-24 branch, 2026-12-14). Each repeats a
-- finding from play (logs\20261214-*-play in the playtest-24 worktree).
--
--   pt24_e_choice
--       sf play p30-p46: standing between your own parked car and a
--       stopped traffic car, touching the traffic car and facing it, E put
--       you back into your own car behind you, three times ("E: own 0.44 m
--       (score -0.12), traffic#274 0.40 m (score 0.40)"): enterOwnBonus
--       (1.0 m) outweighs the most enterFacingPenalty can add (0.6 m). The
--       scenario puts your car 1.0 m in front of a held traffic car, the
--       ped in the gap 0.45 m off the side line facing the traffic car,
--       and taps the real E. RESULT FAIL when E takes the car behind you
--       although the one you face is as near (within 0.15 m). Control
--       cfg=enterOwnBonus:0 must pass. Shots ec_before, ec_after.
--
--   pt24_long_label
--       sf play p17/p14/p53: an order for the Ford Mustang Fastback (21
--       characters). Line 1's "Wrong car: they want a Ford Mustang
--       Fastback" (44) wrapped: "Fastback" was drawn over line 2. Line 2
--       away from the garage read "Right 70 m - 1110 m" and on foot "Turn
--       round - 580 m": neither the car nor the garage. Part 1: the order's
--       label set to to=<label> (default "Ford Mustang Fastback", '_' for
--       spaces), line 2 read 2 s later at the start (RESULT FAIL when it
--       names neither the car nor the garage). Part 2: the car put at the
--       garage (another model): RESULT FAIL when line 1's "Wrong car" text
--       is over 40 characters (it wraps onto line 2). Shots ll_line2,
--       ll_wrong, ll_wrong_b. to=taxi is the control (short label: passes).
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function jobs() return require("scripts/ModtownMadness/jobs") end
local function okf(c) return c and "ok" or "FAIL" end
local function vs(p) return p and string.format("(%.2f, %.2f, %.2f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

local function quiet()
  local c = H.modCfg
  c.carJobFirstDelay = 999
  c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
  c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
  c.bustTime, c.escapeTime = 999, 999
  c.payoffCopRange = 0
end

-------------------------------------------------------------------------------
-- pt24_e_choice
-------------------------------------------------------------------------------
local EC = nil

local function ecTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - EC.t
  local function go(p) EC.phase, EC.t = p, now end
  if EC.hold then pcall(function() EC.hold.amb:SetSpeedCap(0) end) end
  if EC.phase == "exit" then
    if a.isOnFoot() then T.log("on foot"); go("find")
    elseif T.carSpeed() < 1 and (not EC.tapAt or now - EC.tapAt > 0.8) then T.log("KEYS tap E"); EC.tapAt = now
    elseif dt > 10 then T.log("RESULT FAIL never got out of the car"); go("end") end
  elseif EC.phase == "find" then
    local best = H.CJ.findCar(nil, a.getPosition(), EC.bad, nil, 0)
    if best then
      EC.hold = best
      T.log("traffic #%d '%s' %.0f m off, held with SetSpeedCap(0)", best.i, best.model, best.d)
      go("hold")
    elseif dt > 30 then T.log("RESULT FAIL no traffic car to use in 30 s"); go("end") end
  elseif EC.phase == "hold" then
    local amb = EC.hold.amb
    local c = amb:GetMatrix():GetRow(3)
    local moved = EC.last and flat(c, EC.last) or 99
    EC.last = c
    if moved < 0.01 and dt > 0.5 then go("place")
    elseif dt > 8 then EC.bad[EC.hold.i] = true; EC.hold = nil; go("find") end
  elseif EC.phase == "place" then
    local amb = EC.hold.amb
    local m = amb:GetMatrix()
    local c = m:GetRow(3)
    local f = m:GetRow(2) * -1.0
    f = Vector3(f.x, 0, f.z)
    local fl = math.sqrt(f.x * f.x + f.z * f.z)
    f = Vector3(f.x / fl, 0, f.z / fl)
    local side = Vector3(-f.z, 0, f.x)
    local half = math.max(amb.LSideDistance, amb.RSideDistance)
    local front = c + f * amb.FrontBumperDistance
    local gap = 1.0
    local ownLen = Player.Car.CarSim.Size.z
    -- your car: its back 1.0 m in front of the traffic car's nose, same way
    H.CJ.placeCar(front + f * (gap + ownLen / 2), f)
    -- the ped: in the gap, just off the side line, facing the traffic car
    local spot = front + f * (gap / 2) + side * (half + 0.45)
    spot = Vector3(spot.x, c.y, spot.z)
    local look = c - spot
    a.placePed(spot, math.atan(look.x, look.z))
    EC.spot = spot
    T.log("own car put %.1f m ahead of traffic #%d '%s' (nose to tail, gap %.1f m); ped at %s facing it",
          gap, EC.hold.i, EC.hold.model, gap, vs(spot))
    go("settle")
  elseif EC.phase == "settle" then
    if dt > 0.4 and not EC.again then
      -- (again: the ped settles on the ground and the car on its wheels)
      EC.again = true
      local look = EC.hold.amb:GetMatrix():GetRow(3) - EC.spot
      a.placePed(EC.spot, math.atan(look.x, look.z))
    end
    if dt > 1.0 then
      T.log("SHOT ec_before")
      go("shot")
    end
  elseif EC.phase == "shot" then
    if dt > 0.5 then
      local p = a.getPosition()
      local own = Player.Car.Instance:GetMatrix():GetRow(3)
      EC.trafficBody = H.CJ.bodyDist(p, EC.hold.amb)
      T.log("before E: ped %s, traffic body %.2f m, own car centre %.1f m; facing the traffic car", vs(p), EC.trafficBody, flat(p, own))
      T.log("KEYS tap E")
      go("tapped")
    end
  elseif EC.phase == "tapped" then
    if dt > 3.5 then
      local ch = a.lastEnterChoice()
      local tk = ch and ch.target and ch.target.kind or "none"
      local own, trafficC
      for _, c in ipairs(ch and ch.cands or {}) do
        if c.kind == "own" then own = c elseif c.kind == "traffic" and c.index == EC.hold.i then trafficC = c end
      end
      local name = tostring(a.getCarName())
      T.log("SHOT ec_after")
      T.log("E: took '%s' (%s); own body %.2f m score %.2f, traffic #%d body %.2f m score %.2f; on foot %s, car now '%s'",
            tk, ch and ch.target and tostring(ch.target.basename or "") or "", own and own.dist or -1, own and own.score or -1,
            EC.hold.i, trafficC and trafficC.dist or -1, trafficC and trafficC.score or -1, tostring(a.isOnFoot()), name)
      local bad = tk == "own" and trafficC and own and trafficC.dist <= own.dist + 0.15
      if not trafficC then
        T.log("RESULT FAIL the traffic car wasn't a candidate (body %.2f m): set-up failed", EC.trafficBody or -1)
      else
        T.log("RESULT %s E facing a traffic car %.2f m away took '%s' (your own car %.2f m away, behind you); enterOwnBonus %s",
              okf(not bad), trafficC.dist, tk, own and own.dist or -1, tostring(H.modCfg.enterOwnBonus))
      end
      go("end")
    end
  elseif EC.phase == "end" then
    if dt > 1.0 then T.quit() end
  end
end

local function eChoice()
  return {
    gameBegins = function(T)
      EC = { bad = {} }
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T) EC.phase, EC.t = "exit", os.clock() end },
    { from = 91, to = 1e9, each = function(T) if EC.phase then ecTick(T) end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt24_long_label
-------------------------------------------------------------------------------
local LL = nil

local function longLabel()
  local to = os.getenv("MODTOWN_TEST_TO") or ""
  local label = (to ~= "" and to:gsub("_", " ")) or "Ford Mustang Fastback"
  return {
    gameBegins = function(T)
      LL = { hud = {} }
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        api().watchHud(function(text) LL.hud[#LL.hud + 1] = tostring(text); T.log("HUD line 1: '%s'", tostring(text)) end)
        -- the farthest garage: a long way, a route line with a turn
        local here = Player.Car:GetICS():GetPosition()
        local g
        for _, x in ipairs(jobs().garages()) do
          if not g or flat(x.pos, here) > flat(g.pos, here) then g = x end
        end
        LL.g = g
        local j = api().jobs
        j.setGarage(g.pos, g.name, false)
        j.postOrder(nil, { hot = false })
        local o = j.state().order
        if o then o.label = label; o.model = "vp_nope"; o.hot = false end
        T.log("pt24_long_label: order '%s' (%d characters) to the %s garage, %.0f m off", label, #label, tostring(g.name), flat(g.pos, here))
      end },
    { at = 200, run = function(T)
        if not LL.g then T.log("RESULT FAIL set-up failed (no garage)"); return end
        local line = tostring(api().jobs.state().line)
        T.log("SHOT ll_line2")
        local named = line:lower():find(label:lower(), 1, true) ~= nil or line:find(tostring(LL.g.name), 1, true) ~= nil
        T.log("RESULT %s line 2 on the way: '%s' (%d characters) names %s", okf(named), line, #line,
              named and "the car or the garage" or "neither the car nor the garage")
        LL.n0 = #LL.hud
        local _, d = H.CJ.approachLine(LL.g)
        H.CJ.placeCar(LL.g.pos, d)
        T.log("car put at the %s garage (in '%s', not the order's car)", tostring(LL.g.name), tostring(api().getCarName()))
      end },
    { at = 330, run = function(T) T.log("SHOT ll_wrong") end },
    { at = 380, run = function(T)
        T.log("SHOT ll_wrong_b")
        if not LL.n0 then return end
        local said
        for i = LL.n0 + 1, #LL.hud do if LL.hud[i]:find("Wrong car", 1, true) then said = LL.hud[i] end end
        if not said then
          T.log("RESULT FAIL no 'Wrong car' message at the garage")
        else
          T.log("RESULT %s line 1 '%s': %d characters (over 40 wraps onto line 2)", okf(#said <= 40), said, #said)
        end
        T.log("line 2 now '%s'", tostring(api().jobs.state().line))
      end },
    { at = 420, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pt24_e_choice = eChoice()
  scenarios.pt24_long_label = longLabel()
end

return P
