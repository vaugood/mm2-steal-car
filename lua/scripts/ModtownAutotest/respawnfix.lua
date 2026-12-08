-- Modtown Madness 2 autotest: respawn and on-foot fixes (play-test round 8).
--
-- Registered from main.lua: require(...).register(scenarios, T, helpers).
--
--   bust_reverse [city=..] [to=up|none|raw_off]
--       on the open road, real DOWN held (the car backs up), and while it's
--       still held the busted respawn (api.forceRespawn("busted")). After
--       the respawn, real UP 1.5 s on foot: the ped must move along its
--       heading. FAILs if it moves backwards (the car was parked in reverse:
--       the game's pedals stayed swapped). Then E (real key) into the car
--       and UP 1.5 s: the car must drive forwards (second RESULT line).
--       Controls: to=up (UP held at the bust), to=none (no key) pass;
--       to=raw_off (config footRawPedals = false, the old reading) FAILs.
--       Shots br_bust, br_walk, br_drive.
--
--   respawn_level [city=..] [to=[off][@<x>,<z>]]
--       the car is put on the street at a spot (London default (-278, 292),
--       where a real bust happened in play, put you on a Tube platform), then
--       api.forceRespawn("busted"). After the respawn the ped's and the car's
--       heights are compared with the topmost surface above them (a chain of
--       short probes from 40 m above). FAILs when either is more than 3 m
--       below that surface. to=off: the old spot rule (no top-surface check;
--       must FAIL in London). Control: city=sf (default spot (-60, 30))
--       passes either way. Shots rl_before, rl_after.
--
--   enter_level [city=london] [to=same|off]
--       the car on the street above the Tube platform at (-279, 285), the
--       ped put on the platform 13 m below, beside the car in plan; real E.
--       Must stay on foot (the car is out of reach vertically). Controls:
--       to=same (the ped beside the car on the street: gets in), to=off
--       (config enterMaxHeight = nil: gets in from the platform, FAILs).
--       Shots el_before, el_after.
--
--   bust_away [city=..] [to=off|near]
--       the car on the street next to sf's police anchor (London: (-278,
--       292)), wanted, sitting still until really busted. After the respawn:
--       the spot must be respawnBustAway from the bust, no cop within
--       respawnCopClear at +1 s, none chasing at +6 s; then a new crime must
--       not get you busted again within 5 s. to=off (respawnBustAway and
--       respawnCopClear 0, the old rule): FAILs in sf (you come back among
--       the cops). to=near: respawnBustAway 0 (respawn next to the bust),
--       the cops there must be sent back (no distance verdict). Shots
--       ba_bust, ba_after, ba_crime.
--
--   drown [to=off|pier]
--       sf: the ped is put on the pier at (-665, -800) facing the bay, real
--       UP held up to 16 s. Must drown (WASTED) once in deep water and come
--       back on land. Controls: to=pier (stand on the pier 16 s: must not
--       drown), to=off (config drown = false: walks out on the sea bed,
--       FAILs). Shots dr_pier, dr_water, dr_after.

local F = {}
local T, H

local function api() return H.onfootApi() end
local function v(x, y, z) return Vector3(x, y, z) end
local function flat(a, b) local dx, dz = a.x - b.x, a.z - b.z; return math.sqrt(dx * dx + dz * dz) end
local function mode() return os.getenv("MODTOWN_TEST_TO") or "" end

-- the topmost surface over p, from `above` m above it down to 2 m below it,
-- in 10 m probes (never one long vertical probe: docs/lua-api-notes.md,
-- "Ped ground snap")
local function topSurface(p, above)
  local y = p.y + (above or 40)
  local bottom = p.y - 2
  while y > bottom do
    local low = math.max(bottom, y - 10)
    local hit = PHYS:Collide(v(p.x, y, p.z), v(p.x, low, p.z))
    if hit then return hit.Point.y end
    y = low
  end
  return nil
end

local function fmt(y) return y and string.format("%.1f", y) or "none" end

