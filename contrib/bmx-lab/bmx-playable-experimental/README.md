# BMX beta

Ride a BMX in skate. It is a plugin mod: the bike's physics, the rider's pose, hops and tricks are all Luau on
ReSkate's general plugin APIs.

The bike comes with it. The mod folder holds the plugin and the bike's own native pack (`layout.toc`,
`.reskate-studio-patch`, `BMX-NATIVE.txt` and `Win32`), so there is nothing else to install. It needs a ReSkate build
with the session follow API, body reuse (`world.physics.reuse`), the camera collision preset for its body
(`world.physics.collide`) and the score line in the game's HUD (`hud.score`, `reskate.hud.score_line`): an older one
refuses to load it. The bike is "BMX (Free)" by Ermakov, CC BY 4.0: see
`CREDITS.md`.

An older separate `BMX_Prototype` pack is no longer needed. Remove it from `Mods`, or turn it off: both add the same
bike, and whichever is higher in the mod list supplies it, so an old copy can stand in for this mod's bike. The mod
refuses a bike whose wheels are not authored about their own hubs and says so.

Do not turn this mod on together with the ReSkate FPV Drone mod. The bike is built on the drone's template and uses
its frame texture's names, so with both on, one of them is drawn with the other's texture.

## Playing

Put this folder in `Mods`, start the game and turn the plugin on when it asks. The bike's model loads with the
game's data, so a mod turned on while the game runs needs APPLY TO LOAD in the modding menu, or a restart, before
the bike can spawn; until then the mod says the bike's model is not loaded. The first Mount that gets as far as
placing the bike checks the model's eight parts one a frame. Once that check has passed all eight, a later Mount
reads all eight again in one frame and, if each is exactly what the check passed, places the bike in the same frame;
otherwise it checks every part again one a frame. A level's unloading, or any sign that the model is not as it was
checked, forgets what was checked, so the next Mount checks part by part again (tests only: no trial has changed
level after a Mount). In six launches on 2026-11-18 (t163, t164, t167, t168, t170, t173; this plugin packaged as beta
c10, whose main.lua has EXPERIMENTAL_ADMITTED and SESSION_RENEWABLE true and whose manifest also asks for
world.physics.follow.session) the nine later Mounts each placed the bike in one frame, in 17 to 21 ms. Before this
the whole check took a later Mount eight frames and 136 to 138 ms (nine Mounts: t158, t159, t166, t169, t171, t172),
and the rider had to stay put 0.93 to 0.95 s where the nine one-frame Mounts needed 0.82 to 0.83 s. In t160 and t165
the first Mount stopped before placing the bike and had checked nothing, so the second ran the whole check.

Stand where you want to ride and face the direction the bike should point. On a long, narrow platform, face along
its length and leave ground under both wheels. Hold LB, press A, then let go of the controls while the bike gets
ready. The BMX page in the Insert menu shows what the mod is doing.

The first ride starts on foot. After that, mounting on foot gets the bike ready where you stand without bringing
out the skateboard. From the skateboard, the mod steps off before mounting. The ground can slope, up to the
35-degree mounting limit, but the wheels and rider still need room. If the HUD asks you to move or try again, move
a little, stand still and mount again; the bike does not move the start to find a better spot for you. A later
on-foot mount stops if you move more than half a metre during preparation, so it cannot silently move down a hill.

What the HUD says is one line at the top left of the screen, shown only while the mod needs something from you:
standing still while the bike gets ready, letting go of the controls, pressing A to get up, or what to do before the
next Mount. When a Mount is undone while the bike gets ready, because there is no room, the ground is too steep, or
you moved or got on the skateboard, its line stays until a Mount starts again, even while you skate away. So does
the line after a ride that did not finish. A Mount refused straight away, such as one pressed on the skateboard,
says why for about four seconds. In bike mode a Y press says what it is waiting for in the same line (see Bike mode
below). Nothing is drawn there during a normal ride, or on the skateboard when there is nothing to say. The bike's
tricks show in the game's own score HUD at the bottom left instead (see The score HUD below).

- A pedals, B brakes, the left stick steers.
- In the air, push the left stick all the way across to turn the bike round, for a 180 or to come back round from
  rolling backward. Push it as you pop, or up to about a fifth of a second before. Held longer, through a corner into
  a hop, it does not turn the bike in the air until it comes back to the middle, crosses to the other side, or is
  pushed further over; the bike turns only the carve's own 13 to 19.5 degrees at full lock, 2 to 7.5 m/s in the tests.
  A carve held on part of the stick and thrown on to full lock as you pop, or up to about a fifth of a second before,
  turns the bike as a fresh push does, if the push is 0.4 of the stick or more: from a carve on 0.6 of it or less. A
  carve tightened that way but short of a 180's stick arms the turn as well, and the rider then holds the line the
  bike took off on: a carve on 0.3 or 0.4 of the stick, 0.45 more of it pushed at the pop, turns 0.4 to 2.8 degrees in
  the air at 2 to 7.5 m/s, where the same carve held steady turns 3.3 to 8.3. The rider spots the landing and aims the
  turn to end lined up with the way the bike is going, forward or backward. Full lock through a full hop on the flat
  lands the 180 within a quarter of a degree in the tests, at 1 to 7.5 m/s, and the bike rides away backward; pushed a
  tenth or a fifth of a second before the pop it lands 0.6 to 3.8 degrees past. Let the stick go part way and the turn
  goes on to the nearer line it can still stop on: let go in the first sixth of a second after the wheels leave, the
  bike lands straight, and after that it lands the 180. It takes nearly the whole stick: on the flat 0.9 of it lands
  the 180 as full lock does, and 0.89 or less lands straight. Off a kicker the air is longer and less does: hopped a
  tenth of a second before the lip, 0.8 of it lands the 180 off 27 of 100 kickers in the tests (15 to 35 degrees, 0.3
  and 0.5 m, 2 to 7.5 m/s) and straight off 69. With 0.4 to 0.7 of it the turn has the bike off 88 of the 96 that it
  flies off, and the rider lands it straight, within 5.5 degrees of the way it is going (2.7 with 0.4). Off the other
  8 (20 and 25 degree kickers at 4 to 7.2 m/s) the turn never has the bike and the stick only steers, as it does on
  the shipped bike (9bc70eb1), which has no air turn: 0.7 there lands 9 to 18.7 degrees off its line, leaning up to
  49.4 degrees after the landing, the same as on that bike. 0.3 lands straight off 93, and off 3, 0.5 m kickers at 6
  to 7.5 m/s, the bike falls as the same hop does with no stick. On the other 4, at 2 to 4 m/s, the bike does not fly
  off the lip (below). A light steer into a hop, 0.3 to 0.6 of the stick, lands within 4.4 degrees of straight on the
  flat at 1 to 7.5 m/s. While the turn has the bike in the air the bars stay straight, so it comes down on them
  straight, and down on its back wheel with the front up the bike leans for the way it is turning, not for the bars,
  while it rolls forward and until the front wheel is about to touch. A turn that turns the bike round, a 180 or more,
  and lands on its line with the stick held all through the air keeps the bars straight for up to half a second after
  the landing while the stick stays where it was, so the rider can let go once down without the bike steering off the
  180; brought back inside a quarter of its travel, moved more than a quarter of its travel from there, pushed across
  to the other side or held on past that half second, the stick steers again. Held on at full lock, the bike carves
  87.1 to 100.7 degrees in the 2 s from half a second after the landing at 2 to 7.5 m/s in the tests, where kept
  straight for as long as it was held it rode on straight. Let go in the air and pushed again as the wheels touch, the
  stick steers at once: half to all of it turns the bike 38.3 to 102.1 degrees in the 2 s after the landing, where
  taken for the turn's it turned it at most half a degree. Pushed to the other side two thirds of a second after a
  full-lock 180 lands, it turns the bike 51.7 to 60.6 degrees the other way in the next 1.3 s. Landed short of its
  line, in a hop the turn does not have, or on the line the bike took off on (a light steer's, or a 180 the air was
  too short for), the bars are where the stick puts them: 0.45 to 0.85 of the stick held on through a flat hop lands
  straight and carves on, turning the bike 35.4 to 112 degrees in the 2 s after the landing at 2 to 7.5 m/s. Held on
  like that off a kicker, the carve can lean the bike more than it leans on the shipped bike (see the limits below).
  While it turns the rider keeps the bike's sides level to the ground: a carve's lean carried into the air otherwise
  turns into pitch as the bike comes round. And coming down nose high, past its back wheel, while the turn has it, the
  bike is not braked on that wheel before it touches (see the ledges below). Over 7448 light and part steers into hops
  in the tests (0.3 to 0.75 of the stick; 15 to 35 degree kickers, 15 and 25 cm boxes, 0.3 to 1 m ledges, the flat and
  manual hops; 2 to 7.5 m/s), the stick pushed at the pop or a tenth or a fifth of a second before and let go at the
  landing, half a second after it or not at all, 6 fall where the same hop with no stick does not. All 6 are off a 25
  degree, 0.5 m kicker at 7.5 m/s with 0.6 or 0.75 of the stick pushed a fifth of a second before the pop: carving up
  the face, the stick has been held past the wind-up when the wheels leave, so the turn is not armed, and the bike
  flies on with the carve's yaw and lands 49.6 to 52.4 degrees round, 51.6 to 55.1 off its line. They fall the same
  way on the shipped bike (9bc70eb1), which has no air turn; before the lean followed the turning, 147 of these rides
  fell. A wider set of 16,933 rides with 0.3 to 1 of the stick (those kickers, popped a twentieth to three twentieths
  of a second before the lip; 10 to 35 cm boxes; 0.3 to 1.5 m ledges; the flat and manual hops; 2 to 7.5 m/s), pushed
  from 0.4 s before the pop to a quarter of a second after it or at the landing, and let go 8 steps after the pop, at
  the landing, half a second after it or not at all, has 20 falls where the same hop with no stick rides. All 20 are
  off kickers, in none is the turn armed, and all 20 fall the same way on the shipped bike: 19 carve up a 15 to 25
  degree, 0.5 m kicker at 7 to 7.5 m/s from a fifth or two fifths of a second before the pop and land 49 to 60 degrees
  round, and one takes 0.6 of the stick from two fifths of a second before the pop up a 30 degree, 0.5 m kicker at
  3 m/s and lands 13 degrees round, 23 off its line. None of the boxes, ledges, flat or manual hops falls.
  Pushed up to five steps after the pop (a twelfth of a second) it lands within 3 degrees of the 180; six or seven
  steps late it lands 7 to 14 degrees short, and later than that the rider holds the line. A small hop, the right
  stick flicked from part way back, is too short for a 180 and lands straight. Below a walk, about 1 m/s, the stick
  held across through the pop turns the bike round however long it was held: 0.95 of it or more lands 180 to 195
  degrees round, 0.8 or less none. Only the rider's hop, or riding up off a steep face (a quarter pipe, a bank, a
  steep kicker), turns the bike: off a bump, a kerb or a ledge without a hop, or in a manual rolled off a ledge, the
  stick only steers. A wheel touching down mid-turn for one to three steps, the top of a kerb or a ramp's lip, keeps
  the turn going, and the rider lands it on the way the bike goes after the touch; while the wheel is down the bars
  steer as the stick asks. Let go two steps after the touch, the bike ends 174 to 182 degrees round and within 2
  degrees of the way it is going, at 2 to 7.5 m/s in the tests. Held on through the landing it ends within 2 degrees
  of the way it is going as well, 174 to 181 degrees round on 35 of 36 rides and 157 on one, as a 180 that lands on
  its line keeps the bars straight for half a second while the stick is held, counted from the line the bike took off
  on even when a touch of three steps carried the turn on into a new flight. None of the 72 rides falls. While a trick
  runs, or in a crash, the stick does not turn the bike. Nor does it while the pegs carry the bike in a grind: the
  turn lets go as the pegs take the rail and does not come back in that flight, and a hop off the rail does not
  start a new turn yet.
- Click the right stick to hop. A full hop rises about 0.6 m, a street bunny hop, with about three quarters of a
  second in the air. For a smaller hop, pull the right stick all the way back and flick it forward: the longer it
  was held back, the higher the hop, up to the full hop at a quarter of a second.
- When both wheels rest on the same slope, a hop pushes away from that surface. Hop strength and charge stay the
  same; uncertain contact keeps the usual vertical hop.
- Pull the right stick part of the way back for a manual: the front wheel comes up and the bike rolls on its back
  wheel. A little back holds it low, about 20 degrees, further back holds it higher, up to about 36, just past where
  the rider balances. A little past the end of that, the manual stays at its highest. Let the stick go and the
  front comes down.
- A manual lifts from a little faster than a walk, so with A and the stick held from a stop the bike pedals up to
  that first. A manual coasts: the rider stops pedalling while the front is up, even with A held, and puts the
  front down once the bike slows to a walk. A manual that ends because the bike slowed to a walk does not start
  again until the stick is let go, so with A held the rider pedals on instead of lifting the front again.
- Steer a manual with the left stick. The bike carves on its back wheel, more gently than on two.
- Hold B in a manual and the front comes down: in under a second from a low manual, in about two from the highest.
  It stays down while B is held. Tap B to save a manual going over backwards.
- To hop out of a manual, pull the right stick all the way back and flick it forward, as for any hop. The front
  stays up while the stick is held back. Clicking the right stick hops at once. Either way the rider pushes the
  bars forward as the bike pops, and a full hop lands near level. A smaller flick out of a high manual has less
  time to come level and lands nose up, more so the smaller it is.
- Hold the stick part way back as the bike lands and it lands into a manual.
- Thrown back past about 45 degrees, by a bump or a landing too steep, the bike goes over backwards and it is a
  crash. The stick alone never takes it that far.
- Push the right stick part of the way forward for a nose manual: the back wheel comes up and the bike rolls on its
  front wheel, the rider's weight over the bars. A little forward holds it low, about 23 degrees, further forward
  holds it higher, up to about 30, short of where it would tip over the bars. All the way forward holds it at its
  highest. Let the stick go and the back wheel comes down.
- A nose manual starts, coasts and ends like a manual: it lifts from a little faster than a walk, the rider stops
  pedalling while the back wheel is up, and puts it down once the bike slows to a walk.
- Steer a nose manual with the left stick: the back of the bike swings round the front wheel.
- Hold B in a nose manual and the back wheel comes down in under half a second. It stays down while B is held. Past
  the balance the rider eases off the front brake, so B does not throw the bike over the bars.
- To hop out of a nose manual, click the right stick. Pulling the stick back to charge a flick hop lets the nose
  manual go, but the back wheel takes about a third of a second to come down, so a flick pops with it still up and
  the bike leaves nose down. For a level hop, let the stick go and flick once the back wheel is down. Hold the stick
  part way forward as the bike lands front first and it lands into a nose manual.
- A held manual or nose manual keeps its selected height through a brief loss of input contact while its
  supporting wheel still supports the accepted physics step. Letting go, changing the stick, braking or
  starting a hop or trick ends that carry.
  Offline checks cover this handoff; its controller feel still needs a trial.
- Tipped on past about 50 degrees, by a bump, a kerb or a landing too steep, the bike goes over the bars and it is a
  crash. The stick alone never takes it that far.
- In the air, hold a button and push the right stick all the way over for a trick: LB or RB and down for a barspin
  left or right, LB or RB and left or right for a one hander, LT and RT together and left or right for a tailwhip,
  LT or RT and left or right for a one footer. Let the stick come back to the middle before the next one, and finish
  it before landing. A full hop has room for one trick started within about a third of a second of the hop: a
  barspin or a tailwhip turns all the way round in about a third of a second whatever the stick does, about 0.4 s
  with the catch: the stick has to be back in the middle within about a tenth of a second of the turn ending, or the
  catch is missed and the bike lands with the hands or feet off. Started later in the hop, it lands mid-turn. A one
  hander or one footer can be held over for about 0.3 s and still come back before the wheels touch; held longer,
  the wheels touch with the hand or foot off.
- F8, or hold LB + RB and click R3, goes back to the skateboard.
- Hold LB, then press A to ride again, on foot or on the skateboard. Stand still and let go; on the skateboard the
  rider steps off first.

Mounting and going back to the skateboard can be changed in Binds. Pedal, brake, steering, hop and the manuals cannot.

### Experimental double-peg grinds

Hop onto a stationary rail or ledge so the front and rear pegs on the same side meet its top edge. The mod checks
the visible pegs, the edge beside them, and room for the frame before applying contact forces. A slide carries the
bike's existing speed and slows through peg friction. Hold B for more drag; R3 or the usual charged hop leaves the
rail. The rider helps balance over the pegs; the bike can still slip or tip off. Braking can turn the bike off a
narrow rail: the mod does not steer it back onto the edge.

This first implementation covers double-peg slides and stalls. It needs fresh measurements at both pegs and
releases them when the edge ends or contact becomes unavailable. A flat platform with no nearby edge is ordinary
ground. Deep contact that also reaches the native frame collision is left to that collision response.
While the pegs carry the bike, their response controls rotation and suppresses separate passive air damping.
Ordinary air damping returns when peg support ends.

Peg support is separate from wheel support: it enables a hop off the rail. Once the pegs are lifting clear, that
press cannot give another pop. The trick score still waits for
an actual wheel landing. A measured peg approach ends unfinished air-trick poses, even if the rail is missed.
Touch down on the wheels with neutral controls before starting another air trick. A grind or stall held for a
quarter of a second adds to the bike's score line and banks at the next measured wheel landing (see The score HUD);
in the tests only, not yet in the game.
The contact solver and delayed rail-entry cases have
automated tests; the new grind path still needs in-game qualification.

### Bike mode

Bike mode puts getting on and off the bike on Y alone. Switch on **Switch to bike: Y gets on and off** on the BMX
page in the Insert menu; it stays on for later launches until it is switched off. Then, standing still on foot or on
the skateboard, press Y once and let go of the controls while the bike gets ready. Riding, Y goes back to the
skateboard.

- The first ride of a launch starts on foot, so from the skateboard Y steps the rider off first, and the bike comes
  once they stand still with the controls let go. Later rides start directly on foot, or step off the skateboard
  first if that is where the rider is. If the rider has not stood still there, with the controls let go, by 6 seconds after that Y,
  the Y is dropped and the HUD says "The bike didn't come. Stand still, then press Y again." for 4 seconds. That word,
  and the two below that also ask for Y again, go sooner when another BMX control is pressed, a Mount starts or the
  rider goes down. A rider who goes down before the 6 seconds are up has the Y dropped at once, with no word. Either
  way, after a ride that did not finish, the HUD then says "Press A to get up." until they are up.
- Where the next ride starts, the game does not see Y, so it does not step off or bring out the skateboard as well.
  That lasts while the rider skates there: after the first ride Y does not step off the skateboard, and a Y in the
  air or on a grind does nothing. Y goes back to the game where the game's Y is needed, on the board before the first
  ride and while the rider is down after a bail. When no ride can start, Y does what it does in the
  game. Opening a menu or Insert, or leaving the game, gives Y back to the game at once.
- Don't press Y again until you ride. From the press on, the HUD says what is under way. While the rider steps off
  the board for the bike, whether the game's Y does it before the first ride or the mod's own Y before a later one,
  it says "Stepping off the board for the bike: stand still and don't press Y." A native controller retry that needs
  the game's Y to bring the skateboard out says "Getting your board out for the bike: stand still and don't press Y.", and
  while the rider gets on the bike, "Getting on the bike: let go of the controls and don't press Y." The game can see
  Y in those, and a second one puts the rider back on the board, puts the board away or ends that try: a step-off the
  game made, or a skateboard it brought out, is not the mod's. When a second Y undoes the game's own step-off or
  takes the board it brought out away again, before the bike is asked for, the Y is dropped at once and the HUD says
  "The game took a second Y. Stand still, then press Y again." While the bike gets ready on foot the HUD says
  "Getting the bike ready: stand still." and "Checking for room: stand still."; the game does not see Y then, and a
  second Y does nothing.
- LB + A, F8 and LB + RB + R3 still work, and the HUD's lines say to press Y.
- A PlayStation controller without Steam Input can still pass Y to the game. The HUD then says "The game got the Y,
  as it can on some controllers. Press Y again." The retry keeps the original target, waits for the game's own Y to
  finish, and then the bike comes.
- While Y is kept from the game, other mods cannot press controller buttons for you or take the controller over.
- Bike mode's Y is a bind of its own, `bmx_y`. Leave it on Y: it is Y that the mod keeps from the game, whichever
  button the bind is on.

### The score HUD

While you ride the bike, its tricks show in skate.'s own score HUD at the bottom left, the way the game shows a
board line. It is display only: it never counts toward the game's score, challenges, XP or progression, and the
game's own score readers never see it. What it shows is the mod's own scoring of what the bike did:

- A line starts when the first trick of a hop is caught. Its history keeps the newest five catches (Barspin, Tailwhip,
  One Hander, One Footer), oldest first; the HUD draws the newest three. The published list grows from one to five,
  then alternates between the newest four and five with each new catch: catch six sends four, catch seven sends five.
  Each catch keeps its own row identity and original name. Refreshes and landing keep that catch's count and identities;
  they do not restore a dropped tail. This persistent count change is a workaround for repeated names after the list fills.
  The SDK reconciles the latest published list when it can update; this is not an unlimited queue while hidden.
