# Closed experimental entry checkpoint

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
