# Balance controller trial, 2026-11-07 UTC

The private controller trial used source commit `d66dea41`, the original steering,
and the ordinary balance correction. It did not use the deferred Streets steering
experiment. The game was the supported 20260929 build; no SDK change was made.

## Timing correction

The original HID wrapper recorded Python 3.12 `time.monotonic()` using
GetTickCount64, while SDK wall timestamps use MSVC's QPC-based steady clock.
Those clocks were not calibrated in these trials. Action-bounded movement
peaks, quiet-window ranges and request-after-air delays selected by comparing
them are withdrawn. No retrospective clock offset or input latency is inferred.
Within-SDK pose bookends, within-log hop observations, record counts and the
observed lifecycle outcomes remain separate evidence. Future recordings use
explicit QPC timestamps and a host/SDK echo check.

The virtual controller drove straight, turned on flat ground and a bank, and
performed four hops. The bank mount measured 31.45 degrees. The short flick
returned to the same measured bank plane; the rolling full hop landed on lower
flat ground. The complete trial logs and controller ledgers remain outside the
repository under `E:\RESKATE DEV\score-line-validation\trial8-run-20261107T041541Z-e49557ba`.

The periodic body log includes settled samples but cannot measure every rendered
frame or qualify the rider's visual stability. The user still reported jiggling
during this trial. Earlier per-action roll and speed figures depended on the
uncalibrated clock comparison and are not retained as action measurements here.
The final capture contains 13,324 parsed trial records and 9,932 body samples,
with no malformed JSON records. Adjacent body records are decimated, typically
about four physics steps apart; they do not establish per-frame visual motion
or native input-consumption timing.

The initial pedal input was followed too late by braking. The bike coasted into
stairs and reached the unsupported-body tilt cutoff at 71.4 degrees. That is a
failed route, retained as evidence, rather than a clean balance or native
collision-bail test. Later pedal/brake sequences were scheduled together in one
controller script, avoiding the earlier inter-tool gap.

The parked bike remained visible after the tilt stop and the later focus-loss
stop, and could be remounted. This verifies those plugin stop paths, not every
native fall or collision. An earlier explicit return reached stock skateboard
100. The final return cleared forces, acknowledged the submitted work and
completed Core cleanup, but Entry remained blocked with the rider on foot
(504). It does not count as a completed stock-skateboard return.
The operator stopped the virtual controller without first qualifying that stock
switch. The diagnostic reported `request_refused:source_unavailable`, but the
uncalibrated clocks do not establish the cause. A follow-up must keep the
controller connected and wait for the equipment transition to complete.

The final periodic report recorded 68,642 plugin callbacks with a 2.55 ms mean,
a 24.38 ms maximum and 895 above 6 ms. This does not qualify a universal 6 ms
budget or whole-game frame timing. No sustained peg grind was observed.

The controller's final neutral report was read back before disconnecting. The
game was then closed, and the trial helper restored the original runtime and
the cleaned mod selection by exact hashes. No trial package or game asset is
included in this repository.

The frozen final log is 11,527,046 bytes, SHA-256
`E04C4E1583A667AF3F0C56615149731788AD69DE095470E78C3451E077FD2F40`.

## Visual timing follow-up

The existing rider alignment uses the bike body one physics step before the
body drawn by the bike. Earlier side-on trials selected this delay to keep the
hands on the grips at speed. The implementation instead kept the previous
distinct body read. A missed read could therefore stretch that calibrated
delay across several physics steps, even while the body itself was stable.

The follow-up bounds the delay using the body's measured simulation time and
step duration. When reads skip steps, the rider transform is interpolated
between the measured transforms at one step before the newest observation.
Steering and crank articulation remain current. This addresses a reproducible
timing defect; a fresh live trial must still establish how much of the reported
jiggle it removes.

The timing follow-up passed all 52 Luau suites: 654 cases and 192,756 assertions.
The result and counts are retained outside the repository at
`E:\RESKATE DEV\score-line-validation\pose-cadence-final-20261107.json`.
The source-wrapping fixtures and count pins were refreshed with the prescribed
isolated Python repin tool. No SDK source or build changed.

## Rider timing trial 9

The next private trial used the exact tested `d8d1e3af` source with the same
runtime and native pack. Its read-only observer captured the chosen rider
transform as well as the source body. The final capture has 13,332 trial records,
7,244 body samples and 3,932 presentation observations, with no malformed JSON
records or lost events.

There was one initial current-body target per mount, followed by 3,929 sampled
targets from exactly the previous native step (16.6 to 16.7 ms at the logged
precision). No sampled missed-read interpolation occurred, so the live trial
does not exercise that regression path. All sampled pose requests reported
accepted and sent. Every observer row explicitly says `render_receipt=false`:
it records a request and draw-callback timing, not the rendered rider's bones.
The reported visual jiggle remains unqualified quantitatively.

Body-read/draw and pose-observer/draw bookends use the same SDK wall clock.
The whole-run body-read/draw median was 5.07 ms and its 95th percentile was
6.56 ms. That distribution includes retained last-pose rows emitted after
pose publication stopped, with a 100.72 ms maximum body-read/draw interval.
This maximum is not an ordinary riding-delay claim. Callback time averaged 3.38 ms, reached
22.36 ms and exceeded 6 ms on 3,617 callbacks; no universal timing budget is
claimed.

The trial included a direct mount at the spawn position, straight travel, a
flat turn, seven repeated plain R3 hops, a bank mount, bank turning and a full
bank hop. Per-action speed, tilt and support-window figures are withdrawn under
the clock correction above. The observed bank hop rose
0.437 m in the samples and spent 0.882 s without tyre support before landing on
lower near-flat terrain. It is not a same-bank landing result.

The seven plain R3 hops rose 0.6117 to 0.6125 m and returned to support. They do
not score under the current policy: only completed authored trick catches open
the mod's score line. Two later Barspin input attempts physically hopped and
landed, but no score observer was installed and no HUD line was observed. Catch
completion and seven-identical-catch HUD behavior remain unqualified in-game;
the passing portable HUD tests remain separate evidence.

All three explicit Returns completed with Entry on skateboard 100 and Core
cleanup clear before remounting or disconnecting the controller. Parked parts
remained published ready, visible and settled for 32.33, 182.77 and 28.25 seconds
in those intervals. The final ride acknowledged all 12,020 submitted commands
with none pending. Neutral input was read back before disconnect, followed by
normal game shutdown and exact restoration of the original runtime and cleaned
mod selection. The operator waited for the completed stock return before writing
the stop command. This qualifies that procedure without establishing the cause
of trial 8's incomplete return.

A side view after Return showed the parked bike and the restored skateboard.
It did not reproduce the reported mounted right-pedal artifact. No native
collision bail, sustained peg grind, rendered-frame alignment or full Streets
movement parity is qualified by this trial.

The final frozen log is 11,313,753 bytes, SHA-256
`5A5F5BDE3435F0E0CAE5E7AD8C388704BF483602F610119460D7F14E6F73CB63`.
The complete local audit is
`E:\RESKATE DEV\score-line-validation\trial9-evidence-20261107\trial9-complete-audit.md`.
Original analyses are archived with hashes; the correction and SDK-only
replacements are documented in
`E:\RESKATE DEV\score-line-validation\clock-correction-20261107\CLOCK-CORRECTION.md`.

## Bank quick-hop trial 10: stopped on the time budget

The private trial of `ee0e8dca` used the existing `06571DC1` runtime and the
unchanged 6 ms plugin limit. It mounted on a measured 31.4463-degree bank and
settled near upright. One accepted R3 quick hop requested the world-up impulse
`[0, 376.3, 0]`. The sampled body rose 0.6119 m and lost tyre-support eligibility
for 748.4 ms before touching down on the bank.

The landing still rocked: sampled roll reached 22.43 degrees, with ten brief
support-eligibility pulses across 614.4 ms while both rays continued to hit.
Those are plugin support facts, not a native collision manifold. The run does
not qualify a smooth bank landing or the reported visual jiggle.

The host then stopped the plugin at 6.10 ms per tick over five seconds. Timing
pressure preceded the hop; the observer and bike costs were not isolated, so
this result does not identify the expensive component. The score observer had
28 queued events at the stop. No authored catch or HUD call was logged, and
the incomplete queue cannot qualify their absence. The bike disappeared after
plugin unload, which is not a fall-persistence test or a completed Return.

The replacement controller ledger uses QPC and keeps the legacy monotonic
clock separate. All eight SDK nonce echoes fell inside the corresponding
host-QPC request/reply bookends. These are transport bounds, not input latency
or renderer-consumption measurements, and they do not repair the older trials'
cross-clock comparisons.

The controller confirmed neutral before disconnect. The game closed normally
and the exact original runtime and cleaned mod selection were restored. The
final log SHA-256 is
`04F0D20F82D208B792E8ED24A8FE81EE794CD975BEF156D6AE417F4B4E5861B9`.
The complete partial-result audit is retained at
`E:\RESKATE DEV\score-line-validation\trial10-evidence-20261107\trial10-partial-final.md`.
A lighter observer must demonstrate the unchanged time budget before the
missing catches, fall persistence and riding checks can continue.

## Budget isolation trials 11 through 13

These three trials retained the quick-hop payload and the 6 ms plugin limit.
Trial 11 replaced the heavy observer with bounded change events and a twice-a-second
snapshot. It mounted on a gentle 1.73-degree surface but stopped at 6.09 ms per tick
over five seconds, before pedalling or hopping. All seven observer events drained,
with reported post-batch pending peaking at two and none lost. This removes the large event backlog as
an explanation for that run, without isolating the remaining cost.

Trial 12 used a separately built, private development runtime integrating the
general render-pose replay change in draft upstream PR 448. It also stopped while
stationary, at 6.49 ms per tick over five seconds. Its native trace captured 283
successful pose publications over a 10.013-second start-to-seal window. All 283
captured world-position goals read back at the captured float precision. The old
cached-pose counterfactual differed by at most 0.06104 mm in this stationary sample.
There was no sampled parent motion, rendered-frame receipt or moving alignment
comparison, so this is native publication evidence, not evidence that the visible
jiggle is fixed. Raw native pose data stays outside the repository.

Trial 13 returned to the existing `06571DC1` runtime and added a bounded wall-time
profile. It completed 480 neutral frames before the host stopped the plugin at
6.51 ms per tick over five seconds. The profile's inclusive means were 5.467 ms
for Core, 3.904 ms for Ride, 0.943 ms for force preview and 0.521 ms for rider pose.
The nested spans overlap; these are wall times including collection, scheduling
and instrumentation, and cannot be added or interpreted as CPU costs. Detailed
calls were sampled every eighth frame, which aliases the every-other-frame rider
tripwire. Only the eight largest sampled call rows were reported.

All 480 solves selected the existing braked path: neutral input intentionally
engages the low-speed hill hold. That accounts for 92,160 wheel passes, 192 per
solve; it is not evidence of a held B button. The wheel and ahead probes ran every
frame, rider tripwires ran 240 times and airborne peg probing ran once. A general
grind-query frequency reduction is therefore not justified by this stationary
profile.

None of these trials reached an authored catch, HUD line, hop, fall or explicit
Return. Their budget-triggered owner releases do not qualify Return or fall
persistence. Each controller confirmed neutral and disconnected before normal
game closure; the original runtime and cleaned mod selection were restored.
The final frozen log SHA-256 values are:

- Trial 11: `083DCCC8CE338F7BE66A22922B79275DB9CEB8423FFAA23B0ADE25088DC41FD7`.
- Trial 12: `38EE5A2D967461B61BCCD84A5B847D724153BE420BFA2FBC37C2CDD294C01AF2`.
- Trial 13: `E72F4BD74150EF144575A3F6BACE14DC78FDA7306CBB3FE32A2218748D3B034C`.

The standalone Luau runner uses the same compiler optimization/debug levels as
the plugin host, but does not install the host's safe-point time-limit callback.
Offline microbenchmarks therefore guide candidate selection; they do not predict
an exact in-game saving. Source validation, full suites and a fresh unchanged-budget
live trial remain required before calling a performance change successful.

## Frame-reuse trial 14

The next light-observer trial used `7eb240e8` and the existing runtime. After an
on-foot move onto the street, it mounted on flat ground and followed for 21.104
seconds before the host stopped the plugin at 6.43 ms per tick over five seconds.
All 41 retained body snapshots stayed at the same position. This does not
qualify the default budget or establish a performance change: the terrain and
timing differ from the earlier stationary trials.

The controller ledger records the five-second A request 23.759 seconds after
the Y request on its own QPC clock. There was no fresh trial14 nonce bridge or
pedal telemetry, so exact SDK arrival and admission timing remain unproven.
The manual request produced no qualified moving-bike capture. No hop, authored
catch, HUD line, fall or Return was qualified. Neutral and disconnect completed,
the game closed and the original runtime and mod selection were restored.

The frozen log SHA-256 is
`3ACF551B9E91A7DB963BB5E672E4C6C83D79097B9DBD69FF488C4086EF7D2DB6`.
The independent audit is
`E:\RESKATE DEV\score-line-validation\trial14-evidence-20261107\trial14-frozen-audit.txt`.

## Timed riding trial 15: collision and persistence

This trial retained the same source and runtime. Its finite external controller
program waited for a fresh following observation, then requested pedalling and
brief balanced steering. A fresh nonce response fell inside the SDK/QPC
transport bookends. The first A publication completed 11.506 ms after the
following log was observed, with its controller acknowledgment at 11.535 ms.
Those are file/transport observations, not input-consumption receipts.

The body moved 61.86 m horizontally across 20 distinct sampled positions,
reaching a sampled speed of 7.672 m/s. After 10.719 seconds of following, Ride
reported `hit something at 6.9 m/s`. The program stopped further riding input
before its hop phase, kept the controller neutral for SDK cleanup, and recorded
the automatic stock-board return. No Return Y was sent. Core was clean by
03:34:41.574 local log time; the stock target was observed at 03:34:45.588.

The parked bike remained ready, visible and settled in 391 one-second state
observations spanning 393.766 seconds. A separate parked-camera view visibly
showed it lying on the road beside the parked car. This supports persistence
after this mod collision and automatic return. It does not qualify a native
ragdoll bail, every fall case, or native dynamic settling of the parked parts.
The stock character later travelled 101.052 m with no further external driving
request; the capture does not establish why. The parked-camera command did not
teleport the actor.

No host time-budget stop occurred in this run, but the incomplete route does not
qualify general performance or rider feel. The hop, Barspin, score HUD, rendered
rider alignment and mounted pedal artifact remain unqualified. The existing
rider-crossing marker was also found to claim clear after a failed query; this
run cannot qualify that marker as three clear rays. Its later source correction
is validated separately.

Neutral readback and disconnect completed after the automatic stock return.
The game then closed and the exact originals were restored. The frozen log
SHA-256 is
`F6ACBDC5ACDD04186A9BDC9ECB6F32E015873987DB15E01DFC2EE4D23E595E8C`.
The independent audit is
`E:\RESKATE DEV\score-line-validation\trial15-evidence-20261107\trial15-frozen-audit-final.txt`
(SHA-256 `5CA8A6D3F5FE33025E082143CBEA07696DA84097A9978352C1578E4B95E8E1BB`).

## Moving trial 16: trace expired before mounting

This run used the committed rider-crossing correction at `8426286a` and the
private `6bc6f3ec` integration of the pose replay change. The DLL hash was
`781954810CAA1BA32C07A5CF120B565A61C0C60BECFAA6A7F9178C50B7E9AC5D`.
The limit remained 6 ms and the controller remained D5. Actual-package checks
passed ten cases and 111 assertions, including compilation of all 43 Lua modules.

The route planned seven seconds of pedalling and eight seconds of coasting.
Coasting retained substantial speed: 21 distinct active body samples cover
63.035 m of horizontal endpoint displacement, with a sampled peak of 7.538 m/s.
Ride reported `hit something at 5.3 m/s` during `coast_3`, before the planned
R3 or Barspin. The controller suppressed further riding and explicit Return.
Core was clean at 04:29:30.071 local log time; automatic stock-target observation
completed at 04:29:34.086. No host time-budget stop occurred, but the incomplete
route does not qualify general performance or handling.

The recorder had already sealed with `no_eligible_start`, zero records and no
error distribution. It sealed 16.034 seconds before the mount after its
180-second no-eligible timeout. This was an operator setup delay, not evidence of accurate moving
poses. The 56-byte empty capture is preserved with SHA-256
`C593E210F2EB01372B738775B2F91266180CC1DE22691E03F40B1BFCDEE675B5`.

