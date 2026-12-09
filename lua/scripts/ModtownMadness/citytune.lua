-- Modtown Madness 2: per-city tuning.
--
-- config.lua's cityTuning[level] = { key = value, ... } replaces those
-- config values while that city is loaded (London's long straight roads
-- need different chase numbers than sf's hills: london-escape). Applied by
-- main.lua at every game state begin; the values of the city before are put
-- back first, so going from London to sf in one session restores sf's.
--
-- Tests that change a config value after the level has loaded keep their
-- change for that level (it's only undone at the next apply when the key is
-- one of the city's overrides).

local C = {}

local NIL = {}      -- stands for "was nil" in `saved`
local saved = {}    -- key -> the value before the current city's override
local current = nil -- the city applied

function C.apply(cfg, city, log)
  for k, val in pairs(saved) do
    if val == NIL then cfg[k] = nil else cfg[k] = val end
  end
  saved = {}
  current = city
  local t = cfg.cityTuning and cfg.cityTuning[city]
  if not t then return 0 end
  local n = 0
  for k, val in pairs(t) do
    local old = cfg[k]
    if old == nil then saved[k] = NIL else saved[k] = old end
    cfg[k] = val
    n = n + 1
  end
  if log then log("city tuning for '%s': %d value(s) replaced", tostring(city), n) end
  return n
end

-- the city whose tuning is applied (nil: none yet)
function C.city() return current end

-- the value `key` had before the city's override (for tests and logs), or
-- the current one when the city doesn't override it
function C.base(cfg, key)
  local s = saved[key]
  if s == nil then return cfg[key] end
  if s == NIL then return nil end
  return s
end

return C
