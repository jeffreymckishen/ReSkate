# Owned physics in multiplayer

`reskate.world.physics` creates and commands native bodies owned by the calling
plugin VM in the local client's physics world. The `world.physics` permission
permits this service offline. Multiplayer use additionally requires the explicit
`world.physics.multiplayer` permission and its user approval:

```json
{
  "api": 1,
  "entry": "plugin/main.lua",
  "permissions": ["world.physics", "world.physics.multiplayer"]
}
```

The additional permission permits the plugin's own local bodies in a stable,
real ReSkate multiplayer session. It grants no remote body or remote skater
ownership, networking API, native memory access or authority in an EA online
session. Bodies remain local; this permission does not replicate them to other
players.

## Existing calls and ownership

Lua call signatures are unchanged. `reskate.world.physics.prepare()` and every
form of `reskate.world.physics.create(...)` forward the calling VM's approved
multiplayer consent to the body service. A plugin supplies no session token,
player identity or target selector. A manifest without the additional permission
keeps the offline-only behavior, even if another plugin has it.

Preparation installs the general producer machinery; it creates no body and
reserves no future allocation. A refused create queues no body request. The
plugin must make a separate explicit call when the service is ready. Consent
does not remove the existing definition checks, per-tick bounds, opaque-handle
ownership, allocation limits or parked-body reuse requirements.

Following a body still needs `world.physics.follow` and any permissions required
by the chosen Follow lifetime. Multiplayer consent extends where the owned
body may operate; Follow continues to select only the local actor through the
runtime's own actor observations. `lifetime="session_renewable"` describes a
rolling Follow lease and grants no multiplayer consent.

## Session boundaries

Admission depends on the runtime's trusted current session and world facts.
Copied plugin session tables, a previous successful call or the permission
alone cannot establish a stable session. Missing, transitional or inconsistent
facts refuse new body work and stop continued authority.
Every allocation made with the additional permission, including one made
offline before joining, requires the exact native transition observer to be
installed. Sampled loading observations alone cannot detect a complete unload
and reload between two client ticks. The original offline-only permission
keeps its existing prerequisites.

Joining, leaving or replacing a multiplayer session, travel, and world changes
invalidate the old admission. They stop continued body/Follow use rather than
carrying an old handle into the next session or world. A plugin must retain its
existing cleanup handles, use the ordinary stop/read/acknowledge paths, and
obtain fresh admission before creating another body. A successful stop request
still does not prove native callbacks have drained or cleanup has completed.

These rules apply even when the same plugin VM remains loaded and a later
session is again eligible. No session recovery revives an old Follow receipt.

Motion revocation and native-world retirement are separate facts. If the exact
old native allocation is still proven current, an already consented body's
requested cleanup may clear its forces and collision masks and park it after
the dependent native calls have drained. This cleanup path grants no sample,
force command, renewal, replacement Follow or reuse authority. A real native
world boundary or accepted reload advances a separate internal fence before
the reload may start, including when native addresses later recur. Cancelling
an accepted reload cannot restore the previous allocation's cleanup authority.
The central local native load dispatch and stock level-exit hook advance that
same fence before their native handlers, including when logging is contended.
If the old allocation can no longer be proven, its
cleanup remains retained or quarantined; a new session is not a cleanup proof.

## Qualification

Permission and constructed Host/service tests can verify consent forwarding,
default denial and lifecycle decisions. They do not qualify the native callback
ABI, multiplayer collision behavior, remote presentation or repeated in-game
join/leave/travel cleanup. Those require separate bounded in-game validation
before a runtime release is qualified.