-- the player car on the topmost surface at (x, z), facing -Z
local function putCar(x, z)
  local g = topSurface(v(x, 0, z), 40) or 0
  local p = v(x, g + 0.8, z)
  local ics = Player.Car:GetICS()
  ics:SetMatrix(Matrix34(1, 0, 0, 0, 1, 0, 0, 0, 1, p.x, p.y, p.z))
  ics.Velocity = v(0, 0, 0)
  ics.AngVelocity = v(0, 0, 0)
  pcall(function()
    local room = Level:FindRoomId(p, Player.Car.Instance.CurrentRoom)
    if room and room > 0 then Level:MoveToRoom(Player.Car.Instance, room) end
  end)
  return v(x, g, z)
end

local function nearestCop(p)
  local best, chasing = math.huge, 0
  for i = 0, AIMAP.NumPolice - 1 do
    local cop = AIMAP:Police(i)
    if cop and cop.Car then
      local d = cop.Car:GetICS():GetPosition():Dist(p)
      if d < best then best = d end
      if cop.InPursuit then chasing = chasing + 1 end
    end
  end
  return best, chasing
end

function F.register(scenarios, T_, helpers)
  T, H = T_, helpers
  local cfg = H.modCfg

  ---------------------------------------------------------------------------
  local rl = {}
  scenarios.respawn_level = {
    { at = 30, run = function(T)
        local city = tostring(MMSTATE.CityName)
        local DEFAULT = { london = { -278, 292 }, sf = { -60, 30 } }
        local spot = DEFAULT[city] or DEFAULT.sf
        local x, z = mode():match("(%-?[%d.]+),(%-?[%d.]+)$")
        if x then spot = { tonumber(x), tonumber(z) } end
        -- (only the level rule: a busted respawn also keeps away from the
        -- bust, which alone moved the London spot off the Tube)
        cfg.respawnBustAway = 0
        if mode():match("^off") then
          cfg.respawnOpenAbove, cfg.respawnGroundGap = 0, 1e9
          T.log("respawn_level: top-surface check OFF (control)")
        end
        rl.start = putCar(spot[1], spot[2])
        T.log("respawn_level: car put at %s (city %s)", T.vecStr(rl.start), city)
      end },
    { at = 90, run = function(T)
        T.log("SHOT rl_before")
        local p = T.carPos()
        local s = api().respawnSpotFor("busted", p)
        if s then
          T.log("respawn spot for busted from %s: walk %s kerb %s (top surface there %s)",
                T.vecStr(p), T.vecStr(s.walk), T.vecStr(s.kerb), fmt(topSurface(s.walk, 40)))
        else
          T.log("respawn spot: none")
        end
        api().forceRespawn("busted")
      end },
    { at = 500, run = function(T)
        local a = api()
        local p = a.isOnFoot() and a.getPosition() or T.carPos()
        local top = topSurface(p, 40)
        local c = T.carPos()
        local ctop = topSurface(c, 40)
        T.log("after respawn: on foot %s at %s, surface %s; car at %s, surface %s, up %.2f; %s",
              tostring(a.isOnFoot()), T.vecStr(p), fmt(top), T.vecStr(c), fmt(ctop),
              Player.Car:GetICS():GetMatrix():GetRow(1).y, tostring(a.lastRespawn()))
        T.log("SHOT rl_after")
        if not a.isOnFoot() then
          T.log("RESULT FAIL no respawn on foot")
        elseif top and top > p.y + 3 then
          T.log("RESULT FAIL respawned %.1f m below the street surface above it (ped y %.1f, surface y %.1f)", top - p.y, p.y, top)
        else
          T.log("RESULT PASS respawned on the top surface (ped y %.1f, surface y %s)", p.y, fmt(top))
        end
        if ctop == nil or ctop > c.y + 3 or c.y > ctop + 2 then
          T.log("RESULT FAIL car not on the street: car y %.1f, top surface %s", c.y, fmt(ctop))
        else
          T.log("RESULT PASS car on the street (car y %.1f, surface y %.1f)", c.y, ctop)
        end
      end },
    { at = 560, done = true },
  }

  ---------------------------------------------------------------------------
  local br = {}
  scenarios.bust_reverse = {
    { at = 30, run = function(T) H.placeOnOpenRoad(T) end },
    { at = 90, run = function(T)
        if mode() == "raw_off" then cfg.footRawPedals = false; T.log("footRawPedals OFF (control)") end
        br.key = (mode() == "up") and "UP" or (mode() == "none" and nil or "DOWN")
        if br.key then T.log("KEYS down %s", br.key) end
      end },
    { at = 180, run = function(T)
        T.log("bust_reverse: car speed %.1f m/s before the bust (key %s)", T.carSpeed(), tostring(br.key))
        api().forceRespawn("busted")
        T.log("SHOT br_bust")
      end },
    { at = 220, run = function(T) T.log("KEYS release") end },
    { at = 520, run = function(T)
        local a = api()
        br.p0, br.h0 = a.getPosition(), a.getHeading()
        T.log("bust_reverse: on foot %s at %s heading %.2f; no key: throttle %.2f brake %.2f raw throttle %.2f",
              tostring(a.isOnFoot()), T.vecStr(br.p0), br.h0 or -1, Input:GetThrottle(), Input:GetBrakes(),
              Input:GetThrottleVal())
        T.log("KEYS down UP")
      end },
    { at = 560, run = function(T)
        T.log("bust_reverse: UP held: throttle %.2f brake %.2f raw throttle %.2f", Input:GetThrottle(), Input:GetBrakes(),
              Input:GetThrottleVal())
      end },
    { at = 610, run = function(T)
        T.log("KEYS release")
        T.log("SHOT br_walk")
      end },
    { at = 650, run = function(T)
        local a = api()
        local d = a.getPosition() - br.p0
        local along = d.x * math.sin(br.h0) + d.z * math.cos(br.h0)
        T.log("bust_reverse: moved %.2f m along the heading (%.2f, %.2f)", along, d.x, d.z)
        if not a.isOnFoot() then T.log("RESULT FAIL not on foot after the respawn")
        elseif along < -1.0 then T.log("RESULT FAIL UP walked backwards: %.2f m along the heading", along)
        elseif along < 1.0 then T.log("RESULT FAIL UP didn't move the ped (%.2f m)", along)
        else T.log("RESULT PASS UP walked forwards %.2f m", along) end
        T.log("KEYS tap E")
      end },
    { at = 720, run = function(T)
        if api().isOnFoot() then T.log("bust_reverse: E didn't get back in (car check skipped)"); return end
        local m = Player.Car:GetICS():GetMatrix()
        br.c0, br.cf = m:GetRow(3), m:GetRow(2) * -1.0
        T.log("KEYS down UP")
      end },
    { at = 810, run = function(T) if br.c0 then T.log("KEYS release"); T.log("SHOT br_drive") end end },
    { at = 840, run = function(T)
        if not br.c0 then T.log("RESULT car check skipped: not back in the car"); return end
        local d = T.carPos() - br.c0
        local along = d.x * br.cf.x + d.z * br.cf.z
        if along > 1.0 then T.log("RESULT PASS in the car UP drove forwards %.2f m", along)
        else T.log("RESULT FAIL in the car UP moved it %.2f m along its facing", along) end
      end },
    { at = 880, done = true },
  }

  ---------------------------------------------------------------------------
  -- the Tube platform under London's street (where the old respawn put you)
  local PLATFORM = { x = -278.9, z = 284.9 }
  local el = {}
  scenarios.enter_level = {
    { at = 30, run = function(T)
        if mode() == "off" then cfg.enterMaxHeight = nil; T.log("enterMaxHeight OFF (control)") end
        el.street = putCar(PLATFORM.x + 2.6, PLATFORM.z)
        T.log("enter_level: car put on the street at %s", T.vecStr(el.street))
      end },
    { at = 70, run = function(T) T.log("exit: %s", tostring(api().exitCar())) end },
    { at = 100, run = function(T)
        local y = (mode() == "same") and (el.street.y + 0.5) or -12.5
        api().placePed(v(PLATFORM.x, y, PLATFORM.z), math.pi / 2)  -- facing +x, the car
        local p, c = api().getPosition(), T.carPos()
        T.log("enter_level: ped at %s, car at %s (%.1f m apart in plan, %.1f m in height)", T.vecStr(p), T.vecStr(c),
              flat(p, c), c.y - p.y)
        T.log("SHOT el_before")
      end },
    { at = 130, run = function(T) T.log("KEYS tap E") end },
    { at = 200, run = function(T)
        local a = api()
        local ch = a.lastEnterChoice()
        T.log("enter_level: on foot %s; E presses %s; last choice %s", tostring(a.isOnFoot()),
              tostring(a.inputStats().presses), ch and ch.target and tostring(ch.target.kind) or "none")
        T.log("SHOT el_after")
        if mode() == "same" then
          T.log("RESULT %s beside the car on the street E %s", a.isOnFoot() and "FAIL" or "PASS",
                a.isOnFoot() and "didn't get in" or "got in")
        else
          T.log("RESULT %s from the platform below the car, E %s", a.isOnFoot() and "PASS" or "FAIL",
                a.isOnFoot() and "took no car" or "got into the car on the street above")
        end
      end },
    { at = 240, done = true },
  }

  ---------------------------------------------------------------------------
  local BUST_AT = { sf = { -60, 30 }, london = { -278, 292 } }
  local ba = {}
  scenarios.bust_away = {
    { at = 30, run = function(T)
        if mode() == "off" then
          cfg.respawnBustAway, cfg.respawnCopClear = 0, 0
          T.log("bust_away: respawnBustAway / respawnCopClear OFF (control)")
        elseif mode() == "near" then
          cfg.respawnBustAway = 0
          T.log("bust_away: respawnBustAway OFF, respawnCopClear on (the cops near the spot are sent back)")
        end
        local s = BUST_AT[tostring(MMSTATE.CityName)] or BUST_AT.sf
        putCar(s[1], s[2])
      end },
    { at = 90, run = function(T)
        api().raiseWanted("test crime")
        T.log("bust_away: wanted %d, sitting still at %s", api().getWanted(), T.vecStr(T.carPos()))
      end },
    { from = 91, to = 4200, each = function(T, frame)
        local a = api()
        if not ba.bustAt and a.respawnPending() == "busted" then
          ba.bustAt, ba.bustPos = frame, T.carPos()
          local d, ch = nearestCop(ba.bustPos)
          T.log("bust_away: BUSTED at %s after %.1f s; nearest cop %.1f m, %d chasing", T.vecStr(ba.bustPos),
                (frame - 90) / 60, d, ch)
          T.log("SHOT ba_bust")
        end
        if ba.bustAt and not ba.back and a.respawnPending() == nil and a.isOnFoot() then ba.back = frame end
        if ba.back and frame == ba.back + 60 then
          local p = a.getPosition()
          local d, ch = nearestCop(p)
          local st = a.respawnStats()
          ba.d1 = d
          T.log("bust_away: +1 s: %s; %.0f m from the bust; nearest cop %.1f m (%d chasing); cops sent back %d (%d posted within)",
                tostring(a.lastRespawn()), flat(p, ba.bustPos), d, ch, st.reset, st.left)
          T.log("SHOT ba_after")
        end
        if ba.back and frame == ba.back + 360 then
          local p = a.getPosition()
          local d, ch = nearestCop(p)
          local away = flat(p, ba.bustPos)
          local need = cfg.respawnBustAway > 0 and cfg.respawnBustAway or 150
          local clear = cfg.respawnCopClear > 0 and cfg.respawnCopClear or 50
          T.log("bust_away: +6 s: nearest cop %.1f m, %d chasing", d, ch)
          if away < need * 0.9 and mode() ~= "near" then T.log("RESULT FAIL respawned %.0f m from the bust (want %.0f+)", away, need)
          elseif ba.d1 < clear * 0.9 then T.log("RESULT FAIL a cop %.1f m away at +1 s (want %.0f+)", ba.d1, clear)
          elseif ch > 0 then T.log("RESULT FAIL %d cops chasing at +6 s", ch)
          else T.log("RESULT PASS respawned %.0f m from the bust, nearest cop %.1f m at +1 s, %.1f m at +6 s, none chasing", away, ba.d1, d) end
          a.raiseWanted("test crime 2")
          ba.crimeAt = frame
          T.log("bust_away: new crime, wanted %d", a.getWanted())
        end
        if ba.crimeAt and not ba.verdict2 then
          if a.respawnPending() == "busted" then
            ba.verdict2 = true
            local t = (frame - ba.crimeAt) / 60
            T.log("RESULT %s busted again %.1f s after the new crime", t < 5 and "FAIL" or "PASS", t)
            T.log("SHOT ba_crime")
          elseif frame >= ba.crimeAt + 300 then
            ba.verdict2 = true
            T.log("RESULT PASS not busted again within 5 s of the new crime (nearest cop %.1f m)", (nearestCop(a.getPosition())))
            T.log("SHOT ba_crime")
          end
        end
        if ba.verdict2 and not ba.quitAt then ba.quitAt = frame + 30 end
        if ba.quitAt and frame == ba.quitAt then T.quit() end
        if frame == 4200 and not ba.verdict2 then
          T.log("RESULT FAIL %s", ba.bustAt and "no verdict" or "never busted in 68 s")
        end
      end },
    { at = 4260, done = true },
  }

  ---------------------------------------------------------------------------
  local dr = {}
  scenarios.drown = {
    { at = 30, run = function(T)
        if mode() == "off" then cfg.drown = false; T.log("drown OFF (control)") end
        H.placeOnOpenRoad(T)
      end },
    { at = 70, run = function(T) T.log("exit: %s", tostring(api().exitCar())) end },
    { at = 100, run = function(T)
        local g = topSurface(v(-665, 0, -800), 30)
        -- facing the bay: (-0.88, 0.48) in x/z
        api().placePed(v(-665, (g or 0) + 0.2, -800), math.atan(-0.88, 0.48))
        dr.p0 = api().getPosition()
        T.log("drown: ped on the pier at %s (surface %s)", T.vecStr(dr.p0), fmt(g))
        T.log("SHOT dr_pier")
      end },
    { at = 130, run = function(T) if mode() ~= "pier" then T.log("KEYS down UP") end end },
    { from = 131, to = 1100, each = function(T, frame)
        local a = api()
        local ws = a.waterStats()
        if frame % 30 == 0 and not dr.wastedAt then
          T.log("drown: ped %s; room %s water level %s depth %s in water %.1f s", T.vecStr(a.getPosition()),
                tostring(ws.room), tostring(ws.level), tostring(ws.depth), ws.inFor)
        end
        if not dr.waterShot and ws.depth and ws.depth > 0 then dr.waterShot = true; T.log("SHOT dr_water") end
        if not dr.wastedAt and a.respawnPending() == "wasted" then
          dr.wastedAt, dr.wastedPos = frame, a.getPosition()
          T.log("KEYS release")
          T.log("drown: WASTED at %s after %.1f s, depth %s", T.vecStr(dr.wastedPos), (frame - 130) / 60, tostring(ws.depth))
        end
        if dr.wastedAt and frame == dr.wastedAt + 240 then
          local p = a.getPosition()
          T.log("drown: after the respawn: on foot %s at %s; %s", tostring(a.isOnFoot()), T.vecStr(p), tostring(a.lastRespawn()))
          T.log("SHOT dr_after")
          dr.after = p
        end
      end },
    { at = 1101, run = function(T)
        T.log("KEYS release")
        local a = api()
        local p = a.getPosition()
        if mode() == "pier" then
          T.log("RESULT %s stood on the pier 16 s: %s (ped %s)", dr.wastedAt and "FAIL" or "PASS",
                dr.wastedAt and "drowned" or "dry", T.vecStr(p))
        elseif dr.wastedAt then
          local ok = dr.after ~= nil and dr.after.y > -1.0 and a.isOnFoot()
          T.log("RESULT %s drowned in the bay %.1f s after setting off (at %s), back on land at %s",
                ok and "PASS" or "FAIL", (dr.wastedAt - 130) / 60, T.vecStr(dr.wastedPos), T.vecStr(dr.after or p))
        else
          T.log("RESULT FAIL walked %.0f m out from the pier and didn't drown (ped %s)", flat(p, dr.p0), T.vecStr(p))
          T.log("SHOT dr_water_end")
        end
      end },
    { at = 1140, done = true },
  }
end

return F
