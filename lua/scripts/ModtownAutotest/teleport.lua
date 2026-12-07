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

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.foot_teleport = footTeleport()
  scenarios.respawn_many = respawnMany()
end

return F
