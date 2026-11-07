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
