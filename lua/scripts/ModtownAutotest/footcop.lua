-------------------------------------------------------------------------------
-- A cop on foot (foot-cops branch, 2026-12-22): footcop.lua, footCop*.
--
--   fcop_outfits
--       pedmodel_man's 48 outfits, eight at a time on the open road, a shot
--       of each group from in front (oa_0 = outfits 0-7, left to right as
--       seen, ... oa_5 = 40-47). To pick footCopOutfit.
--
--   fcop to=<mode>[_<stars>] [city=london]
--       You on foot off the road where a chasing cop can't drive (sf: the
--       open apron by the Ferry Building, ~20 m from a lane; London: the
--       grass by Parliament, 24 m), <stars> (default 2), standing until an
--       officer gets out (within 60 s). The first chasing cop is put 20 m
--       from you in plain view and kept there until then, the others are
--       kept where they are for good (a cop that drives up to you busts you
--       itself in 2 s; to=<mode>_<stars>_free: none held). ..._street: sf,
--       by the road among buildings. Then:
--         stand  go on standing: he runs up and busts you
--         run    real UP + SPACE away from him, turning off walls: does he
--                lose you? (up to 60 s)
--         walk   real UP away from him: he catches you
--         car    your car is put 6 m from you, real E into it, wait: he
--                goes back, his car drives on
--         steal  you're put at his car's other side, real E: it's yours,
--                he stands by (no second officer)
--         wall   you're put behind a wall 8-44 m from him: he mustn't come
--                through it
--         gap    your car is put bumper to bumper with his, between him and
--                you: he runs round them
--         fps    busts off, standing 20 s: fps from 5 s on, and what
--                footcop.lua costs a frame (compare cfg=footCop:false)
--       FO lines (4 a second): his phase, distance, his and your speed, his
--       car's drift and speed. Checked every frame, any mode: no wall
--       between two of his positions, not inside a car's body, his car
--       within 4 m of where he left it. RESULT per mode; RESULT FAIL when a
--       check fails or he never gets out. Shots fo_out, fo_near, fo_end.
--       Control: cfg=footCop:false (FAILs: nobody gets out).
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

-- a fixed close camera at c towards at (level; XCam: the free camera never
-- goes under 10 m above the ground)
local camM = Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0)
function P.closeCam(c, at)
  local cam = Player.XCam
  camM.m30, camM.m31, camM.m32 = at.x, at.y, at.z
  cam.Target = camM
  cam.Azimuth = math.atan(c.x - at.x, c.z - at.z)
  cam.Distance = flat(c, at)
  cam.Height, cam.Incline = c.y - at.y, 0
  if not Player.CamView:IsCurrentCamera(cam) then Player.CamView:SetCam(cam) end
end

local OF = nil
local function outfits()
  return {
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 60, run = function(T)
        local m = Player.Car.Instance:GetMatrix()
        local c, r, b = m:GetRow(3), m:GetRow(0), m:GetRow(2)
        local r2, f = v(r.x, 0, r.z), v(-b.x, 0, -b.z)
        OF = { peds = {}, at = {}, mid = c + f * 10, f = f }
        H.modCfg.carJobs, H.modCfg.carJobFirstDelay = false, 999
        local hit = PHYS:Collide(v(OF.mid.x, c.y + 3, OF.mid.z), v(OF.mid.x, c.y - 12, OF.mid.z))
        OF.y = hit and hit.Point.y or c.y
        T.log("car at y %.2f, ground there %.2f", c.y, OF.y)
        for k = 0, 7 do
          local p = pedScriptedPed()
          p:Init("pedmodel_man")
          pcall(function() p.SnapToGround = false end)
          OF.peds[k] = p
          -- facing the camera, which looks along f from the car's side
          local q = OF.mid + r2 * ((k - 3.5) * 0.85)
          OF.at[k] = v(q.x, OF.y, q.z)
        end
        OF.n = 0
      end },
    { from = 61, to = 520, each = function(T, frame)
        for k = 0, 7 do
          local p, q = OF.peds[k], OF.at[k]
          local f = OF.f
          p:SetMatrix(Matrix34(f.z, 0, -f.x, 0, 1, 0, f.x, 0, f.z, q.x, q.y, q.z))
          p:SetPosition(q)
          p:Update()
        end
        local n = math.floor((frame - 61) / 75)
        if n <= 5 and (frame - 61) % 75 == 0 then
          for k = 0, 7 do OF.peds[k].Variant = n * 8 + k end
          T.log("outfits %d-%d (count %s)", n * 8, n * 8 + 7, tostring(OF.peds[0].VariantCount))
        end
        P.closeCam(v(OF.mid.x, OF.y + 1.0, OF.mid.z) - OF.f * 4.6, v(OF.mid.x, OF.y + 1.0, OF.mid.z))
        if n <= 5 and (frame - 61) % 75 == 40 then T.log("SHOT oa_%d", n) end
      end },
    { at = 560, done = true },
  }
