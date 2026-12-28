-- Modtown Madness 2 autotest: long frames (hitch branch). From main.lua.
--
--   hitch [to=<flag>[_<flag>...]]
--       25 s (`long`: 60) from 5 s after the start, then quits. Every frame over 60 ms
--       is a `HITCH` line: its length, the part spent in each script mod's
--       onUpdate/onCull, and Lua's memory before and after (a drop: the
--       garbage collector finished a cycle). Then a RESULT line. Flags:
--         nomod    our mod's hooks are taken out of the hook's list
--         noprobe  the probe mod's too
--         nogc     Lua's garbage collector stopped
--         foot     on foot (real E)
--         wanted   3 stars, never busted
--         five     5 stars, never busted, never hurt
--         drive    real UP held
--         prof     PROF lines: our mod's time and garbage by function (slows it)
--         parts    PARTS line: ms a frame of each module's update, of the garbage
--                  clean-up and of what draws (hardly slows it)
--         run      real UP + SPACE held (with foot)
--         check    is every car near you in the mod's near-traffic list?
--       No flag: sitting in the car on an open road.

local F = {}
local T, H
local S

local function hooks(name)
  local ms = package.loaded["modsystem"] or modsystem
  for i = 1, 20 do
    local n, val = debug.getupvalue(ms.callHook, i)
    if n == "hookCache" then return val[name] or {} end
    if not n then break end
  end
  return {}
end

local function label(fn)
  local s = debug.getinfo(fn, "S").source
  return (s:match("scripts[/\\]([^/\\]+[/\\][^/\\]+)%.lua") or s:match("[^/\\]+$") or s):gsub("\\", "/")
end

local function install(flags)
  for _, hook in ipairs({ "onUpdate", "onCull" }) do
    local list = hooks(hook)
    for i = #list, 1, -1 do
      local fn = list[i]
      local name = label(fn)
      local off = (flags.nomod and name:find("ModtownMadness")) or (flags.noprobe and name:find("ModtownProbe"))
      T.log("hitch: %s hook of %s%s", hook, name, off and ": taken out" or "")
      if off then table.remove(list, i)
      elseif not name:find("ModtownAutotest") then
        local key = name .. (hook == "onCull" and " cull" or "")
        list[i] = function(...)
          local t = os.clock()
          if flags.prof and S.t0 and name:find("ModtownMadness") then S.profile(fn, ...) else fn(...) end
          S.part[key] = (S.part[key] or 0) + os.clock() - t
        end
      end
    end
  end
end

