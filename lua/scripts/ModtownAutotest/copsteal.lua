-- Modtown Madness 2 autotest: stealing police cars (cop-steal branch).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   copsteal_stopped [to=off|flee|norespawn]
--       real keys: get out (E), pick a police car standing still (a cop on
--       patrol duty, not chasing) with a clear way to one of its doors,
--       stand 3.5 m out from that door, walk to it (UP), tap E. Verdicts:
--       a police car steal starts; you end up driving the police model
--       where the cop car stood; the cop's own car is out of the world (at
--       its hide spot), the cop is out of pursuit and stays so (never
--       InPursuit, never re-targeted, no chasers registered on its car) for
--       the rest of the run although you're wanted; the crime
--       cop_car_steal made you wanted with 2+ stars; the officer appears
--       at the door, backs off and stands (copStealOfficer "stay"); then
--       real UP / UP+LEFT / release: the police car moves forward, turns
--       and slows down again (nobody else drives it). Busts are held off
--       for the drive. Then a busted respawn (api.forceRespawn): the cop is
--       back on duty at its spawn, not at the hide spot. to=off (copSteal
--       false) is the control: must FAIL (E at the police car does
--       nothing). to=flee: the officer runs off instead (the officer check
--       is then "5 m+ from the door"). to=norespawn skips the respawn.
--       Shots cs_before, cs_jack, cs_officer_out, cs_in_car, cs_overhead,
--       cs_drive, cs_turn, cs_coast, cs_respawn.
--   copsteal_chasing
--       wanted on foot (1 star, busts held off): the first chasing cop that
--       stops near you is stolen (ped put 1 m from its body, real E).
--       FAILs unless you drive it, that cop is never back in pursuit (nor
--       re-targeted: no chasers on its car) for 15 s, you're wanted with 2+
--       stars, and other cops chase you (one in pursuit within 15 s).
--   copsteal_moving [to=fast]
--       real E beside a police car doing 6 m/s+ (sent along the road by the
--       test, the ped re-placed 1 m beside it every frame): must be
--       refused (still on foot, refused counted). to=fast (copStealMaxSpeed
--       100) is the control: must FAIL.
--   copsteal_london: copsteal_stopped (run it with city=london).

local F = {}
local T, H

local function api() return H.onfootApi() end
local function cfg() return H.modCfg end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function lower(s) return string.lower(tostring(s)) end

local function copPos(cop) return cop.Car:GetICS():GetPosition() end

-- horizontal distance from p to a vehCar's body box (full sizes in CarSim.Size)
local function body(p, car)
  local m = car:GetICS():GetMatrix()
  local s = car.CarSim.Size
  local d = p - m:GetRow(3)
  local lx, lz = dot(d, m:GetRow(0)), dot(d, m:GetRow(2))
  local ex, ez = math.max(0, math.abs(lx) - s.x / 2), math.max(0, math.abs(lz) - s.z / 2)
  return math.sqrt(ex * ex + ez * ez)
end

local function ground(p)
  local g = PHYS:Collide(p + v(0, 3, 0), p - v(0, 6, 0))
  return g and g.Point.y
end

local function trafficNear(p, r)
  local n = 0
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb and amb.Instance.Flags ~= 0 and amb:GetMatrix():GetRow(3):Dist(p) < r then n = n + 1 end
  end
  return n
end

local function driverSide()
  local s = cfg().carjackDriverSide or {}
  return s[lower(MMSTATE.CityName)] or s.default or -1
end

-- A way in to a cop car's door: { door, start (3.5 m out), out } or nil.
-- Tries the driver's side first, then the other.
local function approach(cop)
  local car = cop.Car
  local m = car:GetICS():GetMatrix()
  local half = car.CarSim.Size.x / 2
  local r = m:GetRow(0)
  local right = v(r.x, 0, r.z)
  local len = math.sqrt(right.x * right.x + right.z * right.z)
  right = v(right.x / len, 0, right.z / len)
  for _, side in ipairs({ driverSide(), -driverSide() }) do
    local out = right * side
    local door = m:GetRow(3) + out * (half + 0.5)
    local start = door + out * 3.5
    if not PHYS:Collide(start + v(0, 1.0, 0), door + v(0, 1.0, 0)) then
      local gs, gd = ground(start), ground(door)
      if gs and gd and math.abs(gs - gd) < 0.4 and trafficNear(door, 6) == 0 and trafficNear(start, 5) == 0 then
        return { door = door, start = v(start.x, gs, start.z), out = out, side = side }
      end
    end
  end
  return nil
end

-- Room to drive off in a cop car: the drive check (UP 2 s, then UP+LEFT)
-- needs a clear run ahead, else it checks the parking spot (sf cop #16 is
-- parked facing a building: 15.6 m into the wall, then no turn). Rays at
-- bumper height from the car's centre: straight ahead and 25 degrees to
-- each side (LEFT turns it); nil when clear, else what's in the way.
local CLEAR_AHEAD, CLEAR_SIDE = 30, 20 -- m
local function runAhead(cop)
  local m = cop.Car:GetICS():GetMatrix()
  -- (along the car's own slope: sf's hills)
  local f = m:GetRow(2) * -1.0
  local o = m:GetRow(3) + v(0, 1.0, 0)
  local c, s = math.cos(math.rad(25)), math.sin(math.rad(25))
  for _, ray in ipairs({ { f, CLEAR_AHEAD, "ahead" }, { v(f.x * c - f.z * s, f.y, f.z * c + f.x * s), CLEAR_SIDE, "25 deg one side" },
                         { v(f.x * c + f.z * s, f.y, f.z * c - f.x * s), CLEAR_SIDE, "25 deg the other side" } }) do
    local hit = PHYS:Collide(o, o + ray[1] * ray[2])
    if hit then return string.format("%s blocked at %.1f m", ray[3], hit.NormalizedDistance * ray[2]) end
  end
  if trafficNear(o + f * 12, 8) > 0 then return "traffic ahead" end
  return nil
end

-- the AI-map intersection nearest p: (dist, center, index); `valid`: only the
-- ones the hook's resets use (with paths, none of them freeway or alley)
local function nearestIntersection(p, valid)
  local best, bc, bi = math.huge, nil, nil
  for i = 0, AIMAP.NumIntersections - 1 do
    local is = AIMAP:Intersection(i)
    local ok = is and is.NumPaths > 0
    if ok and valid then
      for k = 0, is.NumPaths - 1 do
        local path = is:GetPath(k)
        local fl = path and path.Flags or 0
        if fl & 6 ~= 0 then ok = false end
      end
    end
    if ok then
      local c = is.Center
      local d = flat(c, p)
      if d < best then best, bc, bi = d, c, i end
    end
  end
  return best, bc, bi
