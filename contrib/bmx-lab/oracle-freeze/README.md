# Native oracle freeze

`bmx_oracle_freeze` is a one-off program. It writes the native BMX reference rows that three plugin
Host tests compared the BMX Lua against into Lua data modules in [`../test-data`](../test-data/README.md),
so the [Luau runner](../luau-runner/README.md) keeps those comparisons after ReSkate stops carrying the
native BMX code (BMX separation plan, step 1). Run it once, from a ReSkate checkout that still has
`Engine/Game/BMX` and `Extension/BMX`, and commit what it writes.

It replays exactly the Host tests' scenarios, copied from `Extension/Plugins/Test/plugin_tests.cpp`
at `cb1c246` (the file is the same at `6a19f97c`):

| Module | Host test | Lines | Rows |
| --- | --- | --- | --- |
| `equipment_reference_rows.lua` | `bmx_lua_equipment_requests_match_the_retained_gesture_rules` | 5012-5057 | 8 scenarios of 20 rows through the retained quick switch, ordinary press and toggle (`bmx_interaction.h`, `equipment_switch.h`) |
| `force_reference_rows.lua` | `bmx_lua_forces_use_actual_modules_and_match_the_portable_kernel` | 5511-5623 | 83 portable chassis kernel steps and 18 coupled-brake projections (`bmx_chassis_control.h`) |
| `spawn_reference_rows.lua` | `bmx_lua_spawn_uses_owned_chassis_and_measured_part_placement` | 8292-8315 | 8 authored frames through the part transforms, with the collision capsules (`bmx_world_transform.h`, `bmx_collision_envelope.h`) |

Before it makes a row, the program finds each replayed block (the code between its `host-block`
comments) in the checkout's `plugin_tests.cpp`, ignoring layout and `//` comments. It refuses when a
block is missing, appears twice or matches only partway through a line, so the copy cannot drift
from the test it stands for. Where it finds them is recorded, so the line numbers above need not
hold in the checkout you freeze from.

It builds the same `dingosdk::Json` values those tests built and sends them through the same
`dump()` and `Json::parse` that `reskate.json.decode` gave the tests' Lua. The modules therefore hold
what the Host compared. A nonfinite number would have reached that Lua as `nil`; it is written as
`nil` too and counted in `provenance.nulls`. Numbers are written in the shortest form that a
correctly rounding `strtod` reads back as the same double. Luau's compiler uses `strtod` for that.

## Provenance

Each module starts with a `provenance` table. Every file hash in it is the SHA-256 of the file as git
stores it, with each CRLF read as LF (`file_hashes` says so), so it is the same on every clone
whatever its `core.autocrlf`. The program refuses a file with a carriage return that does not end a
line. RapidJSON's files are `-text` in `.gitattributes` and are checked byte for byte.

- `source_commit`: the ReSkate commit you pass with `--source-commit`.
- `host_lines`: the first and last line of `plugin_tests.cpp` that the module's block replays, and
  the SHA-256 of those lines.
- `headers`: every repository header the program compiled, found by following quoted includes from
  the five native headers and `Engine/Core/Json/json.h`, each with its SHA-256. `direct = true`
  marks the six it includes itself.
- `sources`: `Engine/Core/Json/json.cpp`, the Host test source `plugin_tests.cpp` and
  `External/manifest.json`, all at `source_commit`.
- `build`: what made the numbers besides the code. `compiler` (`_MSC_FULL_VER` and `_MSC_BUILD`, or
  the clang or GCC version), `configuration` (the CMake configuration, Release in the commands
  below), `standard`, `architecture`, `floating_point` (from `_M_FP_*`), `windows_sdk` (the SDK whose
  static UCRT gave `sin`, `cos`, `atan2` and `strtod`; empty outside a Visual Studio generator) and
  `rapidjson`, the commit `External/manifest.json` pins. The program checks every RapidJSON file
  against the manifest before it runs, and refuses a changed, missing or unlisted one;
  `rapidjson_files` is how many it checked.
