-- Modtown Madness 2: chasing cops don't shove the car you left (play-fixes-8).
--
-- Play-test 30 (sf, logs\20261220-171318-play p5-p7): out of the car, a
-- chasing cop came up the road behind it and pushed your parked, empty car
-- 24 m down the hill at up to 7 m/s, tyres smoking. The chase drives a cop
-- to you on foot (wanted.lua: SetChaseTarget on the ped); the game's AI
-- route ignores the player's car (copblock.lua says the same of a car you
-- sit in), so a car standing in the cop's way is simply driven through.
-- The siren's steering round traffic (siren.lua) only steers round traffic
-- cars; your car is one of the things its side probe keeps clear of
-- ("your car 0.00 m off"), not a car to pass.
--
-- While you're on foot, a chasing cop with your car (or a car you left,
-- the stand-ins) in its way ahead (across its heading within the two cars'
-- half widths + copShoveMargin) is sent past it: its chase target is put
-- on a line copShovePassGap m clear of the car on the side away from it
-- (the other side if a wall or a prop is there), a carrot ahead along that
-- line (as copblock.lua passes your car in a slow chase), at
-- copShovePassSpeed within copShovePassNear m, until it is past; wanted.lua
-- sends it to you again after that. With no room on either side (or stuck
-- copShovePassStuck s on the pass) it is held to a braking curve
-- (copShoveDecel) that stops it copShoveStop m short of the car instead.
-- SetChaseTarget / SetSpeedCap, set every frame after the wanted level's
-- (the lowest cap wins; they let go by themselves). Needs the modtown hook.
-- Switch: cfg.copShoveGuard (copShovePass false: stops short, no pass).
-- (A first version only stopped it: pf8_shove, the cop then sat behind
-- your car for 13 s while you ran 46 m off.)
--
-- main.lua: init (with hooks), update(dt, onFoot) after the wanted level's
-- own caps.

local G = {}

local cfg, log, H = nil, function() end, nil
local stats = { capped = 0, stops = 0, cops = {}, last = nil }
local logged = {}  -- cop index -> os.clock() of the last log line
local pass = {}    -- cop index -> { e (the car), s (side to pass on, along `right`; nil: stops), fwd, right, t, still }

local function v(x, y, z) return Vector3(x, y, z) end
local function flatUnit(x, z)
  local l = math.sqrt(x * x + z * z)
  if l < 1e-6 then return nil end
  return v(x / l, 0, z / l)
end

function G.init(config, logFn, hooks)
  cfg, log, H = config, logFn or log, hooks or {}
  G.reset()
end

function G.reset()
  stats = { capped = 0, stops = 0, cops = {}, last = nil }
  logged = {}
  G.clearPasses()
end

function G.stats() return stats end
function G.clearPasses() pass = {} end

-- the car `car` (a vehCar) as { pos, side (flat unit), back (flat unit), hw, hl }
local function carBox(car)
  local m = car.Instance:GetMatrix()
  local sz = car.CarSim.Size
  local hw = (sz and sz.x > 1 and sz.x < 4) and sz.x / 2 or 1.05
  local hl = (sz and sz.z > 2 and sz.z < 16) and sz.z / 2 or 2.5
  local r0, r2 = m:GetRow(0), m:GetRow(2)
  return { pos = m:GetRow(3), side = flatUnit(r0.x, r0.z) or v(1, 0, 0), back = flatUnit(r2.x, r2.z) or v(0, 0, 1), hw = hw, hl = hl }
end

-- your car (box b) against cop car matrix cm, its heading frame (fwd,
-- right; nil: from cm): in its way? Returns the cap (a braking curve to
-- copShoveStop m short of the car), the gap, how far ahead the car's
-- centre is and how far to the cop's right; nil when it isn't in the way
local function inPath(cm, b, fwd, right)
  local cpos = cm:GetRow(3)
  if not fwd then
    local back = cm:GetRow(2)
    fwd = flatUnit(-back.x, -back.z)  -- (cars face -Z)
    if not fwd then return nil end
    right = v(-fwd.z, 0, fwd.x)
  end
  local d = b.pos - cpos
  if math.abs(d.y) > 4 then return nil end
  local ahead = d.x * fwd.x + d.z * fwd.z
  local lat = d.x * right.x + d.z * right.z
  local function ext(dir)
    return math.abs(b.side.x * dir.x + b.side.z * dir.z) * b.hw + math.abs(b.back.x * dir.x + b.back.z * dir.z) * b.hl
  end
  local copHW, copHL = cfg.copShoveCopHalfWidth or 1.0, cfg.copShoveCopHalfLength or 2.5
  local wide = ext(right) + copHW + (cfg.copShoveMargin or 0.3)
  local long = ext(fwd) + copHL
  if ahead <= -long or ahead > (cfg.copShoveScan or 30) then return nil end
  local gap = ahead - long
  local room = math.max(0, gap - (cfg.copShoveStop or 1.0))
  return math.sqrt(2 * (cfg.copShoveDecel or 5.0) * room), gap, ahead, lat, math.abs(lat) <= wide, wide, long
