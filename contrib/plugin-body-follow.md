# Owned-body follow API

A client plugin may attach the local actor to a physical body that the same
plugin instance owns. The runtime joins its own current actor observations to
its own measured body allocation. A plugin supplies only attachment geometry;
it never receives native pointers, actor credentials or cleanup proofs.

This branch ports the service to the current SDK. The port requires a fresh
Release build, Host/service tests and bounded in-game qualification before a
runtime release. Constructed tests do not establish the native callback ABI,
retirement of native consumers or reliable gameplay transitions.

## Permissions

Every method requires `world.physics` and `world.physics.follow`. A reserve with
`lifetime="renewable"`, `renew_follow` and `read_follow_lease` additionally need
`world.physics.follow.renew`. The `session_renewable` lifetime additionally needs
`world.physics.follow.session`. The approval page describes each separately.
All methods are client phase only, including receipt and lease reads.

Following grants no input replacement, equipment transition, recovery, velocity
write, cosmetic access or progression write. Those capabilities are separate.
The body service remains local. `world.physics` permits offline use by default;
an approved `world.physics.multiplayer` permission additionally permits the
plugin's own local bodies in a stable ReSkate multiplayer session. Follow still
requires its permissions above and controls only the local actor. See
[owned physics in multiplayer](plugin-owned-physics-session.md) for admission
and session-change behavior.

The `session_renewable` Follow lifetime describes its rolling lease. It does not
grant multiplayer consent or refer to a particular multiplayer session.

## Reserve and publish

```lua
local P = reskate.world.physics
local follow, why = P.reserve_follow(body, {
    offset_from_com = vector.create(0, 0.4, 0),
    root_in_body = {0, 0, 0, 1},
    cleanup = "owned_body",
})
```

The opaque body must belong to the calling VM. The offset is measured from its
centre of mass in the principal-body basis, finite and within +/-10 metres on
each axis. The rotation is a unit Hamilton XYZW quaternion in that basis.
Reserve accepts only the documented fields and validates them before backend
entry. It captures a fresh source without publishing a new sample or command.

The attachment accepts these optional fields:

| Field | Omitted value | Other values |
|---|---|---|
| `cleanup` | `actor_lifetime` | `owned_body` |
| `motion_policy` | `native_lifetime` | `callback_entry` |
| `lifetime` | `fixed` | `renewable`, `session_renewable` |
| `lead` | No prediction | `{steps = 0..3, angular = boolean}` |

Values are copied once at reserve. Changing a request table afterward changes
no authority. Unknown names, incompatible types, nonfinite values and string
suffixes are refused. `callback_entry` and both renewable lifetimes require an
explicit `cleanup="owned_body"`; no policy is silently substituted.

The runtime admits only a known on-foot state 504, known false ragdoll state
and known airborne value. Either airborne value is eligible. The process has
one receipt slot shared by all plugins, so a retained earlier receipt refuses
a replacement. No second plugin may adopt an old VM's handle.

Reserve has three outcomes:

| Return | Meaning |
|---|---|
| `handle, nil` | Reserved; publication is still explicit. |
| `nil, reason` | No usable handle was returned; nothing is queued for retry. |
| `handle, reason` | Refused after acquiring cleanup duty. Keep this handle, stop/read/acknowledge it when eligible, and never publish it. |

`P.publish_follow(handle)` returns `true`, or `false, reason`. It repeats native
admission and the exact world/allocation join. Publication neither changes
equipment nor renews the lease.

## Native continuation

The default `native_lifetime` policy repeats the full actor identity and state
checks at each genuine native mover callback. The `callback_entry` policy uses
a scoped continuation authored only by that wrapper: same thread, exact current
rig/context/original arguments and one original-call commit. It rechecks the
root actor, controls, paired idle teleport observations, protection, world,
allocation, native clock and the actual SDK claim. It does not assert continued
upright state from optional selector or animation fields.

The callback uses a newly measured immutable body source. It never reuses a Lua
pose, holds an SDK lock across the original call, allocates a future command or
turns a copied receipt into authority. A missed Try lock skips that callback.

