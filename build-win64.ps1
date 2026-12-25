[CmdletBinding()]
param(
    [string] $DelphiRoot = '',
    [string] $DemoExe = '',
    [switch] $Gui,
    [string] $GuiExe = '',
    [switch] $Robustness,
    [string] $RobustnessSeed = '',
    [string] $OutputDir = '',
    [string] $NativeCandidate
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = $PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
Assert-RuneBuildPython
$target = 'x86_64-pc-windows-msvc'
$targetDir = Join-Path $root 'target'
$toolchain = "1.99.1-$target"
$rustupHome = Join-Path $targetDir 'rustup-home'
$cargoHome = Join-Path $targetDir 'cargo-home'
$out = if (-not $OutputDir) { Join-Path $root 'build\win64' }
       elseif ([IO.Path]::IsPathRooted($OutputDir)) { [IO.Path]::GetFullPath($OutputDir) }
       else { [IO.Path]::GetFullPath((Join-Path $root $OutputDir)) }
$core = Join-Path $root 'delphi'
$demo = Join-Path $root 'examples\pascal'
$tests = Join-Path $root 'tests\acceptance'
$runtimeCheck = Join-Path $tests 'check_runtime_win64.ps1'
$project = Join-Path $demo 'RuneHeadlessDemo\RuneHeadlessDemo.dpr'
$guiProject = Join-Path $demo 'RuneGuiDemo\RuneGuiDemo.dpr'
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
$reuseNative = $PSBoundParameters.ContainsKey('NativeCandidate')
if ($reuseNative -and ([string]::IsNullOrWhiteSpace($NativeCandidate) -or $NativeCandidate -notmatch '^[A-Za-z]:[\\/]' -or
    [IO.Path]::GetFileName($NativeCandidate) -cne 'candidate-complete.json' -or
    -not (Test-Path -LiteralPath $NativeCandidate -PathType Leaf))) {
    throw '-NativeCandidate requires the absolute local path to a sealed candidate-complete.json.'
}

function Assert-ExitCode([string] $Stage, [int] $Code) {
    if ($Code -ne 0) { throw "$Stage failed with exit code $Code." }
}

$prebuilt = if ($DemoExe) {
    (Get-Item -LiteralPath $DemoExe).FullName
} else { '' }

$prebuiltGui = if ($GuiExe) {
    (Get-Item -LiteralPath $GuiExe).FullName
} else { '' }

$needsCompiler = $reuseNative -or $Robustness.IsPresent -or (-not $prebuilt) -or ($buildGui -and (-not $prebuiltGui))
if ($needsCompiler) {
    $DelphiRoot = Resolve-RuneDelphiRoot $DelphiRoot
    if (-not (Test-Path -LiteralPath (Join-Path $DelphiRoot 'lib\win64\release\FMX.Forms.dcu') -PathType Leaf)) {
        throw "Delphi Win64 FMX RTL not found under $DelphiRoot."
    }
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

# Copy the frozen bytes to a sibling first; a hash mismatch or locked binary
# leaves the previous file intact. The complete package uses its own rollback.
function Copy-VerifiedNativeLeaf([string]$Source,[string]$Destination,[string]$Sha256) {
    $pending = $Destination + '.' + [Guid]::NewGuid().ToString('N') + '.pending'
    try {
        [IO.File]::Copy($Source,$pending,$false)
        if ((Get-FileHash -LiteralPath $pending).Hash -ne $Sha256) {
            throw "Verified Rust artifact changed before installation: $Source"
        }
        if ([IO.File]::Exists($Destination)) {
            [IO.File]::Replace($pending,$Destination,[System.Management.Automation.Language.NullString]::Value)
        } else {
            [IO.File]::Move($pending,$Destination)
        }
    } finally {
        if ([IO.File]::Exists($pending)) { [IO.File]::Delete($pending) }
    }
}

if ($prebuilt) { Assert-RuneDelphiManifest $prebuilt }
if ($prebuiltGui) { Assert-Win64Gui $prebuiltGui; Assert-RuneDelphiManifest $prebuiltGui }

$oldEncodedRustFlags = $env:CARGO_ENCODED_RUSTFLAGS
$sourceLease=$null
Push-Location -LiteralPath $root
try {
    & python -B (Join-Path $root 'tools\generate_sdk_contract.py') --check
    Assert-ExitCode 'Validate generated SDK contract' $LASTEXITCODE
    if ($reuseNative) {
        # Fresh directory and freshly compiled Delphi code: never trust a previous oracle file.
        # This pure FMX branch does not load a bridge or write to the requested output directory.
        $stage = Join-Path $targetDir ('win64-build-stage-prebuilt-'+[Guid]::NewGuid().ToString('N'))
        $testOut = Join-Path $stage 'delphi-robustness'
        Invoke-RuneDelphiWin64Build $DelphiRoot $robustProject $testOut (Join-Path $testOut 'dcu')
        $testExe = Join-Path $testOut 'RuneRobustnessTests.exe'
        $layoutOracle = Join-Path $testOut 'fmx-layout-oracle-win64.json'
        & $testExe '--layout-oracle' $layoutOracle
        Assert-ExitCode 'Fresh Delphi FMX layout oracle for native candidate' $LASTEXITCODE
        $receiptJson = & python -B (Join-Path $root 'ci/stage_win_candidate.py') $NativeCandidate $layoutOracle
        Assert-ExitCode 'Validate sealed native candidate, current sources and FMX oracle' $LASTEXITCODE
    } else {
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
        $sourceLease=Enter-RuneWin64SourceLease $targetDir
        $runeSource=Initialize-RuneWin64Source $root -TargetDir $targetDir -SourceLease $sourceLease
        $releaseFlags = & python -B (Join-Path $root 'ci\native_release_paths.py') --target $target --shared $targetDir --upstream $runeSource
        Assert-ExitCode 'Prepare private-path remapping' $LASTEXITCODE
        $env:CARGO_ENCODED_RUSTFLAGS = $releaseFlags
        $stage=New-RuneWin64BuildStage $root $runeSource
        Copy-RuneBuildInputs $root $stage
        $manifest=Join-Path $stage 'Cargo.toml'
        $cargoConfig=@('--config',(Join-Path $stage 'rune-patch.toml'))
        $features='live-render-switch,bench-telemetry'
        # Convert only the staged lock to the exact local Rune source.
        & rustup run $toolchain cargo @cargoConfig metadata --format-version 1 --filter-platform $target --manifest-path $manifest | Out-Null
        Assert-ExitCode 'Resolve patched Rune lock' $LASTEXITCODE
        Assert-RuneRegistryLock (Join-Path $root 'Cargo.lock') (Join-Path $stage 'Cargo.lock')
        & rustup run $toolchain cargo @cargoConfig test -p rune_bridge -p rune-frame-meter --release --locked --target $target --manifest-path $manifest --features $features
        Assert-ExitCode 'Rust tests' $LASTEXITCODE
        # Only dependencies use the shared cache. The builder verifies the staged
        # manifest, primary build-script receipt, exact rustc leaves and feature set.
        $receiptJson=& python -B (Join-Path $root 'ci\cargo_win64_artifacts.py') --manifest $manifest --config (Join-Path $stage 'rune-patch.toml') --shared-build-dir $targetDir --toolchain $toolchain
        Assert-ExitCode 'Build and freeze canonical Rust leaves' $LASTEXITCODE
    }
    $receipt=$receiptJson | ConvertFrom-Json
    $dll=$receipt.leaves.rune_bridge.path
    $stress=$receipt.leaves.RuneRenderStress.path
    Assert-RuneBridgeVersion $root $dll
    & $runtimeCheck -Path @($dll,$stress)
    & python -B (Join-Path $tests 'verify_ribbon_controls_wave1.py') --bridge $dll --bridge-sha256 $receipt.leaves.rune_bridge.sha256
    Assert-ExitCode 'Canonical Rust candidate ABI and input hash' $LASTEXITCODE

    if($reuseNative){
        $stdNotice=Join-Path $rustupHome "toolchains\$toolchain\share\doc\rust\COPYRIGHT-library.html"
        & python -B (Join-Path $root 'ci/retail_win64_notices.py') bridge --project-root $stage --toolchain $toolchain --receipt $NativeCandidate --standard $stdNotice
    }else{
        & python -B (Join-Path $root 'ci/retail_win64_notices.py') bridge --project-root $stage --toolchain $toolchain --manifest $manifest --config $cargoConfig[1] --upstream $runeSource --leaf $dll --leaf $stress
    }
    Assert-ExitCode 'Bind license evidence to the exact DLL and Rust stress EXE' $LASTEXITCODE
    Assert-RuneWin64NoticeInputs $out @("rune_bridge.dll=$dll","RuneRenderStressRust.exe=$stress")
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
    & $runtimeCheck -Path $exe
    Copy-VerifiedNativeLeaf $stress (Join-Path $out 'RuneRenderStressRust.exe') $receipt.leaves.RuneRenderStress.sha256
    Copy-VerifiedNativeLeaf $dll (Join-Path $out 'rune_bridge.dll') $receipt.leaves.rune_bridge.sha256
    # Verify this build, not a copy supplied by the caller's PATH or bridge override.
    $env:RUNE_BRIDGE_LIB_PATH = Join-Path $out 'rune_bridge.dll'
    $licenses = Join-Path $out 'licenses'
    [void] [IO.Directory]::CreateDirectory($licenses)
    foreach($name in $RuneLegacyNotices){
        Copy-Item -LiteralPath (Join-Path $root "licenses/$name") -Destination $licenses -Force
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
        # One verified source-to-runtime mapping: full document art stays separate from Ribbon previews.
        & python -B (Join-Path $root 'ci/atlas_assets.py') --stage $atlasAssets
        Assert-ExitCode 'Stage Field Atlas document, Ribbon, six matching thumbnails and silent recording' $LASTEXITCODE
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
        $selftest=Start-Process -FilePath $guiPath -ArgumentList '--selftest' -WorkingDirectory $out -WindowStyle Hidden -Wait -PassThru
        Assert-ExitCode 'Installed Field Atlas ordinary and rich worksheet preflight' $selftest.ExitCode
        Write-Output "Win64 GUI demo: $guiPath"
    }
    if ($Robustness) {
        if (-not $reuseNative) {
            $testOut = Join-Path $targetDir 'delphi-robustness'
            [void] [IO.Directory]::CreateDirectory($testOut)
            Invoke-RuneDelphiWin64Build $DelphiRoot $robustProject $testOut $testOut
        }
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
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneManagedMenuWireTests.dproj') $testOut $waveUnits
        & (Join-Path $testOut 'RuneManagedMenuWireTests.exe')
        Assert-ExitCode 'Delphi managed-menu wire and exact owner identities' $LASTEXITCODE
        $dateUnits=Join-Path $testOut 'ribbon-date-mask-dcu'
        [void][IO.Directory]::CreateDirectory($dateUnits)
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneRibbonDateWireTests.dproj') $testOut $dateUnits
        & (Join-Path $testOut 'RuneRibbonDateWireTests.exe')
        Assert-ExitCode 'Delphi typed Ribbon civil date wire and routing' $LASTEXITCODE
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneAppliedMaskWireTests.dproj') $testOut $dateUnits
        & (Join-Path $testOut 'RuneAppliedMaskWireTests.exe')
        Assert-ExitCode 'Delphi applied Ribbon mask wire and local frame floor' $LASTEXITCODE
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneRibbonSourceApiProbe.dproj') $testOut $dateUnits
        & (Join-Path $testOut 'RuneRibbonSourceApiProbe.exe')
        Assert-ExitCode 'Delphi production Ribbon source API (no test override)' $LASTEXITCODE
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneTableCellModelTests.dproj') $testOut $waveUnits
        & (Join-Path $testOut 'RuneTableCellModelTests.exe')
        Assert-ExitCode 'Delphi owner-cell model and exact command receipts' $LASTEXITCODE
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneButtonFaceWireTests.dproj') $testOut $waveUnits
        & (Join-Path $testOut 'RuneButtonFaceWireTests.exe')
        Assert-ExitCode 'Delphi typed button-face wire' $LASTEXITCODE
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'mvvm/RuneProjectionButtonFaceTests.dproj') $testOut $waveUnits
        $faceEvidence = Join-Path $testOut ('button-face-' + [Guid]::NewGuid().ToString('N'))
        [void][IO.Directory]::CreateDirectory($faceEvidence)
        & (Join-Path $testOut 'RuneProjectionButtonFaceTests.exe') $dll $faceEvidence
        Assert-ExitCode 'Delphi actual native button-face projection' $LASTEXITCODE
        # The actual bounded VCL fixture needs a foreground interactive desktop.
        # Build it here; run --self-test explicitly under the local GUI acceptance lease.
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneVclManagedMenuTests.dproj') $testOut $waveUnits
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneVclPersistentMenuTests.dproj') $testOut $waveUnits
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneVclManagedOwnerCellTests.dproj') $testOut $waveUnits
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $tests 'RuneOwnerCellVclTests.dproj') $testOut $waveUnits

        if (-not $reuseNative) {
            # Use the actual installed FMX RTL as the geometry oracle. The Rust test
            # consumes fresh reference, resized, and hide-dock cases from Delphi.
            $layoutOracle = Join-Path $testOut 'fmx-layout-oracle-win64.json'
            & $testExe '--layout-oracle' $layoutOracle
            Assert-ExitCode 'Delphi FMX layout oracle' $LASTEXITCODE
            $oldLayoutOracle = $env:RUNE_FMX_LAYOUT_ORACLE
            try {
                $env:RUNE_FMX_LAYOUT_ORACLE = $layoutOracle
                & rustup run $toolchain cargo @cargoConfig test --release --locked --target $target --manifest-path $manifest --features $features real_delphi_fmx_layout_oracle -- --ignored --nocapture
                Assert-ExitCode 'Rune vs native FMX resize geometry' $LASTEXITCODE
            } finally {
                $env:RUNE_FMX_LAYOUT_ORACLE = $oldLayoutOracle
            }
        }
        # With -NativeCandidate the same Delphi oracle was freshly generated and verified before any retail copy.
    }
    Copy-Item -LiteralPath (Join-Path $root 'docs/WIN64-CORE.md') -Destination (Join-Path $out 'README.md') -Force
    Update-RuneWin64Notices $out
    Write-RuneWin64Manifest $out
    $completed=$true
    Write-Output "Verified Win64 demo: $exe"
    Write-Output "PNG previews: $(Join-Path $out 'headless_preview.png'), $(Join-Path $out 'fmx_preview.png')"
} finally {
    Exit-RuneWin64SourceLease $sourceLease
    $env:CARGO_ENCODED_RUSTFLAGS = $oldEncodedRustFlags
    $env:CARGO_TARGET_DIR = $envTarget
    $env:RUSTUP_HOME = $oldRustupHome
    $env:CARGO_HOME = $oldCargoHome
    $env:RUNE_BRIDGE_LIB_PATH = $oldBridgePath
    $env:RUNE_RC = $oldRc
    Pop-Location
    if($stage -and $completed){Remove-RuneBuildStage $root $stage}
    elseif($stage){Write-Output "Retained stage for diagnostics: $stage"}
}
