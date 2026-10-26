# BMX Lua suite runner

Runs every pure Lua suite of the BMX plugin (`../bmx-plugin/plugin/*_tests.lua` and `tests.lua`) as
its own CTest, on the vendored Luau alone, plus the composed suites in [`suites/`](suites), which put
plugin modules together with the frozen native reference rows in [`../test-data`](../test-data/README.md),
with counting fake services in place of the Host, or with a lab folder's own modules.
It compiles the same five Luau parts as `cmake/Dependencies.cmake` (Common, Ast, Bytecode, Compiler,
VM) into its own build tree, builds no SDK target and reads no shared build output, so it works while
the main tree is mid-build. The runner itself is built `/W4 /WX` (`-Wall -Wextra -Wpedantic -Werror`
elsewhere); the vendored sources keep their usual warning level.

## Build and run

From a Developer PowerShell at the repository root:

```powershell
cmake -S contrib/bmx-lab/luau-runner -B build/luau-runner -G "Visual Studio 17 2022" -A x64
cmake --build build/luau-runner --config Release --parallel 2
ctest --test-dir build/luau-runner -C Release --output-on-failure
```

`ctest -V` shows each suite's counts. One suite: `ctest --test-dir build/luau-runner -C Release -R
bmx_lua.force_tests -V`, or run the executable directly:

```powershell
build/luau-runner/Release/bmx_luau_tests.exe contrib/bmx-lab/bmx-plugin/plugin force_tests
```

It prints `bmx_luau_tests: module=<suite> cases=<n> assertions=<n>`, then any other number or boolean
the suite's `run()` returned (`comparisons=0`, `native_actions=0` and so on), sorted by name. It exits
nonzero, with the message and Lua stack, on a load, compile or assertion failure, or when `run()` does
not return whole, positive `cases` and `assertions` counts. The executable judges nothing else in that
line; the count pins below are CTest's.

ReSkate's root build never includes the runner. Separation step 9 retired the lab harness
(`contrib/bmx-lab/CMakeLists.txt`) that could also build it with `-DRESKATE_BMX_LUAU_RUNNER=ON`; that
harness is still in the tag `bmx-native-final` ([lab README](../README.md#build-and-fixtures)).

## Build from another checkout

Everything the runner reads is a cache path, so it builds from any ReSkate checkout and from the
mod's own repository. Each defaults to this checkout's folder. Pass absolute paths. A relative path
given as `-D<name>=<path>` is made absolute by CMake itself, from the folder you run `cmake` in, before
the runner sees it; only a value that reaches the runner still relative (`-D<name>:PATH=<path>`, for
one) is taken from this folder.

| Cache variable | Default | What it must hold |
| --- | --- | --- |
| `RESKATE_SOURCE_DIR` | `../../..` (this checkout) | `External/luau` and `External/manifest.json`. That is all the runner takes from ReSkate. |
| `BMX_PLUGIN_DIR` | `../bmx-plugin` | `reskate-plugin.json` and the `plugin/` modules the suites test |
| `BMX_TEST_DATA_DIR` | `../test-data` | the frozen oracle rows ([`../test-data`](../test-data/README.md)) |
| `BMX_LAB_DIR` | `..` | the lab trials and observers, `equipment-interruption-trial` and `stationary-anchor-observer` among them |

Configuring fails, and says which variable to pass, when a folder is missing or lacks what it must
hold. Before anything is compiled it checks `External/luau` against `External/manifest.json`: every
file listed for `luau` must have its SHA-256 (or its declared local patch hash), and every file in
the five compiled parts must be listed. Any difference fails configuring with the list of missing,
changed and unlisted files, so the suites never run on a Luau other than the one the Host vendors.
The manifest and the listed files are configure dependencies, so a later edit is checked again on the
next build. For example, from the mod's own repository:

```powershell
cmake -S luau-runner -B build/runner -G "Visual Studio 17 2022" -A x64 `
    -DRESKATE_SOURCE_DIR=C:/src/reskate -DBMX_PLUGIN_DIR=C:/src/reskate-bmx/mod -DBMX_LAB_DIR=C:/src/reskate-bmx/lab
cmake --build build/runner --config Release --parallel 2
ctest --test-dir build/runner -C Release --output-on-failure
```

## Suites

The suite list is a `CONFIGURE_DEPENDS` glob, so a new `*_tests.lua` is registered as
`bmx_lua.<name>` on the next build without editing anything here. Each suite must return a table whose
`run()` needs no arguments. The suites that take optional reference rows (`equipment_tests`,
`force_tests`) run here without them, and again with the frozen rows as composed suites (below).

