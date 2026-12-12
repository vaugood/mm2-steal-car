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
--
-- main.lua's hudMessage is the only way in (no new local there: this is
-- M.hudline); `show(text, seconds)` is main.lua's: the SetMessage itself,
-- the stars put back on line 2 and the tests' watcher.

local L = {}

local cfg = nil
local log = function() end
local show = function() end

local RANK = { hint = 1, info = 2, event = 3 }

local S = nil
local stats = nil

local function rank(kind) return RANK[kind] or 3 end

function L.init(config, logger, showFn)
  cfg, log, show = config, logger or log, showFn or show
  S = { t = 0, cur = nil, queue = {} }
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

local function display(m, secs)
  local c = S.cur
  if c and busy() and c.text ~= m.text then
    stats.cut = stats.cut + 1
    -- a hint or info cut short by something more important comes back
    -- after it (unless its source has said something newer by then)
    if c.kind ~= "event" and rank(m.kind) > rank(c.kind) and on() then
      local left = c.secs - (S.t - c.at)
      if left > 0.5 then
        stats.n = (stats.n or 0) + 1
        stats.again = (stats.again or 0) + 1
        enqueue({ text = c.text, secs = math.max(1.5, left), kind = c.kind, key = c.key, posted = S.t, n = stats.n })
      end
    end
  end
  m.at, m.secs = S.t, secs or m.secs
  S.cur = m
  stats.shown = stats.shown + 1
  local waited = S.t - m.posted
  if waited > stats.waitMax then stats.waitMax = waited end
  if waited > 0.05 then log("HUD line 1: '%s' (%s) after %.1f s in the queue", m.text, m.kind, waited) end
  show(m.text, m.secs)
end

-- may `m` go on the line now?
local function canShow(m)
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
-- queue).
function L.post(text, seconds, kind, key)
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
  if canShow(m) then display(m) else enqueue(m) end
  return true
end

function L.update(dt)
  if not S then return end
  S.t = S.t + dt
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
    show(c.text, math.max(0.1, c.secs - (S.t - c.at)))
  else
    S.cur = nil
    show("", 0)
  end
end

-- tests: { cur = { text, kind, key, age, secs }, queue = { texts }, stats }
function L.state()
  if not S then return nil end
  local c = S.cur
  local q = {}
  for i, m in ipairs(S.queue) do q[i] = m.text end
  return { cur = c and { text = c.text, kind = c.kind, key = c.key, age = S.t - c.at, secs = c.secs, up = busy() } or nil,
           queue = q, stats = stats }
end

return L
