-- Modtown Madness 2: a store to walk into (store branch). One a city, at a
-- shop front (cfg.storeSpots), marked by places.lua.
--
--   * On foot at its door with no stars, E: the picture goes black, and you
--     stand in the shop. Walk about, buy at the counter (U: buy, N: next),
--     leave by the door (walk into it, or E).
--   * The room isn't in the city's files and nothing of the city is changed:
--     it is drawn here, a closed box storeDepth m under the street before
--     the shop, where the game still has you in the same room of the city.
--     The game knows no floor or wall there, so the feet (S.clamp) and the
--     camera (S.reach) are kept inside from here, and the hook's own search
--     for the ground is off meanwhile (main.lua).
--   * What can't be going on when you go in: stars, an officer on foot after
--     you, a mission, a job, a street event, a rampage.
--
--   * Robbing it (storeRob): F draws the gun in there (not a click), held on
--     the clerk storeRobAim s it's a robbery. The clerk fills a bag from the
--     till while the gun stays on them, faster after a shot over their head;
--     U takes the bag as it is. Stars come as you leave: two, three once the
--     silent alarm has run out. The money is yours when the stars are gone,
--     lost when you're busted or wasted. The shop stays shut a while.
--
-- Pictures on the walls are the game's own textures, loaded by name.
-- store = false in config.lua: no store.

local M = {}

local persist = require("scripts/ModtownMadness/persist")
local hudline = require("scripts/ModtownMadness/hudline")
local places = require("scripts/ModtownMadness/places")
local upgrades = require("scripts/ModtownMadness/upgrades")
local screen = require("scripts/ModtownMadness/screen")

