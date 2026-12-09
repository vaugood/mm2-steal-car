-- Modtown Madness 2 autotest: ped-life branch scenarios.
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   ped_run_probe
--       What a stock (ambient) pedestrian does when the mod starts its RUN or
--       BACKUP sequence (modtown hook StartSequence): sitting in the car on
--       the open road, up to 8 walking peds within 70 m: a third get RUN,
--       two BACKUP, the rest nothing (control). `RUNP` lines every 0.25 s for
--       8 s: sequence, frame, position, metres moved, heading, AI State. At
--       4 s half the runners get RUN_WALK. Measurement only. Shots
--       `rp_start`, `rp_mid`, `rp_end` (from above the first runner).

local F = {}
local T, H

local SEQS = { "STAND", "STAND2", "STAND_WALK", "WALK", "WALK_STAND", "RUN", "RUN_WALK", "BACKUP", "BACKUP_WALK",
  "STAND_ANTIC", "ANTIC", "ANTIC2", "ANTIC_WALK", "WALK_ANTIC", "WALK_LDIVE", "WALK_RDIVE", "ANTIC_LDIVE",
  "ANTIC_RDIVE", "LDIVE", "RDIVE", "LDIVE_GROUNDL", "RDIVE_GROUNDR", "GROUND_STANDL", "GROUND_STANDL2",
  "GROUND_STANDR", "GROUND_STANDR2" }

local function seqName(anim, state)
  for _, n in ipairs(SEQS) do
    if anim:LookupSequence(n) == state then return n end
  end
  return "#" .. tostring(state)
end
F.seqName = seqName

