# Play BMX offline

> **Historical offline setup.** For the stock ReSkate mod, see [BMX 0.2.41](../stock/).
> The steps here describe the earlier private runtime and require the exact revisions listed below.
> This branch already contains the ride and grind changes in the inactive experiment and the pedal
> change in the model builder. Apply the saved patches only to their original bases.

Run **Play-BMX.exe** in the ReSkate project folder. It uses the private
`build/BMX-Play` game and `build/BMX-Profile` settings. Leave the hub with B,
stand still, tap Y and release the controls while the bike appears. Tap Y to
return to the board. If you turned off bike mode in the BMX menu, use LB + A
to mount or turn bike mode back on. Opening Insert ends a ride.

| Action | Xbox controller |
| --- | --- |
| Pedal, brake, steer | A, B, left stick |
| Hop | Click the right stick (R3) |
| Manual or nose manual | While rolling, ease the right stick halfway back or forward. Centre it to set the wheel down. |
| Frontflip or backflip | On a full hop, push the left stick straight forward or back as you click R3. Hold it for a beat. |
| Side hop | Hold LT for left or RT for right past halfway, then click R3 with the right stick centred. Start with both tyres on level ground. |
| Spin | Push the left stick sideways as you hop or while airborne. More stick gives more speed. Release to brake at the current angle or push the other way. |
| Barspin | In the air, hold LB or RB and push the right stick down. Ease back below halfway before the next trick. |
| Tailwhip | In the air, hold both triggers and push the right stick sideways. Ease back below halfway. |
| Invert | After releasing R3, hold LB + RB in the air and push the right stick left or right. |
| No hander | After releasing R3, hold LB + RB in the air and pull the right stick straight back. |
| Crankflip | Hold both triggers in the air and pull the right stick straight back. |
| One hander or one footer | Push the right stick sideways with one bumper for a hand or one trigger for a foot. |

Hold the left stick sideways during a barspin or tailwhip to turn the whole
bike. Release it to slow the spin even while the trick is still going.
The upper left shows the measured turn briefly when you touch down after
a spin of 5 degrees or more. A brief wheel brush during the spin keeps
the turn going on the display. Both barspins and tailwhips catch automatically.

## Optional follow camera

Before mounting, open **Insert → Plugins → BMX → BMX follow camera**.
The switch starts off and the choice persists. With it on, the camera
follows the bike's heading at low speed, holds the line of travel in
the air and turns behind you after a stationary spin. It shifts to one
side to show the wheels during a manual. Tap Y to get off and return
the view to Skate. The Insert menu ends the ride too.

The camera checks one line from the bike to the proposed eye after
the riding and pose updates. It moves closer and widens the lens if
an obstacle blocks that line. A very tight space, a gap of 100 ms in
valid views or a refused camera request gives control back to Skate
for the rest of that mount. The check excludes the bike and requires
the game's named actor categories to be absent. It cannot identify
the local rider independently or guarantee clearance at the edges
of the image.

## Stick control and combinations

The left stick starts steering just past 10% of its travel and makes small
in-air turns past about 28%. With the default settings, sideways drift
of 10% or less stays quiet even while pumping forward or back.
A 40% sideways push gives about 15° on a full flat hop. You can lean
forward or back during that light turn without speeding it up.
For a flip, make a fresh vertical push past about 84% of the stick.

Push the right stick at least two thirds of the way for a trick, then ease
it below halfway to release and prepare the next one. For example, click
R3, tap LB with the right stick left, ease off, then flick right with RB
as the first hand returns. You can flick up to 67 ms before a pose ends.
After a barspin or crankflip, you can ask for a one-hander or one-footer
up to 83 ms before the grip closes, including the last 50 ms of the turn.
The rider catches the bars or pedals before moving a hand or foot.
The flick expires on landing or if there is too little airtime.

After a crankflip, ease **both** triggers to 20% or less for a hand
trick. You can move the stick just before the bumper. For a one-footer,
keep the trigger for that foot down or squeeze it again as you flick.
Keep both above 20% if you want the sideways flick to ask for a tailwhip.

If you press a bumper as you flick, the bike allows about two frames
for the other bumper to join it. Holding one bumper before a full flick
starts a one-hander or barspin immediately. For a barspin into a manual,
release the bumper, ease the right stick back to about 40%, then push it
back out to 56% in the direction of the wheel you want to balance on.
Hold through touchdown. You can also return all the way to centre first.

For a one-hander into a barspin on flat ground, flick sideways with LB
just after clicking R3. Release the stick and LB, then flick down with RB
about a third of a second after the hop began. Swap bumpers for the other
side. A short tap leaves more room to catch the bars than a held pose.
If the game waits for the other bumper, the bars can turn up to two frames
faster to leave time for the catch. The landing display lists both tricks.
If it says **Start the next trick sooner**, move the second flick closer
to the first. The score still depends on riding away.

For a barspin into a one-hander, click R3, then immediately press
one bumper and flick down. Keep the bumper held. Roll the stick all
the way sideways as the bars come round, just under 0.4 s after the hop.
If you see **Let the first trick finish**, try starting the barspin
sooner. You can practise either side on level ground at a standstill.

For a foot switch, click R3 and immediately flick left with LT, then
let the stick centre and ease off LT. About a third of a second after
the hop, flick right with RT for a right one-footer or RB for a right
one-hander. Swap sides to start on the right. A little pressure left
on the first trigger is fine once its trick has started. Holding it
above 20% with the other trigger still asks for a two-trigger trick.

For a crankflip into a one-footer, flick down with both triggers as
soon as you release R3. Let the stick centre. Keep one trigger pressed
and flick toward that side as the cranks come around. Aim for about
one third of a second after takeoff. A late crankflip can still finish
on its own when there is too little time to lift another foot.

If you click R3 just as the rear wheel rolls off a low kerb, hold it
until the front tyre settles. The tyre has to touch within 100 ms
and stay down for the next tick. Letting go or starting a bumper
or trigger trick cancels the press.
Wait for the hop before starting a barspin.

For a flip, start with the left stick near centre. Push past about 84%
along the vertical axis and hold for at least 30 ms. A slight sideways
drift is fine. To add a spin, start the flip, then move the stick sideways.
You can also go straight from a sideways spin input to a gentle forward
or backward push to adjust the nose. You don't have to stop at centre.
Two quick taps, an old pump held through takeoff or a late input won't
commit a flip. After a hard pump, ease back
below two thirds of travel before pushing again. Lighter inputs adjust the
nose in flight. For a short ramp, keep holding through the lip if the
front tyre brushes the ramp again. The bike needs about 0.55 seconds
of clear flight left to start turning. You can add a barspin or tailwhip.
The rider and bike turn together while ordinary wheel physics determine
touchdown. A flip appears in the landing readout and adds no score.

## Balancing on one wheel

**Assisted manual balance** starts on. To turn it off, open the ReSkate
menu with Insert before mounting, choose **Plugins → BMX**, and change the toggle.
The setting takes effect on the next mount and carries across launches.
In either mode, hold the stick in the manual range for 100 ms to lift
a wheel. If you started on the ground, keep holding through little
bumps. The bike remembers the pull until the tyres touch again.
With assistance, the right stick selects the angle the bike tries to hold.
With it off, the stick shifts the rider's weight. Start rolling and push
just past halfway, around 56% on flat ground. Watch the free balance
angle, measured from the road. The readout shows the direction the wheel
is moving, even when landing a spin or flip. If the wheel keeps drifting
after the lift, look for a correction on the display.

