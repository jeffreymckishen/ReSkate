# Owned native bodies: `reskate.world.physics`

`world.physics` lets a client plugin create and drive its own physical capsule compound in the
local physics world. It grants no access to the skater's bodies, native pointers, collision
masks, the console, progression or paid content. It is a general building block: what a body is
for (a prop, a cart, a ball, a vehicle) and how it is steered belong in the Luau mod.

Related pages: [preparing the producer](plugin-body-prepare.md), [ray batches beside a
body](plugin-body-query.md) and the [plain world probe](plugin-world-probe.md).

## API

Declare `"world.physics"` in `reskate-plugin.json`. Every call is client phase only; a dedicated
server's copy of a plugin gets "native bodies are client phase only". Creation, observation and
submission refuse in multiplayer and whenever the local native owner is unavailable or changed.
Receipts and acknowledgements stay available for retained records. Nothing activates on load:
the plugin calls `create` itself.

```lua
local P, v = reskate.world.physics, vector.create
local body, why = P.create({
    mass = 12,
    inertia = v(2, 3, 4),      -- principal moments, kg m^2
    position = v(0, 2, 0),
    rotation = {0, 0, 0, 1},   -- unit Hamilton XYZW
    capsules = {{a = v(0, 0, 0), b = v(0, .5, 0), radius = .1}},
})
```

