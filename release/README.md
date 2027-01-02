# Modtown Madness 2

A gameplay mod for Midtown Madness 2: a "watered-down GTA". Get out of your
car anywhere, walk and run around San Francisco or London as a stock
pedestrian, take other cars, and get chased by the police.

Version and build details are in `build-info.txt`.

New in 0.12.0: rob the store.
- **Press F at the counter and point the gun at the clerk for a second** (a shot
  does it at once). They put their hands up, go to the till and fill a bag:
  $500 to $900 in about 10 seconds, while you keep the gun on them. Another
  shot makes them hurry, but brings the alarm on sooner. U takes the bag,
  full or not.
- **The stars come as you leave:** 2 with the bag, 3 if you stay past the alarm
  (20 seconds), 1 if you go without it. Nobody can arrest you in the first
  3 seconds.
- **The money is yours once you've lost the cops.** Busted or wasted before
  that, the bag is gone. The shop is shut to you for 5 minutes afterwards.
- Nobody gets hurt in there. Off with `storeRob = false`.

New in 0.11.0: a store to walk into.
- **One shop in each city has an inside.** Look for the floating blue bag: in
  San Francisco at the shop with the striped awning, in London at the boutique
  with the open doors. On foot at its door, E takes you in; walk into the door
  to leave.
- **At the counter U buys and N shows the next thing:** a snack ($25, some
  health), a first-aid box ($100, all of it), the garages' vest ($400), a
  scratch card ($20, wins up to $500).
- Not with stars, and not during a mission or a job. Nothing of the city is
  changed. Off with `store = false`.

New in 0.10.0: doors on twelve more cars.
- **About half the cars on the road now have doors that open:** the taxi, the
  plain sedan, compact and both SUVs, the police car, the Mustang GT, both New
  Beetles, both Minis and the Cadillac, besides the Mustang Fastback.
- **So getting in and out of those takes a little longer** without stars, as it
  did with the Fastback: about a second at the door. Press E again or the
  accelerator to be done at once. With stars nothing changes. Off with
  `doors = false`.
- Fixed: a police car you take no longer drops half a metre as it becomes
  yours.

New in 0.9.0: the first car door that opens.
- **The Mustang Fastback's doors open** when you get in, get out, carjack one or
  jump out of it. Only this car for now: every other car works as before.
- **Getting in and out of it takes a little longer** without stars: 1 second at
  the door, and the steps there. Press E again or the accelerator to be done at
  once. With stars you are in and out at once, as before. Off with
  `doors = false`.
- Fixed: a car you took from traffic no longer jumps a little as it becomes
  yours.

New in 0.8.0: carjacks look like carjacks.
- **You run to the door, drag the driver out through the window and
  climb in.** Police officers too. The doors themselves don't open yet.
- **Without stars this takes about 2 seconds** instead of 0.6. Press E again
  or the accelerator to be in at once. With stars it takes 0.6 seconds, as
  before, and can't be skipped. Off with `jackAnim = false`.
- Fixed: changing the view on foot no longer jumps to your parked car first.

New in 0.7.0: you can see the gun.
- **On foot your arm comes up and points a pistol** at what you aim at, and
  kicks with each shot. It hangs while you run without shooting. You see it in
  first person too.
- **The police officer on foot has one as well.** From 2 stars he points it at
  you when he is close and sees you. He never shoots it.
- Looks only: your shots hit as before, and the police are no harder. Off with
  `aimArm = false`.

New in 0.6.0: crashes dent your car.
- **Dents where you were hit.** Doors cave in, the nose and tail crumple, and
  more crashes make it worse. A repair makes the car whole again. It's looks
  only: the car drives and breaks as before. Off with `dents = false`.
- Only the car you drive dents. Traffic, police cars and a car you get out of
  don't show any, and bumpers and mirrors that can break off don't bend.

New in 0.5.0: it drives, looks and aims more like GTA.
- **Driving.** Space and an arrow swing the tail round. Keep the arrow and the
  gas and it goes on sliding, let go and it comes straight. Stronger brakes,
  steering that builds up, no more spinning out at speed, and no more lying
  on your side after a wall. All easier, but a fast swerve goes a little
  wider. Off with `driveFeel = false`.
