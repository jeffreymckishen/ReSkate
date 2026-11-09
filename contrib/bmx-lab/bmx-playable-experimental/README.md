# BMX beta

Ride a BMX in skate. It is a plugin mod: the bike's physics, the rider's pose, hops and tricks are all Luau on
ReSkate's general plugin APIs.

The bike comes with it. The mod folder holds the plugin and the bike's own native pack (`layout.toc`,
`.reskate-studio-patch`, `BMX-NATIVE.txt` and `Win32`), so there is nothing else to install. It needs a ReSkate build
with the session follow API, body reuse (`world.physics.reuse`) and the score line in the game's HUD (`hud.score`,
`reskate.hud.score_line`): an older one refuses to load it. The bike is "BMX (Free)" by Ermakov, CC BY 4.0: see
`CREDITS.md`.

## Multiplayer peer visuals: experimental candidate

This branch adds an optional **Nearby multiplayer bikes (experimental)** toggle, off at each plugin load.
It has not been built or qualified in a game session. The two new constructed Luau suites pass 58 cases and
4,730 assertions; that is not a native or plugin-Host result. `EXPERIMENTAL_ADMITTED=false` and
`SESSION_RENEWABLE=false` remain closed; this source change does not activate the bike or qualify multiplayer riding.
The candidate matrix registers the new module and suites alongside every existing suite. Its source/count pins are
refreshed only from a passing complete run; the native pins remain unchanged.

The candidate additionally requires the owned-body multiplayer opt-in API from SDK commit `4a76e838` and the
unbuilt message-context API source in `api-message-context`. Its explicit permissions are
`world.physics.multiplayer`, `session.read`, `session.skaters` and `net.session`, alongside the existing permissions.
Public ReSkate builds without these APIs cannot load or validate this candidate.

After a complete accepted local visual update, the mod may share its measured visual root, unit rotation and ten
bike articulation fields. A complete accepted parked drawing is shared at its actual retained or settled pose,
including after a fall. The receiver reconstructs the same eight attributed bike parts with `solid=false`.
Messages carry no player identity, native handles, rider pose, input, leases, points, progression or authority.
The native multiplayer pose transport continues to own the rider's presentation.

At most three nearby current peers use entity IDs 17–40; riding IDs 1–8 and parked IDs 9–16 are never cleared by
this module. Individual removals run on departure, context/world changes, stale or unavailable evidence,
disable and unload. A failed removal remains owed for retry. Current authenticated SDK membership and native roots
aged at most 250 ms are required; without them the mod withholds the drawing. Bikes must be within 96 m of the
local player, and within 12 m of their sender while riding or 64 m while parked. Parked bikes therefore stop
appearing when their sender walks far away. A missing visual packet expires after 750 ms.
The viewer ranks an already accepted parked bike by its stationary bike position, so its owner walking away does
not move it or immediately drop it from the nearby budget. Discovery includes fresh owners out to 160 m, while
their bike must still pass the 96 m viewer and 64 m owner bounds. The sender likewise selects at most three refresh
recipients near its accepted parked position, rather than moving that refresh radius with the owner's avatar.

The fixed 96-byte binary version-one packet contains a header, mode (hidden/riding/parked), sender ordering stamp,
root (three floats), quaternion (four), ten articulation floats and three accepted angular-rate estimates.
The stamp orders one authenticated connection's packets; it is neither identity nor a clock comparable between PCs.
The receiver checks the SDK envelope's receiver-local context and current connection tokens by equality only.
It does not parse those tokens or take identity from payload bytes. Context changes also retire the ordering history;
temporarily missing roots keep that history so an expired packet cannot revive when evidence returns.
Already-in-flight packets remain subject to the SDK's documented transport limitation.

Sends are capped at 10 Hz to three current SDK player tables, pinning their connection/context: at most 30 messages
and 3,300 bytes per second including the 14-byte SDK envelope. The receiver retains at most three bikes, blends
short quaternion/articulation arcs, and uses accepted high-rate wheel/crank phase changes to reduce wheel reversal
aliasing. Those rate estimates affect drawing only. Packet values are checked for exact length/version, finite
numbers, coordinate bounds, unit quaternion and bounded articulation/rates before any entity call.
The rate estimate remains ambiguous when a wheel advances more than half a turn between accepted local samples;
the physics model's extreme wheel-speed bound can reach that case. Fast-wheel appearance still needs qualification.

