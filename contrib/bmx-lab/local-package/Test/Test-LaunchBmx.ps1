param([string]$ScratchParent = 'E:\RESKATE DEV')

$ErrorActionPreference = 'Stop'
$processNames = @([Diagnostics.Process]::GetProcesses() | ForEach-Object { $_.ProcessName })
if ('System' -notin $processNames -or @($processNames | Where-Object { $_ -in @('Skate','ReSkateLauncher') }).Count) {
    throw 'Launch contract tests require a complete closed Windows host session'
}
. (Join-Path $PSScriptRoot '../Launch-BMX.ps1')

$parent = Assert-BmxNoReparsePoint $ScratchParent
$token = [guid]::NewGuid().ToString('N')
$scratch = Join-Path $parent ('.reskate-bmx-setup-' + $token)
$null = [IO.Directory]::CreateDirectory($scratch)
[IO.File]::WriteAllText((Join-Path $scratch '.owner'), $token, (New-Object Text.UTF8Encoding($false)))
$script:assertions = 0
$script:startCalls = @()
$script:failStart = $false
$script:swapLauncher = $false
$script:fakeLocal = Join-Path $scratch 'appdata'
$script:game = Join-Path $scratch 'game'
$package = Join-Path $scratch 'package'
$script:launcherText = 'qualified launcher fixture'
$null = [IO.Directory]::CreateDirectory($script:fakeLocal)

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
function Read-OfflineSettingsEnvironment {
    $variables = [Environment]::GetEnvironmentVariables('Process')
    return @{present = $variables.Contains('RESKATE_OFFLINE_LOCAL_SETTINGS');
        value = $variables['RESKATE_OFFLINE_LOCAL_SETTINGS']}
}
function Set-OfflineSettingsEnvironment {
    param([hashtable]$State)
    if ($State.present) {
        [Environment]::SetEnvironmentVariable('RESKATE_OFFLINE_LOCAL_SETTINGS', $State.value, 'Process')
    } else {
        [Environment]::SetEnvironmentVariable('RESKATE_OFFLINE_LOCAL_SETTINGS', [System.Management.Automation.Language.NullString]::Value, 'Process')
    }
}
function Write-Fixture {
    param([string]$Path, [string]$Text = 'fixture')
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding($false)))
}

# Every executable fixture is text. These mocks prevent all builder and launcher execution.
function Assert-BmxGameIdentity { param([string]$Root) return @{fixture = 'supported-game'} }
function Get-BmxLaunchLocalAppData { return $script:fakeLocal }
function Invoke-BmxBuilder {
    param([string]$Builder, [string[]]$Arguments)
    if ($Arguments.Count -ne 2 -or $Arguments[0] -cne '--check-game' -or $Arguments[1] -cne $script:game) {
        throw 'Launch tried an unexpected native operation'
    }
    if ($script:swapLauncher) { Write-Fixture (Join-Path $script:game 'ReSkateLauncher.exe') 'swapped launcher' }
}
function Start-Process {
    param([string]$FilePath, [string]$ArgumentList, [string]$WorkingDirectory, [string]$WindowStyle, [switch]$PassThru)
    $script:startCalls += @{file = $FilePath; arguments = $ArgumentList; directory = $WorkingDirectory;
        window = $WindowStyle; offline_settings = [Environment]::GetEnvironmentVariable('RESKATE_OFFLINE_LOCAL_SETTINGS','Process');
        offline_settings_present = [Environment]::GetEnvironmentVariables('Process').Contains('RESKATE_OFFLINE_LOCAL_SETTINGS')}
    if ($script:failStart) { throw 'Synthetic start failure' }
    return [pscustomobject]@{Id = 4242}
}