- **The mouse turns the camera** in the car. It comes back behind you about
  2 seconds after you let go, sooner at speed. Off with `mouseCam = false`.
- **W A S D** drive and walk, the arrow keys still do too. What those four keys
  did is now on 6, 1, 9 and 7, see Controls. Off with `wasd = false`.
- **On foot you run where the camera looks.** With the gun out you face what you
  aim at and sidestep. Turning is quicker, but the aim forgives less and
  sideways and backwards are slower. Off with `footMouse = false`.
- **Left click shoots**, F still does. Off with `mouseClick = false` (car) and
  `footClick = false` (on foot).

New in 0.4.1: jumping out of a moving car looks right. You fly out of the
door already stretched out, then land, slide and get up. The slide is about
40% shorter, so you end up nearer your car; the health it costs is the same.
The old jump is back with `bailFly = false`. Fixed: a reset while you're in
mid-air no longer leaves your body behind.

New in 0.4.0: more city, more to do, more to spend.
- **The HUD** has your cash, stars and health at the top right. The stars
  flash when no cop sees you, and small marks at the picture's edge show
  where the cops are. Off with `hudBar = false`.
- **BUSTED and WASTED** are proper scenes now, and they cost money: bail and a
  hospital bill, half of it in a mission, never more than you have. Off with
  `bustFee = false` and `wastedFee = false`.
- **Lose the cops** quicker by changing cars where nobody sees you. From 3
  stars San Francisco's police put up roadblocks, always with a gap. They
  make long chases harder: off with `roadBlocks = false`.
- **Home**: a purple house in each city, where you heal, change clothes and
  keep one car between games. You are now the same person every time you get
  out.
- **Things to buy** at a garage, on foot: nitro (hold Left Shift in a car), a
  tougher car body and a vest. Do enough jobs of one kind and you get a perk,
  such as free repairs. P shows the next ones.
- **Cars burn and explode.** Keep shooting a stopped car and it goes up. Wreck
  your own outside a job and you have 6 seconds to get out. E in a moving car
  jumps out, for some health. People run when you shoot. Off with
  `boom = false`.
- **Street life**: a thief with somebody's bag, a hot car with its alarm going,
  a police chase that isn't about you. Help, cash in or drive on. Off with
  `streetLife = false`.
- **Rampages**: two Skittles and two Demolition places in each city, orange on
  the map. Stop in the ring and press U. Once each they pay $500 or $750. Off
  with `rampage = false`.
- **The missions have people in them.** M first tells you who it is and what
  they want; M again takes the job. `contactAsk = false`: M starts it at once.
- **The city stays busy on foot**, however far you walk from your car.
- Fixes from two play-tests: old hints no longer come back when they don't
  apply; the second line stays up under every message; at a garage you get out
  on the pavement, not into the traffic; a car you leave in the road is moved
  onto the pavement once you're away, so the traffic behind it no longer jams;
  your own car isn't there twice after a bust; a mission's stop counts even if
  you roll back a little.

New in 0.3.20: a big one.
- **Five more missions, ten in all.** Press M. "Loose ends" (stop the thief's
  car and take your money back, $5000), "Dead drops" (three cases on foot
  against the clock, $6000), "Make some noise" (wreck three police cars, then
  lose the rest, $8000; don't stop next to them, shoot backwards with Left
  Ctrl), "Stunt driver" (near misses and jumps for a film director, $7000)
  and "The last job" ($20000). With all ten done, M picks one to play again.
- **Shooting on foot.** F draws the gun on foot too; press or hold F to
  shoot. You can walk and run while shooting, but not in the air or diving.
  An officer you hit goes down for a few seconds; after three hits he goes
  back to his car.
- **Cops shoot back** at 4 and 5 stars, in a car and on foot. This makes
  those chases harder. In a car their shots alone never wreck it. Off with
  `copGuns = false`.
- **Police work.** Steal a police car, lose your stars, then switch the siren
  on (G). A suspect is called in: follow the arrow, get close and they run.
  Shoot them or ram them to stop them: $250, and more for each one in a row.
  Switching the siren off or getting stars ends the row. Hitting the suspect
  is allowed; hitting anyone else still isn't. Off with `policeWork = false`.
