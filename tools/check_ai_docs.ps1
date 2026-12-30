[CmdletBinding()]
param([switch]$Strict)
$options = @('check')
if ($Strict) { $options += '--strict' }
$ErrorActionPreference = 'Stop'
$python = "$env:LOCALAPPDATA/GraphifyGGD/Scripts/python.exe"
if (!(Test-Path -LiteralPath $python)) { $python = 'D:/python/python.exe' }
Push-Location (Split-Path $PSScriptRoot)
try {
    & $python -X utf8 "$PSScriptRoot/ai_docs.py" @options
    exit $LASTEXITCODE
} finally {
    Pop-Location
}
