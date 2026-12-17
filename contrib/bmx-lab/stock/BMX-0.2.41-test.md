# BMX 0.2.41 — high jumps onto ramps

Seven jumps landed in offline Skate at Blue Light Beach on December 15, 2026. Five crossed a 34° bank and two landed on a 15° downhill ramp before hitting a solid barrier. The measured drop from the mounted deck height to first wheel support was 8.91–8.94 m. All seven rides continued to a deliberate dismount. No loss of ground support was recorded after touchdown. Each high drop used the mod's existing automatic rider velocity correction and reattachment once in the air.

## Braking after touchdown

The previous build could turn downhill even with the stick centered. The rider now resists that rotation when braking with both tires supported after a straight drop or a settled half turn across a steep bank. On rear-first half turns the rider also crouches briefly to reduce the roll caused by lateral tire forces. Tire grip, steering inputs and the checks for a valid landing are unchanged.

| Controller input | Measured turn in 0.2.40 | Measured turn in 0.2.41 | 0.2.40 drift | 0.2.41 drift |
|---|---:|---:|---:|---:|
| Straight barspin | 0° | 0° | 11.00° | 0.72° |
| Left, 580 ms | 181.0° | 183.1° | 19.58° | 0.98° |
| Right, 580 ms | 186.0° | 181.1° | 40.97° | 1.91° |
| Right, 565 ms | 175.7° | 177.9° | 16.01° | 1.18° |
| Left, 600 ms | — | 186.4° | — | 1.54° |

Drift is the difference between the measured airborne turn and the bike's heading relative to its mounted heading, wrapped at 180°. Each figure uses the snapshot closest to 160 physics ticks after touchdown, 2.43–2.83 seconds after contact while braking. These are individual runs at matched input durations. The actual spin angles varied slightly. Peak drift between snapshots may have been higher. All five new runs scored 300 for Barspin Left. In the 186.4° landing the rear tire reached the ramp with the front tire still 36.6 mm above it.

## Downhill flips and barrier

Frontflip and backflip each combined with a barspin and scored 1,200. Both spent 2.47 s in the air. The forward probe measured a 3.71 mm gap to the barrier at rest and again after pedaling, with closing speed below 0.001 m/s. These two runs cover a straight barrier hit on the temporary course. They do not establish behavior against every object in the city.

## Verification

- All 46 release checks passed, including 75 native tests, 31 Luau suites with 973 cases, 266 bank-exit cases and 48 obstacle cases.
- The 54 new regression cases cover both bank directions at three speeds. The previous build failed the first straight drop with 11.10° of drift. The new build passed all 324 added assertions.
- Separate steering stress tests recorded one unsupported tick in two mirrored hard downhill turns out of 12 on both builds. Those two cases remain open. The barspin scored in every case.
- The temporary course was removed. The private Play-BMX ride mounted, landed a 300-point street barspin, dismounted and restored the board. The final ride record shows all 1,336 commands acknowledged. Both offline profiles retained their BMX settings. Both game sessions closed and the controller disconnected.
- All 58 files matched the source package, isolated installation and private Play-BMX installation. The ZIP contains no test course. It requires a compatible ReSkate runtime with skater follow and collision presets. No upload was performed.

SHA-256 `5abaaf0e2e0c2b3ea4cf4b2f75e848a9e9c1e93b41a3c0eaedad132fc567663b`
