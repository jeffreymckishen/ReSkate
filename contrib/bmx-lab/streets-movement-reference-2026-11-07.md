# BMX Streets movement comparison, 2026-11-07

This follow-up binds the locally installed reference before changing the Luau
bike. The older standalone library and October 22 notes describe earlier
binaries. The October 29 research matches this installation. These are our
behavioral notes and an independently authored adaptation; no game code or
extracted assets are included.

## Matched inputs

| Input | SHA-256 |
|---|---|
| GameAssembly.dll, 113,764,864 bytes | `ce09d8d744d7cfb40bf1f2101ab3768bdc973ea3cc95ba2d2fdfa66b5b2fd7ec` |
| global-metadata.dat | `9333e379ee1b54ea64a26e85559d41e3d59731abdd567ad5bb4c41798f4abe24` |
| resources.assets | `62b5b290e4067bd57122fc2ff731babb00a26457a5097a411cf892f0eab2f0db` |

The local evidence directory is
`E:\RESKATE DEV\research\bmx-streets-movement-20261107`.
`spin-source-identity.json` records fresh hashes and byte comparisons between
the installed original, the selected analysis carrier and its manifest. All
five selected SpinSystem methods matched. `verify_spin_source_identity.py`
reproduces the check. `movement-source-identity-v2.json` and
`verify_movement_source_identity_v2.py` additionally match HandleInputs and
GetBlendedLimiterVelocity against the original and mapped carrier. The latter
helper has a newly recorded hash because it was not a named span in the old
manifest. The carrier is incomplete and must never execute.
`rea-air-rotation-evidence.json` retains the fresh REA/Ghidra dossiers, with
`rea-physics-snapshot.json` retaining the corresponding analysis state.

## Steering response candidate retained for further work

Current `VehicleController.HandleInputs` limits the change of processed steering
input using the previous cached local forward speed, then refreshes that speed.
The candidate ProtoBMX settings use an unweighted, zero-tangent curve with keys
speed 0 / rate 5 and speed 30 / rate 2. Between the keys, with `u=speed/30`, its
rate is `5 - 9*u*u + 6*u*u*u`. Native function evidence:
`ev_2064c6547c98cf103ce146730f8d8a583b5593d7c250b05baf1ae3afaaa3c688`.
The method covers 2,398 native bytes. Its missing-object terminal path and
external calls do not establish runtime error semantics.

An experimental Luau port applied this rate before wheel lock and manual
carving, with history committed only with accepted force candidates. The
existing plugin instead limits wheel-joint angle after conversion, a different
control stage. Outside the authored 0..30 domain the experiment clamped speed
to the endpoints; native curve extrapolation remains unqualified.

The experiment is not in the runtime change. Keeping the existing 6/s joint
filter as well produced 31.180 degrees in the existing 31-degree-bounded bank
turn test. Removing that extra filter while retaining the mechanical joint
cap passed that turn at 30.422 degrees, but the complete matrix exposed a
separate nose-manual collision regression: a 7 m/s approach to a face turned
-15 degrees reached the 75.7-degree Ride stop, above that case's 65-degree
limit. No bound was relaxed. The two expected test-contract changes for input
slew do not explain that physical failure.

The candidate sources and probe results remain outside the repository under
`steering-joint-probe`. The runtime keeps its existing steering, joint filter,
grip and lean limits, manual models and air channels. A later source-style
steering port must reconcile its timing with those physical models and pass
the full collision/manual matrix before an in-game comparison.

## Fresh air-rotation findings

| Method | RVA | Analyzed bytes | Evidence ID |
|---|---|---:|---|
| LimitAngularVelocityInAir | `0x8EAFC0` | 258 | `ev_bd6ad7aab83f5adcca7ec5f932b04abee397bc7276dbc97a055dec56d4699143` |
| Tick | `0x8EBA30` | 355 | `ev_b17292ce9f302d288bc100ad56f24ab5774cb57fd7035e343a69a1f5a16ac642` |
| GetBlendedLimiterVelocity | `0x8EADD0` | 492 | `ev_79e0b176efcee5badc74469ea6efaf56ef4ddf293eff9cd93bf71d5b12b2344b` |
| RunRotationPhysics | `0x8EB150` | 1,484 | `ev_052a45eafdc6751c72d65e70cd8f66461b3b3cd40f1321dbd44d77b9067769d8` |
| AddBlendedRotationTorque | `0x8EAA10` | 458 | `ev_c0bc78ab58d0ae2964652b3f85dbb767ca62bf439ad9fa2b2709a4e7f62e79c3` |

