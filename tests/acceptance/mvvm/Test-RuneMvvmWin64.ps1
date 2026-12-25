[CmdletBinding()]
param([Parameter(Mandatory)][string]$Library, [string]$DelphiRoot='')

# Build the regression programs outside the retail stage. Each one must
# carry the same Windows manifest and load the same bridge as the example.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..\..')).Path
. (Join-Path $root 'build-win64-common.ps1')
$DelphiRoot = Resolve-RuneDelphiRoot $DelphiRoot
$dll = (Resolve-Path -LiteralPath $Library).Path
if (-not (Test-Path -LiteralPath $dll -PathType Leaf)) { throw "Expected a bridge DLL: $dll" }
$stage = Join-Path $root ('target\win64-build-stage-mvvm-tests-' + [Guid]::NewGuid().ToString('N'))
$old = $env:RUNE_BRIDGE_LIB_PATH
$finished = $false
try {
    $env:RUNE_BRIDGE_LIB_PATH = $dll
    foreach ($name in @('RuneViewModelTests','RuneClaimedHostTests','RuneBindingsTests','RuneRibbonCommandBindingsTests','RuneTableModelTests','RuneTableControllerTests','RuneProjectionSyncTests','RuneProjectionAdapterTests','RuneProjectionDockTests','RuneProjectionFamilyTests','RuneProjectionFamilyDocumentTests','RuneProjectionFamilyToolkitTests','RuneProjectionStandardScalarTests','RuneProjectionButtonFaceTests')) {
        $out = Join-Path $stage $name
        Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $PSScriptRoot "$name.dproj") $out (Join-Path $out 'dcu')
        & (Join-Path $out "$name.exe")
        if ($LASTEXITCODE -ne 0) { throw "$name failed: $LASTEXITCODE" }
        if ($name -in @('RuneProjectionFamilyTests','RuneProjectionFamilyDocumentTests','RuneProjectionFamilyToolkitTests','RuneProjectionStandardScalarTests')) {
            & (Join-Path $out "$name.exe") --native $dll $out
            if ($LASTEXITCODE -ne 0) { throw "$name native acceptance failed: $LASTEXITCODE" }
        }
        if ($name -eq 'RuneProjectionButtonFaceTests') {
            & (Join-Path $out "$name.exe") $dll $out
            if ($LASTEXITCODE -ne 0) { throw "$name native acceptance failed: $LASTEXITCODE" }
        }
        if ($name -eq 'RuneProjectionDockTests') {
            & (Join-Path $out "$name.exe") --large-batch
            if ($LASTEXITCODE -ne 0) { throw "$name large visibility batch failed: $LASTEXITCODE" }
        }
    }
    $example = Join-Path $stage 'RuneOwnerTableExample'
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'examples/pascal/RuneOwnerTableExample/RuneOwnerTableExample.dproj') $example (Join-Path $example 'dcu')
    & (Join-Path $example 'RuneOwnerTableExample.exe') --selftest
    if ($LASTEXITCODE -ne 0) { throw "RuneOwnerTableExample failed: $LASTEXITCODE" }
    $finished = $true
} finally {
    $env:RUNE_BRIDGE_LIB_PATH = $old
    if ($finished) { Remove-RuneBuildStage $root $stage }
    elseif (Test-Path -LiteralPath $stage) { Write-Output "Retained failed MVVM acceptance: $stage" }
}
