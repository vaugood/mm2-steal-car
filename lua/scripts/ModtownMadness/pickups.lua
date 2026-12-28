-- Modtown Madness 2: things you pick up by touching them (the pickups
-- branch).
--
--   * hidden packages: 20 per city (pickupspots.lua). Taken on foot or in
--     a car. Each pays packagePay once, the last one packageAllPay more. The ones you've found are kept
--     in the career file as one hexadecimal number per city
--     ("packages_sf=1f": bit i-1 is package i), so the order of the spots
--     must never change;
--   * first-aid kits: a few fixed spots per city, on foot only. One gives firstAidHeal
--     health when you need it (at full health it stays) and is back
--     firstAidBack s later. Not saved.
--   * things a mission puts down for a while (P.show, P.hide), on foot only:
--     not parcels, not saved, there with the feature off too.
--
-- Drawn with the hook's vgl calls from a luaNode's Cull, as gun.lua's
-- crosshair, but with one world matrix per object and vertices made once:
-- no garbage per frame. The depth test is on: walls hide them.

local P = {}
local hudline = require("scripts/ModtownMadness/hudline")

local cfg, log, D = nil, function() end, {}
local spots = require("scripts/ModtownMadness/pickupspots")
local S = nil
local node, sounds = nil, {}
local extra = { t = 0, all = {}, taken = 0, drawn = 0 }  -- (the missions')

-- the career file's keys (persist.lua keeps keys it doesn't know)
local function packagesKey(city) return "packages_" .. city end
local HINTS = "package_hints"

