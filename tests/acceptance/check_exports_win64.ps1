[CmdletBinding()]
param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][string[]]$Required)
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
$pe=[IO.File]::ReadAllBytes((Get-Item -LiteralPath $Path).FullName)
function Bounds([long]$at,[long]$size) {
    if($at -lt 0 -or $size -lt 0 -or $at -gt $pe.LongLength-$size){throw "PE offset out of bounds: $Path"}
}
function U16([long]$at){Bounds $at 2;[BitConverter]::ToUInt16($pe,[int]$at)}
function U32([long]$at){Bounds $at 4;[BitConverter]::ToUInt32($pe,[int]$at)}
$nt=U32 0x3c
if((U16 0) -ne 0x5a4d -or (U32 $nt) -ne 0x4550 -or (U16 ($nt+4)) -ne 0x8664){throw "Expected Win64 PE: $Path"}
$opt=[long]$nt+24
if((U16 $opt) -ne 0x20b -or (U32 ($opt+108)) -lt 1){throw "Invalid PE optional header: $Path"}
$nsec=U16 ($nt+6);$first=$opt+(U16 ($nt+20));Bounds $first (40L*$nsec)
function Rva([uint32]$r,[long]$size) {
    for($i=0;$i -lt $nsec;$i++){
        $s=$first+40L*$i;$va=U32 ($s+12);$raw=U32 ($s+16)
        $offset=[long]$r-[long]$va
        if($offset -ge 0 -and $size -le [long]$raw -and $offset -le [long]$raw-$size){
            $p=[long](U32 ($s+20))+$offset;Bounds $p $size;return $p
        }
    }
    throw "Unmapped RVA: $r ($Path)"
}
$er=U32 ($opt+112);$esz=U32 ($opt+116)
if($er -eq 0 -or $esz -lt 40){throw "No PE export directory: $Path"}
$e=Rva $er 40
$nf=U32 ($e+20);$nn=U32 ($e+24)
if($nf -gt 100000 -or $nn -gt 100000){throw "Implausible export table: $Path"}
$functions=Rva (U32 ($e+28)) (4L*$nf)
$names=Rva (U32 ($e+32)) (4L*$nn)
$ords=Rva (U32 ($e+36)) (2L*$nn)
$own=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
for($i=0;$i -lt $nn;$i++){
    $p=Rva (U32 ($names+4L*$i)) 1
    $zero=[Array]::IndexOf($pe,[byte]0,[int]$p)
    if($zero -lt 0 -or $zero-$p -gt 1024){throw "Invalid export name: $Path"}
    $name=[Text.Encoding]::ASCII.GetString($pe,[int]$p,[int]($zero-$p))
    $ord=U16 ($ords+2L*$i)
    if($ord -ge $nf){throw "Invalid ordinal: $Path"}
    $f=U32 ($functions+4L*$ord)
    if($f -ne 0 -and -not([long]$f -ge [long]$er -and [long]$f -lt [long]$er+[long]$esz)){[void]$own.Add($name)}
}
foreach($name in $Required){if(-not $own.Contains($name)){throw "Missing own export '$name': $Path"}}
Write-Output "Required Win64 exports present: $($Required -join ', ') in $Path"
