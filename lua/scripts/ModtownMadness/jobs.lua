-- Modtown Madness 2: car-theft orders (car-jobs branch).
--
-- A garage in each city posts an order for a car type that drives in the
-- city's traffic ("Order: bring a taxi"). Steal one (the carjack / get-in
-- flow), drive it to the garage and stop inside its zone: it's delivered.
-- You get out at the garage (the car stays parked in the bay and is put
-- away once you've gone off in another car), the payout (less the car's
-- damage) goes on a running total kept for the whole game session (also
-- across level loads: main.lua's serialize / deserialize), and after a few
-- seconds the next order is posted. While you're wanted the garage won't
-- take it ("Lose the cops first").
--
-- On screen, with what the game and hook offer (docs/lua-api-notes.md,
-- "Car jobs"):
--   * the game's HUD messages: the order, the delivery and its pay, refusals
--     (line 1, mmHUD:SetMessage);
--   * the HUD's second line, while you're not wanted (the wanted stars use
--     it then): what's wanted and where the garage is, "Taxi to garage:
--     420 m, ahead left" (relative to the camera), or the total between
--     orders;
--   * the garage as a triangle on the HUD map (when the map is shown),
--     drawn with the map's own DrawIcon from the hook's onRenderHudmap.
-- (The race HUD's 3D arrow, mmHUD.Arrow:SetInterest, takes a point in
-- Cruise but nothing is drawn; ImGui overlays only draw while the F10 menu
-- is open: not used.)
--
-- main.lua calls init (each level), update (each frame, in the normal
-- flow), stop (level end), renderMap (hook onRenderHudmap) and
-- save/loadSession, and hands in what it owns through `H` (onStateBegin).

local J = {}

local cfg, log, H
-- for the whole game session: the running total (main.lua serializes it
-- across the Lua reload at each level end)
local session = { cash = 0, delivered = 0, refused = 0, wrongCar = 0, last = nil }
-- this level
local S = nil

local function v(x, y, z) return Vector3(x, y, z) end
local function flatDist(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function on() return cfg and cfg.carJobs and true or false end

local function cityName() return string.lower(tostring(MMSTATE and MMSTATE.CityName or "")) end

local function trafficBasename(amb)
  local name = amb.Instance:GetName()
  return name and string.lower((name:gsub("_[Bb][Oo][Dd][Yy]$", ""))) or nil
end

local function label(model)
  local l = cfg.carJobModels and cfg.carJobModels[model]
  return l or tostring(model)
end

local function capital(s) return s:sub(1, 1):upper() .. s:sub(2) end

local function basePay(model)
  local p = cfg.carJobPay or {}
  return p[model] or p.default or 1000
end

local function money(n) return string.format("$%d", math.floor(n + 0.5)) end

local function hud(text, seconds)
  if H and H.hud then H.hud(text, seconds or 3.0) end
  if S then S.lastText, S.lastTextAt = text, S.t end
end

-- the garages of this city: { pos = Vector3 (the kerb, where the car
-- stops), fwd (along the road), walk (the pavement), name }. Each config
-- point is snapped to the nearest kerb (main.lua's respawn kerb finder:
-- between the outer lane and the pavement, away from junctions, flat
-- enough, on the city's top surface), once per level.
local function garagesHere()
  if S and S.garages and S.garagesCity == cityName() then return S.garages end
  local list = {}
  local t = cfg.carJobGarages and cfg.carJobGarages[cityName()]
  for _, g in ipairs(t or {}) do
    local x, z = g[1], g[2]
    -- (no long vertical probe for the height: in sf some 100 m+ probes
    -- corrupt memory and crash the game, docs/lua-api-notes.md; the kerb
    -- finder's AI-map points carry their own height)
    local p = v(x, g.y or 0, z)
    local spot = (g.snap ~= false and H.kerbSpot) and H.kerbSpot(p) or nil
    local e = { name = g.name or g[3] or "garage", anchor = p }
    if spot then
      e.pos, e.fwd, e.walk = spot.kerb, spot.fwd, spot.walk
      local gy = PHYS:Collide(e.pos + v(0, 3, 0), e.pos - v(0, 6, 0))
      if gy then e.pos = v(e.pos.x, gy.Point.y, e.pos.z) end
    else
      e.pos = p
    end
    log("car jobs: garage '%s' at %.1f, %.1f, %.1f (config %.1f, %.1f%s)", e.name, e.pos.x, e.pos.y, e.pos.z, x, z,
        spot and string.format(", snapped %.1f m to the kerb", flatDist(e.pos, p)) or "")
    list[#list + 1] = e
  end
  if S then S.garages, S.garagesCity = list, cityName() end
  return list
end

-------------------------------------------------------------------------------
-- the HUD's second line
-------------------------------------------------------------------------------
-- where `p` is from the camera: "ahead", "ahead left", .. (8 sectors)
local SECTORS = { "ahead", "ahead right", "right", "behind right", "behind", "behind left", "left", "ahead left" }
local function direction(p)
  local ok, f, r, c = pcall(function()
    local m = Player.CamView.CurrentCamera:GetMatrix()
    local back = m:GetRow(2)
    return v(-back.x, 0, -back.z), v(m.m00, 0, m.m02), m:GetRow(3)
  end)
  if not ok or not f or (f.x * f.x + f.z * f.z) < 1e-4 then return nil end
  local dx, dz = p.x - c.x, p.z - c.z
  local ang = math.atan(dx * r.x + dz * r.z, dx * f.x + dz * f.z) -- 0 ahead, + right
  if S then S.angle = ang end
  local k = math.floor((ang / (2 * math.pi) * 8 + 0.5)) % 8
  return SECTORS[k + 1]
end

local function lineText(here)
  local o = S.order
  if not o then
    if session.delivered == 0 then return "" end
    return string.format("Cash %s (%d delivered)", money(session.cash), session.delivered)
  end
  local d = flatDist(here, o.garage.pos)
  if d < (cfg.carJobRadius or 6) then return string.format("%s: you're at the %s", capital(o.label), o.garage.name) end
  local dir = direction(o.garage.pos)
  return string.format("%s: %s %.0f m%s", capital(o.label), o.garage.name, d, dir and (" " .. dir) or "")
end

-- refreshed every carJobLineRefresh s (a line-1 message blanks it), only
-- while you're not wanted: then the stars have the line
local function updateLine(dt, here)
  if not cfg.carJobHudLine then return end
  S.lineIn = (S.lineIn or 0) - dt
  if S.lineIn > 0 then return end
  S.lineIn = cfg.carJobLineRefresh or 0.5
  if H.wanted() > 0 then S.line = nil return end
  local text = lineText(here)
  if text == "" and (S.line or "") == "" then return end
  pcall(function() Player.HUD:SetMessage2(text) end)
  S.line = text
end

-------------------------------------------------------------------------------
-- orders
-------------------------------------------------------------------------------
-- models of the city's traffic right now that an order can name: labelled
-- in carJobModels, and drivable (the player tuning exists)
local function modelsInTraffic()
  local seen, list = {}, {}
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 then
      local b = trafficBasename(amb)
      if b and cfg.carJobModels and cfg.carJobModels[b] then
        if not seen[b] then
          seen[b] = 0
          if not H.canDrive or H.canDrive(b) then list[#list + 1] = b end
        end
        seen[b] = seen[b] + 1
      end
    end
  end
  table.sort(list)
  return list, seen
end

local function postOrder(model, why)
  local garages = garagesHere()
  if #garages == 0 then
    if not S.noGarageLogged then log("car jobs: no garage for city '%s'", cityName()); S.noGarageLogged = true end
    return false
  end
  local list, seen = modelsInTraffic()
  if not model then
    -- not the one just delivered, if there's a choice
    local pick = {}
    for _, m in ipairs(list) do
      if m ~= S.lastModel or #list == 1 then pick[#pick + 1] = m end
    end
    if #pick == 0 then return false end
    model = pick[math.random(#pick)]
  end
  local g = garages[math.random(#garages)]
  S.orders = S.orders + 1
  S.order = { model = model, label = label(model), pay = basePay(model), garage = g, n = S.orders,
              postedAt = S.t, inTraffic = seen[model] or 0 }
  S.zone = { inside = false, still = 0, warned = false, refusedAt = nil }
  S.lineIn = 0
  log("car jobs: order #%d (%s): a %s ('%s', %d in traffic) to the %s at %.1f, %.1f, pays %s",
      S.orders, why or "new", S.order.label, model, S.order.inTraffic, g.name, g.pos.x, g.pos.z, money(S.order.pay))
  hud(string.format("New order: a %s (%s)", S.order.label, money(S.order.pay)), cfg.carJobMessageTime or 4.0)
  return true
end

-- the car you're driving: damage 0..1
local function carDamage()
  local d = Player.Car.CarDamage
  local max = d.MaxDamage
  if not max or max <= 0 then return 0 end
  return math.max(0, math.min(1, d.DamageAmount / max))
end

local function deliver()
  local o = S.order
  local dmg = carDamage()
  local cut = math.min(o.pay, math.floor(o.pay * dmg * (cfg.carJobDamageCut or 1.0) + 0.5))
  local pay = o.pay - cut
  session.cash = session.cash + pay
  session.delivered = session.delivered + 1
  session.last = { n = o.n, model = o.model, label = o.label, base = o.pay, damage = dmg, cut = cut, pay = pay,
                   total = session.cash, garage = o.garage.name, city = cityName() }
  S.stats.delivered = S.stats.delivered + 1
  log("car jobs: delivered order #%d: %s ('%s'), damage %.0f %%, base %s - %s = %s; total %s (%d delivered)",
      o.n, o.label, o.model, dmg * 100, money(o.pay), money(cut), money(pay), money(session.cash), session.delivered)
  -- you get out at the garage; the car stays in the bay (spent)
  local pos = Player.Car.Instance:GetMatrix():GetRow(3)
  local out = H.exitCar and H.exitCar()
  if not out then log("car jobs: couldn't get you out of the car (%.1f m/s)", H.carSpeed and H.carSpeed() or -1) end
  S.spent = { pos = pos, model = o.model, switches = H.switches and H.switches() or 0 }
  S.lastModel = o.model
  S.order = nil
  S.nextIn = cfg.carJobNextDelay or 4.0
  S.lineIn = 0
  if cut > 0 then
    hud(string.format("Delivered! %s (-%s damage)", money(pay), money(cut)), cfg.carJobMessageTime or 4.0)
  else
    hud(string.format("Delivered! %s", money(pay)), cfg.carJobMessageTime or 4.0)
  end
end

-- The delivered car, once you've taken another (it's a stand-in then), is
-- put away when you're carJobClearDistance from it.
local function updateSpent(here)
  local sp = S.spent
  if not sp then return end
  local now = H.switches and H.switches() or 0
  if now == sp.switches then return end
  if not sp.entry then
    for _, e in ipairs(H.parked and H.parked() or {}) do
      if e.basename == sp.model and e.car:GetICS():GetPosition():Dist(sp.pos) < 8 then sp.entry = e break end
    end
    if not sp.entry then S.spent = nil return end -- (a respawn rebuilt it: gone already)
  end
  local p = sp.entry.car:GetICS():GetPosition()
  if flatDist(p, here) > (cfg.carJobClearDistance or 40) then
    if H.removeParked then H.removeParked(sp.entry) end
    S.stats.putAway = S.stats.putAway + 1
    log("car jobs: delivered '%s' put away (you're %.0f m off)", sp.model, flatDist(p, here))
    S.spent = nil
  end
end

-- in the zone: deliver, or say why not
local function updateZone(dt, here, onFoot)
  local o = S.order
  local z = S.zone
  local g = o.garage
  local inside = not onFoot and flatDist(here, g.pos) < (cfg.carJobRadius or 6) and math.abs(here.y - g.pos.y) < 4
  if inside ~= z.inside then
    z.inside, z.still, z.warned = inside, 0, false
    if inside then log("car jobs: in the zone of the %s in '%s'", g.name, tostring(H.carModel())) end
  end
  if not inside then return end
  local speed = H.carSpeed and H.carSpeed() or 0
  if speed < (cfg.carJobStopSpeed or 0.6) then z.still = z.still + dt else z.still = 0 end
  if z.still < (cfg.carJobStopTime or 1.0) then return end
  local model = string.lower(tostring(H.carModel()))
  local spent = S.spent and S.spent.switches == (H.switches and H.switches() or 0)
  if model ~= o.model then
    if not z.warned then
      z.warned = true
      session.wrongCar = session.wrongCar + 1
      S.stats.wrongCar = S.stats.wrongCar + 1
      log("car jobs: wrong car '%s' (the order is '%s')", model, o.model)
      hud(string.format("Wrong car: they want a %s", o.label), 3.0)
    end
  elseif spent then
    if not z.warned then
      z.warned = true
      log("car jobs: that car was delivered already")
      hud("Already delivered: bring another", 3.0)
    end
  elseif H.wanted() > 0 then
    if not z.refusedAt or S.t - z.refusedAt >= (cfg.carJobRefuseRepeat or 4.0) then
      z.refusedAt = S.t
      session.refused = session.refused + 1
      S.stats.refused = S.stats.refused + 1
      log("car jobs: refused, wanted %d", H.wanted())
      hud(cfg.carJobRefuseText or "Lose the cops first", 3.0)
    end
  else
    deliver()
  end
end

-------------------------------------------------------------------------------
-- module interface (main.lua)
-------------------------------------------------------------------------------
function J.init(config, logger, hooks)
  cfg, log, H = config, logger, hooks
  S = { t = 0, orders = 0, order = nil, nextIn = cfg.carJobFirstDelay or 3.0, spent = nil, lastModel = nil,
        stats = { refused = 0, putAway = 0, delivered = 0, wrongCar = 0, mapDraws = 0 }, active = false }
end

function J.update(dt)
  if not S then return end
  if not on() then
    if S.active then
      -- switched off: take the line back, drop the order
      S.active, S.order = false, nil
      if (S.line or "") ~= "" and H.wanted() == 0 then pcall(function() Player.HUD:SetMessage2("") end) end
      S.line = nil
    end
    return
  end
  S.active = true
  S.t = S.t + dt
  local here = H.playerPos()
  if not here then return end
  updateSpent(here)
  if not S.order then
    S.nextIn = S.nextIn - dt
    if S.nextIn <= 0 and not postOrder(nil) then S.nextIn = 2.0 end -- (no traffic yet: again shortly)
  end
  if S.order then updateZone(dt, here, H.onFoot()) end
  updateLine(dt, here)
end

function J.stop()
  S = nil
end

-- the garage on the HUD map: from the hook's onRenderHudmap (called while
-- the map draws, after the player's icon), with the map's own DrawIcon (a
-- triangle in one of its icon colours, the hook's HudmapIconColors).
-- (Not RegisterOpponents: with opponents registered the hook's
-- DrawOpponents reads AIMAP:Opponent(i), which Cruise doesn't have: the
-- game froze as soon as the map was shown.)
local mapMtx = nil
function J.renderMap()
  if not S or not on() or not cfg.carJobMapIcon or not S.order then return end
  local ok, err = pcall(function()
    local g = S.order.garage.pos
    if not mapMtx then mapMtx = Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0) end
    mapMtx.m30, mapMtx.m31, mapMtx.m32 = g.x, g.y, g.z
    Player.HUD.Map:DrawIcon(cfg.carJobMapIconIndex or 3, mapMtx)
    S.stats.mapDraws = S.stats.mapDraws + 1
  end)
  if not ok and not S.mapErr then S.mapErr = tostring(err); log("car jobs: HUD map icon: %s", S.mapErr) end
end

-- the session total across the Lua reload at each level end (main.lua's
-- serialize / deserialize: the hook keeps it for the game's lifetime)
function J.saveSession()
  return { cash = session.cash, delivered = session.delivered, refused = session.refused, wrongCar = session.wrongCar }
end
function J.loadSession(d)
  if type(d) ~= "table" then return end
  session.cash = tonumber(d.cash) or session.cash
  session.delivered = tonumber(d.delivered) or session.delivered
  session.refused = tonumber(d.refused) or session.refused
  session.wrongCar = tonumber(d.wrongCar) or session.wrongCar
end

-------------------------------------------------------------------------------
-- tests and other mods
-------------------------------------------------------------------------------
-- the order now (or nil): { model, label, pay, garage = { pos, fwd, name }, n }
function J.order() return S and S.order end
function J.session() return session end
function J.state()
  if not S then return nil end
  return { order = S.order, zone = S.zone, spent = S.spent, stats = S.stats, nextIn = S.nextIn, line = S.line,
           lastText = S.lastText, mapErr = S.mapErr, angle = S.angle }
end
-- tests: post an order for `model` now (nil: a random one from traffic)
function J.postOrder(model)
  if not S then return false end
  return postOrder(model, "test")
end
-- tests: replace this city's garages with one at pos (snapped to a kerb if `snap`)
function J.setGarage(pos, name, snap)
  cfg.carJobGarages = cfg.carJobGarages or {}
  cfg.carJobGarages[cityName()] = { { pos.x, pos.z, y = pos.y, name = name or "garage", snap = snap or false } }
  if S then S.garages = nil end
  local g = garagesHere()[1]
  if S and S.order then S.order.garage = g end
  return g
end
function J.garages() return garagesHere() end
function J.modelsInTraffic() return modelsInTraffic() end

return J
