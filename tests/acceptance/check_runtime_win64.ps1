param([Parameter(Mandatory)][string[]] $Path)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Test-Win64Imports([string] $File) {
    $pe = [IO.File]::ReadAllBytes((Get-Item -LiteralPath $File).FullName)
    $nt = [BitConverter]::ToInt32($pe, 0x3c)
    if ($nt -lt 64 -or $nt -gt ($pe.Length - 264) -or
        [BitConverter]::ToUInt32($pe, $nt) -ne 0x4550 -or
        [BitConverter]::ToUInt16($pe, $nt + 4) -ne 0x8664 -or
        [BitConverter]::ToUInt16($pe, $nt + 24) -ne 0x020b) {
        throw "Expected an AMD64 PE32+ image: $File."
    }
    $sectionCount = [BitConverter]::ToUInt16($pe, $nt + 6)
    $opt = $nt + 24
    $firstSection = $opt + [BitConverter]::ToUInt16($pe, $nt + 20)
    if ($firstSection + 40 * $sectionCount -gt $pe.Length) { throw "Invalid PE sections: $File." }
    function Resolve-Rva([uint32] $Rva) {
        for ($i = 0; $i -lt $sectionCount; $i++) {
            $s = $firstSection + 40 * $i
            $va = [BitConverter]::ToUInt32($pe, $s + 12)
            $rawSize = [BitConverter]::ToUInt32($pe, $s + 16)
            if ($Rva -ge $va -and [long]$Rva -lt ([long]$va + $rawSize)) {
                $offset = [long][BitConverter]::ToUInt32($pe, $s + 20) + $Rva - $va
                if ($offset -ge $pe.Length) { break }
                return [int]$offset
            }
        }
        throw "Unmapped PE RVA $Rva in $File."
    }
    # Ordinary and delay-loaded imports. Delay descriptors use 32-bit RVAs
    # on PE32+; reject the obsolete VA form instead of missing a dependency.
    foreach ($entry in @(@(1, 20, 12), @(13, 32, 4))) {
        $index, $stride, $nameField = $entry
        if ([BitConverter]::ToUInt32($pe, $opt + 108) -le $index) { continue }
        $dir = $opt + 112 + 8 * $index
        $rva = [BitConverter]::ToUInt32($pe, $dir)
        if ($rva -eq 0) { continue }
        $end = (Resolve-Rva $rva) + [long][BitConverter]::ToUInt32($pe, $dir + 4)
        $terminated = $false
        for ($at = Resolve-Rva $rva; $at + $stride -le [Math]::Min($end, $pe.Length); $at += $stride) {
            $nameRva = [BitConverter]::ToUInt32($pe, $at + $nameField)
            if ($nameRva -eq 0) { $terminated = $true; break }
            if ($index -eq 13 -and ([BitConverter]::ToUInt32($pe, $at) -band 1) -eq 0) {
                throw "Unsupported PE delay descriptor: $File."
            }
            $nameAt = Resolve-Rva $nameRva
            $nul = [Array]::IndexOf($pe, [byte]0, $nameAt)
            if ($nul -lt 0 -or $nul - $nameAt -gt 260) { throw "Invalid PE import name: $File." }
            $dll = [Text.Encoding]::ASCII.GetString($pe, $nameAt, $nul - $nameAt)
            if ($dll -match '^(vcruntime|msvcp|msvcr|concrt|vcomp)[0-9].*\.dll$') {
                throw "Unexpected external Visual C++ runtime $dll in $File. Check Rust flags include +crt-static."
            }
        }
        if (-not $terminated) { throw "Unterminated PE import table: $File." }
    }
    Write-Output "No external Visual C++ runtime imports: $File"
}

foreach ($file in $Path) { Test-Win64Imports $file }