end

-------------------------------------------------------------------------------
-- fcop
-------------------------------------------------------------------------------
local FO = nil
local SPOT = {
  sf = { start = v(-40.0, 6, -66.0), car = v(-60, 6, -90), d = v(-1, 0, 0) },
  sfwall = { start = v(-81.1, 3, 27.4), car = v(-75.4, 3, 28.7), d = v(-0.82, 0, 0.57) },
  london = { start = v(421.28, 3, 567.0), car = v(428.0, 3, 590.0), d = v(-0.8, 0, -0.6) },
}
local function groundY(x, z, top)
  for y = top, top - 24, -4 do
    local hit = PHYS:Collide(v(x, y, z), v(x, y - 4, z))
    if hit then return hit.Point.y end
  end
  return nil
end
local function keys(want)
  if want == FO.held then return end
  for k in string.gmatch(FO.held or "", "%a+") do T.log("KEYS up %s", k) end
  for k in string.gmatch(want or "", "%a+") do T.log("KEYS down %s", k) end
  FO.held = want
end
local function carPosOf(cop) return cop.Car.Instance:GetMatrix():GetRow(3) end

-- per frame while he's out: walls crossed, bodies entered, his car's drift
local function watch(o)
  local a = api()
  if FO.last and flat(FO.last, o.pos) < 3 then
    local h = v(0, 1.0, 0)
    if flat(FO.last, o.pos) > 0.01 and PHYS:Collide(FO.last + h, o.pos + h) then
      FO.walls = FO.walls + 1
      T.log("WALL crossed at %.1f, %.1f (%s)", o.pos.x, o.pos.z, o.phase)
    end
  end
  FO.last = o.pos
  local deep = nil
  for i = 0, AIMAP.NumPolice - 1 do
    local c = AIMAP:Police(i)
    if c and c.Car then
      local m, sz = c.Car.Instance:GetMatrix(), c.Car.CarSim.Size
      local d = o.pos - m:GetRow(3)
      local x, z = d.x * m:GetRow(0).x + d.z * m:GetRow(0).z, d.x * m:GetRow(2).x + d.z * m:GetRow(2).z
      if math.abs(d.y) < 2 and math.abs(x) < sz.x / 2 - 0.1 and math.abs(z) < sz.z / 2 - 0.1 then deep = "cop #" .. i end
    end
  end
  if deep then FO.inCar = FO.inCar + 1; if FO.inCar < 5 then T.log("BODY inside %s (%s)", deep, o.phase) end end
  if not a.stolenCops()[o.i] and (FO.free or os.clock() - (FO.outAt or os.clock()) > 1.2) then
    FO.park = FO.park or carPosOf(o.cop)
    FO.drift = math.max(FO.drift, flat(FO.park, carPosOf(o.cop)))
  end
end