Fifty parked-ready, visible and settled state observations span 49.465 seconds.
Fresh stock positions later move 100.618 m horizontally with no further external
driving request; the capture does not establish why. Neutral and disconnect
completed after automatic return, then the game closed and the exact original
DLL and cleaned selection were restored. The frozen log SHA-256 is
`E763F5367BEF3B932DDB809C35DDF9A01EAEB8CD7DAFF24F0B80AF23C4F300A6`.
The independent report is
`E:\RESKATE DEV\score-line-validation\trial16-independent-audit-20261107\trial16-final-evidence.txt`.

## Early-hop trial 17: catch, local landing and explicit Return

The source and runtime were unchanged. The operator staged the launcher and
screen observer before starting the game, then mounted within the recorder's
arming period. The reviewed route requested one second of pedalling, one second
of coasting, one R3/Barspin sequence, three seconds of viewing and one explicit
Return. It completed all 13 published commands without an abort. File-read
acknowledgments and the fresh SDK/QPC bridge correlate the observations; they
do not prove input consumption.

One accepted quick-hop model records the impulse `[0,376.3,0]`. Contact
eligibility changes airborne then grounded over 0.786696 seconds. One authored
Barspin regrip completes at accepted sequence 161, followed by a local landed
combo banking 300 mod points. The authored event retains `prediction_only=true`,
`native_catch=false` and `native_landing=false`. This qualifies the mod's
catch/landing policy, not a native physical trick catch or scoring callback.
The light observer's five detailed body snapshots skip the whole hop, so they
cannot measure its body apex or rise.

The native trace retained 363 observations from 363 publications for selected
joint 7 and one combined component/buffer owner epoch. The recorder reports
zero drops. The native placement root moves 18.567405 m horizontally between
endpoints and has a 0.612671 m vertical range. These are placement-root
measurements, separate from rigid-body measurements. First-to-last observations
span 6.168499 seconds; the capture seals after 10.003292 seconds.

All 363 native post-write readbacks match their targets at the recorded float precision. The
old cached-interval counterfactual has a median error of 48.170 mm, a 95th
percentile of 75.213 mm and a maximum of 76.097 mm. All observations meet the
placement-root bookend filter of 0.5 mm translation, 0.0001 radians rotation and
1e-6 scale change. The reads remain sequential and `render_receipt=false`.
This is not an old-DLL A/B trial, a proof about every joint, visible jiggle,
the right-pedal artifact or remote rendering. The trace SHA-256 is
`BB34E8B9B8284DF6FEC991A0CAC4E044355C7ACBC506C87300E57C020DE3A939`.

The HUD accepts `Barspin`, base `LINE 20` and ring `1.5`: display scale 0.1
maps the raw base 200 and banked total 300 to `20 x 1.5 = 30`. The operator saw
the points, LINE and ring, but no name in the two post-trick screenshots. The
SDK explicitly reports that its native trick-row type is unavailable and falls
back to the numeric display. Accepted calls therefore do not qualify rendered
names. One catch also does not exercise seven identical catches or full rows.

Explicit Return starts 6.452 seconds after following. Core is clean at
04:41:54.119, stock target is observed at 04:41:58.136 and Entry reaches
`skateboard` at 04:41:58.734. The controller remains connected and neutral during
operator inspection, disconnecting 38.4076 seconds after the normal handoff;
all 364 sampled reports in that interval are neutral. Fresh stock positions differ by only
0.061 mm between endpoints over 37.383 seconds. This bounded case does not
explain or fix the post-collision motion in trials 15 and 16. The parked bike
is also visible beside the stock character in the terminal screenshot.

Neutral release and disconnect completed before game closure, followed by
exact restoration and exclusive trace/log archiving. No host budget stop
occurred during this short route; broader performance and slope riding remain
unqualified. The frozen log SHA-256 is
`4EA4952B6F936F837A3AD0E317B0F1C0D178AAE9710FE13C29CFCCCB809EA603`.
The independent report is
`E:\RESKATE DEV\score-line-validation\trial17-independent-audit-20261107\trial17-final-evidence.txt`.

## UI18: the cold-row inspection remains a loading-session result

This was a separate HUD diagnostic, with all 374 mod rows disabled, no new
plugin, no automatic command, no HID controller and no scored action. The clean
SDK build was `126780acdd84cc2213be34e3720d255fee1d1a0e`, DLL SHA-256
`0DA6D11F335AAC25E8221508D7DE93CF65304646EAA0E6A0ECEE35F64B5EED34`
(28,648,960 bytes). Its DEV runtime compiled with `/W4 /WX`; focused CTest
`score_line` passed 1/1, covering 19 test functions, nine added for the probe.
No production row initialization or plugin API behavior changed.

The screen stayed on animated loading. One `ui dump score-rows` command was
logged at 05:43:19.621, queued at .634 and wrote its report at .637. The exact
type lookup failed with `Native menu schema has not loaded yet (hash 3210643990,
size 2048).` The registry scan inspected 25,865 records and found one eligible
HUD root, but no proved current anchor. It therefore visited no asset graph
and explicitly reported incomplete coverage. This does not qualify a current
riding HUD's row assets, missing-name repair or seven identical catches.
The graph policy covers reflected own-field links; inherited fields are outside
its scope. The probe did not create, load, copy, publish or dispatch a model.

The runtime log was isolated. Complete game/profile isolation was not verified:
this older SDK still derives those paths from `LOCALAPPDATA` and does not honor
the intended `RESKATE_DATA_ROOT` override. The inherited value and a profile
database baseline were not retained, so existing AppData files cannot be claimed
unchanged. The working private integration also has a local-profile startup
adapter absent here. That is a source-backed comparison to investigate, not a
proven explanation of the stall or evidence against disabled mods.

The first close request while the console was open did not exit the game; the
restore guard correctly refused while both processes remained. Closing the
console, then the game, allowed guarded restoration and exclusive archiving.
The original raw DLL, mod selection and all 40 manifest files match their
backups. This file restoration does not prove unchanged profile storage.

The archived log SHA-256 is
`61A33D4FA473FF99FE249D40F7B041B88B0A161814307508D7358FCC6981DC67`;
the 1,180-byte report is
`D284F26F6C723D69BB10B8DFE8B0C7729CC37CD407CF09657F5B7DD71CEDEFD8`.
Both remain under
`E:\RESKATE DEV\score-line-validation\ui18-run-20261107T103814Z-e7d44bd5\evidence`.
The independent audit is
`E:\RESKATE DEV\score-line-validation\ui18-independent-audit-20261107.txt`,
SHA-256 `EA2D4C9BE92A39C3B28FA9D5643ED9DAEE0557772C5C14FF27B4E338F33A2657`.

## Trial 19: a cold HUD anchor, but no mounted ride

This preserved attempt used source `75dd7f1e` and the clean private integration
`85b7bc0a`, DLL SHA-256
`2B215446B4104FC2FDFC1FC7B4684D8FFD36D32A0B5C7C5F6AC31E98C5951A81`.
The unchanged source still has 52 suites, 679 cases and 193,405 assertions.
The actual private package passed four constructed suites, 28 cases and 165
assertions, including compilation of all 45 Lua modules without invoking their
production closures. Separate motion fixtures passed 24 cases/210 assertions;
the final bound controller helpers passed 69 cases. Those checks do not prove
native riding, permissions, performance or rendering.

The working integration reached the world. Its log reports the separate game
data redirect ready under `RESKATE_DATA_ROOT` and the native storage path verified
inside the isolated test profile. One manual `ui dump score-rows` inspected
30,189 registry records, two eligible HUD roots and one current anchor. All three
expected widgets were loaded; all six visited graph nodes were described, with
no read failure or budget hit. The row type remained unregistered and no matching
record was observed. Coverage is complete only for reflected own-field links;
the probe did not inspect superclass fields. It did not create, load, copy,
publish or dispatch a model. This qualifies neither row construction nor names
on screen. The report is 1,584 bytes, SHA-256
`2EF2D209650A225873FAEAAD942ABA39B93AF1FFB0CE7F07A1205F88AC35FA6E`.

A separate controller session requested B for 0.15 seconds to leave the Hub,
then neutral and STOP. Its 335 sampled reports include two B requests and 333
neutral requests, followed by confirmed neutral release and disconnect. The
operator saw the Hub close. That navigation session was closed before the
single riding-route attempt began.

The route published only its initial neutral packet. Creating its clock nonce
file failed because the private plugin command directory did not exist; no
clock bridge, Y, mount, A, R3 or Return followed. The prepared path had been
checked without checking the real directory's readiness. The preceding helper
fakes used a fake control publisher or an already-created temporary directory,
so they did not reach this missing-parent condition. No same-run retry or
manual directory repair is folded into this result.

STOP led to confirmed neutral release at QPC 218554.9696686 and disconnect at
218554.9697547. The route observed safe cleanup 40.1651 ms after its first STOP
publication bookend, within its three-second bound. Every sampled report in
this controller session was neutral. The game then closed, and the original
raw DLL, selection and all 40 manifest files matched their backups after restore.
There is no riding, right-pedal, wobble, slope, landing or persistence result
from this attempt.

The frozen log SHA-256 is
`C25FA272F21F330C2A247C258E49296156E40B007BE3F66C904D9A9B4B38B243`.
The independent report is
`E:\RESKATE DEV\score-line-validation\trial19-independent-audit-20261107\trial19-final-evidence.txt`,
SHA-256 `82F5A5EED008A9FDFD856683EDB6C65E1EE6CC8180ED7118A9A483B0F9293BE3`.

## Trial 20: a seeded control file, then a pre-mount reader fault

This preserved attempt used source `fc7ef230` and private integration `dd6e3650`,
DLL SHA-256
`B7D2297ACDEBB8181D10C95FD85D596AB3FFE45B16DE908543F7063E370DAD26`.
The sealed final controller-validation receipt records 69 safety cases and 24
real-filesystem cases, with unchanged helper hashes. Its SHA-256 is
`65BED22C11825ED961E60D6B533ABABB5FFD4DAF5700564E23DAAE7FA7F91C73`.
The installer created the fresh plugin command directory and its read-only
clock seed. The game echoed that exact seed once, demonstrating real seeded
file transport. It was not the later route nonce or a bounded route clock
bridge. The owned seed was archived after restoration.

The expanded cold HUD probe inspected 30,667 registry records, one anchor and
three loaded widget roots. Its scope now includes reflected own fields, proved
superclass views and exact record payloads, checked afresh for each borrowed,
non-atomic view. It reached 4,096 nodes, describing 3,939, with 337 superclass
edges. Node, depth and array-entry limits were hit; six unreadable observations
and six lineage rejections were reported. Coverage is explicitly incomplete.
The row type remained unregistered and no candidate was observed; this does
not establish absence beyond the bounded read. No model was created, loaded,
copied, published or dispatched, and no rendered-name result follows.

An earlier Hub navigation session requested B for 0.15 seconds, then neutral
and STOP. Its 191 sampled reports contain two B requests and 189 neutral
requests; neutral readback and backend closure were confirmed. The operator
reported that the Hub closed.

The riding route published only initial-neutral `20000`, without an
acknowledgment. The controller's only acknowledged command was earlier
setup-neutral `19999`. While the scheduler was publishing the first handoff,
the reader raised `PermissionError` on the run's `hid-commands.json` at QPC
221315.9682652. This falls within the publication bookends; those bookends do
not isolate the exact replacement syscall or establish the Windows access cause.
The wrapper's error/finally path confirmed all-zero neutral at 221315.9684438
and disconnected the backend at 221315.9685053, before publication completed.
All 424 sampled reports in this session were neutral.

The scheduler then aborted and published STOP during
221316.0195024–221316.0686312, after the device had already disconnected. It
recorded `cleanup_unconfirmed`: there was no later neutral/disconnect receipt
for that STOP. The earlier self-cleanup is real, but cannot be relabeled as a
successful post-STOP acknowledgment. The retained lock preserves the failed
attempt and does not imply that a controller process remains active.

No route clock bridge, Y, mount, pedal, hop or Return followed. The 359 STATUS
and 178 STATE records remain idle, with zero HUD calls and no source or motion
measurements. There is no riding, right-pedal, wobble, slope, landing or
persistence qualification. After game closure, the original DLL, cleaned mod
selection and all 40 manifest hashes matched their backups; the owned namespace
and trial package were archived outside the Mods folders. These checks do not
prove unchanged profile data.

The 1,797-byte cold report SHA-256 is
`2F6E8BE309FAF710D9899A1F883D8BA51C0A4B990A08BB4E09E0CD3EF15F7B2D`.
The archived log SHA-256 is
`95C0D90D7A0CE0839D139EBC20CB82B14DC7748FA28328FEF0E617039CC32EB0`.
The independent report is
`E:\RESKATE DEV\score-line-validation\trial20-independent-audit-20261107\trial20-final-evidence.txt`,
SHA-256 `750DC9CE44F3DC204BD73336F0FFCBBB343AB52A31E8419CB80AA5EFA84662EA`.

## Trial 21: flat mounting, then a debug-control safeguard stop

This preserved attempt used source `f5aca1be` and the same private `dd6e3650`
runtime and DLL as Trial 20. Physical gains and the default 6 ms guard were
unchanged. The D6 reader/native publisher replaced the earlier reader path.
Actual package checks passed 28 cases/165 assertions, and the namespace-only
Motion checks passed 24 cases/210 assertions. Final controller handoff
`A0071054366224A53EC26960B6AC2E034DCE5CDF9966E090CE5EB1AC5406EF6A`
binds 69 controller cases, 28 navigation cases, 24 actual filesystem cases and
three PowerShell parses. It preserves an earlier
junction-access failure and the separate successful 24-case filesystem rerun;
these checks are not native riding evidence.

The separate navigation session completed B, neutral, a one-second forward
walk, neutral and STOP. Its 423 regular reports contain two B, nine walk and
412 neutral requests, with no reader error. The operator saw the Hub close and
the world view move. Post-STOP neutral/disconnect were confirmed in 31.785 ms.
The main session then completed a fresh SDK/QPC nonce bridge, Y mount and a flat
wheel-support survey: seven queries, zero-degree slope and 0.0000114441 m
residual, explicitly without native collision-contact proof. Entry reached
riding/Core following. A was published 2.2652–13.0283 ms after that observation
and read 25.0418 ms after it; one A report reached controller readback. File-read
and controller receipts do not prove native game input consumption.

The earliest deferred native stop diagnostic records `origin=lease_guard`,
`revocation=debug_control`, publicly reported as `focus_changed`. Owning source
maps the no-noclip/no-free-camera guard to that revocation, and deliberately
maps several revocations to the public reason. This is not proof of OS focus
loss. A private camera/guard interaction is consistent with the source and
sequence, but remains an inference without a separate live flag/application
receipt. The diagnostic explicitly says capture-time relation and causal link
are unknown. The accepted side-camera request also says native view was not
observed; its later release responds to the already-latched Core stop.

The route aborted during its first pedal phase. Its 550 regular HID reports
contain 547 neutral, two Y and one A, with no reader error. STOP began at QPC
225061.5637635; neutral was confirmed at 225061.5911883 and disconnect at
225061.5912715. Safe cleanup was observed after 36.1185 ms, within the bound,
and no scheduler lock remained. No coast, scheduled Return or hop ran.
Core separately completed its drain, but later automatic stock switching did
not qualify a target. The first `request_refused:source_unavailable` is logged
at 08:20:15.361; neighboring SDK stamps bracket it about 1.598–2.099 seconds
after the virtual device had disconnected. This is a recovery confound, not
proof of a production physical-controller recovery bug or a successful Return.

Motion saw four admissions, selected/emitted one row and intentionally skipped
three at its rate limit; it finished on `core_stop_latched` with no pending,
invalid, capacity-skipped or dump-failure rows. The first selected row has zero
measured angular velocity, while measured-grounded is false and model-grounded
is true. Its model balance demand and admitted total torque are not native
application receipts, and it cannot be labeled a response to A. One row cannot
fit roll oscillation, damping or camera cadence, or qualify riding feel, the
right-pedal artifact, slopes, landings or a wobble fix. Later source/pose STATUS
values are retained after stop, not repeated fresh body measurements.

