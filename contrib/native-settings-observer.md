# Passive native settings observation

This is a development research tool, compiled only with `DINGOSDK_DEV_TOOLS`. It is not a plugin API or a native settings adapter. Production builds contain neither its startup call nor its source/declarations.

`RESKATE_DEV_LOCAL_SETTINGS_OBSERVE=1` explicitly selects observation during the launcher's suspended, pre-resume initialization. An absent request installs no hooks. A present empty or inexact request refuses initialization. The production `RESKATE_OFFLINE_LOCAL_SETTINGS` request must be genuinely absent because the two tools target the same functions. Observation never selects, revokes or publishes that production authority.

Installation requires the supported executable, existing verified EA-offline boot, checked development-root redirection, an uncreated native settings manager and the exact existing native entry/caller bytes in `Engine/Game/Build/20260929/local_native_settings.h`. Steam-offline mode is not an observer requirement; the same native behavior can be observed on either Steam route. The two original relays are published before enable, the hook pair commits through `HookBatch`, and failed installation removes only hooks this installer owns. Relays are retained through rollback, as the hook service requires.

Every gate call invokes the original once with the unchanged query register and returns its exact bool. Every storage call invokes the original once with unchanged platform/configuration arguments and returns its exact uint32, including errors. Observation does not refuse an unrecognized caller or path, force a callback, complete a query or adapt false to true. Entry LastError is captured before state access, restored before the original, and the original's post-call LastError is restored after metadata/logging. Metadata exceptions are suppressed; native exceptions remain native exceptions.

Gate metadata uses the existing read-only query/user guards. It reports only caller classification, copied-witness coherence/matching, provider-presence/primary-guest eligibility booleans and the exact native result/error. These witnesses do not establish authentication, ownership, storage completion or spawn readiness. Storage metadata reports only path coherence/stability/verdict and exact native result/error; it logs no raw path, pointer, payload or Steam identifier. Native calls still happen when metadata is missing or a path verdict is negative. There are at most four samples for unknown callers,16 for each approved caller and16 for storage per process. Budgets saturate and do not reset even when a sample fails.

The observer's ABI entry functions and the constructed tests share `native_settings_observer_detours.h`. Those tests supply fake original functions and metadata/sinks without installing hooks or calling game code. They cover bool false/true, exact argument bytes, uint32 result bits, entry/post-call errors, observer failures, absent metadata and native exceptions. The pure policy adds startup-selection, untouched production authority and bounded/concurrent budget tests. These are source-authored tests until the separate validation window below has run; they do not establish native behavior inside the game.

## Validation plan

No builds/tests/game runs were performed while preparing this source. Root must reserve the C++ window after all game/launcher/controller and other compiler/test jobs close. From a Developer PowerShell in this worktree:

```powershell
cmake --preset vs2022-x64-dev -DDINGOSDK_BUILD_LOCAL_SETTINGS_TESTS=ON
cmake --build build/vs2022-x64-dev --config Release --target dingosdk_local_settings_observer_policy_tests dingosdk_native_settings_observer_detour_tests dingosdk_local_settings_guard_tests dingosdk_local_settings_policy_tests --parallel 2
ctest --test-dir build/vs2022-x64-dev -C Release -R '^(local_settings_observer_policy|native_settings_observer_detours|local_settings_guard|local_settings_policy)$' --output-on-failure
cmake --build build/vs2022-x64-dev --config Release --target dingosdk_runtime --parallel 2
```

Then separately configure the production preset with the feature explicitly off. The absence target includes all three observer headers and fails compilation if any dev marker is exposed; the runtime source/startup reference is also excluded by CMake/preprocessor guards.

```powershell
cmake --preset vs2022-x64 -DDINGOSDK_DEV_TOOLS=OFF -DDINGOSDK_BUILD_LOCAL_SETTINGS_TESTS=ON
cmake --build build/vs2022-x64 --config Release --target dingosdk_native_settings_observer_absence_tests dingosdk_runtime --parallel 2
ctest --test-dir build/vs2022-x64 -C Release -R '^native_settings_observer_absence$' --output-on-failure
```

Record clean `/W4 /WX` builds, actual test groups/assertion counts and exact source/binary hashes. Check the production DLL for absence of the observer request string in ASCII and UTF-16 and absence of its startup symbol/object. Keep these results separate from native observation. The isolated development DLL needs its own exact owning-path/head/proof and later explicitly authorized temporary trial; the existing clean production pair does not qualify it. A future diagnostic launch must select the observer exactly, keep the production adapter absent, preserve environment presence correctly and use the checked isolated root. No live trial is authorized by this document.

In a later bounded observation, compare unchanged original gate returns and typed query/user witnesses, then whether original native storage configuration was reached and its exact result/error. Retain actual runtime Steam-mode/init evidence and player readiness separately. Do not weaken Steam, EA, path, provider or settings gates merely because the observation exposes a false result. No game/Steam/lobby/riding outcome is claimed by this source change.
