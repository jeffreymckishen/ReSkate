# Corresponding source for the native builder

Do not publish the setup EXE without its corresponding buildable source alongside it. The runtime DLL is not
part of this tool package. A separate source asset and an isolated release source tree can provide the needed
source without publishing the integration branch's unrelated commits or game-derived built-in packs.

The narrow build entry point is `contrib/bmx-lab/local-package/BuilderSource/CMakeLists.txt`. It builds only this
tool and its static libraries; it does not configure the launcher/runtime, game probes, standalone research or
other plugin modes. It needs Visual Studio 2022 (v143), CMake 3.24+ and the Windows SDK. No network package
manager or new code dependency is used.

The source offer preserves repository-relative paths and includes:

- `LICENSE`, `contrib/bmx-lab/build_native_bike_pack.cpp`, this build entry point and setup/preparation scripts.
- Root `.cpp`/`.h` files in `Engine/Resource/`, excluding its test/data subdirectories.
- `Engine/Vfs/{native_db,game_archives,game_bundles,game_textures,item_thumbnails}.{cpp,h}`.
- `Engine/Core/Platform/{memory.h,path_text.h}`, `Engine/Core/Text/ascii.h`, and
  `Engine/Game/Build/{image_identity.cpp,image_identity.h,supported_build.h}`.
- Existing vendored `External/miniz/{miniz.c,miniz.h,LICENSE.txt}`, `External/lz4/{lz4.c,lz4.h,LICENSE}`,
  `External/bcdec/{bcdec.h,LICENSE.txt}`, and `External/zstd/lib/` with `LICENSE` and `COPYING`.
  Preserve `External/manifest.json` and `External/README.md` for the original pin and license provenance.
- The mod's attributed source/model data and the existing own-code model preparation files explicitly listed in
  `prepare_builder_source.py`. No Streets extraction or reference-code directory is copied.

The binary notice set is GPLv3 plus the existing bcdec/miniz/LZ4/zstd license files. The player package carries
those texts under `LICENSES/`; the model credits remain separate CC BY attribution. Windows system libraries
are not copied. The built tool's imports were inspected: `bcrypt.dll` and `KERNEL32.dll` only. It resolves the
player's own Oodle codec locally rather than distributing that DLL.

Build the isolated source asset, from a Developer PowerShell with the game closed:

```powershell
cmake -S contrib/bmx-lab/local-package/BuilderSource -B build/builder -G 'Visual Studio 17 2022' -A x64
cmake --build build/builder --config Release --target dingosdk_bmx_native_pack_builder --parallel 4 -- /nr:false
```

`prepare_builder_source.py --output <new folder>` assembles that explicit source scope and records every file's
size/SHA-256 in `source-files.json`. Validate the build **from that isolated source output**, not merely from the
full developer repository. Attach the exact corresponding source asset to the same eventual release and link
it beside the binary, with the source commit/package inventory and build instructions. Keep the offer available
with that release. A private worktree or a future promise of source is not the publication plan.

The current candidates remain unqualified and unpublished. This source-offer preparation does not make the
runtime/API or current in-game riding ready for a playable release.
