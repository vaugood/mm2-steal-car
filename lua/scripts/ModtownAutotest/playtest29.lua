-------------------------------------------------------------------------------
-- Play-test 29 scenarios (playtest-29 branch, 2026-12-20): 0.3.9 played by
-- hand (jobs, HUD, shop, free roam).
--
--   pt29_ghost [to=<secs>]
--       a "ghost" traffic car: in play (sf, logs\20261220-122317-play
--       p47-p102) a va_eurovan_f stood at about (-506, -774) for ~4 min
--       with amb.Speed 3.9 m/s and its position fixed, nothing drawn there
--       (screenshots p61-p63), and the on-foot ped standing there was
--       knocked down twice ("hit by traffic #262 at 3.9 m/s; health 85",
--       then 69) by nothing visible. #262 had yielded to a chasing cop's
--       siren (siren.lua, oncoming yield) just before. This puts the car on
--       the Embarcadero (sf) with 3 stars (busts off, stars pinned) so cops
--       come with sirens and traffic yields, for <secs> s (default 90),
--       and watches every traffic car (any distance): STALE when it hasn't
--       moved 0.3 m in 8 s while its amb.Speed stays >= 1 m/s (the
--       hit check, main.lua checkCarHits, takes that speed as the car's).
--       Then the stars are cleared, the ped gets out (real E), is put 4 m
--       from the stale car nearest you (still frozen then) and walks into
--       it (real UP) for 3 s.
--       RESULT FAIL when the ped is hit by a car that is stale; RESULT ok
--       when no stale car turned up (or it didn't hit). Logs the siren
--       yields seen (siren stats). Shots g_stale (facing the stale car's
--       spot before walking), g_after.
--       to=<secs>_bust<t>: at <t> s (default 25) into the chase you are
--       busted (the real respawn path), with the cars still pulled over
--       for the cops' sirens logged; the watch goes on (every traffic car,
--       any distance) to <secs>.
--       to=..._run<s>: after the bust, run (real UP + SPACE) along the
--       Embarcadero away from the car for <s> s (default 50; turns 90 deg
--       when held up) and count knock-downs whose nearest traffic car
--       hadn't moved for 4 s or more. RESULT FAIL on any.
--       to=..._car: before the walk your car is put 15 m behind the
--       frozen car and you sit in it 6 s (does it wake up with the
--       player's car near?), then out and the same walk (the hit counts
--       only if it still stood within 1 m).
--       to=..._jack: instead of the walk, the ped 1.8 m from the frozen
--       car's side and a real E: RESULT FAIL if that puts you in it.
--       Not in London: placed on an open road near the start instead.
--       Results (0.3.9): to=100_bust25 FAIL (sf, hit by an undrawn
--       vpdb7_amb frozen 100 s), _car FAIL too, _jack ok, _run60 ok,
--       city=london ok (no frozen car), to=90 (no bust) ok.
--       (play-fixes-7) Each stale car is also logged with what the game
--       knows of it ("STALE probe": State, CurSpeed, room, the room at its
--       spot, road, lane) and one moving car for comparison ("LIVE probe"):
--       every frozen car was filed under room 0 (the game's pool, not
--       drawn), every moving one in the room at its spot. The fix
--       (reactions.live, trafficGhostSkip) leaves room-0 cars out of the
--       hit check: to=100_bust25 ok; control cfg=trafficGhostSkip:false
--       FAILs.
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end
local function vs(p) return p and string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) or "nil" end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end

local function groundY(x, z, top, bottom)
  for y = top or 30, (bottom or -10), -4 do
    local hit = PHYS:Collide(v(x, y, z), v(x, y - 4, z))
    if hit then return hit.Point.y end
  end
  return nil
end

-------------------------------------------------------------------------------
-- pt29_ghost
-------------------------------------------------------------------------------
local G = nil

-- what the game knows about a traffic car (ghost hunt)
function P.probe(amb)
  local p = amb:GetMatrix():GetRow(3)
  local ip = amb.Instance:GetMatrix():GetRow(3)
  local found = -9
  pcall(function() found = Level:FindRoomId(p, -1) end)
  local road = -9
  pcall(function() road = amb.CurrentRoadId end)
  return string.format("State %s, CurSpeed %.2f, Speed %.2f, InAccident %s, room %s (found at its spot %s), road %s, lane %s, Flags 0x%X, inst pos %s vs amb %s, ID %s",
    tostring(amb.State), amb.CurSpeed or -1, amb.Speed or -1, tostring(amb.InAccident), tostring(amb.Instance.CurrentRoom), tostring(found),
    tostring(road), tostring(amb.CurrentLane), amb.Instance.Flags, vs(ip), vs(p), tostring(amb.ID))