There are 61 sampled parked states with all eight separate visual entities
ready over 60.516 seconds. The 62nd logical visible/settled flag occurs during
shutdown with all entities absent; it is not another rendered-presence result.
This supports sampled availability of the separate non-solid parked visual
representation after source stop, not retention of the same dynamic body or
fall/bail persistence. The operator saw a bicycle beside the standing skater;
the two saved screen bookends contain metadata, without retained pixels.
No HUD scan ran, and HUD calls and the plugin's local bank remained zero.

After closure, the original DLL, cleaned mod selection and all 40 manifest
hashes matched their backups. The trial package and owned plugin namespace
were archived outside the Mods folders. These named-file checks do
not prove unchanged profile storage. The archived log SHA-256 is
`507536CF41E8C3E4A22C2A598796BF5DA401B04A6031A3DB79D1AE0E21093250`.
The independent report is
`E:\RESKATE DEV\score-line-validation\trial21-independent-audit-20261107\trial21-final-evidence.txt`,
SHA-256 `82123B0E6CB861FD4C370DF31EBF501639C663EA770AB7C1A0407D479D9F5AC4`.

## Trial 22: normal camera, short riding and an observed skateboard Return

This attempt used source `a6093fe9` and the same private `dd6e3650` runtime and
physical gains as Trial 21. Its private camera helper was inert: no camera
authority was requested, and all sampled states reported the normal camera.
This removes the earlier observer intervention without weakening a safeguard.
Actual-package checks passed 16 cases/134 assertions across four suites;
Motion passed 24 cases/210 assertions. The final controller receipt
`1E2640CD8978A230BC15EDAC54DDFA5841A79F39720A8CE747897A69E6E01384`
binds 69 controller, 28 navigation and 24 filesystem cases plus three
PowerShell parses. These remain separate from live evidence. The production
mod is unchanged, with the earlier 52 suites/679 cases/193,405 assertions.

After separate Hub navigation and controller cleanup, the route mounted once,
requested one second of A and one second of neutral coasting, then requested
Return. Seven publications received seven file-read acknowledgments; the
423 regular HID reports contain nine A, three Y and 411 neutral requests,
with no reader error. These receipts do not prove native input consumption.
No earlier debug-control stop was recorded. The stop diagnostic instead
records explicit cancellation after Return was requested.

The stock target was observed at 08:55:46.757, followed by Entry skateboard/Core
done at 08:55:47.422. The final witness had source complete, no pending or
unknown cleanup, and gear `done/target_observed`. It satisfied the route's
existing Return predicate before STOP. Neutral readback and disconnect were
then confirmed within 25.5837 ms of the first STOP publication bookend.
Unlike Trial 21, the successful target observation preceded device disconnect.

Motion selected and emitted 18 of 124 admissions over 1.9833 native seconds,
intentionally skipping 106 for its rate limit, with no invalid, pending,
capacity-skipped or dump-failure rows. Sampled world-up tilt reached 11.9833
degrees as model support changed; that is not isolated roll. The coarse fresh
body snapshots moved 3.4243 m between endpoints over 1.55 native seconds.
This short, decimated history does not fit damping, exclude faster wobble or
qualify turning, slopes, landings, grinds or the right-pedal artifact. Model
demand and admitted packet torque remain distinct from applied native torque.

The operator saw a mounted rider and bike, then a rider bent toward the bars
farther along the surface, and finally a skateboard rider beside the bike
lying on its side. The three bookends retain descriptive metadata, not pixels
or a continuous recording. Eighteen sampled parked states had all eight
separate visual entities ready over 17.1503 seconds; the final logical flag
at shutdown had no entities and is excluded. This supports the separate
parked visual after explicit Return, not persistence after a real fall or
retention of the original dynamic body. No hop, scoring action or HUD scan
ran; HUD calls and the mod's local bank remained zero.

Both controller wrappers exited successfully, the game closed, and the exact
original DLL, cleaned selection and all 40 manifest hashes were restored.
The trial package and owned control data were archived outside Mods; these
named-file checks do not establish unchanged profile storage. The frozen log
SHA-256 is `3793C731641039D599E2F56FF84959AC6E9FCBD97138AF57942D2C13E19176C1`.
The independent audit is
`E:\RESKATE DEV\score-line-validation\trial22-independent-audit-20261107\trial22-final-evidence.txt`,
SHA-256 `A9FBDC92154106073C79B6252122326A840E47CB67E9F3E1AAF756C7ECF3316B`.

## Trial 23: a gentle turn, one visible hop and an observed Return

This attempt used source `65509c36`, the unchanged tested mod tree and private
`dd6e3650`/B7 runtime. The camera helper remained inert and physical gains were
unchanged. Package checks passed four suites/16 cases/134 assertions; Motion
passed 24 cases/210 assertions. Final changed-route/navigation/controller
checks passed 142 cases and three PowerShell parses, bound by receipt
`4F9E8D4F3FC725C89CB90A0B9B2F67F7104388E23985F9F07306DF79390A99AB`.

The reviewed rightward navigation completed once, but the operator found the
rider facing a pillar and did not start the mount route there. Two separate
manual preparation sessions followed: a one-second backward step, then a
one-second native on-foot camera orbit. Each used a fresh guarded D6 channel
and ended with neutral readback, disconnect and exit 0. One intervening mouse
drag had no observed camera effect. These corrections are outside the 142-case
fixture claim, not a replacement NAV result. A fresh operator observation of
the eastward paved corridor preceded the single mounting-route attempt.

The route requested straight pedaling, a gentle left turn, centered pedaling,
coasting, one R3 quick hop, another coast and Return. Eleven publications had
eleven file-read acknowledgments. Its 682 regular HID reports include 659
neutral, 11 straight A, six A with left X=-0.35, two R3 and four Y, with no
reader error. These receipts do not establish native input consumption.

The plugin recorded one admitted quick-hop model at serial 238. Its contact
observer changed to airborne at 240 and grounded at 285; the transition
observations were 0.7443 seconds apart. The landing view subsequently reached
landed and grounded. The operator saw both wheels above the pavement with a
separate shadow, then the bicycle back at pavement. This supports one visible
hop and recontact, without proving applied native impulse, a clean native
landing or its exact trajectory. Coarse body-position snapshots omit the
entire flight interval, so they cannot establish hop height. There was no
scored catch: tricks, banked points, landed combos and HUD calls remained zero.

Motion selected/emitted 37 of 258 admissions over 4.2 native seconds, with 221
intentional rate skips and no invalid, pending, capacity-skipped or dump-failure
rows. Projecting the rounded measured rotations gives about 8.1 degrees of
heading change, roll from -2.32 to +1.73 degrees and pitch below 0.9 degrees.
The small lean/rebound diminishes over the observed interval; selected ground
rows show both-wheel model support and selected air rows none. This does not
reproduce a large physical wobble or qualify long-term stability, faster visual
jiggle, desired-roll tracking or native wheel contacts. Model demand, admitted
total torque and actual applied torque remain different quantities. The
evidence does not justify a gain change; selected foot/joint and presentation
timing are the next diagnostic target.

The stock target was observed at 09:31:03.094 and final Entry skateboard/Core
done at 03.424, before STOP. Confirmed neutral/disconnect cleanup was observed
24.1434 ms after STOP began. Thirty-three sampled parked states had all eight
separate visual entities ready over 32.3674 seconds. The shutdown flag with
entities absent is excluded. The final screen showed the skateboard rider
beside the bicycle. No real fall, remount, slope or grind was tested, and the
five descriptive screen bookends do not exclude a transient pedal artifact.

The game closed, all four controller wrappers exited, and the exact original
DLL, selection and 40 manifest hashes were restored. These named-file checks
do not prove unchanged profile storage. The frozen log SHA-256 is
`72D08B7EA673CFF5FDE0787B84964447D9101AACC29456C23749F58E75F80C2C`.
The canonical independent audit is
`E:\RESKATE DEV\score-line-validation\trial23-independent-audit-20261107\trial23-final-evidence.txt`,
SHA-256 `7715686ECAEBDB3E9691C339ADF16A1B463C7F43074CA9ACAAC5793E1F7BE1D1`.
The separate motion report is
`E:\RESKATE DEV\score-line-validation\trial23-motion-audit-20261107\REPORT.md`,
SHA-256 `662096C6464A9E3A0F5B2F6FEB34FBD8055676281ACF9CE6A38E234A715FA07F`.

## Trial24: positioning completed; the foot capture was not attempted

The unchanged plugin at `9520515a` was packaged with private SDK checkpoint
`9c62c66b`, DLL SHA-256
`94463EE9777AB91738FA74D2E69CE173170941F7A5102AF1AC6B1E381AC4469C`.
The new developer-only capture selects joints 10, 11 and 12 around CPU pose
submission and restoration. It does not observe skinning or final pixels.
Its `/W4 /WX` runtime build and six focused suites passed; the selected-trace
suite has seven constructed cases and 98 assertions. The compiled format is
an 80-byte header with 3152-byte records, bounded to 128 records, 10 Hz and
five seconds after the first eligible general replay write.

The package passed 16 cases and 134 assertions, with all 45 Lua modules
compiled. The motion observer passed 24 cases and 210 assertions. Final
controller checks passed the inherited 142 cases plus ten separate manual
positioning cases and four PowerShell parses. One direct inventory peer
verified the exact source, package, runtime and capture layout. These are
offline checks, not evidence of native pose application.

Game PID 37544 started with the exact private DLL. NAV closed the Hub and
walked right; a separate manual session stepped back for one second and
orbited the native camera for one second. Both utilities completed, both
controller wrappers exited zero, and each STOP was followed by observed
neutral readback and disconnect. Root then observed the rider on foot with a
clear corridor beside the pillar. Setup had taken 167.434 seconds from the
game's recorded creation, beyond Root's conservative 150-second operating
cutoff. No main controller, mount request or riding route was started.

The owned capture file was absent after closure and restoration. This is not
an idle-timeout receipt. SDK configuration is reached through eligible engine
ticks, and the 180-second idle clock belongs to that successful configuration,
not process creation. Shutdown was only 174.670 seconds after the first
observed eligible runtime state; the exact arming instant and environment
acceptance were not logged. No SDK timeout change was made. The attempt
establishes no riding, foot-pose, artifact, fall, slope or collision result.

The original DLL and selection were restored, and all 80 named manifest
records matched at the closed-game handoff. No test, build or controller job
remained. The preserved attempt is
`E:\RESKATE DEV\score-line-validation\trial24-run-20261107T154344Z-a8316e6a`.
Its archived log has SHA-256
`1D7849CEDEA4582669C719F21E22B785D5B42D5A6610B5D0394E5FAFFB3D03DD`;
the live-evidence receipt is
`E2966453F8CFCBEF0621B6D5996166EC4553F5C04A31C141660BF79AA16792E9`,
and Root's restoration receipt is
`46ADC6140FBB428381B392886A21A5CA6D0269E71178F75AD1E34E02C8B0E402`.

## Trial25: navigation refused its evidence filename before movement

The plugin at `f949ed0d` includes the rail-approach release reset and parked
bank alignment. It used the same qualified `9c62c66b` SDK and selected-joint
capture as Trial24. Its package passed four suites, 16 cases and 134
assertions, with all 45 Lua modules compiled. The faster motion observer
passed 38 cases and 940 assertions; its offline consumer passed 19 cases.
Final controller validation passed 225 cases and five PowerShell parses.
These results qualify those checks, not a successful live route.

The single inventory peer found no runtime blocker. The prior correction
candidate comparison is 115 exact files plus three later administrative
updates: the preparation manifest hash, matrix repins and test documentation.
Runtime files and all Luau test modules match the corrected candidate. The
52-suite coverage remains 51 passing suites from the full run plus the
corrected isolated grind suite, not one entirely green full invocation.

Game PID 41220 loaded the exact private runtime. After the Hub appeared,
the new batch supervisor started its NAV controller and utility. The utility
refused its output path because NAV evidence must use a separate `nav-`
prefix. The supervisor had supplied a batch-prefixed filename. Its mocked
success fixtures had not exercised this actual validation contract. The
utility exited one before publishing movement; all 174 recorded controller
reports were neutral. No manual session, mount or main route was attempted.

Root closed the exact game instead of starting another controller session.
The controller's foreground guard recorded an error, confirmed neutral
readback and disconnected. The original supervisor did not retain a proved
zero exit for this failure path; its `cleanup_unconfirmed` result remains
unchanged. The later closed-process guard and neutral/disconnect records
establish cleanup without turning the failed batch into a successful STOP.

The selected trace was absent. This attempt supplies no riding, foot-pose,
artifact, slope, fall or grind result. The filename integration needs a
regression against the actual NAV validator before another live attempt.
All used Trial25 inputs and failure records remain unchanged.

The original DLL and selection were restored, all 80 original named
manifest records matched, and the closed-process guard passed before the
shared game window was released. The preserved attempt is
`E:\RESKATE DEV\score-line-validation\trial25-run-20261107T170152Z-dc13b450`.
The archived log has SHA-256
`403D28E5FEABFC6065B614BCEC8FCE7B05D6EC4C9A4A24BAE4DFCA5CBD5188E4`;
Root's restoration receipt is
`D785F31995ED785CD70960742933463FFED9FEA1EC4CC65392FB29E587C5DD81`.

## Trial26: a complete fast body and selected-foot capture

The same production mod at `d97f7945` and private SDK `9c62c66b` completed
the normal-camera ride, gentle left turn, quick hop and Return. The fixed
controller wrapper now uses the real shared filename validation before
creating a device. Eight integration cases reproduce Trial25's bad names
and accept the corrected names through the next authority check. Final
bound validation passed 233 cases and five PowerShell parses. The package
passed four suites, 16 cases and 134 assertions, with 45 modules compiled.
Its 53 files match Trial25 after reversing only the private trial name;
unchanged observer/camera qualification and the one peer review were reused
with that explicit lineage. No SDK rebuild or production gain change occurred.

Game PID 43724 used the exact qualified DLL. NAV and manual positioning
completed, and the main route ran the same 4.15-second input schedule as
Trial23. Each utility and retained controller process exited zero. Main
STOP was followed by confirmed neutral and disconnect, with cleanup
observed 25.014 ms after publication began. The final screen showed the
skateboard rider beside the parked bicycle. Another screen observation
84.4 seconds later still showed the bicycle. These are two screen bookends,
not continuous video or a test of persistence after a fall.

The fast observer retained all 259 accepted rows over 4.3 native seconds.
The offline consumer verified contiguous export, native time, serials and
command sequences, with no pending or dropped rows. Roll ranged from
-2.394 to +1.734 degrees, pitch from +0.135 to +0.898 degrees, and heading
changed about 8.287 degrees. Landing produced one broad roll peak near
+1.528 degrees, then settled to +0.707 degrees before Return. Reversal
thresholds of 0.05, 0.10 and 0.25 degrees revealed no repeated rapid body
roll; a small earlier reversal was only 0.0044 degrees. This short gentle
route does not qualify harder turns, rough ground or the reported visual jiggle.

One hop impulse of 376.3 N s was admitted at native serial 239. The measured
vertical velocity changed little at serial 240, then rose by 3.38666 m/s at
241. With the authored 106 kg mass and gravity, the expected change is
3.3866618 m/s. That bounded observation agrees with the existing age-one
forecast interval and does not support removing it. The configured mass is
an assumption in this comparison, not a mass value retained in the fast
stream; a setter receipt still is not a native integration barrier.

The selected trace sealed by duration with 40 records for joints 10, 11 and
12, no invalid or dropped records, and 219 rate-skipped writes. All selected
CPU writes and restores matched expected native lanes; before/restored
lanes also matched exactly. Child 11 stayed about 112.4 mm from foot 10,
and child 12 remained coincident. No selected toe translation or scale
stretch appeared. A large stock hop-animation foot shift was suppressed
by the posed foot. This does not identify the affected mesh or prove what
the GPU drew, so no foot/toe or balance change was made from this capture.

The game closed normally. The original DLL and selection were restored,
all 80 original named manifest records matched, and the closed-process
guard passed before the shared game window was released. No slope mount,
actual fall, grind or named trick was attempted. The preserved run is
`E:\RESKATE DEV\score-line-validation\trial26-run-20261107T173910Z-ca7ab1a7`.
The archived log SHA-256 is
`53922F126CBFD80B42D18FE99C70A20228B54EE622CE7D43730377CDF34ADEA9`;
the raw selected trace is
`B4D96DE781D78E25E9C30EE7F717C2876283A0EED22660A408A5BFD316E43AD1`.
Root's restoration receipt is
`348CBD3809C1CC5D76AED09D72293E0C2D8A1677CEEF1D8A26065577A446641B`.

