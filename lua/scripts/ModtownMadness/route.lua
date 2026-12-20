-- Modtown Madness 2: turn-by-turn guidance to a job's destination
-- (job-routes branch).
--
-- jobs.lua and the jobs (taxi.lua, delivery.lua, getaway.lua) build HUD
-- line 2 with Rt.place(target, pre, label): with jobRoutes on it reads
-- "Left in 80 m - drop-off 640 m" (the next turn on the shortest legal way
-- along the roads, then the distance along that way), "Turn round - ..."
-- when the way starts behind you, or the old "Drop-off 80 m ahead right"
-- once no turn is left (or when you're off the roads); with it off the old
-- text, straight-line distance and direction word. Every text is cut to
-- fit (jobLineMax: line 2 wraps past ~40 characters): the label goes first.
--
-- How: one backwards Dijkstra per destination (roads.tree: every node's
-- distance and next step to it, one-way streets counted), cached; then
-- each refresh only places the car on its road (roads.from, a 40 m grid)
-- and walks the steps, so leaving the route needs no new search: the next
-- refresh simply routes from where you are (counted and logged as a
-- reroute when the way no longer goes through the junctions planned).
-- Turns are read off the roads' directions at each junction: under
-- jobRouteStraight degrees is straight on (not said, unless another road
-- there is nearly as straight: "Keep left / right"), over jobRouteSharp
-- "Sharp left / right"; with several roads off to the same side the most
-- turned is "Sharp", the least "Slight"; a junction of just two roads is
-- a bend (not said).
--
-- polish-release: in a junction (past your road's stop line) the way on
-- is said from the way you face, not from which road R.from guessed you
-- were on ("Left now", "Turn round" only when the way on is behind you);
-- play-test 22: not once you're jobRoutePastCentre m past its centre
-- (driven straight through, "Right now" stayed until the junction's whole
-- area was behind you, ~20 m). A new instruction waits jobRouteHold s before it
-- replaces the one shown (no flicker standing in a junction), and "in 80
-- m" runs to the junction's entry, where your road ends (jobRouteStopLine),
-- not its centre.
--
-- The next turn is also drawn on the HUD map (jobRouteMapIcon), a triangle
-- pointing the way to go, from jobs.renderMap.

local Rt = {}
local roads = require("scripts/ModtownMadness/roads")
local hudline = require("scripts/ModtownMadness/hudline")

local cfg, log, H
local S = nil

local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function on() return cfg and cfg.jobRoutes ~= false end

local function key(p) return string.format("%d,%d,%d", math.floor(p.x * 2), math.floor(p.y), math.floor(p.z * 2)) end

-- the way you face: the car's heading when you drive, the ped's own on foot
-- (foot-polish: it was the camera's. Thought to swing behind the ped after
-- a turn and flip the word standing still, play-test 23 p26 / p27; measured,
-- the camera's matrix faces the heading within 0.02 s of stopping, and the
-- flips were the hold and line 2's two jobs. Read directly now, so no
-- camera (free, look-back) changes it; jobRouteFootHeading false: the
-- camera's, the old way)
local function heading()
  local ok, f = pcall(function()
    local m
    if H.onFoot and H.onFoot() then
      if cfg.jobRouteFootHeading ~= false and H.footFwd then return H.footFwd() end
      m = Player.CamView.CurrentCamera:GetMatrix()
    else m = Player.Car.Instance:GetMatrix() end
    local back = m:GetRow(2)
    return v(-back.x, 0, -back.z)
  end)
  if not ok or not f then return nil end
  local l = math.sqrt(f.x * f.x + f.z * f.z)
  if l < 1e-4 then return nil end
  return v(f.x / l, 0, f.z / l)
end

-- the tree of ways to `target` (cached: a few destinations at a time, e.g.
-- a getaway offer and the car order taking turns on line 2)
local function treeFor(target)
  local k = key(target)
  local c = S.trees[k]
  if c then c.used = S.t return c.T end
  local Tr = roads.tree(target)
  S.trees[k] = { T = Tr, used = S.t }
  S.stats.trees = S.stats.trees + 1
  if Tr then
    log("route: way to %.0f, %.0f planned (%d junctions reached, %.1f ms%s)", target.x, target.z, Tr.reached, Tr.ms,
        Tr.oneWay and "" or ", one-way streets ignored")
  else
    log("route: no road near %.0f, %.0f", target.x, target.z)
  end
  local n, oldest, ok = 0, nil, nil
  for kk, e in pairs(S.trees) do
    n = n + 1
    if not oldest or e.used < oldest then oldest, ok = e.used, kk end
  end
  if n > (cfg.jobRouteCache or 6) and ok then S.trees[ok] = nil end
  return Tr
end

-------------------------------------------------------------------------------
-- turns
-------------------------------------------------------------------------------
-- the way you're going arriving at `node` along edge e, and leaving it along out entry o
local function inDir(e, node)
  local d = node == e.b and e.outB or e.outA
  return v(-d.x, 0, -d.z)
end
local function outDir(o) return o.fromA and o.e.outA or o.e.outB end
-- angle from a to b, + to the right (MM2: the right of a heading f is (-f.z, f.x))
local function turnAngle(a, b)
  return math.atan(b.x * -a.z + b.z * a.x, a.x * b.x + a.z * b.z)
end

-- what to say at `node`, arriving along edge eIn and leaving along o: a
-- word, or nil (straight on, or a bend of the road); and the angle.
-- Several roads off to the same side (London has junctions of 8): the most
-- turned, if over 100 degrees, is "Sharp right", the least, if under 75,
-- "Slight right", else "Right" (the one nearest 90 degrees); a single one
-- "Right" ("Sharp right" past jobRouteSharp).
--
-- ind: the way you face instead of eIn's own end (you're in the junction
-- already, R.from's road is a toss-up there): no "U-turn" then, but "Turn
-- round" past jobRouteBehind degrees, and the roads behind you don't count.
local function turnWord(node, eIn, o, ind)
  local inJ = ind ~= nil
  ind = ind or inDir(eIn, node)
  local ang = turnAngle(ind, outDir(o))
  local behind = math.rad(cfg.jobRouteBehind or 150)
  if inJ then
    if math.abs(ang) > behind then return "Turn round", ang end
  elseif o.e == eIn then return "U-turn", ang end
  -- (another road there to compare with: not the one you came by, not behind you)
  local function other(x)
    if x == o then return false end
    if inJ then return math.abs(turnAngle(ind, outDir(x))) <= behind end
    return x.e ~= eIn
  end
  -- just this road going on: a bend
  if #node.out <= 2 then return nil, ang end
  local straight = math.rad(cfg.jobRouteStraight or 30)
  local a = math.abs(ang)
  if a < straight then
    -- another road there nearly as straight: say which one
    for _, x in ipairs(node.out) do
      if other(x) then
        local ax = turnAngle(ind, outDir(x))
        if math.abs(ax) < straight + math.rad(10) then
          return ang < ax and "Keep left" or "Keep right", ang
        end
      end
    end
    return nil, ang
  end
  local side = ang > 0 and "right" or "left"
  -- the other roads off to that side: more / less turned than ours
  local more, less = 0, 0
  for _, x in ipairs(node.out) do
    if other(x) then
      local ax = turnAngle(ind, outDir(x))
      if (ax > 0) == (ang > 0) and math.abs(ax) >= straight then
        if math.abs(ax) > a then more = more + 1 else less = less + 1 end
      end
    end
  end
  if more == 0 and (a > math.rad(cfg.jobRouteSharp or 130) or (less > 0 and a > math.rad(100))) then return "Sharp " .. side, ang end
  if less == 0 and more > 0 and a < math.rad(75) then return "Slight " .. side, ang end
  return side == "right" and "Right" or "Left", ang
end

-- In a junction: past the end of the road R.from put you on, between its
-- stop line and the junction's centre (or a few metres round it). Standing
-- there the road you're "on" and which way it runs are a toss-up, and the
-- line took turns between "Turn round" and "Left now" (job-routes' open
-- item): the junction's node, or nil.
-- fwd: the way you face; past the centre by jobRoutePastCentre m, going
-- away from it, you're not in it any more (play-test 22).
local function inJunction(at, here, fwd)
  local e, slack = at.e, cfg.jobRouteInJunction
  if slack == false then return nil end
  slack = tonumber(slack) or 3
  local past = tonumber(cfg.jobRoutePastCentre)
  local function leaving(c, d)
    return past and fwd and d > past and ((c.x - here.x) * fwd.x + (c.z - here.z) * fwd.z) < 0
  end
  local best, bd = nil, nil
  if at.s <= 1.0 then
    local d = flat(here, e.a.c)
    if d <= e.ea + slack and not leaving(e.a.c, d) then best, bd = e.a, d end
  end
  if at.s >= e.len - 1.0 then
    local d = flat(here, e.b.c)
    if d <= e.eb + slack and (not bd or d < bd) and not leaving(e.b.c, d) then best = e.b end
  end
  return best
end

-- the out entry from `node` along edge e
local function outAlong(node, e)
  for _, o in ipairs(node.out) do
    if o.e == e and o.from == node then return o end
  end
  return nil
end

-------------------------------------------------------------------------------
-- guidance
-------------------------------------------------------------------------------
-- From where you are to target: { word, turnDist, turnAt (Vector3),
-- turnOut (flat unit), total, back, nodes = { ids }, junctions = { {
-- node, word, dist, ang } }, edge }, or nil (no road / off the roads).
local function compute(target, here)
  local t0 = os.clock()
  local Tr = treeFor(target)
  if not Tr then return nil end
  local fwd = heading()
  local t1 = os.clock()
  local r = roads.from(Tr, here, fwd, cfg.jobRouteUturn or 60, S.lastEdge, cfg.jobRouteKeep or 4,
                       cfg.jobRouteWrongWay ~= true and (cfg.jobRouteLegalSnap or 8))
  S.tFrom = os.clock()
  if not r then return nil end
  S.lastEdge = r.at.e
  if r.at.off > (cfg.jobRouteOffRoad or 40) then return nil end
  -- in a junction: the way on from it, said from the way you face
  local jn = fwd and inJunction(r.at, here, fwd) or nil
  local jInd, usedJ = nil, false
  if jn and Tr.D[jn.id] then
    usedJ = true
    local steps, node, guard = {}, jn, 0
    while guard < 200 do
      guard = guard + 1
      local st = Tr.nxt[node.id]
      if st == nil or st == "goal" then break end
      steps[#steps + 1] = st
      node = st.to
    end
    r = { at = r.at, total = Tr.D[jn.id] + flat(here, jn.c), back = false, wrong = false, steps = steps,
          first = { node = jn, dist = 0 } }
    jInd = fwd
    S.stats.inJunction = S.stats.inJunction + 1
  end
  local g = { total = r.total, back = r.back, wrong = r.wrong, nodes = {}, junctions = {}, edge = r.at.e.id, off = r.at.off,
              key = key(target) }
  if r.first then
    local node, eIn, d = r.first.node, r.at.e, r.first.dist
    local stopLine = cfg.jobRouteStopLine ~= false
    local function at(o)
      local w, ang = turnWord(node, eIn, o, jInd)
      jInd = nil
      -- (d runs to the junction's centre; its entry, where the road you're
      -- on ends, is the hop from there to the centre short of it: 15-80 m)
      local entry = math.max(0, d - (node == eIn.b and eIn.eb or eIn.ea))
      g.nodes[#g.nodes + 1] = node.id
      g.junctions[#g.junctions + 1] = { node = node.id, word = w, dist = d, entry = entry, ang = ang, out = o.e.id }
      if w and not g.word then
        g.word, g.turnDist, g.turnAt, g.turnOut, g.turnNode = w, stopLine and entry or d, node.c, outDir(o), node.id
        if w == "Turn round" then g.back = true end
      end
    end
    for _, s in ipairs(r.steps) do
      at(s)
      d = d + s.w
      eIn, node = s.e, s.to
    end
    -- the last junction: into the destination's road
    local o = outAlong(node, Tr.lq.e)
    if o then at(o) else g.nodes[#g.nodes + 1] = node.id end
  end
  if g.back then g.word, g.turnDist, g.turnAt, g.turnOut = "Turn round", 0, nil, nil end
  -- facing across your road (a spawn, a kerb, a car park): the junction's
  -- word, said from the road's way, pointed somewhere else (the
  -- play-test: "Left now" for a turn behind you, flipping in 2 m). First
  -- onto the road: "Left now" / "Right now" from the way you face.
  -- (past 107 degrees roads.from calls it "back": "Turn round" above)
  local across = cfg.jobRouteAcross
  if across ~= false and not usedJ and not g.back and fwd and r.way then
    local ang = turnAngle(fwd, r.way)
    if math.abs(ang) > math.rad(tonumber(across) or 45) then
      g.word = ang > 0 and "Right" or "Left"
      g.turnDist, g.turnAt, g.turnOut, g.turnNode = 0, nil, r.way, "road"
      g.across = true
    end
  end
  g.inJunction, g.fwd = usedJ, fwd
  local ms = (os.clock() - t0) * 1000
  if ms > 20 and S.stats.slow < 5 then
    -- (a slow one: where the time went; a Lua GC step lands in any of them)
    S.stats.slow = S.stats.slow + 1
    log("route: slow guide %.0f ms (planning %.0f ms, placing %.0f ms, walking %.0f ms; %.0f KB Lua memory)", ms, (t1 - t0) * 1000,
        (S.tFrom - t1) * 1000, (os.clock() - S.tFrom) * 1000, collectgarbage("count"))
  end
  S.stats.calls = S.stats.calls + 1
  S.stats.ms = S.stats.ms + ms
  S.stats.maxMs = math.max(S.stats.maxMs, ms)
  return g
end

-- An instruction is "side@junction" ("left@40", "round@-", "none": off the roads).
-- A new one replaces the one shown only once it has been the answer for
-- jobRouteHold s: standing in a junction, which road you're on and which
-- way you face are a toss-up, and the line flickered between "Turn round"
-- and "Left now" at a job's start. At once, though, when you've passed the
-- junction the shown one named (it's no longer on the way and you've moved
-- jobRouteHoldMove m since it was shown), or jumped (a respawn, a test's
-- teleport: jobRouteHoldJump m between two guides).
-- (by side: "Right" and "Sharp right" at the same junction are one; in a
-- junction the word follows your heading and swung between them)
local function sideKey(w)
  if not w then return "on" end
  local l = w:lower()
  if l:find("round") or l:find("u%-turn") then return "round" end
  return l:find("left") and "left" or (l:find("right") and "right" or l)
end
local function sigOf(g) return g and (sideKey(g.word) .. "@" .. tostring(g.turnNode or "-")) or "none" end
local function onWay(g, node)
  for _, id in ipairs(g.nodes) do if id == node then return true end end
  return false
end
local function steady(k, g, here)
  local hold = cfg.jobRouteHold or 2.0
  local sig = sigOf(g)
  local st = S.steady[k]
  if not st or hold <= 0 or flat(here, st.here) > (cfg.jobRouteHoldJump or 20) then
    S.steady[k] = { sig = sig, g = g, here = here, shownAt = here }
    return g
  end
  st.here = here
  if sig == st.sig then
    -- (the same turn: keep the word it was given)
    if g and st.g and g.word ~= st.g.word then g.word = st.g.word end
    st.g, st.cand = g, nil
    return g
  end
  local passed = st.g and st.g.turnNode and g and not g.back and not onWay(g, st.g.turnNode)
                 and flat(here, st.shownAt) > (cfg.jobRouteHoldMove or 8)
  -- (play-test 22) the turn shown is behind you: you drove past it. The
  -- new way may well lead back through it ("Turn round"), so the rule
  -- above didn't see it: "Right now" stayed 2 s+, ~40 m at speed.
  local behindM = tonumber(cfg.jobRoutePassed)
  if not passed and behindM and st.g and st.g.turnAt and g and g.fwd and flat(here, st.shownAt) > (cfg.jobRouteHoldMove or 8) then
    local tx, tz = st.g.turnAt.x - here.x, st.g.turnAt.z - here.z
    local d = math.sqrt(tx * tx + tz * tz)
    if d > behindM and (tx * g.fwd.x + tz * g.fwd.z) < d * math.cos(math.rad(110)) then
      passed = true
      S.stats.passedBehind = (S.stats.passedBehind or 0) + 1
    end
  end
  -- (play-test 24) "Right now" onto the road you're on, kept 2 s after you
  -- reversed round so that it's now to the left (77 degrees): a word onto
  -- your road on the opposite side to the new one goes at once (across
  -- jobRouteAcross either way: a real 90 degrees+ swing, not a flicker)
  local flip = cfg.jobRouteHoldFlip ~= false and st.g and g and st.g.turnNode == "road" and g.turnNode == "road"
               and sideKey(st.g.word) ~= sideKey(g.word)
  if flip then S.stats.flipped = (S.stats.flipped or 0) + 1 end
  if st.cand ~= sig then st.cand, st.candAt = sig, S.t end
  if passed or flip or S.t - st.candAt >= hold then
    if not passed then S.stats.waited = S.stats.waited + 1 end
    S.steady[k] = { sig = sig, g = g, here = here, shownAt = here }
    return g
  end
  if not st.counted or st.counted ~= sig then
    st.counted = sig
    S.stats.held = S.stats.held + 1
    if S.stats.held <= 20 then log("route: held '%s' over '%s' (%.1f m moved)", st.sig, sig, flat(here, st.shownAt)) end
  end
  return st.g
end

-- cached per destination for jobRouteRefresh s (the stars' line asks
-- every frame while you're wanted)
local function guide(target, here)
  local k = key(target)
  local c = S.guides[k]
  if c and S.t - c.at < (cfg.jobRouteRefresh or 0.25) then return c.g end
  local ok, g = pcall(compute, target, here)
  if not ok then
    if not S.err then S.err = tostring(g); log("route: error: %s", S.err) end
    g = nil
  end
  g = steady(k, g, here)
  S.guides[k] = { g = g, at = S.t }
  return g
end

-------------------------------------------------------------------------------
-- texts
-------------------------------------------------------------------------------
local function lowerFirst(s) return s:sub(1, 1):lower() .. s:sub(2) end

-- (play-fixes-6) the target within jobLineNearBack m and within
-- jobLineNearBackAngle degrees of the way you face, while the way says to
-- turn round
local function nearAhead(target, here, g)
  local near = tonumber(cfg.jobLineNearBack)
  if not near then return false end
  local straight = flat(here, target)
  if straight >= near then return false end
  -- (round 29) any turn whose way is far longer than the straight line
  -- ("Left now - getaway job 270 m" 35 m from the contact ahead) is the
  -- same wrong path as a "Turn round"
  local detour = tonumber(cfg.jobLineNearDetour)
  local long = detour and g.total and g.total > straight + detour
  if not (g.back or g.word == "Turn round" or g.word == "U-turn" or long) then return false end
  -- (play-fixes-7, play-test 29) close enough, whatever its side: a taxi's
  -- drop-off 13-16 m beside / behind the car read "Turn round - drop-off
  -- 20 / 25 / 30 / 35 m" (sf): the straight distance and side instead
  -- ("Drop-off 15 m left")
  local anySide = tonumber(cfg.jobLineNearSide)
  if anySide and straight < anySide then return true end
  local f = g.fwd or heading()
  if not f then return false end
  local dx, dz = target.x - here.x, target.z - here.z
  local l = math.sqrt(dx * dx + dz * dz)
  if l < 1 then return true end
  return (dx * f.x + dz * f.z) / l >= math.cos(math.rad(tonumber(cfg.jobLineNearBackAngle) or 100))
end

-- (play-fixes-6) the short form of a label (jobLineShortLabels), or nil
local function shortLabel(lab)
  if cfg.jobLineShortLabel == false or type(cfg.jobLineShortLabels) ~= "table" then return nil end
  local s = cfg.jobLineShortLabels[lab:lower()]
  if s and s ~= lab then return s end
  return nil
end
local function metres(d) return string.format("%d m", math.floor(d / 10 + 0.5) * 10) end
-- (pt27-fixes) the distance to the target: 5 m steps under jobLineFineBelow
local function metresTo(d)
  local fine = cfg.jobLineTrue ~= false and tonumber(cfg.jobLineFineBelow)
  if fine and d < fine then return string.format("%d m", math.floor(d / 5 + 0.5) * 5) end
  return metres(d)
end
-- (play-fixes-6: entries may be nil, skipped)
local function fit(maxLen, ...)
  local n, last = select("#", ...), nil
  for i = 1, n do
    local t = select(i, ...)
    if t then
      if #t <= maxLen then return t end
      last = t
    end
  end
  return last
end

-- HUD line 2 for a target: pre .. "Left in 80 m - " .. label .. " 640 m",
-- or pre .. label .. " 640 m ahead right" (no turn left, routes off, off the
-- roads). dirFn(p): the direction word. maxLen: the room on the line.
-- keep: a short form of pre that must stay on the line ("75%: " for
-- "Fragile 75%: ", jobLineKeepCargo): tried before any line without pre.
function Rt.place(target, pre, label, dirFn, maxLen, keep)
  maxLen = maxLen or hudline.lineMax(cfg.jobLineMax or 40)  -- (fewer with the small HUD map on)
  pre = pre or ""
  if keep == "" or pre == "" then keep = nil end
  local here = H.playerPos and H.playerPos()
  if not here or not target then return pre .. label end
  local g = (S and on()) and guide(target, here) or nil
  if S and S.forceGuide then g = S.forceGuide end  -- (tests: a made-up way)
  -- (play-fixes-6, play-test 27) near the target with it in front of you,
  -- the way's "Turn round" / "U-turn" isn't said (London: "Turn round -
  -- getaway job 280 m" with the contact 10-27 m ahead on your side; the
  -- road graph had the car on the other way's path): the straight
  -- distance and side instead
  if g and g.word and nearAhead(target, here, g) then
    g = nil
    if S then S.stats.nearBack = (S.stats.nearBack or 0) + 1 end
  end
  -- (pt27-fixes, play-test 27) the last stretch, with no junction turn
  -- left: the straight distance. The way along the road graph adds the
  -- car's and the target's offsets from the road's centre line (+10-25 m
  -- in London: a fare 35 m ahead read "50 m")
  local straight = flat(here, target)
  local trueNear = cfg.jobLineTrue ~= false and straight < (cfg.jobLineTrueNear or 60)
  local function total()
    if trueNear and (not g or not g.word or g.across) then
      if S then S.nearAt = S.t end
      return straight
    end
    return g and g.total or straight
  end
  local text
  if g and g.word then
    -- "Left in 80 m", "Left now", "Turn round"; shorter: "Left 80 m"
    local instr, short = g.word, g.word
    if g.word ~= "Turn round" then
      if g.turnDist < (cfg.jobRouteNow or 25) then instr, short = instr .. " now", short .. " now"
      else instr, short = instr .. " in " .. metres(g.turnDist), short .. " " .. metres(g.turnDist) end
    end
    local bare = short  -- (no room even so, the small HUD map on: the way without the car)
    if pre ~= "" then instr, short = lowerFirst(instr), lowerFirst(short) end
    local lab, dist = lowerFirst(label), metresTo(total())
    if cfg.jobLineKeepName ~= false and lab ~= "" then
      -- (play-test 24) a long order ("Ford Mustang Fastback: ") ran out of
      -- room down to the last one, "Turn round - 2040 m": neither the car
      -- nor the garage. The name stays: the pre goes first, then the
      -- total distance; the bare way only when even "Left 80 m - docks"
      -- doesn't fit
      -- (chase-fixes, play-test 26) after the wanted stars (26 characters
      -- left) that gave "Left 80 m - drop-off" and "Sharp right now -
      -- drop-off": no distance. jobLineKeepDist: before the distance goes,
      -- the turn word is cut: no "in 80 m" / "now", then "Sharp right" as
      -- "Right" ("Slight left" as "Left"), "Turn round" as "U-turn"
      local w1 = g.word
      local w2 = (w1:gsub("^Sharp (%a)", string.upper):gsub("^Slight (%a)", string.upper)):gsub("^Turn round$", "U-turn")
      local p1, p2 = w1, w2
      if pre ~= "" then p1, p2 = lowerFirst(w1), lowerFirst(w2) end
      local tail = " - " .. lab .. " " .. dist
      if cfg.jobLineKeepDist == false then p1, p2, w1, w2 = short, short, bare, bare end
      -- (play-fixes-6) the label's short form, before any line without it
      -- ("Keep right - drop 1570 m"; was "Keep right 260 m - 1570 m")
      local slab = shortLabel(lab)
      local stail = slab and (" - " .. slab .. " " .. dist) or nil
      local function sl(a, b) if slab then return a .. b end return nil end
      if keep then
        -- (loose-ends) the pre went first, and with "Fragile 75%: " the
        -- cargo's condition: "Keep left 50 m - drop-off 830 m". Its short
        -- form ("75%: ") stays on every line tried before the bare ones
        -- (pre .. p1 etc. are lower-case already: pre isn't "")
        text = fit(maxLen, pre .. instr .. tail, pre .. short .. tail, keep .. short .. tail,
                   pre .. p1 .. tail, keep .. p1 .. tail, pre .. p2 .. tail, keep .. p2 .. tail,
                   sl(keep .. p1, stail or ""), sl(keep .. p2, stail or ""),
                   pre .. short .. " - " .. lab, keep .. short .. " - " .. lab, keep .. p2 .. " - " .. lab,
                   sl(keep .. short .. " - ", slab or ""), sl(keep .. p2 .. " - ", slab or ""),
                   pre .. instr .. " - " .. dist, pre .. short .. " - " .. dist,
                   keep .. short .. " - " .. dist, keep .. p2 .. " - " .. dist,
                   bare .. tail, w1 .. tail, w2 .. tail, bare .. " - " .. lab, bare .. " - " .. dist)
      else
        text = fit(maxLen, pre .. instr .. tail, pre .. short .. tail, bare .. tail,
                   pre .. p1 .. tail, w1 .. tail, pre .. p2 .. tail, w2 .. tail,
                   sl(pre .. p1, stail or ""), sl(w1, stail or ""), sl(pre .. p2, stail or ""), sl(w2, stail or ""),
                   pre .. short .. " - " .. lab, bare .. " - " .. lab,
                   sl(pre .. short .. " - ", slab or ""), sl(bare .. " - ", slab or ""), sl(w2 .. " - ", slab or ""),
                   pre .. instr .. " - " .. dist, pre .. short .. " - " .. dist, bare .. " - " .. dist)
      end
    else
      text = fit(maxLen, pre .. instr .. " - " .. lab .. " " .. dist, pre .. short .. " - " .. lab .. " " .. dist,
                 pre .. instr .. " - " .. dist, pre .. short .. " - " .. dist, bare .. " - " .. dist)
    end
  else
    local d = total()
    local dir = dirFn and dirFn(target) or nil
    -- (to 10 m: the stars' line is redrawn whenever its text changes)
    local tail = metresTo(d) .. (dir and (" " .. dir) or "")
    if keep then
      text = fit(maxLen, pre .. label .. " " .. tail, pre .. tail, keep .. label .. " " .. tail, keep .. tail, label .. " " .. tail, tail)
    else
      text = fit(maxLen, pre .. label .. " " .. tail, pre .. tail, label .. " " .. tail, tail)
    end
  end
  if S then S.byText[text] = g or false end
  return text
end

-- jobs.lua: the text now on line 2 (its route is the one on the map; the
-- instructions given are logged and kept for tests)
function Rt.shown(text)
  if not S then return end
  local g = text and S.byText[text] or nil
  S.byText = {}
  S.shownGuide = g or nil
  if not g then return end
  -- a new instruction, or a new way
  local sig = tostring(g.word) .. "@" .. tostring(g.junctions[1] and g.junctions[1].node or -1)
  -- (per destination: line 2 can take turns between two)
  local firstNode = g.nodes[1]
  local rerouted = false
  local last = S.ways[g.key]
  if last and firstNode then
    local onWay = false
    for i = 1, math.min(3, #last) do if last[i] == firstNode then onWay = true end end
    if not onWay then
      rerouted = true
      S.stats.reroutes = S.stats.reroutes + 1
    end
  end
  if #g.nodes > 0 then S.ways[g.key] = g.nodes end
  if sig ~= S.lastSig or rerouted then
    S.lastSig = sig
    local h = { t = S.t, text = text, word = g.word, turnDist = g.turnDist, total = g.total, rerouted = rerouted, back = g.back }
    for _, j in ipairs(g.junctions) do if j.word then h.turnNode = j.node break end end
    S.history[#S.history + 1] = h
    if #S.history > 200 then table.remove(S.history, 1) end
    log("route: '%s'%s (next junctions %s)", text, rerouted and " (rerouted: left the way)" or "", Rt.junctionText(g, 4))
  end
  S.lastText = text
  -- the cost, now and then
  if S.t - S.statsAt >= (cfg.jobRouteLogEvery or 60) then
    S.statsAt = S.t
    local st = S.stats
    local rs = roads.stats()
    log("route: cost %d guides, %.2f ms average, %.2f ms worst; %d ways planned (%.1f ms average); %d reroutes",
        st.calls, st.calls > 0 and st.ms / st.calls or 0, st.maxMs, st.trees, rs.trees > 0 and rs.treeMs / rs.trees or 0, st.reroutes)
  end
end

function Rt.junctionText(g, n)
  local parts = {}
  for i = 1, math.min(n or 4, #g.junctions) do
    local j = g.junctions[i]
    parts[#parts + 1] = string.format("%d:%s@%.0f", j.node, j.word or "on", j.dist)
  end
  return table.concat(parts, " ")
end

-- the next turn of the shown route on the HUD map: position and the way
-- to go (nil: none)
function Rt.mapTurn()
  if not S or not on() or cfg.jobRouteMapIcon == false then return nil end
  local g = S.shownGuide
  if not g or not g.turnAt then return nil end
  return g.turnAt, g.turnOut
end

-------------------------------------------------------------------------------
-- module interface (jobs.lua)
-------------------------------------------------------------------------------
function Rt.init(config, logger, hooks)
  cfg, log, H = config, logger, hooks
  roads.configure({ oneWay = cfg.roadOneWay ~= false })
  S = { t = 0, trees = {}, guides = {}, byText = {}, history = {}, statsAt = 0, ways = {}, steady = {},
        stats = { calls = 0, ms = 0, maxMs = 0, trees = 0, reroutes = 0, mapDraws = 0, slow = 0, held = 0, waited = 0, inJunction = 0 } }
end
function Rt.update(dt) if S then S.t = S.t + dt end end
-- (pt27-fixes) a line in the last stretch was made within the last `within`
-- s (0: this frame; jobs.lua redraws it every jobLineNearRefresh s then)
function Rt.nearShown(within) return S ~= nil and S.nearAt ~= nil and S.t - S.nearAt <= (within or 0.5) end
function Rt.stop()
  if S and S.stats.calls > 0 then
    local st = S.stats
    log("route: level total %d guides, %.2f ms average, %.2f ms worst; %d ways planned; %d reroutes", st.calls, st.ms / st.calls,
        st.maxMs, st.trees, st.reroutes)
  end
  S = nil
end
function Rt.countDraw() if S then S.stats.mapDraws = S.stats.mapDraws + 1 end end

-- tests: the state, and a guide computed now for a point
function Rt.state()
  if not S then return nil end
  return { shown = S.shownGuide, history = S.history, stats = S.stats, lastText = S.lastText, err = S.err,
           shownSig = S.shownGuide and sigOf(S.shownGuide) or nil }
end
-- tests: the answer the guidance would give now, before the hold (nothing
-- shown or held is touched): { word, sig } or nil
function Rt.peek(target)
  if not S or not target or not H.playerPos() then return nil end
  local keep = S.lastEdge
  local ok, g = pcall(compute, target, H.playerPos())
  S.lastEdge = keep
  if not ok then return nil end
  return { word = g and g.word, sig = sigOf(g), fwd = g and g.fwd }
end
-- tests (play-fixes-6): every line built with this made-up way (nil: off)
function Rt.forceGuide(g) if S then S.forceGuide = g end end
function Rt.guideNow(target)
  if not S then return nil end
  S.guides[key(target)] = nil
  S.steady[key(target)] = nil
  return guide(target, H.playerPos())
end

return Rt