| Free balance cue | Right stick |
| --- | --- |
| Ease off | Move a little toward centre. |
| Pull back | Pull a little farther back to keep the front wheel up. |
| Push forward | Push a little farther forward to keep the back wheel up. |
| Tipping | Release the stick. The bike may already be too far over to recover. |

Try a small adjustment for a quarter of a second and watch the angle
again. The prompts leave the balance to you. If a wheel drops while rolling,
centre the stick before lifting again. Bumps won't keep throwing it back up.

When a bank flattens out or the road starts downhill, try easing from
56% back to 50% as the front comes up. Watch the angle and adjust from
there. Holding the same pressure through a steep exit can tip you back.

Click R3 during a manual to hop out. Hold the right stick through the
hop to lift the same wheel on landing. To switch wheels, pass through
centre in the air and ease the stick the other way. You can press the
last bit after both tyres settle. Even if the wheel came down before
you clicked, a hop at riding speed gives you another attempt.

Try 70% stick for a quarter turn on flat ground. A full push for the whole hop
gives about a half turn. A longer flight allows more rotation. If you were
already carving, centre and push the stick again at takeoff. A short tap has
some follow-through. Landing sideways can cause a skid, loss of speed or a
fall, particularly off steep ramps. Scoring still requires a clean landing.

To ride away backwards (fakie), give the bike room to roll after a
half turn. Let the bars come back toward centre before steering again.
Try a small left turn, then steer right. Hold B to stop. Braking hard
through a turn takes more room than stopping in a straight line.

This is a Luau implementation using the existing **BMX (Free)** model by
Ermakov under CC BY 4.0. See the installed mod's `CREDITS.md`. The bike pack
is built locally. Keep the game, its data and generated packs out of Git.

## Steering, trigger release and the follow camera on 2026-12-13

The Release runner passed 2,041 cases and 1,781,508 checks in 69 Luau
suites. All 94 focused native tests passed. The staged plugin matched
all 54 installed files. The last controller run recorded 69 R3 presses
and 69 hop reports across three mounts, counting repeated log lines.
One late controller report interrupted braking after a successful
backflip. The complete sequence also passed on a fresh attempt.

### Flicks after a crankflip

Previously, relaxing both triggers after a crankflip could leave both
eligible for the next trick. The input mapper selected a tailwhip when
the stick arrived before a bumper or the next trigger. It now ignores
each spent trigger at or below 20% while preserving unused taps and the
lower release threshold for detecting new presses.

In Skate, I repeated 18 controller sequences on the previous and updated
builds. Thirteen left both triggers at 8%, 19% or 20%. The other five
used a full release or held both triggers above the press threshold.
The table counts the first run of each partial-release sequence.

| Partial-release trials | Previous | Updated |
| --- | ---: | ---: |
| Trials with a busy refusal | 13/13 | 1/13 |
| Bumper follow-ups completed with no refusal | 0/5 | 4/5 |
| Trigger follow-ups completed with no refusal | 0/5 | 5/5 |
| Flicks alone without an extra busy request | 0/3 | 3/3 |

One left one-hander missed with a 50 ms gap after the stick. In the
control group, a left one-footer also missed after a full release.
Both worked on two subsequent tries each. At 21% and full pressure,
the two triggers still asked for a second turn, too early for that
turn on this hop.

On a flat hop, try a crankflip into a one-hander or a barspin into a
one-footer. Start the first trick immediately and flick sideways about
0.31 s after R3. The new pose waits for the moving part to finish its
turn and catch. I tested seven timings per side from 266 to 362 ms.
The crankflip pair completed 11 of 14 times and the barspin pair 12
of 14. All 20 attempts at 282, 298, 314, 330 and 346 ms completed.
The outer timings depend on the sampling frame and time to landing.

### Riding and camera checks

The default steering curve used to let a partial pump turn a 10%
sideways drift into a steering request. The new tests sweep 101 vertical
positions, both directions, and small corrections through 25% travel.
In Skate the rider leaned into both halves of a weave and returned
upright. The exact deadzone boundaries were checked in Luau.

The first scripted camera trial ended a ride as soon as the view
appeared. With the SDK patch, the same trial held the view for 1.4 s,
returned it to Skate and kept riding. The camera settled behind the
bike after stationary quarter and half turns. Moving the view sideways
during manuals made both tyres visible. A column behind the rider still
cut off the rear tyre with a wider lens alone. Aiming down just enough
to frame the hubs and tyre radii kept the wheel visible on the repeat.
Insert released the view, and closing the menu allowed another mount.

The final run included a nose manual into a frontflip and a rear manual
into a backflip with assisted balance on and off. Both included a
crankflip and a one-footer. The last mount used the stock camera and
assisted balance. Short spins measured 9.7° right and 60.6° left.

## Linking tricks through a catch on 2026-12-13

The Release runner passed 2,002 cases with 1,708,967 checks in 67 Luau
suites. A clean rebuild reproduced all 52 installed files. Skate logged
71 hops across two rides, including the two cancelled inputs below.

For a flat hop, try the second flick about 0.30 to 0.33 s after R3 for
a crankflip into a one-footer, or 0.35 to 0.38 s for a barspin into a
one-hander. The tests used a short R3 click and started the first trick
immediately. A lower hop or a raised landing can leave room for just
the first trick.

In Skate I tried nine timings from 248 to 386 ms on each side for each
pair. The table counts the first completed controller attempt at each
setting. The controller cancelled two delayed reports on the updated
build. I repeated both and counted the retries. The requested timings
matched across builds, though the actual report times varied.

| Pair | Before | With the earlier input window |
| --- | ---: | ---: |
| Crankflip into a one-footer | 6/18 | 10/18 |
| Barspin into a one-hander | 3/18 | 8/18 |

These are deliberately varied inputs. Both feet worked at all five
requested times from 265 to 333 ms on the new build. At 350 ms, six
of twelve foot attempts worked including repeats. The controller sent
those flicks 357 to 373 ms after R3. Both hands worked at 350, 368 and
386 ms on the first pass. The shortest 248 ms requests still failed.

The rotation and grip share a four-tick wait. The rider still needs two
ticks on the grips or pedals before the next move. In one regression
case the bars finished turning on tick 24, both hands had caught them on
26 and the first hand moved away on 27. The same input on tick 21
would require a five-tick wait, so only the barspin finishes. In 144
simulated turns at 10 to 12 m/s, completed crankflip and one-footer
pairs rose from 60 to 90. Every pair that worked before still finished.

Both 4.4 s run-ups in Skate finished both tricks on 0.72 s hops,
turning 89.2° right and 89.3° left. In a second check, each manual
launched a flip with a crankflip and a one-footer. All four finished.

| Takeoff | Assistance on | Assistance off |
| --- | ---: | ---: |
| Nose manual into frontflip | 25° nose down | 33° nose down |
| Rear manual into backflip | 27° nose up | 29° nose up |

One visibility issue led to the optional follow camera. After turning in place, Skate's camera
can show the rider from the front or side for several seconds at low
speed. It swung behind the rider on a longer run.

## Foot switches and crankflip catches on 2026-12-13

Previously a trigger stayed active until it fell to 5%. This prevented
repeated presses while it hovered near the 20% threshold. It also
turned the next foot switch into a whip if a finger still rested on the
first trigger. The release latch remains. Once a pull has picked a trick,
it stops contributing to an opposite trigger or bumper combination at
20% or below. Unused taps still count toward two-trigger combinations.

The first in-game comparison used both sides with the second flick
requested 310, 328 or 344 ms after R3. All six attempts with 4% pressure
remaining on the first trigger worked in both versions. At 8% and 19%
the original missed the second foot on all twelve attempts. The new
selection completed all twelve. Both 23% pulls kept the two-trigger
request and the second trick was refused as busy.

