-- Modtown Madness 2 autotest: HUD line 1 shared out (play-fixes; the mod's
-- hudline.lua). Registered from main.lua.
--
--   hud_queue [to=off]
--       Two messages at once, twice, as the play-test met them; line 1 is
--       watched with api.watchHud (every message put up, with its time).
--       1. The stats pages and a new order: real P (the five pages, 2.5 s
--          each), 1.3 s later a car order is posted (jobs.postOrder: "New
--          order: a ..."). It must go up at once and stay 2.9 s+ before
--          anything else (it used to be overwritten by the next page).
--          Shots hq_order (+1 s), hq_order_late (+3 s: still the order).
--       2. A hint and a refusal: 2 stars (no cops sent, no busts), the car
--          put stopped at the order's garage in the wrong car: the pay-off
--          hint "B: pay off the cops ($1000)" goes up on arriving, "Wrong
--          car: they want a ..." 1 s later; the hint must be back within
--          1.5 s after the refusal's 3 s (it used to wait for its own
--          8 s repeat). Shots hq_wrong, hq_hint_back.
--       Memory-only career, no other jobs, no busts or escapes.
--   to=off: cfg.hudQueue false (the old line 1), the control: must FAIL.

local F = {}
local T, H

local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function jobs() return require("scripts/ModtownMadness/jobs") end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

local Q = nil

local function go(phase) Q.phase, Q.at = phase, os.clock() end