The values are examples, not defaults. The body has a zero local centre of mass and an identity
local frame, and every capsule endpoint is in that frame. Bounds: 1 to 8 capsules, endpoints
within 10 m, radius .01 to 2 m, mass 1 to 1000 kg, principal inertia .01 to 10000 kg m^2, world
position within 100 km and a unit quaternion. Apart from `collision_preset`, any other field is
an error. Collision filtering is one of two fixed presets: the capsules have no category of their
own and, unless the definition asks for the camera's, collide with the world only. A mod cannot
supply masks; see [collision presets](#collision-presets).

`create` returns opaque userdata or `nil, why`. The first call in a session may only request the
producer hook and return `body_preallocation_unavailable` before any allocation; a later explicit
`create` can then use the observed clock. Allocation itself is never retried.

`create` also takes an options table, whose only field is `reuse` (a boolean); any other field,
or a value other than a table or `nil`, is an error. With options it returns `body, nil, origin`
and, for a reuse that allocated instead, `miss`. `origin` is `"reused"` or `"allocated"`. Without
options, or with `nil` in their place, it returns exactly the one value above. See
[re-activating a parked body](#re-activating-a-parked-body).

```lua
local body, why, origin, miss = P.create(definition, {reuse = true})
```

`P.read(body)` returns a measured sample or `nil, why`:

```
{epoch=<opaque>, serial=<decimal string>, time=<accumulated step seconds>, seconds=<step h>,
 position=<vector>, rotation={x,y,z,w}, velocity=<vector>, angular_velocity=<vector>,
 mass=<kg>, inertia=<vector>}
```

The opaque epoch binds the VM instance, the body generation and the world generation. It cannot be
built from numbers, moved to another body or adopted after a plugin reload. The read repeats the
ring headers, values, direct arrays and ownership checks; a raced or changed read publishes no
sample. These repeated reads are not an engine-wide atomic snapshot.

`P.submit(body, sample.epoch, command)` returns `true, nil, sequence` or `false, why`. The
sequence is a decimal string, unique for the process. `command` has optional `force`, `torque`
and `impulse` vectors (zero when left out) and, for a nonzero one-shot impulse, a positive 32-bit
`impulse_id`. The bounds are 40000 N of force, 4000 Nm of torque, 600 Ns of impulse and 40000 N
for `force + impulse / h` together: safety limits, not tuning. Each body has an inbox of pending
commands (one, or two where `P.limits` says so; see below) and a ring of four receipts, queued ones
included. Publishing reserves a ring slot before any native setter; a pending
inbox is never replaced, and a full ring refuses without spending the caller's serial or impulse.
Two of `submit`'s refusals are fixed codes; see [refusal codes](#refusal-codes).

`P.limits()` takes no arguments, needs `"world.physics"` and returns a new table
`{pending_commands = 2}`: how many commands a body's inbox holds. A runtime whose inbox holds one
has no `limits` at all, so look for the function before calling it:

```
local depth = (type(P.limits) == "function") and P.limits().pending_commands or 1
```

A runtime with collision presets also lists them in that table, as `collision_presets`; see
[collision presets](#collision-presets).

Where it is 2, with one command still queued for the sample with serial **N**, `submit` also
takes the command for exactly the next sample: serial **N+1**, the same body and world, the same
step length and a time exactly one step later. It refuses a third pending command, a second for
the same sample, a second that skips a step, and a second whose `impulse_id` is not greater than
the queued command's and the last one produced. Each pending command is produced only by the step
after its own sample and has its own record, its own 100 ms and its own verdict: the first can
expire and the second still be applied. In some rides the plugin's tick comes before the game's
synchronizer in every frame (seen in game, 2026-11-14), and a command is then still queued when the
next sample is read; with an inbox of one such a plugin can send only every other step. On a
runtime without `limits` a second `submit` behind a queued command is refused. The two-deep inbox
(runtime a6f6f1ea) is tested against its own mailbox and by the BMX mod against a model of it.

It has run in the game under that mod, in two trials on one PC on 2026-11-14: eight rides on a
diagnostic build that counts what the inbox does (93233262) and two on the clean build (2764ab39,
the commit after a6f6f1ea). In four of the ten rides every command after the ride's first was
accepted behind a queued one, as far as each ride's last log line of 120 steps (the last 0.4 to
0.8 s of each ride has no count): 4792 commands in 80 s, one for every step, each receipt the mod read
saying `applied` on the step after its sample, and no ride ended by a refused or expired command.
In the three of those on the diagnostic build no synchronizer call came between the clock's step
and the tick in any frame, and the runtime counted, in every 120 steps after a ride's first 120,
120 commands accepted behind a pending one and 120 consumed, 11 to 21 ms after the clock's step,
none refused, expired or rejected. The other six rides never used the second place. Not seen in
the game: a refusal or an expiry with two commands pending, a tick that spans two steps, and an
impulse sent behind a queued command (the rides had no hop). The mod's README has the rides
themselves (`bmx-lab/bmx-playable-experimental/README.md`, What to expect).

A command computed from sample epoch **N** targets only native step **N+1**, with the same step
length and time `sample.time + h`. A step still at N waits; a missed N+1 or 100 ms of wall time
expires the command. One matching native call consumes the command before either setter, so a
repeated call or a partial native call can never replay its impulse. The clock is the local
skater's physics-step serial and accumulated step seconds since its current owner, not a global
world clock, and each step's copy is bound to that step's game context, native world and world
state.

`P.receipt(body)` returns the oldest unacknowledged record (outcome `none` when there is none),
which with two commands pending is the first one's and not the latest's.
`P.receipt(body, sequence)` selects that body's retained record; an absent, freed or other body's
sequence returns `nil, why`, and the selector must be the exact string `submit` returned:

```
{outcome="none"|"queued"|"applied"|"partial"|"rejected"|"expired",
 sequence=<string>, requested_serial=<string>, produced_serial=<string>,
 force_attempted=<bool>, torque_attempted=<bool>, retained=<bool>, quarantined=<bool>,
 successor=<measured sample, only when one has been observed>}
```

`applied` means both native setters returned and their owner and clock checks held; it does not
say the step integrated them. `successor` is a later, separately read sample of the same body and
world generation, with serial and time strictly past the step that produced the command. Each
record keeps its **first** such successor. Neither the API nor the tests make up a resulting
motion from the command; the plugin reads what actually happened.

`P.acknowledge(body, receipt.sequence)` frees only the oldest finished record, once; an applied
command also needs its measured successor. Selecting a later record never allows acknowledging out
of order. The same observed body can publish for steps N+1, N+2 and N+3 while earlier records
wait, so a plugin that reads and publishes every step can drive the body at 60 Hz; the ring
applies backpressure when receipts are not drained. A plugin that reads, acknowledges and submits
every tick holds at most two records after each submit, with one command pending or two.

An impulse that expired can be overtaken by a later `impulse_id` and is then refused for good: send
it again under a new, higher one, or drop it.

A partial or uncertain setter fails the body for good. Its record stays selectable even when an
older applied record never got a successor, and quarantine does not make up that missing proof.
Release and unload cancel the pending inbox and keep the earlier outcomes.

`P.release(body)` revokes its commands, clears pending force, torque and velocity, zeroes and reads
back every shape mask, then parks the body keyframed. Closing the VM (an unload, a reload, or a
plugin stopped for an error) releases all of its bodies: every plugin's close asks for that, and
for a VM that never created a body it finds none and touches nothing native. A successful release
means **retained and parked**, not destroyed. Without fresh ownership no old native handle is
touched and the body is quarantined; such a body is not claimed to be stopped. A body parked
cleanly can come back under a new handle for the same VM; see below.

### Collision presets

`collision_preset` is the definition's one optional field: `"world"` or `"camera"`, and no other
string, number or mask. Left out, or `"world"`, the body collides with the static world only (mask
0x101), as it always has. `"camera"` uses the game's camera query filter, 0x40080303: the static
world and whatever the camera treats as solid, traffic vehicles among them, and none of the
categories named for skaters, ragdolls or skateboards. Any other value raises
`collision_preset is "world" or "camera"`.

`"camera"` needs `"world.physics.collide"` as well as `"world.physics"`; without it `create` raises
before it reaches the game or spends the tick's one reuse. `"world"` needs nothing more. A runtime
that has the presets lists them in `P.limits()`, which then returns
`{pending_commands = 2, collision_presets = {"world", "camera"}}`. A runtime without them has no
such field, and one that does not know `"world.physics.collide"` refuses a manifest that declares
it, so a plugin that declares the permission needs that runtime. Checking the list still costs one
call:

```lua
local l = (type(P.limits) == "function") and P.limits() or nil
if l and type(l.collision_presets) == "table" and table.find(l.collision_presets, "camera") then
    definition.collision_preset = "camera"
end
```

With `{reuse = true}` a parked body comes back with the preset the new definition asks for, in
either direction: parking writes mask 0 to every shape, and re-activation writes the preset's mask.
Reuse matches capsules, mass and inertia only; the preset is not compared, so it never causes a
`definition_differs` miss.

What was seen in the game: traffic shapes carry categories 0x40003EF0 (rays from a standing body,
trial t33, 2026-11-15), which share no bit with 0x101 and bits 9 and 30 with the camera filter.
With `"camera"` the BMX mod's bike stopped against the rear of a parked sedan at 4.2 m/s with its
rider on (t37, a hand-patched trial copy of the mod). On an earlier experimental runtime that gave
every owned body that mask, the bike hit the side of a moving bus (t34) and rode a traffic-free
bike lane as before (t35). On the runtime built from f2cb89db, with trial copies of the mod asking
for `"camera"` at every create (t41 to t46, 2026-11-15): the bike rode into a standing traffic car
at about 4 m/s and crashed (t45); in t46 the bike, pedalled 0.83 m toward a vehicle shape in its
rays, stood about 5 s, and from then, with no pedal held by the pad's script for most of it, it
was moved nearly the opposite way with its rider on, at 1.5 to 2.8 m/s for about 5 s and then up to
9.78 m/s, above its pedalled top speed of 7.7 m/s, 33 m in all, while every ray sample the log kept
over those 13 s (27.0 to 40.0 s) found vehicle shapes within 0.6 m (the log cannot say they were
one vehicle); and a car driving into the standing bike still knocked its
rider down (t42), since the rider's collision is the game's. Not known: what else carries the
camera filter's bits 1, 9, 19 and 30 (props, fences, foliage, triggers and other dynamic objects
are all candidates), whether a body pushes traffic about (no trial has shown a car moved by one),
and whether the skater, ragdolls and the skateboard pass through it in the game as the masks say.
The presets are on the runtime branch feature/owned-body-collision-preset (f2cb89db), where they
are tested against a constructed game; 5fa1e060 after it makes `"world.physics.collide"` need
`"world.physics"` in the manifest and rates it red, and has not been run in the game.

### Re-activating a parked body

`create(definition, {reuse = true})` needs `"world.physics.reuse"` as well as `"world.physics"`.
It first looks among the bodies this VM instance parked itself, never another plugin's or another
VM's, so a plugin reloaded since cannot reach them. A body qualifies when it was parked cleanly
in the same world generation it was active in (any tick on which the world is not ready, such as
a level load or the game leaving its playable state, starts a new generation, and every body parked
before it stays parked, still counted against the process's eight, and is never re-activated), was never quarantined or failed by a setter, and
has exactly the requested capsules, mass and inertia, compared bit for bit; position and rotation
may differ. Before writing anything, the service reads the body to prove it is still as `release`
left it: allocated in its generation, keyframed, configured, with no pending force, velocity or
spin, and every shape still its own, unowned, in no category and colliding with nothing. If that
holds, the body is parked again and given its pose, its preset's collisions, dynamic motion and a wake,
the same writes that end a creation; mass, inertia, centre of mass and the shape owner are not set
again. The plugin gets a new handle, and every handle, epoch and receipt of the old one is gone.

When none qualifies, `create` allocates as it would without options, and `miss` says why, from
the caller's own bodies only: `none_parked`, `definition_differs`, `world_changed`, `quarantined`
(which also covers a body barred by an earlier failure) or `parked_body_changed` (the read above
failed, and that body is barred from re-activation for good). Two refusals are fixed codes:

| Code | Meaning |
| --- | --- |
| `body_reuse_pending` | A body that would qualify was parked fewer than two native steps ago, or a skater Follow that held it has not had its receipt acknowledged yet. Nothing was reserved, written or allocated; ask again on a later tick. |
| `body_reactivation_failed` | A write while re-activating did not hold. The body stays retained in quarantine, no handle is returned, and that world allows no more allocation, as after a partial creation. |

A VM may ask to reuse once per tick; a second request that tick returns `nil, "asked to reuse a
native body more than once in one tick"` without reaching the game. Plain `create` never reuses,
so it is how a plugin asks for a new allocation.

### Refusal codes

Five refusals are fixed codes rather than sentences, so a plugin can compare `why` with them and
decide whether to try again: the three below and reuse's two (see
[re-activating a parked body](#re-activating-a-parked-body)). The other refusals of the calls on this page are sentences meant for
logs. `probe_batch` has its own codes in `batch.reason`; see [ray batches](plugin-body-query.md).

| Code | From | Meaning |
| --- | --- | --- |
| `body_preallocation_unavailable` | `create` | The producer setup is still pending, or the local skater, world or 60 Hz step clock cannot be captured now. No slot was reserved and nothing was allocated, so a later `create` may succeed. |
| `body_clock_unavailable` | `submit` | The body's step clock cannot be qualified now: no step in the last 250 ms, the latest step did not publish or was another skater's or world's, the step is not 1/60 s, or the clock was being written at that moment. |
| `body_epoch_expired` | `submit` | The clock is qualified but has moved past the latest sample, or a later `read` or `receipt` published a newer sample than the epoch passed in. Read again and compute from the new sample. |

Neither `submit` refusal assigns a sequence, reserves the inbox or changes a receipt. With a
current epoch, an invalid, repeated or blocked command keeps the mailbox's own refusal.

## Native boundary

ReSkate supports one game build, and every operation's bytes and layout are in
`Engine/Game/Build/20260929/rigid_bodies.h` and `remote_collision.h`. The service compares all of
them before it hooks or calls anything. The hook on the game's body synchronizer calls the
original once, then tries the bounded command consumer, keeping the original's LastError. It is
installed with Detours in a HookBatch, and refuses a synchronizer that is already patched. The
step clock comes from No Bail's physics-step listener (`add_no_bail_step_listener`), which hands
on the published local skater.

Creation and parking run in the qualified local client/TLS phase, as the remote skater collision
proxies (`Extension/Multiplayer/Remote/remote_collision.cpp`) do. That phase and the repeated
ownership checks do not prove a physics-world mutex. The consumer is qualified by the local
skater's body wrappers, the current world and state, the allocation and dynamic bits, body and
shape generations, the configuration, the watched owner chain and the 60 Hz step clock; it is not
a world-wide phase guarantee.

Native callbacks use fixed process-lifetime storage and try-locks only: no Lua, JSON, allocation,
formatting, logging or blocking lock. Eight allocation attempts are kept for the process lifetime,
failed and partial ones included; no slot is given to another owner and no old-world handle is
reused. The eight are shared by every plugin, every reload and every level: once they are used,
`create` refuses until the game restarts, so a mod iterated with hot reload runs out after eight
bodies. Eight native allocations stay the process cap, but a VM that asks for `reuse` can
re-activate its own parked body in the same world instead of spending another. A native destructor
is not known, so running out of slots is an explicit refusal, never a hidden allocation or a fake
deletion. An uncertain constructor result stays quarantined even when the confirmed part can be
parked, and a partial creation or a failed re-activation prohibits another allocation in that
world.

Until a plugin calls `prepare` or `create`, the service's client tick only notes the client phase:
it installs no hook, reads no multiplayer state and calls nothing native.

## What is tested, and what is not

`Engine/Game/World/Test/owned_body_tests.cpp` covers the definitions, the command mailbox and its
receipts, and which definitions count as the same body for reuse.
`Extension/World/Test/owned_body_source_tests.cpp` runs the service itself over a constructed
client, physics world and TLS. For reuse its setters are stand-ins that record each call and write
its effect to the constructed arrays, so it pins which writes a re-activation makes and in what
order, that another owner never gets the body, each rule and read that refuses one, a failure that
blocks the world, the two-step wait and the eight-slot cap. `Extension/Plugins/Test/plugin_tests.cpp`
covers the Lua binding against a constructed game: opaque handles and epochs, bounds, pipelining,
receipts, acknowledgement order, release on close, reload, the reuse options, owner and quota, and
the permission and server refusals.

None of that runs the game. Creation, measured reads, commands produced on the next step, torque,
several compounds, a whole session of control, and the cleanup of an active body during unload, a
world change or a partial failure are checked only against constructed worlds and values.
Re-activation has been run in the game by one mod, a bike
that creates one compound with `reuse` on each mount and releases it on each return: in five
launches, every create made while its body was parked got that body back (5 of 5, no refusal), and
the bike rode on it, fell and was returned again. In a sixth, twelve Mount and Return cycles made one
allocation and eleven re-activations of the same body, with no refusal. Whether the game treats a
body that was dynamic, parked and made dynamic again exactly like a new one has not been measured.
