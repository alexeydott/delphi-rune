[CmdletBinding()]
param(
    [string] $DelphiRoot = 'D:\Embarcadero RAD Studio\23.0',
    [string] $DemoExe = '',
    [switch] $Gui,
    [string] $GuiExe = '',
    [switch] $Robustness,
    [string] $RobustnessSeed = '',
    [string] $OutputDir = ''
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = $PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
$target = 'x86_64-pc-windows-msvc'
$targetDir = Join-Path $root 'target'
$toolchain = "1.99.1-$target"
$rustupHome = Join-Path $targetDir 'rustup-home'
$cargoHome = Join-Path $targetDir 'cargo-home'
$out = if (-not $OutputDir) { Join-Path $root 'build\win64' }
       elseif ([IO.Path]::IsPathRooted($OutputDir)) { [IO.Path]::GetFullPath($OutputDir) }
       else { [IO.Path]::GetFullPath((Join-Path $root $OutputDir)) }
$compiler = Join-Path $DelphiRoot 'bin\dcc64.exe'
$rtl = Join-Path $DelphiRoot 'lib\win64\release'
$core = Join-Path $root 'delphi'
$demo = Join-Path $core 'demo'
$tests = Join-Path $root 'tests\acceptance'
$runtimeCheck = Join-Path $tests 'check_runtime_win64.ps1'
$unitPath = "$rtl;$core;$demo"
$project = Join-Path $demo 'RuneHeadlessDemo.dpr'
$guiProject = Join-Path $demo 'RuneGuiDemo.dpr'
$atlasTests = Join-Path $tests 'RuneAtlasTests.dpr'
$robustProject = Join-Path $tests 'RuneRobustnessTests.dpr'
$buildGui = $Gui.IsPresent -or ($GuiExe -ne '')
$envTarget = $env:CARGO_TARGET_DIR
$oldRustupHome = $env:RUSTUP_HOME
$oldCargoHome = $env:CARGO_HOME
$oldBridgePath = $env:RUNE_BRIDGE_LIB_PATH
$oldRc = $env:RUNE_RC
$stage = $null
$completed = $false

function Assert-ExitCode([string] $Stage, [int] $Code) {
    if ($Code -ne 0) { throw "$Stage failed with exit code $Code." }
}

$prebuilt = if ($DemoExe) {
    (Get-Item -LiteralPath $DemoExe).FullName
} else { '' }

$prebuiltGui = if ($GuiExe) {
    (Get-Item -LiteralPath $GuiExe).FullName
} else { '' }

$needsCompiler = $Robustness.IsPresent -or (-not $prebuilt) -or ($buildGui -and (-not $prebuiltGui))
if ($needsCompiler -and (-not (Test-Path -LiteralPath $compiler -PathType Leaf) -or
    -not (Test-Path -LiteralPath (Join-Path $rtl 'FMX.Forms.dcu') -PathType Leaf))) {
    throw "Delphi Win64 compiler or FMX RTL not found under $DelphiRoot."
}

if ($buildGui -and (-not $prebuiltGui) -and (-not (Test-Path -LiteralPath $guiProject -PathType Leaf))) {
    throw "Delphi GUI project file not found: $guiProject."
}

if ($RobustnessSeed -and -not $Robustness) {
    throw '-RobustnessSeed requires -Robustness.'
}
if ($Robustness -and (-not (Test-Path -LiteralPath $robustProject -PathType Leaf))) {
    throw "Delphi robustness project file not found: $robustProject."
}

function Assert-Win64Gui([string] $Path) {
    $pe = [IO.File]::ReadAllBytes($Path)
    if ($pe.Length -lt 256 -or $pe[0] -ne 0x4D -or $pe[1] -ne 0x5A) {
        throw "Not a Windows executable: $Path."
    }
    $offset = [BitConverter]::ToInt32($pe, 60)
    if ($offset -lt 64 -or $offset -gt ($pe.Length - 94) -or
        [BitConverter]::ToUInt32($pe, $offset) -ne 0x4550 -or
        [BitConverter]::ToUInt16($pe, $offset + 4) -ne 0x8664 -or
        [BitConverter]::ToUInt16($pe, $offset + 24) -ne 0x020B -or
        [BitConverter]::ToUInt16($pe, $offset + 92) -ne 2) {
        throw "Expected an AMD64 PE32+ executable with the Windows GUI subsystem: $Path."
    }
}

if ($prebuilt) { Assert-RuneDelphiManifest $prebuilt }
if ($prebuiltGui) { Assert-Win64Gui $prebuiltGui; Assert-RuneDelphiManifest $prebuiltGui }

Push-Location -LiteralPath $root
try {
    if (-not (Get-Command rustup -ErrorAction SilentlyContinue)) {
        throw 'rustup is required. Install it from https://rustup.rs/ and reopen PowerShell.'
    }
    $env:CARGO_TARGET_DIR = $targetDir
    $env:RUSTUP_HOME = $rustupHome
    $env:CARGO_HOME = $cargoHome
    if (-not (Test-Path -LiteralPath (Join-Path $rustupHome "toolchains\$toolchain\bin\cargo.exe") -PathType Leaf)) {
        & rustup toolchain install $toolchain --profile minimal --no-self-update
        Assert-ExitCode 'Install the project-local Rust toolchain' $LASTEXITCODE
    }
    $env:RUNE_RC=Find-RuneResourceCompiler
    $runeSource=Initialize-RuneWin64Source $root
    $stage=New-RuneWin64BuildStage $root $runeSource
    Copy-RuneBuildInputs $root $stage
    $manifest=Join-Path $stage 'Cargo.toml'
    $cargoConfig=@('--config',(Join-Path $stage 'rune-patch.toml'))
    $features='live-render-switch,bench-telemetry'
    # Convert only the staged lock to the exact local Rune source.
    & rustup run $toolchain cargo @cargoConfig metadata --format-version 1 --filter-platform $target --manifest-path $manifest | Out-Null
    Assert-ExitCode 'Resolve patched Rune lock' $LASTEXITCODE
    Assert-RuneRegistryLock (Join-Path $root 'Cargo.lock') (Join-Path $stage 'Cargo.lock')
    & rustup run $toolchain cargo @cargoConfig test --locked --target $target --manifest-path $manifest --features $features
    Assert-ExitCode 'Rust tests' $LASTEXITCODE
    & rustup run $toolchain cargo @cargoConfig build --locked --release --target $target --manifest-path $manifest --features $features --lib --bin RuneRenderStress
    Assert-ExitCode 'Rust DLL and native stress build' $LASTEXITCODE

    [void] [IO.Directory]::CreateDirectory($out)
    $dcu = Join-Path $targetDir 'demo-dcc\headless'
    [void] [IO.Directory]::CreateDirectory($dcu)
    $exe = Join-Path $out 'RuneHeadlessDemo.exe'
    if ($prebuilt) {
        if (-not [string]::Equals($prebuilt, $exe, [StringComparison]::OrdinalIgnoreCase)) {
            Copy-Item -LiteralPath $prebuilt -Destination $exe -Force
        }
    } else {
        Invoke-RuneDelphiWin64Build $DelphiRoot $project $out $dcu
    }
    $dll = Join-Path $targetDir "$target\release\rune_bridge.dll"
    Assert-RuneBridgeVersion $root $dll
    & $runtimeCheck -Path @($dll, $exe,(Join-Path $targetDir "$target\release\RuneRenderStress.exe"))
    Copy-Item -LiteralPath (Join-Path $targetDir "$target\release\RuneRenderStress.exe") -Destination (Join-Path $out 'RuneRenderStressRust.exe') -Force
    Copy-Item -LiteralPath $dll -Destination (Join-Path $out 'rune_bridge.dll') -Force
    # Verify this build, not a copy supplied by the caller's PATH or bridge override.
    $env:RUNE_BRIDGE_LIB_PATH = Join-Path $out 'rune_bridge.dll'
    $licenses = Join-Path $out 'licenses'
    [void] [IO.Directory]::CreateDirectory($licenses)
    foreach ($notice in @('Rune-MIT.txt', 'Rune-SVG-BSD-3-Clause.txt', 'Inter-OFL.txt', 'roxmltree-MIT.txt', 'roxmltree-APACHE-2.0.txt')) {
        Copy-Item -LiteralPath (Join-Path $root "licenses\$notice") -Destination $licenses -Force
    }

    # A unique working directory prevents a stale PNG from passing this smoke test.
    $run = Join-Path $out ('smoke-' + [Guid]::NewGuid().ToString('N'))
    [void] [IO.Directory]::CreateDirectory($run)
    Push-Location -LiteralPath $run
    try {
        $cases = @(
            @{ Mode = @(); Name = 'headless_preview.png' },
            @{ Mode = @('--fmx'); Name = 'fmx_preview.png' }
        )
        foreach ($case in $cases) {
            $mode = $case.Mode
            & $exe @mode
            Assert-ExitCode "Delphi/Rust demo ($($case.Name))" $LASTEXITCODE
            $preview = Join-Path $run $case.Name
            $bytes = [IO.File]::ReadAllBytes($preview)
            if ($bytes.Length -lt 33 -or
                [BitConverter]::ToString($bytes, 0, 8) -ne '89-50-4E-47-0D-0A-1A-0A' -or
                [Text.Encoding]::ASCII.GetString($bytes, 12, 4) -ne 'IHDR') {
                throw "The demo did not produce a valid PNG header: $($case.Name)"
            }
        }
        foreach ($case in $cases) {
            Move-Item -LiteralPath (Join-Path $run $case.Name) -Destination (Join-Path $out $case.Name) -Force
        }
    } finally {
        Pop-Location
        # The demo may write extra evidence; never remove a nonempty directory here.
        if (@(Get-ChildItem -LiteralPath $run -Force).Count -eq 0) {
            Remove-Item -LiteralPath $run
        }
    }
    if ($buildGui) {
        $guiPath = Join-Path $out 'RuneGuiDemo.exe'
        $atlasAssets = Join-Path $out 'atlas-samples'
        [void] [IO.Directory]::CreateDirectory($atlasAssets)
        foreach ($asset in @('sample.atlas.json','alpine.png','dunes.png','tidal.png','midnight.png','mesa.png','polar.png')) {
            Copy-Item -LiteralPath (Join-Path $demo $asset) -Destination $atlasAssets -Force
        }
        if ($prebuiltGui) {
            if (-not [string]::Equals($prebuiltGui, $guiPath, [StringComparison]::OrdinalIgnoreCase)) {
                Copy-Item -LiteralPath $prebuiltGui -Destination $guiPath -Force
            }
        } else {
            $guiTestOut = Join-Path $targetDir 'delphi-gui-tests'
            [void] [IO.Directory]::CreateDirectory($guiTestOut)
            Invoke-RuneDelphiWin64Build $DelphiRoot $atlasTests $guiTestOut $guiTestOut
            Copy-Item -LiteralPath $dll -Destination (Join-Path $guiTestOut 'rune_bridge.dll') -Force
            & (Join-Path $guiTestOut 'RuneAtlasTests.exe') (Join-Path $atlasAssets 'sample.atlas.json') $guiTestOut
            Assert-ExitCode 'Delphi atlas tests' $LASTEXITCODE
            $guiDcu = Join-Path $targetDir 'demo-dcc\gui'
            [void] [IO.Directory]::CreateDirectory($guiDcu)
            Invoke-RuneDelphiWin64Build $DelphiRoot $guiProject $out $guiDcu
        }
        Assert-Win64Gui $guiPath
        & $runtimeCheck -Path $guiPath
        Write-Output "Win64 GUI demo: $guiPath"
    }
    if ($Robustness) {
        & python -B (Join-Path $tests 'verify_ribbon_controls_wave1.py') --bridge $env:RUNE_BRIDGE_LIB_PATH
        Assert-ExitCode 'Typed Ribbon ABI acceptance' $LASTEXITCODE
        $testOut = Join-Path $targetDir 'delphi-robustness'
        [void] [IO.Directory]::CreateDirectory($testOut)
        Invoke-RuneDelphiWin64Build $DelphiRoot $robustProject $testOut $testOut
        Copy-Item -LiteralPath $dll -Destination (Join-Path $testOut 'rune_bridge.dll') -Force
        $testExe = Join-Path $testOut 'RuneRobustnessTests.exe'
        if ($RobustnessSeed) { & $testExe $RobustnessSeed } else { & $testExe }
        Assert-ExitCode 'Delphi robustness tests' $LASTEXITCODE

        # Compile from source with complete boolean evaluation and receive real non-ASCII native IDs.
        $booleans=Join-Path $testOut 'sdk-bplus-dcu'
        [void][IO.Directory]::CreateDirectory($booleans)
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneSdkIdentityInputs.dproj') $testOut $booleans
        & (Join-Path $testOut 'RuneSdkIdentityInputs.exe')
        Assert-ExitCode 'Delphi B+ and Unicode SDK regressions' $LASTEXITCODE
        $waveUnits=Join-Path $testOut 'ribbon-wave-dcu'
        [void][IO.Directory]::CreateDirectory($waveUnits)
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneRibbonWaveTests.dproj') $testOut $waveUnits
        & (Join-Path $testOut 'RuneRibbonWaveTests.exe')
        Assert-ExitCode 'Delphi typed Ribbon values and events' $LASTEXITCODE

        # Use the actual installed FMX RTL as the geometry oracle. The Rust test
        # consumes fresh reference, resized, and hide-dock cases from Delphi.
        $layoutOracle = Join-Path $testOut 'fmx-layout-oracle-win64.json'
        & $testExe '--layout-oracle' $layoutOracle
        Assert-ExitCode 'Delphi FMX layout oracle' $LASTEXITCODE
        $oldLayoutOracle = $env:RUNE_FMX_LAYOUT_ORACLE
        try {
            $env:RUNE_FMX_LAYOUT_ORACLE = $layoutOracle
            & rustup run $toolchain cargo @cargoConfig test --locked --target $target --manifest-path $manifest --features $features real_delphi_fmx_layout_oracle -- --ignored --nocapture
            Assert-ExitCode 'Rune vs native FMX resize geometry' $LASTEXITCODE
        } finally {
            $env:RUNE_FMX_LAYOUT_ORACLE = $oldLayoutOracle
        }
    }
    Copy-Item -LiteralPath (Join-Path $root 'README.md') -Destination (Join-Path $out 'README.md') -Force
    Write-RuneWin64Manifest $out
    $completed=$true
    Write-Output "Verified Win64 demo: $exe"
    Write-Output "PNG previews: $(Join-Path $out 'headless_preview.png'), $(Join-Path $out 'fmx_preview.png')"
} finally {
    $env:CARGO_TARGET_DIR = $envTarget
    $env:RUSTUP_HOME = $oldRustupHome
    $env:CARGO_HOME = $oldCargoHome
    $env:RUNE_BRIDGE_LIB_PATH = $oldBridgePath
    $env:RUNE_RC = $oldRc
    Pop-Location
    if($stage -and $completed){Remove-RuneBuildStage $root $stage}
    elseif($stage){Write-Output "Retained stage for diagnostics: $stage"}
}