The body analysis is
`E:\RESKATE DEV\score-line-validation\trial26-body-motion-audit-20261107\REPORT.txt`,
SHA-256 `662493F6C1A9767DC71EFA72E6FDA6B560D2C4ADDCA00B20417FE95746D8C31A`.
The selected-foot analysis is
`E:\RESKATE DEV\score-line-validation\trial26-foot-artifact-analysis-20261107\REPORT.md`,
SHA-256 `571875D6A7E17D9F9AEF6232625430002DEAB751AAE493F3E547531702488928`.

## Trial27: a quiet Barspin and one local bank

This run used the quiet-landing source `cb48c062`, the unchanged SDK `9c62c66b`
and DLL `94463EE9`. The production check passed all 52 suites, 735 cases and
196,324 assertions in one full run. The actual private package compiled all
45 Lua modules. It replaced only README, measured_landing and score_runtime
from the qualified Trial26 package; the other 50 private files stayed exact.

The reusable controller interface retained 262 passing fixture cases across
full-plus-focused runs, with the original batch default-path failure preserved.
Its first real main-stage attempt then exposed a PowerShell naming collision:
the typed string parameter `$Prepared` also constrained the lowercase data
variable `$prepared`. That attempt installed and restored only; no game or HID
started. V2 gives the data object a separate name. Three actual-prefix cases
reproduce the old refusal, pass the correction and retain a foreign-namespace
refusal. Complete NAV, manual and main staging then passed before this launch.

The operator observed the current scene, completed the two bounded positioning
sessions and checked the clear mounting area. The main route used no pedalling
or steering: neutral 0.60 seconds, R3 0.10, neutral 0.05, LB plus right-stick-back
0.20, then neutral 1.10 and ordinary Return. Four point-in-time images show the
mounted bike, hop and a turned front assembly with released hands. They are
publication bookends, not continuous video or proof of a complete rendered turn.

One authored regrip completed at serial 161 / sequence 74, while the measured
body was descending with model support zero. The event keeps
`prediction_only=true`, `native_catch=false` and `native_landing=false`.
The mod then banked one landed combo for 300 local points. The HUD request was
accepted with Barspin, points 20, LINE 20 and ring 1.5. The SDK explicitly reported
that native trick-list rows were not loaded, so it used its numeric fallback.
No screenshot spans the banked HUD. This run does not qualify visible names,
seven repeated rows, a physical catch, native score or progression changes.

All 126 Motion rows exported with zero pending, invalid, dump or native-gap
counts. Serial and sequence increments are one, with a native step of
0.0166666657 seconds over 2.083333209 seconds. The sampled hop rise is 0.61287 m.
Horizontal speed stays below 0.079132 m/s, final horizontal drift is 18.151 mm
and body yaw varies by 0.003293 degrees. Around the bank event, the tangent-speed
proxy from the mount plane is 0.065406 / 0.060780 m/s and angular speed is
0.072987 / 0.067842 rad/s. Current per-row support normals and the producer's
heading-quality branch were not logged, so this is near-rest context rather
than a direct branch receipt. The landing has one broad roll rebound to
0.783095 degrees, declining to 0.686010 before Return, without repeated rapid
cycles. It does not establish a rider/render jiggle fix or justify new gains.

The selected-foot recorder sealed successfully with zero records for idle
reason 3, 5.053 seconds before riding began. Setup missed the operational timing
aim; no retry or remount followed. Its 80-byte header is valid, but supplies no
new foot, toe or pedal-artifact evidence.

The route observed stock Return and complete bike/Source cleanup, then sent
STOP immediately. Neutral readback and disconnection were confirmed within
29.842 ms; all three controller utilities and wrappers exited zero. The parked
bike was visible beside the returned skater. The game closed, the exact original
DLL and selection were restored, all 80 manifest records matched and the global
closed-process guard passed before the PC was released. No slope mount, native
ragdoll fall, grind or seven-catch trial was attempted.

The preserved run is
`E:\RESKATE DEV\score-line-validation\reusable-runner-candidate-v2\trial26-run-20261107T192807Z-c5883261`.
Its archived log SHA-256 is
`30ABBE74F60296D2C0BBEA4DA5A631274914C54E372C72F3D07D7E9C0666B661`;
`root-live-trial-summary.json` is
`F41A7BDC57A78771D79CFBC82593340094A15E598F5814114C47EACAFB0594F5`.
The body audit is
`E:\RESKATE DEV\score-line-validation\quiet-barspin-motion-audit-20261107-c5883261\REPORT.txt`,
SHA-256 `1F7173474C46ED2BDBBE6FD93816F61518177E1491BF354BC8357E2BCAC209F9`.
The empty-foot outcome is
`E:\RESKATE DEV\score-line-validation\empty-selected-trace-outcome-20261107T192807Z\OUTCOME.json`,
SHA-256 `C7B6DB07D8ACCD9A505AFF1DA84760E212DE20AB4A08799DF469EF740EFD09ED`.

## Trial28: the quiet bank repeats and the selected feet are captured

This run used the same `cb48c062` production payload and SDK `9c62c66b` / DLL
`94463EE9` as Trial27. No physics, pose, SDK or production plugin source changed.
The existing full result remains 52 suites, 735 cases and 196,324 assertions;
this was a live repeat, not another full test invocation. All three fixed
controller plans and the read-only observer source were sealed before launch.

Keyboard and mouse attempts at the ordinary settings menu changed the input
hints but did not open that menu. No camera setting change was verified. The
operator then used the staged controller navigation and positioning plans,
checked the clear area and ran the same quiet Barspin route. There was no
automatic retry, second mount or physics-gain adjustment.

One authored Barspin regrip completed at serial 162 / sequence 75 while the
measured body descended. The local score banked 300 for one landed combo,
starting from zero. Its accepted HUD request held points 20, LINE 20 and ring
1.5. A point-in-time image during Return shows LINE 20. The SDK again reported
that native trick-list rows were not loaded; this run does not qualify native
name pixels, the multiplier ring's pixels or seven repeated native rows.
The event still says `prediction_only=true`, `native_catch=false` and
`native_landing=false`; it is not a physical catch or native progression receipt.

The controller wrapper's minimum ten-second yield delayed the observer until
after the active mounting and hop phases. Its first note is labelled
`neutral_settle_delayed_700ms`, but that is an intended observation label, not
the phase actually shown. Its recorded publication QPC 250398.4356727 belongs
to `return_wait_neutral`; the image shows Return with the parked bike. The note
and its source remain unchanged as evidence of this timing mismatch. It is not
a frame paired with the active selected-foot observations. No close rendered
pedal-artifact or full-turn observation was obtained.

All 128 Motion rows exported, with zero pending, invalid, duplicate, dump-failure
or native-gap counts. The native step is 0.0166666657 seconds over 2.116666541
seconds. The quick-hop CPU impulse was admitted at row 39, the sampled apex is
at row 61, model support returns at row 85 and measured grounded at row 86, as
in Trial27. Sampled hop rise is
0.61283 m, compared with 0.61287 m before. Landing roll has one broad rebound
from -0.15845 to +0.75699 degrees over 0.45 seconds, then declines to +0.63816
before Return. There is no repeated rapid body-roll cycle in this interval.
The start headings differ by 6.1097 degrees, and this run has two extra rows;
the small differences are not a controlled improvement result. Roll is
`atan2((qX).y, (qY).y)`; +X is transverse/rider-left, +Y up and +Z forward.

Under the source's intentional one-step rule, adjacent measured body frames
differ by up to 5.646 cm vertically on ascent and 4.702 cm on descent. The
largest body orientation step is 0.09081 degrees. These source-derived frame
differences are not measured rendered foot-to-pedal gaps or recorded same-call
target comparisons. They motivate a separate presentation diagnostic rather
than changing balance forces or physical contact normals.

The selected-foot recorder now sealed 21 records, 66,272 bytes, for duration
reason 1. It observed joints 10, 11 and 12 during the active ride. All records
have paired qualified writes and restores with byte-identical expected native
lanes and no selected stretch. The foot's native-derived CPU world position
rises about 0.601 m through the hop. That world position is the SDK's composition
of native CPU copies, not an independent GPU observation. This evidence does
not identify the skin influences or final draw. A same-call ankle target and
pedal matrix were not recorded, so the trace cannot alone establish their phase
gap.

The route observed ordinary stock Return and complete Source cleanup. Main
STOP, neutral readback and disconnection were confirmed in 34.632 ms, and all
three utilities and wrappers exited zero. After the complete Motion export,
the game closed. The original DLL, exact selection and all 80 manifest records
were restored, the shared-process guard passed, and the PC was returned to the
other chat. No slope mount, native ragdoll fall or grind was attempted.

The preserved run is
`E:\RESKATE DEV\score-line-validation\reusable-runner-candidate-v2\trial26-run-20261107T201846Z-f0663dff`.
Its archived log SHA-256 is
`96419231DB03371A41C15230B7AAF7DA49AD061160F425900C1079F24488384C`;
`root-live-trial-summary.json` is
`87601A2CFAD5B6875A056AB99E05989C7A13F9780C1C99D5C6AEAB3B9DB63404`.
The selected trace SHA-256 is
`EF7FE3BAB35161756E1F475BF33765823F677FE2CC56009688060EA77E80FD52`.
The body comparison is
`E:\RESKATE DEV\score-line-validation\trial28-body-motion-audit-20261107-f0663dff\REPORT.txt`,
SHA-256 `EBC7F0C4404F7F8232062197311F3D76F021E2A9384C3B3D99ABB45471B263A3`.
The selected-foot analysis is
`E:\RESKATE DEV\score-line-validation\trial28-foot-artifact-analysis-20261107\REPORT.md`,
SHA-256 `6FEBA9B5E6AB66B4075DA8B02404FD56612C17D9361098CD55092C2D38E2FE4D`.

## Trial29: a matched pedal request and visible LINE and ring

This run kept production source `cb48c062`, SDK `9c62c66b` and DLL `94463EE9`.
The private package added observations in metrics and Motion plus one protected
callback after all eight follow-visual Lua setters returned true. No force,
articulation, pose-target or controller behavior changed. The other 50 private
package files stayed byte-exact. The existing production result remains 52
suites, 735 cases and 196,324 assertions.

The private observations passed 12 constructed cases / 337 assertions, actual
compilation of all 45 private Lua modules, and two JSON-size cases / 866
assertions: 15 cases and 1,248 assertions total. The JSON check uses the runner's
test-only conversion and shared JSON library, not the plugin Host. Another 14
binding and eight path cases passed at the new runner root; its actual false
catalog refused before approval. Controller helpers, SDK, permissions and the
fixed `one_barspin` route stayed unchanged. Those checks do not establish live
callback cost, a native consumer or rendering correctness.

All controller plans and a concurrent read-only image observer were sealed
before launch. Six images span preparation, neutral riding, hop publications,
the delayed settle observation and completed Return. One publication bracket
crosses from R3 to air-neutral; these are point-in-time images, not exact input
consumption times or continuous video. The settle image directly shows big
points 20, LINE 20 and the x1.5 ring while riding. Native trick names remain
unavailable because the SDK's row schema is still cold. The back view does not
clearly identify the reported pedal-to-floor artifact.

One authored Barspin regrip completed at serial 161 / sequence 75. The mod
banked 300 local points for one combo from zero, and requested LINE 20 / x1.5,
the display's existing tenth scale. The event remains prediction-only, with
native catch and native landing false. No real score or progression receipt
is claimed.

Motion exported all 130 rows over 2.149999872 native seconds, without pending,
invalid, duplicate, dump-failure or native-gap rows. The first 128 quaternion,
angular-velocity, position and velocity rows match Trial28 at recorded
precision when aligned relative to capture, rather than by absolute serial or
native clock. The new capture starts one epoch earlier and has two extra rows.
Sampled rise remains 0.61283 m, with the same broad landing rebound and no
repeated rapid body-roll cycle in the retained observations.

Presentation exported all 130 contiguous 63-field rows with a final summary.
All pedal joins use the identical supplied sample object and unchanged copied
serial, native time and step; the copied body position corroborates the join.
The matrix records eight accepted Lua requests, not native application. One
row uses the current body and the remaining 129 use the previous body, matching
the source's intentional one-step rule. The first 15 rows are below full pose
weight and are excluded from the clearance comparison.

Across the 115 full-weight joined rows, the requested ankle-to-pedal-plane
clearance proxy spans -56.9027 to +46.6412 mm. The comparison transforms the
authored right pedal-face point by matrix 8, uses its up axis and subtracts
the existing 90 mm ankle proxy. It is not a measured shoe sole or skin gap.
Adding the recorded current-minus-target body translation projected onto the
same pedal-up axis leaves less than 0.869 mm residual, RMS 0.331 mm. Thus the
one-step body rule explains nearly
all of this CPU-requested offset. This is evidence for a controlled current-
frame comparison, not a proven rendered-jiggle fix or a reason to change
balance forces.

The selected recorder sealed another 21 records. Writes and restores match
byte-for-byte for joints 10/11/12, with unit scales and no sampled selected
stretch. All 18 full-weight samples have a unique recorded prior request quaternion
match within 0.0001 degrees. Their conditional CPU-foot-to-requested-ankle
distance is 0.521 to 0.797 mm. Exact request identity remains unqualified:
the plugin's pose timestamp precedes the actual call, and the SDK animation
timestamp follows its snapshot load. These values strongly support the nominal
association without proving the missing publication/load timing join or GPU
consumption.

The presentation byte guard rejected 129 oversized pairs and saved each as a
single row instead. All 130 rows appear in the frozen log, with no pending
rows or log raises; the largest presentation log argument is 1,565 bytes,
below 1,880. No plugin budget refusal was logged. Saving both streams finished
after ordinary Return and controller disconnection; it did not extend HID.
Main STOP, neutral readback and disconnection were confirmed in 22.388 ms.
All three utilities and wrappers exited zero. The game closed, the original
DLL, selection and all 80 manifest records matched, and the shared-process
guard passed before the PC was released. No slope mount, native ragdoll fall,
grind or seven-catch native-row trial was attempted.

The preserved run is
`E:\RESKATE DEV\score-line-validation\reusable-runner-candidate-v3\trial26-run-20261107T205318Z-113b396f`.
Its archived log SHA-256 is
`FBEB74893B08FB3BAF834FED557C59AAB651C07C5E18CE6C44B584F2D0008A72`;
`root-live-trial-summary.json` is
`FD2D721972A598DCBD024456B64D7C25A71649EB1DFDF20AA2122416A2E2901E`.
The requested-plane audit is
`E:\RESKATE DEV\score-line-validation\trial29-requested-pedal-plane-audit-20261107-113b396f\REPORT.txt`,
SHA-256 `5B761715E1E67D2455D43C14356AA5FA426330BB1BE37D9C6C7736A77430C2DE`.
The selected-foot audit is
`E:\RESKATE DEV\score-line-validation\trial29-foot-artifact-analysis-20261107\REPORT.md`,
SHA-256 `EA8D6981D5661A420B87C21B996BB7AD201E0B6446B022236BDEDDDEB7F353D0`.

## Trial30: the foreground guard refuses before controller startup

The first current-frame comparison stopped in the Hub. D6's game-foreground
guard refused before the controller utility started. No navigation or riding
input was sent, and neither later controller plan ran. The wrapper exited one;
there is no riding or physics result from this attempt. Root closed that exact
game, restored the original DLL and all 80 manifest records, and archived the
attempt before preparing a separate run. The preserved run is
`E:\RESKATE DEV\score-line-validation\reusable-runner-candidate-v4\trial26-run-20261107T212946Z-e2ee226b`.

## Trial31: the current frame removes the recorded target offset

This private comparison changed only the selected pose body in Core. It still
records the old history, then supplies the current measured sample to the rider
poser. The other 52 private package files, SDK `9c62c66b`, DLL `94463EE9` and all
23 controller helpers stayed byte-exact. No force, balance gain, articulation or
foot-contact policy changed. Production code remains `cb48c062`; this experiment
has not been promoted to the normal mod.

Four constructed behavior cases passed 33 assertions, and actual compilation of
all 45 private modules passed another 45 assertions: five cases / 78 assertions.
The new runner root passed 14 binding and eight path cases, and its actual false
catalog refused preparation before Root approved only the fixed `one_barspin`
comparison. An initial test invocation omitted the path helper's mandatory
parameters; that failure is preserved separately, and the correct eight-case
test entry point passed. The existing production result remains 52 suites,
735 cases and 196,324 assertions. No SDK rebuild was needed.

