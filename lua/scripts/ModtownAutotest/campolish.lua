-------------------------------------------------------------------------------
-- Modtown Madness 2 autotest: camera polish (cam-polish branch, 2026-12-19).
-- Registered from main.lua after playfixes5.lua (it borrows that file's wall
-- finder and step machine: playfixes5.lua P.kit). Real keys throughout.
--
--   cp_back_wall
--       The on-foot camera with the ped's back to a wall (the wall found as
--       in pf5_wall). (1) placed 0.5 m from it facing straight out, standing
--       1.5 s (shot cpb_stand); (2) LEFT held 0.45 s, turning on the spot
--       (shot cpb_turn); (3) walking (UP) 1.5 s from there (shot cpb_walk);
--       (4) placed back facing out, then walking straight away 2 s (shot
--       cpb_away 0.35 s in: the camera easing back); (5) placed 0.5 m from
--       it facing along it, walking along it 1.5 s (shot cpb_along).
--       Every frame: the camera's distance to the wall's plane, whether it
--       sees the ped's chest (a ray) and the angle between where the drawn
--       camera looks and the chest, the camera's distance to the head, and
--       (4) how far the camera moved in a frame beyond what the ped did.
--       RESULT FAIL on a frame with the camera behind the plane or within
--       0.1 m of it, out of sight of the ped, the chest more than
--       cpViewCone (22) degrees off the camera's axis, or the camera within
--       1.0 m of the head (it reads as first person); and (4) a camera
--       jump of 0.35 m+ in a frame. cfg=camSwing:false is the control (the
--       play-fixes-5 camera: up and ahead, the ped out of the frame).
--   cp_trees [to=probe]
--       probe: the level's instances within 45 m of the start (name, flags,
--       IsCollidable), and for the tree-like ones (name has tree, palm,
--       bush, plant, shrub, hedge, oak, elm or fol) level rays through
--       them at 1.0 / 1.5 / 2.5 m with PHYS:Collide and PHYS:CollideMask
--       with several flag sets: which one sees trees.
--       Default: a tree within 150 m of the start that the camera's mask
--       sees (PHYS:CollideMask(.., 2, 8): trees are bangers, their bound a
--       cone ~2-2.8 m round the trunk at the ground, seen from outside
--       only); the ped 0.6 m outside that bound facing away (the
--       camera's way runs through it). RESULT FAIL when the camera sits
--       beyond the tree or the tree is between the camera and the ped.
--       cfg=camProps:false is the control. Shot cpt_cam.
-------------------------------------------------------------------------------
local P = {}
local T, H, K

local function api() return H.onfootApi() end
local function okf(c) return c and "ok" or "FAIL" end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.2f, %.2f, %.2f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function fdot(a, b) return a.x * b.x + a.z * b.z end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function len3(a) return math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z) end

-------------------------------------------------------------------------------
-- the drawn camera: where it is and where it looks
-------------------------------------------------------------------------------
-- The camera's matrix rows 0-2 are its axes; which of +/- row 2 is "ahead"
-- is told by the mod's own look point (main.lua M.orbitAim.target): the
-- sign whose axis is nearer that way wins (logged once).
local function camView()
  local ok, m = pcall(function() return Player.CamView.CurrentCamera:GetMatrix() end)
  if not ok or not m then return nil end
  local c, z = m:GetRow(3), m:GetRow(2)
  local xr, yu = m:GetRow(0), m:GetRow(1)
  local aim = api().orbit()
  local sign = -1
  if aim and aim.target then
    local d = aim.target - c
    local l = len3(d)
    if l > 0.05 then
      local dz = (d.x * z.x + d.y * z.y + d.z * z.z) / l
      sign = dz >= 0 and 1 or -1
    end
  end
  return c, z * sign, xr, yu
end

-- (FOV: camBaseCS.FOV, degrees, taken as the vertical one; 4:3 picture)
local function camFov()
  local ok, f = pcall(function() return Player.CamView.CurrentCamera.FOV end)
  if ok and type(f) == "number" and f > 10 and f < 170 then return f end
  return nil
