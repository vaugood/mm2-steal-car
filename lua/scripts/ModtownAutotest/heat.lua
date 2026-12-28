-- Modtown Madness 2 autotest: heat.lua (gta-heat branch): how the escape
-- goes, changing cars, star tiers, roadblocks. Registered from main.lua.
--
--   heat to=<mode> [city=london]
--     survey   every road both ways, every 15 m: where a roadblock could stand
--     look     a block on a road, seen from 300 / 200 / 100 / 40 m and above; how its cars rest
--     census   from 300 places on the roads: how often there's a place for one ahead
--     drive    real keys, 3 stars, real cops: towards a block in the lane it blocks; into the
--              gap once the message says so. No scratch, the block gone behind you.
--              drive_x: the message ignored: must FAIL
--     ram      straight into one of its cars: a rammed cop. ram_x: hits not counted: must FAIL
--     jam      2 minutes stopped before one: what traffic and the cops do
--     stay     past it, the block kept there (not what the mod does): what the cops do at it
--     plan     the mod's own: put out ahead of you out of sight, then the autopilot past it. plan_x: roadBlocks off
--     rules    not on foot, not with 2 stars, not early in a mission, not near a goal, not again within a minute.
--              rules_x: the limits taken away: must FAIL
--     steal    E at one of its cars: a police car stolen. steal_x: not marked as the block's
--     over     BUSTED, WASTED and lost with a block standing: it goes. over_x: it's kept
--     restart  the level left with a block standing and begun again
--     lost     heat.lost() from 0 to 1, "They lost you" once. lost_x: no message: must FAIL
--     swap     into another car unseen: less time left. swap_x: heatSwap off: must FAIL
--     swapseen the same with a cop looking: nothing
--     tiers    2 to 5 stars, each said once a chase. tiers_x: off: must FAIL
--     fps      5 stars: frames a second with a block and without
--     off      every switch off: nothing said, no block, no bonus
--     <mode>+<mode>...  one after the other in one run

local F = {}
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function api() return H.onfootApi() end
local function Q() return api().heat end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do
    if fn() then return os.clock() - t end
    coroutine.yield()
  end
end
local fails, broken = 0, false
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then fails = fails + 1 end
  return c
end
local function need(c, ...) if not ok(c, ...) then error("stop", 0) end end
local function cfg() return H.modCfg end
local keys = {}
local function key(k, on)
  if (keys[k] or false) ~= on then keys[k] = on; T.log("KEYS %s %s", on and "down" or "up", k) end
end
local function noKeys() for k in pairs(keys) do key(k, false) end end
local function tap(k) T.log("KEYS tap %s", k) end
local hud = {}
local function saidN(text) local n, at = 0, nil; for _, h in ipairs(hud) do if h.text:find(text, 1, true) then n = n + 1; at = at or h.at end end return n, at end
local function block() return Q().state().block end
local function st() return Q().state().stats end
local function shot(n) T.log("SHOT %s", n); wait(0.5) end

local MODE = {}

