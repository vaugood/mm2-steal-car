-- Modtown Madness 2: places you can see (gta-home branch): a floating,
-- slowly spinning shape over a kerb with a ring on the ground, and a
-- triangle on the HUD map. One shape and one colour for each kind.
--
--   places.add{ id = "garage:docks", kind = "garage", pos = Vector3 (on the
--     ground), colour = "yellow", radius = 8, visible = function() ... end,
--     map = 5, size = 1 }
--       kind: "garage" (a spanner), "home" (a house), "skittle", "bomb",
--       anything else a diamond; colour: a name below, or { r, g, b }; visible (optional)
--       is asked four times a second: false hides it, on the map too, and
--       nobody is inside it; map: the map's icon colour (nil: not on it).
--       The same id again replaces the old one. All are gone at the next
--       level's start: add them from there.
--   places.remove(id)
--   places.inside(id): are you (or your car's middle) within its radius?
--
-- Drawn as pickups.lua's things are (vgl calls from a luaNode's Cull, a
-- world matrix per object, no garbage per frame), depth-tested.
-- cfg.places false: nothing is drawn, the places still work.

local P = {}

local cfg, log, D = nil, function() end, {}
local S = nil
local node, mtx, mapMtx = nil, nil, nil

local COLOURS = {
  white = { 1, 1, 1 }, red = { 0.95, 0.12, 0.1 }, green = { 0.15, 0.8, 0.25 }, yellow = { 1.0, 0.82, 0.1 },
  blue = { 0.2, 0.45, 1.0 }, orange = { 1.0, 0.45, 0.05 }, black = { 0.12, 0.12, 0.12 }, purple = { 0.66, 0.25, 0.95 },
  dark = { 0.18, 0.16, 0.2 }, glass = { 0.55, 0.85, 1.0 }, brick = { 0.75, 0.35, 0.25 },
}
local SHADES = 10

-- a colour as SHADES + 1 steps from dark to light
local tonesOf = {}
local function tones(c)
  if type(c) == "string" then c = COLOURS[c] end
  c = c or COLOURS.white
  local t = tonesOf[c]
  if not t then
    t = {}
    for k = 0, SHADES do
      local s = 0.5 + 0.5 * k / SHADES
      t[k] = Vector4(c[1] * s, c[2] * s, c[3] * s, 1)
    end
    tonesOf[c] = t
  end
  return t
end

