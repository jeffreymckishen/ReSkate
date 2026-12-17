param(
    [Alias('Action')][ValidateSet('Check', 'Prepare', 'Install')][string]$Mode = 'Prepare',
    [string]$PackageRoot = $PSScriptRoot,
    [string]$GameRoot,
    [Alias('Template')][string]$TemplateZip,
    [switch]$DownloadDonor,
    [string]$Output
)

$ErrorActionPreference = 'Stop'

function Assert-BmxNoReparsePoint {
    param([Parameter(Mandatory)][string]$Path, [switch]$AllowMissing)
    $full = [System.IO.Path]::GetFullPath($Path)
    if (-not $AllowMissing -and -not (Test-Path -LiteralPath $full)) { throw "Missing path: $full" }
    $current = $full
    while ($current) {
        if (Test-Path -LiteralPath $current) {
            $item = Get-Item -LiteralPath $current -Force
            if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                throw "Links and junctions are not setup inputs or destinations: $current"
            }
        }
        $parent = [System.IO.Directory]::GetParent($current)
        $current = if ($null -eq $parent) { $null } else { $parent.FullName }
    }
    return $full
}

function Assert-BmxRelativeName {
    param([Parameter(Mandatory)][string]$Name)
    if ($Name -match '[\\:\x00-\x1f*?"<>|]' -or $Name.StartsWith('/') -or $Name.EndsWith('/')) {
        throw "Unsafe package path: $Name"
    }
    foreach ($part in $Name.Split('/')) {
        if (-not $part -or $part -eq '.' -or $part -eq '..' -or $part -match '[. ]$' -or
            $part -match '^(?i:con|prn|aux|nul|com[0-9]|lpt[0-9])(?:\.|$)') {
            throw "Unsafe package path: $Name"
        }
    }
}

