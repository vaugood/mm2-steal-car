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
  -- (play-fixes-4) to=map1 / map2: the default label with the small / big HUD map on
  local mapMode = tonumber(to:match("^map(%d)$") or "")
  if mapMode then to = "" end
  local label = (to ~= "" and to:gsub("_", " ")) or "Ford Mustang Fastback"
  local function lineRoom()
    local ok, n = pcall(function() return require("scripts/ModtownMadness/hudline").lineMax(H.modCfg.jobLineMax or 40) end)
    return ok and tonumber(n) or 40
  end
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
        if mapMode then
          pcall(function() Player.HUD.Map:SetMapMode(mapMode) end)
          T.log("HUD map mode %d", mapMode)
        end
      end },
    { at = 200, run = function(T)
        if not LL.g then T.log("RESULT FAIL set-up failed (no garage)"); return end
        local line = tostring(api().jobs.state().line)
        T.log("SHOT ll_line2")
        local named = line:lower():find(label:lower(), 1, true) ~= nil or line:lower():find(tostring(LL.g.name):lower(), 1, true) ~= nil
        local room = lineRoom()
        T.log("RESULT %s line 2 on the way: '%s' (%d characters, room %d) names %s", okf(named and #line <= room), line, #line, room,
              named and "the car or the garage" or "neither the car nor the garage")
      end },
    -- (the shot is taken after the step: move the car later, or it shows the garage's line)
    { at = 240, run = function(T)
        if not LL.g then return end
        LL.n0 = #LL.hud
        local _, d = H.CJ.approachLine(LL.g)
        H.CJ.placeCar(LL.g.pos, d)
        T.log("car put at the %s garage (in '%s', not the order's car)", tostring(LL.g.name), tostring(api().getCarName()))
      end },
    { at = 370, run = function(T) T.log("SHOT ll_wrong") end },
    { at = 420, run = function(T)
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
    { at = 470, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt24_cop_chase (play-fixes-4)
--   sf play sessions 1 and 3: after a reverse / a bump near cop #0 at 0
--   stars, the game's own police AI chased (lights on) for 3+ minutes,
--   rammed, then sat beside you with its siren on; never stars, never a
--   bust, never gave up; traffic around stayed pulled over for it. The
--   scenario puts your car 25 m ahead of the nearest idle cop (its heading)
--   and reverses towards it with the real DOWN key (1.2 s: the game's
--   WrongWay offence, reversing at 10 mph+ in a cop's view; up to 3 tries),
--   then sits still for 40 s. (In sf the nearest cop is #0 on the
--   waterfront pier, the play-test's spot: there the chase began the frame
--   DOWN went down, the car still standing off the road in its view.) RESULT FAIL when the chase lasts over 12 s,
--   when traffic yielded to that cop at 0 stars, or (set-up) when no chase
--   began or the stars rose. Control:
--   cfg=stockChaseEnd:-1,copSirenYieldStarsOnly:false. Shots cc_before,
--   cc_chase, cc_after (12 s), cc_late (40 s).
-------------------------------------------------------------------------------
local CC = nil

local function ccKeys(want)
  if want == CC.held then return end
  if CC.held then T.log("KEYS up %s", CC.held) end
  if want then T.log("KEYS down %s", want) end
  CC.held = want
end

local function ccPlace()
  local m = CC.cop.Car.Instance:GetMatrix()
  local f = m:GetRow(2) * -1.0
  local fl = math.sqrt(f.x * f.x + f.z * f.z)
  f = Vector3(f.x / fl, 0, f.z / fl)
  local p = m:GetRow(3) + f * 25
  H.CJ.placeCar(p, f)
  T.log("car put 25 m ahead of cop #%d (its heading) at %s, try %d", CC.i, vs(p), CC.tries)
end

-- a shot from above the cop and your car (the free camera)
local function ccShot(name)
  if H.aimFreecam and CC.cop then
    local c = Player.Car.Instance:GetMatrix():GetRow(3)
    local p = CC.cop.Car.Instance:GetMatrix():GetRow(3)
    local mid = Vector3((c.x + p.x) / 2, (c.y + p.y) / 2, (c.z + p.z) / 2)
    local d = Vector3(c.x - p.x, 0, c.z - p.z)
    local l = math.max(0.1, math.sqrt(d.x * d.x + d.z * d.z))
    local side = Vector3(-d.z / l, 0, d.x / l)
    pcall(H.aimFreecam, mid + side * 14 + Vector3(0, 10, 0), mid)
  end
  T.log("SHOT %s", name)
end

local function ccTick(T)
  local a = api()
  local now = os.clock()
  local dt = now - CC.t
  local function go(p) CC.phase, CC.t = p, now end
  CC.maxStars = math.max(CC.maxStars or 0, a.getWanted())
  local cop = CC.cop
  if CC.began and CC.phase ~= "end" then
    local s = now - CC.began
    if cop.InPursuit then CC.lastOn = s elseif not CC.endedAt then CC.endedAt = s; T.log("cop #%d not chasing any more after %.1f s", CC.i, s) end
    -- the cop as a siren traffic yields to (siren.lua's sources), at 0 stars
    if a.getWanted() == 0 then
      for _, src in ipairs(a.siren.sources and a.siren.sources() or {}) do
        if src.cop == CC.i then CC.srcFrames = (CC.srcFrames or 0) + 1 end
      end
    end
    for k, e in pairs(a.siren.yielding()) do
      if e.src == "cop" .. CC.i and not CC.yielders[k] then
        CC.yielders[k] = true
        T.log("traffic #%d yields to cop #%d (%.1f s in, stars %d)", k, CC.i, s, a.getWanted())
      end
    end
    if not CC.shots.chase and s > 3.0 then CC.shots.chase = true; ccShot("cc_chase") end
    if not CC.shots.after and s > 12 then CC.shots.after = true; ccShot("cc_after") end
    if now - (CC.logAt or 0) >= 2 then
      CC.logAt = now
      T.log("CC +%.0fs cop #%d %.1f m off, pursuit %s, state %s, %.1f m/s; your car %.1f m/s; stars %d",
            s, CC.i, flat(cop.Car.Instance:GetMatrix():GetRow(3), Player.Car.Instance:GetMatrix():GetRow(3)),
            tostring(cop.InPursuit), tostring(cop.PoliceState), T.carSpeed(cop.Car), T.carSpeed(), a.getWanted())
    end
  end
  if CC.phase == "pick" then
    local here = Player.Car.Instance:GetMatrix():GetRow(3)
    local best
    for i = 0, AIMAP.NumPolice - 1 do
      local c = AIMAP:Police(i)
      if c and c.Car and not c.InPursuit and not c.IsDamagedOut then
        local d = c.Car.Instance:GetMatrix():GetRow(3):Dist(here)
        if not best or d < best.d then best = { i = i, cop = c, d = d } end
      end
    end
    if not best then T.log("RESULT FAIL no idle cop"); go("end") return end
    CC.i, CC.cop = best.i, best.cop
    T.log("cop #%d %.0f m off picked", best.i, best.d)
    CC.tries = 1
    ccPlace()
    go("settle")
  elseif CC.phase == "settle" then
    if dt > 2.0 then
      if cop.InPursuit then T.log("cop #%d already chasing before the reverse", CC.i) end
      if CC.tries == 1 then T.log("SHOT cc_before") end
      ccKeys("DOWN")
      go("reverse")
    end
  elseif CC.phase == "reverse" then
    if cop.InPursuit and not CC.began then
      CC.began = now
      T.log("the game's own chase began: cop #%d, your car %.1f m/s backwards, stars %d", CC.i, T.carSpeed(), a.getWanted())
    end
    if dt > 1.2 or CC.began then ccKeys("UP"); go("brake") end
  elseif CC.phase == "brake" then
    if cop.InPursuit and not CC.began then CC.began = now; T.log("the game's own chase began (braking): cop #%d", CC.i) end
    if dt > 0.5 then
      ccKeys(nil)
      if CC.began then go("watch")
      elseif CC.tries < 3 then CC.tries = CC.tries + 1; ccPlace(); go("settle")
      else T.log("RESULT FAIL set-up: no chase began after 3 reverses"); go("end") end
    end
  elseif CC.phase == "watch" then
    if now - CC.began > 40 then
      ccShot("cc_late")
      local ny = 0
      for _ in pairs(CC.yielders) do ny = ny + 1 end
      local mc = H.modCfg
      if CC.maxStars > 0 then
        T.log("RESULT FAIL set-up: the stars rose to %d (a crime counted)", CC.maxStars)
      end
      local len = CC.endedAt or (now - CC.began)
      T.log("RESULT %s the game's own chase at 0 stars: cop #%d chased %.1f s%s (stockChaseEnd %s); stars max %d",
            okf(CC.endedAt ~= nil and CC.endedAt <= 12), CC.i, len, CC.endedAt and "" or " and still chases",
            tostring(mc.stockChaseEnd), CC.maxStars)
      T.log("RESULT %s traffic yielding to cop #%d at 0 stars: %d car(s), the cop a siren traffic yields to in %d frames (copSirenYieldStarsOnly %s)",
            okf(ny == 0 and (CC.srcFrames or 0) == 0), CC.i, ny, CC.srcFrames or 0, tostring(mc.copSirenYieldStarsOnly))
      go("end")
    end
  elseif CC.phase == "end" then
    ccKeys(nil)
    if dt > 1.0 then T.quit() end
  end
end

local function copChase()
  return {
    gameBegins = function(T)
      CC = { yielders = {}, shots = {} }
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 60, run = function(T) CC.phase, CC.t = "pick", os.clock() end },
    { from = 61, to = 1e9, each = function(T) if CC.phase then ccTick(T) end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt24_route_flip (play-fixes-4)
--   sf play session 1: after reversing round, line 2 said "Right now" while
--   the way onto the road was 77 degrees to the left, for ~2 s
--   ("held 'right@road' over 'left@road'", jobRouteHold). The scenario
--   orders a car to the farthest garage, turns the car 70 degrees off its
--   road one way (3 s, a "Left/Right now" onto the road), then 70 degrees
--   the other way on the spot. RESULT FAIL when 0.75 s later line 2 still
--   gives the first side. Control: cfg=jobRouteHoldFlip:false. Shots
--   rf_first, rf_flip.
-------------------------------------------------------------------------------
local RF = nil

local function rot(d, deg)
  local a = math.rad(deg)
  local c, s = math.cos(a), math.sin(a)
  -- + to the right (the right of f is (-f.z, f.x))
  local r = Vector3(-d.z, 0, d.x)
  return Vector3(d.x * c + r.x * s, 0, d.z * c + r.z * s)
end
local function sideOf(w)
  if not w then return "none" end
  local l = w:lower()
  if l:find("left") then return "left" elseif l:find("right") then return "right" end
  return l
end
local function shownWord()
  local st = api().jobs.route.state()
  return st and st.shown and st.shown.word or nil
end

local function routeFlip()
  return {
    gameBegins = function(T)
      RF = {}
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local here = Player.Car:GetICS():GetPosition()
        local g
        for _, x in ipairs(jobs().garages()) do
          if not g or flat(x.pos, here) > flat(g.pos, here) then g = x end
        end
        local j = api().jobs
        j.setGarage(g.pos, g.name, false)
        j.postOrder(nil, { hot = false })
        RF.g = g
        T.log("pt24_route_flip: an order to the %s garage, %.0f m off", tostring(g.name), flat(g.pos, here))
      end },
    { at = 150, run = function(T)
        local m = Player.Car:GetICS():GetMatrix()
        local f = m:GetRow(2) * -1.0
        local fl = math.sqrt(f.x * f.x + f.z * f.z)
        RF.way = Vector3(f.x / fl, 0, f.z / fl)
        RF.pos = m:GetRow(3)
        local st = api().jobs.route.state()
        local g = st and st.shown
        T.log("line 2 '%s' (word %s, back %s)", tostring(api().jobs.state().line), tostring(g and g.word), tostring(g and g.back))
        if g and g.back then RF.way = RF.way * -1.0; T.log("the way is behind: the car is turned round first") end
        H.CJ.placeCar(RF.pos, RF.way)
        -- spots along the road: the first where the word is "onto your road"
        -- (sig "...@road"; near a junction it's that junction's instead)
        RF.offsets, RF.try = { 0, -20, 20, -40, 40, -60 }, 0
        RF.phase, RF.t = "next", os.clock()
      end },
    { from = 151, to = 1e9, each = function(T, f)
        if not RF.phase then return end
        local now = os.clock()
        local dt = now - RF.t
        local rt = api().jobs.route
        local function sig() local st = rt.state(); return st and st.shownSig or "nil" end
        local function line() return tostring(api().jobs.state().line) end
        if RF.phase == "next" then
          RF.try = RF.try + 1
          local o = RF.offsets[RF.try]
          if not o then T.log("RESULT FAIL set-up: no spot with a word onto the road (last %s)", sig()); RF.phase = "end"; return end
          RF.at = RF.pos + RF.way * o
          H.CJ.placeCar(RF.at, rot(RF.way, 70))
          T.log("try %d: car %d m along the road, turned 70 degrees right of its way", RF.try, o)
          RF.phase, RF.t = "first", now
        elseif RF.phase == "first" then
          if dt > 3.0 then
            local s = sig()
            T.log("try %d: shown %s, line '%s'", RF.try, s, line())
            if s:find("@road$") and (s:find("^left") or s:find("^right")) then
              RF.w1, RF.sig1, RF.line1 = shownWord(), s, line()
              T.log("SHOT rf_first")
              H.CJ.placeCar(RF.at, rot(RF.way, -70))
              RF.flipAt = now
              T.log("car turned 70 degrees left of the road's way (on the spot)")
              RF.phase, RF.t = "flip", now
            else
              RF.phase, RF.t = "next", now
            end
          end
        elseif RF.phase == "flip" then
          if f % 9 == 0 then
            local pk = rt.peek and rt.peek(RF.g.pos) or nil
            T.log("RF +%.2fs shown %s, answer now %s, line '%s'", dt, sig(), tostring(pk and pk.sig), line())
          end
          if dt >= 0.75 and not RF.judged then
            RF.judged = true
            local w2, l2 = shownWord(), line()
            T.log("SHOT rf_flip")
            local s1, s2 = sideOf(RF.w1), sideOf(w2)
            T.log("RESULT %s line 2 %.2f s after turning to the other side: '%s' (%s, %s; was %s, '%s'); jobRouteHoldFlip %s",
                  okf(s2 ~= s1 and (s2 == "left" or s2 == "right")), dt, l2, s2, sig(), s1, RF.line1,
                  tostring(H.modCfg.jobRouteHoldFlip))
          end
          if dt > 3.0 then
            T.log("3 s after the flip: line 2 '%s' (%s)", line(), sig())
            RF.phase, RF.t = "end", now
          end
        elseif RF.phase == "end" then
          if dt > 0.5 then T.quit() end
        end
      end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pt24_e_choice = eChoice()
  scenarios.pt24_long_label = longLabel()
  scenarios.pt24_cop_chase = copChase()
  scenarios.pt24_route_flip = routeFlip()
end

return P
