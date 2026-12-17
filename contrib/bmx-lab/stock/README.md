# BMX for stock ReSkate

[Controls, tricks and installation](package/README.md) · [High jumps and ramp landings](BMX-0.2.41-test.md) · [Bike credits](package/CREDITS.md)

Version 0.2.41 targets offline Skate build 20260929 and [ReSkate main at e9391084](https://github.com/Dingo-Shenanigans/ReSkate/commit/e939108455e135c45138947133f49345204caea1) or a compatible runtime with skater follow and collision presets. The older prototype in this branch has its own runtime requirements.

The [steep-bank experiment](experiments/steep-bank/) contains a separate candidate fix for brief support loss while steering or braking across a bank. The shipping modules remain at 0.2.41.

## Package contents

The `package/` directory contains the 47 shipping Luau modules, manifests, icon, documentation, credits and license. The scripts handle input, pedaling, manuals, trick recognition, score lines, spins, rider attachment, landings and obstacle checks.

A playable installation also needs five locally generated files. The [native pack inventory](../bmx-playable-experimental/bike/pack-files.json) lists their names and checksums. See [bike data and assembly](../bmx-playable-experimental/bike/README.md) and [the pack builder](../../../assets/models/bmx/build_bike_pack.py). Keep game data, local profiles, test fixtures and recordings out of the mod ZIP.

The complete 58-file 0.2.41 ZIP has SHA-256 `5abaaf0e2e0c2b3ea4cf4b2f75e848a9e9c1e93b41a3c0eaedad132fc567663b`.

## Run the offline tests

From the repository root, use CMake, a C++20 toolchain and Python 3. The tests read the shipping modules from this checkout and reuse the pinned test harness in [the earlier experiment](../bmx-playable-experimental/Test/).

```powershell
cmake -S contrib/bmx-lab/luau-runner -B build/luau-runner -DCMAKE_BUILD_TYPE=Release
cmake --build build/luau-runner --config Release --target bmx_luau_tests
Set-Location contrib/bmx-lab/stock
python tests/receipts_runner.py
python tests/drop_turn.py package --exit
python tests/terrain/run_ramp_landing.py
```

Set `BMX_LUAU_RUNNER` to the executable path to use an existing build. To check a complete release archive, pass its path to `python tests/verify_port.py`. The installer, native compatibility tests and historical release checks use additional local inputs, including a compatible SDK, previous packages and a private game copy.

The controller driver and course plugins under `tests/` are for isolated offline playtests. The simulation commands above use synthetic inputs and never start the game or connect a controller.