For ordinary finite inputs, the limiter reads body angular velocity and clamps
its magnitude to settings.MaxAngular, preserving direction. Tick first tests
AnyColliding, returns when true, otherwise runs rotation physics and performs
the same limiter inline. Its collision predicate is not the plugin's wheel
support predicate.

Rotation physics gates additional spin/flip requests by the squared magnitude
of a body/chassis blended angular velocity. The ordinary threshold is
`MaxAngular * clamp(abs(spinInput)+abs(flipInput),0,1)`. Quick-spin can raise the
spin threshold separately; flip uses the ordinary threshold. Requests are
scaled by fixedDeltaTime, torque multiplier and 100, then routed as angular
VelocityChange requests between bodies. The native values are not Newton-meter
torques that can be copied into the plugin's single combined body.

The installed candidate ProtoBMX object 45647 was reparsed and roundtripped
exactly: 4,144 bytes, object SHA-256
`a619f7d98e7f594f6be187db792a92b2a01175cd382a38e947991e17069d963b`.
Authored MaxAngular is 12, spin/flip parameters are nominal .28, body blend is
0, and AirAngularDrag is 2.75. These are serialized candidates. Active object
selection, player multipliers, tick order and actual drag application remain
unmeasured. The fresh analysis does not justify replacing the plugin's air
torques or applying unconditional drag.

## Remaining movement comparison

The reported side-to-side rocking also exposed an adapter error independent of
the source game. The neutral balance target is gravity-plumb, while its
feedforward rate followed the bank normal's roll. On a changing bank those two
requests conflict. Where the final roll target is inside the camber limit, the
controller now removes that unrelated forward-axis rate during ordinary
balance. Manuals and nose manuals retain their separate coupled roll/yaw
behavior: applying this projection to that controller failed an existing
walking-speed nose-manual turn check. Genuine pitch transport and the
camber-limited branch also retain their existing behavior. The spring and
damping gains stay unchanged.

In the isolated two-step-delay model, a straight transition onto a 33-degree
bank peaked at 16.586 degrees of tilt and 399.8 Nm of roll balance torque before
the fix, against 2.830 degrees and 67.95 Nm with the conflicting rate removed.
These are constructed model measurements, retained under local `balance-probe`,
not live-game readings. Flat roll perturbations already settled in the old
model; doubling damping made bank response worse, so increasing damping alone
was not supported by the evidence.

The earlier current-build jump contract establishes a non-normalized surface
blend and four quarter-vector requests. The plugin currently uses one impulse
along an agreed pair of actual supporting normals. Effective source settings,
body recipients and matched trajectories are required before that can be
replaced responsibly.

Ground balance is a plugin feedback controller on a combined body. Native
rider joints, physical rider weight transfer, source collision manifolds and
grind behavior are not recreated by these findings. Portable checks establish
the adapter's behavior. Controlled game/controller observations are still
needed for steering feel, wobble, landings and movement likeness; no numerical
parity or likeness score is claimed.

The final balance-only plugin passed all 52 Luau suites: 653 cases and 192,719
assertions. Its physics suite passed 66 cases and 5,491 assertions. The complete
result is retained locally at
`E:\RESKATE DEV\score-line-validation\streets-balance-final-20261107.json`
with counts beside it. This pass used the original steering and the ordinary
balance correction, with manuals excluded. Source/test pins were refreshed
using the prescribed isolated Python repin tool. No SDK code, game build or
in-game trial was part of this change.

## Consistent wheel quick-hop direction follow-up

The matched current source has a separate quick-hop branch: when
`ConsistentQuickHopForce` is true, it chooses world up rather than the ordinary
hop's prepared direction. The serialized ProtoBMX settings object 45647 contains
that flag as true. Its 4,144 bytes round-trip exactly in the retained inventory;
the serialized settings hash is
`A619F7D98E7F594F6BE187DB792A92B2A01175CD382A38E947991E17069D963B`.
The selected live settings and assists have not been measured, so this establishes
the source branch and authored candidate rather than a live configuration claim.