end

-- no wall (nor a banger: a lamp post, a parked prop car) between the car
-- and a passing line `off` m to side `dir`, and along that line from
-- behind the car to past it
local function sideClear(b, dir, fwd, off)
  local function clear(a, c)
    local o, e = a + v(0, 0.8, 0), c + v(0, 0.8, 0)
    if PHYS:Collide(o, e) then return false end
    local okB, hb = pcall(function() return PHYS:CollideMask(o, e, 2, 8) end)
    return not (okB and hb)
  end
  local line = b.pos + dir * off
  return clear(b.pos, b.pos + dir * (off + 1.2)) and clear(line - fwd * (b.hl + 6), line + fwd * (b.hl + 8))
end


function G.update(dt, onFoot)
  if not cfg or not cfg.copShoveGuard or not onFoot then pass = {}; return end
  local boxes = {}
  pcall(function() boxes[#boxes + 1] = { b = carBox(Player.Car), name = "your car" } end)
  if cfg.copShoveParked ~= false and H.parked then
    for _, e in ipairs(H.parked() or {}) do
      pcall(function() boxes[#boxes + 1] = { b = carBox(e.car), name = "a car you left" } end)
    end
  end
  if #boxes == 0 then return end
  local stolen = H.stolen and H.stolen() or {}
  local scan = (cfg.copShoveScan or 30) + 8
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    local st = pass[i]
    if not (cop and cop.Car and not stolen[i] and cop.InPursuit and not cop.IsDamagedOut) then
      pass[i] = nil
    else
      local cm = cop.Car.Instance:GetMatrix()
      local cp = cm:GetRow(3)
      local vel = cop.Car:GetICS().Velocity
      local speed = math.sqrt(vel.x * vel.x + vel.z * vel.z)
      -- passing: the car it passes, in the heading it had when it started
      local hit = nil
      if st then
        local e = st.e
        local cap, gap, ahead, lat, inWay, wide, long = inPath(cm, e.b, st.fwd, st.right)
        if cap and e.b.pos:Dist(cp) < scan then
          hit = { e = e, cap = cap, gap = gap, ahead = ahead, lat = lat, inWay = inWay, wide = wide, long = long }
        else
          pass[i], st = nil, nil  -- (past it, or off)
        end
      end
      if not hit then
        for _, e in ipairs(boxes) do
          if e.b.pos:Dist(cp) < scan then
            local cap, gap, ahead, lat, inWay, wide, long = inPath(cm, e.b)
            if cap and inWay and ahead > 0 and (not hit or cap < hit.cap) then
              hit = { e = e, cap = cap, gap = gap, ahead = ahead, lat = lat, inWay = inWay, wide = wide, long = long }
            end
          end
        end
      end
      if hit then
        if not st then
          local back = cm:GetRow(2)
          local fwd = flatUnit(-back.x, -back.z) or v(0, 0, 1)
          local right = v(-fwd.z, 0, fwd.x)
          st = { e = hit.e, fwd = fwd, right = right, t = 0, still = 0, tried = 0 }
          pass[i] = st
        end
        st.t = st.t + dt
        -- (copShovePass) a side to pass on: away from where the car sits
        -- across its way, the other one if that's walled; neither: it stops
        local off = hit.wide + (cfg.copShovePassGap or 1.2)
        if cfg.copShovePass ~= false and st.s == nil and st.tried < 2 then
          local first = hit.lat >= 0 and -1 or 1
          for _, sd in ipairs({ first, -first }) do
            if sideClear(hit.e.b, st.right * sd, st.fwd, off) then st.s = sd; break end
          end
          st.tried = 2
          log("cop #%d coming at %s (%.1f m off at %.1f m/s): %s", i, hit.e.name, hit.gap, speed,
              st.s and string.format("passes it on its %s", st.s > 0 and "right" or "left") or "no room either side: stops short of it")
          if st.s then stats.passes = (stats.passes or 0) + 1 end
        end
        -- stuck on its pass (walled after all, a jam): stops short instead
        if st.s and speed < 0.5 and hit.inWay then
          st.still = st.still + dt
          if st.still > (cfg.copShovePassStuck or 3.0) then
            log("cop #%d stuck passing %s: stops short of it", i, hit.e.name)
            st.s = nil
            stats.stuck = (stats.stuck or 0) + 1
          end
        else
          st.still = 0
        end
        local cap
        if st.s then
          -- sent along the passing line, a carrot ahead of it (a chase
          -- target within ~12.5 m stops the AI: copblock.lua), slowly
          local pspeed = cfg.copShovePassSpeed or 5.0
          cap = (hit.gap < (cfg.copShovePassNear or 15)) and pspeed or nil
          local reach = math.max(cfg.copShovePassCarrot or 16, 12.5 + (cap or speed) + 2)
          local target = hit.e.b.pos + st.right * (st.s * off) + st.fwd * (reach - hit.ahead)
          pcall(function() cop:SetChaseTarget(target) end)
          stats.passFrames = (stats.passFrames or 0) + 1
          -- (the target alone moved it over too little: 1.8 m in 19 m,
          -- pf8_shove; the AI keeps to its lane. So also the hook's steering
          -- offset, as siren.lua steers round traffic: the line it drives +
          -- the move still needed, to the cop's right +. Not while the
          -- siren steers this cop round traffic itself)
          if cfg.copShovePassSteer ~= false then
            local okS, sst = pcall(function() return require("scripts/ModtownMadness/siren").copSteer() end)
            if not (okS and type(sst) == "table" and sst["cop" .. i]) then
              local move = st.s * off + hit.lat  -- (the cop sits -lat across from the car)
              local okL, line = pcall(function() return cop.SteerLine end)
              line = (okL and type(line) == "number" and math.abs(line) < 50) and line or 0
              local mx = cfg.copShovePassSteerMax or 5.5
              local want = math.max(-mx, math.min(mx, line + move))
              if pcall(function() cop:SetSteerOffset(want, cfg.copShovePassSteerRate or 6.0) end) then
                stats.steerFrames = (stats.steerFrames or 0) + 1
                st.steer = want
              end
            end
          end
          -- (still in its way, not yet moved over enough: the curve too)
          -- (no creeping into it once at the stop line, unless it is all but
          -- clear of it: 1.9 m across with 1.96 m to clear, pf8_shove, it
          -- stopped there for good)
          if hit.inWay and math.abs(hit.lat) < hit.wide - 0.2 then
            local touch = hit.wide - (cfg.copShoveMargin or 0.3)
            local nearlyClear = math.abs(hit.lat) >= touch - (cfg.copShovePassScrape or 0.25)
            local c2 = (hit.gap > (cfg.copShoveStop or 1.0) + 1.0 or nearlyClear) and math.max(hit.cap, cfg.copShovePassMin or 2.0) or hit.cap
            cap = math.min(cap or 99, c2)
          end
        elseif hit.inWay then
          cap = hit.cap
        end
        if cap and (cap < speed + 2 or cap < 1) then
          local okC = pcall(function()
            local has = cop.SpeedCap
            if not has or has < 0 or has > cap then cop:SetSpeedCap(cap) end
          end)
          if okC then
            stats.capped = stats.capped + 1
            stats.cops[i] = (stats.cops[i] or 0) + 1
            if cap < 0.5 then stats.stops = stats.stops + 1 end
          end
        end
        stats.last = { cop = i, cap = cap, gap = hit.gap, lat = hit.lat, what = hit.e.name, speed = speed, side = st.s }
        local now = os.clock()
        if not logged[i] or now - logged[i] > 2 then
          logged[i] = now
          log("cop #%d by %s: %.1f m off, %.1f m across, at %.1f m/s%s%s", i, hit.e.name, hit.gap, hit.lat, speed,
              st.s and string.format(", passing on its %s (steer offset %s)", st.s > 0 and "right" or "left",
                                     st.steer and string.format("%.2f m", st.steer) or "-") or "",
              cap and string.format(", capped to %.1f m/s", cap) or "")
        end
      end
    end
  end
end

return G
