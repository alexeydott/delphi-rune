param([string]$Common=(Join-Path $PSScriptRoot '..\..\build-win64-common.ps1'))
$ErrorActionPreference='Stop'
. $Common
$owned=Join-Path ([IO.Path]::GetTempPath()) ('rune-date-source-lease-'+[Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($owned)
$source=Join-Path $owned 'source'
[void][IO.Directory]::CreateDirectory($source)
$field=Join-Path $source 'field.rs'
$marker=Join-Path $owned 'marker'
$lease=$null
$passed=0
function Must([bool]$condition,[string]$what){if(-not $condition){throw $what};$script:passed++;Write-Output "PASS $what"}
function Reject([scriptblock]$Action,[string]$what){
    $thrown=$false
    try{& $Action}catch{$thrown=$true}
    Must $thrown $what
}
function WriteState([string]$State){[IO.File]::WriteAllText($field,$State,[Text.UTF8Encoding]::new($false))}
function GetStateProof {
    $state=[IO.File]::ReadAllText($field)
    if($state -notin @('old','pre','new')){throw 'Mixed fixture source'}
    $digest=(Get-FileHash -LiteralPath $field).Hash
    [pscustomobject]@{state=$state;tree=$digest;raw_diff_sha256=$digest;status_sha256=$state;
        files=[pscustomobject]@{'field.rs'=$digest}}
}
function GetStateFingerprint {(Get-FileHash -LiteralPath $field).Hash}
$mode='success'
function ApplyState([string]$Patch,[bool]$Reverse){
    $current=[IO.File]::ReadAllText($field)
    if($Patch -eq 'v1'){
        if($Reverse -and $current -eq 'old'){WriteState 'pre'}
        elseif(-not $Reverse -and $current -eq 'pre'){WriteState 'old'}
        else{throw 'Invalid v1 state'}
    }elseif($Patch -eq 'v2'){
        if($Reverse -and $current -eq 'new'){WriteState 'pre'}
        elseif(-not $Reverse -and $current -eq 'pre'){
            if($mode -eq 'apply-failure'){throw 'Simulated reviewed v2 apply failure'}
            WriteState 'new'
        }else{throw 'Invalid v2 state'}
    }else{throw 'Invalid fixture patch'}
}
function Transition {
    Invoke-RuneDateSourceTransition $source $marker (GetStateProof) 'v1' 'v2' {GetStateProof} {param($part,$reverse) ApplyState $part $reverse} {GetStateFingerprint} {
        if((GetStateProof).state -ne 'new'){throw 'Final proof did not observe new state'}
    }
}
function OldFixture {
    WriteState 'old'
    [IO.File]::WriteAllText($marker,(GetStateFingerprint),[Text.UTF8Encoding]::new($false))
}
try {
    $lease=Enter-RuneWin64SourceLease $owned
    Reject {Enter-RuneWin64SourceLease $owned} 'second source producer cannot take active lease'
    Must ([IO.File]::Exists($lease.Path)) 'active lock retained'
    OldFixture
    $old=[IO.File]::ReadAllBytes($marker)
    $oldStamp=[IO.File]::GetLastWriteTimeUtc($field)
    $mode='apply-failure'
    Reject {Transition} 'source apply failure is reported'
    Must ((GetStateProof).state -eq 'old') 'source apply failure restored exact old file'
    Must ([IO.File]::GetLastWriteTimeUtc($field) -eq $oldStamp) 'source rollback restores file timestamp'
    Must ([Convert]::ToBase64String([IO.File]::ReadAllBytes($marker)) -eq [Convert]::ToBase64String($old)) 'source failure preserves exact marker'
    $mode='success'
    # Windows actual denied atomic replacement, not a mocked marker API.
    $reader=[IO.File]::Open($marker,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try{Reject {Transition} 'real Windows marker replacement sharing violation reported'}
    finally{$reader.Dispose()}
    Must ((GetStateProof).state -eq 'old') 'marker failure reverts exact source'
    Must ([IO.File]::GetLastWriteTimeUtc($field) -eq $oldStamp) 'marker failure preserves file timestamp'
    Must ([Convert]::ToBase64String([IO.File]::ReadAllBytes($marker)) -eq [Convert]::ToBase64String($old)) 'marker failure preserves original bytes'
    Transition
    Must ((GetStateProof).state -eq 'new') 'verified source upgraded'
    Must ([IO.File]::ReadAllText($marker) -eq (GetStateFingerprint)) 'actual atomic marker matches new source'
    $beforeField=[IO.File]::GetLastWriteTimeUtc($field);$beforeMarker=[IO.File]::GetLastWriteTimeUtc($marker)
    Transition
    Must (([IO.File]::GetLastWriteTimeUtc($field) -eq $beforeField) -and ([IO.File]::GetLastWriteTimeUtc($marker) -eq $beforeMarker)) 'idempotent verified repeat makes no writes'
    Exit-RuneWin64SourceLease $lease
    $lease=$null
    $lock=Join-Path $owned 'rune-win64-source.lock'
    Must (-not [IO.File]::Exists($lock)) 'only own source lock removed'
    [IO.File]::WriteAllText($lock,'alien')
    Reject {Enter-RuneWin64SourceLease $owned} 'existing unrelated lock refused'
    Must ([IO.File]::ReadAllText($lock) -eq 'alien') 'unrelated lock bytes preserved'
    [IO.File]::Delete($lock)
    Must (@(Get-ChildItem -LiteralPath $owned -Filter 'marker.date-migrate-*').Count -eq 0) 'no abandoned migration marker files'
    Write-Output "PASS $passed/$passed source lease and atomic rollback checks"
} finally {
    if($lease){Exit-RuneWin64SourceLease $lease}
    # This test creates only these exact files under its unique owned path;
    # never enumerate and recursively remove an external cache.
    foreach($file in @($field,$marker,(Join-Path $owned 'rune-win64-source.lock'))){
        if([IO.File]::Exists($file)){Assert-RuneOrdinaryPath $file;[IO.File]::Delete($file)}
    }
    [IO.Directory]::Delete($source)
    [IO.Directory]::Delete($owned)
}
