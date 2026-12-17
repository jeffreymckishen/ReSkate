# Closed experimental entry checkpoint

## Local ride controls and balance, 2026-12-12

The staged play copy defaults to Y for bike mode. The source entry remains inactive until staged.
`y_button_tests` covers the default and saved preferences. `grind_input_tests` and `bike_physics_tests`
cover side hops, opposite steering inputs, release, and roll reversals on banks in both directions.
`playable_steering_tests` and `ride_fall_tests` now check continuous airborne turns. Earlier notes
about aiming at the nearest 180 describe the previous controller. Landing across the line of travel
can still trigger a fall. The time-to-touch tests exercise late trick rejection near kerbs.

The combo cases measure left-stick rotation through a barspin or a tailwhip, braking during the trick,
the direction and lifetime of the spin display, and single-wheel touchdowns on steep jumps.
Other cases cover the first airborne trick sample, both invert directions and tuck from a standstill.

The stick and trick cases cover drift, soft flicks, staggered bumpers, short follow-up windows,
frontflips and backflips with a barspin, and rear and nose manuals with assistance on and off.
The two-cycle matrix pins 67 suites, 1,934 cases and 1,696,432 assertions. The tests use simulated
physics and controller samples. Check a staged build in the game separately.

## Landing on both pegs, 2026-12-12

The rider used to hold the airborne tuck through a double-peg grind. The rider now absorbs the drop when both pegs
carry the bike, rises during the slide and starts a new flight on leaving the rail. The pose needs measured support
and an accepted response on the same step. A rail still approaching the pegs cannot end the tuck. Wheel contact and
the score still wait for the tyres to land.

The new case in `grind_ride_tests` runs the rider through a simulated rail approach at 3 m/s forward and 2 m/s down.
After 42 supported steps the crouch is under 3 mm. The first step off the rail after R3 starts at air step 1, where
it used to read 67. The full suite has 25 cases and 1,791 assertions. This is a Luau simulation. It does not check
rail geometry or the appearance of the animation in the game.

To prepare the full matrix from this package directory, choose a new name under the repository's build folder.
The external E-drive location below also works.

```powershell
$testRoot = [IO.Path]::GetFullPath((Join-Path $PWD '..\..\..\build\bmx-playable-tests-grind'))
& .\Test\prepare.ps1 -Matrix two-cycle -TestRoot $testRoot
```

## The rider's body on the bike, round nineteen, 2026-11-30 (fixer: the two reviews' findings)

Every fault and worth-fixing finding of the two reviews was reproduced with the reviewers' own probes, run on a flat copy
of the package (codex-reports\round19-20261129\fixer\repro.json, repro.log), then fixed with a case that fails without
the fix. Constructed tests only: no game launch, no pictures.

Reproduced, then fixed:
- A let-go foot (One Footer, tailwhip) kept the hop's full tuck: the legs crossed the bars by 12.2 and 14.0 cm. Core
  now sends the step's feet (the largest of release_left_foot, release_right_foot, tailwhip_release) to Body:step, and
  the tuck, reach and absorb fade by them (RB.HOP.feet.full .35, the same cut as the Invert's lay-over: spring state and
  targets scaled together, so nothing jumps). At .35 the tailwhip's legs clear by 0 cm or more; at 1 they went to
  -0.64 cm.
