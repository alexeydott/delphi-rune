# Windows distribution: one pinned, patched Rune dependency tree, one DLL.
# No source edits in the original upstream Cargo cache.
# Explicit installation selection wins. A bad explicit root/BDS never silently falls back.
function Get-RuneRegisteredDelphiRoot {
    foreach ($key in @('HKCU:\Software\Embarcadero\BDS\23.0',
                       'HKLM:\SOFTWARE\WOW6432Node\Embarcadero\BDS\23.0',
                       'HKLM:\SOFTWARE\Embarcadero\BDS\23.0')) {
        try { $value = Get-ItemPropertyValue -LiteralPath $key -Name RootDir -ErrorAction Stop } catch { continue }
        if ($value) { [string]$value }
    }
}

function Resolve-RuneDelphiRoot([string]$RequestedRoot) {
    $from = '-DelphiRoot'
    $candidate = $RequestedRoot
    if ([string]::IsNullOrWhiteSpace($candidate)) { $from = 'BDS'; $candidate = $env:BDS }
    if ([string]::IsNullOrWhiteSpace($candidate)) {
        $from = 'the RAD Studio 23.0 registry'
        $found = @(Get-RuneRegisteredDelphiRoot | ForEach-Object {
            if (Test-Path -LiteralPath (Join-Path $_ 'bin\dcc64.exe') -PathType Leaf) {
                (Get-Item -LiteralPath $_).FullName.TrimEnd('\')
            }
        } | Sort-Object -Unique)
        if ($found.Count -ne 1) {
            throw 'Cannot select one RAD Studio 23.0 Win64 installation. Open its RAD command prompt or pass -DelphiRoot <installation>.'
        }
        $candidate = $found[0]
    }
    foreach ($relative in @('bin\dcc64.exe','bin\CodeGear.Delphi.Targets','lib\win64\release\System.dcu')) {
        if (-not (Test-Path -LiteralPath (Join-Path $candidate $relative) -PathType Leaf)) {
            throw "Invalid Win64 Delphi installation from $from (missing $relative under $candidate). Pass -DelphiRoot <installation>."
        }
    }
    # RAD Studio 23.x ships Delphi compiler generation 36, not a PE FileVersion
    # of 23. With multiple RAD installations the compiler's own banner is decisive.
    $dcc = Join-Path $candidate 'bin\dcc64.exe'
    $helpLines = @(& $dcc '-?' 2>&1)
    if ($LASTEXITCODE -ne 0 -or -not $helpLines.Count) { throw "Cannot identify the selected compiler: $dcc" }
    $banner = [string]$helpLines[0]
    $version = [regex]::Match($banner, '\b(?<major>\d+)\.\d+(?:\.\d+)*\s*$')
    if (-not $version.Success -or $version.Groups['major'].Value -ne '36') {
        $reason = "Expected RAD Studio 23 / Delphi 12 Win64 compiler 36.x; $from selects '$banner' at $candidate."
        if ($from -ne '-DelphiRoot') { throw "$reason Open the matching RAD command prompt or pass -DelphiRoot <installation> explicitly." }
        Write-Warning "$reason The explicit override is not part of the tested compiler matrix."
    }
    (Get-Item -LiteralPath $candidate).FullName.TrimEnd('\')
}

function Assert-RuneBuildPython([string]$Python='python') {
    $exe = Get-Command $Python -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $exe) { throw 'Win64 source builds require Python 3.11+ on PATH; prebuilt Pascal SDK users do not need Python.' }
    & $exe.Source -B -c 'import sys; sys.exit(int(sys.version_info < (3, 11)))'
    if ($LASTEXITCODE -ne 0) { throw 'Win64 source builds require Python 3.11+ on PATH (tomllib); check python --version.' }
}

# Read only build-related variables from the selected installation's own rsvars.bat.
# The path is never interpolated into cmd syntax. A child process gets the native environment;
# compiler invocations below restore the caller's process variables, even after a failure.
function Get-RuneDelphiBuildEnvironment([string]$DelphiRoot) {
    $bin = Join-Path $DelphiRoot 'bin'
    if (-not (Test-Path -LiteralPath (Join-Path $bin 'rsvars.bat') -PathType Leaf)) { throw "Missing $bin\rsvars.bat" }
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = Join-Path $env:SystemRoot 'System32\cmd.exe'
    $start.WorkingDirectory = $bin
    $start.Arguments = '/d /u /v:off /c "call .\rsvars.bat >nul && (set BDS & set LANGDIR & exit /b 0)"'
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.StandardOutputEncoding = [Text.Encoding]::Unicode
    foreach ($key in @('BDS','BDSCOMMONDIR','BDSINCLUDE','LANGDIR')) { $start.EnvironmentVariables.Remove($key) }
    $proc = [Diagnostics.Process]::Start($start)
    try {
        $values = @{}
        foreach ($line in ($proc.StandardOutput.ReadToEnd() -split '\r?\n')) {
            if ($line -match '^(BDS|BDSCOMMONDIR|BDSINCLUDE|LANGDIR)=(.+)$') { $values[$matches[1]] = $matches[2] }
        }
        $proc.WaitForExit()
        if ($proc.ExitCode -ne 0 -or -not $values.BDS -or
            $values.BDS.TrimEnd('\') -ine $DelphiRoot.TrimEnd('\') -or -not $values.BDSCOMMONDIR -or
            -not $values.BDSINCLUDE -or -not $values.LANGDIR) {
            throw "Cannot initialize the selected RAD environment from $bin\rsvars.bat."
        }
        return $values
    } finally { $proc.Dispose() }
}

# The lease is shared by every SDK-owned source producer/reader. Older SDK
# processes cannot participate; stop them normally before one-time migration.
function Assert-RuneOrdinaryPath([string]$Path,[switch]$MissingLeaf) {
    $full=[IO.Path]::GetFullPath($Path)
    $current=[IO.Path]::GetPathRoot($full)
    $parts=@($full.Substring($current.Length).Split([char]92,[StringSplitOptions]::RemoveEmptyEntries))
    for($i=0;$i -lt $parts.Count;$i++){
        $current=Join-Path $current $parts[$i]
        try{$entry=Get-Item -LiteralPath $current -Force -ErrorAction Stop}
        catch [System.Management.Automation.ItemNotFoundException] {
            if($MissingLeaf -and $i -eq $parts.Count-1){return}
            throw
        }
        if(($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
            throw "Refusing linked/reparse source or cache path: $current"
        }
    }
}
function Enter-RuneWin64SourceLease([string]$TargetDir) {
    $full=[IO.Path]::GetFullPath($TargetDir)
    Assert-RuneOrdinaryPath $full -MissingLeaf
    [void][IO.Directory]::CreateDirectory($full)
    Assert-RuneOrdinaryPath $full
    $path=Join-Path $full 'rune-win64-source.lock'
    Assert-RuneOrdinaryPath $path -MissingLeaf
    $token=[Text.Encoding]::ASCII.GetBytes([Guid]::NewGuid().ToString('N'))
    try{$stream=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}
    catch{throw 'SDK-owned Win64 Rune source is already locked; do not disturb an active/interrupted build.'}
    try{
        $stream.Write($token,0,$token.Length);$stream.Flush($true)
        return [pscustomobject]@{Path=$path;Stream=$stream;Token=$token}
    }catch{$stream.Dispose();throw}
}
function Exit-RuneWin64SourceLease([object]$Lease) {
    if(-not $Lease){return}
    $Lease.Stream.Dispose()
    Assert-RuneOrdinaryPath $Lease.Path
    if([Convert]::ToBase64String([IO.File]::ReadAllBytes($Lease.Path)) -ne [Convert]::ToBase64String($Lease.Token)){
        throw 'SDK-owned source lock changed; refusing removal.'
    }
    Remove-Item -LiteralPath $Lease.Path -Force
}
function Set-RuneDateMarkerAtomic([string]$Marker,[byte[]]$Bytes) {
    Assert-RuneOrdinaryPath $Marker
    $temp=$Marker+'.date-migrate-'+[Guid]::NewGuid().ToString('N')
    $backup=$temp+'.previous'
    $committed=$false
    try {
        $stream=[IO.File]::Open($temp,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{$stream.Write($Bytes,0,$Bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
        [IO.File]::Replace($temp,$Marker,$backup)
        $committed=$true
    } finally {
        $cleanup=@($temp)
        if($committed){$cleanup+=$backup}
        foreach($path in $cleanup){
            if(Test-Path -LiteralPath $path -PathType Leaf){
                Assert-RuneOrdinaryPath $path
                Remove-Item -LiteralPath $path -Force
            }
        }
    }
}

# Transaction is usable by the offline fault-injection fixture as well as the
# canonical producer. Its callers hold the exact SDK-owned source lease.
function Invoke-RuneDateSourceTransition(
    [string]$Source,[string]$Marker,[object]$Before,[string]$OldPatch,[string]$NewPatch,
    [scriptblock]$Proof,[scriptblock]$Apply,[scriptblock]$Fingerprint,[scriptblock]$VerifyFinal) {
    Assert-RuneOrdinaryPath $Source
    Assert-RuneOrdinaryPath $Marker
    $oldMarker=[IO.File]::ReadAllBytes($Marker)
    $oldFingerprint=& $Fingerprint
    if([Text.Encoding]::UTF8.GetString($oldMarker) -ne $oldFingerprint){
        throw 'DateField cache marker differs before migration.'
    }
    if($Before.state -eq 'new') {
        & $VerifyFinal
        return
    }
    if($Before.state -notin @('old','pre')){throw 'Unexpected DateField migration state.'}
    $stamps=@{}
    $prefix=[IO.Path]::GetFullPath($Source).TrimEnd([char]92)+[char]92
    foreach($entry in $Before.files.PSObject.Properties){
        $file=[IO.Path]::GetFullPath((Join-Path $Source $entry.Name))
        if(-not $file.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){
            throw 'DateField proof contains a file outside its source.'
        }
        Assert-RuneOrdinaryPath $file
        $stamps[$file]=(Get-Item -LiteralPath $file -Force).LastWriteTimeUtc
    }
    try {
        if($Before.state -eq 'old'){
            & $Apply $OldPatch $true
            if((& $Proof).state -ne 'pre'){throw 'Previous DateField cumulative patch did not reverse to exact preimage.'}
        }
        & $Apply $NewPatch $false
        if((& $Proof).state -ne 'new'){throw 'DateField cumulative patch postimage differs.'}
        & $VerifyFinal
        $newFingerprint=& $Fingerprint
        Set-RuneDateMarkerAtomic $Marker ([Text.Encoding]::UTF8.GetBytes($newFingerprint))
        if([IO.File]::ReadAllText($Marker) -ne $newFingerprint){throw 'DateField final marker mismatch.'}
    } catch {
        $migrationError=$_
        try {
            # Roll back only independently proven exact states. Never reset
            # an unrecognized/mixed checkout or erase caller edits.
            $current=& $Proof
            if($current.state -eq 'new'){
                & $Apply $NewPatch $true
                $current=& $Proof
            }
            if($Before.state -eq 'old' -and $current.state -eq 'pre'){
                & $Apply $OldPatch $false
            }
            $restored=& $Proof
            if($restored.state -ne $Before.state -or $restored.tree -ne $Before.tree -or
                $restored.raw_diff_sha256 -ne $Before.raw_diff_sha256 -or $restored.status_sha256 -ne $Before.status_sha256 -or
                (& $Fingerprint) -ne $oldFingerprint){throw 'Exact DateField rollback proof differs.'}
            $markerNow=[IO.File]::ReadAllBytes($Marker)
            if([Convert]::ToBase64String($markerNow) -ne [Convert]::ToBase64String($oldMarker)){
                Set-RuneDateMarkerAtomic $Marker $oldMarker
            }
            foreach($file in $stamps.Keys){
                Assert-RuneOrdinaryPath $file
                [IO.File]::SetLastWriteTimeUtc($file,$stamps[$file])
            }
        }catch {throw "DateField migration failed and exact rollback could not be proved; refusing reset: $($_.Exception.Message)"}
        throw $migrationError
    }
}

function Initialize-RuneWin64Source([string]$Root,[string]$TargetDir='',[object]$SourceLease=$null) {
    # Release normally uses the project target; a coordinated worktree may
    # select the same existing shared dependency cache instead of cloning again.
    if(-not $TargetDir){$TargetDir=Join-Path $Root 'target'}
    Assert-RuneOrdinaryPath $TargetDir
    if(-not $SourceLease -or -not $SourceLease.Stream.CanWrite -or
        $SourceLease.Path -ine (Join-Path ([IO.Path]::GetFullPath($TargetDir)) 'rune-win64-source.lock')){
        throw 'Rune source preparation requires the exclusive producer/reader lease.'
    }
    $savedGit=@{}
    $safeGit=@{GIT_OPTIONAL_LOCKS='0';GIT_NO_REPLACE_OBJECTS='1';GIT_CONFIG_NOSYSTEM='1';
        GIT_CONFIG_SYSTEM='NUL';GIT_CONFIG_GLOBAL='NUL';GIT_ATTR_NOSYSTEM='1';GIT_TERMINAL_PROMPT='0'}
    $gitKeys=@((Get-ChildItem Env: | Where-Object Name -Like 'GIT_*').Name)+@($safeGit.Keys)
    foreach($key in ($gitKeys|Sort-Object -Unique)){
        $savedGit[$key]=[Environment]::GetEnvironmentVariable($key,'Process')
        [Environment]::SetEnvironmentVariable($key,$null,'Process')
    }
    foreach($key in $safeGit.Keys){[Environment]::SetEnvironmentVariable($key,$safeGit[$key],'Process')}
    try {
    $revision='d2cf2fd99fc7b7307d5809ee8af0edaabce84461'
    $patch=Join-Path $Root 'benchmarks\rune-compare\rune-live-render.patch'
    if((Get-FileHash -LiteralPath $patch).Hash -ne 'E81306B910C536DBE907529943B5FB802D7D15FD512960D801DF7A7C46B62555'){throw 'Rune renderer patch hash mismatch.'}
    $hidePatch=Join-Path $Root 'benchmarks\rune-compare\rune-win32-explicit-hide.patch'
    if((Get-FileHash -LiteralPath $hidePatch).Hash -ne '7719B94A2BE52358E3A9122608B49D608AFABAF3D7761615F8BA730ACD3B13A8'){throw 'Rune Win32 visibility patch hash mismatch.'}
    $mediaPatch=Join-Path $Root 'benchmarks\rune-compare\rune-gst-appsrc-pull.patch'
    if((Get-FileHash -LiteralPath $mediaPatch).Hash -ne '5C98C88D30D61374F56E6ECEAC0B69CF4345106764D13A86163A81B4E3E53C17'){throw 'Rune GStreamer range patch hash mismatch.'}
    $inputTagPatch=Join-Path $Root 'benchmarks\rune-compare\rune-native-input-owner-tag.patch'
    if((Get-FileHash -LiteralPath $inputTagPatch).Hash -ne '15A4268A408868F2DC2A45B0696A5E1B9C34F3A1A746D46A6B9C6B3E9FF20622'){throw 'Rune native input owner tag patch hash mismatch.'}
    $datePickerPatch=Join-Path $Root 'benchmarks\rune-compare\rune-ribbon-datepicker.patch'
    if((Get-FileHash -LiteralPath $datePickerPatch).Hash -ne '3CDEBEDCF6F0A89F65EE3FC72045B9B8F4F933797004840246D2FD5FFA899C7C'){throw 'Rune calendar optional lens forwarding patch hash mismatch.'}
    # The previous DateField intent cumulative patch is migration-only.
    $oldDateFieldPatch=Join-Path $Root 'benchmarks\rune-compare\rune-ribbon-datefield-intent-cumulative.patch'
    if((Get-FileHash -LiteralPath $oldDateFieldPatch).Hash -ne '713385E2921257454F22C93786DEC0CF34512274FFF5B6EF49F2B9DBBDED10F7'){throw 'Rune date field migration patch hash mismatch.'}
    $dateFieldPatch=Join-Path $Root 'benchmarks\rune-compare\rune-ribbon-datefield-stable-cumulative.patch'
    if((Get-FileHash -LiteralPath $dateFieldPatch).Hash -ne 'CB020CF0F74FABFDBACC29ED4347DA75B282BBC1C82C57A20FEC54B3CF05E63F'){throw 'Rune cumulative date field patch hash mismatch.'}
    $source=Join-Path $targetDir 'rune-patched-d2cf2fd'
    $marker=Join-Path $targetDir 'rune-patched-d2cf2fd.diff.sha256'
    function Get-RuneDiffHash {
        $diff=@(& git -C $source -c core.autocrlf=false diff --binary)
        if($LASTEXITCODE -ne 0){throw 'Cannot inspect Rune source patch.'}
        $bytes=[Text.Encoding]::UTF8.GetBytes(($diff -join "\n"))
        $sha=[Security.Cryptography.SHA256]::Create()
        try{[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','')}finally{$sha.Dispose()}
    }
    Assert-RuneOrdinaryPath $source -MissingLeaf
    Assert-RuneOrdinaryPath $marker -MissingLeaf
    function Get-DateFieldPatchProof {
        $proof=& python -B (Join-Path $Root 'ci/rune_date_patch_cache.py') --classify $source --proof-root $TargetDir
        if($LASTEXITCODE -ne 0){throw 'DateField source proof failed.'}
        return ($proof | ConvertFrom-Json)
    }
    if(-not(Test-Path -LiteralPath $source)){
        if(Test-Path -LiteralPath $marker){throw 'Unexpected source marker without owned Rune checkout.'}
        $checkouts=Join-Path $env:CARGO_HOME 'git\checkouts'
        $candidates=@(Get-ChildItem -LiteralPath $checkouts -Directory -ErrorAction SilentlyContinue | Where-Object Name -Like 'rune-*' | ForEach-Object {
            Get-ChildItem -LiteralPath $_.FullName -Directory | Where-Object Name -EQ 'd2cf2fd'
        })
        if($candidates.Count -eq 1){
            Assert-RuneOrdinaryPath $candidates[0].FullName
            & git clone --no-hardlinks --no-checkout --template= -- $candidates[0].FullName $source
        }else{
            & git clone --no-checkout --template= https://github.com/anomalyco/rune $source
        }
        if($LASTEXITCODE -ne 0){throw 'Could not obtain pinned Rune checkout.'}
        Assert-RuneOrdinaryPath $source
        & python -B (Join-Path $Root 'ci/rune_date_patch_cache.py') --validate-upstream $source --proof-root $TargetDir | Out-Null
        if($LASTEXITCODE -ne 0){throw 'Unsafe fresh Rune checkout.'}
        & git -C $source -c core.autocrlf=false checkout --detach $revision
        if($LASTEXITCODE -ne 0){throw 'Could not select pinned Rune revision.'}
        foreach($part in @($patch,$hidePatch,$mediaPatch,$inputTagPatch,$datePickerPatch)){
            & git -C $source -c core.autocrlf=false apply --check $part
            if($LASTEXITCODE -ne 0){throw 'Pinned Rune patch does not apply.'}
            & git -C $source -c core.autocrlf=false apply $part
            if($LASTEXITCODE -ne 0){throw 'Pinned Rune patch application failed.'}
        }
        & git -C $source -c core.autocrlf=false add -N -- changelog/unreleased/2026-12-22-manual-renderer-policy.md crates/rune-host/src/app/requests/live_renderer.rs crates/rune-host/src/window/linux/live_renderer.rs
        if($LASTEXITCODE -ne 0){throw 'Cannot fingerprint patch additions.'}
        if((Get-DateFieldPatchProof).state -ne 'pre'){throw 'Fresh Rune first five patches are not exact.'}
        $markerBytes=[Text.Encoding]::UTF8.GetBytes((Get-RuneDiffHash))
        $initial=[IO.File]::Open($marker,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try{$initial.Write($markerBytes,0,$markerBytes.Length);$initial.Flush($true)}finally{$initial.Dispose()}
    }
    # Existing caches are never advanced from a partial/older prefix. Prove
    # every expected tracked byte, raw Date postimage and exact original marker
    # before any mutation, including ignored/untracked/staged content.
    & python -B (Join-Path $Root 'ci/rune_date_patch_cache.py') --validate-upstream $source --proof-root $TargetDir | Out-Null
    if($LASTEXITCODE -ne 0){throw 'Unsafe existing Rune checkout.'}
    $beforeDate=Get-DateFieldPatchProof
    if(-not(Test-Path -LiteralPath $marker -PathType Leaf) -or
        ([IO.File]::ReadAllText($marker) -ne (Get-RuneDiffHash))){throw 'Patched Rune checkout marker differs or is missing.'}
    function Invoke-DateFieldPatch([string]$Patch,[bool]$Reverse=$false) {
        $patchArgs=@();if($Reverse){$patchArgs+= '--reverse'}
        & git -C $source -c core.autocrlf=false apply @patchArgs --check --whitespace=error $Patch
        if($LASTEXITCODE -ne 0){throw 'Exact DateField patch preflight failed.'}
        & git -C $source -c core.autocrlf=false apply @patchArgs --whitespace=error $Patch
        if($LASTEXITCODE -ne 0){throw 'Exact DateField patch operation failed.'}
    }
    Invoke-RuneDateSourceTransition $source $marker $beforeDate $oldDateFieldPatch $dateFieldPatch {Get-DateFieldPatchProof} {param($file,$reverse) Invoke-DateFieldPatch $file $reverse} {Get-RuneDiffHash} {
        & git -C $source -c core.autocrlf=false apply --reverse --check $dateFieldPatch
        if($LASTEXITCODE -ne 0){throw 'DateField cumulative reverse-check failed.'}
        & git -C $source -c core.autocrlf=false apply --reverse --check $datePickerPatch
        if($LASTEXITCODE -ne 0){throw 'Independent DatePicker reverse-check failed.'}
    }
    $untracked=@(& git -C $source ls-files --others --exclude-standard)
    if($LASTEXITCODE -ne 0 -or $untracked.Count -ne 0){throw 'Unexpected untracked files in patched Rune source.'}
    return $source
    } finally {
        foreach($key in $savedGit.Keys){[Environment]::SetEnvironmentVariable($key,$savedGit[$key],'Process')}
    }
}

function New-RuneWin64BuildStage([string]$Root,[string]$RuneSource) {
    $stage=Join-Path $Root ('target\win64-build-stage-'+[Guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($stage)
    $safe=$RuneSource.Replace('\','/')
    $cfg=Join-Path $stage 'rune-patch.toml'
    $text=@('[patch."https://github.com/anomalyco/rune"]',
        ('rune = {{ path = "{0}/crates/rune" }}' -f $safe),
        ('rune-host = {{ path = "{0}/crates/rune-host" }}' -f $safe),
        ('rune-i18n = {{ path = "{0}/crates/rune-i18n" }}' -f $safe),
        ('rune-kit-core = {{ path = "{0}/crates/rune-kit-core" }}' -f $safe),
        ('rune-svg = {{ path = "{0}/crates/rune-svg" }}' -f $safe))
    [IO.File]::WriteAllLines($cfg,$text,[Text.UTF8Encoding]::new($false))
    return $stage
}

function Find-RuneResourceCompiler {
    if($env:RUNE_RC){return (Get-Item -LiteralPath $env:RUNE_RC).FullName}
    $roots=@()
    foreach($key in @('HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots','HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots')){
        $entry=Get-ItemProperty -LiteralPath $key -Name KitsRoot10 -ErrorAction SilentlyContinue
        if($entry){$roots+=$entry.KitsRoot10}
    }
    if($env:WindowsSdkDir){$roots+=$env:WindowsSdkDir}
    foreach($sdk in ($roots|Select-Object -Unique)){
        $hit=Get-ChildItem -LiteralPath (Join-Path $sdk 'bin') -Directory -ErrorAction SilentlyContinue | Where-Object Name -Match '^\d+\.\d+\.\d+\.\d+$' |
            Sort-Object {[version]$_.Name} -Descending | ForEach-Object {Join-Path $_.FullName 'x64\rc.exe'} |
            Where-Object {Test-Path -LiteralPath $_ -PathType Leaf} | Select-Object -First 1
        if($hit){return $hit}
    }
    throw 'Windows SDK rc.exe not found. Set RUNE_RC to its full path.'
}

# Keep the package layout so both consumers resolve the same Cargo path dependency.
function Copy-RuneFrameMeterSources([string]$Root,[string]$Stage) {
    $from=Join-Path $Root 'crates\rune-frame-meter'
    $to=Join-Path $Stage 'crates\rune-frame-meter'
    [void][IO.Directory]::CreateDirectory($to)
    Copy-Item -LiteralPath (Join-Path $from 'Cargo.toml'),(Join-Path $from 'src') -Destination $to -Recurse
}

function Copy-RuneBuildInputs([string]$Root,[string]$Stage) {
    Copy-RuneFrameMeterSources $Root $Stage
    Copy-Item -LiteralPath (Join-Path $Root 'Cargo.toml'),(Join-Path $Root 'Cargo.lock'),(Join-Path $Root 'build.rs'),(Join-Path $Root 'src') -Destination $Stage -Recurse
    foreach($sub in @('examples\pascal\RuneGuiDemo\assets','examples\rust\render-stress')){
        [void][IO.Directory]::CreateDirectory((Join-Path $Stage $sub))
    }
    Copy-Item -LiteralPath (Join-Path $Root 'examples\pascal\RuneGuiDemo\assets\alpine.png'),(Join-Path $Root 'examples\pascal\RuneGuiDemo\assets\observatory-transit.mp4') -Destination (Join-Path $Stage 'examples\pascal\RuneGuiDemo\assets')
    Copy-Item -LiteralPath (Join-Path $Root 'examples\rust\render-stress\main.rs') -Destination (Join-Path $Stage 'examples\rust\render-stress')
}
function Assert-RuneBridgeVersion([string]$Root,[string]$Dll,[string]$ContractReceipt='') {
    $expected=[regex]::Match([IO.File]::ReadAllText((Join-Path $Root 'Cargo.toml')),'(?m)^version = "(\d+\.\d+\.\d+)"').Groups[1].Value
    $info=[Diagnostics.FileVersionInfo]::GetVersionInfo($Dll)
    if(-not $expected -or $info.FileVersion -ne $expected -or $info.ProductVersion -ne $expected -or
       $info.OriginalFilename -ne 'rune_bridge.dll' -or $info.ProductName -ne 'Rune FMX Bridge' -or
       [string]::IsNullOrWhiteSpace($info.FileDescription) -or
       "$($info.ProductMajorPart).$($info.ProductMinorPart).$($info.ProductBuildPart).$($info.ProductPrivatePart)" -ne "$expected.0" -or
       "$($info.FileMajorPart).$($info.FileMinorPart).$($info.FileBuildPart).$($info.FilePrivatePart)" -ne "$expected.0"){
        throw "Bridge VERSIONINFO does not match Cargo package version $expected : $Dll"
    }
    $verify=@('-B',(Join-Path $Root 'ci\verify_native_contract.py'),$Dll)
    if($ContractReceipt){$verify+=@('--json',$ContractReceipt)}
    & python @verify
    if($LASTEXITCODE -ne 0){throw "Native library failed the current private SDK contract: $Dll"}
}
function Remove-RuneBuildStage([string]$Root,[string]$Stage) {
    if(-not(Test-Path -LiteralPath $Stage)){return}
    $resolved=(Resolve-Path -LiteralPath $Stage).Path
    $target=(Resolve-Path -LiteralPath (Join-Path $Root 'target')).Path.TrimEnd('\')+'\'
    if($resolved -ne [IO.Path]::GetFullPath($Stage) -or -not $resolved.StartsWith($target,[StringComparison]::OrdinalIgnoreCase) -or
       (Split-Path -Leaf $resolved) -notlike 'win64-build-stage-*'){
        throw "Refusing unexpected stage cleanup: $resolved"
    }
    $links=@(Get-ChildItem -LiteralPath $resolved -Recurse -Force -Attributes ReparsePoint)
    if($links.Count -ne 0){throw 'Unexpected link in build stage; not deleting.'}
    Remove-Item -LiteralPath $resolved -Recurse -Force
}

# Public notice payloads are staged from private, binary-bound receipts. Never
# ship Cargo JSON, local build paths, or a guessed dependency list with a demo.
$RuneLegacyNotices=@('Inter-OFL.txt','Rune-MIT.txt','Rune-SVG-BSD-3-Clause.txt','RuneHighlights-Apache-2.0.txt','RuneHighlights-Attribution.txt','roxmltree-MIT.txt','roxmltree-APACHE-2.0.txt')
function Assert-RuneWin64NoticeInputs([string]$Out,[string[]]$Incoming=@()) {
    $cmd=@('preflight','--out',$Out)
    foreach($leaf in $Incoming){$cmd+=@('--incoming',$leaf)}
    & python -B (Join-Path $PSScriptRoot 'ci/retail_win64_notices.py') @cmd
    if($LASTEXITCODE -ne 0){throw 'Missing, changed or unrelated notice evidence. Use a fresh full Win64 stage; no native binary should be copied in isolation.'}
}
function Update-RuneWin64Notices([string]$Out) {
    & python -B (Join-Path $PSScriptRoot 'ci/retail_win64_notices.py') install --out $Out | Out-Null
    if($LASTEXITCODE -ne 0){throw 'Cannot stage the exact license payload for the installed binaries.'}
}
function Get-RuneWin64NoticePaths([string]$Out) {
    $names=@(& python -B (Join-Path $PSScriptRoot 'ci/distribution_notices.py') verify-retail --out $Out)
    if($LASTEXITCODE -ne 0){throw 'Retail license or third-party evidence is missing, unbound, or has changed.'}
    return $names
}
# Hash the distributable set, never include temporary build/probe directories.
function Write-RuneWin64Manifest([string]$Out) {
    . (Join-Path $PSScriptRoot 'ci/retail-xmldoc.ps1')
    $active=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'build/win64'))
    if([IO.Path]::GetFullPath($Out).TrimEnd('\') -ieq $active){
        # Partial builds also write a manifest; migrate verified old help before listing it.
        $previous=@(Save-RunePreviousXmlDoc $PSScriptRoot $Out; Get-RuneSupersededRibbonReport $PSScriptRoot $Out)
        Remove-RuneArchivedDocCopies $previous
    }
    $items=@()
    foreach($name in @('rune_bridge.dll','RuneGuiDemo.exe','RuneHeadlessDemo.exe',
        'RuneRenderStress.exe','RuneRenderStressRust.exe','RuneCompareFmx.exe',
        'RuneCompareBridge.exe','RuneCompareNative.exe','RuneSignsFmx.exe','RuneSignsBridge.exe','RuneSignsNative.exe',
        'RuneAnimationFmx.exe','RuneAnimationBridge.exe','RuneAnimationNative.exe','RuneGridDemo.exe','RuneRibbonDemo.exe','RuneRibbonGallery.exe','RuneThemeDemo.exe','RuneControlGallery.exe','RuneHybridVcl.exe','RuneHybridFmx.exe','RuneControllerDemo.exe','RuneMvvmExample.exe','RuneProjectionVcl.exe','MfcRibbonToRibbonX.exe',
        'headless_preview.png','fmx_preview.png','Inter-Regular.ttf','README.md')){
        $path=Join-Path $Out $name
        if(Test-Path -LiteralPath $path -PathType Leaf){$items+=Get-Item -LiteralPath $path}
    }
    foreach($rel in @(Get-RuneWin64NoticePaths $Out)) {
        $items+=Get-Item -LiteralPath (Join-Path $Out $rel)
    }
    $legacyDir=Join-Path $Out 'licenses'
    if(Test-Path -LiteralPath $legacyDir -PathType Container){
        foreach($file in @(Get-ChildItem -LiteralPath $legacyDir -File -Recurse)){
            if($file.DirectoryName -ine $legacyDir -or $RuneLegacyNotices -cnotcontains $file.Name){throw "Unclassified legacy license alias: $($file.Name)"}
            $items+=$file
        }
    }
    foreach($name in @('atlas-samples','ru-signs-font','ribbon-samples','docs')){
        $path=Join-Path $Out $name
        if(Test-Path -LiteralPath $path -PathType Container){
            $items+=Get-ChildItem -LiteralPath $path -File -Recurse
        }
    }
    $base=(Resolve-Path -LiteralPath $Out).Path.TrimEnd('\')+'\'
    $lines=@(foreach($item in ($items|Sort-Object FullName)){
        if(-not $item.FullName.StartsWith($base,[StringComparison]::OrdinalIgnoreCase)){throw 'Invalid manifest path.'}
        $rel=$item.FullName.Substring($base.Length).Replace('\','/')
        Assert-RuneRetailManifestEntry $rel $item
        "$((Get-FileHash -LiteralPath $item.FullName -Algorithm SHA256).Hash.ToLowerInvariant())  $rel"
    })
    [IO.File]::WriteAllLines((Join-Path $Out 'RuneCurrent-SHA256SUMS.txt'),$lines,[Text.UTF8Encoding]::new($false))
}
function Assert-RuneRegistryLock([string]$Original,[string]$Staged) {
    function Records([string]$Path) {
        $text=[IO.File]::ReadAllText($Path)
        foreach($section in ($text -split '(?m)^\[\[package\]\]')){
            if($section -notmatch '(?m)^source = "registry\+'){continue}
            $name=[regex]::Match($section,'(?m)^name = "([^"]+)"').Groups[1].Value
            $version=[regex]::Match($section,'(?m)^version = "([^"]+)"').Groups[1].Value
            $hash=[regex]::Match($section,'(?m)^checksum = "([^"]+)"').Groups[1].Value
            if(-not $name -or -not $version -or -not $hash){throw 'Malformed registry lock entry.'}
            "$name|$version|$hash"
        }
    }
    $a=@(Records $Original | Sort-Object)
    $b=@(Records $Staged | Sort-Object)
    if(@(Compare-Object $a $b).Count){throw 'Registry packages or checksums changed during Rune source substitution.'}
}

# Build an independent Rune executable from the same pinned patched upstream
# checkout. Keep the project's registry lock unchanged; only the staged
# lock may substitute local Rune path crates.
function Build-RuneNativeWin64Project([string]$Root,[string]$Manifest,[string]$Binary,[string]$Out) {
    $old=@{RUSTUP_HOME=$env:RUSTUP_HOME;CARGO_HOME=$env:CARGO_HOME;CARGO_TARGET_DIR=$env:CARGO_TARGET_DIR}
    $target='x86_64-pc-windows-msvc'
    $toolchain="1.99.1-$target"
    $targetDir=Join-Path $Root 'target'
    $stage=$null
    $complete=$false
    $sourceLease=$null
    Push-Location -LiteralPath $Root
    try {
        $env:RUSTUP_HOME=Join-Path $targetDir 'rustup-home'
        $env:CARGO_HOME=Join-Path $targetDir 'cargo-home'
        $env:CARGO_TARGET_DIR=$targetDir
        $sourceLease=Enter-RuneWin64SourceLease $targetDir
        $source=Initialize-RuneWin64Source $Root -TargetDir $targetDir -SourceLease $sourceLease
        $stage=New-RuneWin64BuildStage $Root $source
        $crate=Split-Path -Parent (Get-Item -LiteralPath $Manifest).FullName
        $subject=Split-Path -Leaf $crate
        $src=Join-Path $stage "examples\rust\$subject"
        [void][IO.Directory]::CreateDirectory($src)
        foreach($file in @(Get-ChildItem -LiteralPath $crate -File | Where-Object {$_.Extension -in @('.rs','.toml','.lock')})){
            Copy-Item -LiteralPath $file.FullName -Destination $src
        }
        $nested=Join-Path $crate 'src'
        if(Test-Path -LiteralPath $nested -PathType Container){
            if(@(Get-ChildItem -LiteralPath $nested -Recurse -Force -Attributes ReparsePoint).Count){throw "Unexpected link in native sources: $nested"}
            Copy-Item -LiteralPath $nested -Destination $src -Recurse
        }
        $cfg=@('--config',(Join-Path $stage 'rune-patch.toml'))
        $man=Join-Path $src 'Cargo.toml'
        & rustup run $toolchain cargo @cfg metadata --format-version 1 --filter-platform $target --manifest-path $man | Out-Null
        if($LASTEXITCODE -ne 0){throw "Resolve staged $Binary failed"}
        Assert-RuneRegistryLock (Join-Path $crate 'Cargo.lock') (Join-Path $src 'Cargo.lock')
        & rustup run $toolchain cargo @cfg test --locked --target $target --manifest-path $man
        if($LASTEXITCODE -ne 0){throw "Tests $Binary failed"}
        & python -B (Join-Path $Root 'ci/retail_win64_notices.py') standalone --manifest $man --project-root $stage --upstream $source --config $cfg[1] --toolchain $toolchain --subject $subject --binary "$Binary.exe" --shared $targetDir --out-leaf (Join-Path $Out "$Binary.exe")
        if($LASTEXITCODE -ne 0){throw "Build or bind native notices for $Binary failed"}
        & (Join-Path $Root 'tests\acceptance\check_runtime_win64.ps1') -Path (Join-Path $Out "$Binary.exe")
        $complete=$true
    } finally {
        Exit-RuneWin64SourceLease $sourceLease
        Pop-Location
        foreach($k in $old.Keys){[Environment]::SetEnvironmentVariable($k,$old[$k],'Process')}
        if($stage -and $complete){Remove-RuneBuildStage $Root $stage}
        elseif($stage){Write-Output "Retained failed build stage: $stage"}
    }
}

# Read RT_MANIFEST #1 from the PE resource directory without executing the EXE.
function Assert-RuneDelphiManifest([string]$Path) {
    if (-not ('RuneManifestResource' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
public static class RuneManifestResource {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr LoadLibraryEx(string path, IntPtr file, uint flags);
    [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr FindResourceW(IntPtr module, IntPtr name, IntPtr type);
    [DllImport("kernel32.dll", SetLastError=true)] static extern uint SizeofResource(IntPtr module, IntPtr resource);
    [DllImport("kernel32.dll", SetLastError=true)] static extern IntPtr LoadResource(IntPtr module, IntPtr resource);
    [DllImport("kernel32.dll")] static extern IntPtr LockResource(IntPtr resource);
    [DllImport("kernel32.dll")] static extern bool FreeLibrary(IntPtr module);
    public static byte[] Read(string path) {
        var h=LoadLibraryEx(path, IntPtr.Zero, 0x22);
        if(h==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
        try {
            var r=FindResourceW(h,new IntPtr(1),new IntPtr(24));
            if(r==IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
            uint n=SizeofResource(h,r); var p=LockResource(LoadResource(h,r));
            if(n==0 || p==IntPtr.Zero) throw new InvalidOperationException("Empty manifest resource");
            var bytes=new byte[checked((int)n)]; Marshal.Copy(p,bytes,0,bytes.Length); return bytes;
        } finally { FreeLibrary(h); }
    }
}
'@
    }
    $full=(Resolve-Path -LiteralPath $Path).Path
    $bytes=[RuneManifestResource]::Read($full)
    $stream=[IO.MemoryStream]::new($bytes)
    try { $xml=[xml]::new(); $xml.Load($stream) } finally { $stream.Dispose() }
    $dpi=$xml.SelectSingleNode("//*[local-name()='dpiAwareness' and namespace-uri()='http://schemas.microsoft.com/SMI/2016/WindowsSettings']")
    $theme=$xml.SelectSingleNode("//*[local-name()='dependency']//*[local-name()='assemblyIdentity' and @name='Microsoft.Windows.Common-Controls' and @version='6.0.0.0']")
    if ($null -eq $dpi -or $dpi.InnerText -ne 'PerMonitorV2' -or $null -eq $theme) { throw "Missing PerMonitorV2 or Common-Controls v6 in $full" }
    Write-Output "Verified embedded Delphi manifest: $full"
}

# Distribution builds may never bind a private consumer include into a shipped executable.
# Do not clear the full define list: AUTOPILOT and other project flags must survive.
function Assert-RuneOfficialDelphiDefines([string[]]$ExtraProperties=@()) {
    $reserved='(?i)(?<![a-z0-9_])USER_DEFINES_INC(?![a-z0-9_])'
    $values=@(
        @('DCC_Define',[string]$env:DCC_Define),
        @('DCC_AdditionalSwitches',[string]$env:DCC_AdditionalSwitches)
    )
    foreach($arg in $ExtraProperties) {
        $arg=[Uri]::UnescapeDataString([string]$arg)
        foreach($m in [regex]::Matches($arg,'(?i)(?:[-/](?:p|property):|[;,])\s*(DCC_Define|DCC_AdditionalSwitches)\s*=\s*(.*?)(?=[;,]\s*[a-z_][\w.-]*\s*=|$)')) {
            $values+=,@($m.Groups[1].Value,$m.Groups[2].Value)
        }
    }
    foreach($pair in $values) {
        $key=$pair[0]; $raw=[Uri]::UnescapeDataString([string]$pair[1])
        if($raw.Length -gt 1 -and $raw[0] -eq '"' -and $raw[-1] -eq '"'){$raw=$raw.Substring(1,$raw.Length-2)}
        if($key -ieq 'DCC_Define') {
            $definitions=@($raw)
        } else {
            # Inspect only the -D definitions, not an unrelated switch or search path.
            $definitions=@([regex]::Matches($raw,'(?i)(?:^|\s)[-/]D\s*(?:"([^"]*)"|([^\s"]+))') | ForEach-Object {
                $_.Groups[1].Value+$_.Groups[2].Value
            })
        }
        foreach($definition in $definitions) {
            if($definition -match $reserved) {
                throw 'Official Delphi package builds must not enable USER_DEFINES_INC. Remove that symbol from the build environment/options, or enable it in your own consumer project.'
            }
        }
    }
}

# Use project-based resource generation for all packaged Delphi executables.
function Invoke-RuneDelphiWin64Build([string]$DelphiRoot,[string]$Project,[string]$ExeOutput,[string]$DcuOutput,[string[]]$ExtraProperties=@()) {
    Assert-RuneOfficialDelphiDefines $ExtraProperties
    $projectFile=(Resolve-Path -LiteralPath ([IO.Path]::ChangeExtension($Project,'.dproj'))).Path
    $ExeOutput=[IO.Path]::GetFullPath($ExeOutput); $DcuOutput=[IO.Path]::GetFullPath($DcuOutput)
    [void][IO.Directory]::CreateDirectory($ExeOutput); [void][IO.Directory]::CreateDirectory($DcuOutput)
    $msbuild=Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\MSBuild.exe'
    $saved=@{}
    foreach($key in @('BDS','BDSCOMMONDIR','BDSINCLUDE','LANGDIR','Path')){$saved[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
    try {
        $same = $saved.BDS -and $saved.BDS.TrimEnd('\') -ieq $DelphiRoot.TrimEnd('\')
        $keys = @('BDSCOMMONDIR','BDSINCLUDE','LANGDIR')
        $missing = @($keys | Where-Object { -not $same -or [string]::IsNullOrWhiteSpace($saved[$_]) })
        if ($missing.Count) {
            $selected = Get-RuneDelphiBuildEnvironment $DelphiRoot
            foreach ($key in $missing) { [Environment]::SetEnvironmentVariable($key,$selected[$key],'Process') }
        }
        $env:BDS=$DelphiRoot; $env:Path="$(Join-Path $DelphiRoot 'bin');$env:Path"
        & $msbuild $projectFile /t:Rebuild /p:Config=Release /p:Platform=Win64 "/p:DCC_ExeOutput=$ExeOutput" "/p:DCC_DcuOutput=$DcuOutput" "/p:BRCC_OutputDir=$DcuOutput\" /v:minimal @ExtraProperties
        if($LASTEXITCODE -ne 0){throw "Delphi MSBuild failed: $projectFile ($LASTEXITCODE)"}
        Assert-RuneDelphiManifest (Join-Path $ExeOutput ([IO.Path]::GetFileNameWithoutExtension($projectFile)+'.exe'))
    } finally { foreach($key in $saved.Keys){[Environment]::SetEnvironmentVariable($key,$saved[$key],'Process')} }
}
