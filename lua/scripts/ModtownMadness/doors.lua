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
-- `seat`: where the driver sits, m ahead of the car's centre, and `sit`: how
-- high, `top`: the door's top (jackanim.lua; without them the Fastback's).
-- The plain traffic cars have no door painted on: theirs is a front door
-- where one would be.
-- Not here: the Audi TT and the DB7. Behind their skin is a second wall, and
-- the hook cuts that along, so it would swing out with the door.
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
  -- the taxi
  va_taxi_f = {
    reach = 1.13, hinge = -0.6, seat = -0.15, sit = 0.47, top = 1.355,
    text = [[
      outline -0.62 0.27  0.5 0.27  0.53 1.355  -0.16 1.355  -0.6 0.94
      hinge -0.6 0.03
      angle 62
      level 0.2 -0.7 0.81 0.798
      level 0.92 -0.68 0.88 0.785
      level 1.385 -0.16 0.64 0.561
      box 0.139 0.2 -0.1 0.618 0.37 0.44 1
      box 0.139 0.37 0.36 0.618 0.97 0.52 1
      box -0.618 0.2 -0.1 -0.139 0.37 0.44 1
      box -0.618 0.37 0.36 -0.139 0.97 0.52 1
      box -0.777 0.57 -0.66 0.777 0.87 -0.4 1
    ]],
  },
  -- US sedan
  va_sedans_s = {
    reach = 0.96, hinge = -0.54, seat = -0.13, sit = 0.45, top = 1.347,
    text = [[
      outline -0.56 0.31  0.42 0.31  0.42 1.347  -0.22 1.347  -0.54 0.96
      hinge -0.54 0.03
      angle 62
      level 0.27 -0.64 0.7 0.766
      level 0.95 -0.62 0.77 0.749
      level 1.377 -0.22 0.53 0.575
      box 0.13 0.27 -0.12 0.576 0.35 0.42 1
      box 0.13 0.35 0.34 0.576 0.95 0.5 1
      box -0.576 0.27 -0.12 -0.13 0.35 0.42 1
      box -0.576 0.35 0.34 -0.13 0.95 0.5 1
      box -0.724 0.6 -0.6 0.724 0.9 -0.34 1
    ]],
  },
  -- compact
  va_compact_s = {
    reach = 1.02, hinge = -0.6, seat = -0.13, sit = 0.4, top = 1.305,
    text = [[
      outline -0.62 0.24  0.42 0.24  0.42 1.305  -0.05 1.305  -0.6 0.93
      hinge -0.6 0.03
      angle 62
      level 0.17 -0.7 0.7 0.624
      level 0.87 -0.68 0.77 0.62
      level 0.93 -0.62 0.737 0.587
      level 1.335 -0.05 0.53 0.448
      box 0.124 0.17 -0.12 0.55 0.3 0.42 1
      box 0.124 0.3 0.34 0.55 0.9 0.5 1
      box -0.55 0.17 -0.12 -0.124 0.3 0.42 1
      box -0.55 0.3 0.34 -0.124 0.9 0.5 1
      box -0.692 0.52 -0.66 0.692 0.82 -0.4 1
    ]],
  },
  -- big SUV
  va_largesuv_s = {
    reach = 1.03, hinge = -0.61, seat = -0.13, sit = 0.78, top = 1.655,
    text = [[
      outline -0.63 0.36  0.42 0.36  0.42 1.655  -0.27 1.655  -0.56 1.28  -0.61 1.11
      hinge -0.61 0.03
      angle 62
      level 0.32 -0.71 0.7 0.838
      level 1.12 -0.69 0.77 0.799
      level 1.28 -0.58 0.698 0.761
      level 1.685 -0.27 0.53 0.69
      box 0.155 0.32 -0.12 0.685 0.68 0.42 1
      box 0.155 0.68 0.34 0.685 1.28 0.5 1
      box -0.685 0.32 -0.12 -0.155 0.68 0.42 1
      box -0.685 0.68 0.34 -0.155 1.28 0.5 1
      box -0.861 0.77 -0.67 0.861 1.07 -0.41 1
    ]],
  },
  -- small SUV
  va_smallsuv_s = {
    reach = 1.15, hinge = -0.56, seat = -0.15, sit = 0.6, top = 1.465,
    text = [[
      outline -0.58 0.33  0.58 0.33  0.59 1.09  0.46 1.465  -0.28 1.465  -0.505 1.22  -0.56 1.04
      hinge -0.56 0.03
      angle 62
      level 0.32 -0.66 0.87 0.827
      level 1.06 -0.64 0.94 0.789
      level 1.22 -0.525 0.845 0.741
      level 1.495 -0.28 0.7 0.681
      box 0.153 0.32 -0.1 0.68 0.5 0.44 1
      box 0.153 0.5 0.36 0.68 1.1 0.52 1
      box -0.68 0.32 -0.1 -0.153 0.5 0.44 1
      box -0.68 0.5 0.36 -0.153 1.1 0.52 1
      box -0.855 0.71 -0.62 0.855 1.01 -0.36 1
    ]],
  },
  -- the police car
  vpcop = {
    reach = 1.54, hinge = -0.785, seat = -0.15, sit = 0.47, top = 1.355,
    text = [[
      outline -0.8 0.3  0.69 0.3  0.75 0.42  0.755 1.3  0.49 1.355  0.09 1.345  -0.18 1.28  -0.45 1.14  -0.735 0.95  -0.805 0.86
      hinge -0.785 0.03
      angle 62
      level 0.23 -0.885 1.035 0.727
      level 0.96 -0.865 1.105 0.719
      level 1.14 -0.47 0.996 0.605
      level 1.28 -0.2 0.911 0.551
      level 1.385 0.09 0.865 0.546
      box 0.132 0.23 -0.1 0.586 0.37 0.44 1
      box 0.132 0.37 0.36 0.586 0.97 0.52 1
      box -0.586 0.23 -0.1 -0.132 0.37 0.44 1
      box -0.586 0.37 0.36 -0.132 0.97 0.52 1
      box -0.737 0.61 -0.845 0.737 0.91 -0.585 1
    ]],
  },
  -- Mustang GT
  vpmustang99 = {
    reach = 1.535, hinge = -0.78, seat = -0.15, sit = 0.43, top = 1.31,
    text = [[
      outline -0.79 0.27  0.68 0.27  0.755 0.4  0.755 1.28  0.5 1.31  0.17 1.305  -0.16 1.24  -0.46 1.09  -0.7 0.9  -0.8 0.8
      hinge -0.78 0.03
      angle 62
      level 0.2 -0.88 1.035 0.728
      level 0.92 -0.86 1.105 0.721
      level 1.09 -0.48 1 0.618
      level 1.24 -0.18 0.908 0.564
      level 1.34 0.17 0.865 0.557
      box 0.132 0.2 -0.1 0.586 0.33 0.44 1
      box 0.132 0.33 0.36 0.586 0.93 0.52 1
      box -0.586 0.2 -0.1 -0.132 0.33 0.44 1
      box -0.586 0.33 0.36 -0.132 0.93 0.52 1
      box -0.737 0.57 -0.84 0.737 0.87 -0.58 1
    ]],
  },
  -- New Beetle
  vpbug = {
    reach = 1.1, hinge = -0.67, seat = -0.14, sit = 0.59, top = 1.47,
    text = [[
      outline -0.62 0.29  0.43 0.29  0.43 1.45  0.18 1.47  -0.11 1.447  -0.38 1.37  -0.59 1.21  -0.69 0.98  -0.69 0.85
      hinge -0.67 0.03
      angle 62
      level 0.22 -0.77 0.71 0.677
      level 0.99 -0.75 0.78 0.608
      level 1.21 -0.61 0.67 0.51
      level 1.37 -0.4 0.59 0.451
      level 1.5 -0.11 0.54 0.423
      box 0.133 0.22 -0.11 0.589 0.49 0.43 1
      box 0.133 0.49 0.35 0.589 1.09 0.51 1
      box -0.589 0.22 -0.11 -0.133 0.49 0.43 1
      box -0.589 0.49 0.35 -0.133 1.09 0.51 1
      box -0.696 0.64 -0.73 0.696 0.94 -0.47 1
    ]],
  },
  -- New Beetle Cup
  vpvwcup = {
    reach = 1.015, hinge = -0.74, seat = 0.01, sit = 0.45, top = 1.28,
    text = [[
      outline -0.67 0.15  0.275 0.15  0.275 1.255  0.05 1.28  -0.18 1.265  -0.41 1.19  -0.645 1.055  -0.75 0.95  -0.76 0.6
      hinge -0.74 0.03
      angle 62
      level 0.08 -0.84 0.555 0.677
      level 0.82 -0.82 0.625 0.627
      level 0.95 -0.77 0.557 0.55
      level 1.055 -0.665 0.502 0.512
      level 1.19 -0.43 0.432 0.463
      level 1.31 -0.18 0.385 0.436
      box 0.142 0.08 -0.26 0.631 0.35 0.28 1
      box 0.142 0.35 0.2 0.631 0.95 0.36 1
      box -0.631 0.08 -0.26 -0.142 0.35 0.28 1
      box -0.631 0.35 0.2 -0.142 0.95 0.36 1
      box -0.7 0.47 -0.8 0.7 0.77 -0.54 1
    ]],
  },
  -- the new Mini
  vpcoop2k = {
    reach = 1.125, hinge = -0.67, seat = -0.15, sit = 0.38, top = 1.25,
    text = [[
      outline -0.67 0.19  0.42 0.19  0.455 0.45  0.455 0.7  0.385 1.25  -0.26 1.25  -0.64 0.89  -0.69 0.78
      hinge -0.67 0.03
      angle 62
      level 0.18 -0.77 0.735 0.64
      level 0.87 -0.75 0.805 0.563
      level 1.28 -0.26 0.565 0.436
      box 0.113 0.18 -0.1 0.501 0.28 0.44 1
      box 0.113 0.28 0.36 0.501 0.88 0.52 1
      box -0.501 0.18 -0.1 -0.113 0.28 0.44 1
      box -0.501 0.28 0.36 -0.113 0.88 0.52 1
      box -0.63 0.52 -0.73 0.63 0.82 -0.47 1
    ]],
  },
  -- the old Mini
  vpcoop = {
    reach = 0.905, hinge = -0.605, seat = -0.01, sit = 0.38, top = 1.205,
    text = [[
      outline -0.61 0.2  0.28 0.2  0.3 0.24  0.295 0.86  0.27 1.205  -0.335 1.205  -0.615 0.865  -0.625 0.8
      hinge -0.605 0.03
      angle 62
      level 0.18 -0.705 0.58 0.643
      level 0.88 -0.685 0.65 0.573
      level 1.235 -0.335 0.41 0.466
      box 0.113 0.18 -0.24 0.501 0.28 0.3 1
      box 0.113 0.28 0.22 0.501 0.88 0.38 1
      box -0.501 0.18 -0.24 -0.113 0.28 0.3 1
      box -0.501 0.28 0.22 -0.113 0.88 0.38 1
      box -0.63 0.53 -0.665 0.63 0.83 -0.405 1
    ]],
  },
  -- Cadillac Eldorado
  vpcaddie = {
    reach = 1.365, hinge = -0.85, seat = -0.15, sit = 0.44, top = 1.31,
    text = [[
      outline -0.86 0.3  0.5 0.3  0.515 1.31  -0.19 1.31  -0.845 0.9  -0.87 0.8
      hinge -0.85 0.03
      angle 62
      level 0.23 -0.95 0.795 0.784
      level 0.93 -0.93 0.865 0.771
      level 1.34 -0.19 0.625 0.575
      box 0.139 0.23 -0.1 0.614 0.34 0.44 1
      box 0.139 0.34 0.36 0.614 0.94 0.52 1
      box -0.614 0.23 -0.1 -0.139 0.34 0.44 1
      box -0.614 0.34 0.36 -0.139 0.94 0.52 1
      box -0.773 0.58 -0.91 0.773 0.88 -0.65 1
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