In a separate controller comparison, one-footer to opposite one-hander
worked on all four 4% pulls. The eight attempts at 8% or 19% improved
from zero to eight completions. The four 23% pulls still counted as
overlapping trigger and bumper inputs. The crankflip to one-footer
sequence with a 37 ms R3 click improved from three to six completions
in six attempts. With a 46 or 54 ms click, both directions worked.
At 62 ms one of two worked. At 77 and 86 ms only the crankflip finished.
Those are requested controller timings on flat ground. The input sample
can fall on either side of a physics tick.

The cranks still turn through 360° in 18 ticks. A one-footer requested
at the catch can wait up to four ticks. The rider takes the longest
pedal catch that leaves time for the full foot trick and landing margin,
with at least two ticks for the catch. The rider can now remember a
flick made up to two ticks before the cranks come round.

The rider reaches for the pedals over the last third of a crankflip,
finishing the last 40% of that motion as the feet catch. The shortest
simulated catch had a peak ankle step of 8.9 cm, down from 22.3 cm.
A one-footer now lifts the sole 30 cm above the bottom bracket and
pauses for a tick before recovery. Using the higher tailwhip pose had
put the raised knee across the planted leg on high cranks. The new
pose passed 2,880 sampled poses, with at least 2.8 cm between the
estimated leg surfaces. These are joint-based estimates.

On the road, a 4.4 s run-up and 70% sideways stick produced a 0.72 s
hop with an 89.3° spin in each direction. The crankflip finished but the
one-footer was still returning when the first tyre touched. On a
simulated quarter turn the foot still had 0.23% of its motion left.
The first change looked for a difference in whole ticks between wheels.
This passed in simulation but both road turns still cut the trick.
Readings at the start of the return in Skate showed why.

| Hop | Wheel distances to ground | Ticks predicted | Air ticks available for the return |
| --- | --- | --- | --- |
| Flat, stationary | 310 and 310 mm | 10 and 10 | 9 |
| Right quarter turn | 291 and 316 mm | 10 and 10 | 7 |
| Left quarter turn | 293 and 317 mm | 10 and 10 | 7 |

The new rule uses seven ticks for the return when the first wheel is
less than ten ticks from contact. At exactly ten ticks it checks whether
the wheel estimates differ or their distances differ by at least half a
tick of approach travel. Both road turns qualified at 2.34 m/s downward
speed. Differences smaller than the 5 mm contact gap are ignored when
the whole ticks agree. Ordinary returns still take eight ticks. Some
fast turns that already worked use the shorter motion. The start window
stays the same. Touching down on the final return tick still cuts the
trick.

At simulated speeds of 0, 4, 8 and 12 m/s, with both turn directions
and four stick pressures, the early crankflip links improved from
90 to 96 completions in 96 attempts. The 32 late picks finished only
the crankflip. All 128 runs kept the rider on the bike.

With the diagnostic logging removed, the same two 4.4 s runs in Skate
both finished the crankflip and the opposite one-footer. Both hops still
lasted 0.72 s and turned 89.3°. The first diagnostic run had caused a
save error by adding a named field to a list in the ride log. The second
kept that list intact and verified a clean dismount and remount.

The release build also landed four stationary flip combinations, then
a nose manual into a frontflip and a rear manual into a backflip on the
road. All six included a crankflip and a one-footer. The two rolling
takeoffs measured 25° nose down and 27° nose up with assistance on.
In simulation, 32 combinations covered both balance settings, both
manuals and both feet at 4 m/s. Holding the stick at 54%, 56.22%, 58%
or 60% for 0.92 s gave takeoff angles from 24.5° to 34.3°. All 32
completed both tricks and the flip.

## Pedal visibility on 2026-12-13

Both pedals used to draw as bare pins, with a long thin spike extending
from the right crank. Extra unused vertices and wider bounds failed to
restore the platforms. Moving the mesh origin only removed the spike.
Splitting each triangle into four on the same surface restored the right
platform in a one-sided comparison. The exact renderer limitation is
unknown. The installed version applies that change on both sides.

The left platform now has 1,928 triangles and the right has 2,176.
The test checks shared edges, winding, positions, texture coordinates and
normals. All six other parts kept identical native geometry and meshes.
In Skate 20260929 the platforms were visible in side views with each
foot raised and during crankflips. The test ride recorded 36 R3 hops,
including three caught crankflips, six flips and rolling turns of 126.4°
right and 129.5° left. The ride ended on Y after 13,843 riding ticks.

## Staying on course after a brake or a partial spin on 2026-12-13

If the rear tyre is still slipping sideways as the bike slows, the
rider now eases the brakes down to 2 m/s. The effect fades between
4 and 2 m/s. The old response cut out at 5 m/s, sometimes turning
the bike across the road after the stick was already at centre.

In 96 simulated stops, 13 previously turned another 90° or more.
The most rotation after release is now 6.9°. In the replay of the
early brake at 6.44 m/s, the path from the brake press to rest grew
from 6.06 to 7.13 m. Allow room for a hard stop in a turn. Straight
stops at the three speeds in the table below took the same distance.
On a 23° bank the bike stopped and stayed still after releasing B in
both directions. Some banked replays briefly lost tyre contact.

Fast landings partway through a spin now let the leading tyre slide
more gradually as the bike starts rolling backwards. In two replays
at 12 m/s with the stick released before landing, the 126° and 129°
spins kept 3.13 and 3.56 m/s of backward speed. The tyres still
scrub some of the angle off as they regain grip.

If the game waits two ticks for a second bumper at the start of a
barspin, the first turn can now take 17 or 18 ticks instead of 19
when that leaves enough air for a one-hander. A solo barspin in
the same window also turns faster. The speed is set at the start.
The bars still turn through 360° and the rider still needs time to
catch them and finish the next trick before touching down.

This build passed 1,995 cases in 67 Luau suites. In the private
game, all 44 R3 presses produced hops. All four stops with a
steering reversal finished facing along the road. The moving
partial spins landed at 126.4° right and 129.5° left. Four flips
landed, including one with a barspin and another with a tailwhip.
The ride ended with Y and there were no falls.

On flat ground, both stick paths and both bumpers worked. All 24
attempts at a barspin into a one-hander with a requested 24, 36, 46,
61 or 77 ms R3 hold completed both tricks. At 92 ms, all four caught
the bars but the rider was still busy when the second input arrived.
These timings describe this test on the virtual pad. Aim for the
motion of the bars when you play.

## First braking and barspin trials on 2026-12-13

If the rear tyre starts sliding sideways during a hard forward stop,
the first version eased both brakes to keep steering. The response
started above 5 m/s when slip exceeded 10 cm/s. On flat ground and
12° and 23° banks, falls went from 11 to zero in 45 simulated runs.
A second set of 27 runs varied when B was pressed. Falls went from
13 to zero. Brief losses of tyre contact still occurred. The existing
900-step weave with two hops produced the same forces as before.

| Starting speed | Straight stop | Stop while reversing the turn |
| --- | ---: | ---: |
| 6.4 m/s | 6.36 m | 6.60 m |
| 8.8 m/s | 11.60 m | 12.42 m |
| 10.5 m/s | 16.25 m | 17.29 m |

The straight stopping distances held in simulation. At the lowest
speed the turning stop took 1.29 m more than before. At the higher
speeds the old turn ended in a fall.