An optional `lead` predicts position from the same measured native sample:
`point_velocity * steps * sample_seconds`. With `angular=true`, point velocity
also includes angular velocity crossed with the rotated COM offset. Rotation
is not predicted. Zero steps preserve the ordinary transform exactly. Invalid
or excessive prediction falls back to the ordinary target; it does not admit
an invalid ordinary source. Prediction writes no velocity, force or momentum.

## Lease renewal

The fixed lifetime is three seconds from reserve. Publish cannot extend it.
`renewable` permits fresh measured proofs up to two minutes from reserve.
`session_renewable` has no absolute lifetime ceiling and retains the short
rolling deadline and every revocation/cleanup check.

```lua
local sample = P.read(body)
if sample then
    local ok, remaining_or_reason = P.renew_follow(follow, sample.epoch)
end
```

The proof must be an opaque epoch issued to this VM for this exact followed
body. The runtime independently checks that it is the latest issued body
sample, newer than the last accepted proof and sufficiently close to a native
step observed less than 100 ms ago. A fresh proof can extend the deadline to
`max(deadline, now + 500ms)`, bounded by the absolute ceiling when one exists.
A repeated, old, foreign or stale sample grants no extension. A busy lock is a
retryable refusal, not evidence of a stale clock.

Fresh readiness, focus, menu, debug-control and actor-state facts may only
revoke a renewable lease. Missing or stale facts refuse continuation. Revocation
is latched once; a later recovery of focus or closure of a menu cannot revive
that receipt.

`P.read_follow_lease(handle)` returns a copied lease table, or `nil, reason`.
It reports remaining milliseconds, renewals, last serial, revocation and the
explicit session mode. It exposes no native deadlines or clock authority.

## Stop, cleanup and acknowledgement

`P.read_follow(handle)` returns a fresh copied receipt, or `nil, reason`.
A busy Service lock is reported separately from a foreign or reset receipt.
The receipt contains `phase`, `reason`, `park_reason`, `sequence`,
`final_revision`, `final_native_epoch`, `returned_revision`, `pending`,
`in_flight`, `claim_known`, `orphaned`, `park_observed`,
`native_retirement_known` and `terminal`. The 64-bit sequence/revisions are
decimal strings. `pending` is empty or contains `body_parked`.

`P.stop_follow(handle)` requests an exact stop and returns `true`, or
`false, reason`. Acceptance is not completion: committed original calls may
still be returning. The service retains the body release hold until the actual
stop/drain edge, then requests the guarded park. Owner unload follows the same
retaining service path before ordinary body cleanup.

Only explicit `abandoned` and `completed` receipts are terminal:

- `abandoned` records a never-published claim that was actually abandoned with
  its release hold dropped. The plugin still releases its body separately.
- `completed` records the published claim's stop/drain, exact final return,
  matching later park and SDK claim retirement. It needs no second body release.

With `cleanup="owned_body"`, stopped cleanup uses the fresh exact owned body,
shape allocations, world and native clock rather than requiring the old actor
lifetime to remain available. It still requires the exact stopped/drained
claim and guarded park history. It does not destroy or recycle native objects,
prove that native consumers forgot copied transforms, recover an actor or
change equipment. `native_retirement_known` remains false.

`P.acknowledge_follow(handle)` succeeds only after the service repeats its exact
terminal/history checks. A copied receipt, phase string or boolean cannot prove
cleanup. There is no garbage-collector actuator. Dropping the handle does not
stop or acknowledge a claim.

A body held by Follow cannot be reactivated under another handle until this
receipt is acknowledged and the retaining service ends its internal dependency.
A `create(..., {reuse=true})` request waits with `body_reuse_pending` during that
interval. A parked force command without a measured successor receives separate
SDK cleanup history, `cleanup_disposition="parked_without_successor"`; this
permits its exact acknowledgement without fabricating a successor sample or
changing its original setter outcome.

## Per-tick bounds

Reserve, publish, stop, acknowledge and renewal each allow one call per tick.
Receipt reads and lease reads each allow eight. Their quotas are independent.
Every opaque handle remains tied to its VM instance; wrong types and other
instances are refused before backend entry. The tests cover these boundaries,
lease expiry/revocation, original-call forwarding and exact cleanup ordering.