The branch is recorded in the private `current-jump-contract-v2.md` and
`rea-current-quickhop.json` evidence, under the matched research folder above.
The source's ordinary flick direction also blends toward world up, with an
unnormalized magnitude and a separately read lean contribution. That law is
not reproduced by the current adapter's normalized tyre-normal flick hop.

The plugin experiment carries an explicit quick/flick kind from the actual
gesture through its pending event and accepted force transaction. A full-strength
flick remains a flick; strength alone never selects the quick-hop policy. Only
wheel-supported quick hops change direction to world up. Existing strength,
support admission, event consumption, force caps and the single combined-body
impulse remain. Peg-supported grind hops retain their existing normal direction.

At a 31.4474-degree bank, the existing 3.55 m/s pop magnitude would add about
1.85 m/s horizontally when directed along the bank normal. World up adds no
horizontal component, while reducing the launch speed normal to that bank from
3.55 to about 3.03 m/s. That reduction may affect wheel separation and retouch;
it needs the delayed contact regressions and a fresh controller trial. A linear
impulse at the centre of mass supplies no angular impulse itself, so the earlier
landing roll peaks cannot be attributed to hop direction alone.

This experiment does not claim the source's hop height, force distribution,
four-quarter timing, lateral request, manual reduction or native trajectories.

The wheel-direction checkpoint passed all 52 Luau suites: 659 cases and 192,847
assertions. The final result and counts are retained at
`E:\RESKATE DEV\score-line-validation\quickhop-worldup-final-20261107.json`.
The existing force and input fixtures were repinned using the prescribed tool;
no SDK change is part of this plugin checkpoint. Bank launch/retouch and
controller feel still need its own live comparison.

## Current-source balance caller follow-up, 2026-11-08

This bounded static follow-up records our own findings, without including recovered game code or assets.
It establishes caller instructions and scoped metadata bindings, not an executed landing policy.
The current installed identity receipt binds GameAssembly.dll, 113,764,864 bytes,
`CE09D8D744D7CFB40BF1F2101AB3768BDC973EA3CC95BA2D2FDFA66B5B2FD7EC`, and metadata, 33,210,100 bytes,
`9333E379EE1B54EA64A26E85559D41E3D59731ABDD567AD5BB4C41798F4ABE24`.
The older `streets-rider-landing-reference.md` uses a different installed binary; its findings are historical.

The initial next-scope plan incorrectly attributed both caller bodies to lifecycle V4.
That carrier has neither caller export nor any backing section intersecting either requested span.
The error was corrected before provider work; it does not relabel earlier V4 conclusions.
The existing V3 carrier `E:\RESKATE DEV\research\bmx-streets-20261029-01a15c21\native-analysis\current-contact-native-slice-v3.pebin` contains both exact bodies and bounded original/carrier byte matches.
Its 23,696,384 bytes hash to `1B72F8E8DC981320FDAF135AEDFF383696BCF70A32C573BA6EBA4BFFA66BCA27`.
The semantic scope was only Tick, `0x1808A8000–0x1808AA5A7` (9,640 bytes), and HandleStabilization,
`0x180907F20–0x180909289` (4,970 bytes): 14,610 bytes total. No helper body expansion is implied.

Tick evidence `ev_4a0009d108f5ed55c3d034d4b5a952761e5c1973d2dde7d33befcb0d3955ba33`
confirms five instruction-start direct CALLs to `0x18092ABF0`, metadata-bound to VehicleBalancePID.RunPID.
Each receiver is the Tick object’s `+0x48`, named `_vehicleBalancePid` by the scoped current metadata.
The declaration names runForces, isManny, mult and singleBodyMult, with defaults true, false, 1 and 0.
The following values are caller-register/stack correlation with that declaration, not inferred default arguments:

| CALL address | Local processed-state route | isManny | mult source |
| --- | --- | --- | --- |
| `0x1808A85D0` | No pegs; back wheel only | true | Tick `+0x110`, `_upRightMult` |
| `0x1808A8B69` | No pegs; front wheel only | true | `_upRightMult` |
| `0x1808A9B68` | No pegs/wheels; additional teleport-time and local checks | false | XMM6; full reaching computation unclosed |
| `0x1808A9C1E` | Both-wheel/fallback; also short post-teleport path | false | `_upRightMult` |
| `0x1808AA2D0` | Peg-selected path | false | XMM8 from storage `0x18509BB60`; numeric contents not freshly bound |

