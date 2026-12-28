-- Modtown Madness 2 autotest: play-test 23 findings (release 0.3.2).
-- Registered from main.lua. Each scenario repeats something seen in turn-
-- based play (logs\20261213-120824-play, sf).
--
--   pt23_stale_hint
--       The shop's respray hint ("N: respray $750, one star less") shown
--       when it no longer holds. At the city's first garage in the car,
--       memory career, no cops sent. Part 1: 1 star, the respray hint
--       goes up, an event cuts it short (so it waits in the queue, as in
--       play), busted at once (api.forceRespawn); 9 s of HUD line 1.
--       Part 2: back in the car at the garage, 1 star, unseen 8 s with the
--       hint up, an event (api.hudMessage) and real N in the same frame
--       (respray: 1 -> 0 stars; in play the hint waited behind "Resprayed"
--       and "Wrong car"); 9 s of HUD line 1. RESULT FAIL when a respray
--       hint is put on line 1 while you have no stars (play: after a bust
--       280 m away on foot, shot p94; after the respray, shot p89).
--       Shots st_after_bust, st_after_respray.
--   pt23_next_offer
--       On foot at the city's first garage, not wanted: the shop's offer
--       goes up ("New Beetle $2000: U buy, N next"); 0.6 s after it, real
--       tap N, and again 1.5 s later. Logs every line-1 text the mod puts
--       up (watchHud) against the offer the shop holds, and shots 0.4 s and
--       1.2 s after each N (no_n1_a, no_n1_b, no_n2_a, no_n2_b). In play the
--       first two N presses advanced the offer (log) but the screen kept
--       "New Beetle" and then showed nothing, so U would have bought a car
--       the screen never named. Then real U. RESULT FAIL when the last
--       line-1 text within 1.2 s of an N isn't the offer the shop moved to,
--       or when U buys a car other than the one line 1 shows. Shot no_bought.
--   pt23_garage_line
--       Line 2 at the garage with the small HUD map: a hot order for a
--       "delivery truck" to the city's longest-named garage, the car (not
--       the ordered model) at that garage: line 2 becomes "Hot delivery
--       truck: you're at the <garage>", which jobs.lua's orderText builds
--       without the hudMapLineMax cut. RESULT FAIL when line 2 is longer
--       than hudMapLineMax (30) with the small map on. Shots gl_line_a,
--       gl_line_b, gl_line (0.5 s apart). to=<label> (underscores for
--       spaces) orders that label instead, e.g. to=box_truck (play: sf's
--       "Hot box truck: you're at the downtown", 37 characters, under the map).
--   pt23_vp_label
--       Car orders for player cars (carJobModels' vp labels) posted in
--       turn: vpauditt, vpdb7 (need "an"), vpbug (control: "a"), small map
--       on. RESULT FAIL when line 1's "New order" doesn't say "an Audi
--       TT" / "an Aston Martin DB7" / "a VW New Beetle". Shots
--       vl_<model>_line1 (the order message), vl_<model>_line2 (the route
--       line under it).

local P = {}
local T, H

local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function shop() return require("scripts/ModtownMadness/shop") end
local function jobs() return require("scripts/ModtownMadness/jobs") end
local function okf(c) return c and "ok" or "FAIL" end
local function tap(k) T.log("KEYS tap %s", k) end

local function quiet()
  local c = H.modCfg
  c.carJobFirstDelay = 999
  c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
  c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
  c.bustTime, c.escapeTime = 999, 999
  c.payoffCopRange = 0
end

local function atGarage(g)
  local _, d = H.CJ.approachLine(g)
  H.CJ.placeCar(g.pos, d)
end

local function smallMap() pcall(function() Player.HUD.Map:SetMapMode(1) end) end

-------------------------------------------------------------------------------
-- pt23_stale_hint
-------------------------------------------------------------------------------
local ST = nil

local function hintUp()
  local hl = api().hudLine()
  local c = hl and hl.cur
  return c and c.up and tostring(c.text):find("respray", 1, true) ~= nil
end

local function stTick(T, f)
  local S = ST
  if not S or S.done then return end
  local now = os.clock()
  local a = api()
  if S.phase == "wait1" then
    -- part 1: busted while the respray hint is up
    if now - S.at > 1.0 and not S.parked then S.parked = true; atGarage(S.g) end
    if hintUp() or now - S.at > 30 then
      T.log("part 1: busted with the respray hint up: %s", tostring(hintUp()))
      S.mark1 = now
      a.forceRespawn("busted")
      S.phase, S.at = "bust1", now
    end
  elseif S.phase == "bust1" then
    -- (play: the hint was waiting in line 1's queue when BUSTED came, and
    -- showed 5.5 s later: an event cuts it short 0.7 s before BUSTED, so
    -- it waits behind BUSTED and "Released on bail")
    if now - S.mark1 >= 1.8 then
      if hintUp() then a.hudMessage("Test event: the hint waits", 0.4) end
      local queued = false
      for _, t in ipairs((a.hudLine() or {}).queue or {}) do if tostring(t):find("respray", 1, true) then queued = true end end
      local hl = a.hudLine()
      T.log("part 1: before BUSTED: respray hint queued %s; line 1 '%s'; queue [%s]", tostring(queued), tostring(hl and hl.cur and hl.cur.text),
            table.concat(hl and hl.queue or {}, " | "))
      S.queued1 = queued
      S.phase = "watch1"
    end
  elseif S.phase == "watch1" then
    if now - S.at > 6.5 and not S.shot1 then S.shot1 = true; T.log("SHOT st_after_bust") end
    if now - S.at > 10.0 then
      a.enterCar()
      S.phase, S.at, S.parked = "back", now, false
    end
  elseif S.phase == "back" then
    if now - S.at > 1.0 and not S.parked then
      S.parked = true
      T.log("part 2: in the car %s, back at the garage", tostring(not a.isOnFoot()))
      atGarage(S.g)
      a.raiseWanted("test")
      S.at = now
      S.phase = "wait2"
    end
  elseif S.phase == "wait2" then
    -- part 2: the respray, with an event cutting the hint short just before N (as in play,
    -- where the hint waited behind "Resprayed" and "Wrong car")
    if now - S.at > 1.0 and now - S.at < 1.2 then atGarage(S.g) end
    -- (keep it at the garage: once it rolled 14 m off and the hint stopped)
    local cp = Player.Car:GetICS():GetPosition()
    if math.sqrt((cp.x - S.g.pos.x) ^ 2 + (cp.z - S.g.pos.z) ^ 2) > 5 then atGarage(S.g) end
    if hintUp() and now - S.at > (H.modCfg.shopResprayUnseen or 6) + 2 then
      a.hudMessage("Test event: cuts the hint short", 2.0)
      tap("N")
      S.phase, S.at = "respray", now
    elseif now - S.at > 40 then
      T.log("RESULT FAIL no respray hint in 40 s (part 2)")
      S.phase, S.at = "fin", now
    end
  elseif S.phase == "respray" then
    if now - S.at > 1.0 then
      local r = shop().stats().lastRespray
      T.log("part 2: respray %s, stars now %d", r and string.format("%s -> %s", tostring(r.before), tostring(r.after)) or "none", a.getWanted())
      S.mark2, S.phase, S.at = now, "watch2", now
    end
  elseif S.phase == "watch2" then
    if now - S.at > 3.5 and not S.shot2 then S.shot2 = true; T.log("SHOT st_after_respray") end
    if now - S.at > 9.0 then S.phase, S.at = "fin", now end
  elseif S.phase == "fin" then
    local bad1, bad2 = {}, {}
    for _, m in ipairs(S.hud) do
      if m.text:find("respray", 1, true) and m.text:find("N:", 1, true) and m.stars == 0 then
        if S.mark2 and m.t >= S.mark2 then
          bad2[#bad2 + 1] = string.format("+%.1f s '%s' (%s)", m.t - S.mark2, m.text, m.foot and "on foot" or "in the car")
        elseif S.mark1 and m.t >= S.mark1 then
          bad1[#bad1 + 1] = string.format("+%.1f s '%s' (%s)", m.t - S.mark1, m.text, m.foot and "on foot" or "in the car")
        end
      end
    end
    local r = shop().stats().lastRespray
    T.log("RESULT %s no respray hint with no stars after a bust: %d (%s; the hint was queued at the bust: %s)", okf(#bad1 == 0 and S.queued1),
          #bad1, table.concat(bad1, ", "), tostring(S.queued1))
    T.log("RESULT %s part 2 resprayed (%s)", okf(r ~= nil), r and string.format("paint %s -> %s", tostring(r.before), tostring(r.after)) or "no respray")
    T.log("RESULT %s no respray hint with no stars after the respray: %d (%s)", okf(#bad2 == 0), #bad2, table.concat(bad2, ", "))
    S.done = true
    T.quit()
  end
end

local function staleHint()
  return {
    gameBegins = function(T)
      ST = { hud = {} }
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T)
        local g = jobs().garages()[1]
        if not g then T.log("RESULT FAIL no garage"); T.quit(); return end
        ST.g = g
        persist().data().cash = 20000
        api().watchHud(function(text)
          text = tostring(text)
          local a = api()
          ST.hud[#ST.hud + 1] = { t = os.clock(), text = text, stars = a.getWanted(), foot = a.isOnFoot() }
          T.log("HUD line 1: '%s' (%d stars, %s)", text, a.getWanted(), a.isOnFoot() and "on foot" or "car")
          if text:find("respray", 1, true) and text:find("N:", 1, true) and a.getWanted() > 0 and not ST.hinted then ST.hinted = os.clock() end
        end)
        smallMap()
        atGarage(g)
        api().raiseWanted("test")
        ST.phase, ST.at = "wait1", os.clock()
        T.log("pt23_stale_hint at the %s garage, 1 star", g.name)
      end },
    { from = 31, to = 1e9, each = function(T, f) stTick(T, f) end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt23_next_offer
-------------------------------------------------------------------------------
local NO = nil

local function noTick(T, f)
  local S = NO
  if not S or S.done then return end
  local now = os.clock()
  local s = shop().state()
  if S.phase == "out" then
    if api().isOnFoot() then S.phase, S.at = "offer", now end
  elseif S.phase == "offer" then
    if S.offerUp and now - S.offerUp > 0.6 then
      S.before = s.offer
      tap("N")
      S.n1, S.phase = now, "n1"
    elseif now - S.at > 15 then
      T.log("RESULT FAIL no offer on foot at the garage in 15 s"); S.done = true; T.quit()
    end
  elseif S.phase == "n1" then
    if not S.a1 and now - S.n1 > 0.4 then S.a1 = true; T.log("SHOT no_n1_a") end
    if not S.b1 and now - S.n1 > 1.2 then
      S.b1 = true; T.log("SHOT no_n1_b")
      S.after1 = s.offer
      T.log("after N 1: offer %s -> %s ('%s'); hudline up: '%s'", tostring(S.before), tostring(s.offer),
            tostring(s.shown and s.shown.label), tostring(api().hudLine().cur and api().hudLine().cur.text))
    end
    if now - S.n1 > 1.5 then tap("N"); S.n2, S.phase = now, "n2" end
  elseif S.phase == "n2" then
    if not S.a2 and now - S.n2 > 0.4 then S.a2 = true; T.log("SHOT no_n2_a") end
    if not S.b2 and now - S.n2 > 1.2 then
      S.b2 = true; T.log("SHOT no_n2_b")
      S.after2 = s.offer
      T.log("after N 2: offer %s -> %s ('%s'); hudline up: '%s'", tostring(S.after1), tostring(s.offer),
            tostring(s.shown and s.shown.label), tostring(api().hudLine().cur and api().hudLine().cur.text))
    end
    if now - S.n2 > 2.0 and not S.u then
      local hl = api().hudLine()
      local lastText = S.hud[#S.hud] and S.hud[#S.hud].text or "nothing"
      S.u = now
      S.uText = (hl and hl.cur and hl.cur.up) and tostring(hl.cur.text) or ("(nothing up now; the last text shown was '" .. lastText .. "')")
      T.log("U pressed with line 1 showing '%s' (the shop holds offer %s '%s')", S.uText, tostring(s.offer), tostring(shop().offer(s.offer).label))
      tap("U")
    end
    if S.u and now - S.u > 1.5 then
      T.log("SHOT no_bought")
      local function upAfter(i, t0)
        local o = shop().offer(i)
        local last = nil
        for _, m in ipairs(S.hud) do if m.t >= t0 and m.t <= t0 + 1.2 then last = m.text end end
        return o and last ~= nil and last:find(o.label, 1, true) ~= nil, last
      end
      local o1, o2 = shop().offer(S.after1 or 1), shop().offer(S.after2 or 1)
      local ok1, last1 = upAfter(S.after1 or 1, S.n1)
      local ok2, last2 = upAfter(S.after2 or 1, S.n2)
      T.log("RESULT %s N 1: the offer moved to '%s'; the last line-1 text put up after it: '%s'", okf(S.after1 ~= S.before and ok1), tostring(o1 and o1.label), tostring(last1))
      T.log("RESULT %s N 2: the offer moved to '%s'; the last line-1 text put up after it: '%s'", okf(S.after2 ~= S.after1 and ok2), tostring(o2 and o2.label), tostring(last2))
      local b = shop().stats().lastBuy
      local okb = b and S.uText:find(tostring(b.label), 1, true) ~= nil and not S.uText:find("nothing up", 1, true)
      T.log("RESULT %s U bought '%s' for $%s while line 1 showed '%s'", okf(okb), tostring(b and b.label), tostring(b and b.price), S.uText)
      S.done = true
      T.quit()
    end
  end
end

local function nextOffer()
  return {
    gameBegins = function(T)
      NO = { hud = {} }
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T)
        local g = jobs().garages()[1]
        if not g then T.log("RESULT FAIL no garage"); T.quit(); return end
        NO.g = g
        H.modCfg.upgrades = false  -- (they come before the cars; this is about the cars)
        persist().data().cash = 20000
        api().watchHud(function(text)
          text = tostring(text)
          NO.hud[#NO.hud + 1] = { t = os.clock(), text = text }
          T.log("HUD line 1: '%s'", text)
          if text:find("^U: ") and not NO.offerUp then NO.offerUp = os.clock() end
        end)
        smallMap()
        atGarage(g)
        T.log("pt23_next_offer at the %s garage", g.name)
      end },
    { at = 120, run = function(T) tap("E"); NO.phase, NO.at = "out", os.clock() end },
    { from = 121, to = 1e9, each = function(T, f) noTick(T, f) end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt23_garage_line
-------------------------------------------------------------------------------
local GL = nil

local function garageLine()
  return {
    gameBegins = function(T)
      GL = {}
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T)
        local best
        for _, g in ipairs(jobs().garages()) do
          if not best or #tostring(g.name) > #tostring(best.name) then best = g end
        end
        if not best then T.log("RESULT FAIL no garage"); T.quit(); return end
        GL.g = best
        local j = api().jobs
        local g = j.setGarage(best.pos, best.name, false)
        j.postOrder(nil, { hot = true })
        local o = j.state().order
        local label = ((os.getenv("MODTOWN_TEST_TO") or ""):gsub("_", " "))
        if label == "" then label = "delivery truck" end
        if o then o.label = label; o.model = "vadelivery_nope"; o.hot = true end
        smallMap()
        atGarage(best)
        T.log("pt23_garage_line: hot order '%s' to the %s garage", tostring(o and o.label), tostring(best.name))
      end },
    { at = 240, run = function(T) T.log("SHOT gl_line_a") end },
    { at = 270, run = function(T) T.log("SHOT gl_line_b") end },
    { at = 300, run = function(T)
        local line = tostring(api().jobs.state().line)
        local max = H.modCfg.hudMapLineMax or 30
        local mode = -1
        pcall(function() mode = Player.HUD.Map:GetCurrentMapMode() end)
        T.log("SHOT gl_line")
        T.log("RESULT %s line 2 at the garage with the small map (mode %d): '%s' %d characters, at most %d",
              okf(#line <= max), mode, line, #line, max)
      end },
    { at = 345, run = function(T) T.log("SHOT gl_line_c"); T.log("line 2 now '%s'", tostring(api().jobs.state().line)) end },
    { at = 360, done = true },
  }
end

-------------------------------------------------------------------------------
-- pt23_vp_label: orders for player cars whose label needs "an"
-------------------------------------------------------------------------------
local VL = nil

local function vpLabel()
  local models = { "vpauditt", "vpdb7", "vpbug" }
  local want = { vpauditt = "an Audi TT", vpdb7 = "an Aston Martin DB7", vpbug = "a VW New Beetle" }
  local s = {
    gameBegins = function(T)
      VL = { hud = {} }
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T)
        api().watchHud(function(text) VL.hud[#VL.hud + 1] = tostring(text); T.log("HUD line 1: '%s'", tostring(text)) end)
        smallMap()
      end },
  }
  for k, m in ipairs(models) do
    local at = 60 + (k - 1) * 400
    s[#s + 1] = { at = at, run = function(T)
        VL.n0 = #VL.hud
        api().jobs.postOrder(m, { hot = false })
        local o = api().jobs.state().order
        T.log("posted an order for %s: label '%s'", m, tostring(o and o.label))
      end }
    s[#s + 1] = { at = at + 40, run = function(T) T.log("SHOT vl_%s_line1", m) end }
    s[#s + 1] = { at = at + 330, run = function(T)
        local said = nil
        for i = VL.n0 + 1, #VL.hud do if VL.hud[i]:find("New order", 1, true) then said = VL.hud[i] end end
        local line = tostring(api().jobs.state().line)
        T.log("SHOT vl_%s_line2", m)
        T.log("RESULT %s order for %s says '%s' (want '%s'); line 2 '%s' (%d characters)", okf(said ~= nil and said:find(want[m], 1, true) ~= nil),
              m, tostring(said), want[m], line, #line)
      end }
  end
  s[#s + 1] = { at = 60 + #models * 400, done = true }
  return s
end

-------------------------------------------------------------------------------
-- pt23_exit_side: getting out of a car lying on its side against a wall
-------------------------------------------------------------------------------
-- (play-fixes-3) sf, play-test 23 shots p7/p9/p19: the vpbullet on its side
-- against a building at about (-515.7, -751.7), E put the ped 0.8 m under
-- the road, inside the block. The car is laid on its side (its left side
-- down, so the old spot, 2.2 m to its left, is straight down) beside the
-- nearest wall to that spot (London: the nearest wall to the start), its
-- underside against the wall tipped 25 degrees past level as in play
-- (to=flat: level, to=roof: its roof to the wall), held in that pose
-- until E is taken (real E at frame 170). RESULT FAIL unless you're on foot with the feet
-- within 0.4 m of the road under the car, a ray at knee height from the
-- car's centre to the ped is clear (not through the wall) and the spot is
-- on the city's top surface. Logs the car's up vector at E and 10 s on
-- (does it right itself?). Shots es_car, es_out, es_walk (after 1.2 s of
-- real UP), es_late. cfg=exitSafeSpot:false is the control: must FAIL.
local ES = nil
local ES_START = { sf = { -515.7, -751.7 } }

local function esGround(p)
  local hit = PHYS:Collide(p + Vector3(0, 4, 0), p - Vector3(0, 10, 0))
  return hit and hit.Point.y or nil
end

-- a road spot with a wall 0.9-2.5 m off at knee height: the spot, its
-- ground, the wall's direction (unit, level) and distance
local function esFindWall(x0, z0)
  local best = nil
  for r = 0, 60, 3 do
    local n = (r == 0) and 1 or 16
    for k = 0, n - 1 do
      local a = 2 * math.pi * k / n
      local p = Vector3(x0 + math.cos(a) * r, 0, z0 + math.sin(a) * r)
      local g = esGround(Vector3(p.x, 30, p.z))
      if g then
        p = Vector3(p.x, g, p.z)
        local top = true
        pcall(function() top = api().onTopSurface(p) end)
        if top then
          local o = p + Vector3(0, 0.8, 0)
          local nearest, dir = nil, nil
          for j = 0, 31 do
            local b = 2 * math.pi * j / 32
            local d = Vector3(math.cos(b), 0, math.sin(b))
            local hit = PHYS:Collide(o, o + d * 3.0)
            if hit then
              local w = hit.Point
              local dist = math.sqrt((w.x - o.x) ^ 2 + (w.z - o.z) ^ 2)
              if not nearest or dist < nearest then nearest, dir = dist, d end
            end
          end
          if nearest and nearest >= 0.9 and nearest <= 2.5 then
            -- the other way must be open (a street, not an alley)
            local back = PHYS:Collide(o, o - dir * 6.0)
            if not back then return { p = p, road = g, dir = dir, dist = nearest } end
          end
        end
      end
    end
  end
  return best
end

local function esPlace(w, mode)
  -- the car's up (row 1) away from the wall (to=roof: towards it) and,
  -- by default, tipped 25 degrees past level (as in play, shot p6: the
  -- underside against the wall facing up a little, resting on the roof's
  -- edge), so its left (-row 0) points down and into the wall; to=flat:
  -- up level, the left straight down
  local n = (mode == "roof") and w.dir or (w.dir * -1.0)
  local t = (mode == "under") and math.rad(25) or 0
  local up = Vector3(n.x * math.cos(t), -math.sin(t), n.z * math.cos(t))
  local wallAt = w.p + w.dir * w.dist
  local c = wallAt - w.dir * ((mode == "under") and 1.0 or 0.85)
  c = Vector3(c.x, w.road + 1.05, c.z)
  local b = Vector3(n.z, 0, -n.x)   -- row 2 (along the wall)
  local r = Vector3(up.y * b.z - up.z * b.y, up.z * b.x - up.x * b.z, up.x * b.y - up.y * b.x)  -- row 0 = row 1 x row 2
  local m = Matrix34(r.x, r.y, r.z, up.x, up.y, up.z, b.x, b.y, b.z, c.x, c.y, c.z)
  local ics = Player.Car:GetICS()
  ics:SetMatrix(m)
  ics.Velocity = Vector3(0, 0, 0)
  ics.AngVelocity = Vector3(0, 0, 0)
  return c
end

local function esUp() return Player.Car.Instance:GetMatrix():GetRow(1) end
local function vs(p) return p and string.format("(%.2f, %.2f, %.2f)", p.x, p.y, p.z) or "nil" end

local function exitSide()
  local to = os.getenv("MODTOWN_TEST_TO") or ""
  local roof = to:find("roof") and "roof" or (to:find("flat") and "flat" or "under")
  return {
    gameBegins = function(T)
      ES = {}
      persist().useFile(false)
      quiet()
      return false
    end,
    { at = 30, run = function(T)
        local city = os.getenv("MODTOWN_TEST_CITY") or "sf"
        local s = ES_START[city]
        local here = Player.Car:GetICS():GetPosition()
        local x0, z0 = s and s[1] or here.x, s and s[2] or here.z
        local w = esFindWall(x0, z0)
        if not w then T.log("RESULT FAIL no wall found near (%.1f, %.1f)", x0, z0); T.quit(); ES.done = true; return end
        ES.w = w
        T.log("pt23_exit_side: wall %.2f m from %s towards (%.2f, %.2f), road %.2f; car '%s', %s against it; exitSafeSpot %s",
              w.dist, vs(w.p), w.dir.x, w.dir.z, w.road, tostring(api().getCarName()), roof,
              tostring(H.modCfg.exitSafeSpot))
        ES.c = esPlace(w, roof)
      end },
    { from = 31, to = 176, each = function(T, f)
        if ES.done or not ES.w then return end
        -- held in that pose until E has been taken (let go, the tipped car
        -- rolled back onto its wheels before E)
        if api().isOnFoot() then return end
        esPlace(ES.w, roof)
      end },
    { at = 150, run = function(T)
        if ES.done then return end
        local m = Player.Car.Instance:GetMatrix()
        ES.cAt = m:GetRow(3)
        ES.road = esGround(ES.cAt + Vector3(0, 1.0, 0)) or ES.w.road
        ES.up0 = esUp()
        T.log("car settled at %s, up %s (on its side: |up.y| %.2f), road under it %.2f", vs(ES.cAt), vs(ES.up0), math.abs(ES.up0.y), ES.road)
        T.log("SHOT es_car")
      end },
    { at = 170, run = function(T) if not ES.done then T.log("KEYS tap E") end end },
    { at = 260, run = function(T)
        if ES.done then return end
        local a = api()
        local foot = a.isOnFoot()
        local ped = a.getPed()
        local p = ped and ped:GetMatrix():GetRow(3) or a.getPosition()
        local st = a.inputStats()
        ES.p = p
        T.log("SHOT es_out")
        T.log("after E: on foot %s, ped at %s (exit side '%s'; refused %s)", tostring(foot), vs(p), tostring(st.exitSide), tostring(st.exitRefused))
        local c = ES.cAt
        local dy = p and (p.y - ES.road) or 99
        local o = Vector3(c.x, ES.road + 0.8, c.z)
        local blocked = true
        if p then blocked = PHYS:Collide(o, Vector3(p.x, ES.road + 0.8, p.z)) ~= nil end
        local top = false
        pcall(function() top = a.onTopSurface(p) end)
        local flatD = p and math.sqrt((p.x - c.x) ^ 2 + (p.z - c.z) ^ 2) or -1
        ES.ok = foot and math.abs(dy) <= 0.4 and not blocked and top
        T.log("RESULT %s got out of the car on its side: on foot %s, feet %+.2f m off the road, %.1f m from the car's centre, ray from the car %s, top surface %s",
              okf(ES.ok), tostring(foot), dy, flatD, blocked and "blocked (through the wall)" or "clear", tostring(top))
        T.log("KEYS down UP")
      end },
    { at = 332, run = function(T)
        if ES.done then return end
        T.log("KEYS up UP")
        local p = api().getPosition()
        T.log("SHOT es_walk")
        T.log("walked from %s to %s (%.1f m)", vs(ES.p), vs(p), p and ES.p and math.sqrt((p.x - ES.p.x) ^ 2 + (p.z - ES.p.z) ^ 2) or -1)
      end },
    { at = 770, run = function(T)
        if ES.done then return end
        local up = esUp()
        T.log("SHOT es_late")
        T.log("RESULT car 10 s after E: up %s (at E %s): %s", vs(up), vs(ES.up0), up.y > 0.7 and "upright again" or "still on its side")
        T.quit()
      end },
    { at = 800, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pt23_stale_hint = staleHint()
  scenarios.pt23_next_offer = nextOffer()
  scenarios.pt23_garage_line = garageLine()
  scenarios.pt23_vp_label = vpLabel()
  scenarios.pt23_exit_side = exitSide()
end

return P