end

-- one line on the player car: ICS, instance, reset position, room, velocity
local function carDiag()
  local car = Player.Car
  local ics = car:GetICS():GetPosition()
  local okI, ip = pcall(function() return car.Instance:GetPosition() end)
  local okR, rp = pcall(function() return car.CarSim.ResetPosition end)
  return string.format("ICS %s inst %s reset %s room %s vel %s", T.vecStr(ics), okI and T.vecStr(ip) or "?",
                       okR and T.vecStr(rp) or "?", tostring(car.Instance.CurrentRoom), T.vecStr(car:GetICS().Velocity))
end

local function copLine(T, label, i)
  local cop = AIMAP:Police(i)
  if not cop then return end
  local p = copPos(cop)
  local hide = api().copHideSpot(i)
  local chasers = 0
  pcall(function() chasers = AIMAP.PoliceForce:GetNumChasers(cop.Car) end)
  T.log("%s: cop #%d at %s (%.0f m from you, %.1f m from its hide spot), %.1f m/s, InPursuit %s, PoliceState %s, State %s, ChasePlayers %s, ChaseOpponents %s, chasers on its car %s, room %s",
        label, i, T.vecStr(p), p:Dist(T.carPos()), p:Dist(hide), T.carSpeed(cop.Car), tostring(cop.InPursuit),
        tostring(cop.PoliceState), tostring(cop.State), tostring(cop.ChasePlayers), tostring(cop.ChaseOpponents),
        tostring(chasers), tostring(cop.Car.Instance.CurrentRoom))
end

