[CmdletBinding()]
param(
    [string]$DelphiRoot='',
    [Parameter(Mandatory)][string]$SkiaSourceRoot,
    [Parameter(Mandatory)][string]$RuntimeDirectory,
    [string]$OutputDir=''
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=$PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
$DelphiRoot=Resolve-RuneDelphiRoot $DelphiRoot
$source=(Resolve-Path -LiteralPath $SkiaSourceRoot).Path
$runtime=(Resolve-Path -LiteralPath $RuntimeDirectory).Path
$out=if($OutputDir){[IO.Path]::GetFullPath($OutputDir)}else{Join-Path $root 'build\animation-skia'}
# Only the dedicated ignored experiment directory (or an explicitly named
# independent directory outside the checkout) may receive runtime artifacts.
$rootPath=(Resolve-Path -LiteralPath $root).Path.TrimEnd('\')
$out=[IO.Path]::GetFullPath($out)
if($out.TrimEnd('\') -ieq [IO.Path]::GetPathRoot($out).TrimEnd('\')){throw 'Select a dedicated output subdirectory, not a volume root.'}
$out=$out.TrimEnd('\')
$dedicated=Join-Path $rootPath 'build\animation-skia'
if(($out -ieq $rootPath -or $out.StartsWith($rootPath+'\',[StringComparison]::OrdinalIgnoreCase)) -and
   ($out -ine $dedicated -and -not $out.StartsWith($dedicated+'\',[StringComparison]::OrdinalIgnoreCase))){
    throw 'Use build\animation-skia (or an independent output outside this checkout); never place the external runtime in SDK/release paths.'
}
foreach($input in @($source,$runtime)){
    if($out -ieq $input.TrimEnd('\') -or $out.StartsWith($input.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){
        throw 'Output must not be inside the external Skia inputs.'
    }
}
# Refuse an existing junction/symlink to prevent the output aliasing a release path.
$parent=$out
while($parent){
    if(Test-Path -LiteralPath $parent){
        $entry=Get-Item -LiteralPath $parent -Force
        if(-not $entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)){
            throw "Unsafe Skia output directory or ancestor: $parent"
        }
    }
    $next=[IO.Path]::GetDirectoryName($parent)
    if(-not $next -or $next -eq $parent){break}
    $parent=$next
}
foreach($path in @($source,$runtime,$out,$DelphiRoot)){
    if($path -match '[;\r\n]' -or $path.Contains('$(')){throw "Unsupported MSBuild path syntax: $path"}
}
# Pinned Skia4Delphi 7.3.0 Pascal API; use an unmodified checkout (core.autocrlf=false).
$hashes=@{
 'System.Skia.pas'='d87a2a963a04d219bb6ef90a101e3ce695cc5524dbce7ec2b67874a382045d90'
 'System.Skia.API.pas'='8ff2151f03a4ec9c3ae5162a89074ae9c0967474f4b6dd77898de038511afe1a'
 'FMX/FMX.Skia.pas'='177f391995dc685eeb03a84fcf365802799c7dabcaf91ebcb9c5d6a0662685ae'
 'FMX/FMX.Skia.Canvas.pas'='706e78dbec614e015b2afb59f94097dc488b8921f06d9ee28711509bdd87bbd5'
 'FMX/FMX.Skia.Canvas.GL.pas'='e62c2782613727e814adddfa5e335a4ea484e825dc33c888fbc42cc9d27b670b'
 'FMX/FMX.Skia.Canvas.Metal.pas'='df5b31076d93ca9b79aa239c22ff14640145ff1d93ea65e540ccb9d54d03db6c'
}
foreach($name in $hashes.Keys){
    if((Get-FileHash -LiteralPath (Join-Path $source $name)).Hash -ine $hashes[$name]){throw "Unexpected pinned Skia source: $name"}
}
$info=Get-Content -LiteralPath (Join-Path $runtime 'build-info.json') -Raw | ConvertFrom-Json
$dll=Join-Path $runtime 'sk4d.dll'
if($info.platform -ne 'win64' -or $info.pascal_api -ne '7.3.0' -or $info.native_version -ne '151.0.1' -or
    $info.source_revision -ne 'e5e4933ea025f5e1b8a07d038e38869e205deb06' -or
    (Get-FileHash -LiteralPath $dll).Hash -ine $info.sha256){throw 'Incompatible Skia native runtime or invalid binary hash.'}
if([IO.Path]::GetFullPath($out).TrimEnd('\') -ieq (Join-Path $root 'build\win64')){throw 'Use a separate Skia output directory; the SDK release must not contain the external DLL.'}
if(Get-Process -Name RuneAnimationFmxSkia -ErrorAction SilentlyContinue | Where-Object {$_.Path -and $_.Path.StartsWith($out+'\',[StringComparison]::OrdinalIgnoreCase)}){throw 'Close the existing Skia demo before rebuilding.'}
$stage=Join-Path $root ('target\win64-build-stage-animation-skia-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($stage)
try {
    $support=Join-Path $stage 'rad-support'; [void][IO.Directory]::CreateDirectory($support)
    # Delphi 12 licensed auxiliary units are rebuilt against 7.3.0. Never
    # modify the IDE installation or redistribute these copies.
    foreach($n in 'FMX.Skia.Filter.pas','FMX.Skia.AnimatedCodec.pas','FMX.Skia.Printer.pas','FMX.Skia.Canvas.Vulkan.pas'){
        Copy-Item -LiteralPath (Join-Path $DelphiRoot "source\fmx\$n") -Destination $support
    }
    Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $root 'examples\pascal\RuneAnimationFmx\RuneAnimationFmxSkia.dproj') $stage (Join-Path $stage 'dcu') @("/p:SkiaSourceRoot=$source","/p:SkiaRadSupportRoot=$support")
    $exe=Join-Path $stage 'RuneAnimationFmxSkia.exe'
    Assert-RuneDelphiManifest $exe
    [void][IO.Directory]::CreateDirectory($out)
    foreach($name in 'sk4d.dll','RuneAnimationFmxSkia.exe','skia-build-info.json'){
        $dest=Join-Path $out $name
        if(Test-Path -LiteralPath $dest){
            $entry=Get-Item -LiteralPath $dest -Force
            if($entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)){
                throw "Unsafe existing destination: $dest"
            }
        }
    }
    Copy-Item -LiteralPath $dll -Destination (Join-Path $out 'sk4d.dll') -Force
    Copy-Item -LiteralPath $exe -Destination (Join-Path $out 'RuneAnimationFmxSkia.exe') -Force
    # Emit only the relevant portable receipt fields, not any local upstream build args/paths.
    $receipt=[ordered]@{platform=[string]$info.platform;pascal_api=[string]$info.pascal_api;native_version=[string]$info.native_version;source_revision=[string]$info.source_revision;sha256=[string]$info.sha256}
    [IO.File]::WriteAllText((Join-Path $out 'skia-build-info.json'),($receipt|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
    if((Get-FileHash -LiteralPath (Join-Path $out 'sk4d.dll')).Hash -ine $info.sha256){throw 'Installed Skia DLL hash mismatch.'}
    Write-Output "Built local FMX Skia demo: $out"
} finally {
    # The guarded helper deletes only this fresh, checked generated stage, including
    # temporary licensed source copies, even when the compiler fails.
    Remove-RuneBuildStage $root $stage
}