`ride_runtime_tests` requires `ride_runtime_qualified_fixture`, which must never ship in the plugin.
Before every run that needs it, the `bmx_lua.stage_qualified_ride` fixture copies the plugin's
modules byte for byte into `build/luau-runner/qualified-plugin/` and writes the fixture there as
`ride_runtime.lua` with its single `local ACTIVATION_QUALIFIED = false` flipped to `true`, as
`Extension/Plugins/Test/bmx_contact_runtime_host_fixture.inc` does in memory. It refuses if that
literal is missing or appears twice, or if the fixture already exists in the plugin. The same copy also
holds `contact_runtime_category_qualified_fixture.lua` and, when the plugin has `mounted_pose.lua`,
`mounted_pose_qualified_fixture.lua`, each its module with its one gate flipped and each refused in the
plugin. Any suite that mentions a fixture, `./ride_runtime_tests` or `./ride_runtime_join_tests` runs
against that copy; the others run against the plugin folder itself. The production gates (`ACTIVATION_QUALIFIED`,
`RIDE_COMPOSITION_QUALIFIED`) are never changed in the source.

## Composed suites and packages

A composed suite lives in `suites/` and needs modules from more than one folder: plugin modules and
frozen rows, for example. Each runs against a package of its own. Before every run that needs it,
`bmx_lua.stage_<package>` copies exactly the modules `CMakeLists.txt` names for that package
(`bmx_luau_package`), byte for byte, into `build/luau-runner/packages/<package>/`, the way the Host
test the suite replaces assembled its package. Nothing else is in the copy, so a module the package
leaves out cannot be required. Two modules with one name are refused, so neither data nor a runner
module can shadow a plugin module. The copy is owned like the qualified Ride copy, through a
`.bmx-runner-package-files-v1` manifest. Configuring fails when a `suites/*_tests.lua` belongs to no
package, so a composed suite cannot pass by never running. Nothing in `suites/` or `../test-data`
enters the plugin.

| Package | Suite | Replaces | Expected counts |
| --- | --- | --- | --- |
| `equipment-oracle` | `equipment_oracle_tests` | `bmx_lua_equipment_requests_match_the_retained_gesture_rules` | 8 cases, 1,269 assertions, 160 comparisons |
| `force-oracle` | `force_oracle_tests` | `bmx_lua_forces_use_actual_modules_and_match_the_portable_kernel` | 25 cases, 2,618 assertions, 83 comparisons, 18 projections |
| `spawn-math` | `spawn_math_tests` | the "bike-visual-math" package of `bmx_lua_spawn_uses_owned_chassis_and_measured_part_placement` | 9 cases, 2,340 assertions, 2,048 comparisons |
| `first-ride-import` | `first_ride_import_tests` | `bmx_lua_first_ride_imports_stay_inert` | 3 cases, 117 assertions |
| `bike-facade` | `bike_facade_tests` | `bmx_lua_public_bike_facade_denies_mount_before_service_access` | 4 cases, 15 assertions |
| `menu-stock-switch` | `menu_stock_switch_tests` | `bmx_lua_menu_switches_explicit_slots_and_retains_cleanup_duty` | 8 cases, 68 assertions |
| `spawn-preflight` | `spawn_preflight_tests` | the seven bounded preflight scenarios and the five spawn scenarios (1-3, 11, 12) of `bmx_lua_spawn_uses_owned_chassis_and_measured_part_placement` that end with no body | 12 cases, 2,769 assertions |
| `spawn-body` | `spawn_body_tests` | the eight spawn scenarios (0, 4-10) of the same test that create, read, move and release an owned body | 8 cases, 354 assertions |
| `equipment-interruption` | `equipment_interruption_tests` | `equipment_interruption_fixture_keeps_effects_one_shot` (the trial's own `fixture_tests`) | 13 cases, 1,542 assertions, as the Host's |
| `runner-json` | `runner_json_tests` | none: checks `runner_json` against the Host's JSON text and refusals | 3 cases, 38 assertions |
| `stationary-anchor-observer` | `sampler_tests` | none: the observer's own suite, which neither the Host nor the runner ran before | 46 cases, 104 assertions |

The rows the first three need are frozen once by [`../oracle-freeze`](../oracle-freeze/README.md);
until they are, configuring warns and each of their staging tests fails, naming the missing file.
Those suites keep each Host test's own acceptance (case, comparison and projection counts, and more
than 1,000 or 1,800 assertions), and their counts are pinned (below);
[`../test-data/README.md`](../test-data/README.md) says where the expected counts come from. The
counts of the later rows are what each suite makes when it passes, as measured on a hand-staged copy
of the package. Of those the interruption suite's and the two spawn suites' are pinned: the
interruption suite's is the receipt's, and the spawn suites' are their own, since the Host counted
only the spawn test's comparisons. The other Host tests counted nothing, and `sampler_tests` had no
Host test.