- **Stunts.** Land a big jump clean for $50-300, or shave past a moving car
  for $10-25, more in a row. San Francisco is the place for jumps; London is
  mostly too flat. Off with `stunts = false`.
- **Hidden packages.** Twenty purple parcels in each city, $200 each and
  $10,000 more for all twenty. P shows how many you have.
- **First-aid kits.** White boxes with a red cross: touch one on foot for 50
  health. It comes back after three minutes. Both off with `pickups = false`.
- On foot with cops after you, your health shows after the stars once you're
  hurt. E pressed together with jump or dive no longer locks you in the car.

New in 0.3.19: shooting from the car, an early version. F draws the gun, F
again (or held) shoots at what the crosshair is on. Hold Left Ctrl to look
back and shoot the police cars behind you. Traffic smokes, then rolls to a
stop after 6 hits; a police car is wrecked after 10. A pedestrian drops at
one hit and gets up again, and those nearby scatter; cars come first for the
crosshair. Shooting at a cop always makes you wanted, the rest only if a cop
sees it. Turn it off with `gun = false` in config.lua, or only the
pedestrians with `gunPeds = false`.

New in 0.3.18: the missions, polished. With all five done, M picks one to
play again for half its pay: press M for the next one, leave it for 3 seconds
to start it. The bank is now one of a few buildings that look the part, and
stops are by a building, not on a bridge; you can stop 20 m short of one
(was 12). Whoever waits for you throws their arms out as you come near. In
missions 3 to 5 no cop can bust you for the first 5 seconds after the stars
come. Clearer messages, and old ones no longer come back up.

New in 0.3.17: three more missions, five in all. "Getaway driver" (pick up a
robber, lose the cops at 3 stars, then the drop-off, $4000), "Black and
white" (steal a parked police car and lose the cops in it at 4 stars, $5000)
and "The big one" (a bank job: 4 stars, then 5, and you only have to reach
the hideout, $10000). Press M for the next one.

New in 0.3.16: missions. Press M to start the next one, M twice to give it
up. Two so far: "Running late" (get a passenger across town before the time
runs out, $1500) and "One careful owner" (find a parked car, take it and
deliver it in one piece, up to $3000). Finished missions are saved; if one
fails, M tries it again. Other jobs wait while you're on a mission. Turn
them off with `missions = false` in config.lua.

New in 0.3.15: no more short freezes every few seconds. The mod let old
data pile up and cleared it all at once, which stopped the game for up to
half a second, worst on foot and the longer you played. It now clears a
little at a time, and does far less work on foot.

New in 0.3.14: a cop can come after you on foot. When you're wanted and out
of your car, and a chasing police car stops near you and sees you, one
officer gets out and runs at you; let him stay close and you're BUSTED. Run,
or get in a car and he goes back to his. This makes standing still on foot
harder, most of all at 5 stars. He's an early version: one at a time, and he
wears a blue jacket and tie, because the game has no police uniform. Turn
him off with `footCop = false` in config.lua.

New in 0.3.13: London stops at 10 cops at 5 stars (San Francisco keeps
12), for a slightly better frame rate there in a car.

New in 0.3.12: more cops at high wanted levels: up to 8 chase you at
4 stars and 12 at 5 stars (was 5 and 6), in a car and on foot, and traffic
pulls over for all of them. San Francisco tops out around 10-11, because
that's all the police it has. 5 stars is clearly harder, and in London it
costs frame rate (about 30 fps instead of 40-45 with every cop near you).
Traffic now uses every usable car of the game, not just stock traffic and
7 player cars: buses, the Routemaster, the Humvee, the Panozes, the
tractor unit and more, all stealable (`install.ps1 -PlayerTrafficCars
player` brings back the old mix).

