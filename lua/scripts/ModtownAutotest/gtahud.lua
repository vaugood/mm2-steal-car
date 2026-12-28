-- Modtown Madness 2 autotest: the drawn HUD, BUSTED / WASTED and the arrest on
-- foot (gta-hud branch: screen.lua, hudbar.lua, outcome.lua).
-- Registered from main.lua. Memory-only career, the jobs quiet.
--
--   gta_hud to=<mode> [city=london] [-width 1280 -height 720]
--     views   for the pictures: a frame round the window, a title, the bar with
--             everything in it; the car's cameras (real C), looking back, on
--             foot, first person, both HUD maps; then SetFade over it all
--     bar     cash up and down, the stars, health, a job's target alone on line 2,
--             the stars flash unseen, a cop behind gets a mark.
--             cfg=hudBar:false must FAIL
--     bust    a real bust in the car: scene, black, bill, fade in, times.
--             cfg=bustScene:false and cfg=bustFee:false must FAIL
--     shot / hit / water / poor / mission / nostars   what the bill is
--     error   the mod's update dies in the black: the picture comes back.
--             to=errorstay (no fade to clear behind it) must FAIL
--     level   the level ends in the black; the next one is bright
--     reset   the mod's onReset in the scene
--     off     hudBar, bustScene, bustFee, wastedFee, bustFair false: as 0.3.20
--     standoff   3 stars, gun out, a police car 7 m off: no arrest in 8 s; then
--             it's put beside you: busted after the grace.
--             cfg=bustFair:false must FAIL
--     nogun   the same with the gun away: busted as ever
--     officer real: he gets out, reaches you, the arrest takes the grace
--     queue   "The cops are searching" waiting when the bust comes: dropped.
--             cfg=hudRefuseDrop:false must FAIL
--     cost    ms a frame of it all

local F = {}
local T, H, co

local function v(x, y, z) return Vector3(x, y, z) end
local function api() return H.onfootApi() end
local function bar() return api().hudBar.state() end
local function money() return require("scripts/ModtownMadness/persist") end
local failed = false
local function ok(c, fmt, ...)
  T.log("RESULT %s " .. fmt, c and "ok" or "FAIL", ...)
  if not c then error("stop", 0) end
end
local function wait(s) local t = os.clock(); while os.clock() - t < s do coroutine.yield() end end
local function untilTrue(s, fn)
  local t = os.clock()
  while os.clock() - t < s do
    if fn() then return os.clock() - t end
    coroutine.yield()
  end
end
local function shot(n) T.log("SHOT gh_%s", n); wait(0.45) end
local function key(how, k) T.log("KEYS %s %s", how, k or "") end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function groundY(p) local g = PHYS:Collide(v(p.x, p.y + 2, p.z), v(p.x, p.y - 3, p.z)); return g and g.Point.y end
local said = {}
local function heard(text, since)
  for _, m in ipairs(said) do if m.t >= (since or 0) and m.text:find(text, 1, true) then return m end end
end
local function getOut()
  key("tap", "E")
  ok(untilTrue(6, function() return api().isOnFoot() and not api().entryCam().busy() end), "on foot")
  wait(0.3)
end
local function stars(n, kind)
  if kind then api().crimeStats().list[1] = { kind = kind, seen = true, at = os.clock() } end
  while api().getWanted() < n do api().raiseWanted("test") end
end
-- a police car standing `gap` m (centre to centre) from `at`, `side` way
local function copAt(i, q, f)
  local cop = AIMAP:Police(i)
  local sim = cop.Car.CarSim
  sim.ResetPosition = v(q.x, (groundY(q) or q.y) + 0.5, q.z)
  sim.ResetRotation = math.atan(-f.x, -f.z)
  cop:Reset()
  return cop
end
local function facing() local h = api().getHeading(); return v(math.sin(h), 0, math.cos(h)) end
local function noCops()
  H.modCfg.alertRange, H.modCfg.dispatchRange = { 0, 0, 0, 0, 0 }, 0
  H.modCfg.escapeTime, H.modCfg.starEvery = 1e6, 1e9
end