For a barspin into a one-hander on flat ground, flick the right
stick down with one bumper just after R3.
Keep the bumper held and roll the stick fully sideways as the bars
come round. You can also start on a downward diagonal. If the
display says to let the first trick finish, wait a little longer
before rolling the stick. Starting the barspin earlier helps when
there isn't enough air.

The hands could catch in two or three ticks when four ticks
would leave too little time for the next trick. The full turn and
the time needed for the hand to extend and come back stay the same.
In the first flat replay, the second input at 0.40 s worked with a
barspin started on tick two or three. At tick four the bars were
still turning and the follow-up was refused.

The first build with these changes passed 1,993 cases in 67 Luau
suites. In the private game, 44 of 45 R3 presses produced a hop.
One press lasted less than a physics tick and was missed. With the
stick rolling sideways at about 0.39 s, the one-hander after the
barspin worked on all eight 24–36 ms starts, six of eight 46 ms
starts and none of four 61 ms starts. These are controller timings.
The game reads the stick once per step, so the same timing can
reach the game on different steps.

Both left and right tailwhips landed into backwards rolls. The
rider also took a frontflip with a tailwhip out of a 25° nose
manual and landed a backflip with a tailwhip into a rear manual.
All five completed road stops stayed upright. The three early
braking runs still ended facing across the road. A sixth run was
cut short by a late controller report and excluded.

## Riding backwards and linking tricks on 2026-12-13

When riding fakie, the bike now shifts weight into the turn as the
bars move. The front wheel trails and carries less weight when braking.
The front brake now backs off as the tyre unloads, leaving grip for
steering. Rolling back down a ramp with the bars already turned keeps
the previous response until they come near centre.

These results use constructed roads and controller input in the Luau runner.

| Test | Before | After |
| --- | ---: | ---: |
| Still leaning the wrong way 0.47 seconds after reversing a fakie turn | 114 of 144 | 0 of 144 |
| Runs losing tyre contact after rolling onto the bank, including straight runs | 18 of 180 | 0 of 180 |
| Falls under a separate hard braking test | 13 of 45 | 0 of 45 |
| Straight stop from 9.19 m/s backwards | 13.52 m | 13.84 m |
| Barspin into one-hander over a one metre drop | 4 of 8 | 8 of 8 |
| Backflips showing the front tyre through a raised landing | 7 of 27 | 0 of 27 |

The turn tests used flat ground and banks of 10–25°. Two braking
runs on a 23° bank still lost tyre support for three ticks each.
In a separate test a stalled 35° ramp exit kept its previous heading.

A curved right-stick flick now starts the next gesture from the
direction where the first one settled. This prevents a second
one-hander request and the misleading “Let the first trick finish”
message. For a barspin into a one-hander, keep the bumper held, then
roll the stick sideways as the bars come back. Allow extra airtime.

The rider now lifts both feet over the first part of a tailwhip and
reaches for the pedals before the frame comes all the way around.
In manual and flip replays the largest ankle step fell from 284 to
226 mm. The animation can still move quickly. A short flip now ends
up to 50 ms sooner to clear a raised landing. The change leaves the
normal flat-ground flip timing alone.

The Release runner passed 1,990 cases and 1,698,280 assertions across
67 suites. The private game logged 35 hops in one ride with no falls.
All 34 longer R3 presses worked. Three of four test pulses lasting
about 11 ms fell between samples or otherwise missed the hop.
Turns of 9.9°, 53.7°, 90.7° and 137.8° landed, as did front and back
flips with tailwhips. A separate frontflip started in a nose manual
and a backflip finished in a rear manual, each with a tailwhip.

All eight runs into fakie landed between 179.4° and 179.5° and
finished both steering inputs and a stop. Six included a tailwhip.
Frame captures on the crossing showed lean changing direction and
settling upright. The road slope and stopping distance in Skate
weren't measured. The barspin into one-hander still had a narrow
window on flat ground. Only three of the eleven hops trying it
completed both tricks.

## Stick transitions and footwork on 2026-12-13

The left stick now measures vertical rest separately during a turn.
In a simulated hop at 4 m/s, 60% sideways followed by 65% forward
turned the bike 10° and tipped the nose 5.4° while catching a barspin.
Before this change that sequence had no pitch response. Limiting
diagonal pitch to the same vertical input on its own also keeps a
26% vertical drift from lifting the nose during a turn.

A near-vertical flip push has about 35 ms to settle inside the
vertical sector. Once there, a small wobble needn't break the hold.
Alternating 23.5% and 24% sideways with a 92% vertical push completed
both flips without spinning. A held pump or a wide diagonal still
didn't start either flip.

The one-footer now uses its full 0.18 seconds to extend the leg.
On a simulated manual hop the first step off the pedal moved the
ankle 13 mm, down from 326 mm. A tailwhip now tucks both feet back
under the hips. In four manual and flip combinations the legs went
from overlapping for 20 frames each to staying apart. The first
part of the whip can still move an ankle about 31 cm in one step.

All 48 simulated flips with a one-footer or tailwhip finished without
a fall across both balance settings. At 4 and 7 m/s all 32 transfers
started or ended on the requested wheel. The 16 stationary runs kept
the manual off. The earlier 63 kerb catches and 9 downhill flips with
sufficient air repeated.

The Release runner passed 1,983 cases and 1,697,939 assertions in
67 suites. In two rides in the private game, all 47 R3 presses produced
hops with 23 completed flips and no falls. Both slightly off-centre
flip inputs worked with a barspin. Both wider diagonals caught the bars
without a flip. Short sideways inputs produced 12.6° turns each way.

All eight manual combinations worked in each balance mode. A nose
manual led into a frontflip and a rear manual into a backflip, each
with a right one-footer or tailwhip. The reverse order worked too.
With assistance off, the game showed a 30° nose manual after the
one-footer and a 26° rear manual after the whip. Both orders of
consecutive front and back flips accepted an early second hop.
The game also recorded a left one-hander followed by a right
one-footer in a single 0.75 second hop. Both rides ended with Y
and assisted balance was restored.

## Free balance, flips and kerb timing on 2026-12-13

The private game recorded a hop for each of 52 R3 presses across three
rides. All eight barspin-to-manual runs caught the bars and entered
the manual. Two consecutive runs at the drain cover showed **hop R3
early**, a catch at 0.15 and 0.13 seconds respectively, and one
landing manual each. Small stick inputs produced 15° turns. Longer
pushes produced 61°, 91°, 138° and 182° turns.

Seven flips landed with catches. On the descent toward the waterfront,
a backflip with a tailwhip took off at −8° with 2.32 m/s upward speed
and 0.77 seconds in the air. A frontflip with a barspin followed at
−9°, 1.79 m/s and 0.73 seconds. Both would have missed the old 2.7 m/s
threshold. The bike hit a parked car 2.8 seconds after that landing.
The first remount was refused beside the car. Walking clear allowed
a remount, a 27° uphill nose manual and a clean return to the board.

With assistance off, at 54% stick the rear manual showed **pull back**
at 28° and the nose manual showed **push forward** at 32°. At 59% both
showed **ease off**. The notice cleared in the air and the new wheel
appeared on landing in both directions. Assistance was restored after
the trial. Steep bank and ramp lip comparisons below use simulation.

A slow nose manual turning uphill could tip over because the initial
push treated the bank as part of the turn. That push now accounts for
the slope, with the correction fading out between 7 and 8 m/s. The
weight shift during the hold stays under rider control. The display
now measures changes in angle relative to the road. Previously it
could say **steady** even as the bike passed 89°.

For a full R3 hop downhill the bike checks how fast it moves away from
the road. Measuring only vertical speed blocked both flips on a 9°
descent even with 0.75 seconds in the air. A brief front tyre touch
on the way up a ramp can also preserve a fresh vertical push while
the stick stays held. Releasing it cancels that request.