-- every place a block could stand: { spot }, and the reasons against the others
local function survey()
  local roads = api().jobs.roads
  local g = roads.graph()
  local spots, no, tried, t0 = {}, {}, 0, os.clock()
  for _, e in ipairs(g.edges) do
    for _, towardB in ipairs({ true, false }) do
      if (towardB and e.ab) or (not towardB and e.ba) then
        for s = 15, e.len, 15 do
          tried = tried + 1
          local spot, why = Q().spotAt(e, towardB, s)
          if spot then spots[#spots + 1] = spot else no[why] = (no[why] or 0) + 1 end
        end
      end
    end
  end
  return spots, no, tried, (os.clock() - t0) * 1000
end

function MODE.survey()
  local spots, no, tried, ms = survey()
  local g = api().jobs.roads.graph()
  local lens, wide = {}, {}
  for _, e in ipairs(g.edges) do
    local k = math.floor(e.len / 50) * 50
    lens[k] = (lens[k] or 0) + 1
    local w = string.format("%d+%d%s", e.lanes0, e.lanes1, "")
    wide[w] = (wide[w] or 0) + 1
  end
  for k = 0, 1000, 50 do if lens[k] then T.log("roads %d-%d m: %d", k, k + 50, lens[k]) end end
  for w, n in pairs(wide) do T.log("lanes %s: %d roads", w, n) end
  for w, n in pairs(no) do T.log("not: %s: %d", w, n) end
  local on, two, gaps = {}, 0, {}
  for _, s in ipairs(spots) do
    on[s.e.id] = (on[s.e.id] or 0) + 1
    if s.two then two = two + 1 end
    gaps[#gaps + 1] = s.gap
  end
  local n = 0
  for _ in pairs(on) do n = n + 1 end
  T.log("RESULT ok survey: %d of %d places, on %d of %d roads (%d on two-way roads), %.2f ms each", #spots, tried, n, #g.edges, two, ms / tried)
  for i = 1, #spots, math.max(1, #spots // 12) do
    local s = spots[i]
    T.log("spot path %d s %.0f at %s: %d lanes, %.1f wide, gap %.1f at %.1f, cars %.1f..%.1f", s.e.id, s.s, T.vecStr(s.p), s.lanes, s.width, s.gap,
          s.gapAt, s.lo, s.hi)
  end
end

-- the car `back` m before a block's place, on the road, facing it
local function before(spot, back, lat)
  local p = spot.p - spot.u * back + spot.r * (lat or 0)
  local g = PHYS:Collide(v(p.x, spot.p.y + 25, p.z), v(p.x, spot.p.y - 25, p.z))
  H.CJ.placeCar(v(p.x, g and g.Point.y or spot.p.y, p.z), spot.u)
end

local function pickSpot(want)
  F.spots = F.spots or survey()
  local spots = F.spots
  local best
  for _, s in ipairs(spots) do
    local run = s.towardB and s.s or s.e.len - s.s
    if (not want or want(s, run)) and (not best or run > best.run) then best = { s = s, run = run } end
  end
  return best and best.s, best and best.run
end

-- 3 stars and nobody after you
local function copsNow()
  local list, me = {}, T.carPos()
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local p = cop.Car:GetICS():GetPosition()
      list[#list + 1] = { i = i, cop = cop, p = p, d = flat(p, me), on = cop.InPursuit, v = T.carSpeed(cop.Car) }
    end
  end
  table.sort(list, function(a, b) return a.d < b.d end)
  return list
end
local function stars(n, cops)
  local c = H.modCfg
  c.bustTime = 1e9
  c.maxWanted, c.starEvery = n, 1e9
  if not cops then c.alertRange, c.dispatchRange, c.copReinforceRange = 0, 0, nil end
  if cops ~= "lose" then c.escapeTime, c.carSightLoseTime, c.sightLoseTime = 1e9, 1e9, 1e9 end
  for _ = 1, n do api().raiseWanted("test") end
end

-- the block on `spot`, once no traffic is too near to stop
local function put(spot)
  untilTrue(15, function() return Q().roomToStop(spot) end)
  return Q().place(spot, "test")
end
-- m of road still free at the edge the gap is on
local function gapNow(b)
  local sp, most = b.spot, -99
  for _, e in ipairs(b.entries) do
    local m = e.car:GetICS():GetMatrix()
    local p, x, z = m:GetRow(3), m:GetRow(0), m:GetRow(2)
    local sz = e.car.CarSim.Size
    local half = math.abs(x.x * sp.r.x + x.z * sp.r.z) * sz.x / 2 + math.abs(z.x * sp.r.x + z.z * sp.r.z) * sz.z / 2
    most = math.max(most, ((p.x - sp.p.x) * sp.r.x + (p.z - sp.p.z) * sp.r.z) * sp.side + half)
  end
  return sp.gapAt * sp.side + 1.9 - most
end

-- where to try it: a two-way road with a run up to it
local function roadFor(run)
  -- (London has no road that long: the best there is, straight up to it)
  local function straight(s, r)
    local a = s.e.pts[1]
    local b = s.e.pts[#s.e.pts]
    local side = math.abs((s.p.x - a.x) * s.r.x + (s.p.z - a.z) * s.r.z)
    return s.towardB and side < 4 or not s.towardB and math.abs((s.p.x - b.x) * s.r.x + (s.p.z - b.z) * s.r.z) < 4
  end
  for _, k in ipairs({ { 330, 120 }, { 180, 40 }, { 120, 25 } }) do
    local s, r = pickSpot(function(s, r) return s.two and r > k[1] and s.e.len - r > k[2] and (k[1] == 330 or straight(s, r)) end)
    if s then return s, r end
  end
end

function MODE.look()
  stars(3)
  local spot, run = roadFor()
  T.log("on path %d, %.0f m of road before it", spot.e.id, run)
  local cop = AIMAP:Police(0).Car
  local cm = cop.Instance:GetMatrix():GetRow(3)
  local g = PHYS:Collide(v(cm.x, cm.y + 1, cm.z), v(cm.x, cm.y - 4, cm.z))
  T.log("a real police car '%s' (variant %s) rests %.2f m over the ground", tostring(cop.CarDamage.Name), tostring(cop.Instance.Variant), g and cm.y - g.Point.y or -1)
  before(spot, math.min(run, 300))
  wait(1)
  local t0 = os.clock()
  put(spot)
  T.log("placed in %.1f ms", (os.clock() - t0) * 1000)
  local function rest(tag)
    for i, e in ipairs(Q().state().block.entries) do
      local m = e.car:GetICS():GetMatrix()
      local p = m:GetRow(3)
      local h = PHYS:Collide(v(p.x, p.y + 1, p.z), v(p.x, p.y - 4, p.z))
      T.log("%s: car %d %.2f m over the ground, up %.3f, %.2f m from its place; size %.2f x %.2f; siren lights %s (%s)", tag, i, h and p.y - h.Point.y or -1,
            m:GetRow(1).y, flat(p, spot.cars[i].p), e.car.CarSim.Size.x, e.car.CarSim.Size.z, tostring(e.car.Siren.HasLights), tostring(e.car.Siren.LightCount))
    end
  end
  for _, d in ipairs({ 300, 200, 100, 40 }) do
    if d <= run + 10 then
      Q().state().block.best = 1e9
      before(spot, d)
      wait(1.2)
      Q().state().block.done = nil
      rest(d .. " m")
      shot("heat_look_" .. d)
    end
  end
  H.aimFreecam(spot.p + v(0, 28, 0) - spot.u * 14, spot.p)
  wait(0.5)
  rest("above")
  shot("heat_look_above")
  H.aimFreecam(spot.p + v(0, 4, 0) - spot.u * 14 + spot.r * spot.gapAt, spot.p + v(0, 1, 0))
  wait(0.5)
  shot("heat_look_near")
  ok(true, "look")
end

function MODE.census()
  local roads = api().jobs.roads
  local edges = roads.graph().edges
  local n, yes, no, t0, ds, tmax = 0, 0, {}, os.clock(), {}, 0
  math.randomseed(7)
  for _ = 1, 300 do
    local e = edges[math.random(#edges)]
    local towardB = e.ab and (not e.ba or math.random(2) == 1)
    local k = math.random(#e.pts - 1)
    local a, b = e.pts[k], e.pts[k + 1]
    local l = math.max(0.01, flat(a, b))
    local w = towardB and 1 or -1
    local fwd = v((b.x - a.x) / l * w, 0, (b.z - a.z) / l * w)
    local here = v((a.x + b.x) / 2, (a.y + b.y) / 2 + 0.5, (a.z + b.z) / 2)
    local t1 = os.clock()
    local list, why = Q().ahead(here, fwd, 260, 430)
    local got, last = nil, why or "no road ahead"
    for _, c in ipairs(list or {}) do
      local s, w1 = Q().spotAt(c.e, c.towardB, c.s)
      if s and flat(s.p, here) >= 250 then
        local fine, w2 = Q().dynamicOk(s, here)
        if fine then got = s break end
        last = w2
      else last = w1 or "too near" end
    end
    tmax = math.max(tmax, (os.clock() - t1) * 1000)
    n = n + 1
    if got then yes = yes + 1; ds[#ds + 1] = flat(got.p, here) else no[last] = (no[last] or 0) + 1 end
    if n % 20 == 0 then coroutine.yield() end
  end
  for w, c in pairs(no) do T.log("none: %s x%d", w, c) end
  T.log("RESULT ok census: %d of %d places on the roads have room for a block ahead; %.1f ms worst for all of one place's", yes, n, tmax)
end

-- the simple driver: along the road towards `spot`, `lat` m right of its middle
local function steer(spot, lat, speed, blind)
  local m = Player.Car:GetICS():GetMatrix()
  local p, b = m:GetRow(3), m:GetRow(2)
  local s = T.carSpeed()
  local at = (p.x - spot.p.x) * spot.r.x + (p.z - spot.p.z) * spot.r.z
  local f, r = -(b.x * spot.u.x + b.z * spot.u.z), -(b.x * spot.r.x + b.z * spot.r.z)
  local want = math.max(-0.3, math.min(0.3, (lat - at) / (10 + s * 0.7)))
  local err = want - math.atan(r, f)
  local mag = math.min(1, math.abs(err) * 5)
  local on = mag > 0.06 and (os.clock() % 0.18) < 0.18 * math.max(mag, 0.25)
  key("RIGHT", on and err > 0)
  key("LEFT", on and err < 0)
  -- (slower behind a car in the way)
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and not blind and api().reactions.live(amb) then
      local q = amb:GetMatrix():GetRow(3)
      local dx, dz = q.x - p.x, q.z - p.z
      local a = dx * spot.u.x + dz * spot.u.z
      if a > 0 and a < 12 + s * 0.9 and math.abs(dx * spot.r.x + dz * spot.r.z) < 2.4 and math.abs(q.y - p.y) < 5 then
        speed = math.min(speed, math.max(4, amb.Speed or 0))
      end
    end
  end
  key("UP", s < speed)
  key("DOWN", s > speed + 3)
end


-- watches the block: hits, how near you and the cops came
local function watch(w)
  local b = block()
  if not b then return end
  local me = T.carPos()
  w.gap = math.min(w.gap or 99, gapNow(b))
  for k, e in ipairs(b.entries) do
    local p = e.car:GetICS():GetPosition()
    w.moved = math.max(w.moved or 0, flat(p, b.spot.cars[k] and b.spot.cars[k].p or p))
    w.near = math.min(w.near or 99, flat(p, me))
    for _, c in ipairs(copsNow()) do if c.on then w.cop = math.min(w.cop or 99, flat(c.p, p)) end end
    for i = 0, AIMAP.NumAmbientVehicles - 1 do
      local amb = AIMAP:Vehicle(i)
      if amb and api().reactions.live(amb) then
        local q = amb:GetMatrix():GetRow(3)
        local dd = flat(q, p)
        w.traffic = math.min(w.traffic or 99, dd)
        w.log = w.log or {}
        if dd < 9 and (w.log[i] or 99) - dd > 1.5 then
          w.log[i] = dd
          T.log("traffic #%d %.1f m from block car %d (%.1f high, bumper %.1f), %.1f m/s, along %+.1f, off %+.1f, %s", i, dd, k, q.y - p.y,
                amb.FrontBumperDistance, amb.Speed or -1, (q.x - b.spot.p.x) * b.spot.u.x + (q.z - b.spot.p.z) * b.spot.u.z,
                (q.x - b.spot.p.x) * b.spot.r.x + (q.z - b.spot.p.z) * b.spot.r.z, b.hold[i] and "held" or "not held")
        end
      end
    end
  end
end

local function approach(spot, back)
  local lane = (spot.cars[1].p.x - spot.p.x) * spot.r.x + (spot.cars[1].p.z - spot.p.z) * spot.r.z
  before(spot, back, lane)
  wait(1.2)
  before(spot, back, lane)
  wait(0.6)
  T.log("%.0f m before it, %.1f m/s, damage %.0f", flat(T.carPos(), spot.p), T.carSpeed(), Player.Car.CarDamage.DamageAmount)
  return lane
end

-- towards a block 300 m on, the gap taken once the message says so
function MODE.drive(tag)
  local spot, run = roadFor()
  need(spot, "a road for it (%.0f m before it)", run or -1)
  local lane = approach(spot, math.min(320, run - 10))
  stars(3, true)
  wait(1)
  need(put(spot), "block placed %.0f m ahead", flat(T.carPos(), spot.p))
  Player.Car:GetICS().Velocity = spot.u * 15
  local dmg0, w, told, target, shots = Player.Car.CarDamage.DamageAmount, {}, nil, lane, 0
  local gapDir = nil
  local hurt = dmg0
  local t = untilTrue(45, function()
    steer(spot, target, 28)
    local now = Player.Car.CarDamage.DamageAmount
    if now > hurt + 50 then T.log("damage +%.0f, %.0f m before it, %.0f m/s", now - hurt, flat(T.carPos(), spot.p), T.carSpeed()); hurt = now end
    watch(w)
    if not told then
      local n, at = saidN("Roadblock! Gap on the")
      if n > 0 then told = at; w.toldAt = flat(T.carPos(), spot.p); gapDir = saidN("Gap on the right") > 0 and 1 or -1 end
    elseif os.clock() - told > 0.7 and not broken then target = gapDir * math.abs(spot.gapAt) end
    local d = flat(T.carPos(), spot.p)
    if shots == 0 and w.toldAt then shots = 1; T.log("SHOT heat_%s_told", tag or "drive") end
    if shots == 1 and d < 45 then shots = 2; T.log("SHOT heat_%s_near", tag or "drive") end
    if shots == 2 and d < 16 then shots = 3; T.log("SHOT heat_%s_at", tag or "drive") end
    return st().passed > 0 and not block()
  end)
  local chasing = 0
  for _, c in ipairs(copsNow()) do if c.on then chasing = chasing + 1 end end
  T.log("told at %.0f m; nearest to a block car: you %.1f m, a cop %.1f m, traffic %.1f m; its cars moved %.1f m, gap %.1f m at least; %d chasing, nearest %.0f m; %.0f m/s", w.toldAt or -1,
        w.near or -1, w.cop or -1, w.traffic or -1, w.moved or -1, w.gap or -1, chasing, copsNow()[1].d, T.carSpeed())
  ok(w.toldAt and w.toldAt > 120, "told %.0f m before it", w.toldAt or -1)
  ok(t, "past it and the block gone after %.1f s", t or -1)
  ok(st().hits == 0 and (w.moved or 0) < 1.0, "not touched: %d hits, its cars moved %.2f m, your damage +%.0f", st().hits, w.moved or -1, Player.Car.CarDamage.DamageAmount - dmg0)
  noKeys()
end

function MODE.ram()
  local spot = roadFor()
  local lane = approach(spot, 55)
  stars(3, false)
  cfg().maxWanted = 5
  if broken then cfg().copRamSpeed = 1e9 end
  put(spot)
  local k0 = (api().crimeStats().byKind.cop_ram or { committed = 0 }).committed
  local t = untilTrue(15, function()
    steer(spot, lane, 16, true)
    return flat(T.carPos(), spot.p) < 9 and T.carSpeed() < 12
  end)
  T.log("SHOT heat_ram"); wait(1.0)
  noKeys()
  local k = (api().crimeStats().byKind.cop_ram or { committed = 0 }).committed
  ok(st().hits > 0 and k > k0, "rammed after %.1f s: %d hits on the block, cop_ram %d -> %d, stars %d, '%s' said %d times", t or -1, st().hits, k0, k, api().getWanted(), "Rammed a cop!", saidN("Rammed a cop!"))
end

local function line(tag, spot)
  local b = block()
  local held, slow, near = 0, 0, 0
  if b then for _ in pairs(b.hold) do held = held + 1 end end
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and api().reactions.live(amb) and flat(amb:GetMatrix():GetRow(3), spot.p) < 90 then
      near = near + 1
      if (amb.Speed or 0) < 0.5 then slow = slow + 1 end
    end
  end
  local cs = {}
  for _, c in ipairs(copsNow()) do
    if c.on and #cs < 8 then
      local a = (c.p.x - spot.p.x) * spot.u.x + (c.p.z - spot.p.z) * spot.u.z
      cs[#cs + 1] = string.format("#%d %.0f m off, %+.0f along, %.0f m/s", c.i, c.d, a, c.v)
    end
  end
  T.log("%s: traffic within 90 m: %d, stopped %d, held %d; cops: %s", tag, near, slow, held, table.concat(cs, "; "))
  return near, slow, held
end

-- in the city, the block nearest to a cop
local function cityRoad()
  local best, bd
  F.spots = F.spots or survey()
  local cs = copsNow()
  for _, s in ipairs(F.spots) do
    local run = s.towardB and s.s or s.e.len - s.s
    if s.two and run > 80 then
      for _, c in ipairs(cs) do
        local d = flat(c.p, s.p)
        if d > 120 and (not bd or d < bd) then best, bd = s, d end
      end
    end
  end
  T.log("nearest cop to the place %.0f m", bd or -1)
  return best
end
function MODE.jamcity() MODE.jam(nil, cityRoad()) end
function MODE.staycity() MODE.stay(nil, cityRoad()) end

function MODE.jam(_, spot)
  spot = spot or roadFor()
  approach(spot, 60)
  stars(3, true)
  cfg().roadBlockLife = 1e9
  put(spot)
  local w, t0, nextAt, shots, most = {}, os.clock(), 0, 0, 0
  untilTrue(120, function()
    watch(w)
    local t = os.clock() - t0
    if t >= nextAt then
      nextAt = nextAt + 5
      local _, _, held = line(string.format("+%.0f s", t), spot)
      most = math.max(most, held)
    end
    if t > 30 * (shots + 1) - 5 then
      shots = shots + 1
      H.aimFreecam(spot.p + v(0, 55, 0) - spot.u * 45, spot.p - spot.u * 15)
      F.camAt = os.clock()
      T.log("SHOT heat_jam_%d", shots)
    end
    if F.camAt and os.clock() - F.camAt > 1 then F.camAt = nil; Player.CamView:SetCam(Player.NearCam) end
    return false
  end)
  ok((w.gap or 0) > 3.0, "2 minutes: the gap still %.1f m; its cars moved %.2f m; nearest to them: a cop %.1f m, traffic %.1f m (centres); %d held at most", w.gap or -1, w.moved or -1, w.cop or -1, w.traffic or -1, most)
end

function MODE.stay(_, spot)
  local far = spot and 80 or 200
  spot = spot or roadFor()
  approach(spot, far)
  stars(3, true)
  wait(1)
  put(spot)
  local keep = Q().clearBlock
  Q().clearBlock = function() end
  Player.Car:GetICS().Velocity = spot.u * 15
  local w = {}
  untilTrue(25, function() steer(spot, spot.gapAt, 26); watch(w); return flat(T.carPos(), spot.p) < 5 end)
  local t0, nextAt = os.clock(), 0
  untilTrue(25, function()
    watch(w)
    steer(spot, spot.gapAt, 5)
    if os.clock() - t0 > nextAt then nextAt = nextAt + 2.5; line(string.format("+%.0f s past it", os.clock() - t0), spot) end
  end)
  Q().clearBlock = keep
  T.log("RESULT ok stay: with the block left there its cars moved %.1f m (gap %.1f m), a cop came to %.1f m of one", w.moved or -1, w.gap or -1, w.cop or -1)
end

-- a place on the roads from which the mod's own search finds one ahead: here, fwd
local function planPlace(skip)
  local edges = api().jobs.roads.graph().edges
  math.randomseed(11)
  for _ = 1, 3000 do
    local e = edges[math.random(#edges)]
    local towardB = e.ab
    if e.len > 60 then
      local a, b = e.pts[1], e.pts[2]
      if not towardB then a, b = e.pts[#e.pts], e.pts[#e.pts - 1] end
      local l = math.max(0.01, flat(a, b))
      local fwd = v((b.x - a.x) / l, 0, (b.z - a.z) / l)
      local here = a + fwd * 5
      local list = Q().ahead(here, fwd, 260, 400) or {}
      local n = 0
      for _, c in ipairs(list) do
        local s = Q().spotAt(c.e, c.towardB, c.s)
        if s and flat(s.p, here) >= 250 and Q().dynamicOk(s, here) then n = n + 1 end
      end
      if n >= 3 then
        skip = (skip or 0) - 1
        if skip < 0 then return here, fwd, n end
      end
    end
  end
end

function MODE.plan()
  local ap = require("scripts/ModtownAutotest/chase").ap
  local here, fwd, n = planPlace(F.planN or 0)
  F.planN = (F.planN or 0) + 1
  need(here, "a start with room for a block ahead (%d places)", n or 0)
  cfg().roadBlocks = not broken
  cfg().roadBlockFirst = 1
  local r = v(-fwd.z, 0, fwd.x)
  H.CJ.placeCar(here + r * (string.lower(tostring(MMSTATE.CityName)) == "london" and -2 or 2), fwd)
  stars(3, true)
  wait(0.5)
  Player.Car:GetICS().Velocity = fwd * 15
  need(ap.start(T), "the autopilot")
  local last, w, at, seen0, told = os.clock(), {}, nil, nil, nil
  local dmg0 = Player.Car.CarDamage.DamageAmount
  local t = untilTrue(70, function()
    local now = os.clock()
    ap.tick(T, now - last, 26)
    last = now
    watch(w)
    if block() and not at then
      at = flat(T.carPos(), block().spot.p)
      seen0 = Q().dynamicOk(block().spot, T.carPos())
      T.log("SHOT heat_plan_placed")
    end
    if st().warned > 0 and not told then told = st().warnedAt; T.log("SHOT heat_plan_told") end
    if block() and flat(T.carPos(), block().spot.p) < 40 and not w.shot then w.shot = true; T.log("SHOT heat_plan_near") end
    return at and not block()
  end)
  ap.stop()
  noKeys()
  if not ok(at and at >= 250, "put out by itself %.0f m ahead", at or -1) then return end
  ok(t and st().passed + st().dropped > 0, "over after %.1f s: passed %d, turned off %d; told at %.0f m; hits %d; its cars moved %.1f m; damage +%.0f", t or -1, st().passed, st().dropped,
     told or -1, st().hits, w.moved or -1, Player.Car.CarDamage.DamageAmount - dmg0)
  if st().passed > 0 then ok(st().hits == 0, "the autopilot went through the gap") end
end

function MODE.rules()
  local here, fwd = planPlace(0)
  local c = cfg()
  c.roadBlockFirst = 0
  if broken then c.roadBlockFrom, c.roadBlockGoal, c.roadBlockMission, c.roadBlockEvery = 1, 0, 0, 0 end
  local function try(s)
    H.CJ.placeCar(here, fwd)
    Player.Car:GetICS().Velocity = fwd * 15
    local n0, t0 = st().blocks, os.clock()
    untilTrue(s or 3, function()
      if os.clock() - t0 > 1 then t0 = os.clock(); H.CJ.placeCar(here, fwd); Player.Car:GetICS().Velocity = fwd * 15 end
      return st().blocks > n0
    end)
    return st().blocks - n0
  end
  stars(2)
  ok(try() == 0, "2 stars: none")
  c.maxWanted = 3; api().raiseWanted("test")
  local D = Q().deps()
  local goals, mission = D.goals, D.mission
  D.goals = function() return { here + fwd * 340 } end
  c.roadBlockGoal = broken and 0 or 600
  ok(try() == 0, "near a goal: none")
  Q().clearBlock("test"); Q().state().nextBlockAt = 0
  D.goals = goals
  c.roadBlockGoal = 150
  D.mission = function() return true end
  c.roadBlockMission = broken and 0 or 5
  ok(try() == 0, "the first seconds of a mission: none")
  Q().clearBlock("test"); Q().state().nextBlockAt = 0
  D.mission = mission
  ok(try(6) == 1, "3 stars: one")
  Q().clearBlock("test")
  ok(try() == 0, "within the minute: no second one")
  Q().state().nextBlockAt = 0
  ok(try(6) == 1, "after it: another")
  Q().clearBlock("test")
  H.CJ.placeCar(here, fwd)
  wait(0.5); tap("E")
  need(untilTrue(6, function() return api().isOnFoot() end), "E: on foot")
  Q().state().nextBlockAt = 0
  local n0 = st().blocks
  if broken then Q().state().block = nil; D.onFoot = function() return false end; D.speed = function() return 20 end end
  wait(3)
  ok(st().blocks == n0, "on foot: none")
end

function MODE.steal()
  local spot = roadFor()
  approach(spot, 30)
  stars(3)
  put(spot)
  wait(0.8); tap("E")
  need(untilTrue(6, function() return api().isOnFoot() and not api().entryCam().busy() end), "E: out of the car")
  local e = block().entries[1]
  local m = e.car:GetICS():GetMatrix()
  local r, p = m:GetRow(0), m:GetRow(3) - m:GetRow(0) * 2.3
  local g = PHYS:Collide(v(p.x, p.y + 2, p.z), v(p.x, p.y - 3, p.z))
  api().placePed(v(p.x, g and g.Point.y or p.y, p.z), math.atan(r.x, r.z))
  if broken then e.block = nil end
  local k0 = (api().crimeStats().byKind.cop_car_steal or { committed = 0 }).committed
  wait(0.6); shot("heat_steal_before"); tap("E")
  local t = untilTrue(8, function() return not api().isOnFoot() and not api().entryCam().busy() end)
  local c = api().crimeStats().byKind.cop_car_steal
  ok(t and api().getCarName():lower():find("cop") and c and c.committed > k0, "E: in a '%s', a stolen police car: %s; %d of its cars left", tostring(api().getCarName()), tostring(c ~= nil and c.committed > k0), block() and #block().entries or 0)
  shot("heat_steal_in")
  tap("G"); wait(0.6)
  ok(api().siren.isOn(), "its siren works")
  tap("G")
end

local function parkedBlocks() local n = 0; for _, e in ipairs(api().getParkedCars()) do if e.block then n = n + 1 end end return n end
function MODE.over()
  local keep = Q().clearBlock
  for _, how in ipairs({ "busted", "wasted", "lost" }) do
    local spot = roadFor()
    approach(spot, 50)
    stars(3)
    put(spot)
    wait(1)
    if broken then Q().clearBlock = function() end end
    if how ~= "wasted" then api().clearWanted("over") end
    if how ~= "lost" then api().forceRespawn(how) end
    if how == "lost" then
      wait(2)
      ok(block(), "lost: it stays while you look at it")
      local h = spot.u * -1
      H.CJ.placeCar(T.carPos(), h)
    end
    local t = untilTrue(12, function() return parkedBlocks() == 0 end)
    ok(t, "%s: the block gone after %.1f s", how, t or -1)
    untilTrue(8, function() return not api().respawnPending() end)
    wait(1)
    Q().clearBlock = keep
    Q().clearBlock("test")
    api().clearWanted("over")
    F.intoCar()
  end
end

function MODE.restart()
  local mark = "modtown_heat_restart.txt"
  local f = io.open(mark)
  if f then
    f:close(); os.remove(mark)
    ok(not block() and parkedBlocks() == 0 and st().blocks == 0, "begun again: no block, no cars of one")
    local spot = roadFor()
    approach(spot, 40); stars(3)
    ok(put(spot), "a block in the new level (%.1f ms)", st().placeMs)
    wait(1.5); shot("heat_restart")
    return
  end
  local spot = roadFor()
  approach(spot, 40); stars(3)
  put(spot); wait(2)
  f = io.open(mark, "w"); f:write("x"); f:close()
  T.log("ending the level (Game:BeDone)")
  Game:BeDone()
  wait(60)
end

-- a cop has you in sight (held `d` m before your car), for `s` s
local function show(s, d)
  local c = copsNow()[1]
  local cop = c.cop
  local function hold()
    local m = Player.Car:GetICS():GetMatrix()
    local p, b, r = m:GetRow(3), m:GetRow(2), m:GetRow(0)
    local ics = cop.Car:GetICS()
    ics:SetMatrix(Matrix34(-r.x, 0, -r.z, 0, 1, 0, -b.x, 0, -b.z, p.x - b.x * (d or 25), p.y + 0.2, p.z - b.z * (d or 25)))
    ics.Velocity = v(0, 0, 0)
  end
  local was, h = nil, untilTrue(6, function() hold(); return api().copsight.state().seen end)
  untilTrue(s, function() hold(); was = was or Q().lost() end)
  return h, was, cop
end
-- every cop called off and kept away: nobody looks for you
local function copsAway()
  local c = cfg()
  c.alertRange, c.dispatchRange, c.copReinforceRange = 0, 0, nil
  for _, x in ipairs(copsNow()) do
    if x.on then x.cop:CancelPursuit() end
    x.cop.ChasePlayers = false
    if x.d < 400 then
      local ics = x.cop.Car:GetICS()
      local at = AIMAP:Path(x.i):GetCenterVertex(0)
      ics:SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, at.x, at.y + 0.5, at.z))
      ics.Velocity = v(0, 0, 0)
    end
  end
end
local function toAndFro(s, fn)
  local t0 = os.clock()
  return untilTrue(s, function()
    local up = math.floor((os.clock() - t0) / 1.5) % 2 == 0
    key("UP", up); key("DOWN", not up)
    return fn()
  end)
end

function MODE.lost()
  if broken then cfg().heatLostText = false end
  stars(3, "lose")
  local seen, was = show(1.5)
  ok(seen and was == nil, "a cop sees you after %.1f s: lost() nil", seen or -1)
  copsAway()
  local t0, last, back, top, n, first = os.clock(), -1, 0, 0, 0, nil
  local t = toAndFro(60, function()
    local p = Q().lost()
    if p then
      first = first or os.clock() - t0
      n = n + 1
      if p < last - 0.001 then back = back + 1 end
      last, top = p, math.max(top, p)
    end
    if n == 60 then T.log("SHOT heat_lost") end
    return api().getWanted() == 0
  end)
  noKeys()
  local c, at = saidN("They lost you")
  ok(t and first and first >= 1.4 and top > 0.95 and back == 0, "unseen: lost() from %.1f s, up to %.2f, went back %d times, stars gone after %.1f s (%s)", first or -1, top, back, t or -1, tostring(api().wantedInfo().lostBy))
  ok(c == 1 and at - t0 >= 2.9, "'They lost you' %d times, %.1f s after they last saw you", c, at and at - t0 or -1)
  ok(Q().lost() == nil, "no stars: nil")
end

function F.intoCar()
  if not api().isOnFoot() then return end
  local m = Player.Car:GetICS():GetMatrix()
  local r = m:GetRow(0)
  local p = m:GetRow(3) - r * 2.2
  local g = PHYS:Collide(v(p.x, p.y + 2, p.z), v(p.x, p.y - 3, p.z))
  api().placePed(v(p.x, g and g.Point.y or p.y, p.z), math.atan(r.x, r.z))
  wait(0.5); tap("E")
  untilTrue(6, function() return not api().isOnFoot() and not api().entryCam().busy() end)
end

-- your car left 8 m back, another one under you; seen in it, then unseen; E out, into your first
local function swap(seenGettingIn)
  if broken then cfg().heatSwap = false end
  cfg().carSightLoseTime, cfg().escapeTime = 30, 60  -- (time to walk over)
  api().jobs.missions.spareCar("va_compact_s")
  wait(1.5)
  stars(3, "lose")
  local seen = show(1.5)
  ok(seen, "seen in the '%s'", tostring(api().getCarName()))
  copsAway()
  toAndFro(4, function() end)
  noKeys(); key("DOWN", false)
  wait(0.3)
  Player.Car:GetICS().Velocity = v(0, 0, 0)
  tap("E")
  need(untilTrue(6, function() return api().isOnFoot() and not api().entryCam().busy() end), "E: out")
  local e = api().getParkedCars()[1]
  local m = e.car:GetICS():GetMatrix()
  local r = m:GetRow(0)
  local p = m:GetRow(3) - r * 2.3
  local g = PHYS:Collide(v(p.x, p.y + 2, p.z), v(p.x, p.y - 3, p.z))
  api().placePed(v(p.x, g and g.Point.y or p.y, p.z), math.atan(r.x, r.z))
  if seenGettingIn then cfg().alertRange, cfg().dispatchRange = 700, 1500; for _, x in ipairs(copsNow()) do x.cop.ChasePlayers = true end; show(1.0, 18) else wait(0.5) end
  local a = api().wantedInfo()
  T.log("before: %s, calm %.1f of %.1f, lost() %s", tostring(a.sight), a.calmFor, a.escapeTime, tostring(Q().lost()))
  tap("E")
  local t = untilTrue(6, function() return not api().isOnFoot() and not api().entryCam().busy() end)
  ok(t, "E: into the '%s'", tostring(api().getCarName()))
  wait(0.3)
  return os.clock()
end
function MODE.swap()
  local t0 = swap(false)
  T.log("SHOT heat_swap")
  local e = api().copsight.state()
  local info = api().wantedInfo()
  local t = toAndFro(40, function() return api().getWanted() == 0 end)
  noKeys()
  ok(st().swaps == 1 and saidN("They want the old one") == 1, "the swap counts: %d (%s)", st().swaps, tostring(st().swapRefused))
  T.log("RESULT ok time: got in with %.1f s of %.1f s done; lost them %.1f s later", e.lostFor, info.carSightLoseTime, t or -1)
end
function MODE.swapseen()
  swap(true)
  ok(st().swaps == 0, "a cop looking: no bonus (%s)", tostring(st().swapRefused))
end

-- 5 stars, the cops round your car: frames a second with a block 60 m on and without, three times
function MODE.fps()
  local spot = cityRoad()
  approach(spot, 60)
  cfg().roadBlockLife = 1e9
  stars(5, true)
  wait(20)
  local sum = { [true] = { 0, 0, 0 }, [false] = { 0, 0, 0 } }
  for k = 1, 6 do
    local on = k % 2 == 1
    -- (as the mod does it: two cops fewer with one)
    if on then
      local D = Q().deps()
      D.callOffFar(math.max(0, D.chasing() + 2 - cfg().starCops[5]), 0)
      put(spot)
    else Q().clearBlock("test") end
    wait(6)
    local t0, n, worst, last = os.clock(), 0, 0, os.clock()
    untilTrue(15, function() local t = os.clock(); worst = math.max(worst, t - last); last = t; n = n + 1 end)
    local c = sum[on]
    c[1], c[2], c[3] = c[1] + n, c[2] + os.clock() - t0, math.max(c[3], worst)
    local chasing = 0
    for _, x in ipairs(copsNow()) do if x.on then chasing = chasing + 1 end end
    T.log("%s: %.1f frames a second, longest %.0f ms, %d chasing, block %s", on and "with" or "without", n / (os.clock() - t0), worst * 1000, chasing, tostring(block() ~= nil))
  end
  local a, b = sum[true], sum[false]
  ok(a[1] / a[2] > 0.95 * b[1] / b[2], "5 stars: %.1f frames a second with a roadblock, %.1f without", a[1] / a[2], b[1] / b[2])
end

function MODE.tiers()
  if broken then cfg().heatTiers = false end
  approach(roadFor(), 100)
  stars(1)
  cfg().maxWanted = 5
  local txt = cfg().heatTierText
  for n = 2, 5 do
    wait(4.5)
    api().raiseWanted("Tested!")
    wait(3.6)
    T.log("SHOT heat_tier_%d", n)
    local want = n == 3 and not Q().blocksOn() and cfg().heatTierNoBlocks or txt[n]
    ok(saidN(want) == 1 and #want <= 30, "%d stars: '%s' %d times", n, want, saidN(want))
  end
end

function MODE.off()
  local c = cfg()
  c.heatTiers, c.heatLostText, c.heatSwap, c.roadBlocks, c.roadBlockFirst = false, false, false, false, 0
  if broken then c.heatTiers = true end
  local here, fwd = planPlace(0)
  H.CJ.placeCar(here, fwd)
  stars(3)
  untilTrue(8, function()
    if flat(T.carPos(), here) > 20 or T.carSpeed() < 12 then H.CJ.placeCar(here, fwd); Player.Car:GetICS().Velocity = fwd * 15 end
  end)
  ok(st().blocks == 0 and st().tiers == 0 and st().lost == 0 and st().swaps == 0, "off: %d blocks, %d tiers, %d lost lines", st().blocks, st().tiers, st().lost)
end

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.heat = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false, false
        H.placeOnOpenRoad(T)
        api().watchHud(function(text) hud[#hud + 1] = { text = tostring(text), at = os.clock() }; T.log("HUD '%s'", tostring(text)) end)
        co = coroutine.create(function()
          wait(1.0)
          local kept = {}
          for k, x in pairs(cfg()) do kept[k] = x end
          local city = string.lower(tostring(MMSTATE.CityName))
          if kept.roadBlockCities then kept.roadBlockCities = { [city] = true }; cfg().roadBlockCities = kept.roadBlockCities end
          for mode in (os.getenv("MODTOWN_TEST_TO") or "look"):gmatch("[^+]+") do
            broken = mode:sub(-2) == "_x"
            local name = broken and mode:sub(1, -3) or mode
            local flagMap, flagPov = name:find("_map") ~= nil, name:find("_pov") ~= nil
            name = name:gsub("_map", ""):gsub("_pov", "")
            T.log("heat: %s", mode)
            if F.ran then
              api().clearWanted("next")
              Q().clearBlock("next")
              F.intoCar()
              for k, x in pairs(kept) do cfg()[k] = x end
              Player.CamView:SetCam(Player.NearCam)
              H.placeOnOpenRoad(T)
              Q().reset()
              hud, fails = {}, 0
              wait(2)
            end
            F.ran = true
            if not MODE[name] then T.log("RESULT FAIL no mode '%s'", name) return end
            if flagMap then H.CJ.setMap(1) end
            if flagPov then Player.CamView:SetCam(Player.PovCam) end
            local good, err = pcall(MODE[name], mode)
            noKeys()
            if flagMap then H.CJ.setMap(0) end
            if not good and err ~= "stop" then fails = fails + 1; T.log("RESULT FAIL error: %s", tostring(err)) end
            local s = st()
            for w, n in pairs(s.no or {}) do T.log("no block: %s x%d", w, n) end
            for w, n in pairs(s.why) do T.log("block gone: %s x%d", w, n) end
            if Q().state().err then ok(false, "heat.lua error: %s", Q().state().err) end
            T.log("RESULT %s heat %s: %d failed; blocks %d, warned %d, passed %d, dropped %d, hit %d, traffic held %d; placing %.1f ms at most; %.3f ms a frame, %.1f worst", fails == 0 and "ok" or "FAIL",
                  mode, fails, s.blocks, s.warned, s.passed, s.dropped, s.hits, s.held, s.placeMs, s.ms / math.max(1, s.frames), s.msMax)
          end
        end)
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local good, err = coroutine.resume(co)
        if not good then T.log("RESULT FAIL error: %s", tostring(err)) end
        if coroutine.status(co) == "dead" then co = nil; T.log("KEYS release"); T.quit() end
      end },
  }
end

return F
