-- Modtown Madness 2: what finished jobs leave you with (the gta-money
-- branch). A perk is yours once a counter of the career file (persist.lua)
-- has reached cfg.perkNeed[id]: nothing is saved here, so an old save has
-- its perks at once (quietly: only one earned while you play is announced).
--
--   hop      fares        hopKey in a taxi makes it jump (hopEvery s apart,
--                         only from the ground; not a stunt, so no stunt pay)
--   repair   car orders   repairs at the garages are free (shop.lua)
--   payoff   getaways     the pay-off costs perkPayoff of its price (payoff.lua)
--   vest     suspects     an armour vest after busted / wasted (upgrades.lua)
--   copcar   suspects     taking a police car: perkCopCar of its heat, one
--                         star from nothing instead of two (wanted.lua)
-- and every perkPackageEvery-th hidden package of a city: some cash and a
-- vest (pickups.lua; a present on the spot, not a perk you have).
--
-- After a job: "Next: taxi hop in 2 fares" on line 1 once it's free; the
-- stats pages (P) have it too.
--
-- cfg isn't changed: the other modules multiply by K.scale where they read
-- their value (citytune.lua swaps cfg's values per city).

local K = {}

local persist = require("scripts/ModtownMadness/persist")
local hudline = require("scripts/ModtownMadness/hudline")

local cfg, log, D = nil, function() end, {}
local S = nil
local sound = nil

-- in the order they're told. key: the counter; name: on the lines; sub: under the title
local LIST = {
  { id = "hop", key = "jobs_fare", unit = "fare", name = "taxi hop" },
  { id = "repair", key = "jobs_car", unit = "order", name = "free repairs" },
  { id = "payoff", key = "jobs_getaway", unit = "getaway", name = "cheap cops" },
  { id = "vest", key = "jobs_police", unit = "suspect", name = "free vest" },
  { id = "copcar", key = "jobs_police", unit = "suspect", name = "fleet deal" },
}

local function need(p) return cfg and cfg.perks and tonumber(cfg.perkNeed[p.id]) or nil end
-- (the vest's: no use with the vests off)
local function offered(p) return need(p) ~= nil and (p.id ~= "vest" or cfg.upgrades and cfg.upgradeVest) end
local function got(p) return offered(p) and (persist.data()[p.key] or 0) >= need(p) end

function K.has(id)
  for _, p in ipairs(LIST) do if p.id == id then return got(p) and true or false end end
  return false
end

-- what a value of another module is multiplied by: 1 while it's locked
function K.scale(id)
  if not K.has(id) then return 1 end
  return cfg.perkScale[id] or 1
end

-- "taxi hop in 2 fares"; without a perk: nil
local function toGo(p)
  local n = need(p) - (persist.data()[p.key] or 0)
  return string.format("%s in %d %s%s", p.name, n, p.unit, n == 1 and "" or "s"), n
end
-- the next perk of a counter ("jobs_fare"), nil when it has no more
local function nextOf(key)
  local best = nil
  for _, p in ipairs(LIST) do
    if p.key == key and offered(p) and not got(p) and (not best or need(p) < need(best)) then best = p end
  end
  return best
end

-- the stats pages: lists of pieces for persist.lua's lines
function K.pages()
  local pages = {}
  local own = D.owned()
  if #own > 0 then pages[#pages + 1] = own end
  if not cfg.perks then return pages end
  local have, open = {}, {}
  for _, p in ipairs(LIST) do if got(p) then have[#have + 1] = p.name end end
  if #have > 0 then have[1] = "perks: " .. have[1]; pages[#pages + 1] = have end
  local seen = {}
  for _, p in ipairs(LIST) do
    if not seen[p.key] then
      seen[p.key] = true
      local q = nextOf(p.key)
      if q then
        local text, n = toGo(q)
        open[#open + 1] = { text = "Next: " .. text, n = n }
      end
    end
  end
  table.sort(open, function(a, b) return a.n < b.n or a.n == b.n and a.text < b.text end)
  for k = 1, math.min(#open, cfg.perkPages) do pages[#pages + 1] = { open[k].text } end
  return pages
end

-------------------------------------------------------------------------------
-- earned while you play
-------------------------------------------------------------------------------
local function lineFree()
  local h = hudline.state()
  return h == nil or (h.cur == nil or not h.cur.up) and #h.queue == 0
end

local function unlocked(p)
  S.stats.unlocked = S.stats.unlocked + 1
  local sub = cfg.perkText[p.id]
  log("perks: '%s' unlocked (%s)", p.id, p.name)
  local screen = D.screen()
  local ok, up = false, nil
  if screen then ok, up = pcall(screen.title, p.name:upper(), sub, 4.0, "yellow") end
  if not ok or up == false then  -- (false: BUSTED or WASTED is up)
    D.hud("New perk: " .. p.name, 3.0, "event", "perk")
    S.say, S.sayAt = sub, S.t
  end
  if sound then
    local ok = pcall(function() sound:PlayOnce(cfg.perkVolume, 1.0) end)
    if not ok then sound = nil end
  end
end

local function lookAtCounters()
  local d = persist.data()
  if d ~= S.data then  -- (the first look, another save: what it has, it has)
    S.data, S.have, S.count = d, {}, {}
    for _, p in ipairs(LIST) do S.have[p.id], S.count[p.key] = got(p), d[p.key] end
    return
  end
  for _, p in ipairs(LIST) do
    if d[p.key] ~= S.count[p.key] then S.changed = p.key end
  end
  if not S.changed then return end
  local key, new = S.changed, false
  S.changed = nil
  local more = d[key] > (S.count[key] or 0)
  S.count[key] = d[key]
  for _, p in ipairs(LIST) do
    if p.key == key then
      local g = got(p)
      if g and not S.have[p.id] and more then new = true; unlocked(p) end
      S.have[p.id] = g
    end
  end
  local q = nextOf(key)
  if more and not new and q then S.say, S.sayAt = "Next: " .. toGo(q), S.t end
end

-------------------------------------------------------------------------------
-- the taxi's hop
-------------------------------------------------------------------------------
local function hop()
  local car = Player.Car
  local ground = car.CarSim:OnGround()
  if S.t < S.hopAt or ground == 0 or ground == false then return end
  S.hopWant = 0
  S.hopAt = S.t + cfg.hopEvery
  S.stats.hops = S.stats.hops + 1
  D.noStunt()
  local ics = car:GetICS()
  local w = ics.Velocity
  ics.Velocity = Vector3(w.x, w.y + cfg.hopSpeed, w.z)
  log("perks: hop #%d", S.stats.hops)
end

-- every frame. driving: in the car, in control
function K.update(dt, driving, pressed)
  if not S or not cfg.perks then return end
  S.t = S.t + dt
  S.lookIn = S.lookIn - dt
  if S.lookIn <= 0 then S.lookIn = 0.2; lookAtCounters() end
  if S.say then
    local age = S.t - S.sayAt
    if age > cfg.perkSayFor or D.wanted() > 0 then S.say = nil
    elseif age > 0.5 and lineFree() then D.hud(S.say, 2.5, "info", "perk"); S.say = nil end
  end
  -- (pressed just before the wheels touch: as they do)
  if pressed then S.hopWant = S.t + 0.3 end
  if driving and S.t < S.hopWant and K.has("hop") and D.isTaxi() then hop() end
end

-- you've been busted or wasted and are back on your feet (main.lua)
function K.respawned()
  if S and K.has("vest") and D.giveVest() then
    log("perks: a free vest")
    D.hud(cfg.perkVestText, 2.5, "info", "vest")
  end
end

-- the k-th hidden package of a city taken (pickups.lua)
function K.package(k)
  local every = cfg.perks and tonumber(cfg.perkPackageEvery)
  if not S or not every or k % every ~= 0 then return end
  local vest = D.giveVest()
  log("perks: package %d: $%d%s", k, cfg.perkPackagePay, vest and " and a vest" or "")
  persist.earn("present", cfg.perkPackagePay)
  D.hud(string.format(vest and "%d packages: $%d and a vest" or "%d packages: $%d more", k, cfg.perkPackagePay), 3.0, "event", "package5")
end

function K.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  S = { t = 0, lookIn = 0, data = nil, have = {}, count = {}, say = nil, hopAt = 0, hopWant = 0, stats = { unlocked = 0, hops = 0 } }
  sound = nil
  if not cfg.perks or not cfg.perkSound or Game == nil then return end
  local ok, err = pcall(function()
    local s = AudSoundBase(AudSoundBase.Get2DFlags(), 1)
    if s:Load(cfg.perkSound, 0) then sound = s end
  end)
  if not ok then log("perks: sound error %s", tostring(err)) end
end

-- tests
function K.state() return S end
K.LIST = LIST

return K
