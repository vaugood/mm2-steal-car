-- Modtown Madness 2 autotest: play-test 23 findings (release 0.3.2).
-- Registered from main.lua. Each scenario repeats something seen in turn-
-- based play (logs\20261213-120824-play, sf).
--
--   pt23_stale_hint
--       The shop's respray hint ("N: respray $750, one star less") shown
--       when it no longer holds. At the city's first garage in the car,
--       memory career, no cops sent. Part 1: 1 star, the respray hint
--       goes up, busted at once (api.forceRespawn); 9 s of HUD line 1.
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
      local hl = a.hudLine()
      T.log("part 1: busted (respray hint up: %s; line 1 '%s')", tostring(hintUp()), tostring(hl and hl.cur and hl.cur.text))
      S.mark1 = now
      a.forceRespawn("busted")
      S.phase, S.at = "watch1", now
    end
  elseif S.phase == "watch1" then
    if now - S.at > 4.0 and not S.shot1 then S.shot1 = true; T.log("SHOT st_after_bust") end
    if now - S.at > 9.0 then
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
    T.log("RESULT %s no respray hint with no stars after a bust: %d (%s)", okf(#bad1 == 0), #bad1, table.concat(bad1, ", "))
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
        persist().data().cash = 20000
        api().watchHud(function(text)
          text = tostring(text)
          NO.hud[#NO.hud + 1] = { t = os.clock(), text = text }
          T.log("HUD line 1: '%s'", text)
          if text:find("U buy", 1, true) and not NO.offerUp then NO.offerUp = os.clock() end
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

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pt23_stale_hint = staleHint()
  scenarios.pt23_next_offer = nextOffer()
  scenarios.pt23_garage_line = garageLine()
  scenarios.pt23_vp_label = vpLabel()
end

return P
