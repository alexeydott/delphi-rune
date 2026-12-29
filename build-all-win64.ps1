[CmdletBinding()]
param([string]$DelphiRoot='', [switch]$StageOnly, [string]$NativeCandidate, [switch]$EmbeddedGuiAcceptance)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=$PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
$DelphiRoot = Resolve-RuneDelphiRoot $DelphiRoot
$nativeArgs = @{}
if ($PSBoundParameters.ContainsKey('NativeCandidate')) {
    if ([string]::IsNullOrWhiteSpace($NativeCandidate)) { throw '-NativeCandidate requires a sealed candidate-complete.json path.' }
    $nativeArgs['NativeCandidate'] = $NativeCandidate
}
$stage=Join-Path $root ('target\win64-build-stage-package-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
$completed=$false
try {
    & (Join-Path $root 'build-win64.ps1') -DelphiRoot $DelphiRoot -Gui -Robustness -OutputDir $stage @nativeArgs
    & (Join-Path $root 'build-render-stress-win64.ps1') -DelphiRoot $DelphiRoot -OutputDir $stage
    & (Join-Path $root 'build-rune-compare-win64.ps1') -DelphiRoot $DelphiRoot -OutputDir $stage
    & (Join-Path $root 'build-rune-animation-win64.ps1') -DelphiRoot $DelphiRoot -OutputDir $stage
    & (Join-Path $root 'build-ru-signs-win64.ps1') -DelphiRoot $DelphiRoot -OutputDir $stage
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'examples\pascal\RuneGridDemo\RuneGridDemo.dproj') $stage (Join-Path $root 'target\demo-mcp\RuneGridDemo\Win64\Release\dcu')
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'examples\pascal\RuneRibbonDemo\RuneRibbonDemo.dproj') $stage (Join-Path $root 'target\demo-mcp\RuneRibbonDemo\Win64\Release\dcu')
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'examples\pascal\RuneRibbonGallery\RuneRibbonGallery.dproj') $stage (Join-Path $root 'target\demo-mcp\RuneRibbonGallery\Win64\Release\dcu')
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'examples\pascal\RuneThemeDemo\RuneThemeDemo.dproj') $stage (Join-Path $root 'target\demo-mcp\RuneThemeDemo\Win64\Release\dcu')
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'examples\pascal\RuneControlGallery\RuneControlGallery.dproj') $stage (Join-Path $root 'target\demo-mcp\RuneControlGallery\Win64\Release\dcu')
    foreach($name in @('RuneHybridVcl','RuneHybridFmx','RuneControllerDemo','RuneMvvmExample','RuneProjectionVcl')){
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root "examples\pascal\$name\$name.dproj") $stage (Join-Path $root "target\demo-mcp\$name\Win64\Release\dcu")
    }
    Update-RuneWin64Notices $stage
    & (Join-Path $root 'build-mfc-converter-win64.ps1') -DelphiRoot $DelphiRoot -OutputDir $stage -Test -Bridge (Join-Path $stage 'rune_bridge.dll')
    $sampleOut=Join-Path $stage 'ribbon-samples'
    [void][IO.Directory]::CreateDirectory($sampleOut)
    & python -B (Join-Path $root 'ci/ribbon_demo_assets.py') --stage $sampleOut
    if($LASTEXITCODE -ne 0){throw 'Could not stage the declared Ribbon Gallery payload.'}
    $priorRibbonLib=$env:RUNE_BRIDGE_LIB_PATH
    try {
        $env:RUNE_BRIDGE_LIB_PATH=Join-Path $stage 'rune_bridge.dll'
        & (Join-Path $root 'tests/acceptance/mvvm/Test-RuneMvvmWin64.ps1') -DelphiRoot $DelphiRoot -Library $env:RUNE_BRIDGE_LIB_PATH
        $modelTest=Start-Process -FilePath (Join-Path $stage 'RuneMvvmExample.exe') -ArgumentList '--selftest' -WorkingDirectory $stage -WindowStyle Hidden -Wait -PassThru
        if($modelTest.ExitCode -ne 0){throw "Delphi MVVM selftest failed: $($modelTest.ExitCode)"}
        $gridTest=Start-Process -FilePath (Join-Path $stage 'RuneGridDemo.exe') -ArgumentList '--selftest' -WorkingDirectory $stage -WindowStyle Hidden -Wait -PassThru
        if($gridTest.ExitCode -ne 0){throw "Grid detached owner selftest failed: $($gridTest.ExitCode)"}
        $ribbonTest=Start-Process -FilePath (Join-Path $stage 'RuneRibbonDemo.exe') -ArgumentList '--selftest' -WorkingDirectory $stage -WindowStyle Hidden -Wait -PassThru
        if($ribbonTest.ExitCode -ne 0){throw "Ribbon Delphi selftest failed: $($ribbonTest.ExitCode)"}
        $galleryTest=Start-Process -FilePath (Join-Path $stage 'RuneRibbonGallery.exe') -ArgumentList '--selftest' -WorkingDirectory $stage -WindowStyle Hidden -Wait -PassThru
        if($galleryTest.ExitCode -ne 0){throw "Ribbon gallery selftest failed: $($galleryTest.ExitCode)"}
        $themeTest=Start-Process -FilePath (Join-Path $stage 'RuneThemeDemo.exe') -ArgumentList '--selftest' -WorkingDirectory $stage -WindowStyle Hidden -Wait -PassThru
        if($themeTest.ExitCode -ne 0){throw "Delphi theme selftest failed: $($themeTest.ExitCode)"}
        $controlTest=Start-Process -FilePath (Join-Path $stage "RuneControlGallery.exe") -ArgumentList "--selftest" -WorkingDirectory $stage -WindowStyle Hidden -Wait -PassThru
        if($controlTest.ExitCode -ne 0){throw "Control gallery selftest failed: $($controlTest.ExitCode)"}
        & python -B (Join-Path $root 'tests/acceptance/controller/verify_win64_stage.py') --bin $stage --work-parent (Join-Path $root 'target')
        if($LASTEXITCODE -ne 0){throw 'Controller headless or VCL projection self-test failed on the staged DLL.'}
    } finally { $env:RUNE_BRIDGE_LIB_PATH=$priorRibbonLib }
    $qa=Join-Path $root ('target\win64-build-stage-controller-qa-'+[Guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($qa)
    $qaComplete=$false
    try {
        $lib=Join-Path $stage 'rune_bridge.dll'
        if ($EmbeddedGuiAcceptance) {
            # Requires a local RAD/Win64 installation and a usable embedded GPU; never ship these QA binaries.
            foreach ($toolkit in 'Fmx', 'Vcl') {
                $starter = "RuneController${toolkit}Example"
                $project = Join-Path $root "examples/pascal/$starter/$starter.dproj"
                Invoke-RuneDelphiWin64Build $DelphiRoot $project $qa (Join-Path $qa "$starter-dcu")
                $exe = Join-Path $qa "$starter.exe"
                $kind = $toolkit.ToLowerInvariant()
                & python -B (Join-Path $root "tests/acceptance/controller/$kind/example_smoke.py") --exe $exe --lib $lib --out (Join-Path $qa "$kind-healthy")
                if ($LASTEXITCODE -ne 0) { throw "$toolkit starter healthy GUI acceptance failed." }
                & python -B (Join-Path $root 'tests/acceptance/controller/surface_recovery_win64.py') --toolkit $kind --exe $exe --lib $lib --out (Join-Path $qa "$kind-recovery")
                if ($LASTEXITCODE -ne 0) { throw "$toolkit starter embedded recovery failed." }
            }
        }
        & python -B (Join-Path $root 'tests/acceptance/controller/run_controller.py') $lib --rad $DelphiRoot --output (Join-Path $qa 'controller')
        if($LASTEXITCODE -ne 0){throw 'Portable controller regression suite failed.'}
        & python -B (Join-Path $root 'tests/acceptance/controller/run_integrated_pure.py') --rad $DelphiRoot --output (Join-Path $qa 'integrated-pure')
        if($LASTEXITCODE -ne 0){throw 'Integrated owner grid detached regression suite failed.'}
        foreach($test in @('RuneProjectionTests','RuneProjectionLayoutTests')){
            Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root "tests\acceptance\$test.dproj") $qa (Join-Path $qa "$test-dcu")
            & (Join-Path $qa "$test.exe")
            if($LASTEXITCODE -ne 0){throw "$test failed."}
        }
        $fixed=Join-Path $qa 'RuneProjectionTests.exe'; $responsive=Join-Path $qa 'RuneProjectionLayoutTests.exe'
        & python -B (Join-Path $root 'tests/acceptance/verify_projection.py') $fixed $lib
        if($LASTEXITCODE -ne 0){throw 'Fixed projection wire acceptance failed.'}
        & python -B (Join-Path $root 'tests/acceptance/verify_projection_layout.py') $responsive $fixed $lib
        if($LASTEXITCODE -ne 0){throw 'Responsive projection wire acceptance failed.'}
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'tests/acceptance/projection/vcl/ProjectionVclBehavior.dproj') $qa (Join-Path $qa 'behavior-dcu')
        # The capability matrix now also executes real native action-linked callbacks.
        # Use the same exact staged library as the other acceptance consumers.
        $priorBehaviorLib=$env:RUNE_BRIDGE_LIB_PATH
        try {
            $env:RUNE_BRIDGE_LIB_PATH=$lib
            $behavior=Start-Process -FilePath (Join-Path $qa 'ProjectionVclBehavior.exe') -ArgumentList @('--audit', ('"'+(Join-Path $qa 'behavior')+'"')) -WorkingDirectory $qa -WindowStyle Hidden -Wait -PassThru
            if($behavior.ExitCode -ne 0){throw 'VCL projection interaction checks failed.'}
        } finally { $env:RUNE_BRIDGE_LIB_PATH=$priorBehaviorLib }
        $qaComplete=$true
    }finally{
        if($qaComplete){Remove-RuneBuildStage $root $qa}
        else{Write-Output "Retained failed controller acceptance stage: $qa"}
    }
    & (Join-Path $root 'build-delphi-docs.ps1') -DelphiRoot $DelphiRoot
    & python -B (Join-Path $root 'ci/stage_retail_guides.py') (Join-Path $stage 'docs')
    if($LASTEXITCODE -ne 0){throw 'Could not stage the authored runtime guides.'}
    Copy-Item -LiteralPath (Join-Path $root 'WIN64-DEMOS.md') -Destination (Join-Path $stage 'README.md') -Force
    & python -B (Join-Path $root 'tests/acceptance/verify_ribbon_studio_sample.py') `
        --samples-dir (Join-Path $stage 'ribbon-samples') --guide (Join-Path $stage 'docs/RIBBON-SURFACES.md') `
        --bridge (Join-Path $stage 'rune_bridge.dll')
    if($LASTEXITCODE -ne 0){throw 'The packaged Studio sample or a Ribbon guide example failed on the staged DLL.'}
    & python -B (Join-Path $root 'ci/atlas_assets.py') --verify-stage (Join-Path $stage 'atlas-samples')
    if($LASTEXITCODE -ne 0){throw 'Field Atlas command layout, source art, Ribbon previews or observatory recording failed verification.'}
    Update-RuneWin64Notices $stage
    if($StageOnly){
        Write-RuneWin64Manifest $stage
        Write-Output "Validated stage (not installed): $stage"
    }else{
        & (Join-Path $root 'install-win64-package.ps1') -Stage $stage
    }
    $completed=$true
}finally{
    if($completed -and -not $StageOnly){Remove-RuneBuildStage $root $stage}
    elseif(-not $completed){Write-Output "Retained failed build package for diagnosis: $stage"}
}