- The big number is the current hop's base points, scaled to a tenth and rounded down. It stays after landing
  until the next catch. Pending tricks can change this number and the names, but add nothing to LINE or its ring.
- LINE is the sum of each banked hop's scaled base points, without multipliers. The ring is one effective multiplier
  for the whole line: its banked total divided by its base points as the mod scored them, before each is rounded down
  for LINE, and rounded to the nearest 0.1 (x1 before the first bank). For a line of hops whose tricks each score a
  multiple of ten that is the banked total divided by LINE. A trick repeated in one hop scores less each time (a
  second One Footer 75, a second Tailwhip 262), so such a hop's base need not be a multiple of ten, and its line can
  read lower than its bank over LINE: a hop of two One Footers (175, banked as 262) and then a Tailwhip and a One
  Footer (450, banked as 1080) show LINE 62 x2.1, where 134.2 over 62 would be x2.2 (tests only). Thus LINE times the
  ring represents the bike's scaled bank, subject to that rounding. A Barspin banks 300 mod
  points and shows LINE 20 x1.5; a Barspin and Tailwhip banks 1320 and shows LINE 55 x2.4. Chaining those hops shows
  LINE 75 x2.2: the exact scaled bank is 162, and rounding the ring makes the displayed product 165.
  Only the display is scaled; the mod's own scoring and totals are unchanged.
- A hop can bank from a standstill once both wheels settle quietly on measured ground. Near rest there is no
  useful direction of travel to compare with the bike; a spinning or unsettled landing still does not bank.
- Hops chain into one line while the ring's timer runs. It fills at each banked hop and empties in about 10 s, as
  the game's does, and it waits while a hop with a trick caught is in the air. When it runs out, the line shows
  "LINE: N" with its banked base sum for 2 seconds and goes; the ring is hidden in that closed look.
- A hop the mod does not bank, because it does not count the landing or the rider crashes with a trick in the air,
  is lost: the line ends on the base sum it had banked, shown as "LINE: N" for 2 seconds, or goes at once if it had banked
  nothing. Going back to the skateboard ends the line the same way.
- Manuals, nose manuals, double-peg grinds and double-peg stalls join the same line. Each shows as a row once held
  long enough: a manual 0.5 s on the back wheel alone, a nose manual 0.4 s on the front alone, a grind or stall a
  quarter of a second on the pegs with no wheel down. The lift with both wheels still down does not count, nor does
  a held trick shorter than that, and a wheel tapping down or a peg bouncing for up to a tenth of a second does not
  end one. A grind is a stall when its mean speed along the rail is under 0.3 m/s when it shows.
- A held trick's mod points grow while it is held: a manual 30 a second and 10 a metre, up to 600; a nose manual 40
  and 12, up to 750; a grind 50, then 40 a second and 20 a metre, up to 1000; a stall 50, then 60 a second of stall,
  up to 140. Time counts up to 8 s. They show at a tenth in the big number, added to the hop's, and the row's name
  never changes while they grow. A manual of 2 s at 4 m/s is 140 (14 on screen); a grind of 1 s at 4 m/s is 170.
- The big number is one go at a time: the hop in the air and the held points still to bank, and once those bank it
  keeps showing what they banked until the next go starts. A catch starts a new one unless held points are still to
  bank (a manual popped into the hop stays in it), and a held row starts a new one unless a hop is in the air or held
  points from before are still to bank (a grind after a catch stays with it). So a manual after a hop that banked
  with its own manual starts again from the new manual's points. When one HUD tick holds a held row and a hop's
  landing, with nothing held left to bank, the row is taken as part of that hop's go, unless it is a manual or nose
  manual and the hop was already seen in the air: those need a wheel down, so it came after the landing and starts
  its own go. A known limit (tests only): a tick that also holds the hop's catch cannot say whether a manual came
  before the hop or after its landing, and keeps it in the hop's go; nor can it tell a grind after the landing from
  one during the hop.
- Held tricks bank as a chunk. A manual put down on both wheels banks once the wheels have held 12 frames with
  nothing held. A manual popped into the air, and any grind or stall, bank at the next wheel landing the mod counts,
  as a hop does, and are lost at one it does not count. The chunk's multiplier is x1.5 for one kind, x2 for two, x2.5
  for three and x3 for all four; repeats of a kind add their points but no step. A hop's air tricks and a held chunk
  bank side by side and do not multiply each other. A manual and a grind of those lengths bank 620 together.
- A held bank adds to LINE and the ring as a hop's does and refills the timer. Its base points need not be a multiple
  of ten, so the ring is not its bank over what it adds to LINE: a grind of 95 banked as 142 adds 9 to LINE and the
  ring reads x1.5, one kind's multiplier (tests only). In trial t40 that grind read x1.6, 142 over 9, before the ring
  used the points before rounding. The timer waits while a held trick is
  still growing, and while a held chunk waits to bank with no shown held trick under way. A held trick that stops growing
  (at its cap, or a stall past its 1.5 s) stops holding the timer half a second later, so a very long stall can let
  the line run out with its points still to bank; they then bank into a new line. A held chunk the mod loses, at a landing it does not
  count, in a crash or at a Return, ends the line as a lost hop does. A held chunk that banks as the rider crashes is
  in the line the crash closes.
- What is not in it yet: a manual that a landing goes straight into (back wheel first) cannot bank that landing, so
  the hop's air tricks are lost as before, and the manual opens a new line once it shows. On rides whose commands go
  every other step a landing after any flight may not bank (read from the code, not seen). The points, times and
  caps are the mod's own guesses.
- What the game has shown of held tricks, in pad trials on one PC on 2026-11-15 with trial copies of the mod (they
  log what the score line sends and the held ledger's banks): in t38 a Manual row grew from 5 to 12 on screen and
  banked 143 as 214, LINE 14 x1.5. In t39, up a climbing street, a Nose Manual grew from 3 to 13 and banked 141 as
  211, LINE 14 x1.5; a Manual then joined the line and was still to bank at the landing of a hop popped out of it
  when a traffic car reached the bike (the log's rays had a vehicle at 0.0 m), the rider was knocked down, the
  Manual's 42 points were lost and the line closed on LINE: 14. In t40 a Manual banked 103 as 154,
  LINE 10; a Barspin hop then took LINE to 30, and a Manual after that landing started a new big number, 3 to 9, and
  banked 90 as 135, LINE 39 x1.5. On the trial's test ledge a grind of about 0.23 s at 4.65 m/s made no row, and in a
  second ride at 2.8 m/s a Double Peg Grind row showed 0.4 s after the pegs were on and banked 95 as 142 at the
  wheel landing, LINE 9 (the ring then read x1.6: above). In t46 a Manual and a Nose Manual joined a line of five
  air catches, which closed at the Return on LINE: 107. Not tried in the game: stalls; a chunk of more than one
  kind; the caps; a held chunk banking as the rider crashes; the ring reading x1.5 for a held chunk on its own, now
  that it uses the points before rounding; and the same-tick orders the tests cover.
- What the game has shown of air tricks since, in pad trials on 2026-11-15 with trial copies of the mod, the pad's
  script asking for all eight (both Barspins, both One Handers, both Tailwhips, both One Footers). In t51, on a street
  on the runtime built from f2cb89db (that copy logged no TRIAL_LINE), the HUD showed Barspin, One Hander and Tailwhip
  rows with LINE: 85 (chop-alltricks2-18-034s.png), then One Hander, Tailwhip and Tailwhip with LINE: 120
  (19-036s.png), and no One Footer row before a car knocked the rider down (20-038s.png). In t52, on the runtime whose
  DLL sha256 is b6111083, all eight were caught (TRIAL_LINE from 10:13:49.903 to 10:14:05.054). The fourth, One Hander
  Right, hopped with the bike pitched about 7 degrees nose up and at 0.3 to 1.9 m/s in the pose lines around it,
  showed its row at 10:13:55.954 and the line closed 33 ms later on LINE: 50 without banking it; the other four made a
  new line that closed on LINE: 90. In t57, hopped from a standstill on level pavement two seconds apart, all eight
  banked and the line closed on LINE: 150 at 12:03:07.725. Its log has TRIAL_LINE lines only from the sixth catch on
  (it keeps at most 50 lines a second); chop-poptricks-08-023s.png shows the first Barspin's row and LINE: 20.
- On the skateboard or on foot the score HUD is the game's. The bike's line also gives way while the game's own line
  is up, and it is not shown in multiplayer sessions, throwdowns, challenges and activities, the replay editor or a
  menu. Trick names show only once the game has shown a trick row of its own in the level, such as after a first board
  trick; until then the line shows its points, ring and LINE without them.

The count workaround requires the updated score-line SDK field `trick_ids` and a rebuilt `ReSkate.dll`; a DLL
with only the original score-line API cannot distinguish identical catches. An in-game seven-Barspin trial of this
workaround banked all seven. Captures at catch five and twice each at catches six and seven kept all three drawn
Barspin names visible, with LINE 100, 120 and 140 at x1.5. The SDK trace recorded published counts of 1, 2, 3, 4, 5,
4 and 5, each adding exactly one fresh row. These captures do not prove every row animation; an unavailable HUD
frame and recovery still need a live trial. If the HUD misses an entire catch interval, it can also miss that count
change; retained catch identities do not guarantee every offscreen row animation or a rendered label.

## Smooth riding

Set Settings, Graphics, Target frame rate to **60 FPS** and VSync to **Off**. On a high refresh screen VSync On
makes the game's 60 steps a second land on uneven refreshes, which reads as judder in everything, the bike
included. Measured on a 170 Hz screen, frames arrive 16.7 ms apart with VSync Off, and at a mix of 12, 18 and 24 ms
with it On. Every 2nd refresh with Uncapped is also steady, at 85 frames a second. The change applies at once. Played
offline the game does not keep it, so set it again each launch.

## What the mod's ticks cost

The SDK gives each plugin a time budget a tick and stops a plugin that stays over it. The budget is the player's
setting where the SDK has one (the launcher: Settings, GAME, Plugin time budget; the log's "Plugins: looking in Mods"
line then names it); an SDK without that setting keeps its own fixed budget. The mod cannot read the budget, so it
names none. To show what its ticks cost on any PC, the log gets one line when a ride ends ("Tick cost, ride N ended")
and one when a Mount ends ("Mount N rode" or "Mount N stopped"). The ride's line gives its ticks, the mean and longest
ms of the mod's own tick, the worst mean over a 1 s window and each section of the tick (entry, parked, y, score,
help, rest). The Mount's line gives the ms and ticks of each stage from its first lifecycle line, the time from the
survey's read of the rider to Spawn's last check of it (the rider must stay within 0.25 m and 5 degrees of that read),
and the same numbers for the Mount's ticks and for the returning and other ticks since the last Mount line. While
riding nothing else is written, unless a 1 s window's mean is over 4.5 ms and the worst of that ride, at most once
every 10 s: a plugin the SDK stops for its time runs no unload, so that ride would end with no line. On the
developer's PC the trial profiler measured a riding tick of about 3.5 ms. On that PC on one evening (2026-11-18,
twelve rides: trials t158 to t160 on the plugin as it was before the checked set outlived the game's start, and
t163 to t165 on this one, both packaged as said under Playing) the lines said: riding, a mean of 3.278 to 3.815 ms
a tick, the longest tick 5.810 to 6.996 ms and the worst 1 s 3.549 to 4.098 ms, nearly all of it the entry section;
no early riding line was written. A launch's first Mount, on foot, in the four launches where it rode: preparing
100 to 118 ms, survey 99 to 100 ms, wait 34 to 35 ms, startup 450 to 451 ms, Core armed 615 to 616 ms, capturing 32
to 34 ms, spawning 152 to 153 ms (nine frames, the whole check); 1486 to 1503 ms in all, and 1349 to 1350 ms from
the survey's read of the rider to Spawn's last check of it. In the other two launches the trial moved the rider on
purpose and the first Mount stopped before spawning, 1351 to 1352 ms from its first line. A later Mount, from the
board: step-off 4468 to 4504 ms, preparing 13 to 15 ms, survey 100 ms, wait 35 to 38 ms, startup 31 to 33 ms, Core
armed 614 to 633 ms, capturing 31 to 36 ms. Its spawning took 136 to 138 ms (eight frames, the whole check; t158,
t159), 153 ms (nine frames, the whole check, where the first Mount had stopped and this was the launch's first to
spawn; t160, t165) or 17 to 20 ms (one frame, the checked set held; t163, t164), and the time from the survey's
read to Spawn's last check was 933 to 950 ms with the whole check and 817 to 833 ms with the one frame. Idle ticks
cost 0.23 to 0.33 ms. Eight more launches that evening mixed the two (t166 to t173: before, this one, this one,
before, this one, before, before, this one; ten rides each) and showed no difference in a riding tick larger than
the spread from ride to ride: the rides' means averaged 3.56 ms before and 3.54 ms on this one, their longest ticks
were 5.43 to 7.01 ms and 5.74 to 7.21 ms, and their worst 1 s 3.54 to 3.99 ms and 3.60 to 3.88 ms. Their Mount
stages ran a little wider than those above: a first Mount took 1503 to 1538 ms in all and 1348 to 1383 ms from the
survey's read to Spawn's last check, a later Mount's step-off up to 4537 ms, and idle ticks up to 0.34 ms.

## What to expect

- The rider's pose uses the same current measured bike position and rotation as the bike visual, with current
  steering and crank articulation. This aligns the CPU pose targets with the requested bike transforms. Rendered
  foot-to-pedal fit, stronger turns and hard or steep-slope landings still need visual qualification.
- The rider's torso, shoulders, neck and head are held on the hips. Before, the pose set only the hips, arms and legs,
  and the game's own on-foot animation kept moving the spine, shoulders and head under the shoulders the arms are
  pinned to, so the arms and body stretched. Measured joint by joint in trials t48 and t49, the link from the shoulder
  to the upper arm (16.8 cm at rest) read 0.79 to 1.19 of its rest length with the bike standing, swung by up to a
  third of it within a second (t48), and read 1.39 to 1.61 for about half a second at each of three hops from a
  standstill (t49), while the chest turned up to 21 degrees against the hips at up to 2.7 degrees a tick. Now the
  spine, shoulders, neck and head are one fixed shape on the hips every tick. In trial t50, over 345 logged rows at
  full weight, one every sixth tick, from tick 18 to tick 2082 of the ride, about 2,070 ticks (standing, three hops,
  rolling, a brake, a full-lock turn and a brake), the link read 0.998 to 1.002, the chest kept one angle to the hips,
  the hands stayed within 0.1 cm of the grips (0.7 at full lock, as before) and the feet within 0.1 cm of the pedals.
  The per-tick 5 s summaries agree, for example "TRIAL_BODY sum2 n=602 ... cl_l=0.998/0.998/0.999
  cl_r=1.001/1.001/1.002" over its 300 ticks. In t50's screenshots, single frames about two seconds apart (file times
  09:32:53.1, 55.2, 57.1, 59.0 and so on) taken from behind the rider (chop-body-20-038s.png is a three-quarter view
  from behind), the torso leans forward with the head up and level and the hands on the grips. Since then (2026-11-15,
  pad trials with trial copies of the mod): in t51, a prototype with the same numbers on the runtime built from
  f2cb89db, and in t52 and t57, this pose on the runtime whose DLL sha256 is b6111083, through all eight air tricks in
  t52 and t57 and the five that showed on the HUD in t51, the link read 0.995 to 1.004 in t51's and t52's per-tick
  summaries after the blend-in, and 0.997 to 1.002 in t57's logged rows (its summaries over the tricks were not kept),
  and the chest kept one angle to the hips in each ride (7.28, 9.41 and 8.2 degrees from its first reads).
- What that does not do, or has not been tried: the torso is rigid, so it does not give at a landing or move with
  pedalling. In a manual the head tips up with the hips, about 27 degrees, and in a nose manual down, about 34. To
  keep the head level while seated the neck bends back about 50 degrees against the chest, more than the 37 the game's
  own animation was seen to use; in t50's screenshots it did not look strained, but those are single frames, about two
  seconds apart. The rider's joint lengths were measured on one body in one outfit; other bodies have not been tried.
  In the quarter second the pose blends in when mounting, the link still strays (0.98 to 1.02). Whether this is all of
  the jerkiness reported in the rider has not been confirmed.