| Simulation | Previous | Updated |
| --- | ---: | ---: |
| Falls on 3–15° uphill nose manual turns at 3–5 m/s | 11 of 18 | 0 of 18 |
| Completed flips on descents with 0.57–0.73 s of air | 0 of 9 | 9 of 9 |
| Completed flips with 0.40–0.50 s of air | 0 of 3 | 0 of 3 |
| Barspins caught on a 20.01 cm kerb | 60 of 63 | 63 of 63 |

Two of the 15° runs lowered the rear wheel before release. In 12 paired
trials on flat ground, grades and turns, a brief 6.5 percentage point
stick correction reduced the drift in every pair. Four falls with
unchanged pressure became ride-outs. On the two lightest starts the
correction couldn't keep the wheel up for the full hold.

On the 22–25° banks the earlier results held, including two falls
at 61.5% pressure on a 22° bank. The Release runner passed all 67
suites with 1,982 cases and 1,697,890 checks.

## Raised kerbs, steep ramps and bank exits on 2026-12-13

At the crossing by the planter, repeating the same approach lost a
held hop three times, twice with assistance and once without. The
controller was still reporting R3. On a separate ride, a temporary
trace showed why. R3 registered at 9.97° and the next step reached
10.73°, past the limit. The nose reached 11.34° before settling.
The 20 cm kerb also measured as high as 20.01 cm. The bike now allows
up to 13° and a millimetre of height variation during that sequence.
Ramps and ordinary landings still use their own rules.

The recorded sequence now gives one impulse on the second contact in
the test harness. On a simulated 20.01 cm step with R3 held for eight
ticks, 60 of 63 approaches led to a barspin catch, up from 25. In the
three misses, the front touched at 100 ms and settled one step later.

In Skate, 54 of 55 R3 presses produced logged hops. On 15 approaches
using the barspin and manual sequence, 13 caught the bars and entered
the manual. One press produced no hop. On another approach a raised
platform cut the flight to 0.28 s and the trick was refused. None of
the catches logged a buffered press, so the exact recovery above
still needs confirmation in the game. The frontflip with a barspin,
backflip with a tailwhip and one-hander into a barspin also landed.
The initial mount lost controller authority, a late controller report
cancelled one attempt and hitting the lamp post ended the first ride.
Moving clear of the kerb allowed a remount and Y returned to the board.
All 67 automated suites passed with 1,978 cases and 1,697,814 checks.

Two ramp fixes keep the nose from tipping too far. A sharp impact at
the foot of a steep ramp now uses the tyre contact directly below the
axle along the ramp normal. When you press R3 as one wheel rises onto
the ramp, the bike damps the pitch through the climb. This avoids a
last upward kick from the spring.

| Simulated test | Runs | Falls before | Falls after |
| --- | ---: | ---: | ---: |
| R3 timing on 15–35° ramps at 5–9 m/s | 80 | 24 | 0 |
| Rolling up 32–40° ramps at 6–10 m/s without R3 | 42 | 20 | 0 |
| Free nose manual reversals on 24–25° banks | 16 | 5 | 0 |

The R3 trials included presses after losing support. The bike took 47
hops, up from 46. Seven unpowered ramp entries had fewer than eight
consecutive airborne ticks. On the steep banks, the bike stayed on
the front tyre during 1,641 of 1,664 measured steps. Three steering
samples still turned the wrong way briefly. The rear can still come
down early on a 25° bank. The earlier 20° test at 10.5 m/s now holds
the full 110 steps again.

## Hopping off kerbs and steering on the front wheel on 2026-12-13

A gap between the rear tyre leaving the kerb and the front tyre
touching down could swallow a hop. The bike now checks for a measured
step down, a short descent and two consecutive contacts on the lower
road. R3 has to stay held. The bike still needs tyre contact to hop.

In simulation, the same 126 approaches at about 3.7 m/s produced
94 barspin catches, up from 70. All 70 previous catches repeated.
The 8–16 cm kerbs worked in all 70 trials. At 18 cm, 12 of 14 worked.
At 20 cm it was 6 of 14. On the 22 and 30 cm drops, only the three
presses on each approach that already had support fired. A separate
set of 240 runs added left and right turns or a vertical push with
both balance settings. All 192 hops caught the bars. No run produced
two impulses or a fall.

On the front wheel with assistance off, the bike limits lean at speed
across a steep bank to keep the tyre loaded as the turn reverses.
On simulated 22° banks at 9.29–11.92 m/s, holding 56% pressure gave
zero falls in 16 runs, down from four. All 16 followed both turns,
up from ten. Pushing to 61.5% during the turn still led to two falls
in 16 runs, down from 14. Starting directly on a 20° bank at 10.5 m/s,
one turn that already steered the wrong way also dropped the rear
wheel sooner. These bank tests used simulated roads.

## Holding the bars and carving on banks on 2026-12-13

For a one-hander into a no-hander, click R3, tap a bumper and flick
the right stick to that side, then let go. About a third of a second
after clicking R3, hold both bumpers and pull straight back. You can
also reverse the sequence. In the first ride at Blue Light Beach,
both orders worked with the second flick at 300, 330 and 360 ms.
The hands now open and close independently. A tapped no-hander slows
the fingers with the palm as it reaches behind the rider.

A pedal tap into a tight rear manual could lift a knee and pull the
opposite palm off the grip. The rider now checks both arms again
after raising the knee. In simulated turns at 1.56–1.9 m/s the palms
stayed on both grips across 6,786 assisted and 3,600 free balance
samples with the rider shifted back.

The initial pull into a free manual now eases less at high speed.
Turning downhill on the rear wheel uses less lean to keep the tyre
loaded as you reverse. On both wheels, with the left stick near centre,
the bike resists an unwanted turn on steep banks above 8 m/s.
In a free nose manual, briefly losing the front tyre can end the lift.
If it touches again within two missed steps, you can steer while the
rear comes down. A straight lift across the slope also starts more gently.

These comparisons used simulated roads and the same controls on both
versions. The rolling approach started on flat ground and coasted down
into the bank. The other tests started on the bank with forward speed
and the wheels initially stationary.

| Free balance test | Runs | Falls before | Falls after |
| --- | ---: | ---: | ---: |
| Rear, rolling onto a 22° bank at 9.3–11.9 m/s | 16 | 4 | 0 |
| Rear, starting on a 22° bank at 9.5–11.5 m/s | 42 | 14 | 0 |
| Rear, starting on a 22° bank at 12–15 m/s | 30 | 30 | 0 |
| Nose, straight, reversing and releasing at different times | 123 | 42 | 3 |

All 16 rolling approaches held the manual for both turns. At 12–15 m/s
the front wheel came down early in 12 runs. The remaining nose falls
were uphill reversals at 3–5 m/s on 5–10° banks. In those runs, easing
the right stick from 56% to 50% just after reversing prevented the fall.
Free balance still lets you tip over, and an interrupted lift can drop early.

The Release build passed 67 suites with 1,973 cases and 1,697,734
assertions. In two private rides at Hedgemont and Blue Light Beach,
the game logged 47 hops from 48 R3 presses, 11 flips and 11 catches.
The first barspin-to-manual attempt by the crossing had no logged hop.
Both repeats on the road and a barspin into a nose manual worked.
The controller finished every input sequence. Average time per riding
tick was 4.45 ms with assistance on and 4.51 ms with it off.

