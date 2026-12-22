[CmdletBinding(DefaultParameterSetName='Patch')]
param(
    [Parameter(Mandatory,ParameterSetName='Set')][string]$Version,
    [Parameter(Mandatory,ParameterSetName='Patch')][switch]$Increment
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$manifest=Join-Path $PSScriptRoot 'Cargo.toml'
$lock=Join-Path $PSScriptRoot 'Cargo.lock'
$utf8=[Text.UTF8Encoding]::new($false)
$m=[IO.File]::ReadAllText($manifest)
$l=[IO.File]::ReadAllText($lock)
$match=[regex]::Match($m,'(?m)^\s*version\s*=\s*"(?<v>\d+\.\d+\.\d+)"')
if(-not $match.Success){throw 'Missing numeric package version.'}
$old=$match.Groups['v'].Value
if($Increment){
    $v=[version]$old
    if($v.Build -ge 65535){throw 'Patch version overflow; specify -Version explicitly.'}
    $Version="$($v.Major).$($v.Minor).$($v.Build+1)"
}
if($Version -notmatch '^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$'){throw 'Expected MAJOR.MINOR.PATCH.'}
foreach($part in $Version.Split('.')){if([uint64]$part -gt 65535){throw 'Version component exceeds PE VERSIONINFO range.'}}
if([version]$Version -lt [version]$old){throw 'Version downgrade is not allowed.'}
$lockPat='(?m)(^name = "rune_bridge"\r?\nversion = ")'+[regex]::Escape($old)+'(")'
if([regex]::Matches($l,$lockPat).Count -ne 1){throw 'Cargo.lock bridge version disagrees with Cargo.toml.'}
if($Version -eq $old){Write-Output "Version unchanged: $old";return}
$nextM=$m.Substring(0,$match.Groups['v'].Index)+$Version+$m.Substring($match.Groups['v'].Index+$old.Length)
$lm=[regex]::Match($l,$lockPat)
$at=$lm.Groups[1].Index+$lm.Groups[1].Length
$nextL=$l.Substring(0,$at)+$Version+$l.Substring($at+$old.Length)
try{
    [IO.File]::WriteAllText($manifest,$nextM,$utf8)
    [IO.File]::WriteAllText($lock,$nextL,$utf8)
}catch{
    [IO.File]::WriteAllText($manifest,$m,$utf8)
    [IO.File]::WriteAllText($lock,$l,$utf8)
    throw
}
Write-Output "Rune FMX Bridge version: $old -> $Version. Rebuild to embed VERSIONINFO."