All three fixed plans and the concurrent image observer were sealed before
launch. Root activated the fresh game window before controller startup. The
quiet hop completed with one authored Barspin regrip at serial 158 / sequence
73, and one mod bank of 300 points from zero. Its completion remains
prediction-only, with native catch and native landing false. A normal-camera
settle image shows points 20, LINE 20 and the x1.5 ring. These are the existing
display scale; no real score or progression write is claimed. Native trick
names remain unavailable in the cold row schema.

Motion and Presentation both exported all 130 contiguous rows with final
summaries. Motion spans 2.149999872 native seconds without invalid, duplicate,
pending, dump-failure or native-gap rows. All 130 body quaternion,
angular-velocity, position and velocity samples match Trial29 at recorded
precision when aligned relative to capture and hop. Their absolute serials and
native times are one step earlier throughout. All 130 requested pedal matrices
also match at recorded precision. This comparison therefore supplies no
evidence of improved physical balance or a changed landing response.

All 130 presentation rows select the current body, and the recorded chosen-body
position equals the same row's current-body position. Across the 114 full-weight
joined rows, the requested ankle-to-pedal-plane proxy spans -0.819148 to about
zero mm, RMS 0.302 mm. Trial29's corresponding range was -56.9027 to +46.6412 mm.
The projected current-minus-chosen body translation is now zero. The same
scaled pedal-face point, matrix-8 up axis and 90 mm ankle proxy are used in both
analyses. This measures requested geometry, not the rendered shoe sole.

The selected recorder sealed 20 records, with byte-exact writes and restores
for joints 10/11/12, unit scales and no sampled selected stretch. In the 17
full-weight samples, joint 10's placement-relative vertical span is 0.393 mm;
Trial29's 18 full-weight samples span 85.073 mm. The largest sampled full-weight
three-dimensional step falls from 48.342 to 0.432 mm. This comparison uses world
transforms composed from the copied native CPU pose and does not depend on a
private request identity join. The unequal sparse samples are not continuous
motion or GPU evidence.

The requested-frame and native CPU results justify a moving comparison. They
do not establish a rendered pedal-artifact fix. Entity requests are applied
later in an eligible client tick, while rider pose uses animation/render
callbacks; whether rendered timing requires the old body delay remains
unverified. The earlier plugin comment assumes smoothing, but the current
native flag meanings and rendered smoothing have not been established.
The six normal-camera images have bounded publication brackets and do not
clearly isolate the reported pedal-to-floor artifact. Moving turns, harder
landings, steep slopes and a clearer pedal view are still required before
promotion.

The presentation byte guard fell back from 129 oversized pairs to single rows;
all 130 rows reached the archived log, with no pending rows or log raises.
Export continued after ordinary Return and controller disconnection. Main STOP,
neutral readback and disconnection were confirmed in 39.928 ms. All three
utilities and wrappers exited zero. The game closed, the original DLL and all
80 manifest records matched, and the shared-process guard passed before the
21:40:09 UTC restoration receipt and handoff. No slope mount, native ragdoll
fall, grind or seven-catch native-row trial was attempted.

The preserved run is
`E:\RESKATE DEV\score-line-validation\reusable-runner-candidate-v4\trial26-run-20261107T213328Z-6c5b9125`.
Its archived log SHA-256 is
`3D2644B70335EC6B42AB6C7F3389036D08BC50B9D4557239D8594F5D0DA227AD`;
`root-live-trial-summary.json` is
`837BE8C420ACBE4238485F0F2E8E745087009EDD1ACE5F2CBE4B97F29B342B69`.
The selected trace SHA-256 is
`3EE4F60C12F33BC085044E408F42ABCEDB413124D4B3FA02699A651F9DF76C06`.
The restoration receipt SHA-256 is
`67147DB1B80A855B42B068C37A3F237ADA24D4A51DFBF61CB53540DB6420A8FA`.
The selected-foot analysis is
`E:\RESKATE DEV\score-line-validation\trial31-current-frame-foot-analysis-20261107\REPORT.md`,
SHA-256 `2F6D0712B6BA434EDD1B453F7F788C529BD986DB2D44F7DC838D2D1F4C4A05F4`.
The body and requested-plane comparison is
`E:\RESKATE DEV\score-line-validation\current-frame-v4-audit-20261107-6c5b9125\REPORT.txt`,
SHA-256 `A30943F1030EA954B693F98E6B01CA55DCF35E8AAF095350315D77FFF2181E80`.
The subsequent source-order audit is
`E:\RESKATE DEV\score-line-validation\placed-entity-transform-source-audit-20261107\FINDINGS.md`,
SHA-256 `C7675F5412C5FB8273193DFD6851084BF5553AC5C86F619068B68DFDFD5381E5`.
It finds no mandatory one-frame SDK delay from the client path alone: Lua tick
and draw publish their requests before that outer tick's eligible native
entity movement. It does not close the cross-thread order of animation/render
callbacks. The existing entity API has no native transform readback; the
separate internal static-prop reader samples one collection matrix and proves
no previous/current pair or renderer use.

## Trials32 and33: rider target alignment during a moving route

The pair used the same fixed 4.15-second route: pedal straight, pedal through a
gentle left turn, center steering, coast, press R3 for a quick hop, coast and
request ordinary Return. Both private packages used the same observer bytes;
their 53-file package maps differ only in Core's previous-versus-current pose
body choice. SDK `9c62c66b`, DLL `94463EE9` and all 23 controller helpers stayed
unchanged. No production code or balance force changed in these trials.

The observer now retains odd seen pose calls, with explicit skipped counts.
It does not promise a sampling frequency. Initial model support recovery occurs
at observed calls 198/196, inside the previous first-200-call cap. The new observer
also retains the later landing rebound peaks at calls 223/221 and their settling.
The actual observer checks passed 15 cases / 1,136 assertions, compilation of
46 actual modules passed 46 assertions without invoking production closures,
and actual shared-serializer checks passed two cases / 1,201 assertions. Total:
18 cases / 2,383 assertions. The serializer checks retained exactly 128 and 200
rows, with maximum complete log arguments of 1,818 and 1,599 bytes. They are
runner conversion/shared-library evidence, not plugin Host qualification.
Each fresh root also passed 14 binding and eight path cases and refused its
actual false catalog before controlled approval of only `baseline_4_15`.

Both runs exported all 258 Motion and 129 Presentation rows with final summaries
inside their 150-second quiet limits. Motion spans 4.283333078 native seconds
without invalid, duplicate or native-gap rows. Presentation reports 258 seen
calls and 129 intentional skips; the observed retained native step is 33.333 ms.
There are 121 full-weight rows in each run. All recorded pedal source joins
qualify, but the memoized poser facts are not new pose-publication receipts.

| Retained observation | Previous body | Current body |
|---|---:|---:|
| Requested ankle-plane proxy | -53.773 to +44.422 mm | -0.392 to +0.746 mm |
| Maximum horizontal speed | 4.238 m/s | 4.317 m/s |
| Heading change | +8.086 degrees | +8.097 degrees |
| Body roll range | -2.330 to +1.734 degrees | -2.362 to +1.734 degrees |

The proxy uses the same scaled pedal-face point, accepted Lua matrix up axis
and 90 mm ankle proxy as the quiet comparison. It measures requested geometry,
not a shoe sole or rendered contact. Start position and heading match, but the
actual controller publication/backend-read timings and hop samples differ. Both
runs resume model support 46 observed body steps (0.766667 native seconds) after
the hop and show a broad roll peak 25 observed body steps later,
about 1.526 degrees. These observations support moving CPU target alignment;
they do not establish better balance forces, harder-landing behavior or matching
another game's physics.

Trial32's selected trace expired idle before mounting. It is an 80-byte sealed
header with zero records and reason 3. Root took too long between launch and
mounting; no native foot comparison can be recovered from that run. The empty
outcome is preserved separately from its complete Motion and Presentation data.

Trial33 sealed 40 native selected records over 4.2156555 sampled seconds within
a 5.0035176-second producer window. Writes and restores match byte-for-byte for
joints 10/11/12; scales are one, sampled children remain coherent, and invalid
and dropped counts are zero. There are 37 full-weight records. Publication
brackets cover 39 records and leave one transaction gap; they are not input
consumption receipts. Nineteen full-weight records have unique recorded-prior
quaternion matches with conditional ankle distances of 0.548 to 0.746 mm.
The other 18 have no qualifying recorded match and receive no target-distance
claim. Intervening even requests were not retained, so exact request identity
is still unproved. The post-hop placement-relative foot-height span is 0.033 mm;
pedaling and turning include intentional crank motion and are not labelled
jitter. These world transforms are composed from copied native CPU pose data.
The empty baseline prevents a paired native-foot improvement measurement.

Sparse normal-camera images show both rides, turns, hop publications and normal
Return with a parked bike. They do not clearly isolate the reported right-pedal
artifact. A rendered-artifact fix, stronger turns, steep slopes, native ragdoll
falls, grinds and seven repeated native HUD rows remain unqualified.
All six controller sessions in the pair exited zero with verified neutral and
disconnection. Each game closed and its original DLL and all 80 manifest records
matched before the other package was installed or the window was handed back.

The previous-body run is
`E:\RESKATE DEV\score-line-validation\reusable-moving-history-candidate-v5\trial26-run-20261107T222350Z-e98f26b3`;
its archived log SHA-256 is
`EF1C6F70A92CEF684A41889AEDB5D1FC77F5DA9E0E9C8263A0C9914B4A71FDF1`.
The current-body run is
`E:\RESKATE DEV\score-line-validation\reusable-moving-current-candidate-v5\trial26-run-20261107T222353Z-be4f7a08`;
its archived log SHA-256 is
`4537D3E62C97DBFE0120AFD9B103CC96D707371E7F6F726938CDC9FAA9546F50`.
The paired body/request analysis is
`E:\RESKATE DEV\score-line-validation\moving-history-current-audit-20261107-e98f26b3-be4f7a08\REPORT.txt`,
SHA-256 `6E637E59884A00487035178B1BD79692263DD2BC80E58428D68D8CAA55A31981`.
The selected-foot analysis is
`E:\RESKATE DEV\score-line-validation\moving-pair-selected-foot-analysis-20261107-e98f26b3-be4f7a08\REPORT.md`,
SHA-256 `34B2B45135C846453171602E703633227BF1A0C07B7D569C76DE673785A43097`.

## Applying the current-frame pose selection

The public Core now passes the same measured body sample to the rider pose as
to the bike visual. It removes the obsolete previous-body/interpolation block;
current articulation, measured owner/epoch checks, Follow lease handling,
Poser validation, board restoration and stop/unload paths stay in place. No
balance force, SDK API or DLL changes. The live private current-frame variant
still computed history before discarding it, so those runs do not qualify the
exact public source bytes or their rendered result.

The complete public Core wrapper now drives the actual Poser and Visual in
three added cases: translation with supplied descent/landing articulation,
rotation with current steering/crank, and stop/unload cleanup. Source, Ride,
physics samples, board operations and pose acceptance remain constructed.
Supplied landing frames do not execute the contact/landing producer. Existing
cadence checks now require the current sample through skipped, repeated and
reset supplied frames instead of requiring the old delay.

The first baseline attempt stopped on an incomplete handoff fixture and is
preserved as invalid regression evidence. After correcting that fixture, the
historical public Core fails the actual ankle-to-current-pedal target assertion.
The current-frame Core passes all 52 suites: 738 cases / 196,416 assertions.
Game/build/controller/provider guards were clear before and after execution.
The prescribed isolated Python runner was used, then the prescribed repin tool
refreshed the counts and source pins. Strict file preparation verifies 101 flat
and 102 quota files with admission unchanged false; preparation executes no
tests. Runtime inputs remain byte-identical to those tested after repinning.

The qualification record is
`E:\RESKATE DEV\score-line-validation\public-pose-current-frame-qualification-20261107-root-01\QUALIFICATION.json`,
SHA-256 `A79123D4043E9DA8E86F5BF89291BF5CFEEE93BA0A6E369376872A76D4981164`.
The matrix SHA-256 is
`679FA907EBC4D841BE8081DAFD4051DEF28E1956E103DAE99A4CC68D0AC60690`.
Rendered foot/pedal fit, the reported floor artifact, stronger turns, steep
mounts, hard/native-ragdoll falls and grinds still need focused game trials.

## Parked-state retries and peg-owned rotation

The parked visual now retains its measured pose across unavailable level reads
and failed entity publications. Unknown identity permits no drawing, clock or
ground work; a fresh matching name permits the pending drawing to retry at most
once per 500 ms. Explicit cleanup still runs. Failed removal requests retain
their bookkeeping. Spawn's existing protected update stops before creating
another body. A successful remount clears the old model;
a refused mount can restore it. Main permanently unloads the parked owner on
the explicit level-unloading event, consistent with the existing requirement
to restart after changing levels. A later same-named loaded event cannot reopen
that owner. An unreported native generation change remains undetectable from
the SDK's name-only level API. These are non-solid visuals, and the eight entity
setters remain non-atomic; partial-prefix appearance is not qualified.

Ride now marks rotation owned by its peg response separately from broad raw
stick/trick intent. ForceStage maps only that contact marker to the kernel's
rotation reservation, excluding its separate passive air damping while pegs
carry the response. The raw kernel accepts the marker as unused boolean
metadata, preserving its existing fallback behavior. No gain, force equation,
recovery-step policy, SDK API, permission or real score/progression change.

The first combined run passed 50/52 suites and was rejected. Forwarding every
raw rotation reservation had made the existing 2.25 m/s nose-manual bump case
go over the bars on 5/9 starts, above its unchanged limit of three. The separate
contact marker restores the established ordinary recovery policy. The other
failure was an event whitelist missing Main's intentional unloading handler.
No existing fall assertion or handling threshold was relaxed. Targeted tests
also compare the raw kernel's whole result and post-adoption history, active
peg/hop/exit damping, malformed marker refusal and parked retry/cleanup paths.

The corrected complete run passes all 52 suites: 746 cases / 197,282 assertions.
The fall suite remains 88 cases / 150,137 assertions. The prescribed isolated
Python runner regenerated the actual-source fixtures; repinning then refreshed
their hashes and counts. Strict preparation verifies 101 flat / 102 quota files,
all three literal source wrappers and unchanged false source admission. Runtime
inputs are unchanged from the passing run. Guards were clear before and after.

Evidence is
`E:\RESKATE DEV\score-line-validation\parked-and-rotation-qualification-20261107-root-01\QUALIFICATION.json`,
SHA-256 `F6B08CA508D1BA2C6307EB22BA625A8110D89F853875E7F5855BA0CE43B7769F`.
The matrix SHA-256 is
`641EF4F8792935E8FB01052BC2342AAF465D251E12120850F75C2ADF06557E53`.
The failed first run and both candidate generations remain preserved. Native
ragdoll-fall persistence, partial drawing continuity, grinds, slope mounting and
the exact final public source still need live trials. The right-pedal artifact
and whole rendered jiggle remain unverified.

## Trial34: current plugin code with private observations

This was one current-source baseline on 2026-11-08 UTC, with passive private
observations. The packet had 35 unchanged public leaves, eight declared
overlays and four private helpers. It did not run the unmodified public
admission configuration. Public HEAD was `72f1de8b5e0368f8c46240f9c1e10f08bb9b19a0`,
mod tree `3d737bfc747f278e9623fbbdbf4f4c858208146f`. The existing public
qualification was 52 suites / 746 cases / 197,282 assertions; those suites
were not rerun for this trial. The separate private qualification was
4 suites / 21 cases / 2,864 assertions, including actual package compilation.
Fresh runner checks passed 14 binding and 8 path cases. Actual preparation
with the false catalog refused before a controlled baseline-only approval.

The first assembler (`FCE0C58D...D8626`) used an attribute check that could
follow Windows junctions. An independent check found no reparse/containment
issue among its 876 actual paths and 951 ancestor components. Its first
assembled root stayed unapproved and was retired.
A separate V2 used `lstat` on each existing component and rechecked the resolved
E drive. Its source received an independent review; the original source and
root were preserved. The live runner used the corrected second assembly.

