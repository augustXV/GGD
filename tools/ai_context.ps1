[CmdletBinding()]
param([string]$Topic, [switch]$Changed, [switch]$List, [switch]$SkipGraph)
$options = @('context')
if ($Topic) { $options += "--topic=$Topic" }
if ($Changed) { $options += '--changed' }
if ($List) { $options += '--list' }
if ($SkipGraph) { $options += '--skip-graph' }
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
