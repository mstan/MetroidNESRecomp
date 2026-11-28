<#
Build a local USA/NTSC Windows cycle preview archive by default.
No ROM or player data ships. This script does not publish releases.

  powershell -File tools\make_release.ps1 -UsaRom F:\ROMs\metroid.nes -EuropeRom F:\ROMs\metroid-eu.nes
  powershell -File tools\make_release.ps1 -SkipBuild

Existing regional CMake caches retain engine/compiler overrides and ROM paths.
Use -Variant europe or both to include explicit Europe/PAL builds.
#>
param(
    [ValidateSet('both', 'usa', 'europe')][string]$Variant = 'usa',
    [string]$UsaRom,
    [string]$EuropeRom,
    [string]$BuildDir,
    [string]$ArchiveName,
    [switch]$SkipBuild
)
$ErrorActionPreference = 'Stop'
if ($Variant -eq 'both' -and ($BuildDir -or $ArchiveName)) { throw 'Custom BuildDir/ArchiveName requires one explicit variant.' }
if ($ArchiveName -and ([IO.Path]::GetFileName($ArchiveName) -cne $ArchiveName -or -not $ArchiveName.EndsWith('.zip'))) { throw 'ArchiveName must be a ZIP filename.' }
$root = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
$out = Join-Path $root 'release'
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Get-CacheValue([string]$Cache, [string]$Name) {
    $match = [regex]::Match($Cache, '(?m)^' + [regex]::Escape($Name) + ':[^=]+=(.*)\r?$')
    if ($match.Success) { return $match.Groups[1].Value.TrimEnd("`r") }
    return ''
}

