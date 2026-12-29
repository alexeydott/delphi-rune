[CmdletBinding()]
param([Parameter(Mandatory)][string]$Stage)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$root=$PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
. (Join-Path $root 'ci/retail-xmldoc.ps1')
$stage=(Resolve-Path -LiteralPath $Stage).Path
$target=(Resolve-Path -LiteralPath (Join-Path $root 'target')).Path.TrimEnd('\')+'\'
$build=Get-RuneRealChildDirectory $root 'build'
$out=Get-RuneRealChildDirectory $build 'win64'
if(-not $stage.StartsWith($target,[StringComparison]::OrdinalIgnoreCase) -or
   (Get-Item -LiteralPath $stage).Attributes -band [IO.FileAttributes]::ReparsePoint -or
   (Get-Item -LiteralPath $out).Attributes -band [IO.FileAttributes]::ReparsePoint){
    throw 'Unsafe stage or installation directory.'
}
if(@(Get-ChildItem -LiteralPath $stage -Recurse -Force -Attributes ReparsePoint).Count){throw 'Stage contains a filesystem link.'}
$names=@('RuneGuiDemo.exe','RuneHeadlessDemo.exe','RuneRenderStress.exe','RuneRenderStressRust.exe',
    'RuneCompareFmx.exe','RuneCompareBridge.exe','RuneCompareNative.exe','RuneSignsFmx.exe','RuneSignsBridge.exe','RuneSignsNative.exe',
    'RuneAnimationFmx.exe','RuneAnimationBridge.exe','RuneAnimationNative.exe','RuneGridDemo.exe','RuneRibbonDemo.exe','RuneRibbonGallery.exe','RuneThemeDemo.exe','RuneControlGallery.exe','RuneHybridVcl.exe','RuneHybridFmx.exe','RuneControllerDemo.exe','RuneMvvmExample.exe','RuneProjectionVcl.exe','MfcRibbonToRibbonX.exe')
if(@(Get-Process -Name ($names|ForEach-Object {[IO.Path]::GetFileNameWithoutExtension($_)}) -ErrorAction SilentlyContinue).Count){
    throw 'Close the Rune demo applications before installation.'
}
$requiredGuides=@('docs/RIBBON-UI.md','docs/RIBBON-EDITORS.md','docs/RIBBON-EDITORS-PASCAL.md','docs/RIBBON-SURFACES.md','docs/RIBBON-COMMANDS-PASCAL.md','docs/RIBBON-SEARCH-PASCAL.md','docs/RIBBON-MFC-RESOURCES.md','docs/CONTROLS-WAVE4.md','docs/CONTROLS-PASCAL.md','docs/CONTROLS-WAVE5.md','docs/CONTROLS-RICH-PASCAL.md','docs/OBSERVATORY.md','docs/THEMES.md','docs/EMBEDDED-CONTROLS.md','docs/HOST-CONTROLLER.md','docs/PROJECTION.md','docs/VCL-MIGRATION.md','docs/MVVM.md','docs/INTEGRATED-OWNER-HEADER-DEV.md')
Assert-RuneRetailDocs $stage
foreach($name in $names+$requiredGuides+@('rune_bridge.dll','README.md','Inter-Regular.ttf','ru-signs-font/RuSignsFont-Regular.ttf','ru-signs-font/signs-catalog.json','ribbon-samples/ribbon-sample-inspection.xml','ribbon-samples/ribbon-sample-publication.xml','ribbon-samples/ribbon-sample-drafting.xml','ribbon-samples/ribbon-sample-records.xml','ribbon-samples/ribbon-sample-icons.xml','ribbon-samples/ribbon-sample-surfaces.xml','ribbon-samples/ribbon-sample-mfc-fbx.xml','ribbon-samples/ribbon-sample-mfc-bim.xml','ribbon-samples/ribbon-sample-mfc-gadgets.xml','ribbon-samples/ribbon-sample-mfc-tulip.xml')){
    if(-not(Test-Path -LiteralPath (Join-Path $stage $name) -PathType Leaf)){throw "Stage missing $name"}
}
# Fail before archiving or publishing anything if this stage mismatches the Atlas source.
& python -B (Join-Path $root 'ci/atlas_assets.py') --verify-stage (Join-Path $stage 'atlas-samples')
if($LASTEXITCODE -ne 0){throw 'Refusing a missing, stale or incomplete Field Atlas resource set.'}
foreach($name in @('RuneGuiDemo','RuneHeadlessDemo','RuneRenderStress','RuneCompareFmx','RuneCompareBridge','RuneSignsFmx','RuneSignsBridge','RuneAnimationFmx','RuneAnimationBridge','RuneGridDemo','RuneRibbonDemo','RuneRibbonGallery','RuneThemeDemo','RuneControlGallery','RuneHybridVcl','RuneHybridFmx','RuneControllerDemo','RuneMvvmExample','RuneProjectionVcl','MfcRibbonToRibbonX')){
    Assert-RuneDelphiManifest (Join-Path $stage "$name.exe")
}
Assert-RuneBridgeVersion $root (Join-Path $stage 'rune_bridge.dll')
$stageDlls=@(Get-ChildItem -LiteralPath $stage -Recurse -File -Filter '*.dll')
if($stageDlls.Count -ne 1 -or $stageDlls[0].FullName -ne (Join-Path $stage 'rune_bridge.dll')){throw 'Stage must contain exactly one canonical DLL.'}
& (Join-Path $root 'tests\acceptance\check_runtime_win64.ps1') -Path @($names+@('rune_bridge.dll')|ForEach-Object{Join-Path $stage $_})
Write-RuneWin64Manifest $stage
$manifest=Join-Path $stage 'RuneCurrent-SHA256SUMS.txt'
$records=@(foreach($line in Get-Content -LiteralPath $manifest){
    if($line -notmatch '^([0-9a-f]{64})  ([A-Za-z0-9_./-]+)$'){throw "Unexpected manifest entry: $line"}
    $rel=$Matches[2];$hash=$Matches[1]
    $src=[IO.Path]::GetFullPath((Join-Path $stage $rel))
    $dest=[IO.Path]::GetFullPath((Join-Path $out $rel))
    if(-not $src.StartsWith($stage+'\',[StringComparison]::OrdinalIgnoreCase) -or
       -not $dest.StartsWith($out+'\',[StringComparison]::OrdinalIgnoreCase) -or
       $rel.Split('/') -contains '..' -or
       (Get-FileHash -LiteralPath $src).Hash -ne $hash){throw "Invalid staged hash/path: $rel"}
    # A previous installation must not redirect either files or asset directories.
    for($i=$dest;$i -ne $out;$i=Split-Path -Parent $i){
        if(Test-Path -LiteralPath $i){
            if((Get-Item -LiteralPath $i).Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Installation link: $i"}
        }
    }
    @{Rel=$rel;Src=$src;Dest=$dest;Hash=$hash}
})
# Treat the complete staged notice set as required package material. Retire
# only previously attested surplus notice paths, with the same rollback as EXEs.
$retired=@(& python -B (Join-Path $root 'ci/retail_win64_notices.py') stale --out $out --stage $stage | Where-Object {$_})
if($LASTEXITCODE -ne 0){throw 'Unsafe or unverified notice paths in previous/staged package.'}
$priorDocCopies=@(Save-RunePreviousXmlDoc $root $out; Get-RuneSupersededRibbonReport $root $out)
$backup=Join-Path $stage ('publication-undo-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($backup)
$existing=@($names|Where-Object{Test-Path -LiteralPath (Join-Path $out $_) -PathType Leaf})
$old=Join-Path $out '.old'
$moved=@()
$changed=@()
if($existing.Count){
    [void][IO.Directory]::CreateDirectory($old)
    if((Get-Item -LiteralPath $old).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Archive is a filesystem link.'}
    if(@($existing|Where-Object{Test-Path -LiteralPath (Join-Path $old $_)}).Count){
        $old=Join-Path $old ('previous-'+[DateTime]::UtcNow.ToString('yyyyMMddTHHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,8))
        [void][IO.Directory]::CreateDirectory($old)
    }
}
try{
    if($existing.Count){
        $oldHashes=@(foreach($name in $existing){
            $prior=Join-Path $out $name
            $hash=(Get-FileHash -LiteralPath $prior).Hash
            Move-Item -LiteralPath $prior -Destination (Join-Path $old $name)
            $moved+=$name
            if((Get-FileHash -LiteralPath (Join-Path $old $name)).Hash -ne $hash){throw "Archive hash mismatch: $name"}
            "$($hash.ToLowerInvariant())  $name"
        })
        [IO.File]::WriteAllLines((Join-Path $old 'SHA256SUMS.txt'),$oldHashes,[Text.UTF8Encoding]::new($false))
    }
    foreach($rel in $retired){
        if(-not $rel.StartsWith('notices/',[StringComparison]::Ordinal) -or $rel.Split('/') -contains '..'){throw "Unexpected retired notice path: $rel"}
        $path=[IO.Path]::GetFullPath((Join-Path $out $rel))
        if(-not $path.StartsWith($out+'\',[StringComparison]::OrdinalIgnoreCase)){throw "Unsafe retired notice path: $rel"}
        for($i=$path;$i -ne $out;$i=Split-Path -Parent $i){
            if((Get-Item -LiteralPath $i).Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Redirected retired notice path: $rel"}
        }
        $saved=Join-Path $backup $rel
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $saved))
        Copy-Item -LiteralPath $path -Destination $saved
        $changed+=@{Rel=$rel;Dest=$path}
        Remove-Item -LiteralPath $path -Force
    }
    foreach($r in $records){
        $parent=Split-Path -Parent $r.Dest
        [void][IO.Directory]::CreateDirectory($parent)
        if(Test-Path -LiteralPath $r.Dest -PathType Leaf){
            $saved=Join-Path $backup $r.Rel
            [void][IO.Directory]::CreateDirectory((Split-Path -Parent $saved))
            Copy-Item -LiteralPath $r.Dest -Destination $saved
        }
        $changed+=$r
        Copy-Item -LiteralPath $r.Src -Destination $r.Dest -Force
        if((Get-FileHash -LiteralPath $r.Dest).Hash -ne $r.Hash){throw "Installed hash mismatch: $($r.Rel)"}
    }
    Assert-RuneBridgeVersion $root (Join-Path $out 'rune_bridge.dll')
    @(Get-RuneWin64NoticePaths $out) | Out-Null
}catch{
    foreach($r in $changed){
        $saved=Join-Path $backup $r.Rel
        if(Test-Path -LiteralPath $saved -PathType Leaf){Copy-Item -LiteralPath $saved -Destination $r.Dest -Force}
        elseif(Test-Path -LiteralPath $r.Dest -PathType Leaf){Remove-Item -LiteralPath $r.Dest -Force}
    }
    foreach($name in $moved){Move-Item -LiteralPath (Join-Path $old $name) -Destination (Join-Path $out $name)}
    throw
}
# These are obsolete known generated distribution files, not user data.
# Never touch other files, source trees, or historical .old executables.
foreach($name in @('rune_compare_bridge.dll','rune_stress_bridge.dll','RuneSignsRuneDemo.exe',
    'Rune-GuiDemo-win64.zip','Rune-GuiDemo-win64-extended.zip','RuneCompare-SHA256SUMS.txt','RuSigns-SHA256SUMS.txt',
    'dcu','dcu-gui','tests','render-stress')){
    $p=Join-Path $out $name
    if(-not(Test-Path -LiteralPath $p)){continue}
    $item=Get-Item -LiteralPath $p
    if($item.FullName -ne $p -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Refusing unexpected obsolete path $p"}
    if($item.PSIsContainer){
        if(@(Get-ChildItem -LiteralPath $p -Recurse -Force -Attributes ReparsePoint).Count){throw "Refusing obsolete directory with links: $p"}
        Remove-Item -LiteralPath $p -Recurse -Force
    }else{Remove-Item -LiteralPath $p -Force}
}
Remove-RuneArchivedDocCopies $priorDocCopies
Assert-RuneRetailDocs $out
Write-RuneWin64Manifest $out
foreach($r in $records){if((Get-FileHash -LiteralPath $r.Dest).Hash -ne $r.Hash){throw "Final installed hash mismatch: $($r.Rel)"}}
$actual=@(Get-ChildItem -LiteralPath $out -Recurse -File -Filter '*.dll')
if($actual.Count -ne 1 -or $actual[0].FullName -ne (Join-Path $out 'rune_bridge.dll')){throw 'Unexpected additional DLL in installation.'}
if(@(Get-ChildItem -LiteralPath $out -File -Filter '*.exe').Count -ne $names.Count){throw 'Unexpected executable in active Win64 directory.'}
Write-Output "Published all current demo EXEs, a single canonical bridge and current assets to $out."