- `generator`: `oracle_freeze.cpp` and this folder's `CMakeLists.txt`, named relative to the checkout
  that holds this folder, so no path on anyone's disk is recorded. `in_source_checkout` is false when
  `RESKATE_SOURCE_DIR` named another checkout.
- `json`: for each list, the byte count and SHA-256 of the JSON text the Host test embedded in its
  `main.lua`.
- Counts. Force adds `valid_rows` and `valid_projection_rows`, which decide how many assertions
  `force_tests` makes (section "Expected counts" in `../test-data/README.md`).

To check a frozen module later, use Git Bash, where a pipe keeps the bytes. (Windows PowerShell 5.1
re-encodes what it pipes, so its hashes of piped output are wrong.)

```bash
# headers and sources: each must print the module's sha256 for that path
git cat-file blob <source_commit>:<path> | sha256sum
# host_lines
git cat-file blob <source_commit>:Extension/Plugins/Test/plugin_tests.cpp | sed -n '<first>,<last>p' | sha256sum
# generator: in the checkout that holds this folder, at the commit that added the modules, which
# must commit the generator as it ran
git cat-file blob "$(git log --diff-filter=A --format=%H -- contrib/bmx-lab/test-data/equipment_reference_rows.lua)":<path> | sha256sum
```

## Make the rows

From a Developer PowerShell at the root of the ReSkate checkout. The program hashes the files on
disk, read as git stores them, so first make sure the native headers, the JSON code, the manifest,
RapidJSON and the Host test are unmodified and stored with LF:

```powershell
git status --porcelain -- Engine/Game/BMX Extension/BMX Engine/Core/Json External/rapidjson External/manifest.json Extension/Plugins/Test/plugin_tests.cpp
git ls-files --eol -- Engine/Game/BMX Extension/BMX Engine/Core/Json External/manifest.json Extension/Plugins/Test/plugin_tests.cpp | Select-String -NotMatch '^i/lf '
cmake -S contrib/bmx-lab/oracle-freeze -B build/oracle-freeze -G "Visual Studio 17 2022" -A x64
cmake --build build/oracle-freeze --config Release
build/oracle-freeze/Release/bmx_oracle_freeze.exe --source-commit (git rev-parse HEAD) --out contrib/bmx-lab/test-data
```

The first two commands must print nothing. `RESKATE_SOURCE_DIR` defaults to the checkout this folder
is in; pass `-DRESKATE_SOURCE_DIR=<checkout>` with an absolute path to freeze from another one, for
example a worktree of the tag `bmx-native-final`. (CMake itself resolves a relative path given that
way from the folder you run `cmake` in.) Then run the two `git` commands in that checkout
(`git -C <checkout> ...`) and pass its commit, `--source-commit (git -C <checkout> rev-parse HEAD)`.
The committed rows were made that way, from `cb1c246`, which has no `oracle-freeze/`
([`../test-data/README.md`](../test-data/README.md) has the commands). The program is built `/W4 /WX`.

It refuses, and writes nothing, when any of the three modules already exists. Frozen rows cannot be
made again once the native code is gone, so replacing them has to start with deleting them on
purpose. It also refuses a `--source-commit` that is not a full 40-character commit.

It prints one line per module written and a summary such as
`bmx_oracle_freeze: equipment rows=160, force rows=83 valid=<n> projections=18 valid=<n>, spawn frames=8 (2048 comparisons), nulls=0, headers=22, Host lines 5012-5057 5511-5623 8292-8315, MSVC <version> Release, ...`.
Then run the Luau runner (`../luau-runner/README.md`), whose `bmx_lua.equipment_oracle_tests`,
`bmx_lua.force_oracle_tests` and `bmx_lua.spawn_math_tests` pin the counts in
`../test-data/README.md`.

## After the native code leaves

From separation step 18 on, ReSkate has no `Engine/Game/BMX`, and this program no longer builds from a
current checkout. It stays as the record of how the rows were made, and it still builds against the
tag `bmx-native-final`.
