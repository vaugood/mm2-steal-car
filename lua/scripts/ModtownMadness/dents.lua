-- Modtown Madness 2: crash dents on your car (dents branch).
--
-- The work is in our hook (mm2hook/modtown.patch, vehCarDents): this only
-- hands config.lua's dent* values to it at every game state begin. A hook
-- without vehCarDents: no dents, nothing else changes. Repairs, respawns
-- and another car take the dents away by themselves (vehCar:ClearDamage,
-- vehCar:Reset, a car's Init).

local D = {}

local KEYS = {
  { "MinStrength", "dentMinHit" }, { "DepthPer", "dentPer" }, { "MaxHit", "dentMaxHit" },
  { "MaxDepth", "dentMaxDepth" }, { "MaxSide", "dentMaxSide" }, { "Radius", "dentRadius" },
  { "RadiusPer", "dentRadiusPer" }, { "Crumple", "dentCrumple" }, { "Paint", "dentPaint" }, 
  { "Marks", "dentMarks" }, { "Piece", "dentPiece" }, { "Shade", "dentShade" }, { "Debug", "dentLog" },
}

function D.available()
  return type(vehCarDents) == "table"
end

function D.apply(cfg, log)
  if not D.available() then
    if cfg.dents and log then log("dents: this hook has none") end
    return false
  end
  local ok, err = pcall(function()
    for _, k in ipairs(KEYS) do
      if cfg[k[2]] ~= nil then vehCarDents[k[1]] = cfg[k[2]] end
    end
    vehCarDents.Enabled = cfg.dents == true
  end)
  if log then log("dents: %s%s", cfg.dents and "on" or "off", ok and "" or " (" .. tostring(err) .. ")") end
  return ok
end

return D
