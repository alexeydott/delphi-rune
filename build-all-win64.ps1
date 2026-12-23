[CmdletBinding()]
param([string]$DelphiRoot='D:\Embarcadero RAD Studio\23.0', [switch]$StageOnly)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=$PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
$stage=Join-Path $root ('target\win64-build-stage-package-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
$completed=$false
try {
    & (Join-Path $root 'build-win64.ps1') -DelphiRoot $DelphiRoot -Gui -Robustness -OutputDir $stage
    & (Join-Path $root 'build-render-stress-win64.ps1') -DelphiRoot $DelphiRoot -OutputDir $stage
    & (Join-Path $root 'build-rune-compare-win64.ps1') -DelphiRoot $DelphiRoot -OutputDir $stage
    & (Join-Path $root 'build-rune-animation-win64.ps1') -DelphiRoot $DelphiRoot -OutputDir $stage
    & (Join-Path $root 'build-ru-signs-win64.ps1') -DelphiRoot $DelphiRoot -OutputDir $stage
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'delphi\demo\RuneRibbonDemo\RuneRibbonDemo.dproj') $stage (Join-Path $root 'target\demo-mcp\RuneRibbonDemo\Win64\Release\dcu')
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'delphi\demo\RuneRibbonGallery\RuneRibbonGallery.dproj') $stage (Join-Path $root 'target\demo-mcp\RuneRibbonGallery\Win64\Release\dcu')
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'delphi\demo\RuneThemeDemo\RuneThemeDemo.dproj') $stage (Join-Path $root 'target\demo-mcp\RuneThemeDemo\Win64\Release\dcu')
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'delphi\demo\RuneControlGallery\RuneControlGallery.dproj') $stage (Join-Path $root 'target\demo-mcp\RuneControlGallery\Win64\Release\dcu')
    foreach($name in @('RuneHybridVcl','RuneHybridFmx')){
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root "delphi\demo\$name\$name.dproj") $stage (Join-Path $root "target\demo-mcp\$name\Win64\Release\dcu")
    }
    & (Join-Path $root 'build-mfc-converter-win64.ps1') -DelphiRoot $DelphiRoot -OutputDir $stage -Test -Bridge (Join-Path $stage 'rune_bridge.dll')
    $sampleOut=Join-Path $stage 'ribbon-samples'
    [void][IO.Directory]::CreateDirectory($sampleOut)
    & python -B (Join-Path $root 'ci/ribbon_demo_assets.py') --stage $sampleOut
    if($LASTEXITCODE -ne 0){throw 'Could not stage the declared Ribbon Gallery payload.'}
    $priorRibbonLib=$env:RUNE_BRIDGE_LIB_PATH
    try {
        $env:RUNE_BRIDGE_LIB_PATH=Join-Path $stage 'rune_bridge.dll'
        $ribbonTest=Start-Process -FilePath (Join-Path $stage 'RuneRibbonDemo.exe') -ArgumentList '--selftest' -WorkingDirectory $stage -WindowStyle Hidden -Wait -PassThru
        if($ribbonTest.ExitCode -ne 0){throw "Ribbon Delphi selftest failed: $($ribbonTest.ExitCode)"}
        $galleryTest=Start-Process -FilePath (Join-Path $stage 'RuneRibbonGallery.exe') -ArgumentList '--selftest' -WorkingDirectory $stage -WindowStyle Hidden -Wait -PassThru
        if($galleryTest.ExitCode -ne 0){throw "Ribbon gallery selftest failed: $($galleryTest.ExitCode)"}
        $themeTest=Start-Process -FilePath (Join-Path $stage 'RuneThemeDemo.exe') -ArgumentList '--selftest' -WorkingDirectory $stage -WindowStyle Hidden -Wait -PassThru
        if($themeTest.ExitCode -ne 0){throw "Delphi theme selftest failed: $($themeTest.ExitCode)"}
        $controlTest=Start-Process -FilePath (Join-Path $stage "RuneControlGallery.exe") -ArgumentList "--selftest" -WorkingDirectory $stage -WindowStyle Hidden -Wait -PassThru
        if($controlTest.ExitCode -ne 0){throw "Control gallery selftest failed: $($controlTest.ExitCode)"}
    } finally { $env:RUNE_BRIDGE_LIB_PATH=$priorRibbonLib }
    & (Join-Path $root 'build-delphi-docs.ps1') -DelphiRoot $DelphiRoot
    [void][IO.Directory]::CreateDirectory((Join-Path $stage 'docs'))
    foreach($doc in @('RIBBON-UI.md','RIBBON-EDITORS.md','RIBBON-EDITORS-PASCAL.md','RIBBON-SURFACES.md','RIBBON-COMMANDS-PASCAL.md','RIBBON-MFC-RESOURCES.md','CONTROLS-WAVE4.md','CONTROLS-PASCAL.md','CONTROLS-WAVE5.md','CONTROLS-RICH-PASCAL.md','OBSERVATORY.md','THEMES.md','EMBEDDED-CONTROLS.md')){
        Copy-Item -LiteralPath (Join-Path $root "docs\$doc") -Destination (Join-Path $stage "docs\$doc") -Force
    }
    Copy-Item -LiteralPath (Join-Path $root 'WIN64-DEMOS.md') -Destination (Join-Path $stage 'README.md') -Force
    & python -B (Join-Path $root 'tests/acceptance/verify_ribbon_studio_sample.py') `
        --samples-dir (Join-Path $stage 'ribbon-samples') --guide (Join-Path $stage 'docs/RIBBON-SURFACES.md') `
        --bridge (Join-Path $stage 'rune_bridge.dll')
    if($LASTEXITCODE -ne 0){throw 'The packaged Studio sample or a Ribbon guide example failed on the staged DLL.'}
    & python -B (Join-Path $root 'ci/atlas_assets.py') --verify-stage (Join-Path $stage 'atlas-samples')
    if($LASTEXITCODE -ne 0){throw 'Field Atlas command layout, source art, Ribbon previews or observatory recording failed verification.'}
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
