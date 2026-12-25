[CmdletBinding()]
param(
    [string] $DelphiRoot = '',
    [string] $OutputDir = '',
    [string] $FontPath = '',
    [string] $PatchedRuneSource = '',
    [switch] $KeepStage
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=$PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
$DelphiRoot = Resolve-RuneDelphiRoot $DelphiRoot
$target='x86_64-pc-windows-msvc'
$toolchain="1.99.1-$target"
$targetDir=Join-Path $root 'target'
$stage=Join-Path $targetDir ('rune-compare-build-'+[Guid]::NewGuid().ToString('N'))
$native=Join-Path $root 'examples\rust\rune-compare-native\Cargo.toml'
$demo=Join-Path $root 'examples\pascal'
$out=if ($OutputDir) {[IO.Path]::GetFullPath($OutputDir)} else {Join-Path $root 'build\win64'}
[void][IO.Directory]::CreateDirectory($stage)
$names=@('RuneCompareFmx.exe','RuneCompareBridge.exe','RuneCompareNative.exe')
$bridge=Join-Path $out 'rune_bridge.dll'
Assert-RuneBridgeVersion $root $bridge
function Check([string] $what) {
    if($LASTEXITCODE -ne 0){throw "$what failed (exit $LASTEXITCODE)"}
}
function FileHash([string]$p){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
$completed=$false
$old=@{RUSTUP_HOME=$env:RUSTUP_HOME;CARGO_HOME=$env:CARGO_HOME;CARGO_TARGET_DIR=$env:CARGO_TARGET_DIR}
$sourceLease=$null
Push-Location -LiteralPath $root
try {
        $env:RUSTUP_HOME=Join-Path $targetDir 'rustup-home'
        $env:CARGO_HOME=Join-Path $targetDir 'cargo-home'
        $env:CARGO_TARGET_DIR=$targetDir
        $compiler=Join-Path $DelphiRoot 'bin\dcc64.exe'
        $rtl=Join-Path $DelphiRoot 'lib\win64\release'
        foreach($source in @($compiler,$native,(Join-Path $rtl 'FMX.Forms.dcu'))){
            if(-not(Test-Path -LiteralPath $source -PathType Leaf)){throw "Missing build input: $source"}
        }
        if($PatchedRuneSource){
            Assert-RuneOrdinaryPath $PatchedRuneSource
            $expected=[IO.Path]::GetFullPath((Join-Path $targetDir 'rune-patched-d2cf2fd'))
            if(-not [string]::Equals([IO.Path]::GetFullPath($PatchedRuneSource),$expected,[StringComparison]::OrdinalIgnoreCase)){
                throw 'The benchmark must use the same canonical Rune source as rune_bridge.dll.'
            }
        }
        $sourceLease=Enter-RuneWin64SourceLease $targetDir
        $runePath=Initialize-RuneWin64Source $root -TargetDir $targetDir -SourceLease $sourceLease
        $nc=Join-Path $stage 'examples\rust\rune-compare-native'
        [void][IO.Directory]::CreateDirectory($nc)
        $nativeDir=Split-Path -Parent $native
        Copy-Item -LiteralPath (Join-Path $nativeDir 'Cargo.toml'),(Join-Path $nativeDir 'Cargo.lock'),(Join-Path $nativeDir 'main.rs') -Destination $nc
        Copy-RuneFrameMeterSources $root $stage
        # The stand has its own nested workspace. Give the sibling meter its own
        # staged workspace root so Cargo does not ascend into the retail checkout.
        [IO.File]::WriteAllLines((Join-Path $stage 'Cargo.toml'),
            @('[workspace]', 'members = ["crates/rune-frame-meter"]', 'resolver = "2"'), [Text.UTF8Encoding]::new($false))
        $native=Join-Path $nc 'Cargo.toml'
        $cfg=Join-Path $stage 'rune-patch.toml'
        $safePath=$runePath.Replace('\','/')
        $cfgText=@('[patch."https://github.com/anomalyco/rune"]',
            ('rune = {{ path = "{0}/crates/rune" }}' -f $safePath),
            ('rune-host = {{ path = "{0}/crates/rune-host" }}' -f $safePath),
            ('rune-kit-core = {{ path = "{0}/crates/rune-kit-core" }}' -f $safePath))
        [IO.File]::WriteAllLines($cfg,$cfgText,[Text.UTF8Encoding]::new($false))
        $cargoConfig=@('--config',$cfg)
        $metadataJson = & rustup run $toolchain cargo @cargoConfig metadata --format-version 1 --filter-platform $target --manifest-path $native
        Check 'Resolve staged patched-source lockfile'
        $metadata = $metadataJson | ConvertFrom-Json
        $meter = @($metadata.packages | Where-Object name -eq 'rune-frame-meter')
        if ($metadata.workspace_root -ne $nc -or $meter.Count -ne 1 -or
            $meter[0].manifest_path -ne (Join-Path $stage 'crates\rune-frame-meter\Cargo.toml')) {
            throw 'Cargo did not resolve the isolated native comparison and staged frame meter.'
        }
        Assert-RuneRegistryLock (Join-Path $nativeDir 'Cargo.lock') (Join-Path $nc 'Cargo.lock')
        if(-not $FontPath){$FontPath=Join-Path $runePath 'crates\rune\assets\Inter-Regular.ttf'}
        & rustup run $toolchain cargo @cargoConfig test --locked --target $target --manifest-path $native
        Check 'Pure native Rune tests'
        & python -B (Join-Path $root 'ci/retail_win64_notices.py') standalone --manifest $native --project-root $stage --upstream $runePath --config $cfg --toolchain $toolchain --subject rune-compare-native --binary RuneCompareNative.exe --shared $targetDir --out-leaf (Join-Path $stage 'RuneCompareNative.exe')
        Check 'Pure native Rune release and matching independent license inventory'

        foreach($name in @('RuneCompareFmx','RuneCompareBridge')){
            $unitOut=Join-Path $stage ('dcu-'+$name);[void][IO.Directory]::CreateDirectory($unitOut)
            Push-Location -LiteralPath $demo
            try {
                Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $demo "$name\$name.dproj") $stage $unitOut
            } finally {Pop-Location}
        }
        if(-not $FontPath){
            $fontCandidates=@(Get-ChildItem -LiteralPath (Join-Path $env:CARGO_HOME 'git\checkouts') -Directory -ErrorAction Stop |
                Where-Object Name -Like 'rune-*' | ForEach-Object {
                    Get-ChildItem -LiteralPath $_.FullName -Directory | Where-Object Name -EQ 'd2cf2fd' | ForEach-Object {
                        Join-Path $_.FullName 'crates\rune\assets\Inter-Regular.ttf'
                    }
                } | Where-Object {Test-Path -LiteralPath $_ -PathType Leaf})
            if($fontCandidates.Count -ne 1){throw 'Use -FontPath with pinned Rune Inter-Regular.ttf'}
            $FontPath=$fontCandidates[0]
        }
    if(-not(Test-Path -LiteralPath $FontPath -PathType Leaf)){throw "Missing Inter font: $FontPath"}
    Copy-Item -LiteralPath $FontPath -Destination (Join-Path $stage 'Inter-Regular.ttf')
    $names+='Inter-Regular.ttf'
    & (Join-Path $root 'tests\acceptance\check_runtime_win64.ps1') -Path @($names | Where-Object {$_ -Match '\.(exe|dll)$'} | ForEach-Object {Join-Path $stage $_})
    # Never overwrite unrelated existing font files.
    $existingFont=Join-Path $out 'Inter-Regular.ttf'
    if((Test-Path -LiteralPath $existingFont) -and (FileHash $existingFont) -ne (FileHash (Join-Path $stage 'Inter-Regular.ttf'))){
        throw "Different existing $existingFont; choose another output directory."
    }
    $running=@(Get-Process RuneCompareFmx,RuneCompareBridge,RuneCompareNative -ErrorAction SilentlyContinue)
    if($running.Count -ne 0){throw 'Close only the benchmark programs before installation.'}
    Assert-RuneWin64NoticeInputs $out @("RuneCompareNative.exe=$(Join-Path $stage 'RuneCompareNative.exe')")
    [void][IO.Directory]::CreateDirectory($out)
    $rollback=Join-Path $stage 'before-install';[void][IO.Directory]::CreateDirectory($rollback)
    foreach($name in $names){
        $dest=Join-Path $out $name
        if(Test-Path -LiteralPath $dest -PathType Leaf){Copy-Item -LiteralPath $dest -Destination $rollback}
    }
    try {
        foreach($name in $names){
            $dest=Join-Path $out $name
            Copy-Item -LiteralPath (Join-Path $stage $name) -Destination $dest -Force
            if((FileHash $dest) -ne (FileHash (Join-Path $stage $name))){throw "Copy SHA mismatch: $name"}
        }
        Update-RuneWin64Notices $out
    } catch {
        foreach($name in $names){
            $dest=Join-Path $out $name;$prior=Join-Path $rollback $name
            if(Test-Path -LiteralPath $prior -PathType Leaf){Copy-Item -LiteralPath $prior -Destination $dest -Force}
            elseif(Test-Path -LiteralPath $dest -PathType Leaf){Remove-Item -LiteralPath $dest -Force}
        }
        throw
    }
    $licenseOut=Join-Path $out 'licenses';[void][IO.Directory]::CreateDirectory($licenseOut)
    foreach($notice in @('Rune-MIT.txt','Rune-SVG-BSD-3-Clause.txt','Inter-OFL.txt')){
        Copy-Item -LiteralPath (Join-Path $root "licenses\$notice") -Destination $licenseOut -Force
    }
    Write-RuneWin64Manifest $out
    Write-Output "Installed independent comparison at $out; all bridge-based apps use the installed rune_bridge.dll (not replaced)."
    Write-Output "Run benchmarks\rune-compare\run_compare.py for measurements/validation."
    $completed=$true
} finally {
    Exit-RuneWin64SourceLease $sourceLease
    foreach($key in $old.Keys){[Environment]::SetEnvironmentVariable($key,$old[$key],'Process')}
    Pop-Location
    if($completed -and -not $KeepStage -and (Test-Path -LiteralPath $stage -PathType Container)){
        $resolved=(Resolve-Path -LiteralPath $stage).Path
        $expected=[IO.Path]::GetFullPath($stage)
        $parent=(Resolve-Path -LiteralPath $targetDir).Path.TrimEnd([char]92)+[char]92
        if($resolved -ne $expected -or -not $resolved.StartsWith($parent,[StringComparison]::OrdinalIgnoreCase) -or (Split-Path -Leaf $resolved) -notlike 'rune-compare-build-*'){throw 'Invalid cleanup stage'}
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }elseif(-not $completed -or $KeepStage){Write-Output "Retained stage for diagnostics/rollback: $stage"}
}
