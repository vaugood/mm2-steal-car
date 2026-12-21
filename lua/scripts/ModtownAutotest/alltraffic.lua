-- Modtown Madness 2 autotest: every car in ambient traffic (all-traffic
-- branch; tools/make-player-traffic.ps1 -Set all). Registered from main.lua.
--
--   all_traffic [to=<model>,<model>,...]
--       Census: the Cruise table as the game read it (AIMAP.RaceData), the
--       whole pool's models (AIMAP:Vehicle(i), fixed at level load), the
--       vehicle data slots in use (aiVehicleManager.NumVehicleDatas: the
--       game has 32 and doesn't check) and the geometry table
--       (lvlInstance.GeomTableSize, 4096 slots). `AT census` line.
--       RESULT FAIL if the table has over 32 models, more vehicle data
--       than 32 is in use, a table model with an expected 3+ cars has none
--       in the pool, or a car wears a reward paint.
--       Shots: your car put 9 m behind one car of each of up to 6 of the
--       added models (chase camera), `at_<model>`.
--       Steals: for each model of `to=` (default per city below): your car
--       put 14 m behind the nearest car of it, real E out, the car held
--       (SetSpeedCap(0)), the ped put beside it, real E (the carjack): you
--       must drive that model in the traffic car's paint (`st_<model>`),
--       real UP 2.5 s must move it 4 m+ (`st_<model>_drive`); its trailer
--       (vpcentury: the player car has one) logged. A RESULT line per
--       model, FAIL if any steal fails.
--   to=none: census and shots only.

local F = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function env(n) return os.getenv(n) or "" end
local function ok(c) return c and "ok" or "FAIL" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function base(amb)
  local n = amb.Instance:GetName()
  return n and string.lower((tostring(n):gsub("_[Bb][Oo][Dd][Yy]$", ""):gsub("^([Vv][Pp].-)_[Aa][Mm][Bb]$", "%1"))) or "?"
end
local function city() return string.lower(tostring(MMSTATE and MMSTATE.CityName or "sf")) end
local function flatFwd(m)
  local f = m:GetRow(2)
  local l = math.sqrt(f.x * f.x + f.z * f.z)
  if l < 1e-4 then return v(0, 0, -1) end
  return v(-f.x / l, 0, -f.z / l)  -- cars face -Z
end

-- the stock models of each city's Cruise table (anything else in it was added)
local STOCK = {
  sf = { va_bus_f = 1, va_eurovan_f = 1, va_limo_f = 1, va_taxi_f = 1, va_wedelivertruck_f = 1, va_2siter_s = 1,
         va_compact_s = 1, va_diesels_s = 1, va_largesuv_s = 1, va_sedans_s = 1, va_smallsuv_s = 1 },
  london = { va_compact_s = 1, va_diesels_s = 1, va_largesuv_s = 1, va_sedans_s = 1, va_smallsuv_s = 1,
             va_2sitersport_l = 1, va_cooper_l = 1, va_eurocargo_l = 1, va_ultrasport_l = 1, va_euro_l = 1, va_ddbus_l = 1 },
}
-- the first reward paint of the cars that have one (tune/<car>.info Colors)
local REWARD = { vpcoop = 4, vpcab = 1, vpauditt = 4, vpdb7 = 4, vpbullet = 4, vp4x4 = 4, vpcoop2k = 4, vpddbus = 3,
                 vpdune = 4, vppanozgt = 4 }
local SHOTS = { "vpbus", "vpddbus", "vpcentury", "vppanoz@front", "vppanoz", "vp4x4", "vpford", "vppanozgt", "vpcoop2k", "vpdune",
                "vpvwcup", "va_pickup_f", "va_minivan_s", "va_cab_l" }
local STEALS = {
  sf = { "vpbus", "vpcentury", "vppanoz", "vp4x4", "vpford" },
  london = { "vpddbus", "vpcentury", "vpcoop2k", "va_cab_l" },
}

local S

-- Cars stacked on one spot (5 m grid): the ambients the game hasn't put on
-- a road (their matrix stays at the origin; reactions.lua's frozen pool),
-- per model, with the share of each model's cars that is placed.
local function stackCensus(label)
  local cells, top, total = {}, nil, {}
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb then
      local p = amb:GetMatrix():GetRow(3)
      local key = string.format("%d,%d", math.floor(p.x / 5), math.floor(p.z / 5))
      local c = cells[key] or { n = 0, models = {}, at = p }
      cells[key] = c
      c.n = c.n + 1
      local b = base(amb)
      c.models[b] = (c.models[b] or 0) + 1
      total[b] = (total[b] or 0) + 1
      if not top or c.n > top.n then top = c end
    end
  end
  if not top or top.n < 3 then T.log("AT stack (%s): none", label); return end
  local ms = {}
  for b, k in pairs(total) do ms[#ms + 1] = string.format("%s %d/%d", b, top.models[b] or 0, k) end
  table.sort(ms)
  T.log("AT stack (%s): %d of %d cars on one spot at %s (model: stacked/all): %s", label, top.n, AIMAP.NumAmbientVehicles,
        T.vecStr(top.at), table.concat(ms, ", "))
end

-------------------------------------------------------------------------------
-- census
-------------------------------------------------------------------------------
local function census()
  local stock = STOCK[city()] or {}
  local tab, chance, prev = {}, {}, 0
  pcall(function()
    local rd = AIMAP.RaceData
    for i = 0, rd.NumAmbientTypes - 1 do
      local t = rd:GetAmbientType(i)
      local name = string.lower(tostring(t.Name)):gsub("^(vp.-)_amb$", "%1")
      if not chance[name] then tab[#tab + 1] = name end
      chance[name] = (chance[name] or 0) + (t.SpawnChance - prev)
      prev = t.SpawnChance
    end
  end)
  local n, per, paints, reward, added = AIMAP.NumAmbientVehicles, {}, {}, {}, 0
  for i = 0, n - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb then
      local b = base(amb)
      per[b] = (per[b] or 0) + 1
      if amb.Instance.Flags ~= 0 and amb.Instance.CurrentRoom ~= 0 then S.live[b] = (S.live[b] or 0) + 1 end
      if not stock[b] then added = added + 1 end
      local var = amb.Instance.Variant
      paints[b] = paints[b] or {}
      paints[b][var] = (paints[b][var] or 0) + 1
      if REWARD[b] and var >= REWARD[b] then reward[#reward + 1] = string.format("#%d %s paint %d", i, b, var) end
    end
  end
  local parts, missing, models, addedModels = {}, {}, 0, 0
  for _, name in ipairs(tab) do
    local c = per[name] or 0
    local expect = chance[name] * n
    local vs = {}
    for var, k in pairs(paints[name] or {}) do vs[#vs + 1] = string.format("%d:%d", var, k) end
    table.sort(vs)
    parts[#parts + 1] = string.format("%s%s %d (%.1f expected, %d live) {%s}", name, stock[name] and "" or "*", c, expect, S.live[name] or 0, table.concat(vs, " "))
    if c > 0 then models = models + 1; if not stock[name] then addedModels = addedModels + 1 end end
    if c == 0 and expect >= 3 then missing[#missing + 1] = string.format("%s (%.1f expected)", name, expect) end
  end
  stackCensus("at the start")
  local datas, geoms = -1, -1
  S.datasGeoms = function() return datas, geoms end
  pcall(function() datas = aiVehicleManager.Instance.NumVehicleDatas end)
  pcall(function() geoms = lvlInstance.GeomTableSize end)
  T.log("AT census: %s, table %d models, %d of them in the pool of %d cars, %d added-model cars (%.1f %%), vehicle data slots used %d of 32, geometry table %d of 4096 | %s",
        city(), #tab, models, n, added, n > 0 and 100 * added / n or 0, datas, geoms, table.concat(parts, ", "))
  local okTab = #tab <= 32 and #tab > 0
  local okData = datas <= 32
  T.log("RESULT %sall_traffic census: %d models in the table (%s), %d vehicle data slots (%s), %d added models with cars, missing %s, reward paints %d%s",
        (okTab and okData and #missing == 0 and #reward == 0) and "" or "FAIL ",
        #tab, ok(okTab), datas, ok(okData), addedModels,
        #missing > 0 and table.concat(missing, ", ") or "none", #reward,
        #reward > 0 and (": " .. table.concat(reward, ", ", 1, math.min(#reward, 6))) or "")
  S.per = per
end

-------------------------------------------------------------------------------
-- helpers
-------------------------------------------------------------------------------
-- The game places only some 40 of its 300 ambient cars on the roads around
-- you; the rest wait stacked at the origin (AT stack) and are placed as you
-- move. findModel: the nearest placed car of a model not tried yet (live,
-- room ~= 0, holds only near you, so the callers check it once there).
local function live(amb) return amb.Instance.Flags ~= 0 and amb.Instance.CurrentRoom ~= 0 end
local function placed(amb)
  local p = amb:GetMatrix():GetRow(3)
  return math.abs(p.x) + math.abs(p.z) > 2
end
local function findModel(name, here)
  local best
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and not amb.InAccident and base(amb) == name and not S.used[i] and amb.Instance.Flags ~= 0 and placed(amb) then
      local d = flat(amb:GetMatrix():GetRow(3), here)
      if not best or d < best.d then best = { i = i, amb = amb, d = d, name = name } end
    end
  end
  return best
end

-- your car put `gap` m behind a traffic car, facing its way (chase camera);
-- front: `gap` m ahead of it, facing it (the camera sees its front)
local function behind(amb, gap, front)
  local m = amb:GetMatrix()
  local f = flatFwd(m)
  local p = m:GetRow(3) - f * (gap + amb.BackBumperDistance) + v(0, 0.6, 0)
  local a, b, d = m:GetRow(0), m:GetRow(1), m:GetRow(2)
  if front then
    -- (and a lane to its side: your car would hide it from the chase camera)
    local side = m:GetRow(0)
    p = m:GetRow(3) + f * (gap + amb.FrontBumperDistance) + v(side.x, 0, side.z) * 3.2 + v(0, 0.6, 0)
    a, d = a * -1, d * -1
  end
  Player.CamView:SetCam(Player.NearCam)
  Player.Car:GetICS():SetMatrix(Matrix34(a.x, a.y, a.z, b.x, b.y, b.z, d.x, d.y, d.z, p.x, p.y, p.z))
  pcall(function() Player.Car:GetICS():SetVelocity(v(0, 0, 0)) end)
end

local function carName() return tostring(Player.Car.CarDamage.Name):lower() end

-------------------------------------------------------------------------------
-- shots
-------------------------------------------------------------------------------
local function shotsTick(now)
  local s = S.shots
  if s.cur then s.cur.amb:SetSpeedCap(0) end  -- (each frame: the cap lasts a few AI updates)
  if not s.cur then
    while s.k <= #SHOTS and (s.taken >= 6 or (S.per[SHOTS[s.k]:gsub("@.*", "")] or 0) == 0) do s.k = s.k + 1 end
    if s.k > #SHOTS or s.taken >= 6 then S.phase = "steals"; return end
    local name, front = SHOTS[s.k]:match("^([^@]+)(@?%a*)$")
    front = front == "@front"
    s.k = s.k + 1
    local c = findModel(name, T.carPos())
    if not c then return end
    c.front = front
    s.cur, s.t0 = c, now
    c.amb:SetSpeedCap(0)  -- (held for the shot: it would drive out of it)
    behind(c.amb, front and 2 or 9, front)
    T.log("all_traffic: shot of #%d %s, paint %d, %.0f m off, %.1f m/s, active %s", c.i, name, c.amb.Instance.Variant, c.d,
          c.amb.Speed, tostring(c.amb.Instance.Flags ~= 0))
  elseif now - s.t0 > 0.5 and not s.cur.again and not live(s.cur.amb) then
    -- frozen (the pool): another car of that model, up to 8
    T.log("all_traffic: #%d %s isn't in the world (room 0 beside you): the next one", s.cur.i, s.cur.name)
    S.used[s.cur.i] = true
    s.probes = (s.probes or 0) + 1
    if s.probes < 8 then s.k = s.k - 1 else s.probes = 0 end
    s.cur = nil
  elseif now - s.t0 > 0.5 and not s.cur.again then
    s.probes = 0
    s.cur.amb:SetSpeedCap(0)
    s.cur.again = true
    behind(s.cur.amb, s.cur.front and 2 or 9, s.cur.front)  -- (again: it moved on while the world around it loaded)
  elseif now - s.t0 > 1.3 and not s.cur.shot then
    s.cur.shot = true
    T.log("all_traffic: your car %.1f m from the %s", T.carPos():Dist(s.cur.amb:GetMatrix():GetRow(3)), s.cur.name)
    T.log("SHOT at_%s%s", s.cur.name, s.cur.front and "_front" or "")
  elseif now - s.t0 > 2.5 then
    -- (the runner takes the shot a little after the SHOT line: stay till then)
    s.cur.amb:ClearSpeedCap()
    s.taken = s.taken + 1
    s.cur = nil
  end
end

-------------------------------------------------------------------------------
-- steals
-------------------------------------------------------------------------------
local function stealTick(now)
  local api = H.onfootApi()
  local s = S.steal
  if s.phase == "next" then
    s.k = s.k + 1
    local name = S.list[s.k]
    if not name then S.phase = "end"; return end
    s.r = s.r and s.r.name == name and s.r.probe or { name = name, tries = 0 }
    if api.isOnFoot() then T.log("KEYS tap E") end  -- (shouldn't be: back in some car first)
    local c = findModel(name, T.carPos())
    if not c then
      -- none placed now: hop to the placed car farthest from you (new cars
      -- are placed around you as you go, and in the first minute more of them
      -- each second), up to 20 times
      s.r.hops = (s.r.hops or 0) + 1
      local far
      for i = 0, AIMAP.NumAmbientVehicles - 1 do
        local amb = AIMAP:Vehicle(i)
        if amb and placed(amb) and not amb.InAccident then
          local d = flat(amb:GetMatrix():GetRow(3), T.carPos())
          if not far or d > far.d then far = { amb = amb, d = d } end
        end
      end
      if s.r.hops > 20 or not far then
        -- (which of the pool's cars the game places is its business: a model
        -- with a few cars may stay unplaced for minutes. Not a steal failure;
        -- the census checks the pool)
        s.r.why = string.format("none placed in traffic (%d hops, %d in the pool)", s.r.hops - 1, S.per[name] or 0)
        s.r.skip = (S.per[name] or 0) > 0
        s.phase = "result"
        return
      end
      behind(far.amb, 14)
      T.log("all_traffic: no %s placed near you: hop %d, %.0f m", name, s.r.hops, far.d)
      s.k = s.k - 1
      s.r.probe = s.r
      s.phase, s.t0 = "hop", now
      return
    end
    s.r.c = c
    S.used[c.i] = true
    behind(c.amb, 14)
    T.log("all_traffic: steal %s: traffic #%d, %.0f m off, %.1f m/s, paint %d, active %s", name, c.i, c.d, c.amb.Speed,
          c.amb.Instance.Variant, tostring(c.amb.Instance.Flags ~= 0))
    s.phase, s.t0 = "settle", now
  elseif s.phase == "hop" then
    if now - s.t0 > 2.0 then s.phase = "next" end
  elseif s.phase == "settle" then
    s.r.c.amb:SetSpeedCap(0)
    if now - s.t0 > 0.5 and not s.again then
      if not live(s.r.c.amb) then
        -- frozen (the pool): another car of that model, up to 8
        T.log("all_traffic: #%d %s isn't in the world (room 0 beside you): the next one", s.r.c.i, s.r.name)
        s.r.probes = (s.r.probes or 0) + 1
        if s.r.probes < 8 then s.k = s.k - 1; s.r.probe = { name = s.r.name, tries = 0, probes = s.r.probes } end
        s.phase = s.r.probes < 8 and "next" or "result"
        if s.phase == "result" then s.r.why = "no car of it in the world" end
        return
      end
      s.again = true; behind(s.r.c.amb, 14)
    end
    if now - s.t0 > 1.2 then s.again = nil; T.log("KEYS tap E"); s.phase, s.t0 = "out", now end
  elseif s.phase == "out" then
    s.r.c.amb:SetSpeedCap(0)
    if api.isOnFoot() then s.phase, s.t0 = "hold", now
    elseif now - s.t0 > 2.5 then s.t0 = now; T.log("KEYS tap E") end
  elseif s.phase == "hold" then
    local amb = s.r.c.amb
    amb:SetSpeedCap(0)
    if not live(amb) then s.r.why = "the car went (inactive)"; s.phase = "result"; return end
    if amb.Speed < 0.3 or now - s.t0 > 6 then
      local m = amb:GetMatrix()
      local side, half = m:GetRow(0), math.max(amb.LSideDistance, amb.RSideDistance)
      local spot = m:GetRow(3) - v(side.x, 0, side.z) * (half + 0.9)
      api.placePed(spot, math.atan(side.x, side.z))
      s.r.variant = amb.Instance.Variant
      s.r.size = string.format("%.1f x %.1f m", half * 2, amb.FrontBumperDistance + amb.BackBumperDistance)
      s.phase, s.t0 = "placed", now
    end
  elseif s.phase == "placed" then
    s.r.c.amb:SetSpeedCap(0)
    if now - s.t0 > 0.5 then
      s.r.tries = s.r.tries + 1
      T.log("KEYS tap E")
      s.phase, s.t0 = "jack", now
    end
  elseif s.phase == "jack" then
    local amb = s.r.c.amb
    if amb.Instance.Flags ~= 0 then amb:SetSpeedCap(0) end
    if not api.isOnFoot() then
      s.phase, s.t0 = "inside", now
    elseif now - s.t0 > 3.5 then
      if s.r.tries < 3 then s.phase, s.t0 = "hold", now
      else s.r.why = "E didn't take it"; s.phase = "result" end
    end
  elseif s.phase == "inside" then
    if now - s.t0 > 1.2 then
      s.r.car = carName()
      s.r.carVariant = Player.Car.Instance.Variant
      local tr = nil
      pcall(function() tr = Player.Car.Trailer end)
      s.r.trailer = tr ~= nil
      pcall(function() if tr then s.r.trailerAt = T.vecStr(tr:GetICS():GetPosition()) end end)
      T.log("all_traffic: driving '%s' paint %s (traffic paint %s), mass %.0f, size %s, trailer %s%s", s.r.car,
            tostring(s.r.carVariant), tostring(s.r.variant), Player.Car.CarSim.Mass, T.vecStr(Player.Car.CarSim.Size),
            tostring(s.r.trailer), s.r.trailerAt and (" at " .. s.r.trailerAt) or "")
      T.log("SHOT st_%s", s.r.name)
      s.phase, s.t0 = "drive", now
    end
  elseif s.phase == "drive" then
    if not s.r.from and now - s.t0 > 0.5 then
      s.r.from = T.carPos()
      T.log("KEYS down UP")
    elseif s.r.from and now - s.t0 > 3.0 then
      T.log("KEYS up UP")
      s.r.moved = T.carPos():Dist(s.r.from)
      local up = Player.Car:GetICS():GetMatrix():GetRow(1).y
      s.r.up = up
      T.log("SHOT st_%s_drive", s.r.name)
      s.phase, s.t0 = "brake", now
    end
  elseif s.phase == "brake" then
    if not s.braking then s.braking = true; T.log("KEYS down DOWN") end
    if now - s.t0 > 1.2 then s.braking = nil; T.log("KEYS up DOWN"); s.phase = "result" end
  elseif s.phase == "result" then
    local r = s.r
    local okModel = r.car ~= nil and r.car == r.name
    local okPaint = r.carVariant ~= nil and r.carVariant == r.variant
    local okDrive = (r.moved or 0) > 4 and (r.up or 1) > 0.7
    local good = okModel and okPaint and okDrive
    if r.skip then
      T.log("RESULT SKIP all_traffic steal %s: %s", r.name, r.why)
      S.done[#S.done + 1] = r.name .. " skipped"
      s.phase = "next"
      return
    end
    if not good then S.fails = S.fails + 1 end
    T.log("RESULT %sall_traffic steal %s: %s, size %s, with real E (%s, car '%s'), paint %s = traffic's %s (%s), drove %.1f m with real UP, up %.2f (%s), trailer %s%s",
          good and "" or "FAIL ", r.name, r.c and string.format("#%d", r.c.i) or "-", tostring(r.size), ok(okModel), tostring(r.car),
          tostring(r.carVariant), tostring(r.variant), ok(okPaint), r.moved or 0, r.up or -1, ok(okDrive), tostring(r.trailer),
          r.why and (": " .. r.why) or "")
    S.done[#S.done + 1] = r.name .. (good and " ok" or " FAIL")
    s.phase = "next"
  end
end

-------------------------------------------------------------------------------
-- the scenario
-------------------------------------------------------------------------------
local function allTraffic()
  return {
    { at = 30, run = function(T)
        S = { used = {}, fails = 0, done = {}, frames = 0, live = {} }
        H.placeOnOpenRoad(T)
        census()
        local to = env("MODTOWN_TEST_TO")
        S.list = {}
        if to ~= "none" then
          if to ~= "" then for m in to:gmatch("[^,]+") do S.list[#S.list + 1] = m:lower() end
          else S.list = STEALS[city()] or STEALS.sf end
        end
        S.shots = { k = 1, taken = 0 }
        S.steal = { k = 0, phase = "next" }
        S.phase = "shots"
        S.t0, S.f0 = os.clock(), 30
      end },
    { from = 31, to = 1e9, each = function(T, f)
        if not S or S.phase == "done" then return end
        local now = os.clock()
        if S.phase == "shots" then shotsTick(now)
        elseif S.phase == "steals" then stealTick(now)
        elseif S.phase == "end" then
          if not S.tEnd then
            S.tEnd = now
            stackCensus("at the end")
            T.log("all_traffic: %.1f fps over the run, Lua memory %.0f kB", (f - S.f0) / (now - S.t0), collectgarbage("count"))
            local okN = 0
            for _, d in ipairs(S.done) do if d:match(" ok$") then okN = okN + 1 end end
            -- (no failure, and at least 2 models stolen: unplaced ones are skipped)
            T.log("RESULT %sall_traffic steals: %d of %d failed, %d ok (%s)", (S.fails == 0 and okN >= math.min(2, #S.list)) and "" or "FAIL ", S.fails, #S.list, okN,
                  table.concat(S.done, ", "))
          elseif now - S.tEnd > 1.5 then
            S.phase = "done"
            T.quit()
          end
        end
      end },
    { at = 60 * 280, run = function(T) T.log("RESULT FAIL all_traffic: out of time (phase %s)", tostring(S and S.phase)) end },
    { at = 60 * 280 + 60, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.all_traffic = allTraffic()
end

return F
