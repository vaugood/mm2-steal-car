-- Modtown Madness 2 autotest: the city's respawn anchors (london-escape
-- branch).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   respawn_anchors [city=..] [to=probe|<n>]
--       every police / hospital anchor of the city (config respawnSpots),
--       one after the other: the table is cut down to that one anchor and
--       the real respawn runs (api.forceRespawn: "busted" for a police
--       anchor, "wasted" for a hospital; busted from closer than
--       respawnBustAway + 50 m to the anchor would be sent elsewhere, so
--       then "wasted" too). Per anchor: the respawn names the anchor (not
--       the nearest-pavement fallback), the ped is on foot, on the ground
--       (within 0.3 m), within respawnAnchorReach + respawnPedAhead of the
--       anchor, on the topmost surface (nothing within 40 m above: not a
--       Tube platform or under a bridge), not in a water room, and the car
--       is within 10 m of the ped, on the topmost surface too. FAILs on any
--       anchor that misses one of these. Shots anchor_<n> (the on-foot
--       camera) and anchor_<n>_top (from 25 m above).
--       to=<n>: only anchor n (in the order police, then hospital).
--       to=probe: no respawns; a 6 x 6 grid over the city's intersections,
--       and for each the spot an anchor there would give (CAND lines:
--       where, how far from the anchor, height, top surface, water).
--       Pick anchors from these, then check them with the default mode.

local F = {}
local T, H

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) local dx, dz = a.x - b.x, a.z - b.z; return math.sqrt(dx * dx + dz * dz) end
local function mode() return os.getenv("MODTOWN_TEST_TO") or "" end
local function city() return string.lower(tostring(Level.Name)) end

-- the topmost surface over p (from 40 m above it down to 2 m below), in 10 m
-- probes (never one long vertical probe: docs/lua-api-notes.md)
local function topSurface(p)
  local y = p.y + 40
  local bottom = p.y - 2
  while y > bottom do
    local low = math.max(bottom, y - 10)
    local hit = PHYS:Collide(v(p.x, y, p.z), v(p.x, low, p.z))
    if hit then return hit.Point.y end
    y = low
  end
  return nil
end

local function groundOff(p)
  local hit = PHYS:Collide(p + v(0, 1.5, 0), p - v(0, 3, 0))
  return hit and p.y - hit.Point.y or nil
end

-- water depth at p (nil: not a water room)
local function waterAt(p)
  local ok, d = pcall(function()
    local room = Level:FindRoomId(p, -1)
    if not room or room <= 0 then return nil end
    local info = Level:GetRoomInfo(room)
    if info == nil or (info.Flags & 4) == 0 then return nil end
    return Level:GetWaterLevel(room) - p.y
  end)
  return ok and d or nil
end