-- `prof`: every 50 VM instructions, the time and memory since the last look
-- go to the function running then, and to every function on the stack
local function profiler()
  local own, all = {}, {}
  local function add(t, k, dt, dm)
    local e = t[k]
    if not e then e = { 0, 0 }; t[k] = e end
    e[1], e[2] = e[1] + dt, e[2] + math.max(0, dm)
  end
  local lt, lm
  S.profile = function(fn, ...)
    lt, lm = os.clock(), collectgarbage("count")
    debug.sethook(function()
      local dt, dm = os.clock() - lt, collectgarbage("count") - lm
      local seen = {}
      for lvl = 2, 30 do
        local i = debug.getinfo(lvl, "S")
        if not i then break end
        if i.what ~= "C" then
          local k = i.short_src:match("[^/\\]+$") .. ":" .. i.linedefined
          if lvl == 2 then add(own, k, dt, dm) end
          if not seen[k] then seen[k] = true; add(all, k, dt, dm) end
        end
      end
      lt, lm = os.clock(), collectgarbage("count")
    end, "", 50)
    fn(...)
    debug.sethook()
  end
  S.profileEnd = function()
    for what, t in pairs({ own = own, all = all }) do
      for col, unit in ipairs({ "ms", "kB" }) do
        local l = {}
        for k, e in pairs(t) do l[#l + 1] = { k, e[col] } end
        table.sort(l, function(a, b) return a[2] > b[2] end)
        local out = {}
        for i = 1, math.min(16, #l) do out[i] = string.format("%s %.2f", l[i][1], l[i][2] / S.n * (col == 1 and 1000 or 1)) end
        T.log("PROF %s, %s a frame: %s", what, unit, table.concat(out, ", "))
      end
    end
  end
end

-- `parts`: every module's update, the clean-up and the drawing nodes that
-- can be timed. (os.clock counts whole ms: right on average only)
local function parts()
  local M, sum = modsystem.getMod("modtownmadness"), {}
  local function wrap(t, k, name)
    local f = t[k]
    t[k] = function(...)
      local t0 = os.clock()
      local r = table.pack(f(...))
      sum[name] = (sum[name] or 0) + os.clock() - t0
      return table.unpack(r, 1, r.n)
    end
  end
  for name, m in pairs(M) do
    if type(m) == "table" and name ~= "api" and type(rawget(m, "update")) == "function" then wrap(m, "update", name) end
  end
  for _, name in ipairs({ "wanted", "siren", "reactions", "copsight", "peddodge", "jobs", "world", "carjack" }) do
    local m = package.loaded["scripts/ModtownMadness/" .. name]
    if type(m) == "table" and type(m.update) == "function" and M[name] ~= m then wrap(m, "update", name) end
  end
  if M.collectGarbage then wrap(M, "collectGarbage", "GARBAGE") end
  for _, name in ipairs({ "screen", "places", "pickups", "upgrades" }) do
    if type(M[name]) == "table" then M[name].timing = function(x) sum["draw " .. name] = (sum["draw " .. name] or 0) + x end end
  end
  S.partsStart = function() for k in pairs(sum) do sum[k] = nil end end
  S.partsEnd = function()
    local l, out = {}, {}
    for k, t in pairs(sum) do l[#l + 1] = { k, t / S.n * 1000 } end
    table.sort(l, function(a, b) return a[2] > b[2] end)
    for i, e in ipairs(l) do if e[2] >= 0.01 then out[i] = string.format("%s %.2f", e[1], e[2]) end end
    T.log("PARTS ms a frame: %s", table.concat(out, ", "))
    local sc = type(M.screen) == "table" and M.screen.state and M.screen.state().stats
    if sc then T.log("PARTS screen.lua's last frame: %d vertices", sc.verts) end
  end
end

local function tick(now)
  local mem = collectgarbage("count")
  if S.last and S.t0 then
    local dt = now - S.last
    S.n = S.n + 1
    S.dts[S.n] = dt
    local lua, parts = 0, {}
    for k, t in pairs(S.part) do
      lua = lua + t
      S.sum[k] = (S.sum[k] or 0) + t
      if t > 0.002 then parts[#parts + 1] = string.format("%s %.0f", k, t * 1000) end
    end
    if mem < S.mem - 200 then S.drops = S.drops + 1 end
    if dt > 0.06 then
      S.hits[#S.hits + 1] = dt
      S.luaHit = S.luaHit + lua
      T.log("HITCH %.0f ms at %.1f s (%.1f s after the last), Lua %.0f ms (%s), memory %.0f -> %.0f kB", dt * 1000, now - S.t0,
            now - (S.lastHit or S.t0), lua * 1000, table.concat(parts, ", "), S.mem, mem)
      S.lastHit = now
    end
  end
  -- `check`: every car within 15 m of you must be in the mod's list
  if S.flags.check then
    local list, pos = H.onfootApi().nearTraffic()
    if list then
      local has = {}
      for _, i in ipairs(list) do has[i] = true end
      S.checked, S.listed = (S.checked or 0) + 1, (S.listed or 0) + #list
      for i = 0, AIMAP.NumAmbientVehicles - 1 do
        local amb = AIMAP:Vehicle(i)
        if amb and amb.Instance.Flags ~= 0 and amb:GetMatrix():GetRow(3):Dist(pos) < 15 then
          S.near = (S.near or 0) + 1
          if not has[i] then S.missed = (S.missed or 0) + 1; T.log("MISSED traffic #%d at %.1f m", i, amb:GetMatrix():GetRow(3):Dist(pos)) end
        end
      end
    end
  end
  S.last, S.mem, S.part = now, mem, {}
end

function F.register(scenarios, t, h)
  T, H = t, h
  scenarios.hitch = {
    { at = 30, run = function()
        S = { secs = 25, part = {}, sum = {}, dts = {}, hits = {}, n = 0, luaHit = 0, drops = 0, mem = 0, flags = {} }
        S.to = os.getenv("MODTOWN_TEST_TO") or ""
        for f in S.to:gmatch("[^_]+") do S.flags[f] = true end
        if S.flags.long then S.secs = 60 end
        H.placeOnOpenRoad(T)
        if S.flags.prof then profiler() end
        if S.flags.parts then parts() end
        install(S.flags)
        if S.flags.nogc then collectgarbage("stop") end
        S.start = os.clock()
      end },
    { at = 90, run = function() if S.flags.foot then T.log("KEYS tap E") end end },
    { at = 150, run = function()
        if S.flags.wanted or S.flags.five then
          local c, a = H.modCfg, H.onfootApi()
          c.bustTime, c.starEvery = 999, 1e9
          if S.flags.five then c.maxWanted = 5 end
          for _ = 1, 8 do if a.getWanted() < (S.flags.five and 5 or 3) then a.raiseWanted("test") end end
          T.log("hitch: %d stars", a.getWanted())
        end
        if S.flags.drive or S.flags.run then T.log("KEYS down UP") end
        if S.flags.run then T.log("KEYS down SPACE") end
      end },
    { from = 31, to = 1e9, each = function()
        if not S or S.done then return end
        local now = os.clock()
        if S.flags.five then
          H.onfootApi().setHealth(100)
          local d = Player.Car.CarDamage
          if d.DamageAmount > 0.5 * d.MaxDamage then Player.Car:ClearDamage() end
        end
        if not S.t0 and now - S.start > (S.flags.five and 12 or 5) then S.t0 = now; S.last = nil; S.sum = {}; if S.partsStart then S.partsStart() end end
        tick(now)
        if S.t0 and now - S.t0 >= S.secs then
          S.done = true
          if S.flags.drive or S.flags.run then T.log("KEYS release") end
          local worst, tot, p = 0, 0, {}
          for _, d in ipairs(S.hits) do worst = math.max(worst, d); tot = tot + d end
          for k, t2 in pairs(S.sum) do p[#p + 1] = string.format("%s %.2f", k, t2 / S.n * 1000) end
          T.log("RESULT hitch %s '%s': %d frames over 60 ms in %d s, worst %.0f ms, %.0f ms in all of which Lua %.0f ms; %.1f fps; %d memory drops; ms a frame: %s",
                tostring(MMSTATE.CityName), S.to, #S.hits, S.secs, worst * 1000, tot * 1000, S.luaHit * 1000, S.n / S.secs, S.drops, table.concat(p, ", "))
          if S.profileEnd then S.profileEnd() end
          if S.partsEnd then S.partsEnd() end
          if S.flags.check then
            T.log("RESULT %shitch check: %d frames, %.1f cars listed, %d times a car within 15 m, %d missed", (S.missed or 0) == 0 and (S.near or 0) > 0 and "ok " or "FAIL ",
                  S.checked or 0, (S.listed or 0) / math.max(1, S.checked or 0), S.near or 0, S.missed or 0)
          end
          table.sort(S.dts)
          local over = 0
          for _, d in ipairs(S.dts) do if d > 0.030 then over = over + 1 end end
          T.log("RESULT hitch frames: %d over 30 ms; median %.1f, 95 %% %.1f, 99 %% %.1f, worst %.1f ms", over, S.dts[math.ceil(S.n * 0.5)] * 1000,
                S.dts[math.ceil(S.n * 0.95)] * 1000, S.dts[math.ceil(S.n * 0.99)] * 1000, S.dts[S.n] * 1000)
          -- what stays after full collections is live (or leaked), the rest was garbage
          local m, ms = { collectgarbage("count") }, {}
          collectgarbage("restart")
          for i = 1, 3 do
            local t = os.clock(); collectgarbage("collect")
            ms[i] = string.format("%.0f ms", (os.clock() - t) * 1000); m[i + 1] = collectgarbage("count")
          end
          T.log("RESULT hitch memory: %.0f kB, after full collections %.0f, %.0f, %.0f kB (%s)", m[1], m[2], m[3], m[4], table.concat(ms, ", "))
          local types, reg = {}, debug.getregistry()
          for k, val in pairs(reg) do local ty = type(k) .. ":" .. type(val); types[ty] = (types[ty] or 0) + 1 end
          local out = {}
          for k, c in pairs(types) do out[#out + 1] = k .. " " .. c end
          T.log("hitch registry: %s", table.concat(out, ", "))
          T.quit()
        end
      end },
  }
end

return F
