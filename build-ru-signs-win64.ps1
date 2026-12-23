[CmdletBinding()]
param(
    [string] $DelphiRoot='',
    [string] $OutputDir='',
    [string] $VerifiedBinDir='',
    [switch] $FmxOnly,
    [switch] $KeepStage
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=$PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
if (-not $VerifiedBinDir) { $DelphiRoot = Resolve-RuneDelphiRoot $DelphiRoot }
$demo=Join-Path $root 'examples\pascal'
$assetSource=Join-Path $root 'tests\ru-signs-font'
$out=if($OutputDir){[IO.Path]::GetFullPath($OutputDir)}else{Join-Path $root 'build\win64'}
$stage=Join-Path $root ('target\ru-signs-demo-build-'+[Guid]::NewGuid().ToString('N'))
$names=@('RuneSignsFmx')
if(-not $FmxOnly){$names+=@('RuneSignsBridge','RuneSignsNative')}
$font=Join-Path $assetSource 'RuSignsFont-Regular.ttf'
$catalog=Join-Path $assetSource 'signs-catalog.json'
$c=Get-Content -LiteralPath $catalog -Raw -Encoding UTF8|ConvertFrom-Json
function Hash([string] $file){(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()}
if($c.catalog_version -ne 1 -or $c.sign_count -ne 332 -or @($c.signs).Count -ne 332 -or (Hash $font) -ne $c.ttf_sha256 -or $c.ttf_sha256 -ne '236e577ab7b9719dca38c3309dfb4b94a1e1be1ba99f360d32c73032432bbf12' -or (Hash $catalog) -ne 'aee7b9975f6413e715d1ef5e9dc0ae47621d3d3234ca0344b49b8f3566cc71f3'){
    throw 'TTF/catalog integrity failed. Regenerate catalog from the actual specimen using verify_specimen_font.py.'
}
if(-not $FmxOnly -and -not(Test-Path -LiteralPath (Join-Path $out 'rune_bridge.dll') -PathType Leaf)){
    throw 'Build/install the normal bridge with its private-font capability before installing the Rune signs demo.'
}
if(-not $FmxOnly){
    & (Join-Path $root 'tests\acceptance\check_exports_win64.ps1') -Path (Join-Path $out 'rune_bridge.dll') -Required @('rune_bridge_register_font_v1','rune_bridge_patch_layout_v1','rune_bridge_load_tree','rune_bridge_run_window')
}
if(@(Get-Process RuneSignsFmx,RuneSignsBridge,RuneSignsNative -ErrorAction SilentlyContinue).Count){throw 'Close the font demos before replacing their executable/assets.'}
[void][IO.Directory]::CreateDirectory($stage)
$completed=$false
try {
if($VerifiedBinDir){
    foreach($name in $names){
        $path=Join-Path $VerifiedBinDir "$name.exe"
        if(-not(Test-Path -LiteralPath $path -PathType Leaf)){throw "Missing verified executable: $path"}
        if($name -ne 'RuneSignsNative'){Assert-RuneDelphiManifest $path}
        Copy-Item -LiteralPath $path -Destination $stage
    }
}else{
    $dcc=Join-Path $DelphiRoot 'bin\dcc64.exe'
    $rtl=Join-Path $DelphiRoot 'lib\win64\release'
    if(-not(Test-Path -LiteralPath $dcc -PathType Leaf)){throw 'Delphi Win64 compiler not found.'}
    foreach($name in @($names|Where-Object {$_ -ne 'RuneSignsNative'})){
        $dcu=Join-Path $stage ("dcu-$name");[void][IO.Directory]::CreateDirectory($dcu)
        Push-Location -LiteralPath $demo
        try{
            Invoke-RuneDelphiWin64Build $DelphiRoot (Join-Path $demo "$name\$name.dproj") $stage $dcu
        }finally{Pop-Location}
    }
    if(-not $FmxOnly){Build-RuneNativeWin64Project $root (Join-Path $root 'examples\rust\rusigns-native\Cargo.toml') 'RuneSignsNative' $stage}
}
& (Join-Path $root 'tests\acceptance\check_runtime_win64.ps1') -Path @($names|ForEach-Object{Join-Path $stage "$_.exe"})
if(@(Get-Process RuneSignsFmx,RuneSignsBridge,RuneSignsNative -ErrorAction SilentlyContinue).Count){throw 'Close the font demos before replacing their executable/assets.'}
$incoming=@()
if(-not $FmxOnly){$incoming=@("RuneSignsNative.exe=$(Join-Path $stage 'RuneSignsNative.exe')")}
Assert-RuneWin64NoticeInputs $out $incoming
[void][IO.Directory]::CreateDirectory($out)
$assets=Join-Path $out 'ru-signs-font';[void][IO.Directory]::CreateDirectory($assets)
$undo=Join-Path $stage 'before-install';[void][IO.Directory]::CreateDirectory($undo)
$inter=Join-Path $root 'target\rune-patched-d2cf2fd\crates\rune\assets\Inter-Regular.ttf'
if(-not(Test-Path -LiteralPath $inter -PathType Leaf)){throw 'Build the pinned Rune source first to obtain the exact Inter face.'}
if((Hash $inter) -ne '40d692fce188e4471e2b3cba937be967878f631ad3ebbbdcd587687c7ebe0c82'){throw 'Unexpected Inter font hash.'}
$items=@(
    @{src=$inter; dest=(Join-Path $out 'Inter-Regular.ttf'); key='Inter-Regular.ttf'},
    @{src=$font; dest=(Join-Path $assets 'RuSignsFont-Regular.ttf'); key='RuSignsFont-Regular.ttf'},
    @{src=$catalog; dest=(Join-Path $assets 'signs-catalog.json'); key='signs-catalog.json'}
)
foreach($name in $names){$items+=@{src=(Join-Path $stage "$name.exe");dest=(Join-Path $out "$name.exe");key="$name.exe"}}
foreach($item in $items){if(Test-Path -LiteralPath $item.dest -PathType Leaf){Copy-Item -LiteralPath $item.dest -Destination (Join-Path $undo $item.key)}}
try{
    foreach($item in $items){
        Copy-Item -LiteralPath $item.src -Destination $item.dest -Force
        if((Hash $item.src) -ne (Hash $item.dest)){throw "Hash mismatch: $($item.key)"}
    }
    Update-RuneWin64Notices $out
}catch{
    foreach($item in $items){
        $old=Join-Path $undo $item.key
        if(Test-Path -LiteralPath $old -PathType Leaf){Copy-Item -LiteralPath $old -Destination $item.dest -Force}
        elseif(Test-Path -LiteralPath $item.dest -PathType Leaf){Remove-Item -LiteralPath $item.dest -Force}
    }
    throw
}
$legacyDir=Join-Path $out 'licenses'; [void][IO.Directory]::CreateDirectory($legacyDir)
Copy-Item -LiteralPath (Join-Path $root 'licenses/Inter-OFL.txt') -Destination $legacyDir -Force
Write-RuneWin64Manifest $out
Write-Output "RuSigns demo installed: $out. Assets private/local under $assets; no global font installation."

$completed=$true
}finally{
    if($completed -and -not $KeepStage -and (Test-Path -LiteralPath $stage -PathType Container)){
        $resolved=(Resolve-Path -LiteralPath $stage).Path
        $expected=[IO.Path]::GetFullPath($stage)
        $parent=(Resolve-Path -LiteralPath (Join-Path $root 'target')).Path.TrimEnd([char]92)+[char]92
        if($resolved -ne $expected -or -not $resolved.StartsWith($parent,[StringComparison]::OrdinalIgnoreCase) -or (Split-Path -Leaf $resolved) -notlike 'ru-signs-demo-build-*'){throw 'Invalid cleanup stage'}
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }elseif(-not $completed -or $KeepStage){Write-Output "Retained stage for diagnostics/rollback: $stage"}
}