| Controller input in Skate | Result |
| --- | --- |
| Light, medium and full sideways stick through a hop | 9.9°, 90.7° and 182.4° in each direction |
| Turn after starting a flip | 65.8° right in a frontflip and left in a backflip |
| Reverse steering in a free rear manual | 31° steady |
| Reverse in a free nose manual and hold the pressure | 29° steady |
| Reverse the opposite way and ease to half pressure | 25° and lowering |
| Hop, ease through landing and return to 56% pressure | 30° steady on the rear and 34° steady on the front |

The updated fingers close around the grips, with a small gap still
visible under the thumbs from some angles. Assisted balance was restored
after the rides. The 22° banks above were tested in simulation.

## Smaller turns, cleaner flips and riding away backwards on 2026-12-13

On a flat hop, try about 36% left or right for a 10° turn. A small
sideways error during a straight flip used to add up to 3.7° of spin.
In the simulated takeoffs from rest and 6 m/s, both directions now
stay straight. Moving sideways after starting the flip still gives
the rider control of the turn.

If the bike lands backwards at an angle, the leading tyre can catch
and swing the bike sideways. It now slips a little more while that
swing builds. Steering into the slide gives the rider control again.
In the simulated 151° landing at 8 m/s, peak tilt dropped from 68°
to 30° and the rider rolled away backwards at 4.5 m/s.

These are separate flat-ground simulations. Some inputs recur across
groups. The first contact angle and wheel stayed the same in every
comparison. Landing nearly sideways at speed can still throw the rider.

| Partial spin test | Runs | Falls before | Falls after |
| --- | ---: | ---: | ---: |
| Stick at 84–95%, 6–10 m/s | 70 | 5 | 0 |
| Earlier and later releases, 6.5–10.5 m/s | 80 | 11 | 0 |
| Stick at 90–100%, 9.5–12 m/s | 54 | 16 | 0 |
| Stick at 75–100%, 10.5–12 m/s | 92 | 31 | 0 |
| Small steering corrections after touchdown | 63 | 30 | 0 |
| Different brake timings and a coasting run | 30 | 3 | 0 |

At high sideways speeds the slide can now last up to 2.4 seconds.
The tyres grip sooner if the slide slows down. At 12 m/s, landing
at 126–129° brought the bike nearly to a stop. At 162° it kept
rolling backwards at 7.2 m/s.

On a 22° bank, briefly losing tyre contact while starting a manual
used to cancel the lift. Holding the same pull now lets the lift start
as the wheel regains contact. All 12 simulated uphill entries that
missed at 9.5 and 10 m/s now lift once and settle. At 10.5 m/s the
lift still drops early, and at 11 m/s the bike can fall.

The Release runner passed 67 suites with 1,969 cases and 1,697,408
assertions. The private game logged 38 hops in two rides at Hedgemont
and Blue Light Beach. Both rides ended with Y. The road speed and
the bank angles above are from the simulations.

| Controller input in Skate | Result |
| --- | --- |
| 36% sideways through a hop | 9.7° left and 9.9° right |
| 36% sideways and 45% forward or back | 13.7° either way |
| 92% forward or back with 23.5% sideways | Frontflip and backflip with no reported spin |
| Switch to 70% sideways after starting the flip | Frontflip with 65.8° right and backflip with 63.3° left |
| 90% sideways after pedalling, then coast and brake | 150.6° right and 150.7° left, both stayed upright |

The rider caught a barspin in each flip direction and a tailwhip
in a backflip. A one-hander into a barspin worked on both sides.
With assistance off, hopping from each wheel and easing the right
stick through the landing gave a steady 30° rear manual and a steady
34° nose manual. Assisted balance was restored afterwards.

## Turning across banks on the rear wheel on 2026-12-13

In both balance modes the roll spring now leaves steering to the rider
when the front wheel is up. Uphill turns lean less, reversals change
lean more gradually on banks, and the rear tyre keeps a consistent
contact point on steeper cross slopes. In free balance the initial pull
eases as speed and bank angle increase or the road starts downhill.
Once up, the rider still has to control the pitch.

The following comparisons used the same simulated rides before and
after the change. The stick stayed at 56.22% for two seconds before
release. A ride could finish without falling even if the front wheel
went down early.

| Rear manual | Rides | Falls before | Falls after |
| --- | ---: | ---: | ---: |
| Assisted, bank transitions with and without a grade | 84 | 49 | 0 |
| Free, steady banks of 7–22° at 4–10 m/s | 90 | 21 | 0 |
| Free, bank transitions on a level road | 36 | 5 | 2 |
| Free, bank transitions with a 5% climb or descent | 48 | 18 | 3 |
| Free, straight exits from banks of 10–25° | 36 | 13 | 2 |

On steady banks, continuous rear-wheel support through the 110 measured
steps followed by a return to both wheels improved from 29 to 89 runs.
In this earlier run, the uphill turn lost the lift at 10 m/s on a 22° bank. In all
seven remaining falls, easing to 50% after 0.4 seconds let the rider
hold the manual through the exit and settle on both wheels.

The Release runner passed 67 suites with 1,963 cases and 1,697,124
assertions. On the street near Blue Light Beach the private game
completed four faster steering reversals with a virtual Xbox controller.
Hops after the reversals started at 28° assisted and 30° unassisted.
The free balance display showed 31° steady on the return pass.
This session included 22 hops, six flips, one-handers into barspins
on both sides and spins of 74°, 91°, 138° and 182°. The road speed
and slope weren't measured in the game. The rider returned to the
skateboard and assisted balance was restored.

## Looking ahead in a manual on 2026-12-13

When the front wheel rises, the rider now bends the neck to look along
the road. The turn follows wheel lift relative to the road up to 30°.
It eases out when you set the wheel down or hop. In the pose test on
a 14° bank, the rider at 30° of lift looked 5° above the road, down
from 35°. Both hands kept the same targets. Finger curl still varies
with the game animation.

The Release runner passed 67 suites with 1,961 cases and 1,697,078
assertions, including rear manuals into hops on flat and ±8% grades.
The private game completed 17 hops in two rides at Blue Light Beach.
The rider looked ahead in both balance modes, including a steady 30°
free manual. A frontflip with a barspin and a backflip with a tailwhip
both caught. A backflip and a separate barspin landed into manuals.
The game returned to the skateboard and assisted balance was restored.

## Steering and stick corrections in free balance on 2026-12-13

With the front wheel up, the force keeping the rider upright could
turn the bike harder in the original direction after the rider changed
direction. Steering now controls that turn on its own. Small movements
around 56% right stick give finer weight shifts on either wheel.
Strong pushes still tip the bike. The lift threshold is unchanged.

At 2.5, 4, 6 and 8 m/s in simulation, 64 steering reversals at 55–58%
pressure went from 20 falls to none. All 64 held through the turn
and settled on both wheels. On the flat going straight at 4 m/s,
holding 58% for 2.25 seconds now lets the rider put either wheel back
down. Holding 60% that long still tips the rider over.

The Release runner passed 67 suites with 1,958 cases and 1,696,930
assertions. The private game completed one assisted and four unassisted
steering reversals without a fall. With the right stick at 58% and
assistance off, the display showed 31° steady on the rear wheel and
30° steady on the front wheel. Two barspins and a backflip each led
into a manual. The session ended on the skateboard with assistance
restored. These runs used a virtual Xbox controller on the road near
Blue Light Beach. They didn't measure the slope of the road.

## Free balance over uneven ground on 2026-12-13

On a drop, the rider can already be well forward when the nose
manual starts. The initial push now ends sooner in that situation.
After a hop, one tyre touching just before the other no longer uses
up the next lift. The bike must settle nearly upright, without a hard
sideways skid, and the stick must reach lift pressure. The rider
still has to balance after the lift.