local function verdict(ok, fmt, ...)
  local bad = {}
  if FO.walls > 0 then bad[#bad + 1] = FO.walls .. " wall crossings" end
  if FO.inCar > 5 then bad[#bad + 1] = FO.inCar .. " frames inside a car" end
  if FO.drift > 4 then bad[#bad + 1] = string.format("his car moved %.1f m", FO.drift) end
  local st = api().footCop().stats()
  T.log("RESULT %s fcop %s %s %d star(s): %s; out %d, back %d, put away unseen %d, in sight %d, trail %d, stuck %d, falls %d; walls %d, in cars %d, car drift %.1f m; his run %.2f m/s, yours %.2f m/s; fps %.1f%s",
        (ok and #bad == 0) and "ok" or "FAIL", tostring(MMSTATE.CityName), FO.mode, FO.stars, string.format(fmt, ...),
        st.out, st.back, st.away, st.awaySeen, st.trail, st.stuck, st.falls, FO.walls, FO.inCar, FO.drift, FO.hisMax or 0, FO.yourMax or 0,
        FO.frames / math.max(0.1, os.clock() - FO.t00), #bad > 0 and ("; BAD: " .. table.concat(bad, ", ")) or "")
  T.log("SHOT fo_end")
  FO.phase, FO.t = "end", os.clock()
end

-- a spot 8-44 m from `from` with a wall between, on the ground beside it
local function behindWall(from)
  local h = v(0, 1.0, 0)
  local n = { 0, 0, 0, 0 }
  for r = 8, 80, 2 do
    for k = 0, 23 do
      local an = k * math.pi / 12
      local x, z = from.x + math.sin(an) * r, from.z + math.cos(an) * r
      local y = groundY(x, z, from.y + 3)
      if y then n[1] = n[1] + 1 end
      if y and math.abs(y - from.y) < 2.5 then
        n[2] = n[2] + 1
        local q = v(x, y, z)
        -- (a real wall: every line blocked, knee to over head height, 1.5 m to each side)
        local wall = true
        for _, up in ipairs({ 1.0, 1.7, 2.4 }) do
          for _, sd in ipairs({ 0, 1.5, -1.5 }) do
            local e = v(math.cos(an) * sd, up, -math.sin(an) * sd)
            if wall and api().copsight.lineClear(from + e, q + e) then wall = false end
          end
        end
        if wall then n[3] = n[3] + 1 end
        if wall and not PHYS:Collide(q + h, q + v(0, 25, 0)) then
          n[4] = n[4] + 1
          local free = 0
          for j = 0, 7 do
            local b = j * math.pi / 4
            if not PHYS:Collide(q + h, q + h + v(math.sin(b) * 2, 0, math.cos(b) * 2)) then free = free + 1 end
          end
          if free >= 7 then return q, r end
        end
      end
    end
  end
  T.log("behindWall: %d with ground, %d level, %d walled off, %d of them under the sky", n[1], n[2], n[3], n[4])
end

-- the cop to hold: 20 m from you, clear line, facing you
local function holdSpot(here)
  for _, r in ipairs({ 20, 16 }) do
    for k = 0, 23 do
      local an = math.pi + k * math.pi / 12
      local dx, dz = math.sin(an), math.cos(an)
      local x, z = here.x + dx * r, here.z + dz * r
      local y = groundY(x, z, here.y + 3)
      local ok = y and math.abs(y - here.y) < 0.6
      if ok then
        for _, side in ipairs({ 0, 2.5, -2.5 }) do
          local o1 = v(dz * side, 1, -dx * side)
          if PHYS:Collide(here + o1, v(x, y, z) + o1 + v(dx * 3, 0, dz * 3)) then ok = false end
        end
      end
      if ok then return Matrix34(-dz, 0, dx, 0, 1, 0, dx, 0, dz, x, y + 0.6, z), r end
    end
  end
end
local function pin(cop, m)
  local ics = cop.Car:GetICS()
  ics:SetMatrix(m)
  ics.Velocity, ics.AngVelocity = v(0, 0, 0), v(0, 0, 0)
end
local function holdCops(here, now, out)
  if FO.free then return end
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then
      if not FO.hold and now - FO.t > 1 then
        local m, r = holdSpot(here)
        if not m then T.log("RESULT FAIL set-up: nowhere to hold a cop"); T.quit(); return end
        FO.hold = { i = i, m = m }
        T.log("cop #%d held %d m from you", i, r)
      end
      if FO.hold and i == FO.hold.i then
        if not FO.outAt or now - FO.outAt < 1.0 then pin(cop, FO.hold.m) end  -- (then only the mod holds it)
      else
        FO.pins = FO.pins or {}
        if not FO.pins[i] then local q = cop.Car.Instance:GetMatrix(); FO.pins[i] = Matrix34(q.m00, q.m01, q.m02, q.m10, q.m11, q.m12, q.m20, q.m21, q.m22, q.m30, q.m31, q.m32) end
        if flat(FO.pins[i]:GetRow(3), here) > 20 then pin(cop, FO.pins[i]) end
      end
    end
  end
end

local function foTick(T)
  local a = api()
  local now = os.clock()
  local here = a.isOnFoot() and a.getPosition() or T.carPos()
  local o = a.footCop().state()
  local w = a.wantedInfo()
  FO.frames = FO.frames + 1
  if FO.phase ~= "end" then holdCops(here, now, o) end
  if o then watch(o) else FO.last = nil end
  local function go(p) FO.phase, FO.t = p, now end
  -- speeds over half a second
  if not FO.sp or now - FO.sp.t >= 0.5 then
    if FO.sp then
      local e = now - FO.sp.t
      FO.you = flat(here, FO.sp.here) / e
      FO.his = (o and FO.sp.o) and flat(o.pos, FO.sp.o) / e or 0
      if FO.you < 12 and a.isOnFoot() then FO.yourMax = math.max(FO.yourMax or 0, FO.you) end
      if FO.his < 12 then FO.hisMax = math.max(FO.hisMax or 0, FO.his) end
    end
    FO.sp = { t = now, here = here, o = o and o.pos or nil }
  end
  if now >= (FO.logAt or 0) then
    FO.logAt = now + 0.25
    local cv = o and T.carSpeed(o.cop.Car) or 0
    T.log("FO %s: officer %s %s | his %.1f, you %.1f m/s | his car %.1f m/s, drift %.1f | wanted %d %s bust %.2f/%.2f", FO.phase,
          o and o.phase or "-", o and string.format("%.1f m at %.1f, %.1f, %.1f%s", flat(o.pos, here), o.pos.x, o.pos.y, o.pos.z, o.follow and " (trail)" or "") or "",
          FO.his or 0, FO.you or 0, cv, FO.drift, w.stars, tostring(w.sight), w.bustedFor or 0, w.bustTime or 0)
  end
  -- (facing him, or the held cop, unless running: he's in the shots)
  local face = o and o.pos or (FO.hold and FO.hold.m:GetRow(3))
  if face and a.isOnFoot() and (FO.phase == "wait" or FO.phase == "out" or FO.mode == "stand") and flat(face, here) > 0.5 then
    a.setHeading(math.atan(face.x - here.x, face.z - here.z) + 0.3)
  end
  if FO.mode == "fps" and FO.phase ~= "end" then
    if FO.lastF and FO.sum and now - FO.lastF > 0.06 then FO.hitch = (FO.hitch or 0) + 1; T.log("HITCH %.0f ms frame", (now - FO.lastF) * 1000) end
    FO.lastF = now
    if now - FO.t00 > 5 and not FO.sum then FO.sum, FO.worst, FO.f0, FO.t1 = 0, 0, FO.frames, now end
    if now - FO.t00 > 25 then
      local n = FO.frames - FO.f0
      T.log("RESULT ok fcop %s fps %d star(s): %.1f fps; footcop.lua %.3f ms a frame, worst %.0f ms; %d frames over 60 ms; officer %s, out %d", tostring(MMSTATE.CityName), FO.stars,
            n / (now - FO.t1), FO.sum / n * 1000, FO.worst * 1000, FO.hitch or 0, o and o.phase or "none", a.footCop().stats().out)
      FO.phase, FO.t = "end", now
    end
    return
  end
  if FO.phase == "wait" then
    if o then
      T.log("officer out of cop #%d, %.1f m from you, %.1f s after the crime", o.i, flat(o.pos, here), now - FO.t)
      T.log("SHOT fo_out")
      FO.cop, FO.copI, FO.outAt = o.cop, o.i, now
      go("out")
    elseif a.respawnPending() then verdict(false, "busted before anybody got out (%.1f s)", now - FO.t)
    elseif now - FO.t > 60 then verdict(false, "nobody got out in 60 s") end
  elseif FO.phase == "out" then
    if now - FO.t < 0.8 then return end
    if FO.mode == "run" or FO.mode == "walk" then
      keys(FO.mode == "run" and "SPACE UP" or "UP")
    elseif FO.mode == "car" then
      if not o or flat(o.pos, here) > 14 then if now - FO.t < 8 and o then return end end
      local away = o and v(here.x - o.pos.x, 0, here.z - o.pos.z) or v(1, 0, 0)
      local l = math.max(0.1, flat(away, v(0, 0, 0)))
      away = v(away.x / l, 0, away.z / l)
      FO.put = { here + away * 2.3, v(-away.z, 0, away.x) }
      pcall(H.CJ.placeCar, FO.put[1], FO.put[2])
      T.log("your car put beside you: now %.1f m off, %.1f m under it", flat(T.carPos(), here), T.carPos().y - here.y); FO.eAt = now + 0.4
    elseif FO.mode == "gap" then
      -- his car as it stands, yours in front of it with 0.7 m between, across his way
      local m, sz = FO.cop.Car.Instance:GetMatrix(), FO.cop.Car.CarSim.Size
      local f = m:GetRow(2)
      local out = v(-f.x, 0, -f.z)
      local q = m:GetRow(3) + out * (sz.z / 2 + 0.7 + Player.Car.CarSim.Size.x / 2)
      if o then o.pos = m:GetRow(3) + out * (sz.z / 2 + 0.35) + v(m:GetRow(0).x, 0, m:GetRow(0).z) * 0.2 end
      pcall(H.CJ.placeCar, q, v(-out.z, 0, out.x))
      T.log("your car put 0.7 m in front of his, the officer between them")
    elseif FO.mode == "steal" then
      local m, sz = FO.cop.Car.Instance:GetMatrix(), FO.cop.Car.CarSim.Size
      local r = m:GetRow(0)
      local q = m:GetRow(3) + v(r.x, 0, r.z) * (-(o and o.side or -1) * (sz.x / 2 + 0.7))
      a.placePed(q, 0)
      T.log("put beside his car"); FO.eAt = now + 0.3
    elseif FO.mode == "wall" then
      local q, r = behindWall(o and o.pos or here)
      if not q then verdict(false, "set-up: no spot behind a wall") return end
      a.placePed(q, 0)
      T.log("put behind a wall %.0f m from him at %.1f, %.1f", r, q.x, q.z)
    end
    FO.x0, FO.next = here, now + 1.5
    go("play")
  elseif FO.phase == "play" then
    local t = now - FO.t
    if o and flat(o.pos, here) < 5 and not FO.near then FO.near = t; T.log("SHOT fo_near") end
    if FO.put and (FO.eAt or now - FO.eTap < 0.15) then pcall(H.CJ.placeCar, FO.put[1], FO.put[2]) end  -- (London: it slid off 14 m)
    if FO.eAt and now > FO.eAt and FO.mode == "steal" and T.carSpeed(FO.cop.Car) > 0.8 then FO.eAt = now + 0.05 end  -- (let go, it lurches: "too fast")
    if FO.eAt and now > FO.eAt then T.log("KEYS tap E"); FO.eAt, FO.eTap = nil, now end
    if FO.mode == "stand" or FO.mode == "walk" or FO.mode == "gap" then
      if a.respawnPending() == "busted" then
        verdict(true, "BUSTED %.1f s after he got out; he was %.1f m off, nearest car %.1f m", now - FO.outAt,
                o and flat(o.pos, here) or -1, flat(carPosOf(FO.cop), here))
      elseif t > 40 or w.stars == 0 then verdict(false, "not busted in %.0f s", t) end
    elseif FO.mode == "run" then
      if a.isOnFoot() then
        local from = o and o.pos or carPosOf(FO.cop)
        if now >= FO.next then
          if flat(here, FO.x0) < 2.5 then FO.turn = (FO.turn or 0) + math.rad(75) end
          FO.x0, FO.next = here, now + 1.0
        end
        a.setHeading(math.atan(here.x - from.x, here.z - from.z) + (FO.turn or 0))
      end
      if a.respawnPending() then verdict(FO.stars >= 4, "%s after %.1f s", string.upper(a.respawnPending()), t)
      elseif not o then
        local stt = a.footCop().stats()
        verdict(true, "got away from him after %.1f s (%s; he ran %.0f m), stars %d", t, tostring(stt.lastEnd), stt.lastRan or 0, w.stars)
      elseif t > 60 then verdict(false, "still after you at 60 s") end
    elseif FO.mode == "car" then
      if not o then
        FO.goneAt = FO.goneAt or now
        FO.carMax = math.max(FO.carMax or 0, T.carSpeed(FO.cop.Car))
        if now - FO.goneAt > 20 or (FO.carMax or 0) > 4 or a.respawnPending() then
          verdict(FO.carMax > 1.5 or a.respawnPending() ~= nil, "in your car: %s; %s, then his car up to %.1f m/s in %.0f s%s", tostring(not a.isOnFoot()),
                  tostring(a.footCop().stats().lastEnd), FO.carMax, now - FO.goneAt, a.respawnPending() and ", you busted in the car" or "")
        end
      elseif t > 45 then verdict(false, "he never got back") end
    elseif FO.mode == "steal" then
      if t > 6 then
        local n = 0
        for _, d in ipairs(a.carjack.drivers()) do if d.officer then n = n + 1 end end
        verdict(not a.isOnFoot() and n == 0 and (o == nil or o.phase == "stand" or o.phase == "fall"),
                "driving %s, stolen %s; officer %s, %d second officers", tostring(a.getCarName()), tostring(a.stolenCops()[FO.copI] ~= nil),
                o and o.phase or "put away", n)
      end
    elseif FO.mode == "wall" then
      if t > 20 or not o then
        verdict(true, "%.0f s behind the wall: %s", t, o and ("he's " .. o.phase .. string.format(" %.1f m off", flat(o.pos, here)))
                or (a.respawnPending() and "he came round and busted you" or tostring(a.footCop().stats().lastEnd)))
      end
    end
  elseif FO.phase == "end" then
    keys(nil)
    if now - FO.t > 1.5 then T.quit() end
  end
end

local function fcop()
  return {
    { at = 30, run = function(T)
        local c = H.modCfg
        c.carJobFirstDelay = 999
        c.carJobs, c.carJobHot, c.taxiFares, c.deliveries, c.getaways = false, false, false, false, false
        local mode, st = to():match("^(%a+)_?(%d*)")
        local free = to():find("free") ~= nil
        if mode == "fps" then
          c.bustTime, c.footCopTime = 999, 999
          -- what footcop.lua costs: its calls timed
          local F = api().footCop()
          for _, k in ipairs({ "update", "tag", "reach" }) do
            local f = F[k]
            F[k] = function(...)
              local t = os.clock()
              local r = f(...)
              local e = os.clock() - t
              if FO.sum then FO.sum, FO.worst = FO.sum + e, math.max(FO.worst, e) end
              if e > 0.02 then T.log("SLOW %s %.0f ms (officer %s)", k, e * 1000, F.state() and F.state().phase or "none") end
              return r
            end
          end
        end
        FO = { mode = mode or "stand", stars = tonumber(st) or 2, walls = 0, inCar = 0, drift = 0, frames = 0, free = free }
        local s = SPOT[tostring(MMSTATE.CityName)] or SPOT.sf
        if (FO.mode == "wall" or to():find("street")) and s == SPOT.sf then s = SPOT.sfwall end
        FO.s = s
        pcall(H.CJ.placeCar, v(s.car.x, groundY(s.car.x, s.car.z, s.car.y) or s.car.y, s.car.z), s.d)
      end },
    { at = 90, run = function(T) T.log("KEYS tap E") end },
    { at = 150, run = function(T)
        local a = api()
        if not a.isOnFoot() then T.log("RESULT FAIL not on foot after E"); T.quit(); return end
        local s = FO.s
        a.placePed(v(s.start.x, groundY(s.start.x, s.start.z, s.start.y) or s.start.y, s.start.z), 0)
        for _ = 1, FO.stars do a.raiseWanted("test") end
        T.log("ped at %.1f, %.1f, %.1f, %.0f m from a lane, %d stars", a.getPosition().x, a.getPosition().y, a.getPosition().z,
              a.copsight.roadDistance(a.getPosition()), a.getWanted())
        FO.phase, FO.t, FO.t00 = "wait", os.clock(), os.clock()
      end },
    { from = 151, to = 1e9, each = function(T) if FO and FO.phase then foTick(T) end end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.fcop_outfits = outfits()
  scenarios.fcop = fcop()
end

return P
