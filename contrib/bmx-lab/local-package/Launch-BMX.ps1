param(
    [string]$PackageRoot = $PSScriptRoot,
    [string]$GameRoot,
    [Alias('ProfileRoot')][string]$DataRoot,
    [string]$ModFolder = 'BMX'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Setup-BMX.ps1') -PackageRoot $PackageRoot -GameRoot $GameRoot

function Get-BmxLaunchLocalAppData {
    $path = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    if (-not $path) { throw 'The normal Local AppData folder is unavailable' }
    return $path
}

function Get-BmxPathIdentity {
    param([Parameter(Mandatory)][string]$Path)
    $hash = [Security.Cryptography.SHA256]::Create()
    try {
        return [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes(
            [IO.Path]::GetFullPath($Path).TrimEnd('\').ToLowerInvariant()))).Replace('-', '').ToLowerInvariant()
    } finally { $hash.Dispose() }
}

function Get-BmxLaunchEntryAttributes {
    param([Parameter(Mandatory)][string]$Path)
    return [IO.File]::GetAttributes($Path)
}

function Assert-BmxLaunchTreeNoLinks {
    param([Parameter(Mandatory)][string]$Root)
    $full = Assert-BmxNoReparsePoint $Root
    $pending = New-Object 'System.Collections.Generic.Stack[object]'
    $pending.Push(@{path = $full; depth = 0})
    $entries = 0
    while ($pending.Count) {
        $directory = $pending.Pop()
        $attributes = Get-BmxLaunchEntryAttributes $directory.path
        if ($attributes -band [IO.FileAttributes]::ReparsePoint) { throw "The launch tree contains a link or junction: $($directory.path)" }
        if (-not ($attributes -band [IO.FileAttributes]::Directory)) { throw "The launch tree is not a folder: $($directory.path)" }
        # Enumerate one verified directory at a time; inspect a child before considering descent.
        foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($directory.path)) {
            $entries++
            if ($entries -gt 32768) { throw 'The launch tree exceeds its entry bound' }
            $childAttributes = Get-BmxLaunchEntryAttributes $entry
            if ($childAttributes -band [IO.FileAttributes]::ReparsePoint) { throw "The launch tree contains a link or junction: $entry" }
            if ($childAttributes -band [IO.FileAttributes]::Directory) {
                if ($directory.depth -ge 63) { throw 'The launch tree exceeds its nesting bound' }
                $pending.Push(@{path = $entry; depth = $directory.depth + 1})
            }
        }
    }
}

function Assert-BmxAutoDataNoLinks {
    param([Parameter(Mandatory)][string]$GameRoot)
    $modData = Assert-BmxNoReparsePoint (Join-Path $GameRoot 'ModData') -AllowMissing
    if (-not (Test-Path -LiteralPath $modData)) { return }
    $attributes = Get-BmxLaunchEntryAttributes $modData
    if ($attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'The automatically selected ModData path is a link or junction' }
    if (-not ($attributes -band [IO.FileAttributes]::Directory)) { throw 'The automatically selected ModData path is not a folder' }
    $default = Assert-BmxNoReparsePoint (Join-Path $modData 'Default') -AllowMissing
    if (Test-Path -LiteralPath $default) { Assert-BmxLaunchTreeNoLinks $default }
}

function Assert-BmxLaunchProfile {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$GameRoot, [switch]$Initialize)
    if (-not [IO.Path]::IsPathRooted($Path)) { throw 'Choose an explicit absolute isolated data root' }
    $full = (Assert-BmxNoReparsePoint $Path -AllowMissing).TrimEnd('\')
    $local = Assert-BmxNoReparsePoint (Get-BmxLaunchLocalAppData)
    $parent = [IO.Directory]::GetParent($full)
    $leaf = [IO.Path]::GetFileName($full.TrimEnd('\'))
    if ($null -eq $parent -or $parent.FullName -ine $local.TrimEnd('\') -or
        $leaf -cnotmatch '^ReSkate-BMX(?:-[A-Za-z0-9_-]+)?$' -or $full.Length -gt 180) {
        throw 'Use a dedicated ReSkate-BMX or ReSkate-BMX-<name> sibling of the normal ReSkate data folder'
    }
    $game = [IO.Path]::GetFullPath($GameRoot).TrimEnd('\')
    if ($full.Equals($game, [StringComparison]::OrdinalIgnoreCase) -or
        $full.StartsWith($game + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'The isolated data root must be separate from the game folder' }
    if ($env:LOCALAPPDATA) {
        $normal = [IO.Path]::GetFullPath((Join-Path $env:LOCALAPPDATA 'ReSkate')).TrimEnd('\')
        if ($full.Equals($normal, [StringComparison]::OrdinalIgnoreCase) -or
            $full.StartsWith($normal + '\', [StringComparison]::OrdinalIgnoreCase) -or
            $normal.StartsWith($full + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'The isolated root overlaps normal ReSkate data' }
    }
    $marker = Join-Path $full '.reskate-bmx-profile.json'
    $gameIdentity = Get-BmxPathIdentity $game
    if (Test-Path -LiteralPath $full) {
        if (-not (Test-Path -LiteralPath $full -PathType Container)) { throw 'The data root is not a folder' }
        Assert-BmxLaunchTreeNoLinks $full
        if (Test-Path -LiteralPath $marker) {
            $null = Assert-BmxNoReparsePoint $marker
            $owner = Get-Content -LiteralPath $marker -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($owner.schema -ne 1 -or $owner.kind -cne 'reskate-bmx-isolated-profile' -or
                $owner.game_root_sha256 -cne $gameIdentity) { throw 'This isolated profile belongs to another launch route' }
        } elseif (@(Get-ChildItem -LiteralPath $full -Force).Count) {
            throw 'The requested profile already contains unowned files; choose a new dedicated sibling'
        }
    }
    $settings = Join-Path $full 'ReSkateLauncher.settings.json'
    if (Test-Path -LiteralPath $settings) {
        $null = Assert-BmxNoReparsePoint $settings
        if ((Get-Item -LiteralPath $settings).Length -gt 1048576) { throw 'Isolated launcher settings exceed their bound' }
        $saved = Get-Content -LiteralPath $settings -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -ne $saved.arguments -and ($saved.arguments -isnot [string] -or $saved.arguments.Trim())) {
            throw 'Clear extra game arguments in this isolated profile before using the matched launch route'
        }
    }
    if ($Initialize -and -not (Test-Path -LiteralPath $marker)) {
        $null = [IO.Directory]::CreateDirectory($full)
        $owner = @{schema = 1; kind = 'reskate-bmx-isolated-profile'; game_root_sha256 = $gameIdentity}
        $stream = [IO.File]::Open($marker, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
        try {
            $bytes = [Text.Encoding]::UTF8.GetBytes(($owner | ConvertTo-Json -Compress))
            $stream.Write($bytes, 0, $bytes.Length)
        } finally { $stream.Dispose() }
    }
    return $full
}

function Assert-BmxInstalledForLaunch {
    param([Parameter(Mandatory)][string]$PackageRoot, [Parameter(Mandatory)][string]$GameRoot,
        [Parameter(Mandatory)][string]$ModFolder, [Parameter(Mandatory)][hashtable]$PackageFiles,
        [Parameter(Mandatory)]$RuntimeProof)
    Assert-BmxRelativeName $ModFolder
    if ($ModFolder.Contains('/')) { throw 'Choose a direct folder inside this game\Mods directory' }
    $mod = Assert-BmxNoReparsePoint (Join-Path (Join-Path $GameRoot 'Mods') $ModFolder)
    if (-not (Test-BmxSourceAdmitted $PackageRoot)) { throw 'The package source has not been admitted for play' }
    $expected = @{}
    foreach ($name in $PackageFiles.Keys) {
        if ($name.StartsWith('mod/', [StringComparison]::Ordinal)) { $expected[$name.Substring(4)] = $PackageFiles[$name] }
    }
    $native = Read-BmxInventory (Join-Path $PackageRoot 'expected-native-files.json')
    Assert-BmxSameInventory (Get-BmxNativeFiles $mod) $native
    foreach ($name in $native.Keys) { $expected[$name] = $native[$name] }
    $actual = Get-BmxFiles $mod
    if (-not $actual.ContainsKey('LOCAL-INSTALL.json')) { throw 'The installed mod has no qualified installation receipt' }
    $actual.Remove('LOCAL-INSTALL.json')
    Assert-BmxSameInventory $actual $expected
    $receiptPath = Join-Path $mod 'LOCAL-INSTALL.json'
    if ((Get-Item -LiteralPath $receiptPath).Length -gt 1048576) { throw 'The installation receipt exceeds its bound' }
    $receipt = Get-Content -LiteralPath $receiptPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($receipt.schema -ne 1 -or $receipt.kind -cne 'reskate-bmx-local-install' -or
        $receipt.mode -cne 'Install' -or $receipt.source_admitted -isnot [bool] -or -not $receipt.source_admitted -or
        $receipt.package_manifest_sha256 -cne (Get-FileHash -LiteralPath (Join-Path $PackageRoot 'package-files.json') -Algorithm SHA256).Hash.ToLowerInvariant() -or
        (Get-BmxRuntimeContractIdentity $receipt.runtime_requirements) -cne (Get-BmxRuntimeContractIdentity $RuntimeProof)) {
        throw 'The installed mod receipt does not qualify this package and SDK pair'
    }
    $recorded = @{}
    foreach ($property in $receipt.files.PSObject.Properties) {
        Assert-BmxRelativeName $property.Name
        $recorded[$property.Name] = @{bytes = $property.Value.bytes; sha256 = $property.Value.sha256}
    }
    Assert-BmxSameInventory $recorded $expected
    return $mod
}

function Start-BmxMatchedLauncher {
    param([Parameter(Mandatory)][string]$FilePath, [Parameter(Mandatory)][string[]]$Arguments,
        [Parameter(Mandatory)][string]$WorkingDirectory)
    $quoted = foreach ($argument in $Arguments) {
        if ($argument -match '["\r\n\x00]' -or $argument.EndsWith('\')) { throw 'Unsafe launcher argument' }
        '"' + $argument + '"'
    }
    # This is the interactive launcher the user requested, so its window must be visible.
    return Start-Process -FilePath $FilePath -ArgumentList ($quoted -join ' ') -WorkingDirectory $WorkingDirectory -WindowStyle Normal -PassThru
}

function Invoke-BmxLaunch {
    param([string]$PackageRoot, [string]$GameRoot, [Alias('ProfileRoot')][string]$DataRoot, [string]$ModFolder = 'BMX')
    if (-not $GameRoot -or -not $DataRoot) { throw 'Choose the supported game and an explicit isolated data root' }
    Assert-BmxGameClosed
    $package = Assert-BmxNoReparsePoint $PackageRoot
    $game = Assert-BmxNoReparsePoint $GameRoot
    $packageFiles = Assert-BmxPackage $package
    $null = Assert-BmxGameIdentity $game
    Assert-BmxAutoDataNoLinks $game
    $proof = Assert-BmxRuntimeRequirements $package $game -Required
    $null = Assert-BmxInstalledForLaunch $package $game $ModFolder $packageFiles $proof
    $profile = Assert-BmxLaunchProfile $DataRoot $game
    Invoke-BmxBuilder (Join-Path $package 'tools/dingosdk_bmx_native_pack_builder.exe') @('--check-game', $game)
    $profile = Assert-BmxLaunchProfile $profile $game -Initialize
    Assert-BmxSameInventory (Assert-BmxPackage $package) $packageFiles
    $null = Assert-BmxInstalledForLaunch $package $game $ModFolder $packageFiles $proof
    $null = Assert-BmxLaunchProfile $profile $game
    Assert-BmxAutoDataNoLinks $game
    Assert-BmxGameClosed
    $finalProof = Assert-BmxRuntimeRequirements $package $game -Required
    if ((Get-BmxRuntimeContractIdentity $finalProof) -cne (Get-BmxRuntimeContractIdentity $proof)) { throw 'The qualified SDK pair changed before launch' }
    $environment = [Environment]::GetEnvironmentVariables('Process')
    $previousPresent = $environment.Contains('RESKATE_OFFLINE_LOCAL_SETTINGS')
    $previous = $environment['RESKATE_OFFLINE_LOCAL_SETTINGS']
    try {
        [Environment]::SetEnvironmentVariable('RESKATE_OFFLINE_LOCAL_SETTINGS', '1', 'Process')
        return Start-BmxMatchedLauncher -FilePath (Join-Path $game 'ReSkateLauncher.exe') -WorkingDirectory $game `
            -Arguments @('--no-update', '--offline', '--dev-data-root', $profile)
    } finally {
        # Startup distinguishes a missing flag from an empty one, so restore its presence too.
        if ($previousPresent) {
            [Environment]::SetEnvironmentVariable('RESKATE_OFFLINE_LOCAL_SETTINGS', $previous, 'Process')
        } else {
            [Environment]::SetEnvironmentVariable('RESKATE_OFFLINE_LOCAL_SETTINGS', [System.Management.Automation.Language.NullString]::Value, 'Process')
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    try { $null = Invoke-BmxLaunch -PackageRoot $PackageRoot -GameRoot $GameRoot -DataRoot $DataRoot -ModFolder $ModFolder }
    catch { Write-Error ('BMX launch stopped: ' + $_.Exception.Message); exit 1 }
}
