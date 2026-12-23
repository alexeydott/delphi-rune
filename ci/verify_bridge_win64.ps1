param([Parameter(Mandatory)][string]$Dll,[string]$ContractReceipt='')
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'build-win64-common.ps1')
Assert-RuneBridgeVersion $root $Dll $ContractReceipt
& (Join-Path $root 'tests\acceptance\check_runtime_win64.ps1') -Path $Dll