-------------------------------------------------------------------------------
-- shapes: flat convex outlines (x, y, x, y ... anticlockwise) with a half
-- thickness. colour "main" is the place's own.
-------------------------------------------------------------------------------
local function octagon(y, r)
  local p = {}
  for k = 0, 7 do
    local a = (k + 0.5) * math.pi / 4
    p[#p + 1] = r * math.cos(a)
    p[#p + 1] = y + r * math.sin(a)
  end
  return p
end
local SHAPES = {
  garage = {
    { "main", 0.11, { -0.15, -0.6, 0.15, -0.6, 0.15, 0.5, -0.15, 0.5 } },
    { "main", 0.14, { -0.15, 0.4, 0.15, 0.4, 0.5, 0.68, 0.5, 0.86, -0.5, 0.86, -0.5, 0.68 } },  -- the head...
    { "main", 0.14, { -0.5, 0.84, -0.2, 0.84, -0.2, 1.05, -0.34, 1.28 } },                    -- ...and its jaws
    { "main", 0.14, { 0.2, 0.84, 0.5, 0.84, 0.34, 1.28, 0.2, 1.05 } },
    { "main", 0.14, octagon(-0.8, 0.38) }, { "dark", 0.15, octagon(-0.8, 0.18) },             -- the ring end
  },
  home = {
    { "white", 0.6, { -0.75, -0.8, 0.75, -0.8, 0.75, 0.15, -0.75, 0.15 } },
    { "main", 0.75, { -1.05, 0.1, 1.05, 0.1, 0, 1.0 } },                                      -- the roof
    { "brick", 0.14, { 0.42, 0.4, 0.7, 0.4, 0.7, 1.05, 0.42, 1.05 } },
    { "main", 0.63, { -0.2, -0.8, 0.2, -0.8, 0.2, -0.12, -0.2, -0.12 } },                     -- the door, front and back
    { "glass", 0.63, { 0.36, -0.42, 0.62, -0.42, 0.62, -0.12, 0.36, -0.12 } },
    { "glass", 0.63, { -0.62, -0.42, -0.36, -0.42, -0.36, -0.12, -0.62, -0.12 } },
  },
  skittle = {
    { "white", 0.3, { -0.24, -0.9, 0.24, -0.9, 0.4, -0.4, 0.4, 0.0, 0.16, 0.45, -0.16, 0.45, -0.4, 0.0, -0.4, -0.4 } },
    { "main", 0.2, { -0.2, 0.36, 0.2, 0.36, 0.16, 0.6, -0.16, 0.6 } },                        -- the band
    { "white", 0.24, octagon(0.8, 0.27) },
  },
  bomb = {
    { "dark", 0.5, octagon(-0.2, 0.75) },
    { "main", 0.54, octagon(-0.2, 0.4) },
    { "white", 0.12, { -0.12, 0.45, 0.12, 0.45, 0.34, 0.95, 0.12, 0.95 } },                   -- the fuse, lit
    { "orange", 0.16, octagon(1.05, 0.2) },
  },
  bag = {
    { "main", 0.34, { -0.6, -0.9, 0.6, -0.9, 0.7, 0.35, -0.7, 0.35 } },
    { "white", 0.37, { -0.34, -0.5, 0.34, -0.5, 0.34, -0.08, -0.34, -0.08 } },                -- the label
    { "white", 0.08, { -0.42, 0.3, -0.3, 0.3, -0.18, 0.78, -0.3, 0.86 } },                    -- its handles
    { "white", 0.08, { 0.3, 0.3, 0.42, 0.3, 0.3, 0.86, 0.18, 0.78 } },
    { "white", 0.08, { -0.3, 0.74, 0.3, 0.74, 0.3, 0.86, -0.3, 0.86 } },
  },
  diamond = {
    { "main", 0.16, { 0, -0.8, 0.55, 0, 0, 0.8, -0.55, 0 } },
  },
}

-- the outlines as faces: a normal, how far out it lies, its triangles
local built = {}
local function shapeFaces(kind)
  if built[kind] then return built[kind] end
  local faces = {}
  local function face(colour, nx, ny, nz, pts)  -- pts: a convex outline { x, y, z, ... }
    local tris = {}
    for k = 4, #pts - 5, 3 do
      for _, i in ipairs({ 1, k, k + 3 }) do
        tris[#tris + 1], tris[#tris + 2], tris[#tris + 3] = pts[i], pts[i + 1], pts[i + 2]
      end
    end
    faces[#faces + 1] = { colour = colour, x = nx, y = ny, z = nz, out = nx * pts[1] + ny * pts[2] + nz * pts[3], tris = tris }
  end
  for _, b in ipairs(SHAPES[kind]) do
    local colour, h, o = b[1], b[2], b[3]
    local front, rear = {}, {}
    for i = 1, #o, 2 do
      front[#front + 1], front[#front + 2], front[#front + 3] = o[i], o[i + 1], h
      rear[#rear + 1], rear[#rear + 2], rear[#rear + 3] = o[i], o[i + 1], -h
      local j = i + 2 <= #o and i + 2 or 1
      local ex, ey = o[j] - o[i], o[j + 1] - o[i + 1]
      local l = math.sqrt(ex * ex + ey * ey)
      face(colour, ey / l, -ex / l, 0, { o[i], o[i + 1], h, o[j], o[j + 1], h, o[j], o[j + 1], -h, o[i], o[i + 1], -h })
    end
    face(colour, 0, 0, 1, front)
    face(colour, 0, 0, -1, rear)
  end
  built[kind] = faces
  return faces
end

-------------------------------------------------------------------------------
-- the ring: a band round the spot, each point on the ground there (kerbs,
-- slopes), as triangles relative to the place
-------------------------------------------------------------------------------
local PARTS = 28
local function ring(p)
  local r = cfg.placesRing or 3.0
  local w = cfg.placesRingWidth or 0.35
  local lift = cfg.placesRingLift or 0.07
  local pts = {}
  for k = 0, PARTS - 1 do
    local a = k * 2 * math.pi / PARTS
    for _, q in ipairs({ r - w, r }) do
      local x, z = q * math.cos(a), q * math.sin(a)
      local hit = PHYS:Collide(Vector3(p.x + x, p.y + 1.5, p.z + z), Vector3(p.x + x, p.y - 2.0, p.z + z))
      pts[#pts + 1] = { x, (hit and hit.Point.y - p.y or 0) + lift, z }
    end
  end
  local tris = {}
  local function add(q) tris[#tris + 1], tris[#tris + 2], tris[#tris + 3] = q[1], q[2], q[3] end
  for k = 0, PARTS - 1 do
    local a, b = pts[2 * k + 1], pts[2 * k + 2]
    local n = (k + 1) % PARTS
    local c, d = pts[2 * n + 1], pts[2 * n + 2]
    add(a); add(b); add(d); add(a); add(d); add(c)
  end
  return tris
end

-------------------------------------------------------------------------------
-- the places
-------------------------------------------------------------------------------
function P.add(o)
  if not S then return false end
  P.remove(o.id)
  local kind = SHAPES[o.kind] and o.kind or "diamond"
  S.all[#S.all + 1] = {
    id = o.id, kind = kind, x = o.pos.x, y = o.pos.y, z = o.pos.z, radius = o.radius or 8, visible = o.visible, map = o.map,
    main = tones(o.colour), size = o.size or 1, shown = true, d = math.huge, turn = #S.all * 1.3,
  }
  S.lookIn = 0
  return true
end

function P.remove(id)
  if not S then return end
  for i = #S.all, 1, -1 do if S.all[i].id == id then table.remove(S.all, i) end end
end

local function find(id)
  if S then for _, e in ipairs(S.all) do if e.id == id then return e end end end
end

local function within(e, here)
  return e.shown and here ~= nil and math.abs(here.y - e.y) < 4 and (here.x - e.x) ^ 2 + (here.z - e.z) ^ 2 < e.radius ^ 2
end

function P.inside(id)
  local e = find(id)
  return e ~= nil and within(e, D.playerPos())
end

function P.init(config, logger, deps)
  cfg, log, D = config, logger or log, deps
  S = { t = 0, all = {}, lookIn = 0, near = 0, drawn = 0, mapDrawn = 0 }
end

function P.update(dt)
  if not S then return end
  S.t = S.t + dt
  S.lookIn = S.lookIn - dt
  if S.lookIn > 0 then return end
  S.lookIn = 0.25
  local here = D.playerPos()
  if not here then return end
  S.near = 0
  local range = cfg.placesRange or 120
  for _, e in ipairs(S.all) do
    if e.visible then
      local ok, yes = pcall(e.visible, e.id)
      e.shown = not ok or yes ~= false
    end
    e.d = math.sqrt((e.x - here.x) ^ 2 + (e.y - here.y) ^ 2 + (e.z - here.z) ^ 2)
    e.near = cfg.places ~= false and e.shown and e.d < range
    e.inside = within(e, here)
    if e.near then
      S.near = S.near + 1
      if not e.ring then e.ring = ring(e) end
    end
  end
end

-------------------------------------------------------------------------------
-- drawing
-------------------------------------------------------------------------------
local function drawOne(e, eye, back)
  local ex, ey, ez = e.x - eye.x, e.y - eye.y, e.z - eye.z
  -- (only what's in front of the camera, which looks down its -Z)
  if ex * back.x + ey * back.y + ez * back.z > 5 then return false end
  local now = S.t
  if e.d < (cfg.placesRingRange or 70) then
    mtx.m00, mtx.m01, mtx.m02 = 1, 0, 0
    mtx.m10, mtx.m11, mtx.m12 = 0, 1, 0
    mtx.m20, mtx.m21, mtx.m22 = 0, 0, 1
    mtx.m30, mtx.m31, mtx.m32 = e.x, e.y, e.z
    rglWorldMatrix(mtx)
    -- (bright and still once you're in it, else a slow pulse)
    rglSetColor(e.main[e.inside and SHADES or math.floor(SHADES * (0.35 + 0.25 * math.sin(now * 3)) + 0.5)])
    vglBegin(DRAWMODE_TRIANGLELIST, 0)
    local p = e.ring
    for k = 1, #p, 3 do vglVertex(p[k], p[k + 1], p[k + 2]) end
    vglEnd()
  end
  local a = now * (cfg.placesSpin or 1.0) + e.turn
  local s, c = math.sin(a), math.cos(a)
  -- (further off a little bigger, to be seen from down the street)
  local z = e.size * (1 + e.d / (cfg.placesGrow or 60))
  local h = (cfg.placesHeight or 3.4) + 0.9 * (z - 1) + 0.12 * math.sin(now * 2 + e.turn)
  mtx.m00, mtx.m01, mtx.m02 = c * z, 0, -s * z
  mtx.m10, mtx.m11, mtx.m12 = 0, z, 0
  mtx.m20, mtx.m21, mtx.m22 = s * z, 0, c * z
  mtx.m30, mtx.m31, mtx.m32 = e.x, e.y + h, e.z
  rglWorldMatrix(mtx)
  -- the eye in the shape's own turn and size: faces that look away are left out
  local lx, ly, lz = -(ex * c - ez * s) / z, -(ey + h) / z, -(ex * s + ez * c) / z
  vglBegin(DRAWMODE_TRIANGLELIST, 0)
  for _, f in ipairs(shapeFaces(e.kind)) do
    if f.x * lx + f.y * ly + f.z * lz > f.out then
      -- (light from above and one side, whatever the time of day)
      local wx, wz = f.x * c + f.z * s, f.z * c - f.x * s
      local light = 0.55 + 0.25 * f.y + 0.3 * (wx * 0.8 + wz * 0.6)
      local t = f.colour == "main" and e.main or tones(f.colour)
      rglSetColor(t[math.floor(SHADES * math.max(0, math.min(1, light)) + 0.5)])
      local p = f.tris
      for k = 1, #p, 3 do vglVertex(p[k], p[k + 1], p[k + 2]) end
    end
  end
  vglEnd()
  S.drawn = S.drawn + 1
  return true
end

local function draw()
  if not S or S.near == 0 or cfg.places == false then return end
  if not mtx then mtx = Matrix34() end
  local cam = Player.CamView.CurrentCamera:GetMatrix()
  local eye, back = cam:GetRow(3), cam:GetRow(2)
  vglUnbindTexture()
  local cull, depth = rglEnableDisable(RGL_CULL_FACE, false), rglEnableDisable(RGL_DEPTH_TEST, true)
  for _, e in ipairs(S.all) do if e.near and e.ring then drawOne(e, eye, back) end end
  rglWorldIdentity()
  rglEnableDisable(RGL_CULL_FACE, cull)
  rglEnableDisable(RGL_DEPTH_TEST, depth)
end

-- from the mod's onStateBegin, after init: our node joins this game's
function P.attach()
  if Game == nil or cfg.places == false then return end
  if node == nil then
    node = luaNode("modtownPlaces")  -- (kept for good, as gun.lua's)
    node.AutoDeclareCullable = true
    node.Cull = function()
      local t0 = P.timing and os.clock()
      local ok, err = pcall(draw)
      if t0 then P.timing(os.clock() - t0) end
      if not ok and not P.lastError then P.lastError = tostring(err); log("places draw error: %s", P.lastError) end
    end
  end
  Game:AddChild(node)
end

-- the triangles on the HUD map: from the hook's onRenderHudmap, before the
-- jobs' own (theirs go on top)
function P.renderMap()
  if not S or cfg.places == false or cfg.placesMap == false then return end
  local ok, err = pcall(function()
    if not mapMtx then mapMtx = Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0) end
    for _, e in ipairs(S.all) do
      if e.map and e.shown then
        mapMtx.m30, mapMtx.m31, mapMtx.m32 = e.x, e.y, e.z
        Player.HUD.Map:DrawIcon(e.map, mapMtx)
        S.mapDrawn = S.mapDrawn + 1
      end
    end
  end)
  if not ok and not P.mapError then P.mapError = tostring(err); log("places map error: %s", P.mapError) end
end

-- tests
function P.state() return S end
function P.get(id) return find(id) end

return P
