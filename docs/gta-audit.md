# What makes GTA special, and what the mod was missing (audit, 2026-12-27)

Sources: research on the series, a code inventory, the hook's Lua bindings, a
36 minute play session, a ranked gap list, and two sceptics (engineering and
player). This is the decision record; the features' own notes are in PLAN.md.

## The loop

Roam > temptation > crime > heat > escape or fail > cash > spend > a bigger
temptation. A feature should touch at least two of heat, cash and lasting
progress, or it feels bolted on.

## Grades at 0.3.20

| Pillar | Grade | Why |
| --- | --- | --- |
| Freedom and chaos | C+ | Strong verbs, but the city empties about 200 m from your parked car |
| The world reacts | C | A shot that hits nobody scares nobody |
| Life goes on without you | F | Nothing happens between other characters |
| Wanted escalation | B- | More stars = more cops, never a different problem |
| Escape as a decision | B- | Good rules, but nothing shows "they lost you" |
| Money that matters | D | $69,500 of mission pay, $23,500 of things to buy |
| Stakes | D- | BUSTED and WASTED cost nothing and have no scene |
| Missions and jobs | B | Good framework, little character |
| Unlocks | F | None |
| Home and garage | F | No home; a bought car is forgotten at level end |
| Identity and place | D | A different random person at each exit |
| HUD and ceremony | D+ | No standing cash, health or cop positions |
| Damage and explosions | D+ | Nothing burns |

## Building now (one branch each)

1. `gta-city` the city follows you on foot.
2. `gta-hud` drawn HUD, BUSTED/WASTED scene and bill, a fairer bust on foot.
3. `gta-boom` cars burn and explode, a shot clears the street, bail out of a
   moving car.
4. `gta-home` markers, a home per city, the same character, a car that is kept.
5. `gta-money` upgrades you can feel, perks from finished jobs.
6. `gta-street` events that are not about you, the thrown-out officer chases
   you, district names, sparse news about your own deeds.
7. `gta-heat` roadblocks, flashing "lost" stars logic, swapping cars.
Then, on the combined branch: rampages, and character in the missions.

## Left out, and why

- Businesses with passive income: bookkeeping while there is little to buy.
- More guns: no weapon model or aim pose, they would feel the same.
- Pedestrians phoning the police: unseen crime is free by design; hidden
  difficulty.
- Bribe badges, second home, engine tune (cops cap their speed to yours).
- Day turning to night: only possible before a level loads.

## Rules shared by every branch

- Text: a line is at most 30 characters. Chatter never queues: shown only when
  line 1 is free, else dropped. Nothing decorative while wanted, on a timer or
  in a mission.
- Frame time: London at 5 stars runs near 31 fps already. Measure your
  module's cost (ms a frame); target 0.5 ms, limit 1 ms. No garbage per frame.
- Each feature has its own switch in config.lua. Off = exactly as in 0.3.20.
- Harder or easier: every change to difficulty is listed in PLAN.md under
  "Difficulty changes", with its switch.
- Never penalise twice: a failed mission is its own penalty (half bill).
- Values other modules swap (citytune.lua edits cfg per city) are multiplied
  where they are read, never written back to cfg.

## Interfaces between branches

Each module is `scripts/ModtownMadness/<name>.lua`. Another branch's module may
not exist yet: `local ok, m = pcall(require, ...)`, and do without it (fall
back to a plain HUD line).

- `screen.lua` (gta-hud): `screen.title(text, sub, seconds, colour)` big block
  letters; `screen.busy()`; `screen.rect(x, y, w, h, colour)` inside
  `screen.onDraw(fn)`. x, y are 0..1 of the window; colour is a name:
  white, red, green, yellow, blue, orange, black.
- `places.lua` (gta-home): `places.add{ id, kind, pos, colour, radius,
  visible = fn }`, `places.remove(id)`, `places.inside(id)`.
- `boom.lua` (gta-boom): `boom.blast(pos, opts)`, `boom.listen(fn)` with
  `fn{ pos, what = "traffic"|"cop"|"own", byPlayer }`, `boom.burning()`.
- `upgrades.lua` (gta-money): `upgrades.absorb(damage, source)` returns the
  damage left (called where on-foot damage lands), `upgrades.armour()` 0..1
  or nil, `upgrades.carDamageScale()`.
- `perks.lua` (gta-money): `perks.has(id)`, `perks.scale(id)` (1 if locked).
- `home.lua` (gta-home): `home.here()`, `home.pos()`.
- `streetlife.lua` (gta-street): `streetlife.busy()`, `streetlife.stop(why)`.
- `heat.lua` (gta-heat): `heat.lost()` returns nil, or 0..1 = how far the
  escape has got while no cop sees you.