local function flat(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
F.flat = flat

local function vs(p) return string.format("(%.1f, %.1f, %.1f)", p.x, p.y, p.z) end

-------------------------------------------------------------------------------
-- ped_run_probe
-------------------------------------------------------------------------------
local R

local function runProbe()
  return {
    { at = 30, run = function(t)
        H.placeOnOpenRoad(t)
        R = { phase = "wait", t = os.clock() }
        T.log("ped_run_probe: %d peds", AIMAP.NumPedestrians)
      end },
    { from = 120, to = 1e9, each = function(t, f)
        if not R then return end
        local now = os.clock()
        if R.phase == "wait" then
          local car = Player.Car:GetICS():GetPosition()
          local cands = {}
          for i = 0, AIMAP.NumPedestrians - 1 do
            local ped = AIMAP:Pedestrian(i)
            if ped and ped.State == 0 then
              local anim = ped.Instance.AnimationInstance
              local d = flat(ped.Position, car)
              if seqName(anim, anim.State) == "WALK" and d < 70 and math.abs(ped.Position.y - car.y) < 6 then
                cands[#cands + 1] = { i = i, d = d }
              end
            end
          end
          table.sort(cands, function(a, b) return a.d < b.d end)
          if #cands < 4 and now - R.t < 20 then return end
          R.peds = {}
          for n = 1, math.min(8, #cands) do
            local c = cands[n]
            local ped = AIMAP:Pedestrian(c.i)
            local anim = ped.Instance.AnimationInstance
            local what = (n % 3 == 1) and "RUN" or ((n == 2 or n == 5) and "BACKUP" or "none")
            if n == 3 or n == 6 then what = "RUN" end
            local ok = "-"
            if what ~= "none" then ok = tostring(anim:StartSequence(anim:LookupSequence(what))) end
            local e = { i = c.i, what = what, from = ped.Position, last = ped.Position, h0 = ped.Heading, maxStep = 0 }
            R.peds[#R.peds + 1] = e
            T.log("RUNP ped #%d %.0f m off at %s heading %.2f: %s (started %s)", c.i, c.d, vs(ped.Position), ped.Heading, what, ok)
          end
          R.phase, R.t, R.logIn, R.walked = "watch", now, 0, false
          T.log("SHOT rp_start")
          return
        end
        if R.phase ~= "watch" then return end
        local since = now - R.t
        local first = R.peds[1] and AIMAP:Pedestrian(R.peds[1].i)
        if first then
          local p = first.Position
          H.aimFreecam(p + Vector3(6, 22, 6), p)
        end
        if since > 4 and not R.walked then
          R.walked = true
          local k = 0
          for _, e in ipairs(R.peds) do
            if e.what == "RUN" then
              k = k + 1
              if k % 2 == 0 then
                local anim = AIMAP:Pedestrian(e.i).Instance.AnimationInstance
                e.stopped = anim:StartSequence(anim:LookupSequence("RUN_WALK"))
                T.log("RUNP ped #%d RUN_WALK at 4 s: %s", e.i, tostring(e.stopped))
              end
            end
          end
        end
        R.logIn = R.logIn - (now - (R.lastNow or now))
        R.lastNow = now
        if R.logIn <= 0 then
          R.logIn = 0.25
          for _, e in ipairs(R.peds) do
            local ped = AIMAP:Pedestrian(e.i)
            local anim = ped.Instance.AnimationInstance
            local p = ped.Position
            local step = flat(p, e.last)
            e.maxStep = math.max(e.maxStep, step)
            e.last = p
            T.log("RUNP t=%.2f #%d %s: %s f%d pos %s moved %.2f (%.1f from start) heading %.2f state %d", since, e.i, e.what,
                  seqName(anim, anim.State), anim.Frame, vs(p), step, flat(p, e.from), ped.Heading, ped.State)
          end
        end
        if since > 2 and not R.s2 then R.s2 = true; T.log("SHOT rp_mid") end
        if since > 7 and not R.s3 then R.s3 = true; T.log("SHOT rp_end") end
        if since > 8 then
          for _, e in ipairs(R.peds) do
            local ped = AIMAP:Pedestrian(e.i)
            T.log("RESULT runprobe #%d %s%s: %.1f m from the start in 8 s, heading %.2f -> %.2f, biggest 0.25 s step %.2f m",
                  e.i, e.what, e.stopped and " (RUN_WALK at 4 s)" or "", flat(ped.Position, e.from), e.h0, ped.Heading, e.maxStep)
          end
          R.phase = "done"
          T.quit()
        end
      end },
    { at = 1e9, done = true },
  }
end

-------------------------------------------------------------------------------
-- carjack_flee helpers: the peds near a carjacked car, followed for 8 s
-------------------------------------------------------------------------------
local MARKS = { 2, 4, 6, 8 }
local DIVES = { WALK_LDIVE = true, WALK_RDIVE = true, ANTIC_LDIVE = true, ANTIC_RDIVE = true, LDIVE = true,
                RDIVE = true, LDIVE_GROUNDL = true, RDIVE_GROUNDR = true }
local BRACES = { STAND_ANTIC = true, ANTIC = true, WALK_ANTIC = true, ANTIC_WALK = true }

-- every stock ped within `radius` of `center` (and 3 m of its height) now
function F.pedsNear(center, radius)
  local list = {}
  for i = 0, AIMAP.NumPedestrians - 1 do
    local ped = AIMAP:Pedestrian(i)
    if ped then
      local p = ped.Position
      if flat(p, center) < radius and math.abs(p.y - center.y) < 3 then
        list[#list + 1] = { i = i, from = p, last = p, d0 = flat(p, center), seen = {}, at = {} }
      end
    end
  end
  return list
end

-- every frame: what each does (sequences seen), where it is at 2/4/6/8 s
-- (distance from `center`), and whether the game recycled it (a jump)
function F.trackPeds(list, since, center)
  for _, e in ipairs(list) do
    if not e.recycled then
      local ped = AIMAP:Pedestrian(e.i)
      local p = ped.Position
      if flat(p, e.last) > 10 then
        e.recycled = since
      else
        e.last = p
        local anim = ped.Instance.AnimationInstance
        e.seen[seqName(anim, anim.State)] = true
        for _, t in ipairs(MARKS) do
          if since >= t and not e.at[t] then e.at[t] = flat(p, center) end
        end
      end
    end
  end
end

-- { n, ran, dived, braced, recycled, away5 (5 m+ further from the car at
-- 6 s than at the start), mean = { [0] = .., [2] = .., ... } } and a text
function F.pedSummary(list)
  local s = { n = #list, ran = 0, dived = 0, braced = 0, recycled = 0, away5 = 0, mean = {} }
  local sums, counts = { [0] = 0 }, { [0] = 0 }
  for _, t in ipairs(MARKS) do sums[t], counts[t] = 0, 0 end
  for _, e in ipairs(list) do
    if e.recycled then s.recycled = s.recycled + 1 end
    local dived, braced = false, false
    for name in pairs(e.seen) do
      if DIVES[name] then dived = true elseif BRACES[name] then braced = true end
    end
    if e.seen.RUN then s.ran = s.ran + 1 elseif dived then s.dived = s.dived + 1 elseif braced then s.braced = s.braced + 1 end
    sums[0], counts[0] = sums[0] + e.d0, counts[0] + 1
    for _, t in ipairs(MARKS) do
      if e.at[t] then sums[t], counts[t] = sums[t] + e.at[t], counts[t] + 1 end
    end
    if e.at[6] and e.at[6] - e.d0 >= 5 then s.away5 = s.away5 + 1 end
  end
  local parts = {}
  for _, t in ipairs({ 0, 2, 4, 6, 8 }) do
    s.mean[t] = counts[t] > 0 and sums[t] / counts[t] or -1
    parts[#parts + 1] = string.format("%d s %.1f m (%d)", t, s.mean[t], counts[t])
  end
  s.text = string.format("%d peds: %d ran (RUN), %d dived, %d braced only, %d none of those; %d recycled; 5 m+ further from the car by 6 s: %d; mean distance from the car %s",
                         s.n, s.ran, s.dived, s.braced, s.n - s.ran - s.dived - s.braced, s.recycled, s.away5,
                         table.concat(parts, ", "))
  return s
end

function F.register(scenarios, t, helpers)
  T, H = t, helpers
  scenarios.ped_run_probe = runProbe()
end

return F