-- the cops chasing (InPursuit), as a list of indices
local function chasingList()
  local out = {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then out[#out + 1] = i end
  end
  return out
end

-- Watches a stolen cop every frame: InPursuit, chasers on its car, how
-- close its car came to the player, re-targeting.
local function watchStolen(st, i)
  local cop = AIMAP:Police(i)
  if not cop then return end
  st.frames = (st.frames or 0) + 1
  if cop.InPursuit then st.pursuit = (st.pursuit or 0) + 1 end
  local n = 0
  pcall(function() n = AIMAP.PoliceForce:GetNumChasers(cop.Car) end)
  if n > 0 then st.chasersOn = (st.chasersOn or 0) + 1 end
  local okT, ht = pcall(function() return cop.HasChaseTarget end)
  if okT and ht then st.targeted = (st.targeted or 0) + 1 end
  local okC, cap = pcall(function() return cop.SpeedCap end)
  if okC and cap and cap >= 0 then st.capped = (st.capped or 0) + 1 end
  local d = copPos(cop):Dist(T.carPos())
  st.minDist = math.min(st.minDist or math.huge, d)
  local hd = copPos(cop):Dist(api().copHideSpot(i))
  st.maxHide = math.max(st.maxHide or 0, hd)
end

local function stolenVerdict(T, st, i, label)
  local ok = (st.pursuit or 0) == 0 and (st.chasersOn or 0) == 0 and (st.targeted or 0) == 0 and (st.capped or 0) == 0
             and (st.maxHide or 99) < 5
  T.log("RESULT %sstolen cop #%d %s: %d frames watched, in pursuit %d, chasers on its car %d, given a chase target %d, speed-capped %d, its car at most %.1f m from its hide spot, closest %.0f m to you",
        ok and "" or "FAIL ", i, label, st.frames or 0, st.pursuit or 0, st.chasersOn or 0, st.targeted or 0, st.capped or 0,
        st.maxHide or -1, st.minDist or -1)
  return ok
end

local function copyMatrix(m)
  return Matrix34(m.m00, m.m01, m.m02, m.m10, m.m11, m.m12, m.m20, m.m21, m.m22, m.m30, m.m31, m.m32)
end

-- every hit along a segment (each probe restarts just past the last hit)
local function allHits(a, b, max)
  local out, from = {}, a
  local dir = b - a
  local len = dir:Mag()
  if len < 1e-3 then return out end
  dir = dir * (1 / len)
  for _ = 1, max or 6 do
    local h = PHYS:Collide(from, b)
    if not h then break end
    local n = h.Normal
    out[#out + 1] = string.format("%.2f m n(%.2f,%.2f,%.2f) pen %.2f", (h.Point - a):Mag(), n.x, n.y, n.z, h.Penetration or -1)
    from = h.Point + dir * 0.05
    if (from - a):Mag() >= len then break end
  end
  return out
end

-- copsteal_stopped to=probe: where is the stolen car thrown, and why? The
-- mod's eject-to-kerb is off. After the takeover: probes around the spot,
-- then the car is put back on the spot (and variants) and traced.
local function probeSpot(cs, since)
  local spot, m = cs.carAtTap, cs.copMtx
  local p = cs.probe or { step = 0 }
  cs.probe = p
  local function place(label, mtx)
    Player.Car:GetICS():SetMatrix(mtx)
    Player.Car:GetICS().Velocity = v(0, 0, 0)
    Player.Car:GetICS().AngVelocity = v(0, 0, 0)
    p.label, p.frames, p.from = label, 0, mtx:GetRow(3)
    T.log("PROBE place '%s' at %s: %s", label, T.vecStr(mtx:GetRow(3)), carDiag())
  end
  if p.label and p.frames < 4 then
    p.frames = p.frames + 1
    local c = T.carPos()
    T.log("PROBE '%s' frame %d: moved %.2f m (%s) | %s", p.label, p.frames, flat(c, p.from), T.vecStr(c - p.from), carDiag())
    return
  end
  local function shifted(dx, dy, dz)
    local n = copyMatrix(m)
    n.m30, n.m31, n.m32 = m.m30 + dx, m.m31 + dy, m.m32 + dz
    return n
  end
  if p.step == 0 and since > 1.0 then
    p.step = 1
    T.log("PROBE after 1 s the car is at %s, %.1f m from the spot (%s)", T.vecStr(T.carPos()), flat(T.carPos(), spot), carDiag())
    local g = ground(spot)
    T.log("PROBE spot %s, ground under it %s; down from +4 m: %s", T.vecStr(spot), tostring(g),
          table.concat(allHits(spot + v(0, 4, 0), spot - v(0, 4, 0)), "; "))
    local thrown = cs.thrownTo or T.carPos()
    local dir = v(thrown.x - spot.x, 0, thrown.z - spot.z)
    for _, h in ipairs({ 0.3, 0.6, 1.0, 1.5 }) do
      local y = (g or spot.y) + h
      local a = v(spot.x, y, spot.z)
      T.log("PROBE towards the throw (%.1f m) at +%.1f m: %s", dir:Mag(), h, table.concat(allHits(a, a + dir * 1.1), "; "))
    end
    for k = 0, 7 do
      local ang = k * math.pi / 4
      local a = v(spot.x, (g or spot.y) + 0.6, spot.z)
      local b = a + v(math.sin(ang), 0, math.cos(ang)) * 30
      T.log("PROBE dir %d deg at +0.6 m: %s", k * 45, table.concat(allHits(a, b), "; "))
    end
  elseif p.step == 1 then
    p.step = 2; place("back on the spot", copyMatrix(m))
  elseif p.step == 2 then
    p.step = 3; place("spot +2 m up", shifted(0, 2, 0))
  elseif p.step == 3 and since > 2.5 then
    p.step = 4; place("spot +3 m x", shifted(3, 0.3, 0))
  elseif p.step == 4 and since > 3.0 then
    p.step = 5; place("spot -3 m x", shifted(-3, 0.3, 0))
  elseif p.step == 5 and since > 3.5 then
    p.step = 6; place("spot +3 m z", shifted(0, 0.3, 3))
  elseif p.step == 6 and since > 4.0 then
    p.step = 7; place("spot -3 m z", shifted(0, 0.3, -3))
  elseif p.step == 7 and since > 4.5 then
    p.step = 8; place("spot +10 m z", shifted(0, 0.3, 10))
  elseif p.step == 8 and since > 5.0 then
    p.step = 9; place("spot -10 m z", shifted(0, 0.3, -10))
  elseif p.step == 9 and since > 5.5 then
    p.step = 10; place("spot +10 m x", shifted(10, 0.3, 0))
  elseif p.step == 10 and since > 6.0 then
    p.step = 11; place("spot -10 m x", shifted(-10, 0.3, 0))
  elseif p.step == 11 and since > 6.5 then
    T.log("RESULT probe done")
    T.quit()
  end
end

-- copsteal_siren [to=nokey|horn] (copsteal_stopped with to=siren...): in the
-- stolen police car, real G (sirenKey) turns the light bar and siren on,
-- G again off; on again, then E (get out) switches it off. to=horn presses
-- the game's own horn key (H) instead (stock MM2 toggles the siren of a
-- police car with it: measured, no verdict). to=nokey (sirenKey nil) is the
-- control: must FAIL. Shots cs_siren_before, cs_siren_on (from the side),
-- cs_siren_on_chase, cs_siren_off, cs_siren_exit.
local function sirenTest(cs, since)
  local a = api()
  local sr = a.siren
  local st = cs.siren or { step = 0 }
  cs.siren = st
  local key = cs.to == "siren_horn" and "H" or "G"
  local function state(label)
    local s = sr.state()
    T.log("SIREN %s: car '%s' light bar %s (%d lights), active %s, audio %s (police audio %s), sound told %s, toggles %d, refused %d, traffic slowed %d",
          label, lower(Player.Car.CarDamage.Name), tostring(s.hasLights), s.lights, tostring(s.active), s.audio,
          tostring(s.policeAudio), tostring(s.sound), s.toggles, s.refused, s.capped)
    return s
  end
  local function sideCam()
    local m = Player.Car:GetICS():GetMatrix()
    local c, r = m:GetRow(3), m:GetRow(0)
    H.aimFreecam(c + v(r.x, 0, r.z) * 7 + v(0, 2.5, 0), c + v(0, 1.0, 0))
  end
  if st.step == 0 and since > 1.0 then
    st.step = 1
    if cs.to == "siren_nokey" then cfg().sirenKey = nil end
    st.before = state("before")
    T.log("SHOT cs_siren_before")
  elseif st.step == 1 and since > 1.6 then
    st.step = 2
    T.log("KEYS tap %s", key)
    st.tapAt = since
  elseif st.step == 2 and since > st.tapAt + 0.8 then
    st.step = 3
    st.on = state("after the first " .. key)
    sideCam()
  elseif st.step == 3 and since > st.tapAt + 1.3 then
    st.step = 4
    T.log("SHOT cs_siren_on")
  elseif st.step == 4 and since > st.tapAt + 1.9 then
    st.step = 5
    Player.CamView:SetCam(Player.NearCam)
  elseif st.step == 5 and since > st.tapAt + 2.5 then
    st.step = 6
    T.log("SHOT cs_siren_on_chase")
    local ok = st.on.active and (cs.to == "siren_horn" or st.on.sound)
    T.log("RESULT %ssiren on with %s: light bar active %s, siren sound started %s (audio %s)", (ok or cs.to == "siren_horn") and "" or "FAIL ",
          key, tostring(st.on.active), tostring(st.on.sound), st.on.audio)
    if cs.to == "siren_horn" then T.log("RESULT horn key in a police car %s the siren (stock MM2)", st.on.active and "toggles" or "doesn't toggle") end
    T.log("KEYS tap %s", key)
    st.tap2 = since
  elseif st.step == 6 and since > st.tap2 + 0.8 then
    st.step = 7
    local s = state("after the second " .. key)
    T.log("SHOT cs_siren_off")
    if cs.to ~= "siren_horn" then
      T.log("RESULT %ssiren off with %s again: active %s", (not s.active and st.on.active) and "" or "FAIL ", key, tostring(s.active))
    end
    if cs.to == "siren_horn" then T.quit(); return end
    T.log("KEYS tap %s", key)
    st.tap3 = since
  elseif st.step == 7 and since > st.tap3 + 0.8 then
    st.step = 8
    st.on2 = state("on again")
    T.log("KEYS tap E")
    st.exitAt = since
  elseif st.step == 8 and since > st.exitAt + 1.0 then
    st.step = 9
    local s = state("after getting out (the parked police car)")
    T.log("SHOT cs_siren_exit")
    local ok = a.isOnFoot() and st.on2.active and not s.active and sr.stats().offOnExit >= 1
    T.log("RESULT %ssiren off when you get out: on foot %s, was on %s, now %s, switched off on exit %d", ok and "" or "FAIL ",
          tostring(a.isOnFoot()), tostring(st.on2.active), tostring(s.active), sr.stats().offOnExit)
  elseif st.step == 9 and since > st.exitAt + 2.0 then
    T.quit()
  end
end

-------------------------------------------------------------------------------
-- copsteal_stopped
-------------------------------------------------------------------------------
local cs = nil

local function csStopped(mode)
  return {
    node = true,  -- T.nodeTick: the car right after the mod's takeover, before physics
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        cs = { phase = "exit", t = os.clock(), to = mode and (to() ~= "" and mode .. "_" .. to() or mode) or to() }
        T.nodeTick = function(T)
          if not cs or not cs.tapAt or (cs.nodeLogged or 0) >= 2 then return end
          local done = api().copStealStats().done
          if done > (cs.done0 or 0) then
            cs.nodeLogged = (cs.nodeLogged or 0) + 1
            T.log("NODE %d (after the mod's update%s): %s", cs.nodeLogged, cs.nodeLogged == 1 and ", the takeover frame" or "", carDiag())
          end
        end
        local c = cfg()
        if cs.to == "off" then c.copSteal = false end
        if cs.to == "flee" then c.copStealOfficer = "flee" end
        if cs.to:find("noreset") then c.switchResetPhysics = false end
        cs.wantCop = tonumber(cs.to:match("cop(%d+)"))  -- to=cop<n>: steal that cop's car only
        T.log("copsteal_stopped (to=%s): copSteal %s, max speed %.1f m/s, pause %.1f s, officer %s, crime heat %s, police %d",
              cs.to, tostring(c.copSteal), c.copStealMaxSpeed, c.copStealPause, tostring(c.copStealOfficer),
              tostring(c.crimes.cop_car_steal and c.crimes.cop_car_steal.heat), AIMAP.NumPolice)
      end },
    { from = 60, to = 1e9, each = function(T, f)
        if not cs then return end
        local a, now = api(), os.clock()
        local dt = now - cs.t
        local function go(phase) cs.phase, cs.t = phase, now end
        if cs.stolen then watchStolen(cs.watch, cs.i) end

        if cs.phase == "exit" then
          -- (standing: out of a car whose door opens takes a second)
          if a.isOnFoot() and not a.jackInProgress() then T.log("got out (E)"); go("find")
          elseif T.carSpeed() < 1 and f >= (cs.nextTap or 60) then T.log("KEYS tap E"); cs.nextTap = f + 30
          elseif dt > 10 then T.log("RESULT FAIL never got out of your car"); T.quit() end
        elseif cs.phase == "find" then
          -- (the nearest with a clear run ahead; with none, the nearest at all)
          local best, boxed
          local blockedN = 0
          for i = 0, AIMAP.NumPolice - 1 do
            local cop = AIMAP:Police(i)
            if cop and cop.Car and not cop.IsDamagedOut and not cop.InPursuit and T.carSpeed(cop.Car) < 0.3
               and not (cs.bad and cs.bad[i]) and (cs.wantCop == nil or cs.wantCop == i) then
              local ap = approach(cop)
              if ap then
                local d = copPos(cop):Dist(a.getPosition())
                local why = runAhead(cop)
                if why then
                  blockedN = blockedN + 1
                  T.log("  cop #%d %.0f m off: no clear run ahead (%s)", i, d, why)
                  if not boxed or d < boxed.d then boxed = { i = i, cop = cop, ap = ap, d = d } end
                elseif not best or d < best.d then best = { i = i, cop = cop, ap = ap, d = d } end
              end
            end
          end
          if not best and boxed then
            T.log("no standing police car with a clear run ahead (%d boxed in): taking cop #%d anyway", blockedN, boxed.i)
            best = boxed
          end
          if not best then
            T.log("RESULT FAIL no standing police car with a clear way to a door (%d police)", AIMAP.NumPolice); T.quit(); return
          end
          cs.i, cs.cop, cs.ap = best.i, best.cop, best.ap
          cs.base = lower(best.cop.Car.CarDamage.Name)
          cs.where = copPos(best.cop)
          local m = best.cop.Car:GetICS():GetMatrix()
          cs.fwd = m:GetRow(2) * -1.0
          -- the officer gets out at the driver's door (maybe the far side from you)
          cs.officerDoor = a.carjack.doorSpot(m, best.cop.Car.CarSim.Size.x / 2, driverSide())
          T.log("target: cop #%d '%s' %.0f m from the ped, %.2f m/s, door side %d (driver side %d), PoliceState %s, State %s",
                best.i, cs.base, best.d, T.carSpeed(best.cop.Car), best.ap.side, driverSide(), tostring(best.cop.PoliceState),
                tostring(best.cop.State))
          copLine(T, "before", cs.i)
          local h = math.atan(best.ap.door.x - best.ap.start.x, best.ap.door.z - best.ap.start.z)
          a.placePed(best.ap.start, h)
          go("walk_wait")
        elseif cs.phase == "walk_wait" and dt > 0.8 then
          T.log("ped 3.5 m out from the door, %.2f m from the cop car's body", body(a.getPosition(), cs.cop.Car))
          T.log("KEYS down UP")
          go("walk")
        elseif cs.phase == "walk" then
          local d = body(a.getPosition(), cs.cop.Car)
          if d < 0.75 or dt > 3.5 then
            T.log("KEYS release")
            T.log("walked to the cop car: %.2f m from its body after %.1f s", d, dt)
            go("tap_wait")
          end
        elseif cs.phase == "tap_wait" and dt > 0.35 then
          local d = body(a.getPosition(), cs.cop.Car)
          cs.started0 = a.copStealStats().started
          cs.done0 = a.copStealStats().done
          cs.eject0 = a.copStealStats().ejected or 0
          cs.carAtTap = copPos(cs.cop)
          cs.copMtx = copyMatrix(cs.cop.Car:GetICS():GetMatrix())
          if cs.to:find("probe") then cfg().copStealEjectDistance = 1e9 end  -- (see where it really goes)
          T.log("SHOT cs_before")
          T.log("tap E at police car #%d '%s' (%.2f m/s), ped %.2f m from its body", cs.i, cs.base, T.carSpeed(cs.cop.Car), d)
          T.log("KEYS tap E")
          cs.tapAt = now
          go("watch")
        elseif cs.phase == "watch" then
          local st = a.copStealStats()
          if not cs.jackAt and st.started > cs.started0 then
            cs.jackAt = now
            for _, d in ipairs(a.carjack.drivers()) do if d.officer then cs.officer = d end end
            T.log("SHOT cs_jack")
            T.log("police car steal started %.2f s after the tap; officer %s", now - cs.tapAt,
                  cs.officer and string.format("'%s' %.2f m from the door", tostring(cs.officer.model), flat(cs.officer.pos, cs.officerDoor)) or "none")
            local ch = a.lastEnterChoice()
            if ch and ch.cands then
              for _, c in ipairs(ch.cands) do T.log("  E candidate %s%s %.2f m score %.2f", c.kind, c.index and ("#" .. c.index) or "", c.dist, c.score) end
            end
          end
          if not cs.jackAt and now - cs.tapAt > 2.0 then
            local s = a.inputStats()
            local ch = a.lastEnterChoice()
            T.log("RESULT FAIL police car steal: E at the stopped police car didn't start one (on foot %s, presses %d, handled %d, refused %d, last choice %s)",
                  tostring(a.isOnFoot()), s.presses, s.handled, st.refused, ch and ch.target and ch.target.kind or "none")
            T.quit()
            return
          end
          if not cs.jackAt then return end
          local since = now - cs.jackAt
          if cs.officer then
            local dd = flat(cs.officer.pos, cs.officerDoor)
            if since <= 1.0 then cs.minDoor1 = math.min(cs.minDoor1 or 1e9, dd) end
            cs.maxAway = math.max(cs.maxAway or 0, dd)
          end
          if not cs.offShot and since > 0.4 then cs.offShot = true; T.log("SHOT cs_officer_out") end
          if not a.isOnFoot() and not cs.inAt then
            cs.inAt = now
            T.log("in the car %.2f s after the steal started", since)
            cs.stolen = true
            cs.watch = {}
            cs.bustTime0 = cfg().bustTime
            cfg().bustTime = 999  -- (held off for the drive)
          end
          if cs.inAt and (cs.trace or 0) < 12 then
            cs.trace = (cs.trace or 0) + 1
            local box = a.copStealStats().lastBox
            local lr = a.copStealStats().lastRoom
            if cs.trace == 1 and lr then
              T.log("rooms at the takeover: player car %s before filing, %s after; the cop car's %s; placed at %s, ICS right after %s",
                    tostring(lr.before), tostring(lr.after), tostring(lr.cop), T.vecStr(lr.where), T.vecStr(lr.placed))
            end
            T.log("TRACE %d: car %s vel %s room %s%s", cs.trace, T.vecStr(T.carPos()), T.vecStr(Player.Car:GetICS().Velocity),
                  tostring(Player.Car.Instance.CurrentRoom), cs.trace == 1 and (" | box " .. (box and #box > 0 and table.concat(box, ", ") or "clear")) or "")
            if cs.trace == 1 then cs.thrownTo = T.carPos() end
            if cs.trace <= 3 then
              T.log("TRACE %d: %s", cs.trace, carDiag())
              local d, c, k = nearestIntersection(T.carPos(), true)
              local d2, c2, k2 = nearestIntersection(cs.carAtTap, true)
              T.log("TRACE %d: nearest valid intersection to the car #%s %s %.1f m; to the cop's spot #%s %s %.1f m",
                    cs.trace, tostring(k), c and T.vecStr(c) or "-", d, tostring(k2), c2 and T.vecStr(c2) or "-", d2)
            end
          end
          if cs.inAt and not cs.inCheck and now - cs.inAt > 0.2 then
            local name = lower(Player.Car.CarDamage.Name)
            -- (a spot the physics throws the car out of: the mod puts it at the nearest kerb; then that's where it should be)
            local st = a.copStealStats()
            cs.ref = cs.carAtTap
            if (st.ejected or 0) > (cs.eject0 or 0) and st.lastEject then
              cs.ejected = st.lastEject
              cs.ref = st.lastEject.kerb
              T.log("the car was thrown from its spot to %s; the mod put it at the kerb %s, %.1f m from the spot",
                    T.vecStr(st.lastEject.thrownTo), T.vecStr(st.lastEject.kerb), flat(st.lastEject.kerb, cs.carAtTap))
            end
            local moved = T.carPos():Dist(cs.ref)
            -- (since copcar-polish the car must be where the cop car stood: thrown off and put at a kerb FAILs)
            local fromSpot = T.carPos():Dist(cs.carAtTap)
            cs.inCheck = { ok = not a.isOnFoot() and name == cs.base and fromSpot < 3 and not cs.ejected, name = name, moved = fromSpot }
            local crimes = a.crimes()
            local last = crimes[#crimes]
            T.log("in-car check: driving '%s' at %s (%.1f m from where the cop car stood); crime %s; wanted %d heat %.0f",
                  name, T.vecStr(T.carPos()), moved, last and string.format("'%s' %s", last.kind, last.seen and "counted" or "unseen") or "none",
                  a.getWanted(), a.getHeat())
            copLine(T, "just after", cs.i)
            local lift = a.copStealStats().lastLift
            T.log("the police car's centre stood %s above the ground (lifted %s)", lift and lift.above and string.format("%.2f m", lift.above) or "?",
                  tostring(lift and lift.lifted))
            cs.crime = last
          end
          if cs.to:find("probe") and cs.inAt then probeSpot(cs, now - cs.inAt); return end
          if cs.to:match("^siren") and cs.inAt then sirenTest(cs, now - cs.inAt); return end
          cs.maxWanted = math.max(cs.maxWanted or 0, a.getWanted())
          if cs.inAt and not cs.inShot and now - cs.inAt > 0.5 then cs.inShot = true; T.log("SHOT cs_in_car") end
          -- from above: the police car and the officer
          if since > 1.5 and since < 4.2 then
            local c = T.carPos()
            local dp = cs.officer and cs.officer.pos or cs.ap.door
            local mid = v((c.x + dp.x) / 2, c.y, (c.z + dp.z) / 2)
            H.aimFreecam(mid + cs.ap.out * 9 + v(0, 12, 0), mid)
          end
          if since > 3.5 and not cs.ovShot then cs.ovShot = true; T.log("SHOT cs_overhead") end
          if since > 4.2 and not cs.camBack then cs.camBack = true; Player.CamView:SetCam(Player.NearCam) end
          if since > 6.0 and not cs.officerJudged then
            cs.officerJudged = true
            if not cs.officer then
              T.log("RESULT %sofficer: nobody got out", cfg().copStealOfficer and "FAIL " or "")
            else
              local o = cs.officer
              local okDoor = (cs.minDoor1 or 99) <= 1.5
              local dd = flat(o.pos, cs.officerDoor)
              local okStay
              local runs = cfg().copStealOfficer == "stay" and cfg().officerRuns  -- (gta-street: after you once you drive off)
              if runs then
                okStay = o.phase == "chase" and o.chased == true
              elseif cfg().copStealOfficer == "stay" then
                okStay = o.phase == "watch" and dd >= 1.5 and dd <= cfg().copStealOfficerBackOff + 3
              else
                okStay = (cs.maxAway or 0) >= 5
              end
              T.log("RESULT %sofficer at the door: '%s' outfit %s, closest %.2f m from the door in the first 1 s",
                    okDoor and "" or "FAIL ", tostring(o.model), tostring(o.variant), cs.minDoor1 or -1)
              T.log("RESULT %sofficer %s: now %.1f m from the door, phase %s (furthest %.1f m)", okStay and "" or "FAIL ",
                    runs and "runs after you" or cfg().copStealOfficer == "stay" and "stays by the car" or "flees", dd, tostring(o.phase), cs.maxAway or 0)
            end
          end
          -- the drive: UP, UP+LEFT, release
          if since > 4.5 and not cs.driveAt then
            cs.driveAt = now
            cs.d0 = T.carPos()
            local m = Player.Car:GetICS():GetMatrix()
            cs.fwd0 = m:GetRow(2) * -1.0
            cs.preDriveMoved = cs.d0:Dist(cs.ref or cs.carAtTap)
            T.log("drive: KEYS down UP from %s (%.1f m from where the cop car stood: it stayed put while you sat in it?)",
                  T.vecStr(cs.d0), cs.preDriveMoved)
            T.log("KEYS down UP")
          end
          if cs.driveAt then
            local dd = now - cs.driveAt
            if dd > 2.0 and not cs.upCheck then
              local p = T.carPos()
              local along = dot(p - cs.d0, cs.fwd0)
              cs.upCheck = { along = along, speed = T.carSpeed() }
              T.log("SHOT cs_drive")
              T.log("after 2 s of UP: %.1f m along the car's facing, %.1f m/s", along, cs.upCheck.speed)
              T.log("KEYS down LEFT")
              local m = Player.Car:GetICS():GetMatrix()
              cs.fwd1 = m:GetRow(2) * -1.0
              cs.turnFrom = dd
            end
            -- UP+LEFT for 1.2 s; traffic sometimes pins the car (a bus alongside): then steer
            -- straight for 1 s and try once more
            if cs.turnFrom and dd > cs.turnFrom + 1.2 and not cs.turnCheck then
              local m = Player.Car:GetICS():GetMatrix()
              local f2 = m:GetRow(2) * -1.0
              local h1, h2 = math.atan(cs.fwd1.x, cs.fwd1.z), math.atan(f2.x, f2.z)
              local turn = math.deg(h2 - h1)
              while turn > 180 do turn = turn - 360 end
              while turn < -180 do turn = turn + 360 end
              cs.turnTries = (cs.turnTries or 0) + 1
              T.log(cs.turnTries == 1 and "SHOT cs_turn" or "SHOT cs_turn2")
              T.log("after 1.2 s of UP+LEFT: turned %.1f degrees (try %d)", turn, cs.turnTries)
              if math.abs(turn) <= 10 and cs.turnTries < 2 then
                T.log("hardly turned (blocked by traffic?): KEYS up LEFT, try again in 1 s")
                T.log("KEYS up LEFT")
                cs.retryAt = dd + 1.0
                cs.turnFrom = nil
              else
                cs.turnCheck = { turn = turn, tries = cs.turnTries }
                T.log("KEYS release")
                cs.relSpeed = T.carSpeed()
                cs.relAt = dd
              end
            end
            if cs.retryAt and dd > cs.retryAt then
              cs.retryAt = nil
              cs.fwd1 = Player.Car:GetICS():GetMatrix():GetRow(2) * -1.0
              cs.turnFrom = dd
              T.log("KEYS down LEFT")
            end
            if cs.relAt and dd > cs.relAt + 2.3 and not cs.coastCheck then
              cs.coastCheck = { speed = T.carSpeed() }
              T.log("SHOT cs_coast")
              T.log("2.3 s after letting go: %.1f m/s (was %.1f m/s)", cs.coastCheck.speed, cs.relSpeed or -1)
              local u, t2, c2 = cs.upCheck, cs.turnCheck, cs.coastCheck
              local okDrive = u.along > 4 and u.speed > 3 and math.abs(t2.turn) > 10 and c2.speed < (cs.relSpeed or 0)
              T.log("RESULT %sdriving the police car: %.1f m forward in 2 s of UP (%.1f m/s), turned %.1f degrees with LEFT, %.1f -> %.1f m/s after letting go",
                    okDrive and "" or "FAIL ", u.along, u.speed, t2.turn, cs.relSpeed or -1, c2.speed)
              -- verdicts on the steal itself
              local c = cs.inCheck or { ok = false, name = lower(Player.Car.CarDamage.Name), moved = -1 }
              local okIn = c.ok and (cs.preDriveMoved or 99) < 3 and not cs.ejected
              T.log("RESULT %spolice car steal: driving '%s' (want '%s'), %.1f m from %s just after, %.1f m 4 s later, in %.2f s after the steal started",
                    okIn and "" or "FAIL ", c.name, cs.base, c.moved, cs.ejected and "the kerb it was put at (thrown off its spot)" or "where it stood",
                    cs.preDriveMoved or -1, cs.inAt and (cs.inAt - cs.jackAt) or -1)
              local crimeOk = cs.crime and cs.crime.kind == "cop_car_steal" and cs.crime.seen
              T.log("RESULT %swanted after stealing a police car: %d stars at most (crime %s)", (crimeOk and (cs.maxWanted or 0) >= 2) and "" or "FAIL ",
                    cs.maxWanted or 0, cs.crime and string.format("'%s' %s", cs.crime.kind, cs.crime.seen and "counted" or "not counted") or "none")
              local stolen = a.stolenCops()[cs.i]
              T.log("stolen record: hidden %s, base '%s', re-cancelled %s; stats: rehidden %d", tostring(stolen and stolen.hidden),
                    tostring(stolen and stolen.basename), tostring(stolen and stolen.recancelled), a.copStealStats().rehidden)
              copLine(T, "after the drive", cs.i)
              local ch = chasingList()
              T.log("cops chasing now: %d (%s)", #ch, table.concat(ch, ", "))
              stolenVerdict(T, cs.watch, cs.i, "out of the chase while you drive it")
            end
            if cs.coastCheck and not cs.respawnAsked and now - cs.driveAt > cs.relAt + 3.3 then
              cs.respawnAsked = true
              if cs.to == "norespawn" then T.quit(); return end
              cs.stolen = false
              T.log("busted respawn (api.forceRespawn)")
              a.forceRespawn("busted")
              cs.respawnAt = now
            end
            if cs.respawnAt and not cs.restoreJudged and now - cs.respawnAt > 4.5 then
              cs.restoreJudged = true
              local cop = AIMAP:Police(cs.i)
              local hd = copPos(cop):Dist(a.copHideSpot(cs.i))
              local any = next(a.stolenCops()) ~= nil
              local ok = hd > 1000 and not any and cop.ChasePlayers
              T.log("SHOT cs_respawn")
              copLine(T, "after the respawn", cs.i)
              T.log("RESULT %scop back on duty after the respawn: %.0f m from its hide spot, stolen list %s, ChasePlayers %s, restored %d (on foot %s)",
                    ok and "" or "FAIL ", hd, any and "not empty" or "empty", tostring(cop.ChasePlayers),
                    a.copStealStats().restored, tostring(a.isOnFoot()))
            end
            if cs.restoreJudged and now - cs.respawnAt > 5.5 then T.quit() end
          end
        end
      end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- copsteal_chasing
-------------------------------------------------------------------------------
local cc = nil
-- a chasing cop that sat still this close for 1 s counts as "stopped near you" (it often stops behind
-- traffic 30-40 m short of an on-foot player; the ped is then put next to it)
local cfgStopNear = 45
local function csChasing()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        cc = { phase = "exit", t = os.clock() }
        cfg().bustTime = 999
        cfg().starEvery = 1e9
        T.log("copsteal_chasing: busts held off")
      end },
    { from = 60, to = 1e9, each = function(T, f)
        if not cc then return end
        local a, now = api(), os.clock()
        local dt = now - cc.t
        local function go(phase) cc.phase, cc.t = phase, now end
        if cc.watch then watchStolen(cc.watch, cc.i) end
        if cc.phase == "exit" then
          if a.isOnFoot() and not a.jackInProgress() then
            T.log("got out (E)")
            a.raiseWanted("test")
            T.log("wanted %d", a.getWanted())
            go("wait")
          elseif T.carSpeed() < 1 and f >= (cc.nextTap or 60) then T.log("KEYS tap E"); cc.nextTap = f + 30
          elseif dt > 10 then T.log("RESULT FAIL never got out of your car"); T.quit() end
        elseif cc.phase == "wait" then
          -- a chasing cop that has stopped near you
          local here = a.getPosition()
          local pick
          for _, i in ipairs(chasingList()) do
            local cop = AIMAP:Police(i)
            local d = copPos(cop):Dist(here)
            if d < cfgStopNear and T.carSpeed(cop.Car) < 0.5 then
              cc.still = cc.still or {}
              cc.still[i] = (cc.still[i] or 0) + 1
              if cc.still[i] > 60 and (not pick or d < pick.d) then pick = { i = i, cop = cop, d = d } end
            elseif cc.still then
              cc.still[i] = nil
            end
          end
          if math.floor(dt) ~= cc.lastSec then
            cc.lastSec = math.floor(dt)
            local parts = {}
            for _, i in ipairs(chasingList()) do
              local cop = AIMAP:Police(i)
              parts[#parts + 1] = string.format("#%d %.0f m %.1f m/s", i, copPos(cop):Dist(here), T.carSpeed(cop.Car))
            end
            T.log("CHASE %ds: %s", cc.lastSec, table.concat(parts, "; "))
          end
          if pick then
            cc.i, cc.cop = pick.i, pick.cop
            cc.base = lower(pick.cop.Car.CarDamage.Name)
            go("place")
          elseif dt > 60 then
            T.log("RESULT FAIL no chasing cop stopped near you in 60 s"); T.quit()
          end
        elseif cc.phase == "place" then
          -- 1 m out from its body on the side nearer you (clear of walls)
          local car = cc.cop.Car
          local m = car:GetICS():GetMatrix()
          local r = m:GetRow(0)
          local half = car.CarSim.Size.x / 2
          local here = a.getPosition()
          local best
          for _, side in ipairs({ 1, -1 }) do
            local p = m:GetRow(3) + v(r.x, 0, r.z) * (side * (half + 1.0))
            if not PHYS:Collide(m:GetRow(3) + v(0, 1, 0), p + v(0, 1, 0)) then
              if not best or p:Dist(here) < best:Dist(here) then best = p end
            end
          end
          best = best or (m:GetRow(3) + v(r.x, 0, r.z) * (half + 1.0))
          local c = m:GetRow(3)
          a.placePed(best, math.atan(c.x - best.x, c.z - best.z))
          T.log("ped put %.2f m from chasing cop #%d's body ('%s')", body(a.getPosition(), car), cc.i, cc.base)
          go("tap_wait")
        elseif cc.phase == "tap_wait" and dt > 0.4 then
          cc.started0 = a.copStealStats().started
          T.log("SHOT cc_before")
          T.log("KEYS tap E")
          cc.tapAt = now
          go("steal")
        elseif cc.phase == "steal" then
          if not a.isOnFoot() then
            cc.inAt = now
            local name = lower(Player.Car.CarDamage.Name)
            T.log("in the car %.2f s after the tap: driving '%s' (want '%s')", now - cc.tapAt, name, cc.base)
            cc.ok = name == cc.base
            cc.watch = {}
            cc.sawOther = false
            copLine(T, "just after", cc.i)
            go("after")
          elseif dt > 2.5 then
            local st = a.copStealStats()
            T.log("RESULT FAIL E at a stopped chasing cop didn't get you its car (started %d -> %d, refused %d, aborted %d %s)",
                  cc.started0, st.started, st.refused, st.aborted, tostring(st.lastAbort))
            T.quit()
          end
        elseif cc.phase == "after" then
          cc.maxWanted = math.max(cc.maxWanted or 0, a.getWanted())
          for _, i in ipairs(chasingList()) do if i ~= cc.i then cc.sawOther = true end end
          if dt > 1.0 and not cc.shot1 then cc.shot1 = true; T.log("SHOT cc_in_car") end
          if math.floor(dt) ~= cc.lastSec2 then
            cc.lastSec2 = math.floor(dt)
            local ch = chasingList()
            local parts = {}
            for _, i in ipairs(ch) do parts[#parts + 1] = string.format("#%d %.0f m", i, copPos(AIMAP:Police(i)):Dist(T.carPos())) end
            T.log("AFTER %ds: wanted %d, chasing %s", cc.lastSec2, a.getWanted(), table.concat(parts, "; "))
          end
          if dt > 15 then
            T.log("RESULT %sstole the chasing cop's car: '%s'", cc.ok and "" or "FAIL ", lower(Player.Car.CarDamage.Name))
            stolenVerdict(T, cc.watch, cc.i, "out of the chase")
            T.log("RESULT %swanted %d stars at most after the steal; other cops chasing: %s", (cc.maxWanted or 0) >= 2 and "" or "FAIL ",
                  cc.maxWanted or 0, tostring(cc.sawOther))
            if not cc.sawOther then T.log("RESULT FAIL no other cop chased you after the steal") end
            copLine(T, "end", cc.i)
            T.log("SHOT cc_end")
            go("end")
          end
        elseif cc.phase == "end" and dt > 1.0 then
          T.quit()
        end
      end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- copsteal_moving
-------------------------------------------------------------------------------
local cm = nil
local function csMoving()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        cm = { phase = "exit", t = os.clock(), to = to() }
        if cm.to == "fast" then cfg().copStealMaxSpeed = 100 end
        T.log("copsteal_moving (to=%s): copStealMaxSpeed %.1f m/s", cm.to, cfg().copStealMaxSpeed)
      end },
    { from = 60, to = 1e9, each = function(T, f)
        if not cm then return end
        local a, now = api(), os.clock()
        local dt = now - cm.t
        local function go(phase) cm.phase, cm.t = phase, now end
        -- the test drives the cop: it chases another cop's car (a "perp" that
        -- isn't you) with a chase target far along its facing
        if cm.cop and cm.phase ~= "end" then
          pcall(function()
            cm.cop:SetChaseTarget(cm.goal)
            cm.cop.ChaseRange = 5000
          end)
        end
        local function spot()
          local car = cm.cop.Car
          local m = car:GetICS():GetMatrix()
          local r = m:GetRow(0)
          return m:GetRow(3) + v(r.x, 0, r.z) * (cm.side * (car.CarSim.Size.x / 2 + 1.0)), m
        end
        if cm.phase == "exit" then
          if a.isOnFoot() and not a.jackInProgress() then T.log("got out (E)"); go("send")
          elseif T.carSpeed() < 1 and f >= (cm.nextTap or 60) then T.log("KEYS tap E"); cm.nextTap = f + 30
          elseif dt > 10 then T.log("RESULT FAIL never got out of your car"); T.quit() end
        elseif cm.phase == "send" then
          local here = a.getPosition()
          local list = {}
          for i = 0, AIMAP.NumPolice - 1 do
            local cop = AIMAP:Police(i)
            if cop and cop.Car and not cop.IsDamagedOut and not cop.InPursuit then
              list[#list + 1] = { i = i, cop = cop, d = copPos(cop):Dist(here) }
            end
          end
          table.sort(list, function(x, y) return x.d < y.d end)
          if #list < 2 then T.log("RESULT FAIL need two cops"); T.quit(); return end
          local c, perp = list[1], list[#list]
          cm.i, cm.cop = c.i, c.cop
          local m = c.cop.Car:GetICS():GetMatrix()
          local fwd = m:GetRow(2) * -1.0
          cm.goal = m:GetRow(3) + fwd * 400
          -- (range and target before its next update: beyond ChaseRange it gives up at once)
          c.cop.ChaseRange = 5000
          local ok = c.cop:ChaseVehicle(perp.cop.Car)
          pcall(function() c.cop:SetChaseTarget(cm.goal) end)
          T.log("cop #%d (%.0f m off) sent off (ChaseVehicle(cop #%d's car) %s) towards a point 400 m ahead", c.i, c.d, perp.i, tostring(ok))
          go("speed")
        elseif cm.phase == "speed" then
          local s = T.carSpeed(cm.cop.Car)
          if s > 6 and dt > 1.0 then
            -- a side of it with no wall
            local car = cm.cop.Car
            local m = car:GetICS():GetMatrix()
            cm.side = nil
            for _, side in ipairs({ -1, 1 }) do
              cm.side = side
              local p = spot()
              if not PHYS:Collide(m:GetRow(3) + v(0, 1, 0), p + v(0, 1, 0)) then break end
            end
            T.log("cop #%d at %.1f m/s: ped beside it", cm.i, s)
            go("follow")
          elseif dt > 20 then
            T.log("RESULT FAIL the cop never got up to 6 m/s (%.1f m/s, InPursuit %s)", s, tostring(cm.cop.InPursuit)); T.quit()
          end
        elseif cm.phase == "follow" or cm.phase == "after" then
          if a.isOnFoot() then
            local p, m = spot()
            local fwd = m:GetRow(2) * -1.0
            a.placePed(p, math.atan(fwd.x, fwd.z))
          end
          if cm.phase == "follow" and dt > 0.3 then
            cm.speedAtTap = T.carSpeed(cm.cop.Car)
            local st = a.copStealStats()
            cm.presses0, cm.started0, cm.refused0 = a.inputStats().presses, st.started, st.refused
            T.log("tap E beside cop #%d at %.1f m/s, ped %.2f m from its body", cm.i, cm.speedAtTap, body(a.getPosition(), cm.cop.Car))
            T.log("KEYS tap E")
            T.log("SHOT cm_tap")
            go("after")
          elseif cm.phase == "after" and dt > 1.5 then
            local st = a.copStealStats()
            local presses = a.inputStats().presses - cm.presses0
            local name = lower(Player.Car.CarDamage.Name)
            T.log("SHOT cm_after")
            T.log("after the E: %d press(es), on foot %s, driving '%s', steals started %d, refused %d (last: %s %.1f m/s)",
                  presses, tostring(a.isOnFoot()), name, st.started - cm.started0, st.refused - cm.refused0,
                  tostring(st.lastRefused and st.lastRefused.why), st.lastRefused and st.lastRefused.speed or -1)
            if presses < 1 then
              T.log("RESULT FAIL the E wasn't seen: no verdict")
            elseif st.started > cm.started0 or not a.isOnFoot() then
              T.log("RESULT FAIL got a police car moving at %.1f m/s (on foot %s, driving '%s')", cm.speedAtTap, tostring(a.isOnFoot()), name)
            else
              T.log("RESULT ok E refused at a police car moving %.1f m/s", cm.speedAtTap)
            end
            pcall(function() cm.cop:CancelPursuit(); cm.cop:StopSiren() end)
            go("end")
          end
        elseif cm.phase == "end" and dt > 1.0 then
          T.quit()
        end
      end },
    { at = 1e9, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.copsteal_stopped = csStopped()
  scenarios.copsteal_london = csStopped()
  scenarios.copsteal_siren = csStopped("siren")
  scenarios.copsteal_chasing = csChasing()
  scenarios.copsteal_moving = csMoving()
end

return F