All five supply runForces=true and singleBodyMult=0 under the stated x64 ABI correlation.
They are unconditional call instructions inside selected blocks, not five calls proven to execute in one Tick.
Earlier instructions can clear the processed wheel/peg flags; the table is not a live contact ledger.
The peg path is not an airborne path, and the fallback is not exclusively two-wheel contact.

The nearby RunPID/Reset selector is real but its meaning is unresolved. At `0x1808A9B43` an unidentified
storage-derived byte selects RunPID at `0x1808A9B68` when zero, or wrapper Reset at `0x1808A9B4A` when nonzero.
The storage-root shape resembles class-static storage; its owner, writers and live value remain unknown.
The separate initialization check is not that selector. This does not establish an ordinary-landing reset.

Handle evidence `ev_c410167aa90c26d92e69bbceb3163bff8e1650ebc0d07a015cb5c0dbc9178d2e`
confirms instruction-start CALL `0x1809091D4` to `0x18092B860`, metadata-bound to SetNormalLerpMult.
The receiver load is VehicleController `+0x4C0`, `_vehicleBalancePid`; the preceding instruction copies XMM10 to XMM1.
Retained procedure constant folding recovers 1.0f for that input; the register-copy/ABI correlation supports
that conditional-path interpretation. The underlying constant bytes were not independently verified by this audit.
The nested flag controls a separate `_xPIDMult` write; Grounded/flight-prediction checks after the call do not
make the setter landing-only. Its live argument, effective setting, later overwrites and physical effect remain unknown.

Both high-pcode exports are explicitly truncated at 3,000 retained operations; neither closes global value flow.
Handle’s retained high-pcode stops before the late call, so the complete Listing and procedure inference remain distinct.
Tick’s exact 9,640-byte extent matches metadata, but its automatic RunPID callee summary spans only 1,036 bytes
against metadata’s 2,182 bytes. That mismatch is retained; only the callee entry/signature is used.
There is no complete callee, transitive-effect, filter-rate, live-gain or movement-parity claim.

The earlier paired private captures show one broad roughly 1.53-degree body rebound after model support
returned. The later current-source Trial34 reaches +1.684 degrees after model support returns, with one
sampled roll-rate sign change. These samples do not establish rapid growing body jitter or improved dynamics.
The current-frame presentation correction addresses CPU requested target alignment;
neither sampled body motion, CPU requests nor successful native writes establish the rendered pedal/artifact result.
The proposed recovery-to-ordinary normal-contact roll-lever check is measurement-only, not a physics fix or Streets port.
It must separate contact/balance demand and final packet caps before considering any change; no gains are selected here.

Local evidence and original analysis notes (ignored files are not shipped in a clean checkout):

