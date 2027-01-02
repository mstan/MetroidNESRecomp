<#
Build a local USA/NTSC Windows archive by default.
No ROM or player data ships. This script does not publish releases.

  powershell -File tools\make_release.ps1 -UsaRom F:\ROMs\metroid.nes -EuropeRom F:\ROMs\metroid-eu.nes
  powershell -File tools\make_release.ps1 -SkipBuild

Builds go through the engine packager, which builds the optimized release
profile and refuses to package any other tree (also under -SkipBuild).
Existing regional CMake caches retain engine/compiler overrides and ROM paths.
Use -Variant europe or both to include explicit Europe/PAL builds.
-HdPack names the Metroid HD 2.1.3 or 2.1.2 download (ZIP or folder). It is only read to
compile the cartridge its patch makes, and never packaged. A USA release needs it
once per build cache; without it the HD pack mod would run on the interpreter.
The default archive version comes from CMakeLists.txt (NESRECOMP_GAME_VERSION).
Use -Version to override it, or -ArchiveName to supply the complete filename.
#>
param(
    [ValidateSet('both', 'usa', 'europe')][string]$Variant = 'usa',
    [string]$UsaRom,
    [string]$EuropeRom,
    [string]$BuildDir,
    [string]$ArchiveName,
    [ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version,
    [string]$HdPack,
    [switch]$SkipBuild,
    [ValidateSet('', 'MinGW', 'MSVC')][string]$Toolchain = ''
)
$ErrorActionPreference = 'Stop'
if ($Variant -eq 'both' -and ($BuildDir -or $ArchiveName)) { throw 'Custom BuildDir/ArchiveName requires one explicit variant.' }
if ($ArchiveName -and ([IO.Path]::GetFileName($ArchiveName) -cne $ArchiveName -or -not $ArchiveName.EndsWith('.zip'))) { throw 'ArchiveName must be a ZIP filename.' }
$root = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
if (-not $Version -and -not $ArchiveName) {
    $versions = [regex]::Matches((Get-Content -LiteralPath (Join-Path $root 'CMakeLists.txt') -Raw),
        '(?m)^\s*set\(\s*NESRECOMP_GAME_VERSION\s+"(?<version>\d+\.\d+\.\d+)"(?:\s|\))')
    if ($versions.Count -ne 1) { throw 'Cannot read the project version from CMakeLists.txt. Supply -Version or -ArchiveName.' }
    $Version = $versions[0].Groups['version'].Value
}
$out = Join-Path $root 'release'
New-Item -ItemType Directory -Force -Path $out | Out-Null

function Get-CacheValue([string]$Cache, [string]$Name) {
    $match = [regex]::Match($Cache, '(?m)^' + [regex]::Escape($Name) + ':[^=]+=(.*)\r?$')
    if ($match.Success) { return $match.Groups[1].Value.TrimEnd("`r") }
    return ''
}
function Read-Cache([string]$Path) {
    if (Test-Path -LiteralPath $Path) { return Get-Content -LiteralPath $Path -Raw }
    return ''
}

$variants = if ($Variant -eq 'both') { @('usa', 'europe') } else { @($Variant) }
foreach ($region in $variants) {
    $build = if($BuildDir) { [IO.Path]::GetFullPath($(if([IO.Path]::IsPathRooted($BuildDir)){$BuildDir}else{Join-Path $root $BuildDir})) } else { Join-Path $root "build-cycle-$region" }
    $cachePath = Join-Path $build 'CMakeCache.txt'
    $cache = Read-Cache $cachePath
    $engineRoot = Get-CacheValue $cache 'NESRECOMP_ROOT'
    if (-not $engineRoot) { $engineRoot = Join-Path $root 'nesrecomp' }
    $ui = Get-CacheValue $cache 'NESRECOMP_RECOMP_UI'
    $rom = ''
    if (-not $SkipBuild) {
        $rom = if ($region -eq 'usa') { $UsaRom } else { $EuropeRom }
        if (-not $rom) { $rom = Get-CacheValue $cache 'NESRECOMP_ROM' }
        if (-not $rom) { $rom = Join-Path $root $(if ($region -eq 'usa') { 'metroid.nes' } else { 'metroid-eu.nes' }) }
        if (-not (Test-Path -LiteralPath $rom -PathType Leaf)) { throw "Missing $region ROM: $rom. Supply -UsaRom/-EuropeRom." }
        $rom = (Resolve-Path -LiteralPath $rom).Path
    }
    $crc = if ($region -eq 'usa') { '70080810' } else { '7751588d' }
    $label = if ($region -eq 'usa') { 'USA-NTSC' } else { 'Europe-PAL' }
    $wholeCrc = if ($region -eq 'usa') { 'A2C89CB9' } else { 'A591CC24' }
    # Filled by the stage hook from the built tree, then checked against the stage.
    $catalog = @{ Packages = ''; Manifests = @() }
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
and starts disabled.$(if ($region -eq 'usa') { "`nThe HD pack mod plays the Metroid HD pack you download from its creators: open Mods,`nHD pack, select the ZIP as it is and turn it on." }) Widescreen offers Fit, 16:9, 21:9 and 32:9, plus optional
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
    # Runs after the packager's build (or its -SkipBuild check), on the built tree.
    $stageHook = {
        param($stage, $bin)
        $built = Read-Cache $cachePath
        if ((Get-CacheValue $built 'METROID_VARIANT') -ne $region) {
            throw "Expected a $region build in $build; refusing mismatched artifacts."
        }
        $configuredSource = Get-CacheValue $built 'CMAKE_HOME_DIRECTORY'
        if (-not $configuredSource -or [IO.Path]::GetFullPath($configuredSource).TrimEnd('\') -ine $root.TrimEnd('\')) {
            throw 'Release packaging requires the normal game project, not a private wrapper source.'
        }
        if ($region -eq 'usa' -and -not (Get-CacheValue $built 'METROID_HD_PACK')) { throw 'A USA release needs -HdPack: its build has no program for the HD pack mod.' }
        if ((Get-CacheValue $built 'METROID_PROGRESSION_QA') -in @('ON','TRUE','1')) { throw 'Release packaging requires progression QA disabled.' }
        $packages = Join-Path $bin 'mods\packages'
        if (-not (Test-Path -LiteralPath $packages)) { throw "Missing release dependency: $packages" }
        $manifests = @(Get-ChildItem -LiteralPath $packages -Filter manifest.toml -File -Recurse)
        $expectedPackages = @('nesrecomp.widescreen', 'metroid.enhancement.voxel-first-person',
                              'nesrecomp.developer.replay')
        if ($region -eq 'usa') { $expectedPackages += 'metroid.hd' }
        $packageIds = @($manifests | ForEach-Object {
            $id = [regex]::Match((Get-Content -LiteralPath $_.FullName -Raw), '(?m)^id\s*=\s*"([^"]+)"')
            if (-not $id.Success) { throw "Missing package identity: $($_.FullName)" }
            $id.Groups[1].Value
        })
        if (@(Compare-Object $expectedPackages $packageIds).Count) { throw "Expected these packages: $($expectedPackages -join ', ')." }
        foreach ($manifest in $manifests) {
            $text = Get-Content -LiteralPath $manifest.FullName -Raw
            $targets = [regex]::Matches($text, '(?m)^rom_crc32\s*=\s*"([^"]+)"')
            if ($targets.Count -ne 1 -or $targets[0].Groups[1].Value -cne $crc) { throw "Wrong region in $($manifest.FullName)" }
        }
        if (Test-Path -LiteralPath (Join-Path $packages 'metroid.enhancement.voxel-diorama')) { throw 'Retired diorama package must not ship.' }
        # The archive's catalog is this build's regional catalog, not the unfiltered source one.
        $stagedMods = Join-Path $stage 'mods'
        if (Test-Path -LiteralPath $stagedMods) { Remove-Item -LiteralPath $stagedMods -Recurse -Force }
        New-Item -ItemType Directory -Path $stagedMods | Out-Null
        Copy-Item -LiteralPath $packages -Destination (Join-Path $stagedMods 'packages') -Recurse
        $catalog.Packages = $packages
        $catalog.Manifests = $manifests
    }
    $check = {
        param($stage)
        if (-not $catalog.Manifests.Count) { throw 'Regional catalog was not staged.' }
        foreach ($manifest in $catalog.Manifests) {
            $relative = $manifest.FullName.Substring($catalog.Packages.Length).TrimStart('\','/')
            $staged = Join-Path $stage "mods/packages/$relative"
            if (-not (Test-Path -LiteralPath $staged) -or (Get-FileHash -LiteralPath $manifest.FullName).Hash -ne (Get-FileHash -LiteralPath $staged).Hash) { throw 'Packaged regional catalog differs.' }
        }
    }
    $name=if($ArchiveName){$ArchiveName}else{"MetroidNESRecomp-$Version-$label-windows-x64.zip"}
    $packageArgs = @{
        ProjectRoot = $root; Target = 'MetroidNESRecomp'; Title = 'Metroid'; BuildDir = $build
        ArchiveName = $name; ReadmeText = $readme; AdditionalFiles = $extra
        StageHook = $stageHook; ValidateStage = $check
    }
    if ($SkipBuild) { $packageArgs.SkipBuild = $true } else {
        $packageArgs.Rom = $rom; $packageArgs.EngineRoot = $engineRoot; $packageArgs.RecompUi = $ui
        $packageArgs.CMakeArgs = @("-DMETROID_VARIANT=$region")
        if ($HdPack -and $region -eq 'usa') { $packageArgs.CMakeArgs += "-DMETROID_HD_PACK=$((Resolve-Path -LiteralPath $HdPack).Path)" }
        if ($Toolchain) { $packageArgs.Toolchain = $Toolchain }
    }
    & (Join-Path $engineRoot 'tools/package_cycle_windows.ps1') @packageArgs
}