-- the messages put up since `t0`: { t, text }
local function shownSince(t0)
  local out = {}
  for _, m in ipairs(Q.hud) do if m.t >= t0 then out[#out + 1] = m end end
  return out
end

local function dump(label, t0)
  local parts = {}
  for _, m in ipairs(shownSince(t0)) do parts[#parts + 1] = string.format("+%.1f '%s'", m.t - t0, m.text) end
  T.log("%s: %s", label, table.concat(parts, ", "))
end

local function lineState()
  local s = api().hudLine and api().hudLine()
  if not s then return "no hudLine" end
  return string.format("up '%s' (%s), queue [%s], shown %d queued %d replaced %d dropped %d cut %d",
                       tostring(s.cur and s.cur.up and s.cur.text), tostring(s.cur and s.cur.kind), table.concat(s.queue, " | "),
                       s.stats.shown, s.stats.queued, s.stats.replaced, s.stats.dropped, s.stats.cut)
end

local function tick(T, f)
  if not Q or Q.phase == "done" then return end
  local now = os.clock()
  local dt = now - Q.at
  local a = api()
  if Q.phase == "start" and dt > 2.0 then
    T.log("KEYS tap P")
    Q.tP = now
    go("pages")
  elseif Q.phase == "pages" and dt > 1.3 then
    local mine = string.lower(tostring(a.getCarName()))
    local model = nil
    for _, m in ipairs(jobs().modelsInTraffic()) do if m ~= mine then model = m; break end end
    local okPost = jobs().postOrder(model, { hot = false })
    Q.tOrder = now
    Q.order = jobs().order()
    T.log("order posted (%s): %s; pages %s; %s", tostring(okPost), tostring(Q.order and Q.order.label), tostring(persist().state().pages ~= nil), lineState())
    go("order")
  elseif Q.phase == "order" then
    if dt > 1.0 and not Q.shot1 then Q.shot1 = true; T.log("SHOT hq_order"); T.log("at +1 s: %s", lineState()) end
    if dt > 3.0 and not Q.shot2 then Q.shot2 = true; T.log("SHOT hq_order_late"); T.log("at +3 s: %s", lineState()) end
    if dt < 6.5 then return end
    dump("line 1 from P", Q.tP)
    local list = shownSince(Q.tOrder - 0.05)
    local up, stay = nil, nil
    for i, m in ipairs(list) do
      if m.text:find("^New order") or m.text:find("^Hot order") then
        up = m.t - Q.tOrder
        local nxt = list[i + 1]
        stay = (nxt and nxt.t or now) - m.t
        break
      end
    end
    local pagesAfter = 0
    for _, m in ipairs(list) do if m.text:find("^Orders ") or m.text:find("^Cars stolen") or m.text:find("^Busted ") or m.text:find("^Repairs ") then pagesAfter = pagesAfter + 1 end end
    T.log("RESULT %s new order over the stats pages: up after %s s, stayed %s s before the next message (want 2.9 s+); pages shown after it %d",
          (up and up < 0.2 and stay and stay >= 2.9) and "ok" or "FAIL", up and string.format("%.2f", up) or "never",
          stay and string.format("%.1f", stay) or "-", pagesAfter)
    if persist().state().pages then T.log("KEYS tap P") end
    go("quiet")
  elseif Q.phase == "quiet" and dt > 4.0 then
    local o = jobs().order()
    if not o then T.log("RESULT FAIL no order to go to"); go("end"); return end
    H.modCfg.payoffCopRange = 0
    -- (play-fixes-8: the pay-off hint shows only when you can pay; the
    -- respray hint, which that cash would bring, kept out as before)
    persist().data().cash = 5000
    H.modCfg.shopRespray = false
    a.raiseWanted("test"); a.raiseWanted("test")
    local g = o.garage
    -- at the order's garage, stopped, in the wrong car (vehCar:Reset there first: no sweep)
    local _, d = H.CJ.approachLine(g)
    local sim = Player.Car.CarSim
    local r = sim.ResetPosition
    local keep = Vector3(r.x, r.y, r.z)
    sim.ResetPosition = g.pos + Vector3(0, 0.6, 0)
    Player.Car:Reset()
    sim.ResetPosition = keep
    H.CJ.placeCar(g.pos, d)
    T.log("KEYS down SPACE")
    Q.tGarage = now
    Q.placedAt = T.carPos()
    T.log("wanted %d; car '%s' put at the %s garage (order: a %s); %s", a.getWanted(), tostring(a.getCarName()), g.name, o.label, lineState())
    go("garage")
  elseif Q.phase == "garage" then
    if flat(T.carPos(), Q.placedAt) > 4 then T.log("the car was pushed %.1f m off the garage", flat(T.carPos(), Q.placedAt)) end
    local list = shownSince(Q.tGarage - 0.05)
    if not Q.tWrong then
      for _, m in ipairs(list) do if m.text:find("^Wrong car") then Q.tWrong = m.t end end
    end
    if Q.tWrong and not Q.shot3 and now - Q.tWrong > 0.5 then Q.shot3 = true; T.log("SHOT hq_wrong"); T.log("wrong car +0.5 s: %s", lineState()) end
    if Q.tWrong and not Q.shot4 and now - Q.tWrong > 3.6 then Q.shot4 = true; T.log("SHOT hq_hint_back"); T.log("wrong car +3.6 s: %s", lineState()) end
    if dt < 11 then return end
    dump("line 1 at the garage", Q.tGarage)
    local hint1, back = nil, nil
    for _, m in ipairs(list) do
      if m.text:find("^B: pay off") or m.text:find("^Lose the cops or B") then
        if not hint1 then hint1 = m.t end
        -- (the first one after the refusal: the hint may first show after
        -- it, queued behind the wanted messages)
        if Q.tWrong and m.t > Q.tWrong and not back then back = m.t - Q.tWrong end
      end
    end
    T.log("RESULT %s pay-off hint on arriving: %s", hint1 and "ok" or "FAIL", hint1 and string.format("+%.1f s", hint1 - Q.tGarage) or "never")
    T.log("RESULT %s refusal 'Wrong car' shown: %s", Q.tWrong and "ok" or "FAIL", Q.tWrong and string.format("+%.1f s", Q.tWrong - Q.tGarage) or "never")
    T.log("RESULT %s pay-off hint back %s s after the refusal (want under 4.5 s: after the refusal's 3 s, not at its 8 s repeat)",
          (back and back < 4.5) and "ok" or "FAIL", back and string.format("%.1f", back) or "never")
    T.log("KEYS release")
    go("end")
  elseif Q.phase == "end" and dt > 1.0 then
    T.log("line 1 at the end: %s", lineState())
    T.quit()
    Q.phase = "done"
  end
end

local function scenario()
  return {
    gameBegins = function(T)
      Q = nil
      persist().useFile(false)
      local c = H.modCfg
      c.carJobFirstDelay = 600
      c.carJobHot = false
      c.getaways, c.deliveries, c.taxiFares = false, false, false
      c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
      c.bustTime, c.escapeTime = 999, 999
      if to():find("off") then c.hudQueue = false; T.log("control: hudQueue off (must FAIL)") end
      return false
    end,
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        Q = { hud = {} }
        api().watchHud(function(text) Q.hud[#Q.hud + 1] = { t = os.clock(), text = tostring(text) } end)
        T.log("hud_queue: hudQueue %s, hudEventMin %s, car '%s'", tostring(H.modCfg.hudQueue), tostring(H.modCfg.hudEventMin), tostring(api().getCarName()))
        go("start")
      end },
    { from = 31, to = 1e9, each = tick },
    { at = 60 * 120, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.hud_queue = scenario()
end

return F
