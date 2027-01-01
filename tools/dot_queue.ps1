# One active task, FIFO tail, one report log. No lock files or background processes.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Add','Claim','Done','Error','Retry','Status')] [string]$Action,
    [ValidatePattern('^[a-z0-9-]+$')] [string]$Id,
    [string]$Body,
    [string]$Token
)
$ErrorActionPreference = 'Stop'
if ($Action -ne 'Status' -and !$Id) { throw 'Task ID required.' }
$dir = Join-Path (Split-Path $PSScriptRoot -Parent) '.dot'
$task = Join-Path $dir 'TASK.md'
$report = Join-Path $dir 'REPORT.md'
$utf8 = [Text.UTF8Encoding]::new($false)
$sep = "`n<!-- NEXT-DOT-JOB -->`n"
function Save-DotText([string]$Path,[string]$Text) {
    $temp = $Path + '.tmp'
    [IO.File]::WriteAllText($temp,$Text,$utf8)
    if ([IO.File]::Exists($Path)) { [IO.File]::Move($temp,$Path,$true) }
    else { [IO.File]::Move($temp,$Path) }
}
$mutex = [Threading.Mutex]::new($false,'Global\GGD-Dot-Queue-v1')
$locked = $false
try {
    try { $locked = $mutex.WaitOne(10000) } catch [Threading.AbandonedMutexException] { $locked = $true }
    if (!$locked) { throw 'Queue busy, retry later.' }
    $raw = if ([IO.File]::Exists($task)) { [IO.File]::ReadAllText($task).Replace("`r`n","`n") } else { "DONE`n" }
    $parts = $raw -split "`n",2
    $status = $parts[0]
    $jobs = @($parts[1] -split [regex]::Escape($sep))
    $head = $jobs[0]
    if ($Action -eq 'Status') {
        $ids = @(foreach ($job in $jobs) {
            if ($job -match '^ID ([a-z0-9-]+)(?:\n|$)') { $Matches[1] }
        })
        [pscustomobject]@{
            Status = $status
            Active = if ($status -ne 'DONE' -and $ids.Count) { $ids[0] }
            Claimed = $status -eq 'READ' -and $head -cmatch '^ID [^\n]+\nOWNER [0-9a-f]{32}\n'
            Waiting = @($ids | Select-Object -Skip 1)
            QueueUpdated = if (Test-Path -LiteralPath $task) { (Get-Item -LiteralPath $task).LastWriteTime }
            LatestReport = if (Test-Path -LiteralPath $report) {
                (Get-Content -LiteralPath $report -TotalCount 1) -replace ' [0-9a-f]{32}$',''
            }
        }
        return
    }
    $log = if ([IO.File]::Exists($report)) { [IO.File]::ReadAllText($report) } else { '' }
    if ($Action -eq 'Add') {
        if (!$Body -or $Body.Contains('<!-- NEXT-DOT-JOB -->')) { throw 'Invalid task body.' }
        if ($raw -match "(?m)^ID $Id$" -or $log -match "(?m)^## $Id DONE ") { throw 'Duplicate task ID.' }
        $entry = "ID $Id`n$Body"
        if ($status -eq 'DONE' -and $jobs.Count -eq 1) { $raw = "NEW`n$entry" }
        elseif ($status -in 'NEW','READ','ERROR') { $raw = $raw.TrimEnd() + $sep + $entry }
        else { throw 'Unexpected status. Queue left intact.' }
        Save-DotText $task $raw
        return
    }
    if (!$head.StartsWith("ID $Id`n")) { throw 'Different active task.' }
    if ($Action -eq 'Claim') {
        if ($status -ne 'NEW' -or $head -match '(?m)^OWNER ') { return }
        $key = [guid]::NewGuid().ToString('N')
        $jobs[0] = "ID $Id`nOWNER $key`n" + $head.Substring(("ID $Id`n").Length)
        Save-DotText $task ("READ`n" + ($jobs -join $sep))
        "OWNER $key"
        $head
        return
    }
    if ($Action -eq 'Retry') {
        if ($status -ne 'ERROR') { throw 'Only a stopped task can be retried.' }
        $jobs[0] = $head -replace '^(ID [^\n]+\n)OWNER [0-9a-f]{32}\n','$1'
        Save-DotText $task ("NEW`n" + ($jobs -join $sep))
        return
    }
    if ($status -ne 'READ' -or $Token -notmatch '^[0-9a-f]{32}$' -or !$head.StartsWith("ID $Id`nOWNER $Token`n") -or !$Body) { throw 'Missing report or wrong task owner.' }
    $result = $Action.ToUpperInvariant()
    if (!$log.Contains("## $Id $result $Token")) {
        Save-DotText $report ("## $Id $result $Token`n$Body`n`n" + $log)
    }
    if ($result -eq 'DONE' -and $jobs.Count -gt 1) {
        Save-DotText $task ("NEW`n" + ($jobs[1..($jobs.Count-1)] -join $sep))
    } else {
        Save-DotText $task ("$result`n" + $parts[1])
    }
} finally {
    if ($locked) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
