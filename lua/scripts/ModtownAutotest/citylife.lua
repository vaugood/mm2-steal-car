-------------------------------------------------------------------------------
-- gta-city scenarios (citylife.lua): traffic and people round you on foot.
--
--   city_walk [to=<flag>[_<flag>...]] [cfg=footCity:false]
--       Real E out of the car on the open road, then real UP + SPACE along
--       the pavements (the test turns the ped to the next point; it can't
--       be hurt) away from the car, to 420 m. CITY lines every 2 s; a
--       census over 12 s each, standing still, 0, 200 and 400 m from the
--       car: moving cars (> 1 m/s) and people in the world within 120 m,
--       averaged. RESULT FAIL unless the ones at 200 and 400 m have
--       MIN_CARS moving cars and MIN_PEDS people (controls that must
--       FAIL: cfg=footCity:false; cfg=footCityRelease:false for the people).
--       Every frame: traffic and people that appear or vanish within 150 m
--       of you (POP lines: distance, in the camera's view or not, a clear
--       line to it or not); RESULT FAIL if one did in clear view within
--       POP_NEAR m, or more than POP_SEEN did at any distance (control that
--       must FAIL: city=london cfg=footCityAhead:false). Flags:
--         long    5 minutes and more of walking, no census (crash hunt)
--         fp      in first person (real C)
--         map     the small map on (real TAB as play.ps1's `map`)
--         back    at 400 m the ped is put back beside its car: real E in,
--                 drive off: the traffic must be round the car again
--         steal   at 400 m a real carjack (E), then drive off: the same
--         cops<n> n stars all the way (never busted)
--         bridge  (sf, with long) from the Golden Gate Bridge
--         stand   at 200 m, 60 s more standing still, then counted
--   city_inout [to=<n>]
--       n (default 24) times out and in with real E, walking a few steps
--       between; checks each time that traffic near you didn't vanish.
--   city_respawn [to=busted|wasted]
--       150 m from the car (ped put there), then the real respawn, twice:
--       traffic round the ped at the respawn spot.
--   city_restart [to=quit]
--       on foot 200 m off: the game's own reset; on foot again; census.
--       quit: the level is left on foot instead and started again.
--   city_nan [to=heading|none]
--       how this Lua compares "not a number"; then, walking, your position
--       (heading: the way you face) becomes one: you must be walking on
--       from where you were a moment later, not looking at a blank screen.
--       none: nothing is done to you. Control that must FAIL:
--       cfg=footLostBack:false
--   city_rooms
--       probe: which rooms of the city have roads listed round them.
--   city_pedrooms
--       probe: the roads each road's room deals people onto.
-------------------------------------------------------------------------------
local P = {}
local T, H
local S

local MIN_CARS, MIN_PEDS, POP_NEAR, POP_SEEN = 1, 4, 40, 5
local FLAG = "modtown_city_quit.flag"

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function carAt() return Player.Car:GetICS():GetPosition() end
local function here() return api().isOnFoot() and api().getPosition() or carAt() end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local function calm()
  local c = H.modCfg
  c.carJobFirstDelay = 1e9
  c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
  c.missions = false
end

-------------------------------------------------------------------------------
-- counting
-------------------------------------------------------------------------------
local function census(pos, radius)
  local n = { cars = 0, moving = 0, peds = 0, pool = 0, world = 0, pedPool = 0, far = 0 }
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local a = AIMAP:Vehicle(i)
    if a and a.Instance.Flags ~= 0 then
      if a.Instance.CurrentRoom == 0 then n.pool = n.pool + 1
      else
        n.world = n.world + 1
        local d = flat(a:GetMatrix():GetRow(3), pos)
        if d < radius then
          n.cars = n.cars + 1
          if a.Speed > 1 then n.moving = n.moving + 1 end
        elseif d > 500 then n.far = n.far + 1 end
      end
    end
  end
  for i = 0, AIMAP.NumPedestrians - 1 do
    local p = AIMAP:Pedestrian(i)
    if p.ListState == 1 then
      if flat(p.Position, pos) < radius then n.peds = n.peds + 1 end
    else n.pedPool = n.pedPool + 1 end
  end
  return n
end

local function logCity(what)
  local p = here()
  local n = census(p, 120)
  local st = api().cityLife().state()
  T.log("CITY %s: %.0f m from the car, %d cars within 120 m (%d moving), %d people; in the world %d cars (%d over 500 m off), waiting %d cars %d people; rooms: you %s car %s, people %s and %s",
        what, flat(p, carAt()), n.cars, n.moving, n.peds, n.world, n.far, n.pool, n.pedPool, tostring(st and st.ped), tostring(st and st.car), tostring(st and st.near), tostring(st and st.ahead))
  return n
end

-------------------------------------------------------------------------------
-- things appearing and vanishing
-------------------------------------------------------------------------------
-- in front of the on-foot camera (it looks from orbit().cam at orbit().target)
local function inView(q)
  local o = api().orbit()
  if not o or not o.cam or not o.target then return nil end
  local fx, fz = o.target.x - o.cam.x, o.target.z - o.cam.z
  local dx, dz = q.x - o.cam.x, q.z - o.cam.z
  local lf, ld = math.sqrt(fx * fx + fz * fz), math.sqrt(dx * dx + dz * dz)
  if lf < 0.01 or ld < 0.01 then return nil end
  return (fx * dx + fz * dz) / (lf * ld) > 0.75, o.cam
end

local function pop(kind, i, what, q, pos)
  local d = flat(q, pos)
  if d > 150 or (kind == "car" and d < (S.ignoreCar or 0)) then return end
  local seen, cam = inView(q)
  local clear = seen and api().copsight.lineClear(cam, v(q.x, q.y + 1.0, q.z)) or false
  local W = S.pops
  W.n = W.n + 1
  if clear then
    W.seen = W.seen + 1
    if d < W.near then W.near, W.what = d, string.format("%s #%d %s", kind, i, what) end
  end
  if clear or d < POP_NEAR then
    T.log("POP %s #%d %s %.0f m from you%s", kind, i, what, d, clear and ", in clear view" or seen and ", hidden" or ", behind you")
  end
end

local function watch()
  local pos = here()
  -- (the test put you there: the next look at the city is half a second off)
  if S.lastPos and flat(S.lastPos, pos) > 8 then S.quiet = os.clock() + 1 end
  local jumped = S.quiet ~= nil and os.clock() < S.quiet
  S.lastPos = v(pos.x, pos.y, pos.z)
  local W = S.pops
  -- (this Lua's < is true for a number that isn't one: compare the text)
  local function odd(kind, i, q, more)
    if S.odd[kind .. i] or not tostring(q.x):find("n", 1, true) then return end
    S.odd[kind .. i] = true
    S.odds[kind] = (S.odds[kind] or 0) + 1
    if S.odds[kind] <= 5 then T.log("ODD %s #%d: position %s %s %s; %s", kind, i, tostring(q.x), tostring(q.y), tostring(q.z), more()) end
  end
  if (api().footLost() or 0) > (S.lost or 0) then
    S.lost = api().footLost()
    T.log("LOST: the mod put you back %d times; last good %.1f %.1f %.1f", S.lost, pos.x, pos.y, pos.z)
  end
  if S.lookOdd ~= os.time() then
    S.lookOdd = os.time()
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local a = AIMAP:Vehicle(i)
      if a and a.Instance.Flags ~= 0 then
        odd(a.Instance.CurrentRoom ~= 0 and "car" or "waiting car", i, a:GetMatrix():GetRow(3), function()
          return string.format("room %d, %s m/s", a.Instance.CurrentRoom, tostring(a.Speed)) end)
      end
    end
    for i = 0, AIMAP.NumPedestrians - 1 do
      local p = AIMAP:Pedestrian(i)
      odd(p.ListState == 1 and "ped" or "waiting ped", i, p.Position, function()
        return string.format("list %d, state %d, heading %s", p.ListState, p.State, tostring(p.Heading)) end)
    end
    odd("you", 0, pos, function() return "on foot " .. tostring(api().isOnFoot()) end)
  end
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local a = AIMAP:Vehicle(i)
    if a then
      local live = a.Instance.Flags ~= 0 and a.Instance.CurrentRoom ~= 0
      local e = W.cars[i]
      if live then
        local q = a:GetMatrix():GetRow(3)
        if not e then W.cars[i] = { x = q.x, y = q.y, z = q.z }; if W.on and not jumped then pop("car", i, "appeared", q, pos) end
        else
          if flat(e, q) > 15 and W.on and not jumped then pop("car", i, "vanished", e, pos); pop("car", i, "appeared", q, pos) end
          e.x, e.y, e.z = q.x, q.y, q.z
        end
      elseif e then
        W.cars[i] = nil
        if W.on and not jumped then pop("car", i, "vanished", e, pos) end
      end
    end
  end
  for i = 0, AIMAP.NumPedestrians - 1 do
    local p = AIMAP:Pedestrian(i)
    local live = p.ListState == 1
    local e = W.peds[i]
    if live then
      local q = p.Position
      if not e then W.peds[i] = { x = q.x, y = q.y, z = q.z }; if W.on and not jumped then pop("ped", i, "appeared", q, pos) end
      else
        if flat(e, q) > 8 and W.on and not jumped then pop("ped", i, "vanished", e, pos); pop("ped", i, "appeared", q, pos) end
        e.x, e.y, e.z = q.x, q.y, q.z
      end
    elseif e then
      W.peds[i] = nil
      if W.on and not jumped then pop("ped", i, "vanished", e, pos) end
    end
  end
  W.on = true
end

-------------------------------------------------------------------------------
-- walking the pavements with real keys
-------------------------------------------------------------------------------
local roads = require("scripts/ModtownMadness/roads")

-- one pavement of road e, from its end nearer `from`: points
local verdict

local function pavement(e, from, toNode)
  local path = AIMAP:Path(e.id)
  local best
  for side = 0, 1 do
    if path:GetLaneCount(side) > 0 and path:GetSidewalkCount(side) > 0 then
      local pts = {}
      for s = 0, path.NumVerts - 1 do local q = path:GetSidewalkVertex(s, 0, side); pts[#pts + 1] = v(q.x, q.y, q.z) end
      if #pts >= 2 and (pts[1].x ~= 0 or pts[1].z ~= 0) then
        if flat(pts[1], toNode) < flat(pts[#pts], toNode) then
          local r = {}
          for k = #pts, 1, -1 do r[#r + 1] = pts[k] end
          pts = r
        end
        local d = flat(pts[1], from)
        if not best or d < best.d then best = { d = d, pts = pts } end
      end
    end
  end
  return best and best.pts
end

local function walkOn(w)
  -- the road on from the node: one with a pavement, not walked yet, leading away from the car
  local best, bestScore
  for _, o in ipairs(w.node.out) do
    local pts = pavement(o.e, w.from, o.to.c)
    if pts and math.abs(pts[#pts].y - pts[1].y) < 40 then
      local score = flat(o.to.c, w.away) - 200 * (w.used[o.e.id] or 0) - flat(pts[1], w.from)
      if not best or score > bestScore then best, bestScore = { o = o, pts = pts }, score end
    end
  end
  if not best then return false end
  w.used[best.o.e.id] = (w.used[best.o.e.id] or 0) + 1
  w.node, w.pts, w.k = best.o.to, best.pts, 1
  w.from = best.pts[#best.pts]
  return true
end

local function walkStart()
  roads.reset()
  local g = roads.graph()
  local pos = here()
  local best
  for _, e in ipairs(g.edges) do
    for k = 1, #e.pts do
      local d = flat(e.pts[k], pos)
      if (not best or d < best.d) and AIMAP:Path(e.id):GetSidewalkCount(0) + AIMAP:Path(e.id):GetSidewalkCount(1) > 0 then best = { d = d, e = e } end
    end
  end
  local e = best.e
  local node = flat(e.a.c, carAt()) > flat(e.b.c, carAt()) and e.a or e.b
  local w = { away = carAt(), used = { [e.id] = 1 }, node = node, from = pos, stuck = 0, hops = 0, metres = 0 }
  w.pts = pavement(e, pos, node.c)
  if w.pts then
    w.from = w.pts[#w.pts]
    -- from the point ahead of us
    local bk, bd = 1, 1e9
    for k, q in ipairs(w.pts) do if flat(q, pos) < bd then bk, bd = k, flat(q, pos) end end
    w.k = math.min(bk + 1, #w.pts)
  else walkOn(w) end
  return w
end

local function hold(want)
  if want == S.held then return end
  S.held = want
  if want then T.log("KEYS down UP"); T.log("KEYS down SPACE") else T.log("KEYS up SPACE"); T.log("KEYS up UP") end
end

local function walkTick(w, now)
  local pos = here()
  local q = w.pts[w.k]
  if pos.x ~= pos.x or q.x ~= q.x then
    if not w.nan then
      w.nan = true
      local l = w.last or {}
      verdict(false, "not a number: you %.2f %.2f %.2f, the next point %.2f %.2f %.2f (%d of %d); the frame before you %.2f %.2f %.2f, turned to %.3f", pos.x, pos.y, pos.z, q.x, q.y, q.z, w.k, #w.pts, l.x or 0, l.y or 0, l.z or 0, l.h or 0)
    end
    w.done = true
    return
  end
  if flat(q, pos) < 2.0 then
    w.k = w.k + 1
    if w.k > #w.pts and not walkOn(w) then w.done = true return end
    q = w.pts[w.k]
  end
  hold(true)
  api().setHealth(100)
  local h = math.atan(q.x - pos.x, q.z - pos.z)
  if w.dodge and now < w.dodge then h = h + w.side else w.dodge = nil end
  if not api().isDown() then api().setHeading(h) end
  w.last = w.last or {}
  w.last.x, w.last.y, w.last.z, w.last.h = pos.x, pos.y, pos.z, h
  -- stuck: step round it, then hop over it (counted)
  if not w.checkAt then w.checkAt, w.checkPos = now + 1.0, pos end
  if now > w.checkAt then
    local m = flat(pos, w.checkPos)
    if m < 60 then w.metres = w.metres + m end
    if m < 1.0 and not api().isDown() then
      w.stuck = w.stuck + 1
      if w.stuck % 5 == 0 then
        w.hops = w.hops + 1
        T.log("walk: stuck at (%.1f, %.1f, %.1f), put at the next point", pos.x, pos.y, pos.z)
        api().placePed(v(q.x, q.y + 0.1, q.z), h)
        w.k = math.min(w.k + 1, #w.pts)
      else w.dodge, w.side = now + 0.8, (w.stuck % 2 == 0 and 1.3 or -1.3) end
    end
    w.checkAt, w.checkPos = now + 1.0, v(pos.x, pos.y, pos.z)
  end
end

local function has(flag) return S.flags:find("_" .. flag, 1, true) ~= nil end
local function go(phase, now) S.phase, S.t = phase, now end

local function begin(extra)
  S = { flags = "_" .. to(), phase = "out", t = os.clock(), pops = { cars = {}, peds = {}, n = 0, seen = 0, near = 1e9 }, marks = {}, odd = {}, odds = {}, bad = 0, nextLog = 0, shots = 0 }
  for k, x in pairs(extra or {}) do S[k] = x end
end

function verdict(ok, fmt, ...)
  if not ok then S.bad = S.bad + 1 end
  T.log("RESULT %s " .. fmt, ok and "ok" or "FAIL", ...)
end

local function popResult()
  local W = S.pops
  verdict(W.near >= POP_NEAR and W.seen <= POP_SEEN, "popping: %d things appeared or vanished within 150 m, %d in clear view, the nearest of those %s", W.n, W.seen,
          W.near < 1e9 and string.format("%.0f m (%s)", W.near, W.what) or "-")
end

local function costResult()
  local st = api().cityLife().state()
  if st then
    local s = st.stats
    T.log("RESULT not a number: cars %d, waiting cars %d, people %d, waiting people %d, you %d, put back %d times", S.odds.car or 0, S.odds["waiting car"] or 0, S.odds.ped or 0, S.odds["waiting ped"] or 0, S.odds.you or 0, api().footLost())
    T.log("RESULT cost: citylife.lua %.4f ms a frame, worst %.2f ms, %d frames; %d looks, %d room changes, %d roads ahead, %d hand-backs, car's room changed %d times, no room %d times",
          s.ms / math.max(1, s.frames), s.msMax, s.frames, s.looks, s.moves, s.aheads, s.handBacks, s.carMoves, s.noRoom)
  end
  if S.fr then T.log("RESULT frames: %.1f fps on foot over %.0f s, worst frame %.0f ms", S.fr.n / S.fr.t, S.fr.t, S.fr.worst * 1000) end
end

-- averages of `secs` s: S.sum -> n
local function countFor(now, secs)
  if not S.sum then S.sum = { n = 0, moving = 0, cars = 0, peds = 0, next = 0, at = now } end
  local c = S.sum
  if now >= c.next then
    c.next = now + 0.25
    local n = census(here(), 120)
    c.n, c.moving, c.cars, c.peds = c.n + 1, c.moving + n.moving, c.cars + n.cars, c.peds + n.peds
  end
  if now - c.at < secs then return nil end
  S.sum = nil
  return { moving = c.moving / c.n, cars = c.cars / c.n, peds = c.peds / c.n }
end

-------------------------------------------------------------------------------
-- city_walk
-------------------------------------------------------------------------------
local function nearestJackable()
  local pos, best = here()
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local a = AIMAP:Vehicle(i)
    if a and a.Instance.Flags ~= 0 and a.Instance.CurrentRoom ~= 0 then
      local d = flat(a:GetMatrix():GetRow(3), pos)
      if d < 120 and d > 4 and (not best or d < best.d) then best = { a = a, i = i, d = d } end
    end
  end
  return best
end

local function walkScenarioTick()
  local now = os.clock()
  local dt = now - S.t
  if S.last and S.walk and S.phase ~= "end" then
    S.fr = S.fr or { n = 0, t = 0, worst = 0 }
    S.fr.n, S.fr.t, S.fr.worst = S.fr.n + 1, S.fr.t + now - S.last, math.max(S.fr.worst, now - S.last)
  end
  S.last = now
  watch()
  if now > S.nextLog then S.nextLog = now + 2; logCity(S.phase) end
  if S.stars and api().getWanted() < S.stars and S.phase ~= "out" then api().raiseWanted("test") end
  if S.phase == "out" then
    if dt > 1 and not S.tapped then S.tapped = true; T.log("KEYS tap E") end
    if dt > 4 then
      if not api().isOnFoot() then T.log("RESULT FAIL set-up: E didn't get you out"); go("end", now) return end
      if has("fp") then T.log("KEYS tap C") end
      if has("map") then Player.HUD.Map:SetMapMode(1) end
      S.stars = tonumber(S.flags:match("_cops(%d)"))
      if S.stars then H.modCfg.bustTime, H.modCfg.footBustTime = 999, 999 end
      if has("bridge") then
        -- (sf: the Golden Gate Bridge's pavement, a kilometre from the car)
        local path = AIMAP:Path(({ AIMAP:MapComponentType(569) })[2])
        local n = path.NumVerts
        local a, b = path:GetSidewalkVertex(0, 0, 0), path:GetSidewalkVertex(n - 1, 0, 0)
        -- (the end nearer the car: the walk goes over it)
        if flat(a, carAt()) < flat(b, carAt()) then b = path:GetSidewalkVertex(1, 0, 0)
        else a = path:GetSidewalkVertex(n - 2, 0, 0) end
        api().placePed((a + b) * 0.5 + v(0, 0.1, 0), 0)
      end
      S.walk = walkStart()
      S.pops.on = false
      go(has("long") and "walk" or "count", now)
      S.mark = 0
      S.t0 = now
    end
  elseif S.phase == "count" then
    hold(false)
    if dt < (has("stand") and S.mark == 200 and 60 or 3) then return end
    local n = countFor(now, 12)
    if not n then return end
    S.marks[S.mark] = n
    T.log("SHOT cw_%d", S.mark)
    local d = flat(here(), carAt())
    if S.mark == 0 then T.log("RESULT at the car: %.1f moving cars, %.1f cars, %.1f people within 120 m", n.moving, n.cars, n.peds)
    else
      verdict(n.moving >= MIN_CARS and n.peds >= MIN_PEDS, "%.0f m from the car: %.1f moving cars, %.1f cars, %.1f people within 120 m (wanted %d, %d)", d, n.moving, n.cars, n.peds, MIN_CARS, MIN_PEDS)
    end
    S.mark = S.mark + 200
    if S.mark > 400 then
      hold(false)
      popResult(); costResult()
      go(has("back") and "back" or has("steal") and "steal" or "end", now)
    else go("walk", now) end
  elseif S.phase == "walk" then
    walkTick(S.walk, now)
    local d = flat(here(), carAt())
    if now - (S.shotAt or 0) > (has("long") and 30 or 12) then S.shotAt = now; S.shots = S.shots + 1; T.log("SHOT cw_walk%d", S.shots) end
    if has("long") then
      if now - S.t0 > (has("bridge") and 120 or 330) or S.walk.done then
        hold(false)
        verdict(not S.walk.done, "walked %.0f m in %.0f s, %.0f m from the car now (stuck %d times, put on %d times)", S.walk.metres, now - S.t0, d, S.walk.stuck, S.walk.hops)
        popResult(); costResult()
        go("end", now)
      end
    elseif d > S.mark then go("count", now)
    elseif dt > 150 or S.walk.done then T.log("RESULT FAIL set-up: only %.0f m from the car after %.0f s", d, dt); go("end", now) end
  elseif S.phase == "back" then
    if not S.placed then
      S.placed = true
      local m = Player.Car.Instance:GetMatrix()
      local p = m:GetRow(3) - m:GetRow(0) * 2.2
      api().placePed(v(p.x, p.y, p.z), 0)
    end
    if dt > 1.5 and not S.e2 then S.e2 = true; T.log("KEYS tap E") end
    if dt > 5 then go("drive", now) end
  elseif S.phase == "steal" then
    if not S.jack then
      S.jack = nearestJackable()
      if not S.jack then if dt > 20 then T.log("RESULT FAIL no car to steal within 120 m"); go("end", now) end return end
      S.jackT = now
      T.log("steal: traffic #%d, %.0f m off", S.jack.i, S.jack.d)
    end
    pcall(function() S.jack.a:SetSpeedCap(0) end)
    local m = S.jack.a:GetMatrix()
    if now - S.jackT > 2.5 and not S.placed then
      S.placed = true
      local p = m:GetRow(3) - m:GetRow(0) * (S.jack.a.LSideDistance + 0.8)
      local x = m:GetRow(0)
      api().placePed(v(p.x, p.y, p.z), math.atan(x.x, x.z))
    end
    if now - S.jackT > 3.2 and not S.e2 then S.e2 = true; T.log("KEYS tap E") end
    if S.e2 and not api().isOnFoot() then T.log("SHOT cw_stolen"); go("drive", now)
    elseif now - S.jackT > 12 then T.log("RESULT FAIL set-up: the carjack didn't work"); go("end", now) end
  elseif S.phase == "drive" then
    if not S.driving then
      S.driving = true
      if api().isOnFoot() then T.log("RESULT FAIL set-up: E didn't get you in"); go("end", now) return end
      T.log("KEYS down UP")
    end
    if dt > 8 and not S.stopped then S.stopped = true; T.log("KEYS release"); T.log("KEYS down DOWN") end
    if dt > 10 and not S.stopped2 then S.stopped2 = true; T.log("KEYS release") end
    if dt > 11 then
      local n = countFor(now, 10)
      if not n then return end
      T.log("SHOT cw_drive")
      local st = api().cityLife().state()
      verdict(n.moving >= MIN_CARS and n.peds >= MIN_PEDS, "in the car again: %.1f moving cars, %.1f cars, %.1f people within 120 m", n.moving, n.cars, n.peds)
      verdict(st == nil or (st.ped == nil and not st.released), "handed back to the car (you %s, released %s)", tostring(st and st.ped), tostring(st and st.released))
      go("end", now)
    end
  elseif S.phase == "end" then
    if not S.ended then S.ended = true; hold(false); T.log("KEYS release") end
    if dt > 1.5 then T.quit() end
  end
end

-------------------------------------------------------------------------------
-- city_inout
-------------------------------------------------------------------------------
local function inoutTick()
  local now = os.clock()
  local dt = now - S.t
  watch()
  api().setHealth(100)
  if S.phase == "out" then
    if not S.sent then S.sent = true; S.before = census(here(), 80); T.log("KEYS tap E") end
    if api().isOnFoot() and not api().entryCam().busy() then
      go("foot", now); S.sent = false; S.outs = (S.outs or 0) + 1
      T.log("KEYS tap UP")
    elseif dt > 6 then T.log("RESULT FAIL round %d: E didn't get you out", S.round); S.bad = S.bad + 1; go("sum", now) end
  elseif S.phase == "foot" then
    if dt > 1.2 then go("in", now) end
  elseif S.phase == "in" then
    if not S.sent then S.sent = true; T.log("KEYS tap E") end
    if not api().isOnFoot() then
      S.sent = false
      S.round = S.round + 1
      go(S.round > S.rounds and "sum" or "sit", now)
    elseif dt > 6 then
      -- (walked out of reach: beside the car again)
      if (S.retry or 0) > 6 then T.log("RESULT FAIL round %d: E didn't get you in", S.round); S.bad = S.bad + 1; go("sum", now) return end
      S.retry = (S.retry or 0) + 1
      local m = Player.Car.Instance:GetMatrix()
      local p = m:GetRow(3) - m:GetRow(0) * 2.2
      api().placePed(v(p.x, p.y, p.z), 0); S.sent = false; go("in", now)
    end
  elseif S.phase == "sit" then
    if dt > 1.0 then
      local n = census(here(), 80)
      T.log("INOUT round %d: cars within 80 m %d -> %d, people %d -> %d", S.round, S.before.cars, n.cars, S.before.peds, n.peds)
      S.phase, S.t = "out", now
    end
  elseif S.phase == "sum" then
    if dt < 2 then return end
    if not S.done then
      S.done = true
      logCity("end")
      local st = api().cityLife().state()
      verdict(S.round > S.rounds, "%d times out and in with real E", S.round - 1)
      verdict(H.modCfg.footCity == false or st.stats.handBacks >= S.rounds, "%d hand-backs", st.stats.handBacks)
      popResult(); costResult()
      T.log("SHOT ci_end")
    end
    if dt > 4 then T.quit() end
  end
end

-------------------------------------------------------------------------------
-- city_respawn, city_restart
-------------------------------------------------------------------------------
-- the ped put on a pavement about d m from the car
local function putAway(d)
  local g = roads.graph()
  local best
  for _, e in ipairs(g.edges) do
    local pts = pavement(e, e.pts[1], e.b.c)
    if pts then
      for k = 1, #pts - 1 do
        local q = (pts[k] + pts[k + 1]) * 0.5
        local off = math.abs(flat(q, carAt()) - d)
        if (not best or off < best.off) and api().onTopSurface(q) then best = { off = off, q = q } end
      end
    end
  end
  api().placePed(v(best.q.x, best.q.y + 0.1, best.q.z), 0)
  T.log("put %.0f m from the car", flat(best.q, carAt()))
end

local function respawnTick()
  local now = os.clock()
  local dt = now - S.t
  if now > S.nextLog then S.nextLog = now + 2; logCity(S.phase) end
  if S.phase == "out" then
    if dt > 1 and not S.tapped then S.tapped = true; T.log("KEYS tap E") end
    if dt > 4 then roads.reset(); putAway(200); go("away", now) end
  elseif S.phase == "away" then
    local n = dt > 6 and countFor(now, 6)
    if n then
      verdict(n.moving >= MIN_CARS and n.peds >= MIN_PEDS, "200 m from the car: %.1f moving cars, %.1f people", n.moving, n.peds)
      S.round = (S.round or 0) + 1
      local kind = to() ~= "" and to() or (S.round == 1 and "busted" or "wasted")
      api().forceRespawn(kind); go("spawn", now)
    end
  elseif S.phase == "spawn" then
    local n = dt > 12 and countFor(now, 8)
    if n then
      T.log("SHOT cr_%d", S.round)
      verdict(n.moving >= MIN_CARS and n.peds >= MIN_PEDS, "after respawn %d (%s): %.1f moving cars, %.1f cars, %.1f people", S.round, tostring(api().lastRespawn()):sub(1, 40), n.moving, n.cars, n.peds)
      if S.round >= 2 then S.tapped = false; T.log("KEYS tap E"); go("in", now)
      else putAway(200); go("away", now) end
    end
  elseif S.phase == "in" then
    -- (your car waits at the kerb; a few steps off: put beside it)
    if api().isOnFoot() and not S.put then
      if dt > 2 then
        S.put = true
        local m = Player.Car.Instance:GetMatrix()
        local p = m:GetRow(3) - m:GetRow(0) * 2.2
        api().placePed(v(p.x, p.y, p.z), 0)
      end
      return
    end
    if S.put and not S.e2 and dt > 3 then S.e2 = true; T.log("KEYS tap E") end
    if dt < 8 then return end
    local n = countFor(now, 6)
    if n then
      local st = api().cityLife().state()
      verdict(not api().isOnFoot() and st.ped == nil and not st.released and n.moving >= MIN_CARS, "in the car after it: on foot %s, %.1f moving cars, %.1f people", tostring(api().isOnFoot()), n.moving, n.peds)
      costResult()
      go("end", now)
    end
  elseif S.phase == "end" and dt > 1 then T.quit() end
end

local function restartTick()
  local now = os.clock()
  local dt = now - S.t
  if now > S.nextLog then S.nextLog = now + 2; logCity(S.phase) end
  if S.phase == "out" then
    if dt > 1 and not S.tapped then S.tapped = true; T.log("KEYS tap E") end
    if dt > 4 then roads.reset(); putAway(250); go("away", now) end
  elseif S.phase == "away" and S.second then
    local n = dt > 6 and countFor(now, 8)
    if n then
      verdict(api().isOnFoot() and n.moving >= MIN_CARS and n.peds >= MIN_PEDS, "in the level started again, on foot 250 m off: %.1f moving cars, %.1f people", n.moving, n.peds)
      costResult(); T.log("SHOT cs_again"); go("end", now)
    end
  elseif S.phase == "away" then
    if dt > 5 then
      S.tapped = false
      if to() == "quit" then
        local f = io.open(FLAG, "w"); f:write(tostring(os.time()), "\n"); f:close()
        T.log("on foot, leaving the level (Game:BeDone)")
        S = nil
        Game:BeDone()
        return
      end
      T.log("the game's own reset"); Game:Reset(); go("reset", now)
    end
  elseif S.phase == "reset" then
    local n = dt > 6 and countFor(now, 8)
    if n then
      S.round = (S.round or 0) + 1
      local st = api().cityLife().state()
      verdict(not api().isOnFoot() and st.ped == nil and not st.released and n.moving >= MIN_CARS and n.peds >= MIN_PEDS,
              "after reset %d: in the car %s, %.1f moving cars, %.1f people; you %s released %s", S.round, tostring(not api().isOnFoot()), n.moving, n.peds, tostring(st.ped), tostring(st.released))
      T.log("SHOT cs_reset%d", S.round)
      if S.round >= 3 then go("end", now) else go("out", now) end
    end
  elseif S.phase == "end" and dt > 1 then T.quit() end
end

-------------------------------------------------------------------------------
-- city_rooms: which rooms have roads round them?
-------------------------------------------------------------------------------
-- (in the car) spots on a grid over the city, 6 a frame: the room there, its
-- kind on the AI map (0 none, 1 road, 2 shortcut, 3 junction), and what
-- registering it as slot 3 puts on the roads: cars, nearest and furthest
local function roomsTick()
  local now = os.clock()
  local R = S.rooms
  if not R then
    local g = roads.graph()
    local x0, x1, z0, z1 = 1e9, -1e9, 1e9, -1e9
    for _, e in ipairs(g.edges) do for _, q in ipairs(e.pts) do
      x0, x1, z0, z1 = math.min(x0, q.x), math.max(x1, q.x), math.min(z0, q.z), math.max(z1, q.z)
    end end
    R = { x0 = x0, x1 = x1, z0 = z0, z1 = z1, x = x0, z = z0, seen = {}, by = {}, n = 0, step = 23, logged = 0, edges = g.edges }
    S.rooms = R
  end
  if R.done then if now - R.done > 1 then T.quit() end return end
  local function live() local t = {} for i = 0, AIMAP.NumAmbientVehicles - 1 do if AIMAP:Vehicle(i).Instance.CurrentRoom ~= 0 then t[i] = true end end return t end
  -- (a car dealt onto a road gets its room at its first update: looked at 2 frames later)
  local q0 = R.at
  if q0 then
    q0.f = q0.f + 1
    if q0.f < 2 then return end
    R.at = nil
    local p, r, kind = q0.p, q0.r, AIMAP:MapComponentType(q0.r)
    local n, near, far = 0, 1e9, 0
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local a = AIMAP:Vehicle(i)
      if a.Instance.CurrentRoom ~= 0 and not q0.before[i] then local d = flat(a:GetMatrix():GetRow(3), p); n, near, far = n + 1, math.min(near, d), math.max(far, d) end
    end
    AIMAP:AdjustAmbients(r, 0, 3)
    local road = 1e9
    for _, e in ipairs(R.edges) do for _, c in ipairs(e.pts) do road = math.min(road, flat(c, p)) end end
    local b = R.by[kind] or { n = 0, empty = 0, cars = 0, near = 0, far = 0, close = 0, closeEmpty = 0, maxFar = 0 }
    R.by[kind] = b
    b.n, b.cars, b.maxFar = b.n + 1, b.cars + n, math.max(b.maxFar, far)
    if n == 0 then b.empty = b.empty + 1 else b.near, b.far = b.near + near, b.far + far end
    if road < 60 then b.close = b.close + 1; if n == 0 then b.closeEmpty = b.closeEmpty + 1 end end
    R.logged = R.logged + 1
    if R.logged % 8 == 0 then T.log("ROOM %d at (%.0f, %.0f) kind %d, road %.0f m: %d cars, %.0f..%.0f m", r, p.x, p.z, kind, road, n, near, far) end
    return
  end
  for _ = 1, 60 do
    R.x = R.x + R.step
    if R.x > R.x1 then R.x, R.z = R.x0, R.z + R.step end
    if R.z > R.z1 or now - S.t > 100 then
      for k, b in pairs(R.by) do
        T.log("RESULT rooms of kind %d: %d; %d with no cars at all; cars %.1f, nearest %.0f m, furthest %.0f m (means; at most %.0f); within 60 m of a road %d, of those empty %d", k, b.n, b.empty, b.cars / b.n,
              b.near / math.max(1, b.n - b.empty), b.far / math.max(1, b.n - b.empty), b.maxFar, b.close, b.closeEmpty)
      end
      R.done = now
      return
    end
    -- the height of the nearest road
    local q, qd = nil, 1e9
    for _, e in ipairs(R.edges) do local p = e.pts[#e.pts // 2 + 1]; local d = math.abs(p.x - R.x) + math.abs(p.z - R.z); if d < qd then q, qd = p, d end end
    local p = v(R.x, q.y + 1.5, R.z)
    local r = Level:FindRoomId(p, -1)
    if r and r > 0 and not R.seen[r] then
      R.seen[r] = true
      R.at = { r = r, p = p, before = live(), f = 0 }
      AIMAP:AdjustAmbients(0, r, 3)
      return
    end
  end
end

-- city_pedrooms: the roads each road's and junction's room deals people onto
-- (all people taken off first, so every listed road with a pavement gets some)
local function pedRoomsTick()
  if S.pr then if os.clock() - S.t > 25 then T.quit() end return end
  S.pr = true
  local car = Player.Car.Instance.CurrentRoom
  AIMAP:AdjustPedestrians(car, 0, 0)
  T.log("PEDROOM the car's room %d released: %d people waiting", car, census(here(), 1).pedPool)
  local g = roads.graph()
  local function listOf(r)
    AIMAP:AdjustPedestrians(0, r, 3)
    local t, n = {}, 0
    for i = 0, AIMAP.NumPedestrians - 1 do
      local p = AIMAP:Pedestrian(i)
      if p.ListState == 1 and not t[p.PathId] then t[p.PathId] = true; n = n + 1 end
    end
    AIMAP:AdjustPedestrians(r, 0, 3)
    return t, n
  end
  local byId = {}
  for _, e in ipairs(g.edges) do byId[e.id] = e end
  local function walk(e) local p = AIMAP:Path(e.id); return p:GetSidewalkCount(0) + p:GetSidewalkCount(1) > 0 end
  local function gap(e, q) local d = 1e9 for _, c in ipairs(e.pts) do d = math.min(d, flat(c, q)) end return d end
  local R = { n = 0, own = 0, adj = 0, adjIn = 0, straight = 0, straightIn = 0, size = 0, rooms = 0, junc = 0, juncIn = 0 }
  local hist = {}
  for _, e in ipairs(g.edges) do
    if walk(e) then
      local path = AIMAP:Path(e.id)
      R.rooms = R.rooms + path.NumRooms
      local r = path:GetRoomID(path.NumRooms // 2)
      if r > 0 then
        local kind, id = AIMAP:MapComponentType(r)
        local t, n = listOf(r)
        R.n, R.size = R.n + 1, R.size + n
        if t[e.id] then R.own = R.own + 1 end
        for _, node in ipairs({ e.a, e.b }) do
          local ux, uz = e.outB.x, e.outB.z
          if node == e.a then ux, uz = e.outA.x, e.outA.z end
          for _, o in ipairs(node.out) do
            if o.e ~= e and walk(o.e) then
              R.adj = R.adj + 1
              local inn = t[o.e.id]
              if inn then R.adjIn = R.adjIn + 1 end
              local q0, q1 = o.fromA and o.e.pts[1] or o.e.pts[#o.e.pts], o.fromA and o.e.pts[2] or o.e.pts[#o.e.pts - 1]
              local dx, dz = q1.x - q0.x, q1.z - q0.z
              local l = math.sqrt(dx * dx + dz * dz)
              if math.abs(dx * ux + dz * uz) / math.max(l, 0.1) > 0.8 then
                R.straight = R.straight + 1
                if inn then R.straightIn = R.straightIn + 1 end
              end
            end
          end
        end
        if R.n % 25 == 1 then
          local ids = {}
          for k in pairs(t) do ids[#ids + 1] = string.format("%d(%.0f m)", k, byId[k] and gap(byId[k], e.pts[#e.pts // 2 + 1]) or -1) end
          T.log("PEDROOM road %d (room %d kind %d id %d, %d rooms, %.0f m long): %d roads: %s", e.id, r, kind, id, path.NumRooms, e.len, n, table.concat(ids, " "))
        end
      end
    end
  end
  T.log("RESULT people's roads: %d roads, %.1f rooms each, %.1f roads listed (mean); own road listed %d; adjoining roads listed %d of %d; those straight on %d of %d",
        R.n, R.rooms / R.n, R.size / R.n, R.own, R.adjIn, R.adj, R.straightIn, R.straight)
  for _, r in ipairs({ 799, 1113, 798, 1112, 778, 1088, 460, 1035, 473, 1034, 754, 808, 809, 566, 567, 568, 569, 570, 571 }) do
    local kind, id = AIMAP:MapComponentType(r)
    local t = listOf(r)
    local ids = {}
    for k in pairs(t) do ids[#ids + 1] = k end
    table.sort(ids)
    T.log("PEDROOM room %d kind %d id %d: %s", r, kind, id, table.concat(ids, " "))
  end
  T.quit()
end

local function scenario(tick, extra)
  return {
    gameBegins = function() S = nil; calm(); return false end,
    { at = 30, run = function(t) H.placeOnOpenRoad(t) end },
    { at = 90, run = function() begin(extra and extra()) end },
    { from = 91, to = 1e9, each = function() if S then tick() end end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- city_nan
-------------------------------------------------------------------------------
local function nanTick()
  local now = os.clock()
  local dt = now - S.t
  watch()
  if S.phase == "out" then
    if not S.tapped then
      S.tapped = true
      local z = 0
      local n = z / z
      for _, x in ipairs({ n, -n }) do
        T.log("RESULT numbers: %s < 5 %s, > 5 %s, <= 5 %s, >= 5 %s, == itself %s, ~= itself %s; max(5, x) %s, min(5, x) %s",
              tostring(x), tostring(x < 5), tostring(x > 5), tostring(x <= 5), tostring(x >= 5), tostring(x == x), tostring(x ~= x),
              tostring(math.max(5, x)), tostring(math.min(5, x)))
      end
      T.log("KEYS tap E")
    end
    if dt > 4 then
      if not api().isOnFoot() then T.log("RESULT FAIL set-up: E didn't get you out"); go("end", now) return end
      T.log("KEYS down UP")
      go("odd", now)
    end
  elseif S.phase == "odd" then
    api().setHealth(100)
    if dt > 2 and not S.gone then
      local p = here()
      S.gone, S.at0 = true, v(p.x, p.y, p.z)
      local n = (now - now) / (now - now)
      if to() == "heading" then api().setHeading(n)
      elseif to() ~= "none" then api().placePed(v(n, n, n), 0) end
    end
    if dt > 2.1 and not S.shot then S.shot = true; T.log("SHOT cw_nan1") end
    if dt > 6 then
      local p = here()
      T.log("KEYS release")
      T.log("SHOT cw_nan2")
      local fine = p.x == p.x and p.y == p.y and p.z == p.z
      local d = fine and flat(p, S.at0) or -1
      verdict(fine and d > 2 and d < 15 and (to() == "none" or api().footLost() > 0), "you: %s %s %s, walked %.1f m in the 4 s since; put back %d times", tostring(p.x), tostring(p.y), tostring(p.z), d, api().footLost())
      go("end", now)
    end
  elseif S.phase == "end" then
    if dt > 1.5 then T.quit() end
  end
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.city_walk = scenario(walkScenarioTick)
  scenarios.city_inout = scenario(inoutTick, function()
    -- (E sometimes takes a traffic car that stopped beside yours: it leaves
    -- the traffic within 5 m of you, and its driver becomes one of the
    -- city's people. Not citylife's doing, so neither counts here)
    H.modCfg.carjackDriver, H.modCfg.carjackHandoff = false, false
    return { round = 1, rounds = tonumber(to():match("^%d+")) or 24, ignoreCar = 5 }
  end)
  scenarios.city_respawn = scenario(respawnTick)
  scenarios.city_restart = scenario(restartTick, function()
    local f = io.open(FLAG, "r")
    local at = f and tonumber(f:read("*l") or "")
    if f then f:close(); os.remove(FLAG) end
    local second = at ~= nil and os.time() - at < 600
    if second then T.log("the level started again") end
    return { second = second }
  end)
  scenarios.city_restart.menuLoaded = function() T.log("in the menu") end
  scenarios.city_nan = scenario(nanTick)
  scenarios.city_rooms = scenario(roomsTick)
  scenarios.city_pedrooms = scenario(pedRoomsTick)
end

return P