- Identity: `E:\RESKATE DEV\score-line-validation\streets-current-identity-and-caller-scope-20261108\IDENTITY.json`; SHA-256 `1CAAA65A5B5D6FFD30B862DE47E5EAF664D2746478C694EBEE9E784D156F5FBF`.
- V4 correction: `E:\RESKATE DEV\score-line-validation\streets-landing-lifecycle-next-scope-72f1de8b-source-only-20261107-session1\V4_CORRECTION.md`; SHA-256 `8B3C2DF33E294060B38F8F718DE95D2046B6DE69FC2A7B59B63C0D6215D8111E`.
- Corrected scope: `E:\RESKATE DEV\score-line-validation\streets-landing-lifecycle-next-scope-72f1de8b-source-only-20261107-session1\FINDINGS_AND_PLAN.md`; SHA-256 `E99A26C19E4BC2579F87E0B4B3434E80EBCC79F8CB6E1A0D3826BEB5C0ABBF8D`.
- Tick export: `E:\RESKATE DEV\score-line-validation\streets-landing-caller-v3-session-20261108-01\TICK_COMPLETE.json`; 5,001,551 bytes; SHA-256 `A76A5C4F909A14755D300746D1A0D5B6DB643A485CB8727EA3E79C505C85B376`.
- Handle export: `E:\RESKATE DEV\score-line-validation\streets-landing-caller-v3-session-20261108-01\COMPLETE.json`; 9,075,293 bytes; SHA-256 `8F80D84CE4C404360D0A04A43362A097FABB04397DB8C02A4462FFB668FFBF32`.
- Tick audit: `E:\RESKATE DEV\score-line-validation\streets-landing-tick-caller-audit-20261108-01\FINDINGS.md`; SHA-256 `187468214523E43E642E99B31AC2FF9C2F8072412C29B55FDA89D8F75D6EBA72`.
- Handle audit: `E:\RESKATE DEV\score-line-validation\streets-handle-stabilization-call-audit-20261108\REPORT.md`; SHA-256 `7169541AD148C78315DE626D102679151A287DABF298CEE84AE6C5C54A52F6DF`.
- Moving pair: `E:\RESKATE DEV\score-line-validation\moving-history-current-audit-20261107-e98f26b3-be4f7a08\REPORT.txt`; SHA-256 `6E637E59884A00487035178B1BD79692263DD2BC80E58428D68D8CAA55A31981`.
- Measurement plan: `E:\RESKATE DEV\score-line-validation\recovery-roll-handoff-experiment-plan-20261108\NOTE.md`; SHA-256 `95375F11A173F95FE3BDE319C8E89EF6F35E402463104EDF5C83DC08BC3B268F`.

No production physics, SDK API or movement behavior changes accompany this research note.

## Animation inputs to upright targets, 2026-11-08

This file-only audit reuses the complete rider V3 evidence rather than opening another analysis engine. Fresh installed hashes still match GameAssembly `CE09D8D744D7CFB40BF1F2101AB3768BDC973EA3CC95BA2D2FDFA66B5B2FD7EC`, metadata `9333E379EE1B54EA64A26E85559D41E3D59731ABDD567AD5BB4C41798F4ABE24`, and resources `62B5B290E4067BD57122FC2FF731BABB00A26457A5097A411CF892F0EAB2F0DB`. The installed original and V3 carrier match for the entire 484-byte `PIDBody.CalcAnimatedValues` body and its containing 12,288-byte retained page. The older V2 report's unclosed-helper item is historical; this method already has complete retained evidence `ev_1b17e835b1d33b059edf7b1961733c9d0e0669824330b2feb513866276b1e673`.

For ordinary finite inputs on its successful reference path, the method resets its four animation outputs, reads the control bone's **local position**, and clamps its Y and Z components to 0 through 1. These are not transform-scale reads. It reads the separate animation root's local Euler X and Z angles, subtracts 360 from values strictly greater than 180, and weights the corresponding angles. Current metadata binds these outputs as `_animatedXPIDControl`, `_animatedXPIDAngle`, `_animatedZPIDControl` and `_animatedZPIDAngle`; the two transform fields are `_animatedPIDRootTrans` and `_animatedPIDControlBone`. Fresh original/carrier constant reads agree on 1, 180 and 360. The Unity getter identities come from current metadata; their underlying engine implementations and actual live values are not established here.

The retained `SetWantedNormal` consumer refreshes these values first, then uses the weighted Z angle as a subtraction from lean plus extra lean when rotating its requested normal. Its evidence is `ev_62123974fdf6981e2ce02cc538519d26b7b038e07417a59e961f030c6553d133`. The retained `PIDBody.Tick` consumer adds the weighted X angle to the manual angle for its pitch PID setpoint; its evidence is `ev_c5bf8ab5d8bc5fa1429ed2ec4c1a6cc50ce48b0f8470f4be0e971181cd7884d7`. These animation controls weight target offsets, not the upright PID gains. Zero animation weight removes that offset; it does not establish that ordinary upright control is disabled.

This closes a source-input boundary without transplanting code or selecting new gains. ReSkate's combined-body controller does not recreate the separate rider/chassis bodies, joints or active animation inputs, so copying these weights would not reproduce that rig's response. Active bindings, callback order, resulting physical motion, the reported jiggle and movement parity remain unqualified. Exact method/page offsets, hashes, metadata bindings and retained calls are recorded locally in `E:\RESKATE DEV\score-line-validation\streets-pid-animation-target-audit-20261108-01\RECEIPT.json`; no game, controller, decompiler, test or build ran for this audit.
