# A world ray that says what it found: `reskate.world.probe`

`reskate.world.probe(from, to)` needs the `world.raycast` permission. Both arguments are Luau
vectors in world metres; there are no native handles, ignored bodies or entity arguments.

The result is a table with one of three statuses:

| `status` | Meaning | Other fields |
|---|---|---|
| `unavailable` | This call did not establish a valid query result. | none |
| `clear` | The query ran and the segment met no collision. | none |
| `hit` | The query ran and found a valid closest hit. | `position` (vector), `fraction` (0 to 1) |

```lua
local result = reskate.world.probe(from, to)
if result.status == "hit" then
    reskate.log(tostring(result.position) .. " at " .. tostring(result.fraction))
elseif result.status == "unavailable" then
    -- Defer anything that needs real collision evidence.
end
```

There is no normal or surface velocity, and no world epoch, owner, entity, body or native address.
A clear ray does not show that collision for the whole surrounding region has streamed in.

Both positions must be finite and within 100 km of the map centre, and the segment at most 1000 m
long under the default limits; anything else is a Lua error. A degenerate segment (squared length
below 1e-10 m^2) returns `unavailable` without calling the game, but still counts as a query.

Every ray shares the plugin's request budget with `world.raycast`, `world.pick`, `session.raycast`
and [owned-body ray batches](plugin-body-query.md): 64 requests per tick under the default
limits, past which the call is a Lua error. Separately, all of these share a hard limit of 64
actual native casts per tick, failed casts included; once that is spent this call returns
`unavailable` without casting again.

Only a finite hit within the map, with its fraction in [0, 1] and its position on the segment at
that fraction within 25 mm on each axis, is returned. Anything malformed is `unavailable`, never a
clear ray. The 25 mm checks the result's shape; it is not a claim about collision accuracy.

In the game the ray is the park editor's native ray (`probe_local_surface_counted` in
`Extension/Profile/local_profile_objects.cpp`) on the client thread under the profile's native
mutex, with the current client context and world resolved on each call. It makes one native cast,
looks up no owner, ignores nothing and may hit any collision the native query tests.

## The other rays now count their casts

`world.raycast`, `world.pick` and the world-occlusion check of `session.raycast` go through the
same counted ray and the same 64-cast limit. Their return values are unchanged, with two
tightenings: `world.raycast` returns only a hit consistent with its segment, and a `session.raycast`
whose world check could not run (the cast limit spent, or the query unavailable) now returns nil
instead of a player behind an unchecked wall. The park editor's own `cast_surface` also refuses a
native result with a malformed fraction instead of skipping it.

## Tests

`plugins_distinguish_clear_unavailable_and_hit_world_probes` in the plugin tests covers the
permission, the three statuses, malformed hits, bad arguments and the shared budgets against a
constructed game. `Extension/Objects/ParkEditor/Test/surface_probe_tests.cpp` covers the native
ray's result handling, release of its native allocation, the park editor's exclusions and the
counted cast over constructed results. Neither runs the game's ray.