In 192 simulated nose manual approaches at 2.5–8 m/s, including
straight lines and steering reversals on steps up to 11 cm, falls
dropped from 52 to zero. Runs with at least 60 steps in a nose manual
and at least 20 settled steps after release went from 99 to 149.
Settled means both tyres supported the bike within 6° of upright.
Some approaches still put the wheel down early.

The private game rode through the crossing after the same steering
input that had sent the rider over the bars. The line and road height
weren't measured. With assistance off, the HUD showed an 18° nose
manual and a 23° rear manual after separate hops, plus a 19° rear
manual after hopping out of a nose manual. That session logged
21 flights, including both orders of linked frontflips and backflips
and four caught barspins.

In a second session, easing the right stick from 48% to 56% after
touchdown produced a steady 34° nose manual and a steady 30° rear
manual on separate passes. Waiting to hop until the wheel was back
down also gave a fresh lift on each side. Both 137.8° spins landed.
The rider caught a barspin in a frontflip, a tailwhip in a backflip
and a barspin after a one-hander on each side.

A new ride started by the player clears the previous crash reason
once the bike is ready. Automatic recovery keeps the reason available.

## Linked hops and turning nose manuals on 2026-12-12

The Release runner passed all 67 suites with 1,951 cases and 1,696,862
assertions. The last private controller session logged 29 flights with
no controller loss. Both 181.7° standing turns led into a second hop
with a barspin. On the move, turns of 179.5° and 159° also led into a
second hop. Frontflip into backflip, the reverse order and back-to-back
opposite barspins all worked. For linked flips, centre the left stick
between flips and push it the other way as the second hop starts.

With assistance off, starting a turn while lifting the rear wheel now
eases the initial push by up to 5%. You still have to balance the bike.
On flat ground in simulation at 4 m/s, full steering reversals during
the lift peaked near 38° and recovered. In the game, the first attempt
near the crossing went over the bars. Four subsequent full steering
reversals on the road finished without a fall. The HUD showed 33° steady
on one pass. Assisted balance was restored after the test.

Uneven pavement needs more work. In 56 constructed runs, 12 ended in
falls, including three on a 2 cm drop near the start of the lift. The
surface under the first in-game fall was not measured.

## Bank turns, spins and trick timing on 2026-12-12

The bike now limits how quickly the front wheel turns across a bank
so the rider has time to lean. In 168 simulated runs over 7–25° banks,
the number leaning out of a turn after a quarter second fell from 50
to two. The remaining two leaned less than 0.5° at 3.5 m/s. Two other
runs at 5 m/s lost a tyre for one step. In 64 hard reversals on 20–25°
banks at 4, 8, 12 and 15 m/s, both tyres stayed down. The largest lean
one second after release was 2.31°. These are constructed surfaces.

A brief kerb touch used to interrupt the measured spin. In the 4 m/s
test, touching for one or two steps now reads 156° or 160° for the full
turn. Previously the display showed only the last 41° or 40°. Three
steps still separate turns. The rider also moves the elbows out as the hips come forward
over the bars. In simulated hops into a nose manual the largest single
elbow step dropped from 173 mm to 29–31 mm with balance assistance on
or off.

For a second hop, click R3 in the last tenth of a second of the first
hop and keep it pressed through touchdown. If the front tyre touches
first, the bike waits one step for the rear tyre. Both tyres must be
down with less than 10° of tilt and less than 1.8 m/s of sideways speed.
Releasing R3 during that wait cancels the hop. A new press on landing
replaces an earlier tap. In 64 simulated half-turns at 4, 7, 9 and
10 m/s, four stick durations and four R3 timings gave one follow-up hop
each. A longer front-wheel landing still drops the buffered input.

The bike damps roll on the first push with both tyres down after a
partial turn. The skid can continue across
the next hop as long as the bike is still moving sideways. In two tests
near 3 m/s, peak tilt fell from 55–57° to 28°. A sideways landing at
7 m/s can still tip the bike over. Turn back into the direction of
travel with the left stick on the second hop.

At Blue Light Beach, the controller trial showed both trick names on
screen, a barspin caught after starting 0.40 seconds into a 0.75 second
hop, and late starts refused. Both quarter turns measured 90.7°.
The game recorded a frontflip with a barspin, a backflip with a tailwhip,
and a barspin into a nose manual. One ride stopped when ReSkate reported
a controller clock regression. Remounting with Y worked.

After the controller timing change, the private Release runtime passed
all 68 selected CTest tests. The next three rides at the beach logged
69 flights, including two brief wheel brushes, with no controller loss.
One ride lasted 146 seconds. Runs included rolling flips in both
directions with a barspin, and turns of 54°, 61°, 91° and 138°. A
sideways hop near a kerb ended at 65.9° tilt. Two other rides ended
with the game reporting that the rider was knocked down.

## Earlier linked tricks and manual checks on 2026-12-12

The Release runner passed all 67 suites with 1,941 cases and 1,696,600
assertions. The controller ride tests include staggered bumper presses,
held pumps with stick noise, early one-handers into barspins, manuals after
barspins and free-balance readings on uphill and downhill 8% grades.
In simulation at 4 m/s, hopping from a rising free manual reduced
touchdown pitch from 31° to 5° at the rear and 33° to 6° at the front.

In the private game the final controller run logged 34 flights. Both
tricks registered on 19 of 21 quick one-hander to barspin attempts.
Two second flicks sent about 370 ms after R3 were too late for the catch.
A separate deliberate late input was also refused. No follow-up was
refused because the first trick was still active. Both barspin directions
led into manuals. The free-balance run before the final one-hander timing
change showed a backflip into a steady 28° manual and a barspin into a
rising nose manual. Assistance was restored after the trial.

## Earlier flip and balance checks on 2026-12-12

All 67 offline suites passed with 1,934 cases and 1,696,432 assertions.
In the private game at Blue Light Beach, the controller trial logged
16 flights including seven completed flips and three two-trick hops.
A frontflip with a barspin and a backflip with a tailwhip both landed.
A late forward input and a held pump produced no flip. In separate free
balance trials on pavement, the angle readout showed 30° in a manual and
34° in a nose manual. Assistance was switched back on after testing.
Steep ramp flips and unassisted manuals on banks remain unverified in Skate.

## Earlier spin and landing checks on 2026-12-12

At Blue Light Beach, a virtual Xbox controller completed two rides with 24
logged flights. All 15 trick requests finished before touchdown, covering
the 12 variations above. The first ride included a steering reversal,
both side hops and a rolling barspin. Y returned control to the skateboard
after each ride and mounted the bike again between rides.

| Controller input on pavement | Measured heading change |
| --- | --- |
| Full left for about 0.26 s, then release during a right barspin | 80° left |
| Hold 70% left through a right tailwhip | 91° left |
| Hold 85% right through a hop | 138° right |
| Hold full right through a rolling left barspin | 180° right |

These are examples. Stick timing, speed and terrain affect the result.
The mod averaged 4.25 and 4.34 ms per tick across the two rides. Brief
one-second averages reached 4.97 ms, above its 4.5 ms reporting threshold.

The 67 offline suites passed with 1,919 cases and 1,689,227 assertions.
In a separate simulated comparison, seven of 112 steep ramp jumps ended
in falls before the single-wheel grip change and none did afterward.
The live runs were on pavement. Steep banks and spins beyond 360 degrees
still need in-game verification.

## Reproduce this local build

