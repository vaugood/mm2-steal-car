-- Modtown Madness 2: HUD line 1, shared by every message of the mod.
--
-- Line 1 (mmHUD:SetMessage) holds one message at a time: the jobs' news
-- and refusals, the pay-off's and the shop's hints, the P stats pages,
-- the wanted reasons, BUSTED / WASTED... Each used to overwrite whatever
-- was there: "Wrong car: they want a limo" hid the pay-off hint, the
-- stats pages hid "New order", a job message covered a shop hint
-- (play-test 2026-12-10). Here every message has a kind:
--   * "event" (the default): something that just happened or that you
--     just did (a new order, a refusal, paid / bought / repaired, BUSTED);
--   * "info": something you asked to see or a running reading (the stats
--     pages, health, cargo condition);
--   * "hint": what you could do here, repeated by its module (the shop's
--     and the pay-off's hints, the offer on arriving at a garage).
-- A message shows at once on a free line or over a lower kind; over its
-- own kind it waits until the one shown has had hudEventMin s (a newer
-- message from the same source, its key, always replaces the one up). Anything else waits in a queue
-- (best kind first, then oldest) for the line to be free, for at most
-- hudWait[kind] s; a message with the same key (or text) as one waiting
-- replaces it (the next stats page replaces the page that couldn't show).
-- The same text as the one shown just keeps it up.
-- A message the player asked for with a key (`now`: the P stats pages)
-- goes up at once whatever is shown (play-test 22: P right after BUSTED
-- waited 4 s behind "Released on bail" and was dropped); an event it cuts
-- short before it has had hudEventMin s comes back after hudEventMin s.
-- A hint or info cut short by a newer message from its own source (the
-- same key) doesn't come back, and that source's older messages waiting
-- are dropped (play-test 23, hudSameKeyDrop). Nor does one whose source has
-- called L.drop since (what it offers is done, or you've left), nor one that
-- has come back before and had its hudEventMin s (play-test 31: "U: repair"
-- after the repair; "Now they're shooting" five times in 6 s).
--
-- main.lua's hudMessage is the only way in (no new local there: this is
-- M.hudline); `show(text, seconds)` is main.lua's: the SetMessage itself,
-- the stars put back on line 2 and the tests' watcher.

local L = {}

local cfg = nil
local log = function() end
local show = function() end
local back = function() end

local RANK = { hint = 1, info = 2, event = 3 }

local S = nil
local stats = nil

local function rank(kind) return RANK[kind] or 3 end

-- backFn: puts line 2 back (the game blanks both lines when line 1's time is up)
function L.init(config, logger, showFn, backFn)
  cfg, log, show, back = config, logger or log, showFn or show, backFn or back
  S = { t = 0, cur = nil, queue = {}, mode = nil, lastMode = nil, pos = 0 }
  stats = { posted = 0, shown = 0, queued = 0, replaced = 0, dropped = 0, kept = 0, cut = 0, waitMax = 0 }
end

local function on() return cfg == nil or cfg.hudQueue ~= false end

-- the message on the line is still up
local function busy()
  local c = S.cur
  return c ~= nil and S.t - c.at < c.secs
end

local function enqueue(m)
  local q = S.queue
  for i = #q, 1, -1 do
    local o = q[i]
    if (m.key and o.key == m.key) or o.text == m.text then
      table.remove(q, i)
      stats.replaced = stats.replaced + 1
    end
  end
  q[#q + 1] = m
  table.sort(q, function(a, b)
    if rank(a.kind) ~= rank(b.kind) then return rank(a.kind) > rank(b.kind) end
    return a.n < b.n
  end)
  stats.queued = stats.queued + 1
end

-------------------------------------------------------------------------------
-- the HUD map (play-test 22): with the small map on (mode 1, bottom right)
-- both lines ran under it. The game centres each line, trailing spaces
-- included (hud_map to=probe), so a line padded with spaces sits further
-- left: up to hudMapLineMax characters fit left of the map that way. A
-- line-1 message longer than that, and everything while the big map is on
-- (mode 2, the lower half of the screen), goes mid-screen instead
-- (SetMessage's position 1, which moves both lines, as the game's water
-- message does). Line 2's job texts are cut to hudMapLineMax (L.lineMax).
-------------------------------------------------------------------------------
local function avoid() return cfg and cfg.hudMapAvoid ~= false end

local function readMode()
  local ok, m = pcall(function() return Player.HUD.Map:GetCurrentMapMode() end)
  return ok and tonumber(m) or 0
end

function L.mapMode() return S and S.mode or readMode() end

-- the characters a line may have now (default: without the map)
function L.lineMax(default)
  if avoid() and L.mapMode() == 1 then return math.min(default or 40, cfg.hudMapLineMax or 30) end
  return default
end

-- a line's text as put on the screen: padded with trailing spaces so it
-- clears the small map
function L.pad(text)
  text = tostring(text or "")
  if not avoid() or L.mapMode() ~= 1 or text == "" then return text end
  -- (a space is narrower than a letter: ~11 px against ~18 at 800 x 600)
  local k = math.ceil((#text - (cfg.hudMapClearChars or 23)) * (cfg.hudMapSpaceRatio or 1.65))
  if k <= 0 then return text end
  return text .. string.rep(" ", k)
end

-- where the lines go for a line-1 text: 0 the bottom, 1 mid-screen
local function posFor(text)
  if not avoid() or cfg.hudMapMidScreen == false then return 0 end
  local mode = L.mapMode()
  if mode == 2 then return 1 end
  if mode == 1 and text and #text > (cfg.hudMapLineMax or 30) then return 1 end
  return 0
end

local function put(text, secs)
  local pos = posFor(text)
  S.pos = pos
  if pos == 0 then text = L.pad(text) end
  stats.mapPadded = (stats.mapPadded or 0) + ((pos == 0 and L.mapMode() == 1 and text ~= "") and 1 or 0)
  stats.mapMid = (stats.mapMid or 0) + (pos == 1 and 1 or 0)
  show(text, secs, pos)
end

-- (play-test 23) a newer message from the same source replaces the one up
-- and any of its older ones waiting: the shop's "next" offer cut the
-- arrival offer short, the cut offer was queued to come back, and with the
-- same key it went straight back up the next frame ("New Beetle" over
-- "Mini Cooper"; U then bought a car the screen never named).
-- hudSameKeyDrop false: the old way
local function sameKeyDrop() return cfg == nil or cfg.hudSameKeyDrop ~= false end

local function display(m, secs)
  local c = S.cur
  local same = m.key ~= nil and c ~= nil and c.key == m.key and sameKeyDrop()
  if m.key and sameKeyDrop() and on() then
    local q = S.queue
    for i = #q, 1, -1 do
      if q[i] ~= m and q[i].key == m.key then
        table.remove(q, i)
        stats.replaced = stats.replaced + 1
      end
    end
  end
  if c and busy() and c.text ~= m.text then
    stats.cut = stats.cut + 1
    -- a hint or info cut short by something more important comes back
    -- after it (unless its source has said something newer by then: it
    -- has, when the newer message has the same key)
    local left = c.secs - (S.t - c.at)
    if same then
      stats.superseded = (stats.superseded or 0) + 1
    elseif c.kind ~= "event" and rank(m.kind) > rank(c.kind) and on() then
      local had = (c.had or 0) + S.t - c.at
      if left > 0.5 and not c.gone and not (c.back and had >= (cfg and cfg.hudEventMin or 1.5)) then
        stats.n = (stats.n or 0) + 1
        stats.again = (stats.again or 0) + 1
        enqueue({ text = c.text, secs = math.max(1.5, left), kind = c.kind, key = c.key, posted = S.t, n = stats.n,
                  back = true, had = had })
      end
    elseif m.now and c.kind == "event" and on() and left > 0.5 and S.t - c.at < (cfg and cfg.hudEventMin or 1.5) then
      -- (a key's answer over a fresh event: the event comes back once the
      -- answer has had its own hudEventMin)
      stats.n = (stats.n or 0) + 1
      stats.again = (stats.again or 0) + 1
      enqueue({ text = c.text, secs = math.max(1.5, left), kind = c.kind, key = c.key, posted = S.t, n = stats.n,
                notBefore = S.t + (cfg and cfg.hudEventMin or 1.5) })
    end
  end
  m.at, m.secs = S.t, secs or m.secs
  S.cur = m
  stats.shown = stats.shown + 1
  local waited = S.t - m.posted
  if waited > stats.waitMax then stats.waitMax = waited end
  if waited > 0.05 then log("HUD line 1: '%s' (%s) after %.1f s in the queue", m.text, m.kind, waited) end
  put(m.text, m.secs)
end

-- may `m` go on the line now?
local function canShow(m)
  if m.notBefore and S.t < m.notBefore then return false end
  if not busy() then return true end
  local c = S.cur
  if m.key and c.key == m.key then return true end  -- (the same source: the newer one)
  local rm, rc = rank(m.kind), rank(c.kind)
  if rm > rc then return true end
  if rm < rc then return false end
  -- the same kind from another source: the one up has had its time first
  -- (a repeated shop hint used to wipe the pay-off hint the frame it came
  -- back: hud_queue 2026-12-11)
  return S.t - c.at >= (cfg and cfg.hudEventMin or 1.5)
end

-- A message for line 1: `kind` "event" (default), "info" or "hint"; `key`
-- names its source (a newer one from the same source replaces it in the
-- queue). now: the player pressed a key for it: up at once (hudAskedNow).
function L.post(text, seconds, kind, key, now)
  if not S then return false end
  text = tostring(text)
  seconds = seconds or 2.0
  kind = RANK[kind] and kind or "event"
  stats.posted = stats.posted + 1
  stats.n = (stats.n or 0) + 1
  local m = { text = text, secs = seconds, kind = kind, key = key, posted = S.t, n = stats.n }
  if not on() then display(m); return true end
  -- the same text as the one up: keep it up (no flicker, no queue)
  if busy() and S.cur.text == text then
    stats.kept = stats.kept + 1
    display(m, math.max(seconds, S.cur.secs - (S.t - S.cur.at)))
    return true
  end
  if now and cfg and cfg.hudAskedNow ~= false then
    m.now = true
    stats.asked = (stats.asked or 0) + 1
    local q = S.queue
    for i = #q, 1, -1 do
      if (key and q[i].key == key) or q[i].text == text then table.remove(q, i); stats.replaced = stats.replaced + 1 end
    end
    display(m)
    return true
  end
  if canShow(m) then display(m) else enqueue(m) end
  return true
end

-- a queued message that no longer holds (the pay-off hint once the stars
-- are gone or you left the garage): dropped; the one up stays, but doesn't
-- come back once it's cut short
function L.drop(key)
  if not S or not key then return 0 end
  local q, n = S.queue, 0
  for i = #q, 1, -1 do
    if q[i].key == key then table.remove(q, i); n = n + 1 end
  end
  stats.dropped = (stats.dropped or 0) + n
  if S.cur and S.cur.key == key then S.cur.gone = true end
  return n
end

-- (foot-polish) A refusal that holds only while its reason does ("Lose the
-- cops first" while you're wanted): `key` for it, and `holds()` checked
-- every frame while it waits in the queue; once it's false the message is
-- dropped (L.drop). In garage_shop the U refusal while wanted waited 2.1 s
-- and came up after the stars were gone, over the offer (gs_offer4).
-- Returns the key to post it with (nil with hudRefuseDrop false: the old
-- way, no key, nothing dropped). The one up stays.
function L.when(key, holds)
  if not S or (cfg and cfg.hudRefuseDrop == false) then return nil end
  S.watch = S.watch or {}
  S.watch[key] = { holds = holds, at = S.t }
  return key
end

-- (play-fixes-7, play-test 29) A refusal that is up when its reason goes
-- gives the line up to a message waiting: "Not with the cops this close"
-- (the shop's N) held "BUSTED!" back 1.3 s when the bust came, the
-- stars gone. hudRefuseCut false: it stays its full time
local function cutStale(key, e)
  local c = S.cur
  if cfg and cfg.hudRefuseCut == false then return false end
  if not (c and c.key == key and busy() and #S.queue > 0) then return false end
  local ok, still = pcall(e.holds)
  if not ok or still then return false end
  stats.refusalsCut = (stats.refusalsCut or 0) + 1
  log("HUD line 1: '%s' cut short after %.1f s (no longer so): '%s' waits", c.text, S.t - c.at, S.queue[1].text)
  c.secs = S.t - c.at
  return true
end

local function watchTick()
  local w = S.watch
  if not w then return end
  for key, e in pairs(w) do
    local waiting = false
    for _, m in ipairs(S.queue) do if m.key == key then waiting = true break end end
    local up = S.cur and S.cur.key == key and busy() and not (cfg and cfg.hudRefuseCut == false)
    if up and not waiting then
      if cutStale(key, e) then w[key] = nil end
    elseif not waiting then
      -- (shown already, or gone: forgotten after a moment)
      if S.t - e.at > 0.5 then w[key] = nil end
    else
      local ok, still = pcall(e.holds)
      if ok and not still then
        local n = L.drop(key)
        w[key] = nil
        stats.refusalsDropped = (stats.refusalsDropped or 0) + n
        log("HUD line 1: dropped %d queued '%s' message(s): no longer so", n, key)
      end
    end
  end
end

-- the map switched (the player's key) or a mid-screen message ran out: the
-- lines where they belong now
local function mapTick()
  S.mode = readMode()
  local up = busy()
  local want = up and posFor(S.cur.text) or posFor("")
  if S.mode ~= S.lastMode or want ~= S.pos then
    if S.lastMode ~= nil then stats.mapMoves = (stats.mapMoves or 0) + 1 end
    S.lastMode = S.mode
    if up then
      local c = S.cur
      put(c.text, math.max(0.1, c.secs - (S.t - c.at)))
    elseif S.pos ~= want then
      S.pos = want
      show("", 0, want)
    end
  end
end

function L.update(dt)
  if not S then return end
  S.t = S.t + dt
  if avoid() then mapTick() end
  watchTick()
  -- (the frame isn't known exactly: the game counts its own time)
  local over = S.cur and S.t - S.cur.at - S.cur.secs
  if over and over > -0.1 and over < 0.2 then back() end
  local q = S.queue
  if #q == 0 then return end
  -- too old to be worth showing
  for i = #q, 1, -1 do
    local m = q[i]
    local wait = cfg and cfg.hudWait and cfg.hudWait[m.kind] or ({ event = 10, info = 4, hint = 6 })[m.kind]
    if S.t - m.posted > wait then
      table.remove(q, i)
      stats.dropped = stats.dropped + 1
      log("HUD line 1: dropped '%s' (%s) after %.1f s in the queue", m.text, m.kind, S.t - m.posted)
    end
  end
  local m = q[1]
  if m and canShow(m) then
    table.remove(q, 1)
    display(m)
  end
end

-- The game's own message moved the lines (the water's "Sleep with the
-- fishes!" puts them mid-screen): show what's up again at the bottom, or
-- a blank line 1 with no timer.
function L.reposition()
  if not S then return end
  if busy() then
    local c = S.cur
    put(c.text, math.max(0.1, c.secs - (S.t - c.at)))
  else
    S.cur = nil
    S.pos = posFor("")
    show("", 0, S.pos)
  end
end

-- tests: { cur = { text, kind, key, age, secs }, queue = { texts }, stats }
function L.state()
  if not S then return nil end
  local c = S.cur
  local q = {}
  for i, m in ipairs(S.queue) do q[i] = m.text end
  return { cur = c and { text = c.text, kind = c.kind, key = c.key, age = S.t - c.at, secs = c.secs, up = busy() } or nil,
           queue = q, stats = stats, mapMode = S.mode, pos = S.pos }
end

return L
