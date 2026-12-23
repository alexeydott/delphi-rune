[CmdletBinding(DefaultParameterSetName='Both')]
param(
    [string] $DelphiRoot = '',
    [string] $OutputDir = '',
    [Parameter(ParameterSetName='Both')]
    [string] $BridgeDll = '',
    [Parameter(ParameterSetName='FMX')]
    [switch] $FmxOnly
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = $PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
$DelphiRoot = Resolve-RuneDelphiRoot $DelphiRoot
$demo = Join-Path $root 'examples\pascal\RuneRenderStress'
$dpr = Join-Path $demo 'RuneRenderStress.dpr'
$compiler = Join-Path $DelphiRoot 'bin\dcc64.exe'
$rtl = Join-Path $DelphiRoot 'lib\win64\release'
$checker = Join-Path $root 'tests\acceptance\check_runtime_win64.ps1'
$out = if (-not $OutputDir) { Join-Path $root 'build\win64' }
       elseif ([IO.Path]::IsPathRooted($OutputDir)) { [IO.Path]::GetFullPath($OutputDir) }
       else { [IO.Path]::GetFullPath((Join-Path $root $OutputDir)) }
if (-not (Test-Path -LiteralPath $compiler -PathType Leaf) -or
    -not (Test-Path -LiteralPath (Join-Path $rtl 'FMX.Forms.dcu') -PathType Leaf)) {
    throw "Delphi Win64 compiler or FMX RTL not found under $DelphiRoot."
}
if (-not (Test-Path -LiteralPath $dpr -PathType Leaf)) {
    throw "The stress demo project is missing: $dpr"
}
$bridgePath = if ($FmxOnly) { '' }
              elseif ($BridgeDll) { (Get-Item -LiteralPath $BridgeDll).FullName }
              else { Join-Path $out 'rune_bridge.dll' }
if (-not $FmxOnly -and -not (Test-Path -LiteralPath $bridgePath -PathType Leaf)) {
    throw 'Pass -BridgeDll for Rune mode, or select -FmxOnly to build without the canonical rune_bridge.dll.'
}

if($bridgePath){Assert-RuneBridgeVersion $root $bridgePath}

$stage = Join-Path $root 'target\demo-dcc\render-stress'
$dcu = Join-Path $stage 'dcu'
[void][IO.Directory]::CreateDirectory($dcu)
Push-Location -LiteralPath $demo
try {
    Invoke-RuneDelphiWin64Build $DelphiRoot $dpr $stage $dcu
} finally {
    Pop-Location
}

$exe = Join-Path $stage 'RuneRenderStress.exe'
$files = @($exe)
if ($bridgePath) { $files += $bridgePath }
& $checker -Path $files
$incoming=@()
if($bridgePath){$incoming=@("rune_bridge.dll=$bridgePath")}
Assert-RuneWin64NoticeInputs $out $incoming
[void][IO.Directory]::CreateDirectory($out)
if ($bridgePath) {
    $target = Join-Path $out 'rune_bridge.dll'
    if (-not [string]::Equals($bridgePath, $target, [StringComparison]::OrdinalIgnoreCase)) {
        if((Test-Path -LiteralPath $target) -and (Get-FileHash -LiteralPath $target).Hash -ne (Get-FileHash -LiteralPath $bridgePath).Hash){throw "Different bridge already installed: $target"}
        Copy-Item -LiteralPath $bridgePath -Destination $target -Force
    }
}
Copy-Item -LiteralPath $exe -Destination (Join-Path $out 'RuneRenderStress.exe') -Force
Update-RuneWin64Notices $out
Write-RuneWin64Manifest $out
Write-Output "Delphi stress demo: $(Join-Path $out 'RuneRenderStress.exe')"

