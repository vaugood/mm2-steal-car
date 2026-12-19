-------------------------------------------------------------------------------
-- Modtown Madness 2 autotest: play-test 25 fixes (play-fixes-5 branch,
-- 2026-12-17): walls on foot, the on-foot camera by walls, getting out by
-- the water, the HUD after the water message. Registered from main.lua.
-- Real keys throughout (KEYS lines); the ped is put in place with the api.
--
-- The wall scenarios find their own wall near the open road the run
-- starts on (both cities): a face at least 16 m long and straight (rays
-- 2 m out from it meet it within 0.08 m), level ground in front of it,
-- nothing between it and 1.0 m out (no pillars), the player's car 4 m+
-- away. pf5_corner also needs the wall's end: an outside corner (the face
-- stops and the building's side runs back from it) or an inside corner (a
-- block standing 0.5 m+ out of the face, its side meeting the face). All
-- rays are a few metres at most.
--
--   pf5_wall [to=<angle>]
--       Run (UP+SPACE, 2.0 s) at the wall at <angle> degrees to it (default
--       20; 75+ counts as head-on). Every frame: the body's distance to the
--       wall's plane, the camera's (and whether the ped is in its sight).
--       RESULT FAIL when the body came nearer the plane than pedRadius -
--       0.05, the camera was behind the plane or lost sight of the ped,
--       and (under 75) the ped got less than 7 m along the wall (stopped
--       dead) / (75+) it slid more than 1 m along it or didn't reach it.
--       cfg=footWall:false,camWall:false is the control (the old walk and
--       camera). Shot pfw_run.
--   pf5_corner [to=outside|inside]
--       outside: run past the building's corner from beside its side face
--       (2.5 m past the end, 0.8 m behind the front) to 1.5 m in front of
--       the face 3 m back, so the body clips the corner (its centre passes
--       0.25 m in front of it, pedRadius 0.35): RESULT FAIL
--       when the body got nearer the building than pedRadius - 0.05 (or
--       inside it) or the ped didn't get 1.5 m past the corner along the
--       front (stuck on the corner). inside: (1) along the face at 15
--       degrees into the corner: slides, then stops at the side face; (2)
--       straight into the corner on the bisector: stops. RESULT FAIL when
--       the body got nearer either face than pedRadius - 0.05, or (1)
--       didn't slide to within 1 m of the side face, or either went on
--       through. Shots pfo_run / pfi_slide, pfi_bisect.
--   pf5_cam [to=wall|corner]
--       The ped 0.5 m from the wall (corner: in the inside corner, 0.6 m
--       from both faces): LEFT held 2.5 s standing, RIGHT held 2.5 s, then
--       run along the wall with LEFT / RIGHT taps for 2 s. Every frame the
--       camera: its distance to the wall's plane (both planes at a corner),
--       rays 0.2 m round it, and whether it sees the look point. RESULT
--       FAIL on any frame with the camera behind a plane, a wall within 0.2
--       m of it, or the ped out of its sight. Shots pfc_away (facing away
--       from the wall: the camera's way is into it), pfc_run.
--   pf5_exit_water [to=one|both]
--       sf pier: spots are searched with the mod's own world.exitSpot (a
--       made-up car matrix every 1.5 m and 45 degrees round the pier's
--       end). one: a car whose left or right is over the water and the
--       other side dry; the car is put there, settles, real E: RESULT FAIL
--       unless the ped got out on the dry side and is alive 4 s later (shot
--       pfx_one). both: a spot with no dry side (none found on sf's pier:
--       its end, left and right water, behind dry; forced with
--       exitMaxStep -1 so every side is refused and the last resort, the
--       old left spot, is checked and wet; logged as forced): real E: RESULT FAIL
--       unless the car stays occupied and the HUD says so (shot pfx_both).
--   pf5_water_hud [to=car|foot]
--       The pier's end as pt25_pier_hud to=0.8: the car's origin dips under
--       the bay's level and the game's message moves the HUD's lines up.
--       Shots every second for 6 s (pfh_<n>: when the game's message goes),
--       then car: stays in 3 s more; foot: real E at 1.5 s, on foot to the
--       end. RESULT FAIL unless the mod saw a dip and its HUD fix ran by the
--       end (shot pfh_end: line 2 at the bottom). cfg=waterHudWatch:false
--       is the control.
--   pf5_props
--       The camera's pull-in and props (camProps): a lamp post or sign near
--       the start (a PHYS:CollideMask banger ray stops short of the plain
--       one), the ped 1.6 m in front of it facing away; RESULT FAIL when the
--       camera sits beyond the prop. cfg=camProps:false is the control.
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function okf(c) return c and "ok" or "FAIL" end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.2f, %.2f, %.2f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function fdot(a, b) return a.x * b.x + a.z * b.z end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function deg(r) return r * 180 / math.pi end

local function quiet()
  local c = H.modCfg
  c.carJobFirstDelay = 999
  c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
  c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
  c.bustTime, c.escapeTime = 999, 999
  c.payoffCopRange = 0
end

local function camPos()
  local ok, p = pcall(function() return Player.CamView.CurrentCamera:GetMatrix():GetRow(3) end)
  return ok and p or nil
end

-- a tiny step machine: steps = { function(T, S) -> nil (next) | "wait" | seconds | "stop" }
local function machine(steps, opts)
  local S = { k = 1, wait = 0 }
  opts = opts or {}
  return {
    gameBegins = function(T)
      persist().useFile(false)
      quiet()
      if opts.begins then opts.begins(T, S) end
      return false
    end,
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { from = 60, to = 1e9, each = function(T)
        if opts.each then opts.each(T, S) end
        if S.quit then return end
        if os.clock() < S.wait then return end
        local f = steps[S.k]
        if not f then S.quit = true; T.log("%s: done", opts.name); T.quit(); return end
        local ok, r = pcall(f, T, S)
        if not ok then T.log("RESULT FAIL %s: step %d error: %s", opts.name, S.k, tostring(r)); r = "stop" end
        if r == "wait" then return end
        if r == "stop" then S.quit = true; T.log("KEYS release"); T.quit(); return end
        S.k = S.k + 1
        if type(r) == "number" then S.wait = os.clock() + r end
      end },
    { at = 1e9, done = true },
  }
end

-- out of the car with the api (no shot), once it stands still
local function apiExit(T, S)
  S.exitFrom = S.exitFrom or os.clock()
  if not api().isOnFoot() then
    if os.clock() - S.exitFrom > 6 then T.log("RESULT FAIL set-up: couldn't get out"); return "stop" end
    if T.carSpeed() > 0.3 then return "wait" end
    api().exitCar()
    if not api().isOnFoot() then return "wait" end
  end
  return nil
end

-------------------------------------------------------------------------------
-- finding a wall
-------------------------------------------------------------------------------
local function wallHit(o, d, len)
  local hit = PHYS:Collide(o, o + d * len)
  if not hit or not hit.Normal or math.abs(hit.Normal.y) > 0.2 then return nil end
  local n = hit.Normal
  local l = math.sqrt(n.x * n.x + n.z * n.z)
  return hit, v(n.x / l, 0, n.z / l), hit.NormalizedDistance * len
end

-- level ground at `p` near height y0 (nil: none, or a step)
local function groundAt(p, y0, tol)
  local hit = PHYS:Collide(v(p.x, y0 + 1.5, p.z), v(p.x, y0 - 2.0, p.z))
  if not hit or (hit.Normal and hit.Normal.y < 0.9) then return nil end
  if math.abs(hit.Point.y - y0) > (tol or 0.3) then return nil end
  return hit.Point.y
end

local HALF = 8

-- a straight wall at hit point W (1 m over the ground y0), normal n?
local function straight(W, n, y0)
  local t = v(n.z, 0, -n.x)
  for s = -HALF, HALF do
    local o = W + n * 2 + t * s
    local hit, nn, d = wallHit(o, n * -1.0, 3)
    if not hit or math.abs(d - 2) > 0.08 or fdot(nn, n) < 0.97 then return false end
    if not groundAt(W + n * 0.6 + t * s, y0) or not groundAt(W + n * 1.8 + t * s, y0) then return false end
  end
  for _, out in ipairs({ 0.45, 1.0 }) do
    for s = -HALF, HALF - 2, 2 do
      if PHYS:Collide(W + n * out + t * s, W + n * out + t * (s + 2)) then return false end
      if PHYS:Collide(W + n * out + t * (s + 2), W + n * out + t * s) then return false end
    end
  end
  local car = Player.Car.Instance:GetMatrix():GetRow(3)
  for s = -HALF, HALF, 2 do
    if flat(car, W + n * 1.0 + t * s) < 4 then return false end
  end
  return true
end

-- the wall's end beyond s = HALF on side sg (+1 / -1): { kind = "outside", s = <end> } /
-- { kind = "inside", s = <the side face> } / nil
local function wallEnd(W, n, y0, sg)
  local t = v(n.z, 0, -n.x) * sg
  local s = HALF
  while s < HALF + 20 do
    s = s + 0.25
    local hit, nn, d = wallHit(W + n * 2 + t * s, n * -1.0, 3)
    if not hit or d > 2.5 then
      -- the face stops: open for 1.5 m on, the building's side runs back from the end
      local sEnd = s - 0.25
      for k = 0.25, 1.5, 0.25 do
        local h2, _, d2 = wallHit(W + n * 2 + t * (s + k), n * -1.0, 3)
        if h2 and d2 <= 2.5 then return nil, "outside: not open past the end" end
      end
      if not groundAt(W + n * 1.0 + t * (sEnd + 1.5), y0) then return nil, "outside: no ground past the end" end
      local S0 = W + t * (sEnd + 2.5) - n * 0.8
      if not groundAt(S0, y0) then return nil, "outside: no ground beside the side face" end
      local hs, ns, ds = wallHit(S0 + v(0, 0, 0), t * -1.0, 4.0)
      if not hs or fdot(ns, t) < 0.85 or ds < 1.5 or ds > 3.5 then return nil, "outside: no side face" end
      if PHYS:Collide(S0, S0 + t * -1.0 * (ds - 0.3)) then return nil, "outside: something before the side face" end
      -- a sharp corner: the side face is there right behind the front too
      local h3, n3, d3 = wallHit(W + t * (sEnd + 2.5) - n * 0.25, t * -1.0, 4.0)
      if not h3 or fdot(n3, t) < 0.85 or math.abs(d3 - ds) > 0.1 then return nil, "outside: not a sharp corner" end
      -- (the corner: where the side face is, within the last 0.25 m of the front)
      local corner = sEnd + 2.5 - ds
      if corner < sEnd - 0.3 or corner > sEnd + 0.6 then return nil, "outside: side face not at the end" end
      return { kind = "outside", s = corner, sg = sg, faceEnd = sEnd }
    end
    if math.abs(d - 2) > 0.15 then
      if d < 1.5 then
        -- a block standing out of the face: its side meets the face
        local o = W + n * 0.6 + t * (s - 1.5)
        local hs, ns, ds = wallHit(o, t, 3)
        if hs and fdot(ns, t) < -0.9 and ds > 1.0 and ds < 2.0 and groundAt(o, y0) then
          return { kind = "inside", s = s - 1.5 + ds, sg = sg }
        end
        return nil, "inside: no side face"
      end
      if d < 1.85 then return nil, "the face steps out a little" end
      -- (stepping back under 0.5 m: a doorway, a recess; on to the end)
    end
    if not groundAt(W + n * 0.8 + t * s, y0, 0.6) then return nil, "no ground along it" end
  end
  return nil, "no end within 20 m"
end

-- incremental search round S.start: S.wall = { W, n, t, y0, e = <end> }
local function searchWall(T, S, need)
  if not S.grid then
    S.grid, S.gi, S.tested, S.straights = {}, 0, 0, 0
    -- round the start, then (sf) the shop fronts of play-test 25
    local origins = { S.start }
    if Level.Name == "sf" then origins[#origins + 1] = v(-400, 16.9, -652) end
    for _, o in ipairs(origins) do
      for r = 0, 90, 3 do
        local n = math.max(1, math.floor(r * 0.7))
        for k = 0, n - 1 do
          local a = 2 * math.pi * k / n
          S.grid[#S.grid + 1] = o + v(math.sin(a) * r, 0, math.cos(a) * r)
        end
      end
    end
  end
  for _ = 1, 6 do
    S.gi = S.gi + 1
    local q = S.grid[S.gi]
    if not q then return false end
    local hit = PHYS:Collide(v(q.x, q.y + 3, q.z), v(q.x, q.y - 3, q.z))
    if hit and hit.Normal and hit.Normal.y > 0.9 then
      local y0 = hit.Point.y
      local o = v(q.x, y0 + 1.0, q.z)
      for k = 0, 7 do
        local a = k * math.pi / 4
        local wh, n = wallHit(o, v(math.sin(a), 0, math.cos(a)), 6)
        if wh then
          local W = v(wh.Point.x, y0 + 1.0, wh.Point.z)
          S.tested = S.tested + 1
          if straight(W, n, y0) then
            S.straights = S.straights + 1
            local e = nil
            if need then
              for _, sg in ipairs({ 1, -1 }) do
                local r, why = wallEnd(W, n, y0, sg)
                if r and r.kind == need then e = r; break end
                why = why or (r and r.kind .. " corner") or "?"
                S.endWhy = S.endWhy or {}
                S.endWhy[why] = (S.endWhy[why] or 0) + 1
              end
            end
            if not need or e then
              S.wall = { W = W, n = n, t = v(n.z, 0, -n.x), y0 = y0, e = e }
              T.log("wall found at %s normal (%.2f, %.2f), ground %.2f, %d m straight%s (%d tried)", vs(W), n.x, n.z, y0, 2 * HALF,
                    e and string.format("; %s corner at s %.2f (side %d)", e.kind, e.s, e.sg) or "", S.tested)
              return true
            end
          end
        end
      end
    end
  end
  return nil
end

local function findStep(need)
  return function(T, S)
    if not S.start then local p = api().getPosition(); S.start = v(p.x, p.y, p.z); S.searchAt = os.clock() end
    local r = searchWall(T, S, need)
    if r == true then return nil end
    if r == false then
      local parts = {}
      for k, n in pairs(S.endWhy or {}) do parts[#parts + 1] = string.format("%s %d", k, n) end
      T.log("wall ends seen: %s", table.concat(parts, ", "))
      T.log("RESULT FAIL set-up: no straight wall%s within 90 m of %s (%d walls tried, %d straight)", need and (" with an " .. need .. " corner") or "",
            vs(S.start), S.tested, S.straights)
      return "stop"
    end
    return "wait"
  end
end

-- the wall frame: s along t, perp out along n (from W at the feet)
local function frame(S, p)
  local w = S.wall
  local d = p - w.W
  return fdot(d, w.t), fdot(d, w.n)
end

local function at(S, s, perp)
  local w = S.wall
  local p = w.W + w.t * s + w.n * perp
  return v(p.x, w.y0, p.z)
end

local function headingOf(u) return math.atan(u.x, u.z) end

-------------------------------------------------------------------------------
-- sampling the ped and the camera each frame
-------------------------------------------------------------------------------
local function newRec() return { n = 0, minBody = 99, minCam = 99, camLost = 0, camNear = 0, minCamGap = 99, crossed = 0 } end

-- `bodyDist(p)`: the body's distance to the building(s) (negative inside),
-- `camDist(c)` the camera's
local function sample(S, rec, bodyDist, camDist)
  local a = api()
  local p = a.getPosition()
  local c = camPos()
  if not p or not c then return end
  rec.n = rec.n + 1
  local b = bodyDist(p)
  if b < rec.minBody then rec.minBody, rec.minBodyAt = b, vs(p) end
  local h = v(0, H.modCfg.wallCheckHeight or 1.0, 0)
  if rec.last and PHYS:Collide(rec.last + h, p + h) then rec.crossed = rec.crossed + 1 end
  rec.last = v(p.x, p.y, p.z)
  local cd = camDist(c)
  if cd < rec.minCam then rec.minCam, rec.minCamAt = cd, vs(c) end
  -- (cam-polish) the real camera against where the mod's updateCamera put
  -- the orbit camera (main.lua M.orbitAim, written every on-foot frame,
  -- walls code on or off): the orbit camera doesn't always do as told (it
  -- won't come nearer its target than ~0.5 m). Measured against this
  -- frame's and last frame's spot (which of the two the drawn camera
  -- follows depends on the order the mods update in); the nearer counts.
  local oka, aim = pcall(function() return a.orbit() end)
  if oka and aim and aim.cam then
    local q = aim.cam
    local dd = math.sqrt((c.x - q.x) ^ 2 + (c.y - q.y) ^ 2 + (c.z - q.z) ^ 2)
    local q0 = rec.lastAim
    if q0 then dd = math.min(dd, math.sqrt((c.x - q0.x) ^ 2 + (c.y - q0.y) ^ 2 + (c.z - q0.z) ^ 2)) end
    rec.offN = (rec.offN or 0) + 1
    if dd > (rec.maxOff or 0) then rec.maxOff, rec.maxOffAt = dd, string.format("real %s mod %s", vs(c), vs(q)) end
    rec.lastAim = v(q.x, q.y, q.z)
  end
  local look = p + v(0, H.modCfg.camLookHeight or 1.2, 0)
  if PHYS:Collide(look, c) or PHYS:Collide(c, look) then
    rec.camLost = rec.camLost + 1
    rec.camLostAt = rec.camLostAt or string.format("cam %s ped %s", vs(c), vs(p))
  end
  for k = 0, 5 do
    local an = k * math.pi / 3
    local hit = PHYS:Collide(c, c + v(math.sin(an), 0, math.cos(an)) * 0.2)
    if hit then
      local g = hit.NormalizedDistance * 0.2
      rec.camNear = rec.camNear + 1
      if g < rec.minCamGap then rec.minCamGap = g end
      if not rec.nearLogged then
        rec.nearLogged = true
        local nn = hit.Normal
        T.log("a wall %.2f m from the camera at %s: hit %s normal (%.2f, %.2f, %.2f), ped %s", g, vs(c), vs(hit.Point), nn.x, nn.y, nn.z, vs(p))
      end
      break
    end
  end
end

local function recText(rec)
  return string.format("%d frames: body min %.2f m from the wall%s, crossed a face %d; camera min %.2f m%s, lost sight %d%s, a wall within 0.2 m %d; real camera off the mod's orbit spot by up to %.2f m over %d frames (%s)",
                       rec.n, rec.minBody, rec.minBodyAt and (" at " .. rec.minBodyAt) or "", rec.crossed, rec.minCam,
                       rec.minCamAt and (" at " .. rec.minCamAt) or "", rec.camLost, rec.camLostAt and (" (" .. rec.camLostAt .. ")") or "",
                       rec.camNear, rec.maxOff or 0, rec.offN or 0, rec.maxOffAt or "-")
end

local function fwText()
  local ok, st = pcall(function() return api().footWall().stats() end)
  if not ok or not st then return "footwall: -" end
  return string.format("footwall: slides %d stops %d corners %d pushes %d (max %.2f) sweeps %d | camera pulls %d pushes %d lifts %d props %d trees %d swung %d high %d",
                       st.slides, st.stops, st.corners, st.pushes, st.maxPush, st.sweeps, st.camPulls, st.camPushes, st.camLifts or 0, st.camProps,
                       st.camTrees or 0, st.camSwung or 0, st.camHigh or 0)
end

-- place the ped at `p` facing `u`, stand 0.8 s (placed again each frame meanwhile)
local function placeStep(getPlace)
  return function(T, S)
    local p, u = getPlace(S)
    S.placeUntil = S.placeUntil or (os.clock() + 0.8)
    api().placePed(p, headingOf(u))
    if os.clock() < S.placeUntil then return "wait" end
    S.placeUntil = nil
    T.log("ped placed at %s facing (%.2f, %.2f)", vs(p), u.x, u.z)
    return nil
  end
end

local function bodyToPlane(S) return function(p) local _, perp = frame(S, p); return perp end end
local function camToPlane(S) return function(c) local _, perp = frame(S, c); return perp end end

-------------------------------------------------------------------------------
-- pf5_wall
-------------------------------------------------------------------------------
local function wallAngle() return tonumber(to()) or 20 end

local function pfWall()
  local R = 0.35
  local steps = {
    function(T, S) return apiExit(T, S) end,
    findStep(nil),
    placeStep(function(S)
      local A = math.rad(wallAngle())
      local w = S.wall
      local u = w.t * math.cos(A) - w.n * math.sin(A)
      if wallAngle() >= 75 then return at(S, 0, 2.5), u end
      local perp = math.min(2.5, math.max(0.7, R + 3 * math.tan(A)))
      return at(S, -6, perp), u
    end),
    function(T, S)
      S.s0 = frame(S, api().getPosition())
      S.rec = newRec()
      S.runAt = os.clock()
      T.log("KEYS down UP"); T.log("KEYS down SPACE")
      return nil
    end,
    function(T, S)
      sample(S, S.rec, bodyToPlane(S), camToPlane(S))
      local t = os.clock() - S.runAt
      if t > 1.2 and not S.shot then S.shot = true; T.log("SHOT pfw_run") end
      if t < 2.0 then return "wait" end
      T.log("KEYS release")
      local p = api().getPosition()
      local s1, perp1 = frame(S, p)
      local A = wallAngle()
      local rec = S.rec
      local along = s1 - S.s0
      T.log("angle %d: along the wall %.2f m, ended %.2f m from it at %s | %s", A, along, perp1, vs(p), recText(rec))
      T.log("%s", fwText())
      local bodyOk = rec.minBody >= R - 0.05 and rec.crossed == 0
      T.log("RESULT %s the body kept out of the wall: closest %.2f m (pedRadius %.2f), crossed %d", okf(bodyOk), rec.minBody,
            H.modCfg.pedRadius or -1, rec.crossed)
      if A >= 75 then
        T.log("RESULT %s head-on at %d degrees: stopped at the wall (%.2f m along it, %.2f m from it)", okf(math.abs(along) < 1.0 and perp1 < 1.0),
              A, along, perp1)
      else
        T.log("RESULT %s at %d degrees the ped slid along the wall: %.2f m along it in 2 s (7+ wanted)", okf(along >= 7), A, along)
      end
      T.log("RESULT %s the camera stayed out of the wall and saw the ped: closest %.2f m from its plane, lost sight on %d of %d frames",
            okf(rec.minCam >= 0.1 and rec.camLost == 0), rec.minCam, rec.camLost, rec.n)
      return 1.0
    end,
  }
  return machine(steps, { name = "pf5_wall" })
end

-------------------------------------------------------------------------------
-- pf5_corner
-------------------------------------------------------------------------------
-- distance to the building at an outside corner (end at s = e.s on side sg; negative: inside)
local function outsideDist(S)
  return function(p)
    -- the front face up to where its scan stopped (faceEnd), the side face
    -- at the corner (e.s, measured from beside it; can be a little past
    -- faceEnd: a notch) running back from the front
    local s, perp = frame(S, p)
    local e = S.wall.e
    local ss = s * e.sg
    if perp < 0 and ss < e.s then return -math.min(-perp, e.s - ss) end  -- inside
    local fe = math.min(e.faceEnd or e.s, e.s)
    local dFront = (ss <= fe) and math.abs(perp) or math.sqrt((ss - fe) ^ 2 + perp * perp)
    local dSide = (perp <= 0) and math.abs(ss - e.s) or math.sqrt((ss - e.s) ^ 2 + perp * perp)
    return math.min(dFront, dSide)
  end
end

-- the nearer of the two faces at an inside corner (side face at s = e.s on side sg)
local function insideDist(S)
  return function(p)
    local s, perp = frame(S, p)
    local e = S.wall.e
    return math.min(perp, e.s - s * e.sg)
  end
end

local function cornerRun(T, S, label, secs, dist, after)
  if not S.runAt then
    S.rec = newRec()
    S.runAt = os.clock()
    S.from = api().getPosition()
    T.log("KEYS down UP"); T.log("KEYS down SPACE")
    return "wait"
  end
  sample(S, S.rec, dist, dist)
  local t = os.clock() - S.runAt
  if t > secs * 0.6 and not S.shot then S.shot = true; T.log("SHOT %s", label) end
  if t < secs then return "wait" end
  T.log("KEYS release")
  local p = api().getPosition()
  local s1, perp1 = frame(S, p)
  T.log("%s: ran %.2f m to %s (s %.2f, %.2f m out) | %s", label, flat(S.from, p), vs(p), s1, perp1, recText(S.rec))
  local okw, ws = pcall(function() return api().footWall().walls() end)
  if okw and ws then
    for i, w in ipairs(ws) do
      local ws1, wp = frame(S, w.p)
      T.log("  wall %d the mod sees: point %s (s %.2f, %.2f out) normal (%.2f, %.2f) = (%.2f along t, %.2f along n)", i, vs(w.p), ws1, wp,
            w.n.x, w.n.z, fdot(w.n, S.wall.t), fdot(w.n, S.wall.n))
    end
  end
  T.log("%s", fwText())
  after(T, S, s1, perp1)
  S.runAt, S.shot = nil, nil
  return 1.0
end

local function pfCorner()
  local R = 0.35
  local kind = (to() == "inside") and "inside" or "outside"
  local steps = {
    function(T, S) return apiExit(T, S) end,
    findStep(kind),
  }
  if kind == "outside" then
    steps[#steps + 1] = placeStep(function(S)
      local e = S.wall.e
      local p = at(S, (e.s + 2.5) * e.sg, -0.8)
      local q = at(S, (e.s - 3) * e.sg, 1.5)
      local u = q - p
      local l = math.sqrt(u.x * u.x + u.z * u.z)
      return p, v(u.x / l, 0, u.z / l)
    end)
    steps[#steps + 1] = function(T, S)
      return cornerRun(T, S, "pfo_run", 1.6, outsideDist(S), function(T, S, s1, perp1)
        local e = S.wall.e
        local rec = S.rec
        T.log("RESULT %s outside corner: the body kept out of the building (closest %.2f m, crossed %d)",
              okf(rec.minBody >= R - 0.05 and rec.crossed == 0), rec.minBody, rec.crossed)
        local past = e.s - s1 * e.sg
        T.log("RESULT %s outside corner: the ped went round it, %.2f m past the corner along the front (1.5+ wanted)",
              okf(past >= 1.5 and perp1 > 0), past)
        T.log("RESULT %s outside corner: the camera saw the ped (lost %d of %d frames, closest %.2f m)", okf(rec.camLost == 0 and rec.minCam >= 0.1),
              rec.camLost, rec.n, rec.minCam)
      end)
    end
  else
    -- (1) along the face at 15 degrees into the corner
    steps[#steps + 1] = placeStep(function(S)
      local e, w = S.wall.e, S.wall
      local A = math.rad(15)
      local u = w.t * (math.cos(A) * e.sg) - w.n * math.sin(A)
      return at(S, (e.s - 7) * e.sg, 1.2), u
    end)
    steps[#steps + 1] = function(T, S)
      return cornerRun(T, S, "pfi_slide", 2.0, insideDist(S), function(T, S, s1, perp1)
        local e = S.wall.e
        local rec = S.rec
        local toSide = e.s - s1 * e.sg
        T.log("RESULT %s inside corner, 15 degrees: kept out of both faces (closest %.2f m, crossed %d)",
              okf(rec.minBody >= R - 0.05 and rec.crossed == 0), rec.minBody, rec.crossed)
        T.log("RESULT %s inside corner, 15 degrees: slid into the corner and stopped (%.2f m from the side face, %.2f m from the front)",
              okf(toSide <= 1.0 and toSide >= R - 0.05 and perp1 >= R - 0.05), toSide, perp1)
      end)
    end
    -- (2) on the bisector
    steps[#steps + 1] = placeStep(function(S)
      local e, w = S.wall.e, S.wall
      local p = at(S, (e.s - 2.5) * e.sg, 2.5)
      local u = w.t * e.sg - w.n
      local l = math.sqrt(u.x * u.x + u.z * u.z)
      return p, v(u.x / l, 0, u.z / l)
    end)
    steps[#steps + 1] = function(T, S)
      return cornerRun(T, S, "pfi_bisect", 1.5, insideDist(S), function(T, S, s1, perp1)
        local e = S.wall.e
        local rec = S.rec
        local toSide = e.s - s1 * e.sg
        T.log("RESULT %s inside corner, straight in: stopped clear of both faces (%.2f m from the side, %.2f m from the front; closest %.2f, crossed %d)",
              okf(rec.minBody >= R - 0.05 and rec.crossed == 0 and toSide < 1.2 and perp1 < 1.2), toSide, perp1, rec.minBody, rec.crossed)
      end)
    end
  end
  return machine(steps, { name = "pf5_corner" })
end

-------------------------------------------------------------------------------
-- pf5_cam
-------------------------------------------------------------------------------
local function pfCam()
  local corner = to() == "corner"
  local steps = {
    function(T, S) return apiExit(T, S) end,
    findStep(corner and "inside" or nil),
    placeStep(function(S)
      local w = S.wall
      if corner then
        local e = w.e
        return at(S, (e.s - 0.6) * e.sg, 0.6), w.t * e.sg
      end
      return at(S, 0, 0.5), w.t
    end),
  }
  local camDist = function(S)
    return function(c)
      local _, perp = frame(S, c)
      if corner then local s = frame(S, c); return math.min(perp, S.wall.e.s - s * S.wall.e.sg) end
      return perp
    end
  end
  local function part(label, keys, secs)
    return function(T, S)
      if not S.partAt then
        S.partAt = os.clock()
        S.rec = S.rec or newRec()
        for _, k in ipairs(keys) do T.log("KEYS down %s", k) end
        return "wait"
      end
      local dist = camDist(S)
      sample(S, S.rec, dist, dist)
      -- facing away from the wall: the camera's way is into it
      local h = api().getHeading()
      local f = v(math.sin(h), 0, math.cos(h))
      if fdot(f, S.wall.n) > 0.9 and not S.shotAway then S.shotAway = true; T.log("SHOT pfc_away") end
      if label == "run" and os.clock() - S.partAt > 1.0 and not S.shotRun then S.shotRun = true; T.log("SHOT pfc_run") end
      if label == "run" then
        local k = math.floor((os.clock() - S.partAt) / 0.3)
        if k ~= S.tapK then
          S.tapK = k
          T.log("KEYS %s %s", (k % 2 == 0) and "down" or "up", (math.floor(k / 2) % 2 == 0) and "LEFT" or "RIGHT")
        end
      end
      if os.clock() - S.partAt < secs then return "wait" end
      T.log("KEYS release")
      S.partAt = nil
      T.log("%s: %s", label, recText(S.rec))
      return 0.5
    end
  end
  steps[#steps + 1] = part("turn left", { "LEFT" }, 2.5)
  steps[#steps + 1] = part("turn right", { "RIGHT" }, 2.5)
  steps[#steps + 1] = part("run", { "UP", "SPACE" }, 2.0)
  steps[#steps + 1] = function(T, S)
    local rec = S.rec
    T.log("%s", fwText())
    T.log("RESULT %s camera by the %s while turning and running: %d frames, closest %.2f m from the plane(s), lost sight of the ped on %d, a wall within 0.2 m on %d",
          okf(rec.minCam >= 0.1 and rec.camLost == 0 and rec.camNear == 0), corner and "inside corner" or "wall", rec.n, rec.minCam, rec.camLost, rec.camNear)
    T.log("RESULT %s the body kept out of the wall(s): closest %.2f m, crossed %d", okf(rec.minBody >= 0.3 and rec.crossed == 0), rec.minBody, rec.crossed)
    return nil
  end
  return machine(steps, { name = "pf5_cam" })
end

-------------------------------------------------------------------------------
-- pf5_exit_water
-------------------------------------------------------------------------------
local PIER = v(-646.0, -1.6, -822.0)
local PIER_FWD = v(0.07, 0, -0.99)

local function carMatrix(c, f)
  local r = v(-f.z, 0, f.x)
  return Matrix34(r.x, 0, r.z, 0, 1, 0, -f.x, 0, -f.z, c.x, c.y, c.z)
end

local function world() return require("scripts/ModtownMadness/world") end

local function exitSearch(T, S, want)
  if not S.cands then
    S.cands, S.ci, S.tried = {}, 0, {}
    local l = math.sqrt(PIER_FWD.x ^ 2 + PIER_FWD.z ^ 2)
    local f0 = v(PIER_FWD.x / l, 0, PIER_FWD.z / l)
    local r0 = v(-f0.z, 0, f0.x)
    for a = -12, 12 do
      for b = -16, 6 do
        for h = 0, 7 do S.cands[#S.cands + 1] = { p = PIER + r0 * (a * 1.5) + f0 * (b * 1.5), h = h * math.pi / 4 } end
      end
    end
  end
  for _ = 1, 25 do
    S.ci = S.ci + 1
    local c = S.cands[S.ci]
    if not c then return false end
    local g = PHYS:Collide(c.p + v(0, 3, 0), c.p - v(0, 2, 0))
    if g and (g.Point.y > -1.6 or want == "both") and g.Normal and g.Normal.y > 0.95 then
      local f = v(math.sin(c.h), 0, math.cos(c.h))
      local pos = v(c.p.x, g.Point.y + 0.5, c.p.z)
      local function judge(p, fw)
        local spot, side, refused = world().exitSpot(carMatrix(p, fw))
        refused = refused or ""
        if want == "both" then return spot == nil, side, refused end
        return (side == "right" and refused:find("left: water", 1, true) ~= nil) or (side == "left" and refused:find("right: water", 1, true) ~= nil),
               side, refused
      end
      local good, side, refused = judge(pos, f)
      -- (the same a little off: the car settles when it's put down)
      if good and not S.tried[S.ci] then
        local r = v(-f.z, 0, f.x)
        for _, o in ipairs({ { 0.15, 0 }, { -0.15, 0 }, { 0, 0.15 }, { 0, -0.15 }, { 0, 0, 0.05 }, { 0, 0, -0.05 } }) do
          local a = c.h + (o[3] or 0)
          local ok2, side2 = judge(pos + r * o[1] + f * o[2], v(math.sin(a), 0, math.cos(a)))
          if not ok2 or side2 ~= side then good = false; break end
        end
      end
      if good and not S.tried[S.ci] then
        S.tried[S.ci] = true
        S.found = { pos = pos, f = f, side = side, refused = refused }
        T.log("spot for '%s': car at %s facing (%.2f, %.2f): %s (refused %s) (%d tried)", want, vs(pos), f.x, f.z, tostring(side), refused, S.ci)
        return true
      end
    end
  end
  return nil
end

local function pfExitWater()
  local want = (to() == "both") and "both" or "one"
  local steps = {
    function(T, S)
      if Level.Name ~= "sf" then T.log("RESULT FAIL pf5_exit_water is sf only (the pier)"); return "stop" end
      local r = exitSearch(T, S, want)
      if r == true then return nil end
      if r == false then
        if want == "both" then
          -- none on the pier: the pier's end with a big margin (forced)
          -- (the pier's end: left and right are water, ahead no ground,
          -- behind the dry pier; exitMaxStep -1 refuses that too, so the
          -- last resort, the old left spot, is checked: water)
          H.modCfg.exitMaxStep = -1
          S.forced = true
          S.found = { pos = v(-645.93, -1.58, -824.66), f = PIER_FWD }
          T.log("no spot without a dry side round the pier (%d tried): forced, the pier's end with exitMaxStep -1 (every side refused, the left one is water)", S.ci)
          return nil
        end
        T.log("RESULT FAIL set-up: no spot with water on one side only (%d tried)", S.ci)
        return "stop"
      end
      return "wait"
    end,
    function(T, S)
      local l = math.sqrt(S.found.f.x ^ 2 + S.found.f.z ^ 2)
      H.CJ.placeCar(S.found.pos, v(S.found.f.x / l, 0, S.found.f.z / l))
      T.log("car put at %s", vs(S.found.pos))
      return 2.5
    end,
    function(T, S)
      if T.carSpeed() > 0.3 then S.settle = (S.settle or 0) + 1; if S.settle < 200 then return "wait" end end
      local m = Player.Car.Instance:GetMatrix()
      local spot, side, refused = world().exitSpot(m)
      T.log("settled at %s: the mod would get out %s (%s; refused %s)", vs(m:GetRow(3)), spot and vs(spot) or "nowhere", tostring(side), tostring(refused))
      local still = (want == "both" and spot == nil) or (want == "one" and side == S.found.side and tostring(refused):find("water", 1, true) ~= nil)
      if not still and not S.forced then
        S.retries = (S.retries or 0) + 1
        if S.retries > 5 then T.log("RESULT FAIL set-up: the car never settled where the search wanted it"); return "stop" end
        T.log("not as searched after settling: the next spot (retry %d)", S.retries)
        S.settle = nil
        S.k = 0
        return nil
      end
      S.expectSide = side
      S.water0 = api().exitInfo().water or 0
      T.log("KEYS tap E")
      S.eAt = os.clock()
      return nil
    end,
    function(T, S)
      local t = os.clock() - S.eAt
      local a = api()
      if want == "both" then
        if t > 1.0 and not S.shot then S.shot = true; T.log("SHOT pfx_both") end
        if t < 2.0 then return "wait" end
        local info = a.exitInfo()
        local hl = a.hudLine()
        local line = hl and hl.cur and hl.cur.text or "-"
        T.log("RESULT %s water on both sides%s: still in the car %s, refusals %d, HUD line 1 '%s' (%s)", okf(not a.isOnFoot() and (info.water or 0) > S.water0),
              S.forced and " (forced)" or "", tostring(not a.isOnFoot()), (info.water or 0) - S.water0, line, tostring(info.refused))
        return 1.0
      end
      if t > 2.0 and not S.shot then S.shot = true; T.log("SHOT pfx_one") end
      if a.isOnFoot() and not S.outAt then local q = a.getPosition(); S.outAt = v(q.x, q.y, q.z) end
      if a.getHealth() <= 0 and not S.dead then S.dead = string.format("dead %.1f s after E", t) end
      if t < 4.0 then return "wait" end
      local info = a.exitInfo()
      local d = world().waterDepth(a.getPosition())
      T.log("RESULT %s water on one side: got out %s at %s (%s), %s, water over the feet %s", okf(a.isOnFoot() and not S.dead and info.side == S.found.side),
            tostring(info.side), vs(S.outAt), tostring(info.refused), S.dead or "alive", d and string.format("%.2f m", d) or "none")
      return 1.0
    end,
  }
  return machine(steps, { name = "pf5_exit_water" })
end

-------------------------------------------------------------------------------
-- pf5_water_hud
-------------------------------------------------------------------------------
local function pfWaterHud()
  local foot = to() == "foot"
  local steps = {
    function(T, S)
      if Level.Name ~= "sf" then T.log("RESULT FAIL pf5_water_hud is sf only (the pier)"); return "stop" end
      local dir = v(0.07, 0, -0.99)
      local l = math.sqrt(dir.x * dir.x + dir.z * dir.z)
      dir = v(dir.x / l, 0, dir.z / l)
      H.CJ.placeCar(v(-645.97, -1.58, -824.16) + dir * 0.8, dir)
      S.at, S.n = os.clock(), 0
      S.ws0 = { entered = api().carWaterStats().entered, fixed = api().carWaterStats().hudFixed }
      return nil
    end,
    function(T, S)
      local t = os.clock() - S.at
      local ws = api().carWaterStats()
      local hl = api().hudLine()
      if not S.nextLog or t >= S.nextLog then
        S.nextLog = t + 0.25
        local m = Player.Car.Instance:GetMatrix()
        T.log("+%.2f s car %s on foot %s | water: entered %d hudTimed %d hudFixed %d | hud pos %s", t, vs(m:GetRow(3)), tostring(api().isOnFoot()),
              ws.entered, ws.hudTimed or 0, ws.hudFixed, hl and tostring(hl.pos) or "?")
        if api().isOnFoot() then
          local oka, aim = pcall(function() return api().orbit() end)
          local okx, isX = pcall(function() return Player.CamView:IsCurrentCamera(Player.XCam) end)
          T.log("   ped %s camera %s (%s) | mod's orbit spot %s", vs(api().getPosition()), vs(camPos()), (okx and isX) and "XCam" or "other",
                (oka and aim and aim.cam) and vs(aim.cam) or "-")
        end
      end
      if t >= S.n + 1 and S.n < 6 then S.n = S.n + 1; T.log("SHOT pfh_%d", S.n) end
      if foot and t > 1.5 and not S.e then S.e = true; T.log("KEYS tap E") end
      if t < 9.5 then return "wait" end
      T.log("SHOT pfh_end")
      local entered, fixed = ws.entered - S.ws0.entered, ws.hudFixed - S.ws0.fixed
      T.log("RESULT %s the HUD lines put back after the water message (%s): dips seen %d, HUD fixes %d, resets %d%s", okf(entered > 0 and fixed > 0),
            foot and "on foot" or "in the car", entered, fixed, ws.resets,
            ws.resets > 0 and " (the game reset the car: the old after-reset fix ran, not a test of waterHudWatch)" or "")
      if foot then
        -- (the hook's water handler puts the car's camera back ~4.9 s after
        -- the dip; the mod used to take that for change-view: first person)
        local cd = flat(camPos(), api().getPosition())
        T.log("RESULT %s the on-foot camera behind the ped after the water handler: %.2f m from it (2+ wanted; waterCamKeep %s)",
              okf(cd > 2.0), cd, tostring(H.modCfg.waterCamKeep))
      end
      return 1.0
    end,
  }
  -- (a car order, so HUD line 2 shows its route: where the lines are)
  return machine(steps, { name = "pf5_water_hud", begins = function() H.modCfg.carJobFirstDelay = 1.0 end })
end

-------------------------------------------------------------------------------
-- pf5_props
-------------------------------------------------------------------------------
-- Props for the camera's pull-in (camProps): rays 8 m long at 1.0-2.0 m
-- round the start, every 10 degrees, with PHYS:Collide and with
-- PHYS:CollideMask(.., 2, 8) (bangers, not vehicles); the props are where
-- the mask's ray stops 0.3 m+ short of the plain one. The ped is put 1.6 m
-- in front of the nearest such prop facing away from it, so the orbit
-- camera's way runs through it; 1 s later shot pfp_cam, the camera's
-- distance and whether the prop is between the camera and the ped. RESULT
-- FAIL (camProps on) when the camera sits beyond the prop.
local function pfProps()
  local steps = {
    function(T, S) return apiExit(T, S) end,
    function(T, S)
      -- origins on a 5 m grid 60 m round the start (on the ground), 6 m
      -- rays at 1.5 m, 12 ways; 12 origins a frame
      if not S.grid then
        local p0 = api().getPosition()
        S.grid, S.gi, S.count, S.p0 = {}, 1, 0, p0
        for dx = -60, 60, 5 do for dz = -60, 60, 5 do S.grid[#S.grid + 1] = v(p0.x + dx, p0.y, p0.z + dz) end end
      end
      for _ = 1, 12 do
        local q = S.grid[S.gi]
        if not q then break end
        S.gi = S.gi + 1
        local g = PHYS:Collide(q + v(0, 6, 0), q - v(0, 6, 0))
        if g and g.Normal.y > 0.7 then
          local o = g.Point + v(0, 1.5, 0)
          for k = 0, 11 do
            local a = k * math.pi / 6
            local dir = v(math.sin(a), 0, math.cos(a))
            local e = o + dir * 6
            local ok, m = pcall(function() return PHYS:CollideMask(o, e, 2, 8) end)
            local c = PHYS:Collide(o, e)
            local dm = ok and m and m.NormalizedDistance * 6 or nil
            local dc = c and c.NormalizedDistance * 6 or 6
            -- (2 m+ off, open ground behind where the ped goes)
            if dm and dm < dc - 0.3 and dm > 2.0 and not PHYS:Collide(o, o - dir * 3) then
              S.count = S.count + 1
              local d0 = flat(m.Point, S.p0)
              if not S.prop or d0 < S.prop.d0 then S.prop = { d0 = d0, p = m.Point, dir = dir } end
            end
          end
        end
      end
      if S.grid[S.gi] then return "wait" end
      T.log("props round %s: %d rays stopped by a banger before the city%s", vs(S.p0), S.count,
            S.prop and string.format("; nearest the start at %s", vs(S.prop.p)) or "")
      if not S.prop then T.log("RESULT FAIL set-up: no prop within 60 m of the start"); return "stop" end
      return nil
    end,
    placeStep(function(S)
      local q = S.prop.p
      local u = S.prop.dir * -1.0  -- facing away from the prop (it was ahead of the start)
      local p = v(q.x, 0, q.z) + u * 1.6
      local g = PHYS:Collide(v(p.x, q.y + 2, p.z), v(p.x, q.y - 4, p.z))
      return v(p.x, g and g.Point.y or q.y - 1, p.z), u
    end),
    function(T, S)
      S.t0 = S.t0 or os.clock()
      if os.clock() - S.t0 < 1.0 then return "wait" end
      local c = camPos()
      local p = api().getPosition()
      local q = S.prop.p
      local camD, propD = flat(c, p), flat(q, p)
      T.log("SHOT pfp_cam")
      T.log("camera %.2f m from the ped, the prop %.2f m (camProps %s) | %s", camD, propD, tostring(H.modCfg.camProps), fwText())
      -- (cam-polish: the camera may swing past the prop instead of pulling
      -- in: then a banger ray from the ped's chest to it must be clear)
      local chest = p + v(0, H.modCfg.camLookHeight or 1.2, 0)
      local okB, hitB = pcall(function() return PHYS:CollideMask(chest, c, 2, 8) end)
      local clear = not (okB and hitB)
      if H.modCfg.camProps ~= false then
        T.log("RESULT %s the camera stayed on the ped's side of the prop or saw past it (%.2f m against %.2f m; banger ray chest to camera clear: %s)",
              okf(camD < propD or clear), camD, propD, tostring(clear))
      else
        T.log("RESULT ok control (camProps off): camera %.2f m, prop %.2f m", camD, propD)
      end
      return 1.0
    end,
  }
  return machine(steps, { name = "pf5_props" })
end

-- (cam-polish) the wall finder and the step machine, for campolish.lua
P.kit = {
  machine = machine, apiExit = apiExit, findStep = findStep, placeStep = placeStep, frame = frame, at = at,
  camPos = camPos, newRec = newRec, sample = sample, recText = recText, fwText = fwText, headingOf = headingOf,
}

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pf5_wall = pfWall()
  scenarios.pf5_corner = pfCorner()
  scenarios.pf5_cam = pfCam()
  scenarios.pf5_exit_water = pfExitWater()
  scenarios.pf5_water_hud = pfWaterHud()
  scenarios.pf5_props = pfProps()
end

return P