New in 0.3.11: on foot far from your parked car, cops now come after you
(before, none ever did); standing still in plain view just off the road gets
you busted; cops see you across open paving (the short sight range is only
for real cover); a cop driving into your car no longer counts as you ramming
it; a chasing cop stuck somewhere it can't drive out of is moved back onto
the road out of your sight; cops steer past your parked car instead of
shoving it; the camera no longer ends up inside the cop car on BUSTED; the
pay-off hint only shows when you can pay; in the wrong car during a car
order, line 2 says what car is needed instead of the way to the garage.

New in 0.3.10: a cop running alongside you on open ground now busts you
instead of the timer running out; the San Francisco sculpture pool works as a
hiding place at every star level, and hiding always takes a while (20, 25 or
30 s unseen at 1, 2 or 3 stars) rather than a few seconds; cops closing in
on foot brake instead of bumping you; invisible frozen traffic in San
Francisco no longer knocks you down; a drop-off beside or behind you says so
instead of "Turn round"; getting into a car during an order tells you if
it's the one they want ("US sedan" and "Euro saloon" are now told apart);
the respray hint only shows when you can pay and no cop is close; BUSTED! no
longer waits behind other messages.

New in 0.3.9: hiding on foot away from the roads now reliably loses the
cops, and they wait at the road's edge instead of driving in after you;
when every cop is far away the chase ends; cops closing in on a runner pull
up beside you rather than running you over; 1 star in San Francisco is no
longer harder to lose than 2; a getaway offer nearby keeps the HUD line;
no more "Turn round" when the contact is just ahead; "Get closer to the
car" when E is just out of reach; the stars line keeps a short destination
name; no bust while your car hangs off a pier into the water.

New in 0.3.8: the "Still running" star only comes while a cop sees you or
is close, so hiding no longer raises your stars; a cop no longer trails a
running ped at a distance forever, it closes in (break its line of sight or
run where cars can't go); hiding on foot away from the roads loses the cops
even if none comes looking; near a pick-up or drop-off the job line shows
the true distance; long delivery lines keep the cargo's condition ("75%: ").

New in 0.3.7: with your back to a wall or in a tight corner the on-foot
camera swings to the side and keeps you in view, and it no longer hides
you behind trees; you can get out onto a ledge just above the car (the
waterfront pier); a car wedged against a wall with the wheels spinning
now counts as stopped, so a cop beside you busts you and sitting still no
longer loses the cops; chasing cops close in on a stopped car; no bust in
the first seconds after the game rescues your car from the water; car
orders pick models that actually drive around near you; with stars
showing, the route line keeps the distance to where you're going.

New in 0.3.6: after getting out, the camera rises over the car's roof into
place behind you instead of jumping; taps turn you a little on foot for
finer aim while holding turns as fast as before, and you face the way you
turn when standing; on foot you slide along walls instead of sticking in
them, and the camera stays out of buildings and in front of lamp posts;
you can no longer get out into water (at the waterfront you get out on
the dry side, or stay in); the route text goes back to the bottom of the
screen after "Sleep with the fishes!"; the view no longer flips to first
person on foot after your parked car dipped into water.

New in 0.3.5: getting in and out of a car now cuts to a short camera shot
from the far side of the car, so the car hides the moment you reach the
door. Next to walls it uses a corner of the car or skips the shot; it is
skipped while you're wanted, and E or the accelerator cuts it short.
Turn it off with `enterCamShot = false` in config.lua.

New in 0.3.4: fixes a rare crash (the city's textures got overwritten by
long collision checks during police chases; the bundled hook is updated);
E gets you into the car you face, not your own car behind you; a police
car that starts its own chase at 0 stars gives up after a few seconds and
traffic no longer pulls over for it; the route word follows the way you
face on foot and switches at once when the turn flips sides; line 2 stays
on the order you're driving instead of swapping with a getaway offer;
long car names fit on screen; "Lose the cops first" no longer shows up
after the cops are gone.

New in 0.3.3: fixes a crash when a hard hit knocked a part off a London
cab or Mini in traffic (run `install.cmd` again over 0.3.x to get it);
getting out of a car lying on its side no longer puts you inside a
building; the shop's offer on screen is always the car U buys, and its
respray hint no longer shows once the stars are gone; the garage's line
stays clear of the minimap.

New in 0.3.2: route guidance no longer sends you the wrong way down a
one-way street and drops a turn you drove past; P shows your stats at once;
messages stay clear of the minimap; the pay-off hint shows the current price;
a respray on your own car survives a bust and the shop stops offering cars
you own; chasing cops steer round oncoming cars pulled over past a bend.

New in 0.3.1: player cars drive only in Cruise traffic (races keep the
stock traffic), without the joke paints; car-theft orders can ask for
player cars too; a chasing cop gets past a car that pulled over on a bend
instead of clipping it.

New in 0.3.0: the game's own player cars drive in traffic (about 1 in 5
cars), a car that sinks comes back at the nearest kerb (not the
middle of the map), the WANTED line goes back to the bottom of the screen
after the water, the mod's messages queue instead of hiding each other, a
car you bought is the one you get back after being busted or wasted, vans
and trucks pull over for chasing cops too, cars on bends pull to their own
kerb (not across the road), and
two crashes are fixed (a very long message, a car off the road network).