local function probe(T)
  local cfg = H.modCfg
  local c = city()
  local all = {}
  local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
  for i = 0, AIMAP.NumIntersections - 1 do
    local p = AIMAP:Intersection(i).Center
    all[#all + 1] = p
    x0, x1, z0, z1 = math.min(x0, p.x), math.max(x1, p.x), math.min(z0, p.z), math.max(z1, p.z)
  end
  T.log("%d intersections; x %.0f..%.0f z %.0f..%.0f", #all, x0, x1, z0, z1)
  local own = cfg.respawnSpots[c]
  local N = 6
  for gx = 0, N - 1 do
    for gz = 0, N - 1 do
      local cx, cz = x0 + (gx + 0.5) * (x1 - x0) / N, z0 + (gz + 0.5) * (z1 - z0) / N
      local best, bd
      for _, p in ipairs(all) do
        local d = math.sqrt((p.x - cx) ^ 2 + (p.z - cz) ^ 2)
        if not bd or d < bd then best, bd = p, d end
      end
      cfg.respawnSpots[c] = { hospital = { { best.x, best.z, "probe" } }, police = { { best.x, best.z, "probe" } } }
      local s = api().respawnSpotFor("wasted", best)
      if s and s.name == "probe" then
        local walk = s.walk + s.fwd * cfg.respawnPedAhead
        local top = topSurface(walk)
        T.log("CAND %d,%d anchor (%.1f, %.1f) y %.1f: walk %s, %.0f m from the anchor; top surface %s; water %s; lane-sidewalk %.1f m",
              gx, gz, best.x, best.z, best.y, T.vecStr(s.walk), flat(s.walk, best), top and string.format("%.1f", top) or "none",
              tostring(waterAt(walk)), s.gap or -1)
      else
        T.log("CAND %d,%d anchor (%.1f, %.1f) y %.1f: no spot within %.0f m", gx, gz, best.x, best.z, best.y, cfg.respawnAnchorReach)
      end
    end
  end
  cfg.respawnSpots[c] = own
end

local function respawnAnchors()
  local ra = {}
  local function startNext(T, frame)
    ra.i = ra.i + 1
    local a, cfg = api(), H.modCfg
    local an = ra.list[ra.i]
    cfg.respawnSpots[city()] = { hospital = { { an.x, an.z, an.label } }, police = { { an.x, an.z, an.label } } }
    local from = a.getPosition()
    ra.kind = an.kind == "police" and "busted" or "wasted"
    if ra.kind == "busted" and flat(from, v(an.x, 0, an.z)) < (cfg.respawnBustAway or 0) + 50 then ra.kind = "wasted" end
    local s = a.respawnSpotFor(ra.kind, from)
    if s then
      ra.spot = s
      T.log("anchor %d spot: pavement %s, kerb (car) %s, lane-pavement gap %.1f m, along (%.2f, %.2f), %.0f m from the anchor",
            ra.i + 0, T.vecStr(s.walk), T.vecStr(s.kerb), s.gap or -1, s.fwd.x, s.fwd.z, flat(s.walk, v(an.x, 0, an.z)))
    end
    a.setVirtualInput({ throttle = 0, brake = 0, steering = 0, run = false })
    a.forceRespawn(ra.kind)
    ra.started, ra.back = frame, nil
    T.log("anchor %d/%d: %s '%s' (%.1f, %.1f), respawn %s from %s", ra.i, #ra.list, an.kind, an.label, an.x, an.z, ra.kind,
          T.vecStr(from))
  end
  local function check(T)
    local a, cfg = api(), H.modCfg
    local an = ra.list[ra.i]
    local p, c = a.getPosition(), T.carPos()
    local off = groundOff(p)
    local top, ctop = topSurface(p), topSurface(c)
    local why = {}
    local lr = tostring(a.lastRespawn())
    if not lr:find(an.label, 1, true) then why[#why + 1] = "not at the anchor (" .. lr .. ")" end
    if not a.isOnFoot() then why[#why + 1] = "not on foot" end
    if not (off and math.abs(off) < 0.3) then why[#why + 1] = "not on the ground" end
    local da = flat(p, v(an.x, 0, an.z))
    if da > cfg.respawnAnchorReach + cfg.respawnPedAhead then why[#why + 1] = string.format("%.0f m from the anchor", da) end
    if not top or top - p.y > 1.0 then why[#why + 1] = "ped under something (top " .. tostring(top) .. ")" end
    if not ctop or ctop - c.y > 2.0 then why[#why + 1] = "car under something (top " .. tostring(ctop) .. ")" end
    local w = waterAt(p)
    if w and w > 0 then why[#why + 1] = string.format("in water %.1f m deep", w) end
    local pc = flat(p, c)
    if pc > 10 then why[#why + 1] = string.format("car %.1f m from the ped", pc) end
    T.log("RESULT %sanchor %d %s '%s' (%.1f, %.1f): %s; ped %s (%.2f above ground, top surface %s), car %s (top %s), ped-car %.1f m, %.0f m from the anchor, water %s%s",
          #why > 0 and "FAIL " or "", ra.i, an.kind, an.label, an.x, an.z, ra.kind, T.vecStr(p), off or -99,
          top and string.format("%.1f", top) or "none", T.vecStr(c), ctop and string.format("%.1f", ctop) or "none", pc, da,
          tostring(w), #why > 0 and ("; " .. table.concat(why, ", ")) or "")
    if #why == 0 then ra.ok = ra.ok + 1 end
  end
  return {
    { at = 30, run = function(T)
        ra.i, ra.ok, ra.list = 0, 0, {}
        local own = H.modCfg.respawnSpots[city()]
        ra.own = own
        if mode() == "probe" then probe(T); T.quit(); return end
        for _, kind in ipairs({ "police", "hospital" }) do
          for _, s in ipairs(own and own[kind] or {}) do
            ra.list[#ra.list + 1] = { kind = kind, x = s[1], z = s[2], label = s[3] or kind }
          end
        end
        local only = tonumber(mode():match("^(%d+)"))
        if only then ra.list = { ra.list[only] } end
        T.log("%d anchors in '%s'", #ra.list, city())
        if #ra.list == 0 then T.log("RESULT FAIL no anchors for '%s'", city()); T.quit(); return end
        H.placeOnOpenRoad(T)
      end },
    { at = 60, run = function(T) T.log("KEYS tap E") end },
    { at = 110, run = function(T)
        if not api().isOnFoot() then T.log("RESULT FAIL not on foot"); T.quit() end
      end },
    { from = 120, to = 20000, each = function(T, frame)
        local a = api()
        if ra.i == 0 then startNext(T, frame); return end
        if not ra.back and not a.respawnPending() then
          ra.back = frame
          a.setVirtualInput(nil)
        end
        if ra.back then
          local k = frame - ra.back
          if k == 1 or k == 15 then T.log("anchor %d +%d frames: ped %s, car %s", ra.i, k, T.vecStr(a.getPosition()), T.vecStr(T.carPos())) end
          if k == 30 then check(T) end
          if k == 40 then T.log("SHOT anchor_%d", ra.i) end
          if k == 70 then
            a.setCameraOverride(true)
            local p = a.getPosition()
            H.aimFreecam(p + v(0, 25, 12), p)
          end
          if k == 100 then T.log("SHOT anchor_%d_top", ra.i) end
          if k == 130 then
            Player.CamView:SetCam(Player.XCam)
            a.setCameraOverride(false)
            if ra.i >= #ra.list then
              H.modCfg.respawnSpots[city()] = ra.own
              T.log("RESULT %s%d of %d anchors good", ra.ok == #ra.list and "ok " or "FAIL ", ra.ok, #ra.list)
            else
              startNext(T, frame)
            end
          end
          if k == 190 and ra.i >= #ra.list then T.quit() end
        end
        if ra.started and not ra.back and frame - ra.started > 600 then
          T.log("RESULT FAIL anchor %d: the respawn never happened", ra.i); T.quit()
        end
      end },
    { at = 20100, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.respawn_anchors = respawnAnchors()
end

return F
