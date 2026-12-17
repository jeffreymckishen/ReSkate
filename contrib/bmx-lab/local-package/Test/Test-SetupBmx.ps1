param([string]$ScratchParent = 'E:\RESKATE DEV')

$ErrorActionPreference = 'Stop'
# Refuse before loading the setup code or creating a test fixture.
$hostProcesses = @([System.Diagnostics.Process]::GetProcesses() | ForEach-Object { $_.ProcessName })
if ('System' -notin $hostProcesses) { throw 'Setup tests require the normal Windows host process view' }
$activeApps = @($hostProcesses | Where-Object { $_ -in @('Skate','ReSkateLauncher') })
if ($activeApps.Count) { throw 'Close Skate and ReSkateLauncher before running setup tests' }
. (Join-Path $PSScriptRoot '../Setup-BMX.ps1')

# Even the synthetic suite observes the project's closed-game test window.
Assert-BmxGameClosed
$parent = Assert-BmxNoReparsePoint $ScratchParent
$token = [guid]::NewGuid().ToString('N')
$scratch = Join-Path $parent ('.reskate-bmx-setup-' + $token)
$null = New-Item -ItemType Directory -Path $scratch
[IO.File]::WriteAllText((Join-Path $scratch '.owner'), $token, (New-Object Text.UTF8Encoding($false)))
$script:assertions = 0

function Assert-Contract {
    param([bool]$Condition, [string]$Message)
    $script:assertions++
    if (-not $Condition) { throw $Message }
}

function Assert-Refused {
    param([scriptblock]$Action, [string]$Message)
    $refused = $false
    try { & $Action | Out-Null } catch { $refused = $true }
    Assert-Contract $refused $Message
}

function Write-Fixture {
    param([string]$Relative, [string]$Text = 'fixture')
    $path = Join-Path $scratch $Relative
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
    [IO.File]::WriteAllText($path, $Text, (New-Object Text.UTF8Encoding($false)))
    return $path
}

function Write-DonorFixture {
    param([string]$Path, [string]$Extra)
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::Open($Path, [IO.Compression.ZipArchiveMode]::Create)
    try {
        $names = @(Get-BmxDonorFiles)
        if ($Extra) { $names += $Extra }
        foreach ($name in $names) {
            $entry = $archive.CreateEntry($name)
            $stream = $entry.Open()
            try { $bytes = [Text.Encoding]::UTF8.GetBytes($name); $stream.Write($bytes, 0, $bytes.Length) }
            finally { $stream.Dispose() }
        }
    } finally { $archive.Dispose() }
}

