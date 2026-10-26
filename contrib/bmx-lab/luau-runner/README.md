# BMX Lua suite runner

Runs every pure Lua suite of the BMX plugin (`../bmx-plugin/plugin/*_tests.lua` and `tests.lua`) as
its own CTest, on the vendored Luau alone, plus the composed suites in [`suites/`](suites), which put
plugin modules together with the frozen native reference rows in [`../test-data`](../test-data/README.md).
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

The same project can be built inside the BMX development harness with
`cmake -S contrib/bmx-lab -B <dir> -DRESKATE_BMX_LUAU_RUNNER=ON`. The option is off by default, and
the root build never includes either.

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
literal is missing or appears twice, or if the fixture already exists in the plugin. Any suite that
mentions the fixture, `./ride_runtime_tests` or `./ride_runtime_join_tests` runs against that copy;
the others run against the plugin folder itself. The production gates (`ACTIVATION_QUALIFIED`,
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

The rows those three need are frozen once by [`../oracle-freeze`](../oracle-freeze/README.md); until
they are, configuring warns and each of the three staging tests fails, naming the missing file. The
suites keep each Host test's own acceptance (case, comparison and projection counts, and more than
1,000 or 1,800 assertions), and their counts are pinned (below);
[`../test-data/README.md`](../test-data/README.md) says where the expected counts come from.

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

They pin the receipt's counts, so a pass shows the composed suites equal the Host's run. A suite that
adds or drops an assertion on purpose updates its pin in the same change.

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
  refused before any copy folder exists, and the same stand-in without the plant stages.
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
