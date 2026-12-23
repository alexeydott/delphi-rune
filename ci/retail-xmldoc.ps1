function Get-RuneRealChildDirectory([string]$Parent,[string]$Leaf) {
    if($Leaf -notmatch '^[A-Za-z0-9_-]+$'){throw "Invalid directory name: $Leaf"}
    $parentItem=Get-Item -LiteralPath $Parent -Force -ErrorAction Stop
    if(-not $parentItem.PSIsContainer -or ($parentItem.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        throw "Expected a real directory: $Parent"
    }
    $path=Join-Path $parentItem.FullName $Leaf
    $item=Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    if($null -eq $item){[void][IO.Directory]::CreateDirectory($path);$item=Get-Item -LiteralPath $path -Force}
    if(-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        throw "Expected a real directory: $path"
    }
    return $item.FullName
}

function Assert-RuneRetailDocs([string]$Stage) {
    $docs=Join-Path $Stage 'docs'
    if(-not (Test-Path -LiteralPath $docs -PathType Container)){throw 'No authored guides in the stage.'}
    foreach($f in Get-ChildItem -LiteralPath $docs -File -Force -Recurse){
        if($f.Extension -ine '.md'){throw "Only authored Markdown guides belong in retail docs: $($f.Name)"}
    }
}

function Save-RunePreviousXmlDoc([string]$Root,[string]$Out) {
    # Old retail installations used docs/*.xml. Keep their exact bytes locally
    # outside the installation. Never remove an unknown file, link or source XML.
    $docs=Get-Item -LiteralPath (Join-Path $Out 'docs') -Force -ErrorAction SilentlyContinue
    if($null -eq $docs){return @()}
    if(-not $docs.PSIsContainer -or ($docs.Attributes -band [IO.FileAttributes]::ReparsePoint)){
        throw 'Unsafe previous documentation directory.'
    }
    $files=@(Get-ChildItem -LiteralPath $docs.FullName -File -Filter '*.xml' -Force)
    if(-not $files.Count){return @()}
    $build=Get-RuneRealChildDirectory $Root 'build'
    $local=Get-RuneRealChildDirectory $build 'local'
    $archive=Get-RuneRealChildDirectory $local 'xmldoc-previous'
    $checked=@()
    foreach($file in $files){
        $source=Join-Path (Join-Path $Root 'delphi') ($file.BaseName+'.pas')
        if(($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -gt 4000000 -or
           (-not (Test-Path -LiteralPath $source -PathType Leaf) -and $file.BaseName -cne 'RuneWindowBridge')){
            throw "Unrecognized XML file in installed docs, preserved: $($file.FullName)"
        }
        $settings=[Xml.XmlReaderSettings]::new();$settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit;$settings.XmlResolver=$null
        $reader=[Xml.XmlReader]::Create($file.FullName,$settings);$doc=[Xml.XmlDocument]::new();$doc.XmlResolver=$null
        try{$doc.Load($reader)}finally{$reader.Dispose()}
        if($doc.DocumentElement.PSBase.LocalName -cne 'namespace' -or
           $doc.DocumentElement.GetAttribute('platform') -cne 'Win64' -or
           $doc.DocumentElement.GetAttribute('name') -cne $file.BaseName){
            throw "Not a recognized RAD compiler XML document, preserved: $($file.FullName)"
        }
        $hash=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        $bucket=Get-RuneRealChildDirectory $archive $hash
        $saved=Join-Path $bucket $file.Name
        $dest=Get-Item -LiteralPath $saved -Force -ErrorAction SilentlyContinue
        if($null -eq $dest){[IO.File]::Copy($file.FullName,$saved,$false)}
        elseif($dest.PSIsContainer -or ($dest.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw "Unsafe local backup: $saved"}
        if((Get-FileHash -LiteralPath $saved -Algorithm SHA256).Hash -ine $hash){throw "Previous XMLDoc backup mismatch: $saved"}
        $checked+=@{Source=$file.FullName;Saved=$saved;Hash=$hash}
    }
    return $checked
}
function Remove-RuneArchivedDocCopies($Checked) {
    foreach($r in $Checked){
        foreach($path in @($r.Source,$r.Saved)){
            $p=Get-Item -LiteralPath $path -Force -ErrorAction Stop
            if($p.PSIsContainer -or ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
               (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ine $r.Hash){
                throw "Archived XMLDoc changed during installation, preserved: $path"
            }
        }
        Remove-Item -LiteralPath $r.Source
    }
}