`menu_stock_switch_tests`, `spawn_preflight_tests` and `spawn_body_tests` run against
`suites/fake_host.lua`, a reskate-shaped services table that answers the way those Host tests' fake
game answered, behind the Host's permission refusals and return shapes, and counts every call;
`first_ride_import_tests` and `bike_facade_tests` build the services their Host tests gave. The fake's
owned body follows `FakeGame`'s: `world.physics.create` reads the definition as
`plugin_api_physics.cpp` does, refuses once eight bodies are held (released ones count, as there) or
with the scripted refusal, and otherwise holds a body whose first sample is the definition, as
floats, at epoch serial 100, time 3 s and 1/60 s steps. `read` returns `push_sample`'s table with a
fresh opaque epoch and refuses a released body; `release` marks it released, or gives the scripted
refusal. A suite moves the body by changing its sample, as the Host test did, and
`release_all_bodies` does what closing the VM does to bodies. `entities.set` keeps each part's matrix
as the game's 16 floats. `menu-stock-switch` stages the whole plugin, as the Host test
packaged it, and hands its services to `bike_runtime.new`, the owner `main.lua` builds; the suite does
what `main.lua`'s tick handler and page do. Its eight scenarios share one VM and module cache, where
the Host built a fresh Host and VM for each. Module-level state (`bike_runtime.lua`'s cached
`Admission` and `vm_attempt_used`, `bike_runtime_core.lua`'s `vm_attempt_used`) and the loaded modules
therefore carry from one scenario to the next. Only mounting sets either `vm_attempt_used`, and the
stock path never mounts, but only scenario 0 goes through the cold `require` of `bike_admission` and
the stock modules. `bike-facade` stages `bike_runtime.lua` alone, as the Host test packaged it.
`suites/runner_json.lua` stands in for `reskate.json` and for the round trip `reskate.storage` makes.
Configuring fails when a lab folder's own `<folder>/plugin/*_tests.lua` (the plugin's aside) is in no
package, so the interruption trial's suite, which once ran only in the Host, and the observer's, which
ran nowhere, cannot drop out again.

## Count pins

The executable judges only that the counts are positive. CTest pins the counts the Host checked, so
they outlive the Host tests that separation step 6 removes. `bmx_luau_pin` in `CMakeLists.txt`
gives a test a `PASS_REGULAR_EXPRESSION` for its whole count line, up to the line break, and a
`FAIL_REGULAR_EXPRESSION` for `bmx_luau_tests failed` (CTest ignores the exit code of a test with a
pass expression). Configuring fails if a pinned suite is not registered.

| Test | Pinned line | Why |
| --- | --- | --- |
| `bmx_lua.equipment_oracle_tests` | `cases=8 assertions=1269 comparisons=160 native_actions=0` | the Host receipt of 2026-10-25 06:59Z |
| `bmx_lua.force_oracle_tests` | `cases=25 assertions=2618 comparisons=83 native_actions=0 projections=18` | the receipt |
| `bmx_lua.spawn_math_tests` | `cases=9 assertions=2340 comparisons=2048 native_actions=0` | the receipt's 2,048 comparisons; 2,340 counts the Host's bare asserts too (`../test-data/README.md`) |
| `bmx_lua.equipment_interruption_tests` | `cases=13 assertions=1542 native_actions=0` | the receipt |
| `bmx_lua.spawn_preflight_tests` | `cases=12 assertions=2769 native_actions=0` | its own count when ported: the Host counted only the spawn test's comparisons |
| `bmx_lua.spawn_body_tests` | `cases=8 assertions=354 native_actions=0` | the same |
| `bmx_lua.tests` | `cases=12 assertions=1216 native_actions=0` | asserted exactly, `plugin_tests.cpp:4911` |
| `bmx_lua.equipment_runtime_tests` | `cases=13 assertions=260 native_actions=0` | asserted exactly, `:5140-5144` |
| `bmx_lua.bike_runtime_core_persist_tests` | `cases=17 assertions=185 native_actions=0` | asserted exactly, `:5193-5198` |
| `bmx_lua.runtime_progress_fault_tests` | `cases=1 assertions=12 native_actions=0` | asserted exactly, `:5206` |
| `bmx_lua.ride_runtime_tests` | `cases=48 assertions=128` | asserted exactly, `bmx_contact_runtime_host_fixture.inc:56` |
| `bmx_lua.equipment_transition_tests` | at least 10 cases and 100 assertions, `native_actions=0` | the Host's bounds, `:5099` (the receipt had 32 / 2,538) |
| `bmx_lua.recovery_tests` | at least 8 cases and 100 assertions, `native_actions=0` | the Host's bounds, `:5416` (the receipt had 18 / 379) |
| `bmx_lua.trick_tests` | 16 cases, more than 300 assertions, `native_actions=0` | the Host's bounds, `:5469` |