- In trials t51 and t52 the hips jumped about 2 cm up for a single tick as each Tailwhip was caught, and in t52 3 cm
  as One Footer Left started, then came straight back (TRIAL_BODY event lines, for example t52's "hipjump=3.0" at
  10:14:02.555 and the return at .571): the floor that keeps a held foot's knee from folding too far was measured at
  the foot on its way off the pedal. It is now measured at the pedal. With the bike drawn level and not lifted, the
  floor never binds there seated, so a foot letting go does not move the hips. With the bike drawn pitched it still
  binds at the pedals, and the hips move with the release, with no one-tick reversal in any case of a review sweep of
  the pose code (each foot's release and a tailwhip's ramped in 60 steps at 24 crank phases, with no rider pose, a
  manual, a nose manual and seated back, the bike lifted 0.05 or not). There the floor raised the hips not at all at
  no pitch; with the bike not lifted and no rider pose it raised them by up to 1.58 cm at a drawn pitch of 0.10 rad,
  4.41 at 0.15, 7.27 at 0.20 and 10.16 at 0.30, and lifted 0.05 by up to 2.87, 5.70, 8.57 and 10.26; with the rider in
  a manual or a nose manual it did not raise them. The hips moved at most 0.18 cm in one step at those pitches, except
  with the rider seated back at 0.30, where one step was 1.82 cm (1.78 lifted). Seen in the game in t57 (a trial copy
  with this change, from a standstill on level pavement, all eight air tricks two seconds apart): at full blend weight
  the hips read 95.8 cm up on all 163 logged rows, moved at most 0.01 cm between ticks, and no event line was logged;
  the only hip-jump event lines were in the mount's blend-in. That session's log has 15 warning lines that record 20
  seconds over the plugin's 50 lines a second (8 plain lines and 7 "Repeated N more times" lines adding 12) and the
  largest gap between logged rows was 60 ticks, so this rests on the rows that were kept and on event lines being
  absent. Not tried in the game: a pitched bike's hips moving with a release. t51's log also has hip-jump event lines
  (written, up to 8 a second, for a tick whose hips moved more than 2 cm in the bike's frame from the tick before) for
  three ticks in a row at 09:39:31.94 to .98, moves of 3.8, 3.8 and 2.4 cm with the hips 99.5, 103.1 and 105.3 cm up;
  for three at 09:39:38.84 to .88, 3.8, 3.8 and 3.9 cm, 99.5 to 106.7 cm up; and for five at 09:39:39.04 to .11, 4.8,
  3.2, 2.6, 4.2 and 3.2 cm, the hips going from 105.8 to 98.7 cm up. The hips' x moved too: -28.0 to -25.7 and -27.9
  to -25.0 cm over the first two, and back and forth between -31.6 and -26.8 over the last. The logged rows before the
  first two read 95.8 cm, and the summaries over those ticks report no event line dropped by the 8-a-second cap. What
  those were has not been worked out. t57 has none. Nor has t52: its full-weight rows read 95.8 cm up throughout and
  moved at most 1.59 cm from the tick before, and its only full-weight hip-jump event lines are the one-tick moves
  above; but its log also has 23 warning lines that record 33 seconds over the 50-line cap and the largest gap between
  its logged rows was 120 ticks, so for t52 too this rests on the rows that were kept and on event lines being absent.
- The visual ground-clearance correction eases in between 15 and 20 mm of measured tyre compression, so a tiny
  contact-depth change cannot switch on a 5 mm lift. Ordinary spring compression and deeper kerb clearance keep
  their previous targets. This changes the requested bike and rider pose without changing the physical forces.
- Rolled slowly off a kerb, the front hub swings back over the edge as the nose goes down, and its ray found the
  kerb's top again for the last ticks of the fall: in trial t82 the drawn bike was lifted, pitched and set down
  within three ticks (TRIAL_KERB n=587 to 589), and t79 and t81 logged the rider's hips stepping 4.5 to 4.8 cm a tick
  over the same ticks (TRIAL_BODY hipjump). A wheel whose ray comes past a kerb's face from beside it, its hub
  falling and moving against the bike's travel, is now drawn where the body has it for as long as its ray stays on
  that top, at most 0.6 s, then eased up 5 mm a step. A crawl off a kerb, where the hub swings back too slowly to
  count as falling, is caught by remembering the ground each tyre last stood on: a ray that comes back onto it while
  the hub is still beside where it left is held the same way. A front stalled at a kerb's lip, creeping over it and
  rolling back with its tyre touching nothing, is held the same way whichever way its hub drifts: game trials t95
  and t98 saw the drawn bike pop up and down there, and t112 recorded it (TRIAL_FIT, every input of the drawing
  every tick), the bike lifted 8.8 cm and set down within six ticks when the hub's drift along the bike, under
  0.3 mm a step, read as a climb. A teleport, or the ground coming up under both wheels at once, starts no hold. A
  wheel that comes down onto a kerb's top from above, a landing, and rolling up, along or at the foot of a kerb are
  drawn as before. Two expectations of the first form (e7a102e4) were overturned on purpose by the second
  (42054c02): a hop landing beside a kerb's edge is drawn as a landing, not on the body, and a held front is let go
  a tick later, when its ray leaves the top's level rather than when its hub stops coming down. Game trials: t82
  shows the fault before any fix; t84 rode the first form off t82's kerb at 0.4 m/s and published no pitch, lift or
  shift; t87's log, read for the second form, has no TRIAL_KERB line after n=1 and no hip step after the Mount, and
  does not show a kerb crossing. The stall fix is proven by replaying t112 and every other TRIAL_FIT recording
  (t102 to t117, t120, t121) offline: t112 draws nothing at the lip, the others are drawn tick for tick as the game
  drew them. `Test/kerb_replay_tests.lua` replays three recorded windows (t103's crossing, t121's climb, t112's
  stall); the rest rests on constructed tests in `Test/kerb_fit_tests.lua` (t77's logged motion replayed, and rides
  in a closed loop with the ride's physics). In the game the stall fix's runtime crept over the same lip twice (t135,
  t136) and climbed a kerb (t137): each recording replays tick for tick, the crossings draw nothing and the climb is
  drawn as before. Neither creep stalled, so in the game the stall itself is still shown only by t112's replay. Still
  open, from that replay with the earlier ray returns taken out of it: a stalled front whose ray first comes back
  onto the top after the bike has started rolling back is drawn popping as before, because the hold whichever way
  the hub drifts starts only from an earlier hold in the same creep; and a hold that runs its whole 0.6 s is eased
  up and then set down about 4 cm a step. No ride in the game has shown either.
- Getting back on reuses the bike from the last ride, so mounts are not limited. Reloading the mod needs a new one,
  and a game launch can make eight, shared with other mods: past that, restart the game. After changing level,
  restart the game to ride again.
- Pausing, opening Insert or leaving the game ends the ride, and the HUD says "The ride stopped. Going back to the
  skateboard." The rider goes back to the skateboard on their own once the menu is closed and the controls are
  released. Then hold LB and press A, or in bike mode press Y, to ride again.
- A controller that is unplugged or switches off mid-ride ends the ride too. The switch back to the skateboard is a
  button press on that controller, so without one the rider is left on foot, and after a few seconds the HUD says
  "That didn't finish. Hold LB and press A to ride again." (in bike mode, "That didn't finish. Press Y to ride
  again."). Plug the controller back in and do that; back within those seconds, the rider gets the skateboard as
  usual. If a Mount says "Check the controller is connected and let go of the controls" instead, ReSkate is still
  waiting to hand that controller's input back to the game: reconnect it and let go of everything for a moment.
  This needs a ReSkate build that closes an input capture whose controller stream has ended. With an older one
  the bike could not be mounted again after an unplug until the game was restarted. It has constructed tests and
  still needs a trial in the game.
- Top speed is about 7.7 m/s on the flat. The rider stops pedalling there and coasts down to about 7.2 m/s before
  pedalling again, and coasts for two seconds at least unless the bike slows under about 6.7 m/s first, so weaving at
  top speed does not start and stop the cranks every half turn. B, a manual or a climb steeper than about 2% ends that
  wait: with A held the rider pedals again as soon as the bike is under 7.2 m/s. A hill can take the bike much faster
  than that, and a coast slows by itself.
- Whenever the rider stops pedalling, coasting, at top speed or in a manual, the cranks come round to the nearer
  level, feet at 3 and 9 o'clock: back, as a rider backpedals, never more than a quarter turn, or forward with the
  back wheel. Let go after pedalling, from any phase, they are within 5 degrees of level in about 0.4 s from 4 m/s up,
  and in 1.2 s at 1 m/s, where the back wheel brings them forward slowly; a tap, which first finishes its half stroke,
  takes longer. From about 1.15 m/s up, a tap of A from level cranks, or
  while they go to a level, finishes its half stroke forward with the back wheel, about 1.3 s tapped at 1.8 m/s and
  half a second from about 4.5 m/s up, and a tap that carries them past a level goes on to the next one, so quick
  taps turn the cranks on forward and never back: taps 1 to 6 steps long, every 8 to 45 steps, from 2 to 7 m/s
  never turned them back in 6 s of each. Slower, the wheel cannot bring them round in time and the rider backpedals a tap back to
  level. Stopped, the rider backpedals at most a quarter turn to the nearer level; when that is the level ahead,
  which only the wheel can bring them to, they stay where they are, and a push of A from there is a stroke to
  it: from cranks stopped 6 to 47 degrees short, A held to 1.75 or 2.35 m/s and let go finishes forward. Rolling
  backward, the back wheel takes the cranks round backward with it at its own pace, however slowly it rolls. The
  rider backpedals faster than that only to finish a backpedal already started, or once the wheel has stopped to the
  eye, turning the cranks under 2 degrees a second (the bike rolling back under about 2.5 cm/s) for a tenth of a
  second, and then at most a quarter turn, to the level behind. Rolled back on the flat from 0.4 to 2.5 m/s to a
  stop, the cranks turned exactly with the wheel on every step it turned them faster than that. They never turn the
  wheel. Pedalling again starts them from there.
- Into a manual or a nose manual the rider stands up on the pedals over about half a second, and the hips follow
  where the physics puts the weight, about a fifteenth of a second behind it: a manual's throw is drawn two thirds
  of the way in a tenth of a second and all of it in about a third. They move back and sit down the same way after
  it, without a jump.
- At a walk the bars turn up to about 32 degrees, so the bike turns round inside about 3.3 m, where it used to take
  5.3 m. They come back to the old lock by 3 m/s. Ground steering gives small stick movements a gentler response:
  at half deflection after the deadzone, the steering request is about 22% smaller, with full lock retained.
  Air steering and trick gestures keep their existing response. The bars and rider follow the same accepted steering
  angle. The rider's elbows sit slightly farther back, keeping both palms on their grips through a tight turn; in
  the constructed full-lock fit check the near hand turns at most 8 degrees short, within the existing wrist limit.
- B in a corner keeps the corner. The bike stands up a little as the brake comes on and the turn opens for a moment,
  by about a fifth on the flat and up to a third down a steep street, then tightens as the bike slows, rather than
  running wide.
- On two wheels or in a manual, weaving does not make speed. Throwing the bike from lean to lean is paid from its
  speed, so a coast weaving from side to side slows faster than a straight one: a little for small throws of the
  stick, much faster at full lock. Coasting 20 s from 7.5 m/s, a straight line ends at about 4 m/s, a small quick
  weave at about 3.7 and full lock flipped every second at about 2.4. A nose manual keeps its own balance and is not
  charged for its lean, and there a weave slows the bike less than riding straight: over 5 s from 3 to 5 m/s, the
  stick at half flipped every 0.75 or 1 s ends up to 0.06 m/s faster than a straight nose manual (0.08 in the
  kernel's own harness), and full lock up to 0.32 m/s faster; at 2 m/s full lock gains 0.05 and at 6 m/s 0.12.
  Rolling straight, a knock from the side never pushes the bike on. In a corner or a weave a knock can give back
  some of the speed the lean already took. In a corner held at full lock it gets at most about 0.03 m/s over the
  speed at the knock at 2 m/s, and about 0.02 m/s at a walk; at half lock about 0.01 m/s. In a weave it depends most
  on how slowly the stick is flipped. Coasting weaves from 2 to 7 m/s, the stick at half, 0.7 or full lock flipped
  every 0.6 to 2.5 s, knocked either way at 2 to 3 rad/s at six points of the weave, and kept where neither bike
  tipped past 30 degrees: 3 s after the knock the bike was up to about 0.15 m/s faster than the same weave unknocked
  with the stick flipped every second or faster (0.065 at 2 m/s, full lock), up to 0.22 flipped every 1.1 to 1.5 s,
  and up to about 0.5 flipped every 1.7 to 1.9 s at 5.5 to 7 m/s at full lock (0.4 with the stick at 0.7, 0.24 at
  half); slower than 1.5 s at 2 to 3.5 m/s at most 0.27, at 4 to 5 m/s 0.36. For a moment the knocked weave was up
  to 0.57 m/s faster. At speed most of that is the knock moving the weave against the stick, not speed it gives:
  in the 1.5 s after a knock the bike rose at most 0.27 m/s over its speed at the knock beyond what the unknocked
  weave rose (2.5 to 3 m/s, full lock every 1.7 to 1.8 s), and at 5.5 to 7 m/s at most 0.15. These are the kernel
  harness's figures. Pedalling through a weave still stops at top speed.
- Pedalling has a rider's power, not a motor's. Up a ramp steeper than about 15% the bike slows with A held, the
  steeper the slower, while the city's hills still climb at close to full speed.
- Riding into a kerb costs some speed as each tyre strikes it, more for a taller one. Hop clear of its top to keep
  your speed: a hop that falls short still strikes it.
- A stopped bike holds on a street grade, so hold A for a moment to start down a gentle hill. Ramps steeper than about 15% roll back.
- Hands off, the bike stays upright, standing still as well. In some rides the game runs the mod's tick ahead of
  its own physics synchronizer in every frame. On a ReSkate whose command inbox holds one command, such a ride takes
  the mod's commands on every second physics step only, from the mount to the end of the ride. There the bike used
  to roll over hands off in about 14 s and pedal at half strength; now the rider's balance, A, B and the pitch over
  the bars of a head-on crash count for both steps. What the game has shown of such rides (2026-11-14) is three of
  them: two stood hands off for 12.5 and 13 s without leaning, and one ran 26 s to its return to the skateboard.
  Three presses of A from a standstill took such rides to 2.3 m/s in a second, as in other rides, to 1.8 m/s in a
  second up a 7% rise and to 3.4 m/s in 2 s up an 8% rise. A fourth, 2 s up a rise after a drop in speed the log
  does not explain, gave only about 0.7 m/s2. Full lock held 1.5 s from 3 m/s, up that 8% rise, swung the bike
  about 58 degrees and left it at 0.2 m/s. Stopped leaning, one took 6 s to come upright, where a ride with a command on
  every step took 1 s from a smaller lean. B above a standstill, a turn entered faster than 3 m/s and the crash in
  such a ride have been seen only in the tests. Known there and not fixed: weaving at full lock loses speed 1.5 to
  2 times as fast as in other rides with the stick flipped every second or two, and flipped every half second or
  quicker the bike is stopped within 6 s from 5 m/s; a hop popped from a manual lands a few degrees flatter;
  pedalling into a wall goes about 6 cm deeper; and a glancing hit, on a face turned 30 to 65 degrees, can end
  differently, the bike left nose down where it would have gone over the bars or the other way about.
  On a ReSkate whose inbox holds two commands the mod sends such a ride a command on every step, as in the others.
  It asks once a ride (`reskate.world.physics.limits`, which only such a ReSkate has, answering
  `pending_commands = 2`) and then sends each step's command behind the one still queued: one at most, only for the
  very next sample, each receipt read by its own sequence and acknowledged in the order sent. A ReSkate without
  `limits` refuses a second pending command, so there the mod keeps to one. In the tests' model of that inbox the
  ride is then the full-rate ride, step for step. The game has run it in two trials: the next item says what they
  showed and what they did not.
- What the game has shown of that two-command inbox is two pad trials on one PC on 2026-11-14: t21, eight rides on a
  private diagnostic build of such a ReSkate that counts what its inbox does (runtime 93233262), and t22, two rides on
  the clean build (2764ab39). The mod was a trial copy of this plugin, which differed from it in these ways: its
  main.lua has EXPERIMENTAL_ADMITTED and SESSION_RENEWABLE true and ticks two trial helpers, trial_rail and
  trial_down; its manifest also asks for world.physics.follow.session and world.objects; its ride_runtime.lua counts
  the commands that stand for two steps, calls a third helper, trial_box, and has trial log lines; its score_line.lua
  logs the score line (TRIAL_LINE); and it has the three helper files, which placed nothing and pressed nothing during
  a ride. The log lines read here: every 120 physics steps, the steps it had read, the commands it had sent, the steps
  it had held back and the commands it had sent behind a queued one; four times a second, where the bike was, its
  speed and its axes. In four of the ten rides, three in t21 and one in t22, every command after the ride's first went
  behind a queued one: 4,792 commands in the 80 s those lines cover (rides of 26, 23, 16 and 16 s, whose last 0.4 to
  0.8 s, after the last line, has no count), one for every step, none held back, and each receipt the mod read said
  the command was applied on the step after its sample. None of the ten rides ended on a refused or expired command.
  For t21's three the diagnostic build shows why they went that way, no synchronizer call between the physics clock's
  step and the mod's tick in any frame, and it counted from its own side: in every 120 steps after a ride's first 120,
  120 commands accepted behind a pending one and 120 taken, 11 to 21 ms after the clock stepped, none refused, expired
  or rejected. The other six rides sent nothing behind a queued command and had a command for every step too (in t21's
  five the synchronizer's calls came on both sides of the tick, and each command was taken 0.1 to 0.5 ms after the
  clock stepped).
  What the four rides did, read from those lines. Each stood hands off from the mount to the first press, 7 to 13 s,
  without rolling or leaning, one of them pitched nose down by about 6 degrees with its rear wheel up on a planter's
  kerb (below); the t22 one first settled, in its first second, from a lean of about 3 degrees. A from a standstill
  gave 2.5 m/s2 where it had room: 2.46 m/s after 1 s, and 3.76 and 3.82 m/s after 1.5 s, on ground falling 0.7 to
  1.6%. One t21 ride went through its whole script. A second press, of 2 s, took it from 2.37 to 6.52 m/s. Full lock
  held 1.5 s from 6.44 m/s swung it 77 degrees, 83 by half a second after the stick was centred, leaning up to about
  25 degrees; it came out at 6.16 m/s and was upright again 1.5 s after the stick was centred. B held 1.5 s took it
  from 5.15 to 0.70 m/s. The t22 ride dropped 0.2 m in half a second at 3.85 m/s (a kerb or a short ramp: the log
  cannot tell them apart, and no picture of it was kept) and carried on. Full lock held 1.5 s from there swung it 81
  degrees, 86 in all, leaning up to about 17 degrees, up a rise that steepened to 8% and took its speed to 2.78 m/s. A
  for 1.5 s then took it to 4.99 m/s up a rise of 8 to 9%, and B from 4.47 to 0.23 m/s in 1 s on a 10% rise, where it
  stood until the return. The other two t21 rides ran into things, which says nothing about their commands. One was
  mounted astride the white kerb of a round planter: a screenshot saved half a second into its first press of A shows
  the bike from behind with its rear wheel on top of the kerb, the pedals over the bed's plants and a hedge straight
  ahead. Its log has the bike pitched nose down by about 6 degrees while it stood and for the first 0.17 m it moved,
  with its height unchanged, then level and 5 cm lower, as the rear wheel coming down off the kerb would leave it. It
  rode 1.2 m into the planter, reaching 1.9 m/s, stopped dead there and stayed through the rest of the script; what
  stopped it is on no picture. The other stopped dead within a second of going to full lock at 3.7 m/s, 37 degrees
  round on its last moving line: a screenshot saved 1.6 s after its first stopped line shows it at the corner of a
  white planter. From there A for 1.5 s took it to 2.66 m/s, the last of it up a rise of about 4%, and B on that rise
  from 2.41 to 0.05 m/s in three quarters of a second. All four ended on the return to the skateboard.
  Not seen in the game in a ride that sends behind a queued command: a command the ReSkate expired or refused, after
  which the mod ends the ride as it always has (only the tests have run that); a frame long enough for the mod's tick
  to see two physics steps, which happened in none of the ten rides; a ride changing in mid ride from one way of
  sending to the other, as it would if the order of tick and synchronizer changed (each of the ten went one way on
  every line it logged); and a hop, a manual, a grind, a trick, a weave or a crash that ends the ride, since the pad
  pressed only A, B, full lock one way and the return. It is four rides and 80 s, on one PC on one evening. The mod as
  it stands has not been run on a ReSkate without `limits`.
- After a crash (the bike going over, a hit at speed, or the rider being knocked off), press A to get up and
  release the controls for the return to the skateboard. The bike stays at the last measured position until a
  place's ground passes (in most trials on the tick the ride ended), and is then laid
  on its side beside where the ride ended, clear of where the rider is read (when both sides are refused it is laid
  where it stood, which can be where the rider is: t390, below; in t443, below, the rider was read 0.042 m from it;
  from 7e88269d, when where it stood passes within its limits of before with the rider read within 0.25 m of it, the
  two places behind, below, are tried first, and where it stood is laid two ticks later only when neither passes
  (that in tests only): in t493 and t494, below, t443's stop again, the bike was laid half a length back, 0.420 m
  from the rider read),
  along consistent ground, including banks up
  to 35
  degrees. When no place passes where the ride ended (as after a slow stop with the front wheel against a concrete
  block: t438, below), the two sides are tried again on the next tick half a bike's length (0.73 m) back along the
  way the bike was heading, and, if neither passes there, on the tick after that a whole length (1.46 m) back; the
  bike is laid at the first of these that passes (half a length in t439, t440 and t459, a whole length in t441 and
  t447, below; the plain copy's t446 shows it lying where t439's lay, by its screenshots only; on 2026-11-21 half a
  length in t495, t504 and t515, a whole length in t496, and half a length in t493 and t494 after where it stood
  was kept, below). When six tries (each a
  first attempt and, when it finds no place, its two more behind), about 2.6 s, find no place, the bike is removed and
  that ride's end leaves no bike
  (t462 and t471, below; six rides' ends of t399 to t422 and t438, below, before the two more behind were tried);
  before
  that change it stayed
  drawn until a place passed: in t394 for
  69.5 s, and in six trials to the trial's end. Where the rider is is read as the bike is laid, and then for a few
  seconds after (below); if it cannot be
  read as the bike is laid, the rider is taken to be where the ride ended. Each side is moved off the ride's end,
  across, until the bike's nearest part is about 0.42 m beyond
  the rider (0.30 m for a rider about 0.5 m wide, and 0.12 m for how far the game moved the rider aside after an
  upright stop: 0.111 to 0.135 m in the trials, for between 2 and 3.5 s, below; what moved them is not in the log);
  not at all when the rider is more than 0.42 m beyond either end of the bike, more than
  0.42 m beyond its far side, or already that far clear of it. A rider within 0.02 m of the line the ride ended on is
  taken to be on it, as after an upright stop, so the bike then lies where it would with the rider unread, its
  nearest part about 0.42 m from that line and so at least 0.40 m from the rider. The side it has always been laid on
  (the same side of its
  heading after every ride, whichever way the bike leaned) is tried first, unless the other side, with the recline
  mirrored, needs a move smaller by more than 0.05 m, as when the rider is thrown to the first side; when the first
  one's ground is missing, uneven, too steep, more than 0.32 m above where the ride ended, or more than 0.20 m above
  or below it and as far from the ground under where it ended (a ledge, stairs or a raised top beside it), the
  other; and when neither side's ground passes, where it stood, as before (from 7e88269d, with the rider read
  within 0.25 m of it, only after the places behind: above). A ride
  that ends in the air, as a crash can, is not refused for that alone: when a side's ground is more than 0.20 m under
  where the ride ended, one more ray finds the ground under where it ended, and the side passes when its ground is
  within 0.20 m of that; so a ride that ends in the air within 0.20 m of the height of a raised top beside it (a
  bench, a wall's or a ledge's top) can have the bike laid on that top. Ground more than 0.32 m above where the ride
  ended is refused, for a side (with no ray under where it ended) and for where it stood alike: it is taken not to
  be ground the bike rode on, but something standing or passing over that spot, or a raised top beside it. 0.32 m
  is a little more than the riding bike's solids can reach below its root (0.306 m, nose down 17 degrees), so a ride
  can end that far under the ground it was on. A side 0.20 to 0.32 m above casts the ray under where the ride ended
  and passes when its ground is within 0.20 m of the ground that ray finds (a ride that ended under the road, which
  that ray then finds too), unless, from 2e6a6a5c, the reading at that spot has come up (under Known, below); where
  it stood is refused for its height beyond 0.32 m and, from 2e6a6a5c, more than 0.20 m over the lowest reading at
  that spot when that reading has come up (under Known, below; tests only). In the game the ray for a
  side 0.20 to 0.32 m above has been cast twice: in t421 (below) that side was refused on it, and in t484 (2026-11-20,
  the trial copy of 52f04a8e, lines 737 to 742) a side 0.205 m above, 0.200 m from the ground that ray found, passed
  and the bike was laid on it. Where it stood was laid on such ground once in the game, t463 (below), by the plugin
  of 96a2cdde; what is done about that since is under Known, below. The
  0.32 m refusal ran in the game in t401 and t415 (below), on readings of 1.000 m.
  Where it stood is on the first side's footprint, where the rider can be, and the one more
  lay below cannot move it from there: on ground 0.003 to 0.010 m uneven, or 0.20 to 0.32 m above where the ride
  ended, it is taken only when the rider read is more than 0.25 m from that footprint, and is otherwise no place
  (found by review replaying t395's readings). In the game it was refused with the rider read too near in t438,
  t439 and t440 (0.0031 m uneven, the rider read 0.009 m inside the footprint: t438 line 650, t439 line 661, t440
  line 648) and at the first attempts of t463's third and fourth tries (lines 693, 717), and taken with the rider
  read 0.660 m clear at its fifth's (line 731; all below). In trial
  t374 (2026-11-19, the plugin at 5d05c995 with the trial copy's log lines; ReSkate.log line numbers) the rider was
  knocked down (line 634) and a box truck stood in front of them (screenshot chop-fall-05-020s); at the second
  attempt one side's seven rays and the ray under where the ride ended met something 1.000 m over it, the height the
  rays start at, and the bike was laid there, its origin 1.147 m up (lines 656 to 659). In t369, another knock-down
  (line 638), five of one side's rays met 1.000 m (line 650) and that side was refused for its uneven ground; what
  those rays met is not known (a screenshot 7.5 s after that ride's end, 05-019s, shows the rider lying at a bus's
  front, by then about 10.7 m from where the ride ended, line 675). While such a reading lasts the bike stays drawn
  as the ride left it; the plugin of t394 (below) laid it at a later attempt, the 137th, in the game. Now it is laid
  only if a place passes within six tries (from a27ccf6a a try is an attempt with its two more behind, below), and
  otherwise removed: both ran in the game in t399 to t422, and with the two more behind in t462, t463 and t471
  (below).
  Known: where everything the rays meet stays more than 0.32 m over where the ride ended, or more than 0.20 m over
  the ground under it (the bike left under a low top, or where the ride ended left deeper under the ground), no
  place passes, and the bike is removed at the sixth try (tests only). The rays cannot tell a flat top 0.20 to
  0.32 m above where the ride ended that covers that spot and a side's place (or where it stood) from such ground,
  and the bike is laid on it (found by review in constructed worlds; from 2e6a6a5c this holds when the first reading
  at that spot is already of the top: for a top read there only later, see below). In t463 (below) where it stood
  was laid on a
  plane 0.314 m over where the ride ended (its rays 0.207 to 0.423 m over it) at a spot the first attempt had read
  0.574 m under it, and the bike was then drawn lying over (or at) a car's bonnet in the picture; what those rays met
  is not in the log. From 2e6a6a5c the lowest height read at where the ride ended, at that spot itself, is kept for
  that ride's end (from the ray cast there for a side more than 0.20 m off it or for this test, and from the first
  of where it stood's five rays, which is at that spot), and a place more than 0.20 m over it (a side, a side
  behind, or where it
  stood) is refused when that attempt's own reading at that spot is more than 0.20 m over it too, or gives no usable
  reading: the ground read there has come up since, so something is taken to have come to stand there. An attempt
  with such a place casts that one ray when it has not already (once an attempt, inside the nineteen and fifteen
  rays). In a test that replays t463's logged readings the fifth try's place is refused, its ray at that spot 0.887 m
  over the first attempt's, and the bike is removed at the sixth try when the readings last and laid on the ground
  when they go back (tests only). In the game, in the trial copy's 22 launches of 2026-11-21 (t493 to t508 and t511
  to t516, below), no line shows a place refused by it: the copy logs the lowest reading at 21 of its 30 rides'
  ends, and in no attempt whose lines are in the log did a place that passed the other tests stand more than 0.20 m
  over it (in t499, t500 and t516 part of the second try is not in the log: the logger's limit of 50 lines a
  second). A reading that came up was logged once that day, in t501 (below): 1.5 s after the first attempt
  read ground 0.223 m under where the ride ended, the one more lay's ray at that spot read 0.633 m over it, 0.856 m
  higher, and one of where it stood's other rays 1.000 m, so there was no place there to refuse. Known: a first
  reading that is already of something standing there is not told from ground, as before; something that has come to
  stand beside where the ride ended but not over that spot is not seen by this, and a place on it is judged as
  before; a reading that has come up by 0.20 m or less refuses nothing; and once the reading at that spot has come up,
  every place more than 0.20 m over the lowest reading is refused, also one on a top nothing has come over (the top
  behind a ride that ended in the air beyond a ledge more than 0.20 m high), so the bike stays as the ride left it
  while that lasts and is removed if it lasts six tries, where it was laid on that top before (constructed worlds,
  tests only). A drop that reads the same at every attempt (the ledge or kerb the bike came off, a gap under where
  the ride ended) refuses nothing: in a review's constructed worlds whose readings do not change (6880 of them:
  slopes, ledges and kerbs, gaps, raised tops beside, stairs, with five rider places) the bike ended as by 9ec90eef,
  laid in the same place on the same tick or removed alike, with at most one more ray at a tick (tests only).
  Offline, not the game: the rule replayed by a review's script on the readings logged in the 67 launches t439 to
  t491 (2026-11-20) and t493 to t516 (2026-11-21) whose logs have the parked bike's lines (96 rides' ends, 91 lays;
  the logs print a reading at where the ride ended in at least two attempts for 8 of those rides' ends; at 32 more
  attempts none is printed: 28 held back by the logger as repeats and taken as the last one printed, 2 dropped by
  its limit of 50 lines a second, 2 not printed by the older trial copies, t483 and t486) refuses one lay, t463's;
  for one more, t483's, the reading it would need is not in the log. In those logs the reading at where the ride
  ended came up more than 0.20 m in three rides' ends (t463, t478 and t501) and gave no usable reading after one
  that did in t467; in t486 the first reading there that the log prints gave no usable reading (line 664), and the
  replay takes the first attempt's unprinted one as usable from the order the rays are cast. Each was half a
  second or more after the ride's end. Ground the
  rays cannot read
  for about 2.5 s after the ride's end, as while a level streams in, now gets no bike (a level streaming in:
  tests only; in the game t409's rays gave no usable reading at a ray of each place and its bike was removed,
  below).
  A ride's end left under the ground has
  been logged, just inside the old limit:
  in t398 (below) a place's seven rays read level ground 0.198 m over where the ride ended, and the bike was laid on
  it; had it read more than 0.20 m, it would not have been. Now ground up to 0.32 m over it is laid on when the ray
  under where the ride ended finds that same ground (tests only, with t398's numbers at 0.198, 0.25 and 0.31 m).
  The ground of each side is measured where the bike will lie, on seven rays: the centre and
  corners of where it will lie and two more across its middle. Its ground is uneven when a ray is more than 0.010 m
  off the plane fitted to the place's rays (0.003 m before; t395, below, was refused at 0.0036 m). Missing, uneven,
  steeper or raised ground in all three keeps the bike drawn as the ride left it while placement retries, every
  half second with up to nineteen rays: in t395 (below) to the trial's end. From 52f04a8e, after six attempts with no
  place (about 2.5 s after the ride's end), the bike's parts are removed and nothing more is done for that ride's end;
  the
  next ride's end parks a bike as usual (in the game: six removals, and a Mount and a ride after two of them, t399
  to t422, below). From a27ccf6a an attempt that finds no place is followed, on the next two ticks, by the two
  sides tried half and then, if neither passes, a whole bike's length back along the heading (below; up to fifteen
  rays each; where it stood is not tried at these two; from 7e88269d they also follow a first attempt that kept
  where it stood at the rider's feet, which is laid at the second of them when neither passes: tests only), and
  counts as one of the six only when those find none
  either, so the removal comes two ticks later than in those trials (in the game in t462 and t471, below). An attempt
  that
  stops because the bike was
  cleared meanwhile,
  and a retried publication of a found place, are not counted, and the one more lay below never counts. Once the
  bike is laid the rider is read again
  every half second (30 ticks), sixteen times, about eight seconds, and then not again. A rider who moved no more
  than 0.10 m across the ground since the read before, at one read and at the read before it, is at rest (so a rider
  creeping slower than about 0.2 m/s counts as at rest); a rider who moved more than that at either read is not acted
  on, also when they cross the bike. A rider at rest within 0.25 m of where the bike lies (its boxes' footprint,
  across or beyond either end) has it laid once more, by the same rule from where they are now: it moves when that
  gives another place, and stays where it lies when it gives none, the same one, or one within 0.25 m of the rider
  (where it stood, when both sides are refused, is on the first side's footprint, where such a rider can be); either
  way it is not laid again for that ride's end. After a lay half or a whole length back (below) the one more lay
  tries only the two sides at that same distance back, never where it stood (tests only). A rider at rest further than
  that leaves it where it is and the reads
  go on. The margin is less than the 0.42 m the bike is laid with, so the game's own move of the rider, 0.11 to
  0.135 m, toward a bike laid 0.42 m clear (0.30 m left, as in t363 below) does not move it. The next Mount, a level's
  unloading or
  unloading the mod ends the reads; a Mount pressed within about eight seconds of the ride's end does not stop them
  until it removes the lying bike, so the bike can be laid once more while the Mount gets ready (tests only: no trial
  has pressed Mount that soon). The reads have run in the game wherever a bike was laid from t367 on, and the one
  more lay in t370, t371, t378, t421 and t443 (below; in t443 it gave the place the bike already lay in, so nothing
  moved), and in the comparison launches of 2026-11-20 in t467, t475 and t491 (the trial copy of 96a2cdde: in t467 it
  gave no other place, t475 lines 757 to 763 and t491 lines 751 to 756 moved the bike to 0.420 m clear of the rider
  read). In the game (trials t205, t206 and t208,
  2026-11-19, the plugin at 194a94b4): after each of the seven Returns on about level ground (three each in t205 and
  t206, one in t208) the parked bike was drawn on its side to the rider's right as seen from behind them, with a strip
  of ground between the rider's nearest shoe or the board and the near tyre, and no part of the rider or the board
  seen passing through it in the full-size crops; at the same spot in t176 to t178 a foot and the board were through
  the near wheel. In the side views with the rider on the board, their back leg is drawn in front of the bike's far
  wheel on screen; how far apart the two are in depth is not known. The trial copy's log gives the place for four of
  the seven (t205's three and t208's one; t206 ran the plain copy, which does not log it): the first side at the first
  attempt, on seven rays, 2 to 3 ms after the ride's end, its origin 0.310 m across; the Return's look, 181 or 182 ms
  later, found the rider 0.000 m across and 0.04 to 0.07 m behind the ride's end. The Mounts after those Returns still
  spawned in 1 tick (19 or 20 ms, the four later Mounts of t205 and t206). After a crash it went wrong, in trial t207:
  the ride ended with the bike 0.598 m over level ground, and all nineteen rays met that ground, the one under where
  the ride ended among them; both sides were refused, as their ground was compared with where the ride ended, and the
  bike was laid in place. The Return's look found the rider 0.87 m to the first side and 0.25 m ahead of where the
  ride ended, inside the footprint of the lying bike's boxes: the screenshots show the sole of their shoe behind the
  spokes of the front wheel, and then the handlebar's stem and clamp drawn over their front ankle on the board. That
  trial's pad stopped early, so a Mount after a crash has not been seen with this plugin. The comparison with the
  ground under where the ride ended and the reading of where the rider is came after these trials (and have run in
  the game since, the comparison in t359, t370, t374, eleven trials of t377 to t396 and twelve of t402 to t421,
  below): with t207's numbers
  the tests lay the bike to the other side,
  where the ride ended, about 0.86 m clear of the rider, on the ground under it (t384, t385 and t396, below, had
  about that read in the game). In trials t359, t360 and
  t361 (2026-11-19, the plugin at 2442bdf1 with the trial copy's log lines; ReSkate.log line numbers) the trial copy's
  count of the parked bike's own SDK calls read 1 at the first Mount and at the first ride's end (t359 lines 618 and
  641, t360 624 and 639, t361 620 and 641), and 13 at each settle's read of the rider. On the tick a ride ends the
  game's read of the rider is a point about 0.95 m up the riding bike's own up axis from its root, so it follows the
  bike's lean; it does not say where the rider will come to rest. At the four upright stops (t360's three, t359's
  second ride) it read 0.000 m across, 0.037 to 0.083 m behind and 0.954 to 0.956 m over where the ride ended, the
  bike's up axis upright (t360 lines 641 and 643, 712 and 714, 776 and 778; t359 lines 726 and 728); the bike was laid
  to the first side at the first attempt, on seven rays, its origin 0.310 m across (t360 lines 645 to 647, 716 to 718,
  780 to 782; t359 lines 730 to 732); the Return's look about 0.2 s later and the read 60 ticks after the lay found
  the
  rider there within 0.001 m (t360 lines 648, 654, 719, 725, 783, 789; t359 lines 733, 739), and 180 ticks after the
  lay the rider was 0.110 to 0.122 m to the other side and 0.132 to 0.232 m ahead (t359 line 746; t360 lines 662, 732,
  796). t360's Mounts after them spawned in 1 tick (lines 695, 764). t359's first ride ended with a hit at 4.6 m/s
  (line 635), the bike's root 0.634 m over level ground and its up axis far over (y 0.276; lines 643, 648); the rider
  was read 0.080 m to the first side and 0.892 m ahead (line 646), inside the band of 0.10 m the plugin then had, so
  the first side was tried; its seven rays met ground 0.634 m below where the ride ended, the ray under where it ended
  was cast and met the same ground, and the bike was laid on that ground, on eight rays (lines 647 to 652): the
  comparison with the ground under where the ride ended, at work in the game. 60 and 180 ticks later the rider was
  1.020 and 1.260 m ahead (lines 658, 664), beyond the lying bike's front end (0.729 m, line 647). The next Mount, 35
  s
  later, spawned in 1 tick (line 710), and the count rose by eight between its suspend and the next ride's end, the
  suspend's eight removals (lines 708, 724). In t361 the rider was knocked down (line 635), the bike near upright
  when the ride ended (its up axis y 0.978, line 643); the rider was read 0.062 m to the first side and 0.180 m ahead
  (line 645), inside the band, and the bike was laid to the first side on seven rays (lines 646 to 649). 60 and 180
  ticks later the rider was 1.013 and 1.017 m to that side and 0.055 and 0.048 m over where the ride ended (lines 651,
  654), inside the footprint of the lying bike's boxes, 0.300 to 1.335 m to that side and 0.729 m either way along
  (line 646 and its shift of 0.310 m); the screenshots show the rider lying on the road with the bike drawn over
  them. In both rides that ended with the rider off to a side, t207 and t361, the read pointed to the side they ended
  on: two rides, not a rule of the game. In trials t363 and t364 (2026-11-19, the same plugin) four more upright stops
  read 0.000 m across at the lay and at 60 ticks, and at 180 ticks 0.112 to 0.118 m to the other side and 0.166 to
  0.168 m ahead (t363 lines 637, 648, 656, 708, 721, 728; t364 lines 629, 640, 648, 705, 716, 723): in all eight
  upright stops with the trial copy's log the rider was 0.110 to 0.122 m to the other side 180 ticks after the lay.
  The other side was then seen in the game, after t363's second ride (its end at line 706): the first side's ray at
  its far front corner met ground 0.205 m over where the ride ended and its other six 0.005 m, its plane's residual
  was 0.0770 and it was not taken (lines 710, 711); the other side's seven rays met 0.005 m and it was taken, its
  origin 0.311 m across, on 14 rays in the attempt (lines 712 to 714). The rider, on the line at the lay and 60 ticks
  later, was 0.118 m toward that side 180 ticks after it (lines 708, 721, 728), so 0.18 m from the boxes' nearest
  corner (0.011 m nearer the line than its origin, line 709). Since then the clearance is 0.42 m on both sides
  (whether a rider of the other stance is moved the other
  way is not known) and the band 0.02 m, as the read at upright stops was 0.000 m across. Outside the band the rule
  takes the read as it is: with t361's read the first side needs a move of 0.492 m and the other 0.369 m, so the other
  side is tried first and the bike lies on the side away from where the rider fell, and with t359's read the other
  side too (0.351 m). No ride of t359 to t364 had the rider read far to a side when the bike was laid (t362 ran the
  plain copy, which logs no read). In trials t367 to t374 (2026-11-19, the plugin at 5d05c995; t372 the plain copy,
  the others with the trial copy's log lines; ReSkate.log line numbers) the changed clearance and band, the reads
  after the lay and the one more lay ran in the game. At five upright stops (t367's three, t368's two) the rider was
  read 0.000 m across and the bike laid to the first side at the first attempt, on seven rays, its nearest part
  0.420 m from that read (t367 lines 639 to 643, 725 to 729, 799 to 803; t368 lines 643 to 647, 729 to 733); the
  sixteen reads followed half a second apart and nothing moved (t367 lines 648 to 679, 734 to 764, 808 to 838; t368
  lines 652 to 683, 738 to 768). The game's move of the rider did not last: they were on the line at reads 1 to 3,
  0.111 to 0.125 m to the other side at reads 4 to 8 (t367) or 4 to 9 (t368), and within 0.006 m of the line from
  read 9 or 10 on, so for between 2 and 3.5 s, which the reads 180 ticks after the lay above fell inside; at every
  read they were 0.417 m or more from the lying bike's boxes. In t370 the ride ended with a hit at 4.3 m/s (line
  632), the bike's root 0.680 m over level ground and its up axis far over (y 0.271, line 640). The rider was read
  0.209 m to the other side and 0.908 m behind (line 643), so the first side was tried first, at 0.221 m: its seven
  rays and the ray under where the ride ended met that ground and the bike was laid on it, on eight rays, 0.457 m
  from the read (lines 644 to 649). The reads then found the rider 0.402, 0.685, 0.712 and 0.640 m to the first side
  (lines 652, 656, 662, 663), inside the lying bike's footprint from the third, and at rest there at the fifth, 2.5 s
  after the lay (line 664); on that tick the bike was laid once more, to the other side with no shift, on eight rays,
  0.629 m from the rider (lines 665 to 672), who was still there 60 and 180 ticks later (lines 673, 676: two reads
  only the trial copy makes). Two later screenshots (10-040s, 11-044s) show the rider on the board and the bike
  lying on the road beside them, road between. So the read as the bike was laid pointed away from where the
  rider came to rest, and the one more lay put it right. In t369 it pointed the right way: the rider, knocked down
  (line 638), was read 0.351 m to the other side (line 648); the first side, tried first at 0.079 m, was refused
  (five rays at 1.000 m, above) and the other taken at 0.782 m, on fourteen rays, 0.420 m from the read (lines 652 to
  654); the first read after it found the rider 4.97 m to that side and the last at rest about 10.7 m from where the
  ride ended, 8.8 m from the bike (lines 655, 675). The bike is in none of that trial's screenshots. In t371 the
  trial copy was made to skip both sides at a first attempt (for that trial only), so at each of three upright stops
  the bike was first laid where it stood, the rider 0.010 m inside its footprint (lines 644, 725, 793); the second
  read found them at rest there and the bike was laid once more, to the first side on seven rays, 0.419 m clear,
  0.995 to 0.997 s after the first lay (lines 653 to 658, 734 to 739, 802 to 807). In screenshots saved about every
  46 ms the bike is where it stood in one and at the side in the next at two of the three stops; at the first, one
  frame between shows it blurred between the two places (what that frame is, is not known). In t373 the ride ended
  beside raised ground when the pad's script ended (line 650): at the first attempt all three places were refused
  for uneven ground, on nineteen rays (lines 665 to 672), and five more attempts started half a second apart before
  the log ends, none with a lay; the bike stayed as the ride left it, the Return put the rider 1.05 m ahead (lines
  673, 674, 680), and the last screenshot (25-103s) shows the upright bike's front wheel over the rider's lower leg
  and board. In t372, the plain copy, the parked bike's share of a tick was 0.006 ms with a bike lying there (line
  746), as in t362, and 0.002 ms with none. In trials t375 to t398 (2026-11-19, the plugin at 9883be2a; t382 the
  plain copy, the others with the trial copy's log lines) the refusal of ground over where the ride ended ran in the
  game in one trial, t394, at the place of t374's fault (where the two rides ended is 0.11 m apart: t394 line 644,
  t374
  line 642). The rider was knocked down (line 636). At the second attempt, half a second after the first, all seven
  rays of the other side and all five where the bike stood read 1.000 m, and both were refused for it, the side
  with no ray under where the ride ended (lines 655 to 661); the same refusals came through the wait, 168 in all
  counting the logger's repeats, the first side's from the 107th attempt (line 1034). No attempt laid the bike for
  69.5 s, 136 of them half a second apart, on nineteen rays each; the 137th read ground within 0.10 m of where the
  ride ended on the first side's seven rays and laid the bike there, its origin 0.112 m over where the ride ended
  and 0.147 m over that ground, as at every lay (lines 1149 to 1151), and the sixteen reads followed (lines 1153 to
  1177). The screenshots of the wait (07-020s to 29-086s, 23 of them) show a white box truck standing in front of
  the rider, who lies on the road, and no bike. After the lay the bike lies on the road up the street from the
  rider in four (32-095s to 35-104s), a white box truck drawn beside it in the first and a pickup at the left in
  the others; in the one before them (31-092s) a white box truck's front is drawn at that spot and no bike is seen.
  What the rays met, and where the bike stood through the wait, is in neither the log nor the pictures. In t386 the
  same waiting went through the older test for uneven ground: the ride ended (line 628)
  with the bike's root 0.680 m over the ground, and at the first fourteen attempts, half a second apart, some of
  each place's rays met something 0.19 to 0.99 m over where the ride ended (lines 639 to 714; for some seconds of it
  the readings did not change); each attempt refused all three places for uneven ground and left the bike as the
  ride left it, and the fifteenth, 7.2 s after the ride's end, met ground 0.62 to 0.74 m under it on every ray and
  laid the bike, to the first side, on eight rays (lines 717 to 723). One screenshot of that wait (07-021s) shows
  the upper part of a bike wheel over a yellow car's body beside the rider; none shows that bike lying. Otherwise
  the lays went by the rule, as in round four (t376 has one ride: its later Mount was stopped, "Observed on-foot
  preparation lost its504 baseline", line 682). At five upright stops (t375's three, t376, t379) the bike was laid
  to the first side on seven rays, 0.420 m from the read (t375 lines 637 to 641, 724 to 728, 800 to 804; t376 lines
  637 to 641; t379 lines 652 to 656); the game's move of the rider aside reached 0.135 m (t375 line 664). Thirteen
  rides ended with the bike's root 0.29 to 0.88 m over the ground. At eleven of them (t377, t378, t380, t381, t384,
  t385, t386, t388, t389, t392, t396) a side's ground was compared with the ground under where the ride ended and
  the bike laid on it, on eight rays, or fifteen where the side tried first was refused for one raised reading; in
  t380 and t389 that ground sloped about 8 degrees. In t384, t385 and t396 (hits at 4.3, 4.2 and 4.2 m/s at one
  spot) the rider was read 0.883, 0.864 and 0.872 m to the first side, about t207's read: the other side, tried
  first with no shift, was refused for one ray 0.80 to 0.83 m over its others, and the first was taken 1.313, 1.294
  and 1.302 m out, 0.420 m beyond the rider (t384 lines 638 to 646, t385 lines 637 to 645, t396 lines 639 to 647),
  who was 0.326, 0.356 and 0.351 m from it at rest (t384 line 677, t385 line 676, t396 line 678). In t378 the bike
  was laid twice on one side: to the other side with no shift, 0.464 m from the read (lines 649 to 655); the rider
  came to rest 0.218 m from it (lines 669, 670) and it was laid once more 0.202 m further out, 0.420 m clear (lines
  671 to 676). In two screenshots after that (14-041s, 15-044s) the nose of the board and then the heel of the
  rider's shoe are at the bike's near tyre in the picture; how far apart they are in depth is not known, and the
  rider was last read, 0.420 m from the bike, 1.9 s before the second. In t390 each side was refused for one raised
  reading and the bike was laid where it stood, on ground 0.676 m under where the ride ended, with the rider read
  0.151 m inside its footprint (lines 644 to 652); they were moving at the next reads and came to rest 1.75 m from
  it, so nothing more was done (lines 655 to 684). Where it stood is measured on five rays 0.6 m round where the
  ride ended, not over the whole footprint: the far end of that bike reaches the spot where the first side's corner
  ray had read 0.358 m over where the ride ended (line 648). In t398 where the ride ended was, by the rays, left
  under the road: the rider was knocked down (line 629), the first side, tried first, was refused for one ray at
  1.000 m (line 641), and the other side's seven rays read level ground 0.198 m over where the ride ended (line
  643), the height the road has in the Return looks of t392 and t396 along that street (198.744, against the root's
  198.545, line 637; t398 has no Return look of its own); the bike was laid on it (lines 644, 645), 2 mm inside the
  0.20 m allowed, and its screenshots (05-014s to 10-029s) show it lying on a pedestrian crossing with no gap or
  sinking to be seen. In t395 no place passed: the ride ended with a hit at 4.2 m/s (line 632), the bike's root
  0.883 m over the ground (the ray under it, line 647) and its up axis far over (y 0.274, line 639),
  over ground whose rays differed by 0.013 to 0.091 m within a place (lines 643, 645, 647); every place was refused
  as uneven, the most even of them 0.0036 m off its plane against the 0.003 m allowed (line 684), at each of 171
  attempts in the 87 s to the log's end, and every screenshot from the ride's end to the trial's end (06-017s to
  34-103s) shows the bike drawn on end, as the ride left it, at the rider. In t383, t387,
  t391 and t397, as in t373, the ride ended at one spot beside raised ground and no place passed before each log's
  end; the last screenshots of two (t383 34-102s, t387 34-104s) show the upright bike's front wheel and handlebars
  in front of the rider's lower leg and the board in the picture. Three rides (t381, t386, t390) ended with the
  reason "following body observation unavailable", seen in no earlier trial of this work (it ended a ride in a play
  log of 2026-11-06): the mod's read of the riding bike's body failed or gave no table, and it ended the ride; what
  in the game made the read fail is not known. Not seen in the game: the 0.20 m rule beside a real ledge, a bank
  steeper than about 8 degrees. What is different since these trials, in tests only: with t395's readings the
  first side now passes (0.0038 m off its plane), and the tests lay the bike there on fifteen rays, moved 0.878 m
  across, on that side's ground 0.886 m under where the ride ended, 0.42 m from the rider. By the readings in the
  logs of t386 and t394 no place would pass at their first six attempts (their bikes were laid at the fifteenth and
  the 137th), so the bike would be removed at the sixth, about 2.5 s after the ride's end. In trials t399 to
  t422 (2026-11-19, the plugin at 52f04a8e; t406 and t422 the plain copy, the others with the trial copy's log
  lines; in t415 to t422 the pad Mounts a second time 39 s after the first) the removal ran in the game at six
  rides' ends (t401, t405, t409, t415, t417, t418). At each, six attempts about half a second apart found no place;
  the sixth and the removal are on one tick, 2.53 to 2.55 s after the ride's end was left; the removal's requests
  raised nothing (the log's "clear returned true": the SDK gives a removal no result); and the log has no further
  line of the parked bike, but the logger's held-back repeats, before the next Mount or the log's end (t401 lines 643
  to 679, t405 lines 645 to 684, t409 lines 640 to 674, t415 lines 645 to
  678, t417 lines 647 to 681, t418 lines 644 to 683). In t401 and t415 (knock-downs, lines 634 and 637) one ray of
  each side read 1.000 m at the first attempt, and from the second, by the lines printed (later ones are held back
  as repeats), every ray of a side or of where it stood read 1.000 m and it was refused for that, the other places
  as uneven (t401 lines 647 to 668, t415 lines 649 to 663). In t409 (a hit at 4.2 m/s, line 633) one ray of each
  place at the first attempt (the first side's second, the other side's first, the second where it stood) gave a
  hit 1.000 m up, the height the rays start at, and was refused, so no place had a plane (lines 644 to 650); each
  later attempt cast five rays, the sixth four, and found no place (lines 652 to 673). In t405, t417 and t418 every
  place was refused as uneven, with rays reading up to 0.74 m above where the ride ended; in t405 the other side's
  later attempts read all seven rays above it (0.13 to 0.74 m), and the other places mixed rays above it with
  ground under it (t405 lines 649 to 676, t417 lines 651 to 670, t418 lines 648 to 675). What the rays met is not
  in the logs. The screenshots of t401 from the
  ride's end to the trial's end (06-018s to 35-104s) show the rider lying on the road: a white box truck in front
  of them in 06-018s to 10-030s, a taxi in 12-035s to 18-053s and a white box truck again in 19-056s, and no
  vehicle at them from 20-059s; none shows a bike, 06-018s, saved before the removal, included. In t409 one
  screenshot (06-017s, saved before the removal) shows the bike as the ride left it, on end, drawn at a white box
  truck's side behind its cab, beside the standing rider, whose legs and board are drawn in front of it; none of
  the 29 after it (07-020s to 35-103s) shows a bike. In t417 one (07-021s, saved before the removal) shows a wheel
  and orange parts drawn at a gold car's front wing, and none after it shows a bike before the second Mount. With
  the plugin of t375 to t398 the bike stayed drawn as the ride left it until an attempt passed (in t394 after 69.5
  s, at a spot 1.1 m from where t415's ride ended); now, after six attempts, none is drawn until the next ride's
  end, and no attempt runs after the sixth, so whether a place would have passed later in these trials is not
  known. In t415 and t417 the second Mount
  came 28.5 and 25.7 s after the removal: the parked bike's count of its calls is 446 at the removal and 448 at the
  Mount (t415 lines 678 and 725, t417 lines 681 and 728), two calls, which by the code are that Mount's own two
  reads of the level; the Mount took its one-tick check (spawning 19/1 and 20/1, lines 727 and 730), and the ride's
  end after
  it laid the bike at the first attempt, with the sixteen reads after (t415 lines 743 to 785; t417, a hit at 5.8
  m/s, lines 742 to 789). Their screenshots show one bike under the rider on that ride and then one lying beside
  them (t415 17-052s to 26-078s, t417 17-051s to 25-076s). In t418 the second Mount was stopped before the bike was
  made (line 723), as in t420 after a lay (line 731). In t411 the bike was laid at the sixth attempt, the last
  before a removal: five were refused as uneven, with rays up to 0.90 m above where the ride ended, and the sixth,
  2.548 s after the ride's end was left, read ground 0.57 to 0.66 m under it on all seven of the first side's rays
  and laid the bike there (lines 647 to 690). In t413 the ride ended at t373's spot when the pad's scenario ended
  (line 646), and four attempts found no place before the log's end 1.5 s later (lines 655 to 690): the removal
  there has not been seen. The ray for a side 0.20 to 0.32 m above where the ride ended was cast once: at the
  second ride's end of t421, an upright stop, the first side's seven rays read ground 0.192 to 0.219 m above it (its
  plane 0.205 m
  there), the ray under where the ride ended read ground 0.005 m from it, and the side was refused as more than
  0.20 m from that ground (0.200 m in the log's three decimals) (lines 728 to 732; the plugin of t375 to t398
  refused such a side with no ray), and the bike was laid to the other side on fifteen rays
  (lines 733 to 735). The Return then put the rider 1.05 m away at 45 degrees (lines 742, 743), 0.163 to 0.202 m
  inside that bike's footprint at the next three reads (lines 748, 752, 753); at rest at the third, the bike was
  laid once more 0.743 m further out, 0.420 m clear (lines 754 to 760), and the two reads after it gave 0.420 m
  (lines 761, 762). The rest went as in round five. At eight upright stops (t399's three, t400's two, the second
  ride's end of t415, the first of t416, the second of t419) the bike was laid to the first side on seven rays,
  0.420 m from the read (0.419 m in t419, on ground sloping 7 degrees); at the second of t416 the first side was
  refused for one ray 0.637 m up and the other taken on fourteen rays (lines 730 to 734). Eleven rides ended with
  the bike's root 0.24 to 0.88 m over the ground and had it laid at the first attempt on a side's ground, compared
  with the ground under where the ride ended, on eight rays or fifteen (t402, t403, t404, t407, t408, t410, t412,
  t414, the second of t417, the first of t419 and of t421); in t404, t414 and t419 that ground sloped 5 to 8
  degrees. In t420 each side was refused for one raised reading and the bike was laid where it stood, within its
  limits of before, with the rider read 0.078 m outside its footprint (lines 662 to 669). Through a Mount after a
  removal the parked bike's share of a tick was 0.002 ms (t415 line 727, t417 line 730, t418 line 723), as with
  nothing parked, against 0.006 ms through a Mount with a bike lying (t416 line 707, t419 line 712, t420 line 731,
  t421 line 709). Eight of the 21 rides down the street in t401 to t422 (the first ride of each but t406) ended with
  "following body observation unavailable" (t405, t407, t411, t414, t418, t420, t421, t422), against three of the
  21 such rides in t375 to t398, and in the seven of them with the trial copy's lines the rider was read 12.6 to
  411.5 m from where the ride ended within 8.1 s of it (t405
  line 659, t407 line 659, t411 line 705, t414 line 695, t418 line 665, t420 line 684, t421 line 667; a ride ended by
  a hit,
  t404, also had the rider read 16.5 m away 8 s after it, line 677); what moved the rider and what made the read of
  the bike's body fail are not known. The parked bike made no call during those
  rides (its count is 1 at the Mount and 1 at the ride's end), and the plugin of these trials differs from that of
  t375 to t398 in parked_bike.lua only. Not seen in the game in these trials: a place 0.003 to 0.010 m uneven (the
  most uneven a bike was laid on read 0.0015 m: t416 line 732, t419 line 647), a lay on ground 0.20 to 0.32 m above
  where the ride ended, where it stood beyond its limits of before, and a refused Mount after a removal that got as
  far as making the bike. In t423 and t424 (2026-11-19, the plain copy at fd221d64, the play set c18) the bike lies
  beside the rider after t423's upright stop (screenshots 05-025s, 06-030s). In t424 the ride ended with a hit at
  4.0 m/s (line 631) at a concrete block on a paved square, where the rider then stood 2.3 m from where t395's rider
  stood (the Return's looks: t424 line 638, t395 line 658): one screenshot (06-018s) shows the bike drawn on end at
  the block's side behind the standing rider, and
  none of the twenty after it (07-021s to 26-078s) shows a bike. The plain copy logs no line of the parked bike, so
  which places were refused, and that it was the removal, is not logged; the parked bike's share of a tick through
  the next Mount was 0.002 ms (line 676), as with nothing parked. In t428 to t430 (2026-11-20, the trial copy with
  the rider moved onto that square before the pad played) the ride ended upright at one spot beside a block each
  time: the side tried first read 0.576 m on five of its rays and was refused as uneven, and the bike was laid to
  the other side on fourteen rays (t428 lines 648 to 656, t429 lines 649 to 657, t430 lines 639 to 647); a
  screenshot of t428 (11-033s) shows it lying beside the rider. A hit like t424's was not got again with the trial
  copy's lines, there or in t432 to t437 (2026-11-20, the same trial copy and square; t431 had read the square's
  heights on 97 by 97 rays straight down, 0.25 m apart). Four rides straight at a concrete block's long face ended
  with a hit at 4.6 to 5.9 m/s (t432 line 626, t433 line 634, t436 line 631, t437 line 633), the bike left nose
  down with its root 0.65 to 0.68 m over the paving, and it was laid at the first attempt on eight rays (t432 lines
  634 to 643, t433 lines 641 to 650, t436 lines 639 to 648, t437 lines 641 to 650). Two more ended with a hit at
  4.9 and 4.5 m/s before the block's end, where the screenshots show a bike rack, and were laid at the first
  attempt too, on ground 0.0092 and 0.0096 m uneven (t434 lines 639 to 656, t435 lines 631 to 648): the first lays
  the trial copy has logged on ground 0.003 to 0.010 m uneven. What left no bike in t424 is still not known. A ride's
  end that
  leaves no bike was got in t438: the bike rolled up to the block's long face and stopped upright with its front
  wheel at it (screenshots 07-027s, 08-031s), and the Return ended the ride (line 637). At the first attempt both
  sides' two rays 0.73 m ahead read 0.713 m up, the height of the block's top in t431's readings, and the sides
  were refused as uneven (0.2006 and 0.2226 m off their planes, lines 645 and 647); where it stood read 0.0031 m
  uneven, beyond its limits of before, and was refused with the rider read inside its footprint (lines 649, 650).
  The five attempts after found no place either, and the bike was removed (lines 652 to 682); no screenshot from
  09-035s to 20-080s shows a bike. So a side's place, 1.46 m long along the heading and centred on where the ride
  ended, reached onto what the bike had stopped against. From a27ccf6a an attempt that finds no place where the
  ride ended is followed on the next tick by the two sides tried with the whole place half its length (0.729 m)
  back against the heading, and, when neither passes there, on the tick after that a whole length (1.458 m) back.
  Each is tried as a side at
  the ride's end is: the rider is read again, the place is moved across from them by the same rule, its ground is
  measured on seven rays where the bike will lie, with the same limits, and its plane is carried to where the ride
  ended for the 0.20 and 0.32 m rules; where it stood is not tried at these two (from 7e88269d one kept at the
  first attempt is laid at the second of them when neither side passes, below: tests only; otherwise it is again
  at the next try's
  first attempt, half a second later, as in t463, below). Back, not elsewhere, as the ground the bike rode over a
  moment before is behind it when its heading at the ride's end is the way it travelled (below for when it is
  not). In t439 and t440 (the trial copy at 96a2cdde, t438's start) the ride ended
  where t438's did (the same root in the log's three decimals: t438 line 641, t439 line 652, t440 line 639), the
  first attempt found no place on the same readings (t439 lines 654 to 663, t440 lines 641 to 650), and the
  attempt on the next tick (the trial copy counts the plugin's ticks: 5817 and 5818, 5853 and 5854) laid the bike
  half a length back on the first side: seven rays 0.016 to 0.026 m over where the ride ended, 0.0000 m off their
  plane, its nearest part 0.421 m from the rider read (t439 lines 664 to 668, t440 lines 651 to 655). In their
  screenshot 11-032s the bike is still drawn upright at the block, the rider on foot beside it holding the board;
  from 12-035s to the last (26-076s) it is drawn lying on its side on the paving beside the rider in the picture, its
  front wheel at the dark strip along the block's base and no part of it drawn on the block's top, the rider at the
  block on the board in most and on foot holding it in t439's 16-047s and 17-050s and t440's 17-050s. The plain
  copy at that start (t446, which logs no line of the parked bike) shows the bike lying there from 11-032s to
  27-079s, the rider on foot from 16-047s. In t441 and t447 (another start, toward the block's other long face;
  screenshots 09-027s and 10-030s of t441 show the rider seated on the upright bike, its front wheel at the face)
  the first attempt found no place: both of the first side's rays 0.73 m ahead and one of the other side's read
  0.782 m up (the other side's ray beside where the ride ended read 0.453 m), and where it stood read 0.0105 m
  uneven, too uneven for a plane (t441 lines 652 to 661). Half a length back both sides were refused as uneven (0.0177
  and 0.1557 m, lines 662 to 668),
  and a whole length back the first side passed, its seven rays 0.026 to 0.037 m over where the ride ended and
  0.0005 m off their plane, and the bike was laid there on the third tick running (5685 to 5687; t447 5665 to
  5667), straight behind where the ride ended with no move across, as the rider read was more than 0.42 m beyond
  its front end, its nearest part 0.730 m from them (t441 lines 669 to 673; t447 lines 649 to 670). The screenshots of
  t441 show the move: in 10-030s the rider is seated on the upright bike at the block, and in 11-033s, the same
  view, the bike lies on its side on the paving back from the block and the rider stands at the block holding the
  board; it lies there in every screenshot to 26-077s (from 19-056s the rider has skated away along a bench). The
  hits of t432 and t434 again, t444
  (5.9 m/s) and t445 (4.9 m/s), were laid at the first attempt on eight rays as before (t444 lines 624 to 640, t445
  lines 631 to 647); in t442 (another start) the ride ended upright at the block's end beside the bike rack
  (screenshots 08-023s to 11-032s) and the bike was laid at the first attempt, to the first side, on ground 0.0087
  m uneven (lines 642 to 648). In the logs of t439 to t465 an attempt behind runs
  only after an attempt that found no place. In t443 the ride ended upright at the bike rack: one side had a ray
  read 1.000 m and the other was uneven, and where it stood passed within its limits of before and was taken at
  the first attempt with the rider read 0.042 m from its footprint (lines 645 to 656); the read 1 s later found the
  rider at rest there and the one more lay gave the same place, so nothing moved (lines 664 to 667). Screenshot
  12-036s shows the lying bike drawn at the rider's board, and a bicycle standing in the rack drawn over (or at)
  it in the picture. The places
  behind were tried only when an attempt found no place, and where it stood was a place here. From 7e88269d where it
  stood, when it passes within its limits of before with the rider read within 0.25 m of its footprint, is not laid
  at the first attempt but kept: the two places behind are tried on the next two ticks, as after an attempt that
  found no place, the first side that passes there takes the bike, and when none does the kept place is laid on the
  second of those ticks from the first attempt's measurement, with no ray or read more, and is not counted as a try
  with no place (that lay, and that it is no miss, in tests only: in the game a side behind passed both times it was
  kept, t493 and t494). Clear of the rider read it is laid at the
  first attempt as before, and beyond its limits of before with the rider read that near it is no place, as before.
  In t493 and t494 (2026-11-21, the trial copy of the plugin at 01b7b16d, t443's start) the ride ended where t443's
  had (t443 line 645, t493 line 654, t494 line 647: the same root to 0.001 m) and the first attempt read as t443's:
  one side had a ray read 1.000 m, the other was uneven, and where it stood passed within its limits of before with
  the rider read 0.042 and 0.040 m from its footprint (t493 lines 658 to 664, t494 lines 651 to 657). It was kept,
  not laid (t493 line 666, t494 line 659), and on the next tick (the trial copy's tick counts 5564 and 5565, 5725
  and 5726) the first side half a length back passed, its seven rays 0.009 to 0.034 m over where the ride ended and
  0.0090 and 0.0091 m off their plane, and the bike was laid there, its nearest part 0.420 m from the rider read
  (t493 lines 667 to 671, t494 lines 660 to 664); the sixteen reads after moved nothing (t493 line 707, t494 line
  703). Screenshot 12-035s of t493 shows the bike lying on its side on the paving, drawn below and to the right of
  the rider in the picture, who stands on the board at the rack, with paving visible between the board and the bike
  in the
  picture; the lying bike's upper wheel is drawn over (or at) a wheel of a bicycle standing in the rack. The plain
  copy at that start (t509, which logs no line of the parked bike) shows the same in its 12-035s. Known: the places
  behind are still tried only after a first attempt that lays nothing; a side where the ride ended, or where it
  stood clear of the rider read, is laid at once. On the
  street (t448 to t455 and t458 to t465, the trial copy; t456 and t457 the plain copy) twenty of the trial copy's
  23 rides' ends were laid at the first attempt. In t459 the rider was knocked down (line 639; screenshot 06-017s
  shows them drawn lying across a car's bonnet in the picture, the bike at its front): at the first attempt rays
  ahead read 0.46 to 0.56 m up and every place was uneven (lines 649 to 658), and on the next tick the other side
  half a length back passed, its seven rays 0.282 to 0.363 m under where the ride ended and 0.0034 m off their
  plane, the ray under where the ride ended 0.278 m under it, and the bike was laid there (lines 659 to 666).
  That place is in a traffic lane, as where the ride ended was: screenshots 08-023s to 16-047s show the bike
  lying on the road and the rider lying on the road, a box truck is drawn at it in 19-056s,
  and from 24-070s to 30-088s a pickup is drawn over (or at) that place in the picture and the bike is not visible; no
  later screenshot (to 35-103s) shows it. In t462 the
  ride ended when the input source went away (line 648, "source_unavailable"), at about the time the pad's 100 s
  scenario ended, with the bike still ridden. Every attempt the log shows found no place, each place it prints too
  uneven (part of the second try is not in it: line 698, the logger's limit of 50 lines a second), and
  of the rays 0.73 m or more behind where the ride ended all but two read 0.34 to 0.90 m over it, those two within
  0.04 m of it (the first try: lines 663 to 686); the tries' first attempts came about half a second apart, and the
  eighteenth attempt and the
  removal are on one tick, 2.597 s after the ride's end was left (lines 657, 739, 740). What those rays met is not
  in the log, and the log ends with the removal. The last screenshot (35-103s), saved before the removal, shows
  the bike upright as the ride left it with the rider standing at it; none was saved after it. In t463 ("following
  body observation unavailable", line 641)
  the first attempt's ray at where the ride ended read ground 0.574 m under it (line 658); four tries found no
  place; at the fifth try's first attempt, 2.065 s after the ride's end was left, where it stood read 0.207 to
  0.423 m over where the ride ended (its plane 0.314 m over it and 0.0014 m uneven), inside the 0.32 m allowed, with
  the rider read 0.660 m from its footprint, and the bike was laid there (lines 649, 726 to 733), 0.89 m over the
  ground the first attempt had read at that spot. Screenshots 13-038s to 16-047s show the bike drawn lying over (or
  at) a teal car's bonnet in the picture, the camera low beside it; 17-050s shows that bonnet beside
  the lying rider and no bike, and none after it to 35-103s shows the bike. The log records no removal (the watch
  made all sixteen reads, lines 734 to 760, and reads only the rider); where the bike was drawn after 16-047s is
  not known. This is the first lay in the game where it stood
  beyond its limits of before, and the first on ground 0.20 to 0.32 m above where the ride ended; known from it:
  at that code ground read over where the ride ended by a later attempt, within 0.32 m of the height it ended at,
  was taken as ground, as the rays cannot tell what it is (above), and what an earlier attempt read under that spot
  was not used. From 2e6a6a5c that lowest reading is kept, and logged by the trial copy in the game, and
  refuses such a place when the reading there has come up (above, under Known; the refusal in tests only so far). A
  second removal with the two more behind came in t471 (the comparison launches of 2026-11-20, this code's trial
  copy): the eighteenth attempt and the removal are on one tick, 2.581 s after its second ride's end was left (lines
  728, 816, 817). At the block the
  second Mount was stopped before the bike was made in t439 to t441, t444 and t447 (the mod's "The ground changed
  while mounting. Try again.": t439 line 727; the HUD in t439's 17-050s reads "The ride stopped. Going back to the
  skateboard."), and refused before that in t442, t445 and t446 (t442 line 703; the HUD in t442's 17-050s and
  t446's 18-053s reads "Something is too close to the bike. Step away from it and try again."); the lying bike
  stayed where it was in the screenshots after. These are the Mount's own checks, not looked into here. For t454
  and t465 (the trial copy, the street) the trial batch's log has "crash capture: Captured unhandled exception."
  (batch.log lines 311 and 328). Each crash report's attached log ends in the game's level shutdown ("Native level
  exit requested: 13 -> 24", "Shutting down [24]", then the release of player binding 4), about 10.5 s after the
  watch's last read, with both of that launch's rides' ends laid at the first attempt, so no attempt behind had
  run there; the report gives a crash site in Skate.exe, and what caused it is not known. At the watch's last read
  in both, the rider was 7.4 and 9.1 m from where the second ride had ended and had moved 1.96 and 2.17 m in the
  half second before (t454 line 772, t465 line 773). Six more launches that day ended their second ride within
  about 5 m of that spot with the rider moving so (1.85 to 2.21 m at the last read) and have no capture: four with
  this code (t455, t485, t487, t489) and two with the trial copy of 52f04a8e (t466, t488). Three more launches have a
  batch.log line of another kind, "crash capture: Game process ... exited (0x00000000); no native dump matched this
  process and start time": t436 (line 277), and t469 and t477 (lines 341 and 353, this code's trial copy, their logs
  ending in a shutdown before any Mount); what ended them is not known. On 2026-11-21 the plugin at 01b7b16d (the
  code of 2e6a6a5c) ran in 24 launches: t493 to t508 and t511 to t516 its trial copy, t509 and t510 the plain copy.
  Of the trial copy's 30 rides' ends, 21 were laid at the first attempt, five half a length back (t493 and t494,
  above, after where it stood was kept; t495, t504 and t515) and one a whole length back (t496), and three found no
  place while their logs ran (t499, t500 and t516). On the square, t495 (t438's start) and t496 (t441's) ended where
  those rides had (t495 line 645, t496 line 646) and were laid as t439 and t441 were: half a length back on the next
  tick, 0.421 m from the rider read (t495 lines 647 to 661), and a whole length back on the third tick running,
  0.730 m from them (t496 lines 648 to 669); the hits of t444 and t445 again, t497 (5.9 m/s) and t498 (4.9 m/s),
  were laid at the first attempt on eight rays (t497 lines 648 to 656, t498 lines 638 to 646). The second Mount was
  stopped before the bike was made in t495, t496 and t497 (the mod's "The ground changed while mounting. Try
  again.": lines 720, 728 and 719), as in t439 to t441 and t444, not looked into here, and rode in t493, t494 and
  t498. In t498 that
  second ride ended upright at the rack (line 726) and was laid at the first attempt to the first side, its seven
  rays within 0.012 m of where the ride ended (lines 728 to 732); screenshots 16-062s to 20-078s show a rack hoop's
  leg drawn over (or at) the lying bike's upper wheel at the hoop's base, and the frame of the bicycle standing in
  the rack drawn over (or at) the lying bike in the picture; what was at that place is not in the log. On the
  street, nine
  rides ended by a hit at 4.2 to 10.8 m/s (t502, t503, t505, both of t506, t511 to t514) and were laid at the first
  attempt, the ray under where the ride ended reading 0.52 to 0.95 m under it, and the five rides' ends of t507 and
  t508, after upright stops, were laid at the first attempt to the first side, 0.420 m from the rider read. In t501
  the rider was knocked down (line 628): the first side (tried second here) was laid at the first attempt on ground
  0.223 m under where
  the ride ended (lines 639 to 649); the third read after found the rider at rest 0.163 m from the lying bike (lines
  655, 656), and the one more lay found no other place (one side had a ray read 1.000 m, the other was uneven, and
  where it stood had no plane, its ray at where the ride ended reading 0.633 m over it: lines 657 to 664), so the
  bike stayed where it lay. In t504 and t515 ("following body observation unavailable", t504 line 634, t515 line
  633) the first attempt found no place and on the next tick the first side half a length back passed, on ground
  0.728 and 0.709 m under where the ride ended, where the ray under it read the same to 0.001 m, and the bike was
  laid there (t504 lines 645 to 663, t515 lines 644 to 662); the rider was read 18.8 and 29.0 m from it at that
  attempt and 119.7 and 126.6 m from it at the first read after, half a second later (t504 line 664, t515 line 663).
  In t499, t500 and t516 the ride ended with the mod's "input source began cleanup (lease
  revoked/source_unavailable)" (t499 line 641, t500 line 645, t516 line 643), as t462's had; every attempt their
  logs show found no place
  (part of each second try is not in them: the logger's limit of 50 lines a second), and the logs end with the
  fifth try's miss (t499, t500) or after the sixth try's first attempt (t516), with no removal logged. For t504 the
  trial batch's log has "crash capture: Captured unhandled exception." (batch.log line 406), as for t454 and t465:
  the report's attached log ends in the game's level shutdown ("Native level exit requested: 13 -> 24", "Shutting
  down [24]", the release of player binding 4, "Local player left", then a subworld unload event), 79 s after the
  watch's last read; the report gives a crash site in Skate.exe, another than the two reports of 2026-11-20; what
  caused it is not known. In that launch a half-length attempt behind had run, 87 s before the report's log ends
  (line 663); in t454 and t465 none had. The plain copy's
  t510 was a knock-down too (line 634); it logs no line of the parked bike. Offline,
  not the game: the place tests of 52f04a8e replayed on t431's readings (heights between its rays taken
  bilinearly), for upright stops with the rider on the line 0.06 m behind the stop, every 0.25 m and 16 headings,
  wherever the 2.2 m behind, 0.3 m to each side, lie within 0.12 m of the ground under the stop, left 4567 of 61731
  stops with no place; half a length back gave a place for 3212 of them, and a whole length back for 817 more. Known:
  behind is the way the bike came
  only when it was heading the way it travelled; the rays see tops only, so a rail or post between them is not
  seen, behind as at the ride's end; after a ride that ended in the air, a top behind within 0.20 m of the height
  it ended at, as a ledge the bike came off, can take the bike a whole length back on it, and where the ground
  behind rises by more than about 25 degrees no whole-length place passes, as the rays start 1 m over the ride's
  end (both offline, not in the game: the ledge in a review's constructed run, the slope in a test at 29 degrees).
  Known: the
  0.42 m is
  worked out on flat ground; on a bank the tilt brings the nearest part closer: in constructed runs with the shipped
  mesh's boxes and the bank falling in 16 directions, down to 0.37 m on a 20 degree bank and 0.30 m on a 34 degree
  one, least where it falls diagonally to the heading (0.41 and 0.40 m where it falls along or across it). Riders
  were moved for several seconds after the bike was laid: besides the move of 0.11 to 0.135 m above, in t362 (the
  plain
  copy) the Return's looks 1.63 and 4.45 s after the first ride's end were round places 0.87 m apart along the
  heading (lines 640, 653, 655), and its second Return took 7.85 s and logged "Return waits for the rider: neither on
  the board nor on foot" five times (lines 752, 765, 771, 776); so the rider is read again for about eight seconds
  after the lay (above). Known: the read as the bike is laid, on the tick the ride ends, follows the riding bike's
  lean, not where the rider will come to rest, so after a fall the first place can be wrong, as in t370 above (by
  its log, put right 2.5 s after the lay), and the bike laid once more jumps there (in t371's frames from one frame
  to the next at two of three stops; at the first, one frame between shows it blurred). A rider who is moved, or who
  gets up from the ground and steps into the bike, later than about
  eight seconds after the ride's end is not followed (in t369 and t374 the screenshots show the lying rider in
  another place after the last read), and after the one more lay the bike does not move again. The 0.42 m is from
  the point the rider is read at, not from their board: a rider on a board pointing at the bike can be drawn at it
  in the picture (t378 above; how far apart in depth is not known). A bike that finds no place stays drawn as the
  ride left it, where the rider may be, for six tries (from a27ccf6a a try is an attempt with its two more behind),
  about 2.6 s, and is then removed (in the game at six rides' ends of t399 to t422 and in t438, before the two more
  behind were tried, and in t462 and t471 with them, above; before, it
  stayed until an attempt found a place, the next Mount, a level's unloading or the unload): in the last
  screenshots of t373, t383 and t387 the upright bike is drawn
  over the rider's lower leg and board, and through t395 the bike is drawn on end at the rider, as the ride left it
  (its root 0.883 m over the ground by the log), for the rest of the trial: no place's rays came within 0.003 m of
  a plane (the nearest 0.0036 m, line 684), within the 0.010 m now allowed (t395's readings under that limit:
  tests only; the limit itself has laid bikes in the game on ground 0.0034 to 0.0096 m uneven: t434, t435, t442, t445
  and t459, above). Along the
  heading the 0.25 m margin is less than half the 0.84 m the Return's look takes a
  board to be, so a rider at rest on a board 0.25 to 0.42 m beyond either end of the lying bike does not move it,
  though the board may reach it (constructed runs; not seen in the game). Where the ground round the rider is not
  level (beside a kerb, for one) the Return can put the
  rider at one of eight places 1.05 m away round them, one straight to either side among them
  (bmx_playable_entry.lua, STAND), which may be where the bike now lies. Only the ground under a place's seven rays is
  looked at: something narrower than about 0.26 m across, or shorter than the bike along it, standing between the
  rays (a post, a railing, a row of kerb stones) is not seen. In t374, t369, t394, t398, t401, t409, t415, t443
  (above), t465 (line 726, at its second ride's end) and, on 2026-11-21, t493, t494 and t501 (above) some rays read
  1.000 m, the height they start at; that is taken to be what a ray reports when it starts inside something taller
  (what they met is not known), and a place read so on every ray is now refused; whether a wall or a parked car
  reads so is not known. It is a parked visual model with no physics bodies of its own: in t384 (30-088s) a flatbed
  truck is drawn over the lying bike in the picture, and in t389 a taxi and then a pickup are drawn over the part
  of the picture where it lay (33-097s, 35-103s), the bike drawn there again between them (34-100s); whether they
  pass through it is not known. It does not
  roll or collide with the player. The bank placement has run in the game only on ground sloping up to about 8 degrees
  (t380, t389, t404, t414, t416, t419, above); steeper banks have constructed tests only.
  Mount again when ready, either there or wherever you have moved. There is only one bike: a successful mount
  replaces the parked model, and a refused mount restores it. Changing levels or unloading the mod removes it.
  Temporary level-read or drawing failures retain the parked pose for retry; drawing waits for the same known
  level and retries at most once per half second. A level's unloading removes the parked model and leaves parking
  open, so the next ride to end leaves the bike again; a bike from before the unloading is not shown again, even when
  the next level has the same name. (After a ride, a Mount in a level of another name is still refused in this
  launch, as before; in the tests a ride in a level reloaded under the same name parks its bike.) A removal that
  fails is tried again at most once per half second. Only unloading the mod closes
  the parked model for good. Before the fix of 2026-11-18 a level's unloading retired it for the whole launch: trial
  t161 (2026-11-18) found that the SDK reports the Splash level's unloading about 3 s after the mod loads, before
  play, so the parked model was not drawn in the game's trials on record before the fix. With the fix (the plugin at
  bd622e22) the game showed it in trials t176, t177 and t178 (2026-11-19): after each of the seven Returns (three each
  in t176 and t177, one in t178) the parked bike was drawn lying on its side on the ground where the ride ended, all
  eight parts; in t176 and t177 it was still there when the next Mount began. The next Mount took it away and placed
  the riding bike in one frame: spawning took 18 to 20 ms in 1 tick at the four later Mounts of t176 and t177, as on
  the beta before the fix. No screenshot shows two bikes or a part left behind. In t176 the bike lay down in the same
  tick as the ride's end; in t178, after a ride that was still moving, it stayed upright for 2.05 s, because one or
  two of the
  five ground rays met something 0.69 to 1.00 m above the ground (what they met is not known), and then lay down. What
  a
  player saw in t176 to t178 was wrong in one way: the game puts the rider on the skateboard where the bike stood, so
  the lying bike
  was drawn through the rider's foot and board in every close screenshot between rides (which is why the bike is now
  laid beside where the ride ended, above). One launch of those files
  died: in trial t174, the first launch of the fix, the game ended during the play level's load (exit code
  0xc0000409, no dump; a Windows error-reporting entry names WerSvcKernelMsgDone as what ended the process). The 29
  launches that followed on the same plugin, with and without the trial copy's log lines (trial sets c11 and
  c11-diag), did not die (t176 to t178 and the launch checks t179 to t204), nor, by the
  trial notes' count, did about 120 earlier launches on the same ReSkate. Two readings of the SDK's source found no
  way
  for the parked bike to end the game, and the cause is not known. In that window the only thing the fix did that the
  beta before it did not was read the level's name on every tick. Since 2026-11-19 the parked bike makes no SDK call
  while no bike is parked: it reads the level's name only when a ride ends, when a Mount's model check holds its boxes
  or uses them, and while a bike is parked. In trials t205, t207 and t208 (2026-11-19; the trial copy counts the
  parked bike's own SDK calls) it made one call from the mod's load to the first ride's end (by the code, the Mount's
  model check reading the level's name), none while riding, and about one a tick while a bike lay there (its level
  read). The parked section of the tick cost was 0.002 to 0.003 ms while nothing was parked and while riding in t205
  to t208 (0.001 to 0.002 ms on the beta before the fix, t175; 0.004 to 0.006 ms at bd622e22, t176 and t177), and
  0.005 or 0.006 ms while a bike lay there. This does not show what the t174 death was. A second launch stopped at
  the same stage on 2026-11-19: t234, the 26th launch of a launch check of the next plugin (194a94b4, trial set c12;
  its last four launches were not run), whose log also ends at the start of the play level's load; the game then
  showed its own "DirectX Error" dialog (the swap chain's Present failed with E_ABORT) and exited with 0x80004004
  once the dialog was closed. The 25 launches before it reached the play level, as did 60 launches of the beta
  before the parked bike's fix (t239 to t298) and 60 more of that plugin (t299 to t358) straight after. So two
  launches of 181 that night stopped at the play level's load, both among the 120 with the parked bike's fix and
  none among the 61 of the beta before it; that difference is within chance for so few, and by the code the parked
  bike of that plugin makes no SDK call before a launch's first Mount. The cause is not known, and it is not shown
  to depend on the mod. Its parts are set as solid objects: as far as the trials show they
  have no physics bodies of their own, so the bike still collides with nothing, and the SDK does not search a solid
  object for bodies to make not solid (the parked parts made no such line in t176 to t178). For the riding bike's
  parts, which are set not solid, that search found and ghosted a body that was not theirs (trial t161, 2026-11-18).
  Banks and quarter pipes do not count as going over.
- If something does not finish, the HUD says what to do next, usually "That didn't finish. Hold LB and press A to
  ride again." In bike mode it says "That didn't finish. Press Y to ride again." On the first ride
  of a launch a few failures cannot be tried again, and the HUD then says "The bike is stuck: restart the game to
  ride again." The reason the mod stopped, in its own words, is in the ReSkate log and on the BMX page.
- A Mount pressed on foot after such a stop needs the rider standing on the ground with the game in front and in
  play. Pressed while the game has the rider down, the HUD says "Press A to get up, then hold LB and press A." (in
  bike mode, "Press A to get up, then press Y."); pressed in the air, or with the game not in front or not in play,
  it says "Stand still on the ground with menus closed, then hold LB and press A." An open menu is not itself what
  that check reads: where the game still counts as in play with one open, the Mount starts and the bike gets ready
  once the menu is closed. Nothing is used up, and the same Mount goes once the rider stands. Before, both said the
  bike was stuck and to restart the game, though nothing was. The game counts a rider hanging from a ledge as down
  too, where its own prompt is "A Climb"; A is the button there as well. When a Mount does say the bike is stuck, the
  log now has the reason on a line that starts "Mount cannot start:". The get-up line was seen in the game (trial
  t17, 2026-11-14: hanging from a planter ledge, then the next Mount accepted once standing). The stand-still line
  has constructed tests only and still needs a trial in the game.
- The first Mount of a launch that finds the rider in the air or knocked down after it was pressed, while the bike
  gets ready and before any bike is asked for, no longer leaves the bike stuck. The mod clears its own record, the
  HUD gives the get-up or stand-still line above, the log says "Mount cannot start: Rider is not standing ready",
  none of the launch's eight mounts is used, and the next Mount starts again as the launch's first. Pressing again
  while still down or in the air is refused the same way. A rider still standing who gets on the skateboard while
  the bike gets ready is given back the same way, with the log saying "Mount cannot start: Rider got on the
  skateboard while the bike got ready" and the HUD "Step off your skateboard with Y, then hold LB and press A." (in
  bike mode, "Press Y to get on the bike."); so is one the game counts a wipeout for meanwhile, with "Mount cannot
  start: Rider wiped out while the bike got ready" and "Stand still while the bike gets ready. Hold LB and press A
  again." (in bike mode, "Stand still while the bike gets ready. Press Y again."). Before, that Mount ended "Startup
  intent refused, cancelled or readiness lost" and every later Mount of that launch was told "The bike is stuck:
  restart the game to ride again." This was found by a reviewer's constructed cases (V10 and V13), not in a game
  trial, and the change has constructed tests only until it is tried in the game. Once the bike's runtime has been
  made, a rider leaving the ground still ends that Mount through the cleanup and, on the first ride of a launch,
  still leaves the bike stuck, as before. So do a level change, a record the mod did not write, a record that cannot
  be written or cleared (also with the rider standing ready, and also when clearing it answers anything instead of
  nothing), a Stop or an unload that comes while the mod is reading the game, and any other change of the rider's
  state or wipeout count while the bike gets ready (on the board with a wipeout counted too, or a count that goes
  down or cannot be read). Each of these has constructed tests only; the review of this change (2026-11-15) found
  the write, the clearing and the board as its constructed cases R1 to R3.
- A Mount stopped while the bike waits for the controls to be at rest, before any bike is made, no longer leaves
  the bike stuck, whatever stopped it: four seconds with a stick pushed or a button held, a menu opened, the
  controller unplugged and plugged back in. The rider goes back to the skateboard and the next Mount goes ahead.
  After the four seconds with a control still held the HUD says "Let go of the controls while the bike gets ready.
  Hold LB and press A again." (in bike mode, "Let go of the controls while the bike gets ready. Press Y again.").
  Before, every later Mount in that launch said the bike was stuck (trial t24, 2026-11-14; its log does not name
  what stopped that Mount, and the four seconds are inferred from its timing). A Mount stopped this way by a level
  change still leaves the next Mount refused in the new level, as before. Seen in the game once, in trial t41
  (2026-11-15, a pad trial with a trial copy of this mod): after a Mount chord whose LB the pad's script kept held,
  the Mount ended 4.0 s after the bike began waiting for the controls, the HUD gave the first of those lines, the
  rider was back on the skateboard 6.4 s later, and the next Mount rode. A menu, an unplugged controller, bike mode
  and a level change at that point have constructed tests only.
- A Mount whose bike was asked for but stopped before any bike was made no longer leaves the bike stuck: in the
  user's play session of 2026-11-16 the third Mount ended "spawn stopped; no retry" at 22:20:32 with no bike drawn
  (the log does not say why), the rider went back to the skateboard, and every later Mount said "The bike is stuck:
  restart the game to ride again." until the game was restarted, whereas now such a Mount gives the controller back,
  removes anything it drew, uses none of the launch's mounts and lets the next Mount ride, with the log naming why it
  stopped and the HUD saying "You moved while the bike got ready. Going back to the skateboard." when the rider had
  moved or turned since the ground was checked; this has constructed tests only and has not been tried in the game.
- A Mount whose check of the ground finds the ground reading differently from what it had just measured, before any
  bike is asked for, no longer leaves the bike stuck. The HUD says "The ground here won't do for the bike. Move to
  open ground, then hold LB and press A." (in bike mode, "The ground here won't do for the bike. Move to open ground,
  then press Y."), nothing is used up, and the next Mount checks the ground again from where the rider is. Seen
  failing in trial t53 (2026-11-15): the first Mount of the launch, on foot on a pavement beside a mailbox, two
  concrete blocks and a tree grate, logged entry=surveying at 11:23:04.301 and "Stopped: Survey floor changed;
  attempt ended." at 11:23:04.351, with nothing asked of ReSkate yet, and from 11:23:13.185 every Mount in that
  launch, standing in the same place, was told "The bike is stuck: restart the game to ride again." The log does not
  say which part of the ground read differently. Seen again and then fixed in the game, in pad trials with the rider
  placed by a trial helper on a pavement beside a mailbox (601.29, 199.90, 1104.52), the pad's script pressing
  Mount 3 and 9 s in, the helper moving the rider to the pavement by the spawn 14 s after the first press, and Mount
  pressed again there. In t58, a trial
  copy of the plugin before this change: "Stopped: Survey floor changed; attempt ended." and entry=blocked at
  12:29:30.092, then "The bike is stuck: restart the game to ride again." at 12:29:35.926 and, after the move, at
  12:29:50.925; no ride. In t59, the same with this change: "The ground here won't do for the bike. Move to open
  ground, then hold LB and press A." with entry=preflight_refused at 12:40:07.271 and 12:40:13.170 (the line is on
  screen beside the mailbox in chop-survey-03-008s.png), the move at 12:40:21.170, entry=riding at 12:40:29.507, and
  back on the skateboard at 12:40:45.171 after the Return. Not tried in the game: this on a later ride of the same
  launch, and bike mode's words for it. Failures that are faults rather than the spot (a clock read
  backwards, a rider position the game cannot give), still end that Mount and, on the first ride of a launch, still
  leave the bike stuck, as before.
- The first Mount of a launch pressed while the game is not in plain play no longer leaves the bike stuck: with the
  opening hub up, a menu open or another window in front, the bike waits to get ready, and the HUD says "Getting the
  bike ready once menus are closed." If that lasts 30 s, the HUD says "The bike can't get ready while a menu or
  loading screen is up or the game is in the background. Close menus, then hold LB and press A." (in bike mode, "...
  then press Y."). If ReSkate's body service does not answer ready in time (its 20 tries, or 30 s), it says "The bike
  wasn't ready in time. Hold LB and press A to try again." (in bike mode, "Press Y to try again."), or, when its last
  answer was the one that names multiplayer, "The game wasn't ready for the bike. Leave any online session, wait, then
  hold LB and press A." (in bike mode, "... wait, then press Y."; constructed tests only). ReSkate gives that answer in
  a multiplayer session or while joining a lobby, and also while a level request loads, while its game context is not
  ready, or when its own tick is late (read in its source, not seen in the game), so the line does not say the rider
  is online. A Mount whose
  check of the ground passed but then grew older than 45 s while it waited for a menu, the overlay or a held button
  says "The bike waited too long. Close menus and let go of the controls, then hold LB and press A." (in bike mode, "... then press Y.").
  Each time nothing is used up, the next Mount gets a fresh 30 s and a fresh check of the ground, and it rides as the
  launch's first. While the bike gets ready or waits to be asked for with the rider down, the HUD says "Press A to get
  up." Seen failing in game trial t61 (2026-11-15): the first Mount was pressed at 15:56:27.8 under the opening hub
  with the rider falling and then down, "Stopped: Preparation timed out; no mount was requested." came at
  15:56:57.8, and every later Mount, also once the rider stood, was told "The bike is stuck: restart the game to ride
  again." The log does not say which of the game's in-play facts was false. The change has constructed tests only
  until it is tried in the game. A later ride of the launch ends at the same points as before, and faults (ReSkate's
  prepare raising or refusing outright, focus or menu unreadable, the clock read backwards, a record the mod did not
  write) still end the first Mount and leave the bike stuck.
- A Mount pressed on the skateboard after a ride and a Return rides on one press when the rider is briefly in the
  air on the board as the step-off begins, before any Y: the step-off is asked for again once, by itself, and the log
  says "Step-off asked for again, once:". Before, that Mount ended "Stopped: Fresh target and equipment ACK required"
  and the next press rode (seen in game trials t60, t75 and t76, 2026-11-15). The rider was not hopped by the game:
  the Mount chord's own A pushed the skateboard, and the rider rolled off the raised pavement beside the trial spot, a
  drop of 0.31 to 0.38 m in the logged root position, in the air for 0.10 to 0.12 s about when the step-off's stock
  switch armed or began its baseline (the in-air reads are logged only after the Mount had stopped). In t70 and t74
  the rider started 0.4 m nearer the edge, the drop came inside the step-off's quiet and the first press rode; those
  two also differ in what came before (a Mount that stopped by itself 0.6 s after it began, with no ride and no
  Return) and in a longer quiet (1.55 to 1.57 s against 0.87 s), so the starting spot fits the result but is not shown
  to be what decided it. In game trial t83 (2026-11-15) one chord at the same spot rode
  6.2 s after the press with one Y pulse, after the log said "Step-off asked for again, once: the stock switch ended
  before its Y (its arm ended)". So the repeat after an arm that ended has been seen working in the game once; the
  repeat after a switch whose baseline changed has constructed tests only. A second drop, a rider off the board, a
  menu or another window still end that Mount as before. A controller lost while the repeat waits also ends it, with
  no Y reaching the game, in the tests: there the unplugged pad still reads neutral, so the repeat asks ReSkate for
  one pulse, which ReSkate refuses, where before the Mount had already ended and asked for none. What ReSkate does
  with a controller really unplugged in that wait is not verified. A step-off whose Y request ReSkate refuses as busy,
  seen once in game trial t141 (2026-11-16) where that Mount stopped with no Y sent, is now asked for again once in
  the same way, and if it is refused again the Mount goes back to the skateboard with no Y sent and the HUD says "The
  game was busy, so the bike didn't start." (constructed tests only; this has not run in the game).
- A Return that leaves the rider on foot right beside a kerb or another step gives them the board by placing them on
  it, on level ground about 1 m away, instead of asking for it with Y. The fault is from game trials t82 and t87
  (2026-11-15 and 16): the bike stopped on the road just past a 0.196 m kerb, the game answered the Return's Y by
  gliding the rider backward onto the kerb's top with no board, the next Ys only shuffled them, and after 16 s the
  mod stopped with the rider on foot. In t88 the rider, teleported on foot, got no board from Y at that spot facing away
  or on the kerb's edge, and got it 0.70 m from the kerb (2 of 2) and at the failing spot itself facing the kerb (7
  of 7). In t92 (2026-11-16), at that spot, a teleport with on_board=true sent with the rider on foot arrived about
  0.45 s later with the rider on the board, read 0.57 m from where it was sent and drawn back to 0.074 m from it about
  0.4 s after that; the rider then read a hop (state 200) and had rolled 3.6 m by 7.8 s. The same teleport onto the
  plaza landed 0.08 m off, at rest. One with on_board=false left the rider on foot, and teleports that leave the
  option out kept whichever was asked last, so the mod always sends on_board=true.
  Before its first Y a Return now finds the ground under the rider with a ray straight down through them, and
  casts 12 rays down round them at 0.60 m; every height in the look is measured from that ground. The rider's
  reported height is not the ground: in game trial t101 (2026-11-16) it read 0.950 m over the ground under the rider
  on foot, at three places, and 1.029 m on the board. The first version of this look (e7a3492a) took the reported
  height for the ground, so in trials t99 and t100 its rays stopped 0.45 m over the ground and every look, on the
  plaza and beside the kerb, said "the rays cannot say ... (0 level, 0 raised, 12 lower ...)", and the Return did
  what it did before: the board on the plaza, five Ys and the stop beside the kerb. Now, with no ground found under
  the rider, the look cannot say (a rider reading more than 1.00 m over it: see below). Level all round, or anything
  the rays cannot say, and the Return makes exactly the calls it made before, on the same ticks, on success and on
  failure (tested call by call against the previous version). Raised or lower ground beside level ground starts a
  search for a place 1.05 m away the rider could have reached themself in a straight line: ahead first (at t87's
  spot the place with the most room from the kerb, and the rider's own heading), then 45 degrees right and left, 90,
  135 and straight back. The centres of the eight are cast at once, and only those whose ground is level with the
  rider's are looked at. For each, the way: the ground every 0.15 m from the rider to it may step 0.25 m at most
  between neighbours (t101's kerb is 0.200 m; a barrier's foot, a wall or a hole is more), and seven level lines from
  the rider's own centre to it, 0.30 to 1.80 m up, are clear on the line and 0.125 m and 0.25 m either side of it (a
  body 0.50 m wide), so a fence, a post, a barrier or a vehicle however near the rider refuses every place behind
  it, and an opening narrower than 0.50 m is not gone through. Then the place: nothing over it lower than 2 m over its
  ground, 12 points 0.60 m round it level, and 24 level spokes out to those points, 1.0 m and 0.55 m up, the second
  turned half a step, clear. Then the ground under the board: 35 rays down, 7 along the heading the rider is placed
  with (0.84 m) by 5 across it (0.56 m), 0.14 m apart, and every step between neighbours must be within 0.03 m of the
  ground's own slope there, so the ground under the whole board is one plane (see below). The way, the place and the
  board take a tick each, 41, 37 and 35 rays (the first tick 21), under the SDK's 64, so a search ends within 25
  ticks (0.42 s). The rider is then placed there once, on the board, with no Y,
  at the place's x and z and their own height over its ground, and the Return ends as when a Y gives the board, once
  the game is done with the teleport and the rider has read the same way for 250 ms (6 s at most). The Return's
  measured placement is not sent after it. If the game leaves the rider on foot there, the Return asks with Y from
  where they stand, as before. When a Y is answered with the rider still on foot after the whole switch, a look made
  while it settled may place the rider in place of the next Y, once a Return, at no cost in tries. With nowhere to
  place the rider, the five Ys and the stop are as before, and the stop's HUD says "The game wouldn't give the board
  here. Walk to open ground, then press Y for your board." (in bike mode, "... then press Y to ride."). A
  Recover's Return makes no look, and asks with Y as before.
  A rider reading more than 1.00 m over the ground under them (the ground under them lower than their feet) is not
  standing on level ground, and is no longer asked with Y there; one reading under 0.90 m still cannot say, as
  before. In trial t119 (on a kerb's very edge, 1.150 m) the game kept the rider on foot after that Y and moved them
  0.36 m onto the kerb's top, and the rider was placed 7.9 s after the get-off. In t126 (1.014 m) the Y ended in a
  fall, a second Y 18 s later with no look before it ran to the settle's deadline, and 66 s after the get-off the mod
  read the rider on the board, which came by the game's own doing; they read on foot again 40 s later, after the pad
  script's next presses. Trial t139 then measured t126's place with rays from an idle mod: the rider read 1.014 m
  there too, standing on a pavement about 0.064 m over the ground under their root, concrete barriers ahead and to
  one side (tops 0.76 to 0.88 m), a parked truck beyond them, and from 157.5 to 315 degrees a road with lane markings
  within 0.018 m of the ground under the root (at 135 degrees it is still the pavement). Now the search starts at
  once, from where the rider stands (their reported height less 0.950 m): the places 1.05 m and 1.65 m away whose
  ground is within 0.08 m of where they stand come first, nearest first, then those within 0.08 m of the ground under
  the root; each is taken at the level it is nearer, so t139's road is the ground under the root, not the rider's own
  level, and is looked at second. The way, the place and the board are judged as above, from that level, in at most
  49 ticks (0.82 s), 45 rays a tick at most, and the rider is placed at the place's ground and 0.950 m. After any Y
  that ends without the board (kept on foot, a fall, the deadline with the rider down), once the rider stands on foot
  again a look is made from where they stand and may place them in place of the next Y, unless the last look from
  that spot said level or found nowhere, or the look made while that Y settled was made from there; after the fifth Y
  a rider still down gets the stop at once, as before (the previous version could wait 3 minutes for them to stand).
  On level ground every Y, stop and teleport is still the previous version's, tested call by call. With nowhere found
  the Ys and the stop are as before, with the HUD line above.
  In the game (round 5, trials t140 to t145 on 2026-11-16, version 91581423): beside t101's kerb (t140, t143 and t144)
  the rider was placed at t101's place ahead and read on the board 0.080 m from it, 0.50 s after the send; on the
  kerb's very edge (t141, 1.150 m) they were placed on the pavement 1.05 m away at 135 degrees, 0.40 s after the send.
  At t126's spot (t142 and t145) the seven places on the pavement were refused and the road 1.05 m away at -45
  degrees taken; the rider read on the board there and 0.07 s later in state 402, the game's stall, with the board
  across the lip of a low kerb (the t142 screenshot), and the Return waited on them, in t145 for the 37 s to the
  trial's end. Trial t146 then cast a grid of rays down at that place: a lip 0.058 to 0.063 m high runs slantwise
  through it, 0.45 m ahead of its centre on the board's line, which the ring's points 0.60 m out (within 0.08 m of the
  place) did not catch; off the lip the ground there departs from a plane by 0.001 m. So now (round 6) the place must
  be flat under the whole board, as above: 0.03 m is half the lowest lip t146 measured and 30 times what ordinary
  ground there departs from a plane. A plane passes whatever its slope; the slope a place may have is still the
  ring's, 0.08 m in 0.60 m (about 7.6 degrees). In a world the tests build from t146's grids and t139's rays at t142's
  spot, 91581423 takes -45 degrees as t142 did, and this version refuses it for the lip and places the rider on the
  road 1.05 m away at -90 degrees. A bollard 0.30 to 0.54 m tall under the board, which round 5's review found the
  rider placed over, is refused too. And a rider read steadily in state 402 (for 250 ms over three reads), not
  ragdolled and not in the air, is on the board: the Return ends on the skateboard with "Return: the rider is on the
  board, held in a stall (state 402, ...)" in the log, after a placement or a Y; a Y whose board came with the rider
  in the stall goes on without the measured placement behind it ("Return placement skipped: the rider is held in a
  stall on the board (state 402)."). A stall of less than that, then 100 or 504, goes on as either. A Mount pressed
  while the rider is still in the stall tells "Get on your skateboard, then hold LB and press A." (in bike mode,
  "Press Y to ride again."), as for any rider not read on the board. Round 6 has not been tried in the game.
  What the game has shown before: in t101, with the mod idle and rays cast by hand at t87's spot, the ring read the
  road at 7 of its 12 points and the kerb's top, 0.200 m higher, at the 5 behind the rider; the places ahead and 45
  degrees either side had all of their ring on the road; and one teleport with on_board=true sent by hand to the place
  ahead, at the rider's own reported height, read the rider on the board 0.27 s later, 0.08 m from it, at rest, and
  still there 12 s later (one of one).
  Known limits: the rays use the camera preset, which does not see people (character proxies), so someone standing at
  the place is not seen. Moving traffic is not looked at: it is seen only where it was when its ray was cast. Thin
  bars and rail railings have not been measured. A low thing that fits between four of the board's rays (0.14 m
  apart: a post or kerb stone up to 0.12 m wide, a round thing up to 0.198 m across), or between a place's ring
  points, and is under 0.55 m tall can still be missed, and the board is then placed over it (found by review in
  constructed worlds, not seen in the game). A pavement narrower than the board puts the rider
  on the road beside the kerb, not on the pavement. How a rider held in a stall rolls on is not known: in t145 the
  left stick and A did not end it. Water at the rider's height is not told from ground. The look also starts beside a
  bench or a ledge 8 to 45 cm high, not only a kerb. The SDK cannot withdraw a queued teleport, so a Cancel or unload
  while the placement is queued still lets the game carry it out; nothing of the mod acts on its arrival.
- On the skateboard, LB + A no longer pushes the board before the Mount. In game trials t76, t83 and t85 (2026-11-15
  and 16, LB, then A 240 ms later) the game took the chord's A as its push, and the rider rolled off at up to about
  5 m/s and dropped off the raised pavement. In t83 and t85 the rider was 11 m away in the road when the step-off's Y
  came about 2.5 s after the chord (in t85 the ride that followed ended there: "rider was knocked down"). In t76 the
  first chord's step-off sent no Y ("Stopped: Fresh target and equipment ACK required") while the board rolled on,
  34.5 m in the 8 s to the second chord, whose step-off's Y came 1.73 s after it. Now, while a Mount from the board
  could start (the mod idle, the next ride starting on the board, the rider standing on it, the game in front with no
  menu), holding LB keeps A from the game, so the chord's A starts the Mount and nothing else. A stays kept while the
  step-off waits with the rider standing still on the board, so a second A there does not push either, and goes back
  for the step-off's own Y, or once the rider moves, touches another control, or the attempt moves on. Holding LB on
  the board there, A does nothing in the game until LB is let go, also with Mount moved to another combo in Binds,
  which the mod cannot read; with LB not held nothing changes, in or out of bike mode. With LB still held after the
  Mount bind has fired (a chord that was refused, or LB held through the ReSkate overlay or a switch of windows), a
  second A is neither a push nor a Mount: ReSkate fires a bind again only once all its buttons have been let go, so
  let go of LB and press the chord again. A menu or the ReSkate overlay opening with A held keeps A from the game
  until A is let go, so the menu is not handed a press. Switching windows is different: ReSkate reads no controller
  while the game is not in front, so A goes back to the game at once, also while held, and a chord held through a
  switch of windows can still push the board once; the repeat above is there for that. Still pushed: LB and A
  pressed within the same frame, and a controller ReSkate does not read through XInput (a PlayStation pad without
  Steam Input); the repeat above stays for those. The log says "A kept from the game for the Mount.", "The chord's A
  was pressed and kept from the game." and "A given back to the game." Seen in game trial t91 (2026-11-16, the pad
  trial at the same spot, bike mode off): three Mounts from the board after a ride and a Return, with LB 240, 40 and
  20 ms ahead of A. Each time "A kept" came 250, 50 and 34 ms before the chord, "A given back" 0.83 s after it, the
  step-off's Y 1.72 to 1.73 s after it with no second ask, and the ride 5.4 to 5.5 s after it, and the rider stood
  within 0.13 m of where the chord found them until the ride began, the step down off the board included. LB held
  alone on the board for 2.5 s kept A and gave it back, and the rider did not move: in skate. LB on the board turns
  the D-pad wheel from its four usual entries to four emotes while it is held, and shows nothing for A. A alone on the
  board afterwards was not kept and still pushed: the rider rolled away at about 4 m/s. LB and A in the same
  controller sample, a controller not read through XInput, switching windows and menus have constructed tests only
  (`Test/y_button_tests.lua`).
- A slower bump into something just stops the bike, and it has no reverse. Stopped against a wall, hop with the left
  stick across, pushed as you pop or held across first: one hop turns the bike round, and it rides away.
- Rolling backward, after a 180 or rolling back off a ramp, the bars steer the wheel that trails, A slows the roll
  and then rides forward, and B stops the bike. The cranks turn backward with the rear wheel, as on a freewheel. A
  180 hop with the stick across brings the rider round to riding forward, lined up within a quarter of a degree at
  1.5 to 7.5 m/s in the tests.
- Up or down a hill of up to 15 percent the full lock 180 lands as on the flat, within 0.3 degrees, and hopped off a
  0.3 to 1.5 m ledge at 2 to 7 m/s, popped a tenth of a second before the edge with the stick pushed at the pop, it
  lands the 180 within half a degree. Slower, there is a band of pops where the front wheel, swung back by the turn,
  comes down on the top just short of the edge as the hop comes back to the ledge's height: popped a twentieth to a
  fifth of a second before the edge at 1.7 to 2.4 m/s, the later the pop the faster. The wheel rays see the drop only
  about 120 degrees round, too late for the rider to change the turn. Over 595 pops and speeds in the tests (0.3 to
  2 m ledges, 1.5 to 5 m/s, a twentieth to a fifth of a second early), off 0.3 to 1 m the bike stays up but lands
  leaning more than with no stick on 38 (at most 14.5, 27 and 46.5 degrees more off 0.3, 0.5 and 1 m); off 1.5 m it
  falls on 4 where no stick rides and leans more on 8, and off 2 m it falls on 6 and leans more on 2. Off 1.5 m 14 of
  the 119 fall with no stick, and the 180 rides all 14; before the bike stopped braking a wheel it is already tipping
  over, 36 fell there with no stick and the 180 fell on 10 more. Unbraked, some hops that ride either way come down
  harder: with no stick, hopped a fortieth of a second before the lip of a 40 degree, 0.5 m kicker at 3 m/s the bike
  tilts to 39.5 degrees after landing where it tilted 26, and hopped up the 80 degree quarter pipe below at 6.5 m/s to
  73.8 where 62.3. Popped every hundredth of a second from 0.04 to 0.22 s early off 1.5 m at 1.7 to 2.4 m/s, 285 pops,
  the 180 falls on 19 where no stick rides (47 before) and leans more on 33, and with no stick 64 fall (124 before);
  the 180 rides all 64. Hopping up onto a box the ground comes back sooner than the rider expects: popped 0.3 s before
  the box and pushed at the pop, at 3 to 7 m/s full lock lands 178 to 178.5 degrees round onto a 15 cm box, 164.5 to
  171 onto a 25 cm one and 151 to 169 onto a 35 cm one, and the bike stays up. Pushed earlier or later the angles
  differ, and over the 1652 rides of the wider set above onto 10 to 35 cm boxes none falls. Off a kicker, hopped a
  tenth of a second before the nose reaches the lip, full lock lands the 180, 174 to 184 degrees round, off 63 of 72
  kickers in the tests (15 to 40 degrees, 0.3 and 0.5 m, 3 to 7.5 m/s). Off a 25 degree, 0.3 m one at 6 m/s the flight
  is too short for a 180 and the rider holds the line, landing within 2 degrees of straight. On the other 8, 20 to 30
  degree kickers at 3 to 7 m/s, the bike is bouncing off the face at its foot as R3 is pressed, and the hop does not
  go off. Five ride on up and off the lip as they would without a hop, the stick only steering, and land 13.6 to 25.4
  degrees off their line, where with no stick they land straight; three, at 3 and 4 m/s, stall on the face on the back
  wheel and roll back down. None falls. Hopped a twentieth of a second before the lip, 55 land the 180 lined up (170.5
  to 184 round) and 3 with the air for it a lined up 360 (356.5 to 360 round). On the other 14 the hop does not go
  off: off 7 of the 20 and 25 degree ones the stick steers and the bike lands 15.2 to 25.8 degrees off its line, off a
  30 and a 35 degree one the steep face arms the turn and the rider holds the line within 2 degrees, and 5 at 3 and
  4 m/s stall on the face. None falls. Ridden off a 30 or 35 degree kicker at 7 m/s, or a 35 degree, 0.3 m one at
  6 m/s, without a hop the stick turns the bike as well, and it lands the 180, 178 to 190 degrees round; at the other
  speeds tested it only steers. Full lock held without a hop from a twentieth or a tenth of a second before the lip of
  a 30 to 40 degree kicker, 48 rides at 5 to 7.5 m/s, throws the bike over on 3 where with no stick it rides, off a 35
  or 40 degree one at 7.5 m/s, as it did before there was an air turn.
- Off a quarter pipe the rider cannot see the wall coming back: the wheel rays look straight down, and how soon the
  wall comes back depends on how it curves above the bike. So the rider only starts a 180 off a wall that promises the
  air for one. In the tests (an 80 degree quarter pipe with a 2 m transition) at 4 to 5.5 m/s the bike is in the air
  0.37 to 0.70 s and the stick does not start a 180: held or let go anywhere, the bike lands fakie and rides back down
  at 3.6 to 5.1 m/s, as with no stick. Started on more of what the wall seemed to give, 180s at 4 and 4.5 m/s off 1.5
  and 2 m transitions landed 7 to 26 degrees short still turning, and fell. At 6 and 6.5 m/s the 180 lines up wherever
  the stick is let go, 90 to 160 degrees round, or held on, and rides down the wall forward at about 5.5 m/s. At 7
  m/s the bike is back on the wall too soon to turn. At 7.5 m/s the 180 lines up as well, but the bike comes down nose
  first 78 degrees onto the 80 degree wall and goes over, where with no stick it lands fakie and rides down. The test
  world cannot show whether that 180 rides away: it has no collision with the wall, only the wheel rays, and the mod's
  wheel rays look straight down in the game too. In the test the bike lands on its front wheel with the back wheel's
  tyre already 10 cm into the wall, and that wheel's ray, straight down from the hub, finds the wall 0.64 m below it,
  out of its reach. Nothing holds the back wheel out: it sinks on into the wall, its hub through the face a fifth of a
  second later, and the bike goes over backward. The turn itself does not tip it: a bike swung round by hand at the
  top of the same flight, with no turn at all, goes over the same way coming down 77.6 degrees or more nose first, and
  rides away at 76.5 or less. Whether the game's collision holds the wheel out of the wall is for a game trial. Over
  336 quarter pipe rides in the tests (1.5, 2 and 3 m transitions to 60 to 90 degrees, 3.5 to 6.5 m/s), none of the
  168 hops popped as the bike slows to 1.2 m/s pitched up past 35 degrees, with the stick held or let go at 140
  degrees, falls that does not fall when hopped with no stick. Of the 84 rides up without a hop with the stick held
  from there, one falls that rides with no stick, up a 1.5 m transition to 70 degrees at 5 m/s, where the air turn
  never arms and the bike went over the same way before there was an air turn. Popped lower on the wall, as soon as
  the bike is pitched up 35 degrees, 29 of 84 hops fall with no stick, and with the stick held 9 fall where with no
  stick they ride, and let go at 140 degrees 8, at 4.5 to 6.5 m/s off 1.5, 2 and 3 m transitions, coming down 1 to 272
  degrees round. The shipped bike (9bc70eb1), which has no air turn, has 9 such falls there either way, 4 of the 9
  held and 3 of the 8 let go on the same rides. Ridden up without a hop with the stick held from that pitch, one of 84
  falls that rides with no stick and rode before there was an air turn: up a 2 m transition to 70 degrees at 6.5 m/s,
  on its back wheel high on the wall, the rider leans the bike for the yaw it has rather than for the bars, it starts
  back down leaning 12 degrees where before it leaned 6, and goes over. None of this is checked in the game yet.
- What the tests still show going worse in the air, none of it checked in the game. A carve held through the landing
  off a kicker can lean the bike more than on the shipped bike. Of the 31,969 stick-steer rides in the tests (the 7448
  and 16,933 above, 7000 let go soon after the pop and 588 onto 35 cm boxes), 29 lean more in the first second after
  the landing, by more than 5 degrees, than the same ride on the shipped bike, than the same stick carves at on the
  flat at that speed and than on 777a1a1d: off 20 to 35 degree kickers at 2 to 7.5 m/s with 0.6 to 1 of the stick, 23
  of them held on past the landing, up to 40.3 degrees. Over the rest of the ride, with the stick held on and the bike
  carving round, 65 do, up to 58.1 degrees, 22 of them carving off 10 to 35 cm boxes. None of them falls. Counted
  against 777a1a1d and the shipped bike alone, 75 lean more in the first second and 87 over the rest of the ride. It
  is mostly not the bars. Held on, the bike leans for the turn it carves, where the shipped bike lags behind it: off a
  25 degree, 0.3 m kicker at 7 m/s with 0.8 of the stick it rolls 34 degrees in the first second, where that turn at
  6.4 m/s needs 30.9, and the shipped bike rolls 24.3 then and 31.3 later. Let go, the lean the landing left comes off
  as the shipped bike's ground law takes it off, as it does after a carve let go on the flat. The most in the first
  second, off a 35 degree kicker at 4 m/s, is the bike's pitch more than its lean: its back wheel comes down on the
  lip, which kicks the nose down on 777a1a1d and on the shipped bike and not here. 24 of the 29 and 57 of the 65 lean
  as they did on 458246a7, within 5 degrees, before the bars were kept straight after every landing on the line; the
  other 5 in the first second, off 25 degree, 0.3 m kickers at 6 to 7.5 m/s with 0.75 or 0.8 of the stick, lean 5.5 to
  8.4 degrees more than then. Six of the 65 are 180s with 0.9 or all of the stick held on for the rest of the ride,
  which steers again half a second after the landing: four onto 10 and 15 cm boxes at 6 and 7 m/s carve away backward
  leaning 32.1 to 33.2 degrees, where full lock carving forward off the 10 cm box at 7 m/s leans 27.7 to 30, and two,
  at full lock, stall at 3 m/s on the face of a 20 and a 30 degree, 0.5 m kicker and roll back down it on the back
  wheel, nose up, where the bars back on full lock pivot the bike round on that wheel: tilted 53.8 and 52.2 degrees at
  most, 48.8 and 50 of it pitch. Off 1.5 and 2 m ledges at a walk, 1.9 to 2.4 m/s, a full lock 180 popped 0.07 to
  0.22 s before the edge can go over where the same hop with no stick rides: on 4 of 119 pops off 1.5 m, 6 of 119 off
  2 m and 19 of 285 in a finer grid off 1.5 m. Off 0.3 to 1 m it stays up but can land leaning up to 46.5 degrees more
  than with no stick (the ledges above). Hopped low on a quarter pipe the stick makes some hops fall that ride with no
  stick, as it does on the shipped bike (above). The stick-steer falls left off kickers, 6 of the 7448 rides and 20 of
  the 16,933 above and 15 of 7000 more with 0.45 to 1 of the stick let go 4 to 32 steps after the pop, all fall the
  same way on the shipped bike. And full lock popped three fortieths of a second before a 20 degree, 0.5 m kicker at
  3 m/s lands the 180, 179.6 degrees round, but its front wheel comes down on the lip with the back wheel beyond it,
  and the bike sits across the lip nose up, tilted 30.7 degrees. The test world has no collision with the kicker, only
  the wheel rays: as the bike rolls on back over the lip the back wheel goes through it and on under the ground, and
  the bike rides on its front wheel. 458246a7 landed that hop 180.6 degrees round, tilted 2. What the game's collision
  does there is for a game trial.
- A nose manual rides over small bumps and kerb ramps. With the stick past about half way, a steep kerb face or a
  bump of about 12 cm often throws it over the bars below about 3 m/s and can still do it at 5 m/s, and so can a
  pothole or dip of 6 to 10 cm met at 2.5 to 3 m/s. Held low, with the stick a little forward, it rides a 12 cm bump
  at a jog, and on two wheels or in a manual the same kerb face just stops the bike.
  Carved at full lock, a bump of about 8 cm met at 4 to 6.5 m/s can swing the back of the bike right round, and now
  and then throws it over; carved at full lock down a steep hill, a 5 cm bump met faster than about 7.5 m/s can too.
  The rider is drawn with the hips forward over the bars as far as the physics shifts the weight, once the cranks
  have come level. Until then, with a pedal high in front, the hips go up over the bars instead, so the knees clear
  them.
- Riding into a parked car stops the bike at the bumper, in a nose manual too: the back wheel comes down with the
  front tyre at the bumper. Faster than about 4 m/s it is a crash, over the bars.
- The bike's body now stops at traffic, and at whatever else the game's camera treats as solid, instead of rolling
  through it. Before, it collided with the static world alone, and in trial t29 it rode through a pickup truck that
  stopped the rider, which ended the ride as the rider coming off. It needs a ReSkate whose
  `reskate.world.physics.limits` lists the `"camera"` collision preset (the runtime with `world.physics.collide`,
  f2cb89db, or 5fa1e060 after it, which makes that permission need `world.physics` and rates it red; an older one
  refuses to load the mod), and on one whose `limits` does not list it the body is made as
  before. A car can still knock the rider off: the rider's own collision is the game's, and in trials t25 to t27,
  before the preset, a passing car pushed the rider off a standing bike or knocked the rider down. Seen in the game with a hand-patched trial copy of the mod on that runtime (t37): at 4.2 m/s
  the bike stopped against the rear of a parked sedan in about a second with the rider still on, and the next press
  of A rode on round it. Then in t41 to t46 (2026-11-15, pad trials with trial copies of this mod on the runtime
  built from f2cb89db, DLL sha256 9f02f206) the mod loaded with `world.physics.collide` and asked for the preset at every create. In t45
  the bike, pedalled from a standstill, rode into a standing traffic car at about 4 m/s and the ride ended "hit
  something at 4.3 m/s", the rider coming off. In t46 (times are the log's, 07:35) the rays found a vehicle shape
  4.9 m off at 16.7 s, 5.7 s after the mount, and 1.0 to 1.1 m off at 23.0 s. Pedalled, the bike went 0.83 m toward
  it and stopped at 25.3 s, and at 27.0 s the rays had vehicle shapes 0.1 and 0.2 m off. It stood there, moving 4 cm
  apart from two hops in place, until 30.3 s, about 5 s. From about 31.0 s it was moved, nearly the opposite way to
  the 0.83 m it had been pedalled, with the rider still on: at 1.5 to 2.8 m/s from 31.3 to 36.3 s (0.36 m/s at
  35.0 s), then from 1.55 m/s to 9.78 m/s at 39.0 s, faster than the bike's pedalled top speed of 7.7 m/s. The log
  does not record the pad; by the pad's script, lined up on the first hop, A (pedal) was held only from about 34.6 to
  35.9 s between 27.0 and 40.0 s, so by that script nothing pedalled the bike from 31.0 to 34.6 s or from 35.9 to
  40.0 s. Every ray sample the log kept from 27.0 to 40.0 s (27.0, 31.0, 35.0, 36.4, 37.0, 39.0,
  39.4 and 40.0 s) found vehicle shapes within 0.6 m; at 40.4 s the nearest was 1.4 m and at 43.0 s there was none.
  The bike went 33 m between 27.0 and 40.0 s. The log cannot say whether those shapes were one vehicle. The ride went
  on and ended at the Return. Of the eight air tricks the pad asked for in that ride five were caught. In that span
  from 27.0 to 40.0 s six of the eight hops were made: the three not caught (One Hander Left at 31.5 s and both
  Tailwhips, 36.5 and 38.5 s, named by the pad's script) and three that were caught (both Barspins, 27.5 and 29.5 s,
  and One Hander Right, 33.5 s). In t42 a traffic car
  drove into the standing bike and the rider was knocked down, as before the preset. In t41 and t43 the bike crashed
  into things the rays did not class as traffic, at 4.3 and 6.7 m/s. A runtime DLL with sha256 b6111083, given in
  the trial notes as built from 5fa1e060, first ran in the game in t52: the plugin loaded with
  `world.physics.collide`, and every ride from t52 to t59 logged TRIAL_COLLIDE preset=camera at its create. Not
  seen in the game: the bike pushing a car about, and the preset against anything but traffic and the scenery of
  those rides.
- Traffic, as pad trials on one PC on 2026-11-15 found it, with trial copies of the mod whose log has the bike's ray
  samples and the collision category of what each ray met (0x40003EF0 is a traffic vehicle). A car reaching a riding
  bike has knocked the rider down: in t39 (see The score HUD), and in t51, where a car is in the frame behind the bike
  in chop-alltricks2-19-036s.png, the rider is down against a taxi in 20-038s.png and the ride ended "rider was
  knocked down" 31.3 s after it started. In t46 the bike was moved along with the rider still on while the rays met
  vehicle shapes within 0.6 m (the item above). In t54, standing 2.3 s after the mount with nothing pressed by the pad's script, the rays met vehicle shapes
  0.1 m from the bike at 11:33:45.689; the rider was moved off it, 0.13 m from it at 11:33:45.721 and 3.2 m at
  11:33:46.821, the bike was moved too, at up to about 3.0 m/s, a truck's mirror is right behind the bike in
  chop-alltricks2-03-008s.png, and the ride ended "rider came off the bike" 3.5 s after it started. In t55 the rays
  met vehicle shapes 0.0 and 0.9 m off at 11:43:50.707 and the ride ended "hit something at 4.2 m/s" 0.9 s later,
  11.2 s in. In t55 and t56 the rider, placed on a spot in the street by a trial helper, was 22 m and 33 m from it when the
  bike was made, in t56 after a first Mount was refused; the log does not say what moved them. t56's ride ended "rider
  was knocked down": that is the stop its state line gives at 11:53:23.333; the line saying so when it happened is not
  in the log, the ride's last pose line is at 11:53:17.966, and the log went over its 50 lines a second twice from
  11:53:17 on. In t47, standing in the road at a junction with a pickup's front beside the rider
  (chop-mountpose-04-011s.png), Mounts were refused (entry=preflight_refused at 08:30:01.669 and 08:31:10.103) and the
  HUD said "Something is too close to the bike. Step away from it and try again." On the pavement by the spawn point
  traffic did not reach the bike: in t57 (33 s riding, hops from a standstill) the first ray sample, 0.3 s into the
  ride, met a vehicle shape 4.6 m off and the six kept after it met none, and in t59 (11 s) none of the three samples
  met one. The ray samples are mostly four seconds apart and some are missing where a second went over the log's cap,
  so a car between samples would not show. Not tried on purpose: riding along a street in traffic, and a car meeting a
  riding bike from the side or head on.
- Obstacle braking uses the bike's speed relative to the measured surface. An object moving away at the bike's
  speed does not brake it as if it were parked, and a moving object cannot leave a stationary bumper hold behind.
  These cases have constructed tests; moving-object contact still needs an in-game trial. The forward checks do
  not cover every object approaching from the side or behind.
- An ordinary hop landing keeps its impact recovery while the tyres settle on a bank. Taking load for the first
  time no longer drops that recovery on the next step. Constructed landings settle on banks up to 31.45 degrees;
  this change still needs an in-game landing trial. Manual and nose-manual bump responses keep their own rules.
- Ordinary balance follows gravity and the corner without also commanding the bank's unrelated roll rate. This reduces
  rocking across changing banks while retaining road pitch and the tyre camber limit. The spring and damping
  strength are unchanged. The correction has constructed settling checks and still needs an in-game feel trial.
- Mounting checks the current spot, including slopes up to 35 degrees and uneven ground such as curb edges.
  A long, narrow platform can be considered when its length supports both wheels; a measured drop beside it alone
  no longer requires a broad clearing of level ground. The mod still checks support across the bike and clear space
  around it, then takes seven fresh measurements to settle both wheels before creating the body. The checked
  collision shapes for the tilted bike and rider, plus both full wheels, must fit within a 1.25 m horizontal
  radius around the original mount spot.
  Missing or unreadable support, raised ground too close to the bike, a solid obstruction, a large drop under a
  wheel or supports that cannot settle still refuse the mount. Follow the HUD before trying again. Walls, empty
  air and every possible stair or ledge are not mounting surfaces. These are finite measurements of support and room,
  not a complete collision-volume sweep. Long/narrow-platform mounts and the expanded slope range still need
  in-game controller trials; this does not qualify mounting anywhere.
- The mod draws no score of its own. The bike's tricks show in the game's score HUD, display only: they never count
  toward the game's points (see The score HUD).

## Tests

`Test/` holds the Lua suites and `Test/two_cycle_tests.json` lists them. See `Test/README.md`.

The surface-aware hop is independently adapted from the standalone bike research, without a handling parity
claim. It uses two fresh, agreeing supporting wheel normals; stale or conflicting support keeps the vertical hop.

## Rebuilding the bike

In the source, `bike/` holds the bike's own data: the lightened model and its atlas. The native pack is built from
it and the game's own files when the mod is packaged (`assets/models/bmx/build_bike_pack.py`), because the pack's
indexes and shader tables come from the game and are not kept in the repository. `bike/README.md` says how to
rebuild the pack, and the data itself from the model.
