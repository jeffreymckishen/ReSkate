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
