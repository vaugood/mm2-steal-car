-- Modtown Madness 2 autotest: hook-cleanup branch scenarios.
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   state_clear [to=noclear]
--       The modtown hook keeps per-car state in static maps keyed by object
--       pointer (traffic speed caps, released caps, red-light holds, side
--       offsets, police chase targets / caps). Since hook-cleanup it drops
--       them when a game state ends. In Cruise: speed cap 0 + side offset
--       0.5 m on 4 traffic cars, a cap set and cleared on a 5th (a "released"
--       entry), chase target + speed cap on every police officer, all
--       refreshed every frame until the level is gone. At frame 150
--       `aiVehicleSpline.GetModtownStateCounts()` is logged, then
--       Game:BeDone(); the counts are logged again in Lua's onStateEnd (the
--       hook clears just before it), in the menu, and when the next Cruise
--       begins (the autotest starts it again), before any car updates.
--       FAILs if nothing was set, or anything is left at the next level.
--       `to=noclear` (SetModtownStateClear(false)) is the control: the
--       entries survive the level, so it must FAIL.
--
--   traffic_bound
--       Which collision bound traffic uses (PLAN.md "Game modes": the
--       generated mods\bound\va_*_BOUND.bnd files, lifted clear of kerbs).
--       For each traffic model on the map: its ambient car's
--       Instance:GetBound(0) Min / Max against the min / max of the vertices
--       in mods\bound\<model>_BOUND.bnd. Then (Cruise only) the player car is
--       rebuilt as the first model (Player:ReInit) and its bound compared
--       the same way. `BOUND` lines; RESULT says whether ambient cars use the
--       file (they use a box from their AI data: they don't) and whether
--       the rebuilt player car does. Runs in any mode (mode=blitz etc.).

local F = {}
local T, H

local FLAG = "modtown_stateclear_flag.txt"

local function counts()
  local ok, a, b, c, d, e = pcall(function() return aiVehicleSpline.GetModtownStateCounts() end)
  if not ok then return nil end
  return { caps = a, released = b, holds = c, offsets = d, chase = e }
end

local function countStr(n)
  if not n then return "no GetModtownStateCounts in this hook" end
  return string.format("caps %d, released %d, light holds %d, side offsets %d, police chase %d",
    n.caps, n.released, n.holds, n.offsets, n.chase)
end

local function total(n)
  return n and (n.caps + n.released + n.holds + n.offsets + n.chase) or -1
end

local function readFlag()
  local f = io.open(FLAG, "r")
  if not f then return nil end
  local phase, t, mode = (f:read("*l") or ""):match("^(%S+) (%d+) (%S+)")
  f:close()
  t = tonumber(t)
  if not phase or not t or os.time() - t > 600 then os.remove(FLAG); return nil end
  return { phase = phase, mode = mode }
end

local function writeFlag(phase, mode)
  local f = io.open(FLAG, "w")
  if f then f:write(string.format("%s %d %s\n", phase, os.time(), mode)); f:close() end
end

-------------------------------------------------------------------------------
-- state_clear
-------------------------------------------------------------------------------
local S = nil

local function arm(T)
  S.cars, S.cops = {}, {}
  local n = AIMAP.NumAmbientVehicles
  for i = 0, n - 1 do
    local amb = AIMAP:Vehicle(i)
    if amb ~= nil and #S.cars < 5 then S.cars[#S.cars + 1] = amb end
  end
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop ~= nil then S.cops[#S.cops + 1] = cop end
  end
  T.log("state_clear: %d traffic cars of %d, %d police officers; clear on state end %s", #S.cars, n, #S.cops,
    tostring(aiVehicleSpline.GetModtownStateClear()))
end

local function refresh()
  if not S or not S.armed then return end
  for i, amb in ipairs(S.cars) do
    pcall(function()
      if i < #S.cars or #S.cars == 1 then
        amb:SetSpeedCap(0)
        amb:SetSideOffset(0.5)
      else
        amb:SetSpeedCap(0)
        amb:ClearSpeedCap() -- leaves a "released" entry until its next update
      end
    end)
  end
  for _, cop in ipairs(S.cops) do
    pcall(function()
      local p = cop.Car.Instance:GetMatrix():GetRow(3)
      cop:SetChaseTarget(p)
      cop:SetSpeedCap(0)
    end)
  end
end

local function stateClear()
  local steps = {
    { at = 30, run = function(T)
        os.remove(FLAG)
        S = { mode = os.getenv("MODTOWN_TEST_TO") or "clear" }
        local n = counts()
        T.log("state_clear: mode %s; counts at the start: %s", S.mode, countStr(n))
        if not n then T.log("RESULT FAIL this hook has no GetModtownStateCounts"); T.quit(); return end
        if S.mode == "noclear" then
          aiVehicleSpline.SetModtownStateClear(false)
          T.log("state_clear: control, SetModtownStateClear(false)")
        else
          aiVehicleSpline.SetModtownStateClear(true)
        end
        arm(T)
        S.armed = true
      end },
    { from = 31, to = 1e9, each = function(T, f) refresh() end },
    { at = 150, run = function(T)
        local n = counts()
        T.log("state_clear: set in Cruise: %s", countStr(n))
        T.log("RESULT %s state set before the level end: %s", (n.caps > 0 and n.offsets > 0 and n.chase > 0) and "ok" or "FAIL", countStr(n))
        T.log("SHOT sc_set")
      end },
    { at = 170, run = function(T)
        writeFlag("ended", S.mode)
        T.log("state_clear: ending the game (Game:BeDone)")
        Game:BeDone()
      end },
    { at = 60 * 60, done = true },
  }
  -- main.lua calls these (see its onStateEnd / onModLoaded / onStateBegin)
  steps.stateEnd = function(T)
    if Game == nil then return end
    T.log("state_clear: Lua onStateEnd of the Cruise level (after the hook's state-end callback): %s", countStr(counts()))
  end
  steps.menuLoaded = function(T)
    local fl = readFlag()
    if not fl then return end
    T.log("state_clear: in the menu: %s", countStr(counts()))
    writeFlag("menu", fl.mode)
  end
  steps.menuTick = function(T, frame)
    if frame % 30 == 0 then T.log("state_clear: menu heartbeat frame %d", frame) end
  end
  steps.gameBegins = function(T)
    local fl = readFlag()
    if not fl then return false end
    os.remove(FLAG)
    local n = counts()
    T.log("state_clear: the next level begins (mode %s, before any car updates): %s", fl.mode, countStr(n))
    T.log("RESULT %s next level starts with %d entries left from the last one (%s)%s",
      total(n) == 0 and "ok" or "FAIL", total(n), countStr(n),
      fl.mode == "noclear" and " [control: SetModtownStateClear(false), must FAIL]" or "")
    pcall(function() aiVehicleSpline.SetModtownStateClear(true) end)
    T.quit()
    return true
  end
  return steps
end

-------------------------------------------------------------------------------
-- traffic_bound
-------------------------------------------------------------------------------
local function fileBox(model)
  local f = io.open("mods/bound/" .. model .. "_BOUND.bnd", "r")
  if not f then return nil end
  local mn, mx = { 1e9, 1e9, 1e9 }, { -1e9, -1e9, -1e9 }
  local nv = 0
  for line in f:lines() do
    local x, y, z = line:match("^v%s+(%S+)%s+(%S+)%s+(%S+)")
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if x and y and z then
      nv = nv + 1
      local p = { x, y, z }
      for k = 1, 3 do
        if p[k] < mn[k] then mn[k] = p[k] end
        if p[k] > mx[k] then mx[k] = p[k] end
      end
    end
  end
  f:close()
  if nv == 0 then return nil end
  return { min = mn, max = mx, verts = nv }
end

local function boundBox(inst)
  local ok, b = pcall(function() return inst:GetBound(0) end)
  if not ok or b == nil then return nil end
  local mn, mx = b.Min, b.Max
  return { min = { mn.x, mn.y, mn.z }, max = { mx.x, mx.y, mx.z } }
end

local function boxStr(b)
  if not b then return "none" end
  return string.format("min (%.2f, %.2f, %.2f) max (%.2f, %.2f, %.2f)", b.min[1], b.min[2], b.min[3], b.max[1], b.max[2], b.max[3])
end

-- largest difference between the two boxes' corners
local function boxDiff(a, b)
  local d = 0
  for k = 1, 3 do
    d = math.max(d, math.abs(a.min[k] - b.min[k]), math.abs(a.max[k] - b.max[k]))
  end
  return d
end

local function trafficBound()
  local R = {}
  return {
    { at = 60, run = function(T)
        local seen, models = {}, {}
        R.amb, R.ambMatch, R.compared = 0, 0, 0
        for i = 0, AIMAP.NumAmbientVehicles - 1 do
          local amb = AIMAP:Vehicle(i)
          -- (the instance is named after its body model: "va_taxi_f_body")
          local name = amb and string.lower(tostring(amb.Instance:GetName())):gsub("_body$", "") or nil
          if name and not seen[name] then
            seen[name] = true
            local fb, ab = fileBox(name), boundBox(amb.Instance)
            R.amb = R.amb + 1
            if fb and ab then
              R.compared = R.compared + 1
              local d = boxDiff(fb, ab)
              if d < 0.02 then R.ambMatch = R.ambMatch + 1 end
              models[#models + 1] = name
              T.log("BOUND ambient %-20s bound %s | file (%d verts) %s | differs by %.2f m%s", name, boxStr(ab),
                fb.verts, boxStr(fb), d, d < 0.02 and " (SAME as the lifted file)" or "")
            else
              T.log("BOUND ambient %-20s bound %s | file %s", name, boxStr(ab), fb and boxStr(fb) or "none in mods\\bound")
            end
          end
        end
        R.models = models
        T.log("RESULT %s traffic_bound ambient: %d of %d models with a lifted file use it as their bound (GameMode %s)",
          R.ambMatch == 0 and "ok" or "FAIL", R.ambMatch, R.compared, tostring(MMSTATE.GameMode))
        if R.compared == 0 then T.log("RESULT FAIL traffic_bound: no traffic model with a mods\\bound file found") end
      end },
    { at = 90, run = function(T)
        if MMSTATE.GameMode ~= GAMEMODE_CRUISE or not R.models or not R.models[1] then return end
        local model = R.models[1]
        T.reinit(model, true)
        local pb, fb = boundBox(Player.Car.Instance), fileBox(model)
        local d = (pb and fb) and boxDiff(pb, fb) or -1
        T.log("BOUND player as %-16s bound %s | file %s | differs by %.2f m", model, boxStr(pb), boxStr(fb), d)
        T.log("RESULT %s traffic_bound player car rebuilt as %s uses the lifted file (%.2f m off)",
          (d >= 0 and d < 0.02) and "ok" or "FAIL", model, d)
      end },
    { at = 150, done = true },
  }
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.state_clear = stateClear()
  scenarios.traffic_bound = trafficBound()
end

return F
