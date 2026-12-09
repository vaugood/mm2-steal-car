-- Modtown Madness 2 autotest: moving the on-foot ped far (teleport-crash).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   foot_teleport [city=..] [to=<mode>[@x,z]]
--       get out (E) on the open road, then move the ped to a far spot
--       (sf: (-427, 1120), the spot that crashed sight_probe) and stay
--       there 10 s with screenshots. Modes:
--         far          api.placePed (the mod's own placement, as the
--                      respawn and the tests use it)
--         short        placePed 10 m along the road (control)
--         car          the car is moved there first, then E (no ped move)
--         probe        no ped move: one long vertical PHYS:Collide at the
--                      spot (y +800 .. -800)
--         probe_short  the same with a 15 m probe (control for probe)
--         probe<n>     a vertical probe of n m from 1.5 m above the spot
--                      (the mod's jump uses 31.5, the respawn 24)
--         raw          ped:SetPosition straight from the test (no mod code)
--         raw_nosnap   ped.SnapToGround = false first (control for raw)
--       @x,z picks another spot.
--
--   respawn_many [city=..] [to=<n>[_hooksnap]]
--       the real busted / wasted respawn (api.forceRespawn), n times
--       (default 6), alternating: the respawn anchors are swapped for one
--       next to the spot above (sf: the apron), then the city's own
--       anchors; after each respawn run 2 s (virtual input) and check the
--       ped is on foot, on the ground, at full health. FAILs on a respawn
--       that didn't happen or a ped off the ground. _hooksnap: the control
--       (the hook's snap, crashes in sf). Add `_hooksnap` to any mode (e.g.
--       far_hooksnap) for the control: config ownGroundSnap = false, the
--       hook's own ground snap as before the fix (crashes at the sf spot).
--
--   foot_ground [city=..] [to=<max slope>]
--       is the on-foot ped's feet on the ground on slopes and kerbs? (run
--       with run-batch cfg=ownGroundSnap:true for the mod's own snap
--       against the hook's, the default). The car is put on the steepest road lane under
--       the max slope (default 0.36: sf path 181, ~0.35), at the kerb,
--       facing downhill; real E, then real keys: walk downhill 3 s (UP),
--       turn to the kerb (LEFT/RIGHT held until facing it) and walk 3 s
--       (up the kerb onto the pavement), turn uphill and walk 3 s, turn
--       back to the road and walk 2.5 s (down the kerb). Every frame: the
--       feet (api.getPosition) against the ground under them (a short ray
--       from 1.2 m above); every 10 frames also the body (ped matrix).
--       RESULT: frames walked, max feet above / below the ground, frames
--       more than 0.25 m off, height climbed and dropped. FAILs if the
--       feet are over 0.5 m off the ground for 5+ frames in a row.
--       Shots fg_out, fg_slope, fg_kerb, fg_pavement, fg_back, fg_end.

local F = {}
local T, H

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end

local SPOTS = {
  sf = { x = -427, z = 1120, y = 28.5 },
  london = { x = -419, z = -909, y = 5.0 },
}

local function groundY(x, z, ref, up)
  -- short pieces (see docs/lua-api-notes.md, "Keep probes short")
  local y = ref + (up or 40)
  while y > ref - 40 do
    local hit = PHYS:Collide(v(x, y, z), v(x, y - 4, z))
    if hit then return hit.Point.y end
    y = y - 4
  end
  return nil
end

local function parseTo()
  local to = os.getenv("MODTOWN_TEST_TO") or "far"
  local mode, x, z = to:match("^([%w_]+)@(-?[%d%.]+),(-?[%d%.]+)$")
  if mode then return mode, tonumber(x), tonumber(z) end
  return to, nil, nil
end

local function footTeleport()
  local tp = {}
  return {
    { at = 30, run = function(T)
        tp.mode, tp.x, tp.z = parseTo()
        if tp.mode:find("_hooksnap$") then
          tp.mode = tp.mode:gsub("_hooksnap$", "")
          H.modCfg.ownGroundSnap = false
          T.log("ownGroundSnap OFF (control: the hook's snap)")
        end
        local city = string.lower(tostring(Level.Name or MMSTATE.CityName))
        local s = SPOTS[city] or SPOTS.sf
        tp.x, tp.z = tp.x or s.x, tp.z or s.z
        tp.y = groundY(tp.x, tp.z, s.y) or s.y
        tp.dest = v(tp.x, tp.y, tp.z)
        H.placeOnOpenRoad(T)
        if tp.mode == "car" then
          Player.Car:GetICS():SetPosition(v(tp.x, tp.y + 0.6, tp.z))
          T.log("car moved to %s", T.vecStr(T.carPos()))
        end
        T.log("mode %s, spot %s (city %s)", tp.mode, T.vecStr(tp.dest), city)
      end },
    { at = 60, run = function(T) T.log("KEYS tap E") end },
    { from = 61, to = 400, each = function(T, frame)
        if tp.from then return end
        local a = api()
        if not a.isOnFoot() then
          -- the car may still be settling (too fast to get out): try again
          if frame % 60 == 0 then T.log("KEYS tap E") end
          if frame == 400 then T.log("RESULT FAIL not on foot") end
          return
        end
        if frame < 120 then return end
        local from = a.getPosition()
        T.log("on foot after E: %s at %s (own ground snap %s)", tostring(a.isOnFoot()), T.vecStr(from),
              tostring(a.ownGroundSnap()))
        tp.at = frame
        tp.from = from
        T.log("SHOT before")
        local mode = tp.mode
        if mode == "far" then
          a.placePed(tp.dest)
        elseif mode == "short" then
          local h = a.getHeading()
          a.placePed(from + v(math.sin(h), 0, math.cos(h)) * 10)
        elseif mode == "probe" then
          local hit = PHYS:Collide(tp.dest + v(0, 800, 0), tp.dest - v(0, 800, 0))
          T.log("long probe: %s", hit and T.vecStr(hit.Point) or "no hit")
        elseif mode:match("^probe%d+$") then
          local len = tonumber(mode:match("%d+"))
          local hit = PHYS:Collide(tp.dest + v(0, 1.5, 0), tp.dest - v(0, len - 1.5, 0))
          T.log("%d m probe: %s", len, hit and T.vecStr(hit.Point) or "no hit")
        elseif mode == "probe_short" then
          local hit = PHYS:Collide(tp.dest + v(0, 5, 0), tp.dest - v(0, 10, 0))
          T.log("short probe: %s", hit and T.vecStr(hit.Point) or "no hit")
        elseif mode == "raw" or mode == "raw_nosnap" then
          local ped = a.getPed()
          if mode == "raw_nosnap" then ped.SnapToGround = false end
          ped:SetPosition(tp.dest)
          T.log("raw SetPosition done (snap %s)", tostring(ped.SnapToGround))
        end
        T.log("moved: ped %s, %.0f m from where it was", T.vecStr(a.getPosition()), a.getPosition():Dist(from))
        tp.t0 = os.clock()
      end },
    { from = 121, to = 1100, each = function(T, frame)
        if not tp.t0 then return end
        local k = frame - (tp.at or 0)
        if k % 60 == 0 then T.log("ped %s (%.1f s after the move)", T.vecStr(api().getPosition()), os.clock() - tp.t0) end
        if k == 60 then T.log("SHOT after_1s") end
        if k == 600 then T.log("SHOT after_10s") end
        local endAt = 640
        if k == endAt then
          T.log("RESULT ok still running %.1f s after the move (mode %s, %.0f m)", os.clock() - tp.t0, tp.mode,
                api().getPosition():Dist(tp.from))
          T.log("SHOT end")
        end
        if k == endAt + 60 then T.quit() end
      end },
    { at = 1120, done = true },
  }
end

local function respawnMany()
  local rm = {}
  local function startNext(T, frame)
    rm.i = rm.i + 1
    local a, cfg = api(), H.modCfg
    local city = string.lower(tostring(Level.Name))
    local s = SPOTS[city] or SPOTS.sf
    if rm.i % 2 == 1 then
      cfg.respawnSpots[city] = { hospital = { { s.x, s.z, "test: by the spot" } }, police = { { s.x, s.z, "test: by the spot" } } }
    else
      cfg.respawnSpots[city] = rm.ownSpots
    end
    rm.kind = (rm.i % 4 == 1 or rm.i % 4 == 2) and "wasted" or "busted"
    a.setVirtualInput({ throttle = 0, brake = 0, steering = 0, run = false })
    a.forceRespawn(rm.kind)
    rm.started, rm.back = frame, nil
    T.log("respawn #%d (%s, anchors %s) from %s", rm.i, rm.kind, rm.i % 2 == 1 and "by the spot" or "the city's",
          T.vecStr(a.getPosition()))
  end
  return {
    { at = 30, run = function(T)
        local to = os.getenv("MODTOWN_TEST_TO") or ""
        rm.n = tonumber(to:match("^(%d+)")) or 6
        if to:find("hooksnap") then H.modCfg.ownGroundSnap = false; T.log("ownGroundSnap OFF (control: the hook's snap)") end
        rm.i, rm.ok = 0, 0
        local city = string.lower(tostring(Level.Name))
        rm.ownSpots = H.modCfg.respawnSpots[city]
        H.placeOnOpenRoad(T)
      end },
    { at = 60, run = function(T) T.log("KEYS tap E") end },
    { at = 110, run = function(T)
        T.log("on foot after E: %s (own ground snap %s)", tostring(api().isOnFoot()), tostring(api().ownGroundSnap()))
        if not api().isOnFoot() then T.log("RESULT FAIL not on foot"); T.quit(); return end
      end },
    { from = 120, to = 9000, each = function(T, frame)
        local a = api()
        if rm.i == 0 then startNext(T, frame); return end
        if not rm.back and not a.respawnPending() then
          rm.back = frame
          local p = a.getPosition()
          local hit = PHYS:Collide(p + v(0, 1.5, 0), p - v(0, 3, 0))
          local off = hit and p.y - hit.Point.y or nil
          local good = a.isOnFoot() and off and math.abs(off) < 0.3 and a.getHealth() >= 99
          if good then rm.ok = rm.ok + 1 end
          T.log("%srespawn #%d: %s", good and "" or "BAD ", rm.i, tostring(a.lastRespawn()))
          T.log("  ped %s, %s above the ground, on foot %s, health %d", T.vecStr(p), off and string.format("%.2f", off) or "no ground",
                tostring(a.isOnFoot()), math.floor(a.getHealth() + 0.5))
          a.setVirtualInput({ throttle = 1, brake = 0, steering = 0, run = true })
        end
        if rm.back and frame == rm.back + 20 then T.log("SHOT respawn_%d", rm.i) end
        if rm.back and frame == rm.back + 120 then
          local p = a.getPosition()
          local hit = PHYS:Collide(p + v(0, 1.5, 0), p - v(0, 3, 0))
          T.log("  after 2 s running: ped %s, %s above the ground", T.vecStr(p), hit and string.format("%.2f", p.y - hit.Point.y) or "no ground")
          if rm.i >= rm.n then
            a.setVirtualInput(nil)
            H.modCfg.respawnSpots[string.lower(tostring(Level.Name))] = rm.ownSpots
            T.log("RESULT %s%d of %d respawns good", rm.ok == rm.n and "ok " or "FAIL ", rm.ok, rm.n)
            T.quit()
          else
            startNext(T, frame)
          end
        end
        if rm.started and not rm.back and frame - rm.started > 600 then
          T.log("RESULT FAIL respawn #%d never happened", rm.i); T.quit()
        end
      end },
    { at = 9100, done = true },
  }
end

-- the steepest lane segment under maxSlope, away from intersections; the
-- spot is beside it towards the kerb
local function steepestLane(maxSlope)
  local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
  local best
  for i = 0, AIMAP.NumPaths - 1 do
    local path = AIMAP:Path(i)
    local n = path and path.NumVerts or 0
    for side = 0, 1 do
      local lanes = n >= 2 and path:GetLaneCount(side) or 0
      if lanes > 0 and path:GetSidewalkCount(side) > 0 then
        for sg = 0, n - 2 do
          local a, b = path:GetLaneVertex(sg, lanes - 1, side), path:GetLaneVertex(sg + 1, lanes - 1, side)
          local len = flat(a, b)
          local mid = (a + b) * 0.5
          if len > 12 and flat(mid, path:GetCenterVertex(0)) > 25 and flat(mid, path:GetCenterVertex(n - 1)) > 25 then
            local slope = math.abs(b.y - a.y) / len
            if slope < maxSlope and (not best or slope > best.slope) then
              local hi, lo = a, b
              if a.y < b.y then hi, lo = b, a end
              local down = v(lo.x - hi.x, 0, lo.z - hi.z) * (1 / len)
              local w = (path:GetSidewalkVertex(sg, 0, side) + path:GetSidewalkVertex(sg + 1, 0, side)) * 0.5
              -- (square to the road, on the sidewalk's side: the sidewalk's
              -- vertices aren't the lane's, so not straight at w)
              local kerb = v(down.z, 0, -down.x)
              if (w.x - mid.x) * kerb.x + (w.z - mid.z) * kerb.z < 0 then kerb = kerb * -1 end
              -- start uphill on the segment so the walk downhill stays on it
              best = { pos = mid + down * (-len * 0.3), down = down, kerb = kerb, slope = slope, path = i, seg = sg, side = side }
            end
          end
        end
      end
    end
  end
  return best
end

local function footGround()
  local fg = {}
  local function heading(dir) return math.atan(dir.x, dir.z) end  -- api heading: dir = (sin h, 0, cos h)
  local function angDiff(a, b)
    local d = a - b
    while d > math.pi do d = d - 2 * math.pi end
    while d < -math.pi do d = d + 2 * math.pi end
    return d
  end
  local function keys(T, want)
    for _, k in ipairs({ "UP", "LEFT", "RIGHT", "SPACE" }) do
      local on = want[k] or false
      if (fg.keys[k] or false) ~= on then fg.keys[k] = on; T.log("KEYS %s %s", on and "down" or "up", k) end
    end
  end
  local phases = {
    -- (the car rolls down the hill before the ped is out, and holding it
    -- there didn't work: walk back up to the spot first, uphill)
    { name = "climb", dir = function()
        local d = fg.hill.pos - api().getPosition()
        local l = math.sqrt(d.x * d.x + d.z * d.z)
        return l > 0.1 and v(d.x / l, 0, d.z / l) or fg.hill.down * -1
      end, walk = 25.0, near = true, run = true },
    { name = "slope", dir = function() return fg.hill.down end, walk = 3.0 },
    { name = "kerb", dir = function() return fg.hill.kerb end, walk = 3.0 },
    { name = "pavement", dir = function() return fg.hill.down * -1 end, walk = 3.0 },
    { name = "back", dir = function() return fg.hill.kerb * -1 end, walk = 2.5 },
  }
  local function sample(T, a)
    local p = a.getPosition()
    local hit = PHYS:Collide(p + v(0, 1.2, 0), p - v(0, 3, 0))
    if not hit then fg.noGround = fg.noGround + 1; return end
    local off = p.y - hit.Point.y
    fg.n = fg.n + 1
    fg.maxAbove = math.max(fg.maxAbove, off)
    fg.maxBelow = math.min(fg.maxBelow, off)
    if math.abs(off) > 0.25 then fg.bad = fg.bad + 1 end
    if math.abs(off) > 0.5 then fg.run = fg.run + 1; fg.maxRun = math.max(fg.maxRun, fg.run) else fg.run = 0 end
    fg.minY, fg.maxY = math.min(fg.minY or p.y, p.y), math.max(fg.maxY or p.y, p.y)
    if fg.frames % 10 == 0 then
      local body = a.getPed():GetMatrix():GetRow(3)
      T.log("FEET %s %s: feet %s, ground %.2f, off %+.2f; body y %.2f", fg.phase and phases[fg.phase].name or "-",
            fg.state or "-", T.vecStr(p), hit.Point.y, off, body.y)
    end
  end
  return {
    { at = 30, run = function(T)
        local maxSlope = tonumber(os.getenv("MODTOWN_TEST_TO") or "") or 0.36
        fg.hill = steepestLane(maxSlope)
        fg.keys, fg.n, fg.bad, fg.run, fg.maxRun, fg.maxAbove, fg.maxBelow, fg.noGround, fg.frames = {}, 0, 0, 0, 0, -9, 9, 0, 0
        if not fg.hill then T.log("RESULT FAIL no lane with a sidewalk under slope %.2f", maxSlope); T.quit(); return end
        local h = fg.hill
        T.log("hill: path %d seg %d side %d slope %.3f at %s, downhill %s, kerb %s (own ground snap config %s)", h.path, h.seg,
              h.side, h.slope, T.vecStr(h.pos), T.vecStr(h.down), T.vecStr(h.kerb), tostring(H.modCfg.ownGroundSnap))
        local hit = PHYS:Collide(h.pos + v(0, 3, 0), h.pos - v(0, 6, 0))
        local y = hit and hit.Point.y or h.pos.y
        local back = h.down * -1
        local side = v(back.z, 0, -back.x)
        local ics = Player.Car:GetICS()
        fg.carM = Matrix34(side.x, side.y, side.z, 0, 1, 0, back.x, back.y, back.z, h.pos.x, y + 0.6, h.pos.z)
        ics:SetMatrix(fg.carM)
        ics.Velocity = v(0, 0, 0)
        ics.AngVelocity = v(0, 0, 0)
      end },
    { at = 90, run = function(T) if fg.hill then T.log("KEYS tap E") end end },
    { from = 91, to = 3000, each = function(T, frame)
        if not fg.hill or fg.done then return end
        local a = api()
        if not fg.phase then
          if not a.isOnFoot() then
            if frame % 60 == 0 then T.log("KEYS tap E") end
            if frame > 600 then T.log("RESULT FAIL not on foot"); fg.done = true; T.quit() end
            return
          end
          if not fg.outAt then fg.outAt = frame; T.log("on foot at %s (own ground snap %s)", T.vecStr(a.getPosition()), tostring(a.ownGroundSnap())) end
          if frame - fg.outAt == 30 then T.log("SHOT fg_out") end
          if frame - fg.outAt < 45 then return end
          fg.phase, fg.state = 1, "turn"
        end
        fg.frames = fg.frames + 1
        sample(T, a)
        local ph = phases[fg.phase]
        if fg.state == "turn" then
          local d = angDiff(heading(ph.dir()), a.getHeading())
          if math.abs(d) < 0.12 or (fg.turnAt and frame - fg.turnAt > 240) then
            fg.state, fg.walkAt, fg.turnAt = "walk", os.clock(), nil
            keys(T, { UP = true, SPACE = ph.run })
          else
            fg.turnAt = fg.turnAt or frame
            -- (which key turns which way: learnt from the first turn)
            local k = d > 0 and (fg.posKey or "LEFT") or (fg.posKey == "RIGHT" and "LEFT" or "RIGHT")
            if fg.lastD and fg.lastK == k and math.abs(d) > math.abs(fg.lastD) + 0.02 and frame - fg.turnAt > 20 then
              fg.posKey = (fg.posKey or "LEFT") == "LEFT" and "RIGHT" or "LEFT"  -- turning away: the other key
              fg.turnAt = frame
              k = d > 0 and fg.posKey or (fg.posKey == "RIGHT" and "LEFT" or "RIGHT")
              T.log("turn keys swapped (+ heading is %s)", fg.posKey)
            end
            fg.lastD, fg.lastK = d, k
            keys(T, { [k] = true })
          end
        else
          local t = os.clock() - fg.walkAt
          if not fg.shot and t > ph.walk * 0.6 then fg.shot = true; T.log("SHOT fg_%s", ph.name) end
          local p = a.getPosition()
          local arrived = ph.near and math.sqrt((p.x - fg.hill.pos.x) ^ 2 + (p.z - fg.hill.pos.z) ^ 2) < 3
          if arrived then T.log("SHOT fg_%s", ph.name); T.log("at the spot after %.1f s: %s", t, T.vecStr(p)) end
          if ph.near and not arrived and t < ph.walk and math.abs(angDiff(heading(ph.dir()), a.getHeading())) > 0.35 then
            fg.state = "turn"; keys(T, {}); return  -- (off line: aim again)
          end
          if t > ph.walk or arrived then
            keys(T, {})
            fg.phase, fg.state, fg.shot, fg.lastD = fg.phase + 1, "turn", nil, nil
            if fg.phase > #phases then
              fg.done = true
              T.log("SHOT fg_end")
              local bad = fg.maxRun >= 5
              T.log("RESULT %sfoot_ground (own ground snap %s): %d frames walked (%d with no ground under the feet), feet above the ground max %+.2f m, below max %+.2f m, %d frames more than 0.25 m off, longest run more than 0.5 m off %d frames; height %.1f .. %.1f m",
                    bad and "FAIL " or "", tostring(a.ownGroundSnap()), fg.n, fg.noGround, fg.maxAbove, fg.maxBelow, fg.bad, fg.maxRun,
                    fg.minY or 0, fg.maxY or 0)
              fg.quitAt = frame
            end
          end
        end
      end },
    { from = 91, to = 3100, each = function(T, frame) if fg.quitAt and frame == fg.quitAt + 60 then T.quit() end end },
    { at = 3200, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.foot_teleport = footTeleport()
  scenarios.respawn_many = respawnMany()
  scenarios.foot_ground = footGround()
end

return F