New in 0.2.0 (since 0.1.0): jobs (car-theft orders, hot orders, taxi
fares, fragile deliveries, getaways), turn-by-turn route guidance to every
job's destination, cash and career stats saved between game sessions (P
shows them), paying the cops off at a garage (B), a shop at each garage
(repairs, cars for sale, resprays: U / N); the mod switches itself
off in races and multiplayer; carjacked drivers walk on as city
pedestrians; traffic, oncoming cars included, makes way for chasing cops,
and cops steer round cars that can't.

## What it does

Everything happens in single-player **Cruise**. In Blitz, Checkpoint,
Circuit and Crash Course the mod switches itself off, so races play as in
the stock game (E does nothing, no wanted stars, no car-theft orders on the
race HUD). It is also off in multiplayer, in every mode, because it can't
share what it does with the other players. (`modesEnabled` in the config
can turn a race mode on: everything then runs as in Cruise, untested, and
the car-theft line covers the race's lap timer.)

- **Get out of your car** (E) when it is stopped or rolling slowly. You are
  a stock pedestrian, the same one every time (`newPedEachExit = true` in
  the config: a random one at each exit).
- **Home**: a purple house over a kerb in each city, a purple triangle on
  the map. Stop there without stars and your health is back. On foot N
  changes your clothes, U who you are. In a car U keeps it: it stands
  outside when you start Cruise, and a bust gives it back. So does a car
  you buy. One car per city.
- **Walk, run, jump and dive** with your driving controls. Cars are solid;
  fast traffic and police knock you down and hurt you. At zero health you
  are WASTED and start again on foot nearby.
- **Third and first person** on foot, with the game's change-view key.
- **Get back into your car**, or into the car you left before (up to 3 stay
  parked where you left them; one left in a lane goes onto the pavement once
  you're 60 m off).
- **Carjack traffic cars**: E next to a stopped or crawling traffic car. You
  drag the driver out, who runs off to the pavement; nearby pedestrians dive
  away.
- **Steal police cars** the same way. The officer steps out. In a police car,
  G switches the light bar and siren on and off, and traffic ahead pulls
  over for you.
- **Wanted stars** (1 to 5, at the top right): crimes a cop sees
  (stealing or jacking a car, hitting pedestrians, crashing into traffic,
  ramming cops; stealing a police car counts even unseen) bring more and
  tougher cops. Lose them by getting out of sight for long enough, on wheels
  or on foot. If they stop you, you are BUSTED.
- Traffic gets out of the way of cops chasing you with their sirens on.
- **Shooting, missions, police work, stunts, hidden packages**: see "New in"
  at the top.
- **Every car of the game drives in traffic** (about 2 in 5 cars are ones
  stock Cruise never shows): all the player cars (New Beetle, Dune and
  RSi, both Minis, the Mustangs, Audi TT, Aston DB7, Cadillac, London Cab,
  Ford F-350, the military 4x4, both Panozes, the double-decker, the
  Freightliner truck without its trailer, and in San Francisco the city
  bus), plus the pickup and minivan the game never used, and London's
  black cabs, in their normal paints (not the reward ones), buses and
  trucks only now and then, in Cruise only (races keep the stock traffic).
  Not the police car or the fire engine. Jack one and you drive the real
  car, in the same paint; car-theft orders can ask for them too. The
  installer makes the files from your copy of the game; to turn it off,
  install with `install.ps1 -NoPlayerTraffic` (`-PlayerTrafficShare 0.25`
  for fewer of them, `-PlayerTrafficCars player` for only the 7 cars of
  0.3.x).
- **Car-theft orders**: one of three garages in each city (one of the two
  nearest to you) wants a certain kind of car, shown on the HUD ("New
  order: a taxi") with the way to the garage underneath, and as a green
  triangle on the game's map when the map is on. Steal one, drive it to
  the garage and stop there: you are paid (less for a damaged car), get
  out, and the next order comes. Not while you are wanted: the garage
  says "Lose the cops first", or, when you could pay them off there,
  "Lose the cops or B: pay off $500". Off with `carJobs = false` in the
  config (that turns every job off).
- **The garage's shop**: stop at any of the three garages and press U.
  In a damaged car it repairs it ($25 per 1 % of damage). On foot and
  not wanted it sells a car (N shows the next, from $2000 for a New
  Beetle to $8000 for an Aston DB7; it waits at the kerb). Wanted, in a
  car no cop has seen for a few seconds, N resprays it for $750 and takes
  one star off. Paid from your saved cash. Off with `shop = false`.
- **Hot orders** (about one order in three, "Hot order: ..."): the cops
  are tipped off as soon as you drive the ordered car (1-2 stars). Lose
  them (or pay them off), then deliver it for half as much again. Off
  with `carJobHot = false`.
- **Taxi fares**: drive a taxi (San Francisco's yellow cab, London's black
  cab) and a fare waits at the kerb ahead (a blue triangle on the map).
  Stop beside them: they walk over and get in. Drive to the drop-off
  (300-1200 m away) and stop there: they get out and walk off, and you
  are paid by the distance along the roads, less for damage and for
  taking too long. Getting out of the taxi or getting wanted cancels the
  fare. Off with `taxiFares = false`.
- **Fragile deliveries**: drive a delivery van or truck (steal one from
  traffic: San Francisco's van and delivery truck, the box truck,
  London's lorry) and cargo waits at a kerb ahead (an orange triangle).
  Stop there while it's loaded, then take it to the drop-off. Every knock
  costs some of the cargo ("Careful! Cargo 70%") and of the pay; hit
  things too hard and it's smashed. Getting out loses it. Off with
  `deliveries = false`.
- **Getaways**: in any car, now and then a contact waits at a kerb ahead
  ("Getaway job", a cyan triangle). Stop there and you get 2-3 wanted
  stars at once and a drop-off 600-1500 m away: you are paid only if you
  get there with no stars (lose them on the way, or at the drop-off),
  within 5 minutes. Busted or wasted ends it. Off with `getaways = false`.
- **Route guidance** for every job: the HUD line under the messages gives
  the next turn on the shortest legal way there, one-way streets
  included, and the distance along it ("Taxi: left in 80 m - downtown
  640 m", "Left now", "Turn round" when the way starts behind you), and
  the next turn is a pink triangle on the map pointing the way to go.
  Once no turn is left it says where the place is ("Drop-off 80 m ahead
  right"). While you are wanted the same line follows the stars. Off with
  `jobRoutes = false` (back to the distance and a direction).
- **Your cash and career are saved** between game sessions, in
  `modtown_save.txt` in the game folder (the one with `midtown2.exe`;
  plain text, with the previous copy kept as `modtown_save.txt.bak`). It
  is written whenever you're paid or spend, when you're busted, wasted or
  lose the cops, and when you leave a Cruise game for the menu. The cash
  shows on the HUD between orders ("Cash $12400 (14 jobs)") and when a
  Cruise game starts; P shows your stats, page by page (cash and jobs, jobs
  of each kind, cars stolen and best escape, busts, times wasted and
  distance on foot). Delete the file to start over; off with `saveProgress =
  false` (the cash then lasts only until you quit the game).
- **Pay the cops off**: wanted, at one of the car-order garages (stopped,
  or on foot), press B and the garage squares it with the police for $500
  a star: all your stars go. The garage shows the price when you arrive.
  Not with a chasing cop within about 40 m, and not without the cash.
  Off with `payoff = false`.

## Controls

Keys are the defaults; the driving controls are whatever you set in the
game's options. W, A, S and D did something else in the stock game; that is now
on 6 (wide angle, was W), 1 (shift up, was A), 9 (next checkpoint, was S) and
7 (dashboard, was D). Switches in `config.lua`: `wasd`, `mouseCam`,
`footMouse`, `mouseClick` (left click in the car), `footClick`, `driveFeel`
(the GTA-style driving; `false` is the stock car).

| Action | On foot | In a car |
| --- | --- | --- |
| Get out / get in (nearest car) | E | E (faster than about 7 mph you jump out, which hurts) |
| Drive | | arrow keys or W A S D |
| Walk | arrow keys or W A S D, in the direction you see | |
| Run / slide | hold Handbrake (Space) | Space and an arrow: the tail swings round; keep the arrow and the gas and it goes on sliding, let go and it comes straight |
| Turn the camera | mouse | mouse (not in the dashboard and first-person views) |
| Jump | Left Shift | |
| Shoot (first press draws the gun) | F or left click | F or left click |
| Look back, aim at cops behind | | hold Left Ctrl |
| Nitro (once you've bought it) | | hold Left Shift |
| Taxi hop (a perk, in a taxi) | | X |
| Rob the store: point the gun at the clerk / take the bag | F / U | |
| Start a rampage, or start it again | | U (stopped in its ring) |
| At home: other clothes / be someone else, or keep the car | N / U | U (keep it) |
| Dive (left; steer right for right) | Left Ctrl | |
| First / third person | Change view (C) | |
| Siren and lights (police car) | | G (the game's horn key does it too) |
| Your stats (saved progress) | P | P |
| The next mission: who wants what, again: start it; during one, twice: give it up; all done: pick one to play again | M | M |
| The store: in, out / buy, next thing | E / U, N | - |
| Pay the cops off (at a garage, wanted) | B | B (stopped) |
| Garage shop: pay (repair / buy the car shown) | U (buy) | U (repair, stopped) |
| Garage shop: next car / respray (wanted) | N (next car) | N (respray, stopped) |

Keys, speeds and nearly everything else can be changed in
`lua\scripts\ModtownMadness\config.lua` (in your game folder, after
installing). Key names are DirectInput codes such as `DIK_E`.

## Requirements

- Midtown Madness 2 (PC), installed and working.
- **mm2hook "NuHook Gold"** (2026-08-29 release) installed in the game
  folder: download `NuHook_Gold_2026_08_29.zip` from
  <https://github.com/Dummiesman/mm2hook/releases> and extract all of it
  into the game folder (it adds `dinput.dll`, `discord_game_sdk.dll`,
  `mm2hook.ar`, `mm2hook.ini` and a `lua` folder). Start the game once to
  check it works. NuHook needs the Microsoft Visual C++ 2015-2022
  Redistributable (x86).
- In `mm2hook.ini`, `EnableLua=1` and `UseModsFolder=1` (the defaults).
- Windows PowerShell (part of Windows 10 and 11) for the installer.

## Install

1. Install NuHook Gold (above) and close the game.
2. Extract this zip anywhere and run `install.cmd`. It asks for the game
   folder (the one with `midtown2.exe`); press Enter to accept the folder it
   suggests. If the game is under `Program Files`, right-click
   `install.cmd` and choose "Run as administrator".

The installer:

- replaces NuHook's `dinput.dll` with the Modtown build of mm2hook (NuHook
  plus our patch: it adds what the mod needs, such as jumping, outfit
  variety and traffic pulling over). NuHook's own file is kept as a backup;
- adds the mod in `lua\scripts\ModtownMadness\`;
- generates tuning files for driving traffic cars in `mods\` (about 230
  small files). They are computed from your own copy of the game, so they
  aren't in this zip. Without them (`install.ps1 -SkipTuning`, or if
  generating fails) everything works except taking over traffic cars;
- generates the traffic copies of the stock player cars and the cities'
  traffic tables with them in, also in `mods\` (about 200 small files, made
  the same way; `install.ps1 -NoPlayerTraffic` leaves traffic stock);
- keeps a list of what it did, and every file it replaced, in
  `modtown-madness.install\` in the game folder.

Running it again over an existing install updates it (uninstall, then
install).

## Uninstall

Run `uninstall.cmd` from this zip, or
`modtown-madness.install\uninstall.ps1` in the game folder. It deletes
exactly the files the installer added and puts NuHook's `dinput.dll` (and
anything else it replaced) back. NuHook itself stays installed. Your saves
and settings in `players\` are never touched, and neither is the mod's
own `modtown_save.txt` (so a reinstall or an update carries on with your
cash): delete it yourself, or uninstall with
`modtown-madness.install\uninstall.ps1 -RemoveSave`.

## Known issues

This is an early release, tested by automated runs more than by people.

- There is no jump animation (the jump uses a "brace" pose); you can't
  stand on or climb cars.
- Getting busted costs bail and getting wasted a hospital bill, but never
  more than you have. (Drowning is free.)
- Cars you leave don't keep their damage.
- Police on foot: cops search where they last saw you and can still drive
  over grass and kerbs after you; standing still where they lost you never
  shakes them, keep moving.
- Stolen police cars stay out of service until you're busted or wasted, so
  stealing many leaves the city short of cops.
- Traffic pulls over only in lanes going your way; a car that can only pull
  over a little can still be clipped.
- Carjacked drivers cross roads on their own judgement, not at lights, and
  cars drive through them.
- Escaping 4-5 stars and London chases haven't been balanced by real
  players yet.
- Tall vehicles (buses, trucks) have a cramped close camera.
- Cruise only. Races were checked with the mod installed (it stays off and
  they finish normally); multiplayer hasn't been tried for real: the mod
  is meant to switch itself off as soon as you are in a network game.
- The mod's traffic tuning files (installed in `mods\`) give traffic cars
  a slightly higher collision bottom in every mode, races included.
- The player cars in traffic can't be switched from `config.lua` (the
  game reads its traffic list as the level loads, before the mod runs);
  reinstall with `-NoPlayerTraffic` to turn them off.
- Route guidance: London's big junctions (up to 8 roads, some 30 m apart)
  may make "Right" and "Sharp right" hard to tell apart; there is no lane
  advice; on foot you get the same driving route (one-way streets
  included).
- Jobs: cargo has no time limit and nothing to see in the back; the taxi
  fare is a real pedestrian, but a getaway's contact and a cargo pick-up
  are just a spot at the kerb.
- One saved career for everyone on the computer (not one per game
  profile). Quitting with Alt-F4, or a crash, loses the walking distance
  and cars stolen since the last save (never the cash: that is saved at
  once).

## Credits and licences

- **mm2hook** by Fireboyd78 and contributors
  (<https://github.com/Fireboyd78/mm2hook>), and **NuHook** ("Project
  NuHook - Gold Edition") by Dummiesman
  (<https://github.com/Dummiesman/mm2hook>). The `dinput.dll` in this
  package is NuHook built from commit
  `dc081c682c3cc157b2f9d62d4905ae2a6839a439` with our changes applied. Our
  changes are in `source\modtown.patch` in this zip (apply with `git apply`
  to that commit and build `MM2Hook.vcxproj`, Release, Win32). Neither
  mm2hook repository states a licence; all rights to mm2hook/NuHook stay
  with their authors.
- mm2hook includes Lua, Dear ImGui, ImPlot, ImGuizmo, imgui-node-editor,
  LuaIntf and LuaFileSystem. Their copyright and licence notices are in
  `THIRD-PARTY-NOTICES.txt`.
- The pistol is from the **Low Poly Guns Pack** by Quaternius, CC0 (public
  domain): <https://opengameart.org/content/low-poly-guns-pack>.
- Midtown Madness 2 is (c) Microsoft Corporation, developed by Angel Studios.
  This package contains no game files: the mod uses the pedestrians, cars,
  animations and sounds of your own copy.
- Modtown Madness 2 mod: the Lua scripts, installer and patch are by the
  Modtown Madness 2 authors.