The source is round 19 (`4ae31639`) with `grind.patch` followed by
`ride.patch`. The compatible ReSkate runtime is `099b534f` for Skate
20260929. The installed pack is in `build/BMX-Pack-Pedals`. Rebuild it
in a fresh directory with `pedals.patch` and the local game files below.

### Controller timing and camera ownership

`controller-clock.patch` applies separately to the pinned SDK. A controller
poll and a game tick can finish in the opposite order from the one they
started in. ReSkate previously treated this as a clock regression and
returned the rider to the board. The change checks the clock while the
input service publishes the sample. The original poll time still determines
its age. A real clock regression, a zero timestamp or an environment sample
older than 100 ms still ends the lease.

`camera-follow.patch` also applies to the pinned SDK. Skate uses the
same view mode for a plugin camera and Freecam. A published renewable
Follow may continue under a confirmed camera from its own plugin
instance. Its guard expires with the original camera request, even
if the renderer keeps displaying it. A camera cannot start a new
Follow or publish a reserved one. The other focus, menu, input,
debug and rider checks still apply. Both patches are needed for the
private build. Staging adds the camera permission and the renewable
session permission only to the local copy.

Use a Visual Studio 2022 Developer PowerShell with CMake and Ninja. This
builds the runtime and tests in a new folder. It leaves the game closed
and the installed files alone.

```powershell
$ErrorActionPreference = 'Stop'
$sdk = 'build/ride-sdk-' + [guid]::NewGuid().ToString('N')
New-Item -ItemType Directory -Path $sdk | Out-Null
git -c core.autocrlf=true archive --format=tar --output="$sdk/base.tar" 099b534f
if ($LASTEXITCODE) { throw 'SDK archive failed' }
tar -xf "$sdk/base.tar" -C $sdk
if ($LASTEXITCODE) { throw 'SDK extraction failed' }
git -c core.autocrlf=true apply --whitespace=error --directory=$sdk contrib/bmx-lab/local-ride/controller-clock.patch
if ($LASTEXITCODE) { throw 'Controller patch failed' }
git -c core.autocrlf=true apply --whitespace=error --directory=$sdk contrib/bmx-lab/local-ride/camera-follow.patch
if ($LASTEXITCODE) { throw 'Camera patch failed' }
cmake -G Ninja -S $sdk -B "$sdk/build" -DCMAKE_BUILD_TYPE=Release -DDINGOSDK_BUILD_PLUGIN_TESTS=ON -DDINGOSDK_BUILD_MULTIPLAYER_TESTS=ON -DDINGOSDK_DEV_TOOLS=ON
if ($LASTEXITCODE) { throw 'SDK configuration failed' }
$targets = 'dingosdk_runtime','dingosdk_plugin_tests','dingosdk_input_lease_source_tests','dingosdk_input_capture_source_tests','dingosdk_game_input_pulse_tests','dingosdk_grind_input_publication_tests','dingosdk_scripted_pad_tests'
$targets += 'dingosdk_body_follow_tests','dingosdk_body_follow_lease_tests','dingosdk_body_follow_service_tests'
cmake --build "$sdk/build" --parallel 3 --target $targets
if ($LASTEXITCODE) { throw 'SDK build failed' }
ctest --test-dir "$sdk/build" -C Release -R '^(plugins$|body_follow|input_lease_source_|input_capture_source_|game_input_pulse_|grind_input_publication_|scripted_pad$)' --output-on-failure
if ($LASTEXITCODE) { throw 'Controller, Follow or plugin tests failed' }
```

### BMX plugin and bike pack

From PowerShell at the repository root, make a fresh source directory and
stage the mod in a new folder. Use a new directory for each run. The pack
builder reads the private copy of Skate and uses the round 19 builder
executable already in this workspace. Use Python with NumPy and Pillow
(tested with 2.3.5 and 13.0.0 respectively). The asset scripts need LF
line endings for the patch to apply on Windows.

```powershell
$ErrorActionPreference = 'Stop'
$lab = 'contrib/bmx-lab/local-ride'
$package = 'contrib/bmx-lab/bmx-playable-experimental'
$work = 'build/bmx-repro-' + [guid]::NewGuid().ToString('N')
New-Item -ItemType Directory -Path $work | Out-Null
git archive --format=tar --output="$work/source.tar" 4ae31639 $package
if ($LASTEXITCODE) { throw 'Round 19 archive failed' }
tar -xf "$work/source.tar" -C $work
if ($LASTEXITCODE) { throw 'Round 19 extraction failed' }
foreach ($patch in 'grind.patch','ride.patch') {
    git -c core.autocrlf=false apply --whitespace=error --directory=$work "$lab/$patch"
    if ($LASTEXITCODE) { throw "Could not apply $patch" }
}
git -c core.autocrlf=false archive --format=tar --output="$work/pack-source.tar" 4ae31639 assets/models/bmx
if ($LASTEXITCODE) { throw 'Pack archive failed' }
tar -xf "$work/pack-source.tar" -C $work
if ($LASTEXITCODE) { throw 'Pack extraction failed' }
git -c core.autocrlf=false apply --whitespace=error --directory=$work "$lab/pedals.patch"
if ($LASTEXITCODE) { throw 'Pedal patch failed' }
python -I -B "$lab/test_pedals.py" $work
if ($LASTEXITCODE) { throw 'Pedal regression failed' }
$builder = 'build/ride19/build/win/Release/dingosdk_bmx_native_pack_builder.exe'
python -I -B "$work/assets/models/bmx/build_bike_pack.py" --game-root build/BMX-Play --builder $builder --output "$work/pack" --expect "$work/$package/bike/pack-files.json"
if ($LASTEXITCODE) { throw 'Native pack build failed' }
python -I "$lab/stage_ride.py" "$work/$package" "$work/pack" "$work/BMX"
if ($LASTEXITCODE) { throw 'Pack assembly failed' }
python -I "$lab/stage_ride.py" "$work/$package" "$work/pack" build/BMX-Play/Mods/BMX --verify
if ($LASTEXITCODE) { throw 'Installed files differ' }
```

Staging checks the matrix and pack hashes, enables the experimental entry,
renewable follow and Y mode for this private copy, and adds the session
follow permission to the staged manifest. ReSkate asks to turn on changed
plugin code. The stage command refuses to overwrite an existing directory.

The 67 simulated suites use the Release Luau runner. On this machine the
prepared source lives under `build/ride19`. Run the following in a Developer
PowerShell after the steps above. The prepared tests use the source defaults.

```powershell
$runner = 'build/ride19/build/luau-grind'
cmake --build $runner --config Release --target bmx_luau_tests --parallel 1 -- /nr:false
if ($LASTEXITCODE) { throw 'Runner build failed' }
$tests = [IO.Path]::GetFullPath("$PWD/$work/build/bmx-playable-tests-local")
& "$work/$package/Test/prepare.ps1" -Matrix two-cycle -TestRoot $tests | Out-Null
$plan = Get-Content -Raw "$tests/preparation.json" | ConvertFrom-Json
foreach ($row in $plan.invocations) {
    $result = & "$runner/Release/bmx_luau_tests.exe" $row.directory $row.module
    if ($LASTEXITCODE -or ($result -join "`n") -notmatch "cases=$($row.expected_cases) assertions=$($row.expected_assertions)\b") {
        throw "Unexpected result in $($row.suite)"
    }
}
```

For an in-game check, mount on clear pavement, make a right turn, reverse
the stick, then release. Check the rider leans into both turns and settles
upright. From a standstill, try a short tap, a quarter turn and a full hop,
then repeat moving slowly. Bank and high-speed ramp tests in the matrix use
constructed surfaces. They cannot establish how every native surface rides.
