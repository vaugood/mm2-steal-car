-- Modtown Madness 2 autotest: the store (store.lua). store to=<mode>[+...], with real keys:
--   look     the door from the street, in with E, pictures all round the room, out by the door
--   walls    a minute of walking into everything, jump, dive, gun, E, M and U on the way: always inside, on the floor
--   buy      the counter: each thing on offer, with too little cash and with full health too
--   refuse   stars, a mission: not let in
--   reset    the level started again from inside; then in and out as ever
--   wasted   killed in there (it can't happen; if it did): you come back on a street
--   paused   the game paused in there: the room is still drawn
--   cost     ms a frame the room takes
local P = {}
local T, H, co
local fails, n = 0, 0

local function v(x, y, z) return Vector3(x, y, z) end
local function api() return H.onfootApi() end
local function mod() return modsystem.getMod("modtownmadness") end
local function St() return mod().store end
local persist = require("scripts/ModtownMadness/persist")
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then fails = fails + 1 end
  return c
end
local function need(c, ...) if not ok(c, ...) then error("stop", 0) end end
local watch = nil
local function yield() if watch then watch() end coroutine.yield() end
local function wait(s) local t = os.clock(); while os.clock() - t < s do yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do if fn() then return os.clock() - t end yield() end
end
local function key(how, k) T.log("KEYS %s %s", how, k) end
local function tap(k) key("tap", k); wait(0.5) end
local function shot(name) n = n + 1; T.log("SHOT st_%03d_%s", n, name); wait(0.3) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function at() local p, o = api().getPosition(), St().state().floor; return p.x - o.x, p.y - o.y, p.z - o.z end
local function look(yaw, pitch) api().setHeading(yaw); local s = mod().footcam.state(); s.used, s.pitch = true, pitch or 0.14 end
local texts = {}
local function said(s) for _, t in ipairs(texts) do if t:find(s, 1, true) then return true end end return false end

local function toDoor()
  if not api().isOnFoot() then
    untilTrue(5, function() return T.carSpeed() < 0.5 end)
    key("tap", "E")
    need(untilTrue(8, function() return api().isOnFoot() and not api().entryCam().busy() and not api().jackInProgress() end), "on foot")
  end
  local s = St().state()
  need(s.door ~= nil, "there is a store here")
  api().placePed(s.door - s.way * 2.5, math.atan(s.way.x, s.way.z)); wait(1.0)
end
local function goIn()
  local s = St().state()
  if not api().isOnFoot() or flat(api().getPosition(), s.door) > 1.8 then toDoor() end
  -- (the last steps with the key)
  look(math.atan(s.way.x, s.way.z)); key("down", "UP")
  untilTrue(4, function() return flat(api().getPosition(), s.door) < 1.2 end); key("up", "UP"); wait(0.3)
  tap("E")
  need(untilTrue(3, function() return St().inside() and not s.fade end), "E at the door: inside")
  wait(0.3)
end
local function goOut()
  local s, x, _, z = St().state(), at()
  if math.abs(x) > 0.6 then api().placePed(s.floor + v(0, 0, z), 0) end  -- (to the aisle: the door is straight on)
  look(0); key("down", "UP")
  local got = untilTrue(8, function() return not St().inside() and not s.fade end)
  key("up", "UP")
  need(got, "out by walking into the door")
  wait(0.4)
  local p = api().getPosition()
  ok(flat(p, s.door) < 2.5 and math.abs(p.y - s.door.y) < 0.4, "on the pavement: %.2f m from the door, %.2f m over it", flat(p, s.door), p.y - s.door.y)
  -- (on the ground there when walking off, too)
  key("down", "UP"); wait(1.2); key("up", "UP"); wait(0.3)
  local q = api().getPosition()
  local g = PHYS:Collide(q + v(0, 1, 0), q - v(0, 3, 0))
  ok(g and math.abs(g.Point.y - q.y) < 0.12 and flat(p, q) > 1.0, "walks off on the ground: %.1f m, %.2f m over it", flat(p, q), g and q.y - g.Point.y or 99)
end

local MODE = {}
function MODE.look()
  toDoor()
  local s = St().state()
  look(math.atan(s.way.x, s.way.z)); wait(0.6); shot("door")
  T.log("INFO near plane %.2f, room %s at the floor, hour %s, weather %s", Player.XCam.CameraNear, tostring(Level:FindRoomId(s.floor, -1)), tostring(MMSTATE.TimeOfDay), tostring(MMSTATE.Weather))
  goIn()
  local x, y, z = at()
  ok(math.abs(y) < 0.02 and math.abs(x) < 0.3, "on the shop's floor (%.2f, %.3f, %.2f), clerk %s", x, y, z, tostring(s.clerk ~= nil))
  shot("in")
  for k = 1, 5 do look(math.pi + k * math.pi / 3); wait(0.7); shot("round" .. k) end
  look(math.pi, -0.3); wait(0.6); shot("up"); look(math.pi, 0.8); wait(0.6); shot("down")
  look(math.pi); wait(0.2); key("down", "UP")
  untilTrue(4, function() local _, _, c = at(); return c < -1.8 end); key("up", "UP"); wait(0.8); shot("counter")
  look(0); wait(0.9); shot("counter_back")
  tap("C"); look(math.pi); wait(0.6); shot("eyes"); look(0.5 * math.pi); wait(0.5); shot("eyes_side"); tap("C")
  goOut(); shot("out")
end

local function guard()
  local R = St().ROOM
  local low, high, far, cam = 9, -9, 0, 0
  watch = function()
    if not St().inside() or St().state().fade then return end
    local x, y, z = at()
    low, high = math.min(low, y), math.max(high, y)
    far = math.max(far, R.feet[1] - x, x - R.feet[2], R.feet[3] - z, z - R.feet[4])
    local i = R.island
    if x > i[1] and x < i[2] and z > i[3] and z < i[4] then far = math.max(far, 1) end
    local e, o = Player.CamView.CurrentCamera:GetMatrix():GetRow(3), St().state().floor
    local a, b, c = math.abs(e.x - o.x) - 4.5, e.y - o.y, math.abs(e.z - o.z) - 5
    cam = math.max(cam, a + 0.3, c + 0.3, 0.2 - b, b - 3.0)
  end
  return function(what)
    watch = nil
    ok(math.abs(low) < 0.02 and math.abs(high) < 0.02 and far < 0.01, "%s: feet %.3f to %.3f m, %.2f m outside at most", what, low, high, far)
    ok(cam < 0.01, "%s: the camera never nearer than 0.3 m to a wall (%.2f m over)", what, cam)
  end
end
function MODE.walls()
  goIn()
  local done = guard()
  local s, health, away = St().state(), api().getHealth and api().getHealth(), 0
  for k = 0, 11 do
    look(math.pi + k * 2.1, 0.1 * (k % 4) - 0.1)
    key("down", k % 2 == 0 and "UP" or "LEFT"); if k % 3 == 0 then key("down", "LSHIFT") end
    wait(2.2)
    if k % 4 == 1 then shot("walk" .. k) end
    key("release", "")
    local t = ({ "SPACE", "E", "G", "M", "LCTRL", "F" })[k % 6 + 1]
    local _, _, z = at()
    if s.fade or not St().inside() then away = away + 1; untilTrue(3, function() return not s.fade end); goIn()
    elseif not (t == "E" and z > 3.2) then tap(t) end
  end
  done("12 ways")
  ok(api().isOnFoot() and not mod().gun.state().out, "still on foot, no gun out (%d times out by the door)", away)
  key("release", ""); goOut()
  wait(0.5)
  ok(not api().jobs.missions.active(), "no mission started by the M in there")
end

local function atCounter()
  look(math.pi); key("down", "UP")
  untilTrue(5, function() local _, _, z = at(); return z < -1.8 end); key("up", "UP"); wait(1.2)
end
function MODE.buy()
  for _, e in ipairs({ "", ".bak" }) do os.remove("modtown_save_store_test.txt" .. e) end  -- (a vest of the last run in it)
  persist.useFile("modtown_save_store_test.txt")
  local function cash(n) local have = persist.cash(); if have > n then persist.spend("test", have - n) elseif have < n then persist.earn("test", n - have) end end
  cash(60); goIn(); atCounter()
  local function show(label) for _ = 1, 6 do if St().state().shown == label then return true end tap("N"); wait(0.3) end return false end
  need(show("Snack"), "Snack on offer"); shot("offer")
  wait(0.4); tap("U"); wait(0.4)
  ok(persist.cash() == 60 and said("You feel fine"), "healthy: no snack sold ($%d)", persist.cash())
  api().setHealth(40); need(show("Snack") or true, "again"); wait(3); show("Snack"); wait(0.5); tap("U"); wait(0.4); shot("bought")
  ok(persist.cash() == 35 and math.abs(api().getHealth() - 65) < 2, "a snack: $%d left, health %.0f", persist.cash(), api().getHealth())
  show("First-aid box"); wait(0.5); tap("U"); wait(0.3)
  ok(persist.cash() == 35 and said("short"), "a box for $100 with $35: not sold"); shot("short")
  cash(1000); wait(2.5); show("First-aid box"); wait(0.5); tap("U"); wait(0.3)
  ok(persist.cash() == 900 and api().getHealth() > 99, "the box: $%d, health %.0f", persist.cash(), api().getHealth())
  wait(2.5); show("Vest"); wait(0.5); tap("U"); wait(0.3)
  ok(persist.cash() == 900 - H.modCfg.vestPrice and mod().upgrades.armourPoints() > 0, "a vest: $%d, %d points", persist.cash(), mod().upgrades.armourPoints())
  wait(2.5); show("Vest"); wait(0.5); tap("U"); wait(0.3)
  ok(persist.cash() == 900 - H.modCfg.vestPrice, "a second vest isn't sold")
  local before, won = persist.cash(), St().state().won
  for _ = 1, 4 do wait(2.6); show("Scratch card"); wait(0.5); tap("U") end
  wait(0.3); shot("card")
  ok(persist.cash() == before - 80 + St().state().won - won, "four scratch cards: $%d, won $%d", persist.cash(), St().state().won - won)
  goOut()
end
function MODE.job()
  toDoor(); local s = St().state()
  tap("M"); need(untilTrue(3, function() return api().jobs.missions.active() end), "a mission on")
  api().placePed(s.door, math.atan(s.way.x, s.way.z)); wait(0.6); tap("E"); wait(0.3)
  ok(not St().inside() and said("Not in the middle"), "on a mission: not let in")
  tap("M"); tap("M"); need(untilTrue(3, function() return not api().jobs.missions.active() end), "given up"); wait(0.5)
end
function MODE.refuse()
  toDoor(); local s = St().state()
  api().placePed(s.door, math.atan(s.way.x, s.way.z)); wait(0.6)
  P.calm = false; api().raiseWanted("test"); wait(0.3); tap("E"); wait(0.6); shot("wanted")
  ok(not St().inside() and said("Not with cops"), "a star: not let in"); api().clearWanted("test"); P.calm = true; wait(1.0)
end
-- your own car at the kerb by the door, with a star: E is for the car
function MODE.own()
  toDoor(); local s = St().state()
  local q = s.door - s.way * 2.6
  H.CJ.placeCar(q, v(-s.way.z, 0, s.way.x)); wait(1.5)
  api().placePed(s.door - s.way * 0.3, math.atan(-s.way.x, -s.way.z)); wait(0.5)
  P.calm = false; api().raiseWanted("test"); wait(0.3); shot("own"); tap("E")
  ok(untilTrue(5, function() return not api().isOnFoot() end), "a star and your own car beside the door: E gets you in the car")
  api().clearWanted("test"); P.calm = true; wait(0.5)
end
-- a star in the moment it goes dark
function MODE.late()
  toDoor(); local s = St().state()
  api().placePed(s.door, math.atan(s.way.x, s.way.z)); wait(0.6)
  P.calm = false; key("tap", "E")
  need(untilTrue(2, function() return s.fade ~= nil end), "going dark"); api().raiseWanted("test"); wait(1.5); shot("late")
  ok(not St().inside() and not s.fade and api().isOnFoot(), "a star while it goes dark: still outside"); api().clearWanted("test"); P.calm = true; wait(1.0)
end
-- along each wall: the camera stays behind you, not on your head
function MODE.beside()
  goIn(); local o, R = St().state().floor, St().ROOM
  for _, w in ipairs({ { "left", R.feet[1], 0.5, math.pi, 1 }, { "right", R.feet[2], 0.5, math.pi, -1 }, { "front", 1.5, R.feet[4], math.pi / 2, 1 } }) do
    api().placePed(v(o.x + w[2], o.y, o.z + w[3]), w[4]); wait(0.3)
    local least = 99
    for _, off in ipairs({ 0, 0.02, -0.02, 0.05, -0.05 }) do
      look(w[4] + off); wait(0.8); least = math.min(least, mod().footcam.state().dist or 0)
    end
    shot("beside_" .. w[1]); ok(least > 2.5, "%s wall: the camera %.2f m behind you at least", w[1], least)
  end
  goOut()
end
function MODE.reset()
  goIn(); tap("R") ; wait(2.0)
  T.log("INFO after R: inside %s, on foot %s", tostring(St().inside()), tostring(api().isOnFoot()))
  if St().inside() then Game:Reset(); wait(2.0) end
  ok(not St().inside() and not mod().footwall.room, "reset: not in the room any more"); shot("reset")
  toDoor(); goIn(); goOut()
end
function MODE.wasted()
  goIn(); api().copgunHurt(999, "a test"); wait(0.5)
  ok(not St().inside(), "wasted in there: out of the room at once")
  need(untilTrue(12, function() return not api().respawnPending() and api().getHealth() > 50 end), "respawned"); wait(1.0); shot("respawned")
  local p = api().getPosition(); local g = PHYS:Collide(p + v(0, 1, 0), p - v(0, 3, 0))
  ok(api().isOnFoot() and g and math.abs(g.Point.y - p.y) < 0.15, "on a street, on the ground")
  toDoor(); goIn(); goOut()
end
function MODE.paused()
  goIn(); local before = St().state().drawn
  P.pausedFor = nil; key("tap", "ESC"); wait(1.0)  -- (P.paused goes on from here)
  ok((P.pausedFor or 0) > 2 and (P.menuDrawn or 0) > before + 20, "the pause menu up for %.1f s, the room drawn %d times", P.pausedFor or 0, (P.menuDrawn or 0) - before)
  shot("esc_back")
  ok(St().inside(), "still in there after the pause menu"); goOut()
end
function MODE.cost()
  goIn(); local sum, count = 0, 0
  St().timing = function(s) sum, count = sum + s, count + 1 end
  local t, f = os.clock(), 0; while os.clock() - t < 4 do f = f + 1; yield() end
  St().timing = nil
  ok(count > 50 and sum / count < 0.004, "the room: %.2f ms a frame (%d frames, %.0f fps in there)", 1000 * sum / math.max(1, count), count, f / 4)
  goOut()
end

-- every frame of the game's pause: a picture, then ESC again
function P.paused()
  if not co then return end
  local now = os.clock()
  if not P.pausedFor then P.pausedFor, P.pausedAt, P.step = 0, now, 0 end
  P.pausedFor, P.menuDrawn = now - P.pausedAt, St().state().drawn
  if P.step == 0 and P.pausedFor > 1.2 then P.step = 1; n = n + 1; T.log("SHOT st_%03d_esc_menu", n)
  elseif P.step == 1 and P.pausedFor > 2.5 then P.step = 2; key("tap", "ESC") end
end

function P.register(scenarios, t, h)
  T, H = t, h
  scenarios.store = {
    { at = 30, run = function()
        local c = H.modCfg
        c.carJobHot, c.taxiFares, c.deliveries, c.getaways, c.streetLife = false, false, false, false, false
        H.placeOnOpenRoad(T)
        local hl = require("scripts/ModtownMadness/hudline")
        co = coroutine.create(function()
          wait(1.5)
          for mode in (os.getenv("MODTOWN_TEST_TO") or "look"):gmatch("[^+]+") do
            texts = {}
            local good, err = pcall(MODE[mode])
            watch = nil
            if not good and err ~= "stop" then ok(false, "%s: %s", mode, tostring(err)) end
            key("release", "")
            if not good then shot("fail_" .. mode); wait(0.5) end
          end
          ok(not St().lastError, "no error drawing it %s", tostring(St().lastError or ""))
          T.log("INFO %d failed", fails); wait(0.3)
        end)
        P.line = hl
      end },
    { from = 31, to = 1e9, each = function()
        if not co then return end
        local s = P.line and P.line.state()
        local text = s and s.cur and s.cur.text
        if text and texts[#texts] ~= text then texts[#texts + 1] = text end
        if P.calm ~= false then api().clearWanted("test") end
        local good, err = coroutine.resume(co)
        if not good then T.log("RESULT FAIL store: %s", tostring(err)) end
        if coroutine.status(co) == "dead" then co = nil; T.quit() end
      end },
    { at = 1e9, done = true },
  }
  scenarios.store.paused = P.paused
  -- (at night in the rain)
  scenarios.store_night = setmetatable({ timeOfDay = 3, weather = 3 }, { __index = scenarios.store })
  for k, e in ipairs(scenarios.store) do scenarios.store_night[k] = e end
end
return P
