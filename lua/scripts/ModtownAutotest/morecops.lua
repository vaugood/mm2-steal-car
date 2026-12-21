-------------------------------------------------------------------------------
-- More cops scenarios (more-cops branch, 2026-12-21): up to 12 cops chasing
-- at 5 stars (starCops, copBackupChain, copSirenMaxCops).
--
--   mc_cops [to=<stars>|ramp][_foot][_need<n>]
--       How many cops actually chase you per star. Your car on the open
--       road, busts held off (bustTime 999, no long-chase star); _foot: out
--       with real E first and standing on the road beside the car. ramp
--       (default): 1 star 25 s, 3 stars 25 s, 4 stars 30 s, 5 stars 60 s;
--       <stars>: that level only, 60 s. At the start a CENSUS line: the
--       city's police (NumPolice) and every cop's distance from you, and how
--       many are within each star's alertRange. MC lines each second: the
--       chasing cops (B = backup and on whose car), within 60 m, idle cops
--       in alert / dispatch range, cooling down, wrecked; police-force perps.
--       Per phase RESULT: most chasing at once (backup), at the end, within
--       60 m at the end, fps (frames / s over the phase until the shots), cop-cop crashes
--       (a chasing cop's velocity jumping 4 m/s+ in a frame with another
--       cop within 7 m), cops on their side or roof (1 s+), wrecked. RESULT FAIL
--       unless the last phase had at least <n> chasing at once (default
--       10 at 5 stars, else starCops of that star). Control
--       cfg=starCops:3/3/4/5/6 (the old values): must FAIL at 5 stars.
--       Shots mc_<stars>_top (overhead, 70 m up) and mc_<stars>_low (40 m
--       back, 18 m up) at each phase end.
--
--   cfg=copWatch:true (any scenario): COPWATCH lines each second (stars,
--       chasing, backup, within 60 m, fps over the last second) and a
--       running "most" summary, for stars_run / pt28_foot_dodge runs.
-------------------------------------------------------------------------------
local P = {}
local T, H

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function to() return os.getenv("MODTOWN_TEST_TO") or "" end
local function perStar(tbl, n)
  if type(tbl) ~= "table" then return tbl end
  return tbl[math.max(1, math.min(n, #tbl))]
end

local function copPos(cop) return cop.Car.Instance:GetMatrix():GetRow(3) end

local function here()
  local a = api()
  if a.isOnFoot() then return a.getPosition() end
  return T.carPos()
end

-- every chasing cop: { i, cop, d, p, backup = perp index or nil }
local function chasers(at)
  local out = {}
  local info = api().wantedInfo()
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.InPursuit then
      local p = copPos(cop)
      out[#out + 1] = { i = i, cop = cop, p = p, d = flat(p, at), backup = info.backupOf[i] }
    end
  end
  table.sort(out, function(a, b) return a.d < b.d end)
  return out
end

-- numbers of a stats table, "k=v k=v"
local function nums(t)
  if type(t) ~= "table" then return "-" end
  local parts = {}
  for k, val in pairs(t) do
    if type(val) == "number" then parts[#parts + 1] = string.format("%s=%s", tostring(k), (val % 1 == 0) and tostring(val) or string.format("%.2f", val)) end
  end
  table.sort(parts)
  return table.concat(parts, " ")
end

-------------------------------------------------------------------------------
-- cop-cop crashes, flips (per frame, for chasing cops)
-------------------------------------------------------------------------------
local function crashWatch(S, list)
  S.vel = S.vel or {}
  S.crashAt = S.crashAt or {}
  local now = os.clock()
  for _, c in ipairs(list) do
    local ok, vel = pcall(function() return c.cop.Car:GetICS().Velocity end)
    if ok and vel then
      local last = S.vel[c.i]
      if last then
        local dv = math.sqrt((vel.x - last.x) ^ 2 + (vel.y - last.y) ^ 2 + (vel.z - last.z) ^ 2)
        if dv >= 4 and now - (S.crashAt[c.i] or -9) > 1.0 then
          local other, od = nil, 1e9
          for _, o in ipairs(list) do
            if o.i ~= c.i then
              local d = flat(o.p, c.p)
              if d < od then other, od = o, d end
            end
          end
          if other and od < 7 then
            S.crashAt[c.i] = now
            S.copCrashes = (S.copCrashes or 0) + 1
            if S.copCrashes <= 15 then
              T.log("COPCRASH cop #%d jolt %.1f m/s, cop #%d %.1f m off, %.0f m from you", c.i, dv, other.i, od, c.d)
            end
          end
        end
      end
      S.vel[c.i] = v(vel.x, vel.y, vel.z)
    end
    -- on its side or roof: up.y under 0.5 for 1 s+ (sf's hill crests tip
    -- cars to 0.45 for a moment)
    local okU, up = pcall(function() return c.cop.Car.Instance:GetMatrix():GetRow(1) end)
    S.tilt = S.tilt or {}
    if okU and up and up.y < 0.5 then
      S.tilt[c.i] = S.tilt[c.i] or now
      S.flipped = S.flipped or {}
      if now - S.tilt[c.i] >= 1.0 and not S.flipped[c.i] then
        S.flipped[c.i] = true
        S.flips = (S.flips or 0) + 1
        T.log("COPFLIP cop #%d up.y %.2f for 1 s, %.0f m from you", c.i, up.y, c.d)
      end
    else
      S.tilt[c.i] = nil
    end
  end
end

-------------------------------------------------------------------------------
-- mc_cops
-------------------------------------------------------------------------------
local MC = nil

local function census(T)
  local at = here()
  local ds = {}
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then ds[#ds + 1] = { i = i, d = flat(copPos(cop), at), wreck = cop.IsDamagedOut } end
  end
  table.sort(ds, function(a, b) return a.d < b.d end)
  local parts = {}
  for _, c in ipairs(ds) do parts[#parts + 1] = string.format("#%d %.0f%s", c.i, c.d, c.wreck and "W" or "") end
  local c = H.modCfg
  local within = {}
  for s = 1, 5 do
    local r, n = perStar(c.alertRange, s), 0
    for _, x in ipairs(ds) do if x.d < r then n = n + 1 end end
    within[#within + 1] = string.format("%d* %.0f m: %d", s, r, n)
  end
  local nd = 0
  for _, x in ipairs(ds) do if x.d < (c.dispatchRange or 0) then nd = nd + 1 end end
  T.log("CENSUS NumPolice %d, MaximumCopsLimit %s, starCops %s, copBackupChain %s | within alertRange %s | dispatchRange %.0f m: %d | %s",
        AIMAP.NumPolice, table.concat((function() local r = { pcall(function() return HookConfig.Get("MaximumCopsLimit") end) }; for k = 1, #r do r[k] = tostring(r[k]) end; return r end)(), "/"),
        table.concat(c.starCops, "/"), tostring(c.copBackupChain), table.concat(within, ", "), c.dispatchRange or 0, nd,
        table.concat(parts, " "))
end

local function phaseStart(stars, secs)
  local a = api()
  while a.getWanted() < stars do
    local before = a.getWanted()
    a.raiseWanted("test")
    if a.getWanted() == before then break end
  end
  MC.ph = { stars = a.getWanted(), t0 = os.clock(), secs = secs, most = 0, mostBackup = 0, f0 = MC.frame, crash0 = MC.S.copCrashes or 0,
            flip0 = MC.S.flips or 0 }
  T.log("phase: %d star(s) for %d s (starCops %d, alertRange %.0f m)", MC.ph.stars, secs, perStar(H.modCfg.starCops, MC.ph.stars),
        perStar(H.modCfg.alertRange, MC.ph.stars))
end

local function mcLine(list, at)
  local parts, nb, near = {}, 0, 0
  for _, c in ipairs(list) do
    if c.backup then nb = nb + 1 end
    if c.d < 60 then near = near + 1 end
    parts[#parts + 1] = string.format("#%d %.0f%s", c.i, c.d, c.backup and ("B" .. c.backup) or "")
  end
  local w = api().wantedInfo()
  local idleA, idleD, cool, wreck = 0, 0, 0, 0
  local range = w.alertRange or 0
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      if cop.IsDamagedOut then wreck = wreck + 1
      elseif not cop.InPursuit then
        local d = flat(copPos(cop), at)
        if not cop.ChasePlayers then cool = cool + 1 end
        if d < range then idleA = idleA + 1 end
        if d < (H.modCfg.dispatchRange or 0) then idleD = idleD + 1 end
      end
    end
  end
  local okP, perps = pcall(function() return AIMAP.PoliceForce.NumPerps end)
  return nb, near, string.format("chasing %d (backup %d) within 60 m %d | idle in alert %d, in dispatch %d, off duty %d, wrecked %d | perps %s | %s",
                                 #list, nb, near, idleA, idleD, cool, wreck, okP and tostring(perps) or "?", table.concat(parts, " "))
end

local function phaseEnd(T, list, at)
  local p = MC.ph
  local secs = os.clock() - p.t0
  -- (frames / s before the shots' free camera)
  local fps = p.fps or (MC.frame - p.f0) / math.max(0.01, secs)
  local near = 0
  for _, c in ipairs(list) do if c.d < 60 then near = near + 1 end end
  local need = MC.need or ((p.stars >= 5) and 10 or perStar(H.modCfg.starCops, p.stars))
  local last = MC.queue[1] == nil
  local fail = last and p.most < need
  T.log("RESULT %smc_cops %s %s %d star(s): most chasing at once %d (backup %d), at the end %d, within 60 m %d; fps %.1f; cop-cop crashes %d, flipped %d, wrecked %d; need %d",
        fail and "FAIL " or "", MC.city, MC.foot and "on foot" or "in the car", p.stars, p.most, p.mostBackup, #list, near, fps,
        (MC.S.copCrashes or 0) - p.crash0, (MC.S.flips or 0) - p.flip0, p.wreck or 0, need)
  local a = api()
  local st = a.wantedStats()
  T.log("RESULT mc_cops %d star(s) stats: wanted [%s] | steer [%s] | unstick [%s] | shoveguard [%s] | siren [%s]", p.stars,
        nums(st), nums(select(2, pcall(a.copSteerStats))), nums(select(2, pcall(function() return require("scripts/ModtownMadness/copunstick").stats() end))),
        nums(select(2, pcall(function() return a.shoveGuard().stats() end))), nums(select(2, pcall(function() return a.siren.stats() end))))
end

local function mcTick(T, frame)
  MC.frame = frame
  local a = api()
  local at = here()
  local list = chasers(at)
  crashWatch(MC.S, list)
  local p = MC.ph
  if not p then return end
  local now = os.clock()
  local nb = 0
  for _, c in ipairs(list) do if c.backup then nb = nb + 1 end end
  if #list > p.most then p.most = #list end
  if nb > p.mostBackup then p.mostBackup = nb end
  local wreck = 0
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car and cop.IsDamagedOut then wreck = wreck + 1 end
  end
  p.wreck = wreck
  if now >= (MC.next or 0) then
    MC.next = now + 1
    local _, _, line = mcLine(list, at)
    T.log("MC %d* +%.0fs %s", a.getWanted(), now - p.t0, line)
  end
  local t = now - p.t0
  if a.respawnPending() then
    T.log("RESULT FAIL mc_cops: a respawn (%s) during the %d-star phase", tostring(a.respawnPending()), p.stars)
    MC.ph = nil
    MC.quitAt = frame + 60
    return
  end
  -- shots near the end of each phase: overhead, then low behind
  if t > p.secs - 3.5 and not p.cam then
    p.cam = true
    p.fps = (frame - p.f0) / math.max(0.01, t)
    a.setCameraOverride(true)
  end
  if p.cam then
    if t < p.secs - 1.5 then
      H.aimFreecam(at + v(0.1, 70, 8), at)
      if not p.shot1 and t > p.secs - 2.5 then p.shot1 = true; T.log("SHOT mc_%d_top%s", p.stars, MC.foot and "_foot" or "") end
    else
      H.aimFreecam(at + v(30, 18, 26), at)
      if not p.shot2 and t > p.secs - 0.6 then p.shot2 = true; T.log("SHOT mc_%d_low%s", p.stars, MC.foot and "_foot" or "") end
    end
  end
  if t >= p.secs then
    phaseEnd(T, list, at)
    a.setCameraOverride(false)
    if not a.isOnFoot() then Player.CamView:SetCam(Player.NearCam) end
    local nxt = table.remove(MC.queue, 1)
    if nxt then
      phaseStart(nxt[1], nxt[2])
    else
      MC.ph = nil
      MC.quitAt = frame + 60
    end
  end
end

local function mcCops()
  return {
    { at = 30, run = function(T)
        H.placeOnOpenRoad(T)
        local c = H.modCfg
        c.bustTime, c.starEvery = 999, 1e9
        local mode = to()
        MC = { city = tostring(MMSTATE.CityName), foot = mode:find("foot") ~= nil, S = {}, frame = 0,
               need = tonumber(mode:match("need(%d+)")) }
        local n = tonumber(mode:match("^(%d)"))
        if n then MC.queue = { { n, 60 } } else MC.queue = { { 1, 25 }, { 3, 25 }, { 4, 30 }, { 5, 60 } } end
        T.log("mc_cops %s %s: phases %d", MC.city, MC.foot and "on foot" or "in the car", #MC.queue)
      end },
    { at = 70, run = function(T) if MC.foot then T.log("KEYS tap E") end end },
    { at = 130, run = function(T)
        local a = api()
        if MC.foot and not a.isOnFoot() then T.log("RESULT FAIL not on foot after E"); T.quit(); return end
        census(T)
        local first = table.remove(MC.queue, 1)
        phaseStart(first[1], first[2])
      end },
    { from = 131, to = 1e9, each = function(T, frame)
        if not MC then return end
        if MC.quitAt then
          if frame >= MC.quitAt then T.quit() end
          return
        end
        mcTick(T, frame)
      end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- cfg=copWatch:true: a cop count in any scenario
-------------------------------------------------------------------------------
local CW = nil
local function copWatch(T, frame)
  local okA, a = pcall(api)
  if not okA or not a then return end
  if not CW then
    CW = { S = {}, next = 0, f = frame, t = os.clock(), most = {}, fpsMin = 1e9, luaT = 0, luaN = 0 }
    -- the mod's Lua time a frame: from here (the autotest's onUpdate runs
    -- first) to the test node (after every mod's onUpdate); only when the
    -- scenario has no node of its own
    if T.nodeTick == nil and T.attachTestNode then
      pcall(T.attachTestNode)
      T.nodeTick = function()
        if CW.mark then CW.luaT, CW.luaN, CW.mark = CW.luaT + (os.clock() - CW.mark), CW.luaN + 1, nil end
      end
      CW.timed = true
    end
    -- cfg=copProfile:true: every function of the mod's modules timed
    -- (inclusive; only calls made through the module table count)
    if H.modCfg.copProfile then
      CW.prof = {}
      for name, mod in pairs(package.loaded) do
        if type(name) == "string" and name:find("^scripts/ModtownMadness/") and type(mod) == "table" and not name:find("config") then
          local short = name:gsub("^scripts/ModtownMadness/", "")
          for k, f in pairs(mod) do
            if type(f) == "function" then
              local key = short .. "." .. tostring(k)
              local function done(t, ...)
                if CW.prof then CW.prof[key] = (CW.prof[key] or 0) + (os.clock() - t) end
                return ...
              end
              mod[k] = function(...) return done(os.clock(), f(...)) end
            end
          end
        end
      end
      T.log("copProfile: module functions wrapped")
    end
  end
  local t0 = os.clock()
  local at = here()
  local list = chasers(at)
  crashWatch(CW.S, list)
  local now = os.clock()
  if CW.timed then CW.mark = now end
  CW.own = (CW.own or 0) + (now - t0)
  if now < CW.next then return end
  local fps = (frame - CW.f) / math.max(0.01, now - CW.t)
  local frames = math.max(1, frame - CW.f)
  local okS, ss = pcall(function() return a.siren.stats() end)
  local scan = okS and ss and ss.copScanTime or 0
  local st, gt = okS and ss and ss.steerTime or 0, okS and ss and ss.guardTime or 0
  local lua = string.format("mod Lua (to the test node) %s ms/frame, siren scans %.2f ms/frame, this watch %.2f ms/frame",
                            CW.luaN > 0 and string.format("%.2f", CW.luaT / CW.luaN * 1000) or "-",
                            (scan - (CW.scan0 or scan)) / frames * 1000, (CW.own or 0) / frames * 1000)
  lua = lua .. string.format(", siren steer %.2f, guard %.2f", (st - (CW.st0 or st)) / frames * 1000, (gt - (CW.gt0 or gt)) / frames * 1000)
  CW.st0, CW.gt0 = st, gt
  CW.scan0, CW.luaT, CW.luaN, CW.own = scan, 0, 0, 0
  if CW.prof then
    local top = {}
    for k, t in pairs(CW.prof) do top[#top + 1] = { k = k, t = t } end
    table.sort(top, function(x, y) return x.t > y.t end)
    local parts = {}
    for n = 1, math.min(8, #top) do parts[#parts + 1] = string.format("%s %.2f", top[n].k, top[n].t / frames * 1000) end
    lua = lua .. " | top ms/frame: " .. table.concat(parts, ", ")
    CW.prof2 = CW.prof2 or {}
    for k, t in pairs(CW.prof) do CW.prof2[k] = (CW.prof2[k] or 0) + t end
    CW.prof = {}
  end
  CW.f, CW.t, CW.next = frame, now, now + 1
  local stars = a.getWanted()
  local nb, near = 0, 0
  for _, c in ipairs(list) do
    if c.backup then nb = nb + 1 end
    if c.d < 60 then near = near + 1 end
  end
  if stars > 0 then
    CW.most[stars] = math.max(CW.most[stars] or 0, #list)
    if #list >= 6 then CW.fpsMin = math.min(CW.fpsMin, fps) end
  end
  local m = {}
  for s = 1, 5 do if CW.most[s] then m[#m + 1] = string.format("%d*:%d", s, CW.most[s]) end end
  T.log("COPWATCH %d* chasing %d (backup %d) within 60 m %d fps %.1f | most %s | cop-cop crashes %d flipped %d | fps min with 6+ chasing %s | %s",
        stars, #list, nb, near, fps, table.concat(m, " "), CW.S.copCrashes or 0, CW.S.flips or 0,
        CW.fpsMin < 1e9 and string.format("%.1f", CW.fpsMin) or "-", lua)
end

function P.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.mc_cops = mcCops()
  T.copWatch = copWatch
end

return P
