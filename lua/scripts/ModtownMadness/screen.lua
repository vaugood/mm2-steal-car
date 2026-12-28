-- Modtown Madness 2: drawing on the screen (gta-hud branch): block letters,
-- boxes and small shapes, in window coordinates.
--
-- The hook gives Lua no 2D drawing in Cruise (ImGui only runs with the F10
-- overlay, gfxDrawFont is a tiny debug font), so everything here is flat
-- triangles in the world, on a plane just in front of the camera, with the
-- depth test off. The plane comes from the viewport being drawn (its camera
-- and projection matrices), so it fits every camera, first person, looking
-- back and any window shape. One world matrix a frame turns 0..1 window
-- coordinates (x right, y down) into that plane.
--
-- For other modules:
--   screen.onDraw(fn)     fn() is called while the frame is drawn; in it:
--   screen.rect(x, y, w, h, colour, alpha)
--   screen.text(str, x, y, h, colour, alpha, align, shadow)   h: letter height
--       (0..1 of the window's height); align "left", "centre", "right"
--   screen.poly(points, x, y, size, colour, alpha)   a fan of { x, y, ... }
--       round (x, y), size in window heights
--   screen.title(text, sub, seconds, colour)   big letters over the middle;
--       a newer title replaces it (not the BUSTED / WASTED scene: false then)
--   screen.busy()         a title is up
--   screen.black(a)       this frame's black over everything, the HUD's text
--       too (0..1). Call it every frame: stop, and the game clears the
--       picture by itself within a second, whatever happened to the Lua
-- Colours by name: white, red, green, yellow, blue, orange, black, grey.
--
-- Drawn after the world and before the game's own HUD text, which stays on
-- top. Nothing is drawn while the game is paused.
--
-- main.lua: init, attach (level start), stop (level end).

local S = {}

local cfg, log = nil, function() end
local node, mtx = nil, nil
local drawers = {}
local title = nil         -- { text, sub, at, secs, colour, dark, hold }
local stats = { frames = 0, verts = 0, errors = 0 }
S.ratio = 4 / 3           -- the window's width over its height (while drawing)

local COLOURS = {
  white = { 1, 1, 1 }, red = { 0.95, 0.12, 0.10 }, green = { 0.35, 0.95, 0.35 }, yellow = { 1.0, 0.82, 0.15 },
  blue = { 0.25, 0.50, 1.0 }, orange = { 1.0, 0.52, 0.10 }, black = { 0, 0, 0 }, grey = { 0.45, 0.45, 0.45 },
}
local ALPHAS = 20
local tones = {}          -- colour name -> { [step] = Vector4 }

-- 5 x 7 letters, a string a row
local GLYPHS = {
  A = " ### #   ##   #######   ##   ##   #", B = "#### #   ##   ##### #   ##   ##### ", C = " #####    #    #    #    #     ####",
  D = "#### #   ##   ##   ##   ##   ##### ", E = "######    #    #### #    #    #####", F = "######    #    #### #    #    #    ",
  G = " #####    #    #  ###   ##   # ####", H = "#   ##   ##   #######   ##   ##   #", I = "#####  #    #    #    #    #  #####",
  J = "    #    #    #    ##   ##   # ### ", K = "#   ##  # # #  ##   # #  #  # #   #", L = "#    #    #    #    #    #    #####",
  M = "#   ### ### # ##   ##   ##   ##   #", N = "#   ###  ## # ##  ###   ##   ##   #", O = " ### #   ##   ##   ##   ##   # ### ",
  P = "#### #   ##   ##### #    #    #    ", Q = " ### #   ##   ##   ## # ##  #  ## #", R = "#### #   ##   ##### # #  #  # #   #",
  S = " #####    #     ###     #    ##### ", T = "#####  #    #    #    #    #    #  ", U = "#   ##   ##   ##   ##   ##   # ### ",
  V = "#   ##   ##   ##   ##   # # #   #  ", W = "#   ##   ##   ##   ## # ### ###   #", X = "#   ##   # # #   #   # # #   ##   #",
  Y = "#   ##   # # #   #    #    #    #  ", Z = "#####    #   #   #   #   #    #####",
  ["0"] = " ### #   ##   ##   ##   ##   # ### ", ["1"] = "  #   ##    #    #    #    #   ### ",
  ["2"] = " ### #   #    #   #   #   #   #####", ["3"] = "####     #    # ###     #    ##### ",
  ["4"] = "#   ##   ##   ######    #    #    #", ["5"] = "######    ####     #    ##   # ### ",
  ["6"] = " ### #    #    #### #   ##   # ### ", ["7"] = "#####    #    #   #   #    #    #  ",
  ["8"] = " ### #   ##   # ### #   ##   # ### ", ["9"] = " ### #   ##   # ####    #    # ### ",
  ["$"] = "  #   ##### #   ###   # #####   #  ", ["+"] = "       #    #  #####  #    #       ",
  ["-"] = "               #####               ", ["!"] = "  #    #    #    #    #         #  ",
  ["."] = "                               ##  ", [","] = "                          ##    #  ",
  [":"] = "      ##   ##        ##   ##       ", ["'"] = "  #    #   #                       ",
  ["/"] = "    #    #   #   #   #   #    #    ", ["?"] = " ### #   #    #   #   #         #  ",
  ["%"] = "##  ###  #   #   #   #   #  ###  ##", ["&"] = " ##  #  # # #   #   # # ##  #  ## #",
  ["("] = "   #   #   #    #    #     #     # ", [")"] = " #     #     #    #    #   #   #   ",
}
local boxes = {}          -- letter -> { x0, y0, x1, y1, ... } in cells

-- a letter's cells joined into as few boxes as is easy: each row's runs,
-- the same run in the rows below joined to it
local function boxesOf(ch)
  local b = boxes[ch]
  if b then return b end
  local g = GLYPHS[ch] or (ch ~= " " and GLYPHS["?"]) or ""
  b = {}
  local used = {}
  local function on(x, y)
    local k = y * 5 + x + 1
    return g:sub(k, k) == "#" and not used[k]
  end
  for y = 0, 6 do
    for x = 0, 4 do
      if on(x, y) then
        local x1 = x
        while x1 < 4 and on(x1 + 1, y) do x1 = x1 + 1 end
        local y1 = y
        while y1 < 6 do
          local all = true
          for k = x, x1 do if not on(k, y1 + 1) then all = false break end end
          if not all then break end
          y1 = y1 + 1
        end
        for r = y, y1 do for k = x, x1 do used[r * 5 + k + 1] = true end end
        local n = #b
        b[n + 1], b[n + 2], b[n + 3], b[n + 4] = x, y, x1 + 1, y1 + 1
      end
    end
  end
  boxes[ch] = b
  return b
end

local function tone(colour, alpha)
  local c = COLOURS[colour] or COLOURS.white
  local t = tones[c]
  if not t then t = {}; tones[c] = t end
  local k = math.floor(math.max(0, math.min(1, alpha or 1)) * ALPHAS + 0.5)
  if k == 0 then return nil end
  local q = t[k]
  if not q then q = Vector4(c[1], c[2], c[3], k / ALPHAS); t[k] = q end
  return q
end

-------------------------------------------------------------------------------
-- drawing (only while a frame is drawn: S.drawing)
-------------------------------------------------------------------------------
local V, count = nil, 0
local MAX = 510           -- (vglEnd draws with a fixed table of 512 indices: one vertex more crashes the game)
local function room(n)
  if count + n > MAX then
    vglEnd()
    vglBegin(DRAWMODE_TRIANGLELIST, 0)
    count = 0
  end
  count = count + n
  stats.verts = stats.verts + n
end

local function quad(x0, y0, x1, y1)
  V(x0, y0, 0); V(x1, y0, 0); V(x1, y1, 0)
  V(x0, y0, 0); V(x1, y1, 0); V(x0, y1, 0)
end

function S.rect(x, y, w, h, colour, alpha)
  if not S.drawing then return end
  local t = tone(colour, alpha)
  if not t then return end
  room(6)
  rglSetColor(t)
  quad(x, y, x + w, y + h)
end

function S.poly(pts, x, y, size, colour, alpha)
  if not S.drawing then return end
  local t = tone(colour, alpha)
  if not t then return end
  local n = #pts
  room(n / 2 * 3)
  rglSetColor(t)
  local sx = size / S.ratio
  local px, py = x + pts[n - 1] * sx, y + pts[n] * size
  for k = 1, n, 2 do
    local qx, qy = x + pts[k] * sx, y + pts[k + 1] * size
    V(x, y, 0); V(px, py, 0); V(qx, qy, 0)
    px, py = qx, qy
  end
end

-- the width of a text of letter height h, 0..1 of the window's width
function S.width(str, h) return (#str * 6 - 1) * h / 7 / S.ratio end

local function letters(str, x, y, cw, ch)
  for i = 1, #str do
    local b = boxesOf(str:sub(i, i))
    local n = #b
    if n > 0 then
      room(n / 4 * 6)
      for k = 1, n, 4 do quad(x + b[k] * cw, y + b[k + 1] * ch, x + b[k + 2] * cw, y + b[k + 3] * ch) end
    end
    x = x + 6 * cw
  end
end

function S.text(str, x, y, h, colour, alpha, align, shadow)
  if not S.drawing then return end
  local t = tone(colour, alpha)
  if not t then return end
  str = string.upper(str)
  local ch = h / 7
  local cw = ch / S.ratio
  if align == "right" then x = x - S.width(str, h) elseif align == "centre" then x = x - S.width(str, h) / 2 end
  if shadow ~= false then
    rglSetColor(tone("black", (alpha or 1) * 0.75) or t)
    letters(str, x + cw * 0.6, y + ch * 0.6, cw, ch)
  end
  rglSetColor(t)
  letters(str, x, y, cw, ch)
end

-------------------------------------------------------------------------------
-- titles
-------------------------------------------------------------------------------
-- opts (outcome.lua's scene): { dark = how dark the picture goes, darkIn = s,
-- hold = true: other titles wait }
function S.title(text, sub, seconds, colour, opts)
  if title and title.hold and os.clock() - title.at < title.secs and not (opts and opts.hold) then return false end
  title = { text = tostring(text), sub = sub and tostring(sub) or nil, at = os.clock(), secs = seconds or 3.0,
            colour = colour or "white", dark = opts and opts.dark, darkIn = opts and opts.darkIn or 1.0, hold = opts and opts.hold }
  log("screen: title '%s'%s for %.1f s", title.text, title.sub and (" / '" .. title.sub .. "'") or "", title.secs)
  return true
end
function S.busy() return title ~= nil and os.clock() - title.at < title.secs end
function S.clearTitle() title = nil end

-- the height a line may have to fit `most` of the window's width
local function fit(str, h, most) return math.min(h, h * most / S.width(str, h)) end

local function drawTitle()
  local t = title
  if not t then return end
  local a = os.clock() - t.at
  if a >= t.secs then title = nil return end
  local out = t.hold and 1 or math.min(1, (t.secs - a) / 0.35)
  if t.dark then S.rect(-0.01, -0.01, 1.02, 1.02, "black", t.dark * math.min(1, a / t.darkIn)) end
  -- (the word lands: big at first, its own size after 0.18 s)
  local k = math.max(0, 1 - a / 0.18)
  local h = fit(t.text, 0.17, 0.86)
  local y = 0.36 - h / 2
  h = h * (1 + 0.7 * k * k)
  S.text(t.text, 0.5, y - (h - fit(t.text, 0.17, 0.86)) / 2, h, t.colour, out * (1 - 0.6 * k), "centre")
  if t.sub and a > 0.35 then
    local sh = fit(t.sub, 0.05, 0.86)
    S.text(t.sub, 0.5, 0.36 + 0.13, sh, "white", out * math.min(1, (a - 0.35) / 0.25), "centre")
  end
end

-------------------------------------------------------------------------------
-- the frame
-------------------------------------------------------------------------------
-- the world matrix that puts (0..1, 0..1) on the window: a plane DIST m in
-- front of the camera of the viewport being drawn
local DIST = 5
local function place()
  local vp = gfxPipeline.CurrentViewport
  local c, p = vp.CameraMatrix, vp.ProjectionMatrix
  local px, py = p.m00, p.m11
  if not (px and py) or px == 0 or py == 0 then return false end
  local w, h = DIST / math.abs(px), DIST / math.abs(py)   -- half the plane's size
  local rx, ry, rz, ux, uy, uz = c.m00, c.m01, c.m02, c.m10, c.m11, c.m12
  mtx.m00, mtx.m01, mtx.m02 = rx * 2 * w, ry * 2 * w, rz * 2 * w
  mtx.m10, mtx.m11, mtx.m12 = -ux * 2 * h, -uy * 2 * h, -uz * 2 * h
  mtx.m20, mtx.m21, mtx.m22 = c.m20, c.m21, c.m22
  mtx.m30 = c.m30 - c.m20 * DIST - rx * w + ux * h
  mtx.m31 = c.m31 - c.m21 * DIST - ry * w + uy * h
  mtx.m32 = c.m32 - c.m22 * DIST - rz * w + uz * h
  S.camera = c
  -- (the viewport's own window: the upper half with the big HUD map on)
  local win = vp.WindowRect
  if win.w > 0 then S.ratio = win.z / win.w end
  return true
end

local function failed(what, err)
  stats.errors = stats.errors + 1
  if not S.lastError then S.lastError = tostring(err); log("screen: %s error: %s", what, S.lastError) end
end

local function draw()
  if not cfg or (#drawers == 0 and not title) then return end
  if not mtx then mtx = Matrix34() end
  if not place() then return end
  V = vglVertex
  stats.frames, stats.verts = stats.frames + 1, 0
  rglWorldMatrix(mtx)
  vglUnbindTexture()
  local cull, depth = rglEnableDisable(RGL_CULL_FACE, false), rglEnableDisable(RGL_DEPTH_TEST, false)
  local blend = rglEnableDisable(RGL_BLEND, true)
  count = 0
  vglBegin(DRAWMODE_TRIANGLELIST, 0)
  S.drawing = true
  -- (an error in one of them: the batch is still ended, the rest drawn)
  for _, fn in ipairs(drawers) do
    local ok, err = pcall(fn)
    if not ok then failed("draw", err) end
  end
  local ok, err = pcall(drawTitle)
  if not ok then title = nil; failed("title", err) end
  S.drawing = false
  vglEnd()
  rglEnableDisable(RGL_BLEND, blend)
  rglEnableDisable(RGL_DEPTH_TEST, depth)
  rglEnableDisable(RGL_CULL_FACE, cull)
  rglWorldIdentity()
end

function S.onDraw(fn)
  for _, f in ipairs(drawers) do if f == fn then return end end
  drawers[#drawers + 1] = fn
end

-- (SetFade is drawn over the whole window at the frame's end, the HUD's text
-- included. With a fade to clear started behind it the game undoes it alone
-- when the next call doesn't come)
local clear, blacks = nil, {}
function S.black(a)
  local k = math.floor(math.max(0, math.min(1, a or 0)) * 100 + 0.5)
  if not clear then clear = Vector4(0, 0, 0, 0) end
  if k == 0 then
    if stats.black ~= 0 then gfxPipeline.SetFade(clear) end
    stats.black = 0
    return
  end
  local c = blacks[k]
  if not c then c = Vector4(0, 0, 0, k / 100); blacks[k] = c end
  gfxPipeline.SetFade(c)
  gfxPipeline.StartFade(clear, 0.6)
  stats.black = k / 100
end

function S.init(config, logger)
  cfg, log = config, logger or log
  title, S.lastError = nil, nil
  pcall(S.black, 0)
end

-- from the mod's onStateBegin, after everything else that draws
function S.attach()
  if Game == nil then return end
  if node == nil then
    node = luaNode("modtownScreen")  -- kept for good, as gun.lua's
    node.AutoDeclareCullable = true
    node.Cull = function()
      local t0 = S.timing and os.clock()
      local ok, err = pcall(draw)
      if not ok then failed("frame", err) end
      if t0 then S.timing(os.clock() - t0) end
    end
  end
  Game:AddChild(node)
end

function S.stop()
  title = nil
  pcall(S.black, 0)
end

-- tests
function S.state() return { title = title, stats = stats, drawers = #drawers } end

return S