local cfg, log, D = nil, function() end, {}
local S = nil
local node, mtx = nil, nil
local clerks = {}  -- (by model; never freed: a ped's instance stays in the level)
local ID = "store"

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-------------------------------------------------------------------------------
-- the room: m from the middle of its floor. You come in at +z, looking to -z.
-------------------------------------------------------------------------------
local X, Z, H = 4.5, 5.0, 3.2            -- half its width, half its length, its height
local COUNTER = -2.4                     -- the counter's front
local FEET = { -3.5, 3.4, -1.95, 4.45 }  -- where your feet may be: x, x, z, z
local EYES = { -3.8, 3.7, 0.35, 2.75, -3.0, 4.65 }  -- ...and the camera (further out, or it sat on your head along a wall): x, x, y, y, z, z
local ISLAND = { -2.3, -1.5, -0.4, 2.0, 1.3 }      -- the shelves in the middle: x, x, z, z, height
local INSIDE = { 0, 2.2 }                -- where you stand when you come in
local CLERK = { 1.0, -3.7 }

local groups, order = nil, nil           -- by texture ("": none): { c = colours, p = corners, t = their places in the picture }

local function face(tex, colour, light, p, uv)
  local g = groups[tex]
  if not g then g = { c = {}, p = {}, t = tex ~= "" and {} or nil }; groups[tex] = g; order[#order + 1] = tex end
  g.c[#g.c + 1] = Vector4(colour[1] * light, colour[2] * light, colour[3] * light, 1)
  for _, i in ipairs({ 1, 2, 3, 1, 3, 4 }) do
    local q = p[i]
    g.p[#g.p + 1], g.p[#g.p + 2], g.p[#g.p + 3] = q[1], q[2], q[3]
    if g.t then
      local u = uv or { 0, 0, 1, 1 }
      g.t[#g.t + 1] = Vector2(u[(i == 1 or i == 4) and 1 or 3], u[i <= 2 and 2 or 4])
    end
  end
end
-- upright, from x0, z0 to x1, z1; left to right as you look at it
local function wall(tex, colour, light, x0, z0, x1, z1, y0, y1, uv)
  face(tex, colour, light, { { x0, y0, z0 }, { x1, y0, z1 }, { x1, y1, z1 }, { x0, y1, z0 } }, uv)
end
local function slab(colour, light, x0, z0, x1, z1, y, tex, uv)
  face(tex or "", colour, light, { { x0, y, z1 }, { x1, y, z1 }, { x1, y, z0 }, { x0, y, z0 } }, uv)
end
-- a box; `sides`: which are seen (n: -z, s: +z, e: +x, w: -x, t: top)
local function box(colour, x0, y0, z0, x1, y1, z1, sides)
  if sides:find("t") then slab(colour, 1.0, x0, z0, x1, z1, y1) end
  if sides:find("s") then wall("", colour, 0.86, x0, z1, x1, z1, y0, y1) end
  if sides:find("n") then wall("", colour, 0.7, x1, z0, x0, z0, y0, y1) end
  if sides:find("e") then wall("", colour, 0.78, x1, z1, x1, z0, y0, y1) end
  if sides:find("w") then wall("", colour, 0.74, x0, z0, x0, z1, y0, y1) end
end

local PACKS = { { 0.85, 0.2, 0.15 }, { 0.95, 0.75, 0.15 }, { 0.2, 0.5, 0.85 }, { 0.25, 0.65, 0.3 }, { 0.95, 0.95, 0.9 },
                { 0.9, 0.45, 0.1 }, { 0.55, 0.25, 0.6 }, { 0.3, 0.75, 0.75 } }
-- a row of goods on a shelf: from a to b along x (or z), `deep` from the edge
local function goods(along, a, b, y, edge, way, high, seed)
  local n = math.floor(seed)  -- (whole: the sums below need all their digits)
  local function roll(k) n = (n * 1103515245 + 12345) % 2147483648; return (n // 65536) % k end
  while a < b - 0.18 do
    local c, h, w, run = PACKS[roll(#PACKS) + 1], high * (0.62 + 0.09 * roll(5)), 0.15 + 0.03 * roll(5), 1 + roll(3)
    for _ = 1, run do
      if a + w > b then break end
      local i, o = edge - way * 0.05, edge - way * 0.3
      if along == "z" then box(c, math.min(i, o), y, a, math.max(i, o), y + h, a + w, way > 0 and "ets" or "wts")
      else box(c, a, y, math.min(i, o), a + w, y + h, math.max(i, o), way > 0 and "ste" or "nte") end
      a = a + w + 0.02
    end
    a = a + 0.05
  end
end

local function build()
  groups, order = {}, {}
  local white, cream, wood, metal = { 1, 1, 1 }, { 0.93, 0.89, 0.78 }, { 0.62, 0.42, 0.25 }, { 0.72, 0.74, 0.76 }
  -- floor: tiles of a metre, two colours
  for i = 0, 2 * X - 1 do
    for k = 0, 2 * Z - 1 do
      slab((i + k) % 2 == 0 and { 0.80, 0.77, 0.70 } or { 0.50, 0.22, 0.18 }, 1, -X + i, -Z + k, -X + i + 1, -Z + k + 1, 0)
    end
  end
  -- ceiling and its lamps
  slab({ 0.80, 0.80, 0.78 }, 1, -X, -Z, X, Z, H)
  for _, z in ipairs({ -3.2, 0, 3.2 }) do
    for _, x in ipairs({ -2, 2 }) do slab(white, 1, x - 0.9, z - 0.2, x + 0.9, z + 0.2, H - 0.02) end
  end
  -- the walls: planks to shoulder height, paint over them
  local planks, B = "gf_ggvict_offwhite_wood_4_f", 1.2
  local function side(light, x0, z0, x1, z1, long)
    wall(planks, { 0.62, 0.80, 0.68 }, light, x0, z0, x1, z1, 0.12, B, { 0, 0, long / 1.1, 1 })
    wall("", { 0.35, 0.25, 0.18 }, light, x0, z0, x1, z1, 0, 0.12)
    wall("", { 0.35, 0.45, 0.38 }, light, x0, z0, x1, z1, B, B + 0.06)
    wall("", cream, light, x0, z0, x1, z1, B + 0.06, H)
  end
  side(0.92, -X, -Z, X, -Z, 9)
  side(0.82, -X, Z, -X, -Z, 10)
  side(0.80, X, -Z, X, Z, 10)
  side(0.88, X, Z, -X, Z, 9)
  -- the street side: a door of two leaves and a window each side, daylight or street light in them
  local z = Z - 0.03
  local sky = (cfg.storeSky or {})[D.timeOfDay() + 1] or { 0.62, 0.78, 0.86 }
  local shine = { sky[1] * 0.75 + 0.25, sky[2] * 0.75 + 0.25, sky[3] * 0.75 + 0.25 }
  wall("", { 0.20, 0.28, 0.24 }, 1, 1.15, z, -1.15, z, 0, 2.45)
  for _, p in ipairs({ { 1.0, 0.06, 0.35, 2.25 }, { -0.06, -1.0, 0.35, 2.25 }, { 3.9, 1.6, 0.95, 2.35 }, { -1.6, -3.9, 0.95, 2.35 } }) do
    if p[1] ~= 1.0 and p[1] ~= -0.06 then
      wall("", { 0.20, 0.28, 0.24 }, 1, p[1] + 0.1, z, p[2] - 0.1, z, p[3] - 0.1, p[4] + 0.1)
    end
    wall("", sky, 1, p[1], z - 0.02, p[2], z - 0.02, p[3], p[4])
    wall("", shine, 1, p[1] - 0.15, z - 0.03, p[1] - 0.35, z - 0.03, p[3] + 0.1, p[4] - 0.1)
  end
  wall("", { 0.1, 0.55, 0.25 }, 1, 0.45, z - 0.02, -0.45, z - 0.02, 2.55, 2.85)  -- the way out
  box(metal, 0.10, 1.0, z - 0.12, 0.15, 1.35, z - 0.05, "newt")
  box(metal, -0.15, 1.0, z - 0.12, -0.10, 1.35, z - 0.05, "newt")
  slab({ 0.25, 0.27, 0.25 }, 1, -1.0, 3.5, 1.0, Z - 0.1, 0.012)  -- the mat
  -- the counter, the whole width, and the till
  wall("s_woodplank", white, 1.0, -X, COUNTER, X, COUNTER, 0.1, 1.0, { 0, 0, 7, 1 })
  wall("", { 0.15, 0.12, 0.1 }, 1, -X, COUNTER - 0.02, X, COUNTER - 0.02, 0, 0.1)
  box(wood, -X, 1.0, COUNTER - 0.65, X, 1.07, COUNTER + 0.06, "stn")
  box({ 0.28, 0.30, 0.33 }, 1.75, 1.07, COUNTER - 0.55, 2.25, 1.25, COUNTER - 0.1, "newts")
  box({ 0.20, 0.22, 0.25 }, 1.77, 1.25, COUNTER - 0.5, 2.23, 1.45, COUNTER - 0.35, "newts")
  wall("", { 0.45, 0.95, 0.55 }, 1, 1.87, COUNTER - 0.345, 2.13, COUNTER - 0.345, 1.30, 1.40)
  for k = 0, 5 do  -- sweets, scratch cards
    box(PACKS[k % #PACKS + 1], -1.9 + k * 0.26, 1.07, COUNTER - 0.3, -1.70 + k * 0.26, 1.19 + 0.03 * (k % 3), COUNTER - 0.08, "newts")
  end
  -- behind it: shelves, and the specials on a board
  for _, y in ipairs({ 1.35, 1.80 }) do
    box(wood, -4.2, y - 0.04, -Z, 1.9, y, -Z + 0.35, "ste")
    goods("x", -4.1, 1.85, y, -Z + 0.35, 1, 0.36, y * 100 // 1 + 7)
  end
  wall("p_sign_sandboard01_l", white, 1.0, 2.25, -Z + 0.03, 3.55, -Z + 0.03, 1.15, 2.75)
  -- along the left wall: shelves; on the right: lit coolers
  local x = -X + 0.5
  box(metal, -X, 0, -1.7, x - 0.34, 2.05, 3.7, "ens")
  for _, y in ipairs({ 0.18, 0.68, 1.18, 1.68 }) do
    box(metal, -X, y - 0.05, -1.7, x, y, 3.7, "etsn")
    goods("z", -1.6, 3.65, y, x, 1, 0.40, y * 100 // 1 + 3)
  end
  x = X - 0.6
  box({ 0.88, 0.9, 0.92 }, x, 0, -1.7, X, 2.2, 2.3, "wtsn")
  for k = 0, 1 do
    wall("ef_shop10_win_6_f_ni", white, 1.0, x - 0.01, -1.6 + 1.95 * k, x - 0.01, 0.25 + 1.95 * k, 0.25, 1.95, { 0.09, 0.47, 0.93, 0.05 })
  end
  for k, name in ipairs({ "p_newsred_f", "p_newsblue_f" }) do
    local a = 2.45 + 0.62 * (k - 1)
    box(k == 1 and { 0.6, 0.08, 0.06 } or { 0.14, 0.25, 0.45 }, x + 0.05, 0, a, X, 1.15, a + 0.55, "wtsn")
    wall(name, white, 1.0, x + 0.04, a, x + 0.04, a + 0.55, 0.4, 1.1)
  end
  -- the island
  local i = ISLAND
  local mid = (i[1] + i[2]) / 2
  box(metal, mid - 0.04, 0, i[3], mid + 0.04, i[5], i[4], "ewtns")
  for _, y in ipairs({ 0.18, 0.70 }) do
    box(metal, i[1], y - 0.05, i[3], i[2], y, i[4], "ewtns")
    goods("z", i[3] + 0.05, i[4] - 0.05, y, i[2], 1, 0.42, y * 100 // 1 + 11)
    goods("z", i[3] + 0.05, i[4] - 0.05, y, i[1], -1, 0.42, y * 100 // 1 + 29)
  end
end

local textures = {}
local function texture(name)
  if textures[name] == nil then
    local ok, t = pcall(gfxGetTexture, name, true)
    textures[name] = ok and t or false
    if not (ok and t) then log("store: no texture '%s': plain", name) end
  end
  return textures[name] or nil
end

local BATCH = 510 // 6  -- (faces; over 512 corners in one go crash the game)
local function blob(x, z)
  vglBegin(DRAWMODE_TRIANGLELIST, 0)
  for k = 0, 7 do
    local a, b = k * math.pi / 4, (k + 1) * math.pi / 4
    vglVertex(x, 0.02, z)
    vglVertex(x + 0.34 * math.cos(a), 0.02, z + 0.34 * math.sin(a))
    vglVertex(x + 0.34 * math.cos(b), 0.02, z + 0.34 * math.sin(b))
  end
  vglEnd()
end

local function faces(groups, order)
  for _, name in ipairs(order) do
    local g = groups[name]
    local t = g.t and texture(name)
    if t then vglBindTexture(t) else vglUnbindTexture() end
    local p, uv, n = g.p, t and g.t or nil, #g.c
    for first = 1, n, BATCH do
      vglBegin(DRAWMODE_TRIANGLELIST, 0)
      for f = first, math.min(n, first + BATCH - 1) do
        rglSetColor(g.c[f])
        local at = (f - 1) * 6
        for k = at + 1, at + 6 do
          if uv then vglTexCoord2f(uv[k]) end
          vglVertex(p[k * 3 - 2], p[k * 3 - 1], p[k * 3])
        end
      end
      vglEnd()
    end
  end
end

-- the bag on the counter, the notes in it so many steps high
local BAG = 1.38  -- (its x)
local bags = {}
local function bag(step)
  if not bags[step] then
    local g, o = groups, order
    groups, order = {}, {}
    local z, c = COUNTER - 0.28, { 0.62, 0.50, 0.32 }
    box(c, BAG - 0.2, 1.07, z - 0.13, BAG + 0.2, 1.33, z + 0.13, "newt")
    box({ 0.35, 0.27, 0.17 }, BAG - 0.2, 1.33, z - 0.13, BAG + 0.2, 1.36, z + 0.13, "newt")
    for k = 1, step do
      local x, y = BAG - 0.13 + 0.13 * ((k - 1) % 3), 1.36 + 0.045 * ((k - 1) // 3)
      box({ 0.35, 0.62 + 0.06 * (k % 2), 0.35 }, x - 0.055, y, z - 0.09, x + 0.055, y + 0.04, z + 0.09, "newt")
    end
    bags[step] = { groups, order }
    groups, order = g, o
  end
  return bags[step]
end

local function draw()
  if not S or not S.isIn then return end
  local o = S.floor
  if not mtx then mtx = Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0) end
  mtx.m30, mtx.m31, mtx.m32 = o.x, o.y, o.z
  rglWorldMatrix(mtx)
  local cull, depth = rglEnableDisable(RGL_CULL_FACE, false), rglEnableDisable(RGL_DEPTH_TEST, true)
  faces(groups, order)
  local r = S.rob
  if r and r.phase == "fill" then local b = bag(math.floor(9 * r.bag / r.all)); faces(b[1], b[2]) end
  vglUnbindTexture()
  -- a shadow under you and the clerk (the game draws none for them)
  local blend = rglEnableDisable(RGL_BLEND, true)
  S.dark = S.dark or Vector4(0, 0, 0, 0.35)
  rglSetColor(S.dark)
  local here = D.playerPos()
  if here then blob(here.x - o.x, here.z - o.z) end
  local c = S.clerkAt
  if c and c.y > o.y - 0.1 then blob(c.x - o.x, c.z - o.z) end
  rglEnableDisable(RGL_BLEND, blend)
  rglWorldIdentity()
  rglEnableDisable(RGL_CULL_FACE, cull)
  rglEnableDisable(RGL_DEPTH_TEST, depth)
  S.drawn = S.drawn + 1
end

-- from the mod's onStateBegin, before screen.lua's
function M.attach()
  if Game == nil or not S or not S.door then return end
  if node == nil then
    node = luaNode("modtownStore")  -- (kept for good, as gun.lua's)
    node.AutoDeclareCullable = true
    node.Cull = function()
      local t0 = M.timing and os.clock()
      local ok, err = pcall(draw)
      if t0 and S and S.isIn then M.timing(os.clock() - t0) end
      if not ok and not M.lastError then M.lastError = tostring(err); log("store draw error: %s", M.lastError) end
    end
  end
  Game:AddChild(node)
end

-------------------------------------------------------------------------------
-- kept inside
-------------------------------------------------------------------------------
-- the feet after a step: on the floor, out of walls and shelves (you slide
-- along them, as all of them are square to the room)
function M.clamp(p)
  local o = S.floor
  local x, z = p.x - o.x, p.z - o.z
  if x ~= x or z ~= z then x, z = S.feet[1], S.feet[2] end
  x, z = clamp(x, FEET[1], FEET[2]), clamp(z, FEET[3], FEET[4])
  local i, r = ISLAND, 0.42
  local w, e, n, s = x - (i[1] - r), i[2] + r - x, z - (i[3] - r), i[4] + r - z
  if w > 0 and e > 0 and n > 0 and s > 0 then  -- (out by the nearest side)
    local least = math.min(w, e, n, s)
    if least == w then x = i[1] - r elseif least == e then x = i[2] + r elseif least == n then z = i[3] - r else z = i[4] + r end
  end
  S.feet[1], S.feet[2] = x, z
  return v(o.x + x, o.y, o.z + z)
end

-- the share of a -> b before box lo..hi is entered (1: it isn't)
local function enters(a, d, lo, hi)
  local t0, t1 = 0, 1
  for k = 1, 3 do
    if math.abs(d[k]) < 1e-6 then
      if a[k] < lo[k] or a[k] > hi[k] then return 1 end
    else
      local p, q = (lo[k] - a[k]) / d[k], (hi[k] - a[k]) / d[k]
      if p > q then p, q = q, p end
      t0, t1 = math.max(t0, p), math.min(t1, q)
      if t0 > t1 then return 1 end
    end
  end
  return t0
end
local LOW, HIGH = { ISLAND[1] - 0.25, -1, ISLAND[3] - 0.25 }, { ISLAND[2] + 0.25, ISLAND[5] + 0.2, ISLAND[4] + 0.25 }

-- footwall.lua's clear: the share of a -> b a camera could go
function M.clear(a, b)
  local o = S.floor
  local p, d = { a.x - o.x, a.y - o.y, a.z - o.z }, { b.x - a.x, b.y - a.y, b.z - a.z }
  local t = 1
  for k = 1, 3 do
    local lo, hi = EYES[k * 2 - 1], EYES[k * 2]
    if d[k] > 1e-6 then t = math.min(t, (hi - p[k]) / d[k]) elseif d[k] < -1e-6 then t = math.min(t, (lo - p[k]) / d[k]) end
  end
  t = math.min(math.max(0, t), enters(p, d, LOW, HIGH))
  return t
end
-- footwall.lua's reach: how far from `look` along `back` the camera may be
function M.reach(look, back, far)
  local d = math.max(0.25, M.clear(look, look + back * far) * far)
  return d, d, false
end

-------------------------------------------------------------------------------
-- the clerk
-------------------------------------------------------------------------------
local function facing(at, to)
  local x, z = at.x - to.x, at.z - to.z  -- (a body looks down its -Z)
  local l = math.sqrt(x * x + z * z)
  if l < 1e-3 then x, z, l = 0, -1, 1 end
  x, z = x / l, z / l
  return Matrix34(z, 0, -x, 0, 1, 0, x, 0, z, at.x, at.y, at.z)
end
local function clerkIn()
  local list = D.people()
  local name = list[1]
  for _, n in ipairs(list) do if n ~= D.pedName() then name = n; break end end
  local c = clerks[name]
  if not c then
    c = pedScriptedPed()
    c:Init(name)
    clerks[name] = c
  end
  c.SnapToGround = false
  local n = c.VariantCount or 1
  if n > 1 then c.Variant = (cfg.storeClerk or 3) % n end
  S.clerk = c
  S.clerkAt = v(S.floor.x + CLERK[1], S.floor.y, S.floor.z + CLERK[2])
  c:SetPosition(S.clerkAt)
  c:Stop()
  c:Update()
end
-- an arm held out to world point `at` (nil: down), as the hook that draws the gun can
local function arm(at)
  local c, p = S.clerk, S.clerkAt
  pcall(function()
    c.Gun = false
    if at then c:Aim(v(at.x - p.x, at.y - (p.y + (cfg.aimArmHeight or 1.35)), at.z - p.z), 1, 0) else c:Aim(v(0, 0, 1), 0, 0) end
  end)
end
local function clerkOut()
  local c = S.clerk
  if c then arm(nil) end
  S.clerk = nil
  if c then c:SetPosition(D.hidden); c:Update() end
end

-------------------------------------------------------------------------------
-- what there is to buy
-------------------------------------------------------------------------------
local function say(text, secs) hudline.drop(ID); D.hud(text, secs or 2.5, "event", ID, true); S.quiet = (secs or 2.5) + 0.2 end
local function money(n) return string.format("$%d", math.floor(n + 0.5)) end

-- (each: why not, or nil; then what it does and what to say)
local GOODS = {
  heal = {
    no = function() if D.health() >= cfg.maxHealth - 0.5 then return "You feel fine already" end end,
    buy = function(g) D.heal(g.heal); return g.said or "Much better" end,
  },
  vest = {
    no = function() if not upgrades.offer("vest") then return "You're wearing one" end end,
    price = function() local _, p = upgrades.offer("vest"); return p or cfg.vestPrice end,
    there = function() for _, id in ipairs(upgrades.list()) do if id == "vest" then return true end end return false end,
    buy = function() return upgrades.buy("vest") end,
  },
  card = {
    buy = function()
      local r, sum = math.random(), 0
      for _, w in ipairs(cfg.storeCard or {}) do
        sum = sum + w[1]
        if r < sum then
          persist.earn("scratch card", w[2])
          S.won = S.won + w[2]
          return "You won " .. money(w[2]) .. "!"
        end
      end
      return "Nothing. Better luck next time"
    end,
  },
}
local function kindOf(g) return GOODS[g.kind] end
local function list()
  local t = {}
  for _, g in ipairs(cfg.storeGoods or {}) do
    local k = kindOf(g)
    if k and (not k.there or k.there()) then t[#t + 1] = g end
  end
  return t
end
local function price(g) local k = kindOf(g); return k.price and k.price() or g.price end

local function shop(dt, buy, nextOne)
  local all = list()
  if #all == 0 then return end
  local z = D.playerPos().z - S.floor.z
  if z > COUNTER + (cfg.storeReach or 1.9) then
    if S.shown then S.shown = nil; hudline.drop(ID) end
    if (buy or nextOne) and S.quiet <= 0 then say("Over at the counter", 1.5) end
    return
  end
  if S.at > #all then S.at = 1 end
  if nextOne then S.at = S.at % #all + 1; S.shown, S.quiet = nil, 0 end
  local g = all[S.at]
  if buy and S.shown and S.shownFor > 0.3 then
    local cost, no = price(g), kindOf(g).no and kindOf(g).no()
    if no then say(no, 2.0); S.refused = S.refused + 1
    elseif persist.cash() + 1e-6 < cost then
      say("Not enough: " .. money(math.ceil(cost - persist.cash())) .. " short", 2.0); S.refused = S.refused + 1
    else
      persist.spend("store: " .. g.label, cost)
      local text = kindOf(g).buy(g)
      S.bought[#S.bought + 1] = g.label
      log("store: bought '%s' for %s: %s", g.label, money(cost), tostring(text))
      say(text, 2.5)
    end
    S.shown = nil
    return
  end
  -- what's on offer stays up while you stand there
  S.shownFor = S.shownFor + dt
  if S.quiet <= 0 and (not S.shown or S.shownFor > 3.5) then
    D.hud(string.format("U: %s %s   N: next", g.label, money(price(g))), 4.0, "hint", ID, true)
    if not S.shown then S.shownFor = 0 else S.shownFor = 1 end
    S.shown = g.label
  end
end

-------------------------------------------------------------------------------
-- robbing it
-------------------------------------------------------------------------------
-- S.rob = { phase = "up" (hands up), "till" (to the till), "fill", "done" (bag taken: under the
--   counter), t, all = $ in the till, bag = $ in the bag, alarm = s left, off = s the gun is off them, hurry }
-- S.loot = { n, t }: outside with it, the cops not lost yet
local TILL = { 2.0, -3.45 }

local function start(why)
  local a, b = table.unpack(cfg.storeRobCash or { 500, 900 })
  S.rob = { phase = "up", t = 0, all = math.random(a // 10, b // 10) * 10, bag = 0, alarm = cfg.storeRobAlarm or 20, off = 0, hurry = 0, shown = -1 }
  S.robs = (S.robs or 0) + 1
  S.clerk:PlayAnimation("STAND_ANTIC", false)
  S.shown = nil
  say("\"Don't shoot! Take it!\"", 1.6)
  log("store: a robbery (%s), $%d in the till", why, S.rob.all)
end

local function robbery(dt, take)
  local g, r = D.gun(), S.rob
  local out = g.out and g.foot ~= nil
  local on = out and g.target ~= nil and g.target.kind == "clerk"
  if not r then
    if not out then S.aimed, S.told = 0, nil; return false end
    S.aimed = on and (S.aimed or 0) + dt or 0
    if S.aimed > (cfg.storeRobAim or 1.0) then start("aimed at") 
    elseif not S.told or on and S.told ~= "on" then
      S.told = on and "on" or "off"
      say(on and "Keep it there: a robbery" or "On the clerk: a robbery", 2.5)
    end
    return true
  end
  g.idle = 0  -- (it isn't put away meanwhile)
  r.t = r.t + dt
  r.off = on and 0 or r.off + dt
  r.hurry = math.max(0, r.hurry - dt)
  local before = r.alarm
  r.alarm = r.alarm - dt
  if before > 0 and r.alarm <= 0 then say("Alarm! The cops know", 2.5); log("store: the alarm has run out") end
  if r.phase == "up" and r.t > 1.3 then r.phase, r.t = "till", 0
  elseif take and r.phase ~= "done" and r.bag < 10 then say("Nothing in the bag yet", 1.2)
  elseif r.phase == "fill" then
    if r.off < (cfg.storeRobGrace or 0.8) and r.bag < r.all then
      r.bag = math.min(r.all, r.bag + dt * r.all / (cfg.storeRobFill or 10) * (r.hurry > 0 and (cfg.storeRobHurry or 2) or 1))
    end
    local near = D.playerPos().z - S.floor.z < COUNTER + (cfg.storeReach or 1.9)
    if take and r.bag >= 10 then
      if near then
        S.loot = { n = math.floor(r.bag / 10) * 10, t = 0 }
        r.phase, r.t = "done", 0
        log("store: took the bag, $%d of $%d, %.1f s of the alarm left", S.loot.n, r.all, r.alarm)
        say("Got " .. money(S.loot.n) .. ". Get out!", 3.0)
        return true
      end
      say("Over at the counter", 1.5)
    end
    -- (the line: what's in it, said again every $50)
    local waits = r.off >= (cfg.storeRobGrace or 0.8) and r.bag < r.all
    local step = waits and -2 or r.bag >= r.all and -3 or math.floor(r.bag / 50)
    if S.quiet <= 0 and (step ~= r.shown or r.t > 2.5) then
      r.shown, r.t = step, 0
      D.hud(waits and "Gun on the clerk! Bag " .. money(r.bag // 10 * 10) .. "   U: take it"
            or string.format("%s %s   U: take it", r.bag >= r.all and "All of it:" or "Bag", money(r.bag // 10 * 10)), 3.0, "hint", ID, true)
    end
  end
  return true
end

-- the clerk through it, every frame
local function clerkRobbed(dt)
  local r, p, o = S.rob, S.clerkAt, S.floor
  local you, c = D.playerPos(), S.clerk
  if r.phase == "till" then
    local to = o.x + TILL[1] - p.x
    local step = (cfg.storeRobWalk or 1.5) * dt
    if not r.walks then r.walks = true; c:PlayAnimation("WALK", true) end
    if math.abs(to) <= step then
      S.clerkAt = v(o.x + TILL[1], o.y, o.z + TILL[2])
      r.phase, r.t, r.walks = "fill", 99, nil
      c:Stop()
    else
      S.clerkAt = v(p.x + (to > 0 and step or -step), o.y, p.z + (o.z + TILL[2] - p.z) * math.min(1, step / math.abs(to)))
      c:SetMatrix(facing(S.clerkAt, v(p.x + to, p.y, p.z)))
      return
    end
  elseif r.phase == "fill" then
    local busy = r.off < (cfg.storeRobGrace or 0.8) and r.bag < r.all
    if busy then
      if r.up then r.up = nil; c:Stop() end
      -- (from the till to the bag and back)
      r.hand = (r.hand or 0) + dt * (r.hurry > 0 and 9 or 5)
      local k = 0.5 + 0.5 * math.sin(r.hand)
      arm(v(o.x + 2.0 + (BAG - 2.0) * k, o.y + 1.2 + 0.15 * math.abs(math.cos(r.hand)), o.z + COUNTER - 0.3))
      c:SetMatrix(facing(S.clerkAt, v(o.x + 1.7, o.y, o.z + COUNTER)))
      return
    end
    if not r.up or S.t - r.up > 4 then
      if not r.up then arm(nil) end
      r.up = S.t; c:PlayAnimation("STAND_ANTIC", false)
    end
  elseif r.phase == "done" then
    if not r.down then r.down = 0; arm(nil); c:Stop() end
    r.down = math.min(1, r.down + dt * 3)
    S.clerkAt = v(p.x, o.y - 1.0 * r.down, p.z)
  end
  c:SetMatrix(facing(S.clerkAt, you))
end

-- outside with the bag
local function loot(dt, gone)
  local l = S.loot
  if not l or S.isIn and not gone then return end
  if gone then
    log("store: the bag is lost ($%d)", l.n)
    S.loot, S.lost = nil, (S.lost or 0) + l.n
    S.tellLost = true  -- (after the bail's line)
    return
  end
  l.t = l.t + dt
  if l.t > 2 and D.wanted() == 0 then
    S.loot = nil
    persist.earn("robbery", l.n)
    S.got = (S.got or 0) + l.n
    D.hud("Got away with " .. money(l.n), 4.0, "event", "loot")
  end
end

-- gun.lua's and footgun.lua's room: where the clerk can be aimed at (nil: not to be seen)
function M.gunTarget()
  if not S or not S.clerk or not S.clerkAt or S.rob and S.rob.phase == "done" then return nil end
  return S.clerkAt
end
-- a shot from `from` towards `to`: over the clerk's head, if it was at them. Returns where it goes in.
function M.shot(from, to, atClerk)
  if atClerk then to = v(to.x + 0.25, to.y + 0.75, to.z) end
  local d = to - from
  local l = math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z)
  if l > 0.01 then local _, at = M.line(from, from + d * (30 / l)); to = from + d * ((at or 30) / l) end
  if not S.rob then start("a shot")
  elseif S.rob.phase ~= "done" then
    S.rob.hurry = cfg.storeRobHurryFor or 2.5
    S.rob.alarm = S.rob.alarm > 0 and math.max(0.01, S.rob.alarm - (cfg.storeRobShot or 3)) or S.rob.alarm
  end
  return to
end
-- copsight's lineClear for in here: is a -> b free of the room's walls? (false, m to the wall)
function M.line(a, b)
  local o = S.floor
  local p, d = { a.x - o.x, a.y - o.y, a.z - o.z }, { b.x - a.x, b.y - a.y, b.z - a.z }
  local lo, hi, t = { -X, 0, -Z }, { X, H, Z }, 1
  for k = 1, 3 do
    if d[k] > 1e-6 then t = math.min(t, (hi[k] - p[k]) / d[k]) elseif d[k] < -1e-6 then t = math.min(t, (lo[k] - p[k]) / d[k]) end
  end
  if t >= 1 then return true end
  return false, math.max(0, t) * math.sqrt(d[1] ^ 2 + d[2] ^ 2 + d[3] ^ 2)
end
-- may the gun be out in here?
-- (without stars it would be free money)
function M.armed() return cfg.storeRob ~= false and cfg.wantedStars ~= false and S ~= nil and S.isIn and not S.fade end
-- $ in the bag you're getting away with (nil: none), for line 2
function M.loot() return S and S.loot and not S.isIn and S.loot.n or nil end

-------------------------------------------------------------------------------
-- in and out
-------------------------------------------------------------------------------
-- where the door is: storeSpots gives a point on the pavement before it
local function findDoor(c)
  local p = v(c[1], c[2], c[3])
  local spot = D.kerbSpot(p)
  if not spot then return nil, "no kerb" end
  local u = spot.walk - spot.kerb
  local l = math.sqrt(u.x * u.x + u.z * u.z)
  u = v(u.x / l, 0, u.z / l)
  local f = spot.fwd
  local along = (p.x - spot.walk.x) * f.x + (p.z - spot.walk.z) * f.z
  local base = v(spot.walk.x + f.x * along, p.y, spot.walk.z + f.z * along)
  local g = PHYS:Collide(base + v(0, 3, 0), base - v(0, 4, 0))
  if not g then return nil, "no ground" end
  base = v(base.x, g.Point.y, base.z)
  local hit = PHYS:Collide(base + v(0, 1.3, 0), base + v(u.x * 12, 1.3, u.z * 12))
  if not hit then return nil, "no wall" end
  local wallAt = hit.NormalizedDistance * 12
  local q = base + u * (wallAt - (cfg.storeStep or 1.0))
  g = PHYS:Collide(q + v(0, 2, 0), q - v(0, 3, 0))
  if not g then return nil, "no ground at the door" end
  return v(q.x, g.Point.y, q.z), u, wallAt
end

-- the floor: under the street in front, all of it in one ordinary room of
-- the city (not water, not a tunnel: flags 2, 4, 0x40)
local function findFloor(door, u)
  for _, out in ipairs({ 6, 9, 12, 3, 15, 0 }) do
    local c = v(door.x - u.x * out, door.y - (cfg.storeDepth or 30), door.z - u.z * out)
    local id, good = Level:FindRoomId(v(c.x, door.y + 0.5, c.z), -1), true
    if id and id > 0 and Level:GetRoomInfo(id).Flags & 0x46 == 0 then
      for _, k in ipairs({ { 0, 0 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
        local q = v(c.x + k[1] * X, c.y + 1, c.z + k[2] * Z)
        if Level:FindRoomId(q, id) ~= id or Level:FindRoomId(q, -1) ~= id then good = false end
      end
      if good then return c, id, out end
    end
  end
end

local function goIn()
  S.isIn = true  -- (first: what follows asks)
  S.feet = { INSIDE[1], INSIDE[2] }
  S.at, S.shown, S.shownFor, S.quiet, S.visits = 1, nil, 0, 1.0, S.visits + 1
  S.rob, S.aimed, S.told = nil, 0, nil
  D.enter(v(S.floor.x + INSIDE[1], S.floor.y, S.floor.z + INSIDE[2]), math.pi)
  clerkIn()
  log("store: in (visit %d)", S.visits)
end
local function goOut(why)
  S.isIn = false
  hudline.drop(ID)
  clerkOut()
  D.leave(S.door, math.atan(-S.way.x, -S.way.z))
  log("store: out (%s)", why)
  local r = S.rob
  S.rob = nil
  if r then
    S.closed = cfg.storeRobClosed or 300
    if why == "door" then 
      D.headStart(cfg.storeRobHeadStart or 3)  -- (you stand at the door, the picture still black)
      D.crime(not S.loot and "holdup" or r.alarm <= 0 and "robbery_late" or "robbery", S.door)
    end
  end
end

function M.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  S = { t = 0, visits = 0, isIn = false, drawn = 0, bought = {}, refused = 0, won = 0, at = 1, quiet = 0, shownFor = 0, feet = { 0, 0 } }
  M.lastError = nil
  local c = cfg.store ~= false and (cfg.storeSpots or {})[D.city()] or nil
  if not c then return end
  if not D.camera() then log("store: none (it needs footMouse's camera)"); return end
  local door, u, wallAt = findDoor(c)
  if not door then log("store: none here (%s)", tostring(u)); return end
  local floor, room, out = findFloor(door, u)
  if not floor then log("store: none here (no room of the city holds it)"); return end
  S.door, S.way, S.floor, S.name = door, u, floor, c[4]
  build()
  places.add({ id = ID, kind = "bag", pos = door, colour = cfg.storeColour or "blue", radius = cfg.storeRadius or 2.0,
               map = cfg.storeMapIconIndex or 4 })
  local n = 0
  for _, name in ipairs(order) do n = n + #groups[name].c end
  log("store: %s, door %.1f, %.2f, %.1f (wall %.1f m from the walk), floor %.1f, %.1f, %.1f in room %d (%d m out), %d faces",
      tostring(c[4]), door.x, door.y, door.z, wallAt, floor.x, floor.y, floor.z, room, out, n)
end

-- Every frame, before anything reads E. True: E was for the store.
function M.update(dt, e)
  if not S or not S.door then return false end
  S.t, S.quiet = S.t + dt, S.quiet - dt
  if S.closed and not S.isIn then S.closed = S.closed > dt and S.closed - dt or nil end
  local keyBuy, keyNext = persist.pressed(cfg.storeKey, ID), persist.pressed(cfg.storeNextKey, ID)
  if D.respawning() then  -- (not from in here, but nothing may leave you under the street)
    if S.isIn then goOut("respawn") end
    if S.loot then loot(dt, true) end
    S.fade = nil
    return false
  end
  loot(dt)
  if S.tellLost then S.tellLost = nil; D.hud("The bag is gone", 3.0, "event", "loot") end
  local f = S.fade
  if f then
    f.t = f.t + dt
    local down, hold, up = cfg.storeFadeOut or 0.35, 0.15, cfg.storeFadeIn or 0.5
    if f.t < down then screen.black(f.t / down)
    elseif not f.done then
      screen.black(1)
      -- (knocked down, seen shooting or a mission taken while it went dark: the black goes by itself)
      local no = f.way == "in" and D.refuse()
      if no or f.way == "in" and not D.free() then
        S.fade = nil
        if no then say(no) end
      else
        f.done, f.t = true, down
        if f.way == "in" then goIn() else goOut("door") end
      end
    elseif f.t < down + hold then screen.black(1)
    elseif f.t < down + hold + up then screen.black(1 - (f.t - down - hold) / up)
    else screen.black(0); S.fade = nil end
    return true
  end
  if S.isIn then
    local p = D.playerPos()
    local x, z = p.x - S.floor.x, p.z - S.floor.z
    local atDoor = math.abs(x) < 1.3 and z > 3.3
    if atDoor and (e or z > FEET[4] - 0.05 and math.abs(x) < 0.95) then
      S.fade = { way = "out", t = 0 }
      hudline.drop(ID)
    elseif not robbery(dt, keyBuy) then shop(dt, keyBuy, keyNext) end
    return true
  end
  local here = D.playerPos()
  local near = D.onFoot() and here ~= nil and math.abs(here.y - S.door.y) < 2.5 and flat(here, S.door) < (cfg.storeRadius or 2.0)
  if not near then
    if S.near then S.near = false; hudline.drop(ID) end
    return false
  end
  if not D.free() then return false end
  local no = D.refuse() or S.closed and "Closed: they know your face" or nil
  if e then
    if no then
      if D.carNear(here) then return false end
      say(no)
      return true
    end
    hudline.drop(ID)
    S.fade = { way = "in", t = 0 }
    return true
  end
  if not S.near and not no then D.hud("E: go in", 3.0, "hint", ID) end
  S.near = true
  return false
end

-- are you in there (from the black on the way in to the black on the way out)?
function M.inside() return S ~= nil and S.isIn end
-- may you walk?
function M.control() return S ~= nil and S.isIn and not (S.fade and S.fade.way == "out") end
-- where you are as far as the street is concerned (nil: outside)
function M.street() return S and S.isIn and S.door or nil end
-- for the offers that keep clear of it
function M.pos() return S and S.door or nil end
function M.near() return S ~= nil and S.door ~= nil and (S.isIn or S.near or false) end

-- every frame inside, with the walk
function M.step(dt)
  local c = S.clerk
  if not c then return end
  if S.rob then clerkRobbed(dt) else c:SetMatrix(facing(S.clerkAt, D.playerPos())) end
  c:Update()
end

-- the level ends, or starts again: no fade left, the clerk away
function M.drop(why)
  if not S then return end
  local was = S.isIn
  if was then  -- (started again from in there: no bag without its stars)
    if S.rob then S.closed = cfg.storeRobClosed or 300 end
    S.rob, S.loot = nil, nil
  end
  if S.fade or was then pcall(screen.black, 0) end
  S.fade, S.isIn, S.near = nil, false, false
  if S.clerk then pcall(clerkOut) end
  if was then log("store: out (%s)", why) end
  return was
end

-- tests
function M.state() return S end
function M.list() return list() end
M.ROOM = { feet = FEET, island = ISLAND, counter = COUNTER }

return M