function Seal-Fixture {
    $map = Get-BmxFiles $package
    $map.Remove('package-files.json')
    Write-Fixture (Join-Path $package 'package-files.json') ($map | ConvertTo-Json -Depth 5)
    $files = @{}
    foreach ($name in $map.Keys) { if ($name.StartsWith('mod/')) { $files[$name.Substring(4)] = $map[$name] } }
    foreach ($name in $script:native.Keys) { $files[$name] = $script:native[$name] }
    $proof = Get-Content -LiteralPath (Join-Path $package 'runtime-requirements.json') -Raw | ConvertFrom-Json
    $receipt = @{schema = 1; kind = 'reskate-bmx-local-install'; mode = 'Install'; source_admitted = $true;
        runtime_requirements = $proof; files = $files;
        package_manifest_sha256 = (Get-FileHash -LiteralPath (Join-Path $package 'package-files.json') -Algorithm SHA256).Hash.ToLowerInvariant()}
    Write-Fixture (Join-Path $script:game 'Mods/BMX/LOCAL-INSTALL.json') ($receipt | ConvertTo-Json -Depth 8)
}
function Assert-LaunchRefused {
    param([string]$Message)
    $count = $script:startCalls.Count
    $denied = Join-Path $script:fakeLocal 'ReSkate-BMX-denied'
    Assert-Refused { Invoke-BmxLaunch $package $script:game $denied } $Message
    Assert-Contract ($script:startCalls.Count -eq $count) 'A refused launch reached Start-Process'
}

