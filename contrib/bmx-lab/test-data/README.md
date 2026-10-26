# Frozen native oracle rows

Lua data modules holding the native BMX reference rows that three plugin Host tests compared the BMX
Lua against. The [Luau runner](../luau-runner/README.md) stages them into the packages of its oracle
suites, so those comparisons go on after ReSkate no longer carries `Engine/Game/BMX` and
`Extension/BMX` (BMX separation plan, step 1).

The three modules below are written once by [`../oracle-freeze`](../oracle-freeze/README.md) and
committed beside this file, in the same commit as the generator that wrote them. If one is missing,
configuring the runner warns, and `bmx_lua.stage_equipment_oracle`, `bmx_lua.stage_force_oracle` or
`bmx_lua.stage_spawn_math` fails, naming the missing file.

The generator and the native code it replays were in two checkouts. The source commit `cb1c246`
(the tag `bmx-native-final`) has no `oracle-freeze/`, so the generator was built from the checkout
that holds this folder and pointed at a checkout of `cb1c246` with `RESKATE_SOURCE_DIR`, as
[`../oracle-freeze/README.md`](../oracle-freeze/README.md) describes. Each module records this as
`generator.in_source_checkout = false`. To make them that way, from a Developer PowerShell at the
root of the checkout that holds this folder, with `$source` the absolute path of a checkout at the
source commit, which must still have the native code and no local changes to it:

```powershell
$source = "C:/src/reskate-native-final"
git -C $source status --porcelain -- Engine/Game/BMX Extension/BMX Engine/Core/Json External/rapidjson External/manifest.json Extension/Plugins/Test/plugin_tests.cpp
git -C $source ls-files --eol -- Engine/Game/BMX Extension/BMX Engine/Core/Json External/manifest.json Extension/Plugins/Test/plugin_tests.cpp | Select-String -NotMatch '^i/lf '
cmake -S contrib/bmx-lab/oracle-freeze -B build/oracle-freeze -G "Visual Studio 17 2022" -A x64 "-DRESKATE_SOURCE_DIR=$source"
cmake --build build/oracle-freeze --config Release
build/oracle-freeze/Release/bmx_oracle_freeze.exe --source-commit (git -C $source rev-parse HEAD) --out contrib/bmx-lab/test-data
```

The two `git` commands check the source checkout and must print nothing, and `--source-commit` is
that checkout's commit, not this one's. In a checkout that holds both the generator and the native
code, `RESKATE_SOURCE_DIR` can keep its default and every command runs in that one checkout; the
modules then record `in_source_checkout = true` and that checkout's commit. Then run the runner: the
oracle suites pin the counts in the table below.

## Why here

This folder is the mod's own test data, outside `../bmx-plugin`, the folder that ships. No plugin
module requires these rows, the shipped `main.lua` never loads them and packaging never sees them.
Only the runner reads them, and only through its staged package copies. When the lab becomes the mod's
own repository, this folder is that repository's `test-data/` (separation plan, section 5.1), so it
moves without a rename. In `../bmx-plugin/plugin` the rows would ship with every install although no
plugin code reads them.

## What is here

| Module | Host test (`Extension/Plugins/Test/plugin_tests.cpp` at `cb1c246`) | Runner suite |
| --- | --- | --- |
| `equipment_reference_rows.lua` | `bmx_lua_equipment_requests_match_the_retained_gesture_rules`, rows built at 5012-5057 | `equipment_oracle_tests`: `equipment_tests.run(reference)` |
| `force_reference_rows.lua` | `bmx_lua_forces_use_actual_modules_and_match_the_portable_kernel`, rows built at 5511-5623 | `force_oracle_tests`: `force_tests.run(reference, projections)` |
| `spawn_reference_rows.lua` | `bmx_lua_spawn_uses_owned_chassis_and_measured_part_placement`, rows built at 8292-8315 | `spawn_math_tests` |

Each returns `{provenance = {...}, reference = {...}}`; the force module also has `projections`. The
rows are the values the Host test's Lua received from `reskate.json.decode`, one table per row, with
the same field names. `provenance` names the ReSkate commit and where in `plugin_tests.cpp` the
generator found the code it replayed. It holds the SHA-256, as git stores each file, of those lines,
of every header the generator compiled, of `json.cpp`, `plugin_tests.cpp`, `External/manifest.json`
and the generator's own files, and of the JSON text each Host test embedded. It also records the
compiler, configuration and RapidJSON commit that made the numbers.
[`../oracle-freeze/README.md`](../oracle-freeze/README.md) explains each field and how to check a
hash against the commit.

Do not edit these modules by hand. Once the native code is gone they cannot be made again, and the
generator refuses to overwrite them.

## Expected counts

The runner's counts must equal the Host's, from the receipt
`E:\RESKATE DEV\park-diagnostic-normal-20261025T065911109Z\ctest.stdout.log` (2026-10-25 06:59Z) that
`../bmx-plugin/README.md` and `../RUNBOOK.md` cite. `luau-runner/CMakeLists.txt` pins them: each
suite's test passes only when its count line is exactly the one below.

| Suite | Cases | Assertions | Comparisons | Where the count comes from |
| --- | --- | --- | --- | --- |
| `equipment_oracle_tests` | 8 | 1,269 | 160 | `equipment_tests` alone makes 7 cases and 309 assertions; the rows add one case and 6 assertions for each of the 8 x 20 rows (960). No branch depends on the data. |
| `force_oracle_tests` | 25 | 2,618 | 83, and 18 projections | `force_tests` alone makes 23 cases and 217. The rows add 25 assertions per kernel step (2,075), 2 more per valid step, 2 per projection (36), 6 more per valid projection, and 38 fixed checks: 2,366 + 2 x `valid_rows` + 6 x `valid_projection_rows`. The receipt's 2,618 needs `valid_rows` + 3 x `valid_projection_rows` = 126. Replaying the Host's inputs through the Lua kernel, whose validity the Host test proved equal to the C++, gives 81 and 15. The generator records both in `provenance`. |
| `spawn_math_tests` | 9 | 2,340 | 2,048 | 8 frames x 8 parts x 16 slots, against the C++ and through the centre of mass. The Host counted only the 2,048 comparisons; its other checks were bare asserts, here counted: 292 per frame and 4 refusal and total checks. |

The suites themselves keep the Host tests' own acceptance: 8 cases, more than 1,000 assertions and 160
comparisons; 25 cases, more than 1,800 assertions, 83 comparisons and 18 projections; exactly 2,048
comparisons. The pins add the exact receipt counts on top.
