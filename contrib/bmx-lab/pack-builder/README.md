# Bike pack builder

`build_native_bike_pack.cpp` builds the private articulated bike model pack from the FPV template:
`--extract-template` checks the template and exports its mesh, and the full form writes a new pack from
prepared parts. [`../Build-BmxNativeAssets.ps1`](../Build-BmxNativeAssets.ps1) and
[`../Build-BmxFreeModel.ps1`](../Build-BmxFreeModel.ps1) run it. It reads the supported game and never
installs anything. What the pack is and why it cannot be distributed: `assets/models/bmx/README.md`
and section 5.3 of the separation plan.

This is the mod's own tool. ReSkate's root build no longer builds it (separation step 9; it used to be
the `dingosdk_bmx_native_pack_builder` target of the BMX test group). It compiles only ReSkate's
general game-archive and Frostbite resource readers (`Engine/Resource`, `Engine/Vfs`) and the vendored
LZ4, Zstandard and miniz from a ReSkate checkout, so it needs no BMX code there.

## Build

Windows only, with Visual Studio 2022 and CMake 3.24 or newer:

```powershell
cmake -S contrib/bmx-lab/pack-builder -B build/pack-builder -G "Visual Studio 17 2022" -A x64
cmake --build build/pack-builder --config Release --parallel 4
```

The scripts expect `build/pack-builder/Release/bmx_native_pack_builder.exe`. Run without arguments, it
prints its usage and exits with an error.

`RESKATE_SOURCE_DIR` names the ReSkate checkout. It defaults to the one that holds this folder; from the
mod's own repository, pass an absolute path to a ReSkate checkout,
`-DRESKATE_SOURCE_DIR=<checkout>`. Configuring fails, naming the file, when the checkout lacks a reader
or library the builder compiles. The list in `CMakeLists.txt` mirrors `cmake/Core.cmake` and
`cmake/Dependencies.cmake`; if ReSkate moves those files, update it.
