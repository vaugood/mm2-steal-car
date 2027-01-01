-------------------------------------------------------------------------------
-- The camera shot over getting in and out (enter-camera branch, 2026-12-16;
-- the mod's entrycam.lua). Every scenario uses the real E (and UP) keys and
-- screenshots the shot itself: a SHOT <tag>_mid line once the shot has run
-- 0.3 s (the runner takes it within ~0.1 s; the shot lasts 0.8 s), then
-- <tag>_after 1 s after it ended. Per E: the frames from the E press to the
-- swap, the shot's kind, its camera spot (far side / a corner), how it
-- ended, the camera's real position against the planned one.
--
--   ecam_open
--       your car on the open road: E out, E back in. RESULT per E: with
--       enterCamShot a shot from the far side that ends on time (0.6-1.0
--       s), the camera within 0.5 m of its spot mid-shot, out at the exit
--       spot / in the car after it. cfg=enterCamShot:false must behave as
--       before: no shot, the swap the frame E is seen.
--   ecam_wall [to=corner|skip]
--       your car beside a wall, its left side to it (you get out on the
--       right; the shot's far side is the wall). to=corner (default): a
--       spot where the far side is blocked and a corner is clear (searched
--       with the mod's own entrycam.plan); RESULT fails unless the shot
--       used a corner, both ways. to=skip: a spot where no camera spot is
--       clear; RESULT fails unless both E's skip the shot ("no clear spot")
--       and swap at once.
--   ecam_stars
--       1 star (no cops sent): E out, E in. RESULT fails if either E made a
--       shot or the swap waited (enterCamShotWantedTime 0).
--       cfg=enterCamShotWantedTime:0.3: a 0.3 s shot each way.
--   ecam_skip [to=e|up]
--       E out; at 0.25 s into the shot, the real E again (to=up: UP); then
--       E in and the same. RESULT fails unless each shot ended by the key
--       well before its time and the swap was done.
--   ecam_hit [to=shove|far]
--       E in at your own car; at 0.25 s into the shot the car is shoved
--       sideways at 6 m/s (to=far: moved 8 m ahead). RESULT fails unless
--       the cut ended early (car moved) and the state is sound: in the
--       car with the driving camera, or (far, out of reach) on foot with
--       the on-foot camera and walking works (real UP 1 s).
--   ecam_jack [to=gone|pass]
--       a held traffic car: the ped by its driver's door (to=pass: the
--       other side), real E: the carjack with the shot over its pause.
--       RESULT fails unless the shot ran over the jack and you were in
--       within carjackPause + 0.15 s of E (no second delay). to=gone: the
--       car is taken away (Flags 0) mid-shot: the jack aborts, on foot,
--       on-foot camera.
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function ec() return api().entryCam() end
local function persist() return require("scripts/ModtownMadness/persist") end
local function okf(c) return c and "ok" or "FAIL" end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.2f, %.2f, %.2f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local function quiet()
  local c = H.modCfg
  c.carJobFirstDelay = 999
  c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false
  c.alertRange, c.dispatchRange = { 0, 0, 0, 0, 0 }, 0
  c.bustTime, c.escapeTime = 999, 999
  c.payoffCopRange = 0
end

-- which camera is up, and where it is
local function camNow()
  local view = Player.CamView
  local name = "other"
  for _, n in ipairs({ "NearCam", "FarCam", "IndCam", "XCam", "PovCam", "DashCam", "FreeCam", "PointCam" }) do
    local ok, yes = pcall(function() return view:IsCurrentCamera(Player[n]) end)
    if ok and yes then name = n; break end
  end
  local ok, p = pcall(function() return view.CurrentCamera:GetMatrix():GetRow(3) end)
  return name, ok and p or nil, view.IsTransitioning
end

local function counts()
  local s = ec().stats()
  return { enter = s.enter, exit = s.exit, jack = s.jack, keySkips = s.keySkips }
end

-------------------------------------------------------------------------------
-- one E, watched
-------------------------------------------------------------------------------
-- c = { tag, midAt, onMid(T, c, st), key }: tap E, wait for the mod to see
-- it, watch the shot, then the result line(s) through c.check(T, c).
local function newCycle(tag, opts)
  local c = opts or {}
  c.tag, c.phase = tag, "tap"
  return c
end

local function cycleTick(T, c)
  local a = api()
  local now = os.clock()
  if c.phase == "tap" then
    -- (in the car: wait until it stands still, at most 6 s)
    if not a.isOnFoot() and T.carSpeed() > 0.3 then
      c.stillWait = c.stillWait or now
      if now - c.stillWait < 6 then return end
      T.log("%s: the car still rolls at %.1f m/s after 6 s", c.tag, T.carSpeed())
    end
    c.foot0 = a.isOnFoot()
    c.presses0 = a.inputStats().presses
    c.c0 = counts()
    c.tapAt = now
    T.log("%s: E (%s)", c.tag, c.foot0 and "on foot" or "in the car")
    T.log("KEYS tap E")
    c.phase = "wait"
    return
  end
  if c.phase == "wait" then
    if a.inputStats().presses > c.presses0 then
      c.eAt = now
      c.phase = "shot"
    elseif now - c.tapAt > 3 then
      T.log("RESULT FAIL %s: E never seen by the mod", c.tag)
      c.phase = "done"
      return
    else
      return
    end
  end
  if c.phase == "shot" then
    local e = ec()
    local st = e.state()
    if st then
      c.saw = true
      c.kind, c.spot, c.len, c.lastT = st.kind, st.plan.name, st.len, st.t
      if not c.first and st.t > 0 then
        -- the frame after the cut (the camera reads as it was drawn last frame): there already, no blend?
        c.first = true
        local cam, at, tr = camNow()
        c.firstErr = at and math.sqrt((at.x - st.plan.cam.x) ^ 2 + (at.y - st.plan.cam.y) ^ 2 + (at.z - st.plan.cam.z) ^ 2) or 99
        T.log("%s second frame of the cut (%.3f s in): camera %s %.2f m from its spot%s", c.tag, st.t, cam, c.firstErr,
              tr and " (in transition)" or "")
      end
      if not c.mid and st.t >= (c.midAt or 0.3) then
        c.mid = true
        T.log("SHOT %s_mid", c.tag)
        local cam, at, tr = camNow()
        c.camName, c.camErr = cam, at and math.sqrt((at.x - st.plan.cam.x) ^ 2 + (at.y - st.plan.cam.y) ^ 2 + (at.z - st.plan.cam.z) ^ 2) or 99
        local p = a.getPosition()
        T.log("%s mid-shot (%.2f s of %.2f): %s, camera %s at %s (planned %s, %.2f m off)%s; ped %s, door %s %.2f m off",
              c.tag, st.t, st.len, st.plan.name, cam, vs(at), vs(st.plan.cam), c.camErr, tr and " in transition" or "",
              vs(p), vs(st.plan.door), p and flat(p, st.plan.door) or -1)
        if c.onMid then c.onMid(T, c, st) end
      end
    end
    local busy = e.busy() or a.jackInProgress()
    if not busy and (a.isOnFoot() ~= c.foot0 or c.saw or now - c.eAt > 1.5) then
      c.doneAt, c.foot1 = now, a.isOnFoot()
      c.took = c.doneAt - c.eAt
      c.last = e.stats().last
      local cam, at = camNow()
      c.camAfter = cam
      T.log("%s: %s %.3f s after E; cut %s (%s, %s), ended '%s'; camera now %s",
            c.tag, c.foot1 and "on foot" or "in the car", c.took, c.saw and tostring(c.kind) or "none",
            tostring(c.spot or (c.last and c.last.skipped and ("skipped: " .. c.last.skipped)) or "-"),
            c.len and string.format("%.2f s", c.len) or "-", tostring(c.last and c.last.ended), cam)
      c.phase = "after"
    end
    return
  end
  if c.phase == "after" then
    if now - c.doneAt >= 1.0 then
      local cam, at = camNow()
      local p = a.getPosition()
      local carC = Player.Car.Instance:GetMatrix():GetRow(3)
      c.pedCar = (a.isOnFoot() and p) and flat(p, carC) or nil
      local camPed = (a.isOnFoot() and p and at) and flat(at, p) or nil
      c.camPed = camPed
      T.log("SHOT %s_after", c.tag)
      T.log("%s 1 s on: %s, camera %s%s%s", c.tag, a.isOnFoot() and "on foot" or "in the car", cam,
            camPed and string.format(" %.1f m from the ped", camPed) or "",
            c.pedCar and string.format("; ped %.2f m from the car's centre", c.pedCar) or "")
      -- (foot-feel) the exit shot's hand-over to the on-foot camera
      local bl = ec().stats().blend and ec().stats().blend.last
      if c.foot1 and not c.foot0 and bl then
        T.log("%s hand-over: %s", c.tag, bl.refused and ("cut (blend refused: " .. bl.refused .. ")")
              or string.format("blend %s, ended '%s'", bl.lifted and "over the roof" or "straight", tostring(bl.ended)))
      end
      if c.check then c.check(T, c) end
      c.phase = "done"
    end
  end
end

-- the usual verdict for an E with or without the shot
local function standardCheck(T, c, wantShot, minLen, maxLen)
  local swapped = c.foot1 ~= c.foot0
  if wantShot then
    local ok = c.saw and c.last and c.last.ended == "time" and swapped and c.took >= (minLen or 0.6) and c.took <= (maxLen or 1.05)
           and (c.camErr or 99) <= 0.5 and c.camName == "XCam"
    T.log("RESULT %s %s: shot '%s' from the %s, %.2f s (ended '%s'), camera %.2f m from its spot mid-shot (%s); %s",
          okf(ok), c.tag, tostring(c.kind), tostring(c.spot), c.took, tostring(c.last and c.last.ended), c.camErr or -1,
          tostring(c.camName), swapped and (c.foot1 and "out" or "in") or "NOT SWAPPED")
    return ok
  end
  local ok = not c.saw and swapped and c.took <= 0.05
  T.log("RESULT %s %s: no cut expected: %s, swap %.3f s after E (%s)", okf(ok), c.tag,
        c.saw and "a cut ran" or ("none (" .. tostring(c.last and c.last.skipped) .. ")"), c.took or -1,
        swapped and (c.foot1 and "out" or "in") or "NOT SWAPPED")
  return ok
end

-- a scenario: set-up at frame 30, then each cycle in turn (`gap` s apart)
local S = nil
local function runner(setup, cycles, opts)
  opts = opts or {}
  return {
    gameBegins = function(T)
      S = { list = nil, k = 1, wait = nil }
      persist().useFile(false)
      quiet()
      if opts.begins then opts.begins(T) end
      return false
    end,
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
      end },
    { at = 60, run = function(T)
        local ok = setup(T)
        if ok == false then S.dead = true; T.log("set-up failed"); return end
        S.list = cycles()
        S.wait = os.clock() + (opts.settle or 1.0)
      end },
    { from = 61, to = 1e9, each = function(T)
        if S.dead then if not S.quit then S.quit = true; T.quit() end return end
        if opts.each then opts.each(T) end
        if not S.list or os.clock() < S.wait then return end
        local c = S.list[S.k]
        if not c then
          if not S.quit then S.quit = true; T.log("%s: done", opts.name or "ecam"); T.quit() end
          return
        end
        if c.before and not c.beforeDone then
          -- (set-up for this E, then a moment to settle)
          c.beforeDone = true
          if c.before(T, c) == false then S.list = {}; return end
          S.wait = os.clock() + (c.beforeWait or 0)
          return
        end
        cycleTick(T, c)
        if c.phase == "done" then S.k = S.k + 1; S.wait = os.clock() + (c.gap or 1.0) end
      end },
    { at = 1e9, done = true },
  }
end

local function shotOn() return H.modCfg.enterCamShot == true end

-------------------------------------------------------------------------------
-- ecam_open
-------------------------------------------------------------------------------
local function open()
  return runner(function(T)
      T.log("ecam_open: enterCamShot=%s, enter %.2f s, exit %.2f s", tostring(H.modCfg.enterCamShot),
            H.modCfg.enterCamShotTime or -1, H.modCfg.exitCamShotTime or -1)
    end,
    function()
      return {
        newCycle("eo_out", { check = function(T, c)
          standardCheck(T, c, shotOn())
          T.log("RESULT %s eo_out: the ped at the exit spot, %.2f m from the car's centre", okf(c.pedCar and c.pedCar >= 1.8 and c.pedCar <= 3.2), c.pedCar or -1)
        end }),
        newCycle("eo_in", { check = function(T, c) standardCheck(T, c, shotOn()) end }),
      }
    end, { name = "ecam_open" })
end

-------------------------------------------------------------------------------
-- ecam_wall
-------------------------------------------------------------------------------
-- a car matrix: centre c, forward f (flat unit)
local function carMatrix(c, f)
  local r = v(-f.z, 0, f.x)  -- row 0 (right) = up x row 2 with row 2 = -f
  return Matrix34(r.x, 0, r.z, 0, 1, 0, -f.x, 0, -f.z, c.x, c.y, c.z)
end

local function groundNear(p, y0)
  local hit = PHYS:Collide(v(p.x, y0 + 4, p.z), v(p.x, y0 - 6, p.z))
  return hit and hit.Point.y or nil
end

-- A spot for the car with its left side 0.9-1.3 m from a wall, where the
-- mod's plan (door on the right, camera on the left: the wall) gives `want`
-- ("corner": a corner spot; "skip": none).
-- the mod's own exit-side choice (world.lua, the loaded copy) is the right side
local function exitsRight(m)
  local _, side = require("scripts/ModtownMadness/world").exitSpot(m)
  return side == "right"
end

local function findWallSpot(T, want, bad)
  local e = ec()
  local size = Player.Car.CarSim.Size
  local half, len = size.x / 2, size.z / 2
  local start = Player.Car.Instance:GetMatrix():GetRow(3)
  local y0 = start.y
  local tries = 0
  for r = 6, 150, 4 do
    local n = math.max(8, math.floor(r * 0.8))
    for k = 0, n - 1 do
      local a = 2 * math.pi * k / n
      local g = groundNear(v(start.x + math.cos(a) * r, 0, start.z + math.sin(a) * r), y0)
      if g and math.abs(g - y0) < 6 then
        local o = v(start.x + math.cos(a) * r, g + 0.8, start.z + math.sin(a) * r)
        -- the nearest wall within 3 m
        local best, dir
        for j = 0, 23 do
          local b = 2 * math.pi * j / 24
          local d = v(math.cos(b), 0, math.sin(b))
          local hit = PHYS:Collide(o, o + d * 3.0)
          if hit then
            local dd = flat(hit.Point, o)
            if not best or dd < best then best, dir = dd, d end
          end
        end
        -- a building, not a bollard or a post (London: one the car knocked over at placing)
        if best and not PHYS:Collide(o + v(0, 1.7, 0), o + v(0, 1.7, 0) + dir * (best + 0.3)) then best = nil end
        if best then
          local wall = o + dir * best
          local c = wall - dir * (half + 1.1)
          c = v(c.x, 0, c.z)
          local gc = groundNear(c, g)
          if gc and math.abs(gc - g) >= 0.5 then gc = nil end
          if gc then
            c = v(c.x, gc + 0.6, c.z)
            -- not a spot the car was shoved off before (a prop PHYS doesn't see)
            for _, b in ipairs(bad or {}) do if flat(b, c) < 1.5 then gc = nil end end
          end
          if gc then
            -- forward along the wall, either way; left (-row 0) towards the wall
            for _, sgn in ipairs({ 1, -1 }) do
              local f = v(-dir.z * sgn, 0, dir.x * sgn)
              local m = carMatrix(c, f)
              local left = m:GetRow(0) * -1.0
              if left.x * dir.x + left.z * dir.z > 0.9 then
                tries = tries + 1
                -- the road along the car's length is open (not a dead end) and the right side is clear
                local k0 = v(c.x, gc + 0.8, c.z)
                local clearRight = not PHYS:Collide(k0, k0 + m:GetRow(0) * 3.0)
                local clearLen = not PHYS:Collide(k0 - f * (len + 0.5), k0 + f * (len + 0.5))
                -- level (on a slope the car rolls off the spot)
                local gf, gb = groundNear(c + f * len, gc), groundNear(c - f * len, gc)
                local level = gf and gb and math.abs(gf - gc) < 0.25 and math.abs(gb - gc) < 0.25
                if clearRight and clearLen and level then
                  local plan, why = e.plan(m, len, len, half, 1)
                  local got = plan and (plan.name:find("corner") and "corner" or "side") or "skip"
                  -- the same with the car 0.25 m off in each direction or turned
                  -- 4 degrees (it settles a little), and the mod gets out on the
                  -- right every time: the plan is for a door on the right (once a
                  -- building's corner let the mod's exit ray past the wall, the ped
                  -- got out on the left and the camera rightly went right)
                  local same = got == want and exitsRight(m)
                  local r0 = m:GetRow(0)
                  local turned = function(deg)
                    local a = math.rad(deg)
                    return v(f.x * math.cos(a) - f.z * math.sin(a), 0, f.x * math.sin(a) + f.z * math.cos(a))
                  end
                  for _, alt in ipairs({ { f * 0.25, f }, { f * -0.25, f }, { r0 * 0.25, f }, { r0 * -0.25, f },
                                         { v(0, 0, 0), turned(4) }, { v(0, 0, 0), turned(-4) } }) do
                    if same then
                      local m2 = carMatrix(c + alt[1], alt[2])
                      local q = e.plan(m2, len, len, half, 1)
                      same = (q and q.name) == (plan and plan.name) and exitsRight(m2)
                    end
                  end
                  if same then
                    T.log("ecam_wall: spot %s after %d tries, the wall 1.1 m from the car's left side; plan (camera on the left): %s",
                          vs(c), tries, plan and (plan.name .. "; refused " .. plan.tried) or why)
                    return m
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  T.log("ecam_wall: no %s spot within 150 m (%d tries)", want, tries)
  return nil
end

local function wall()
  local want = (to():find("skip") and "skip") or "corner"
  local WS = {}
  function WS.place(T)
    local m = findWallSpot(T, want, WS.bad)
    if not m then T.log("RESULT FAIL set-up: no %s spot", want); return false end
    WS.m = m
    local ics = Player.Car:GetICS()
    ics:SetMatrix(m)
    ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
    T.log("SHOT ew_car")
  end
  return runner(function(T)
      WS.bad, WS.moves = {}, 0
      return WS.place(T)
    end,
    function()
      local function check(T, c)
        if want == "skip" then
          standardCheck(T, c, false)
          local why = c.last and c.last.skipped or ""
          T.log("RESULT %s %s: skipped because '%s'", okf(why:find("no clear spot") ~= nil), c.tag, why)
        else
          standardCheck(T, c, true)
          T.log("RESULT %s %s: camera spot '%s' (a corner wanted)", okf(c.spot and c.spot:find("corner") ~= nil), c.tag, tostring(c.spot))
        end
      end
      return {
        newCycle("ew_out", { before = function(T, c)
          -- what the settled car gives: the mod's exit side and the plan for it
          local m = Player.Car.Instance:GetMatrix()
          local size = Player.Car.CarSim.Size
          local _, side, refused = require("scripts/ModtownMadness/world").exitSpot(m)
          local p, why = ec().plan(m, size.z / 2, size.z / 2, size.x / 2, side == "right" and 1 or -1)
          local moved = flat(m:GetRow(3), WS.m:GetRow(3))
          T.log("ew_out: settled car %s (%.2f m from the spot); exit side '%s' (refused %s); plan %s",
                vs(m:GetRow(3)), moved, tostring(side), tostring(refused),
                p and (p.name .. "; refused " .. p.tried) or tostring(why))
          -- shoved off the spot at placing (London: 3 m along the kerb by
          -- something PHYS doesn't see; the plan was for the spot, not where
          -- it ended up): another spot
          if moved > 0.4 then
            WS.moves = WS.moves + 1
            if WS.moves > 4 then T.log("RESULT FAIL set-up: the car moved off %d spots", WS.moves - 1); return false end
            T.log("ew_out: the car moved %.2f m off its spot at placing: another spot", moved)
            WS.bad[#WS.bad + 1] = WS.m:GetRow(3)
            if WS.place(T) == false then return false end
            c.beforeDone, c.beforeWait = false, 1.5
          end
        end, check = function(T, c)
          check(T, c)
          local st = api().inputStats()
          T.log("%s: exit side '%s' (refused %s)", c.tag, tostring(st.exitSide), tostring(st.exitRefused))
        end }),
        newCycle("ew_in", { check = check }),
      }
    end, { name = "ecam_wall", settle = 1.5 })
end

-------------------------------------------------------------------------------
-- ecam_stars
-------------------------------------------------------------------------------
local function starsScenario()
  local function wantShot() return (H.modCfg.enterCamShotWantedTime or 0) > 0 end
  local function check(T, c)
    local w = api().getWanted()
    if wantShot() then
      local len = H.modCfg.enterCamShotWantedTime
      standardCheck(T, c, true, len - 0.1, len + 0.15)
    else
      standardCheck(T, c, false)
    end
    T.log("RESULT %s %s: wanted %d during it", okf(w >= 1), c.tag, w)
  end
  return runner(function(T)
      api().raiseWanted("ecam_stars")
      T.log("ecam_stars: wanted %d, enterCamShotWantedTime %s", api().getWanted(), tostring(H.modCfg.enterCamShotWantedTime))
    end,
    function()
      local mid = wantShot() and math.min(0.3, H.modCfg.enterCamShotWantedTime / 2) or nil
      return { newCycle("es_out", { check = check, midAt = mid }), newCycle("es_in", { check = check, midAt = mid }) }
    end, { name = "ecam_stars" })
end

-------------------------------------------------------------------------------
-- ecam_skip
-------------------------------------------------------------------------------
local function skipScenario()
  local key = to():find("up") and "UP" or "E"
  local function onMid(T, c, st) end
  local function mk(tag)
    return newCycle(tag, {
      midAt = 0.2,
      onMid = function(T, c, st)
        c.skipAt = st.t
        if key == "UP" then T.log("KEYS tap UP") else T.log("KEYS tap E") end
        T.log("%s: %s at %.2f s into the shot", tag, key, st.t)
      end,
      check = function(T, c)
        local ok = c.saw and c.last and c.last.ended == "key" and (c.foot1 ~= c.foot0) and c.took < (c.len or 0.8) - 0.1
        T.log("RESULT %s %s: the cut ended by %s after %.2f s (of %.2f), ended '%s', %s", okf(ok), tag, key, c.took or -1,
              c.len or -1, tostring(c.last and c.last.ended), (c.foot1 ~= c.foot0) and (c.foot1 and "out" or "in") or "NOT SWAPPED")
        if c.foot1 and c.pedCar then
          T.log("RESULT %s %s: the ped at the exit spot (%.2f m from the car's centre)", okf(c.pedCar >= 1.8 and c.pedCar <= 3.2), tag, c.pedCar)
        end
      end,
    })
  end
  return runner(function(T) T.log("ecam_skip: key %s", key) end,
    function() return { mk("ek_out"), mk("ek_in") } end, { name = "ecam_skip" })
end

-------------------------------------------------------------------------------
-- ecam_hit
-------------------------------------------------------------------------------
local function hitScenario()
  local far = to():find("far") ~= nil
  local HS = {}
  return runner(function(T) T.log("ecam_hit: %s", far and "car moved 8 m ahead mid-shot" or "car shoved sideways at 6 m/s mid-shot") end,
    function()
      return {
        newCycle("eh_out", { check = function(T, c) standardCheck(T, c, shotOn()) end }),
        newCycle("eh_in", {
          midAt = 0.25,
          onMid = function(T, c, st)
            local ics = Player.Car:GetICS()
            local m = Player.Car.Instance:GetMatrix()
            HS.carAt = m:GetRow(3)
            if far then
              local f = m:GetRow(2) * -8.0
              local p = m:GetRow(3) + f
              ics:SetMatrix(Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, p.x, p.y, p.z))
              T.log("eh_in: car moved 8 m ahead at %.2f s into the shot", st.t)
            else
              -- away from the ped (towards the camera side)
              local dir = st.plan.cam - st.plan.door
              local l = math.sqrt(dir.x * dir.x + dir.z * dir.z)
              -- (for 6 frames: a parked car's brakes stop a single push within a frame or two)
              HS.shove, HS.shoveFrames = v(dir.x / l * 6, 0, dir.z / l * 6), 6
              ics.Velocity = HS.shove
              T.log("eh_in: car shoved at 6 m/s at %.2f s into the shot", st.t)
            end
          end,
          check = function(T, c)
            local ended = tostring(c.last and c.last.ended)
            local early = ended:find("car moved") ~= nil
            local onFoot = api().isOnFoot()
            local cam = camNow()
            local sound
            if onFoot then
              sound = cam == "XCam" and c.camPed and c.camPed > 2 and c.camPed < 7 and not ec().busy()
            else
              sound = cam ~= "XCam" and not ec().busy()
            end
            T.log("RESULT %s eh_in: the cut ended early ('%s') and the state is sound: %s, camera %s%s", okf(early and sound), ended,
                  onFoot and "on foot" or "in the car", cam, c.camPed and string.format(" %.1f m from the ped", c.camPed) or "")
            if far then
              T.log("RESULT %s eh_in: out of reach, so still on foot", okf(onFoot))
              HS.walkFrom = api().getPosition()
              T.log("KEYS down UP")
              HS.walkAt = os.clock()
            end
          end,
          gap = far and 1.4 or 1.0,
        }),
      }
    end, { name = "ecam_hit", each = function(T)
      if HS.shoveFrames and HS.shoveFrames > 0 then
        HS.shoveFrames = HS.shoveFrames - 1
        if ec().busy() then Player.Car:GetICS().Velocity = HS.shove end
      end
      if HS.walkAt and os.clock() - HS.walkAt > 1.0 and not HS.walked then
        HS.walked = true
        T.log("KEYS up UP")
        local p = api().getPosition()
        local d = flat(p, HS.walkFrom)
        T.log("SHOT eh_walk")
        T.log("RESULT %s eh_in: walking after the cancelled shot: %.2f m in 1 s of UP", okf(d > 0.8), d)
      end
    end })
end

-------------------------------------------------------------------------------
-- ecam_jack
-------------------------------------------------------------------------------
local function jackScenario()
  local gone = to():find("gone") ~= nil
  local pass = to():find("pass") ~= nil
  local JS = { bad = {} }
  local function hold() if JS.car and not JS.released then pcall(function() JS.car.amb:SetSpeedCap(0) end) end end
  return runner(function(T)
      -- out first (E, with its own shot), then find a car
      H.modCfg.jackAnim = false  -- (the shot over the old pause; jackmoves has the new one)
      T.log("ecam_jack: %s", gone and "the car taken away mid-shot" or (pass and "from the passenger side" or "from the driver's side"))
    end,
    function()
      return {
        newCycle("ej_out", { check = function(T, c) standardCheck(T, c, shotOn()) end, gap = 0.5 }),
        newCycle("ej_jack", {
          before = function(T, c)
            local a = api()
            local best = H.CJ.findCar(nil, a.getPosition(), JS.bad, nil, 0)
            if not best then T.log("RESULT FAIL set-up: no traffic car with a clear door"); return false end
            JS.car = best
            hold()
            local amb = best.amb
            local m = amb:GetMatrix()
            local half = math.max(amb.LSideDistance, amb.RSideDistance)
            local side = (H.modCfg.carjackDriverSide or {})[string.lower(tostring(MMSTATE.CityName))] or (H.modCfg.carjackDriverSide or {}).default or -1
            if pass then side = -side end
            local c0 = m:GetRow(3)
            local ax = m:GetRow(0)
            local spot = c0 + ax * (side * (half + 1.2)) + m:GetRow(2) * -0.3
            local g = PHYS:Collide(spot + v(0, 2, 0), spot - v(0, 3, 0))
            spot = v(spot.x, g and g.Point.y or c0.y, spot.z)
            local look = c0 - spot
            a.placePed(spot, math.atan(look.x, look.z))
            JS.jack0 = a.jackStats().done
            T.log("ej_jack: traffic #%d '%s', ped at %s by the %s side, facing it", best.i, best.model, vs(spot),
                  pass and "passenger" or "driver's")
            T.log("SHOT ej_before")
          end,
          beforeWait = 1.0,
          midAt = 0.25,
          onMid = function(T, c, st)
            if gone then
              JS.car.amb.Instance.Flags = 0
              JS.released = true
              T.log("ej_jack: car taken away (Flags 0) at %.2f s into the shot", st.t)
            end
          end,
          check = function(T, c)
            local a = api()
            local done = a.jackStats().done > JS.jack0
            local pause = H.modCfg.carjackPause
            if gone then
              local cam = camNow()
              local ok = not done and a.isOnFoot() and cam == "XCam" and c.camPed and c.camPed > 2 and c.camPed < 7 and not ec().busy()
              T.log("RESULT %s ej_jack: car gone mid-shot: jack aborted (%s), on foot %s, camera %s %.1f m from the ped, cut ended '%s'",
                    okf(ok), tostring(a.jackStats().lastAbort), tostring(a.isOnFoot()), cam, c.camPed or -1, tostring(c.last and c.last.ended))
            else
              local ok = done and c.saw and c.kind == "jack" and c.last and c.last.ended == "in" and c.took <= pause + 0.15 and c.camName == "XCam"
                         and (c.camErr or 99) <= 0.5
              T.log("RESULT %s ej_jack: carjack with the shot (%s, ended '%s'): in %.2f s after E (carjackPause %.2f), camera %.2f m from its spot",
                    okf(ok), tostring(c.spot), tostring(c.last and c.last.ended), c.took or -1, pause, c.camErr or -1)
            end
          end,
        }),
      }
    end, { name = "ecam_jack", settle = 1.0, each = function(T) hold() end })
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.ecam_open = open()
  scenarios.ecam_wall = wall()
  scenarios.ecam_stars = starsScenario()
  scenarios.ecam_skip = skipScenario()
  scenarios.ecam_hit = hitScenario()
  scenarios.ecam_jack = jackScenario()
end

return P
