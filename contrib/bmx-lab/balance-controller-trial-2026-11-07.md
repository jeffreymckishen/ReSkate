# Balance controller trial, 2026-11-07 UTC

The private controller trial used source commit `d66dea41`, the original steering,
and the ordinary balance correction. It did not use the deferred Streets steering
experiment. The game was the supported 20260929 build; no SDK change was made.

The virtual controller drove straight, turned on flat ground and a bank, and
performed four hops. The bank mount measured 31.45 degrees. The short flick
returned to the same measured bank plane; the rolling full hop landed on lower
flat ground. The complete trial logs and controller ledgers remain outside the
repository under `E:\RESKATE DEV\score-line-validation\trial8-run-20261107T041541Z-e49557ba`.

The straight and turning quiet windows did not show sustained alternating body
roll at the logged sampling rate. Cross-bank riding reached 3.07 degrees of
world tilt, and bank turning reached 4.32 degrees. The short bank flick and the
rolling full hop still produced transient tilts of 12.79 and 18.38 degrees.
These measurements do not qualify the rider's visual stability: the user still
reported jiggling during this trial, and the periodic body log cannot measure
every rendered frame.

A stronger flat turn reached 12.31 degrees of tilt during the turn and release;
its following two-second quiet window varied by less than 0.001 degree of
sampled roll. The final short pedal/turn/brake sequence peaked at 0.85 degree.
The final capture contains 13,324 parsed trial records and 9,932 body samples,
with no malformed JSON records. Adjacent body records are decimated, typically
about four physics steps apart; they do not establish per-frame visual motion
or native input-consumption timing.

The initial pedal input was followed too late by braking. The bike coasted into
stairs and reached the unsupported-body tilt cutoff at 71.4 degrees. That is a
failed route, retained as evidence, rather than a clean balance or native
collision-bail test. Later pedal/brake sequences ran with their timing in one
controller script so tool latency could not extend the coast.

The parked bike remained visible after the tilt stop and the later focus-loss
stop, and could be remounted. This verifies those plugin stop paths, not every
native fall or collision. An earlier explicit return reached stock skateboard
100. The final return cleared forces, acknowledged the submitted work and
completed Core cleanup, but Entry remained blocked with the rider on foot
(504). It does not count as a completed stock-skateboard return.
The trial disconnected its virtual controller before that stock switch finished;
the diagnostic reported `request_refused:source_unavailable`. That shutdown
timing prevents attributing the incomplete return to the mod. A follow-up must
keep the controller connected until the equipment transition has completed.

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

Excluding the retained last-pose rows flushed after Return, body-read to draw
callback time had a 5.07 ms median, 6.54 ms 95th percentile and 9.55 ms maximum.
The larger post-Return tails remain in the original evidence. They are not
ordinary riding delay measurements. Callback time averaged 3.38 ms, reached
22.36 ms and exceeded 6 ms on 3,617 callbacks; no universal timing budget is
claimed.

The trial included a direct mount at the spawn position, straight travel, a
flat turn, seven repeated plain R3 hops, a bank mount, bank turning and a full
bank hop. Bank turning reached 1.31 m/s forward speed and 4.27 degrees of tilt;
all 77 sampled rows in that action window reported grounded. The bank hop rose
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
mod selection. Keeping the controller connected through the equipment switch
resolved trial 8's final-return protocol limitation.

A side view after Return showed the parked bike and the restored skateboard.
It did not reproduce the reported mounted right-pedal artifact. No native
collision bail, sustained peg grind, rendered-frame alignment or full Streets
movement parity is qualified by this trial.

The final frozen log is 11,313,753 bytes, SHA-256
`5A5F5BDE3435F0E0CAE5E7AD8C388704BF483602F610119460D7F14E6F73CB63`.
The complete local audit is
`E:\RESKATE DEV\score-line-validation\trial9-evidence-20261107\trial9-complete-audit.md`.