end

local function playerPos()
  local a = api()
  if a.isOnFoot() then return a.getPosition() end
  return Player.Car.Instance:GetMatrix():GetRow(3)
end

local function scanTraffic(T)
  local now = os.clock()
  local here = playerPos()
  for i = 0, AIMAP.NumAmbientVehicles - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and amb.Instance.Flags ~= 0 then
      local p = amb:GetMatrix():GetRow(3)
      if true then -- (every traffic car: a bust respawn puts you 100-300 m off)
        local e = G.track[i]
        local spd = amb.Speed or 0
        if not e or flat(e.p, p) > 0.3 or math.abs(spd) < 1.0 or e.name ~= amb.Instance:GetName() then
          G.track[i] = { p = p, t = now, name = amb.Instance:GetName(), spd = spd }
        elseif now - e.t >= 8 and not e.logged then
          e.logged = true
          G.staleCount = G.staleCount + 1
          local yielding = false
          pcall(function() yielding = api().siren.capped()[i] ~= nil end)
          T.log("STALE traffic #%d '%s' at %s: moved under 0.3 m in %.1f s, amb.Speed %.1f m/s, Flags 0x%X, %.0f m from you, siren-capped now %s",
                i, e.name, vs(p), now - e.t, spd, amb.Instance.Flags, p:Dist(here), tostring(yielding))
          if not G.stale then G.stale = { i = i, p = p, name = e.name } end
          T.log("STALE probe #%d: %s", i, P.probe(amb))
          if not G.liveLogged then
            for j = 0, AIMAP.NumAmbientVehicles - 1 do
              local o = AIMAP:Vehicle(j)
              if o and o.Instance.Flags ~= 0 and math.abs(o.Speed or 0) > 3 and j ~= i then
                G.liveLogged = true
                T.log("LIVE probe #%d (for comparison): %s", j, P.probe(o)); break
              end
            end
          end
        end
      end
    end
  end
end