end

-- where `p` is in the picture: x, y as shares of the half width / height
-- (|x|, |y| <= 1: in frame), nil when behind the camera or no FOV
local function onScreen(c, fwd, xr, yu, p)
  local fov = camFov()
  if not fov then return nil end
  local d = p - c
  local zf = (d.x * fwd.x + d.y * fwd.y + d.z * fwd.z) / len3(fwd)
  if zf <= 0.01 then return 99, 99 end
  local xs = (d.x * xr.x + d.y * xr.y + d.z * xr.z) / len3(xr)
  local ys = (d.x * yu.x + d.y * yu.y + d.z * yu.z) / len3(yu)
  local tv = math.tan(math.rad(fov / 2))
  return xs / zf / (tv * 4 / 3), ys / zf / tv
end

-- degrees between the camera's axis and the way to `p` from it
local function offAxis(c, fwd, p)
  local d = p - c
  local l = len3(d)
  if l < 1e-3 then return 180 end
  local cosA = (d.x * fwd.x + d.y * fwd.y + d.z * fwd.z) / (l * len3(fwd))
  return math.deg(math.acos(math.max(-1, math.min(1, cosA))))
end

-------------------------------------------------------------------------------
-- cp_back_wall
-------------------------------------------------------------------------------
local function newView() return { n = 0, maxOff = 0, minHead = 99, lost = 0, maxJump = 0, minPlane = 99, maxScreen = 0, outFrame = 0 } end

local function viewSample(S, R, part)
  local c, fwd, xr, yu = camView()
  local p = api().getPosition()
  if not c or not p then return end
  R.n = R.n + 1
  local chest = p + v(0, 1.2, 0)
  local head = p + v(0, 1.7, 0)
  local off = offAxis(c, fwd, chest)
  if off > R.maxOff then
    local okS, sw = pcall(function() return api().footWall().camSwing() end)
    local aim = api().orbit()
    R.maxOff, R.maxOffAt = off, string.format("%s: cam %s ped %s, mod's look %s, swing %s", part, vs(c), vs(p),
                                              aim and vs(aim.target) or "-", okS and string.format("%.0f", sw) or "-")
  end
  -- the chest and the head in the picture (0.9 of the half sizes: not on the edge)
  for i, q in ipairs({ chest, head }) do
    local sx, sy = onScreen(c, fwd, xr, yu, q)
    if sx and i == 1 then R.chestAt = string.format("chest at x %.2f y %.2f of the half sizes (FOV %s)", sx, sy, tostring(camFov())) end
    if sx then
      local e = math.max(math.abs(sx), math.abs(sy))
      if e > R.maxScreen then R.maxScreen, R.maxScreenAt = e, string.format("%s: x %.2f y %.2f, cam %s ped %s", part, sx, sy, vs(c), vs(p)) end
      if e > 0.9 then R.outFrame = R.outFrame + 1 end
    end
  end
  local dh = len3(head - c)
  if dh < R.minHead then R.minHead, R.minHeadAt = dh, string.format("%s: cam %s ped %s", part, vs(c), vs(p)) end
  if PHYS:Collide(chest, c) or PHYS:Collide(c, chest) then
    R.lost = R.lost + 1
    R.lostAt = R.lostAt or string.format("%s: cam %s ped %s", part, vs(c), vs(p))
  end
  local _, perp = K.frame(S, c)
  if perp < R.minPlane then R.minPlane = perp end
  if R.lastC and R.lastP then
    -- (the camera's move beyond the ped's own)
    local j = len3((c - R.lastC) - (p - R.lastP))
    if j > R.maxJump then R.maxJump, R.maxJumpAt = j, string.format("%s: cam %s -> %s", part, vs(R.lastC), vs(c)) end
  end
  R.lastC, R.lastP = v(c.x, c.y, c.z), v(p.x, p.y, p.z)
