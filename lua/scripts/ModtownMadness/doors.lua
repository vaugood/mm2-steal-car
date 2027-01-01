-- Modtown Madness 2: car doors that open (car-doors branch).
--
-- Our hook (mm2hook/modtown.patch, vehCarDoors) cuts a door out of the body
-- when it is first opened and draws it turned on its hinge, with a dark cabin
-- behind it. What it needs to know about a car is below: measured on the
-- car's own model, where the door is painted on. A car without a shape here
-- keeps its doors shut, as does every car with a hook that has no vehCarDoors.
--
-- One door at a time. The traffic's copy of a car ("vpbullet_amb") has the
-- same body, so the same door.

local D = {}

-- Car space, metres: z (front is -), y (up from the road), see cardoors.h
-- in the patch for the words. `reach`: from the hinge to its rear edge.
local SHAPES = {
  -- the Mustang Fastback
  vpbullet = {
    reach = 1.37, hinge = -0.64,
    text = [[
      outline -0.66 0.375  0.70 0.385  0.745 1.31  -0.06 1.325  -0.18 1.27  -0.66 0.93
      hinge -0.64 0.03
      angle 62
      level 0.30 -0.74 1.00 0.88
      level 0.90 -0.72 1.10 0.82
      level 1.355 -0.05 0.86 0.57
      box  0.14 0.30 -0.10   0.62 0.42 0.44  1
      box  0.14 0.42  0.36   0.62 1.02 0.52  1
      box -0.62 0.30 -0.10  -0.14 0.42 0.44  1
      box -0.62 0.42  0.36  -0.14 1.02 0.52  1
      box -0.78 0.56 -0.72   0.78 0.86 -0.46  1
      box -0.10 0.30 -0.46   0.10 0.50 0.30  0
    ]],
  },
}

local cfg, log = {}, function() end
local now = nil  -- { inst, shape, side, share, goal, speed }

function D.init(config, logFn) cfg, log = config, logFn or log end

function D.available() return cfg.doors == true and type(vehCarDoors) == "table" end

-- the shape of an instance's car, or nil
function D.shape(inst)
  if not inst or not D.available() then return nil end
  local ok, name = pcall(function() return inst:GetName() end)
  if not ok or not name then return nil end
  return SHAPES[(tostring(name):lower():gsub("_body$", ""):gsub("_amb$", ""))]
end

local function send()
  vehCarDoors.Open(now.inst, now.shape.text, now.side, now.share)
end

-- `inst`'s door on `side` (-1 left, 1 right) to `goal` (0 shut, 1 open) in
-- `time` s. false: this car's don't open.
function D.to(inst, side, goal, time)
  local shape = D.shape(inst)
  if not shape then return false end
  if not now or not vehCarDoors.IsOn(inst) or now.side ~= side then
    now = { inst = inst, shape = shape, side = side, share = 0 }
  end
  now.from, now.goal, now.t, now.time, now.swing = now.share, goal, 0, math.max(time or 0, 0), nil
  if now.time == 0 then now.share = goal end
  send()
  return true
end

-- shut whichever is open, in `time` s, after `wait` s more
function D.close(time, wait)
  if not now then return end
  now.from, now.goal, now.t, now.time = now.share, 0, -(wait or 0), math.max(time or 0, 0.01)
end

-- shut it again `wait` s from now (a door thrown open)
function D.swing(wait) if now then now.swing = wait end end

-- where the door's rear edge goes, from the car's middle line: `half` the
-- car's width; out and ahead (m)
function D.edge(shape, half, share, at)
  local a = (shape.angle or 62) * math.pi / 180 * share
  local r = at or shape.reach
  return half + r * math.sin(a), -(shape.hinge + r * math.cos(a))
end

-- m ahead of the car's centre where you stand `out` m from its side, the
-- door passing in front of you
function D.standAt(shape, out)
  local r = shape.reach + 0.25
  return -(shape.hinge + math.sqrt(r * r - out * out))
end

-- the same door on the car that takes this one's place (a traffic car becomes yours)
function D.moveTo(inst)
  if not now then return false end
  if not D.shape(inst) then D.shut(); return false end
  now.inst = inst
  send()
  return true
end

function D.shut()
  if now and type(vehCarDoors) == "table" then vehCarDoors.Shut() end
  now = nil
end

-- the level's models are going, or new ones have come
function D.reset()
  now = nil
  if type(vehCarDoors) == "table" then vehCarDoors.Reset() end
end

-- how far it is open: 0..1, and on which side
function D.share() return now and now.share or 0, now and now.side end
function D.isOn(inst) return now ~= nil and vehCarDoors.IsOn(inst) end

function D.update(dt)
  -- (the hook let go of it: that car was rebuilt or is gone)
  if now and now.share > 0 and vehCarDoors.GetOpen() == 0 then now = nil end
  if now and now.swing then
    now.swing = now.swing - dt
    if now.swing <= 0 then now.swing = nil; D.close(0.35) end
  end
  if not now or now.time == 0 then
    if now and now.goal == 0 then D.shut() end
    return
  end
  now.t = now.t + dt
  local q = math.max(0, math.min(now.t / now.time, 1))
  -- (opening: off quickly and slower to its stop; shutting: faster and faster)
  local e = now.goal > now.from and 1 - (1 - q) * (1 - q) or q * q
  now.share = now.from + (now.goal - now.from) * e
  if q >= 1 then
    now.time = 0
    if now.goal == 0 then D.shut(); return end
  end
  send()
end

return D
