-- Modtown Madness 2 autotest: the garage's shop (garage-shop branch; the
-- mod's shop.lua). Registered from main.lua.
--
--   garage_shop [to=off]
--       Real U / N / E / UP / DOWN / P keys at the city's first garage (sf
--       docks, London Mall). Memory-only career (no file), job offers off,
--       no cops sent (alertRange 0), no busts or escapes.
--       Repair: the car at the garage's kerb with 90 % damage (AddDamage, past MedDamage:
--       the game's own: engine smoke): the hint "Repair $X: $Y short" ($0) (shot
--       gs_repair_hint), U with $0 refused (gs_repair_nocash), U with
--       $10000: damage 0, the price paid, repairs 1 (gs_repaired), U again
--       "Nothing to repair", U while driving off at 2+ m/s refused.
--       Respray: 2 stars at the garage, N at once refused ("They saw you",
--       gs_respray_seen), N after shopResprayUnseen: 1 star, the next paint
--       (gs_respray), N again: no stars, lostBy "respray", not an escape.
--       Buying: out with E, the offer "U: New Beetle $2000 of $10000"
--       (gs_offer), U while wanted refused, N x3 -> "Mustang GT $4500"
--       (gs_offer4), U with $1000 refused (gs_buy_nocash), U with $10000:
--       the player car is a vpmustang99 at the garage kerb, parked, your
--       old car left parked, no crime, no car stolen (gs_bought, the camera
--       turned to it; gs_bought_top from above), E gets you in, UP drives it (gs_driving). The stats
--       key P: page 5 "Repairs 1  cars bought 1  resprays 2" (gs_stats5).
--   to=off: cfg.shop false, the control: must FAIL.

local F = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function shop() return require("scripts/ModtownMadness/shop") end
local function jobs() return require("scripts/ModtownMadness/jobs") end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function ok(c) return c and "ok" or "FAIL" end
local function tap(k) T.log("KEYS tap %s", k) end
local function st() return shop().stats() end
local function text() local s = shop().state(); return tostring(s and s.lastText) end
local function cash(n) persist().data().cash = n end
local function dmg()
  local d = Player.Car.CarDamage
  return d.DamageAmount, d.MaxDamage, d.MedDamage
end

local G = nil

