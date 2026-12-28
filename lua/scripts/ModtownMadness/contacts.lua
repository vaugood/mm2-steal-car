-- Modtown Madness 2: who the missions come from, and what they have to say
-- (gta-contacts branch). Only words on line 1: no mission's rules, clock or
-- pay know about any of it.
--
--   before  the hint for the next mission is followed by its contact and the
--           job in a few words. M for one you haven't been told about on this
--           level tells you (contactAsk); M again takes it.
--   during  a line some seconds into a part of the mission, once a level
--   after   a line when it's done, failed (not busted or wasted) or given up
--   fares   what the passenger thinks: some seconds in, and after a knock
--
-- As chatter.lua: a line has its moment; line 1 is free then, or the line is
-- dropped. 30 characters at most. None with stars or during a rampage. They are hints, the lowest
-- kind: any message of a mission goes over them at once, and they don't come
-- back after it. Line 2 (where to, the clock) is put back at once.
-- The job after the first M is the answer to a key: shown at once.
--
-- main.lua calls init (level start) and update (every frame).

local C = {}
local hudline = require("scripts/ModtownMadness/hudline")
local chatter = require("scripts/ModtownMadness/chatter")
local missions = require("scripts/ModtownMadness/missions")
local police = require("scripts/ModtownMadness/police")
local taxi = require("scripts/ModtownMadness/taxi")
local delivery = require("scripts/ModtownMadness/delivery")
local getaway = require("scripts/ModtownMadness/getaway")
local stunts = require("scripts/ModtownMadness/stunts")
local rampage = require("scripts/ModtownMadness/rampage")

local cfg, log, D = nil, function() end, {}
local S = nil
C.MAX = 30

-- by mission: who; offer (their words) and job (ours, 17 characters at most:
-- "(M: take it)" follows); say[part] = { seconds into it, the line } ...;
-- done, failed, quit. A part is the mission's phase (missions.lua,
-- missions2.lua); "<phase> clear": the stars it began with are gone;
-- "cases 1": with one case.
-- Someone who gets in is any pedestrian: nothing here says he or she.
C.CAST = {
  { who = "Robin", offer = "I'm late. Drive me?", job = "Lift, on a clock",
    say = { meet = { { 12, "I'm the one waving." } },
            ride = { { 10, "Is that clock right?" }, { 30, "They've started, I bet." }, { 55, "I said I'd be early." } } },
    done = "Early! I feel sick.", failed = "I'll try the bus.", quit = "Fine. I'll walk." },
  { who = "Nigel", offer = "One careful owner.", job = "Fetch a nice car",
    say = { find = { { 12, "Keys? Who needs keys?" } },
            deliver = { { 10, "Mind the paint. Please." }, { 35, "It's only slightly hot." } } },
    done = "Lovely. We never met.", failed = "That was a classic.", quit = "I'll ask my nephew." },
  { who = "Mags", offer = "Can you keep a secret?", job = "Drive a getaway",
    say = { meet = { { 12, "Look casual. Not that." } }, ["run clear"] = { { 6, "Lost them? Show-off." } } },
    done = "Clean. Suspiciously so.", failed = "I had a plan. Had.", quit = "Forget I called." },
  { who = "Keith", offer = "They gave me a ticket.", job = "Take a police car",
    say = { find = { { 12, "Blue lights. A clue." }, { 45, "I'm still very cross." } } },
    done = "Now THEY can walk.", failed = "I'll write a letter.", quit = "Even I paid the fine." },
  { who = "Mags", offer = "I need to visit a bank.", job = "Drive to a bank",
    say = { meet = { { 12, "Act like a customer." } }, bank = { { 9, "Park nicely. For once." } }, inside = { { 6, "There's a queue." } } },
    done = "You were never here.", failed = "Back to the day job.", quit = "Banks close at five!" },
  { who = "Nigel", offer = "We've been robbed. Us!", job = "Get a bag back",
    say = { find = { { 12, "They waved. WAVED!" } }, chase = { { 10, "No respect for crime." } }, ["run clear"] = { { 6, "Count it. Then again." } } },
    done = "Some of it's even real.", failed = "That was my pension.", quit = "I'll sell the shed." },
  { who = "Vera", offer = "The pigeon is orange.", job = "Find three cases",
    say = { ["cases 0"] = { { 12, "Orange. Very discreet." } }, ["cases 1"] = { { 7, "Nobody saw. Except me." } }, ["cases 2"] = { { 7, "One more. Act normal." } } },
    done = "Well done, whoever.", failed = "The pigeon is upset.", quit = "This call never was." },
  { who = "Keith", offer = "ANOTHER ticket. Right.", job = "Wreck police cars",
    say = { wreck = { { 12, "The shiny one first." } } },
    done = "I feel so much calmer.", failed = "I'll write TWO letters.", quit = "Fine. I'll get the bus." },
  { who = "Milo", offer = "Darling! Can you crash?", job = "Stunts on camera",
    say = { meet = { { 12, "I'm the one in charge." } }, shoot = { { 14, "More danger, less brake!" }, { 60, "I smell an award." } },
            studio = { { 7, "Fix it in the edit." } } },
    done = "Cut! Nobody panic.", failed = "I'll use a cartoon.", quit = "Artists. Honestly." },
  { who = "Mags", offer = "One last job. Again.", job = "Rob a courier",
    say = { find = { { 12, "Then I'm retiring." } }, chase = { { 10, "Don't dent the case." } } },
    done = "Right. I'm retiring.", failed = "One more last job, then.", quit = "I'll retire tomorrow." },
}
-- no name: a stranger in the back
C.FARE = {
  ride = { '"Is this the scenic route?"', '"My mum drives faster."', '"Do you take exact change?"', '"I get car sick, by the way."', '"Quiet today. Too quiet."',
           '"Is that your real licence?"', '"I normally take the bus."', '"Don\'t mind me. Eyes ahead."', '"What\'s that smell? Oh. Me."', '"I could\'ve walked. Nearly."' },
  bump = { '"Was that a kerb?"', '"That\'s coming off the tip."', '"You found a wall. Well done."', '"I felt that in my teeth."', '"Is there a second belt?"' },
}