The four composed suites whose Host test the receipt counted pin the receipt's counts, so a pass
shows they equal the Host's run. The two spawn suites pin the counts they made when they were ported,
one case per Host scenario, so a scenario or check that goes missing fails. The plain plugin suites
pin what their Host test asserted, exact or bounded, and nothing stricter. A suite that adds or drops
an assertion on purpose updates its pin in the same change.

## What still needs the real Host

These checks were made by the plugin Host tests above and are not made here. The general Mods-folder
test of separation step 5 loads the mod itself through the real Host; the rest needs a Host test of
its own or the game.

- **The Host's API itself.** Every suite here calls a fake or no API. That `reskate.input` really has
  the ten lease and capture functions, that the real permission check refuses without
  `input.control`, `input.lease` or `input.capture`, and that the Host's entity, pulse, storage and
  JSON functions behave as `fake_host` and `runner_json` model them is the Host's own test suite's to
  prove. Their texts were copied from `Extension/Plugins/plugin_api*.cpp` at `cb1c246` and can drift.
  `world.physics.create` reads a definition as `plugin_api_physics.cpp` and `owned_body::valid` do,
  raising as they raise, and counts only the calls that pass, as `FakeGame::body_create` did. It
  checks the numbers as doubles where the Host first rounds them to floats, so a definition exactly
  at a bound could be judged differently. The two spawn suites check that every definition the Lua
  sent passed. The owned body behind `create`, `read` and `release` is `FakeGame`'s, not the SDK's
  owned-body runtime: its sample changes only when a suite changes it, and it has no commands,
  receipts, probes, follow or quarantine.
- **The plugin's manifest and package.** The real permission list, `check_package_files`, the 50 ms
  call and 2 ms tick limits, and loading `main.lua` and the two trial entries through the Host. Step 5
  covers the plugin's own entry. Given a Mods folder that also holds the two trial folders, packaged
  as their READMEs say, it covers the trial entries only for loading, ticking, opening their pages
  once and unloading. What the Host tests checked beyond that still needs a Host test of its own or
  the game: the interruption trial's page title, its inert menu ticks and its untouched storage, and
  the spawn trial's page action and storage receipts (below).
- **Require aliases and cold imports.** The first-ride fixture also checked that `lease_identity.lua`,
  `lease_source`, `./ride_input_mapping.lua` and `ride_input` resolve to one module in the Host, that
  each of six cold imports fits one tick, and that import, construction and sixty idle ticks reach no
  Game or world callback beyond an empty plugin's. The runner refuses those require forms by design
  and has no Game, so only construction is checked here.
- **SDK cleanup on unload.** VM release-all ran six cleanup callbacks, matched an empty plugin's, and
  kept an unresolved pulse's report duty (orphaned and quarantined, claim not released). Here only
  the Lua side is checked: one cancel, no acknowledgement, the receipt still owed. Storage reached
  disk on VM shutdown in the Host; here it is read back from the fake.
- **Real JSON bytes.** The interruption fixture's 50,000-byte bounds were measured with the Host's
  encoder. `runner_json` writes the same text in nearly every case, but not provably byte for byte.