end

local function viewText(R)
  return string.format("%d frames: chest / head in the picture up to %.2f of its half size (%s), off the edge %d; chest off the camera's axis up to %.1f deg (%s), camera to head min %.2f m (%s), out of sight %d%s, camera min %.2f m from the wall's plane, biggest jump %.2f m (%s)",
                       R.n, R.maxScreen, R.maxScreenAt or "-", R.outFrame, R.maxOff, R.maxOffAt or "-", R.minHead, R.minHeadAt or "-", R.lost, R.lostAt and (" (" .. R.lostAt .. ")") or "",
                       R.minPlane, R.maxJump, R.maxJumpAt or "-")
end

local function cpBackWall()
  local function facing(S, out) return out and S.wall.n or S.wall.t end
  -- a timed part: keys down at the start, sampled every frame, a shot at `shotAt`
  local function part(name, keys, secs, shot, shotAt, jumps)
    return function(T, S)
      if not S.partAt then
        S.partAt = os.clock()
        S.R = newView()
        if not jumps then S.R.noJump = true end
        for _, k in ipairs(keys) do T.log("KEYS down %s", k) end
        return "wait"
      end
      local t = os.clock() - S.partAt
      viewSample(S, S.R, name)
      if not jumps then S.R.maxJump = 0; S.R.maxJumpAt = nil end
      if shot and t >= shotAt and not S.R.shot then S.R.shot = true; T.log("SHOT %s (%s)", shot, S.R.chestAt or "-") end
      if t < secs then return "wait" end
      T.log("KEYS release")
      S.partAt = nil
      local R = S.R
      T.log("%s: %s", name, viewText(R))
      S.all = S.all or {}
      S.all[#S.all + 1] = { name = name, R = R }
      return 0.4
    end
  end
  local function place(out, perp)
    return K.placeStep(function(S) return K.at(S, 0, perp or 0.5), facing(S, out) end)
  end
  local steps = {
    function(T, S) return K.apiExit(T, S) end,
    K.findStep(nil),
    place(true),
    part("stand", {}, 1.5, "cpb_stand", 1.2),
    part("turn", { "LEFT" }, 0.45, "cpb_turn", 0.4),
    part("walk", { "UP" }, 1.5, "cpb_walk", 0.8),
    place(true),
    part("away", { "UP" }, 2.0, "cpb_away", 0.35, true),
    place(false),
    part("along", { "UP" }, 1.5, "cpb_along", 0.8),
    function(T, S)
      local cone = H.modCfg.cpViewCone or 22
      local bad = {}
      local maxOff, minHead, lost, maxJump, minPlane = 0, 99, 0, 0, 99
      local maxScreen, outFrame = 0, 0
      S.fov = camFov()
      T.log("camera FOV %s", tostring(S.fov))
      for _, e in ipairs(S.all) do
        local R = e.R
        maxOff = math.max(maxOff, R.maxOff)
        minHead = math.min(minHead, R.minHead)
        lost = lost + R.lost
        maxJump = math.max(maxJump, R.maxJump)
        minPlane = math.min(minPlane, R.minPlane)
        local offFrame = (S.fov and R.outFrame > 0) or (not S.fov and R.maxOff > cone)
        maxScreen = math.max(maxScreen, R.maxScreen)
        outFrame = outFrame + R.outFrame
        if offFrame or R.minHead < 1.0 or R.lost > 0 or R.minPlane < 0.1 or R.maxJump >= 0.35 then bad[#bad + 1] = e.name end
      end
      T.log("%s", K.fwText())
      T.log("RESULT %s the camera with the ped's back to the wall kept the ped in view: chest / head in the picture up to %.2f of the half size, %d frames off the edge (0.9; FOV %s; without one: chest within %d deg of the axis: up to %.1f), camera to head min %.2f m (1.0 wanted), out of sight on %d frames, camera min %.2f m from the wall's plane; parts failing: %s (camSwing %s)",
            okf(#bad == 0), maxScreen, outFrame, tostring(S.fov), cone, maxOff, minHead, lost, minPlane, #bad > 0 and table.concat(bad, ", ") or "none", tostring(H.modCfg.camSwing))
      T.log("RESULT %s walking away from the wall the camera eased back: biggest jump in a frame %.2f m beyond the ped's own move (0.35 allowed)",
            okf(maxJump < 0.35), maxJump)
      return 1.0
    end,
  }
  return K.machine(steps, { name = "cp_back_wall" })
end

-------------------------------------------------------------------------------
-- cp_trees
-------------------------------------------------------------------------------
local TREE_WORDS = { "tree", "palm", "bush", "plant", "shrub", "hedge", "oak", "elm", "fol" }
local function treeLike(name)
  local n = name:lower()
  for _, w in ipairs(TREE_WORDS) do if n:find(w, 1, true) then return true end end
  return false
end

-- every instance of the level within `r` m of `p0`: { inst, name, pos, flags }
local function instancesNear(p0, r)
  local out = {}
  for room = 1, Level.NumRooms - 1 do
    local okR, info = pcall(function() return Level:GetRoomInfo(room) end)
    if okR and info then
      for _, getter in ipairs({ "GetInstances", "GetStaticInstances" }) do
        pcall(function()
          for inst in info[getter](info) do
            local okP, pos = pcall(function() return inst:GetPosition() end)
            if okP and pos and flat(pos, p0) <= r then
              local name = tostring(inst:GetName())
              local okF, fl = pcall(function() return inst.Flags end)
              local okC, col = pcall(function() return inst:IsCollidable() end)
              out[#out + 1] = { inst = inst, name = name, pos = v(pos.x, pos.y, pos.z), flags = okF and fl or -1,
                                col = okC and tostring(col) or "?", room = room, getter = getter }
            end
          end
        end)
      end
    end
  end
  return out
end

-- the masks tried on trees: { label, instFlags, excludeFlags } (nil flags: plain Collide)
local MASKS = {
  { "Collide", nil, nil }, { "banger 2/8", 2, 8 }, { "static 0x400/8", 0x400, 8 }, { "visible 0x200/8", 0x200, 8 },
  { "landmark 0x100/8", 0x100, 8 }, { "shadow 0x40/8", 0x40, 8 }, { "all 0xFFFF/8", 0xFFFF, 8 },
}

local function ray(m, a, b)
  if not m[2] then return PHYS:Collide(a, b) end
  local ok, hit = pcall(function() return PHYS:CollideMask(a, b, m[2], m[3]) end)
  return ok and hit or nil
end

-- the ground round a tree's trunk: rays down 3.5 m out from it (the
-- instance's origin is ~3.7 m over the ground); the lowest that hit (nil: none)
local function treeGround(pos)
  local best = nil
  for k = 0, 3 do
    local a = k * math.pi / 2
    local q = pos + v(math.sin(a) * 3.5, 0, math.cos(a) * 3.5)
    local g = PHYS:Collide(q + v(0, 4, 0), q - v(0, 8, 0))
    if g and (best == nil or g.Point.y < best) then best = g.Point.y end
  end
  return best
end

local function probeTrees(T, S)
  local p0 = api().getPosition()
  local list = instancesNear(p0, 45)
  local hist = {}
  for _, e in ipairs(list) do
    local key = string.format("%s [0x%x %s]", e.name, e.flags, e.col)
    hist[key] = (hist[key] or 0) + 1
  end
  local keys = {}
  for k in pairs(hist) do keys[#keys + 1] = k end
  table.sort(keys)
  T.log("instances within 45 m of %s: %d (%d kinds)", vs(p0), #list, #keys)
  for _, k in ipairs(keys) do T.log("  inst %s x%d", k, hist[k]) end
  local trees = {}
  for _, e in ipairs(list) do if treeLike(e.name) then trees[#trees + 1] = e end end
  table.sort(trees, function(a, b) return flat(a.pos, p0) < flat(b.pos, p0) end)
  T.log("tree-like instances: %d", #trees)
  local seen = {}
  for i = 1, math.min(8, #trees) do
    local e = trees[i]
    local gy = treeGround(e.pos)
    local y0 = gy or e.pos.y
    T.log("tree %s: origin %.2f, ground 3.5 m round it %s", e.name, e.pos.y, gy and string.format("%.2f (origin %.2f m over it)", gy, e.pos.y - gy) or "none")
    local parts = {}
    for _, m in ipairs(MASKS) do
      local n, nh = 0, 0
      local near = 9
      for _, hgt in ipairs({ 1.0, 1.5, 2.5 }) do
        for k = 0, 3 do
          local a = k * math.pi / 4
          local d = v(math.sin(a), 0, math.cos(a))
          local c = v(e.pos.x, y0 + hgt, e.pos.z)
          local hit = ray(m, c - d * 2.5, c + d * 2.5)
          n = n + 1
          if hit then
            local dist = flat(hit.Point, c)
            if dist < 1.2 then nh = nh + 1; near = math.min(near, dist) end
          end
        end
      end
      parts[#parts + 1] = string.format("%s %d/%d%s", m[1], nh, n, nh > 0 and string.format(" (%.2f m off its centre)", near) or "")
      seen[m[1]] = (seen[m[1]] or 0) + (nh > 0 and 1 or 0)
    end
    T.log("tree %s at %s [flags 0x%x, collidable %s, %s room %d]: %s", e.name, vs(e.pos), e.flags, e.col, e.getter, e.room, table.concat(parts, "; "))
    -- the banger mask in detail: 8 ways in, both ways, at 0.5..4 m: the
    -- distance from the centre it stops at ("-": went through)
    if i <= 3 then
      for _, hgt in ipairs({ 0.3, 0.7, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0 }) do
        local row = {}
        for k = 0, 7 do
          local a = k * math.pi / 4
          local d = v(math.sin(a), 0, math.cos(a))
          local c = v(e.pos.x, y0 + hgt, e.pos.z)
          local ok, hit = pcall(function() return PHYS:CollideMask(c + d * 3, c - d * 3, 2, 8) end)
          row[#row + 1] = (ok and hit) and string.format("%.2f", flat(hit.Point, c)) or "-"
        end
        T.log("   at %.1f m, 8 ways in (from 3 m out): %s", hgt, table.concat(row, " "))
      end
      -- a camera's pull-in ray past the trunk (from 1.2 m to 2.0 m, 4.5 m long), offsets across
      local row = {}
      for _, off in ipairs({ -0.6, -0.4, -0.2, 0, 0.2, 0.4, 0.6 }) do
        local a0 = v(e.pos.x + 1.5, y0 + 1.2, e.pos.z + off)
        local b0 = v(e.pos.x - 3.0, y0 + 2.0, e.pos.z + off)
        local ok, hit = pcall(function() return PHYS:CollideMask(a0, b0, 2, 8) end)
        row[#row + 1] = string.format("%+.1f:%s", off, (ok and hit) and string.format("%.2f", hit.NormalizedDistance * 4.57) or "-")
      end
      T.log("   pull-in rays past it (offset:hit m along): %s", table.concat(row, " "))
      T.log("   instance y %.2f, ground %.2f, radius %s", e.pos.y, y0, tostring(select(2, pcall(function() return e.inst:GetRadius() end))))
    end
  end
  local sum = {}
  for _, m in ipairs(MASKS) do sum[#sum + 1] = string.format("%s %d", m[1], seen[m[1]] or 0) end
  T.log("RESULT trees probed %d: seen by %s", math.min(8, #trees), table.concat(sum, ", "))
  return nil
end

-- a tree the camera's mask sees, nearest the start (60 m), with open ground
-- 0.6 m outside its bound on some side: { c, d (from the tree out to the ped), r (the bound) }
local function findTree(T, S)
  local p0 = api().getPosition()
  local list = instancesNear(p0, 150)
  local trees = {}
  for _, e in ipairs(list) do if treeLike(e.name) then trees[#trees + 1] = e end end
  table.sort(trees, function(a, b) return flat(a.pos, p0) < flat(b.pos, p0) end)
  local mask = 2  -- (bangers: trees are sp_tree1_s bangers, flags 0x253)
  for _, e in ipairs(trees) do
    S.whyTree = S.whyTree or {}
    local gy = treeGround(e.pos)
    if not gy then S.whyTree["no ground round it"] = (S.whyTree["no ground round it"] or 0) + 1 end
    if gy then
      local g = { Point = v(e.pos.x, gy, e.pos.z) }
      local c = v(e.pos.x, gy + 1.5, e.pos.z)
      for k = 0, 7 do
        local a = k * math.pi / 4
        local d = v(math.sin(a), 0, math.cos(a))
        -- seen by the camera's tree mask from 3 m out; nothing else in the way,
        -- open ground where the ped goes and 4.5 m beyond the tree behind it
        local ok, hit = pcall(function() return PHYS:CollideMask(c + d * 3, c, mask, 8) end)
        local r = (ok and hit) and flat(hit.Point, c) or 9
        local sp = c + d * (r + 0.6)
        local gs = PHYS:Collide(sp + v(0, 1, 0), sp - v(0, 3, 0))
        -- (the camera's way: from the ped's chest back through the tree, 4.5 m)
        local chest = gs and v(sp.x, gs.Point.y + 1.2, sp.z)
        local why = (not (ok and hit) and "not seen") or (r >= 2.95 and "bound too wide") or (not gs and "no ground")
                    or (math.abs(gs.Point.y - g.Point.y) >= 0.5 and "ground not level")
                    or ((PHYS:Collide(chest, chest - d * 4.5) or PHYS:Collide(chest - d * 4.5, chest)) and "a wall behind")
                    or (PHYS:Collide(chest, chest + d * 1.5) and "a wall ahead") or nil
        S.whyTree = S.whyTree or {}
        if why then S.whyTree[why] = (S.whyTree[why] or 0) + 1 end
        if not why then
          S.tree = { e = e, c = c, d = d, r = flat(hit.Point, c), ground = gs.Point.y }
          T.log("tree %s at %s, seen by mask 0x%x %.2f m off its centre; ped goes %s", e.name, vs(c), mask, S.tree.r, vs(sp))
          return nil
        end
      end
    end
  end
  local parts = {}
  for k, n in pairs(S.whyTree or {}) do parts[#parts + 1] = string.format("%s %d", k, n) end
  T.log("RESULT FAIL set-up: no tree the mask 0x%x sees within 150 m of %s (%d tree-like instances; ways refused: %s)", mask, vs(p0), #trees,
        table.concat(parts, ", "))
  return "stop"
end

local function cpTrees()
  if to() == "probe" then
    return K.machine({ function(T, S) return K.apiExit(T, S) end, probeTrees }, { name = "cp_trees" })
  end
  local steps = {
    function(T, S) return K.apiExit(T, S) end,
    findTree,
    K.placeStep(function(S)
      local tr = S.tree
      local p = tr.c + tr.d * (tr.r + 0.6)
      return v(p.x, tr.ground, p.z), tr.d
    end),
    function(T, S)
      S.t0 = S.t0 or os.clock()
      if os.clock() - S.t0 < 1.0 then return "wait" end
      local c = K.camPos()
      local p = api().getPosition()
      local tr = S.tree
      local camD, treeD = flat(c, p), flat(tr.c, p)
      local chest = p + v(0, 1.2, 0)
      local okb, blk = pcall(function() return PHYS:CollideMask(chest, c, 2, 8) end)
      local blocked = okb and blk ~= nil
      T.log("SHOT cpt_cam")
      T.log("camera %.2f m from the ped, the tree %.2f m; a banger ray from the chest to the camera hits: %s (camProps %s) | %s",
            camD, treeD, tostring(blocked), tostring(H.modCfg.camProps), K.fwText())
      local inBound = flat(c, tr.c) < tr.r * math.max(0, 1 - (c.y - tr.c.y + 1.5) / 4)  -- (the cone narrows to ~0.4 m at 3 m)
      if H.modCfg.camProps ~= false then
        T.log("RESULT %s the tree kept out of the camera's view of the ped: a banger ray from the chest to the camera clear: %s, camera %.2f m from the trunk (bound %.2f m at the ground), inside the bound: %s",
              okf(not blocked and not inBound), tostring(not blocked), flat(c, tr.c), tr.r, tostring(inBound))
      else
        T.log("RESULT ok control (camProps off): camera %.2f m, tree %.2f m, the tree between: %s", camD, treeD, tostring(blocked))
      end
      return 1.0
    end,
  }
  return K.machine(steps, { name = "cp_trees" })
end

-------------------------------------------------------------------------------
-- cp_pier_ledge
-------------------------------------------------------------------------------
-- The stray pier refusal (play-fixes-5 run -235130: the car at (-645.59,
-- -1.83, -824.68) facing (0.07, -1), no road under it, every side refused,
-- behind "wall at 3.2 m"). Made-up car matrices round that spot (along its
-- heading -1.0..+1.5 m, across -0.6..+0.6 m, the centre -2.1..-1.3 high,
-- headings +-6 degrees) are given to the mod's own world.exitSpot with
-- exitLedge on and off; only those with no road under the car count (a
-- ray 1 m over to 4 m under its centre: the case the fix is for). Per
-- height band: how many, refused with exitLedge off / on, and each way out
-- found with it on is checked: a ray at knee height (0.8 m over the spot's
-- ground) from over the car's centre to the spot is clear both ways, and
-- the spot is 0.3 m+ over the bay. RESULT FAIL when exitLedge on refuses
-- a matrix whose pier top is within 0.5 m over the car's centre, or a way
-- out found with it on goes through the pier's face.
local function world() return require("scripts/ModtownMadness/world") end

local function cpPierLedge()
  local steps = {
    function(T, S)
      if Level.Name ~= "sf" then T.log("RESULT FAIL cp_pier_ledge is sf only (the pier)"); return "stop" end
      local c0, f0 = v(-645.59, -1.83, -824.68), v(0.07, 0, -1.0)
      local l = math.sqrt(f0.x ^ 2 + f0.z ^ 2)
      f0 = v(f0.x / l, 0, f0.z / l)
      local r0 = v(-f0.z, 0, f0.x)
      local cfg = H.modCfg
      if not S.cands then
        S.cands, S.ci, S.bands, S.bad, S.n = {}, 0, {}, {}, 0
        for a = -10, 15 do
          for b = -2, 2 do
            for hy = -21, -13 do
              for ang = -6, 6, 6 do S.cands[#S.cands + 1] = { a = a, b = b, hy = hy, ang = ang } end
            end
          end
        end
      end
      local bands, bad = S.bands, S.bad
      for _ = 1, 40 do
        S.ci = S.ci + 1
        local cd = S.cands[S.ci]
        if not cd then break end
        local c = c0 + f0 * (cd.a * 0.1) + r0 * (cd.b * 0.25)
        c = v(c.x, cd.hy * 0.1, c.z)
        local an = math.rad(cd.ang)
        local f = v(f0.x * math.cos(an) - f0.z * math.sin(an), 0, f0.x * math.sin(an) + f0.z * math.cos(an))
        local under = PHYS:Collide(c + v(0, 1.0, 0), c - v(0, 4, 0))
        if not under then
          S.n = S.n + 1
          local rr = v(-f.z, 0, f.x)
          local m = Matrix34(rr.x, 0, rr.z, 0, 1, 0, -f.x, 0, -f.z, c.x, c.y, c.z)
          -- the pier's top behind the car (3.2 m back)
          local bk = c + f * -3.2
          local tg = PHYS:Collide(v(bk.x, 1.0, bk.z), v(bk.x, -3.0, bk.z))
          local rise = tg and (tg.Point.y - c.y) or -9
          local key = rise < 0 and "pier top under the centre" or (rise <= 0.5 and "pier top 0-0.5 m over" or (rise <= 0.6 and "0.5-0.6 m over" or "over 0.6 m"))
          local B = bands[key] or { n = 0, offRef = 0, onRef = 0, offWall = 0, onWall = 0, sides = {} }
          bands[key] = B
          B.n = B.n + 1
          cfg.exitLedge = false
          local s0, _, refused0 = world().exitSpot(m)
          cfg.exitLedge = true
          local s1, side1, refused1 = world().exitSpot(m)
          -- (the bug: the pier's top behind refused as a wall; other refusals
          -- are the water check: the spot or 0.6 m round it at the lip)
          local wall0 = tostring(refused0):find("behind: wall", 1, true) ~= nil
          local wall1 = tostring(refused1):find("behind: wall", 1, true) ~= nil
          if wall0 then B.offWall = B.offWall + 1 end
          if wall1 then B.onWall = B.onWall + 1 end
          if not s0 then B.offRef = B.offRef + 1 end
          if not s1 then
            B.onRef = B.onRef + 1
            if wall1 and rise >= 0 and rise <= 0.5 and #bad < 5 then
              bad[#bad + 1] = string.format("refused at %s rise %.2f: %s", vs(c), rise, tostring(refused1))
            end
            if S.whyN == nil then S.whyN = 0 end
            if S.whyN < 3 then S.whyN = S.whyN + 1; T.log("  e.g. refused with it on at %s rise %.2f: %s", vs(c), rise, tostring(refused1)) end
          else
            B.sides[side1] = (B.sides[side1] or 0) + 1
            -- the way out: knee height over the spot's ground, from over the car's centre
            local k0 = v(c.x, s1.y + 0.8, c.z)
            local k1 = v(s1.x, s1.y + 0.8, s1.z)
            if PHYS:Collide(k0, k1) or PHYS:Collide(k1, k0) then
              if #bad < 10 then bad[#bad + 1] = string.format("through a face: car %s -> %s (%s)", vs(c), vs(s1), side1) end
            end
          end
        end
      end
      if S.cands[S.ci + 1] then return "wait" end
      local n = S.n
      for key, B in pairs(bands) do
        local parts = {}
        for s, k in pairs(B.sides) do parts[#parts + 1] = string.format("%s %d", s, k) end
        T.log("%s: %d matrices, refused with exitLedge off %d (behind a 'wall' %d), on %d (behind a 'wall' %d); out with it on: %s", key, B.n, B.offRef,
              B.offWall, B.onRef, B.onWall, table.concat(parts, ", "))
      end
      for _, s in ipairs(bad) do T.log("  %s", s) end
      local low = bands["pier top 0-0.5 m over"]
      T.log("RESULT %s exits from a car slightly under the pier's top (%d matrices with no road under the car; %d with the top 0-0.5 m over its centre): behind refused as a wall with exitLedge off %d, on %d; ways out through a face: %d",
            okf(n > 0 and low ~= nil and low.offWall > 0 and low.onWall == 0 and #bad == 0), n, low and low.n or 0, low and low.offWall or -1,
            low and low.onWall or -1, #bad)
      return nil
    end,
  }
  return K.machine(steps, { name = "cp_pier_ledge" })
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  K = require("scripts/ModtownAutotest/playfixes5").kit
  scenarios.cp_back_wall = cpBackWall()
  scenarios.cp_trees = cpTrees()
  scenarios.cp_pier_ledge = cpPierLedge()
end

return P