function Get-BmxFiles {
    param([Parameter(Mandatory)][string]$Root)
    $rootFull = Assert-BmxNoReparsePoint $Root
    if (-not (Get-Item -LiteralPath $rootFull).PSIsContainer) { throw "Not a folder: $rootFull" }
    $pending = New-Object 'System.Collections.Generic.Stack[string]'
    $pending.Push($rootFull)
    $result = @{}
    $caseNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $entries = 0
    while ($pending.Count) {
        $directory = $pending.Pop()
        foreach ($item in Get-ChildItem -LiteralPath $directory -Force) {
            $entries++
            if ($entries -gt 2048) { throw 'The package has too many entries' }
            $null = Assert-BmxNoReparsePoint $item.FullName
            if ($item.PSIsContainer) { $pending.Push($item.FullName); continue }
            $relative = $item.FullName.Substring($rootFull.TrimEnd('\').Length + 1).Replace('\', '/')
            Assert-BmxRelativeName $relative
            if (-not $caseNames.Add($relative)) { throw "Case-colliding package paths: $relative" }
            if ($item.Length -gt 134217728) { throw "Package file exceeds its bound: $relative" }
            $result[$relative] = @{ bytes = [long]$item.Length; sha256 = (Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
        }
    }
    return $result
}

function Read-BmxInventory {
    param([Parameter(Mandatory)][string]$Path)
    $full = Assert-BmxNoReparsePoint $Path
    if ((Get-Item -LiteralPath $full).Length -gt 1048576) { throw 'Inventory exceeds its bound' }
    $record = Get-Content -LiteralPath $full -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -eq $record -or $record -is [Array] -or $record -is [string]) { throw 'Inventory must be a file map' }
    $result = @{}
    $caseNames = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    foreach ($property in $record.PSObject.Properties) {
        $name = $property.Name
        Assert-BmxRelativeName $name
        if (-not $caseNames.Add($name)) { throw "Duplicate inventory path: $name" }
        $value = $property.Value
        $fields = @($value.PSObject.Properties.Name)
        if ($fields.Count -ne 2 -or 'bytes' -notin $fields -or 'sha256' -notin $fields -or
            ($value.bytes -isnot [int] -and $value.bytes -isnot [long]) -or
            $value.bytes -lt 0 -or $value.bytes -gt 134217728 -or
            $value.sha256 -isnot [string] -or $value.sha256 -cnotmatch '^[0-9a-f]{64}$') {
            throw "Invalid inventory record: $name"
        }
        $result[$name] = @{ bytes = [long]$value.bytes; sha256 = $value.sha256 }
    }
    if (-not $result.Count -or $result.Count -gt 512) { throw 'Inventory has an invalid file count' }
    return $result
}

function Assert-BmxSameInventory {
    param([Parameter(Mandatory)][hashtable]$Actual, [Parameter(Mandatory)][hashtable]$Expected)
    if ($Actual.Count -ne $Expected.Count) { throw 'File inventory count differs' }
    foreach ($name in $Expected.Keys) {
        if (-not $Actual.ContainsKey($name) -or $Actual[$name].bytes -ne $Expected[$name].bytes -or
            $Actual[$name].sha256 -cne $Expected[$name].sha256) { throw "File identity differs: $name" }
    }
}

function Assert-BmxShippingPath {
    param([Parameter(Mandatory)][string]$Name)
    Assert-BmxRelativeName $Name
    if ($Name -cin @('Setup-BMX.ps1', 'Launch-BMX.ps1', 'README.md', 'LICENSE', 'THIRD-PARTY-NOTICES.md',
        'BUILD-PROVENANCE.json', 'expected-native-files.json', 'runtime-requirements.json', 'LICENSES/bcdec/LICENSE.txt',
        'LICENSES/miniz/LICENSE.txt', 'LICENSES/lz4/LICENSE', 'LICENSES/zstd/LICENSE', 'LICENSES/zstd/COPYING')) { return }
    if ($Name -ceq 'tools/dingosdk_bmx_native_pack_builder.exe') { return }
    if ($Name -cmatch '^mod/(?:README\.md|CREDITS\.md|reskate-plugin\.json|\.gitattributes)$') { return }
    if ($Name -cmatch '^mod/plugin/[a-z0-9_]+\.lua$') { return }
    if ($Name -cmatch '^mod/bike/(?:README\.md|bike-data\.json|pack-files\.json|bike-geometry\.npz|albedo\.png)$') { return }
    if ($Name -ceq 'prepared/parts/part-list.txt' -or $Name -ceq 'prepared/provenance.json') { return }
    $parts = 'frame|fork|rear_wheel|front_wheel|cranks|handlebars|left_pedal|right_pedal'
    if ($Name -cmatch "^prepared/parts/(?:$parts)\.(?:geom|tri|meshrecipe)$") { return }
    if ($Name -cmatch '^prepared/textures/(?:albedo|normal)\.(?:info|pixels)$') { return }
    throw "This file does not belong in a distributable setup package: $Name"
}

function Assert-BmxPackage {
    param([Parameter(Mandatory)][string]$Root)
    $full = Assert-BmxNoReparsePoint $Root
    $actual = Get-BmxFiles $full
    if (-not $actual.ContainsKey('package-files.json')) { throw 'package-files.json is required' }
    $actual.Remove('package-files.json')
    foreach ($name in $actual.Keys) { Assert-BmxShippingPath $name }
    $expected = Read-BmxInventory (Join-Path $full 'package-files.json')
    foreach ($name in $expected.Keys) { Assert-BmxShippingPath $name }
    Assert-BmxSameInventory $actual $expected
    $required = @('Setup-BMX.ps1', 'Launch-BMX.ps1', 'LICENSE', 'BUILD-PROVENANCE.json', 'LICENSES/bcdec/LICENSE.txt',
        'LICENSES/miniz/LICENSE.txt', 'LICENSES/lz4/LICENSE', 'LICENSES/zstd/LICENSE', 'LICENSES/zstd/COPYING',
        'mod/reskate-plugin.json', 'mod/plugin/main.lua', 'mod/CREDITS.md',
        'tools/dingosdk_bmx_native_pack_builder.exe', 'prepared/parts/part-list.txt',
        'prepared/textures/albedo.info', 'prepared/textures/albedo.pixels',
        'prepared/textures/normal.info', 'prepared/textures/normal.pixels')
    foreach ($part in @('frame','fork','rear_wheel','front_wheel','cranks','handlebars','left_pedal','right_pedal')) {
        foreach ($extension in @('geom','tri','meshrecipe')) { $required += "prepared/parts/$part.$extension" }
    }
    foreach ($name in $required) { if (-not $actual.ContainsKey($name)) { throw "Missing package input: $name" } }
    return $actual
}

function Assert-BmxProcessSnapshot {
    param([Parameter(Mandatory)][string[]]$Names)
    if ('System' -notin $Names) { throw 'Setup cannot see the Windows host processes. Run it from a normal Windows host session.' }
    $running = @($Names | Where-Object { $_ -in @('Skate','ReSkateLauncher') })
    if ($running.Count) { throw ('Close these apps before setup: ' + (($running | Sort-Object -Unique) -join ', ')) }
}

function Assert-BmxGameClosed {
    $names = @([System.Diagnostics.Process]::GetProcesses() | ForEach-Object { $_.ProcessName })
    Assert-BmxProcessSnapshot $names
}

function Assert-BmxRuntimeRequirements {
    param([Parameter(Mandatory)][string]$PackageRoot, [Parameter(Mandatory)][string]$GameRoot,
        [switch]$Required)
    $path = Join-Path $PackageRoot 'runtime-requirements.json'
    if (-not (Test-Path -LiteralPath $path)) {
        if ($Required) { throw 'Playable installation needs a publisher-qualified runtime-requirements.json' }
        return $null
    }
    $null = Assert-BmxNoReparsePoint $path
    if ((Get-Item -LiteralPath $path).Length -gt 65536) { throw 'Runtime requirements exceed their bound' }
    $record = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    $keys = @($record.PSObject.Properties.Name)
    if ($keys.Count -ne 6 -or @('schema','sdk_source_commit','runtime','launcher','permissions','qualification' | Where-Object { $_ -cnotin $keys }).Count -or
        ($record.schema -isnot [int] -and $record.schema -isnot [long]) -or $record.schema -ne 2 -or $record.sdk_source_commit -isnot [string] -or
        $record.sdk_source_commit -cnotmatch '^[0-9a-f]{40}$') { throw 'Invalid runtime requirements identity' }
    $pair = @{}
    foreach ($entry in @(@{key = 'runtime'; file = 'ReSkate.dll'}, @{key = 'launcher'; file = 'ReSkateLauncher.exe'})) {
        $binary = $record.($entry.key)
        $binaryKeys = @($binary.PSObject.Properties.Name)
        if ($binaryKeys.Count -ne 4 -or @('file','sdk_source_commit','bytes','sha256' | Where-Object { $_ -cnotin $binaryKeys }).Count -or
            $binary.file -isnot [string] -or $binary.sdk_source_commit -isnot [string] -or
            $binary.file -cne $entry.file -or $binary.sdk_source_commit -cne $record.sdk_source_commit -or
            ($binary.bytes -isnot [int] -and $binary.bytes -isnot [long]) -or
            $binary.bytes -le 0 -or $binary.bytes -gt 268435456 -or $binary.sha256 -isnot [string] -or
            $binary.sha256 -cnotmatch '^[0-9a-f]{64}$') { throw "Invalid qualified SDK binary identity: $($entry.file)" }
        $file = Assert-BmxNoReparsePoint (Join-Path $GameRoot $entry.file)
        if ((Get-Item -LiteralPath $file).Length -ne $binary.bytes -or
            (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() -cne $binary.sha256) {
            throw "The installed $($entry.file) is not the publisher-qualified SDK pair"
        }
        $pair[$entry.key] = @{file = $entry.file; sdk_source_commit = $binary.sdk_source_commit;
            bytes = [long]$binary.bytes; sha256 = $binary.sha256}
    }
    $qualificationKeys = @($record.qualification.PSObject.Properties.Name)
    if ($qualificationKeys.Count -ne 2 -or 'host' -cnotin $qualificationKeys -or 'native' -cnotin $qualificationKeys -or
        $record.qualification.host -isnot [bool] -or $record.qualification.native -isnot [bool]) {
        throw 'Invalid runtime qualification evidence'
    }
    if ($Required -and (-not $record.qualification.host -or -not $record.qualification.native)) {
        throw 'Playable installation requires both host and native runtime qualification'
    }
    $manifest = Get-Content -LiteralPath (Join-Path $PackageRoot 'mod/reskate-plugin.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $permissionSets = @()
    foreach ($permissions in @((,$record.permissions), (,$manifest.permissions))) {
        $value = $permissions[0]
        if ($value -isnot [Array] -or -not $value.Count) { throw 'Runtime and mod permissions must be nonempty arrays' }
        $names = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
        foreach ($name in $value) {
            if ($name -isnot [string] -or $name -cnotmatch '^[a-z][a-z0-9_]*(?:\.[a-z0-9_]+)*$' -or -not $names.Add($name)) {
                throw 'Runtime or mod permissions are invalid or duplicated'
            }
        }
        $permissionSets += ,$names
    }
    if (-not $permissionSets[0].SetEquals($permissionSets[1])) { throw 'The qualified runtime permissions do not match this mod manifest' }
    return @{schema = 2; sdk_source_commit = $record.sdk_source_commit; runtime = $pair.runtime; launcher = $pair.launcher;
        permissions = @($record.permissions); qualification = @{host = $record.qualification.host; native = $record.qualification.native}}
}

function Get-BmxRuntimeContractIdentity {
    param($Record)
    if ($null -eq $Record) { return 'absent' }
    $permissions = [string[]]@($Record.permissions)
    [Array]::Sort($permissions, [StringComparer]::Ordinal)
    return ([ordered]@{schema = $Record.schema; sdk_source_commit = $Record.sdk_source_commit;
        runtime = [ordered]@{file = $Record.runtime.file; sdk_source_commit = $Record.runtime.sdk_source_commit;
            bytes = [long]$Record.runtime.bytes; sha256 = $Record.runtime.sha256};
        launcher = [ordered]@{file = $Record.launcher.file; sdk_source_commit = $Record.launcher.sdk_source_commit;
            bytes = [long]$Record.launcher.bytes; sha256 = $Record.launcher.sha256};
        permissions = $permissions;
        qualification = [ordered]@{host = $Record.qualification.host; native = $Record.qualification.native}} |
        ConvertTo-Json -Depth 5 -Compress)
}

function Assert-BmxGameIdentity {
    param([Parameter(Mandatory)][string]$Root)
    $full = Assert-BmxNoReparsePoint $Root
    # Keep these identities with Engine/Game/Build/supported_build.h, the single supported build.
    $pins = @{
        'Skate.exe' = @{bytes = 144567168L; sha256 = 'fbce74d5e28ef525dbba2cb4adbebc13405bdbd88f31bc940bca45e4ae88b8f9'}
        'steam_api64.dll' = @{bytes = 300928L; sha256 = '88b55dc33bfe9d8f998b72bf7074ebe0d21318a0b6dfdcca3530cb1e0c102a39'}
    }
    foreach ($name in $pins.Keys) {
        $file = Assert-BmxNoReparsePoint (Join-Path $full $name)
        if ((Get-Item -LiteralPath $file).Length -ne $pins[$name].bytes -or
            (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() -cne $pins[$name].sha256) {
            throw "Setup requires the supported 20260929 game: $name differs"
        }
    }
    foreach ($relative in @('Data/layout.toc','Data/Win32/levels/game/dingolevel_root/dingolevel_root.toc',
        'Data/Win32/levels/game/bam_levelroot/bam_levelroot.toc')) {
        $null = Assert-BmxNoReparsePoint (Join-Path $full $relative)
    }
    return $pins
}

function Invoke-BmxBuilder {
    param([Parameter(Mandatory)][string]$Builder, [Parameter(Mandatory)][string[]]$Arguments)
    Assert-BmxGameClosed
    & $Builder @Arguments | Out-Host
    $code = $LASTEXITCODE
    Assert-BmxGameClosed
    if ($code -ne 0) { throw "The native pack builder refused this input (exit $code)" }
}

function Get-BmxDonorFiles {
    return @('.reskate-studio-patch','initfs_win32','layout.toc',
        'Win32/configurations/layout/initialinstallpackage/cas_01.cas',
        'Win32/levels/game/dingolevel_root/dingolevel_root.toc')
}

function Assert-BmxDonorIdentity {
    param([Parameter(Mandatory)][string]$Path)
    $full = Assert-BmxNoReparsePoint $Path
    $actual = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -cne 'd79b054e94265e892fa6318870e0e6d9bee1dd16cd112659b9797426d872dd49') {
        throw 'The existing local native FPV donor does not match its required identity; setup downloads nothing'
    }
    return $actual
}

function Expand-BmxLocalDonor {
    param([Parameter(Mandatory)][string]$Zip, [Parameter(Mandatory)][string]$Destination)
    $target = Assert-BmxNoReparsePoint $Destination -AllowMissing
    if (Test-Path -LiteralPath $target) { throw 'Donor extraction needs a new folder' }
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        $files = @{}
        $names = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        $total = 0L
        foreach ($entry in $archive.Entries) {
            $name = $entry.FullName
            if ($name.EndsWith('/')) {
                Assert-BmxRelativeName $name.TrimEnd('/')
                continue
            }
            Assert-BmxRelativeName $name
            if (-not $names.Add($name)) { throw "Duplicate donor entry: $name" }
            if ($name -cnotin (Get-BmxDonorFiles)) { throw "Unexpected donor entry: $name" }
            if ($entry.Length -gt 67108864) { throw 'Donor entry exceeds its extraction bound' }
            $total += $entry.Length
            if ($total -gt 134217728) { throw 'Donor exceeds its extraction bound' }
            $files[$name] = $entry
        }
        if ($files.Count -ne (Get-BmxDonorFiles).Count) { throw 'The native donor is incomplete' }
        # Validate the entire archive before creating an extraction directory.
        $null = [System.IO.Directory]::CreateDirectory($target)
        foreach ($name in $files.Keys) {
            $out = Join-Path $target $name
            $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($out))
            $entryStream = $files[$name].Open()
            try {
                $stream = [System.IO.File]::Open($out, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
                try { $entryStream.CopyTo($stream) } finally { $stream.Dispose() }
            } finally { $entryStream.Dispose() }
        }
    } finally { $archive.Dispose() }
}

function Assert-BmxNewOutput {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Package,
        [Parameter(Mandatory)][string]$Game)
    $full = Assert-BmxNoReparsePoint $Path -AllowMissing
    $parent = [System.IO.Directory]::GetParent($full)
    if (Test-Path -LiteralPath $full) { throw 'Output already exists; setup never replaces an existing mod' }
    if ($null -eq $parent -or -not (Test-Path -LiteralPath $parent.FullName -PathType Container)) {
        throw 'Output must be a new folder in an existing directory'
    }
    $packageFull = [System.IO.Path]::GetFullPath($Package).TrimEnd('\')
    $gameFull = [System.IO.Path]::GetFullPath($Game).TrimEnd('\')
    foreach ($blocked in @($packageFull, (Join-Path $gameFull 'Data'))) {
        if ($full.Equals($blocked, [StringComparison]::OrdinalIgnoreCase) -or
            $full.StartsWith($blocked + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Output cannot replace source or game data' }
    }
    if ($full.Equals($gameFull, [StringComparison]::OrdinalIgnoreCase)) { throw 'Output cannot replace the game folder' }
    return $full
}

function Remove-BmxOwnedStage {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Parent,
        [Parameter(Mandatory)][string]$Token)
    if (-not (Test-Path -LiteralPath $Path)) { return }
    $full = Assert-BmxNoReparsePoint $Path
    $expectedParent = Assert-BmxNoReparsePoint $Parent
    $info = Get-Item -LiteralPath $full
    if ($info.Parent.FullName -ine $expectedParent -or $info.Name -cne ('.reskate-bmx-setup-' + $Token) -or
        (Get-Content -LiteralPath (Join-Path $full '.owner') -Raw -Encoding UTF8) -cne $Token) {
        throw 'Setup cleanup refused a folder it does not own'
    }
    $null = Get-BmxFiles $full
    Remove-Item -LiteralPath $full -Recurse -Force
}

function Test-BmxSourceAdmitted {
    param([Parameter(Mandatory)][string]$Root)
    $text = Get-Content -LiteralPath (Join-Path $Root 'mod/plugin/main.lua') -Raw -Encoding UTF8
    return ($text -cmatch '(?m)^local EXPERIMENTAL_ADMITTED=true\s*$' -and
        $text -cmatch '(?m)^local SESSION_RENEWABLE=true\s*$')
}

function Get-BmxNativeFiles {
    param([Parameter(Mandatory)][string]$Root)
    $names = @('.reskate-studio-patch','layout.toc','BMX-NATIVE.txt',
        'Win32/configurations/layout/initialinstallpackage/cas_01.cas',
        'Win32/levels/game/dingolevel_root/dingolevel_root.toc')
    $result = @{}
    foreach ($name in $names) {
        $file = Assert-BmxNoReparsePoint (Join-Path $Root $name)
        $result[$name] = @{bytes = [long](Get-Item -LiteralPath $file).Length;
            sha256 = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()}
    }
    return $result
}

function Write-BmxPinnedStream {
    param([Parameter(Mandatory)][System.IO.Stream]$Stream, [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][long]$ExpectedBytes, [Parameter(Mandatory)][string]$ExpectedSha256)
    $target = Assert-BmxNoReparsePoint $Destination -AllowMissing
    if ($ExpectedBytes -le 0 -or $ExpectedBytes -gt 67108864) { throw 'Invalid pinned download size' }
    $file = [System.IO.File]::Open($target, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
    try {
        $buffer = New-Object byte[] 32768
        $total = 0L
        while (($read = $Stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $total += $read
            if ($total -gt $ExpectedBytes) { throw 'The donor download exceeds its pinned size' }
            $file.Write($buffer, 0, $read)
        }
        if ($total -ne $ExpectedBytes) { throw 'The donor download is incomplete' }
    } finally { $file.Dispose() }
    if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash.ToLowerInvariant() -cne $ExpectedSha256) {
        throw 'The donor download differs from the pinned upstream file'
    }
}

function Get-BmxDonorUrl {
    # This exact historical upstream blob was independently verified; it is a local setup input, not a release asset.
    return 'https://raw.githubusercontent.com/Dingo-Shenanigans/ReSkate/0dcbcb3a89dbda262dec9143c38e55371087dfdd/assets/builtin/fpv_drone.zip'
}

function Receive-BmxLocalDonor {
    param([Parameter(Mandatory)][string]$Destination)
    $url = Get-BmxDonorUrl
    $request = [System.Net.HttpWebRequest]::Create($url)
    $request.AllowAutoRedirect = $false
    $request.UseDefaultCredentials = $false
    $request.Timeout = 30000
    $request.ReadWriteTimeout = 30000
    $request.UserAgent = 'ReSkate-BMX-local-setup'
    $previousProtocol = [System.Net.ServicePointManager]::SecurityProtocol
    try {
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
        $response = $request.GetResponse()
        try {
            if ([int]$response.StatusCode -ne 200 -or
                ($response.ContentLength -ge 0 -and $response.ContentLength -ne 6037463)) {
                throw 'The pinned upstream donor response has an unexpected status or size'
            }
            $stream = $response.GetResponseStream()
            try {
                Write-BmxPinnedStream $stream $Destination 6037463 `
                    'd79b054e94265e892fa6318870e0e6d9bee1dd16cd112659b9797426d872dd49'
            } finally { $stream.Dispose() }
        } finally { $response.Dispose() }
    } finally { [System.Net.ServicePointManager]::SecurityProtocol = $previousProtocol }
}

function Invoke-BmxLocalSetup {
    param([ValidateSet('Check','Prepare','Install')][string]$Mode, [string]$PackageRoot,
        [string]$GameRoot, [string]$TemplateZip, [string]$Output, [string]$DonorOrigin = 'existing-local-file')
    if (-not $GameRoot -or -not $TemplateZip) { throw 'Choose the supported game folder and local native FPV ZIP' }
    Assert-BmxGameClosed
    $package = Assert-BmxNoReparsePoint $PackageRoot
    $game = Assert-BmxNoReparsePoint $GameRoot
    $donor = Assert-BmxNoReparsePoint $TemplateZip
    $packageFiles = Assert-BmxPackage $package
    $gamePins = Assert-BmxGameIdentity $game
    $donorHash = Assert-BmxDonorIdentity $donor
    $builder = Join-Path $package 'tools/dingosdk_bmx_native_pack_builder.exe'
    $admitted = Test-BmxSourceAdmitted $package
    $runtimeRequirements = Assert-BmxRuntimeRequirements $package $game -Required:($Mode -eq 'Install')
    $expectedPath = Join-Path $package 'expected-native-files.json'
    if ($Mode -eq 'Install' -and (-not $admitted -or -not (Test-Path -LiteralPath $expectedPath))) {
        throw 'Playable installation requires qualified admitted source and its exact native inventory'
    }
    Invoke-BmxBuilder $builder @('--check-game', $game)
    if ($Mode -eq 'Check') {
        Write-Output 'Local input checks passed. Runtime and in-game qualification are still required.'
        return
    }
    if (-not $Output) { throw 'Output is required and must name a new folder' }
    $target = Assert-BmxNewOutput $Output $package $game
    $parent = [System.IO.Path]::GetDirectoryName($target)
    $token = [guid]::NewGuid().ToString('N')
    $scratch = Join-Path $parent ('.reskate-bmx-setup-' + $token)
    $null = [System.IO.Directory]::CreateDirectory($scratch)
    [System.IO.File]::WriteAllText((Join-Path $scratch '.owner'), $token, (New-Object System.Text.UTF8Encoding($false)))
    try {
        $template = Join-Path $scratch 'donor'
        Expand-BmxLocalDonor $donor $template
        $native = Join-Path $scratch 'native'
        Invoke-BmxBuilder $builder @($template, (Join-Path $package 'prepared/parts'), $native,
            $game, (Join-Path $package 'prepared/textures'))
        Invoke-BmxBuilder $builder @('--check-own-names', $native, $template, $game)
        # The installed note carries the same attribution as the source, without a private-build label.
        Copy-Item -LiteralPath (Join-Path $package 'mod/CREDITS.md') -Destination (Join-Path $native 'BMX-NATIVE.txt') -Force
        $nativeFiles = Get-BmxNativeFiles $native
        if (Test-Path -LiteralPath $expectedPath) {
            $expected = Read-BmxInventory $expectedPath
            Assert-BmxSameInventory $nativeFiles $expected
        }
        $null = Assert-BmxGameIdentity $game
        $null = Assert-BmxRuntimeRequirements $package $game -Required:($Mode -eq 'Install')
        if ((Assert-BmxDonorIdentity $donor) -cne $donorHash) { throw 'The local donor changed during setup' }
        Assert-BmxSameInventory (Assert-BmxPackage $package) $packageFiles
        $stage = Join-Path $scratch 'BMX'
        $null = [System.IO.Directory]::CreateDirectory($stage)
        $installed = @{}
        foreach ($name in $packageFiles.Keys) {
            if (-not $name.StartsWith('mod/', [StringComparison]::Ordinal)) { continue }
            $relative = $name.Substring(4)
            $destination = Join-Path $stage $relative
            $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($destination))
            Copy-Item -LiteralPath (Join-Path $package $name) -Destination $destination
            $installed[$relative] = $packageFiles[$name]
        }
        foreach ($name in $nativeFiles.Keys) {
            $destination = Join-Path $stage $name
            $null = [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($destination))
            Copy-Item -LiteralPath (Join-Path $native $name) -Destination $destination
            $installed[$name] = $nativeFiles[$name]
        }
        Assert-BmxSameInventory (Get-BmxFiles $stage) $installed
        $receipt = @{schema = 1; kind = 'reskate-bmx-local-install'; mode = $Mode; source_admitted = $admitted;
            game_files = $gamePins; donor_sha256 = $donorHash; donor_origin = $DonorOrigin; files = $installed;
            runtime_requirements = $runtimeRequirements;
            package_manifest_sha256 = (Get-FileHash -LiteralPath (Join-Path $package 'package-files.json') -Algorithm SHA256).Hash.ToLowerInvariant()}
        [System.IO.File]::WriteAllText((Join-Path $stage 'LOCAL-INSTALL.json'),
            ($receipt | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
        Assert-BmxGameClosed
        $null = Assert-BmxNewOutput $target $package $game
        $finalRuntime = Assert-BmxRuntimeRequirements $package $game -Required:($Mode -eq 'Install')
        if ((Get-BmxRuntimeContractIdentity $finalRuntime) -cne (Get-BmxRuntimeContractIdentity $runtimeRequirements)) {
            throw 'The qualified runtime contract changed during setup; nothing was installed'
        }
        # Move refuses an existing destination, so setup never merges with another mod.
        [System.IO.Directory]::Move($stage, $target)
        Write-Output $(if ($Mode -eq 'Install') { "Installed qualified local files: $target" }
            else { "Prepared a local candidate without changing admission: $target" })
    } finally {
        Remove-BmxOwnedStage $scratch $parent $token
    }
}

function Invoke-BmxSetup {
    param([ValidateSet('Check','Prepare','Install')][string]$Mode, [string]$PackageRoot,
        [string]$GameRoot, [string]$TemplateZip, [switch]$DownloadDonor, [string]$Output)
    if ($DownloadDonor -and $TemplateZip) { throw 'Choose a local donor or the pinned upstream download, not both' }
    if (-not $DownloadDonor) {
        Invoke-BmxLocalSetup -Mode $Mode -PackageRoot $PackageRoot -GameRoot $GameRoot -TemplateZip $TemplateZip -Output $Output
        return
    }
    if (-not $GameRoot) { throw 'Choose the supported game folder before downloading the native donor' }
    Assert-BmxGameClosed
    $null = Assert-BmxPackage $PackageRoot
    $null = Assert-BmxGameIdentity $GameRoot
    $downloadParent = if ($Output) { [IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($Output)) }
        else { [IO.Path]::GetTempPath().TrimEnd('\') }
    $downloadParent = Assert-BmxNoReparsePoint $downloadParent
    $downloadToken = [guid]::NewGuid().ToString('N')
    $downloadStage = Join-Path $downloadParent ('.reskate-bmx-setup-' + $downloadToken)
    $null = [System.IO.Directory]::CreateDirectory($downloadStage)
    [IO.File]::WriteAllText((Join-Path $downloadStage '.owner'), $downloadToken, (New-Object Text.UTF8Encoding($false)))
    try {
        $download = Join-Path $downloadStage 'fpv-donor.zip'
        Receive-BmxLocalDonor $download
        Invoke-BmxLocalSetup -Mode $Mode -PackageRoot $PackageRoot -GameRoot $GameRoot -TemplateZip $download -Output $Output `
            -DonorOrigin (Get-BmxDonorUrl)
    } finally { Remove-BmxOwnedStage $downloadStage $downloadParent $downloadToken }
}

if ($MyInvocation.InvocationName -ne '.') {
    try { Invoke-BmxSetup -Mode $Mode -PackageRoot $PackageRoot -GameRoot $GameRoot -TemplateZip $TemplateZip -DownloadDonor:$DownloadDonor -Output $Output }
    catch { Write-Error ('BMX setup stopped: ' + $_.Exception.Message); exit 1 }
}