$previousEnvironment = Read-OfflineSettingsEnvironment
try {
    $names = @('Setup-BMX.ps1','Launch-BMX.ps1','LICENSE','BUILD-PROVENANCE.json','LICENSES/bcdec/LICENSE.txt',
        'LICENSES/miniz/LICENSE.txt','LICENSES/lz4/LICENSE','LICENSES/zstd/LICENSE','LICENSES/zstd/COPYING',
        'tools/dingosdk_bmx_native_pack_builder.exe','prepared/parts/part-list.txt',
        'prepared/textures/albedo.info','prepared/textures/albedo.pixels','prepared/textures/normal.info','prepared/textures/normal.pixels',
        'mod/CREDITS.md')
    foreach ($part in @('frame','fork','rear_wheel','front_wheel','cranks','handlebars','left_pedal','right_pedal')) {
        foreach ($extension in @('geom','tri','meshrecipe')) { $names += "prepared/parts/$part.$extension" }
    }
    foreach ($name in $names) { Write-Fixture (Join-Path $package $name) }
    $entry = "local EXPERIMENTAL_ADMITTED=true`nlocal SESSION_RENEWABLE=true`n"
    Write-Fixture (Join-Path $package 'mod/plugin/main.lua') $entry
    Write-Fixture (Join-Path $package 'mod/reskate-plugin.json') '{"permissions":["input","world.physics"]}'
    foreach ($name in (Get-BmxFiles (Join-Path $package 'mod')).Keys) {
        Write-Fixture (Join-Path $script:game ('Mods/BMX/' + $name)) (Get-Content -LiteralPath (Join-Path $package ('mod/' + $name)) -Raw)
    }
    Write-Fixture (Join-Path $script:game 'ReSkate.dll') 'qualified runtime fixture'
    Write-Fixture (Join-Path $script:game 'ReSkateLauncher.exe') $script:launcherText
    foreach ($name in @('.reskate-studio-patch','layout.toc','BMX-NATIVE.txt',
        'Win32/configurations/layout/initialinstallpackage/cas_01.cas','Win32/levels/game/dingolevel_root/dingolevel_root.toc')) {
        Write-Fixture (Join-Path $script:game ('Mods/BMX/' + $name)) $name
    }
    $script:native = Get-BmxNativeFiles (Join-Path $script:game 'Mods/BMX')
    $nativeJson = $script:native | ConvertTo-Json -Depth 4
    Write-Fixture (Join-Path $package 'expected-native-files.json') $nativeJson
    $requirements = @{schema = 2; sdk_source_commit = ('a' * 40); permissions = @('input','world.physics');
        qualification = @{host = $true; native = $true}}
    foreach ($binary in @(@{key = 'runtime';file = 'ReSkate.dll'},@{key = 'launcher';file = 'ReSkateLauncher.exe'})) {
        $path = Join-Path $script:game $binary.file
        $requirements[$binary.key] = @{file = $binary.file; sdk_source_commit = ('a' * 40);
            bytes = [long](Get-Item -LiteralPath $path).Length; sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()}
    }
    $runtimeJson = $requirements | ConvertTo-Json -Depth 6
    Write-Fixture (Join-Path $package 'runtime-requirements.json') $runtimeJson
    Seal-Fixture

    $profile = Join-Path $script:fakeLocal 'ReSkate-BMX'
    [Environment]::SetEnvironmentVariable('RESKATE_OFFLINE_LOCAL_SETTINGS','previous-value','Process')
    $result = Invoke-BmxLaunch $package $script:game $profile
    Assert-Contract ($result.Id -eq 4242 -and $script:startCalls.Count -eq 1) 'A qualified mocked launch was refused'
    $call = $script:startCalls[0]
    Assert-Contract ($call.file -ceq (Join-Path $script:game 'ReSkateLauncher.exe')) 'The launch selected another executable'
    Assert-Contract ($call.directory -ceq $script:game) 'The launch used another game directory'
    Assert-Contract ($call.arguments -ceq ('"--no-update" "--offline" "--dev-data-root" "' + $profile + '"')) 'The launch arguments did not isolate offline updates and user data'
    Assert-Contract ($call.window -ceq 'Normal') 'The requested interactive launcher was hidden'
    Assert-Contract ($call.offline_settings -ceq '1') 'The child did not inherit the requested local settings mode'
    Assert-Contract ([Environment]::GetEnvironmentVariable('RESKATE_OFFLINE_LOCAL_SETTINGS','Process') -ceq 'previous-value') 'Launch did not restore the prior process environment'
    Assert-Contract (Test-Path -LiteralPath (Join-Path $profile '.reskate-bmx-profile.json')) 'The isolated profile was not marked for safe reuse'
    Assert-Contract (-not (Test-Path -LiteralPath (Join-Path $script:fakeLocal 'ReSkate'))) 'Launch created or changed the normal profile'

    $script:failStart = $true
    Assert-Refused { Invoke-BmxLaunch $package $script:game $profile } 'Synthetic process-start failure was ignored'
    Assert-Contract ([Environment]::GetEnvironmentVariable('RESKATE_OFFLINE_LOCAL_SETTINGS','Process') -ceq 'previous-value') 'A failed start leaked process environment changes'
    $script:failStart = $false
    foreach ($initial in @(@{name = 'absent'; present = $false; value = $null},
        @{name = 'empty'; present = $true; value = ''}, @{name = 'selected'; present = $true; value = '1'})) {
        foreach ($fails in @($false, $true)) {
            Set-OfflineSettingsEnvironment $initial
            $before = Read-OfflineSettingsEnvironment
            Assert-Contract ($before.present -eq $initial.present) ('The fixture did not establish environment presence: ' + $initial.name)
            if ($initial.present) {
                Assert-Contract ($before.value -ceq $initial.value) ('The fixture did not establish the environment value: ' + $initial.name)
            }
            $script:failStart = $fails
            $count = $script:startCalls.Count
            if ($fails) {
                Assert-Refused { Invoke-BmxLaunch $package $script:game $profile } 'The environment failure case did not reach the mocked start failure'
            } else {
                $null = Invoke-BmxLaunch $package $script:game $profile
            }
            Assert-Contract ($script:startCalls.Count -eq $count + 1) 'The environment case did not reach exactly one mocked launch'
            $call = $script:startCalls[-1]
            Assert-Contract ($call.offline_settings_present -and $call.offline_settings -ceq '1') 'The mocked launch did not observe the selected environment flag'
            $after = Read-OfflineSettingsEnvironment
            Assert-Contract ($after.present -eq $initial.present) ('Launch changed environment presence: ' + $initial.name)
            if ($initial.present) {
                Assert-Contract ($after.value -ceq $initial.value) ('Launch changed the environment value: ' + $initial.name)
            }
        }
    }
    $script:failStart = $false

    Assert-Refused { Assert-BmxLaunchProfile (Join-Path $script:fakeLocal 'ReSkate') $script:game } 'The normal profile was accepted'
    Assert-Refused { Assert-BmxLaunchProfile (Join-Path $scratch 'ReSkate-BMX') $script:game } 'A non-sibling profile was accepted'
    Write-Fixture (Join-Path $script:fakeLocal 'ReSkate-BMX-unowned/user-edit.json') 'keep'
    Assert-Refused { Assert-BmxLaunchProfile (Join-Path $script:fakeLocal 'ReSkate-BMX-unowned') $script:game -Initialize } 'An existing unowned profile was accepted'
    Assert-Contract ((Get-Content -LiteralPath (Join-Path $script:fakeLocal 'ReSkate-BMX-unowned/user-edit.json') -Raw) -ceq 'keep') 'An unowned profile edit changed'
    Write-Fixture (Join-Path $profile 'ReSkateLauncher.settings.json') '{"arguments":"-dataPath other"}'
    Assert-Refused { Invoke-BmxLaunch $package $script:game $profile } 'Saved extra game arguments bypassed the selected mod folder'

    Write-Fixture (Join-Path $script:game 'ReSkateLauncher.exe') 'wrong launcher'
    Assert-LaunchRefused 'A mismatched launcher started'
    Write-Fixture (Join-Path $script:game 'ReSkateLauncher.exe') $script:launcherText
    foreach ($change in @({param($r) $r.launcher.sdk_source_commit = ('b' * 40)},
        {param($r) $r.qualification.native = $false}, {param($r) $r.schema = 1})) {
        $bad = $runtimeJson | ConvertFrom-Json
        & $change $bad
        Write-Fixture (Join-Path $package 'runtime-requirements.json') ($bad | ConvertTo-Json -Depth 6)
        Seal-Fixture
        Assert-LaunchRefused 'An unmatched or unqualified SDK pair started'
    }
    Write-Fixture (Join-Path $package 'runtime-requirements.json') $runtimeJson
    Write-Fixture (Join-Path $package 'mod/plugin/main.lua') "local EXPERIMENTAL_ADMITTED=false`nlocal SESSION_RENEWABLE=false`n"
    Seal-Fixture
    Assert-LaunchRefused 'Closed package admission was bypassed'
    Write-Fixture (Join-Path $package 'mod/plugin/main.lua') $entry
    Seal-Fixture
    $receiptPath = Join-Path $script:game 'Mods/BMX/LOCAL-INSTALL.json'
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
    $receipt.mode = 'Prepare'
    Write-Fixture $receiptPath ($receipt | ConvertTo-Json -Depth 8)
    Assert-LaunchRefused 'A preparation receipt was treated as a playable installation'
    Seal-Fixture
    Write-Fixture (Join-Path $script:game 'Mods/BMX/layout.toc') 'changed native data'
    Assert-LaunchRefused 'Changed installed native data bypassed its qualified inventory'
    Write-Fixture (Join-Path $script:game 'Mods/BMX/layout.toc') 'layout.toc'
    $script:swapLauncher = $true
    Assert-LaunchRefused 'A launcher swapped during validation reached Start-Process'
    $script:swapLauncher = $false
    Write-Fixture (Join-Path $script:game 'ReSkateLauncher.exe') $script:launcherText
    Assert-Contract (-not (Test-Path -LiteralPath (Join-Path $script:fakeLocal 'ReSkate'))) 'A refused launch touched the normal profile'

    # Model the attributes of a junction without creating one or requiring link privileges.
    $script:mockReparsePath = $null
    function Get-BmxLaunchEntryAttributes {
        param([string]$Path)
        if ($script:mockReparsePath -and $Path -ieq $script:mockReparsePath) {
            return ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)
        }
        return [IO.File]::GetAttributes($Path)
    }
    $normalEdit = Join-Path $script:fakeLocal 'ReSkate/profiles/user-edit.json'
    Write-Fixture $normalEdit 'normal profile edit'
    $linkedProfile = Join-Path $script:fakeLocal 'ReSkate-BMX-links'
    $null = Assert-BmxLaunchProfile $linkedProfile $script:game -Initialize
    foreach ($child in @('profiles','Game')) {
        $script:mockReparsePath = Join-Path $linkedProfile $child
        $null = [IO.Directory]::CreateDirectory($script:mockReparsePath)
        $count = $script:startCalls.Count
        Assert-Refused { Invoke-BmxLaunch $package $script:game $linkedProfile } 'A descendant profile junction was accepted'
        Assert-Contract ($script:startCalls.Count -eq $count) 'A descendant profile junction reached Start-Process'
        Assert-Contract ((Get-Content -LiteralPath $normalEdit -Raw) -ceq 'normal profile edit') 'A rejected profile link changed normal user files'
        $script:mockReparsePath = $null
    }
    $cacheChild = Join-Path $script:game 'ModData/Default/foreign-cache'
    $null = [IO.Directory]::CreateDirectory($cacheChild)
    foreach ($path in @((Join-Path $script:game 'ModData'), (Join-Path $script:game 'ModData/Default'), $cacheChild)) {
        $script:mockReparsePath = $path
        $count = $script:startCalls.Count
        Assert-Refused { Invoke-BmxLaunch $package $script:game $linkedProfile } 'A linked automatic ModData path was accepted'
        Assert-Contract ($script:startCalls.Count -eq $count) 'A linked automatic ModData path reached Start-Process'
        $script:mockReparsePath = $null
    }

    # Inject the simulated link after the initial profile and cache checks have passed.
    $script:originalInstalledCheck = (Get-Item Function:\Assert-BmxInstalledForLaunch).ScriptBlock
    $script:installedCheckCalls = 0
    $script:lateLinkPath = $null
    function Assert-BmxInstalledForLaunch {
        param([string]$PackageRoot, [string]$GameRoot, [string]$ModFolder, [hashtable]$PackageFiles, $RuntimeProof)
        $result = & $script:originalInstalledCheck @PSBoundParameters
        $script:installedCheckCalls++
        if ($script:installedCheckCalls -eq 2) {
            $null = [IO.Directory]::CreateDirectory($script:lateLinkPath)
            $script:mockReparsePath = $script:lateLinkPath
        }
        return $result
    }
    foreach ($late in @((Join-Path $linkedProfile 'profiles'), $cacheChild)) {
        $script:installedCheckCalls = 0
        $script:lateLinkPath = $late
        $count = $script:startCalls.Count
        Assert-Refused { Invoke-BmxLaunch $package $script:game $linkedProfile } 'A link introduced after initial validation bypassed the final boundary'
        Assert-Contract ($script:installedCheckCalls -eq 2) 'The late-link test did not reach the final boundary'
        Assert-Contract ($script:startCalls.Count -eq $count) 'A late link reached Start-Process'
        Assert-Contract ((Get-Content -LiteralPath $normalEdit -Raw) -ceq 'normal profile edit') 'A late link changed the normal profile'
        $script:mockReparsePath = $null
    }
    Write-Output "BMX matched launch contract: $script:assertions assertions passed. Start-Process and the native builder were mocked."
} finally {
    Set-OfflineSettingsEnvironment $previousEnvironment
    Remove-BmxOwnedStage $scratch $parent $token
}
