[CmdletBinding()]
param([string]$Root = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path,
      [string]$Dll = '')
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. (Join-Path $Root 'build-win64-common.ps1')
$originalHash=(Get-FileHash -LiteralPath (Join-Path $Root 'Cargo.toml')).Hash
$version=[version]([regex]::Match([IO.File]::ReadAllText((Join-Path $Root 'Cargo.toml')),'(?m)^version = "(\d+\.\d+\.\d+)"').Groups[1].Value)
$test=Join-Path $Root ('target\win64-build-stage-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($test)
try{
    foreach($name in 'Cargo.toml','Cargo.lock','set-bridge-version.ps1'){
        Copy-Item -LiteralPath (Join-Path $Root $name) -Destination $test
    }
    $script=Join-Path $test 'set-bridge-version.ps1'
    $expected="$($version.Major).$($version.Minor).$($version.Build+1)"
    if($version.Build -lt 65535){
        & $script -Increment
        $lock=[IO.File]::ReadAllText((Join-Path $test 'Cargo.lock'))
        $manifest=[IO.File]::ReadAllText((Join-Path $test 'Cargo.toml'))
        if($manifest -notmatch ('(?m)^version = "'+[regex]::Escape($expected)+'"') -or
           $lock -notmatch ('(?m)^name = "rune_bridge"\r?\nversion = "'+[regex]::Escape($expected)+'"')){throw 'Version increment mismatch'}
    }
    $mh=(Get-FileHash -LiteralPath (Join-Path $test 'Cargo.toml')).Hash
    $lh=(Get-FileHash -LiteralPath (Join-Path $test 'Cargo.lock')).Hash
    foreach($bad in '0.0.65536','0.5.0-alpha','00.5.1'){
        $rejected=$false
        try{ & $script -Version $bad } catch {$rejected=$true}
        if(-not $rejected -or $mh -ne (Get-FileHash -LiteralPath (Join-Path $test 'Cargo.toml')).Hash -or
           $lh -ne (Get-FileHash -LiteralPath (Join-Path $test 'Cargo.lock')).Hash){throw "Invalid version modified state: $bad"}
    }
    if($originalHash -ne (Get-FileHash -LiteralPath (Join-Path $Root 'Cargo.toml')).Hash){throw 'Project version modified during the test.'}
    if($Dll){Assert-RuneBridgeVersion $Root (Get-Item -LiteralPath $Dll).FullName}
    Write-Output 'PASS: version increment, invalid input and optional PE VERSIONINFO'
}finally{Remove-RuneBuildStage $Root $test}
