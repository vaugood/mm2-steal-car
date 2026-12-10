-- Modtown Madness 2: which game modes the mod runs in (config.lua
-- `modesEnabled`; PLAN.md "Game modes").
--
-- Two gates:
--   1. contexts(cfg) builds main.lua's `info.context`. The hook's modsystem
--      only loads a mod whose context list names the mode being started
--      (MMSTATE.GameMode: cruise, blitz, checkpoint, circuit, crashcourse,
--      cnr), so in a mode that's off the mod is never loaded: no hook of
--      ours runs, nothing is changed. The hook rebuilds Lua at every level
--      start and end, so this is decided afresh for each level.
--   2. guard(M, ...) catches what the context can't tell: a network
--      session. The modsystem gives a multiplayer Cruise the same "cruise"
--      context (its allowMp is true), so onModLoaded checks
--      NETMGR.InSession, and onStateBegin checks again once the game object
--      exists (a multiplayer game is an mmGameMulti, which lacks
--      mmGameSingle's GetOpponentFinishPosition). When it's off, the hooks
--      are taken out of the mod table before the modsystem caches them
--      (that also works on NuHook's stock loader, which ignores
--      onModLoaded returning false) and the rest do nothing.

local G = {}

-- MMSTATE.GameMode -> our name (lua/constants.lua GAMEMODE_*)
local NAMES = { [0] = "cruise", [1] = "checkpoint", [2] = "cnr", [3] = "circuit",
                [4] = "blitz", [5] = "croam", [6] = "crashcourse" }
-- our name -> the modsystem's context name for it
local CONTEXTS = { cruise = "cruise", blitz = "blitz", checkpoint = "checkpoint",
                   circuit = "circuit", crashcourse = "crashcourse", cnr = "cnr" }
-- the mod's hooks that do game work (serialize / deserialize only carry the
-- car-job session total over the level reload: kept unless the mod is off
-- from the start)
local HOOKS = { "onUpdate", "onUpdatePaused", "onStateBegin", "onStateEnd", "onReset",
                "onRenderHudmap", "onRenderUi", "onRenderPersistentUi", "onCull" }

local state = { name = nil, multiplayer = nil, on = nil, why = nil, checked = 0 }

-- Autotest runs only (MODTOWN_TEST set): run-batch modes=<key>:<bool>[,...]
-- overrides modesEnabled for that run, and `fakemp:true` makes the game
-- count as multiplayer (the network path can't be tested for real).
local testModes = nil
if os.getenv("MODTOWN_TEST") and os.getenv("MODTOWN_TEST_MODES") then
  testModes = {}
  for k, val in string.gmatch(os.getenv("MODTOWN_TEST_MODES"), "([%w_]+):(%a+)") do testModes[k] = (val == "true") end
end

local function enabled(cfg)
  local t = (cfg and cfg.modesEnabled) or { cruise = true }
  if not testModes then return t end
  local merged = {}
  for k, val in pairs(t) do merged[k] = val end
  for k, val in pairs(testModes) do merged[k] = val end
  return merged
end

-- main.lua's info.context: the modsystem contexts of the enabled modes
function G.contexts(cfg)
  local list = {}
  for name, ctx in pairs(CONTEXTS) do
    if enabled(cfg)[name] then list[#list + 1] = ctx end
  end
  table.sort(list)
  return list
end

-- Is this a network game? (NETMGR.InSession; once the game exists, also
-- whether it is a multiplayer game object.)
local function multiplayer()
  if testModes and testModes.fakemp then return true, "test: fakemp" end
  local inSession = false
  pcall(function() inSession = NETMGR ~= nil and NETMGR.InSession == true end)
  if inSession then return true, "NETMGR.InSession" end
  if Game ~= nil then
    local ok, f = pcall(function() return Game.GetOpponentFinishPosition end)
    if not ok or type(f) ~= "function" then return true, "the game isn't an mmGameSingle" end
  end
  return false, nil
end

-- Decide for the current level: returns on, mode name, reason.
function G.check(cfg)
  local mode = MMSTATE and NAMES[MMSTATE.GameMode] or "unknown"
  local mp, how = multiplayer()
  local on, why
  if mp and not enabled(cfg).multiplayer then
    on, why = false, "multiplayer (" .. how .. "), modesEnabled.multiplayer is off"
  elseif not enabled(cfg)[mode] then
    on, why = false, "modesEnabled." .. mode .. " is off"
  else
    on, why = true, "modesEnabled." .. mode .. (mp and " and multiplayer" or "") .. " on"
  end
  state.name, state.multiplayer, state.on, state.why = mode, mp, on, why
  state.checked = state.checked + 1
  return on, mode, why
end

-- tests and other mods: { name, multiplayer, on, why, checked }
function G.info() return state end

-- Wraps the mod's hooks (call once, after they're all in M).
function G.guard(M, cfg, log)
  local inner = {}
  for _, k in ipairs(HOOKS) do
    if type(M[k]) == "function" then
      local f = M[k]
      inner[k] = f
      M[k] = function(...)
        if state.on == false then return end
        return f(...)
      end
    end
  end
  -- onStateBegin: the game object exists now, so check again first
  if inner.onStateBegin then
    M.onStateBegin = function(...)
      if state.on == false then return end
      local on, mode, why = G.check(cfg)
      if not on then
        log("off in this game (%s): %s", mode, why)
        return
      end
      return inner.onStateBegin(...)
    end
  end
  M.onModLoaded = function()
    local on, mode, why = G.check(cfg)
    log("game mode %s: %s (%s)", mode, on and "on" or "off", why)
    if on then return true end
    -- out of the table before the modsystem caches the hooks
    for _, k in ipairs(HOOKS) do M[k] = nil end
    M.serialize, M.deserialize = nil, nil
    return false
  end
  if type(M.api) == "table" then M.api.modeInfo = G.info end
end

return G