The SDK remained `9c62c66b9e055351edccdac2f9336f17a37e408f`, with DLL
`94463EE9777AB91738FA74D2E69CE173170941F7A5102AF1AC6B1E381AC4469C`.
The private control overlay was separately inherited; the camera helper stayed
inert. Current public persistence, rotation policy and force gains were retained.
No rendered or native result is implied by the observer qualification.

NAV and manual positioning ran while unmounted, with a visible corridor check.
The main `baseline_4_15` requested A 0.8 s, gentle left+A 0.7 s, centered A
0.3 s, neutral 0.6 s, R3 0.15 s, neutral 1.6 s, then explicit Return.
Mounting, pedaling, turning, the hop and Return were observed. Seven sparse
screenshots supply point observations, not video or a resolved pedal-artifact
comparison. NAV, manual and main each recorded STOP, neutral and disconnect;
all three utilities and all three held controller wrappers actually exited 0.
There were no automatic retries or further controller inputs during drainage.

Motion exported 259 contiguous rows spanning 4.299999744 native seconds;
its final captured/emitted counts matched and pending was zero. Consecutive
native serials differed by one and steps were about 0.016666666 s here.
Quaternion-derived sampled roll ranged from -2.33655 to +1.69176 degrees,
RMS 1.26314 degrees. One CPU-admitted upward impulse was 376.3 N s; sampled
rise was 0.62078 m. These are accepted-hook measurements, not proof of native
force consumption or a native landing receipt. One receipt snapshot was
unavailable and the next 258 reported applied outcomes for preceding packet
IDs; a zero same-packet ID count is not evidence of failed application.

After the model support mask returned, sampled roll started at +0.20390 degrees
and reached +1.68388 degrees, a 1.47998-degree excursion from that value.
The retained roll-rate signs changed once: one broad rebound in this sample,
not evidence that the reported riding or landing wobble has been cured.

Presentation exported 130 contiguous rows from 259 seen calls, intentionally
skipping 129 alternate calls; final captured/emitted counts matched, pending 0.
Every row used current body data, nil previous body, and zero body-position
separation from its exact current Motion serial/time/step join. All 130 were
memoized pose outcomes and had the copied pedal-request association. These
same-object/stamp joins do not establish eight fresh placement calls per row,
native acceptance, an atomic render frame, GPU output or pedal contact.
The source bookend reused after the poser is not a measured poser duration.
The aggregate encode-failure count was 129. Source and retained data support
two-row-to-single-row size fallback: all 130 rows persisted, and log raises
were zero. The aggregate counter alone does not classify each failure.

The 126,160-byte selected trace contains 40 records for joints 10, 11 and 12.
Its header reports duration completion, 219 skipped observations, no invalid
or dropped records, and a five-second QPC capture interval. All 40 records have
write/restore completion and stable-binding flags and producer `restored_equal`.
This analysis checked header/flags and non-atomic CPU bookends; it did not
recompute equality from raw selected lanes or establish rendered continuity.

The planned <150-second setup target was missed: the first mount-wait image
was 155.188 seconds after game creation and following was at 157.049 seconds.
The 40-record capture still started within the SDK's 180-second idle allowance.
Both observation summaries were seen by 01:14:31.691 UTC, before the quiet
150-second limit. Final close at 01:15:02.505 was 166.166676 seconds after the
main-result file time: 16.17 seconds beyond the planned limit. No additional
controller commands were sent in that excess interval.

The game and controller were closed. Original DLL, selection and all 80 original
manifests matched after restore; the fresh 01:18:28 UTC guard was clear before
handoff to CAR. The inherited `archive-ui` command label is not evidence of a
console dump: none was requested. This run does not qualify the reported
rendered artifact, slope mounting, grinds, native-fall persistence, seven
identical score catches or the full range of wobble conditions.

Evidence root is `E:\RESKATE DEV\score-line-validation\current-observer-runner-72f1de8b-20261108-02`;
the run is `trial26-run-20261108T010759Z-bf95b3f8`. Pins below refer to that run
unless a different scope is named. They preserve the distinction between
public tests, private qualification, observations and restoration.

- Public `parked-and-rotation-qualification-20261107-root-01\QUALIFICATION.json`:
  `F6B08CA508D1BA2C6307EB22BA625A8110D89F853875E7F5855BA0CE43B7769F`.
- Private `current-observer-qualification-72f1de8b-20261108-01\QUALIFICATION.json`:
  `9F423BEA2E62893093549ADB8C25C4BEC9A9969BA87312310B0D5A8F7D31A21B`.
- Root `fresh-root-checks.json`: `F31F76B2C12730989A2827DA14901DE9B08D87A72380E3D54D5F723A56ECBE9A`.
- `prepared.json`: `D129EAD460909A94280BA6F10E2C6EC591C0F21624794147DC88F795C0FBF4CC`.
- Root approved catalog: `8F25AE034866916253B8CE5C99855EA6FFF338859534AAB230D21A17C673775C`.
- `analysis-current-observers.json`: `78CD9157BC0C491B91002D464D422A148D44C9BD481B42FAB337B1624EAE0762`.
- `ui-evidence\ReSkate.log`: `3B29D31A63647443F754F9CA1ABCC56925D192552070022E5F58248E05120FE5`.
- `selected-trace-evidence\pose-selected-native-trace.bin`:
  `C1DB7B7FF07F1CDA3B3A38060357A5DBEAE05B223DF8A9EC42278F13AA95657F`.
- `root-moving-visual-bookends.json`: `2CE385F9A91720522F1C3E0A4E1ED9FC0CFE7D72C1562DA95E47A2C1120C8711`.
- `root-closed-restored-handoff.json`: `C1E9E217203DC32643345F44DE3640AA0EB037AA08C9E0A607779D9B4B237939`.

## Trial34 follow-up: archived raw CPU readbacks

The header/flag-only scope above describes the original Trial34 analysis. A later
file-only audit on 2026-11-08 UTC independently decoded the same selected trace
and its archived compiled layout, without launching the game or changing the SDK.

All 120 selected-joint pairs (40 samples of joints 10, 11 and 12) exactly match
the expected 48-byte native lanes after the write and after restoration. The
restored lanes also match the original before snapshot in all 120 pairs. The
native-lane-to-local-Joint projection is exact for all 600 native snapshot/joint
sets. Opaque fourth scale/position lanes are compared as bytes, without assigning
them meaning. Expected/observed local and world Joint snapshots also match, but
the stored world values were computed by the producer; this is not an independent
reconstruction from the complete hierarchy.

Source labels identify 10 as Right foot and 11 as Right toes. Joint 12 is an
unnamed direct child of 10; its anatomical or mesh-weight role is not established.
The foot changes local lanes in 39/40 samples; the unchanged first sample has
zero blend weight. Toes 11 and child 12 keep their local lanes in all 40 samples
while their world snapshots change 39 times with the foot.

The trace is limited to 10 Hz, with 40 records and 219 rate-skipped observations.
It cannot rule out errors between samples. Pointer identities and the complete
parent-local samples are absent, so lifetime/atomic pairing and full hierarchy
reconstruction remain unavailable. The header has `render_receipt=0`: these are
CPU bone lanes, not final skinning matrices, GPU consumption or pixels. This
audit does not clear the pedal artifact, establish rendered continuity or prove
that the riding/landing jiggle is cured. It does not repeat the game/DLL identity
or complete runner-custody qualification.

Evidence is `E:\RESKATE DEV\score-line-validation\trial34-selected-joint-raw-audit-20261108`.
- `AUDIT.json`: `8E5EF61D974BF9ED02811937CBA38B9DE0B6A55C9B4ABA7F58DCD5EBA7C65BD2`.
- `AUDIT_FREEZE.json`: `98FD964B34814EAEEA6FB58C873A8A74F4E48839125115B4C6534267B31B6498`.

The direct file calculations used Node fs/Buffer operations. The equivalent
`decoder-reproduction.mjs` was authored afterward and was not separately run.
No process queries, providers, tests, builds or game/controller actions ran for
this audit. It made no repository edits; its archived inputs stayed unchanged.


## Normal source mounting and saved motion assists, 2026-11-08

The normal43 source (`7E9725EF...C4D6871`) and qualified score-HUD runtime (`DB55E8EA...51E5F07`) were used in two bounded HID sessions. Both had the same bike code and DLL. Only the second session used a copied data root with seven Trainer motion values reset. The source admission constants and session permission are private trial changes; public admission remains closed. Neither session used the old scripted route, a motion observer, or a native selected-joint trace.

The first session, game PID48632, made one LB+A mount request. The long-platform survey succeeded on a measured1.732467-degree grade: seven fresh wheel reads,16 floor rays with six required hits,144 clearance rays and15 closing rays. Its fitted residual was0.000036766m. This is a ray-derived support result, not native collision-contact proof.

The SDK returned a cleanup-owned follow handle with an abandoned `motion_owned` receipt, zero final native epoch/revision and no known actor claim. Core stopped and acknowledged that handle, released the unpublished body and reached a clean stock Return. Nothing published a riding attachment in this session. The old generic malformed-reserve label hid a documented refusal; commit `b263e855` records the reason and shows restart advice only after validated terminal cleanup. Its authority checks are unchanged.

Source review identified seven saved Trainer values that are sufficient to make the native duties-idle predicate false when effective: no-comply height1.5, boneless height1.5, grind push about1.8, revert boost1 and transition carry/unstick/plant1. The abandoned receipt does not retain which duties-idle or body-release-hold branch refused. No SDK ownership guard was weakened.

The second session, game PID62404, used `E:\RESKATE DEV\profiles\bmx-normal43-stock-motion-20261108-root-01`. Its107 copied profile files were checked before changing only those seven numeric values to1/1/0/0/0/0/0; the other113 tuning values and two active preset tags stayed unchanged. The original Trainer file remained SHA256 `610744E932CA4150477E310FFE267EDA9D2394DA731BA0B26CA1323ECA3D70BF`. Ordinary loading does not reapply the tags, and no additional concrete speed-duty publisher was found in the preserved values.

This second mount reached `entry=riding`, `core=following`, with the bike visibly attached. A0.8-second pedal command and0.7-second pedal/left-steer command were acknowledged by the HID driver and the bike visibly moved. The last saved receipt was following, claim-known, epoch2812/revision2727, no in-flight work. This comparison supports the saved motion-assist conflict as the first mount blocker; it does not identify a wobble cause or establish full riding quality.

The150-second watcher ended the second game before a hop or explicit Return was verified. The HID ledger contains no accepted hop command. It ended with an exact-zero readback and disconnect, with exit1 because the owned game lost foreground around its bounded close. Do not report hop, landing, fall persistence, seven animated score rows, native retirement, or a pedal-artifact/wobble cure from this session. The saved following ledger is not a cleanup receipt. A fresh normal43 VM logs and resets lifecycle storage before mounting; failed removal remains a refusal.

Both watcher outcomes reported restored with no watch/restore error. Root independently rehashed the complete original42-file BMX folder, all80 original mod manifests, the original BC7886F2 DLL and74345595 selection after each session. No game/HID/watcher remained at the fresh closed-window checks. The original Trainer settings were not edited. Evidence is retained under `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-3528dcb60a1f45cfad2af91c4e1508e8` and `...\bmx-temporary-session-56453b65051b4bc09443d1919c49a539`; each contains raw logs, storage archives, controller ledger, immutable install record, restoration receipt and `TRIAL_RESULT.json`.

The passive recovery-component derivative separately passed five constructed Luau suites,28 cases and561 assertions:42 uninvoked production closures, component/Stage/Ride parity, and actual-Main clock/finish wiring. This is not native capture evidence. Current public refusal/help changes passed all52 mod suites,770 cases and198502 assertions; strict repinned preparation also passed. Native help rendering remains unverified.

## Normal source hop and explicit Return, 2026-11-08

Normal5 used the same normal43 plugin, qualified DB55 runtime and isolated stock-motion profile. The real-game log reached `entry=riding`, then an explicit Return reached `entry=skateboard`, `core=done`, with `bike_clean=true`, no pending or unknown state and no report debt. Final storage has a terminal completed receipt, zero in-flight work and `park_observed=true`; `native_retirement_known` remains false.

Root observed the bike airborne in an inline screen result. The screen also showed Jump, x1.5 and 5, but no screenshot file was retained. No authored trick was caught or banked: the saved mod-score total is zero. The visible Jump text is not attributed to the plugin score line. This was a hop and return check, not a scored-catch trial.

The pilot and HID execution sessions exited successfully. Retained HID logs end with an exact neutral readback and disconnect; their acknowledgements alone do not establish game input consumption. Root closed the game after the stock return. The watcher restored without errors, and an independent comparison matched all 42 original BMX files, eight directories, all 80 mod manifests, the original DLL and raw mod selection before the next install.

Evidence is retained under `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-cae925bc485313a1b85e4f3cfdc0948f`: `ReSkate.normal5.log`, `plugin-storage.after.json`, the pilot and HID ledgers, restore receipts and `TRIAL_RESULT.json`. The game was PID 57960 with creation FILETIME `134385946617167712`. This run does not establish fall persistence, steeper-slope mounting, seven animated score rows, a wobble or pedal-artifact cure, GPU pose consumption or physics parity with BMX Streets.

## Native landing component captures, 2026-11-08

Normal6 and Normal7 used the same qualified DB55 runtime and a private 44-file derivative of normal43, sealed as `72921427A4AF7A396590BF03A44B116CD534F80B75B125ABD78CDCC42DECF4FA`. Only Main and Ride observation hooks and a bounded observer were added; force gains, force admission, Core, Entry and score code were unchanged. The derivative passed five constructed Luau suites, 28 cases and 561 assertions before either launch. Both runs used the isolated stock-motion profile and real HID input. This source remains a private diagnostic; public admission is still closed.

Normal6 made one stationary hop. Its 143 contiguous motion rows and five joined component rows drained completely, with no invalid rows, native-time gaps or dump failures. One admitted upward impulse was 376.3 N s. Ray-derived wheel support was absent for about 0.75 seconds; these rays do not establish native collision contact. The first recovery release was motion row 61. Across the retained motion rows, the signed bank range was about 0.0492 degrees. No force or torque cap activated in the five component rows, and their rounded model vectors matched the submitted CPU vectors. This small stationary sample does not establish the reported riding wobble or a fix.

Normal7 pedalled, steered left and then made one hop. Its 216 contiguous motion rows and five component rows also drained completely without capture errors. Horizontal speed reached about 3.87 m/s. Recovery released at row 158; wheel support then changed from both wheels to one, followed by another brief support loss. Total tilt peaked at about 11.30 degrees at row 178, mostly pitch, while the signed bank range was about 3.51 degrees. The five component rows cover only rows 156 through 160. Their caps stayed inactive; the later pitching peak is outside that component window. Contact torque is the aggregate solver response, so these samples do not identify an individual force as the cause. The paths, speed and capture duration differ between runs; this is not a controlled before-and-after handling comparison.

Both runs observed an explicit clean stock Return, then HID neutral readback and disconnect with successful process exits. Root closed each game after all observations drained. Independent file audits matched the complete original 42-file BMX tree, eight directories, all 80 mod manifests, the original DLL and raw mod selection after restoration. Neither run caught or banked an authored trick. Receipt snapshots name preceding commands and are not current-packet or per-component application receipts. No GPU, pedal-artifact, fall-persistence, seven-row HUD or BMX Streets parity claim follows from these captures.

The analysis packets are `E:\RESKATE DEV\score-line-validation\normal6-recovery-components-audit-20261108-01` and `...\normal7-moving-recovery-components-audit-20261108-01`; their report hashes are `31FC7C606234BA7782EF2ED9CB4B437AECCADBFF7AA2AB9E8B333B7D5366391C` and `1997AA23B5B84606FEF1A40A878670150660B266FA6C52E00F5F0B3EA048A477`. Raw logs, storage, controller records and restoration audits are retained in sessions `05aca1e3d0e9ac34788d3b303832ab3e` and `8cf73db3ff043b7417e42a65751c510d`.

## Native score HUD: one bank, Normal8, 2026-11-08

Normal8 and Normal9 used the older normal43 source seal `7E9725EF7EAC1F20FA14EA70D7455E4C147C1F7287C04BEE979BBBF99C4D6871` and DLL `DB55E8EAB5A1E19A057A1D73D583ED58F7807271DAD8844D2E968621A51E5F07`. The runtime qualification receipt names precommit `9c62c66b`; `e55b21b` names the later commit of the unchanged compiled HUD files, not a DLL version stamp. Current public refusal/help and peg-support timing changes at `b4b6a13e` were not deployed; their in-game behavior remains unqualified.

