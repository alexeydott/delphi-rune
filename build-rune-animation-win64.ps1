[CmdletBinding()]
param([string]$DelphiRoot='',[string]$OutputDir='')
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=$PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
$DelphiRoot = Resolve-RuneDelphiRoot $DelphiRoot
$out=if($OutputDir){[IO.Path]::GetFullPath($OutputDir)}else{Join-Path $root 'build\win64'}
Assert-RuneBridgeVersion $root (Join-Path $out 'rune_bridge.dll')
$stage=Join-Path $root ('target\win64-build-stage-animation-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
$names=@('RuneAnimationFmx','RuneAnimationBridge','RuneAnimationNative')
$completed=$false
try {
    Build-RuneNativeWin64Project $root (Join-Path $root 'examples\rust\rune-animation-native\Cargo.toml') 'RuneAnimationNative' $stage
    $compiler=Join-Path $DelphiRoot 'bin\dcc64.exe'
    $rtl=Join-Path $DelphiRoot 'lib\win64\release'
    $demo=Join-Path $root 'examples\pascal'
    foreach($name in $names[0..1]){
        $dcu=Join-Path $stage ('dcu-'+$name);[void][IO.Directory]::CreateDirectory($dcu)
        Push-Location -LiteralPath $demo
        try{
            Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $demo "$name\$name.dproj") $stage $dcu
        } finally {Pop-Location}
    }
    & (Join-Path $root 'tests\acceptance\check_runtime_win64.ps1') -Path @($names|ForEach-Object{Join-Path $stage "$_.exe"})
    if(@(Get-Process -Name $names -ErrorAction SilentlyContinue|Where-Object {$_.Path -and $_.Path.StartsWith($out+'\',[StringComparison]::OrdinalIgnoreCase)}).Count){throw 'Close the installed animation demos before replacing them.'}
    Assert-RuneWin64NoticeInputs $out @("RuneAnimationNative.exe=$(Join-Path $stage 'RuneAnimationNative.exe')")
    [void][IO.Directory]::CreateDirectory($out)
    $undo=Join-Path $stage 'undo';[void][IO.Directory]::CreateDirectory($undo)
    foreach($name in $names){
        $dst=Join-Path $out "$name.exe"
        if(Test-Path -LiteralPath $dst){Copy-Item -LiteralPath $dst -Destination $undo}
    }
    try{
        foreach($name in $names){
            $src=Join-Path $stage "$name.exe";$dst=Join-Path $out "$name.exe"
            Copy-Item -LiteralPath $src -Destination $dst -Force
            if((Get-FileHash $src).Hash -ne (Get-FileHash $dst).Hash){throw "Hash mismatch: $name"}
        }
        Update-RuneWin64Notices $out
    }catch{
        foreach($name in $names){$old=Join-Path $undo "$name.exe";$dst=Join-Path $out "$name.exe";if(Test-Path -LiteralPath $old){Copy-Item -LiteralPath $old -Destination $dst -Force}elseif(Test-Path -LiteralPath $dst){Remove-Item -LiteralPath $dst -Force}}
        throw
    }
    Write-RuneWin64Manifest $out
    $completed=$true
    Write-Output "Built independent animation demos in $out"
}finally{if($completed){Remove-RuneBuildStage $root $stage}else{Write-Output "Retained failed animation stage: $stage"}}
