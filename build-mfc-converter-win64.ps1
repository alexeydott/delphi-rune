[CmdletBinding()]
param(
    [string]$DelphiRoot='',
    [string]$OutputDir='',
    [switch]$Test,
    [string]$Bridge=''
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=$PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
$DelphiRoot = Resolve-RuneDelphiRoot $DelphiRoot
if(-not $OutputDir){$OutputDir=Join-Path $root 'build\win64'}
$OutputDir=[IO.Path]::GetFullPath($OutputDir)
Assert-RuneWin64NoticeInputs $OutputDir
$scratch=Join-Path $root 'target\mfc-converter-win64'
Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'examples\pascal\MfcRibbonToRibbonX\MfcRibbonToRibbonX.dproj') $OutputDir (Join-Path $scratch 'dcu')
$exe=Join-Path $OutputDir 'MfcRibbonToRibbonX.exe'
if($Test){
    $compiler=Join-Path $DelphiRoot 'bin\dcc64.exe'
    $tests=Join-Path $root 'tests\acceptance'
    foreach($name in @('RuneMfcRibbonApiTests','RuneMfcParserContract')){
        $dir=Join-Path $scratch $name
        [void][IO.Directory]::CreateDirectory($dir)
        & $compiler -B -Q '-NSSystem;Winapi' "-U$root\delphi" "-N0$dir" "-E$dir" (Join-Path $tests "$name.dpr")
        if($LASTEXITCODE -ne 0){throw "Could not build $name ($LASTEXITCODE)."}
    }
    & (Join-Path $scratch 'RuneMfcRibbonApiTests\RuneMfcRibbonApiTests.exe')
    if($LASTEXITCODE -ne 0){throw 'Pascal converter API regression failed.'}
    & python -B (Join-Path $tests 'verify_mfc_parser_contract.py') --probe (Join-Path $scratch 'RuneMfcParserContract\RuneMfcParserContract.exe')
    if($LASTEXITCODE -ne 0){throw 'Pascal XML parser contract failed.'}
    $shortParent = Join-Path $root '.tmp'
    [void][IO.Directory]::CreateDirectory($shortParent)
    & python -B (Join-Path $tests 'verify_mfc_long_paths.py') --converter $exe --tmp-dir $shortParent
    if($LASTEXITCODE -ne 0){throw 'Win32 MFC converter long-path/rollback regression failed.'}
    $opts=@('--converter',$exe,'--tmp-dir',$shortParent)
    if($Bridge){$opts+=@('--bridge',(Resolve-Path -LiteralPath $Bridge).Path)}
    & python -B (Join-Path $tests 'verify_mfc_ribbon_pascal.py') @opts
    if($LASTEXITCODE -ne 0){throw 'Compiled MFC Ribbon converter acceptance failed.'}
}
Update-RuneWin64Notices $OutputDir
Write-RuneWin64Manifest $OutputDir
Write-Output "Delphi MFC Ribbon converter: $exe"