if (-not $SkipBuild) {
    $cmake = 'C:\Program Files\CMake\bin\cmake.exe'
    if (-not (Test-Path -LiteralPath $cmake)) {
        $cmake = (Get-Command cmake.exe -ErrorAction Stop).Source
    }
}
$variants = if ($Variant -eq 'both') { @('usa', 'europe') } else { @($Variant) }
foreach ($region in $variants) {
    $build = if($BuildDir) { [IO.Path]::GetFullPath($(if([IO.Path]::IsPathRooted($BuildDir)){$BuildDir}else{Join-Path $root $BuildDir})) } else { Join-Path $root "build-cycle-$region" }
    $cachePath = Join-Path $build 'CMakeCache.txt'
    $cache = if (Test-Path -LiteralPath $cachePath) { Get-Content -LiteralPath $cachePath -Raw } else { '' }
    if (-not $SkipBuild) {
        $rom = if ($region -eq 'usa') { $UsaRom } else { $EuropeRom }
        if (-not $rom) { $rom = Get-CacheValue $cache 'NESRECOMP_ROM' }
        if (-not $rom) { $rom = Join-Path $root $(if ($region -eq 'usa') { 'metroid.nes' } else { 'metroid-eu.nes' }) }
        if (-not (Test-Path -LiteralPath $rom -PathType Leaf)) { throw "Missing $region ROM: $rom. Supply -UsaRom/-EuropeRom." }
        $rom = (Resolve-Path -LiteralPath $rom).Path
        $engine=Get-CacheValue $cache 'NESRECOMP_ROOT'
        if (-not $engine) { $engine=Join-Path $root 'nesrecomp' }
        $ui=Get-CacheValue $cache 'NESRECOMP_RECOMP_UI'
        & (Join-Path $engine 'tools/build_cycle_windows.ps1') -ProjectRoot $root -Rom $rom -BuildDir $build -EngineRoot $engine -RecompUi $ui -CMakeArgs @("-DMETROID_VARIANT=$region")
        $cache = Get-Content -LiteralPath $cachePath -Raw
    }
    if ((Get-CacheValue $cache 'NESRECOMP_BACKEND') -ne 'cycle' -or (Get-CacheValue $cache 'METROID_VARIANT') -ne $region) {
        throw "Expected a cycle $region build in $build; refusing legacy or mismatched artifacts."
    }
    $configuredSource = Get-CacheValue $cache 'CMAKE_HOME_DIRECTORY'
    if (-not $configuredSource -or [IO.Path]::GetFullPath($configuredSource).TrimEnd('\') -ine $root.TrimEnd('\')) {
        throw 'Release packaging requires the normal game project, not a private wrapper source.'
    }
    if ((Get-CacheValue $cache 'NESRECOMP_ENABLE_TRACE') -notin @('OFF','FALSE','0') -or
        (Get-CacheValue $cache 'METROID_PROGRESSION_QA') -in @('ON','TRUE','1')) { throw 'Release packaging requires tracing and progression QA disabled.' }
    $bin = if(Test-Path -LiteralPath (Join-Path $build 'Release\MetroidNESRecomp.exe')) {Join-Path $build 'Release'} else {$build}
    $exe = Join-Path $bin 'MetroidNESRecomp.exe'
    $packages = Join-Path $bin 'mods\packages'
    foreach ($dependency in @($exe, (Join-Path $bin 'SDL2.dll'), (Join-Path $bin 'assets'), $packages)) {
        if (-not (Test-Path -LiteralPath $dependency)) { throw "Missing release dependency: $dependency" }
    }
    $crc = if ($region -eq 'usa') { '70080810' } else { '7751588d' }
    $label = if ($region -eq 'usa') { 'USA-NTSC' } else { 'Europe-PAL' }
    $wholeCrc = if ($region -eq 'usa') { 'A2C89CB9' } else { 'A591CC24' }
    $manifests = @(Get-ChildItem -LiteralPath $packages -Filter manifest.toml -File -Recurse)
    $expectedPackages = @('metroid.enhancement.widescreen', 'metroid.enhancement.voxel-first-person',
                          'nesrecomp.developer.replay', 'nesrecomp.twitch-chat')
    $packageIds = @($manifests | ForEach-Object {
        $id = [regex]::Match((Get-Content -LiteralPath $_.FullName -Raw), '(?m)^id\s*=\s*"([^"]+)"')
        if (-not $id.Success) { throw "Missing package identity: $($_.FullName)" }
        $id.Groups[1].Value
    })
    if (@(Compare-Object $expectedPackages $packageIds).Count) { throw 'Expected the two game packages and generated replay/chat packages.' }
    foreach ($manifest in $manifests) {
        $text = Get-Content -LiteralPath $manifest.FullName -Raw
        $targets = [regex]::Matches($text, '(?m)^rom_crc32\s*=\s*"([^"]+)"')
        if ($targets.Count -ne 1 -or $targets[0].Groups[1].Value -cne $crc) { throw "Wrong region in $($manifest.FullName)" }
    }
    if (Test-Path -LiteralPath (Join-Path $packages 'metroid.enhancement.voxel-diorama')) { throw 'Retired diorama package must not ship.' }
    $engineRoot = Get-CacheValue $cache 'NESRECOMP_ROOT'
    if (-not $engineRoot) { $engineRoot = Join-Path $root 'nesrecomp' }
        $readme = @"
Metroid - $label cycle preview

No ROM is included. On first launch, choose your matching Metroid ROM.
Whole-file CRC32: $wholeCrc. Headerless PRG+CHR CRC32: $crc.
Use the separate USA/NTSC or Europe/PAL package for the other region.

Arrow keys: D-pad. Z: A/jump. X: B/shoot. Enter: Start. Backslash: Select.
Escape: settings/menu. Hold Tab: fast-forward. F8/F9: save/load cycle state.
F11: fullscreen. F12: screenshot. Gamepads and remapping are supported.

Passwords save automatically to metroid.srm with a rolling history in
metroid_password_log.txt. Existing password sidecars remain usable. The
launcher SAVE panel lets you review/edit your password, and CONTINUE prefills
it in the game. Legacy binary states cannot be loaded by this cycle build;
passwords carry progress between backends. --no-save disables persistence.

Metroid Widescreen starts enabled with adaptive Fit for fresh profiles.
Saved player choices are preserved. Voxel 3D (first person) remains optional
and starts disabled. Widescreen offers Fit, 16:9, 21:9 and 32:9, plus optional
viewport actors, expanded sprites and reduced slowdown. These enhancements
remain experimental; see WIDESCREEN.md for their coverage and limitations.
First-person camera: numpad 8/2 pitch, 4/6 yaw, 7/9 roll, +/- field of view,
1/3 sprite scale, 0 toggle, 5 reset.

This is a development preview. Brief regression routes and playtests do not
cover every room, boss or ending. See CYCLE-MIGRATION.md and RELEASE_NOTES.md.

Startup logs and crash dumps are automatic. After a failure, send the diagnostics
folder beside the executable. See DIAGNOSTICS.md; Collect-Diagnostics.cmd also
captures Windows loader failures.
"@
    $extra=@{'licenses/Game-PERMISSIONS.md'=(Join-Path $root 'PERMISSIONS.md')}
    foreach ($doc in 'WIDESCREEN.md','RELEASE_NOTES.md','CYCLE-MIGRATION.md') { $extra[$doc]=Join-Path $root $doc }
    $check = {
        param($stage)
        foreach ($manifest in $manifests) {
            $relative = $manifest.FullName.Substring($packages.Length).TrimStart('\','/')
            $staged = Join-Path $stage "mods/packages/$relative"
            if (-not (Test-Path -LiteralPath $staged) -or (Get-FileHash -LiteralPath $manifest.FullName).Hash -ne (Get-FileHash -LiteralPath $staged).Hash) { throw 'Packaged regional catalog differs.' }
        }
    }
    $name=if($ArchiveName){$ArchiveName}else{"MetroidNESRecomp-$label-cycle-preview-windows-x64.zip"}
    & (Join-Path $engineRoot 'tools/package_cycle_windows.ps1') -ProjectRoot $root -Target MetroidNESRecomp -Title Metroid -BuildDir $build -SkipBuild -ArchiveName $name -ReadmeText $readme -AdditionalFiles $extra -ValidateStage $check -PackageRoot $packages
}
