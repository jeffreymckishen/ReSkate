# Local BMX package preparation

The player receives our mod, attributed bike, prepared geometry/textures and our setup EXE/script. They need
neither Python nor Git. Setup reads the supported player's game and an existing local native FPV donor, or
retrieves that exact historical donor from its verified official upstream URL into local temporary storage.
No donor ZIP, copied native mesh header, shader depot, game DLL or generated native pack enters our release.

This is packaging work in progress. Current source admission remains closed. A working setup candidate does
not qualify the required runtime/API, native identities or riding. Do not publish it as a playable release yet.

## Inputs and provenance

- Exactly Skate build 20260929. The native builder and setup check `Skate.exe`, `steam_api64.dll` and the native
  `Data/layout.toc` changelist against `Engine/Game/Build/supported_build.h`. A supported executable beside newer
  data is refused. The builder reads the player's archives and uses the player's own Oodle DLL locally.
- The lightened model/atlas in `bmx-playable-experimental/bike`, with `bike-data.json` and `CREDITS.md`.
  The player does not need BMX Streets or another model download.
- Historical native FPV donor SHA-256 `d79b054e94265e892fa6318870e0e6d9bee1dd16cd112659b9797426d872dd49`.
  [The pinned official upstream file](https://raw.githubusercontent.com/Dingo-Shenanigans/ReSkate/0dcbcb3a89dbda262dec9143c38e55371087dfdd/assets/builtin/fpv_drone.zip)
  is 6,037,463 bytes and contains exactly the five expected files. GitHub's contents API confirms Git blob
  `0086a6eee5589c9f98086791168b2f6bc707042b`. All three official `neekgate/FPV_Drone` Thunderstore packages were
  inventoried and contain only the Lua plugin/OSD/docs; none supplies this native donor. Do not substitute them.
- Our compiled `dingosdk_bmx_native_pack_builder.exe`. It links static ReSkate archive/format libraries, existing
  vendored compression libraries and Windows bcrypt, using the static MSVC runtime. Inspect the actual EXE's
  dependency list before shipping; its source and linked-library license notices accompany it.
- Python with the already used NumPy/Pillow is a **build-machine prerequisite only**. No new library is added.

The 44-byte `BMXR` v1 recipe records only version, vertex/face counts, owned geometry byte count and six bounds
measurements. Its `.geom`/`.tri` files contain our model data. `.info`/`.pixels` contain its encoded atlas and a
flat normal. The player builder reconstructs the copied native header from their local donor and the recipe,
then applies the same native identity/material assembly as the existing builder. It checks reconstructed
headers against the existing Python writer during package preparation, byte for byte for all eight parts.

## Build and prepare

Both `Skate.exe` and `ReSkateLauncher.exe` must be closed. Coordinate the window with any other chat using the
game. Build the existing target after configuring `DINGOSDK_BUILD_BMX_TESTS=ON`:

```powershell
cmake --preset vs2022-x64 -DDINGOSDK_BUILD_BMX_TESTS=ON
cmake --build build/vs2022-x64 --config Release --target dingosdk_bmx_native_pack_builder --parallel 4
```

From the repository, with an existing Python environment and a local copy of that pinned donor:

```powershell
& $python -I -B assets\models\bmx\validate_lightened_bike.py `
  --data contrib\bmx-lab\bmx-playable-experimental\bike

& $python -I -B assets\models\bmx\prepare_release_inputs.py `
  --game-root '<supported player game>' --template '<pinned local native FPV ZIP>' `
  --builder 'build\vs2022-x64\Release\dingosdk_bmx_native_pack_builder.exe' `
  --output '<NEW distribution-candidate folder>'
```

Only the builder, setup/launch scripts, our mod and owned inputs enter the distribution candidate. The full donor,
decoded headers and debug arrays stay in a private temporary work folder and are removed after preparation.
`package-files.json` records every shipping path/hash; `BUILD-PROVENANCE.json` records the source/model/prepared
inputs and header-parity result. The selected mod's Git head/dirty state and the packaging tools' Git head/dirty
state are recorded separately, so `--source` can select another worktree without attributing it to this branch.
An unversioned source copy has a null Git identity; its complete file hashes still describe the actual inputs.
Neither record contains the player's absolute paths. Preparation does not alter source
admission. `install_bmx.py` is a build-time contract/helper and optional developer staging path; it is not shipped
to players. Its source inventories and closed-game checks are shared by the build-time packager.

The resulting package's `Setup-BMX.ps1` is the no-Python player entry point. `PLAYER-README.md` documents it.
Its Prepare action writes a new local candidate only. Install additionally requires already admitted source,
matching qualified `expected-native-files.json`, and schema-2 `runtime-requirements.json` binding the qualified SDK source,
both launcher/runtime filenames and bytes, and exact plugin permissions to completed Host/native qualification. The build-time packager
accepts that metadata with `--runtime-requirements`; it never manufactures qualification. Setup cannot turn admission on. It never overwrites an
existing mod or edits selection/settings. Game and donor data are generated locally, outside our release.

The matched SDK pair is installed separately, outside the BMX package. A newer DLL with an older launcher does
not qualify: `--dev-data-root` is a general launcher capability that both the clean consumer route and its trial
must support. Schema 1's DLL-only receipt is rejected. Schema 2 has exactly these top-level fields:
`schema` (2), `sdk_source_commit`, `runtime`, `launcher`, `permissions`, and `qualification`. Both binary records
have exactly `file`, `sdk_source_commit`, `bytes`, and `sha256`; their source commits must equal the global commit,
and `file` must be `ReSkate.dll` or `ReSkateLauncher.exe` for the corresponding role. Install verifies both files
at admission and immediately before its final move. Host/native qualification booleans describe actual evidence;
neither setup nor packaging turns them on. Local trial journals are separate evidence, not this public receipt.

`Launch-BMX.ps1` verifies the qualified pair, source permissions and installed bike before opening only the
launcher beside that game's `Skate.exe`. It supplies `--no-update --offline --dev-data-root` with an explicit
dedicated LocalAppData sibling profile and sets `RESKATE_OFFLINE_LOCAL_SETTINGS=1` for the child, restoring the
parent process's old value in `finally`. Its tests mock process creation: they do not launch the game or launcher.
The current source remains unadmitted and its native qualification remains false until the matched-pair trial.

## Native bytes and the committed pack

Two supported-game preparations through the local-donor and verified-download routes produced identical native
files. Their CAS, superbundle TOC, layout and patch hashes exactly match the committed `bike/pack-files.json`.
The recipe route therefore preserves the existing native asset bytes, including their own identities; it does
not introduce a new asset-identity migration. Each build also passed all ten structural/identity check groups.
Older README text about shared drone texture identities does not describe those verified bytes. Whether both
mods render together still needs a current in-game trial.

The locally generated `BMX-NATIVE.txt` is the mod's `CREDITS.md` verbatim. Any newly qualified native inventory
must pin that convention; this attribution file is the only difference from the committed pack inventory.
A future package may pass `--expected-native-files <qualified inventory>` to include the metadata used by
Install; no generated CAS/TOC bytes are included. Do not weaken the comparison merely to make a candidate install.

## Validation still required

With the game closed, run the installer/recipe boundary suites from the normal Windows host session. An isolated
process namespace cannot prove that the host game is closed and is refused:

```powershell
& $python -I -B contrib\bmx-lab\local-package\Test\test_install_bmx.py
& $python -I -B assets\models\bmx\Test\test_prepare_release_inputs.py
powershell -NoProfile -File contrib\bmx-lab\local-package\Test\Test-SetupBmx.ps1
```

Prepare twice in different new folders and compare complete owned inventories. Run the native setup twice
against the supported game and compare its five generated file hashes, then the full existing Luau matrix.
A current game/controller trial must still qualify asset identities, menu-safe input, mounting, riding/landing
fit and persistence after falling before source admission or publication. Builds, source checks and deterministic
offline results alone do not establish those in-game results.