-- every black the mod asks for: { t, a }
local blacks, frame = {}, 0
local function watchBlack()
  local s = api().screen
  local was = s.black
  s.black = function(a) blacks[#blacks + 1] = { t = os.clock(), a = a, frame = frame }; return was(a) end
end

local MODE = {}

function MODE.views()
  noCops()
  money().data().cash = 1234
  local s = api().screen
  s.onDraw(function()
    local r = s.ratio
    s.rect(0, 0, 0.01 / r, 1, "red"); s.rect(1 - 0.01 / r, 0, 0.01 / r, 1, "red")
    s.rect(0, 0, 1, 0.01, "blue"); s.rect(0, 0.99, 1, 0.01, "blue")
    s.rect(0.5 - 0.05 / r, 0.45, 0.1 / r, 0.1, "white", 0.5)  -- (a square)
  end)
  api().setHealth(60)
  stars(3)
  local function look(n)
    s.title("Ab $1,250", "The quick brown fox: 0123456789!?", 3, "yellow"); wait(0.8); shot("v_" .. n); wait(0.3)
  end
  look("car1"); key("tap", "C"); wait(0.8); look("car2"); key("tap", "C"); wait(0.8); look("car3")
  key("tap", "C"); wait(0.8); look("car4")
  pcall(function() Player.HUD:ActivateDash() end); wait(0.8); look("dash"); pcall(function() Player.HUD:DeactivateDash() end); wait(0.5)
  key("tap", "F"); wait(0.5); key("down", "LCTRL"); wait(0.8); look("back"); key("up", "LCTRL"); wait(0.5)
  Player.HUD.Map:SetMapMode(1); wait(0.4); look("map1")
  Player.HUD.Map:SetMapMode(2); wait(0.4); look("map2"); Player.HUD.Map:SetMapMode(0)
  getOut(); look("foot"); key("tap", "C"); wait(0.8); look("first")
  -- SetFade: over the HUD's text and ours?
  api().hudMessage("Text under the fade", 5)
  s.title("Fade", "half black", 5, "white")
  local t0 = os.clock()
  while os.clock() - t0 < 1.2 do s.black(0.5); coroutine.yield() end
  T.log("SHOT gh_v_half")
  t0 = os.clock(); while os.clock() - t0 < 0.6 do s.black(0.5); coroutine.yield() end
  T.log("SHOT gh_v_full")
  t0 = os.clock(); while os.clock() - t0 < 0.6 do s.black(1); coroutine.yield() end
  wait(1.2); shot("v_after")
  ok(s.lastError == nil and s.state().stats.frames > 300, "%d frames drawn, %d vertices in the last, errors: %s",
     s.state().stats.frames, s.state().stats.verts, tostring(s.lastError))
end

function MODE.bar()
  noCops()
  local d = money().data()
  d.cash = 1000; wait(0.5)
  bar().deltaT = 0; wait(1); shot("bar1_quiet")
  money().earn("stunt", 250); wait(0.25)
  local mid = bar().shown
  T.log("SHOT gh_bar2_up"); wait(0.8)
  ok(mid and mid > 1000 and mid < 1250 and bar().shown == 1250 and bar().deltaText == "+$250", "$250 earned: %s on the way, then %s, '%s'",
     tostring(mid), tostring(bar().shown), tostring(bar().deltaText))
  wait(2.5); money().spend("test", 400); wait(0.8); shot("bar3_down")
  ok(bar().shown == 850 and bar().deltaText == "-$400", "$400 spent: %s, '%s'", tostring(bar().shown), tostring(bar().deltaText))
  api().setHealth(55); stars(2); wait(0.6)
  ok(bar().stars == 2 and math.abs(bar().health - 0.55) < 0.01, "%s stars, health %.2f", tostring(bar().stars), bar().health or -1)
  local text = tostring(api().wantedInfo().hud)
  ok(text:find("WANTED %*%*"), "W.info().hud as before: '%s'", text)
  shot("bar4_stars")
  -- nobody sees you (no cop after you, "calm" counts by distance)
  H.modCfg.escapeTime = 10
  local s = untilTrue(12, function() return bar().lost and bar().lost > 0.45 end)
  ok(s, "unseen: the stars flash, the bar at %.2f", bar().lost or -1)
  T.log("SHOT gh_bar5_lost"); wait(0.2); T.log("SHOT gh_bar6_lost"); wait(0.5)
  H.modCfg.escapeTime = 1e6
  -- a cop behind and one to the left: marks there
  getOut()
  local p, f = api().getPosition(), facing()
  local a = copAt(0, v(p.x - f.x * 25, p.y, p.z - f.z * 25), f)
  H.modCfg.bustTime = 1e6
  H.modCfg.alertRange, H.modCfg.dispatchRange = { 300, 300, 300, 300, 300 }, 600
  ok(untilTrue(15, function() return bar().n > 0 end), "%d mark(s), the nearest cop #%s %.0f m off", bar().n, tostring(bar().cops[1].i), bar().cops[1].d)
  ok(bar().n <= H.modCfg.hudCopTicks, "never more than %d", H.modCfg.hudCopTicks)
  shot("bar7_cop"); wait(1.5); shot("bar8_cop")
  ok(api().screen.lastError == nil, "no draw error (%s)", tostring(api().screen.lastError))
end

-- the scene from the first frame of the respawn to the end of the fade in
local function scene(kind, name, pay, line)
  local t0 = os.clock()
  local cash = money().cash()
  local n0 = #blacks
  wait(0.3); T.log("SHOT gh_%s1", name)
  ok(api().screen.busy(), "the title is up ('%s')", tostring((api().screen.state().title or {}).text))
  wait(0.9); T.log("SHOT gh_%s2", name)
  T.log("  sub '%s'", tostring((api().screen.state().title or {}).sub))
  ok(untilTrue(5, function() return not api().respawnPending() end), "released %.2f s after", os.clock() - t0)
  local cut = os.clock()
  local at = blacks[#blacks]
  ok(at and at.a >= 1 and frame - at.frame <= 1, "black at the cut (%.2f), %d frame(s) and %.2f s ago", at and at.a or -1, at and frame - at.frame or -1, at and cut - at.t or -1)
  T.log("SHOT gh_%s3_cut", name)
  ok(untilTrue(3, function() return not api().outcome.scene() end), "the scene is over %.2f s after it began", os.clock() - t0)
  ok(os.clock() - t0 < 4, "under 4 s")
  wait(0.2)
  local last = blacks[#blacks]
  ok(#blacks > n0 and last.a == 0 and api().screen.state().stats.black == 0, "the picture is clear (%s)", tostring(last.a))
  shot(name .. "4")
  if pay then ok(cash - money().cash() == pay, "%s: $%d of $%d (want $%d)", kind, cash - money().cash(), cash, pay) end
  if line then ok(untilTrue(4, function() return heard(line, t0) end), "line 1: '%s'", (heard(line, t0) or { text = said[#said].text }).text) end
  wait(0.6); shot(name .. "5")
end

function MODE.bust()
  -- a police car beside yours, you stand: the real bust
  money().data().cash = 5400
  H.modCfg.alertRange = { 300, 300, 300, 300, 300 }
  local m = Player.Car.Instance:GetMatrix()
  local c, b = m:GetRow(3), m:GetRow(2)
  copAt(0, v(c.x + b.x * 14, c.y, c.z + b.z * 14), v(-b.x, 0, -b.z))
  stars(3, "cop_ram"); key("down", "SPACE")
  ok(untilTrue(25, function() return api().respawnPending() end), "%s", tostring(api().respawnPending()))
  key("release")
  scene("bail", "bust", 300 + 540, "Bail $840: hugged a cop car")
  ok(heard("BUSTED!"), "the tests still hear BUSTED!")
  ok(#said[#said].text <= 30, "'%s' fits", said[#said].text)
end
function MODE.shot()
  noCops(); money().data().cash = 2000; getOut(); stars(4)
  api().setHealth(3)
  api().copgunHurt(10, 0)
  ok(untilTrue(2, function() return api().respawnPending() end), "%s by a shot", tostring(api().respawnPending()))
  scene("hospital", "shot", 200, "Hospital $200: duck next time")
end
function MODE.hit()
  noCops(); money().data().cash = 20000; getOut()
  api().setHealth(1)
  api().carHurt()
  ok(untilTrue(2, function() return api().respawnPending() end), "%s by a car", tostring(api().respawnPending()))
  scene("hospital", "hit", 600, "Hospital $600: look both ways")
end
function MODE.poor()
  noCops(); money().data().cash = 40; stars(2); wait(0.3)
  api().clearWanted("BUSTED!"); api().forceRespawn("busted")
  scene("bail", "poor", 40, "Bail $40: ")
  wait(3); stars(1); wait(0.3)
  api().clearWanted("BUSTED!"); api().forceRespawn("busted")
  scene("bail", "broke", 0, "Released on bail")
end
function MODE.nostars()
  noCops(); money().data().cash = 1000; wait(0.5)
  api().forceRespawn("busted")
  scene("bail", "nostars", 0, "Released on bail")
end
function MODE.mission()
  noCops(); money().data().cash = 5000
  H.modCfg.carJobs, H.modCfg.missions = true, true
  key("tap", "M")
  ok(untilTrue(3, function() return api().jobs.missions.active() end), "a mission is on")
  wait(4); stars(2); wait(0.3)
  api().clearWanted("BUSTED!"); api().forceRespawn("busted")
  scene("bail", "mission", 350, "Bail $350: ")
end
function MODE.water()
  -- (footgun.lua's pier) a real drowning
  noCops(); money().data().cash = 5000
  getOut()
  api().placePed(v(-665, 2, -800), math.pi); wait(0.5)
  key("down", "UP")
  ok(untilTrue(25, function() return api().respawnPending() end), "%s", tostring(api().respawnPending()))
  key("release")
  scene("hospital", "water", 0, "Fished out, no charge")
end

local BOOM = "gta-hud test: the update dies here"
local function dieInBlack(stay)
  noCops(); money().data().cash = 1000
  local s = api().screen
  if stay then
    -- (control: the black set without the fade to clear behind it)
    s.black = function(a) gfxPipeline.SetFade(Vector4(0, 0, 0, math.max(0, math.min(1, a)))) end
  end
  stars(1); wait(0.3); api().clearWanted("BUSTED!"); api().forceRespawn("busted")
  untilTrue(3, function() return (api().respawnPending() == nil) end)
  local M = modsystem.getMod("modtownmadness")
  local upd = M.onUpdate
  M.onUpdate = function() end   -- (nothing of the mod runs any more: as after an error)
  T.log("the mod's update stopped in the black"); T.log("SHOT gh_err1"); wait(1.6)
  T.log("SHOT gh_err2"); wait(0.5)
  M.onUpdate = upd
  return s
end
function MODE.error() dieInBlack(false); T.log("RESULT ok look at gh_err1 (dark) and gh_err2: must be clear"); wait(1) end
function MODE.errorstay() dieInBlack(true); T.log("RESULT ok control: gh_err2 must be black"); wait(1) end

local FLAG = "modtown_gtahud_level.txt"
function MODE.level()
  noCops()
  local f = io.open(FLAG, "r")
  if f then
    f:close(); os.remove(FLAG)
    wait(1.5); shot("level2")
    ok(not api().outcome.scene() and api().screen.state().stats.black == 0, "the next level: no scene, no black")
    money().data().cash = 777; wait(1)
    ok(bar().shown == 777, "the bar counts again (%s)", tostring(bar().shown))
    stars(1); wait(0.3); api().clearWanted("BUSTED!"); api().forceRespawn("busted")
    scene("bail", "level3", 177, "Bail $177: ")
    return
  end
  stars(1); wait(0.3); api().clearWanted("BUSTED!"); api().forceRespawn("busted")
  ok(untilTrue(4, function() local b = blacks[#blacks]; return b and b.a > 0.6 end), "going black")
  f = io.open(FLAG, "w"); f:write("1"); f:close()
  T.log("ending the level (Game:BeDone) in the black"); key("release")
  Game:BeDone(); wait(60)
end
function MODE.reset()
  noCops(); stars(1); wait(0.3); money().data().cash = 900
  api().clearWanted("BUSTED!"); api().forceRespawn("busted"); wait(2.3)
  modsystem.getMod("modtownmadness").onReset(); wait(0.3)
  ok(not api().outcome.scene() and api().screen.state().stats.black == 0 and not api().screen.busy(), "the reset ends the scene")
  shot("reset")
  ok(money().cash() == 900, "no bill")
end
function MODE.off()
  local c = H.modCfg
  noCops()
  ok(c.hudBar == false and c.bustScene == false and c.bustFee == false and c.bustFair == false, "all off")
  money().data().cash = 5000; stars(3); wait(0.8); shot("off1")
  ok(#blacks == 0 and api().screen.state().drawers == 0, "nothing drawn")
  api().clearWanted("BUSTED!"); api().forceRespawn("busted"); wait(1); shot("off2")
  ok(untilTrue(5, function() return not api().respawnPending() end), "released"); wait(0.5); shot("off3")
  ok(heard("Released on bail") and money().cash() == 5000 and #blacks == 0, "no bill, no black: '%s'", said[#said].text)
end

-- on foot, 3 stars, a police car standing `gap` m from you, held there
local heldCop
local function standOff(gap, gun)
  local c = H.modCfg
  c.footCop, c.starEvery, c.copGunStars = false, 1e9, 9
  money().data().cash = 1000
  getOut()
  local p, f = api().getPosition(), facing()
  if gun then key("tap", "F"); ok(untilTrue(2, function() return api().gun().state().out end), "the gun is out") end
  c.gunAway = 1e6
  local cop = copAt(0, v(p.x + f.x * gap, p.y, p.z + f.z * gap), v(-f.z, 0, f.x))
  stars(3); cop.ChasePlayers = true
  ok(untilTrue(20, function() cop:SetSpeedCap(0) return cop.InPursuit end), "cop #0 is after you, %.1f m off",
     cop.Car.Instance:GetMatrix():GetRow(3):Dist(api().getPosition()))
  heldCop = cop
  return cop
end
local function sample(s)
  local t0 = os.clock()
  local most = 0
  while os.clock() - t0 < s do
    if api().respawnPending() then return os.clock() - t0, most end
    most = math.max(most, api().wantedInfo().bustedFor)
    coroutine.yield()
  end
  return nil, most
end
function MODE.standoff()
  local cop = standOff(7.5, true)
  T.log("SHOT gh_so1")
  local at, most = sample(8)
  ok(not at, "gun out, a police car %.1f m off: %s in 8 s (timer up to %.2f)",
     cop.Car.Instance:GetMatrix():GetRow(3):Dist(api().getPosition()), at and "BUSTED" or "not busted", most)
  -- beside you
  heldCop = nil
  local p, f = api().getPosition(), facing()
  copAt(0, v(p.x + f.x * 2.2, p.y, p.z + f.z * 2.2), v(-f.z, 0, f.x)); cop.ChasePlayers = true
  untilTrue(10, function() cop:SetSpeedCap(0) return cop.InPursuit end)
  heldCop = cop
  T.log("SHOT gh_so2")
  at, most = sample(15)
  T.log("the nearest car body %.2f m off", api().outcome.state().gap or -1)
  ok(at and at > 4, "beside you (%.1f m): %s after %.1f s", cop.Car.Instance:GetMatrix():GetRow(3):Dist(api().getPosition()), at and "BUSTED" or "not busted", at or 15)
end
function MODE.nogun()
  local cop = standOff(7.5, false)
  local at = sample(8)
  ok(at and at < 4, "no gun, a police car %.1f m off: %s after %.1f s", cop.Car.Instance:GetMatrix():GetRow(3):Dist(api().getPosition()), at and "BUSTED" or "not busted", at or 8)
end
function MODE.officer()
  local c = H.modCfg
  c.starEvery, c.copGunStars, c.gunAway = 1e9, 9, 1e6
  money().data().cash = 1000
  getOut()
  local p, f = api().getPosition(), facing()
  key("tap", "F"); wait(0.5)
  local cop = copAt(0, v(p.x + f.x * 22, p.y, p.z + f.z * 22), v(-f.x, 0, -f.z))
  stars(3); cop.ChasePlayers = true
  local fc = api().footCop()
  local outAt, near
  local t0 = os.clock()
  local bust = untilTrue(60, function()
    local o = fc.state()
    if o and not outAt then outAt = os.clock(); T.log("the officer is out"); T.log("SHOT gh_of1") end
    local n = api().outcome.state().near
    if n > 0 and not near then near = os.clock(); T.log("the %s reached you", tostring(api().outcome.state().who)); T.log("SHOT gh_of2") end
    if n == 0 then near = nil end
    return api().respawnPending()
  end)
  ok(bust and near, "busted %.1f s after the start", bust or -1)
  local held = os.clock() - near
  ok(held > 4, "%.1f s after he reached you (the grace is %.1f)", held, c.bustFairGrace)
end
function MODE.queue()
  noCops(); money().data().cash = 0; stars(1); wait(3.5)
  local say = modsystem.getMod("modtownmadness").sayCops
  -- (waiting behind another event when the bust comes)
  api().hudMessage("Something else", 2.0, "event", "a"); wait(0.1)
  api().hudMessage("And something more", 2.0, "event", "b")
  say("The cops are searching")
  local h = api().hudLine()
  T.log("line 1 '%s', waiting: %s", tostring(h.cur and h.cur.text), table.concat(h.queue, " | "))
  local t0 = os.clock()
  api().clearWanted("BUSTED!"); api().forceRespawn("busted"); wait(9)
  local m = heard("The cops are searching", t0 + 0.1)
  ok(not m, "after BUSTED: %s", m and ("'" .. m.text .. string.format("' %.1f s later", m.t - t0)) or "nothing about searching")
end
function MODE.cost()
  money().data().cash = 12345
  api().setHealth(50)
  local s = api().screen
  local sum, n, worst, upd, un = 0, 0, 0, 0, 0
  s.timing = function(t) sum, n, worst = sum + t, n + 1, math.max(worst, t) end
  for _, m in ipairs({ api().hudBar, api().outcome }) do
    local u = m.update
    m.update = function(dt) local t = os.clock(); u(dt); upd, un = upd + os.clock() - t, un + 1 end
  end
  H.modCfg.bustTime = 1e6
  local function measure(name, secs)
    sum, n, worst, upd, un = 0, 0, 0, 0, 0
    local t0, frames = os.clock(), 0
    while os.clock() - t0 < secs do frames = frames + 1; coroutine.yield() end
    if n == 0 then T.log("RESULT ok cost %s: nothing drawn, %.0f fps", name, frames / secs) return end
    T.log("RESULT ok cost %s: draw %.3f ms (worst %.2f), update %.3f ms a frame, %d vertices, %d marks, %.0f fps", name, sum / n * 1000, worst * 1000,
          upd / (un / 2) * 1000, s.state().stats.verts, bar().n, frames / secs)
  end
  measure("quiet", 4)
  stars(5); wait(12); 
  -- (on and off by turns in the same chase: what the frame rate owes to it)
  for i = 1, 3 do
    H.modCfg.hudBar = true; measure("5 stars, on " .. i, 4)
    H.modCfg.hudBar = false; measure("5 stars, off " .. i, 4)
  end
  H.modCfg.hudBar = true; wait(0.3); shot("cost")
  s.title("Busted", "Bail $1500", 5, "blue", { dark = 0.6 }); measure("5 stars and a title", 4)
end

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.gta_hud = {
    gameBegins = function() money().useFile(false); return false end,
    { at = 30, run = function()
        local c = H.modCfg
        local mode = os.getenv("MODTOWN_TEST_TO") or "views"
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways, c.stunts, c.pickups = false, false, false, false, false, false, false
        H.placeOnOpenRoad(T)
        api().watchHud(function(text) said[#said + 1] = { t = os.clock(), text = tostring(text) }; T.log("INFO HUD '%s'", tostring(text)) end)
        watchBlack()
        co = coroutine.create(function() wait(1.5); MODE[mode]() end)
      end },
    { from = 31, to = 1e9, each = function()
        frame = frame + 1
        if heldCop then pcall(function() heldCop:SetSpeedCap(0) end) end
        if not co then return end
        local good, err = coroutine.resume(co)
        if coroutine.status(co) ~= "dead" then return end
        co = nil
        T.log("KEYS release")
        if failed then T.quit() return end
        if not good and err ~= "stop" then T.log("RESULT FAIL gta_hud: %s", tostring(err)) end
        T.log("INFO draw error %s, %d frames drawn", tostring(api().screen.lastError), api().screen.state().stats.frames)
        if good then T.quit() return end
        failed = true
        co = coroutine.create(function() shot("zz_fail"); wait(0.3) end)
      end },
    { at = 1e9, done = true },
  }
end

return F