- **The spawn trial's own entry.** The eight spawn scenarios that hold an owned body (0 and 4-10) run
  here now, in `spawn_body_tests`, with the Host's assertions: visuals following the measured centre
  of mass, epochs above 2^53, a moved pose in an unchanged epoch refused, an unknown release, release
  on unload, the stalled-observation watchdog and the creation after a readiness retry. Where the
  Host ran the test plugin's console commands or unloaded it, the suite calls what those commands and
  its unload handler called, then releases the bodies as closing the VM does. Scenario 11
  clears its scripted refusal before the explicit retry, as the Host did (`plugin_tests.cpp:8162` at
  `cb1c246`), so a retry the Lua wrongly allowed would create a body. The two scenarios that run the
  spawn trial's `main.lua` and page are not ported, because the runner cannot run an entry: Arm from
  the page while the menu is open, one body once it closes, release when it reopens, and the storage
  receipts read after the VM's shutdown (the measured receipt, the API breadcrumbs, and the create,
  read and release result records); and, after an opaque creation refusal, a receipt with the refusal
  and no body or release. Step 5's test loads, ticks, pages and unloads that entry but checks none of
  this, so it is checked only by the Host test until step 6 removes it, and then only in the game.
- **Fresh VMs.** The Host built a Host and VM for each menu scenario; the runner runs all eight in
  one (above).
- **The denied wipeout.** The Host checked that a plugin without `skater.control` cannot reach
  `Game::wipeout`. That is an SDK permission check, not the mod's.

## What it is not

This is **not the ReSkate plugin Host** and stands in for none of its checks. Modules are compiled
from text with optimization and debug level 1 and the standard libraries sandboxed, as in
`Extension/Plugins/plugin_vm.cpp`, but there is no `reskate` API, no manifest or permission, no call
or tick time limit, no multiplayer and no game. Every gameplay boundary a suite touches is a fixture
the suite constructs itself, so a pass here is not in-game evidence.

Differences from the Host, each stricter:

- `require` accepts only `./name`, a `.lua` file directly in the one folder the runner was given,
  in its exact case. No `.luau`, subfolders, `..` or bare names.
- Globals are read-only for modules too (the Host's script thread lets a chunk set its own), and a
  module that returns `nil` is refused instead of being kept as `true`.

`bmx_lua_runner.*` tests check these boundaries: the self-test confirms refused `require` forms, a
module kept once, read-only globals and libraries and no `reskate`, and three more confirm that a bad
suite name, a module without `run()` and a missing suite are refused with their reasons. The plugin
folder is never written; `--stage-qualified-ride` and `--stage-package` write `.lua` files and an
explicit owned-file manifest into a separate copy folder. Fresh or empty destinations are accepted.
Reruns require the copy's manifest (`.bmx-qualified-ride-files-v1` or `.bmx-runner-package-files-v1`)
and its exact declared file set; unexpected files, subfolders, source/destination aliases and reparse
paths are refused before mutation. A legacy fixture filename alone proves no ownership, so old copies
without a manifest are refused: choose a fresh destination.

Five more `bmx_lua_runner.*` tests check staging itself through `--stage-regression <case>
<scratch-folder>`. Each case builds a two-module stand-in plugin (one module with CRLF line endings,
plus a non-Lua note) and its destinations in `build/luau-runner/stage-regression-<case>/`, so it
neither reads nor writes the real plugin. A case refuses to run if its folder already exists, so it
never removes anything an earlier run left; the `bmx_lua_runner.stage_regression_reset` setup test
clears the case folders first.

- `stage_refuses_unrelated_destination`: a destination holding someone's `unrelated.lua` is refused
  and keeps every byte, whether the file is alone, beside a file named like the fixture (the old
  filename heuristic took that as ownership and deleted every direct `.lua` file), or dropped into a
  real earlier copy whose manifest does not list it.
- `stage_refuses_planted_fixture`: a source with `ride_runtime_qualified_fixture.lua` planted in it is
  refused before any copy folder exists, and the same stand-in without the plant stages. A planted
  `mounted_pose_qualified_fixture.lua` is refused the same way, a stand-in `mounted_pose.lua` stages
  its fixture with only the gate flipped, and one with the gate twice is refused.
- `stage_writes_exact_manifest`: a fresh stage holds exactly the stand-in's `.lua` modules byte for
  byte, the fixture with only its gate flipped and a manifest naming exactly those three files. A
  rerun leaves the copy identical, and a module dropped from the source leaves the copy and its
  manifest on the next stage.
- `stage_writes_category_manifest`: a stand-in with a `contact_runtime.lua` also gets the qualified
  Contact copy with only its category-lane literal flipped, listed in the manifest; a gate that is
  missing or doubled, or a planted Contact fixture, is refused.
- `stage_package_takes_exactly_its_modules`: two package modules with one name, a file that is not a
  module, a missing module, a generated Ride fixture and a copy inside a module's folder are each
  refused with nothing created. A valid two-folder package holds exactly its modules and their
  manifest, a rerun leaves it identical, and a file someone drops into it is refused.
