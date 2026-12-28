-- Modtown Madness 2 autotest: what the play-test of the seven gta branches
-- together found (gta-next branch, 2026-12-28), a check for each fix. Modes
-- of gta_next (gtanext.lua): gta_next to=pt_<mode>[+pt_<mode>...] [city=london]
--
--   pt_hints   line 1: a hint doesn't come back once it's no longer so (the
--              repair paid, the package taken, the garage left, home after a
--              rampage), one cut short again and again gives up; one that
--              still holds comes back

--   pt_line2   line 2 is back within a frame or two of any line-1 message
--              coming up or running out (shots line2_up, line2_out)
--   pt_exit    a car order delivered: you stand on the pavement; E at a
--              garage: out on the pavement's side
--   pt_corner  the marks for the cops keep clear of the top right corner:
--              stars, health, vest, nitro (shot pt_corner)
--   pt_words   news of the chase before isn't told after a bust; a garage's
--              offer doesn't cover "Stop! Thief!"
--   pt_kept    buying a car says which one it replaces; at home U all the way
--              round gives you yourself back, clothes and all
--   pt_onecar  bust in a stolen car: your own car is given back, and gone
--              from where you left it; the stolen one's kind stays
--   pt_order   on foot with a car order: line 2 names the car to find, not
--              the way to the garage, also at the garage; out of the ordered
--              car: the garage's way
--   pt_stop    a mission's stop: 24 m off is near enough once you've been
--              nearer; stopped there with stars line 2 says so, line 1 once;
--              line 2 begins with a capital

local P = {}