Normal8 began with an archived exact `{}` storage file. A fresh pre-pilot ledger was following with zero banks and no closed combo, before the pilot marker existed. The final ledger has the same arm/effect timestamps, one landed combo and 300 banked mod points: Barspin, 200 base points at x1.5, with body serial 2820 and accepted sequence 2734. These are authored mod points, not native game score.

Root observed Barspin, LINE 20, ring x1.5 and a large 20 in two inline screen results. No image artifact was saved, so the native HUD evidence is a live observation separate from the disk proof. Root recorded pilot and HID exit 0 and closed the game after Return. The watcher restored without errors; an independent file audit matched all 42 original files, eight directories, 80 manifests, the original DLL and raw selection.

Evidence is in `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-f583f104f44a72d75025568df4576f66`: `ReSkate.normal8.archived.log`, `plugin-storage.normal8.archived.json`, the fresh-zero/order records, `TRIAL_RESULT.independent.json` and `RESTORE_AUDIT.independent.json`. One visible bank does not qualify repeated-catch row animation.

## Native score HUD: seven banks, Normal9, 2026-11-08

Normal9 repeated the fresh empty-storage and pre-pilot zero baseline. The observer reported seven Barspin banks of 200 base points and 300 banked points each, totaling 2,100, with capture complete. Final storage independently records seven landed combos and 2,100 banked mod points; its last closed combo is Barspin, 200 at x1.5 = 300, serial 4465 and accepted sequence 4381. That final snapshot retains only the last combo label; it does not reconstruct all seven names or prove rendered rows.

Root's inline views showed LINE progressing from 20 to 140 with ring x1.5, but the trick names vanished on catches six and seven. No saved image was supplied to the file audit. The native SDK row-animation issue remains UNQUALIFIED; seven disk banks are not a successful seven-row rendering trial, and no SDK fix is established.

The pilot log ends with Return observed, STOP published and cleanup observed within its deadline. The HID log ends with neutral readback and disconnect. Both process exit codes remain unknown: those terminal log records do not establish exit 0. The bounded watcher attempted the owned close and restored with no watch/restore error. Independent comparison again matched all 42 original files, eight directories, 80 manifests, the original DLL and raw selection before another install.

Evidence is in `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-1e73bf8e9b4dc41254dde183510f2832`: `ReSkate.normal9.archived.log`, `plugin-storage.normal9.archived.json`, pilot/HID ledgers, fresh-zero/order records and the two independent trial/restore receipts. These score trials establish no slope-mount, fall-persistence, physics, wobble or pedal-artifact improvement.

## Private native score-row diagnostics, Normal10, 2026-11-08

Normal10 retained the older normal43 plugin source (`7E9725EF...C4D6871`) and used the private SDK development build of `a46cf7c25194471fa9de29cc063c0bdd6d52b646`, DLL `103B1DBF058DA505F6E5C622AA287768E1CC3EDF06AE3A6732291344C8EEFA4A`. Its three selected targets built with development tools enabled and warnings as errors; both `plugins` and `score_line` CTests passed. This adds bounded diagnostics, not an SDK behavior fix or qualification of current public help/grind changes.

The observer retained 22 raw snapshots and seven Barspin banks of 200 base/300 banked points, totaling 2,100. Its original `capture_complete=false` and incomplete-series flags remain preserved. A cross-audit found that six health flags were false positives on healthy active `pending_landing` snapshots; all seven final bank rows met the health checks. Those observer flags do not establish an unhealthy rider, pilot or controller, and the original summary is not relabelled complete.

The archived SDK log contains exactly 35 typed records: seven events with before, after-publication, after-retirement and two later reads each. Events six and seven each created one fresh row, kept four and retained native count five. All five resulting references remained live with the expected row type and Barspin text after retirement and both follow-ups. Event seven's before-read still matched event six's current references 4,016 ms after its retirement read. This narrows the publication/lifetime investigation; typed model data is not rendered-pixel evidence.

Root saw three Barspin names with LINE 100 before Return, and LINE 140 at closure. The timed pre-Return views for catches six and seven were missed. Normal10 therefore supplies no independent six/seven blank-name pixel observation; Normal9 retains that earlier observation. No animation fix, rendering continuity or physics parity is established.

Root recorded pilot and HID process exit 0 after a clean stock Return, then closed the game. The watcher restored without errors. Independent file comparison matched all 42 original BMX files, eight directories, 80 manifests, the original BC7886F2 DLL and raw 74345595 selection. Raw evidence is in `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-14c5c8f593d18cd4db20629642454100`:

- `ReSkate.normal10.archived.log`: `6853885C867585EC75BF4F208901042D926F45488D47B8E9AC12E3E2643A7012`.
- `plugin-storage.normal10.archived.json`: `DBD625E37E275C960F119481435F954A32FB7C55A886A8060FDEB4D1C6DF5D53`.
- `RESTORE_AUDIT.independent.json`: `2723D4319A2CAFA650975F1A8FCC00B9E489D6C1DF1EB8BDF754018EBF294AD0`.

The unchanged observer summary is `score-watch-3ebe039b6e4b80eedb367b765038f94b\summary.json`, SHA256 `40368ECA527F10AEED259A886D05F1539D64F5F4A2BBAECBFC28E79DD6408659`. The typed-row audit is `E:\RESKATE DEV\score-line-validation\normal10-native-score-row-publication-audit-20261108-01\REPORT.json`, SHA256 `0670AA03114235084F705CC06E93421D0BF8E00CAD7ABC92CC2EAA3E486E54E5`.

## Normal11: completed disk capture, missed timed screens, 2026-11-08

The late-hold pilot and V5 observer recorded seven Barspin banks of 200 base/300 banked points, totaling 2,100. The saved summary has `capture_complete=true`, complete bank series, `issues=[]` and Return observed. Root polled actual pilot execution 47057 and HID execution 25789 to exit 0.

All planned visual captures for catches five, six and seven were missed: the timed-screen helper failed because `bmxEleventhWatchNonce` was undefined across its cell binding. Root saw only the stock Return state after the route. This completed disk capture supplies no rendered capacity proof, new blank-name pixel observation or animation-fix claim.

The watcher recorded `Process executable unknown`, with close attempted, then restored successfully with no restore error. The warning is preserved without assigning its cause. Independent file comparison matched the original 42 files, eight directories, all 80 manifests, BC7886F2 DLL and raw 74345595 selection. Root's separate 10:11 UTC closed-window guard was clear.

Evidence is in `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-bf8b92ba0d39049ca67f479fc2fd76a1`:

- `ReSkate.normal11.archived.log`: `353C868B556B8AC0AF05D7B3026FDA655AAC6CC79E2B2B36B62D7CAB0744DCD8`.
- `plugin-storage.normal11.archived.json`: `0142DA748F3F414CFC50F1CFACB496937E60A226B881B729276E4DEF15E30DE3`.
- `RESTORE_AUDIT.independent.json`: `605A5A37F609B58DBE9CE6355A1A113A0A3FD24B3502F3B64A4EC17F6015B39F`.
- `score-watch-4537513e2edbfe682713a28a184a2c7a\summary.json`: `A307E31440B4A6E9CD8984124AC674E18E8BA71C8EFC55FF801246875B230BEF`.

## Offline normal-contact solver rejection, 2026-11-08

The experimental solver `B881D767...86C4D9D` passed three focused analytic cases and 40 assertions, but only 50 of 52 full mod suites passed. It remains rejected. These later retained-data audits describe constructed model regressions, not a native riding result.

Both executed hop traces contain 180 complete 134-field rows plus a 13-field summary. The original passes all four existing bounds and applies the hop at step 40. All 180 candidate Stage/model rows are valid, with zero refusals, but current grounded support is false at the one-shot request on step 40: measured and forecast eligibility are false, with forecast opening about 0.0019 m/s over its existing limits. Grounding returns at step 41 after the request has gone. Clearance and settling bookkeeping starts only after a pop, so the other three false summary flags are dependent on that missed pop, not three separate landing failures. Solver commands had already diverged at step 2; this is a local admission result, not an earliest-cause diagnosis.

Both nose ledgers contain all nine paths and 45 fields per row. The original stops at k3, k4 and k8; the candidate adds only k5. At k5 the candidate reaches measured tilt 79.0491 degrees against the unchanged 65-degree Ride limit at main step 179. The original survives all 240 main steps with peak 38.9463 degrees. The stopped model and packet are one serial behind the final measured body, so their terminal torque is stale and cannot establish the stop's force cause.

The active physics and pins remain unchanged; no repin or gain/cap adjustment was adopted. These audits establish neither a cause nor a cure for native wobble.

- Hop audit: `E:\RESKATE DEV\score-line-validation\rigid-normal-bank-hop-audit-20261108-01\AUDIT.json`, SHA256 `45BE611EB48A1DA7BAA9B97985F5341BCA5322F12EC9BA4EC060F1E77FF4ACB2`.
- Nose audit: `E:\RESKATE DEV\score-line-validation\rigid-normal-nose-ledger-audit-20261108-01\AUDIT.json`, SHA256 `E257B366ECEC0248F0D3C225AB48169D13CA81467E43E9C9BAEBA60C813D995D`.

## Normal12: timed views show missing catch labels, 2026-11-08

This trial retained the older normal43 plugin source (`7E9725EF...C4D6871`) and private SDK diagnostic DLL `103B1DBF...8EEFA4A` from `a46cf7c2`. The V5 observer recorded 24 raw snapshots, seven Barspin banks of 200 base/300 banked points, total 2,100, `capture_complete=true`, `issues=[]` and Return observed. Root polled actual pilot execution 25547 and HID execution 55034 to exit 0. An earlier driver start failed with exit 1 before creating a controller because its owner file was absent after a cell-binding error; Root then created and pinned the owner before the successful start.

The passive capture helper passed eight fake groups and completed all five timed inline images. Root directly saw three Barspin labels at catch five with LINE 100; both catch-six images had no trick labels with LINE 120, and both catch-seven images had no labels with LINE 140. The large points display stayed 20 and the ring stayed 1.5. These views confirm the repeated-catch label failure remains present. They do not identify its native cause or establish an animation fix. Capture metadata is retained; no PNG or image payload was saved.

After a visible stock Return, Root closed the game at 10:23:23.922 UTC and separately recorded a clear guard at 10:25:05.693 UTC. The watcher restored without a close attempt, warning or restore error. Independent file comparison matched all 42 original files, eight directories, 80 manifests, BC7886F2 DLL, raw 74345595 selection and supported Skate.exe. No physics, slope, fall-persistence, pedal-artifact or grind qualification follows from this score trial.

Evidence is in `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-f8cd4d9593ab05b5797dd8583bc30bfa`:

- `ROOT_TRIAL_RESULT.json`: `6E8086B75E9C69851910ED5737461BD156F78BF8EAFC4F41DB70881D5099721B`, Root's observations and actual execution outcomes.
- `timed-screen-captures.json`: `3D271B2700EF46DE3D32735332BA5D5B420B1087D9AFC57739FE6B86E21A408F`.
- `ReSkate.normal12.archived.log`: `365C983984031481AB6F06B1B6C946EE05BF1E6A99618D13AE1B09F5EB7B645A`.
- `plugin-storage.normal12.archived.json`: `83EA5ED2A8780CDF7B994D39533D71A2B0F6D58133F0B4FD83DF1097ED84A479`.
- `RESTORE_AUDIT.independent.json`: `9B8A8965336B90B0C991836896DC5E8BCB5E69296A9EF193BC5B8F1D2E7A9C75`.

## Normal13: repeated label failure with visibility diagnostics, 2026-11-08

Normal13 used the same older normal43 plugin source (`7E9725EF...C4D6871`) with the qualified private SDK diagnostic build `032da499`, DLL `D49D5098...B79BFAB`. The observer retained 25 raw snapshots and seven Barspin banks of 200 base/300 banked points, total 2,100, with `capture_complete=true`, `issues=[]` and Return observed. Root polled pilot execution 18615 and HID execution 54124 to exit 0. An owner-setup assertion initially expected the wrong binding field; Root verified the actual `pid` field before creating the owner or starting any controller. There was one controller start.

All five timed inline captures completed. Root saw three Barspin labels at catch five with LINE 100; both catch-six views had no names with LINE 120, and both catch-seven views had no names with LINE 140. The large points display stayed 20 and the ring stayed 1.5. The repeated-catch label failure remains observed; the native cause and fix remain unqualified. Metadata is saved, with no PNG or image payload.

Root observed stock Return, closed the game at 11:02:51.824 UTC and separately recorded a clear full guard at 11:04:48.2518808 UTC. The watcher restored without a close attempt, warning or restore error. Independent comparison matched the original 42 files, eight directories, 80 manifests, BC7886F2 DLL, raw 74345595 selection and supported Skate.exe. This score trial adds no physics, slope-mount, fall-persistence, pedal-artifact or grind qualification.

Evidence is in `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-10c7935ce71d230edab17190b1272dfe`:

- `ROOT_TRIAL_RESULT.json`: `7ABC4589D3631A9D49203D8FF86914C1BC493947BE5386AC98AD4F00144BA543`, Root's observations and execution outcomes.
- `timed-screen-captures.json`: `948E0F47772A7A454553F382DCE678D0C311794B10464470B00AD7FC351523C1`.
- `ReSkate.normal13.archived.log`: `F985D0BE09E7F6DF330912F1289437ABFB56EAC2777F4C5A9623B753C7EA7A16`.
- `plugin-storage.normal13.archived.json`: `4844AC1749CAD1A82F412CC7FBF2892B6052B246CD6534D248CE413E5D8AC618`.
- `RESTORE_AUDIT.independent.json`: `018C5A626B2A3966BDE6296ACF07C401B70305F3D69ACA3F4FBEE423429FA3C0`.

The sealed Normal13 visibility audit retains 35 complete early phases. All requested an open line, read `HudWidgetActive=1` and `rows_off=0`, with healthy post-publication models, keys and Barspin text. The root binding was healthy in 32 phases; the first three preceded normal stack insertion. Event six's inline Active bits changed to `00001`, while event seven remained `11111` through its last read only 31 ms after publication. The actual screens began 1.1–4.4 seconds after their respective publications, so these early reads do not rule out hiding at the blank pixels or identify the responsible writer. Evidence: `E:\RESKATE DEV\score-line-validation\normal13-native-score-row-visibility-audit-20261108-01\REPORT.md`, SHA256 `77529BD367BFCBCD6B190D81FDDD2ECF7D2AB24BE1CDCE99D48342401CA9ED68`; its `AUDIT_FREEZE.json` is `805F77AA53F4DBBAFB3401C9C43BFEEC11576995807EFD1567E2E20AB0B34501`.

The executed support-normal noise baseline contains 336 complete 58-field rows, with zero invalid rows. Alternating pitch produces about +/-78.19 Nm in the balance component, mostly opposed by contacts: the combined command differs from the matching flat sample by at most 0.057594 Nm. Roll variants produce zero balance torque. This fixed-body fixture does not establish harmlessness in native movement, landing or delayed contact; its intentionally failed diagnostic suite transport remains unqualified. The audit is `E:\RESKATE DEV\score-line-validation\support-normal-noise-baseline-audit-20261108-01\AUDIT.json`, SHA256 `6AD79AEB361FEA1173761D412580908DFFE053E0565C31301BF1238BC01194A6`; `REPORT.md` is `CE54BC94F00B94EF606BFC83AB3937F9ADB194D67A96D8F092D5ADA164AE5205`. The own-word Streets evidence supports filtering the target-normal history, but its live bindings and effective multiplier remain unknown: `E:\RESKATE DEV\score-line-validation\streets-upright-normal-reference-audit-20261108-01\RECEIPT.json`, SHA256 `22214FF9AF66D9B44A278F8A3D9FFBAC2156FDA30F0D42F0F62B5CF3AA5D2D78`. Its serialized value 8 does not select a ReSkate gain. Active physics remains unchanged, with no repin.

## Normal14: partial run stopped by command-file failure, 2026-11-08

Normal14 used the older normal43 plugin source and private diagnostic SDK `0a344d46`, DLL `D610EB81...6CBB248`. The pilot acknowledged hop four, then its next atomic command-file replacement failed with `WinError 5: Access is denied` from a temporary pilot file to `hid-commands.json`. It did not retry; STOP was published and cleanup was observed within its deadline. Root polled pilot execution 45255 to exit 1 and HID execution 76452 to exit 0. The saved HID tail contains a neutral readback and disconnect. The cause of the file-access error remains under review.