-- the car at the garage's kerb spot; reset: its physics put there too
-- (vehCar:Reset at the spot, as the mod's placeRebuiltCar), so it isn't
-- swept from where it was driven to (London: the car drifted off 69 m)
local function placeAtGarage(reset)
  local g = G.g
  local _, d = H.CJ.approachLine(g)
  if reset then
    local sim = Player.Car.CarSim
    local r = sim.ResetPosition
    local keep = Vector3(r.x, r.y, r.z)
    sim.ResetPosition = g.pos + Vector3(0, 0.6, 0)
    Player.Car:Reset()
    sim.ResetPosition = keep
  end
  H.CJ.placeCar(g.pos, d)
  G.dir = d
  G.placedAt = T.carPos()
end

-- where the car is while it waits (it must stay at the garage); the
-- runner does steps in order, so this runs in pieces between the key steps
local function watchCar(T, f)
  if not G.placedAt then return end
  if not G.handbrake then G.handbrake = true; T.log("KEYS down SPACE") end
  local p = T.carPos()
  -- (sf docks: a car in the kerb lane shoved it 27 m off once; put it back)
  if flat(p, G.placedAt) > 4 and f < 1060 then
    G.pushed = (G.pushed or 0) + 1
    T.log("the car was pushed %.1f m off at %.2f m/s: put back (%d)", flat(p, G.placedAt), T.carSpeed(), G.pushed)
    placeAtGarage(true)
    return
  end
  if f % 60 ~= 0 then return end
  T.log("waiting at the garage: car %.1f m from where it was put, %.2f m/s, %.1f m from the kerb spot",
        flat(p, G.placedAt), T.carSpeed(), flat(p, G.g.pos))
end

local function steps()
  return {
    { at = 30, run = function(T)
        local g = jobs().garages()[1]
        if not g then T.log("RESULT FAIL no garage in this city"); return end
        G.g = g
        placeAtGarage()
        -- what the game calls the cars for sale, and their paints
        H.modCfg.upgrades = false  -- (they come before the cars: gta_money to=shop)
        for i, c in ipairs(H.modCfg.shopCars or {}) do
          local desc, colors = "?", "?"
          pcall(function()
            local info = VehicleList:GetVehicleInfo(c[1])
            desc, colors = tostring(info.Description), tostring(info.Colors)
          end)
          T.log("for sale %d: %s '%s': game name '%s', colors '%s' (%s paints by the mod)", i, c[1], c[2], desc, colors,
                tostring(shop().paints(c[1])))
        end
        local d = Player.Car.CarDamage
        pcall(function() d:AddDamage(d.MaxDamage * 0.9) end)
        local a, m, md = dmg()
        G.damage = m > 0 and 100 * a / m or 0
        T.log("car '%s' at the '%s' garage (%.1f m from its kerb): damage %.1f of %.1f (med %.1f), paints %s",
              tostring(Player.Car.CarDamage.Name), g.name, flat(T.carPos(), g.pos), a, m, md,
              tostring(shop().paints(api().getCarName())))
      end },
    { at = 150, run = function(T)
        local t = text()
        T.log("RESULT %s repair hint '%s' (want 'Repair $%d: .. short' for %.1f %%)", ok(t:find(string.format("^Repair %%$%d: %%$%%d+ short$", shop().repairPrice(G.damage)))), t,
              shop().repairPrice(G.damage), G.damage)
        T.log("SHOT gs_repair_hint")
        cash(0)
        G.s0 = { refusedCash = st().refusedCash }
      end },
    { at = 170, run = function(T) tap("U") end },
    { at = 210, run = function(T)
        local t = text()
        T.log("RESULT %s U with $0: refused %d (was %d) '%s', damage %.1f", ok(st().refusedCash == G.s0.refusedCash + 1
              and t:find("^Not enough: %$%d+ short$")), st().refusedCash, G.s0.refusedCash, t, (dmg()))
        T.log("SHOT gs_repair_nocash")
        cash(10000)
        G.price = shop().repairPrice()
        G.repairs0 = st().repairs
      end },
    { at = 230, run = function(T) tap("U") end },
    { at = 270, run = function(T)
        local a = dmg()
        local d = persist().data()
        local r = st().lastRepair or {}
        T.log("RESULT %s repaired: repairs %d (was %d), damage %.1f -> %.1f, paid $%d (want $%d), cash %d, career repairs %d, '%s'",
              ok(st().repairs == G.repairs0 + 1 and a < 0.5 and d.cash == 10000 - G.price and d.repairs >= 1
                 and text():find("^Repaired: %-%$")),
              st().repairs, G.repairs0, r.damage or -1, a, r.cost or -1, G.price, d.cash, d.repairs, text())
        T.log("SHOT gs_repaired")
        G.s0.noDamage = st().refusedNoDamage
      end },
    { at = 290, run = function(T) tap("U") end },
    { at = 330, run = function(T)
        T.log("RESULT %s U with nothing to repair: refused %d '%s'", ok(st().refusedNoDamage == G.s0.noDamage + 1
              and text() == "Nothing to repair"), st().refusedNoDamage, text())
        local d = Player.Car.CarDamage
        pcall(function() d:AddDamage(d.MaxDamage * 0.1) end)
        G.s0.speed = st().refusedSpeed
        T.log("KEYS down UP")
      end },
    -- U while driving off
    { from = 331, to = 420, each = function(T, f)
        if G.movingTap or T.carSpeed() < 2.5 then return end
        G.movingTap = T.carSpeed()
        tap("U")
      end },
    { at = 420, run = function(T) T.log("KEYS up UP"); T.log("KEYS down DOWN") end },
    { from = 430, to = 520, each = function(T, f)
        if not G.stopped and T.carSpeed() < 0.3 then G.stopped = f; T.log("KEYS up DOWN") end
      end },
    { at = 525, run = function(T)
        if not G.stopped then T.log("KEYS release") end
        T.log("RESULT %s U at %.1f m/s: refused %d (was %d) '%s'", ok(G.movingTap and st().refusedSpeed == G.s0.speed + 1),
              G.movingTap or -1, st().refusedSpeed, G.s0.speed, text())
        -- respray: back at the garage, 2 stars
        placeAtGarage(true)
        api().raiseWanted("test")
        api().raiseWanted("test")
        G.stars = api().getWanted()
        G.s0.seen = st().refusedSeen
        G.escapes0 = persist().data().escapes
        local ok2, v0 = pcall(function() return Player.Car.Instance.Variant end)
        G.variant0 = ok2 and v0 or nil
        T.log("wanted %d at the garage, paint %s", G.stars, tostring(G.variant0))
      end },
    { from = 530, to = 558, each = function(T, f) watchCar(T, f) end },
    { at = 560, run = function(T) tap("N") end },
    { from = 561, to = 598, each = function(T, f) watchCar(T, f) end },
    { at = 600, run = function(T)
        local wi = api().wantedInfo()
        T.log("RESULT %s N just after getting wanted: refused %d (was %d) '%s', wanted %d (sight %s, calm %.1f s)",
              ok(st().refusedSeen == G.s0.seen + 1 and text():find("^They saw you") and api().getWanted() == G.stars),
              st().refusedSeen, G.s0.seen, text(), api().getWanted(), tostring(wi.sight), wi.calmFor or -1)
        T.log("SHOT gs_respray_seen")
        G.resprays0 = st().resprays
      end },
    { from = 601, to = 1078, each = function(T, f) watchCar(T, f) end },
    { at = 1080, run = function(T)
        local wi = api().wantedInfo()
        T.log("before the respray: sight %s, calm %.1f s", tostring(wi.sight), wi.calmFor or -1)
        tap("N")
      end },
    { at = 1120, run = function(T)
        local r = st().lastRespray or {}
        local d = persist().data()
        local paintOk = (r.paints or 0) <= 1 or (r.after ~= nil and r.after ~= r.before)
        T.log("RESULT %s respray: resprays %d (was %d), stars %d -> %d, paint %s -> %s of %s, unseen %.1f s, cash %d, '%s'",
              ok(st().resprays == G.resprays0 + 1 and api().getWanted() == G.stars - 1 and paintOk and d.resprays >= 1),
              st().resprays, G.resprays0, G.stars, api().getWanted(), tostring(r.before), tostring(r.after), tostring(r.paints),
              r.unseen or -1, d.cash, tostring(r.left))
        T.log("SHOT gs_respray")
      end },
    { at = 1160, run = function(T) tap("N") end },
    { at = 1200, run = function(T)
        local d = persist().data()
        local lost = api().wantedInfo().lostBy
        T.log("RESULT %s second respray: resprays %d, wanted %d, lostBy %s, escapes %d (was %d)",
              ok(st().resprays == G.resprays0 + 2 and api().getWanted() == 0 and lost == "respray" and d.escapes == G.escapes0),
              st().resprays, api().getWanted(), tostring(lost), d.escapes, G.escapes0)
        T.log("SHOT gs_respray_clean")
      end },
    { at = 1235, run = function(T) T.log("KEYS up SPACE") end },
    -- buying: out of the car
    { at = 1250, run = function(T) tap("E") end },
    { at = 1300, run = function(T)
        T.log("RESULT %s out of the car with E: on foot %s", ok(api().isOnFoot()), tostring(api().isOnFoot()))
      end },
    { at = 1400, run = function(T)
        local t = text()
        T.log("RESULT %s offer on arrival '%s' (want 'U: New Beetle $2000 of $..')", ok(t:find("^U: New Beetle %$2000 of %$%d+$")), t)
        T.log("SHOT gs_offer")
      end },
    { at = 1410, run = function(T)
        api().raiseWanted("test")
        G.s0.wanted = st().refusedWanted
      end },
    { at = 1425, run = function(T) tap("U") end },
    { at = 1460, run = function(T)
        T.log("RESULT %s U while wanted: refused %d (was %d) '%s', car '%s'", ok(st().refusedWanted == G.s0.wanted + 1
              and text() == "Lose the cops first"), st().refusedWanted, G.s0.wanted, text(), api().getCarName())
        api().clearWanted("test")
      end },
    { at = 1500, run = function(T) tap("N") end },
    { at = 1540, run = function(T)
        T.log("RESULT %s N: offer %d '%s'", ok(shop().state().offer == 2 and text():find("^U: Mini Cooper")), shop().state().offer, text())
        tap("N")
      end },
    { at = 1580, run = function(T) tap("N") end },
    { at = 1620, run = function(T)
        T.log("RESULT %s N x3: offer %d '%s'", ok(shop().state().offer == 4 and text():find("^U: Mustang GT %$4500 of %$%d+$")),
              shop().state().offer, text())
        T.log("SHOT gs_offer4")
        cash(1000)
        G.s0.cash = st().refusedCash
      end },
    { at = 1640, run = function(T) tap("U") end },
    { at = 1680, run = function(T)
        T.log("RESULT %s U with $1000: refused %d '%s', car '%s'", ok(st().refusedCash == G.s0.cash + 1
              and text() == "Not enough: $3500 short" and api().getCarName() ~= "vpmustang99"),
              st().refusedCash, text(), api().getCarName())
        T.log("SHOT gs_buy_nocash")
        cash(10000)
        G.crimes0 = #(api().crimes() or {})
        G.stolen0 = persist().data().cars_stolen
        G.parked0 = #api().getParkedCars()
        G.oldCar = api().getCarName()
        G.bought0 = st().bought
      end },
    { at = 1700, run = function(T) tap("U") end },
    { at = 1760, run = function(T)
        local b = st().lastBuy or {}
        local d = persist().data()
        local p = T.carPos()
        G.carAt = v(p.x, p.y, p.z)
        local fromSpot = b.pos and flat(p, b.pos) or -1
        T.log("RESULT %s bought: %d (was %d), car '%s' (was '%s'), on foot %s, %.1f m from the kerb spot (%+.0f m along, %.1f m from the garage), cash %d, cars bought %d, stolen %d (was %d), crimes %d (was %d), parked %d (was %d), wanted %d, '%s'",
              ok(st().bought == G.bought0 + 1 and api().getCarName() == "vpmustang99" and api().isOnFoot() and fromSpot >= 0
                 and fromSpot < 1.5 and d.cash == 10000 - 4500 and d.cars_bought >= 1 and d.cars_stolen == G.stolen0
                 and #(api().crimes() or {}) == G.crimes0 and #api().getParkedCars() == G.parked0 + 1 and api().getWanted() == 0),
              st().bought, G.bought0, api().getCarName(), tostring(G.oldCar), tostring(api().isOnFoot()), fromSpot, b.along or 0,
              flat(p, G.g.pos), d.cash, d.cars_bought, d.cars_stolen, G.stolen0, #(api().crimes() or {}), G.crimes0,
              #api().getParkedCars(), G.parked0, api().getWanted(), text())
        -- look at it
        local me = api().getPosition()
        if me then api().setHeading(math.atan(p.x - me.x, p.z - me.z)) end
      end },
    { at = 1840, run = function(T)
        local p = T.carPos()
        T.log("RESULT %s the bought car stays put: moved %.2f m in 1.3 s, %.2f m/s, y %.2f", ok(flat(p, G.carAt) < 1.0 and T.carSpeed() < 0.5),
              flat(p, G.carAt), T.carSpeed(), p.y)
        T.log("SHOT gs_bought")
      end },
    -- from above: the garage spot, your old car, the bought one, you
    { at = 1845, run = function(T)
        api().setCameraOverride(true)
        local g = G.g
        local mid = (g.pos + G.carAt) * 0.5
        H.aimFreecam(mid + v(0, 22, 0) + (g.walk - g.pos) * -3.0, mid)
      end },
    { at = 1850, run = function(T) T.log("SHOT gs_bought_top") end },
    { at = 1856, run = function(T)
        Player.CamView:SetCam(Player.XCam)  -- back to the on-foot camera
        api().setCameraOverride(false)
      end },
    { at = 1860, run = function(T)
        -- beside it, on its left (the pavement side in sf; the test can stand anywhere within reach)
        local m = Player.Car:GetICS():GetMatrix()
        api().placePed(m:GetRow(3) - m:GetRow(0) * 2.2)
      end },
    { at = 1880, run = function(T) tap("E") end },
    { at = 1940, run = function(T)
        T.log("RESULT %s E at the bought car: in it %s, car '%s', crimes %d (was %d), stolen %d", ok(not api().isOnFoot()
              and api().getCarName() == "vpmustang99" and #(api().crimes() or {}) == G.crimes0 and persist().data().cars_stolen == G.stolen0),
              tostring(not api().isOnFoot()), api().getCarName(), #(api().crimes() or {}), G.crimes0, persist().data().cars_stolen)
        G.drive0 = T.carPos()
        G.drive0 = v(G.drive0.x, G.drive0.y, G.drive0.z)
        T.log("KEYS down UP")
      end },
    { at = 2030, run = function(T) T.log("SHOT gs_driving") end },
    { at = 2040, run = function(T)
        T.log("KEYS up UP")
        T.log("RESULT %s drove the bought car %.1f m in 1.5 s", ok(flat(T.carPos(), G.drive0) > 4), flat(T.carPos(), G.drive0))
        T.log("KEYS down DOWN")
      end },
    { at = 2120, run = function(T) T.log("KEYS release") end },
    { at = 2140, run = function(T)
        local pages = persist().statsPages()
        T.log("RESULT %s stats page 5 '%s'", ok(pages[5] == "Repairs 1  cars bought 1  resprays 2"), tostring(pages[5]))
        tap("P")
      end },
    { at = 2140 + 650, run = function(T)
        local s = persist().state()
        T.log("stats page %s on screen: '%s'", tostring(s.page), tostring(s.lastText))
        T.log("SHOT gs_stats5")
      end },
    -- (play-fixes) busted: the bought car is kept as your car (shopKeepBought)
    { at = 2140 + 710, run = function(T) T.log("busted (api.forceRespawn) in the '%s'", api().getCarName()); api().forceRespawn("busted") end },
    { at = 2140 + 1200, run = function(T)
        local name = api().getCarName()
        local p, c = api().getPosition(), T.carPos()
        T.log("RESULT %s after a bust your car at the kerb is '%s' (want vpmustang99, shopKeepBought %s), on foot %s, %.1f m from you",
              ok(name == "vpmustang99" and api().isOnFoot()), tostring(name), tostring(H.modCfg.shopKeepBought), tostring(api().isOnFoot()),
              p and flat(p, c) or -1)
        local me = api().getPosition()
        if me then api().setHeading(math.atan(c.x - me.x, c.z - me.z)) end
      end },
    { at = 2140 + 1240, run = function(T) T.log("SHOT gs_bust_kept") end },
    { at = 2140 + 1260, done = true },
  }
end

local function scenario()
  local s = steps()
  s.gameBegins = function(T)
    G = {}
    local p = persist()
    p.useFile(false)  -- (memory only, as every test run)
    local c = H.modCfg
    c.carJobFirstDelay = 600
    c.getaways, c.deliveries, c.taxiFares = false, false, false
    c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
    c.bustTime, c.escapeTime = 999, 999
    if to():find("off") then c.shop = false; T.log("control: shop off (must FAIL)") end
    T.log("garage_shop: cash %d, shop %s, keys U %s N %s", p.cash(), tostring(c.shop), tostring(c.shopKey), tostring(c.shopNextKey))
    return false
  end
  return s
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.garage_shop = scenario()
end

return F