local function ghostTick(T, frame)
  local now = os.clock()
  local a = api()
  if G.phase == "watch" then
    if now >= G.nextScan then G.nextScan = now + 0.25; scanTraffic(T) end
    if now >= G.nextLog then
      G.nextLog = now + 5
      local ss = {}
      pcall(function() ss = a.siren.stats() end)
      local here, near, nd = playerPos(), nil, 1e9
      for i, e in pairs(G.track) do
        if now - e.t >= 8 and e.p:Dist(here) < nd then near, nd = i, e.p:Dist(here) end
      end
      T.log("GHOST t %.0f s, wanted %d, you at %s, stale %d, nearest frozen car %s, siren yields started by cops %s, cop scans %s",
            now - G.t0, a.getWanted(), vs(here), G.staleCount,
            near and string.format("#%d '%s' %.0f m (%.1f m/s, frozen %.0f s)", near, G.track[near].name, nd, G.track[near].spd, now - G.track[near].t) or "none",
            tostring(ss.yieldStartedCop), tostring(ss.copScans))
    end
    if G.bustAt and not G.busted and now - G.t0 >= G.bustAt then
      G.busted = true
      local list = {}
      for i in pairs(a.siren.capped()) do
        local amb = AIMAP:Vehicle(i)
        if amb then list[#list + 1] = string.format("#%d '%s' %s %.1f m/s", i, amb.Instance:GetName(), vs(amb:GetMatrix():GetRow(3)), amb.Speed or 0) end
      end
      G.yieldersAtBust = list
      T.log("BUST now (forceRespawn busted, as a real bust): siren-capped traffic: %s", #list > 0 and table.concat(list, "; ") or "none")
      a.clearWanted("BUSTED!")
      a.forceRespawn("busted")
    end
    if G.run and G.busted and a.isOnFoot() and not a.respawnPending() and not G.running and now - G.t0 >= G.bustAt + 6 then
      G.running, G.runStart, G.runFrom = true, now, a.getPosition()
      G.runH = G.runH or math.pi / 2
      a.setHeading(G.runH)
      G.lastH = a.getHealth()
      T.log("RUN from %s heading %.0f deg (real UP + SPACE), the car left at %s", vs(G.runFrom), math.deg(G.runH), vs(Player.Car.Instance:GetMatrix():GetRow(3)))
      T.log("KEYS down UP")
      T.log("KEYS down SPACE")
    end
    if G.running and not G.runDone then
      local here = a.getPosition()
      local h = a.getHealth()
      if h < G.lastH - 0.5 then
        -- who: the nearest traffic car and whether it's frozen
        local best, bd = nil, 1e9
        for i = 0, AIMAP.NumAmbientVehicles - 1 do
          local amb = AIMAP:Vehicle(i)
          if amb and amb.Instance.Flags ~= 0 then
            local d = amb:GetMatrix():GetRow(3):Dist(here)
            if d < bd then best, bd = i, d end
          end
        end
        local e = best and G.track[best]
        local frozen = e and (now - e.t) or 0
        local amb = best and AIMAP:Vehicle(best)
        T.log("HIT health %.0f -> %.0f at %s, %.0f m from the car; nearest traffic #%s '%s' %.1f m, amb.Speed %.1f, unmoved %.1f s",
              G.lastH, h, vs(here), flat(here, Player.Car.Instance:GetMatrix():GetRow(3)), tostring(best), e and e.name or "?", bd,
              amb and amb.Speed or 0, frozen)
        if frozen >= 4 then G.ghostHits = (G.ghostHits or 0) + 1; G.ghostWho = string.format("#%d '%s' (unmoved %.0f s, %.1f m/s)", best, e.name, frozen, amb.Speed or 0) end
        G.hits = (G.hits or 0) + 1
      end
      G.lastH = h
      if now >= (G.runLogAt or 0) then
        G.runLogAt = now + 2
        local nf, nd = nil, 1e9
        for i, e in pairs(G.track) do
          if now - e.t >= 4 and e.p:Dist(here) < nd then nf, nd = i, e.p:Dist(here) end
        end
        T.log("RUNNING at %s, %.0f m from the car, health %.0f; nearest frozen traffic %s", vs(here),
              flat(here, Player.Car.Instance:GetMatrix():GetRow(3)), h,
              nf and string.format("#%d '%s' %.0f m (%.1f m/s, unmoved %.0f s)", nf, G.track[nf].name, nd, G.track[nf].spd, now - G.track[nf].t) or "none")
      end
      -- stuck: turn 90 deg
      G.runSamples = G.runSamples or {}
      table.insert(G.runSamples, { t = now, p = here })
      while #G.runSamples > 2 and now - G.runSamples[1].t > 1.5 do table.remove(G.runSamples, 1) end
      if now - G.runSamples[1].t >= 1.4 and flat(G.runSamples[1].p, here) < 1.0 and not a.isDown() then
        G.runH = G.runH - math.pi / 2
        a.setHeading(G.runH)
        G.runSamples = {}
        T.log("held up at %s: turned to %.0f deg", vs(here), math.deg(G.runH))
      end
      if now - G.runStart >= G.runFor then
        G.runDone = true
        T.log("KEYS release")
        T.log("SHOT g_run_end")
        if (G.ghostHits or 0) > 0 then
          T.log("RESULT FAIL running on foot %.0f s (%.0f m from the car at the end): knocked down %d time(s) by traffic that hadn't moved for 4 s or more, e.g. %s",
                G.runFor, flat(here, Player.Car.Instance:GetMatrix():GetRow(3)), G.ghostHits, G.ghostWho)
        else
          T.log("RESULT ok running on foot %.0f s, %d hit(s), none by unmoving traffic", G.runFor, G.hits or 0)
        end
        G.phase, G.quitAt = "end", frame + 90
        return
      end
      return
    end
    if now - G.t0 >= G.secs then
      local ss = {}
      pcall(function() ss = a.siren.stats() end)
      T.log("watch over: %d stale car(s), siren yields started by cops %s", G.staleCount, tostring(ss.yieldStartedCop))
      -- the walk target: the stale car (still frozen now) nearest you
      G.stale = nil
      local here = playerPos()
      for i, e in pairs(G.track) do
        if now - e.t >= 8 then
          local d = e.p:Dist(here)
          if not G.stale or d < G.stale.d then G.stale = { i = i, p = e.p, name = e.name, d = d, for_ = now - e.t } end
        end
      end
      if G.stale then T.log("nearest car frozen now: #%d '%s' at %s, %.0f m from you, frozen %.0f s", G.stale.i, G.stale.name, vs(G.stale.p), G.stale.d, G.stale.for_) end
      if not G.stale then
        T.log("RESULT ok no stale traffic car in %.0f s (siren yields %s)", G.secs, tostring(ss.yieldStartedCop))
        G.phase, G.quitAt = "end", frame + 60
        return
      end
      H.modCfg.maxWanted = 5
      a.clearWanted("test")
      G.phase, G.at = "out", now
      if G.carFirst then
        -- control: your car brought up to the frozen car first (the game's
        -- traffic is run round the player's car), 5 s in it, then out
        local amb = AIMAP:Vehicle(G.stale.i)
        local m = amb:GetMatrix()
        local p, f = m:GetRow(3), m:GetRow(2)
        local d = flat(f, v(0, 0, 0)) > 0.01 and v(-f.x, 0, -f.z) or v(1, 0, 0)
        local ln = math.sqrt(d.x * d.x + d.z * d.z); d = v(d.x / ln, 0, d.z / ln)
        local cp = v(p.x - d.x * 15, p.y, p.z - d.z * 15)
        H.CJ.placeCar(cp, d)
        a.placePed(v(cp.x + d.z * 2.5, p.y, cp.z - d.x * 2.5), 0)
        T.log("CAR put 15 m from frozen #%d at %s (control: the game's traffic runs round your car)", G.stale.i, vs(cp))
        G.phase, G.at = "board", now
        return
      end
      if not a.isOnFoot() then T.log("KEYS tap E") end
    end
  elseif G.phase == "board" then
    if now - G.at > 0.6 and not G.boarded then G.boarded = true; T.log("KEYS tap E") end
    if now - G.at > 7 then
      local amb = AIMAP:Vehicle(G.stale.i)
      local p = amb:GetMatrix():GetRow(3)
      T.log("after 6 s in your car 15 m off: frozen #%d %s at %s (moved %.1f m), amb.Speed %.1f, Flags 0x%X, you %s",
            G.stale.i, a.isOnFoot() and "(you're still on foot!)" or "", vs(p), flat(p, G.stale.p), amb.Speed or 0, amb.Instance.Flags,
            a.isOnFoot() and "on foot" or "in the car")
      T.log("SHOT g_car")
      G.carMoved = flat(p, G.stale.p)
      G.stale.p = p
      G.phase, G.at = "out", now
      if not a.isOnFoot() then T.log("KEYS tap E") end
    end
    return
  elseif G.phase == "out" then
    if now - G.at > 2.5 then
      if not a.isOnFoot() then T.log("RESULT FAIL not on foot after E"); G.phase, G.quitAt = "end", frame + 30; return end
      local s = G.stale
      -- still there?
      local amb = AIMAP:Vehicle(s.i)
      local p = amb:GetMatrix():GetRow(3)
      T.log("stale #%d now at %s (moved %.1f m), amb.Speed %.1f, Flags 0x%X, name '%s'", s.i, vs(p), flat(p, s.p),
            amb.Speed or 0, amb.Instance.Flags, amb.Instance:GetName())
      local f = amb:GetMatrix():GetRow(0) -- its side
      local off = G.jack and 1.8 or 4
      local start = v(p.x + f.x * off, 0, p.z + f.z * off)
      local gy = groundY(start.x, start.z, p.y + 10, p.y - 10) or p.y
      start = v(start.x, gy, start.z)
      local hd = math.atan(p.x - start.x, p.z - start.z)
      a.placePed(start, hd)
      G.health0 = a.getHealth()
      T.log("ped put at %s, 4 m from the stale car's side, facing it; health %d", vs(start), math.floor(G.health0))
      G.phase, G.at = "aim", now
    end
  elseif G.phase == "aim" then
    if now - G.at > 0.8 then
      T.log("SHOT g_stale")
      if G.jack then
        G.carBefore = Player.Car.Instance:GetName()
        T.log("KEYS tap E")
        G.phase, G.at = "jack", now
        return
      end
      G.phase, G.at = "walk", now + 0.5
    end
  elseif G.phase == "jack" then
    if now - G.at > 3.5 then
      local name = Player.Car.Instance:GetName()
      local cp = Player.Car.Instance:GetMatrix():GetRow(3)
      T.log("after E 1.8 m from frozen #%d: on foot %s, your car '%s' (was '%s') at %s, %.1f m from where the frozen car stood",
            G.stale.i, tostring(a.isOnFoot()), name, G.carBefore, vs(cp), flat(cp, G.stale.p))
      T.log("SHOT g_jack")
      if not a.isOnFoot() and flat(cp, G.stale.p) < 3 then
        T.log("RESULT FAIL E beside a traffic car nobody can see (#%d '%s', frozen, not drawn) put you in it: car '%s'", G.stale.i, G.stale.name, name)
      else
        T.log("RESULT ok E beside the frozen car: on foot %s, car '%s'", tostring(a.isOnFoot()), name)
      end
      G.phase, G.quitAt = "end", frame + 90
    end
  elseif G.phase == "walk" then
    if now >= G.at and not G.walking then G.walking = true; T.log("KEYS down UP") end
    local h = a.getHealth()
    if h < (G.lastH or G.health0) - 0.5 then
      local amb = AIMAP:Vehicle(G.stale.i)
      local p = amb:GetMatrix():GetRow(3)
      T.log("HIT health %.0f -> %.0f; ped at %s, stale #%d at %s (moved %.1f m since found), amb.Speed %.1f",
            G.lastH or G.health0, h, vs(a.getPosition()), G.stale.i, vs(p), flat(p, G.stale.p), amb.Speed or 0)
      G.hits = (G.hits or 0) + 1
      G.hitMoved = flat(p, G.stale.p)
    end
    G.lastH = h
    if now - G.at > 3 then
      T.log("KEYS release")
      T.log("SHOT g_after")
      if (G.hits or 0) > 0 and (G.hitMoved or 99) < 1.0 then
        T.log("RESULT FAIL hit %d time(s) by stale traffic #%d '%s' (stood %.1f m from where it was found, amb.Speed %.1f), health %.0f -> %.0f%s",
              G.hits, G.stale.i, G.stale.name, G.hitMoved, AIMAP:Vehicle(G.stale.i).Speed or 0, G.health0, h,
              G.carMoved and string.format("; it moved %.1f m while your car sat 15 m off", G.carMoved) or "")
      else
        T.log("RESULT ok %d stale car(s); walking into #%d: %d hit(s), health %.0f -> %.0f", G.staleCount, G.stale.i, G.hits or 0, G.health0, h)
      end
      G.phase, G.quitAt = "end", frame + 90
    end
  elseif G.phase == "end" and frame >= G.quitAt then
    T.quit()
  end
end

local function ghost()
  return {
    { at = 30, run = function(T)
        G = { secs = tonumber(to():match("^(%d+)")) or 90, track = {}, staleCount = 0,
              bustAt = to():find("bust") and (tonumber(to():match("bust(%d+)")) or 25) or nil,
              run = to():find("run") ~= nil, runFor = tonumber(to():match("run(%d+)")) or 50,
              carFirst = to():find("car") ~= nil, jack = to():find("jack") ~= nil }
        if G.run and not G.bustAt then G.bustAt = 25 end
        if G.run then G.secs = 1e9 end
        local city = os.getenv("MODTOWN_TEST_CITY") or "sf"
        local x, z, gy = -330, -752, 0
        if city == "sf" then
          gy = groundY(x, z, 20, -10) or 0
          pcall(H.CJ.placeCar, v(x, gy + 0.5, z), v(1, 0, 0))
        else
          H.placeOnOpenRoad(T)  -- (elsewhere: an open road near the start)
          local p = Player.Car.Instance:GetMatrix():GetRow(3)
          x, gy, z = p.x, p.y, p.z
        end
        H.modCfg.bustTime = 999
        H.modCfg.maxWanted = 3
        T.log("pt29_ghost %s: car at %s, busts off, stars pinned at 3, watching %d s", city, vs(v(x, gy, z)), G.secs)
      end },
    { at = 90, run = function(T)
        local a = api()
        for _ = 1, 3 do a.raiseWanted("test") end
        T.log("wanted %d", a.getWanted())
        G.phase, G.t0, G.nextScan, G.nextLog = "watch", os.clock(), 0, 0
      end },
    { from = 91, to = 1e9, each = function(T, frame) if G and G.phase then ghostTick(T, frame) end end },
    { at = 1e9, done = true },
  }
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.pt29_ghost = ghost()
end

return P
