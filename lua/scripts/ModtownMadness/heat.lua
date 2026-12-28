-- Modtown Madness 2: what the stars do to a chase (gta-heat branch).
--
-- * H.lost(): nil, or 0..1: how far the escape has got while no cop sees
--   you, from the timers the chase already has (for the HUD). Plus a short
--   "They lost you" once a search.
-- * Car swap (heatSwap): get into another car while no cop has seen you for
--   heatSwapUnseen s and the time left is halved, once a chase, until a cop
--   sees you again.
-- * Each new star tier said once a chase, in one line (heatTiers).
-- wanted.lua asks H.need (the escape's times); main.lua calls init / reset at each level start and update each frame.

local H = {}

local cfg, log, D = nil, function() end, {}
local S = nil

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) local dx, dz = a.x - b.x, a.z - b.z; return math.sqrt(dx * dx + dz * dz) end

function H.reset()
  S = { t = 0, wanted = 0, said = {}, lostSaid = false, lostSaidAt = -99, switches = nil, swapUsed = false, bonus = nil,
        block = nil, cands = nil, planAt = 0, nextBlockAt = 0, highFor = 0,
        stats = { lost = 0, swaps = 0, swapRefused = nil, tiers = 0, blocks = 0, warned = 0, passed = 0, dropped = 0, hits = 0,
                  held = 0, why = {}, ms = 0, msMax = 0, frames = 0, placeMs = 0 } }
end

-- deps: hud, wanted, onFoot, respawning, playerPos, speed, switches, model, lastCrime, parkCar, removeParked,
-- parked, carsNear, live, chasing (cops after you now), policeModel, goals (points to keep clear of),
-- mission (one is running), escape (wanted.lua: the escape's counts), when (hudline.lua)
function H.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps or {}
  H.reset()
end

-------------------------------------------------------------------------------
-- the escape: how far it has got, and the car swap
-------------------------------------------------------------------------------
-- the time needed on a count (which: "sight" / "calm") that has `T` to go in
-- all: after a swap half of what was left then
function H.need(T, which)
  local b = S and S.bonus
  if not b then return T end
  local had = b[which] or 0
  if T <= had then return T end
  return had + (T - had) * (cfg.heatSwapLeft or 0.5)
end

function H.lost()
  if not S or D.wanted() <= 0 or D.respawning() then return nil end
  local e = D.escape()
  if e.seen or (e.unseenFor or 0) < (cfg.heatLostAfter or 1.5) then return nil end
  return math.max(0, math.min(1, e.progress))
end

local function updateLost(e)
  if e.seen or not e.unseenFor then S.lostSaid = false return end
  if S.lostSaid or cfg.heatLostText == false or e.unseenFor < (cfg.heatLostSay or 3) or not e.everSeen then return end
  if S.t - S.lostSaidAt < 15 then S.lostSaid = true return end
  S.lostSaid, S.lostSaidAt = true, S.t
  S.stats.lost = S.stats.lost + 1
  D.hud(D.onFoot() and "They lost you. Stay hidden!" or "They lost you. Keep going!", 2.5, "event",
        D.when("heat-lost", function() return S ~= nil and S.lostSaid and D.wanted() > 0 end))
end

local function updateSwap(e)
  local n = D.switches()
  local before = S.switches
  S.switches = n
  if S.bonus and e.seen then S.bonus = nil; log("heat: seen in the new car, the swap no longer counts") end
  -- (the car they know: the one you're in while a cop sees you)
  if not S.known or (e.seen and not D.onFoot()) then S.known = D.model() end
  if not before or n == before or D.respawning() then return end
  local why = nil
  if cfg.heatSwap == false then why = "off"
  elseif S.swapUsed then why = "once a chase"
  elseif e.seen or (e.unseenFor or 0) < (cfg.heatSwapUnseen or 3) then why = "not unseen long enough"
  elseif D.model() == S.known then why = "same model and paint"
  elseif string.lower(D.model()):find("cop") then why = "a police car"
  else
    local c = D.lastCrime()
    if c and c.seen and os.clock() - c.at < 10 then why = "seen taking it" end
  end
  S.stats.swapRefused = why
  if why then log("heat: car changed (%s): no bonus, %s", D.model(), why) return end
  S.swapUsed = true
  S.bonus = { sight = e.lostFor or 0, calm = e.calmFor or 0 }
  S.stats.swaps = S.stats.swaps + 1
  log("heat: into a '%s' unseen (%.1f s): the time left is cut to x%.2f", D.model(), e.unseenFor, cfg.heatSwapLeft or 0.5)
  D.hud("New car! They want the old one", 3.0, "event", D.when("heat-swap", function() return D.wanted() > 0 end))
end

-------------------------------------------------------------------------------
-- star tiers
-------------------------------------------------------------------------------
local function blocksOn()
  if not cfg.roadBlocks then return false end
  local c = cfg.roadBlockCities
  return not c or c[D.city()] == true
end

local function updateTier(w)
  if w == S.wanted then return end
  local up = w > S.wanted
  S.wanted = w
  if w == 0 then S.said, S.swapUsed, S.bonus, S.known, S.lostSaid = {}, false, nil, nil, false return end
  if not up or S.said[w] or cfg.heatTiers == false then return end
  for n = 1, w do S.said[n] = true end
  local text = (cfg.heatTierText or {})[w]
  if w == 3 and not blocksOn() then text = cfg.heatTierNoBlocks end
  if w == 4 and cfg.copGuns == false then text = nil end
  if not text then return end
  S.stats.tiers = S.stats.tiers + 1
  -- ("info": under the crime that brought the star, up when the line is free)
  D.hud(text, 2.5, "info", D.when("heat-tier", function() return D.wanted() == w end))
end

-------------------------------------------------------------------------------
function H.update(dt)
  if not S then return end
  local t0 = os.clock()
  S.t = S.t + dt
  local w = D.wanted()
  local ok, err = pcall(function()
    updateTier(w)
    if w > 0 then
      local e = D.escape()
      updateLost(e)
      updateSwap(e)
    else
      S.switches = D.switches()
    end
  end)
  if not ok then
    S.err = tostring(err)
    log("heat: error: %s", S.err)
  end
  local ms = (os.clock() - t0) * 1000
  local st = S.stats
  st.ms, st.frames, st.msMax = st.ms + ms, st.frames + 1, math.max(st.msMax, ms)
end

-- tests
function H.state() return S end
function H.deps() return D end
function H.blocksOn() return blocksOn() end

return H
