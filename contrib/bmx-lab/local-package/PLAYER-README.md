# BMX local setup candidate

This package contains our mod, the attributed CC BY bike, our prepared geometry and texture data, and our setup
tool. It contains no native donor pack, game files or Python runtime. You do not need BMX Streets or Python.

**This is a preparation candidate, not a qualified playable release.** Current source admission is closed. Setup
does not open it, replace SDK files, enable mods or change your game settings. Matched launcher/runtime qualification still
has to finish before a playable package can be published.

Setup uses your existing supported ReSkate game (Skate build 20260929) and the exact native FPV donor described
below. It constructs native files locally rather than distributing copied game data. Both Skate and the ReSkate
launcher must be closed. Existing mods are preserved; the output must be a new folder.

## Prepare locally

From PowerShell in this package folder:

```powershell
.\Setup-BMX.ps1 -Action Prepare -GameRoot '<your supported game>' `
  -Template '<existing pinned native FPV ZIP>' -Output '<new local BMX candidate folder>'

# Or retrieve that fixed historical donor from the official upstream repository locally:
.\Setup-BMX.ps1 -Action Prepare -GameRoot '<your supported game>' `
  -DownloadDonor -Output '<new local BMX candidate folder>'
```

The required donor has SHA-256 `d79b054e94265e892fa6318870e0e6d9bee1dd16cd112659b9797426d872dd49`.
The current FPV Drone Lua plugin from Thunderstore is a different package. `-DownloadDonor` retrieves only the
[verified official historical file](https://raw.githubusercontent.com/Dingo-Shenanigans/ReSkate/0dcbcb3a89dbda262dec9143c38e55371087dfdd/assets/builtin/fpv_drone.zip),
bounded to 6,037,463 bytes and checked against that SHA-256 before use. It stays in local temporary storage and
is not part of this distributed package. Never rename a different ZIP to bypass the check.

The local result includes `LOCAL-INSTALL.json` with hashes of its source, prepared inputs and generated native
files. Preparation alone does not show that the game draws the model, accepts the required APIs or handles correctly.

`-Action Install` is reserved for qualified admitted source with the package's matching
`expected-native-files.json` and a qualified `runtime-requirements.json` for **both** installed SDK files:
`ReSkateLauncher.exe` and `ReSkate.dll`, built from the same source revision and checked by size and SHA-256.
An older launcher cannot be paired with a newer DLL. The receipt must also cover the exact plugin permissions.
A candidate cannot be installed as a playable mod merely by choosing that action.
Do not publish the locally generated native output: it includes data from your game. Bike attribution and changes
are in `mod/CREDITS.md`; the tool's code license and linked-library notices are alongside this README.

## Install and launch once qualified

The current candidate refuses these actions until the matched SDK pair and bike have completed their trial.
For the eventual qualified release, install the SDK pair required by that release in your supported game folder.
Run these commands from the BMX package folder, changing only the first line to your game folder:

```powershell
$game = 'C:\Games\ReSkate'
$profile = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'ReSkate-BMX'
.\Setup-BMX.ps1 -Action Install -GameRoot $game -DownloadDonor -Output (Join-Path $game 'Mods\BMX')
.\Launch-BMX.ps1 -GameRoot $game -DataRoot $profile
```

`Launch-BMX.ps1` opens the matching launcher from that exact game folder. It checks the installed bike, both SDK
files and their qualification receipt before starting anything. Close any open Skate or ReSkate launcher first.
It uses offline mode, disables automatic SDK updates for that launch and passes the dedicated profile explicitly.
Its temporary offline-settings environment value is restored in the calling PowerShell when startup returns
or fails; only the child launcher inherits it.

The default example profile is a sibling of your normal `%LOCALAPPDATA%\ReSkate` folder. Normal profiles are
preserved. An existing nonempty folder is accepted only if this launch tool already owns it; use a new sibling
name such as `ReSkate-BMX-Test` for another isolated profile. A profile with extra game arguments is refused so
it cannot silently select a different mod-data folder. SDK file mismatches and missing qualification stop launch;
the script never selects an older launcher or changes your normal SDK installation to work around them.