local function bits(city)
  if not D.persist then return 0 end  -- (before the level's init)
  return tonumber(D.persist.extra(packagesKey(city)) or "", 16) or 0
end
local function has(mask, i) return mask & (1 << (i - 1)) ~= 0 end
local function count(mask, n)
  local k = 0
  for i = 1, n do if has(mask, i) then k = k + 1 end end
  return k
end

-- how many of a city's packages you have, and how many there are
function P.found(city)
  local c = spots[city]
  if not c then return 0, 0 end
  return count(bits(city), #c.packages), #c.packages
end

-- a line for the stats pages (persist.lua), nil with the feature off
function P.statsLine()
  if not cfg or not cfg.pickups then return nil end
  local a, n = P.found("sf")
  local b, m = P.found("london")
  return string.format("Packages SF %d/%d London %d/%d", a, n, b, m)
end

function P.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  S, extra = nil, { t = 0, all = {}, taken = 0, drawn = 0 }
  if not cfg.pickups then return end
  local city = D.city()
  local c = spots[city]
  if not c then log("pickups: none in '%s'", tostring(city)); return end
  S = { t = 0, city = city, all = {}, near = {}, lookIn = 0, hintIn = 0, hinted = {}, taken = 0, healed = 0, drawn = 0 }
  for i, p in ipairs(c.packages) do S.all[#S.all + 1] = { kind = "package", i = i, x = p[1], y = p[2], z = p[3] } end
  for i, p in ipairs(c.firstaid) do S.all[#S.all + 1] = { kind = "aid", i = i, x = p[1], y = p[2], z = p[3], back = 0 } end
  log("pickups: %s, %d of %d packages found, %d first-aid kits", city, count(bits(city), #c.packages), #c.packages, #c.firstaid)
end

local function play(what)
  local s = sounds[what]
  if not s then return end
  local ok, err = pcall(function() s:PlayOnce(cfg.pickupVolume, 1.0) end)
  if not ok then sounds[what] = nil; log("pickups: sound error %s", tostring(err)) end
end

local function takePackage(e)
  local mask = bits(S.city)
  if has(mask, e.i) then return end
  mask = mask | (1 << (e.i - 1))
  D.persist.setExtra(packagesKey(S.city), string.format("%x", mask))
  local n = #spots[S.city].packages
  local k = count(mask, n)
  local all = k == n
  S.taken = S.taken + 1
  log("pickups: package #%d, %d of %d", e.i, k, n)
  D.persist.earn("package", cfg.packagePay + (all and cfg.packageAllPay or 0))  -- (saves, the mark too)
  hudline.drop("packagehint")
  D.hud(string.format("Package %d of %d: $%d", k, n, cfg.packagePay), 3.0, "event", "package")
  if D.present and not all then D.present(k) end  -- (perks.lua)
  if all then D.hud(string.format("All %d packages! $%d", n, cfg.packageAllPay), 5.0, "event", "packages") end
  play(all and "all" or "package")
end

local function touchKit(e)
  local h = D.health()
  if h > cfg.maxHealth - 0.5 then
    -- (it stays; said once each time you walk up to it)
    if not e.told then e.told = true; D.hud("Health is full already", 2.0, "info", "health") end
    return
  end
  h = D.heal(cfg.firstAidHeal)
  e.back = S.t + cfg.firstAidBack
  S.healed = S.healed + 1
  log("pickups: first-aid kit #%d, health %.0f", e.i, h)
  D.hud(string.format("First aid: health %d", math.floor(h + 0.5)), 2.5, "event", "health")
  play("aid")
end

-- what's within pickupRange, looked up 4 times a second
local function look(here)
  local near, r = {}, cfg.pickupRange
  local mask = bits(S.city)
  for _, e in ipairs(S.all) do
    local dx, dy, dz = e.x - here.x, e.y - here.y, e.z - here.z
    e.d = math.sqrt(dx * dx + dy * dy + dz * dz)
    if e.d > 5 then e.told = nil end
    if e.d < r and (e.kind == "aid" or not has(mask, e.i)) then near[#near + 1] = e end
  end
  S.near = near
end

-- "there's one here": the first packageHints times, one a package
local function hint()
  if S.hintIn > 0 or D.wanted() > 0 or next(extra.all) then return end
  local n = tonumber(D.persist.extra(HINTS) or "") or 0
  if n >= cfg.packageHints then return end
  for _, e in ipairs(S.near) do
    if e.kind == "package" and e.d < cfg.packageHintDist and not S.hinted[e.i] then
      S.hinted[e.i], S.hintIn = true, cfg.packageHintEvery
      D.persist.setExtra(HINTS, tostring(n + 1))  -- (saved with the next save)
      D.hud("A package is hidden near here", 3.0, "hint", "packagehint")
      return
    end
  end
end

-- Missions: something lies at `at` (the ground there) until you touch it on
-- foot: it's gone, then fn(name) is called. The same name again moves it.
-- kind: "case" (an orange one). All gone at the next level's start.
function P.show(name, at, fn, kind)
  extra.all[name] = { kind = kind or "case", i = #name, x = at.x, y = at.y, z = at.z, fn = fn }
end
function P.hide(name) extra.all[name] = nil end

local function updateExtra(dt, can, here, onFoot)
  extra.t = extra.t + dt
  if not can or not onFoot then return end
  local got = nil
  for name, e in pairs(extra.all) do
    if math.abs(e.y - here.y) < 2.5 and (e.x - here.x) ^ 2 + (e.z - here.z) ^ 2 < cfg.pickupReach ^ 2 then got = name end
  end
  if not got then return end
  local fn = extra.all[got].fn
  extra.all[got], extra.taken = nil, extra.taken + 1
  log("pickups: '%s' taken", got)
  play("case")
  local ok, err = pcall(fn, got)
  if not ok then log("pickups: '%s' error: %s", got, tostring(err)) end
end

-- every frame. `can`: in control; here: your feet, or your car's origin
function P.update(dt, can, here, onFoot)
  if next(extra.all) then updateExtra(dt, can, here, onFoot) end
  if not S or not cfg.pickups then return end
  S.t = S.t + dt
  S.lookIn, S.hintIn = S.lookIn - dt, S.hintIn - dt
  if S.lookIn <= 0 then S.lookIn = 0.25; look(here); if can then hint() end end
  if not can or #S.near == 0 then return end
  local m, half, long  -- (the car's box)
  for _, e in ipairs(S.near) do
    local dx, dy, dz = e.x - here.x, e.y - here.y, e.z - here.z
    local touch = false
    if math.abs(dy) < 2.5 and dx * dx + dz * dz < 100 and not (e.kind == "aid" and (not onFoot or S.t < e.back)) then
      if onFoot then
        touch = dx * dx + dz * dz < cfg.pickupReach ^ 2
      else
        if not m then
          m = Player.Car.Instance:GetMatrix()
          local s = Player.Car.CarSim.Size
          half, long = s.x / 2 + cfg.pickupCarReach, s.z / 2 + cfg.pickupCarReach
        end
        local r, b = m:GetRow(0), m:GetRow(2)
        touch = math.abs(dx * r.x + dy * r.y + dz * r.z) < half and math.abs(dx * b.x + dy * b.y + dz * b.z) < long
      end
    end
    if touch then
      if e.kind == "package" then takePackage(e); S.lookIn = 0 else touchKit(e) end
    end
  end
end

-------------------------------------------------------------------------------
-- drawing
-------------------------------------------------------------------------------
-- a shape: boxes { colour, x, y, z, half sizes } round the object's middle
local PURPLE, GOLD, WHITE, RED = { 0.62, 0.22, 0.95 }, { 1.0, 0.85, 0.15 }, { 1, 1, 1 }, { 0.95, 0.1, 0.1 }
local ORANGE, BLACK, BROWN = { 1.0, 0.45, 0.05 }, { 0.12, 0.12, 0.12 }, { 0.55, 0.26, 0.1 }
local SHAPES = {
  package = {
    { PURPLE, 0, 0, 0, 0.36, 0.30, 0.36 },
    { GOLD, 0, 0, 0, 0.375, 0.315, 0.07 }, { GOLD, 0, 0, 0, 0.07, 0.315, 0.375 },  -- the ribbon
    { GOLD, -0.13, 0.39, 0, 0.11, 0.07, 0.05 }, { GOLD, 0.13, 0.39, 0, 0.11, 0.07, 0.05 },  -- the bow
  },
  aid = {
    { WHITE, 0, 0, 0, 0.42, 0.32, 0.18 },
    { RED, 0, 0, 0, 0.20, 0.065, 0.195 }, { RED, 0, 0, 0, 0.065, 0.20, 0.195 },  -- the cross, both sides
    { RED, 0, 0.38, 0, 0.14, 0.025, 0.04 }, { RED, -0.12, 0.35, 0, 0.025, 0.04, 0.04 }, { RED, 0.12, 0.35, 0, 0.025, 0.04, 0.04 },  -- the handle
  },
  bag = {  -- (gta-street: a snatched one)
    { BROWN, 0, 0, 0, 0.34, 0.24, 0.13 }, { GOLD, 0, 0.06, 0, 0.06, 0.06, 0.145 },
    { BROWN, -0.2, 0.36, 0, 0.03, 0.13, 0.03 }, { BROWN, 0.2, 0.36, 0, 0.03, 0.13, 0.03 }, { BROWN, 0, 0.48, 0, 0.2, 0.03, 0.03 },  -- the handle
  },
  case = {
    { ORANGE, 0, 0, 0, 0.55, 0.34, 0.13 },
    { BLACK, 0, 0, 0, 0.565, 0.03, 0.145 }, { BLACK, -0.3, 0, 0, 0.04, 0.355, 0.145 }, { BLACK, 0.3, 0, 0, 0.04, 0.355, 0.145 },  -- the lid, the straps
    { BLACK, 0, 0.47, 0, 0.18, 0.03, 0.04 }, { BLACK, -0.15, 0.41, 0, 0.03, 0.07, 0.04 }, { BLACK, 0.15, 0.41, 0, 0.03, 0.07, 0.04 },  -- the handle
  },
}
-- six faces: the way each looks, and its corners (signs of the half sizes)
local FACES = {
  { 1, 0, 0, { 1, -1, -1 }, { 1, 1, -1 }, { 1, 1, 1 }, { 1, -1, 1 } },
  { -1, 0, 0, { -1, -1, 1 }, { -1, 1, 1 }, { -1, 1, -1 }, { -1, -1, -1 } },
  { 0, 1, 0, { -1, 1, -1 }, { -1, 1, 1 }, { 1, 1, 1 }, { 1, 1, -1 } },
  { 0, -1, 0, { -1, -1, 1 }, { -1, -1, -1 }, { 1, -1, -1 }, { 1, -1, 1 } },
  { 0, 0, 1, { 1, -1, 1 }, { 1, 1, 1 }, { -1, 1, 1 }, { -1, -1, 1 } },
  { 0, 0, -1, { -1, -1, -1 }, { -1, 1, -1 }, { 1, 1, -1 }, { 1, -1, -1 } },
}
local SHADES = 8
local mtx = nil

-- the shapes as vertices, the colours in SHADES steps (once)
local function build()
  mtx = Matrix34()
  for _, shape in pairs(SHAPES) do
    shape.faces = {}
    for _, b in ipairs(shape) do
      local tones = b[1].tones
      if not tones then
        tones = {}
        for k = 0, SHADES do
          local s = 0.6 + 0.4 * k / SHADES
          tones[k] = Vector4(b[1][1] * s, b[1][2] * s, b[1][3] * s, 1)
        end
        b[1].tones = tones
      end
      for _, f in ipairs(FACES) do
        local pts = {}
        for _, c in ipairs({ 4, 5, 6, 4, 6, 7 }) do
          pts[#pts + 1] = b[2] + f[c][1] * b[5]
          pts[#pts + 1] = b[3] + f[c][2] * b[6]
          pts[#pts + 1] = b[4] + f[c][3] * b[7]
        end
        shape.faces[#shape.faces + 1] = { x = f[1], y = f[2], z = f[3], tones = tones, pts = pts }
      end
    end
  end
end

-- how light each way a box can face is, at a turn of (s, c): light from the
-- side and above, whatever the time of day (it's to be noticed at night too)
local function tone(f, s, c)
  if f.y > 0 then return SHADES elseif f.y < 0 then return 0 end
  local wx, wz = f.x * c + f.z * s, f.z * c - f.x * s
  return math.floor(SHADES * (0.5 + 0.5 * (wx * 0.8 + wz * 0.6)) + 0.5)
end

local function draw()
  if not cfg then return end
  local own = S and cfg.pickups and #S.near or 0
  if own == 0 and not next(extra.all) then return end
  if not mtx then build() end
  local cam = Player.CamView.CurrentCamera:GetMatrix()
  local eye, back = cam:GetRow(3), cam:GetRow(2)
  local begun, cull, depth = false, nil, nil
  local function one(e, now, count)
    local ex, ey, ez = e.x - eye.x, e.y - eye.y, e.z - eye.z
    -- (only what's in front of the camera, which looks down its -Z)
    if ex * back.x + ey * back.y + ez * back.z < 2 and not (e.kind == "aid" and now < e.back) then
      if not begun then
        begun = true
        vglUnbindTexture()
        cull, depth = rglEnableDisable(RGL_CULL_FACE, false), rglEnableDisable(RGL_DEPTH_TEST, true)
      end
      local a = now * cfg.pickupSpin + e.i
      local s, c = math.sin(a), math.cos(a)
      mtx.m00, mtx.m01, mtx.m02 = c, 0, -s
      mtx.m10, mtx.m11, mtx.m12 = 0, 1, 0
      mtx.m20, mtx.m21, mtx.m22 = s, 0, c
      mtx.m30, mtx.m31, mtx.m32 = e.x, e.y + cfg.pickupHeight + cfg.pickupBob * math.sin(now * 2.5 + e.i), e.z
      rglWorldMatrix(mtx)
      -- (the eye in the object's own turn: faces that look away are left out)
      local lx, ly, lz = ex * c - ez * s, ey + cfg.pickupHeight, ex * s + ez * c
      vglBegin(DRAWMODE_TRIANGLELIST, 0)
      for _, f in ipairs(SHAPES[e.kind].faces) do
        if f.x * lx + f.y * ly + f.z * lz < 0.5 then
          rglSetColor(f.tones[tone(f, s, c)])
          local p = f.pts
          for k = 1, 16, 3 do vglVertex(p[k], p[k + 1], p[k + 2]) end
        end
      end
      vglEnd()
      count.drawn = count.drawn + 1
    end
  end
  for k = 1, own do one(S.near[k], S.t, S) end
  for _, e in pairs(extra.all) do
    if (e.x - eye.x) ^ 2 + (e.z - eye.z) ^ 2 < (cfg.missionCaseRange or 150) ^ 2 then one(e, extra.t, extra) end
  end
  if begun then
    rglWorldIdentity()
    rglEnableDisable(RGL_CULL_FACE, cull)
    rglEnableDisable(RGL_DEPTH_TEST, depth)
  end
end

-- one of the game's own sounds, loaded at the level's start (loading one
-- mid-game froze the game once: docs/lua-api-notes.md)
local function load(what, name)
  if not name then return end
  local ok, err = pcall(function()
    local s = AudSoundBase(AudSoundBase.Get2DFlags(), 2)
    local got = s:Load(name, 0)
    log("pickups: sound %s loaded: %s", name, tostring(got))
    if got then sounds[what] = s end
  end)
  if not ok then log("pickups: sound error %s", tostring(err)) end
end

-- from the mod's onStateBegin, after init: our node joins this game's
function P.attach()
  sounds = {}
  if Game == nil or not S and not cfg.missions and not cfg.streetLife then return end
  if node == nil then
    node = luaNode("modtownPickups")  -- kept for good, as gun.lua's
    node.AutoDeclareCullable = true
    node.Cull = function()
      local t0 = P.timing and os.clock()
      local ok, err = pcall(draw)
      if t0 then P.timing(os.clock() - t0) end
      if not ok and not P.lastError then P.lastError = tostring(err); log("pickups draw error: %s", P.lastError) end
    end
  end
  Game:AddChild(node)
  if cfg.missions then load("case", cfg.missionCaseSound) end
  if not S then return end
  load("package", cfg.packageSound)
  load("all", cfg.packageAllSound)
  load("aid", cfg.firstAidSound)
end

-- tests
function P.state() return S end
function P.extras() return extra end
function P.spots(city) return spots[city] end

return P