- Seated, the hop's crouch put the forearms 4.2 cm into the legs. The crouch and lean are shared by the stance's
  weight (RB.seat_share, from w .5; at .25 the one-hander's torso went to -0.65 cm), the hips' rise is not: the seat
  sweep keeps the forearms 0.91 cm off the legs and 0.00 cm off the torso at worst.
- A hop or a charge from a slow roll stood the rider only after the pop: the stance now stands on a charge or a pop and
  holds in the air.
- Under a manual, Body:rider sent hip steps of 27.4, 23.7 and 32.9 mm; the lean moved the head 45 to 48 mm a tick. What
  Body:rider sends is now capped against what it sent last (HIP_STEP 20 mm, the new LEAN_STEP .025): 12.5, 14.5 and
  20.0 mm (composed 12.5, 14.5, 16.9). A nose manual fades the body's crouch by the manual's nose (a charge in a nose
  manual took the forearms -5.0 cm into the torso).
- The reach compounded each step (an exponential, not the contract's straight blend). It is now a straight blend in
  equal steps from where the body was when the reach began. With the absorb at omega 35 (was 60, at most 12 steps, was
  8) and the rest at 10 (was 9), the 20 mm cap binds on no hop flight at all (flat R3 15.3 mm a tick, flick 9.5, kerb
  12.7; the 2 m drop 3 steps), where it bound on 3 to 8 steps before. The Body line says how many:
  `[BMX] Body: charge -, tuck 7.5 cm, reach step 29 of touch 31, absorb 6.6 cm, hips 7.3 mm a tick at most, capped on 0 steps, 1 full composes`
  (the shape; the numbers are one flight's).
- With the Invert held, a joint went 8.1 mm out and back on one tick, and the fit suite's Invert put the forearms 1.71
  cm into the torso and 1.81 into the legs. The low arm's pole now goes down and out (mounted_pose.lua invert_pole); the
  fit suite's Invert keeps the forearms 5.18 cm off the torso and 0.31 off the legs, and the held Invert goes 0.67 mm out
  and back at most (0.29 with no hop's body).
- rider_body was staged in bike_runtime.lua's mount_modules, which added a startup tick: Core now requires it itself,
  inside pcall, so bike_runtime.lua equals 3c59b670 again and y_button_tests reads 49141 again.

The motions, after the fixes, on the walker's real flights (rider_body_tests): the body moves the head 16.8 to 31.8 mm a
tick and the chest 26.5 at most beyond what the same flight moves them with no hop's body (bound 35); knees 52.1 to
154.6; a coasting flick hop composes 78 times in full from the charge to rest (29 before the touch).

Re-pinned on purpose:
- y_button_tests 49196 back to 49141 (the startup tick is gone).
- mounted_pose_fit_continuity_tests: judge_invert adds floors (the forearms clear the torso and the legs, over 0),
  51733 to 52181 assertions.
- rider_body_tests: the Invert sweep's low hand pinned to the fit radii (over 0) in place of the reach .04; the low
  elbow pinned "out" (it was "in"); the absorb measured on the hop's own crouch, not the drawn one; the nose charge from
  step 200; the kerb's head bound relative to no hop. 28 to 42 cases, 4010 to 4180 assertions (the review cases moved
  in, and the fixer's).
- time_to_touch_walk_tests: the walker sends the feet, and its 36 BODY_PINS were regenerated for the new Body line
  (the walker's 152 PINS unchanged); 10 cases, 1198 assertions, as before.

Mutants (fixer\mutants.json, mutants.log), all 13 killed: the feet ignored, faded by the release itself, not sent by
Core; the seat share always 1, from .25; no stance on a hop or charge; Body:rider uncapped; no lean cap; the reach
compounding; the absorb at omega 60; no nose fade; the fade on the output only; the low elbow in again.

Not fixed, listed: the pegs grind's tuck (needs a grind fixture); a landing hop's knee at 174.4 degrees; a bob on a
pedal tap; the take-off-identical case toggles nothing it could catch; the crouch is not in the memo key's cost; the
README's figures. Whether the motions read right needs pictures.

Counts: rider_body_tests 42 cases, 4180 assertions; mounted_pose_fit_continuity_tests 12, 52181; y_button_tests 142,
49141. Totals 67 processes, 1900 cases, 1688447 assertions; the full run passed 67 of 67, every count equal to its row.

## The rider's body on the bike, round nineteen, 2026-11-30 (second coder: R1-S2 and R1-S1)

The hop's body and the Invert's body, on top of the first coder's plumbing and stance (the section below), swept and
tuned on the stance and checked seated. Constructed tests only: no game launch, no pictures. Whether the depths read
right, and whether the reach reads as a reach and not a twitch, needs pictures and an eye.

R1-S2, the hop's body (rider_body.lua RB.HOP; five phases, each a target for the hop's crouch, hip and lean on
critically damped springs stepped exactly over the cue's h, so none overshoots).
- Charge: on the ground while Input preloads, crouch .07 and lean .12 by the charge, omega 30.
- Pop: the popped step and the 3 after it, the crouch let go and the hips up .03 times the hop's strength (the cue's
  new field strength, controls.hop.strength, 1 for R3), omega 40.
- Tuck: in the air, crouch .06 + .02 x strength and lean .08, omega 14.
- Reach: where the adapter has steps to the touch (touch_steps, rounded to whole steps: it reads 2.12 or 2.00 two
  steps out), from 8 steps out a straight blend to crouch 0, hips up .015, lean -.04, all of it 2 steps out. With no
  steps to the touch there is no reach; the tuck holds to the touch and the absorb still lands.
- Absorb: from the touch after 6 or more air steps, down by .03 x (the fastest fall less .8 m/s), .02 to .10 m, lean
  .6 of the depth, omega 60 until within 1 mm (at most 8 steps), held 3, then back at the rest omega 9; at rest exactly
  0, so the memo maps the coast again. vy_touch is now the flight's fastest fall, not the last air step's speed: in the
  walker the body is already slowing 4 to 6 steps before the rays read grounded (the last step read about -0.7 m/s and
  every absorb sat at the .02 floor).
- Safeguards: the sum of every motion's hips capped at 20 mm a step (the cap holds the stance and the hop together); a
  landing hop cuts the absorb into the pop; tuck and reach fade by (1 - p) while an Invert lays over (Body:step takes
  the step's trick_roll, inside the cap); a released foot keeps its knee floor; the larger crouch is taken over a
  manual's fields, and the body's crouch fades out where a manual has the hips far forward (RB.HOP.nose, from .14 m
  forward over .06): a full charge's .07 took the knees to 8.26 cm of the bars at a .25 hold all the way over, and
  with the fade every hold to .25 keeps 8.83 cm or more.
- The "[BMX] Body: ..." line, printed by Core once a flight after the flight line and the landing line, whose text is
  unchanged: the peak charge crouch, the deepest tuck, the air step the reach was all there on and the touch step, the
  absorb (or "cut"), the largest hip move a tick and the flight's full composes. Flat R3 at 4 m/s:
  `[BMX] Body: charge -, tuck 8.0 cm, reach step 44 of touch 46, absorb 6.1 cm, hips 20.0 mm a tick at most, 0 full composes`
  (0 in the walker, whose poser has no memo counters; Core counts the Poser's memo misses and its composes outside it).

When each phase is plainest, on the walker's flights at 4 m/s (pop = the popped step, touch = the first grounded step):
the charge only on a flick, deepest the step before the pop (0.4 cm: Input's preload lasts 2 steps); the pop's hips
highest 3 steps after the pop (2.2 cm of 3); the tuck deepest 9 steps before the touch (8.0 cm on R3, 6.5 on a flick);
the reach all there 2 steps before the touch (touch - 1 astride); the absorb deepest 8 to 10 steps after the touch
(6.1 cm flat, 4.6 on a .2 m kerb, 10.0 off a 2 m drop, 2.5 on a flick), held 3, and nothing again about 58 steps after
the touch. Flat R3: pop on tick 30, touch 47 steps later; flick: touch 28 steps after the pop.

The hop's sweep (rider_body_tests, on the walker's real flights: flat R3 and flick from a stop, seated; flat R3 and
flick, a .2 m kerb and a 2 m drop at 4 m/s, on the stance; 72 crank phases and the run's own): the body's own hips
20.0 mm a tick at most; composed, 20.08 mm (the drawn landing's pitch and lift add 0.08; checked against 20.5); no
reversal over 1 mm; knees 50.0 (the knee floor) to 162.1, the seated knee floor raising the hips 40.9 mm at most at the
top of the stroke (none on the stance); no limb clamped, no fit, palms and ankles on. A coasting flick hop composes 77
times in full from the charge to rest (29 before the touch), then the memo maps the coast again.

R1-S1, the Invert's body (mounted_pose.lua STANCE.invert_counter and invert_body, driven by trick_roll with no spring,
so the body is the plain pose on the step the roll clears; trick_adapter.lua's timing and bike_visual.lua unchanged).
- The counter-roll C, shared over the spine (42 .15, 43 .25, 44 .30, 45 .30) about the bike's forward axis, the neck a
  further .3 of it; the head pitched down 20 degrees over 101 to 103 and yawed 15 toward the low side by smoothstep(p);
  the high elbow's pole out and up .4 p, the low one's down and in.
- C is 16 degrees. The contract's sweep alone (lay-over 0, 45, 90, steer -0.3, 0, 0.3, 72 crank phases, both sides,
  seated and on the stance) holds it to 31 (32 needs a 1.9 mm fit). The fit suite's Invert holds it to 16: with the
  bars swept lock to lock through a tapped Invert a joint's place goes 0.95 mm out and back at 16, 1.00 at 17, 1.16 at
  20 and 1.4 at 25 (the 1 mm limit), and at 31 the steer of 0.56 needs a 1.5 mm fit, which takes the hips off the pivot.
- At a 90 degree lay-over the chest is 81.8 degrees off upright against 90 rolled rigid; the face looks .41 down.
- The judge's knee tuck (the hips .05 down and .02 forward by p) is not drawn: any of it, down to 1 cm, took the thighs
  and shins nearer the bars, the saddle or the frame than at rest by more than the fit suite's 1 mm (1 cm down and
  forward: the knees 1.04 cm nearer the bars; the judge's: 2.29 cm, and the hips 9.3 mm out and back on a tick), so the
  sweep holds it at none. Asking for it is the user's call.
- Entry and recovery (the adapter's .19 s and .14 s, held 1 and 21 steps, both sides, 8 cranks, steer -0.3 to 0.3,
  seated and stance): no joint turns out and back over 0.01 degrees in the bike's frame, places 0.03 mm, wrists 28.5 and
  ankles 16.7 cm a tick (the One Footer's .326), nothing clamped, no fit; at p = 0 the plain pose value for value.

Re-pinned on purpose, each with its reason beside it in the file.
- rider_body_tests, the trick_roll case: a roll now bends the body (the Invert's), and a roll of 0 changes nothing.
- mounted_pose_fit_continuity_tests, the Invert: the rolled run sends trick_roll in the articulation as Core does; the
  clearances held to rest's are the bike's parts against the thighs and shins (shin_frame, thigh_saddle, leg_bars and a
  new legs-only leg_wheel); the rider's own measures (legs, arm_torso, arm_leg, limb_wheel, torso_bars, torso_wheel)
  are printed, not held: the low forearm comes 7.9 cm nearer the torso by the suite's measure and the chest 0.9 cm
  nearer the bars, by design (rider_body_tests holds the low forearm .168 m or more off the torso's line). 224 runs, 5
  checks fewer each: 52853 to 51733 assertions.
- mounted_pose_tests, the capture's bend ranges: scoped to a zero lay-over (one assertion more, 8188 to 8189).
- time_to_touch_walk_tests: a BODY line per T7 run in BODY_PINS (36), printed by this walker on this round's plugin
  folder; every TRACE, TAKEOFF, TOUCH and LINE pin is 675d99cc's and unchanged (1162 to 1198 assertions).

New cases in rider_body_tests (14 to 28 cases): the hop on the walker's flights; take-off speed, turn rate,
orientation, height and touch identical with the body drawn and not (flat flick at 4, flat R3, an Invert held at 2);
the charge and pop, and a charge let go leaving no record; the tuck, reach, absorb and rest; no steps to the touch;
a landing hop's cut (on the touch step and two into the absorb); the Invert's fade, inside the cap; a released foot's
knee floor under the tuck; the nose manual with a charge's crouch; a coasting hop's cost and the memo after it; Core's
Body line beside the flight and landing lines; the Invert's sweep; the Invert's body (chest, face, hips, elbows); the
Invert's entry and recovery.

Mutants (code-2\mutants.json, mutants.log and mutants2.log), each killed by the named case of rider_body_tests unless
said: the charge removed (the charge and pop; the nose manual); the pop removed (the charge and pop); the tuck removed
(the tuck, reach and absorb; the Invert's fade); the reach removed (the tuck, reach and absorb; Core's Body line); the
reach timed from a flat flight's 30 air steps (the hop on the walker's flights; no steps to the touch); the absorb
removed (the tuck, reach and absorb); the spring's sign (the Invert's fade; the nose manual); the hips' cap removed (the
charge and pop; the landing hop; the Invert's fade); a landing hop that does not cut the absorb (the landing hop); the
Invert's fade removed (the Invert's fade); the nose manual's crouch fade removed (the nose manual); the touch speed from
the last air step (time_to_touch_walk_tests T7's BODY pins; rider_body_tests does not see it, its absorb is checked
against the same cue); the cue written into the pose (T7, and the take-off case); the Body line not printed (Core's
Body line); the counter-roll removed or reversed (the Invert's body; the sweep's 31 and 32 degrees); the head's pitch
removed (the Invert's body, the nod; added after the first pass let it live); the elbow poles removed (the Invert's
body); C one degree over, 17 (mounted_pose_fit_continuity_tests, the bars swept through a tapped Invert).

Counts: rider_body_tests 28 cases, 4010 assertions; time_to_touch_walk_tests 10, 1198; mounted_pose_fit_continuity_tests
12, 51733; mounted_pose_tests 13, 8189. Totals 67 processes, 1886 cases, 1687884 assertions; the full run passed 67 of
67 with every count equal to its row (code-2\full.json).

Not covered: the game (no launch, no picture); how the depths and the reach look; the Body line's full composes in
the game (the walker's poser has no memo); a hop out of a manual through Core (the fixture's poser has no
manual_rider); the hop on slopes, banks and pegs; the Invert's knee tuck (not drawn, above).

What they asked for: the rider to ride like a BMX rider, not sit still on the saddle while the bike does everything,
and they approved the riding stance ("Yes, stand up"). The study (codex-reports/round19-20261129/result-study.txt, the
judge's plan from line 794, and contract.md) found that the pose has every joint it needs but nothing moves the body
with the riding: the rider sits at one height at every speed, the hop has no body, and the Invert's lay-out is the bike
turned under a rider who does not bend. This coder did the plumbing (R1-S0) and the stance (R2-S3); the hop's body and
the Invert's counter-roll are the second coder's (see "To add a motion" below). Constructed tests only: no game launch,
no pictures; whether the stance reads as BMX needs pictures and an eye.

Decision 7's three checks, before coding.
- The ride status can carry a cue: Ride's status() is an explicit table and Core copies it with plain() (no allowlist,
  depth under 8, at most 3000 fields), so presentation_body goes beside presentation_pose and nothing touches s.pose.
- The adapter's safe value reaches Ride only on accepted steps that had a valid candidate: not after a rejected
  preview, not on pegs, not on refused steps, and the value is nil with no flat rule, path, bound or wheel estimate. On
  the 4 m/s flick hop the cue's touch_steps is known on 25 of 26 air steps (rider_body_tests, MEASURE body cue).
- Seated crouch room at default options, 72 crank phases, steer -0.6 to 0.6: the seat clamp binds at 138 mm but the
  knee floor (50 degrees) at 33 mm at the top of the stroke (seated knees 54.7 to 132.0); at level cranks 13.8 cm. A
  crouch beyond 33 mm needs level cranks or the knee floor's raise.

R1-S0, the plumbing.
- trick_roll goes to the poser: Core copies Ride's pose.trick_roll into the articulation (bike_runtime_core.lua
  pose_step); mounted_pose.lua takes it (bound pi, refused past it) and lists it in MEMO_ZERO, so a rolled tick
  composes in full. Nothing in compose reads it yet.
- The body cue: ride_runtime.lua body_cue, made each accepted step after s.pose is frozen, kept in s.body_cue and
  published as status().presentation_body; never in s.pose (the walker counts leaks: 0, and the TRACE pins are
  unchanged). Fields: serial, h, charge (actions.preload, 0 to 1), popped (model.hop_applied), airborne, air_steps,
  touch_steps (the adapter's safe value over h, in the air, nil when unknown), vy_touch (the last air step's vertical
  speed, on the first grounded step after a flight), speed (along the bike), pedalling. The adapter's receipt carries
  safe_left (trick_adapter.lua adopt); no decision reads it.
- plugin/rider_body.lua: a Body stepped once per new cue serial gives offsets (hip, lean, standing, stance, crouch) on
  springs, the hips capped at 20 mm a step (RB.HIP_STEP), and Body:rider(manual, rider_standing) turns them into the
  rider compose takes. Core requires it at prepare_backend and steps it in pose_step; Core's pose status carries
  body = {stance, target, flips, steps, hip_step_max}. It is staged in bike_runtime.lua mount_modules after
  mounted_pose (one more startup tick) and registered in two_cycle_tests.json (files and runtime_files).
- The torso can bend: MP.torso_frames(extra) rebuilds the torso's turns, frames and clavicle ends with extra turns on
  42 to 45 and 101 to 103, and compose uses them (and moves the shoulder pins by the clavicle ends' move) only when
  torso_extra_of returns a table; today it returns nil, so the load-time constants are sent as before.
- A zero cue with the stance off composes the parent commit's pose value for value: rider_body_tests composes
  mounted_pose_tests' cases (8 articulations, 3 riders, 2 bikes, stance off and on at speed 0) through the Body against
  mounted_pose_parent_fixture and today's compose.

R2-S3, the riding stance (rider_body.lua RB.STANCE, mounted_pose.lua STANCE.stance_elbow_pole).
- The weight W: target 1 at 2.0 m/s or more or while pedalling, 0 after 30 steps (.5 s) under 1.2 m/s, held between;
  a critically damped spring, omega 6, rate cap 1.2/s, acceleration cap 6/s^2, quantized to .001 for the memo. It
  goes 0 to 1 in 119 steps (the rate cap and the spring's tail; about 2 s to exactly 1, most of it in the first 1.2 s).
- The fields at W: standing .85W, hip_offset {0, .04, -.05}W, lean STANCE.lean + .15W, rider.stance = W, which blends
  the arms' elbow pole from {.08, -1.7, -.2} toward {.5, -1.3, -.25}. In a manual the stance fades by Ride's
  rider_standing (k = 1 - standing), so a held manual is today's manual value for value; a settled coast is mapped by
  the memo (the key holds stance).
- The sweep (72 crank phases x steer -0.6 to 0.6 in tenths x W 0, .25, .5, .75, 1; 936 poses a weight): knees 54.7 to
  132.0 degrees seated, 63.1 to 156.8 at W 1; no limb clamped, no fit, no knee raise, palms and ankles 0 mm off; legs
  to the bars .052 seated, .094 at W 1; to the top tube capsule .0091 / .0098; shins to the saddle .0196 / .0199; arms
  to legs .122 / .142; the hips never lower over the saddle than seated. The wrist cap (.8 rad) engages on 576 of 1872
  arm poses at W 1 (288 seated), swing at most 45.8 degrees.
- Transitions (0 to 3 m/s over 2 s, held, down to 0, coasting and pedalling, steer -0.6, 0, .6): hips at most 1.28 mm
  a tick, one stand and one sit a ride, the cap never bound.
- The nose manual from the stance (level cranks, holds .04 to .30, standing 0 to 1, over 0 to 1, steer -0.3 to 0.3):
  the stance never brings the knees nearer the bars than today (least gain 0); straight bars, holds to .25: .0901.
- Nothing had to be made smaller: every number the contract set held.

What changed in the tests.
- New suite rider_body_tests (14 cases, 2090 assertions).
- time_to_touch_walk_tests: walk() records each tick's cue, grounded flag and cue leaks (no case or count changes).
- one_hander_integration_tests: the fake Ride's status carries presentation_body (f.presented_body) and core_fixture
  is exported (no case or count changes).
- y_button_tests' row: 49141 to 49196 assertions, on purpose. Staging rider_body adds one startup tick before a
  ride, and the suite checks the button's state every tick; with rider_body taken out of mount_modules it reads 49141
  again (code-1\ybutton.log). No pose test pinned the seated shape while rolling: the full run before this suite was
  added passed 66 of 66 with only this row moved.
- Totals: 67 processes, 1872 cases, 1687047 assertions; flat_file_count 126, quota_file_count 127.

Mutants (code-1\mutants.json, mutants.log), each killed by the named case of rider_body_tests:
- the stance never stands: hysteresis, transitions, Core; the spring's sign turned: the spring, transitions, Core;
- one threshold, no band: hysteresis; no sit delay: the spring and hysteresis; the hip cap removed: the hip cap;
- the manual does not fade the stance: the held manual; a quiet body still builds a rider: the zero cue, the held
  manual, Core; the elbow pole blend removed: the stance's fields;
- trick_roll out of MEMO_ZERO: trick_roll; the torso's extra ignored: the torso's frames; Core drops trick_roll:
  trick_roll; Core never steps the body: Core;
- the cue written into the pose: the body cue (and time_to_touch_walk_tests T7); the touch cue loses vy_touch: the
  body cue; the adapter does not export safe_left: the body cue.

To add a motion (the hop's body, the Invert's counter-roll). In rider_body.lua: 1, give the motion its own state in
RB.new and its numbers in a frozen table beside RB.STANCE; 2, step it in Body:step from the cue (charge, popped,
airborne, air_steps, touch_steps, vy_touch, speed), once per serial, on a spring with h from the cue; 3, add its
offsets in Body:offsets_of (hip, lean, standing, crouch; the hips' step is capped there after); 4, mind the quiet test
in Body:rider and the memo: crouch is not in MEMO_RIDER, so a rider with a crouch composes in full; 5, a torso bend
goes through mounted_pose.lua torso_extra_of (return a table of extra turns by joint, or nil); 6, give it a case and a
mutant in rider_body_tests and a sweep (knees 50 to 165, nothing clamped, the hips 20 mm a tick or less). The seated
crouch room is 33 mm at the top of the stroke.

Not covered: the game (no launch, no picture), the stance's look, real pedalling cadence against the weight, the cue
on slopes, drops and pegs (the walker's flat flick only), and the hop and Invert bodies (the second coder's).

## The time to touch from the bike's own path, 2026-11-29

Round eighteen. trick_adapter.lua predicted the landing from the take-off sample alone (time_left), right on a flat
hop and wrong anywhere else: off a drop or a roll-off a held Invert or No Hander never let go and the drawing snapped
upright on the touch tick (up to 1.35 m at a tyre), late turns were cut mid-turn, and onto a kerb the touch came early
and cut the poses. Now Ride casts one more read-only probe batch on air steps along the path the tyres will fly, and
the adapter turns its first floor hit into whole steps to the touch. Flat and astride hops decide exactly as before.
It changes ride_runtime.lua, trick_adapter.lua, forces.lua (one export) and bike_runtime_core.lua (one new line), adds
three suites, and changes three. No SDK or C++ change, no new permission, no manifest change. The decisions are
codex-reports/round18-20261129/contract.md, from the design check result-design.txt beside it.

Ride (ride_runtime.lua landing_plan, landing_step, landing_count).
- On an air step that is not a crash and whose wheels did not take the slow path, after the peg block: 8 rays, 4
  chords a hub (front first) along each tyre bottom's path under gravity until it has fallen LANDING_REACH (5 m).
  Since amendment 2: 16 rays, 8 chords a hub, short ones first (below).
  Same query options as the wheel batch; decoded and bound as every batch is.
- The batch cap. Core stops the ride on a fifth batch in one native serial, and an air step can already ask for four
  (wheels, rider tripwire, pegs, faces ahead). Two step-local booleans say whether the tripwire and the peg batch were
  asked for; the landing batch is cast only when the wheels and those come to 2 or fewer, so the ahead batch keeps the
  fourth. On a serial with no room the last cast's rows are carried for one serial only, seen from this step's hubs;
  otherwise the step is 'skipped'. A refused or unreadable batch costs only its own data.
- contact.landing is a frozen {status, carried, carried_seconds, reach, radius, T, rows}, nil on the ground.
- The flight record gets landing_rays (the flight's air steps: fresh, carried, refused, unread, skipped) and
  landing_decided (the adapter's sources, below), read at the touch before the touch step's adopt.

The adapter (trick_adapter.lua touch_steps, path_estimate, wheel_estimate, touch_left).
- touch_steps counts the steps until a gap closes at forces.lua's landing law, with the adapter's own copies of its
  three numbers (C.LANDING_LAW; forces.lua now exports F.LANDING_LAW and a test compares them). It always counts the
  step it is on, so a tyre within the contact gap but rising is a whole flight away, not 0.
- Per hub, the rows in order up to the first that is not clear: a floor-like still hit gives
  k = max(arc steps, touch_steps from the gap); a face or moving ground gives a value for the let-go and re-grip
  only; an unknown row gives that hub nothing. All 8 clear gives a bound from T. (Since amendment 2 any other hit
  is that hub's landing at the arc's own count, and all 16 clear gives the bound; since amendment 3 a face where the
  arc still rises at 1 m/s or more gives that hub nothing, as an unknown row.)
- A path value within 2 steps of the flat rule (RAY_TRUST_STEPS) leaves the flat rule standing: that dead band is what
  keeps flat hops byte for byte. The six late refusals read the refusal value; a roll-off or slow take-off is refused
  only by a real floor hit on its path, never by the bound (since amendment 2, or by a face on it). The three
  let-gos and a turn's re-grip read the safe value. Without path data the refusal is exactly 675d99cc's, and only the let-go and
  re-grip may use the wheel probe's two rays when they see still floor (no bound is made from their 0.75 m reach).
- adapter:landing() is the flight's record: the adopted air steps each source decided (flat, path, bound, wheel),
  the air steps whose path estimate came from a hit that is not a floor (face; amendment 1 counted the steps a face
  shortened the safe value on, amendment 2 the steps a face gave the estimate; since amendment 3 a face met rising
  gives nothing and is not counted) and the step of the first air step whose path
  saw a floor hit. Kept out of counts(), whose new table Ride reads as
  trick input: bumped every air step, every quiet flight would have got a record and a flight line.

The line. Beside the flight line, whose text does not change, Core writes for a record with the new fields:
'[BMX] Landing rays: fresh N, carried N, refused N, unread N, skipped N; decided by flat N, path N, bound N, wheel N;
face N; first path hit on step S' (S is '-' when no path saw a floor; '; face N' since amendment 1). On a flat hop
the path sees the floor from the first prediction, so a flat hop reads 'decided by flat 44, path 0, bound 0, wheel 0;
face 0; first path hit on step 1'.

New suites, and the mutants each was shown to fail.
- landing_ray_tests (Ride; 10 cases with the fixer's two, below). T1: a whole R3 hop with a held No Hander through Core's own per-serial counter,
  never more than 4 batches a serial, none cast where the tripwire and the pegs both were (no room check: the ride
  stops on 'fifth contact batch for one native serial refused'). T2: carry for one serial with this step's hub
  centres, then 'skipped' (carry for two serials; no carry). T3: endpoints on p(t) at T k/4, T c/16 since amendment 2 (one vertical ray a hub;
  one chord a hub; a reach of 3). T13's Ride side: fresh + carried + skipped covers the air steps (carried counted
  as fresh). The refused and unread paths (a refused batch counted as unread).
- time_to_touch_tests (the adapter on hand-built contact tables; 11 cases with the fixer's three, below). T4 touch_steps (a while loop; 25 to 20;
  .65 to .6; .005 to .01). T5 the copies of the law (one copy changed). T8 without path data the refusal is
  675d99cc's, and the kerb's held Invert lets go by the wheel ray (a refused batch read as all clear; the wheel
  estimate in the refusal). T9 the bound (a 0.75 m bound). T10 roll-offs (never refuse them; refuse them by the
  bound). T11 the filters (each dropped; faces refusing). T12 integer steps at the game's 0x3C888888 step (left
  formed from frame.seconds).
- time_to_touch_walk_tests (the walker; 5 cases, about 10 s; 9 cases and about 24 s since amendment 2 and its fixer;
  10 cases and about 41 s since amendment 3). Round seventeen's walker over ride_score_wiring_tests'
  integrated fixture, the sim's terrain answered to every ray through its seam, the real Input, Mapping, adapter,
  Ride, Core flight line and landing line. T7: 36 flat, flat 4 m/s and astride runs (Inverts and No Handers held
  from the start and at the last accepted and first refused picks, the three turns at their edges) give the TAKEOFF,
  TOUCH and LINE lines of 675d99cc byte for byte, and a TRACE line (each tick's drawn pose fields from the first air
  tick, their length and two hashes) the same. The pins were printed by this walker on 675d99cc's own plugin folder
  (the integrator's record run), not computed by the code under test. Each of those runs also has at most 4 batches
  a serial and a landing line saying flat decided every step. The 2 m drop at 4 m/s: on every air step but the first
  (skipped, nothing to carry) the path's value is the true touch exactly, the Invert held from step 46 is done
  (675d99cc: snap 1.355 m), and the line has path N > 0. The 2 m roll-off: a bar picked 26 steps in is too_late
  (675d99cc started and cut it) and an Invert held from step 2 is done (675d99cc: snap 1.355 m). The 0.2 m kerb, see
  below. With every landing batch refused (a named actor), the drop and the roll-off start and refuse as 675d99cc
  did. Mutants: RAY_TRUST_STEPS 0, arc time only, the landing line's sources dropped, no landing line, no room
  check, one vertical ray a hub, and a held Invert letting go one step early were killed; touch_steps only survived
  (below).

Existing suites changed, and why.
- ride_score_wiring_tests. Its integrated fixture answers the 8-ray batch (the only one; the 16-ray batch since
  amendment 2) as it answers every lane,
  and the constructed one answers it clear, as it does the pegs and the faces ahead; before, the fixture raised on an
  unexpected count and every air step read 'unread'. It also counts batches by epoch, can refuse every landing batch
  (for the walker), takes a terrain, a speed and the seam (cross, normal_at) for the walker, and exports its fixture
  (Tests.fixture), as round seventeen's study took it. The late case is rewritten as the contract says: half a metre
  a second off at step 24 used to land inside the re-grip the flat rule gave and read late; the rays now follow the
  pushed path, so it is caught and scores (caught twice, scored twice). A second push, 2 m/s off at step 41, after
  the turn came round and its re-grip was set, lands on step 42: no ray can see it in time and the record says late
  (caught three times, scored twice). The cases that read the Core's flight line take the flight lines only
  (flight_lines), since a real record now gives the landing line after it. 39 cases, 6644 assertions (6642 before).
- ride_fall_tests. 'A fall that keeps losing and finding its wheels still ends' flipped its ground on every batch's
  first ray; the landing batch changed which wheel batches found it (91 steps against at most 36). It flips on the
  2-ray wheel batch only. Same cases and assertions.
- one_hander_integration_tests. The cut Invert's case gave a real record to the Core and wanted one log line; it
  wants the flight line, unchanged, and the landing line after it. Same cases and assertions.

Known, and not covered.
- The kerb. The contract asked for the path's value within -3..+1 steps of the touch on the 0.2 m kerb, a range
  design L's prototype measured with a touch_steps written as a while loop: a tyre under the kerb's plane gave 0 and
  the arc's time stood. The contract's repeat (A1) counts that rising tyre as a whole flight with the cushion, and
  the cushion decides everywhere on the kerb: +4 and +3 steps on the second and third air steps, +2 on every step
  after (the body's own cushion acts against the low ground its wheel rays still see, and the rear tyre meets the
  edge). The arc time alone lies at -3..-1 there. That was this section's first version; amendment 1 (below) changed
  the count and the kerb now reads -1..+2, still outside -3..+1, for a cause the amendment's rules do not reach.
- RAY_TRUST_STEPS = 0 changes no drawn decision in the walker: over 219 runs on the three flat hops and 108 on flick
  hops (every pick from 14 to 30 or 16 to 28, and 1 to 12 on flicks) the lines and the pose traces were those of
  675d99cc with the dead band at 2 and at 0. The sim's path value is the true touch and the flat rule is a fraction
  of a step later, so both cross each NEED on the same step. The mutant is killed by the landing line's 'decided by'
  only. In the game, where a full hop touches on step 44 or 45 against a predicted 45.16, it would decide. After the
  review a hand-built case in time_to_touch_tests pins a decision for it (below).
- On the kerb without path data the held Invert lets go by the wheel ray but is not upright in time: cut, with a
  1 cm snap (675d99cc: 0.78 m). On amendment 2's true kerb (its face vertical) it is done, with no snap; T8 walks
  both kerbs since amendment 2's fixer, and the smoothstep one is still cut with a snap under 5 cm.
- A flight's first air step is often 'skipped': it can fall on a serial with the tripwire and the pegs, with nothing
  cast before it to carry.
- Every number is the sim's integrated body over smoothstep profiles (since amendment 2 the kerbs are true kerbs
  with vertical faces; the drop, the roll-off and T7's astride step stay smoothsteps). Moving ground, slopes, rails, traffic and the
  native cost of the extra batch are not measured. Nothing in this section was run in the game.

After the review (three reviewers, then a fixer). Changed:
- Ride counts an air step the landing block does not reach (the wheels' slow path, or a crash) as skipped, so the
  line's five counts are the flight's air steps. Before, with a wheel reread every third air step, 14 of a hop's 45
  air steps were in none of them (fresh 15, carried 8, skipped 8), and the trial's 'refused + unread under a tenth'
  could not see them. Only on the named-category lane, where the landing block runs; an identity-lane ride still has
  no landing line.
- The adapter's landing record also starts again when support is invalidated. After that no preview is adopted until
  neutral ground primes it again, so a flight with no adopted take-off handed Ride the previous flight's sources.
New cases, each shown failing on the code before its fix or against its mutant (fixer\mutants.py):
- landing_ray_tests 'R6: an air step the landing block does not reach is counted skipped': wheel rereads every third
  air step; the five counts add up to the air steps (reread steps not counted: 'fresh 15, carried 8, skipped 8
  (want 8+14)', the code before the fix).
- landing_ray_tests 'R4: an available batch with its budget out is unread; a hit without its normal is unknown'. The
  budget case reads 'unread', not 'refused': Contact's decode already refuses an exhausted budget, before the
  binding's own check. Mutant killed: every native hit read as a hit (44 hits, 0 unknown).
- time_to_touch_tests 'T7 the dead band': a hand-built path up to 1.84 steps off the flat rule leaves it standing,
  2.16 or more decides, and the bar on the 3.39 m/s hop where the flat rule leaves 22.16 steps (NEED 23) is refused
  with a path of 24 steps and starts with 26. Mutants killed: RAY_TRUST_STEPS 0, 1 and 3. '>=' in place of '>' is not
  pinned: no double makes the distance exactly 2 steps (fixer\edge_search.py), so it cannot change a value.
- time_to_touch_tests 'T11 a sloped still floor' (the reviewer's): a 40 degree floor 2 m off counts 34 steps with
  gravity's share along its normal. Mutant killed: touch_steps with full gravity (33).
- time_to_touch_tests 'A5 the landing record starts again on each take-off and on an invalidation' (the reviewer's,
  with the invalidation added). Mutants killed: no reset at the take-off ('flat 71, path 71' on the second flight);
  no reset on an invalidation.
Left, with the reason:
- The kerb (-3..+1 asked, +2 to +4 measured before amendment 1, -1..+2 after it) was the contract's A1 against its
  T6: A2 said kl = touch_steps(max(gap, 0), ...), and a tyre under the plane it will land on, rising, was then a
  whole flight with the cushion, 2.9 to 6.6 steps late at 5 to 19 cm under (the logic reviewer's probe). Amendment 1
  (below) takes the gap as it is on a kerb-like plane; what is still late there is a different cause.
- Four chords a hub sag below the arc by up to g dt^2/8, 0.15 m on a 3.39 m/s hop (the logic reviewer's figure, not
  walked). A top the tyre clears by less than that (a bench or planter about 0.3 m high, 2 m ahead at 4 m/s) can read
  as a floor hit, earlier than the real touch, and refuse picks that fit; a face there lets a held pose go early. R3
  fixes 4 chords and T3 pins them; more chords or checking a hit against the arc is a contract change. The plaza
  trial's 'decided by' counts are where it would show. (Amendment 2 made that change: 8 chords a hub, the first
  four sagging under 0.01 m on a full hop.)
- A face shortening the safe value was counted as 'path' in the record, so a flat hop beside a wall could read
  'path N' with 'first path hit on step -'. Amendment 1 gives it its own count, 'face N'.
- The landing batch is still cast while the adapter is fenced off (R1's condition is the contract's). The T9 slack,
  the re-grip's whole-step slack, a Core-only case for the landing line and a crash step counted skipped were not
  pinned here; amendment 1 pins them.

### Amendment 1: the kerb's lead, the face's own count, and the four test gaps, 2026-11-29

What was wrong. On a kerb the tyre that lands is under the plane it will land on and still rising, and the count
floored that gap at 0: a whole flight from the plane with the cushion, 2 to 4 steps late on the 0.2 m kerb. And the
cushion was counted against the plane, where forces.lua counts it against the floor the hub's own wheel ray sees,
which over a kerb's edge is the road below. A face that shortened the safe value also set the source to 'path'
(codex-reports/round18-20261129/contract-amend-1.md).

What changed. trick_adapter.lua: lead_of reads the hub's wheel sample (contact.samples, as Forces reads it) and Ride's
two new fields. The plane is kerb-like when the wheel ray met something more than 1 mm further down than the plane
(lead = separation - gap when that is a still floor parallel to the plane and lower, else no cushion), or came back
natively clear with the plane inside its reach (no cushion). Anything else (the same plane, a floor above it as over
a ledge, no samples, a sample Ride could not read, a plane beyond the reach) is lead 0, and touch_steps then runs its
old loop unchanged, gap floored. The kerb-like loop takes the gap as it is, cushions against s + lead when that is in
(0, .65] and ends on the first step with s <= CONTACT_GAP and u > 0. A face that shortens the safe value leaves the
source as it was; touch_left's fifth value says so, and the record counts it as face (amendment 2 replaced that
rule: a face now gives the path estimate, and face counts those steps). ride_runtime.lua: every
'available' landing table, fresh or carried, gets wheel_extra (s.wheel_probe_extra) and wheel_clear (each hub's
native wheel row was 'clear', before wheel_contacts turns a hit it cannot read into a clear sample). The flight
record's landing_decided copies face. bike_runtime_core.lua: '; face N' before '; first path hit on step S'.
contact.samples, the batch cap and the batch order are as they were. T7's 152 pins match untouched.

The kerb, measured (time_to_touch_walk_tests 'T6' the kerb'; estimate minus the true steps left, from the second
air step; near: the landing tyre's hub within 0.1 m past the edge at the touch, far: 0.5 m or more past it):

| kerb, speed | landing tyre, placement | after | before |
|---|---|---|---|
| 0.2 m, 4 m/s, the pinned run, held Invert | rear, edge | -1..+2 | +2..+4 |
| 0.1 m at 2, 4, 6 m/s | rear, near | 0..+3 each | +1..+3, +2..+3, +2..+3 |
| 0.2 m at 2, 4, 6 m/s | front, rear, front, near | 0..+3, 0..+3, 0..+7 | +1..+5, +3..+5, +1..+7 |
| 0.4 m at 2, 4, 6 m/s | rear, near | 0..+2 each | +2..+2, +1..+10, +2..+10 |
| 0.1 m, 0.2 m at 2, 4, 6 m/s | front, far | -3..0 | 0..0, 0..+2 |
| 0.4 m at 2, 4, 6 m/s | front, far | -2..0 | 0..+8 |

The far runs are inside -3..+1; every near run and the pinned run are still late, by 2 to 7 steps. Why, from a
per-step diagnosis (the rule that decided each hub's count, recomputed from the same fields): on those steps the
landing tyre's first row that is not clear is the kerb's face (normal y .07 to .44), and the tyre's true arc clears
the point that chord hit by 1 to 15 cm. That is chord sag, the limit of R3's 4 chords listed above, here hiding the
kerb's top from the tyre that lands on it. A face gives a value for the let-go and re-grip only (A2, A5), so the
safe value is right (within +1) but the path value is the other hub's floor, decided by the same-plane rule (lead 0:
its own wheel ray meets that floor), and that hub touches 2 to 7 steps later. Smaller late steps: 0.2 m at 6 m/s
steps 20 and 21, a hit on the kerb's rounded shoulder (normal y about .65) above the plane, lead 0 by the ledge
branch; 0.2 m at 2 m/s step 36, an unreadable wheel (clear sample, wheel_clear false), lead 0, +3; the last 1 or 2
steps of some runs, both hubs same-plane, +2. The amendment's lower-floor rule itself gives -1 on steps 2 to 25 of
the pinned run, where it read +2. No rule was invented for the face rows: reading a face hit as the kerb's top, or
more chords, is a contract change for the main session. The final check of 'T6' the kerb' asks -3..+1 everywhere
and fails with these ranges; it was not widened. Also late outside the chosen 18 placements: 0.4 m at 2 m/s at 1.83
to 1.86 m (+10), 0.2 m at 4 m/s at 3.80 m (+3), 0.1 m at 4 m/s at 3.92 m (+2); and early: 0.1 m at 6 m/s at 5.70 m
(-6). Runs touching in under 33 air steps (the front tyre strikes the face), landing before the kerb, or with the
hub ending under the top were left out of the sweep.

New and changed cases, and the mutants each kills (codex-reports/round18-20261129/amend-coder, mrun.py).
- time_to_touch_tests (18 cases): 'A2' the same plane under the wheel, a lower floor, and a clear wheel inside its
  reach' against brute-force truths written in the test (a floor 0.2 m lower at 6 m/s: 4 steps, against 8 before, 2
  with no cushion and 3 with lead = separation) kills always lead 0, always no cushion and lead = separation. 'A2' the
  count before the amendment: beyond the reach, over a ledge, an unreadable wheel, no samples' kills a clear wheel
  taken as kerb-like whatever its reach (26 against 33) and an unreadable wheel taken as natively clear (3 against
  5). 'A2' a tyre under the plane and rising is not down' kills the loop ending without u > 0 (1 step against 15).
  T11 kills a face still setting the source. 'A5' a face on a flat-decided step'. 'T9 the bound's whole-step slack at
  the game's step' (T = 11 game steps less one carried step: 10, 9 without the slack) kills the slack removed. 'the
  re-grip's whole-step slack' kills the slack with its sign flipped and a ceil for the floor. 'Core's landing line:
  both sides, one side, neither' kills Core without '; face N'.
- landing_ray_tests (13 cases): 'R4': wheel_extra and wheel_clear are this step's, from the native wheel rows, fresh
  or carried' (the front row alternates natively clear and a hit with no normal, which is a clear sample but not a
  clear ray) kills wheel_clear taken from the samples, a carried table keeping its cast's wheel_clear, and no fields
  on a fresh table. 'R6': the flight record's landing_decided carries the face count' kills Ride not copying face.
  'R6: a crash step in the air has no landing batch and is counted skipped' kills crash steps not counted.
- time_to_touch_walk_tests (6 cases): 'T6' last picks on the 0.2 m kerb' (seven bar taps from NEED.bar-3 to +3 true
  steps left: accepted ones are caught, refused ones had fewer than NEED.bar+3) kills always lead 0; the 2 m drop
  kills a clear wheel taken as kerb-like whatever its reach; T7 kills Core without '; face N'. 'T6' the kerb' fails
  on its final range check as said above. Its other checks pass.
- time_to_touch_tests, seven more cases from the second review (25 cases in all), each for a mutant the suites let
  through before: 'A2' the 1 mm slacks: through the plane, and the reach' (a wheel floor 0.5 mm past the plane is the
  plane, a plane 0.5 mm inside the reach's last millimetre is beyond it, a reach of inf or NaN says nothing) kills the
  through slack removed, the reach slack removed or flipped, and finite(extra) dropped; 'A2' wheel_clear is read for
  the hit's own hub' kills wheel_clear read for the other hub; 'A2' a tilted plane' (20 degrees) kills dist_p without
  the division by n[2] (4 against 8) and dist_s taken from the separation (8 against 6); 'A2' each hub's count takes
  that hub's own lead' kills one lead reused for both hubs (5 against 3); 'A2' lead 0 floors a gap under the plane'
  kills the floor dropped on the lead 0 branch (7 against 8); 'A2' the kerb-like loop's edges' kills u >= 0 for
  u > 0 (1 against 2); 'A5' the face count restarts at the next take-off and at an invalidation' kills face kept
  across either reset. Each was run against the unchanged code (passes) and against its mutant (fails), in
  codex-reports/round18-20261129/amend-fixer (mut_before.log, mut_after.log).
Survived, with the reason: the re-grip slack removed (the count is clamp(floor(k - 2), 2, 4), so every k of 7 or more
clamps to REGRIP_STEPS whatever the slack, and for k of 6 or less k/60*60 is exact in doubles: the 1e-6 changes nothing
reachable; the second review's probe found no difference for k 0 to 400); the cushion's cap applied when s + lead is
not over 0 (that is a tyre under the floor its own wheel ray hit, and Luau's math.min passes over the NaN); the lead's
sign left unchecked (on a level or parallel floor the wheel ray reaches only through the plane, so separation - gap is
(dist_s - dist_p) * n[2] and already over 0); wheel_extra left off a carried table (a
carried table is a clone of the fresh one before it, and s.wheel_probe_extra is set once per ride, so it is the same
number).

Not covered. The chord-sag face rows above. touch_steps' kerb-like loop on a tyre 5 to 19 cm under the plane and
rising is up to 1.08 steps early against the ballistic truth (15 against 16.08 at .05 m and 1.5 m/s): the loop is the
contract's (semi-implicit, ends at CONTACT_GAP), so the case holds it to a brute-force copy of that loop and holds
the adapter's path value (17) within a step of the truth. Nothing in this amendment was run in the game.

After the two reviews (amend-review-terrain: 2946 walks over about 60 geometries; amend-review-tests), what is still
wrong comes from rules the amendment keeps, so it is listed here and left for the contract (the worst runs were walked
again on this code and give the same numbers):
- A face first on the landing tyre's path hides the top from that tyre (chord sag, or a real lip), and the refusal is
  the other hub's floor or the flat rule: +5 on a 0.1 m kerb, +7 on 0.2 m, +12 on 0.4 m, +23 on 0.6 m (2 m/s at
  2.00 m), +31 onto a ledge 0.2 m higher across a pit. On the 0.6 m kerb every barspin picked with 4 to 20 true steps
  left is accepted and cut, and a held Invert is cut with a 0.78 m snap. The safe value is right (the face shortens
  it). The pre-amendment code gives the same.
- When the rear tyre clips a ledge's edge and the bike pitches over, the count from the centre of mass's velocity is
  up to 9 steps late on 2 and 3 m drops (those runs end in a tilt stop).
- Chord sag over ground the arc clears is 30 to 37 steps early (a 0.3 m hump at 6 m/s, the rear chords over a 2 m
  drop's ledge at 4 m/s) and refuses barspins with 37 to 43 steps left.
- The lower-floor rule is 4 to 6 steps early on a 0.1 m kerb at speed (the cushion against the top does act for the
  last steps), the side the amendment allows.
'T6' the kerb' therefore still failed its final -3..+1 check on the near runs, and the plan was 65 of 66 until the
contract decided. Amendment 2 (below) is that decision; the suite passes since.

### Amendment 2: a face on a hub's path is a landing, and 8 chords a hub, 2026-11-29

What the terrain scan found (the second workflow's terrain review, 2946 walked flights, result-amend1.txt). What was
still wrong came from the base contract. Late, up to +23 steps on a 0.6 m kerb and +31 onto a ledge 0.2 m higher
across a pit: four chords a hub sag up to 0.15 m under the arc, so the landing tyre's first row that is not clear was
the kerb's face, and a face was 'let-go only', so the refusal fell to the other hub or to the flat rule; barspins
picked with 4 to 19 true steps left were accepted and cut. Early, down to -37: a sagging chord hit ground the arc
clears (a hump, a ledge top) and counted a landing there. It also found that the walker's 3 cm smoothstep kerb
grounded a hub on the kerb's side in mid-air in 13 to 33 percent of its kerb runs.

What changed (codex-reports/round18-20261129/contract-amend-2.md).
- R3', ride_runtime.lua: LANDING_WEIGHTS = {0, 1, 2, 3, 4, 6, 8, 12, 16}, one frozen table. Each hub's path is cast
  as 8 chords from p(T c/16) to the next: four of T/16, two of T/8, two of T/4, so on a full hop (T about 1.41 s) the
  first four sag under 0.01 m and the next two under 0.04 m. 16 rays in the one landing batch, the front hub's eight
  first; each row's t0 and t1 come from the same table. Nothing else in Ride changes. The SDK's limits, read (not
  changed): plugin_vm.h, 64 raycasts a tick and 1000 m a ray; body_query.h, 32 rays a batch, 64 native casts a tick
  and at most 2 casts a ray; owned_bodies.cpp counts exactly one cast per entered ray. The busiest serial that casts
  the landing batch is wheels 2 + pegs 20 + landing 16 + faces ahead 4 = 42 rays and 42 casts; with the tripwire it is
  2 + 3 + 16 + 4 = 25; the tripwire and the pegs together leave no room (2 + 3 + 20 + 4 = 29, no landing batch).
- A2'', trick_adapter.lua path_estimate: the rows are eight a hub (#rows == 16; any other count is not path data). At
  a hub's first row that is not clear: an unknown row gives nothing (and no bound); a floor-like still hit gives
  k = max(0, kl and max(ka, kl) or ka), amendment 1's lead as before; any other hit (a face, a steep bank, moving
  ground) gives k = max(0, ka), the arc's own count to the hit. The path estimate is the least k over the hubs,
  whatever kind of hit gave it, and serves the refusal and the safe value alike; on a tie the floor's kind is taken.
  The separate face value and its 'shortens the safe value' line in touch_left are gone; touch_left's fifth value says
  the estimate came from a face, and the record's face counts the adopted air steps on which it did (the source is
  'path' or 'flat' as the dead band says). The line's text, the dead band, the bound, A4 and the lead rule do not
  change. A face is a landing for this bike because its wheels are rays: a hub's gravity ray is radius +
  wheel_probe_extra long and a hit up to 0.10 m above the tyre's bottom still counts, so when the tyre bottom's path
  crosses a kerb's face the hub crosses the edge then and the ray jumps to the top (or, deeper than 0.10 m, the frame
  meets the kerb). This reverses contract.md's 'a face only lets go or shortens re-grips, never refuses'.
- The walker (time_to_touch_walk_tests): true kerbs and pits, steps whose faces are vertical, beside the smoothstep
  that T7, the drop and the roll-off keep. Its seam answers each ray exactly: a gravity ray past the edge meets the top
  with an up normal, a ray crossing the edge's plane between the two heights meets the face with a level normal. A
  gravity ray can never meet a face. Every walk counts its grounded steps whose wheel sample has a normal under 60
  degrees from level; the suite's last case prints the count and asserts 0 (141 walks, 0 runs, 0 steps; the scan
  below, 700 walks, 0; 182 walks since the fixer; 421 since amendment 3). On a true kerb the count cannot be anything but 0 (a gravity ray
  is never cut at an edge, and one that starts under the ground meets it at fraction 0 with an up normal), so it says
  something only for the smoothstep walks.

Measured: estimate minus true steps left, from the second air step, on true kerbs (near: the landing tyre's hub 0 to
0.1 m past the edge at the touch, far: 0.5 m or more). 'Before' is pre-amend2's plugin (amendment 1, 8 rays) walked
on the same terrain with the fixture answering 8 rays (amend2-coder before.log); 'after' is this code (after.log, and
the suite's MEASURED and KNOWN lines).

| run | before | after |
|---|---|---|
| 0.2 m, 4 m/s, held Invert (kerb at 4.00 m) | -2..+1 | -2..0 |
| 0.1 m near at 2, 4, 6 m/s (2.70, 4.00, 6.225 m) | +4..+4, 0..+3, 0..+3 | 0..0, 0..+1, 0..+1 |
| 0.2 m near (2.60, 3.90, 6.90 m) | 0..+7, 0..+3, 0..+7 | 0..+1 each |
| 0.4 m near (1.50, 3.50, 6.45 m) | 0..+2, 0..+2, 0..+12 | 0..+1 each |
| 0.6 m near at 2, 4 m/s (2.25, 4.00 m) | +19..+19, 0..0 | 0..0, 0..0 |
| 0.1 m and 0.2 m far at 2, 4, 6 m/s | -3..0 each | -3..0 each |
| 0.4 m far at 2, 4, 6 m/s | -2..0 each | -2..0 each |
| pinned: 0.4 m, 4 m/s, at 4.40 m | 0..+12 | 0..+1 |
| pinned: 0.3 m by 2 m hump, 6 m/s, at 3.20 m | -37..+1 | 0..+2 |
| pinned: 2 m drop, 4 m/s, edge at 4.10 m | -30..+2 | -3..+2 |
| known: 0.6 m, 2 m/s, at 2.00 m | 0..+23 | -4..+3 |
| known: pit to +0.2 m, 2 m/s, at 1.20 m | 0..+29 | +1..+3 |
| known: 0.6 m, 4 m/s, at 3.00 m (far) | 0..+6 | +1..+2 |
| known: 0.1 m, 2 m/s, at 1.75 m (amendment 1's placement) | 0..+3 | 0..+2 |
| known: 0.2 m, 2 m/s, at 2.55 m (amendment 1's placement) | 0..+2 | 0..+2 |
| known: 0.2 m, 4 m/s, at 2.60 m (far; asserted since amendment 3, -3..0) | -3..0 | -39..0 |
| known: 0.4 m, 6 m/s, at 3.90 m (far; asserted since amendment 3, -1..+1) | -1..+1 | -29..+1 |

The sweep's placements come from a scan of 700 walks (0.1, 0.2, 0.4 and 0.6 m at 2, 4 and 6 m/s, the terrain
review's placements; amend2-coder am2_scan_tests.lua, sum_scan.txt, pick_sweep.py). Of its 460 runs that land near,
mid or far, 372 are inside -6..+1; 65 are late by more than 1 (0.1 m 9, 0.2 m 3, 0.4 m 3, 0.6 m 50; never over +3,
and +3 only on 0.6 m kerbs, 17 runs); 35 are early under -6 (0.2 m 7, 0.4 m 15, 0.6 m 13). 18 runs strike the face
more than 0.10 m under the top (a crash, not a landing: 0.4 m and 0.6 m kerbs at every speed) and measured -1..0;
they are not in the sweep. The coder replaced all six of amendment 1's near placements with the scan's; the second
review walked four of them on true kerbs inside the range (0.1 m at 6.21 m, 0.2 m at 3.88 m, 0.4 m at 1.53 m and
5.55 m, each 0..+1), and since the fixer they stand in the sweep beside the scan's (24 runs). The two that do not
(0.1 m at 1.75 m, 0.2 m at 2.55 m) are known limits below. On the pinned runs: on the 0.4 m kerb at 4.40 m, 9 barspins are accepted
and caught and 23 refused, and the held Invert is done; on the 0.6 m kerb at 2.00 m (22 air steps, under the
barspin's need) all 21 barspins and the held Invert are refused; the hump's barspins on air steps 2 and 3 and the
drop's on 36 and 38, refused before, are accepted and caught.

Taken out of the asserted list (the suite walks them and prints KNOWN lines with the measured range and, for each
step outside -6..+1, each hub's first row and the estimate; none is widened into a check). The rules that decide them:
- A grazing apex, late +2 or +3: the 0.6 m kerbs (2.00 m at 2 m/s, 3.00 m at 4 m/s). The landing tyre's arc tops
  out within the contact gap over the top (front tyre bottom 0.605 to 0.607 m over a 0.6 m top, rising 0.1 to
  0.3 m/s), so the wheel is grounded (separation under 0.005 m, rising under 0.05 m/s) 2 or 3 steps before the arc
  reaches the plane that ka counts to. The floor's ka rule of the base contract. Across the scan this is most of
  the 0.6 m kerbs' late runs.
- The lead on the last air steps, late +2 on one step: the 0.1 m kerb at 1.75 m (its last air step: kl 3 against ka
  1 and 2, the bike pitching at 0.9 rad/s) and the 0.2 m kerb at 2.55 m (step 37 of 38: kl 4 against ka 2).
  Amendment 1's lead rule (k = max(ka, kl)).
- A pitching hub path, late +1..+3 on 16 of the pit's 29 steps: the bike pitches nose down from its take-off and each
  hub's path is cast with the centre of mass's velocity, so the front tyre comes down sooner than its arc ('Decided,
  and not built': each hub with its own point velocity). A barspin picked there with 21 true steps left is caught
  late (amend2-coder picks.log). Since the fixer the pit's picks are walked in 'the reviewer's worst late runs': no
  accepted barspin is cut, the held Invert is done or refused, and each late one is named in the PICKS line (LATE
  step 8, 21 left).
- A tyre whose path crosses the face while it is still rising, early -29 and -39: amendment 2's own rule. On the
  0.2 m kerb at 2.60 m at 4 m/s and the 0.4 m kerb at 3.90 m at 6 m/s the front tyre's chord meets the face on the
  first air steps (ka 0 to 2) because the tyre bottom's path crosses the kerb's edge plane under the top on the way
  up (0.156 m over the road at the edge of a 0.2 m kerb). This fixture's wheel is a ray and its body has no shape,
  and forces.lua grounds no wheel rising faster than 0.05 m/s, so the walked bike flies on through the kerb's corner
  and lands 1.5 to 2.3 m past the edge. The contract's 'the wheel is down there and then' assumes a falling tyre; a
  rising one is not grounded by forces.lua, and the game's bike body collides with the kerb's corner there, which
  the walker cannot model. Before this amendment those runs read -3..0 and -1..+1. (Amendment 3, below, decided it:
  such a face gives that hub nothing, and both runs are asserted cases again.)

New and changed cases, and the mutants each kills (amend2-coder spec_mut.json, mut.log; each case passes on this
code).
- time_to_touch_tests (26 cases; 29 since the fixer, below): 'A2'' 16 rows are eight a hub; 8 rows are not path data' (hub 1's row 8 and hub 2's
  row 16 read for their own hubs, row 9 is hub 2's first; the old 8-row layout gives no path estimate and the flat
  rule). 'T11 the filters: a floor gives the landing law's count, any other hit the arc's own time, both refuse' (a
  face alone refuses gated and ungated flights; a face first on one hub and a floor on the other gives the least of
  the two for the refusal and the safe value; a tie is not a face; a face inside the dead band leaves the flat rule
  standing and counts as face; a wall a metre off at its arc's time, where the landing law would count at least 25).
  'A5'' a face step' (the record's face, through the adapter on a flat flight). The seven cases the second review
  asked for stay (the fixer added them); the ones that index rows read the 16-row layout (hub 2's first row is 9).
- landing_ray_tests (13 cases, 2888 assertions): T3 holds the 16 endpoints on p(T c/16), front hub first, each
  row's t0 and t1 from the same weights; T1 and T2 read the 16-ray lane.
- time_to_touch_walk_tests (9 cases, about 21 s; 24 s since the fixer): 'T6' the kerb' (the held Invert, 20 sweep
  runs within -6..+1, 24 since the fixer, the known-limit table); 'the reviewer's worst late runs' (the 0.4 m kerb at 4.40 m within -6..+1; on it and on the 0.6
  m kerb at 2.00 m a barspin on every air step is refused or caught, never cut or late, and the held Invert is done or
  refused); 'the reviewer's worst early runs' (no air step under -3; the barspins refused before are caught); 'no
  walked run has a hub grounded on a face'. T8's kerb (true now, every batch refused): the held Invert is done with no
  snap where the smoothstep kerb had it cut with a 1 cm snap; with no rows the face changes nothing. 'T6' last picks'
  on the true 0.2 m kerb are unchanged in what they check. T7's 152 lines match their pins untouched.
- ride_score_wiring_tests: the fixtures answer the 16-ray lane in place of 8 (refused: 16 rows, 16 casts).
  ride_fall_tests: a comment only.
Mutants: a face that only shortens the safe value (the old rule) is killed by time_to_touch_tests T11 ('the hub's
landing, refusing'), landing_ray_tests R6' and the walker's 'T6' the kerb' (the 0.6 m kerb at 2.25 m reads +19);
a face counted with the landing law by T11 ('refusing: 24 24 path' where the arc says 10) and the walker's 'T6' the
kerb' (0.1 m at 6 m/s reads +3); the old four even chords (4 a hub, 8 rays) by landing_ray_tests T1 (no landing
batch seen) and the walker's T7; eight even chords by T3 ('ray 1 runs from p(T*0/16) to p(T*1/16)'); the weights in
another order (long chords first) by T3 and the walker's 'worst early runs' (the hump reads -37); the greatest k over
the hubs by T11 ('a face at 10, a floor at 20: 10 for both'), R6' and the walker's roll-off (the held Invert is cut).
The walker survives eight even chords; T3 is the case that pins the layout.

Amendment 2's reviews and fixer (codex-reports/round18-20261129, amend2-review-terrain, amend2-review-tests,
amend2-fixer). No plugin rule changed; two comments in trick_adapter.lua were rewrapped. Test changes:
- time_to_touch_tests, 29 cases, 540331 assertions: the tests review's three cases. 'A2'' review: a face or a floor
  10.4 steps along the arc counts 11' kills ka floored for ceil (it read 10); 'a carried face behind the tyre counts
  0' kills a face's k not floored at 0 (it read -1, a negative time left); 'a face row without a position gives no
  estimate and no bound' kills a face that keeps the all-clear bound (it gave a 0.5 s bound). Each mutant passed all
  three suites before. The review's fourth survivor, the old re-grip flag (decided ~= 'flat' or faced), is equivalent
  but for a 1e-6 sliver under a whole step and stays uncovered.
- time_to_touch_walk_tests, 9 cases, 687 assertions, about 24 s: amendment 1's four placements back in the sweep
  (above); the pit's picks walked (no barspin cut, the held Invert done, LATE step 8, 21 left); T8's smoothstep kerb
  beside the true one (cut, snap under 5 cm); the face tally's comment says what it can see; six more KNOWN rows,
  the terrain review's worst runs walked again (the fixer's rerun of rv2_ba and rv2_picks3 read the reviewer's logs
  line for line):

| known run | measured | rule |
|---|---|---|
| stairs up, two 0.2 m steps, 4 m/s, at 2.55 m | -33..0 | a face crossed rising (A2''; asserted since amendment 3) |
| kerb 0.3 m, 2 m/s, at 1.60 m | -32..+1 | a face crossed rising (A2''; asserted since amendment 3) |
| block 0.3 m by 0.12 m, 6 m/s, at 3.70 m | -42..0 | a face crossed rising (A2''; asserted since amendment 3) |
| wall 0.40 m by 0.10 m, 4 m/s, at 3.00 m (the arc clears it) | -37..0 | a face crossed rising (A2''; asserted since amendment 3) |
| kerb 0.1 m, 2 m/s, at 2.75 m | 0..+3 | amendment 1's lead at a face's foot |
| wall 0.58 m by 0.10 m, 2 m/s, at 2.20 m | 0..+20 | a pitching hub path over a thin top |

What the picks cost on them (the terrain review's rv2_ba and rv2_picks3, not asserted here): on the stairs and the
0.3 m kerb the held Invert from step 2 is refused (done before amendment 2; on the 0.40 m wall it is done), and on
those and the wall barspins with 27 to 40 steps left are refused (caught before); on the 0.1 m kerb at 2.75 m the held Invert
is cut (snap 0.111 m) and barspins with 23, 21 and 20 steps left are caught late, as before amendment 2; on the
0.58 m wall barspins with 18 and 17 left are cut (17 cut before). Left for the main session, since each needs a rule
the amendments do not give (amendment 3 decided the first, below): whether a face met while the tyre rises counts (the terrain review's in-memory trial,
'a face counts only when the arc's vertical speed at the hit is under +1 m/s', restored every refused pick above
and kept the walker suite green; at -0.05 m/s the pinned 0.6 m kerb went back to +23), ka at a face's foot in place
of max(ka, kl), each hub's own point velocity, and holding the last good path estimate over an unread batch (the
walker's 0.6 m kerb at 3.50 m and 4 m/s: barspins with 5 and 4 steps left accepted and cut on the flat rule's
fallback; 0 unread in about 935 air steps in the game).

Not covered. The game: nothing in this amendment was run there, and the cost of 16 rays a landing batch is for the
next trials to measure. A tyre that rises through a kerb's corner: the walker cannot say when the game's body strikes
it (since amendment 3 such a face is no longer counted as a landing, so it no longer refuses picks there). The grazing apex and the pitching hub path are the base contract's rules, left as they
are. Moving ground, slopes and rails are not walked; the faces walked are vertical (steep banks and faces at an
angle are covered only by the hand-built normal .45 case).

Two checks of the kerb sweep ('T6' the kerb') that amendment 2 changed, named here on their own: the landing hub's
height over the top at the touch (d, the hub's height less the top and the radius) was held to |d| < 0.035 m and is
now allowed from -0.10 m (-0.10 < d < 0.035), the amendment's own strike threshold: a tyre bottom that meets the face
less than 0.10 m under the top is still a landing; and amendment 1's 'air at least 33 steps' check (a shorter flight
was taken as a strike on the face) was dropped, since the 0.6 m kerbs' flights are 22 steps long and land.

### Amendment 3: a face met while the tyre is rising is not a landing, 2026-11-29

The fault (codex-reports/round18-20261129/contract-amend-3.md, from amendment 2's terrain review: amend2-review-terrain
rv2_ba_after.log, rv2_picks*.log, facewrong.txt, sum2_*.txt). Amendment 2 made a face on a hub's path that hub's
landing. When the bike takes off just before a kerb, a stair, a block or a wall, the rising front tyre's path crosses
the face a few centimetres under its top: the estimate fell to 0 to 7 steps while the bike flew on for 20 to 42 more,
because forces.lua grounds no wheel rising faster than 0.05 m/s, so a tyre going up through a corner is not down.
Barspins with 27 to 43 steps of air left were refused, and a held Invert was refused on the stairs and the 0.3 m kerb
where before amendment 2 it was done. In the review's kerb scan 55 of 860 landed runs read earlier than -6, all from
face steps, at every height from 0.2 m and every speed.

The rule (A2''', trick_adapter.lua path_estimate, RISING_FACE = 1 m/s). At a hub's first row that is not clear and is
not a floor-like still hit, the arc's vertical speed at the hit is v[2] - g t_hit, with t_hit as counted (after a
carried table's shift). Under 1 m/s the face is that hub's landing, k = max(0, ka), as in amendment 2. At 1 m/s or
more the hub gives nothing, exactly as an unknown row: no count, no all-clear bound, its later rows not read, and the
step not counted in face; the other hub, the bound or the flat rule decides. Why 1 m/s: a face is a landing for a tyre
coming down onto it or so near the top of its arc that it will be within a few steps; the pinned 0.6 m kerb at 2.00 m
and 2 m/s (a tyre grazing the lip at its apex) still reads as a landing, where at -0.05 m/s (Forces' own rising
limit, the reviewer's first trial) that kerb went back to +23. Floors, the lead rule, the dead band, the bound, A4, the
16 rays, the batch cap and both lines' text are unchanged; bike_runtime_core.lua's comment above landing_line now says
what face counts.

The runs, before (amendment 2, the suite's KNOWN lines on pre-amend3) and after (the asserted case 'amendment 3: a
face met rising is no landing; the take-offs before a face are in range and keep their picks'), estimate minus true
steps left from the second air step, and the picks after (a barspin tapped on every air step from 2; NEED.bar + 3 is
26 true steps):

| run | before | after | barspins after (accepted, refused, most left on a refused one) | held Invert from 2, before and after |
|---|---|---|---|---|
| stairs up, two 0.2 m steps, 4 m/s, at 2.55 m | -33..0 | -2..0 | 9, 25, 24 | refused, done |
| kerb 0.3 m, 2 m/s, at 1.60 m | -32..+1 | 0..+1 | 13, 22, 21 | refused, done |
| kerb 0.2 m, 4 m/s, at 2.60 m | -39..0 | -3..0 | 15, 25, 25 | done, done |
| kerb 0.4 m, 6 m/s, at 3.90 m | -29..+1 | -1..+1 | 9, 24, 23 | refused, done |
| block 0.3 m by 0.12 m, 6 m/s, at 3.70 m | -42..0 | 0..0 | 21, 23, 22 | done, done |
| wall 0.40 m by 0.10 m, 4 m/s, at 3.00 m | -37..0 | 0..0 | 21, 23, 22 | done, done |

Before, on amendment 2 (the review's picks_summary.txt), barspins with 39 (the 0.2 m kerb), 32 to 34 (the 0.3 m kerb),
43 (the block), 27 to 33 (the stairs) and 37 to 40 (the wall) steps left were refused; after, every pick with 26 or more
true steps left is accepted and caught, and no accepted pick is cut or caught late. Every other line the walker prints
(T7's 152 pinned lines, the sweep's MEASURED lines, the other KNOWN lines, the pinned late and early runs and their
PICKS lines, the drop, the roll-off, T8, the last picks) is the same as on pre-amend3 (amend3-coder walk_pre.log against
walk_new.log). The rising-face rows left the KNOWN table; none stays there.

The rule's own late side (found by walking the terrain review's scan suites again with this code: amend3-coder
spec_scan.json, a3_rv2_*.log, cmp_scan.py, cmp_kerb.txt, late_new.log and late_pre.log; not asked by the amendment). On
the kerb scan (1050 runs, 0.1 to 0.6 m at 2, 4 and 6 m/s) runs earlier than -6 went from 85 to 18 and runs later than
+1 from 79 to 85; on the walls the arc clears or meets, from 163 to 74 early and 164 to 171 late; on the shapes from 71
to 41 early and 253 to 257 late; the drops are unchanged. The new late runs are tall faces close ahead: the front
tyre's path crosses the face rising at 1 m/s or more, so that hub gives nothing, but the tyre then crests the top and
comes down on it within a few steps, while the estimate is the rear hub's floor on the low ground or, on unread steps,
the flat rule: the 0.6 m kerb at 1.80 to 1.90 m at 2 m/s and at 2.75 m at 4 m/s +23 (amendment 2: -10..+2), the 0.5 m
kerb at 1.80 m at 2 m/s +12 and at 2.70 m at 4 m/s +15 (-19), the 0.52 to 0.58 m walls at 2.9 to 3.2 m at 4 m/s +17 to
+19 and at 4.80 m at 6 m/s +20, the 0.4 m kerb at 1.65 and 1.70 m at 2 m/s +2 and +3, stairs up at 1.55 m at 2 m/s +3.
What it costs, a barspin on every air step (steps left at the pick): on the 0.5 m kerb at 2.70 m six picks with 22 to
27 left are now caught where amendment 2 refused them, and 21 and 20 are caught late (19 and 18 cut on both codes); on
the 0.56 m wall at 3.00 m 24 is now caught, 21 and 20 are late and 19 to 16 cut (17 and 16 cut before, 21 to 18
refused); on the 0.6 m kerb at 1.85 m 20 is late and 15 and 14 are cut where amendment 2 refused them (19 to 16 and 13
to 4 cut on both, the batch unread on half the steps). Three
of them are KNOWN rows now (the 0.6 m kerb at 1.85 m 1..+23, the 0.5 m kerb at 2.70 m 0..+15, the 0.56 m wall at
3.00 m 0..+19; the rule that decides: A2''' leaves the front hub nothing, and the rear hub's low floor or the flat rule
decides). Not changed: the amendment fixes the rule and its 1 m/s threshold.

Still known (KNOWN, unchanged by this amendment): the grazing apex on the 0.6 m kerbs (2.00 m at 2 m/s -4..+3, 3.00 m
at 4 m/s +1..+2), amendment 1's lead on the last air steps (0.1 m at 1.75 m, 0.2 m at 2.55 m, 0..+2), the pitching hub
path on the pit (+1..+3) and over the 0.58 m wall (0..+20), and the lead at a face's foot (0.1 m kerb at 2.75 m and
2 m/s, 0..+3: a held Invert cut, three barspins caught late). Not built, as amendment 2 left them: each hub's own point
velocity, ka at a face's foot, holding the last estimate through an unread batch, reading a hub's later rows past a
rising face, a latch, two sightings before a shorter estimate is believed.

Cases and mutants (amend3-coder mkspec_mut.py, mkspec_mut2.py, mut.log; each case passes on this code):
- time_to_touch_tests, 30 cases: 'A2''' a face met while the arc rises at 1 m/s or more gives that hub nothing' (a
  face 10 steps on with the body rising at 4 m/s, 2.37 at the hit: alone nothing and no bound, with the flat rule
  standing the flat rule, beside the other hub's floor that floor's count, a floor behind it not read; rising 2.5 now
  and .87 at the hit, level and falling: the hub's landing at 10, counted in face; at the tyre, exactly 1 m/s gives
  nothing and a hair under gives 0; a carried table's .1 s shift turns .75 m/s at the hit into 1.73 (nothing) and
  2.2 now into .73 (a landing at 9); through the adapter on the flat flight, a face met rising on step 2 is no face
  step and the flat rule decides every step).
- time_to_touch_walk_tests, 10 cases, about 41 s: the six runs above, asserted; three KNOWN rows for the rule's late
  side; the known-limit lines name a face met rising ('face rising'). The pick walks there and in the worst
  late and early runs skip the pose trace (r.trace = false), which they never read, for the suite's time.
- landing_ray_tests, 13 cases, 2888 assertions as before: 'R6': the flight record's landing_decided carries the face
  count' answered its wall on the first 12 air steps, where the arc rises at about 3 m/s, so the face gave nothing
  under this rule and the case's 'face >= 5' failed; the wall now stands on air steps 20 to 31, after the top of the
  hop (face 12). Ride not copying face is still killed by it ('face: record nil, adapter 12').
- Mutants, each killed: the rule removed (amendment 2's behaviour) by the unit case ('a face met rising at 2.37 m/s
  alone') and the walker's amendment 3 case (the stairs read -33); the threshold at -0.05 m/s by 'A5' a face step'
  (its face, met at .94 m/s, is no longer counted), by the unit case with both A5' face cases skipped ('up 2.500, the
  arc at 0.867 m/s'), and by the walker's worst late runs (the 0.6 m kerb at 2.00 m: a barspin with 11 steps left
  accepted and cut); the threshold at 3 m/s by the unit case and the walker (the stairs read -27); the speed taken
  at the step's start by 'A5' a face step', by the unit case with the A5' cases skipped, and by the walker's sweep
  (0.6 m near at 2 m/s reads +19); a rising face keeping the all-clear bound and a rising face counted in face by the
  unit case ('a 0.5 bound', 'not a face step'); the walker lets those two through.

After the checks (the terrain scans walked again with the rule, and an independent final check: round18-20261129
result-amend3.txt, amend3-review-terrain, amend3-final). Confirmed: 66 of 66 suites, flat hops identical to 675d99cc,
the six runs above inside -3..+1 with their picks, kerb runs earlier than -6 down from 55 to 1 of the landed runs,
the drops unchanged run for run, at most 4 batches and 42 rays in a serial. The terrain review found more of the
rule's late side than the three KNOWN rows show, none of it walked by the suite:
- a held Invert from the second air step that amendment 2 refused is cut on the 0.6 m kerb at 3.35 m at 4 m/s (snap
  0.783 m) and on the 0.58 m wall at 4.80 m at 6 m/s (snap 0.111 m); on those and three other tall faces 23 more
  barspins are cut and 10 more caught late than on amendment 2 (the picks with 21 to 11 steps left);
- the 0.6 m kerb at 3.20 to 3.35 m at 4 m/s reads 0..+8 and at 4.57 to 4.80 m at 6 m/s +3;
- a steep bank met rising can be the real landing: on the chamfered 0.2 m kerb (a 0.12 m bank, normal y 0.40 to
  0.50) at 6 m/s at 3.60 and 3.65 m the tyre grounds on the bank two steps after the take-off, and the estimate
  reads +36 where amendment 2 read 0 and +1 (no pick is lost: the only pick step is refused either way);
- the threshold sits in a narrow window: at 0.5 m/s the pinned 0.6 m kerb reads +23 again and a barspin with 11
  steps left is cut; at 2 m/s the late side goes and walls the arc clears read -32 to -36 again.
Taken as it is for this round: on these tall faces close ahead the code before the round (the flat rule alone) was
late by as much and cut the same tricks, and everywhere else the rule only gives picks back. What would fix the late
side is reading that hub's later rows past a face met rising, where the kerb's top shows as a floor; it is the next
piece of work on this, with each hub's own point velocity.

Not covered. Nothing in this amendment was run in the game. In the game (the main session's ten launches of
amendment 1's code) no kerb, ledge or face has been met yet, so this rule has not decided a step there.

### Round eighteen in the game, 2026-11-29

What was run (one PC, the play runtime, a virtual controller playing fixed scripts; claude-chop runs/round18-20261129:
trials18.csv, rows-a to rows-f, tools/flights18.py; cleaned logs round9-20261125/logs9/t1087 to t1130; the first 37 reviewed in
codex-reports/round18-20261129/result-trial-review.txt by a reader who was not told the conclusions and a refuter of
ten claims; the seven repeats read by the main session alone). 44 launches, all whole:
- t1087 to t1096: the code after amendment 1 (8 landing rays, "c31t" trial copies) and c30's files (mod 675d99cc,
  "c30q"), standing hops and the first hops while riding;
- t1097 to t1123: the commit (5816cbd5: 16 rays, the face rules, "c31p") and c30's files: the standing-hop scripts
  again, hops while riding on the plaza and on the gently rising street, and a start 6 m in front of the plaza's
  0.2 m step and facing it (618.87, 200.05, 1073.55, heading 2.7636), with one hop and a held Invert taken 1.4 to
  2.6 s after the pedal starts (chop-tk-a to -g);
- t1124 to t1130: repeats of two scripts after two rides of the commit ended early (below).

What the logs show.

The rays come back. On every flight of the round's code (113 flights with a flight line up to t1123) there is a
landing line, fresh + carried + skipped is the flight's air steps (the air time times 60, within 1), and refused,
unread, bound and wheel are 0. No ride was stopped for a fifth contact batch. The decided counts add up to one step
fewer than the air steps on every line: the record is read before the touch step is adopted, so the touch step is
not in it.

Standing hops are as before. On the plaza's standing-hop scripts (take-off 3.39 m/s up, rise 0.61 m; t1087, t1088,
t1097 to t1104) every air step was decided by the flat rule (path 0, face 0). On the scripts round seventeen also
ran on c30's files (the Invert, the No Hander, the Crankflips, the built tricks, chop-poptricks) the flight lines show
the same tricks, outcomes and refusals; a trick starts up to two steps earlier or later (0.32 against 0.35 s on one
Invert) and the air time reads 0.73 or 0.75 s by where the bike came to rest, as it does between launches of c30's
files. chop-alltricks printed the same eleven tricks, times and outcomes on the commit (t1105) and on c30's files in
the same hour (t1106); two take-off readings differ by 0.01.

Hops while riding are where the flat rule was wrong, on flat ground too. With the bike rolling the hop takes off at
3.5 to 4.2 m/s up and pitched 6 to 10 degrees, rises 0.66 to 0.93 m and is still down in 0.72 to 0.75 s, about a
fifth of a second sooner than the flat rule counts from that take-off. There the path decided the air steps (flat 0,
path 42 to 44; two hops of 0.63 m stayed inside the two-step dead band and were decided by the flat rule, and a few
lower ones were decided partly by the path). A held Invert or Suicide No Hander on such a hop: on c30's files cut 3
of 3 in the riding scripts (t1090 twice, t1092); on the round's code done every time (t1089 twice, t1091, t1093,
t1094 twice, t1096 four times, t1113 four times, t1114). The take-off speed and rise of the same hop are equal on
the two codes within 0.01.

The step. From the kerb start the hops with R3 at 11.0 s and later land about 0.2 m up (air 0.67 to 0.70 s against
0.75 on the flat; those at 10.4 and 10.6 s land on the flat before it). The path decided every decided step. c30's
files cut the held Invert 3 of 3 (t1117, t1118, t1122). The commit never cut it: done in t1112, t1119 and t1120; on
the earliest of these hops (chop-tk-d, t1111 and t1123) the Invert was refused as too late, the flight's own 40
steps leaving it 23 or 24 against the 24 it needs, two of them margin: the player gets no trick there where c30's
files gave a cut one. t1121 (R3 at 11.6 s) flew 0.78 s and its Invert was done; the logs do not say whether it
landed on the step. Every landing line reads "face 0": no air step's estimate came from a face, so the
face-as-landing rule decided nothing in the game. The line cannot show whether a face was met while rising
(amendment 3 gives that hub nothing and counts nothing); t1120's first path hit is on step 3, the only one later
than step 1.

The tick. No cost from the rays shows beyond the spread between launches: by set, the tick-weighted mean, the mean
of the worst one-second means and the highest of them are 3.415 / 3.81 / 4.15 ms (8 rays, 7 rides), 3.408 / 3.80 /
4.59 (16 rays, 20 rides) and 3.413 / 3.77 / 4.53 (c30's files the same day, 8 rides; in round seventeen 3.300 /
3.66 / 3.84). Paired by script the commit ran 0.04 to 0.14 ms over c30's files in 5 of 6 kerb pairs and 0.03 over
on chop-alltricks. t1105 has one tick of 81 ms, logged in the trial harness's own status call
(bmx_playable_entry.lua:3091 from trial_place.lua:24), 20 s before that ride ended.

How rides ended. Most ran to the script's end (the controller going, or the Return). "hit something at N m/s"
ended t1091, t1095 (c30's files), t1107, and every hop that landed up on the step, on both codes, 1.3 to 1.5 s
after the landing (t1111, t1112, t1117, t1118, t1119, t1123): whatever stands about 6 m beyond the step. t1108 and
t1115, the first launch of the kerb start on each set, never rode: the Mount was refused by the ground (slope 52.6
and 38.1 degrees); the same start mounted on every later launch.

The two rides that ended worse than their controls, run again (t1124 to t1130). t1107 (the commit, chop-tr-ride
on the plaza) ended "hit something at 4.2 m/s" 0.44 s after its first hop's R3, in the air, where t1089 and t1090
had ridden the script to its end. Run three more times on the commit, the first two hops were clean each time:
t1130 rode all seven (the held Invert and Suicide on the riding hops done, where c30's files in t1126 cut both
again); t1124 was stopped at its fourth hop by a menu opening while the PC was in use; t1127's third hop came down
after 0.58 s, its one hander refused as too late, and the rider was knocked down, 70 m down the street. t1105 (the
commit, chop-alltricks) ended with the bike on its side 0.67 s after its last hop landed, at 603.9, 1110.5; t1106
(c30's files) had stopped 3.5 m short of there and rode on to its Return. Run twice more on the commit: t1128
stopped where t1106 had, at the same coordinates, and returned; t1125 went on to 604.1, 1111.2 as t1105 had, and its
last hop's flight lasted 1.98 s with a landing line unlike any other: "refused 9 ... skipped 48; decided by flat
36, path 48, bound 0, wheel 34; face 4". Those are the first refused batches and the first face steps in the
game, as when the path rays and the wheel rays meet a vehicle; the ride went on and returned upright. c30's files
in t1129 rode a slower line (its riding hops rose 0.61 m) and ended elsewhere. So what stands at the end of that
script's run decides how its last hop ends, and nothing here shows the round's code ending a ride. What the bike
met in t1105, t1107, t1125 and t1127 the logs do not say.

Not known from these launches: what any ride hit; whether a tyre's path met the step's face; a ledge, a drop or a
rail under the rays; a real hand on a real controller.

## A full hop on a landing, the Crankflip, the Suicide No Hander and the Invert, 2026-11-29

Slice 3 of the controls work makes an R3 hop on a landing rise as high as one from rest, and adds two air tricks on
cells that picked nothing: the Crankflip and the Suicide No Hander. It changes input.lua, ride_input_mapping.lua,
force_stage.lua, forces.lua, score_runtime.lua, trick_adapter.lua, mounted_pose.lua, bike_visual.lua,
ride_runtime.lua and bike_runtime_core.lua, and the suites that cover them. No SDK or C++ change, no new plugin or
Test file, no new permission, and no cell that picked a built trick picks anything else. The decisions are
codex-reports/round17-20261128/contract.md (written by the main session from the round's design study,
result-design.txt beside it); what the coders, reviewers, fixer and final checker returned is result-code.txt.

Why. Round sixteen's trials (the section below) showed the early hop taking off at 3.12 m/s after a 45-step flight
and 2.87 after a 44-step one, against 3.39 from rest: the hop adds hop_delta_speed to whatever speed the bike still
has into the ground, and on a landing's first grounded updates the landing has not yet taken the fall out. An R3
pressed on the touch step itself got the same low hop. Beside that the user asked for more tricks. Of the catalog's
58 names 38 can be reached from the pad; the design study prototyped the ones a BMX rider tries first and measured
each against the no-jump limits the built poses meet. Two passed with the pose machinery there is and take no
control away from a built trick.

P. An R3 hop on a landing rises fully.
- Who gets it. An early hop (hop_early above 0), and an R3 hop pressed on grounded updates 1 to
  LANDING_GIVE_BACK_UPDATES after a flight of HOP_EARLY_AIR_SECONDS (0.10 s) or more. Input counts the grounded
  updates with time since such a landing and sends the update's number as hop_landing (0 otherwise: a first hop,
  after a flight under 0.10 s, past the window, on the pegs, on a zero-second projection, and for a flick hop, whose
  give-back was not measured). Mapping turns hop_early or hop_landing above 0 into the force control hop_give_back,
  a boolean, false with no hop. Stage passes it only as a boolean and only with a hop, and refuses anything else
  with invalid_hop_give_back; Ride sets it false on both peg paths, where it takes the hop away.
- How much. In Forces' hop block: the speed the bike has into the ground along the supporting tyres' mean normal,
  against that ground's own velocity (the samples' surface_velocity, not the solver's biased copy), clamped to 0 ..
  HOP_GIVE_BACK_LIMIT (1.0 m/s) and applied along that normal. Only where EACH supporting tyre's normal is within
  landing.floor_cosine (0.95, about 18 degrees) of world up. The first version gated the mean of the two normals;
  the physics reviewer showed that a front tyre meeting a 30 degree kerb face with the rear on the flat then got the
  cap back while rolling at 4 m/s with no fall at all, and a landing hop onto a kicker's foot rose 0.98 m. Forces
  reports the amount as hop_give_back (m/s, 0 when none).
- The line. Ride keeps the amount on the step the hop is applied and puts it in the flight record as hop_give_back,
  with takeoff_pitch, the bike's pitch on the take-off sample in degrees, nose down negative (both nil for a flight
  with no hop). Core prints ', back 0.26 m/s' after 'hop R3' or 'hop R3 early' when more than 0.005 m/s came back,
  and ends the line with '; took off pitched -12 deg' when the pitch is 5 degrees or more either way: half of round
  sixteen's plaza hops turned out to be made astride a 0.2 m step. Neither takes room from the trick list, and a
  record without the fields prints byte for byte as before.
- Measured offline (two_hop_landing_tests' delayed pipeline, the real Input, Mapping, fold and Stage). A first hop
  standing on the flat: 45 air steps, 3.3866 m/s; astride a 0.2 m step, pitched -12.06 degrees: 44 steps, 3.3867.
  The give-back on grounded updates 1 to 4 is 0.2644, 0.0844, 0.0345 and 0.0194 m/s on the flat and 0.5183, 0.2974,
  0.1209 and 0.0426 astride the step, and every such hop takes off at 3.3867; the early hop gets update 1's amount.
  With the give-back off the flat early hop takes off at 3.1223 (3.12 in the game) and the one astride at 2.8684
  (2.87 in the game). The largest force packet is 28,939 N, with Ride's ahead push about 34.3 kN against the limit
  of 40 kN; the impulse is at most 482 N s against 600. On side slopes of 17 and 18 degrees the sideways speed three
  steps after the pop is at most 0.11 m/s above the same hop without the give-back; at 20 degrees nothing comes
  back. Ground moving up or down under the bike is not counted as fall.
Must not happen: a first hop or a flick hop changed; more than 1.0 m/s or a negative amount given back; anything
given back on the pegs, on a face steeper than 18 degrees under either tyre, or to a hop that is not on a landing; a
true flag with no hop reaching the kernel.

C. The Crankflip (catalog 54): LT+RT with the right stick straight back.
- Adapter. A third turn channel, 'crank', beside the bar and the tail: the drawn cranks turn once backward,
  crankflip = -2 pi smoothstep(progress), in CRANK_SECONDS 0.30 (18 steps), catch by themselves as they come round
  and re-grip in 2 to 4 steps by the time left, as the bar and tail do (the crank is in turn_regrip). Both feet let
  go on a smoothstep over the first CRANK_FOOT_RAMP (0.30) of the turn and carry the foot target name 'hover' exactly
  while their release is above 0; the hands stay on, and the bike's rotation is not reserved, so the left stick
  still turns the bike in the air. NEED.crank is 22 steps (18 + 2 + 2): the last pick on a 44- or 45-step hop is
  step 23. It is exclusive both ways with every turn, pose and itself, re-grips included. Its catch is one event
  {kind authored_channel_catch, channel 'crankflip', direction -1, movement_id 54}; the flight list says caught,
  late or cut. Counts: started_crankflip, caught_crankflip, scored_crankflip.
- Drawing. A new optional pose field crankflip, added to crank_phase in bike_visual.lua's crank and pedals and in
  mounted_pose.lua's pedal spindles only, in whole turns from 0, so a whole turn draws exactly as none (the two
  agree within 1e-6 m at every phase and angle tested). The physics crank_phase never carries it. 'hover' is an
  entry of MP.POSE_TARGETS: the ankle at x +-0.24, bottom bracket + 0.29 up and 0.02 behind it, blended by the foot's
  release exactly as foot_free is. Targets are passed by NAME; an unknown name, a name of the other limb's kind or a
  crankflip that is not finite is refused, and a pose with only a crankflip or only a name composes afresh (MEMO_ZERO).
- Measured (13 crank start phases, re-grips of 2, 3 and 4 steps, through the real poser): worst joint turn-back 1.03
  degrees (limit 2), hips and joint places 0.000 mm out and back, no clamped limb, ankle at most 20.1 cm a tick (the
  built One Footer 32.6, the tailwhip 25.3), feet 7.3 cm or more clear of their own pedal and crank arm once fully
  off and 5.0 cm clear of the other side's, legs 3.5 cm apart.
- Score: channel 'crankflip', name 'Crankflip', base 200. Flight line: 'Crankflip at T s caught'.

N. The Suicide No Hander (catalog 24): LB+RB with the right stick back; slots 3, 4 and 5 snap to it.
- Input. Both shoulders must be down on the step the pick fires: a step whose snap gives 24 with one shoulder
  already let go picks nothing, as LB+RB back did before. There is no waiting rule: one shoulder with the stick out
  picks its own trick at once, exactly as before.
- Adapter. A both-hands pose on the one hander's machine with its own times: entry 0.19 s (12 steps), recovery 0.14 s
  (9 steps), off the step grid on purpose (0.20 + 0.15 entered a step late through float time). Its release is the
  pose's own smoothstep phase, and both hands carry the hand target name 'behind' while it is above 0. Held while
  the stick is held; a tap plays the whole pose; held into the landing it lets go by itself 12 steps before the
  predicted touch (NEED.no_hander_let_go: 9 + 1 + 2) and still counts, with released counted. A tap needs 23 steps
  (12 + 9 + 2): the last pick is step 22. Busy against every other pose and turn. Its event is {kind
  authored_pose_recovery, channel 'no_hander', movement_id 24, side 'both'}; the flight list's name is the
  catalog's, 'Suicide', with done or cut. Counts: started_no_hander, scored_no_hander.
- Drawing. 'behind' in MP.POSE_TARGETS: the palm goes from the grip along a curve through the waypoint (+-0.50,
  1.12, -0.10) to (+-0.14, 1.02, -0.46), the elbow pole goes to (+-0.7, -0.2, -0.7) and the hand turns knuckles
  down and back, all eased by r(2 - r) of the release.
- Measured: tapped 1.18 degrees of turn-back, held 0.00; wrist at most 18.0 cm a tick; fit 0, hips still, no clamped
  limb; forearms 4.6 cm clear of the torso line and 3.2 to 4.3 cm of the thighs and shins.
- Score: channel 'no_hander', name 'Suicide No Hander', base 200. Flight line: 'Suicide at T s done'.

Three authored numbers differ from the contract, on purpose, each because the contract's number failed a measure
(the coder's probes; the suites pin the new ones). The hover ankle is 0.29 above the bottom bracket, not 0.25: at
0.25 a knee turned back 2.2 degrees with the cranks started 60 degrees off level; at 0.29 the worst over 72 start
phases is 1.41. The behind point is (0.14, 1.02, -0.46), not (0.14, 1.00, -0.50): the contract's point was 1.4 cm
out of the arm's reach and the fit moved the hips 1.2 to 1.4 cm a tick. And the hand's path is eased by r(2 - r)
rather than blended straight by the release: straight, a forearm turned 18 degrees back on the tick a tap starts
home.

What the round's review found and what was done (three adversarial reviewers with mutants, then a fixer).
- Fixed: the give-back's gate on each tyre (above).
- Fixed, and older than this slice: one adapter frame refused at its support or actions check left 'observed' on the
  frame before, so every later frame read as a gap and was refused (body_serial_gap) until a stop, with the drawing
  frozen half way through the trick. At 7d6fb151 a barspin froze the bars the same way. The frame is now observed
  before those checks; a refused frame still advances no model time.
- Pinned by new tests: the give-back never negative, both tyres' ground averaged, the kernel's own check of the
  flag's type; the hover target's place (a foot fully off is at least 7 cm from its own pedal and crank arm); Ride's
  check of an adopted crankflip (through a test seam: Ride.new takes an adapter as it takes the mapping and the
  force model); the take-off clear of the flight's give-back and pitch.
- Known and accepted: the Return chord (LB+RB, then R3) made in the air, or held on the ground through a hop, with
  the stick back picks the No Hander, and LT+RT held the same way picks the Crankflip. LB a step before RB with the
  stick already out picks a barspin, and the No Hander pick that follows is refused busy (one more 'busy' on the
  line than before). A Crankflip still turning at the touch is marked cut but is not counted in 'mid-turn touch',
  which reads the reserved rotation the crank does not take. A face under the 18 degree gate still gives a little
  forward speed back within the window (0.35 m/s at 4 m/s on a 10 degree face under the front tyre): that follows
  from measuring along the mean normal. The peg path's first hop_give_back = false line guards no reader today.
- Left for part I of the round (below): the window's length after drops, and a curved flick through the back cell.

### Part I: the Invert, and three follow-ups of the reviews

Part I adds the Invert (catalog 22) on LB+RB with the right stick to the right, lengthens the give-back's window
(F1), and makes two cells wait a moment before they pick (F2, F3). It changes input.lua, score_runtime.lua,
trick_adapter.lua, bike_visual.lua, ride_runtime.lua, bike_runtime_core.lua, grind_probe.lua and bike_spawn.lua, and
the suites that cover them; mounted_pose.lua is not changed. The decisions are
codex-reports/round17-20261128/contract-part-i.md (from the Invert study, result-invert-design.txt beside it); what
the coders, reviewers, fixers and final checkers returned is result-part-i.txt and result-f3.txt.

Why. The user was asked whether a trick may draw the bike laid over in the air while its physics stay upright, and
answered "Yes, in the air" (2026-11-28). The rule this round builds from that: on every step on which the wheels
measure grounded, the drawing is the physics. The Invert study then measured which looks hold up on the rider there
is: only a rigid roll of the whole drawn bike and rider passes every measure (304 of 304 runs of the study's skeptic
for 90 degrees about the hips). Every split, the bike rolled further than the rider, fails at pedal-down crank
phases and at full bar lock (the best of them 34 of 80 runs), and turning the bars alone only stands the front wheel
up. So what is built reads as a lay-out, bike and rider on their side together, not as a tabletop with the bike
flattened under an upright rider: that needs knee machinery for each leg which nobody has built.

I. The Invert.
- Input. snap(set 2, slot 2) is 22, with no bar or tail turn; slots 3 to 5 stay the No Hander, slot 6 picks
  nothing. One shoulder with the stick right still picks its own One Hander at once. The Invert waits two steps
  before it picks, and its both-shoulders rule is a latch, not a reading on the pick step (F3 below).
- Adapter. A pose on the one hander's machine: INVERT = {id 22, enter_seconds .19, recover_seconds .14,
  least_hold_steps 1}. Nothing lets go and no limb gets a target name; the target gains trick_roll = INVERT_ROLL
  (pi/2) times the pose's smoothstep phase, 0 when idle and exactly 0 on every grounded step, where the machine
  starts afresh. The least hold is general but runs only for a spec that has it: the recovery may begin one step
  after the step the entry reaches full at the earliest, whatever the stick, a tap or the let-go say. Without it a
  tap gives the phases .996, 1, .961 and a rider rolled 90 degrees turns a joint back 3.09 degrees (limit 2); with
  it the worst is 0.00 standing still and 1.41 with the cranks pedalled or the bars swept. Held while the stick is
  held; a tap plays the whole pose; held into the landing it lets go by itself 12 steps before the predicted touch
  (NEED.invert_let_go) and still counts, with released counted. NEED.invert is 24 steps (12 + 1 + 9 + 2): on the
  full hop the last accepted pick is step 21 on both a 44- and a 45-step flight, a held one lets go 34 steps up and
  is upright on 43. Exclusive both ways with every turn and pose, re-grips included. Its event is {kind
  authored_pose_recovery, channel 'invert', movement_id 22, side 'both'}; counts started_invert, scored_invert.
- Drawing (bike_visual.lua only). A new optional pose field trick_roll, in radians (valid_pose: finite and within
  pi; not one of the neutral fields). V.trick_frame(com, q, pose) turns the measured frame about the bike's own
  forward through V.TRICK_ROLL_PIVOT = {0, .958, -.288}, the neutral pose's hips: q' = q {0, 0, sin(r/2),
  cos(r/2)}, com' = com + q (P - C) - q' (P - C). With no roll it hands back the very objects it was given, so the
  untouched path is the untouched numbers (12,000 comparisons equal number for number); a refused roll gives nil.
  from_sample uses it; V.matrices and posed_point never read the field, so the pegs and the parked bike's rest
  frames stay on the physics body. A positive roll turns the bike's up toward the rider's right, for the stick
  pushed right. Because the pivot is the hips, they do not move through the roll (0.14 mm at worst through the real
  poser), the best case if the game's camera follows a bone.
- Ride. The target's roll is checked like the other targets (finite, within pi/2 + 1e-9, else the stop) and copied
  into the pose only when it is not 0, the wheels are off the ground and the pegs are not answering. presentation
  keeps the previous roll, as it keeps the crankflip, so an air step with no candidate does not stand the bike up.
  THE GROUNDED CLEAR sits in observe right after wheel_contacts, before anything can return: on a step measured
  grounded, either wheel, s.pose loses trick_roll whether the step's command is then admitted, refused, held back
  by the native inbox, or has no candidate. The stop and the lost-support clears cover the roll too.
- Core. pose_step hands the poser the same turned frame the bike is drawn from, trick_frame on the body's numbers
  with the rotation normalized as from_sample normalizes it, as a table of doubles: as a vector of single floats
  the grips were 3.17e-5 m off the drawn bars 900 m from the origin, as doubles 1.14e-13. With no roll it passes the
  body's own objects, as before. The parked bike's first frame gets the last pose without its roll. The flight line
  needed no change: 'Invert at T s done', or 'cut'.
- Readers. grind_probe answers 'trick_active' while the roll is above .001 either way, so the pegs take no rail
  under a bike drawn rolled (the one place the drawn roll reaches anything but the drawing); bike_spawn's same_pose
  compares the roll, nil being 0.
- Score: channel 'invert', name 'Invert', base 200.
- Measured offline (the fit-continuity suite, 224 judged runs through V.trick_frame as Core calls it: eight crank
  phases, steer 0, 0.30 and 0.56 either way, both signs of roll, tapped and held, the cranks pedalled, the bars
  swept lock to lock): hips and joint places 0.00 mm out and back, nothing clamped, grips and pedals within 1.4e-14
  m of the drawn bars and pedals, wrist at most 6.9 cm and ankle 20.6 cm a tick, every clearance equal to the
  unrolled run's, no drawn point below the unrolled run's lowest. The largest drawn motion in a tick is 26.6 cm, a
  tyre during the recovery (the built Tailwhip 51.1). A rolled tick costs from_sample 19.6 us against 17.7 upright,
  and Core about 1.0 us; the poser tick is a memo hit either way. A tick with no trick gains one table read and a
  few comparisons.
Must not happen: a roll drawn on a grounded step or on the pegs, whatever the adapter or the command's fate; a roll
past pi/2 adopted; the older poses' timing changed by the least hold; the rider posed on a frame other than the one
the bike is drawn from.

F1. The give-back's window is 8 grounded updates, not 4 (LANDING_GIVE_BACK_UPDATES). Slice 3's physics reviewer
showed that after a drop the landing takes longer to settle: after 1 m an R3 on update 4 took off at 3.3868 m/s and
on update 5 at 3.0763; after 2 m, 3.2043. With the window at 8, updates 1 to 8 take off at 3.37 to 3.40 after both
drops, and update 9, with nothing back, at 3.35 or more. On the flat nothing given back on updates 5 to 8 takes a
hop past 3.3868 (update 6 gets 0.0108 m/s back). Known and accepted: at the foot of a 30 degree face behind a 3 cm
blend the front tyre's contact normal is under the 18 degree gate, and an R3 on update 6 there gets 0.617 m/s back
and rises 1.389 m against 1.349 without; the window of 4 had the same exposure on its four updates. And rolling off
an edge the window still ends in a step (update 8 takes off at 3.3868, update 9 at 2.6804): F1 moves it, the
landing-rays slice is to remove it.

F2. The Crankflip waits. A thumb's curved flick to a back diagonal is read straight back for one or two steps on
its way; at 7d6fb151, the back cell unbuilt, the selection followed it on to the Tailwhip, and slice 3's Crankflip,
committed on its first step, took it (slice 3's plumbing review: 's5 180>135' and seven more). A selection whose
snap is 54 now commits only once it has waited CELL_SETTLE_SECONDS, 2 steps, so on the third step the stick is out
in the cell, or at once when the stick is let go or the selection closes; until then it stays open and follows the
stick. The wait is timed from the selection's opening or the press that renewed it, so triggers pressed after the
stick wait from the press, and a selection already open longer commits on its first step in the cell. Compared with
half a native step to spare, because Mapping's whole milliseconds make two steps 33 ms. All sixteen swept cases
match 7d6fb151 again. Cost: the stick must be out by step 21 for the last Crankflip of a full hop.

F3. The Invert waits too, and its both-shoulders rule is a latch. Part I's contract said the Invert need not wait,
because no built cell is reached through its cell. That was wrong: LB+RB's slots 3 to 5, the No Hander's, are
reached through slot 2 from the right. Part I's controls reviewer swept LB+RB with the stick at 90 degrees for k
steps and then on to 135 or 180 (probe_sweep2.lua): at 1ab6e55d k = 1 and 2 picked the No Hander on the next step,
and the Invert, committed on its first step, took all of them, the bike drawn rolled and the No Hander refused busy.
- The wait. The one constant CELL_SETTLE_SECONDS now covers a selection whose snap is 54 or 22, with F2's rule
  word for word. k = 1 and 2 give the No Hander back on its 1ab6e55d step. k = 3 is the Invert, with the No Hander
  pick after it refused busy; a stick that stays within the slot's hysteresis (110 then 115 degrees, say) sends no
  second pick at all.
- The latch. The No Hander's rule, both shoulders down on the step it picks, cannot be read on the pick step of a
  trick that waits: a rider who pressed both, pushed right and let everything go within two steps lost the Invert
  on the let-go step, which a Crankflip's tap keeps. For 22 the rule is a latch (_trick_latch): set on a step of the
  pending selection with both shoulders down and the stick at trick_rearm or more, the read slot in the Invert's
  cell; cleared on any pending step whose snap is not 22, on a pick, on a drop, and with the gestures (take-off,
  landing, reset, lost focus, a menu). So a tap picks on the let-go step whether the shoulders go up with the
  stick, a step before it, or stay down. A shoulder let go before the stick got there picks nothing, a stick moved
  on to the No Hander's cells with a shoulder up picks nothing there, and both shoulders pressed only on the let-go
  step pick nothing (part I as first built picked there; the No Hander still does). The No Hander's own rule is
  unchanged.
- LB, then RB a step later, with the stick right and held: the One Hander Left at once, and the Invert pick two
  steps after RB's press, refused busy.
- Cost. The stick must be out by step 19 for the last Invert of a full hop. On the offline walker over 34 tick
  phases: out 340 ms after the R3 it is picked on 34 of 34 (flight step 20 or 21); at 360 ms it is too late on 20 of
  34; at 380 ms on all 34.
- Measured. probe_sweep2's 1552 cases through the real Input, Mapping and Ride: against 1ab6e55d no pick other than
  a 22 or a 54 is lost or moved; against part I as first built 69 cases differ, all LB+RB (59 pick the 22 later, 10
  lose it: the six that pick the No Hander again, and four where the stick moved on to a slot that never selects).
  The reviewer's 2241 sequences at the Input level, at 1/60 s, 16 ms and 17 ms steps: for k = 1 and 2 no pick that
  1ab6e55d made is lost, moved or changed, and the Crankflip's cells are untouched. A tick with no selection pending
  returns before any of this; a pending step gains one comparison and at most one write.
Must not happen: a pick other than the Invert's own or the Crankflip's moved or lost against 1ab6e55d by the wait;
the Invert picked with a shoulder that was never down while the stick was out in its cell; a latch outliving its
selection.

What part I's reviews found and what was done (three adversarial reviewers with mutants, a fixer and a final
checker; for F3 a fixer, one adversarial reviewer, a second fixer and a final checker).
- Fault, fixed by F3: the curved flick through the Invert's cell (above).
- Fault of F3's first version, fixed in its second pass: the latch was set only with the stick past
  trick_threshold. The stick pushed right alone and both shoulders pressed as it eased to 0.6 then never picked the
  Invert, with both held for the rest of the flight, though the same pads pick the No Hander and the Crankflip
  (probe_b.lua, 12 cases). It is set at trick_rearm or more, where the read slot still holds the cell.
- Pinned by new tests, the code being right: the grounded clear above the native inbox's return (a mutant that
  moved it below drew the bike rolled 1.05 rad on a backpressured touch) and on a refused touch of the front wheel
  alone; the drawn hips within 1 mm of the unrolled run on every step of every Invert run (0.143 mm as built; a
  pivot 1 cm lower moved them 14.0 mm and only a check of the literal numbers caught it); the 'same' rule under the
  wait, for 54 (f5) and for 22 (f10); the latch's clear on a pass through slot 1, forward-right, which never selects
  (f9); the curved flick (f6), the held stick at three step lengths (f7), the taps (f8), no latch across a landing,
  a lost focus, a menu or an ended selection (f11).
- Mutants: the first F3 fixer's fifteen and the reviewer's twelve each failed a case, but for two of the
  reviewer's, the fault and the slot 1 gap above, both closed since. After the second pass the final checker ran
  six on the final code (no wait for 22, part I's live rule, no clear, the threshold latch, the latch kept through
  slot 1, a wait for 24 too): each fails a case. The first fixer's fifteen were not run again after the second pass.
- Left as they are: two mutants that change nothing a test could see (the Invert's air idle used on the ground,
  which no ground step hands to the machine; and the fit suite driving its own copy of the Invert's phases, which
  trick_catch_blend and ride_score_wiring pin against the adapter's).

Known and accepted for the Invert, until the next slice reads the time to touch from the landing rays.
- A touch nothing predicted (a drop of more than about 6 cm, a landing higher than the take-off, a take-off slower
  than 1 m/s up) while rolled: the grounded clear puts the drawing on the physics on that tick with no blend, up to
  1.36 m at a tyre, the hips still. The flight line says 'cut'. On such flights a held Invert does not let go by
  itself.
- The left stick still turns the bike in the air under the Invert, as under the Crankflip and the poses: only the
  bar and tail turns reserve the rotation. The physics body can yaw while the drawing is rolled.
- With a ground presentation still easing in the first air steps (pitch, lift, shift after a slope take-off) the
  hips are off the pivot and swing with the roll, 2.7 mm at a pitch of 0.21 rad.
- The first rolled step draws a tyre's side wall 0.47 mm below the physics wheel's bottom; no later step goes lower.
- The peg path's trick_roll = nil cannot be reached through the real modules (a peg candidate invalidates first,
  and the probe refuses while rolled); it guards no reader today.
- LB, then RB a step later, with the stick right, and everything let go on the next step: the let-go step sends the
  One Hander Right, which the adapter refuses busy beside the One Hander Left, and no Invert pick is sent. LB was
  used up by its One Hander, so that step's chord is RB alone. As at 1ab6e55d.
- A thumb that rides up to forward-right (slot 1, which never selects) within the wait's two steps gets no trick, as
  before part I; held three steps in the cell first, it has the Invert.
- A selection opened in LB+RB's unbuilt left cell (slot 6) has already waited when the stick comes round to the
  right, so the Invert commits on its first or second step there. The Crankflip's wait has the same rule.
- Not known offline: how the roll looks in the game, what the game's camera does with it, and how the two-step
  wait feels on a real thumb.

### Round seventeen in the game, 2026-11-29

44 launches, t1026 to t1069, standing hops on the plaza after the usual Mount: candidate sets c30p and
c30p-plaza-gear (c29's sets with the mod of c0349520), the play runtime. Batch a, t1026 to t1032: each new scenario
once. Batch b, t1033 to t1037: five of them on c29p-plaza-gear, the mod before. Batch c, t1038 to t1069: the picture
scenarios, the new scenarios twice more, the older trick and forgiveness scenarios, getting off and on again. In every
launch the mod loaded once, there is no ERROR line and the game's Shutdown line is there; no crash file was written.
43 rides ran to their scenario's end; t1037, on the mod before, ended 1.5 s early when the rider was knocked down in
the air on chop-th-landhop2's last hop (cause not known; that hop has no flight line). The predicted lines are the
offline walker's (result-f3.txt, 'scenarios'), 34 tick phases on flat ground. The round's reading was reviewed by two
blind readers and a refuter (result-trial-review.txt); what they corrected is in the text below.

The new cells, three launches of each scenario on the candidate: every flight line is one of the walker's
alternatives but for the two things the walker does not have, the 44-step flights astride the plaza's 0.2 m step
('Air 0.73 s', 'took off pitched -12 deg') and 'caught late' (below).
- chop-th-invert (t1027, t1043, t1062): Invert at 0.25 s done (the short tap, picked on the let-go step); at 0.28 s
  done (held past the touch); at 0.33 or 0.35 s done (the last accepted press); no trick, too_late 1 (40 ms later);
  One Hander Left at 0.27 s done, busy 1 (LB, then RB); Barspin Left at 0.17 s caught, busy 1.
- chop-th-crank (t1028, t1044, t1063): Crankflip at 0.33 or 0.35 s, at 0.20 s and at 0.38 s; no trick, too_late 1;
  Barspin Left at 0.17 s caught, busy 1.
- chop-th-nohander (t1029, t1045, t1064): Suicide at 0.28 or 0.30 s, 0.13 s and 0.17 s done; Barspin Left at 0.17 s
  caught, busy 1; no trick, too_late 1.
- chop-th-built (t1032, t1048, t1067): the eight older tricks at their times (Barspin Left and Right, Whip Right and
  Left at 0.28 or 0.30 s caught; One Hander Left 0.17, Right 0.28 or 0.30; One Footer Left and Right 0.35 or 0.37 s
  done). It was not launched on the mod before; the comparison is the walker's.
- chop-th-invertpic and chop-th-pic2 (t1026, t1038 to t1042): F2 and F3 in the game. LT+RT with the stick back for
  one event and then on the back-right diagonal gives Whip Right at 0.30 or 0.32 s, not a Crankflip; LB+RB with the
  stick right for one event and then back gives Suicide at 0.15 s, not an Invert; the held Inverts come at 0.15 or
  0.17 s and 0.25 or 0.27 s, once at 0.13 s (t1039, a step before the walker's earliest).
- On the mod before (t1033, t1034, t1035) the same presses give 'no trick' with unbuilt 1; the One Hander Left at
  0.27 s and the Barspin Left at 0.17 s of those scenarios are picked on both, with unbuilt 1 there where the
  candidate says busy 1.

'caught late' is in the game for the first time, and it was a fault of this round. The Crankflip's last accepted
press says 'Crankflip at 0.38 s caught' on the flat (t1028, a 45-step flight) and 'caught late' astride the 0.2 m
step (t1044 and t1063, 44 steps), where the Barspin's last accepted press (chop-tw-start, 0.37 s, t1053, astride the
step too) says 'caught'. The cause: CRANK_SECONDS is .30, 18 steps to the bit, and the game sends its own step, the
float32 0x3C888888 = .01666666567 (16666666 ns: Engine/Game/Settings/simulation_time.h; a recorded native frame
pins it, and it is not the float32 nearest 1/60, at which the fault would not have shown), 18 of which come to
.29999998 s. The turn came round on its 19th step, so the pick 23 steps up ended its re-grip on step 44, the touch
step of the shorter hop; NEED.crank counts 18. The suites carry 1/60 as a double, whose 18 steps come to .30
exactly, so none saw it. Fixed after the trials (trick_adapter.lua, TURN_SLACK): a turn ends on the first step whose
time gone is within 1e-5 s of its time, as steps() counts; that reaches every step Ride admits (within 1e-7 of 1/60:
18 of the shortest are 1.8e-6 s short). Every step before the last keeps its value, and the bar's 18.6 and the
tail's 20.4 steps are a third of a step and more from a whole one. trick_catch_blend_tests: the fixture and
game_flight take a step, and game_flight checks that the frames carry it. Four new cases, at the double, the game's
step and the shortest and longest admitted: the pick 23 steps up has its catch event on 43 on 44- and 45-step
flights, and every pick of the Crankflip and the No Hander (tapped and held) walks to the same last picks; each turn
channel comes round on its 19th, 21st and 18th step; the cranks are a whole turn round, exactly, from the catch
step; every accepted Crankflip has its event on the same step at the game's step as at the double. Mutants killed:
no slack, 1e-6 (the first fix; the shortest step), half a step (the tail a step early), the angle not snapped on the
catch step, the frames not carrying the step. The fix was checked by a reviewer with a sweep of every step-sum
comparison in the plugin folder, a mutation tester and a skeptic of the diagnosis (result-f4-check.txt): on the real
adapter only the unfixed Crankflip at 0x3C888888 ends on the touch step, and no other trick moves at any step. The
sweep's other finds, left as they are: the manual and nose throw limit of 1 s (forces.lua, prior_throw <
manual_pull_seconds) lasts 61 steps at the game's step and 60 at the double, the suites' physics run at the game's
step so offline and game agree; several strict comparisons sit on a whole step with equal counts today (input.lua
hop_flick_seconds .30, held_score.lua GAP .10 and GROW_WINDOW .50, pump.lua .15, measured_landing.lua .5,
ride_runtime.lua .1, forces.lua .4 and .5); HELD_SLACK and LIFT (1e-6) reach the game's step but not the shortest
admitted.

The fix in the game: batches d and e, t1070 to t1086, 17 launches on candidate sets c30q-plaza-gear and c30q (the
mod of c263ce5a), each whole, no ERROR line, the Shutdown line, no crash file. Batch d: chop-th-crank four times
(t1070 to t1073), chop-tw-sides, chop-th-built, chop-th-invert, chop-th-nohander, chop-poptricks, chop-th-landhop2
and chop-getoff (t1074 to t1080): every line as in batches a and c, the get-offs 2.3, 2.2 and 2.3 s. It did not
reach the fault: the press at R3+380 ms falls on step 22 ('at 0.37 s') or 23 ('at 0.38 s') with the pad's phase (R3
and the press are on one 20 ms grid, 22.8 steps apart), and both astride launches (t1070, t1073) had 0.37, which
finished in the air before the fix too. Batch e: chop-th-cranklast (new: the press at R3+380, +400, +360, +380 and
+400 ms; +400 is 24.0 steps and was refused too_late in every launch, so it added nothing), four launches on the fix
and two on c30p-plaza-gear, the mod before it. t1081, on the fix and astride the step ('Air 0.73 s'), has 'Crankflip
at 0.38 s caught' on both its +380 flights, where t1044 and t1063 said 'caught late'; t1083 has the same on the
flat; the other four launches, both of the mod before among them, picked at 0.37. In the game so far: a pick on step
23 of a 44-step hop is late in two flights of two launches before the fix and caught in two flights of one launch
with it.

A hop on a landing. On the candidate every R3 hop pressed on a landing or just before it takes off at 3.39 m/s and
rises 0.61 m, with the speed given back in its line; the hop past the window takes off at 3.38 m/s with nothing
back.
- chop-th-landhop (t1030, t1046, t1065) and chop-tf-landhop (t1051): 'hop R3 early, back 0.52 m/s' astride the step,
  'back 0.26 m/s' on the flat (t1065, the walker's number).
- chop-th-landhop2 (t1031, t1047, t1066), R3 on the landing's grounded updates, all three astride the step: back
  0.30, then 0.12 (t1047, t1066) or 0.30 again (t1031, its line folded: the press fell on the update before), then
  0.04 or 0.02, then 0.01 m/s: the offline table's amounts for the step. The walker's flat amounts for this scenario
  (0.26, 0.08, 0.03 or 0.02, 0.02 or 0.01) have no game check.
- The mod before: 3.12 m/s for both early hops (t1036, rise 0.52 m), 3.27 and 3.34 m/s on the landing's updates
  (t1037); round sixteen had 3.12 and 2.87 (t997, t1014, t1018).

The older scenarios pick what they picked on c29 (round sixteen's launches of the same scenario): chop-tf-release
t1049, chop-tf-early t1050, chop-tf-landmanual t1052 ('landing manual 1' twice), chop-tw-start t1053, chop-tw-order
t1054, chop-tw-tap t1055, chop-tw-hold t1056, chop-tw-norecentre t1058, chop-poptricks t1060, chop-alltricks t1061:
the same tricks in the same order, times a step apart at most (a whole launch shifts by a step together: the pad's
events against the game's update clock). The differences: chop-tw-sides' last flight (t1057) is 'Crankflip at 0.32 s
caught' where t1025 said 'no trick', unbuilt 1 (that press is the Crankflip's cell); chop-tf-landhop's early hops
rise fully; chop-flickhop's second flick (t1059) reads 0.65 and 2.14 m/s where t1009 read 0.60 twice (round
fifteen's t964 read 0.60 and 0.65 too: the stick's speed as sampled); chop-alltricks' last hop, a flick while riding,
flew 0.75 s where t1011's flew 0.23 s onto something higher, 14 m away (the ride differs, not the mod).

Getting off and on again (plain c30p): chop-getoff t1068 rode three times and got off in 2.2, 2.7 and 2.2 s (t1023:
2.2 three times; the 2.7 was not looked into). chop-again t1069: traffic knocked the rider down on the street, the
mod returned to the board, the second Mount rode and its Return placed the rider on the board beside the step; its
only earlier launch (t1024) had the second Mount blocked. A tick costs 3.15 to 3.59 ms on average on both mods, 0.01
to 0.04 ms more than round sixteen on the same scenarios; the worst one-second means are 4.19 ms (t1042, t1061)
against 3.86 before, the longest ticks 9.4 to 9.7 ms against 12.3 and 14.0.

The pictures. t1026's 23 s and 29 s pictures were to show the Invert and show the bike upright on the ground. The
walker assumed pictures at 23.00 and 29.00 s of the scenario's clock; measured over 28 launches (t995 to t1027,
tools/picclock.py: each picture file's write time against the launch's first R3 flight line) they are written at
3.65, 9.68, 15.73, 21.76, 27.80 and 33.85 s, sd 0.15 s, and one launch's pictures move together. chop-th-invertpic
was rewritten at 04:47: its Invert flights leave at 21.22, 27.08 and 33.48 s, so the full roll falls on the 23 s
picture for a launch on the mean, on the 29 s picture for one 0.17 s early and on the 35 s picture for one 0.17 s
late. chop-th-pic2 (new) places a Crankflip and two held No Handers the same way. With them (t1038 to t1042):
- the Invert at full roll (t1038's 23 s picture): bike and rider laid flat on their side together at about hip
  height, hands on the grips and feet on the pedals, the camera level and on the rider, nothing in the ground; about
  80 degrees in t1040's 23 s picture and near full in t1039's 35 s picture. It reads as a sideways lay-out, bike and
  rider turned together, not as a tabletop;
- the Invert coming back: about 45 degrees in t1039's 23 s picture (0.08 s before the touch by the picture's clock)
  and about 25 and 40 degrees in t1038's and t1040's 29 s pictures, a few steps before the touch. The rule is let go
  34 steps up, upright on 43; a picture's time is good to about 0.15 s, so these show the un-roll under way close to
  the landing and cannot show the touch step. Every picture taken on the ground is upright;
- the Crankflip mid-turn (t1041's and t1042's 23 s pictures): both feet off and wide of the cranks, hands on the
  bars. In a still it looks like the Whip's legs; the cranks' turn cannot be seen in one picture;
- the Suicide No Hander (t1041's 29 s picture): both hands off the bars, behind the hips.
The game's own D-pad hint in the bottom-left corner shows whenever no score has been made yet, on both mods.

Older things seen again, not of this round: the Return's lines at a ride's end are cut by the 50-lines-a-second cap
in 13 launches (the pictures show the rider back on the board), and five rides end with 'force guard refused' at the
moment the pad is unplugged; both as in round sixteen. A taxi passes close behind the rider at the plaza rest spot
(t1032, t1061).

No game evidence in these launches for: a held Invert or No Hander letting go before the touch on a drop, a kerb or
a slow take-off; the three new tricks at riding speed; the Suicide on a back diagonal; an R3 landing hop at riding
speed, after a drop (F1's eight updates) or rolling off an edge; the give-back's 18 degree gate on a slope or a kerb
face; no give-back for a flick hop on a landing or on the pegs; a Crankflip cut by the touch, and the left stick
turning the bike during one; the Crankflip starting at once when the stick is let go inside its wait; a refused
adapter frame; how the two-step wait feels; the Invert from the side or in motion.

## Timing forgiveness: finishing in the air, landing manuals, early tricks and early hops, 2026-11-28

Slice 2 of the controls work gives the rider's timing some slack at both ends of a flight, and makes everything the
late refusal lets start finish and score in the air. It changes trick_adapter.lua, input.lua, ride_input_mapping.lua,
ride_runtime.lua (the flight record, and one read after the touch step's adopt) and bike_runtime_core.lua (the flight
line's words), and the suites that cover them. No physics changes, no SDK or C++ change, and nothing about getting on
and off the bike. The design is codex-reports/tricks-20261128/review1/designer/slice2-brief.md as the skeptic beside
it corrected it and as the main session's decisions (codex-reports/round16-20261128/decisions.md) chose: items a, e,
b1 and c of the brief, with the edge review's prototype for a. Items g (time to touch from the wheel rays), b2 (a
trick held while another finishes), d (lip grace), f (peg hop retry) and the flick across a landing are not in it.

Why. Round fifteen's twenty-five launches of slice 1 (above) showed three things. A full R3 hop (take-off sample 3.39
m/s up) is in the air 44 steps in most launches and 45 in some, and the late refusal predicts 45.16 steps
(FLIGHT_STRETCH 1.088), so it was a step generous on a 44-step flight. A one hander held 300 ms from a pick 18 steps
up was cut on the touch step, 3 of 3 (t972, t980, t987): a pose let go only when the stick came back. And the last
pick the refusal accepted of each kind (a bar 21 steps up, a tail 19, a pose 25) ended its re-grip or recovery on the
touch step of a 44-step flight, which prints 'caught' and scores nothing. Beside those, input pressed a little early
was thrown away: R3 in the air did nothing, a button and the stick put on with the pop picked nothing (the take-off
step was their baseline), and a manual pulled into in the air waited out its 0.10 s entry again on the ground, five
steps of nothing after the touch.

A. Everything the refusal lets start finishes and scores in the air (trick_adapter.lua). The step counts below are of
1/60 s steps; NEED's figures are steps of time left by the flat rule (Runtime.channels.time_left).
- The margin. TOUCH_MARGIN_STEPS 2 (was half a step): the predicted touch must be at least 2 steps past the step a
  trick ends on. That covers a touch one whole step before the predicted touch's step, whatever the prediction's
  fraction. The decisions file said 1.5 (A2), with NEED.let_go 10.5 steps (A1), sized for the 44-step flight under a
  45.16-step prediction. The adapter reviewer showed that 1.5 covers a touch a step before the predicted step only
  when the prediction's fraction is under .5: on flat flights from 1.6 to 4.5 m/s with the touch on that step, every
  speed whose prediction was 1.62 steps or more past the touch failed, the last pick of each kind ending its re-grip
  or recovery on the touch step and a held pose cut at every pick; the 3.39 m/s hop passed only by its fraction, .16.
  The main session took 2 after the workflow ended. Nothing moves at 3.39 m/s.
- A short re-grip near the touch. On a gated flight (take-off sample at least LATE_GATE_TAKEOFF_SPEED 1.0 m/s up), on
  the step a bar or tail comes round, its re-grip lasts clamp(floor(steps left - TOUCH_MARGIN_STEPS), REGRIP_LEAST 2,
  REGRIP_STEPS 4) steps, each a quarter of CATCH_BLEND (0.015 s; 4 steps is CATCH_BLEND's 0.06 s). The release shrinks
  to 0 over that length. An ungated flight, or one the flat rule cannot predict, keeps the 4-step re-grip.
  Model.advance takes the length as an eighth argument. The needs are now bar 23 steps (19 turn + 2 re-grip + 2),
  tail 25 (21 + 2 + 2) and pose 21 (11 entry + 8 recovery + 2). At 3.39 m/s the last picks accepted are a bar
  22 steps up, a tail 20 and a pose 24, on 44- and 45-step flights alike, and every accepted pick's catch or recovery
  event comes on an air step.
- A held pose lets go by itself. OneHand.advance (OneFoot is the same table) takes a ninth argument, let_go_due. The
  preview reads it on every air step a pose is going, with the flat rule: too_late(NEED.let_go), NEED.let_go 11
  steps (8 recovery + 1 so it ends on an air step + 2). The pose then recovers by the ordinary path, so it is 'done'
  and scores as one let go by the stick. At 3.39 m/s it lets go on step 35 and the hand is back on 43. Not the brief's
  9.5 steps, which leaned on the ray estimate. A new pose field, released, is set when the recovery begins, true only
  if neither the stick nor an earlier tap let go; it is reset at every pose start as well as in OneHand.new (the
  skeptic's A-1: a field set earlier in the flight survives a start's clone). The adapter's counts gain released,
  bumped on the step that recovery starts. The comment that said a 300 ms hold has the hand back 2 steps before the
  touch, which the game showed untrue, now says so.
- An honest word. At the touch, a turn caught whose re-grip had not ended is marked 'late' in the adapter's flight
  list (it stayed 'caught'). Interface: counts.released, and flight entries' outcome one of 'cut', 'caught', 'late',
  'done'.
Must not happen: an ungated flight let go or given a short re-grip (trick_catch_blend case 18, the held fixture, keeps
released 0); a pose let go by the stick counted released; an accepted pick that ends on the touch step; a re-grip
under 2 steps.

E. The landing manual is live on the touchdown step (input.lua). In the air, armed (the stick has been in the middle
since the hop, _land_armed), with no modifier on, nothing picked on the step and the stick within hop_lateral_limit
sideways, Input times how long the stick has stayed in the manual's band (back between manual_threshold and
hop_back_threshold, or forward past manual_threshold), and on which side. At the touch, a band held
manual_entry_seconds 0.10 s or more is live on the landing step as if entered on the ground, on its side (back: the
manual, forward: the nose manual), and counted land_manual once, on the first grounded update with time. A landing
first seen in Mapping's zero-second projection (_held_ground) makes it live there and counts it on the next update
with time. Not onto the pegs alone, where no wheel can manual, and not counted when an R3 hop on the touchdown takes
the landing instead. Must not happen: a flick's pull through the band (1 to 3 frames) giving a nose-up kick; a landing
manual after LB or a pick; both manuals at once.

B1. A trick pressed up to 0.15 s before take-off (input.lua, trick_early_seconds 0.15, bounded 0 to 0.3, 0 turns it
off). On the ground Input keeps each modifier's state and how long ago it was pressed, and how long ago the stick was
pushed out to trick_threshold from below trick_rearm. At take-off, with the stick out in a selecting slot and a
modifier on now, a press or push no older than trick_early_seconds (the take-off step's own seconds counted, or a
native step when the take-off is first seen at zero seconds) opens a selection there, counted fired and early; it
picks on a later step by the air's rules (a single trigger still waits for the other, a let-go stick still drops it).
The touch takes the ground's modifier state from the last step in the air, before this update, so a modifier held
through a touch is not fresh at the next take-off and one pressed on the touch step is. Held ten ground steps (0.167
s) a press is still the take-off's own and picks nothing, as in slice 1. Must not happen: a flick hop picking (its
take-off stick is forward); a stick pushed early with no modifier opening a selection; the Return chord picking.

C. R3 pressed in the last 0.10 s of a flight hops on the touchdown (input.lua hop_early_seconds 0.10, bounded 0 to
0.2, 0 turns it off; ride_input_mapping.lua; ride_runtime.lua; bike_runtime_core.lua). First the experiment the
skeptic asked for: a hop made on the first grounded step after a landing rises fully when the command acts a step
after it is made, as in the game: on the first three grounded steps bike_physics_tests' delayed path rises 0.521,
0.582 and 0.600 m (0.445, 0.525 and 0.583 m integrated at once) and two_hop_landing_tests' pipeline 0.527, 0.584 and
0.600 m (the figures are in the tests' comments; both tests assert only that the rise is at least 0.5 m). In the game
it does not rise fully: 0.52 m after a 45-step flight and 0.44 m after a 44-step one, against a ground hop's 0.61 m
(the trials at the end of this section). The brief's
3.5 cm came from sim_world's immediate integration with a different landing. So the hop is sent on the first
grounded update with time, and the brief's wait for a second step is dropped. The rules:
- R3 pressed in the air with no modifier on, at least HOP_EARLY_AIR_SECONDS 0.10 s after the wheels left, is kept and
  ages. A press sooner is late for the take-off (the lip grace, not in this slice), not early for a landing: off a 25
  degree kicker at 6 m/s, R3 pressed 2 steps past the lip popped from the lip's top as a wheel touched it again, and
  the bike went over (ride_fall_tests). A modifier on while it waits drops it, so a trick's chord is never also a hop.
- It has exactly one chance: at a landing on the wheels, no more than hop_early_seconds old with that update's time
  and no modifier on, it is sent on the first grounded update with time if it is then no older than hop_early_seconds
  plus 2 native steps (HOP_EARLY_GROUND_SECONDS, for a landing first seen in a zero-second projection), with no
  modifier, not on the pegs and not on the front wheel alone; otherwise it is dropped there. Any take-off drops it
  too. A zero-second projection never sends it.
- On the front wheel alone (Ride's front_only, from the rear wheel's sample), as in a nose-first landing, it is
  dropped: off a 35 degree, 0.5 m kicker at 6 m/s the bike came down 39 degrees nose down on its front wheel, and a
  hop sent there threw it over the bars (tilt 155 degrees, the Ride stop).
- A press on the touch step pops there as today, on a kerb's top too; a press with the early hop on one update is one
  hop.
- Mapping's pending hop carries early (its age). While an early hop's command is pending, any fresh R3 press, on the
  touchdown or after it, is dropped as an owned hop's press is, not the hop_pending_conflict that stopped the ride.
The early hop's age goes through Ride (s.hop_popped_early) into the record.

The record and the line. Ride's flight record gains hop_early (the early hop's age; 0 for an ordinary R3 or flick
hop, nil only on a flight with no hop), land_manual
and early (Input's counts over the flight) and released (the adapter's). Ride makes the record on the touch step
before the adapter adopts that step, and that adopt is where a turn still re-gripping is marked 'late', so on the same
step, after the adopt, Ride reads the adapter's list again and takes it whole when it has as many entries and is not
the same table (flight_touch, found while joining the two sides: without it a turn the adapter called late went to the
log as 'caught'). The line gains ' early' after 'hop R3' when hop_early is above 0, '; landing manual N' at the end
when land_manual is above 0, and prints the outcome 'late' as 'caught late'. Both words take no room from the tricks:
the line's limit grows by their length, so a slice 1 record keeps its 220 characters. An example from the tests:
'[BMX] Air 0.75 s, rise 0.61 m, up 3.55 m/s, hop R3 early: Barspin Left at 0.33 s caught late; refused: too_late 0,
no_modifier 0, unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0; landing manual
1' (on one line). released and early are in the record, not in the line.

Settings. trick_early_seconds 0.15 (0 to 0.3) and hop_early_seconds 0.10 (0 to 0.2) are entries of Input's defaults
table with sanitize bounds. HOP_EARLY_GROUND_SECONDS (2/60), HOP_EARLY_AIR_SECONDS (0.10) and NATIVE_SECONDS (1/60)
are constants in input.lua; TOUCH_MARGIN_STEPS (2), REGRIP_LEAST (2) and REGRIP_STEPS (4) in trick_adapter.lua.
Nothing is turned off.

What does not change: forces.lua and all physics; the hop impulse and its identity rules; the turn times, the 0.18 s
entry and 0.12 s recovery, and the 4-step re-grip on an ungated flight; busy requests dropped, not queued; the priming
rule; the ground manual band and its 0.10 s entry on the ground; the catalog; getting on and off; main.lua and the
mod's README.md.

The tests, by suite. Each mutant named was run and made its suite fail (those that hang on the margin were run
again with it at 2: NEED.let_go a step short, the refusal or re-grip margin at 0.5, the re-grip always 4 steps, and
TOUCH_MARGIN_STEPS 2.5).
- trick_catch_blend_tests (adapter): 'a pose held into the touch lets go by itself and is done in the air' (picks on
  step 18 held, touch at 44 and 45: the event on 43, released 1, done; mutant NEED.let_go a step short, 10 steps: no
  event); 'a one footer held through the touch is done too' (mutant: the foot not given let_go_due); 'a pose let go by
  the stick before the let-go point is not counted released', which also covers a tap and a held pose in one flight, 2
  scored and released 1 (mutant: every recovery counted released), and a tap during the entry with the stick back
  over from then to the touch, back on step 37, released 0 and done (the review's m3, released ignoring the tap's
  let-go: released 1); 'a pose held after a measured take-off under 1 m/s is not let go by itself' (0.8 m/s, held from
  step 2 to the touch on 44: no event, released 0, 'cut'; the review's m8, the let-go ignoring the take-off gate: let
  go, the event on 21 and released 1); case 18 gains counts.released==0 (mutant: let_go_due on every air step); 'every
  pick the refusal accepts finishes in the air on 44- and 45-step flights' walks picks 1 to 30
  for a bar, a tail, a tapped and a held pose (mutants: a re-grip always 4 steps, a re-grip margin of 0.5); 'a turn
  caught near the touch re-grips in 2, 3 or 4 steps by the time left' (bars on 20, 21 and 22 come round on 39, 40 and
  41 and are caught 4, 3 and 2 steps later; mutant: margin 0.5); 'a turn caught whose re-grip the touch cut is late',
  a bar on 24 and a tail on 22 on case 19's 3.55 m/s flight, caught, not scored, 'late' (mutant: no late mark, and the
  fix pass's m6, the tail never marked late).
- one_hander_integration_tests: the pose no-jump case runs each turn (tail_left, tail_right, bar_left) on gated
  flights timed for 3- and 2-step re-grips too (the take-off sample's speed is built so the predicted touch is the
  re-grip plus 2.5 steps after the turn comes round: the margin and half a step, a construction value), checks the
  catch falls 4, 3 or 2 steps after the turn comes round (it does: tails round on air step 23 and caught on 27, 26 and
  25, the bar round on 21 and caught on 25, 24 and 23), and measures with the unchanged limits: hips 0 m, position 0
  m, rotation 1.09 degrees for the tails and 1.39 for the bar at every length (mutant: a re-grip always 4 steps). The
  fix pass added that a re-grip's release falls at most one step's share a tick, (1/60)/(n*0.015): 0.278, 0.370 and
  0.556 for 4, 3 and 2 steps, on all nine runs, because the reversal measures cannot see a one-way ramp (its m7, the
  hands snapping back on the first re-grip tick, passed before). The Core line case gains the early hop, the landing
  manual, 'caught late', a long list keeping the suffix, zeros printing nothing, and both words with a trick whole.
- two_hop_landing_tests (Input and Mapping): e1 to e6 (the landing manual: live on the landing step, a band too short
  waits as before, the nose band, LB on the last air step, a landing first seen in the zero-second projection counted
  once, none onto the pegs alone); b0 to b8, b2ms and r6b (early tricks: RB and the stick with R3, nine ground steps
  still counting, and in b2ms in Mapping's whole milliseconds (16, 17, 17, ... ms, 150 ms with the take-off's, which
  is 0.15000000000000002 s in doubles: the review's mutant of the window without HELD_SLACK picks nothing there, where
  b2's float steps let it pass), LB held long with the stick pushed 3 steps before, LT early waiting for RT, a flick
  with LB two steps before the pop picking nothing, a stick pushed early with no modifier, a stick and LB held from
  the air through a short touch, the window at 0, a take-off first seen at zero seconds, and LB pressed on a one-step
  touch picking); c0 to c13 (the early hop: five steps before the touch hops on the first grounded update, seven
  dropped and six still hopping, a modifier dropping it, held 30 ground steps hopping once, a press on the touch step
  and a kerb's top, the zero-second landing, the pegs and rolled off, the window at 0, the first 0.10 s of a flight,
  Mapping's early, R3 again on the touchdown being no conflict, the delayed-pipeline experiment and a second full hop,
  the front wheel alone, and a landing manual an R3 hop takes not counted).
- bike_physics_tests: the second hop made on the first, second and third grounded step after a landing, through the
  delayed and the immediate path (the experiment above); the late-gate calibration steps the channels with the re-grip
  and the let-go as the preview does (mutant: TOUCH_MARGIN_STEPS 2.5).
- ride_fall_tests: R3 just before a nose-first landing off the 35 degree kicker does nothing, as before.
- ride_score_wiring_tests, through the real Mapping, Ride and integrated body: 'slice 2's flight record: an early
  trick, a landing manual and an early hop'; 'a one hander held into the touch on a real hop lets go by itself, is
  done and counted released' (held from 18 steps up past the touch on a 45-step flight: released 1, One Hander Left
  done; mutant: released dropped from the record); 'a barspin whose re-grip the touch cut reaches the record as late'
  (a bar picked 20 steps up is caught on the plain 45-step flight; with 0.5 m/s taken off the upward speed at step 24,
  a stand-in for landing on something higher, it touches on 43 inside its re-grip and the record says 'late', caught
  twice and scored once; mutants: Ride not reading the list after the touch step's adopt, or never taking it).
No suite runs the real Core over a real Ride's record, so 'caught late' in the line is tested from a constructed
record (one_hander_integration_tests) and the record's 'late' from the real Ride (ride_score_wiring_tests).

Existing cases that changed, and why.
- two_hop_landing_tests, 'After a flick hop the stick back in the middle in the air arms a landing', lb=false branch:
  zero==5 became zero==0 ('the manual on the landing step'): ten air steps in the band are past the entry, and that
  wait is what item e removes.
- two_hop_landing_tests r6 ('a selection open at the landing does not carry into the next flight'): its ground time
  went from one step to 12 (0.2 s), keeping its assertion; under b1 LB pressed on a one-step touch and taken off with
  is a press 0.017 s before take-off and picks, which r6b now checks.
- trick_catch_blend_tests case 19 ('a trick picked too late for the touch is not started'): the bar's pick moved from
  step 24 to 25 (the time-left check now at 25 steps, 0.372 s). With the need at 23 steps a bar on 24 of that flight
  (23.3 left) is now started; the A4 case shows it comes out 'late' (it comes round on 43 with a 2-step re-grip and
  the wheels touch on 44). At 25 (22.3 left) it is still refused. The tail at 28 and the pose at 29 are unchanged.
- bike_physics_tests, the late-gate calibration: a pick that finishes may now be refused up to two steps before the
  last pick that does (was one). This loosens that check's tolerance, named here for the main session's sign-off. Its
  flights are 45 steps at 3.39 m/s, as predicted, and the margin of 2 steps is for the game's 44-step ones (a touch a
  whole step before the predicted step), so on them the gate refuses up to two picks that would still have finished,
  by design. One step was tried again with the margin at 2 for the hops called full (check_gate's full argument) and
  fails: it holds on the R3 hops from two wheels at 0, 3, 5 and 7 m/s, but not on the hops from a manual, where a
  barspin picked 25 steps after R3 at 2.5 m/s (m=1.0) is refused and finishes, and so does one a step later. So the
  two steps stay for all its flights. Its other checks are unchanged: no allowed pick fails to finish, and a pick 19
  or 20 steps after R3 is never refused. The helper trick() that both checks measure against now steps the adaptive
  re-grip and the let-go as the preview does, so what 'finishes' means models the shorter re-grip too.
No other existing case changed. ride_score_wiring_tests' fixture gained a 'manual' selection value (the right stick
part way back, -0.53) that only the new slice 2 case uses. No limit other than check_gate's tolerance was loosened.

Known. The margin is no longer left at 1.5: with 2 steps every flat flight the reviewer and the fix pass probed, 1.6
to 4.5 m/s, finishes everything accepted with the touch on the predicted step or the one before, and NEED.let_go at 11
steps ends the let-go recovery in the air whatever the prediction's fraction (at 10.5 it ended on the touch step when
the fraction was 0.5 or more and the touch came a step early). At 3.39 m/s nothing moved: bar 22, tail 20, pose 24,
the let-go on step 35, re-grips of 4, 3 and 2 steps on 39, 40 and 41. The 3.39 m/s flights of trick_catch_blend_tests
and bike_physics_tests cannot tell 1.5 from 2, so trick_catch_blend_tests has a case for it, 'every accepted pick
finishes in the air when the touch comes a step before the predicted step': every pick step of a bar, a tail, a
tapped and a held pose at 2.0, 3.0, 3.5 and 4.2 m/s (predictions ending in .64, .97, .63 and .95 of a step), the touch
one step before the predicted step. With the margin back at 1.5 it fails ('2.0 m/s, touch on 25: a bar picked 2 steps
up: its event comes on an air step and scores: nil'), and so do one_hander_integration_tests' gated flights, which
are built for 2. The two mutants of the review that passed, the released mark ignoring the
entry's tap and the let-go ignoring the take-off speed gate, are now killed by the new a3 check and the 0.8 m/s case,
and the window without HELD_SLACK by b2ms. What remains known:
- Even 2 steps do not cover t974's flights at speed (3.86 m/s up, predicted 51.4 steps, flew 45), and a landing
  higher than the take-off (a deck, a kerb) still ends a turn inside its re-grip; that turn now says 'caught late'
  instead of 'caught'.
- A 2-step tail re-grip turns a joint up to 50.2 degrees in one tick (the reviewer's measure); whether that reads as a
  snap only the game can show.
- A touch step whose command is not admitted keeps the record made before it, so a late turn there still prints
  'caught'.
- When a landing is first seen in Mapping's zero-second projection (a body step with no input frame), Input counts
  land_manual on the next update with time, after Ride built that flight's record, so '; landing manual 1' would show
  on the next flight's line. How often the game has such a step is not known; the trials are to show it.
- An early hop dropped for the front wheel alone (front_only), the pegs or a modifier is dropped with no count and no
  line.
- released and early show only in the record, not in the game log.

Not in this slice: g, the time to touch from the wheel rays, next with a ledge or kerb placement; b2 (dropped: the
arming rule defeats it); d, f and the flick across a landing.

README.md sentences this makes untrue (README.md itself is not edited in this pass):
- Line 171: 'In the air, hold a button and push the right stick all the way over for a trick'. A button and the stick
  put on up to 0.15 s before take-off, held out through it, now pick too.
- Lines 178-179: 'held longer, the wheels touch with the hand or foot off.' On a hop a pose held on now lets go by
  itself in time and the hand or foot is back before the wheels touch; only a flight that left the ground slower than
  1.0 m/s still lands with it off.
Not untrue but now more than it says: line 149 ('Hold the stick part way back as the bike lands and it lands into a
manual') and lines 163-164 (the nose manual): pulled into for 0.10 s in the air, the manual starts on the touchdown
step itself. Line 129 ('Click the right stick to hop') says nothing of R3 in the air, which now hops on the touchdown
when pressed in the last 0.10 s of a flight. Lines 174-177, made untrue by slice 1, stay as slice 1's notes list them;
the window there ('started within about a third of a second') is now 22 steps (0.37 s) for a barspin and 20 (0.33 s)
for a tailwhip.

The counts.
Before, the plan had 63 suites, 1,671 cases and 413,053 assertions, all passing and pinned. Now it has 63 suites,
1,716 cases and 502,848 assertions: two_hop_landing_tests 35 cases and 7,436 assertions to 67 and 12,537,
trick_catch_blend_tests 20 and 1,270 to 28 and 84,896 (its walks of every pick step make most of them),
ride_score_wiring_tests 22 and 4,045 to 25 and 4,379, one_hander_integration_tests 11 and 1,098 to 11 and 1,823,
bike_physics_tests 70 and 7,817 to 71 and 7,820, and ride_fall_tests 113 and 40,316 to 114 and 40,322; every other
suite keeps its counts, the two tick_cost suites among them (18 and 88, 2 and 25). Three full runs (2026-11-28, 17:29
to 17:52) each passed 63 of 63 with identical counts, the last two with identical results
(codex-reports/round16-20261128/final-1), and those counts are pinned in the plan: Test/two_cycle_tests.json, its
hash in Test/prepare.ps1, and Test/core_session_renewable_fixture.lua, which carries the Core's flight line, are
renewed with this change. Test/README.md is not pinned.

Game trials, 2026-11-28: thirty-one launches, t995 to t1025 (17:54 to 19:45), on one PC, read by the main session, by
two readers who were not shown that reading and by a refuter who was given it (codex-reports/round16-20261128:
review-trials and result-review.txt; the scenarios' offline predictions are in result-code.txt, lines 604 to 656).
Twenty-seven ran this slice's plugin files (0e5df77b): t995 to t998, t1003 to t1022 and t1025 with the rider placed on
a plaza, t1023 and t1024 at the default start. t999 to t1002 ran cae80884's files (slice 1) on the same plaza as the
baseline. All thirty-one loaded the mod once with 0 ERROR lines. Twenty-nine have the game's Shutdown line; t997 (this
slice) and t1002 (the baseline) end after 'Shutting down [24]' and each left a crash dump as the game closed, the
script run whole and the rider back on the skateboard. That crash at the close is older than this slice, came once on
each set of files here, and is not looked into. In t1007 the game stopped being the active application 12 s into the
script, 2 s after a real mouse moved and before any hop; the ride ended on the force guard, the picture 17 s in shows
'Controller Disconnected', and the launch was run again as t1025.

The four new scenarios, each run three times on this slice and once on the baseline. A hop is R3, and every time is
counted from the take-off sample.
- chop-tf-release (t995, t1012, t1016; baseline t999): RB and the stick held 300 ms and let go about 0.13 s before
  the touch; RB and the stick held through the landing; LT and the stick held through the landing; LB and the stick
  tapped. This slice: 'One Hander Right at 0.28 s done' twice, 'One Footer Left at 0.35 s done' and 'One Hander Left
  at 0.28 s done', in all three, a 44-step flight among them (t1012). Baseline: 'cut', 'cut', 'cut' and 'done'. The
  score line in the picture 29 s in reads LINE: 40 with this slice (t995) and LINE: 10 on the baseline (t999).
- chop-tf-early (t996, t1013, t1017; baseline t1000): RB and the stick put on with R3 itself; LB 80 ms and the stick
  60 ms before R3, held through it; LB 300 ms and the stick 280 ms before R3 (earlier than the window, on purpose);
  RB 60 ms and the stick 40 ms before R3, both let go 20 ms after R3, before the wheels leave (no modifier on at
  take-off, on purpose). This slice: 'One Hander Right at 0.02 s done', 'Barspin Left at 0.02 s caught', 'no trick',
  'no trick', in all three. Baseline: four 'no trick'. The score line 29 s in reads LINE: 30 with this slice (t996).
- chop-tf-landhop (t997, t1014, t1018; baseline t1001): five R3 hops, with R3 again 720 ms after the first (in the
  flight's last tenth of a second); 600 ms after the second (about 0.15 s before the touch, outside the window, on
  purpose); with LB 700 ms after the third (a trick's chord, on purpose); 720 ms after the fourth, held 380 ms through
  the landing; and a barspin picked too late in the fifth. This slice: seven flights, the second and the sixth 'hop R3
  early: no trick', the last 'too_late 1'. Baseline: five flights, none early, the last 'too_late 1'.
- chop-tf-landmanual (t998, t1015, t1019; baseline t1002): the stick pulled part way back 400 ms after R3 and held
  through the landing; pulled 720 ms after R3, a few hundredths of a second before the touch (under the entry time, on
  purpose); pushed part way forward, the nose manual's band, 400 ms after R3 and held through the landing; pulled with
  LB on (a trick's chord, on purpose). This slice: the first and third lines end '; landing manual 1', the second and
  fourth do not, in all three. Baseline: four plain lines. The first hop's own line carries the count each time (the
  third's is folded into it as a repeat), so the count was not shifted to the next flight's line: the zero-second step
  named under Known did not come up in these landings. Only the count shows the manual: the log has no line for a
  manual on the ground and no picture falls on one.

Slice 1's scenarios on this slice, against round fifteen's launches of slice 1. chop-tw-start (t1003, t1020): Barspin
Left caught at 0.17, 0.23, 0.28 or 0.30 and 0.33 s as before, and now at 0.37 s too (the fifth hop, 'too_late 1'
before); the two later picks are still 'too_late 1'. chop-tw-order (t1004, t1021): LB 80 ms after the stick is now
'Barspin Left at 0.37 s caught' (it was 'too_late 1, no_modifier 1'), with 'no_modifier 1' beside it in t1021 and
nothing in t1004; the rest as before. chop-tw-tap (t1005, t1022): the third hop, RB and the stick held 300 ms, is 'One
Hander Right at 0.28 s done' (it was 'cut' in three of three); the One Footer Left came at 0.33 s in t1005 where 0.35
or 0.37 was seen before. chop-tw-hold (t1006), chop-tw-sides (t1025), chop-tw-norecentre (t1008) and chop-poptricks
(t1010) printed what slice 1 printed. chop-flickhop (t1009): the 80 ms pull read 0.60 (0.65 to 0.78 before) and the
120 ms pull 0.91. chop-alltricks (t1011): the eight tricks and the two air-turn hops as in t974; its last flick
printed 'Air 0.23 s, rise 0.51 m, up 3.27 m/s', the bike rolling backwards down the hill at 2.6 m/s and meeting
ground 0.9 m higher while still rising. The two rides are the same to 37.3 s into the script; there t974's bike,
rolling backwards after its 180, stopped within 0.4 s (its picture 39 s in has a car's bonnet at its back wheel) and
flicked from a standstill, where t1011's rolled on. Of the 131 flight lines of this slice on the plaza, 41 end
'caught', 37 'done' and 53 'no trick'; none says 'cut' or 'caught late'; 122 have every count at 0, seven have
too_late 1, one no_modifier 1 and one unbuilt 1; not started and mid-turn touch are 0 in all of them.

What the game showed that the offline runs had not. One: the early hop is lower than a hop from the ground, and not
the same twice. It took off at 3.12 m/s (0.70 s in the air, rising 0.52 m) after a first flight of 45 steps (t997,
t1018, both of their early hops) and at 2.87 m/s (0.63 s, 0.44 m) after one of 44 steps (t1014, both), where every
ground hop takes off at 3.39 m/s and rises 0.61 m. 0.44 m is under the 0.5 m the two suites assert and under the
walker's 0.52. The hop adds its 3.55 m/s to whatever the landing has left of the fall on that step (forces.lua's hop
block, hop_delta_speed), and the landing is not finished on the first grounded step: offline 0.24 m/s of the fall is
left there, and about 0.5 m/s when the touch is read a step sooner, which gives the 44-step flight and the 2.87
together (a reconstruction; the tyre's gap on that step is not in the log). R3 pressed on the touch step itself, not
early, gets the same low hop offline. Slice 1 makes no hop at all from the early press. A study for the next round
(review-trials/earlyhop) measured three remedies offline and recommends giving an early hop back the speed the bike
still has into the ground, along the tyres' normal and capped at 1 m/s: 3.39 m/s after 44- and 45-step flights and
after drops of 1 and 2 m, no delay, at most 28.4 kN of the 40 kN limit, no existing test failing. Two: a launch flies
its full hops either 44 steps (0.73 s) or 45 (0.75 s), all of them alike within the launch. Of this batch's 28 whole
plaza launches 15 flew 44 and 13 flew 45 (the baseline's four: three and one), and the 45-step launches are exactly
those whose ride cost 3.37 to 3.51 ms a tick where the 44-step ones cost 3.22 to 3.30. Both kinds ran 60.0 ticks a
second by the log's time stamps, and the same scenario on the same files came out either way. Round fifteen had the
same split (five of 23); what sets a launch one way or the other is not known. Tick cost is therefore compared within
each kind: this slice 3.22 to 3.30 and 3.37 to 3.51 ms, the baseline 3.24 to 3.30 and 3.46. Three: single ticks were
longer than round fifteen's 8.60 ms at most: 13.97 ms in t1016 (where in the ride the log does not say), 9.60 in
t1017 and 9.24 in t1025, the last two at the ride's end. Those two rides and t1007's ended on 'current Core
Source/Follow/body/epoch force guard refused' as the controller went away, as t961 did in round fifteen; the others
ended on the input source's cleanup.

Getting on and off at the default start: t1023 rode three times and had the board back 2.18 to 2.21 s after each
ride. In t1024 a traffic car drove into the rider at a crossing 5.3 s into the first ride (the picture 11 s in shows
the car and the rider in the air, the next one 'Heavy Slam'); the ride ended 'following body observation
unavailable', the board was back 30 s later, and the script's second Mount, pressed on the script's clock, stopped
with 'Fresh target and equipment ACK required'. A taxi ended t865's ride the same way.

No game evidence in these launches, by part. A: 'caught late' (never produced), the ungated flight's re-grip (every
take-off was 1.97 m/s or more), the released count (not in the line), and whether the two- and three-step re-grips
read as a snap, which a picture every 5 s cannot show. E: the manual itself on the ground, a landing manual at speed
(the plaza hops stand still), the rules for the pegs and for an R3 hop taking the landing. B1: an early trick with
the triggers, on a rolling take-off, or at a zero-second take-off. C: a landing on the front wheel alone or nose
first, on a kerb or a slope, R3 in a flight's first 0.10 s, a fresh R3 while an early hop is pending. Also not tried:
a real hand and a real controller, and a held pose on a flight that is not a flat R3 hop.

## Forgiving air tricks and a usable flick hop, 2026-11-28

Slice 1 of the controls work changes how the air tricks and the flick hop read the pad, and adds a count of what
they did. It changes input.lua, trick_adapter.lua, ride_input_mapping.lua (its status only), ride_runtime.lua (the
ride status and its counts) and bike_runtime_core.lua (one log line), and the suites that cover them. No physics
changes, and nothing about getting on and off the bike.

Why. They asked for the bike's controls to work as well as the skate game's. A study of the code and of every launch
that showed a trick (2026-10-30 to about 2026-11-16: R44, f9, mn2 to mn11, nb2 and nc1, feel1, t5, t9, t13, t24 to
t27, t38 to t40, t46, t51, t75, t79, t86 and t89) found that every trick that ever worked in a launch used one machine
timing, from the pad scripts chop-tricks, chop-poptricks and chop-alltricks: R3, then the button 260 ms later, then
the stick at full deflection at 320 ms. Ordinary, slightly sloppy input was thrown away without a word. A trick
picked only from a stick that had been back in the middle (0.18) in this flight, on the step it reached 0.70, with
its button already down and in the exact slot; the adapter also wanted the stick in the middle since its last
sample, and a turn was caught only if the stick came back to the middle within 0.12 s of the turn ending. A quick
flick hop rose about 4 cm, too little to feel, and a flick thrown in an arc of more than about 20 degrees cancelled.

When a trick is picked (input.lua, Mapper:_air_trick). Magnitudes are after the dead zone. A trick needs a chord and
the stick out (magnitude at least trick_threshold 0.70, in a selecting slot) at the same time, and one of the two
must be fresh:
- a fresh push: the stick reaches 0.70 after having been below trick_rearm 0.45 in this flight;
- a slot change: a stick held out, never below 0.45 since, moves into another slot. It counts only once the stick is
  8 degrees (SLOT_KEEP_DEGREES) past the edge of the slot remembered, so a stick held on an edge does not flap;
- a fresh press: LB or RB goes on, or LT or RT crosses modifier_threshold 0.2, in the air with the stick out in a
  selecting slot. A press with the stick part way out (below 0.70), the stick then going out within 0.10 s, counts
  as a press too. So the button may come before or after the stick: "hold a button and push the stick, in either
  order". A trigger, once on, stays on until it is back at trigger_neutral 0.05, so a finger resting near 0.2 does not
  press again and again.
A fresh push that reaches 0.70 in a slot that picks nothing stays fresh, so the first selecting slot it moves into
counts as the push.

The take-off step (the first update not grounded) never picks. It records whether the stick is held (0.45 or more),
its slot, the trick that step's chord and slot would pick, and treats every modifier on then as not fresh. So a stick
and a button held through take-off never pick by themselves while the stick stays in its slot or within 8 degrees
past its edge; moved further into another trick's slot they pick that trick, as any slot change does.

Each fresh event opens a pending selection (age 0) unless one is open. A push or press while a slot change waits
makes it a push or press; a press also starts its age again. On every step while one is pending, Input reads the
chord (a modifier on now, or let go no more than trick_modifier_pre_seconds 0.10 s before the pending opened and
pressed since the last pick; a modifier that is on while it waits is kept in the chord), takes the slot of the latest
step at 0.70 or more (so a curved flick reads where it ended up) and looks the trick up. Then:
- it picks if that is a built trick, and the chord is not a single trigger (or the wait is over, or the stick has been
  let go below 0.45), and it is not a slot change onto the trick just picked;
- otherwise it is dropped once its age reaches trick_modifier_post_seconds 0.06 s (compared as age >= 0.06 - 1e-6:
  4 steps at 1/60 s, 16 ms and 17 ms, never 3), or at once when the stick is let go below 0.45, or at once for a slot
  change onto the trick just picked, counted as no_modifier, unbuilt or same.
A single trigger waits those 4 steps in case the other trigger comes, since both triggers make a tailwhip. A pick
sends the same one-step pulse as before (out.movement, plus out.handlebar or out.tailwhip for a spin), remembers the
trick, and uses up the modifiers that took part: let go, they no longer count for the next pick.

The snap table, by modifier set and slot. Slots are measured round from forward toward the right: 0 forward (330 to
30 degrees), 1 forward-right (30 to 67.5), 2 right (67.5 to 112.5), 3 back-right (112.5 to 150), 4 back (150 to 210),
5 back-left (210 to 247.5), 6 left (247.5 to 292.5), 7 forward-left (292.5 to 330).
- LB (set 3): slots 3, 4, 5 Barspin Left 34 (handlebar left); slots 2 and 6 One Hander Left 36.
- RB (set 4): slots 3, 4, 5 Barspin Right 44 (handlebar right); slots 2 and 6 One Hander Right 42.
- LT and RT (set 5): slots 2 and 3 Tailwhip Right 52; slots 5 and 6 Tailwhip Left 56; slot 4 nothing (unbuilt).
- LT (set 6): slots 2 to 6 One Footer Left 66. RT (set 7): slots 2 to 6 One Footer Right 72.
- LB and RT, RB and LT, LB and RB (sets 0, 1 and 2): nothing, counted unbuilt.
The dead forward arc: slots 0, 1 and 7 never pick, because the forward stick left over from a hop's pop sweeps up to
40 degrees either way. The eight picks that worked before (34 = LB and back, 44 = RB and back, 52 and 56 = both
triggers and right or left, 36 = LB and left, 42 = RB and right, 66 = LT and left, 72 = RT and right) are unchanged.
Before, the other cells gave unbuilt ids (32, 43, 62 and so on) that nothing acted on.

The landing manual keeps its own flag (_land_trick_armed: set at 0.18 or less in the air, cleared at 0.70 or more)
and its exact rule, plus "a trick picked on this step". A manual at 0.35 held through a hop and pulled to 0.71 in the
air with no button still lands into the manual.

The adapter (trick_adapter.lua).
- Arming: a channel arms on any step with no request, the take-off sample among them. The adapter no longer waits for
  the stick to have been in the middle; Input's edge is the only gate. Input and the adapter read the same frame's
  support, so no request falls on the adapter's take-off sample.
- The automatic catch: a bar or tail turn is caught on the step it comes round (progress 1), whatever the stick does,
  with the same 0.06 s re-grip blend. The 0.12 s catch window and its failure are gone, and the bike's rotation is
  reserved only while the turn runs. With the stick in the middle the catch falls on the same step as before.
- The tap: a one hander or one footer let go during its entry still enters all the way (0.18 s), then recovers
  (0.12 s), 0.30 s in all, and scores as a held one does. Held longer, it holds longer, as before.
- A request while another trick is still going is used up, not queued (busy), as before.
- The late refusal: a trick that cannot finish in the air is not started, so a turn is never snapped round on the
  landing step. LATE_REFUSAL (true) and LATE_GATE_TAKEOFF_SPEED (1.0 m/s) are at the top of the file. The gate acts
  only in the air, on a step with a request, on a flight whose take-off sample rose at 1.0 m/s or more (a hop; rolling
  off a ledge leaves at about 0, and the constructed fixtures hold the body still). Time left is
  Runtime.channels.time_left(y0, vy0, y, elapsed) = 1.088 * 2 * vy0 / 9.8 - elapsed, from the take-off sample's
  centre-of-mass height and upward speed; it is unknown (allowed) for a bad value, a take-off not upward, or a body
  more than 0.06 m below its take-off height. A start is refused (too_late) when the time left is under its need:
  bar 23.5 steps (0.392 s: 19 turn + 4 blend + half a step), tail 25.5 (0.425 s), pose 19.5 (0.325 s: 11 entry + 8
  recovery + half a step). How it was calibrated: the ballistic time from the height and speed now came out 1.0 to
  1.5 steps per m/s short, because the wheels' springs slow the end of the fall. In bike_physics_tests the touch came
  26, 31, 36 and 45 steps after the take-off sample for take-off speeds of 1.97, 2.32, 2.68 and 3.39 m/s, 1.080 to
  1.098 times the ballistic 2 vy0 / g at 0 to 7 m/s along, and on the flat the centre of mass was at most 4.9 cm under
  its take-off height at the touch. The calibration case in bike_physics_tests checks R3 at 0, 3, 5 and 7 m/s, four
  flicks, and the manual and nose-manual hops: the gate is at most one step early and never refuses a pick 19 or 20
  steps after R3 (the pad's 320 ms) on a full hop.

The flick hop (input.lua defaults). A charge still starts only with the stick straight back (hop_lateral_limit 0.35),
and it still pops at 0.55 forward. Three numbers change, each a setting:
- hop_charge_seconds 0.12 (was 0.25): 7 to 8 steps held back give the full hop, which rises 0.61 m as before;
- hop_flick_floor 0.6 (was the literal 0.25): the least flick hops at 0.6 of a full hop's strength and rises about
  0.21 m (the ride case reads 'rise 0.21 m, up 2.13 m/s'); before, it rose about 4 cm. 4 steps back (0.067 s) would
  be 0.56 and the floor makes it 0.6;
- hop_release_lateral_limit 0.75: once charging, the stick may stray this far sideways on its way forward, so a flick
  in an arc (through x 0.5, popping at (0.5, 0.87)) pops; 0.85 sideways still cancels.
R3 is unchanged: strength 1, world up. The hop impulse and its event identity are unchanged.

Settings. trick_rearm 0.45 (bounds neutral_threshold + 0.05 to trick_threshold - 0.10), trick_modifier_pre_seconds
0.10 (0 to 0.3), trick_modifier_post_seconds 0.06 (0 to 0.3), hop_flick_floor 0.6 (0.25 to 1), hop_charge_seconds
0.12 (0.02 to 1) and hop_release_lateral_limit 0.75 (hop_lateral_limit to 0.9) are entries of Input's defaults table
with sanitize bounds. LATE_REFUSAL and LATE_GATE_TAKEOFF_SPEED are constants at the top of trick_adapter.lua. A trial
copy changes one by replacing one number in the file.

The flight line. bike_runtime_core.lua writes it through R.log where it stores the ride status, once for each new
flight record, at most 220 characters, with no stick values:
'[BMX] Air A s, rise R m, up U m/s, HOP: TRICKS; refused: too_late N, no_modifier N, unbuilt N, same N, busy N,
unprimed N, invalidated N; not started N; mid-turn touch N' (on one line). HOP is 'hop R3', 'hop flick 0.60' (the
flick's strength) or 'no hop'. TRICKS is each trick started, by its catalog name, 'Name at T s OUTCOME' with T the
seconds after the take-off sample and OUTCOME 'caught' (a turn caught), 'done' (a pose recovered in the air) or 'cut'
(the wheels touched first), separated by ', ', '+N more' for those that do not fit, or 'no trick'. A is the time from
the first air sample to the landing sample; R is the highest centre of mass above the last grounded sample's; U is
the upward speed on the take-off sample; '?' stands for a value that is not known. An example from the tests: '[BMX]
Air 0.75 s, rise 0.61 m, up 3.55 m/s, hop R3: Barspin Left at 0.28 s caught; refused: too_late 0, no_modifier 0,
unbuilt 0, same 0, busy 0, unprimed 0, invalidated 0; not started 0; mid-turn touch 0'. A flight gets a record and a
line only if it began with a hop (one applied no more than 0.1 s before the take-off sample) or had trick input (an
adapter count changed, a trick started, or Input's fired or held count rose). A flight with neither builds nothing,
and a quiet flight after a trick flight gets no record. The line never claims a score: banking is decided at the
landing by score_runtime. Building and writing it run under pcall, and a malformed record writes '?' fields.

The counters. Input's Mapper:trick_counts() returns a frozen table, the same one until a count changes, counted over
the mapper's life: fired (a selection opened), committed (a trick was sent), no_modifier, unbuilt and same (dropped,
as above) and held (the stick pushed out again without being eased back, with nothing pending). ride_input_mapping's
status() passes it on as trick_counts. The adapter's counts() (also in its status) has started, caught and scored per
channel, and the refusals too_late, busy, unprimed (no neutral ground prime yet, once per observation) and invalidated
(a trick still going when the support proof was lost); its flight() is the frozen list of this flight's tricks (8 at
most). The ride status has air_tricks: flights, landed_mid_turn (a landing while a turn was still reserved),
committed_not_started (picks no channel started and no refusal counted, such as a pulse on a step whose command was
not admitted), input, adapter and last_flight. It is never in presentation_pose or visual_targets. A flight's
numbers are the change over it. On a step with no trick input in progress the new code makes no table and no string;
Mapping's status is read once per landing, which makes a few small tables there.

What does not change: forces.lua and all physics; the hop impulse and its identity rules; the turn times (0.31 and
0.34 s), the 0.06 s blend, the 0.18 s entry and 0.12 s recovery; what the rider and bike show (the same equations;
the bike body never turns for a bar or tail); landing qualification and the score rules; busy requests dropped, not
queued; the priming rule and the invalidation on a peg candidate or a tripwire hit; the ground manual band, the 0.10
s manual entry and the air turn; the catalog's ids and names; getting on and off (bmx_playable_entry.lua and
y_button.lua untouched); the rider still stops pedalling at top speed; main.lua and the mod's README.md.

One existing check changed its measure. The pose no-jump case in one_hander_integration_tests ('no posed joint jumps
for one tick through any air trick') sized a joint's turn by the smaller of the step in and the step out, and read
2.10 degrees for one_foot_right against its 2-degree limit once the single trigger's 4-step wait moved the footer's
start into the cranks' backpedal to level in its fixture: the foot turns with the crank 0.6, 0.9, 1.5 and 2.1 degrees
a tick and turns round when the footer takes it off the pedal. A probe with bd2fdf1f's input.lua, the footer started
4 air ticks later, gave the same 2.10, so any footer that starts in that backpedal showed it before this slice too.
Four ticks one way and then a much larger turn the other way is a corner, not a jump on one tick, so such a corner is
now sized against the turn the joint was already making: where the step out is more than three times the step in (that
footer's is 32.9 degrees against 2.10), the reading is the smaller of the step out and the change of the step in from
the step before it. Every other turn back is sized as before, by the smaller of the two steps. That reads 0.58 degrees
for that footer, 0 for the left one and the one handers, and the same 1.09 for the tailwhips and 1.39 for the barspin
as the plain measure; the limit stays 2 degrees, and the hips and the joints' places keep the plain measure (1 mm).
The first form of this measure, committed in b2f7013b, sized every turn back against the step before it, and a
reviewer told to refute it did (2026-11-28, codex-reports/tricks-20261128/review1): a joint ramped out over two ticks
or more and back read 0 at any size, and bumps of 5, 8 and 30 degrees put into a pose over four to six ticks passed
where the plain measure failed them. With the three-times rule those fail again, and the reviewer's one-tick faults of
2.5 and 4 degrees are caught wherever the plain measure caught them. Eight checks on made-up steps hold it: a jump from
still, one on top of a steady turn, one against the turn under way, a ramp out and back, a turn back under three times
the step in and a jump from still into a larger turn are all sized whole, and a corner and a steady turn are not
jumps. Left as it was, by either measure: a fault that snaps and stays, one along a turn under way (it reads its size
less the turn's rate) and one inside the footer's own entry of about 33 degrees a tick. Whether a player sees the foot
turn round on a footer started as the cranks go level only the game can show.

Known, and left as it is. The late gate predicts a landing at the take-off height, so a hop
off a ledge refuses a late pick that would have fit, until the body is 0.06 m below its take-off height; trials on a
ledge drop should read too_late. A stick and button pushed in the frames just before take-off are the baseline and
pick nothing. With RB held, a rim pull through slot 2 gives One Hander Right, since a slot change picks at once. The
Return chord made in the air with the right stick full back picks Barspin Left (with it in the middle or at 0.3 it
picks nothing). A quick stick flick let go below 0.45 before the button comes picks nothing. With LB held, a stick
wobbling more than 8 degrees either side of the 112.5-degree edge picks on each crossing; the adapter drops those as
busy. A selection cut by the touch is not counted. hop_curb_crossing_tests and ride_runtime_tests are not plan suites
and fail at the same line on bd2fdf1f as now (hop_curb_crossing_tests.lua:69 and ride_runtime_tests.lua:159).

Left for later slices: the trick buffer (a pick queued while another trick runs); hop buffers and grace; the
landing-manual items; a visible bail on a mid-turn touch; the wind-up crouch; the flick-speed term; steering; the
air turn and air pitch; landing score forgiveness; grinds; and settings a player can change.

README.md sentences this makes untrue (README.md itself is not edited in this pass):
- Lines 130-131: 'For a smaller hop, pull the right stick all the way back and flick it forward: the longer it was
  held back, the higher the hop, up to the full hop at a quarter of a second.' The full hop now comes at 0.12 s, the
  least flick rises about 0.2 m, and the flick need not be straight.
- Line 171: 'In the air, hold a button and push the right stick all the way over for a trick'. The button may now come
  after the stick, while the stick is still out.
- Lines 171-173: 'LB or RB and down for a barspin left or right, LB or RB and left or right for a one hander' and 'LT
  or RT and left or right for a one footer'. Each shoulder now picks its own hand's one hander from either side, the
  barspin covers back, back-left and back-right, each trigger picks its own foot's one footer from either side or
  the back, and the tailwhip also comes from back-right and back-left.
- Line 173: 'Let the stick come back to the middle before the next one'. Easing it below 0.45, moving it to another
  trick's slot, or pressing the button again now each work.
- Lines 175-177: 'about 0.4 s with the catch: the stick has to be back in the middle within about a tenth of a second
  of the turn ending, or the catch is missed and the bike lands with the hands or feet off.' The catch is now
  automatic.
- Line 177: 'Started later in the hop, it lands mid-turn.' On a hop a trick that cannot finish is now not started;
  only a flight that left the ground slower than 1.0 m/s (rolling off a ledge) can still land mid-turn.
Not checked against the new numbers: lines 147-148 ('A smaller flick out of a high manual has less time to come level
and lands nose up, more so the smaller it is.'), as the smallest flick is now bigger.

The cases. two_hop_landing_tests drives Input: 31 new cases (cases 1 to 12 and 23 to 25 of the brief, 7 rewritten as
'LB five steps after the stick, still out, picks on LB's step' and 7b 'the stick let go before LB: nothing', g1 to g7,
the counts case, the landing-manual guard and r1 to r7 from the review). On bd2fdf1f's input.lua and
ride_input_mapping.lua, sixteen of the first twenty-four fail (1, 4 to 12, g2, g3 and g4, g6, 23, 24 and the counts
case), and seven pass as guards (2, 3, 7b, g1, g5, g7 and 25), as does the landing-manual guard's landing check (its
trick_counts check is new and fails there). r1 to r5 fail on the coded slice before the review's fixes, r6 is a guard
for a selection carried across a landing, and r7 shows that a pick on the step the stick comes back takes the landing
manual away; r1 to r7 were not run on bd2fdf1f. trick_catch_blend_tests: adapter cases 13 to 21, a counts case and a
ride-level case (same-frame take-off pick, the frozen flight record, the take-off tick committing nothing, a quiet
flight after a trick flight and a plain flight building no record); on bd2fdf1f nine fail and 14 (the neutral catch
on the same step as before) and 18 (a held pose) pass as guards. bike_physics_tests: the late-gate calibration in
the existing timing case, which fails on bd2fdf1f (no time_left). ride_score_wiring_tests: case 22, a barspin held
through a full R3 hop is caught and banks 300 (fails on bd2fdf1f), and a flick record case (hop 'flick', strength
0.6, no tricks, rise 0.15 to 0.3 m; not run on bd2fdf1f). Rewritten because they pinned the old rules:
one_hander_score_tests 126-135 (a brief tap now plays and scores the whole pose), and in
one_hander_integration_tests the right hand let go part way, the partial footer, and the footer pick timing (a
foot_pick helper: nothing for 4 ticks, the footer on the 5th); a new case there checks the Core flight line word for
word, once, at most 220 characters, and with a malformed record. All of these fail on bd2fdf1f. Mutants, each caught:
the landing manual dropped while a selection waits (the landing-manual guard); the take-off step picking (cases 2,
g1, r1, r5 and r6); a selection carried across a landing (r6); a record for every flight (the quiet-flight check); the
flick's strength dropped from the record (the flick record case); and the landing commit dropped from the manual
rule (r7).

The counts. Before, the plan had 63 suites, 1,626 cases and 409,762 assertions, all passing and pinned. Now it has 63
suites, 1,671 cases and 413,053 assertions: two_hop_landing_tests from 4 cases and 7,309 assertions to 35 and 7,436,
trick_catch_blend_tests from 9 and 368 to 20 and 1,270, ride_score_wiring_tests from 20 and 3,970 to 22 and 4,045,
one_hander_score_tests from 4 and 51 to 4 and 76, bike_physics_tests from 70 and 5,696 to 70 and 7,817 (no new case,
the calibration's assertions) and one_hander_integration_tests from 10 and 1,057 to 11 and 1,098 (the flight line
case, the footer pick's waits and the eight checks of the turn measure); every other suite keeps its counts, the two
tick_cost suites among them (18 and 88, 2 and 25). The first full run after the slice (2026-11-28, 10:31 to 10:38)
passed 62 of 63, failing only the pose no-jump case with its plain measure. With the measure's first form, three full
runs (10:54 to 11:17) each passed 63 of 63 with 413,050 assertions, and b2f7013b pinned those. With the measure as it
is now, three more (14:04 to 14:27: one before the plan was renewed and two after) each passed 63 of 63 with these
counts, the last two with identical results (codex-reports/tricks-20261128/final-3). Renewed with them: the plan
(Test/two_cycle_tests.json) and its hash in Test/prepare.ps1; Test/core_session_renewable_fixture.lua, which carries
the Core's new lines, was renewed with b2f7013b and is unchanged since. Test/README.md is not pinned.

Game trials, 2026-11-28: thirty-four launches, t961 to t994, on one PC, read by the main session, by a reader who was
not shown that reading and by a refuter who was given it (codex-reports/tricks-20261128/review1; the scenarios'
offline predictions are in result-slice1.txt beside it). Twenty-five ran this slice's plugin files (b2f7013b): t961 to
t965 and t971 to t988 with the rider placed on a plaza, t966 and t967 at the default start. t968 to t970 ran
bd2fdf1f's files on the same plaza as the baseline. All thirty-four loaded the mod once, with 0 ERROR lines, one
Shutdown line and no crash dump.

The scenarios, each run three times unless said. A hop is R3 unless said, and every time is counted from the take-off
sample. chop-tw-start (the stick and LB 200 to 520 ms after R3; t961, t975, t982): Barspin Left caught at 0.17, 0.22
or 0.23, 0.28 and 0.33 s, then 'too_late 1' and no trick for the three later ones. chop-tw-order (t962, t976, t983):
LB before the stick, with it, and 40 ms after it each gave Barspin Left caught; LB 80 ms after the stick gave
'too_late 1, no_modifier 1'; LT, the stick, then RT gave Whip Right caught (the catalog's name for the tailwhip),
never a One Footer; LB tapped and let go 40 ms before the stick gave Barspin Left caught. chop-tw-hold (t963, t977,
t984): the stick held 180, 300, 500 and 700 ms each gave Barspin Left caught, and both triggers held 500 ms gave Whip
Right caught. chop-tw-norecentre (flick hops with the stick taken straight from the pop to the trick; t971, t979,
t986): Barspin Right at 0.07 s caught and One Hander Right at 0.07 s done, twice each. chop-tw-tap (t972, t980, t987):
RB and the stick tapped for 80 and 140 ms gave One Hander Right done, and LT tapped 80 ms gave One Footer Left done 4
steps later; the third hop is below. chop-tw-sides (t973, t981, t988): One Hander Left, One Hander Right, One Footer
Left, One Footer Right done, Barspin Left caught from the back-left slot, and 'unbuilt 1' for both triggers straight
back. chop-flickhop (t964, t978, t985): a 40 ms pull read flick 0.60 and rose 0.21 m, an 80 ms pull read 0.65, 0.66
and 0.78 (0.25 to 0.37 m), a 120 ms pull 0.92, 0.92 and 1.00, and the 260 ms pull, the curved flick and the flick that
strays sideways each read 1.00 and rose 0.61 m. chop-poptricks (t965, once): eight of eight tricks caught or done.
chop-alltricks (t974, once): the eight tricks, two air-turn hops with 'no trick' and the flick at 1.00. Of the 125
flight lines printed, 113 have every count at 0, six have too_late 1, three too_late 1 and no_modifier 1, and three
unbuilt 1; busy, unprimed, invalidated, not started and mid-turn touch are 0 in all of them. The game log folds a line
that repeats the one before it into 'Repeated N more times' and prints that about 5 s late, so flights are counted by
their time stamps (claude-chop/runs/round15-20261128/tools/flights.py).

Against the baseline on the same plaza and scripts: chop-flickhop's six flicks rose 0.03, 0.05, 0.10 and 0.61 m and
then made no hop twice on bd2fdf1f's files (t970, from the rider's position rows), against 0.21, 0.25, 0.51, 0.61,
0.61 and 0.61 m (t964). chop-tw-hold's score line read 40 in the last picture on the bike on the old files (t969) and
80 with this slice (t963): the holds of 500 and 700 ms and the held tailwhip no longer miss their catch.
chop-tw-start's line read 80 on both (t961, t968): its four early barspins bank on the old files too, and the
difference there, three late picks refused where they were started and snapped at the landing, shows in no picture. A
ride cost 3.23 to 3.50 ms a tick on the plaza with this slice (23 rides, mean 3.31) against 3.21 to 3.27 ms on the old
files (3 rides); two rides had one tick over 8 ms (8.60 and 8.37) where the old files' longest was 6.54. Getting on
and off at the default start was as before (t966: three Mounts rode, the board back 2.46 to 2.51 s after each ride;
t967: two, 2.35 and 2.36 s).

What did not go as predicted. One: chop-tw-tap's third hop, RB and the stick held 300 ms, printed 'One Hander Right at
0.30 s cut' in three of three. Picked 18 steps up, the pose enters for 11 steps, is held until the stick comes back 18
steps after the pick and recovers for 8, which ends on step 44, the step the wheels touch. The same hold picked a step
earlier was done (t965). A pose does not let go by itself as a turn is caught by itself, and the comment in
trick_adapter.lua that a 300 ms hold has the hand back 2 steps before the touch is not true in the game. Two: the late
refusal is a step generous in the game. For the 3.39 m/s take-off it predicts the touch 45.16 steps up; the game flew
44 steps (Air 0.73 s) in 18 of the 23 plaza launches and 45 (0.75 s) in five (t963, t973, t974, t975, t988, the same
five whose ticks cost 3.39 to 3.50 ms where the others cost 3.23 to 3.33; why is not known). So the last pick it
accepts of each kind (a bar 21 steps up, a tail 19, a pose 25) ends its re-grip or its recovery on the touch step of a
44-step flight: the offline walk at 44 steps says such a turn prints 'caught' and scores nothing, as the Whip Right at
0.32 s of t962 and t976 would have; the log has no score line to check that. Three: the flick's strength counts real
frame time, so the same quick pull does not give the same hop twice (0.65 to 0.78 above). Four: one barspin started at
0.27 s where 0.28 or 0.30 was predicted (t976: that hop left the ground 3 steps after R3, not 2). Five: in t974 four
hops made while riding rose 0.50 to 0.79 m with the same 0.75 s in the air (the ground there is not level); the
refusal's flat rule reads such a flight as up to 51 steps long, the limit described above. The first two are the next
slice's first items; this slice's plugin files are left as they were trialled.

Also seen. Every launch whose script ends on the bike ended with 'The ride stopped. Going back to the skateboard.'
when the trials' virtual controller went away, on the old files as well, so that ending is the script's. In t961 alone
the reason logged for it was 'current Core Source/Follow/body/epoch force guard refused' and not the input source's
cleanup, on the same tick as the others (1,839 ticks into the ride): that guard is older than this slice and is one of
two checks that can see the controller go first; no other launch since t611 shows it. The logs of eight of this
slice's plaza launches and of the baseline's t970 end before any line about the skateboard, the script being over. Not
tried: a real hand and a real controller, a trick off a ledge or onto a kerb, tricks from a grind or a manual, and the
HUD's score beyond the four pictures named.

The same batch ran nine launches of bd2fdf1f's files for round fourteen's open points. At the kerb (t989 to t991):
t990 logged the kerb rule's own hold with state 401 while the mod was idle, 'Kerb hold: the rider is on the board in
state 401, held still for 1 s ... Y goes back to the game, whose Y steps them off.', and its end '(moving)' 13.3 s
later, both for the first time from this rule in a launch; in t989 and t991 the Return itself waited on a board held
in state 403 and said so, and the rider was on the board about 27 s after the ride. No idle held 403 came up. On the
merged ReSkate (t992 to t994, the first launches of bd2fdf1f there): no error line and the normal ending; in t992 the
first Mount stopped 1.2 s after its A while taking the controller ('capture authority lost: authority_lost', with a
62.6 ms frame gap in that second) and the next two rode; in t993 the first ride ended 'following body observation
unavailable' while coasting and the board was back 20.6 s later, about 78 m on, and the second rode; t994 rode 1,986
ticks to its Return. A ride ended by a lost capture is in no other trial since t611 on either ReSkate; the body-read
ending is (t627, t648, t700, t761, t772, t865, t871). Three launches cannot say whether the merged ReSkate does either
more often.

## A board held on a kerb in bike mode, 2026-11-28

Round fourteen's second pass changes only y_button.lua: in bike mode, a board the game holds still on a kerb or ledge
while the mod is idle gives Y back to the game, whose Y steps the rider off. How the bike rides, Entry, the guard and
arrive presses, the A rule, every timing outside this rule and every existing HUD line stay as they were.

What was found. In t932 (state 401; the game showed 'Fakie FS 50-50 Grind', then 'Fakie FS Axle Stall') and t934 (state
403; 'Fakie FS Nose Grind', then 'Fakie FS 5-0 Stall'), with bike mode on and after a finished Return, Y was kept from
the game from entry=skateboard (04:28:50.827 and 04:36:18.056) to the shutdown. The board slid about 38 m in about 10 s,
peaking at 6.8 m/s, and was then held still for about 44 s. The scripted Y at 44 s and 48 s and the Return chord at 58 s
did nothing, and nothing was logged. In t936, with bike mode off, the game's own Y stepped the rider off the same hold
at 04:44:08.409, and LB + A then mounted on foot. The cause was wanted() and press() as they were: once Y was kept,
wanted() kept it for any rider not down and not in the other stock state, so a held 401 or 403 kept it, and press()
returned false with no word for a rider not standing. A and the stick do nothing in such a hold (t918), and the game's Y
steps a rider off a held 403 in about 0.2 s (t918, t920, t930, t936, t940). The state number and its change count do not
change between the slide and the hold, so only speed and position tell them apart.

The reading. The window (KERB) is counted only while bike mode is on, the clock reads, the game is in front with no
menu, Entry is idle (idle, skateboard, preflight_refused, blocked or spent, with no Recover or Return owed), no Y press
is being carried out and a Mount can start (Entry's next start is 100 or 504). There the rider is read once a tick, from
the same telemetry as before. A read counts when the rider is on the board (skater, the watch valid, known not
ragdolled, not in the air, no teleport pending: Entry's ledge guard, which leaves skater.get's airborne out), in a kerb
state (400 to 499, or 701), with a finite speed, a vector position with finite x and z and a state-change count, at 0.10
m/s or less. A counting read continues the window when it has the same state and change count, lies within 0.05 m of
where the window began and comes no more than 250 ms (GAP_MS) after the last read; any other counting read starts a new
window, and a read that does not count ends it. The window is held after 1 s and at least 10 reads. The numbers are
Entry's STAND.still_ms, still_samples, still_mps and move_m. 402 and 701 are included here, unlike in Entry's Return
rule, since no Return is under way; the 402 and 701 flickers seen at a kerb's lip lasted 0.67 s or less (t938, t635,
t668). Elsewhere no window runs, so bike mode off, a busy phase and a phase with no Mount able to start read no
telemetry they did not read before, and Entry's next start is still asked once a tick (in the real Entry it reads
telemetry).

When Y goes back and when it is kept again. While a window is held and Entry is idle, wanted() gives Y back. As with
every mask change the give-back is made only with the real Y read up (an unreadable pad counts as up for a give-back),
so a Y held down through the hold stays kept until it is let go. Y is kept again only by the existing rule, once the
rider stands in the state the next ride starts from (100, or 504 with on-foot Mounts open), so the mask cannot flap
during a hold. Y is never given to the game mid-slide: a moving board never counts.

The HUD. While a window is held, counted on the last step, with Y not kept and given back by a kerb window (this one, or
an earlier one with Y not kept since), the HUD shows 'Your board is held on a kerb or ledge. Press Y to step off it.'
(62 characters) in 401 and 403, the states where the game's Y has been seen to step the rider off (401 since t946, t948
and t952, where the first files of this pass still showed it the neutral line), and 'Your board is held on a kerb or
ledge. Y is the game's own here: try it to step off.' (84) in any other kerb state. It comes after a pending
press's line and before a told word, and since main.lua shows it ahead of Entry's line it also covers Entry's 'Press Y
to ride again.' from an LB + A in the hold. With Y already the game's for another reason (a Return that ended on 402,
say) nothing is shown or logged. A Y pressed with Y kept, the mod idle and the rider on the board in a kerb state above
0.10 m/s is told 'Your board is moving on a kerb or ledge. Press Y once it has stopped for a second.' (82) for the 4 s
notice; the game gets nothing and nothing else changes. That word goes once the rider reads off the board or out of a
kerb state, at 0.10 m/s or less, or once a window is held. A pad the SDK reads natively (playstation true) is not told:
the mask does not reach it, so its Y reaches the game and the press is today's silent false.

The log lines, each with '[BMX] '. (a) Once, when a window becomes held with Y kept: 'Kerb hold: the rider is on the
board in state S, held still for 1 s (V m/s, moved M m, N reads) while the mod is idle; Y goes back to the game, whose Y
steps them off.' with Y up or the pad unreadable, or ending '; Y goes back to the game once it is let go.' with Y down.
A window that becomes held while Y is already the game's logs nothing. (b) When such a hold gives Y back once Y comes
up: 'Kerb hold: Y let go; Y goes back to the game.'. (c) When a held window ends on a read: 'Kerb hold ended after T ms:
the rider reads state S at V m/s<reason>; Y stays the game's until they stand where the next ride starts.', or, for a
hold logged with Y down that ends before Y is let go, '...<reason>; Y was never given back and is still kept.'. The
reason is ' (not on the board)', then ' (state changes)' (the state or change count differs, or the state leaves the
kerb states), then ' (moving)' (a kerb-state read on the board above 0.10 m/s), then none for a read missing a field,
then ' (a gap in the reads)', then ' (moved)' (a counting read farther than 0.05 m from where the window began), the
first that applies. A missing speed is written 'at a speed that could not be read'. In the game a hold ends on a fast
kerb-state read, not a state change: t936 read 403 at 0.323 m/s before 504, and t940 403 at 5.393 m/s, then one still
read at a new spot (a fresh window that never holds), then 504. The other ends are 'Kerb hold ended: the rider could not
be read.', 'Kerb hold ended: the clock could not be read.', 'Kerb hold ended: menu or game not in front.', 'Kerb hold
ended: the mod is busy (phase P).', 'Kerb hold ended: a Y press is being carried out.', 'Kerb hold ended: no Mount can
start now.' and 'Kerb hold ended: bike mode off.' (from the switch only); an unload ends a window with no line. An end
line is written only for a window whose hold was logged with Y kept, or that holds while Y is the game's because a kerb
window gave it back. The moving press logs 'Y pressed with the rider on the board in state S at V m/s; the board is not
held, so Y stays kept and the game gets nothing.' and then 'told: ...'. The existing 'Y given back to the game.' and 'Y
kept from the game for the bike.' are unchanged and still folded per phase. No log line can raise: the numbers are
written without a format that needs a number (the distance moved alone uses one, and is made only of finite reads),
and the window is cleared before any line is formatted, since y_button's step runs outside a pcall in main.lua.

What does not change: the A rule (wanted_a), the mask-off branch of wanted(), the rule that the mask changes only with Y
up, press() outside the moving branch, the guard and arrive presses, Entry, main.lua and the mod's README.md.

Left as it is, and known. An LB + A in the hold's first second still tells Entry's 'Press Y to ride again.' and logs it;
once the window is held and Y given back, the HUD shows the held line over it. The Return chord after a finished Return
is still refused (stock_attempted stays true). A hold that begins while a Mount's step-off waits on the board (phase
stepping_off, hold state 100) runs no window and keeps Y kept, as before. A hold that slides again after the give-back
leaves Y with the game until the rider stands where the next ride starts, as with bike mode off; this has never been
seen (the holds lasted 13 to 44 s, until a Y). A natively read pad gets the give-back, which is harmless there, and its
Y reaches the game as before. With on-foot Mounts closed (the source default) the bike takes three presses from a hold:
the game's step-off, an arrive press that brings the board out, then the step-off for the bike. A slow creep (0.05 to
0.10 m/s, drifting more than 5 cm) never holds, and a change count that steps during a hold restarts the window each
time; a Y there is still silent. Neither has been seen in a launch.

What no launch has shown: the game's Y in a held 402 or 701; a Y pressed mid-slide with Y kept; a stall a player holds
still on purpose; an idle held 402 or 701.

The cases are constructed, in the button suite: 32 new cases, and the fixture's telemetry gives speed, position,
watch.changes and teleport_pending, nil or false by default, so every existing case reads no window. The real chain case
wraps the chain fixture's telemetry inside y_button_tests.lua; remount_chain_fixture.lua is unchanged. On 1fa5295e's
y_button.lua twenty fail: a held 403; a held 401, 701 and 402; a creep and a change count stepping; Y held through the
hold; the game's Y with on-foot Mounts open and closed, each ending '(moving)'; a direct 403 to 504 ending '(state
changes)'; a release into 100; a slide after the give-back; a moving press; a menu in the hold; a guard press dropped as
the board enters 403; an unload; a read with no speed (one end line, no error, the next tick as usual); the moving word
cleared at 100 and by a hold; ten reads needed; each end line word for word; a hold logged with Y down that ends before
Y is let go; Entry's next start asked once a tick (at its give-back part); and the real chain, where after LB + A the
HUD shows the held line. Twelve pass, as guards: a fast then slow slide; a 300 ms gap; presses with Y already the game's
or in the air; a natively read pad; bike mode off (no telemetry read); a rider down or being placed; a busy phase; the
step-off wait's known gap (Y kept, no window, no line); 402 and 701 flickers; no Mount able to start (no read, no line);
ten realistic grinds (on the board, 3 to 7 m/s, moving) and a 0.8 s stall; and a hold with Y already the game's for
another reason. Fourteen mutants were checked, each failing a new case: giving Y back with Y down, dropping the speed
bound, the drift bound, the ten-read rule, the gap check or the change-count check, counting in busy phases, showing the
held line without a kerb give-back, never clearing the moving word, telling a natively read pad, formatting a missing
speed with the window still set (it raises), keeping Y again at once after a give-back, leaving 402 out, and showing the
line only for this window's give-back. The ten-read rule's and the give-back's mutants passed every case until the
review added the cases that now fail them. Undoing the review fixes (the end line's tail with Y still kept, and Entry's
next start asked once a tick) fails the two cases written for them.

The plan went from 63 suites, 1,594 cases and 409,099 assertions to 63 suites, 1,626 cases and 409,762 assertions, all
passing in three full runs with identical counts and results, and those counts are pinned in the plan: the button suite
from 110 cases and 48,478 assertions to 142 and 49,141; every other suite keeps its counts. Test/README.md is not
pinned.

Game trials, 2026-11-28: fifteen launches, t946 to t960, read by a reviewer and by a refuter given the main reading.
t946 to t958 ran this pass's first files (92abcea1), t959 and t960 the files with 401 in step_seen (bd2fdf1f). With
bike mode on, three launches ended a finished Return with the board held still in state 401 while the mod was idle:
t946, t948 and t952. In each the hold line and 'Y given back to the game.' were logged on the same tick about 1 s
after the board's first still read (07:06:09.668, 07:13:42.389 and 07:27:54.523: 0.02 m/s, moved 0.001 to 0.004 m, 62
reads), the pictures show the HUD line while the board was held and none before or after, the scripted Y at 44 s
reached the game, the hold ended '(moving)' at 0.75 to 0.86 m/s about 0.26 s after that Y's press (the step-off itself
beginning), and 504 followed 184 to 233 ms later. The Y at 48 s then started a Mount. It rode in t946, which is t932's
stuck rider put right. In t948 and t952 the ground check refused it ('Something is too close to the bike. Step away
from it and try again.': the board had been held beside a bin and a newspaper box), so there the rider is free but has
to walk away first. Those three launches ran the first files, so the line they showed for 401 was the neutral one. The
step-off line that 401 has since bd2fdf1f has not been shown by this rule in a launch: neither t959 nor t960 reached an
idle hold. Its words were on the screen in t959, from Entry: there, with bike mode on for the first time, a Return was
still waiting when the kerb took the board, Entry's sliding and held lines were logged and shown, the game's Y stepped
the rider off, the Return finished and the next Mount rode (t955 did the same with bike mode off). No 'Kerb hold' line
was written in any other launch: t949, with bike mode off, had an idle 403 slide and hold and logged nothing of the Y
rule or the kerb rule, and the rest had no hold. Not seen in any launch: an idle held 403 with bike mode on (t934's
case, which rests on the cases and on t936 and t940), the moving word and its log line, a hold logged with Y down, and
any end of a hold other than '(moving)'. The scenario written for the moving word (a Y at 24 s) never met a board
sliding with Y kept. In t948 and t952 the Return was still waiting, Y was the game's, and the game's own Y stepped the
rider off a board sliding at 6.4 to 6.6 m/s (on foot, not ragdolled; the Return then placed them on the board again,
which rolled on into the 401 hold): so the game's Y does step a rider off in mid-slide, at least while a Return waits.
In t956 the board was rolling at 3.6 m/s in state 100, and that Y started Mount 2, which rode. The other launches:
t950's board rolled 69 m after the Return, the longest seen, and its Mounts were refused where it stopped; rides came
off in traffic or at a kerb in t953, t954, t957 (bike mode off) and t960, and t958's skateboarder slammed into a truck
on the slope before the second Mount, none of them in a phase where the window is counted. Get-offs took 2245 to 2962
ms against 2176 to 3162 ms in batch w, and the button's part of a ride's tick cost was 0.038 to 0.041 ms against 0.037
to 0.038 ms (the busy phase's end line is put together each tick; it could be skipped when no window is open). All
fifteen loaded the mod once with 0 ERROR lines, no 'Stopped:' line and a normal Shutdown line.

## A revoked step-off and the kerb's lines, 2026-11-28

Round fourteen changes two things in Entry (bmx_playable_entry.lua): a step-off whose Y the SDK revoked for its clock
before any press is asked for again, and a Return waiting on a rider at a kerb or ledge says so on the HUD. How the bike
rides, every timing, the number of tries, the looks, rays, placements and waits, what the Return does at a kerb (it
waits there as before, and the 402 stall rule still ends it on the skateboard), the button file and every existing HUD
line stay as they were.

A. A step-off revoked before any press (step_off). In t905 (22:38:22.170) the second Mount's step-off was accepted, but
the SDK revoked its Y before any press: status revoked, reason clock_unavailable, press_publications 0,
first_rejection_mask 256. The switch ended no_confirmed_report_pair and the Mount stopped blocked with no Y sent. t637
had the same revoke on a Return, whose own retry asked again and rode. Now a step-off is asked for again, once per Mount
and through the existing ask-again path with its guards and timings, when the switch's status for the step-off's request
reads phase done, outcome failed, reason no_confirmed_report_pair, not retained and acknowledged, and its terminal
receipt reads terminal, status revoked, reason clock_unavailable, press_publications '0' (a missing count is not proof
of none), claim released, no report debt and not quarantined. The ask-again's trace reads 'Step-off asked for again,
once: the SDK ended its Y before any press (revoked, mask N), state S; no Y was sent.', with the receipt's first
rejection mask and the rider's state. It is a log line; no HUD string was added or changed. Only that receipt counts: in
t611 to t917, 19 of the 21 revokes came after a press (mask 1280 or 131072), and those still stop as today, since a
second Y after a press could put the rider back on the board. A revoke for interference before a press (the player
touching the pad in the warmup), an expired or cancelled pulse, a rider on foot, down, in a menu or without focus at the
decision, and a second revoke all stop as today, with the existing blocked line and the Mount refunded. A failed
ask-again ends as the baseline_changed ask-again does.

B. A Return's rider at a kerb or ledge (state, return_step, help_line). In t915 a Return's Y left the rider on the board
at a kerb's lip, reading 403 through a 34 m slide and then a held stall, and the HUD said 'Waiting for the rider to
settle.' for 40 s. In the recon launches t918 and t920 the game's own Y at that kerb did the same twice: a 40 m slide in
10 s, then held with speed 0.01 to 0.035 m/s and a position constant to the millimetre; A and the stick did nothing, and
Y stepped the rider off at once. In the replay t930 the mod's own Return at that kerb did the same; a Y pressed with
bike mode on reached the game (y_button.lua gives the game its Y while the phase is returning), the rider stepped off,
and the Return went on by itself to the skateboard within a second. Now, after the Return's Y, a rider on the board in
any state 400 to 499 or 701, skater, the watch valid, known not ragdolled, not in the air, no teleport pending, with a
finite speed, a state-change count and a vector position with finite x and z, is a kerb read. Kerb reads for 1 s
(STAND.still_ms, gaps of no more than 250 ms) show 'Your board is sliding along a kerb or ledge. Going back waits for it
to stop.' (77 characters). A hold, the same state and state-change count at no more than 0.10 m/s (still_mps) within
0.05 m (move_m) of where it began, over 1 s and at least 10 reads (still_samples), shows 'Your board is held on a kerb
or ledge. Press Y to step off it.' (62). Under 1 s the old line stays, as 103 lasts 70 to 80 ms and 402 and 701 flicker
up to about 0.28 s at a kerb's lip (t635, t668). The 4 s notice and 'Press A to get up.' still come first, and any other
read clears both spans. 402 is never held: the stall rule ends that Return on the board by itself once the switch
settles, so a held line could only show inside the settle, where its Y would step the rider off a Return about to finish
(the round fourteen review); a 402 still gets the sliding line. Each span logs once: 'Return: the rider is on the board
in state %d at %.2f m/s for 1 s (not ragdolled, not in the air); the Return waits for them.' and 'Return: the rider is
on the board in state %d, held still for 1 s (%.2f m/s, moved %.3f m); the game's Y steps them off, and the Return waits
for that.'. An earlier plan to end the Return while the rider is held was dropped: t930 showed today's Return finishes
properly once the rider steps off.

What no launch has shown: the step-off's ask-again itself, since the revoke cannot be caused; a kerb state other than
403 held still; and whether stepping off mid-slide is safe, which is why the sliding line does not name Y. The kerb
lines need the real telemetry's speed, position and watch.changes in a kerb state, which the SDK source says it carries.

The cases are constructed. The remount chain fixture has three opt-in revoke modes (revoked, revoked_touch,
revoked_after, the last with an opt-in reason) and a per-pulse mode list. The step refused suite has nine new cases:
t905 for both sets of controls (revoked, then a second pulse rides, charged once); revoked twice (asked again once, then
blocked and refunded); revoked after a press; revoked for the clock after a press, which the press count alone refuses;
revoked for interference; revoked before a press with the rider on foot, down, in a menu or without focus; an expired
pulse; revoked, then the ask-again refused busy (no second ask-again); and a Return's revoked first pulse, which goes
through the Return's own retry. On 0031a075's bmx_playable_entry.lua three fail: t905, revoked twice, and revoked then
busy (it needs the ask-again the old file never makes); the other six pass, as guards. The two cycle entry suite has
eleven new cases: t930's slide then hold for 403; the lines for 401, 404 and 701 with both sets of controls; 402 inside
the Return's switch settle (the sliding line, never the held one, then the stall rule ends the Return on the board); the
game's Y stepping the held rider off, compared line for line with a Return without the new reads; t930's timing with the
switch's settle already ended; guards on a slow slide, interrupted holds, a counter step, a drift and a read gap; guards
on readings that are not a rider at a kerb (ragdolled, unknown ragdoll, in the air, a teleport pending, missing or bad
fields, other states, before the Return's Y); nine reads over 1 s; a fast read with the position unchanged; a non-kerb
state after the held line; and the lengths. On 0031a075's file six fail: t930's slide and hold, the other kerb states,
the 402 case (at its sliding line), the step-off comparison (its first half), t930's timing, and the non-kerb state
after the held line; the five guard and length cases pass. Five mutants were checked, each failing a new case: dropping
the press count test, holding 402, dropping still_samples, dropping the speed bound on a continuing hold, and not
clearing the spans. The remount routes suite adds one assertion to its 65 s non-stock case that neither new line shows.

The plan went from 63 suites, 1,574 cases and 407,068 assertions to 63 suites, 1,594 cases and 409,099 assertions, all
passing in three full runs with identical counts and results, and those counts are pinned in the plan: the step refused
suite from 9 cases and 488 assertions to 18 and 601, the two cycle entry suite from 157 and 7,626 to 168 and 9,542, and
the remount routes suite from 116 and 2,597 to 116 and 2,599.

Game trials, 2026-11-28: fourteen launches, t932 to t945, read by two reviewers. In t933, t937 and t941 a staging made
for the trials only cancelled the first Y pulse of the second ride's step-off before it pressed and showed the mod its
receipt as revoked for the SDK's clock (mask 256). The step-off was asked for again once and the Mount rode, with a
step-off of 2619, 2902 and 3237 ms against about 1800 to 2140 ms for an ordinary one. No launch from t611 on had used
the ask-again path before. The staging changes only what the mod reads, so a real clock_unavailable revoke (seen once,
t905) and a second revoke after the ask-again are still untried in the game. In t940 (bike mode off) a Return's Y left
the rider on the board at the kerb. The sliding line was logged at 1.30 m/s 1 s after the first 403 read and the held
line 1 s after the board stopped (04:58:02.653 and 04:58:12.836), and the pictures show each line while it was true. The
game's Y then stepped the rider off (504 at 04:58:26.387), and the Return finished by itself with a placement
(entry=skateboard at 04:58:26.970). The held line with bike mode on, and a held 402 during a Return, were not exercised.
In t932, t934 and t936 the Return finished on state 100 before the game slid the board 38 m into a held kerb stall, so
these lines never showed there (that case is the section above's). The get-off times of about 2.5 s against about 2.2 s
(t935 against t945) follow the phase of the game's 500 ms placement step within a launch, and they show on the play
beta's files too (t910 long, t905 both). t941's second ride came off (it hit something at 4.2 m/s) and its Return took
15.9 s; t939's first Return was disturbed by a traffic car (3162 ms); t944's step-off on the slope ended in a slam. None
of these points at this round. All fourteen loaded the mod once with 0 ERROR lines, no 'Stopped:' line and a normal
Shutdown line.

## Held Y and stopped Returns, 2026-11-27

Round thirteen changes only what the HUD's help line says in four situations, and adds log lines. How the bike rides,
every timing, the number of tries, the looks, rays, placements and waits, the mask that keeps Y from the game, the
Mount 0.32 s after a guard press is let go, the leak's word and the arrive press's 'The bike didn't come.' stay as they
were. The game trials that showed each situation are named below; the trials of the new lines are at the section's end.

A. A held Y under the guard (y_button.lua). In t882 a rider in bike mode held Y 4 s, and the HUD kept the guard's line,
'Getting the bike ready: stand still.', which never said that the bike waits for Y to be let go. Now a guard press
whose Y has read down for 1 s (HOLD_TELL_MS) says 'Let go of Y to get on the bike.' (31 characters) on foot or 'Let go
of Y to step off the board for the bike.' (47) on the board, for as long as the latest read shows Y down. A read with
Y up clears the hold and the line goes back to the guard's own; a read the pad cannot answer keeps the hold's start
but shows the guard's line. The guard taps recorded in t611 to t886 were 200 to 242 ms (31 presses), so a tap never
shows the line. The leak's word, a busy Entry and an unload still win over it.

B. A guard press dropped at 6 s (y_button.lua). PRESS_LIMIT_MS still drops a guard press 6 s after the press, before
the bike is asked for, with Y kept until it is let go. It used to be dropped without a word. Now, when the last read
shows Y down or the let-go line was due on a tick with Y read down, it says 'Y was held too long. Let go of Y, then
press Y again.' (53) for the 4 s notice and logs 'told: ...' and 'A held Y ran past 6 s and was dropped before the bike
was asked for; Y stays kept until it is let go.'. A rider who lets go after about 5.7 s, as told, is dropped too (the
Mount needs Y up 300 ms) and gets the same word. Any other guard press dropped at 6 s, such as a tap whose pad stopped
answering, shows no word and logs 'A Y press ran past 6 s and was dropped before the bike was asked for.'. No launch
recorded held a guard Y that long; this is t882's hold taken past 6 s.

C. A Return stopped by Ys refused for want of the controller (Entry's stock_stop). In t662, t781, t848 and t885 the
SDK refused the Return's Ys with request_refused:source_unavailable (t848: four, then readiness_lost; t885: three Ys
kept on foot, then two refusals), the fifth request stopped the Return, and the HUD said the general 'That didn't
finish.' line. In every one of those launches the trials' harness had unplugged its virtual controller when its
script ran out, so the cause in every recorded case was the harness. Now the stop says 'Check the controller is
connected, then press Y for your board.' (63) with LB + A, or 'Check the controller is connected, then press Y to
ride.' (56) in bike mode, when the last failed Y was refused with source_unavailable, source_stale or source_changed.
Any later answer clears that but readiness_lost, which leaves it (t848's shape). It comes before the no_board line, and
a Return after a new Mount starts clear. The five requests, the stop and its 'Stopped:' line are as they were.

D. A Return asking again after the game kept the rider on foot (Entry's help_line). In t830 (first Y) and t885 (first
three Ys) the game kept a still rider on foot after the Return's Y, and the HUD kept saying 'Going back to the
skateboard: let go of the controls.' to a rider who had let go. Now, while the request after such an answer is under
way (from its Y to its answer), the line is 'The game kept you on foot. Trying again: stand still and let go of the
controls.' (80, for both sets of controls). While that request waits for released controls, a look or Core's
refusal the old line stays; the 4 s notice and 'Press A to get up.' still come first; a fall or any other answer
clears it, and a Return after a new Mount starts with the ordinary line. A second pass: the line gives way to the
ordinary one as soon as a request's rider reads on the board (state 100), until that request's answer. In game trial
t895 the request after a kept one put the rider on the board, who read state 100 for about half a second before the
switch reported the board, and by the code the first version would have kept the kept line up all that time with the
rider already on the board (no picture caught it). An answer that keeps the rider on foot again brings it back.

What the words claim that no launch has tried: that pressing Y after a stopped Return gets the board (LB + A) or asks
for the bike (bike mode) once the controller is back, since the harness could not reconnect its pad; that a real
controller dropping out during a Return ends this way, since every recorded case was the harness; and that of the
three reasons only source_unavailable can arrive as a request's refusal (source_stale and source_changed revoke a
pulse under way and reach the switch another way; they are in the check only as a precaution). With LB + A and direct
on-foot Mounts open, the controller line sends the rider to Y for the board, the longer way, as the no_board line does.

The cases are constructed. The button suite has ten new cases and one rewritten: the 6 s drop with Y down now says
HELD_LONG (the old case pinned the drop without a word); the let-go line on foot and on the board from 1 s and the
Mount after it; taps of 50, 240 and 900 ms; a pad unread for two ticks mid-hold; the leak's word past 1 s; a busy Entry
and an unload; letting go as told at about 5.7 s; a tap whose pad stops answering after its release was read, and one
whose pad stops before it; held right through 5 s and 6 s; and the lengths. On 4fcff47b's y_button.lua the rewritten
case and seven new ones fail; the taps, the busy Entry and unload, and the lengths pass, as guards. The two cycle entry
suite has ten new cases and one fixture option (the nth request's failure reason): five refusals for each of the three
reasons and both controls, t848's and t885's shapes, one refusal then four kept answers beside a step (the no_board
line), a Return after a new Mount with five readiness_lost answers, the kept line on the second request and not while
it waits, five kept answers, a rider down and falls (with three rows showing any later answer clears the kept flag), a
Return after a new Mount on its first try, and the lengths. On 4fcff47b's bmx_playable_entry.lua six fail: the three
controller cases, the kept line on the second request, the five kept answers and the down-and-fall case (at its
precondition); the no_board case, both new-Mount cases and the lengths pass, as guards. In the remount routes suite
the case where the real switch refuses five pulses for an unplugged controller now expects the controller line; it
fails on 4fcff47b's entry file. Two mutants were checked: carrying the controller flag into a new Return fails only
the new-Mount readiness_lost case, and never clearing the kept flag fails only the down-and-fall case. The second
pass adds three two cycle entry cases, with the switch held settling for 60 ticks: t895's request after a kept one
putting the rider on the board (the kept line on each of 30 ticks on foot, then the ordinary line on every tick to the
skateboard, for both controls); the same with one tick of the switch's passing state between (the settle line on that
tick); and a rider on the board, then on foot again and kept once more (the request after it has the kept line on
every tick). All three fail on 82a32fd3's bmx_playable_entry.lua. A mutant that clears the flag on an on-foot read
fails the first at its first tick on foot.

The plan went from 63 suites, 1,551 cases and 406,449 assertions to 63 suites, 1,574 cases and 407,068
assertions, all passing, and those counts are pinned in the plan: the button suite from 100 cases and 48,352
assertions to 110 and 48,478, the two cycle entry suite from 144 and 7,133 to 157 and 7,626 (154 and 7,504 before
the second pass), and the remount routes suite stays at 116 and 2,597.

trial_sum.py (runs\round9-20261125\tools) now prints 'Return after ride N: pad gone (harness): ...' for a Return one
of whose own TRIAL_GEAR rows ended failed with one of the three refusals; on the round-nine logs it tags t662, t781,
t848 and t885's second Return, and not t830, t886, t633, t663 or t782.

Game trials of the first pass (82a32fd3), 2026-11-27: twenty-one launches, t887 to t907, on one PC. The candidate ran
with the trials' logger on the play ReSkate (t887 to t896, t898 to t901, t907) and on the one with the hook fix (t897,
t906), and the first pass's final files ran without a logger on the play ReSkate (t902, t905) and on the merged one
(t903, t904). Every launch loaded the mod, logged no ERROR line, reached the game's normal ending line and left no
dump. All four lines were seen whole on screen.

A. With Y held 5 s on foot the picture 0.2 to 0.8 s after the press shows the guard's line and the next, about 3.5 s
after it, 'Let go of Y to get on the bike.' (t887, t890; also t888 and t889); held 5 s on the board it is 'Let go of
Y to step off the board for the bike.' (t887, t890). The change at 1 s falls between pictures. The request began 0.31
to 0.33 s after Y was up, as before.

B. Held 7 s, the press was dropped 5.99 s after it began, with 'Y was held too long. Let go of Y, then press Y
again.' logged and on screen for its 4 s (t888). Let go at 5.8 s, it was dropped 0.2 s later with the same word,
which there asks for a Y already let go (t889). A 240 ms tap after each brought the bike.

C. With the trials' controller unplugged half a second into a Return (a script that ends at the Return chord, the
game left open 14 s more), five requests were refused in 1.5 s, the Return stopped as before, and the line stayed on
screen: 'Check the controller is connected, then press Y to ride.' in bike mode (t891) and '... for your board.'
with bike mode off (t892). It also happened by itself on the final files, when a script ran out during a ride (t902).
The controller never comes back in these launches, so pressing Y once it is reconnected, a short dropout and a real
controller remain untried.

D, by chance. At a Return on level ground the game kept a still rider on foot twice and the third request got the
board (t895). The two pictures taken during the second request show 'The game kept you on foot. Trying again: stand
still and let go of the controls.', and the three before them the ordinary line. In each kept request the game had
done nothing for 3.75 to 4.6 s before the script's own presses made the rider jump; such a jump is not read as down,
so the line would follow a player's own jump too. That launch's log is where the second pass's fault was found. No
launch reached a Return on the hill.

What did not change: ordinary 240 ms Y taps in bike mode did what they did before (t896, t897, t898, t902, t903,
t907: no let-go line, no Y reaching the game, the y section of a riding tick 0.038 to 0.043 ms as on c25), and the
scenarios c25 was accepted on matched it in Mount, Return and tick-cost figures (t899 to t901, t904 to t906). What
went wrong was traffic or older behaviour: riders knocked off, or Mounts refused, beside a bus, cars and trucks (t893,
t894, t896, t897, t899, t902), and a step-off stopped with 'That didn't finish.' when the SDK revoked its Y pulse
(t905, as t637). In t894 a Mount chord pressed by a rider knocked down on the skateboard showed round twelve's 'Press
A to get up, then press Y.': that line's first launch after a real fall. Not tried in these launches: D with bike
mode off (A and B do not exist there: Y is the game's own); A, B and D on the merged ReSkate; the second pass's
files. The review, with what it could not check, is claude-chop/runs/round13-20261127/review-v/result.txt.

Game trials of the second pass's files (58a10f8b), 2026-11-28: ten launches, t908 to t917: the final files without a
logger on the play ReSkate (t908, t910, t917) and on the merged one (t909, t911, t916), with the logger (t912) and on
the slope copy (t913 to t915). All loaded the mod, logged no ERROR line, ended normally and left no dump. On the
final files a Y held 5 s showed both let-go lines and both Mounts rode (t908). On the merged ReSkate a Y held 7 s
showed the let-go line and then 'Y was held too long. Let go of Y, then press Y again.' for its 4 s, and a tap
brought the bike (t909): the first launch of A and B there. With the controller unplugged in a Return the controller
line stayed up on both (t916, t917). Three Mounts and three Returns on each took what they did on c25 (t910 against
t884, t911 against t883), and ordinary Y taps were as in t907 (t912). No Return had a request the game kept on foot,
so line D was not seen again and the second pass's change has no game trial: it rests on its three cases and on
t895's log. No log carries a hash of the mod's files, so that the final sets hold this commit's two plugin files
rests on the sets' own record, not on the game.

All three slope launches reached the Return on the hill, and two got the board in 2.6 s (t913, t914). In the third
the Return's Y put the rider on the board at a kerb's lip, into a grind along it for 34 m and then a held stall
(state 403; the game's 'Fakie FS Nose Grind', then 'Fakie FS 5-0 Stall'), and the Return waited with 'Waiting for
the rider to settle.' for the launch's last 40 s (t915). That is older behaviour: only state 402 is known as a stall
on the board, any other state is waited for as a rider not yet settled, and only the 180 s limit would have ended it.
Still not tried: D with bike mode off, and a controller that comes back. The check is
claude-chop/runs/round13-20261127/review-x/result.txt.

## HUD lines, 2026-11-27

In four places the HUD's help line named something that was not what held the rider up. Only texts and one early
refusal change; how the bike rides, every timing and the Mount and Return steps stay as they were. The game trials
are at the end of this section; the items say what was known before them.

A. The slope refusal over something raised (mount_surface.lua). The plane is fitted to the six required floor rays
only. In t816 and t822 the front ones landed on a stopped car (t816: a taxi's bonnet on a level road), the fit tilted
to 37.6 and 61.3 degrees, and the rider was told 'This surface is too steep to get on.'. Now, when the ten other ring
rays disagree with that plane (one has no hit or lies more than 0.30 m below it, or one is more than 0.30 m above it), the slope
refusal says 'Something is in the way of the bike, or the ground is too steep. Move a little and try again.' (93
characters). A bank the whole ring agrees with keeps the old words. Nothing that refuses or passes changes. A narrow
steep kicker under only the six supports also gets the new words, which are true for it too.

B. The held chord's wait at the Mount's request (Entry's help_line). In t741, t743 and t748 the HUD said 'Close menus
and let go of the controls.' for about 0.8 s while the chord's A was held, with no menu open: that wait is reached only
after the request has read the game focused, in play and with no menu or overlay. While the request waits only for the
kept button the line is now 'Let go of the controls to get on the bike.' (42). A menu, the overlay, focus or play
still give the old line.

C. The later ride's terrain retry (Entry's help_line). After a later ride's ground refusal the next Mount waits for
every control at rest (second_quiet) and said only 'Getting the bike ready: stand still.'. It now says what the same
ride's first try said, 'Getting the bike ready here: stand still and let go of the controls.' (68). This item had no
launch behind it when it was written: no launch had pressed Mount again after a later-ride ground refusal (t814 to
t853 reached that refusal seven times), so the retry's wait had never run in the game; t857 and t859 below are its
first runs. The lines such as t814:819-820 are LB held alone with A
kept from the game, not a chord, and no Mount followed them. In bike mode y_button.lua's own line for the press stays
'Getting the bike ready: stand still.' and the HUD now changes to the let-go line when the retry starts.

D. A later Mount pressed lying down (Entry's mount). After a Return the board's phase reads no readiness, and a rider
lying down reads as on foot, so in t765, t768, t815 and t824 the Mount started its step-off, the first quiet read
stopped it ('Observed on-foot preparation lost its504 baseline.') and the HUD said 'That didn't finish.'. Such a Mount
is now refused before anything starts, as the first and a reopened ride refuse it: 'Press A to get up, then hold LB
and press A.' (44) or 'Press A to get up, then press Y.' (32) for the 4 s notice, no attempt charged, nothing asked of
the owner. A rider who goes down after the Mount started is still stopped by the quiet's guard. Only LB + A and the
BMX page's Mount button reach this refusal: F8 is Return, and a Y is refused by y_button.lua for a rider who is not
standing. LB + A pressed lying down also sends its A to the game, which usually stands the rider up, so the notice
can stay up for the rest of its 4 s after they stand (the board's phase does not clear it, as the first ride's idle
phase does not). One thing is lost: a Mount from the BMX page's Mount button pressed while still down leaves no line
once the 4 s notice has gone, where the blocked phase used to say 'Press A to get up.' until they stood.

The cases are constructed: three new in the spawn survey suite (A, and checks added to the 35 degree case), one in
the remount routes suite (B) and four (D, two for each set of controls), two in the button suite (B) and one in the two
cycle entry suite (C, beside checks added to the terrain retry case). Every new case and every changed expectation fails
with bf56ae39's files except D's quiet-guard case and the checks added to the 35 degree case, which pin what does not
change. The t822 shape (case 18) is pinned at its measured fit: 61.34 degrees with a 286 mm residual, under the
broken limit of 300 mm. The plan went from 63 suites, 1,540 cases and 405,620 assertions to 63 suites, 1,551 cases and
406,449 assertions, all passing, and those counts are pinned in the plan.

Game trials, 2026-11-27: thirty launches, t857 to t886, on one PC, on the play ReSkate, the same with the hook fix
(eleven launches, the sets whose names begin p3) and, for the final files, the merged one (t880, t883).
Every launch loaded the mod, logged no ERROR line, reached the game's normal ending line and left no dump. All four
lines were seen whole on screen, in pictures at 2560 x 1440. Two of them could only be staged: trial-only copies of
the mod gave the mod's own code its input, so those launches show the words for that input and not that the game
produces it.

A, staged. A copy raised floor rays 7, 13 and 14 of a later ride's first survey by 1.15 m, the shape of t816. The
judge refused at 36.5 degrees with the new words, and the 93 characters fit on one line (t857, t859; with bike mode
on, t882). No launch had a real car under the survey, and none a real bank, so 'a bank the whole ring agrees with
keeps the old words' rests on the cases. A bank where one outer ray finds nothing gets the new words too.

C. The retry's wait ran in the game for the first time. With the chord held 4 s after the staged refusal the phase
stayed preparing for 4.6 s with the new line on screen, then the survey passed on the game's own answers and the
third Mount rode with attempts still at 2 (t857, t859). In bike mode a held Y is kept by y_button.lua's own press,
which waits for Y to be up for 0.3 s and shows 'Getting the bike ready: stand still.' meanwhile (one picture, near
the end of a 4 s hold; the rest is read from the code). The Mount began once Y had been let go and its wait took
0.6 s (t882), so there the new line shows only that long and no picture has it. For the hold itself the HUD still
does not say to let go, and a Y held past 6 s is dropped with no word: older behaviour, left for another change.

D, staged. A copy asked the game for a wipeout 2.5 s after the Return (through skater.control, a permission the mod
does not have). The chord pressed lying down logged 'Mount cannot start: rider is down at an on-foot Mount from the
skateboard phase', showed 'Press A to get up, then press Y.' (t858, t860) or '... then hold LB and press A.' (t881,
bike mode off), charged no attempt and started nothing. The chord's A stood the rider up, as expected, and the next
Y or chord rode. A crash during a ride and the BMX page's Mount button were not tried. In t867 a Mount pressed
upright on a rolling board, whose step-off the game then turned into a fall, took the older path ('That didn't
finish.'), as it should: the new refusal is only for a rider already down at the press.

B. With a launch's first chord held 8 s the request waited 7.8 s with 'Let go of the controls to get on the bike.'
on screen, and the bike came when the chord was let go (t877, t878; the final files in t879 and, on the merged
ReSkate, t880). Held 1 s, the wait is the 0.8 s it was (t861 to t864: 802 to 818 ms), too short for a picture. The
same line is returned for the two or three frames any chord's A is still down when the request is reached, where
the menu line was before.

What did not change was looked for in twenty launches on the scenarios c24 was accepted on (t861 to t876, and the
final files in t879, t880, t883 and t884): Mount and Return timings are c24's, and a riding tick costs what it did,
the help line's share 0.003 ms. On the slope copy both Mounts from a board rolling at 2 m/s rode (t885, t886);
batch t's four 'chop-slope' launches (t867, t868, t873, t874) had no placement and ran on level road. The slope
copy is the c23 placed copy with this round's three plugin files, not the final package. What went wrong in these
launches is older behaviour or traffic, not this change. A taxi drove into the bike and carried the rider off, and
the Return asked for the board though its look found no ground under a rider standing on the bonnet (t865). On the
hill, with a taxi stopped in front, the game ignored the Return's Y three times (as its first Y in t830), the taxi
then pushed the rider 5.6 m, two more requests were refused, and the Return ended blocked with 'That didn't finish.
Press Y to ride again.' (t885; eight of the nine Returns found at that spot reached the board). One second Mount
was refused 'Something is too close to the bike' (t868, as t853). Rides also ended at a lamp post on the heading the
staged wipeout had left (t858), at a taxi (t859), at something not looked up (t872) and knocked down with a taxi
beside the rider (t882); t871 stopped as t865 did and got the board back. Single long ticks: 17.4 ms (t869), 17.2 ms
(t882) and 9.7 ms (t883, merged), as 16.8 ms in t810 on an earlier mod. The reviews, with what they could not
check, are claude-chop/runs/round12-20261127/review-t/result.txt and review-u/result.txt.

## First-ride Mount pressed while moving, 2026-11-26

In t742 a launch's first Mount, a chord pressed while walking at 4.7 m/s, was refused 233 ms after it with 'Stand
still while the bike gets ready. Hold LB and press A again.', and the standing chord 5 s later rode. The first ride
read the rider once, at the survey's start the tick prepare first answered ready, had no wait for rest before it, and
refused any later move of more than 0.25 m. It was the only one of the 371 Mounts in t611 to t772 refused this way;
the five Spawn stops 'You moved while the bike got ready' (t651, t653, t660, t683, t707) came from walks that began
after the bike was asked for, and this change leaves them, mount_step's check and every later cycle as they were.
Now, on the launch's first ride only (its terrain and other retries too), Entry reads the rider and the left stick
before each prepare call. A rider still at the first read goes on that tick, as before. Only the stick pushed or a
speed over 0.05 m/s starts a wait, so a rider down or in the air at the press keeps the facade's give-back and its
words. Once it has begun the Mount waits, asking nothing of the SDK or the game's input, until the rider has read at
rest for 300 ms and three reads with no gap over 250 ms: speed at most 0.05 m/s and vertical speed at most 0.1 m/s
(the board switch's still rule), not in the air, no teleport pending, state 504, the stick let go. A field that
cannot be read is not moving, and is logged once. Then it prepares, surveys and asks for the bike by itself. The bound
is 2.5 s from the first read before prepare and does not run across a gap such as a menu: round nine's walks came to rest
577 to 780 ms after the stick was let go (t651, t683, t653, t660, t707), so with the 300 ms window a stick let go up
to about 1.4 s into the wait goes; t742's, let go 760 ms after the chord's A, would have gone at about 1.6 to 1.8 s
(estimated, no row). Still moving then, or at rest too late to fill the window (after about 2.2 s), the Mount is
refused with today's words; a rider who goes down or gets on the board during the wait is told what they are told
after a survey. The log has 'Mount waits for the rider to stop: ...' as the wait begins, 'Rider at rest N ms after
the Mount waited; preparing.' as it ends, and 'Mount waits again: ...' when a later prepare call finds the rider
moving again. A critic's review set the bound's pause across gaps and the rule that only horizontal motion starts the
wait; without the second, remount_routes_tests' cases for a rider knocked down or in the air at the first Mount fail.
The cases are constructed: 17 new in the preflight retry suite, one in the remount routes suite and one in the button
suite. 15 of the 17 and the button case fail with de86d88c's Entry; the other two (a still rider goes on the same
tick, a jump with no walk starts no wait) and the later-cycle case pass with it, as they pin what does not change.
The plan went from 63 suites, 1,520 cases and 404,702 assertions to 63 suites, 1,539 cases and 405,608 assertions,
all passing. A review then added a case for a moving read inside the window at rest (43) and a fall to case 30, and
found one limit: in a game so slow that every read follows a gap over 250 ms the window is never filled, and the
preparation's own 30 s end the Mount with its words. The plan as committed passes 63 suites, 1,540 cases and
405,620 assertions, and those counts are pinned in the plan.

Game trials of the rule before those two test additions: t773 to t788 (2026-11-26, the play build and the merged
build with upstream 086fb03e, seven new pad scripts that walk forward from 2.0 s and press Mount while walking). All
16 launches loaded the mod and have the game's Shutdown line. 'Mount waits for the rider to stop' came 11 times,
each on a launch's first Mount, with speeds of 4.63 to 4.82 m/s. In the 8 where the stick was let go 0.3 to 1.0 s
after the press the rider read at rest 850 to 1865 ms after the wait began (767 to 910 ms after the stick's
release) and the Mount rode on that one press (t774, t777, t778, t779, t780, t785, t787, t788), 2263 to 2963 ms
after the chord's A on foot (n=6) and about 2.5 and 3.2 s after the Y in bike mode (n=2, timed from a later line).
The bike came where the rider stopped, 1.0 to 5.8 m on. No rider rose during a wait, no Spawn stop followed a
'Rider at rest' line, and 'Mount waits again' did not occur. In the 3 where the rider walked on, the refusal came
2501 to 2516 ms after the wait began with the old words (t775, t776; t781 in bike mode with 'Press Y again'), and
the standing chord after it rode in 1136 and 1102 ms (t775, t776). A standing rider's first Mount took 1086 to
1136 ms (n=7) against 1103 ms for round ten's files in the same session (t783); no 'Mount waits' line came for a
standing rider or on a later ride. One more walking press, t773, brought no Mount at all: that launch's runtime
logged 'Hook activation failed ... operation=enlist thread' at start and never readied its overlay (the only such
launch of the 175 since t611); the mod's button lines saw the chord, and no Mount event reached the mod. In t785 the
first Mount waited and rode, and a later Mount pressed with A before LB (the jump, a later ride, where the wait does
not run) stopped with 'The ground changed while mounting. Try again.', the first such stop in those 175 launches;
the same path rode 11 of 12 times since round nine, t742 with the same script among them, and t785's rider stood
1.4 m from t742's. In t781 the walk-on script walked the rider on after the refusal until the rider was down ('Press
A to get up.' at its standing Y), and its ride from the next Y ended when the script ended. Not tried in the game:
going down or getting on the board during a wait, a menu during a wait, an unreadable speed, a real controller's
stick, slopes and stairs.

The final files ran in t789 to t800 (2026-11-26 and 27: ten launches, and round ten's files twice as twins, t792
and t795). The mod loaded once in every launch and no line is an ERROR. 7 of 7 first Mounts pressed while walking
and let go within the bound waited and rode on that one press (t789, t790, t791, t793, t798, t799, t800: at rest
816 to 1833 ms after the wait began; on foot 2263 to 2913 ms after the chord's A, n=5). With the first batch's
identical rule that is 15 of 16, t773 the one. A held walk in bike mode (t794) was refused 2500 ms after the wait
began and its standing Y then rode, as on the twin t795, whose refusal came 217 ms after the Mount began; in t781
the same script's standing Y had gone to the game. The walking chord on round ten's files (t792) was refused
233 ms after it, as in t742. The later Mount pressed with A before LB rode in 2 of 2 (t791, t800), from within
0.25 m of where t785's stopped. A standing rider's first Mount took 1103 and 1120 ms (t796, t797) with no wait
line. t798, on the merged build, has no Shutdown line: its ride and Return had finished, and its log ends 0.8 s
after 'Shutting down [24]'. t800 logged one mod tick of 108 ms in y_button.lua, a file this change does not
touch, on the skateboard after its second Return: the first such line in the 187 launches since t611.

## On-foot Mount chord, 2026-11-26

With round nine's files the Mount chord's A, pressed on foot, still reached the game and made the rider jump:
about 0.95 m up and back down after about 0.87 s (t636, t637), with both airborne flags false; t693's lines show
the rise after each of its two refused Mounts, vertical speed up to +3.6 m/s. Across t691 to t720 the 25 first
Mounts pressed on foot took 1534 to 1553 ms, 647 to 682 ms of it in Core's armed stage, against 1103 and 1120 ms
in bike mode, where no A is pressed (t713, t714).
The button now keeps A under LB when Entry can start at 504, and through Entry's 504 hold until the game's input
is handed on. Core's level rule still covers a native-read pad outside the XInput mask, an unreadable pad, and
LB and A arriving on one sample. These new button and Entry cases are constructed.
The unchanged checkpoint passed 63 suites, 1,481 cases and 387,739 assertions after a timed-out remount suite
passed alone with a longer runner limit. Each of the 23 new on-foot cases fails with the checkpoint's button file.
The final pinned plan passed all 63 suites, 1,504 cases and 404,276 assertions, with its source and wrapper pins matched.
The 3 s constructed hold reaches the ride without a timeout. A 46 s first hold reaches the survey's 45 s age
limit; a 61 s later hold reaches its 60 s admission deadline. Its HUD suggests another chord, which the constructed
Entry accepts and rides after the held A is released. Neither long-hold result has a game trial.

A second pass made the review's confirmed points right. A `game_buttons` call that raised left the button's hold on
for good, so every Mount waited out its 45 s or 60 s deadline; the hold is now off once a call has raised. The
"pressed and kept" trace drops its rider state when that state could not be read, as the other chord lines do. On
foot, a pad the SDK reads natively (`playstation` true: no XInput pad connected, read from its own HID reports, which
the mask does not reach) no longer has its A kept; the board rule is unchanged. The board switch's lifecycle line now
says why a baseline was long (`baseline_why=speed:<largest>`, `vertical:<largest>`, `speed_unread`,
`vertical_unread`, `samples:<n>` or `repeated_time`), with no change to what decides the wait. The button suite
runs the chain with main.lua's survey where it measures the kept A, its jump model follows t693's and t705's rows,
and its held-chord runs pin one bike request and which holds waited on A. The plan went from 63 suites, 1,504 cases
and 404,276 assertions to 63 suites, 1,520 cases and 404,702 assertions, all passing. Each new case fails with the
first pass's plugin files, or, where only the tests changed, with 529ef0e5's button file or a mutated one.

Game trials of the first pass's rule: t734 to t748 (2026-11-26), on the play build and on the merged build with
upstream 086fb03e, with four new pad scripts for the chord on foot. All 15 launches loaded the mod, have no [ERROR]
line and have the game's Shutdown line. 38 of 39 Mounts rode; the other was a chord pressed while walking (t742),
refused with 'Stand still while the bike gets ready. Hold LB and press A again.', and the standing chord after it
rode in 1103 ms. With LB pressed before A the chord's A was kept in 26 of 26 chords on foot (leads of 20 to 240 ms;
20 ms once, t740) and, as before this change, in 8 of 8 on the board. In the 24 on-foot ones with height rows the
rider did not rise; pictures of t734, t744 and t745 show the rider standing where t724's shows the rider in the air.
With LB and A in the same sample (t738, t739) or A first (t742) the A reached the game and the rider jumped 0.95 m,
as in round nine; those Mounts rode in 1370, 1354 and 1319 ms. A first Mount pressed on foot took 1102 to 1120 ms
(n=10 over both builds; Core armed 215 to 232 ms), against 1534 to 1553 ms with round nine's files (n=26; 1520 to
1553 ms, n=8, on the merged build with 086fb03e); bike mode's Y took 1086 to 1120 ms (t713, t714, t731, t746). A
later Mount pressed on foot took 1320 ms twice on the play build (t736) against 1385 and 1386 ms (t705), and its
survey read the rider on the ground in all 11 kept later Mounts with rows, where it read 0.27 to 0.33 m up before.
A chord held on holds the Mount until it is let go: 1.0 s held made a first Mount 1853 to 1887 ms (n=3) and 3.0 s
made a later Mount 4053 to 4087 ms (n=3). All rode; the help line meanwhile reads 'Close menus and let go of the
controls.' with no menu open (t741's picture). LB held alone for 2 s took A and gave it back with no Mount, and A
alone still made the rider jump (t748's pictures). A chord pressed after an LB-alone press in the same Entry phase
has no 'A kept' line of its own, only the counted line.

Board Mounts, the fall and bike mode took round nine's times in those launches, with these exceptions. One board
step-off was 100 ms longer (t734's third Mount, 2386 ms: its Y pulse began pressing 267 ms after warming, where
round nine's took 98 to 218 ms, n=127). On the play build the rider was back on the board 2378 to 2645 ms after a
ride on level ground (n=23) against 2229 to 2594 ms (n=29), after the same switch time; no line shows why. t735's
second Mount took the 600 ms baseline with the board reading 0.36 to 0.42 m/s through it (t702 and t729, without
rows, took 600 ms at the same Mount). A Return's Y pulse read revoked, and the Return still ended on its target, in
t742 and t745 on level ground, as in t692, t694 and t719 before (3 of round nine's 40 launches). Not tried in the
game: a real hand's chord (a lead under one tick), a pad outside XInput, a chord with a menu open, a hold past the
survey's 45 s, and of the second pass the native-pad exception and the hold's end after a raised call.

The final files of both passes ran in t749 to t764 (2026-11-26: 14 launches, and round nine's files twice in the
same session, t750 and t764). The mod loaded once in every launch, no line is an ERROR, every launch has the
game's Shutdown line, and all 42 Mounts rode. 17 of the 19 chords pressed on foot kept A from the game (13 first
Mounts, t752's second and third, t753's and t754's second), and the 15 with rows show no rise. The two with LB and
A in the same sample (the third Mounts of t753 and t754) were not kept, and the rider rose 0.947 and 0.948 m. The
first Mount took 1103 to 1136 ms on the play build (n=9) and 1102 to 1120 ms on the merged build (n=4), against
1519 and 1520 ms for round nine's files in the same session, where the rider jumped 0.947 m. Each long baseline
printed its reason, the largest speed in its rows (speed:1.919 at the rack in t757, speed:1.997 and speed:2.002 on
the slope in t758 and t762), and no short one printed any; only the speed form was seen. With the twins in the
same session (t749 and t763 against t750 and t764) the board came back 2195 to 2363 ms after the ride with the
final files and 2312 to 2362 ms with round nine's (n=6 each), and board Mounts took 2270 to 2318 ms against 2269
to 2337 ms. In three other launches, which had no twin (t752, t755, t760), the board came back in 2563 to 2695 ms
(n=8), later than every get-off of round nine's files on the play build (at most 2594 ms, n=29); the switch itself
was done in 1947 to 1996 ms, and no line shows why the step after it varies by launch. A Return's pulse read
revoked only at the rack (t757, as in t692). The fall launch t761 ended 'following body observation unavailable';
the game re-created the rider and the board came back 8.9 s after the ride, at the launch's start spot (t627,
t648 and t700 ended the same way with no return to the board in the log). One ride on the slope (t758's second)
cost 3.751 ms a tick against 3.334 ms for round nine's files there (t719); the other 24 on the play build cost
3.145 to 3.531 ms. Nothing in these launches reaches the hold's end after a raised call or the native-pad
exception. The plan as committed passes 63 suites, 1,520 cases and 404,702 assertions, and those counts are pinned
in the plan.

## Observed board switch waits, 2026-11-26

After the first combined game trials, Entry prints a step-off's growing `still_ms` only when the switch is done.
In t634 (03:45:36 and 03:46:06), printing it during settle logged 29 lifecycle changes in a second; with the
trial copy's other lines the SDK's 50-lines-per-second limit dropped lines. The constructed log case checks both
a short and a long settle and the final still-run value. With that fix in, the rack launches t644 (twice), t667
and t668 still got the SDK's notice of more than 50 lines in a second: the trial copy's own TRIAL_ lines with
the status line during a Return's watching.

The Mount chord's A makes an on-foot rider jump. In t636 and t637 the rider rose 0.95 m and landed 1.05 s after
Mount's first line, though both airborne flags were false and horizontal speed read 0 throughout. The 200 ms
armed dwell alone placed the bike 0.95 s in, while the rider was 0.3 to 0.4 m high and falling. Return then used
an actor floor clearance 0.31, 0.37 and 0.25 m too high; the first get-off fell back to its held second and took
3.3, 3.3 and 3.1 s (t634, t636, t638). In t637 the old 600 ms dwell followed the first Mount's 0.45 s of module
loading and the bike appeared at 1.35 s, after the landing; the old 600 ms was not tried on a later Mount
pressed on foot. Core initially counts the 200 ms and ten ready ticks while vertical speed reads within 0.1 m/s
of level; an unread tick makes that run need 600 ms. In t639 the first Mount armed in 664 ms and the bike
appeared after landing, with no off-target line. Skateboard Mounts armed in 215 and 231 ms. The exact level,
jump, restart, and unread boundaries have constructed Luau tests; those boundary cases were not run in the game.
The third-pass plan passed all 63 suites, 1,460 cases and 387,314 assertions. Its source and wrapper pins
matched.

In t627, a rider rising at 2.74 m/s and moving at 3.47 m/s still read grounded and quiet; a fall first read 350
ms into the Return baseline, before its old 600 ms Y. In t631 a Return Y went to a rider sliding on foot at
about 1.4 to 1.5 m/s, and the rider fell during the switch. Of t611 to t633, t627 is the only fall trial. With
the first three passes in, the fall script ran in t643, t648, t665 and t666 (t648's Return waited for a
ragdolled rider; t665's ride ended fallen). t631's second ride ended normally, and t633's ride ended when the
pad script ended. Quiet checks standing and pad rest, not speed.

The switch now asks after 300 ms of quiet only when every sample of that window reads at most 0.05 m/s of
horizontal speed and at most 0.1 m/s up or down (at least three samples). Either speed moving or missing keeps
the old 600 ms baseline. A step-off needs 500 ms and ten standing samples plus 250 ms and three samples within
those same speed bounds, or the old 2.5 s standing wait if either speed is moving or missing. A Return needs 500
ms and ten standing samples regardless of speed. The receipt poll is 50 ms. A changed game state count restarts
the standing run. The status names the baseline wait and retains the still-run length.

In t623 the board rolled at 6.0 to 6.4 m/s at Mount; state 504 first read at 4.46 m/s (3.78 m/s at the next
position sample), and the rider ran about 1.4 m. The last read above 0.1 m/s was 0.53 s after state 504; the
single-number 500 ms settle ended about 0.15 s later. t630 was similar: 4.5 to 4.7 m/s at Mount and 3.38 m/s at
state 504. Both step-offs passed state 103 for about 82 ms. A Return may roll on the board (t613, t624).

Entry waits 300 ms before the step-off; its later Mount and terrain retry on foot keep 600 ms for the same reason
as the Y button's arrival on foot: no switch settle follows the on-foot Mount. The Y arrival onto the board stays
300 ms; no game trial ran the Y arrival on foot with either number. Core arms after 200 ms and ten ready ticks
when the rider reads level. Single-number game copies ran settle 1200, 700, 500, 400; baseline 300, 150; armed
170; and read 50. No single-number copy ran a 200 ms armed dwell or a 300 ms second quiet. In t634, t636 and
t638 the combined copy ran with a 200 ms armed dwell and no vertical-speed gate; t637 ran it with the 600 ms
dwell; t639 to t676 ran everything of the first three passes, second quiet 300 and the still rules among them,
on both builds (level ground, a kerb, a slope, a bike rack, a fall, a held Return, a Mount pressed twice, moving
and walking after the press, Y taps during the get-off, bike mode). No settle in t611 to t690 logged
state_changed (t668's log lost lines to the 50-lines-a-second limit), and the still rule's 2.5 s fallback has no
game trial.

A Mount from a standing board on level ground took 2253 to 2336 ms with the first three passes (n=14 over both
builds) (t651's second Mount, the launch's first ride after its first Mount stopped, took 2420 ms), against 5336
to 5387 ms as played (n=9: 7 on the play build, 2 on the merged build from t628). A Mount from a rolling board
(0.7 to 4.7 m/s) took 2519 to 2920 ms (n=11), against 5320 to 5370 ms as played (n=4). A launch's first Mount,
pressed on foot, took 1518 to 1570 ms (n=35) and 1486 to 1504 ms as played (n=13): the level rule waits out the
0.95 m jump the chord's A causes, so this Mount is 14 to 84 ms slower. On level ground the get-off's switch was
done 1928 to 1980 ms after the ride ended in 32 of 33 get-offs (t669: 2029 ms), against 4228 to 4279 ms as
played (n=20). Before the level rule, 3 of 3 level launches with the 200 ms dwell (t634, t636, t638) ended their
first get-off off its target; since it, 0 of 28 first get-offs on level ground, kerb and slope did.

In the board-walk script (the stick pushed about 2 s after a Mount chord on the board) Mount 2 stopped with 'You
moved while the bike got ready' in 2 of 2 launches with the first three passes (t653, t660); as played it rode
in 1 of 1 (t685). The walk fell after the survey with the shorter waits and inside as played's 2.5 s settle; the
rule that stops it is the same code in both. In t662 the rider rose 3.8 m during the game's switch back to the
board, 0.57 s after the Y was asked; the logs do not show why, and the get-off ended on the board 11.5 s after
the ride. The logs of t638 and of t679 (as played) are the 2 of the 80 launches t611 to t690 without the game's
Shutdown line; the lines cited here from t638 come before the game was closed.

The fourth pass reads signed vertical speed in the switch's still test and lowers its horizontal bound from 0.1
to 0.05 m/s. In t635 a rider on the board read 0.100 to 0.108 m/s sideways for about 0.3 s; the first read,
0.105 m/s, meant the long wait, and the switch failed fall_observed at 333 ms, before its 600 ms wait ended. Of
262 logged baselines, the vertical test would turn two from short to long (t641's second Return, t662's Return);
the lower horizontal bound changes none. In t641 the rider read at most 0.003 m/s sideways and -1.14 to +2.20 m/s
vertically; t662's Return read 0.12 to 0.13 m/s up or down. In 81 of the 94 logged step-off settles the rider
read at most 0.1 m/s sideways on every sample; there the first sample read 0.25 to 0.36 m/s downward and the
last sample over 0.1 m/s up or down came 67 to 267 ms later (samples 50 to 67 ms apart). By those samples the
still run with the vertical test would have ended the settle up to about 0.1 s later than the horizontal test
did in the 40 step-offs of t639 to t676 (an estimate: two readings of the samples give at most 84 ms and at most
69 ms). In 2 of the 94 step-off settles a sample between 0.05 and 0.1 m/s sideways came after everything else
was still (t667, t685; one sample later each). From the first ready tick that is not level, ready time adds up
to 2 s within one Mount; then ticks that are not level count under the old 600 ms dwell. While the rider stays
ready the level rule can hold a Mount for about 2.6 s from that first tick (a ready run broken after the 2 s
needs the 600 ms again), and after the 2 s a Mount may arm with the rider moving up or down. In Core's armed
stage the chord's jump read over 0.1 m/s for about 0.4 s in the first Mount of 36 of the 38 launches t639 to
t676 (the whole armed stage took 631 to 699 ms; t655 and t662, bike-mode launches whose first Mount was asked
with Y, read no jump), and for about 0.3 s twice in t661's second Mount. The Y button keeps 600 ms for an
arrival on foot; its arrival onto the board remains 300 ms. The fourth and fifth passes had no game trial when
they were committed (529ef0e5); the next four paragraphs are their trials.

The committed files ran in 28 launches on 2026-11-26 (t691 to t720, both builds; t707 and t708 ran as played).
All 30 launches loaded the mod, have no [ERROR] line and have the game's Shutdown line. Of the 68 Mounts with the
committed files 66 rode. The other two are t693's: the ground check refused both ('Something is too close to the
bike') before any switch ran, with a taxi beside the rider in the pictures; the same copy rode in t719. A Mount
from a standing board on level ground took 2269 to 2336 ms in 18 of 19 (11 on the play build, 7 on the merged
build); t702's second Mount (merged build, a copy without the trial lines) took 2586 ms after a 600 ms baseline
whose reason its log does not show. As played in the same batch it took 5369 ms (t707's third Mount). At the kerb
it took 2286 to 2303 ms (n=4), from a rolling board 2886 and 2804 ms at the rack and 2570 to 2603 ms on the slope
(n=3), and in the board-move script 3053 and 3353 ms (t715, t716). The step-off stage on a standing board took
1819 to 1887 ms (median 1837, n=22, the kerb among them) against 1785 to 1868 ms (median 1820, n=21) before the
fourth pass: about 17 ms more at the median, where the paragraph above estimated up to 0.1 s. Nine of the 35
step-offs took the 600 ms baseline: t702's, and eight whose trial lines show the board moving at the first sample
(4.6 to 4.9 m/s at the rack, 1.4 to 1.9 m/s on the slope, 0.16 to 0.60 m/s in t710, t714 and t716); none was long
by the vertical bound alone. A launch's first Mount, pressed on foot, took 1534 to 1553 ms (n=25) against 1504
and 1503 ms as played in the same batch (t707, t708). In bike mode the first Mount took 1103 and 1120 ms and the
Mount from the board 2036 and 2386 ms (t713, t714; t714's baseline was the 600 ms one). On level ground the
get-off's switch was done 1930 to 2015 ms after the ride ended (n=57; 50 within the earlier 1928 to 1980 ms;
t701's third at 2014 and t714's first at 2015 are the top), against 4264 to 4281 ms as played (n=5). No first
get-off ended off its target on level ground, at the kerb or on the slope (0 of 21). At the rack both did (t692
1.81 m, t697 2.47 m), as in every rack launch from t612 on (10 of 10). The kerb placements took 928 and 611 ms
(t694, t699).

A later Mount pressed on foot (bike mode off, no Y tap) rode in 4 of 4 with the committed files (t705, t706) and
in 2 of 2 as played (t708). On the play build it took 1385 and 1386 ms against 1720 and 1703 ms; the difference
is in Core's armed stage (281 and 297 ms against 633 and 615 ms). In all six the chord's jump was under way when
the 600 ms on-foot quiet ended: the survey read the rider 0.27 to 0.33 m up and falling at 3.2 to 3.5 m/s, the
armed stage began before the landing, and it ended 184 to 200 ms after the first level sample with the committed
files and 518 to 534 ms after it as played. A Y tap during such a Mount (t661) was not tried with the committed
files.

A stick push that began during the step-off's settle was waited out and the Mount rode in 3 of 3 (t703 and t704,
817 and 831 ms later than the launch's own third Mount; t710, 1551 ms later). t710 ran the script of t653 and
t660; its board read 0.16 to 0.28 m/s through the baseline, which took the 600 ms wait and so moved the push into
the settle. Why the board moved is not logged. The push after the step-off and before Spawn, which stopped t653
and t660, was therefore not tried on a standing board with the committed files. As played, a push in that stretch
stopped t707's second Mount ('rider moved 1.85 m'); t709's push came after its Mount had ridden. From the survey's
rider read to Spawn's last rider check is 415 to 434 ms with the committed files (n=35) and 800 to 834 ms as
played (n=11).

Of the four fall launches t695, t711 and t712 ended on the board, 4083, 2083 and 6632 ms after the ride. In t711
the Return's baseline was the 600 ms one (the rider read up to 2.47 m/s up or down in it) and its Y was asked with
the rider rising at 2.01 m/s; the Return ended on its target. t700's ride ended 'following body observation
unavailable': the Return look found no ground within 1.50 m, the request was refused before any switch ran, and
the log has no mod line in the 87 s to the game's close; its 15 later pictures show only sky and 'Press A to get
up.' t627 and t648 have the same lines. After the first Return at the level spot the board rolled on in 7 of 12
launches and was 3.0 to 3.9 m from the target at the next step-off (n=5); with the first three passes it rolled
in 6 of 16, in the six as-played launches with the same trial lines in none, and older as-played launches found
the board 2.9 to 3.7 m away. The still rule's 2.5 s fallback and the level rule's 2 s give-way ran in no launch
(still_ms 250 to 267 in all 35 step-offs; Core armed in at most 682 ms), and no settle in t611 to t720 logged
state_changed. Riding ticks on the play build cost a mean of 3.42 ms with the committed files and as played (35
and 22 rides); the merged build has no as-played launch of these scripts to compare.

The first-pass plan passed 63 suites, 1,445 cases and 387,171 assertions. The second-pass plan passed 63 suites,
1,454 cases and 387,285 assertions. The lower first-pass assertion count reflects per-tick checks in
`y_button_tests` and per-row checks in `parked_level_tests` that ran on fewer ticks with the shorter waits; the
sets of distinct assertion messages before and after were the same in both suites. The fourth-pass baseline
passed 63 suites, 1,460 cases and 387,314 assertions. The fourth-pass plan passed all 63 suites, 1,473 cases and
387,589 assertions. The fifth-pass baseline passed 63 suites, 1,473 cases and 387,589 assertions. The fifth-pass
plan passed all 63 suites, 1,478 cases and 387,733 assertions. The check of the fifth pass then added three Core
cases for the level budget and tightened two Y-button bounds; the plan as committed passes 63 suites, 1,481 cases
and 387,739 assertions, and those counts are pinned in the plan.

## Return placement pending reads, 2026-11-23

An accepted position teleport reads pending while it waits in the SDK queue, during dispatch, and while the game's
teleport manager is busy. The merged runtime sends a plugin's request on that tick; the 50 ms Return polls can miss
the whole pending interval (game trials t567/t580/t581). A Return placement never read pending now starts its held
second after 600 ms with a false live read, rather than waiting 5.1 s. The Return look uses the same 600 ms rule
before its 250 ms settled read; t571/t590 did read its pending interval. A flag still read pending never starts
either settle, including throughout a request's 5 s queue lifetime. The 20 s Return deadline guards retain their
5.1 s reserve.

The untouched plan passed 63 suites, 1,439 cases and 402,005 assertions. The revised plan passed all 63 suites,
1,439 cases and 401,994 assertions. The changed Entry and two-cycle suites passed 24/1,352 and 141/7,099. With
only `plugin/bmx_playable_entry.lua` from e37b39e5, both changed suites fail at the new 600 ms expectations; an
isolated look-wait case fails at 5,360 ms versus the new 864 ms expectation. These are constructed Luau checks.

The same two numbers, as a hand patch whose entry module differs from this one only in comments and the constant's
name, were ridden in trial packs in t596 to t604 (2026-11-23). The first Return at the bike rack took 5.88 and 5.93 s
on the merged runtime (t596, t598; 10.38 to 10.50 s before, t567/t580/t581) and 5.53 and 5.55 s on the play runtime
(t597, t599; 5.80 and 5.93 s before, t493/t494). Only `handback_step`'s rule ran in those launches: the Return look's
600 ms path has not run in the game, and no play pack has been built from this checkpoint.

## Held rear-manual target, 2026-11-08 UTC

A measured contact dropout can suppress the rear manual amount while the accepted force forecast still has
actual rear-wheel support. That used to replace the held manual's pitch law with the ordinary spring for that
step. The mapper now carries its unchanged analog amount, and the kernel uses it only when the same target was
already adopted for an established manual and the current rear contact still qualifies independently.

The retained amount preserves partial, zero-offset and full negative-offset targets. It cannot start a manual,
claim support, change the existing airborne forces, bypass the slow-walk latch or adopt a discarded preview.
Release, changed analog input, braking, hops, tricks, peg support and continuity or source resets cancel or block
the carry. Both-wheel reacquisition and low speed retain their exact prior output and controller state.

The new steering regression fails against the original runtime at the actual held-target result. With the fix,
the steering suite passes 29 cases/5,897 assertions and input/grind passes 24/163. The complete matrix passes
**52 suites, 812 cases and 198,850 assertions**, adding 19 cases and 165 assertions without changing existing
checks. Current-game manual transitions over bumps and slopes, turning and landings still need a bounded
controller trial. This is an independently authored input-continuity correction; it does not qualify BMX Streets
handling parity or resolve general wobble.

## Persistent catch history counts, 2026-11-08 UTC

After the first five catches, each new valid catch switches its published history between four and five rows.
The logical history retains five catches, and the complete line's banked points, scaled base sum and aggregate
ring remain unchanged. Active refresh, banking, API refusal, retries and preemption retain that catch's selected
list; they cannot restore a tail or mint another catch. A new line starts normal growth with monotonic identities.

The new regression fails on the original runtime at catch six. The score suite passes 27 cases/951 assertions;
the real Ride/score integration passes 17/1,819, retaining seven banks/2,100 points and exactly one new modeled
SDK row per catch through counts 1,2,3,4,5,4,5. All **52 suites, 793 cases and 198,685 assertions** pass.
This adds three cases and 51 assertions without weakening the fresh-row or bank requirements.

The prior typed-element SDK experiment still lost labels at catches six/seven during a complete controller
trial and was reverted. A later native trial of the current mod workaround banked all seven Barspins for
2,100 authored points. Its SDK trace published counts 1,2,3,4,5,4,5 with exactly one fresh row per catch.
Five captures at catch five and twice each at catches six and seven kept three Barspin labels visible,
with LINE 100/120/140 and ring x1.5. Return, post-STOP neutral/disconnect and both actual controller-process
exits succeeded. The original installation was restored; the watcher warning remains in the trial journal.
These sampled labels do not prove every GPU animation or an unavailable-HUD recovery. Missing an entire
catch interval can coalesce its count change. No new SDK API, force or progression behavior is added.


## Held nose-manual target, 2026-11-08 UTC

The input mapper can briefly report no wheel support while the accepted force forecast still has actual front
support. It used to suppress the nose amount and lose the selected height despite the held stick. The mapper
now carries only an unchanged, previously selected analog amount. The kernel uses it only for an established
nose manual with fresh front support and a matching target from an accepted preview. It cannot create wheel
support, start a manual or adopt a discarded preview's target. Release, analog changes, brakes, hops, tricks,
peg support, source resets and lost continuity end or block this carry. Gains, caps and the solver are unchanged.

The result-level regression fails against the original runtime at the partial target, then passes with the fix.
The changed steering suite passes 18 cases/5,801 assertions and the input/grind suite 16/94. The complete
matrix passes **52 suites, 790 cases and 198,634 assertions**, adding 15 cases and 110 assertions without
relaxing the existing checks. These are constructed Luau results. Current-game riding, turning and landing
feel, including conservative cancellation under analog jitter, still need a bounded controller trial. This is
not evidence that the visible wobble is fixed or that handling matches BMX Streets.


## Quiet landings near rest, 2026-11-07 UTC

At a measured support-relative tangent speed of at most 0.1 m/s, travel alignment is explicitly inapplicable.
The landing still needs the existing current-frame, application, actor, wheel-support, geometry, upright and
closing-speed evidence. Both wheels must settle for at least four observations and 0.06 seconds within the
original 0.5-second deadline. The entire near-rest stable window must stay at or below 0.25 rad/s angular speed;
spinning resets that window without extending the deadline. These thresholds are mod policy, not measured
BMX Streets parity. Above 0.1 m/s, the existing moving-heading rule remains.

The score consumer requires the producer's complete v2 quality record, including measured tangent speed,
explicit heading availability/source and the stable window's angular-speed peak. Missing, contradictory or
legacy records refuse; the current measured spin cannot exceed the reported peak. Tests include speed/spin
boundaries, quiet-window resets, the original timeout, changed measurements and strict consumer refusal.
One integrated fixture runs the actual ride, input mapping, contact, force, trick, landing, score and HUD modules
through seven stationary Barspins. Each catch contributes exactly one new modeled SDK row, including catches
six and seven after an identical five-row list. It also verifies seven banks, LINE 140 and ring x1.5.

A fresh full run passed **52 suites, 735 cases and 196,324 assertions**, with all 105 sealed inputs unchanged.
This adds 41 cases and 1,537 assertions. The measured-landing suite passed 23 cases/196 assertions, the score
runtime 44/256 and the integrated ride-score suite 17/1,800. These are constructed Luau checks; a native trial
of this near-rest policy and seven rendered identical trick rows remains open. No SDK code or DLL changed.
The prescribed repin refreshed source/count hashes. Strict preparation verified 101 flat files and 102 quota
files with source admission unchanged and closed.

## Peg recovery and parked banks, 2026-11-07 UTC

Measured peg approaches now invalidate interrupted authored-air history before force admission. Released hands
and feet return immediately, accepted input and command high-water marks remain, and fresh neutral wheel
support primes later air tricks. A blocked force admission cannot leave a release frozen on the rail.

The parked model fits five nearby ground measurements, follows consistent banks up to 35 degrees and rests
with 15 mm clearance along their normal. Missing, non-finite, uneven or steeper ground retains the measured
visual and its half-second retry. The model remains non-solid; these tests do not establish live fall persistence.

All **52 suites, 694 cases and 194,787 assertions** are covered by passing runs. The full run passed 51 suites;
the new grind fixture incorrectly held measured velocity fixed while accepted support packets entered the
forecast. Its existing receipt-delayed integrator corrected that mismatch, and the isolated 12-case grind suite
then passed with 694 assertions. Only that unshared test file changed between runs; the other 117 package files,
including every runtime input, matched. The original failed result is retained with the full-plus-focused lineage.
The parked-ground suite now covers 21 cases, including both bank directions and the 35-degree boundary.

## Rider-crossing proof, 2026-11-07 UTC

Only a complete, clear rider-crossing query can now supply the current or one-step cached clear marker.
A hit, unread result or mismatched binding leaves catch and landing evidence unqualified while the wheel
force path can continue. Losing that evidence revokes unfinished trick candidates and clears stale hand/foot
releases. With valid frame history, the adapter retains accepted-sequence and consumed-input high-water
marks, then requires fresh neutral input on known ground before another air trick. If that private reset or
status check fails, authored tricks remain disabled until a new Ride. The independent force, receipt and
fall paths continue; optional trick proof cannot turn its own refusal into an early physical fall stop.

The focused regressions add 15 cases and 535 assertions in the existing registered suites. They cover
current/cached uncertainty, recovery, stale candidates, source/sequence replay, released hands, score loss
and unchanged force/receipt duties, including thrown queries and strict authored-history refusal. The matched
R3 fixture suppresses its hop forecast in both controls; its comparison proves matching packets and
ownership, not an applied native hop. All **52 suites, 679 cases and 193,405 assertions** pass, including
the unchanged 88-case fall suite. The prescribed repin refreshed source and count hashes; strict preparation
verified 101 flat files and 102 quota files. Source admission remains closed.

The steep-ground mounting refusal now advises moving to gentler ground. Turning on the same plane cannot
change the measured grade or pass the 35-degree limit. The existing survey suite adds one case and nine
assertions using a measured 36-degree plane at three headings; mounting limits and forces are unchanged.

## Immutable frame reuse, 2026-11-07 UTC

`Frame.copy` now retains its own deeply frozen projections when the trick and landing models classify the
same observation again. A private weak-key registry recognizes only outputs made by that module. Arbitrary
caller tables, including frozen tables and claimed validation flags, still receive the complete projection and
alias checks. Body/source chronology, current owner checks, queries and physics settings are unchanged.

All **52 suites, 663 cases and 192,861 assertions** pass. The measured-landing suite now has nine cases and
56 assertions, covering caller mutation, frozen tables with mutable children, forged provenance, changed
duplicate measurements, reused read credentials and focus changes. The prescribed repin tool refreshed the
source and count pins; strict preparation retained 101 flat files and 102 quota files with admission closed.

An isolated existing landing fixture measured a median 87.24 to 61.35 microseconds per observation. This is
standalone Luau wall time, not a live saving or a plugin-budget qualification. The next live comparison retains
the 6 ms limit and the complete production pose, collision and force paths.

## Consistent wheel quick-hop experiment, 2026-11-07 UTC

R3 quick hops now retain their own kind through pending input ownership and accepted force controls. On wheel
support they launch along world up, following the source's consistent-quick-hop branch. Fully charged flicks
and callers without a kind retain this adapter's existing tyre-normal direction. Peg-supported grind hops
retain their separate normal-directed policy. Strength, timing, admission, caps and score policy are unchanged.

All **52 suites, 659 cases and 192,847 assertions** pass. The physics suite now has 68 cases and 5,562 assertions;
the existing input/grind suite has nine cases and 42 assertions. The delayed two-hop suite has three cases and
4,351 assertions. They cover both bank/grade signs, two separate quick hops after measured support returns,
full-strength flick and legacy directions, and event ownership across receipts, source changes, refusals and
replays. Source fixtures and count pins were refreshed with the prescribed repin tool. A fresh controller
comparison is still required for bank separation, retouch, landing response and rider feel.

The matched source branch, authored settings and remaining parity limits are recorded in
[`streets-movement-reference-2026-11-07.md`](../../streets-movement-reference-2026-11-07.md).

## Rider timing follow-up, 2026-11-07 UTC

The rider's calibrated one-physics-step body delay now uses measured simulation time instead of the previous
distinct read. When the plugin misses a body read, it interpolates only between observed transforms to keep
that delay from growing across the skipped steps. Steering and crank articulation remain current. Rotation
uses the short quaternion arc, and a fresh body or discontinuous clock discards the previous bracket.

All **52 suites, 654 cases and 192,756 assertions** pass. The existing rider integration suite now has two
cases and 110 assertions, including skipped observations, duplicate reads, large opaque serials, small admitted
step-duration changes, quaternion sign/arc continuity, clock resets and fresh mounts. Source fixtures and
counts were refreshed with the prescribed repin tool.

The controller trial of the preceding balance commit exercised flat riding, turns, a measured 31.45-degree
bank and four hops. Sparse body measurements included settled intervals, but the user still
reported visual jiggle. Rendered alignment remains unqualified by the request-timing observations below.
The trial also retained a failed stair route and a final stock-board return cut short by controller shutdown. See
[`balance-controller-trial-2026-11-07.md`](../../balance-controller-trial-2026-11-07.md) for the evidence and limits.

The follow-up trial of `d8d1e3af` captured 3,932 pose observations, including one initial target per mount and
3,929 targets exactly one measured native step behind. Its normal cadence did not exercise skipped-read
interpolation. Rendered alignment and the user's visual jiggle remain unqualified. All three Returns completed
on stock skateboard 100 before controller disconnect, and the bike stayed parked between mounts. The complete
report above separates those observations from the unqualified authored-catch/HUD attempts and the bank hop's
landing on different, lower terrain.

The original controller timestamps used a different clock from SDK wall time. Command-defined motion/quiet
windows and controller-to-SDK delay figures are withdrawn. Within-SDK pose bookends, native hop observations
and lifecycle outcomes remain separate evidence; the report above records the correction and archived analyses.

## Balance response follow-up, 2026-11-07 UTC

The ordinary balance correction removes the bank normal's roll-rate feedforward only while the actual roll target
stays inside the camber limit. Manuals and nose manuals retain their coupled roll/yaw behavior. Pitch transport
and the camber-clamped branch keep their existing rates. Spring and
damping gains, steering, manuals, hop forces, collisions and admission gates retain their existing settings.

The bank transition regression now checks both directions against 5 degrees of tilt and 100 Nm of roll balance
torque, replacing the previous 30-degree tilt-only bound. Separate supported samples check that road pitch and
camber-clamped transport remain active. Seven delayed Stage/InFlight rides cover positive/negative roll
disturbances at rest, while riding and at touchdown, plus a roll-rate kick. They check settling and repeated
sign crossings, rather than only a peak angle. These are constructed checks; live riding, turning and landing
wobble still need an in-game trial.

Final full matrix: **52 suites, 653 cases, 192,719 assertions**, all passing. The physics suite accounts for
66 cases and 5,491 assertions. The prescribed repin tool refreshed source hashes, fixtures and counts.

The current-build Streets steering experiment is retained outside the repository and was removed from the
runtime change after it caused a nose-manual collision regression. See
[`streets-movement-reference-2026-11-07.md`](../../streets-movement-reference-2026-11-07.md) for the matched source,
fresh air-rotation findings and the deferred movement work.

> Current source checkpoint proposal: the closed Main now selects a bounded TWO-attempt manager. The one-shot implementation descriptions and receipts below are historical prior-source evidence. Default Entry/Runtime/Core constructors still preserve one-shot semantics. The donor package README remains byte-exact historical text; it is not replaced by the private trial README. Current behavior and the portable matrix are described at the end of this document.
This experiment started from the32-leaf,610,695-byte source package from reviewed entry-v2 seal72369C1DF470E7478EA1059766044A254612D5D6F291389C27B121B3348B3A83. Its donor README is preserved byte-for-byte and records the author's earlier pretrial state; current execution status is below. The bounded input cleanup reconciliation below changes the experimental runtime from that baseline; the manifest, public BMX package and admission literal remain unchanged. `plugin/main.lua` keeps `EXPERIMENTAL_ADMITTED=false`.

MainRoot's external offline unit passed21 entry groups plus3 main-binding groups,24 cases and316 assertions, with both retained child processes exiting0. That seven-file unit uses the real survey helpers and exact closed-main wrapper with constructed services; it does not load or qualify the native physics runtime. Its receipt is named `bmx-playable-entry-validation-20261028-root1/RESULT.json` (SHA2562A325435021FC087224C27E37FF35B7335DFDA38EE14FE2CC7978A6D5E5F1206). No tests were run during this tracked copy, and the preparation script below is newly authored/unparsed/unrun.

MainRoot's native Root1 brief19.214s neutral Follow observation ended with **Return FAILED with cleanup_unknown**; that failure remains retained. Root2 is also retained as an unqualified attempt: its controller window expired during UI setup, no Return was clicked, and no visual mount was captured. Neither attempt qualifies successful Return.

On2026-10-28, independent Root3 audit `RECORDED-TRIAL-AUDIT.md` (SHA2566BC2459AB0E127BE775B08C1E4C962283C52FE2A5598CD622112B247B8F4CCD0) corroborated **one visual BMX mount and one completed stock-skateboard100 return** in a stationary UI cycle on historical R3 with the private asset pack. Lifecycle was done with cleanup pending/unknown false, Source complete, and equipment target100 observed; the exact game exited0 and the baseline was restored. Visual stock confirmation was captured after the controller interval, not silently retimed into it. External driver zeros are separate from the mod's SDK stock pulse. This one-shot result does not establish repeated switching, same-VM remount, current-SDK gameplay, driving/hops/tricks/scoring, performance or Streets likeness. Input consumption/semantic causality and native allocation retirement remain unknown.

This remains a private-asset-dependent local experiment. The bike's native pack is built from `../bike` and the game's own files when the mod is packaged (see `../bike/README.md`); the suites need no pack, and no pack, FBX, material, EA/game data, binary, operator, profile state or capture is included here. The Root3 R3 DLL in the donor README is historical provenance, not a selected/current SDK binding. The Root3 result is limited to historical R3; a newer SDK remains unqualified. Source admission stays closed, a fresh namespace/VM and exclusive profile are required, and original on-foot-only/once-per-VM lifecycle limits remain. Do not reset storage or flags to bypass them. Test modules/fakes stay under Test and are not imported by the runtime entry.

## Exact existing seven-file unit

Under Root's separately established offline ownership, prepare a new external E-drive flat unit:

```powershell
& .\Test\prepare.ps1 -TestRoot 'E:\RESKATE DEV\bmx-playable-tests-<new-safe-id>'
```

Replace the bracketed example with a new safe lowercase ID. Preparation refuses an existing directory, changed source hashes, a changed main wrapper or reparse ancestors. It copies only the two test modules, the main fixture, entry, survey helper, force_math and bike_geometry. It does not flip admission/qualification gates, import a module, run tests, create a backend or deploy anything. Preserve partials on failure.

Then use the existing vendored-Luau runner separately for `bmx_playable_entry_tests` and `bmx_playable_main_tests`, as documented in `../../luau-runner/README.md`. Direct syntax is `<runner> <fresh-unit-directory> <module-name>`. No new runner, CMake registration or private factory is introduced. Root must hash-pin the selected runner and record the actual counts/terminal exits. The original unit used runner SHA2569DD1090A0ECFFBB7C25CE8BA11A0FBCE83660056D8F7616E6C43C93A38A361E3; this is evidence provenance, not permission to reuse an unverified binary. Pure-unit success remains separate from Host/permission/native behavior.
## Bounded input cleanup reconciliation

The experimental Core may reconcile the same released input handle after Source's original four-second UNKNOWN report, only before the original twenty-second Core cleanup deadline. Input authority stays revoked. Every stopped read and ACK checks a fresh clock before and after the callback; the strict capture-neutral/debt and lease-terminal ACK requirements are unchanged. Source users that do not opt in retain the previous behavior. There is no reacquisition, renewal, release resend, timeout reset or automatic stock switch.

Since then Core's reconciliation has no deadline, and the capture ACK has one more admitted receipt: the SDK's completion of a capture whose controller stream ended (complete, no debt, quarantined, reason `source_changed`). `PUBLIC_INPUT_CONTRACT.md` states it and what stays retained beside it.

Exact proposed modules passed 25 new constructed regression cases (209 assertions) and the unchanged 50-case Source suite (210 assertions): 75 cases, 419 assertions. These are portable Luau tests, not plugin Host timing, native cleanup or successful Return evidence. The original native failed Return and Root2 unqualified setup remain retained. The Root3 result above covers one observed cycle only; repeated or same-VM remount and native consumption/retirement remain unqualified.

For those two suites, copy all plugin/*.lua files plus Test/source_cleanup_reconcile_tests.lua and Test/lease_source_previous_tests.lua into a new empty flat test directory, then run the existing bmx_luau_tests runner with that directory and module names source_cleanup_reconcile_tests and lease_source_previous_tests respectively. Loading the suites uses constructed SDK services and sends no game input. The separate prepare.ps1 recipe still prepares the original seven-file entry/main unit.
## Bounded two-attempt successor and portable matrix

The source-only successor changes five Lua files: Entry, facade, Core, the small startup diagnostic in Admission, and the closed Main. It preserves the same32 runtime leaf names, manifest permissions and27 unchanged runtime leaves, including the donor README. Test-only helpers/wrappers remain under Test and are never installed in plugin. No assets, binary, profile, driver or game capture is added. Main keeps EXPERIMENTAL_ADMITTED=false.

One private manager admits at most TWO consumed attempts with fresh Core/Source/Spawn/Ride/pose/body/Follow objects; handles, epochs and old watchdogs are never reused or reset. Spawn asks the SDK to re-activate this VM's own parked body (`create(definition, {reuse=true})`), which comes back under a new handle. First Mount requires onfoot504. After a fully qualified first Return, second Mount requires freshly observed current stock100; already-manual504 or unreadable state burns/refuses the second intent. It archives stock100, uses the old clean equipment owner once to target504, waits for its newer target/ACK, then performs a NEW prepare/full survey. It separately archives post504, makes old callbacks inert, and accepts the successor marker before acquisition. Every unknown/failure/archive refusal is terminal; a third intent is refused. Archives keep existing48000-byte record and SDK whole-store bounds.

The SDK's eight retained body slots are process-wide and may already be exhausted; a mount that re-activates the parked body spends none, and Entry keeps its cap of eight only when a create reports no origin, a defensive check since a ReSkate without world.physics.reuse refuses the manifest. A clean retry refusal (body_reuse_pending, body_preallocation_unavailable) leaves the chain clean for the next Mount, is told to the rider each time, and spends none of Entry's cap since it made no body; the restart and level-change refusals end it, and both ask for a restart. Park/ACK is control cleanup, not allocation free or native pose-consumer retirement; native_retirement_known remains false. Old Root3 one-mount/stock100 success above does not qualify same-VM repeat gameplay, this new package, current SDK, performance, driving/tricks/scoring or9.5 likeness. This still needs the private prototype asset pack and is not a distributable visible-bike release.

MainRoot ran the exact source-v3 closure independently:20 fresh vendored-Luau processes passed128 cases/1145 assertions, including the actual JSON-helper quota alias; no failed suites. Receipt: bmx-two-cycle-validation-20261028-root1/RESULT.json. It used source seal BF22261AED5EDD097B277DCE584CD8D6AC03B2EF778F5A276B956A3FF84A99E6 and runner9DD1090A0ECFFBB7C25CE8BA11A0FBCE83660056D8F7616E6C43C93A38A361E3. This is constructed-service evidence, not plugin Host timing/permissions or native remount. The NEW repository preparation recipe below is authored-only and has not yet been executed; its byte outputs still need Root verification before commit.

From this package directory, prepare only files in a NEW direct E-drive destination:

```powershell
& .\Test\prepare.ps1 -Matrix two-cycle -TestRoot 'E:\RESKATE DEV\bmx-playable-tests-two-cycle-new-id'
```

Use a fresh safe lowercase ID; existing destinations, reparse ancestors, changed source/manifest/wrapper hashes, missing/extra runtime files and a changed admission literal are refused. The data manifest [two_cycle_tests.json](two_cycle_tests.json) uses only package-relative source paths. No external frozen E input is required after checkout. Source inputs are read-only; partial outputs are preserved. The script prepares flat/ with53 exact files and quota-flat/ with those same53 plus the exact JSON quota alias; it never runs a module, process or backend. The existing default -Matrix entry still prepares the seven-file legacy Entry/main context.

For the complete matrix, Root chooses and hash-verifies its existing standalone runner under a separate execution grant. Run each of the20 preparation.json invocations in its OWN fresh process, using `<runner> <directory> <module>` (see [runner documentation](../../luau-runner/README.md)). Preserve actual terminal exits/stdout/stderr; compare each source-manifest expected case/assertion count and total128/1145. The quota process must use quota-flat and module json_encoding_tests so the existing runner supplies its real SDK-compatible JSON helper. Do not run two_cycle_quota_tests under its ordinary name without that helper and do not move the alias into shipping plugin.

The14-group Entry suite uses real survey math with a constructed lifecycle. Nine real-Core suites use actual Core/Source/equipment and explicitly seeded constructed Follow/pose/board history. Four production-facade wrapper suites isolate ordering/reentry with injected dependencies. One Main-binding and one actual-JSON quota group complete the29 new groups. Original Entry21/Main3/Source25/Source50 tests retain their99 original groups; the Main wrapper now contains the exact new closed Main while its legacy event/admission assertions remain. These128 groups prove no native body allocation. The two wrappers reconstruct the exact Main/facade bytes by literal prefix/suffix only; no factory, fixture or test graph is added to runtime.

## First two-attempt native trial: cleanup failed

The 2026-10-29 Root1 trial visibly mounted one bike on historical R3, but **FAILED first cleanup**; it did not qualify a stock skateboard return or attempt a second Mount. The logged stop was 00:33:55.170Z; saved facts show the SDK interface open and gameplay input unavailable. Root's recorded Return click was 00:34:20.175Z, 25.005 seconds later; overlay close followed 364 ms later. The original twenty-second Core reconciliation window had already expired. These UI times are operator-recorded, not extracted from the screenshots. The failure is retained; no deadline was extended or native SDK defect established.

The persisted Source capture was releasing with interference, report debt true and zero neutral-release witnesses, so its ACK and the stock switch were correctly withheld. Completed Follow/park/ACK and clear force duty did not establish input handback. The external controller separately submitted 3,201 scheduled zero reports, released neutral and detached; both exact controller and game processes exited 0 and the two original baseline manifests were restored. External controller zeros do not prove the SDK capture's neutral-release witness or input consumption.

Independent audit `834C72C657B6AFF5C5B1F2739F71DA7D89EDFB6A172200EDA51B55657FD64454` verified the source/runtime pins and closed receipts. The 87-payload frozen failure manifest is `36622CBF8A8B0F70E24D9404E4D032632F6EE08ABC9DFA621843F627B94CD49F`. Correct the operator's observed Return-and-close timing within the unchanged cleanup window before another fresh trial. Repeated switching and native allocation retirement remain unqualified; the earlier one-cycle Root3 result above remains separate.

## Accepted barspin and rider hands, 2026-10-30

The playable planar bike now includes an accepted-step barspin adapter. While airborne, LB plus the right stick down selects its left barspin motion. Candidate input cannot advance the bars or hand releases until the matching native force command is accepted. A refused command keeps the previous pose; stopping, switching or recovering clears the pose and release targets. Core forwards those accepted targets to the existing mounted rider pose. Ordinary riding retains its previous articulation.

On commit1c519abe, Root observed the front assembly rotated broadside during an actual powered hop, then straight again, in trial R43. The same trial completed896 accepted/observed steps and returned to skateboard100 with ACK and complete bike/Source/Follow cleanup. The exact game exited0 and its isolated baseline was restored. These two captured frames establish limited visible motion, not a full revolution, physical catch, qualified trick score, collision contact or BMX Streets likeness. This trial used the earlier neutral-hand path; the hand forwarding change has pure evidence only until a new trial.

The hand integration trace passed1 case/55 assertions through actual Ride, the literal Core wrapper and existing mounted-pose math with constructed SDK boundaries. Together with the barspin and facade traces, the focused run passed3 cases/89 assertions. It checks unchanged ordinary wrist targets, accepted hand releases, refusal continuity and cleanup at a wrapped-zero bar angle. It proves no Host timing, native hand placement or scoring.

The current portable preparation contains64 flat files and65 quota files, with26 listed invocations and expected totals183 cases/8508 assertions. Those are matrix expectations; only the focused runs above were executed on this change. The alias ride_runtime_qualified_fixture.lua is byte-identical to the actual already-active Ride. The refreshed Core fixture is a literal require wrapper; neither fixture is installed in the mod. Earlier matrix sizes and qualification receipts in this document remain historical.
## Accepted tailwhip source and barspin hand trial, 2026-10-30

The same accepted-step transaction now carries a separate tailwhip channel. Existing controls are LT+RT with right-stick horizontal: right selects movement52, left selects56. The authored tail turn uses .55 seconds; barspin stays .45 seconds. Foot release follows the accepted tail angle into the existing mounted pose. No new controls, physics, SDK API, physical catch or score is added. Refused candidates retain both channels; switch/recovery/stop clears angles and optional releases.

The focused tail trace passed1 case/69 assertions using actual input mapping, Ride, a literal Core wrapper and existing mounted-pose math with constructed SDK boundaries. Existing barspin/hand/facade traces also passed, for4 cases/158 assertions on this composition. All65 prepared portable files match the executed context. The current full matrix expects27 invocations/184 cases/8577 assertions; it was not fully run. Tailwhip native presentation remains unrun at this source checkpoint.

The preceding hand-forwarding commit5c84525f did run in native trial R44: timed images showed authored bar/front-assembly rotation during the hop and both hands released away from the previous neutral grips. It completed894 accepted/observed steps and returned to stock skateboard100 with ACK and full bike/Source/Follow cleanup.3201 controller reports ended neutral and detached; the exact game exited0 and the baseline was restored. These are bounded visual and cleanup facts, not a full revolution/catch, numerical wrist fit, trick score or9.5 Streets qualification. R44 is prior-source evidence for the tailwhip change.
## Accepted one-hander source, 2026-10-30

LB with right stick left selects the existing One Hander Left entry36. The accepted-step adapter now releases only the authored left hand, using the existing .18s enter/.12s recover timing and existing Ride/Core pose forwarding. Refused or busy input does not queue a later pose. Barspin/tailwhip equations, normal riding, planar physics, source guards and force reservations remain unchanged. Stop, switch and recovery clear the release; no physical completion, catch, landing quality or score is invented.

The new constructed integration trace passed1 case/51 assertions through actual input mapping, Ride, literal Core and mounted-pose math. Tail/bar/hand/facade regressions also passed:5 focused cases/209 assertions total. All66 portable flat files match that executed overlay. The full matrix now expects28 processes/185 cases/8628 assertions across66 flat and67 quota files; that full matrix and native one-hander presentation are UNRUN.

The earlier d38d99cf composition ran native R45: timed airborne frames showed authored tail/frame rotation and foot release, followed by clean stock100 Return/ACK and bike/Source/Follow cleanup. That limited visible motion remains prior-source evidence, not one-hander fit, a complete360/catch, a trick score or9.5 Streets likeness. Runtime remains31 plugin Lua/33 total leaves; no SDK/native code or asset is added here.
The playable-grade regression checks the measured 1.59 degree mount case, local footprint versus outer clearance, plane-aligned placement, wheel clearances, refusal before allocation, cleanup and the existing flat path. Its current observed pure result is one case with 64 assertions. The complete matrix declares 29 processes, 186 cases and 8,692 assertions; that full matrix has not been run for this change. Native local-grade spawning still needs an in-game trial.
## Full hop and trick times, 2026-11-05

A full hop (R3, or a flick charged a quarter second) now adds 3.55 m/s of upward speed instead of 4.5. In bike_physics_tests it rises .61 m on the flat from a stop to 7 m/s, against .99 m before, and the wheels are off the ground for 45 steps (.75 s) instead of 58: they leave 2 steps after R3 and the first touches 47 steps after. The game's trial f9 measured the old .99 m on all 12 hops; the new height is not yet measured in the game. On the step a manual or nose-manual hop pops, the rider's pitch push is the balance spring's taken 1.5 times (hop_pitch_push), so a hop from the highest manual still lands near level: 7.3 degrees nose up at 4 m/s against 18.5 with the spring alone in the lower hop.

The air tricks were timed for the 1 m hop. The tail turn now takes .34 s instead of .55 and the bar turn .31 s instead of .45, so a tailwhip or barspin picked 19 or 20 steps after R3, as the chop-tricks pad picks it, ends its catch 2 or more steps before the first wheel touches. The one hander's .18 s enter and .12 s recover are unchanged. The tail and bar statements above that give .55 and .45 seconds are historical. bike_physics_tests checks both the height and that each trick finishes before the touch.

## Peg grinds, bank landings and moving obstacles, 2026-11-07

The complete portable matrix passed **52 suites, 651 cases and 192,682 assertions**. Its pins now cover
101 flat files and 102 quota files, and strict preparation passed. Source admission remains closed.

The four grind suites account for 51 cases and 5,353 assertions. They cover the visible peg transforms, fresh
edge evidence, coupled normal and sliding friction, accepted command history, hop receipts, combined force
limits and unchanged wheel scoring. Twenty-four independent delayed captures cover both sides, forward and
backward slides, rails and ledges, and descents of 1, 2 and 3 m/s. Missed pegs, excessive descent and departure
from the edge release support. The complete Ride query path uses at most four batches and 58 native casts.

The physics suite retains impact recovery while an ordinary bank landing settles, without changing manual
and nose-manual bump behavior. The collision suite checks relative surface motion and prevents another
obstacle from inheriting a previous impact or stationary hold.

These are constructed Luau results. They do not qualify native rail geometry, live query cost, controller
feel, moving-object collisions or in-game bank settling. Peg support grants no native grind or game points.

### Controller trial of the tested checkpoint

The private trial of commit `3de1a5d6` used the supported game build and the existing `06571DC1` runtime.
It mounted across a measured 31.4474-degree bank, settled, then took an R3 hop with measured native lift.
The hop landed on a lower, nearly flat ledge and then the plaza. It does not qualify landing back onto the
bank. Three later hops had sampled rises of 0.6085 to 0.6126 m. The bike stopped at the observed stairs.
The return from that position finished after a private test teleport, so unassisted return there remains
unqualified. A later mount succeeded in the same session.

A later powered approach reached a sampled 5.98 m/s before the bike tipped. The unsupported-body tilt
cutoff ended the ride at a reported 63.3 degrees. Parked entities stayed ready, visible and settled for at
least 115 seconds afterward, and a separate camera view showed the bike beside the bench. This establishes
persistence after the tilt stop, not a native collision bail or a witnessed fall animation. The trace has
no collider identity or native contact manifold.

No sustained peg support or grind was observed. Real rail catches, braking and hopping off a rail,
moving-object impacts, bank landings and walk-away/back recovery after a native fall remain unqualified.
The private observer recorded some callbacks above 6 ms, with a 24.87 ms maximum; this is neither a whole
frame measurement nor a qualified grind timing budget. No plugin stop or logging-limit warning was found.

The controller ended neutral and disconnected. Both game and launcher closed, and the exact cleaned mod
selection (only BMX enabled) and original runtime were restored. Original manifests and other builds were
preserved; the private trial was archived outside Mods. No SDK change or rebuild was needed. Evidence is
retained outside the repository in `score-line-validation/trial7-live-evidence-analysis.md` and the final
trial log (SHA256 `2BBA34551753F8EA634669359DD982E4D7E4FDCEB2A618A16B0DC52A7F3D25EF`).
