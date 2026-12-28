-- Modtown Madness 2: words on line 1 that are only there for the fun of it
-- (the gta-street branch): the part of town you enter, news about something
-- you really did, and what a pedestrian near you makes of it.
--
-- They never wait: shown only while line 1 is free, else dropped. 30
-- characters at most (the small map). None with stars, on a mission, on
-- duty, or on any job with a clock.
--
-- main.lua calls init (level start) and update (every frame).
--   C.say(text, secs, kind) -> shown?   (streetlife.lua's remarks go through it too)
--   C.did(what, e)    something you did (streetlife.lua's come in by themselves)

local C = {}
local hudline = require("scripts/ModtownMadness/hudline")
local career = require("scripts/ModtownMadness/persist")
local stunts = require("scripts/ModtownMadness/stunts")
local carjack = require("scripts/ModtownMadness/carjack")
local missions = require("scripts/ModtownMadness/missions")
local police = require("scripts/ModtownMadness/police")
local taxi = require("scripts/ModtownMadness/taxi")
local delivery = require("scripts/ModtownMadness/delivery")
local getaway = require("scripts/ModtownMadness/getaway")
local districts = require("scripts/ModtownMadness/districts")

local cfg, log, D = nil, function() end, {}
local S = nil
C.MAX = 30

-- what the news says (one at random; %d: e.n), and what somebody on the
-- pavement says. Dry, about you, nobody hurt
local LINES = {
  carjack = { news = { "News: driver walks home", "News: car changes hands" }, remark = { '"That wasn\'t your car..."', '"Lovely car. Whose?"' } },
  car_steal = { news = { "News: car changes hands" }, remark = { '"That wasn\'t your car..."' } },
  cop_car_steal = { news = { "News: police miss one car", "News: patrol car 'on loan'" } },
  cop_ram = { news = { "News: police bumper 'bent'" } },
  traffic_hit = { news = { "News: parking by ear on rise" }, remark = { '"It had brakes, you know."', '"That\'ll polish out."' } },
  ped_hit = { news = { "News: pavement 'now optional'" }, remark = { '"This is a pavement!"', '"Road\'s over there, mate."' } },
  ped_shot = { news = { "News: loud bangs. Again." }, remark = { '"I saw nothing. Nothing!"' } },
  shooting = { remark = { '"Is that thing real?"', '"Bit loud, that."' } },
  escape = { news = { "News: suspect 'gone', say cops", "News: police lose somebody" } },
  busted = { news = { "News: local driver arrested" }, remark = { '"Out already?"', '"You\'re off the telly!"' } },
  wasted = { news = { "News: patient discharges self" }, remark = { '"You look terrible."' } },
  jump = { news = { "News: car flies %d m. Why?", "News: low-flying car, %d m" }, remark = { '"Do that again!"', '"Cars don\'t do that."' }, min = 20 },
  miss = { news = { "News: %d cars missed. Just." }, remark = { '"That was close!"' }, min = 3 },
  water = { news = { "News: car takes a dip" }, remark = { '"You\'re dripping."' } },
  returned = { news = { "News: stranger returns a bag" }, remark = { '"Well done, you."' } },
  kept = { news = { "News: handbag still missing" } },
  sold = { news = { "News: sports car still missing" } },
  stopped = { news = { "News: passer-by ends chase" }, remark = { '"Better than the telly!"' } },
}
C.LINES = LINES
local ENDS = { escape = true, busted = true, wasted = true }

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function between(t) return t[1] + math.random() * (t[2] - t[1]) end

local screen = nil  -- (gta-hud's big titles, if they're there)
local function titled()
  if screen == nil then
    local ok, m = pcall(require, "scripts/ModtownMadness/screen")
    screen = ok and type(m) == "table" and m or false
  end
  return screen and screen.busy and screen.busy() or false
end

-- line 1 has nothing up and nothing waiting
function C.free()
  local h = hudline.state()
  return (h == nil or (h.cur == nil or not h.cur.up) and #h.queue == 0) and not titled()
end

-- kind: "hint", or "info" for one a garage's offer mustn't take the line from
function C.say(text, secs, kind)
  if not S or not cfg.chatter then return false end
  if #text > C.MAX then log("chatter: too long (%d): %s", #text, text) return false end
  if not cfg.chatterRude and not C.free() then
    S.stats.dropped = S.stats.dropped + 1
    return false
  end
  D.hud(text, secs or 3.0, kind or "hint", "chatter")
  S.stats.said, S.lastText = S.stats.said + 1, text
  return true
end

local function quiet()
  return D.wanted() == 0 and not missions.active() and not police.active() and not taxi.busy() and not delivery.busy() and not getaway.busy()
         and not (C.streetBusy and C.streetBusy()) and not require("scripts/ModtownMadness/rampage").busy()
end

-------------------------------------------------------------------------------
-- what you did
-------------------------------------------------------------------------------
function C.did(what, e)
  local l = LINES[what]
  if not S or not l then return end
  local n = e and e.n
  if l.min and (n or 0) < l.min then return end
  n = n and math.floor(n + 0.5)
  if l.remark then S.fresh = { what = what, at = S.t } end
  -- (how a chase ended: only the last one. "Suspect gone, say cops" about the
  -- one before, seconds after your bust: play-test 31)
  if ENDS[what] then
    for k = #S.deeds, 1, -1 do if ENDS[S.deeds[k].what] then table.remove(S.deeds, k) end end
  end
  if l.news then
    S.deeds[#S.deeds + 1] = { what = what, n = n, at = S.t }
    if #S.deeds > 12 then table.remove(S.deeds, 1) end
  end
end

-- the crimes, busts and escapes since the last look
local function watch()
  local c = D.crimes()
  local last = c and c.last
  if last and last ~= S.crime then
    if S.crime ~= nil or S.t > 1 then C.did(last.kind) end
    S.crime = last
  end
  local d = career.data()
  for _, k in ipairs({ "busted", "wasted", "escapes" }) do
    local n = tonumber(d[k]) or 0
    if S.counts[k] and n > S.counts[k] then C.did(k == "escapes" and "escape" or k) end
    S.counts[k] = n
  end
  local w = D.water and D.water() or 0
  if S.counts.water and w > S.counts.water then C.did("water") end
  S.counts.water = w
end

-------------------------------------------------------------------------------
-- the three kinds
-------------------------------------------------------------------------------
local function district(here)
  local best, bestK
  for _, d in ipairs(districts[D.city()] or {}) do
    local k = math.sqrt((d[1] - here.x) ^ 2 + (d[2] - here.z) ^ 2) / d[3]
    if k < 1 and (not bestK or k < bestK) then best, bestK = d[4], k end
  end
  return best
end
C.district = district

local function names(here)
  local name = district(here)
  if name == S.place then return end
  S.place = name
  if not name or (S.named[name] and S.t - S.named[name] < cfg.districtAgain) then return end
  if C.say(name, 3.0) then
    S.named[name], S.stats.names = S.t, S.stats.names + 1
    log("chatter: %s", name)
  end
end

local function news()
  if D.onFoot() or S.t < S.newsAt then return end
  for k = #S.deeds, 1, -1 do
    local e = S.deeds[k]
    if S.t - e.at > cfg.newsStale then table.remove(S.deeds, k)
    elseif S.t - e.at >= cfg.newsDelay then
      local list = LINES[e.what].news
      local text = list[math.random(#list)]
      if text:find("%%d") then text = text:format(e.n or 0) end
      if C.say(text, 4.0) then
        S.newsAt, S.deeds = S.t + between(cfg.newsGap), {}
        S.stats.news = S.stats.news + 1
        log("chatter: news about '%s': %s", e.what, text)
      end
      return
    end
  end
end

-- somebody on their feet near enough to be heard, and in your sight
local function listener(here)
  local best, bestD
  for i = 0, AIMAP.NumPedestrians - 1 do
    local ped = AIMAP:Pedestrian(i)
    if ped and (ped.State or 0) == 0 then
      local p = ped.Position
      local d = flat(p, here)
      if d < cfg.remarkNear and math.abs(p.y - here.y) < 3 and (not bestD or d < bestD) then best, bestD = i, d end
    end
  end
  return best and carjack.seen(here, AIMAP:Pedestrian(best).Position) and best or nil, bestD
end

local function remarks(here)
  local f = S.fresh
  if not f then return end
  if S.t - f.at > 20 or S.t < S.remarkAt then S.fresh = nil return end
  if S.t - f.at < 1.5 or (not D.onFoot() and D.carSpeed() > 6) then return end
  local i, d = listener(here)
  if not i then return end
  local list = LINES[f.what].remark
  local text = list[math.random(#list)]
  if C.say(text, 3.0) then
    S.fresh, S.remarkAt, S.stats.remarks = nil, S.t + cfg.remarkGap, S.stats.remarks + 1
    S.lastRemark = { ped = i, d = d, what = f.what }
    log("chatter: ped #%d (%.0f m) about '%s': %s", i, d, f.what, text)
  end
end

function C.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  S = { t = 0, lookIn = 8, named = {}, deeds = {}, counts = {}, newsAt = 60, remarkAt = 0,
        stats = { said = 0, dropped = 0, names = 0, news = 0, remarks = 0, ms = 0, msMax = 0, frames = 0 } }
  stunts.listen("chatter", function(kind, e)
    if kind == "jump" then C.did("jump", { n = e.metres }) elseif kind == "miss" then C.did("miss", { n = e.n }) end
  end)
  carjack.shout = function() return C.say('"Oi! That\'s my car!"', 2.5) end
end

-- can: in control (not busted, wasted, getting in or out)
function C.update(dt, can)
  if not S or not cfg.chatter then return end
  S.t, S.lookIn = S.t + dt, S.lookIn - dt
  hudline.drop("chatter")  -- (one cut short by a message that matters doesn't come back after it)
  if S.lookIn > 0 then return end
  S.lookIn = 0.5
  local t0 = os.clock()
  local ok, err = pcall(function()
    watch()
    if not can or not quiet() then return end
    local here = D.playerPos()
    if cfg.districtNames then names(here) end
    if cfg.news then news() end
    if cfg.remarks then remarks(here) end
  end)
  if not ok and not S.err then S.err = tostring(err); log("chatter: error: %s", S.err) end
  local st, ms = S.stats, (os.clock() - t0) * 1000
  st.ms, st.frames, st.msMax = st.ms + ms, st.frames + 1, math.max(st.msMax, ms)
end

function C.state() return S end

return C