The mounted board currently uses `board.hide(2,{others=false})`. Other players may therefore still see the sender's
skateboard along with the peer bike. The SDK supports hiding the local sender's outbound board with `others=true`;
this candidate leaves that separate presentation choice unchanged and never changes remote boards.

The new suites cover the protocol, current membership/context, freshness/expiry, quotas, isolated entity ownership,
actual rig transforms, interpolation and accepted-output publication over constructed SDK services. Full-matrix
results and source hashes are retained separately from the earlier source-only freeze. Before release, verify the
complete matrix and combined SDK dependencies, build cleanly, then qualify two actual peers, fall/park/return,
reconnect, same-map reload, travel, removal/streaming refusal and outbound board visibility in a bounded game trial.

An older separate `BMX_Prototype` pack is no longer needed. Remove it from `Mods`, or turn it off: both add the same
bike, and whichever is higher in the mod list supplies it, so an old copy can stand in for this mod's bike. The mod
refuses a bike whose wheels are not authored about their own hubs and says so.

Do not turn this mod on together with the ReSkate FPV Drone mod. The bike is built on the drone's template and uses
its frame texture's names, so with both on, one of them is drawn with the other's texture.

## Playing

Put this folder in `Mods`, start the game and turn the plugin on when it asks. The bike's model loads with the
game's data, so a mod turned on while the game runs needs APPLY TO LOAD in the modding menu, or a restart, before
the bike can spawn; until then the mod says the bike's model is not loaded.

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
Touch down on the wheels with neutral controls before starting another air trick. Grinds do not add score yet.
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
  for the whole line: its scaled banked total divided by LINE, rounded to the nearest 0.1 (x1 before the first bank).
  Thus LINE times the ring represents the bike's scaled bank, subject to that rounding. A Barspin banks 300 mod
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

## What to expect

- The rider's pose uses the same current measured bike position and rotation as the bike visual, with current
  steering and crank articulation. This aligns the CPU pose targets with the requested bike transforms. Rendered
  foot-to-pedal fit, stronger turns and hard or steep-slope landings still need visual qualification.
- The visual ground-clearance correction eases in between 15 and 20 mm of measured tyre compression, so a tiny
  contact-depth change cannot switch on a 5 mm lift. Ordinary spring compression and deeper kerb clearance keep
  their previous targets. This changes the requested bike and rider pose without changing the physical forces.
- Getting back on reuses the bike from the last ride, so mounts are not limited. Reloading the mod needs a new one,
  and a game launch can make eight, shared with other mods: past that, restart the game. After changing level,
  restart the game to ride again.
- Pausing, opening Insert or leaving the game ends the ride, and the HUD says "The ride stopped. Going back to the
  skateboard." The rider goes back to the skateboard on their own once the menu is closed and the controls are
  released. Then hold LB and press A, or in bike mode press Y, to ride again.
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
- After a crash (the bike going over, a hit at speed, or the rider being knocked off), press A to get up and
  release the controls for the return to the skateboard. The bike stays at the last measured position, then rests
  on its side along consistent ground, including banks up to 35 degrees. Missing, uneven or steeper ground keeps
  the bike visible in its last measured pose while placement retries. It is a parked visual model; it does not
  roll or collide with the player. The bank placement has constructed tests and still needs a live fall trial.
  Mount again when ready, either there or wherever you have moved. There is only one bike: a successful mount
  replaces the parked model, and a refused mount restores it. Changing levels or unloading the mod removes it.
  Temporary level-read or drawing failures retain the parked pose for retry; drawing waits for the same known
  level and retries at most once per half second. A confirmed level unload retires the parked model for this launch.
  Banks and quarter pipes do not count as going over.
- If something does not finish, the HUD says what to do next, usually "That didn't finish. Hold LB and press A to
  ride again." In bike mode it says "That didn't finish. Press Y to ride again." On the first ride
  of a launch a few failures cannot be tried again, and the HUD then says "The bike is stuck: restart the game to
  ride again." The reason the mod stopped, in its own words, is in the ReSkate log and on the BMX page.
- A slower bump into something just stops the bike, and it has no reverse. If it is stuck, go back to the skateboard.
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
