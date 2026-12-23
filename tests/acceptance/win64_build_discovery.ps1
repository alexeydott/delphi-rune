[CmdletBinding()]
param([string]$DelphiRoot, [string]$OtherDelphiRoot, [Parameter(Mandatory)][string]$WorkParent)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = (Get-Item -LiteralPath (Join-Path $PSScriptRoot '..\..')).FullName
. (Join-Path $root 'build-win64-common.ps1')
$expected = Resolve-RuneDelphiRoot $DelphiRoot
$saved = $env:BDS
$parent = (Get-Item -LiteralPath $WorkParent).FullName
$failedPython = Join-Path $parent ('unavailable-python-' + [guid]::NewGuid().ToString('N') + '.cmd')
function Need($Condition, [string]$Description) { if (-not $Condition) { throw $Description } }
try {
    $missing = Join-Path $parent ('missing-rad-' + [guid]::NewGuid().ToString('N'))
    $env:BDS = $missing
    Need ((Resolve-RuneDelphiRoot $expected) -ieq $expected) 'The explicit request did not win over BDS'
    $denied = $false
    try { $null = Resolve-RuneDelphiRoot } catch { $denied = $_.Exception.Message -like '*Invalid Win64 Delphi installation from BDS*' }
    Need $denied 'An invalid BDS silently fell back'
    $env:BDS = $expected
    Need ((Resolve-RuneDelphiRoot) -ieq $expected) 'The selected tested BDS did not resolve'
    $denied = $false
    try { $null = Resolve-RuneDelphiRoot $missing } catch { $denied = $_.Exception.Message -like '*Invalid Win64 Delphi installation from -DelphiRoot*' }
    Need $denied 'A bad explicit root fell back to BDS'
    # Isolate registry fallback from the workstation; the higher-level version test uses a real dcc64.
    function Get-RuneRegisteredDelphiRoot { $expected; $expected + '\' }
    $env:BDS = $null
    Need ((Resolve-RuneDelphiRoot) -ieq $expected) 'Duplicate registry spellings did not resolve to one supported installation'
    if ($OtherDelphiRoot) {
        $env:BDS = $OtherDelphiRoot
        $denied = $false
        try { $null = Resolve-RuneDelphiRoot } catch { $denied = $_.Exception.Message -like '*Expected RAD Studio 23*' }
        Need $denied 'An untested compiler in BDS was silently accepted'
        $choice = @(Resolve-RuneDelphiRoot $OtherDelphiRoot 3>&1)
        Need (@($choice | Where-Object { $_ -is [Management.Automation.WarningRecord] }).Count -eq 1) 'No explicit-override warning'
        Need (@($choice | Where-Object { $_ -is [string] -and $_ -ieq $OtherDelphiRoot.TrimEnd('\') }).Count -eq 1) 'Explicit override not returned'
    }
    Assert-RuneBuildPython
    [IO.File]::WriteAllText($failedPython,"@exit /b 1", [Text.Encoding]::ASCII)
    $denied = $false
    try { Assert-RuneBuildPython $failedPython } catch { $denied = $_.Exception.Message -like '*Python 3.11+*' }
    Need $denied 'Python preflight accepted a failed version check'
    Write-Output 'PASS: explicit/BDS/exact-registry RAD selection, wrong compiler handling, Python preflight'
} finally {
    $env:BDS = $saved
    if ([IO.File]::Exists($failedPython)) { [IO.File]::Delete($failedPython) }
}
