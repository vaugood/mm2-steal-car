-- Modtown Madness 2 autotest: every control in the player README's table
-- (release\README.md, "Controls"), pressed with real keys (polish-release).
-- Registered from main.lua.
--
--   readme_keys
--       Run it with car=vpcop (a police car, for G). In the car, stopped:
--       G (siren on), G (off), P (the stats pages), B while not wanted
--       (nothing). E: out. On foot: UP (walk), LEFT (turn), UP + SPACE
--       (run), LSHIFT (jump), LCTRL (dive), C (first person), C (third),
--       P (stats). E: back in. Wanted, at a garage, stopped, with cash: B
--       (paid off, stars gone). Then UP to over 4 m/s: E must not get you
--       out. RESULT ok / FAIL per control; shots rk_<control>.

local F = {}
local T, H

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function api() return H.onfootApi() end
local function verdict(ok, fmt, ...) T.log("RESULT " .. (ok and "ok " or "FAIL ") .. fmt, ...) end

local K
local function key(fmt, ...) T.log("KEYS " .. fmt, ...) end
local function pos() return api().isOnFoot() and api().getPosition() or T.carPos() end

-- the steps: { name, wait (s), start = fn, check = fn } run in order
local function steps()
  local a = function() return api() end
  return {
    { "start", 1.0, function()
        local c = H.modCfg
        c.carJobFirstDelay, c.getaways, c.deliveries, c.taxiFares = 600, false, false, false
        c.bustTime = 999
        H.placeOnOpenRoad(T)
        K.hud = {}
        a().watchHud(function(text) K.hud[#K.hud + 1] = tostring(text) end)
      end, function()
        T.log("car '%s', siren %s", tostring(a().getCarName()), tostring(a().siren and a().siren.state().hasLights))
      end },
    { "G on", 1.0, function() key("tap G") end, function()
        local st = a().siren.state()
        verdict(st.active, "G in the police car: light bar and siren on (active %s, lights %d)", tostring(st.active), st.lights)
        T.log("SHOT rk_siren_on")
      end },
    { "G off", 1.0, function() key("tap G") end, function()
        local st = a().siren.state()
        verdict(not st.active, "G again: off (active %s)", tostring(st.active))
      end },
    { "P in car", 0.8, function() K.hud = {}; key("tap P") end, function()
        local st = a().persist.state()
        verdict(st.pages ~= nil and (st.lastText or ""):find("^Cash") ~= nil, "P in the car: stats page %s '%s'", tostring(st.page), tostring(st.lastText))
        T.log("SHOT rk_stats_car")
      end },
    { "P stop", 0.5, function() key("tap P") end, function()
        T.log("P again: pages %s", tostring(a().persist.state().pages ~= nil))
      end },
    { "B not wanted", 0.8, function() K.hud = {}; K.paid0 = a().payoff.stats().paid; key("tap B") end, function()
        verdict(a().payoff.stats().paid == K.paid0, "B while not wanted: nothing (paid %d, messages %d)", a().payoff.stats().paid, #K.hud)
      end },
    { "E out", 2.5, function() key("tap E") end, function()
        verdict(a().isOnFoot(), "E with the car stopped: on foot %s (%s)", tostring(a().isOnFoot()), tostring(a().getPedName()))
        T.log("SHOT rk_on_foot")
      end },
    { "walk", 2.0, function() K.p0 = pos(); key("down UP") end, function()
        key("up UP")
        local d = flat(pos(), K.p0)
        verdict(d > 2 and d < 6, "UP on foot: walked %.1f m in 2 s", d)
      end },
    { "back", 1.5, function() K.p0 = pos(); key("down DOWN") end, function()
        key("up DOWN")
        local d = flat(pos(), K.p0)
        verdict(d > 0.8, "DOWN on foot: moved %.1f m in 1.5 s", d)
      end },
    { "turn", 1.0, function() K.h0 = a().getHeading(); key("down LEFT") end, function()
        key("up LEFT")
        local dh = math.deg(math.abs(math.atan(math.sin(a().getHeading() - K.h0), math.cos(a().getHeading() - K.h0))))
        verdict(dh > 20, "LEFT on foot: turned %.0f deg in 1 s", dh)
      end },
    { "run", 2.0, function() K.p0 = pos(); key("down UP"); key("down SPACE") end, function()
        local running = a().isRunning()
        key("up SPACE"); key("up UP")
        local d = flat(pos(), K.p0)
        verdict(running and d > 7, "UP + SPACE held: running %s, %.1f m in 2 s", tostring(running), d)
        T.log("SHOT rk_run")
      end },
    { "jump", 0.6, function() K.air = false; K.watchAir = true; key("tap LSHIFT") end, function()
        K.watchAir = false
        verdict(K.air, "LSHIFT: in the air %s", tostring(K.air))
      end },
    { "settle", 1.0, nil, nil },
    { "dive", 0.5, function() K.down = false; K.watchDown = true; key("tap LCTRL") end, function()
        T.log("SHOT rk_dive")
      end },
    { "dive end", 2.5, nil, function()
        K.watchDown = false
        verdict(K.down, "LCTRL: dived (down %s)", tostring(K.down))
      end },
    { "first person", 1.0, function() key("tap C") end, function()
        verdict(a().isFirstPerson(), "C on foot: first person %s", tostring(a().isFirstPerson()))
        T.log("SHOT rk_first_person")
      end },
    { "third person", 2.5, function() key("tap C") end, function()
        verdict(not a().isFirstPerson(), "C again: third person (first %s)", tostring(a().isFirstPerson()))
      end },
    { "P on foot", 0.8, function() key("tap P") end, function()
        local st = a().persist.state()
        verdict(st.pages ~= nil, "P on foot: stats page %s '%s'", tostring(st.page), tostring(st.lastText))
        T.log("SHOT rk_stats_foot")
      end },
    { "P stop 2", 0.5, function() key("tap P") end, nil },
    { "walk back", 0.2, function()
        -- (to the car: stand by its door)
        local m = Player.Car:GetICS():GetMatrix()
        a().placePed(m:GetRow(3) - m:GetRow(0) * 2.0)
      end, nil },
    { "E in", 1.5, function() key("tap E") end, function()
        verdict(not a().isOnFoot(), "E by the car: back in %s", tostring(not a().isOnFoot()))
      end },
    { "garage", 1.5, function()
        local g = a().jobs.garages()[1]
        K.g = g
        local lane, dir = H.CJ.approachLine(g)
        H.CJ.placeCar(lane, dir)
        a().persist.earn("car", 2000)
        H.modCfg.payoffCopRange = 0
        a().raiseWanted("test"); a().raiseWanted("test")
        K.stars, K.cash0 = a().getWanted(), a().persist.cash()
        T.log("at the '%s' garage (%.1f m), %d star(s), cash $%d", g.name, flat(T.carPos(), g.pos), K.stars, K.cash0)
      end, function() T.log("SHOT rk_payoff_hint"); T.log("line 1 meanwhile: %s", table.concat(K.hud, " | ")) end },
    { "B", 1.0, function() key("tap B") end, function()
        local paid = K.cash0 - a().persist.cash()
        verdict(a().getWanted() == 0 and paid == K.stars * (H.modCfg.payoffPerStar or 500),
                "B wanted at a garage, stopped: wanted %d (was %d), paid $%d", a().getWanted(), K.stars, paid)
        T.log("SHOT rk_paid")
      end },
    { "drive", 3.0, function() H.placeOnOpenRoad(T); key("down UP") end, function()
        K.speed = T.carSpeed()
        key("tap E")
      end },
    -- (boomBail: at speed E is a jump out, for health; it was refused before)
    { "E fast", 2.5, nil, function()
        key("up UP")
        verdict(a().isOnFoot() and K.speed > H.modCfg.maxExitSpeed, "E at %.1f m/s: jumped out (on foot %s)", K.speed, tostring(a().isOnFoot()))
        T.log("SHOT rk_jumped_out")
      end },
    { "end", 0.5, nil, function()
        a().watchHud(nil)
        T.log("RESULT readme_keys: %d check(s), %d failed", K.n, K.failed)
      end },
  }
end

local function tick()
  if not K or K.done then return end
  local now = os.clock()
  local a = api()
  if K.watchAir and a.isInAir() then K.air = true end
  if K.watchDown and a.isDown() then K.down = true end
  if not K.cur then
    K.i = K.i + 1
    local s = K.list[K.i]
    if not s then K.done = true; T.quit(); return end
    K.cur, K.at = s, now
    T.log("STEP %s", s[1])
    if s[3] then s[3]() end
    return
  end
  if now - K.at >= K.cur[2] then
    if K.cur[4] then K.cur[4]() end
    K.cur = nil
  end
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.readme_keys = {
    { at = 30, run = function(T)
        K = { i = 0, n = 0, failed = 0 }
        K.list = steps()
        -- (count the verdicts)
        local log = T.log
        T.log = function(fmt, ...)
          if type(fmt) == "string" and fmt:find("^RESULT ok ") then K.n = K.n + 1 end
          if type(fmt) == "string" and fmt:find("^RESULT FAIL ") then K.n = K.n + 1; K.failed = K.failed + 1 end
          return log(fmt, ...)
        end
      end },
    { from = 31, to = 1e9, each = function(T, f)
        local ok, err = pcall(tick)
        if not ok then T.log("RESULT FAIL readme_keys error: %s", tostring(err)); K.done = true; T.quit() end
      end },
    { at = 60 * 120, done = true },
  }
end

return F
