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
    if(@(Get-ChildItem -LiteralPath $docs.FullName -Force -Recurse -Attributes ReparsePoint).Count){
        throw 'Link in previously installed guides; no documents were removed.'
    }
    $files=@(Get-ChildItem -LiteralPath $docs.FullName -File -Recurse -Force | Where-Object {$_.Extension -ine '.md'})
    if(-not $files.Count){return @()}
    $build=Get-RuneRealChildDirectory $Root 'build'
    $local=Get-RuneRealChildDirectory $build 'local'
    $archive=Get-RuneRealChildDirectory $local 'xmldoc-previous'
    $checked=@()
    foreach($file in $files){
        $name=$file.Name
        if($file.Length -gt 4000000){throw "Unrecognized previous documentation, preserved: $name"}
        if($name -ieq 'dcc-inputs.json'){
            $record=Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            if($record.format -notin @(1,2) -or $record.compiler -cne 'DCC64' -or $record.platform -cne 'Win64' -or
               $null -eq $record.pascal_sources -or $null -eq $record.xml){
                throw "Not a recognized XMLDoc receipt, preserved: $name"
            }
        }else{
            $source=Join-Path (Join-Path $Root 'delphi') ($file.BaseName+'.pas')
            if($file.Extension -ine '.xml' -or
               (-not (Test-Path -LiteralPath $source -PathType Leaf) -and $file.BaseName -cne 'RuneWindowBridge')){
                throw "Unrecognized file in installed docs, preserved: $($file.FullName)"
            }
            $settings=[Xml.XmlReaderSettings]::new();$settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit;$settings.XmlResolver=$null
            $reader=[Xml.XmlReader]::Create($file.FullName,$settings);$doc=[Xml.XmlDocument]::new();$doc.XmlResolver=$null
            try{$doc.Load($reader)}finally{$reader.Dispose()}
            if($doc.DocumentElement.PSBase.LocalName -cne 'namespace' -or
               $doc.DocumentElement.GetAttribute('platform') -cne 'Win64' -or
               $doc.DocumentElement.GetAttribute('name') -cne $file.BaseName){
                throw "Not a recognized RAD compiler XML document, preserved: $($file.FullName)"
            }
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
function Get-RuneSupersededRibbonReport([string]$Root,[string]$Out) {
    # This exact build-time converter report moved from the demo to the test fixtures.
    # Return the same hash-checked retirement record used for the local XML copies.
    $folder=Get-Item -LiteralPath (Join-Path $Out 'ribbon-samples') -Force -ErrorAction SilentlyContinue
    if($null -eq $folder){return}
    if(-not $folder.PSIsContainer -or ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Unsafe ribbon-samples directory.'}
    $old=Get-Item -LiteralPath (Join-Path $folder.FullName 'ribbon-sample-mfc-fbx.json') -Force -ErrorAction SilentlyContinue
    if($null -eq $old){return}
    $hash='a9afe1c3c24cab4c5ebed03958dc7b47dcc5cfbd1656a22ecee48e8f52d9740f'
    $fixture=[IO.Path]::GetFullPath((Join-Path $Root 'tests/fixtures/mfc-ribbon-fbx/converted.json'))
    for($p=$fixture;$p -ine $Root;$p=Split-Path -Parent $p){
        $entry=Get-Item -LiteralPath $p -Force -ErrorAction Stop
        if($entry.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Unsafe retained fixture: $p"}
    }
    foreach($entry in @($old,(Get-Item -LiteralPath $fixture -Force))){
        if($entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
           (Get-FileHash -LiteralPath $entry.FullName).Hash -ine $hash){
            throw 'The old FBX conversion report or its retained fixture differs; no report was removed.'
        }
    }
    return @{Source=$old.FullName;Saved=$fixture;Hash=$hash}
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

$RuneRibbonDemoFiles=@(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'ribbon-demo-files.txt') -Encoding ASCII)
function Assert-RuneRetailManifestEntry([string]$Relative,[IO.FileInfo]$File) {
    if($Relative -ieq 'ribbon-samples/ribbon-sample-mfc-fbx.json'){throw 'The raw FBX conversion report belongs only in test fixtures.'}
    if($Relative.StartsWith('ribbon-samples/',[StringComparison]::OrdinalIgnoreCase) -and
        $RuneRibbonDemoFiles -cnotcontains $Relative.Substring('ribbon-samples/'.Length)){
        throw "Undeclared Ribbon Gallery sample in a release payload: $Relative"
    }
    if($File.Name -ieq 'dcc-inputs.json'){throw "Local XMLDoc receipt in a release payload: $Relative"}
    if($Relative.StartsWith('docs/',[StringComparison]::OrdinalIgnoreCase) -and $File.Extension -ine '.md'){
        throw "Only authored Markdown guides belong in retail docs: $Relative"
    }
    if($File.Extension -ine '.xml'){return}
    # Retail XML is authored application data, never the compiler's <namespace> output.
    if($Relative -cnotmatch '^atlas-samples/atlas-ribbon\.xml$|^ribbon-samples/ribbon-sample-(drafting|icons|inspection|publication|records|surfaces|mfc-(bim|fbx|gadgets|tulip))\.xml$'){
        throw "Unexpected XML in a release payload: $Relative"
    }
    $settings=[Xml.XmlReaderSettings]::new();$settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver=$null;$settings.MaxCharactersInDocument=4000000
    $reader=[Xml.XmlReader]::Create($File.FullName,$settings)
    try {
        [void]$reader.MoveToContent()
        if($reader.LocalName -cne 'customUI'){throw "Not an authored Ribbon layout: $Relative"}
    } finally {$reader.Dispose()}
}