function P.register(F)
  local M, h = F.MODE, F.h
  local v, flat, api, cfg, save, ok, need, wait, untilTrue = h.v, h.flat, h.api, h.cfg, h.save, h.ok, h.need, h.wait, h.untilTrue
  local shot, tap, said, ground = h.shot, h.tap, h.said, h.ground
  local T, H = h.T, h.H
  local hud = h.hud

  local function damage(k) local d = Player.Car.CarDamage; d:AddDamage(d.MaxDamage * k) end
  -- how often a text went up since `since`
  local function times(text, since)
    local n = 0
    for _, e in ipairs(hud()) do if e.at >= since and e.text:find(text, 1, true) then n = n + 1 end end
    return n
  end
  local function say(text, secs) api().hudMessage(text, secs or 2.0, "event", "pt31") end
  local function garage(k) return api().jobs.garages()[k or 1] end
  local function carTo(g, along)
    local _, d = H.CJ.approachLine(g)
    H.CJ.placeCar(g.pos + d * (along or 0), d)
  end

  function M.pt_stop()
    h.quietCops()
    cfg().carJobFirstDelay, cfg().contactAsk = 1e9, false
    local ms = api().jobs.missions
    save().data().missions = 1
    tap("M")
    need(untilTrue(4, function() return ms.active() end), "mission 2")
    local m = ms.state().m
    need(untilTrue(20, function() return m.next end), "its lock-up picked")
    local s = m.spot
    H.CJ.placeCar(ground(s.kerb - s.fwd * 9, 3), s.fwd); wait(1)
    ms.spareCar(m.model); wait(1.5)
    need(m.phase == "deliver", "in the car (%s)", tostring(m.phase))
    local dest = m.dest
    local function off(d) H.CJ.placeCar(ground(dest.kerb - dest.fwd * d, 4), dest.fwd) end
    local function line() return tostring(require("scripts/ModtownMadness/wanted").line2) end
    -- with stars
    h.stars(1)
    off(60); wait(1.2)
    ok(line():find("^%u") or line():find("^%d"), "with a star, on the way: '%s'", line())
    local t0 = os.clock()
    off(5); wait(10)
    shot("pt_stop_stars")
    ok(line():find("ose the cops first"), "stopped there with a star, line 2: '%s'", line())
    ok(times("Lose the cops first", t0) == 1, "line 1 said 'Lose the cops first' %d times in 10 s", times("Lose the cops first", t0))
    off(60)
    wait(0.5); api().clearWanted("test"); wait(1)
    -- "stop here", then stopped a little short
    cfg().missionStopTime = 1e9
    off(16)
    need(untilTrue(3, function() return tostring(api().jobs.state().line):find("stop here") end), "at 16 m: '%s'", tostring(api().jobs.state().line))
    off(24); wait(1.2)
    local text = tostring(api().jobs.state().line)
    cfg().missionStopTime = 0.6
    ok(untilTrue(4, function() return not ms.active() end), "rolled back to %.1f m ('%s'): the mission ends", flat(T.carPos(), dest.kerb), text)
  end

  function M.pt_exit()
    h.quietCops()
    -- (by the door on the pavement's side: h.getIn's side is the traffic's)
    local function back(g)
      local m = Player.Car:GetICS():GetMatrix()
      local r, c = m:GetRow(0), m:GetRow(3)
      local k = (g.walk.x - c.x) * r.x + (g.walk.z - c.z) * r.z > 0 and 1 or -1
      api().placePed(ground(c + r * (k * (Player.Car.CarSim.Size.x / 2 + 0.8))), math.atan(-r.x * k, -r.z * k)); wait(0.4)
      tap("E")
      need(untilTrue(8, function() return not api().isOnFoot() and not api().entryCam().busy() end), "E: in again"); wait(0.5)
    end
    local last
    cfg().missions = false
    for k, g in ipairs(api().jobs.garages()) do
      -- E in the ring, on the lane traffic drives there
      if last then back(last) end
      last = g
      carTo(g); wait(1)
      h.getOut()
      local p, c = api().getPosition(), T.carPos()
      ok(flat(p, g.walk) < flat(c, g.walk), "%s, E: you %.1f m from the pavement spot, the car %.1f m", g.name, flat(p, g.walk), flat(c, g.walk))
      shot("pt_exit_e" .. k)
      back(g)
      -- delivered
      carTo(g, 40); wait(0.5)
      api().jobs.postOrder(string.lower(tostring(api().getCarName())), { hot = false })
      local o = api().jobs.order()
      o.garage = g
      local t0 = os.clock()
      carTo(g)
      need(untilTrue(8, function() return said("Delivered!", t0) end), "%s: delivered", g.name)
      wait(0.6)
      p = api().getPosition()
      ok(flat(p, g.walk) < 1.5, "%s, delivered: you %.1f m from the pavement spot, %.1f m from the car, %.2f m over it", g.name, flat(p, g.walk),
         flat(p, T.carPos()), p.y - g.walk.y)
      shot("pt_exit_d" .. k)
      api().jobs.state().spent.switches = -1  -- (the same car serves for the next garage)
      wait(1)
    end
  end

  function M.pt_corner()
    h.quietCops()
    save().setExtra("up_nitro", "1"); save().setExtra("up_vest", "50")
    api().setHealth(60)
    h.stars(3)
    h.key("UP", true); h.key("LSHIFT", true); wait(1.2); h.key("LSHIFT", false); h.key("UP", false); h.key("SPACE", true); wait(1.5)
    local B = api().hudBar
    local s = B.state()
    cfg().hudBarEvery = 1e9; s.pollIn = 1e9
    s.stars, s.max, s.health, s.armour, s.lost = 3, 5, 0.6, 1, 0.4
    -- four cops ahead right, where p229 had them
    local m = Player.CamView.CurrentCamera:GetMatrix()
    local r, f = m:GetRow(0), m:GetRow(2) * -1.0
    for k, a in ipairs({ 40, 50, 60, 75 }) do
      local x = r * math.sin(math.rad(a)) + f * math.cos(math.rad(a))
      s.cops[k].d, s.cops[k].x, s.cops[k].z = 20 + 20 * k, x.x * 40, x.z * 40
    end
    s.n = 4
    wait(0.3); shot("pt_corner")
    local ratio = api().screen.ratio
    local bad = 0
    for a = 37, 180 do
      for _, size in ipairs({ 0.018, 0.034 }) do
        local x, y = B.tickAt(math.sin(math.rad(a)), math.cos(math.rad(a)), size)
        if x + size * 1.35 / ratio > 1 - 0.27 / ratio and y - size * 1.35 < s.below - 1e-6 then bad = bad + 1 end
      end
    end
    ok(bad == 0 and s.below > 0.2, "the corner reaches down to %.2f: %d marks over it", s.below, bad)
    cfg().hudBarEvery = 0.2; s.pollIn = 0
    h.key("SPACE", false)
  end

  function M.pt_words()
    h.quietCops()
    cfg().news, cfg().carJobs = true, false
    local C = api().chatter()
    local function news() local t = {}; for _, d in ipairs(C.state().deeds) do t[#t + 1] = d.what end return table.concat(t, " ") end
    C.state().deeds = {}
    C.did("jump", { n = 30 }); C.did("escape"); C.did("busted")
    ok(news() == "jump busted", "an escape, then a bust: news about '%s'", news())
    C.did("escape")
    ok(news() == "jump escape", "then an escape: '%s'", news())
    -- "Stop! Thief!" with an offer due
    h.getOut()
    local g = garage()
    api().placePed(g.walk, 0)
    need(untilTrue(12, function() return said("Nitro") end), "a garage's offers")
    need(untilTrue(12, function() return C.free() end), "line 1 free")
    local t0 = os.clock()
    C.say('"Stop! Thief!"', 3.0, "info")
    api().shop.state().hintIn = 0.2
    untilTrue(5, function() return said("Nitro", t0) or said("N: next", t0) end)
    local e = said("Nitro", t0) or said("N: next", t0)
    ok(e and e.at - t0 > 2.8, "the next offer %.1f s after it", e and e.at - t0 or -1)
  end

  function M.pt_kept()
    h.quietCops()
    cfg().carJobs = false
    save().data().cash = 30000
    save().setExtra("up_nitro", "1"); save().setExtra("up_body", "2"); save().setExtra("up_vest", "50")
    save().setExtra("car_" .. h.city(), "vpcaddie:0")
    h.getOut()
    local g = garage()
    api().placePed(g.walk, 0)
    need(untilTrue(12, function() return said("U: ") end), "a car for sale")
    wait(0.5)
    local t0 = os.clock()
    tap("U")
    need(untilTrue(4, function() return said("Bought the", t0) end), "bought")
    local e
    untilTrue(6, function() e = said("It replaces your", t0); return e end)
    ok(e and #e.text <= 30, "'%s'", tostring(e and e.text))
    -- you
    local home = api().home()
    api().placePed(home.state().spot.walk, 0); wait(3)
    tap("N"); wait(0.6)
    local name, look = api().getPedName(), api().getPedVariant()
    local n = #home.people()
    for _ = 1, n do tap("U"); wait(0.6) end
    ok(api().getPedName() == name and api().getPedVariant() == look, "U %d times: '%s' in %s, was '%s' in %s", n, api().getPedName(),
       tostring(api().getPedVariant()), name, tostring(look))
  end

  function M.pt_onecar()
    h.quietCops()
    local own = string.lower(tostring(api().getCarName()))
    local function count(model)
      local n = 0
      for _, e in ipairs(api().parkedCars()) do if string.lower(e.basename) == model then n = n + 1 end end
      return n
    end
    -- take one off the street
    h.getOut()
    local other = own == "vpbug" and "vpcaddie" or "vpbug"
    local c = T.carPos()
    local f = Player.Car:GetICS():GetMatrix():GetRow(2) * -1.0
    local m = (function(o)
      return Matrix34(o.m00, o.m01, o.m02, o.m10, o.m11, o.m12, o.m20, o.m21, o.m22, o.m30, o.m31, o.m32)
    end)(Player.Car:GetICS():GetMatrix())
    local at = c + f * 9
    m.m30, m.m31, m.m32 = at.x, ground(at).y + 0.4, at.z
    api().parkCar(other, 0, m); wait(1)
    local r = Player.Car:GetICS():GetMatrix():GetRow(0)
    api().placePed(ground(at - r * 1.9), 0); wait(0.4)
    tap("E")
    need(untilTrue(8, function() return not api().isOnFoot() and string.lower(tostring(api().getCarName())) == other end), "in the '%s'", other)
    ok(count(own) == 1, "your '%s' left standing: %d", own, count(own))
    wait(1)
    api().forceRespawn("busted")
    need(untilTrue(15, function() return api().isOnFoot() and string.lower(tostring(api().getCarName())) == own end), "busted: your '%s' given back", own)
    wait(1); shot("pt_onecar")
    ok(count(own) == 0, "and standing where you left it: %d", count(own))
  end

  function M.pt_order()
    h.quietCops()
    cfg().missions = false
    local function line() return tostring(api().jobs.state().line) end
    api().jobs.postOrder("va_eurovan_f", { hot = false })
    local o = api().jobs.order()
    h.getOut(); wait(1.5)
    shot("pt_order_foot")
    ok(line():find("^Need: "), "on foot, a van ordered: '%s'", line())
    api().placePed(ground(o.garage.pos), 0); wait(1.5)
    ok(line():find("^Need: "), "on foot at its garage: '%s'", line())
    api().jobs.postOrder(string.lower(tostring(api().getCarName())), { hot = false }); wait(1.5)
    ok(not line():find("^Need"), "out of the ordered car: '%s'", line())
  end

  function M.pt_line2()
    cfg().missions = false  -- (its hint, longer than ours, would hold the line)
    need(untilTrue(12, function() return (api().jobs.state().line or "") ~= "" end), "line 2: '%s'", tostring(api().jobs.state().line))
    api().jobs.state().nextIn = 600
    wait(5)
    local worst, wasUp = 0, nil
    -- the longest line 2 is gone: from a line-1 change to the next time it's put
    for k = 1, 6 do
      wait(0.23 * k)
      local t0 = os.clock()
      say("Message " .. k, 1.0)
      local up = untilTrue(1, function() return (api().jobs.state().linePut or 0) >= t0 end)
      if k == 6 then shot("pt_line2_up") end
      -- (its time is up)
      need(untilTrue(6, function() local c = api().hudLine().cur; return not c or not c.up end), "message %d ran out", k)
      local t1 = os.clock()
      local out = untilTrue(1, function() return (api().jobs.state().linePut or 0) >= t1 - 0.001 end)
      if k == 6 then shot("pt_line2_out") end
      worst = math.max(worst, up or 1, out or 1)
      T.log("message %d: line 2 back %.3f s after it came up, %.3f s after it ran out", k, up or -1, out or -1)
    end
    ok(worst < 0.06, "line 2 gone for %.3f s at most", worst)
  end

  function M.pt_hints()
    h.quietCops()
    local d = save().data()
    -- the repair
    d.cash = 9000
    cfg().shopHintEvery, cfg().carJobs = 30, false
    damage(0.2)
    carTo(garage())
    need(untilTrue(8, function() return said("U: repair") end), "the repair hint at the garage")
    wait(0.6); tap("U")
    need(untilTrue(2, function() return said("Repaired") end), "U: repaired, $%d left", d.cash)
    local t0 = os.clock()
    wait(4.2); shot("pt_repaired")
    ok(times("U: repair", t0) == 0, "after the repair: 'U: repair' came back %d times", times("U: repair", t0))
    -- a hint that still holds does come back
    damage(0.2); carTo(garage(), 60); wait(1.5); carTo(garage())
    t0 = os.clock()
    need(untilTrue(8, function() return said("U: repair", t0) end), "the repair hint again")
    wait(0.4); say("Something else", 1.5)
    t0 = os.clock()
    ok(untilTrue(3, function() return said("U: repair", t0) end), "one that still holds comes back")
    Player.Car:ClearDamage()
    -- the shop's offer, the garage left
    t0 = os.clock()
    h.getOut()
    local g = garage()
    api().placePed(g.walk, 0)
    need(untilTrue(12, function() return said("Nitro", t0) end), "an offer on foot")
    api().placePed(ground(g.walk + g.fwd * 40, 4), 0); wait(0.3)
    say("Something else", 1.5)
    t0 = os.clock()
    wait(3.5)
    ok(times("Nitro", t0) == 0, "40 m from the garage: its offer came back %d times", times("Nitro", t0))
    h.getIn(); wait(1)
    -- the package
    save().setExtra("package_hints", nil)
    local pk = api().pickups()
    local e
    for _, x in ipairs(pk.state().all) do if x.kind == "package" and not e then e = x end end
    pk.state().hintIn, pk.state().hinted = 0, {}
    h.getOut()
    t0 = os.clock()
    api().placePed(v(e.x + 5, e.y, e.z), 0)
    need(untilTrue(6, function() return said("A package is hidden", t0) end), "the package hint")
    api().placePed(v(e.x, e.y, e.z), 0)
    need(untilTrue(3, function() return said("Package 1 of", t0) end), "the package taken")
    t0 = os.clock()
    wait(4.5)
    ok(times("A package is hidden", t0) == 0, "after it: the hint came back %d times", times("A package is hidden", t0))
    -- a rampage over, then home
    local R = api().rampage()
    local s = R.state()
    s.last = { spot = s.spots[1], dmg = 0, till = s.t + 14, sayIn = 0.1 }
    t0 = os.clock()
    need(untilTrue(6, function() return said("again", t0) end), "the rampage's 'again'")
    local home = api().home().state().spot
    api().setHealth(40)
    api().placePed(home.walk, 0)
    need(untilTrue(4, function() return said("Home.", t0) end), "home")
    t0 = os.clock()
    wait(4)
    ok(times("again", t0) == 0, "at home: 'again' came back %d times", times("again", t0))
    -- cut short every 1.2 s
    api().hudMessage("A running reading", 2.5, "info", "pt31b")
    t0 = os.clock() - 0.05
    for k = 1, 6 do wait(0.5); say("News " .. k, 0.7); wait(0.9) end
    ok(times("A running reading", t0) <= 3, "one cut short 6 times went up %d times (want 3 at most)", times("A running reading", t0))
  end
end

return P