-- (a line-1 message blanks line 2 until its next refresh: back at once, as chatter.lua)
local function line2Back()
  local line = D.wanted() == 0 and D.line2()
  if line and line ~= "" then pcall(function() Player.HUD:SetMessage2(hudline.pad(line)) end) end
end

local function say(text, secs)
  if #text > C.MAX then log("contacts: too long (%d): %s", #text, text) return false end
  if (not cfg.contactsRude and not chatter.free()) or D.wanted() > 0 or rampage.busy() then
    S.stats.dropped = S.stats.dropped + 1
    log("contacts: dropped: %s", text)
    return false
  end
  D.hud(text, secs or 3.0, cfg.contactsRude and "event" or "hint", "contacts", cfg.contactsRude)
  S.stats.said, S.lastText = S.stats.said + 1, text
  log("contacts: %s", text)
  line2Back()
  return true
end

local function voice(n, text) return C.CAST[n].who .. ": " .. text end
local function jobText(n) return string.format("%s (%s: take it)", C.CAST[n].job, cfg.missionKeyName or "M") end

-- one of a pool, all of them before any comes again
local function pick(kind)
  local list, left = C.FARE[kind], S.left[kind]
  if #left == 0 then for k = 1, #list do left[k] = k end end
  return list[table.remove(left, math.random(#left))]
end

local function otherJob() return rampage.busy() or police.active() or taxi.busy() or delivery.busy() or getaway.busy() or (chatter.streetBusy and chatter.streetBusy()) end

-------------------------------------------------------------------------------
-- before: the two ways to hear about a job (missions.lua calls these)
-------------------------------------------------------------------------------
-- its hint for mission n went up, for 4 s
local function onHint(n)
  if not S or not cfg.contacts or not cfg.contactOffers or S.told[n] or not C.CAST[n] then return end
  S.offer = { n = n, step = 1, at = S.t + 4.3 }
end

-- M for mission n: true: told about it, not started
local function onAsk(n)
  if S then S.asking = nil end  -- (what the last M said doesn't come back over what this one says)
  if not S or not cfg.contacts or not cfg.contactAsk or S.told[n] or not C.CAST[n] then return false end
  S.told[n], S.stats.asked, S.asking = true, S.stats.asked + 1, n
  S.offer = { n = n, step = 3, at = S.t + 4.3 }
  D.hud(jobText(n), 4.0, nil, hudline.when("mission-ask", function() return S ~= nil and S.asking == n and not rampage.busy() end), true)
  line2Back()
  log("contacts: mission %d: %s", n, jobText(n))
  return true
end

local function offers()
  local o = S.offer
  if not o then return end
  if D.wanted() > 0 or otherJob() then S.offer = nil return end
  if S.t < o.at then return end
  if o.step == 2 then
    S.offer = nil
    if say(jobText(o.n), 4.0) then S.told[o.n] = true end
  else
    say(voice(o.n, C.CAST[o.n].offer), 3.0)
    o.step, o.at = 2, S.t + 3.3
    if S.told[o.n] then S.offer = nil end
  end
end

-------------------------------------------------------------------------------
-- during and after
-------------------------------------------------------------------------------
local function during(m)
  S.offer, S.after = nil, nil
  local cast = C.CAST[m.n]
  if not cast then return end
  local hot = D.wanted() > 0
  if S.m ~= m or S.phase ~= m.phase then S.m, S.phase, S.wasHot = m, m.phase, hot end
  S.wasHot = S.wasHot or hot
  local part = m.phase
  if S.wasHot and not hot then part = part .. " clear"
  elseif m.got and m.phase == "cases" then part = part .. " " .. m.got end
  if part ~= S.part or S.partOf ~= m then S.part, S.partOf, S.partAt = part, m, S.t end
  if hot then return end
  for k, l in ipairs(cast.say[part] or {}) do
    local id = m.n .. part .. k
    if not S.once[id] and S.t - S.partAt >= l[1] then
      S.once[id] = true
      say(voice(m.n, l[2]), 3.0)
      return
    end
  end
end

-- the seconds after it ended: the pay, "The hideout: they've lost you" and the
-- car order that comes back have gone by then; after a failure the hint to
-- try again too. The hint for the next mission waits for this one (onHold)
local AFTER = { done = 8.3, ["given up"] = 7.0, busted = false, wasted = false, error = false, ["switched off"] = false }
local function ended(last)
  local cast, wait = C.CAST[last.n], AFTER[last.why]
  if not cast or wait == false then return end
  local text = last.why == "done" and cast.done or last.why == "given up" and cast.quit or cast.failed
  S.after = { at = S.t + (wait or (cfg.missionAgainDelay or 6.0) + 5.0), done = last.why == "done", text = voice(last.n, text) }
end

-- the hint for the next mission: not yet
local function onHold()
  if not S or not cfg.contacts or not cfg.contactLines then return false end
  return S.after ~= nil and S.after.done and S.t < S.after.at + 1 or S.t < (S.holdTo or 0)
end

-------------------------------------------------------------------------------
-- fares
-------------------------------------------------------------------------------
local function fares()
  local st = taxi.state()
  local f = st and st.fare
  if not f or f.phase ~= "aboard" then S.fare, S.jolt = nil, nil return end
  if S.fare ~= f then S.fare, S.fareAt, S.fareSaid, S.jolt = f, S.t, 0, nil end
  if S.jolt then
    S.jolt = nil
    if S.t >= (S.bumpAt or 0) and say(pick("bump"), 2.5) then S.bumpAt = S.t + cfg.contactFareBumpGap end
    return
  end
  local at = cfg.contactFareAt[S.fareSaid + 1]
  if at and S.t - S.fareAt >= at then
    S.fareSaid = S.fareSaid + 1
    say(pick("ride"), 3.0)
  end
end

-------------------------------------------------------------------------------
function C.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  S = { t = 0, lookIn = 1, told = {}, once = {}, left = { ride = {}, bump = {} },
        stats = { said = 0, dropped = 0, asked = 0, ms = 0, msMax = 0, frames = 0 } }
  missions.onHint, missions.onAsk, missions.onHold = onHint, onAsk, onHold
  stunts.listen("contacts", function(kind, e)
    if S and S.fare and kind == "bump" and e.jolt >= cfg.contactFareBump then S.jolt = true end
  end)
end

local function look(can)
  local st = missions.state()
  if not st then return end
  if st.last ~= S.last then S.last = st.last; if st.last then ended(st.last) end end
  if st.m then
    if can and cfg.contactLines then during(st.m) end
    return
  end
  S.m, S.part, S.partOf = nil, nil, nil
  if S.after and S.t >= S.after.at then
    local a = S.after
    S.after = nil
    if can and cfg.contactLines and say(a.text, 3.0) then S.holdTo = S.t + 3.2 end
  end
  if not can then return end
  offers()
  if cfg.contactFares then fares() end
end

-- can: in control (not busted, wasted, getting in or out)
function C.update(dt, can)
  if not S or not cfg.contacts then return end
  local t0 = os.clock()
  S.t, S.lookIn = S.t + dt, S.lookIn - dt
  if not cfg.contactsRude then hudline.drop("contacts") end  -- (one cut short doesn't come back)
  if S.lookIn <= 0 then
    S.lookIn = 0.25
    local ok, err = pcall(look, can)
    if not ok and not S.err then S.err = tostring(err); log("contacts: error: %s", S.err) end
  end
  local st, ms = S.stats, (os.clock() - t0) * 1000
  st.ms, st.frames, st.msMax = st.ms + ms, st.frames + 1, math.max(st.msMax, ms)
end

-- tests
function C.state() return S end
C.voice, C.jobText = voice, jobText

return C