try {
    Assert-Refused { Assert-BmxProcessSnapshot @('Idle','conhost','pwsh') } 'An isolated process view was treated as a closed game'
    Assert-Refused { Assert-BmxProcessSnapshot @('System','Skate') } 'A running game was accepted'
    Assert-Refused { Assert-BmxProcessSnapshot @('System','ReSkateLauncher') } 'A running launcher was accepted'
    Assert-BmxProcessSnapshot @('System','Idle','powershell')
    Assert-Contract $true 'A complete closed host snapshot was refused'
    foreach ($name in @('../escape', '/absolute', 'C:/absolute', 'a\b', 'a//b', 'a/./b',
        'a/../b', 'bad:stream', 'folder/CON.txt', 'folder/name.', 'folder/name ', 'bad?file')) {
        Assert-Refused { Assert-BmxRelativeName $name } "Unsafe path was accepted: $name"
    }
    foreach ($name in @('mod/plugin/main.lua', 'prepared/parts/rear_wheel.meshrecipe')) {
        Assert-BmxRelativeName $name
        Assert-Contract $true "Valid path was refused: $name"
    }
    foreach ($name in @('template.zip', 'Win32/game.cas', 'ReSkate.dll', 'tools/other.exe',
        'prepared/parts/frame.mesh', 'standalone/recovered.cpp', 'mod/initfs_win32',
        'LICENSES/zstd/shader.bin', 'licenses/zstd/LICENSE')) {
        Assert-Refused { Assert-BmxShippingPath $name } "Non-distributable file was accepted: $name"
    }
    foreach ($name in @('mod/CREDITS.md', 'tools/dingosdk_bmx_native_pack_builder.exe',
        'prepared/parts/frame.geom', 'prepared/parts/frame.tri', 'prepared/parts/frame.meshrecipe',
        'prepared/textures/normal.pixels', 'BUILD-PROVENANCE.json', 'runtime-requirements.json', 'Launch-BMX.ps1', 'LICENSES/bcdec/LICENSE.txt',
        'LICENSES/miniz/LICENSE.txt', 'LICENSES/lz4/LICENSE', 'LICENSES/zstd/LICENSE', 'LICENSES/zstd/COPYING')) {
        Assert-BmxShippingPath $name
        Assert-Contract $true "Owned prepared input was refused: $name"
    }

    $source = Join-Path $scratch 'package'
    $game = Join-Path $scratch 'game'
    $null = [IO.Directory]::CreateDirectory($source)
    $null = [IO.Directory]::CreateDirectory((Join-Path $game 'Data'))
    $existing = Join-Path $scratch 'BMX'
    $protected = Write-Fixture 'BMX/my-edit.lua' 'user edit'
    Assert-Refused { Assert-BmxNewOutput $existing $source $game } 'Existing mod folder was accepted'
    Assert-Contract ((Get-Content -LiteralPath $protected -Raw) -ceq 'user edit') 'The existing edit changed'
    Assert-Refused { Assert-BmxNewOutput (Join-Path $source 'nested') $source $game } 'Source folder output was accepted'
    Assert-Refused { Assert-BmxNewOutput (Join-Path $game 'Data/nested') $source $game } 'Game data output was accepted'
    Assert-Refused { Assert-BmxNewOutput (Join-Path $scratch 'missing/BMX') $source $game } 'Missing output parent was accepted'
    $new = Assert-BmxNewOutput (Join-Path $scratch 'new-BMX') $source $game
    Assert-Contract (-not (Test-Path -LiteralPath $new)) 'Output validation created a folder'

    $inventoryFile = Write-Fixture 'inventory/files.json' '{"mod/plugin/main.lua":{"bytes":4,"sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}}'
    $inventory = Read-BmxInventory $inventoryFile
    Assert-Contract ($inventory.Count -eq 1) 'A valid inventory was refused'
    foreach ($bad in @(
        '{"../escape":{"bytes":4,"sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}}',
        '{"mod/plugin/main.lua":{"bytes":-1,"sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}}',
        '{"mod/plugin/main.lua":{"bytes":"4","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}}',
        '{"mod/plugin/main.lua":{"bytes":4,"sha256":"not-a-hash"}}',
        '{"mod/plugin/main.lua":{"bytes":4,"sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","extra":true}}',
        '[]', '{}')) {
        $path = Write-Fixture 'inventory/bad.json' $bad
        Assert-Refused { Read-BmxInventory $path } 'Invalid inventory was accepted'
    }
    $changed = @{'mod/plugin/main.lua' = @{bytes = 4L; sha256 = ('b' * 64)}}
    Assert-Refused { Assert-BmxSameInventory $changed $inventory } 'Changed file hash was accepted'
    Assert-Refused { Assert-BmxSameInventory @{} $inventory } 'Missing file was accepted'

    $validZip = Join-Path $scratch 'valid-donor.zip'
    Write-DonorFixture $validZip
    $donorOut = Join-Path $scratch 'donor-valid'
    Expand-BmxLocalDonor $validZip $donorOut
    Assert-Contract ((Get-BmxFiles $donorOut).Count -eq 5) 'Donor extraction returned the wrong file count'
    Assert-Refused { Expand-BmxLocalDonor $validZip $donorOut } 'Donor extraction merged with an existing folder'
    Assert-Refused { Assert-BmxDonorIdentity $validZip } 'A synthetic donor bypassed the pinned archive hash'
    $index = 0
    foreach ($extra in @('../escape', 'layout.toc', 'LAYOUT.TOC', 'unexpected.bin')) {
        $index++
        $zip = Join-Path $scratch "invalid-donor-$index.zip"
        Write-DonorFixture $zip $extra
        $out = Join-Path $scratch "donor-invalid-$index"
        Assert-Refused { Expand-BmxLocalDonor $zip $out } "Invalid donor entry was accepted: $extra"
        Assert-Contract (-not (Test-Path -LiteralPath $out)) 'Rejected donor left a partial folder'
    }

    $main = Write-Fixture 'package/mod/plugin/main.lua' "local EXPERIMENTAL_ADMITTED=false`nlocal SESSION_RENEWABLE=false`n"
    Assert-Contract (-not (Test-BmxSourceAdmitted $source)) 'Closed source was treated as admitted'
    $null = Write-Fixture 'package/mod/plugin/main.lua' "local EXPERIMENTAL_ADMITTED=true`nlocal SESSION_RENEWABLE=false`n"
    Assert-Contract (-not (Test-BmxSourceAdmitted $source)) 'Partially admitted source was accepted'
    $null = Write-Fixture 'package/mod/plugin/main.lua' "local EXPERIMENTAL_ADMITTED=true`nlocal SESSION_RENEWABLE=true`n"
    Assert-Contract (Test-BmxSourceAdmitted $source) 'Both explicit true flags were not read'

    $packageNames = @('Setup-BMX.ps1', 'Launch-BMX.ps1', 'LICENSE', 'BUILD-PROVENANCE.json', 'LICENSES/bcdec/LICENSE.txt',
        'LICENSES/miniz/LICENSE.txt', 'LICENSES/lz4/LICENSE', 'LICENSES/zstd/LICENSE', 'LICENSES/zstd/COPYING',
        'mod/reskate-plugin.json', 'mod/CREDITS.md',
        'tools/dingosdk_bmx_native_pack_builder.exe', 'prepared/parts/part-list.txt',
        'prepared/textures/albedo.info', 'prepared/textures/albedo.pixels',
        'prepared/textures/normal.info', 'prepared/textures/normal.pixels')
    foreach ($part in @('frame','fork','rear_wheel','front_wheel','cranks','handlebars','left_pedal','right_pedal')) {
        foreach ($extension in @('geom','tri','meshrecipe')) { $packageNames += "prepared/parts/$part.$extension" }
    }
    foreach ($name in $packageNames) { $null = Write-Fixture ('package/' + $name) }
    $packageInventory = Get-BmxFiles $source
    $null = Write-Fixture 'package/package-files.json' ($packageInventory | ConvertTo-Json -Depth 5)
    Assert-Contract ((Assert-BmxPackage $source).Count -eq $packageInventory.Count) 'Valid prepared package inventory was refused'
    $null = Write-Fixture 'package/prepared/parts/frame.geom' 'changed'
    Assert-Refused { Assert-BmxPackage $source } 'A changed prepared geometry file was accepted'
    $null = Write-Fixture 'package/prepared/parts/frame.geom'
    $null = Write-Fixture 'package/donor.zip'
    Assert-Refused { Assert-BmxPackage $source } 'A donor archive was accepted inside the distribution'
    $null = Write-Fixture 'game/Skate.exe' 'wrong build'
    $null = Write-Fixture 'game/steam_api64.dll' 'wrong build'
    Assert-Refused { Assert-BmxGameIdentity $game } 'An unsupported game build was accepted'

    $runtimePackage = Join-Path $scratch 'runtime-package'
    $runtimeGame = Join-Path $scratch 'runtime-game'
    $null = Write-Fixture 'runtime-package/mod/reskate-plugin.json' '{"permissions":["input","world.physics"]}'
    $runtimeDll = Write-Fixture 'runtime-game/ReSkate.dll' 'qualified runtime fixture'
    $launcherExe = Write-Fixture 'runtime-game/ReSkateLauncher.exe' 'qualified launcher fixture'
    Assert-Contract ($null -eq (Assert-BmxRuntimeRequirements $runtimePackage $runtimeGame)) 'Preparation required a missing runtime qualification'
    Assert-Refused { Assert-BmxRuntimeRequirements $runtimePackage $runtimeGame -Required } 'Playable install accepted a missing runtime qualification'
    $requirements = @{schema = 2; sdk_source_commit = ('a' * 40);
        runtime = @{file = 'ReSkate.dll'; sdk_source_commit = ('a' * 40); bytes = [long](Get-Item -LiteralPath $runtimeDll).Length;
            sha256 = (Get-FileHash -LiteralPath $runtimeDll -Algorithm SHA256).Hash.ToLowerInvariant()};
        launcher = @{file = 'ReSkateLauncher.exe'; sdk_source_commit = ('a' * 40); bytes = [long](Get-Item -LiteralPath $launcherExe).Length;
            sha256 = (Get-FileHash -LiteralPath $launcherExe -Algorithm SHA256).Hash.ToLowerInvariant()};
        permissions = @('input','world.physics'); qualification = @{host = $true; native = $true}}
    $runtimeJson = $requirements | ConvertTo-Json -Depth 6
    $null = Write-Fixture 'runtime-package/runtime-requirements.json' $runtimeJson
    $qualified = Assert-BmxRuntimeRequirements $runtimePackage $runtimeGame -Required
    Assert-Contract ($qualified.runtime.sha256 -ceq $requirements.runtime.sha256) 'Qualified runtime identity was not retained'
    $reordered = $runtimeJson | ConvertFrom-Json
    $reordered.permissions = @('world.physics','input')
    Assert-Contract ((Get-BmxRuntimeContractIdentity $qualified) -ceq (Get-BmxRuntimeContractIdentity $reordered)) 'Permission order changed the normalized runtime contract'
    $reordered.sdk_source_commit = ('b' * 40)
    Assert-Contract ((Get-BmxRuntimeContractIdentity $qualified) -cne (Get-BmxRuntimeContractIdentity $reordered)) 'A changed SDK qualification was not distinguishable before installation'
    foreach ($change in @(
        {param($r) $r.sdk_source_commit = 'unknown'},
        {param($r) $r.schema = '1'},
        {param($r) $r.schema = 1},
        {param($r) $r.runtime.file = 'other.dll'},
        {param($r) $r.runtime.sdk_source_commit = ('b' * 40)},
        {param($r) $r.launcher.file = 'ReSkate.dll'},
        {param($r) $r.launcher.file = @('ReSkateLauncher.exe','ReSkateLauncher.exe')},
        {param($r) $r.launcher.sdk_source_commit = ('b' * 40)},
        {param($r) $r.launcher.sdk_source_commit = @(('a' * 40),('a' * 40))},
        {param($r) $r.launcher.bytes = $r.launcher.bytes + 1},
        {param($r) $r.launcher.sha256 = ('b' * 64)},
        {param($r) $r.runtime.sha256 = ('b' * 64)},
        {param($r) $r.runtime.bytes = $r.runtime.bytes + 1},
        {param($r) $r.runtime.bytes = 268435457},
        {param($r) $r.permissions = @('input')},
        {param($r) $r.permissions = @('input','world.physics','input.capture')},
        {param($r) $r.permissions = @('input','input','world.physics')},
        {param($r) $r.qualification.host = $false},
        {param($r) $r.qualification.native = $false},
        {param($r) $r.qualification.native = 'true'})) {
        $badRuntime = $runtimeJson | ConvertFrom-Json
        & $change $badRuntime
        $null = Write-Fixture 'runtime-package/runtime-requirements.json' ($badRuntime | ConvertTo-Json -Depth 6)
        Assert-Refused { Assert-BmxRuntimeRequirements $runtimePackage $runtimeGame -Required } 'Unqualified or incompatible runtime requirements passed'
    }
    $null = Write-Fixture 'runtime-package/runtime-requirements.json' $runtimeJson
    $null = Write-Fixture 'runtime-game/ReSkate.dll' 'another runtime fixture'
    Assert-Refused { Assert-BmxRuntimeRequirements $runtimePackage $runtimeGame -Required } 'A different installed runtime was accepted'
    $null = Write-Fixture 'runtime-game/ReSkate.dll' 'qualified runtime fixture'
    $null = Write-Fixture 'runtime-game/ReSkateLauncher.exe' 'another launcher fixture'
    Assert-Refused { Assert-BmxRuntimeRequirements $runtimePackage $runtimeGame -Required } 'A different installed launcher was accepted'

    $other = Join-Path $scratch 'unowned'
    $null = [IO.Directory]::CreateDirectory($other)
    $otherEdit = Write-Fixture 'unowned/my-edit.lua' 'keep'
    Assert-Refused { Remove-BmxOwnedStage $other $scratch $token } 'Cleanup accepted an unowned folder'
    Assert-Contract ((Get-Content -LiteralPath $otherEdit -Raw) -ceq 'keep') 'Cleanup changed an unowned edit'

    $payload = [Text.Encoding]::UTF8.GetBytes('payload')
    $reference = Write-Fixture 'download/reference.bin' 'payload'
    $hash = (Get-FileHash -LiteralPath $reference -Algorithm SHA256).Hash.ToLowerInvariant()
    $download = Join-Path $scratch 'download/valid.bin'
    $stream = New-Object IO.MemoryStream(,$payload)
    try { Write-BmxPinnedStream $stream $download 7 $hash } finally { $stream.Dispose() }
    Assert-Contract ((Get-Content -LiteralPath $download -Raw) -ceq 'payload') 'Pinned stream did not preserve bytes'
    foreach ($case in @(@{Name = 'oversize'; Size = 6; Hash = $hash},
        @{Name = 'incomplete'; Size = 8; Hash = $hash}, @{Name = 'wrong-hash'; Size = 7; Hash = ('a' * 64)})) {
        $stream = New-Object IO.MemoryStream(,$payload)
        try {
            $destination = Join-Path $scratch ('download/' + $case.Name + '.bin')
            Assert-Refused { Write-BmxPinnedStream $stream $destination $case.Size $case.Hash } "Invalid pinned download passed: $($case.Name)"
        } finally { $stream.Dispose() }
    }
    $stream = New-Object IO.MemoryStream(,$payload)
    try { Assert-Refused { Write-BmxPinnedStream $stream $download 7 $hash } 'Download replaced an existing file' }
    finally { $stream.Dispose() }
    Assert-Contract ((Get-Content -LiteralPath $download -Raw) -ceq 'payload') 'Existing download bytes changed'
    Assert-Refused { Invoke-BmxSetup -Mode Check -TemplateZip $validZip -DownloadDonor } 'Mutually exclusive donor sources were accepted'
    Write-Output "BMX setup contract: $script:assertions assertions passed. No native builder or game was run."
} finally {
    Remove-BmxOwnedStage $scratch $parent $token
}