The observer retained 22 raw snapshots and only three Barspin banks of 200 base/300 banked points, total 900. It records missing banks four through seven, `capture_complete=false`, failed pilot and no Return observed. All five planned timed captures missed their deadlines, with zero UI calls. Root saw only stock on-foot state and the “That did not finish” message after the failure. This is an incomplete trial, with no new catch-five/six/seven pixels or qualified stock Return.

Root closed the game at 11:44:40.743 UTC. The watcher restored without a close attempt, warning or restore error. Independent comparison matched all 42 original files, eight directories, 80 manifests, BC7886F2 DLL, raw 74345595 selection and supported Skate.exe. Process absence remains Root's separate guard responsibility. No native HUD cause/fix, physics, slope, fall-persistence, pedal-artifact or grind qualification follows from this run.

Evidence is in `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-770629a2f10fd2d7558f8901ac7660d9`:

- `ROOT_TRIAL_RESULT.json`: `AE42F6992F9F77225B2D127DCA35DFF96C6ED1DF6ED49B4CC849E716F9EBE7FC`.
- `ReSkate.normal14.archived.log`: `A22D57FB68F325B6108452151FDE2186B719AD29038BE1B7E1769EBE9E4872AB`.
- `plugin-storage.normal14.archived.json`: `C1263BD8B8C3CE072E27064ED95AEE6D2091552FA3D8233902E5F76C551D4C11`.
- `score-watch-e1505fda6240f5e16185ed421d78beaf\summary.json`: `AD34DD9AAB2697A213DBE6225A5E6F03829BA0B95456257A248C03E7146123A5`.
- `RESTORE_AUDIT.independent.json`: `FF5368613C80029890ECB942CBE2B14F43C9C7156277BD9B6987274D0BC0BF1E`.

Root's separate closed-game guard at 11:48:00.1673482 UTC found no game, launcher, shared test, build, controller or research-provider process. The sealed timed audit contains exactly 21 records: three events with seven phases each. All six late snapshots reached actual ages of 1.10-1.12 and 2.51-2.52 seconds, with an open root, correct row count and all twelve late native/owned Active pairs equal to one. This verifies the delayed observation mechanism for those first three events; it cannot explain the missing capacity-six/seven labels. The report is `E:\RESKATE DEV\score-line-validation\normal14-timed-score-row-visibility-audit-20261108-01\REPORT.md`, SHA256 `ED46451551C3C08D7D86E8ECA0B1E74C8A377DA0DE70EE1E71C1636F7F78D4B7`; its `AUDIT_FREEZE.json` is `6E9B58FD05A5BD077CDBD9A75D680F35698CEAADA2847FE8FA07DBE48D5F8050`.

## Normal15: partial trial exceeded its observation window, 2026-11-08

Normal15 retained diagnostic SDK `0a344d46`/DLL `D610EB81...6CBB248` and used the private paired-IO helper candidate. The pilot recorded driver ACKs through `catch_land_neutral_7`, with no observed WinError 5 in this run. These ACKs do not certify seven landed banks. Root polled pilot execution 44592 and HID execution 73315 to exit 1. The HID log reports “Owned game lost foreground,” then a neutral readback and disconnect. Pilot STOP followed the disconnect, and its cleanup remains explicitly unconfirmed.

The 55-second observer ended at its maximum duration after five banks totaling 1,500 points, missing six and seven with `capture_complete=false` and no Return observed. The final archived storage independently contains six landed banks totaling 1,800, still in `following`, with a nonterminal receipt and no observed park. Root reports setup consumed too much of the five-minute watcher budget and the observer began about 37 seconds before the pilot; the watcher ended the game before stock Return. These are operator scheduling limits, not a physics result.

Only the catch-five image completed: Root saw three Barspin labels, large points 20, LINE 100 and ring 1.5. All four catch-six/seven views missed their deadlines. This supplies no new capacity-six/seven pixel evidence, qualified stock Return or full native qualification. The watcher attempted closure and restored without a warning or restore error. Independent comparison matched the original 42 files, eight directories, 80 manifests, BC7886F2 DLL, raw 74345595 selection and supported Skate.exe. Root's separate full guard at 12:30:39.7021221 UTC was clear. No native HUD fix or physics, slope, fall-persistence, pedal-artifact or grind claim follows.

Evidence is in `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-4c1da3e5ab37ad4316c137b6bf86efc3`:

- `ROOT_TRIAL_RESULT.json`: `F0370D69418F99F7FE5C661023A3082D9CC1537E74A4445A27652BDC79231328`.
- `ReSkate.normal15.archived.log`: `AB7BE004B627D654D6250A741C0745437AF53CB750DA30ADF5EDF32DCACBD5B4`.
- `plugin-storage.normal15.archived.json`: `811ABE8B5CF83F3C3BF622E5B64017C91FF055C919D255094F2B5AFCE0E3EB97`.
- `score-watch-9ed2201e713288d3827278e0f6fce51f\summary.json`: `E95E475E010EF2F7A626561464AAB3923910520CF8F9052D9AD1603764BDE1EA`.
- `RESTORE_AUDIT.independent.json`: `A54D38C21AD7885CC1E9D7D21CEE1DDE15E47DB63FF8A2F6347C6D320187DC54`.

The later typed audit contains 48 native trace records: six complete seven-phase publications and event seven through its 1.1-second read. These are publication events, not bank receipts. At event six's actual ages of 1114.3596 and 2514.9913 ms, inline Active remains `00001` while the owned sources remain `11111`; the root, row bindings and Transition comparisons are healthy. Event seven remains `11111` at 1116.3189 ms, with no 2.5-second read. No catch-six/seven image exists. Report: `E:\RESKATE DEV\score-line-validation\normal15-timed-score-row-visibility-audit-20261108-01\REPORT.md`, SHA256 `289445B89787FF72C021C5D990AC5813CEC59451A425F24721A8D1A40E02B20A`; audit freeze `83331171A6C06047A1B07CC90DF5F45F13EA74F27A59B3FAA60FE6AE54D9C384`.

Before this trial, the paired transport passed 28 fake groups and nine real-filesystem checks. The latter completed 77 neutral publications and 322 reads, with all 324 snapshot handles closed, zero writer errors and eight transient missing-name reads. The new receive policy's immediate neutralization, same-ID quarantine and fresh-ID recovery were tested separately; this does not make external locks or synchronous calls infallible. Receipt: `E:\RESKATE DEV\score-line-validation\normal43-paired-io-fs-20261108-root-01\receipt.json`, SHA256 `01030C8C65081A0B6347F85F01CF379A8DFE3623A58BEF6528DB68B6DD267A0D`.

Private SDK checkpoint `bcffdbe5` changes equal-count row updates to typed child publication and retains old/fresh source roots across ambiguous writes and cleanup failures. Its runtime, plugin tests and score-line tests built with `/W4 /WX`; both selected CTests passed. The resulting DLL is `CD700DD5...A3F1F77`, while D610 and the regular release DLL remain preserved. This is a functional experiment, with no native rendering qualification yet. Completion: `E:\RESKATE DEV\score-line-validation\score-row-element-publication-qualified-20261108-root-01\completion.json`, SHA256 `B6B6BC167B92F25E93B268443D645241DE4A2D95E9D055A5989FC7D8A49D01E6`. Its unchanged runner's legacy `private_diagnostic=true` label does not mean release behavior is unchanged. The next trial must start observer and pilot together and refuse a route beginning after 180 seconds of the existing 300-second game window; no deadline is renewed.

## Normal16: complete bank route, publication experiment still unqualified, 2026-11-08

Normal16 retained the older normal43 plugin source and tested private SDK `bcffdbe5`/DLL `CD700DD5...A3F1F77`. Observer and pilot started together; Root recorded game age 163.9109 seconds before the pilot, within the 180-second admission limit. The unchanged 300-second deadline was not renewed. Root polled pilot execution 91451 and HID execution 49167 to exit 0. The pilot retained Return, STOP and cleanup observed within its deadline; the HID tail contains a neutral readback and disconnect. Root also saw the stock skateboard after Return.

Independent file review verified all 26 raw snapshot hashes and 1,010,008 bytes. All seven bank snapshots contain one landed Barspin with 200 base/300 banked points and matching body serial/accepted sequence; cumulative banked score reaches 2,100. The observer records `capture_complete=true`, `issues=[]` and Return observed. Final storage is `done`, with a terminal receipt and park observed. These remain authored mod scores, with `native_score=false`.

All five timed images completed. Root saw three Barspin labels at catch five with LINE 100; both catch-six views had no names with LINE 120, and both catch-seven views had no names with LINE 140. Large points stayed 20 and the ring stayed 1.5. The SDK experiment did not establish a rendering fix. Whether its typed publication path completed is a separate audit; these observations do not establish the native cause.

Root closed the game at 13:02:14.859 UTC, before the existing 13:02:33 deadline, and recorded a clear full guard at 13:05:53.1563746 UTC. The watcher restored without a close attempt, warning or restore error. Independent comparison matched all 42 original files, eight directories, 80 manifests, BC7886F2 DLL, raw 74345595 selection and supported Skate.exe. This score trial does not qualify the current public riding changes, slopes, fall persistence, grinds or pedal visuals.

Evidence is in `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-8a6ea8d42762d659c55d2b0c7526f517`:

- `ROOT_TRIAL_RESULT.json`: `5A2855405463601F3F8A0CF7AB2FB854E4D10D3B66BE1724751DAF8C676CFB79`. Its capture result retains five inline-image metadata records.
- `ReSkate.normal16.archived.log`: `F06EC925748BA5AF2A6715D3E202631439D9B2C173A3258D7935A3308A65E132`.
- `plugin-storage.normal16.archived.json`: `551314FC10C80AE87D0910565CF9109F7885EBEFD0E923B42A5C85989D9F1105`.
- `score-watch-749140c9ccc1432f7bc70ba4fcf0f740\summary.json`: `70BD71F85C68DBEB00A0FE749EC088BFC849E3871ACEFDE2E79FE72688F0CA71`.
- `RESTORE_AUDIT.independent.json`: `697F0D443A7A2EEE2E80D3A4420C4544C1388340A1482827196EE00B5979DDC4`.

The sealed negative audit confirms all 49 native phases. Catches six and seven reached `publish_elements`, verified their bindings, committed the cache and completed retirement without an exception or `rows_off`. Event seven's 2.5-second sample still read all five inline/owned Active pairs as one during the second blank-image interval; those sequential observations are not atomic. This rejects the attempted whole-element remedy, without identifying every possible notification or widget cause. Report: `E:\RESKATE DEV\score-line-validation\normal16-element-publication-negative-audit-20261108-01\REPORT.md`, SHA256 `551EC08D4BBC513157BA471F77A7414C93651A4A41DC013AF4CD41907916943E`; freeze `956A8A3385E374880AC144D1D3C7078F85C31378A9BCE22A598EDB238285F531`.

SDK checkpoint `7a75294e` deliberately reverts that experiment to the exact prior HUD/test sources and removes its helper. The rejected CD700 DLL is preserved. A fresh build of all three targets and both passing CTests produced baseline DLL `B5FEAD78...72E6C49`; the regular release and earlier DEV DLLs remained unchanged. Completion: `E:\RESKATE DEV\score-line-validation\score-row-restored-baseline-qualified-20261108-root-01\completion.json`, SHA256 `87C50A96515C085C1FF078F3B4D181D0A809211E2834E34CB67F1040A02B22A5`. This restoration adds no API or rendering fix. The mod-side persistent four/five-count workaround is separately tested at checkpoint `9fc9f1d4`: all 52 suites, 793 cases and 198,685 assertions pass, with its native labels and unavailable-HUD recovery still pending.

## Normal17: filename mismatch before the first trick, 2026-11-08

Root selected `hid-log.jsonl`, while the unchanged pilot expected `hid.jsonl`. The pilot failed before any trick publication or ACK, published STOP, then failed its cleanup read on the same missing path. Root recorded pilot exit 1 and HID exit 0; the actual HID log separately retains neutral readback and disconnect. Pilot cleanup remains unconfirmed. All five raw snapshots verify, with zero banks/points and no Return or captures. The early `plugin-storage.prepilot-zero.json` is literal `{}`; the separate mounted-zero archive is the following-state baseline. Final body parking/completion does not qualify stock Return; the SDK log ended without an observed skateboard.

The watcher attempted closure and restored with no restore error, preserving `Process executable unknown` without assigning its cause. Independent comparison matched the original 42 files, eight directories, 80 manifests, DLL, raw selection and supported Skate.exe. Root's separate full guard at 13:52:09.2435222 UTC was clear. No trick or rendering qualification follows. Evidence is in `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-52f611dc4427eb33a01252913b0da65d`: `ROOT_TRIAL_RESULT.json`, SHA256 `4CFF58E8CBF025FD3F64ABF00B6188E46115ADC87DD5C4175A789A0398DAE645`; `RESTORE_AUDIT.independent.json`, SHA256 `F1D902A03A6CCD77F3DA2C2BCED526620FD65B4A7835EF0C8D8A436B759AEA9F`.

## Normal18: retained labels through seven identical banks, 2026-11-08

Normal18 tested the mod-side count workaround at `9fc9f1d4` on restored SDK `7a75294e`/DLL `B5FEAD78...72E6C49`. An initial preparation check refused stale storage before the plugin loaded. Root later observed fresh `{}` before creating the controller owner, without resetting or writing C: storage. Independent review verified all 25 raw snapshots and 965,563 bytes, including seven landed Barspin banks of 200 base/300 banked points and cumulative total 2,100, with `native_score=false`. The observer has `capture_complete=true`, `issues=[]` and Return observed. Root polled pilot execution 88294 and HID execution 27204 to exit 0; retained pilot/HID logs contain Return, STOP, cleanup observed, neutral readback and disconnect. Root also saw the stock skateboard.

Root directly observed three Barspin labels in all five catch-five/six/seven images. LINE rose through 100, 120 and 140; large points remained 20 and the ring 1.5. The sealed CPU audit contains all 49 phases, published history sizes `1,2,3,4,5,4,5`, production `fresh=1` and independently exactly one new retained native reference per event, with matching later cache IDs and no read/exception/rows-off path. Events six and seven still reused the same array backing despite successful sampled labels, so backing equality alone does not diagnose the earlier failure. Report: `E:\RESKATE DEV\score-line-validation\normal18-alternating-row-history-audit-20261108-01\REPORT.md`, SHA256 `0610A1E7C8F8E8B23D5F50F4B3A0ACD07B67E2F4D6B1E63B491404A3F6C02401`; audit freeze `3F03F05891CAADA40364A5A5A22E085588FBAF5AEA9319490EBBA49EFC874BB7`. Typed row creation and sampled labels remain separate evidence; they do not prove every GPU entry animation, mixed-name presentation or unavailable-HUD recovery.

Root closed the game at 13:58:15.722 UTC, age 210.860 seconds within the unchanged 300-second window, and recorded a clear full guard at 14:00:00.9626079 UTC. The watcher attempted closure and restored exactly with no restore error, retaining `Process executable unknown` without cause inference. Independent comparison matched the original 42 files, eight directories, 80 manifests, DLL, raw selection and supported Skate.exe. Slopes, falls, grinds, moving turn/landing wobble and pedal visuals remain unqualified.

Session evidence is in `E:\RESKATE DEV\score-line-validation\bmx-temporary-session-70741e8b39929f4a173bbd4b528a5f23`:

- `ROOT_TRIAL_RESULT.json`: `84FDE8C1E9F578A69F7BA4E077CEE25F1F5107E6C299AF3282EA9B1BE511AAC7`. Its capture result retains the five inline-image metadata records.
- `ReSkate.normal18.archived.log`: `FC40F7A7DBDED192963E97F92C8A0C13C379D3A00B14F994545BBC44D87DC32A`.
- `plugin-storage.normal18.archived.json`: `F643233B9F542E7A8E10D1091F4A5048ABA976A9D413D126C0CC8FCF5D920F64`.
- `score-watch-c778129edfdfcfb0b165120fb3f2e70f\summary.json`: `C36D2FFF7EA357C662D83A89B374F590A990C8585780D330847324E2556D3C02`.
- `RESTORE_AUDIT.independent.json`: `72BA0E1B0B97415AB36DFBAD9E2DBF54BADB0155FEAB01AB4516F7D71E0F48DF`.
