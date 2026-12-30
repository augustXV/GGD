[CmdletBinding()]
param(
    [string]$Mode = 'Quick',
    [string]$Subsystem = 'all',
    [string]$Test = '',
    [string]$Godot = '',
    [string]$Python = '',
    [switch]$NoGpu,
    [switch]$List
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$runId = (Get-Date -Format 'yyyyMMdd-HHmmss-fff') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8)
$runDir = Join-Path $root ".godot\dev-tests\$runId"
New-Item -ItemType Directory -Path $runDir -Force | Out-Null
$started = [DateTimeOffset]::Now
$clock = [Diagnostics.Stopwatch]::StartNew()
$results = [Collections.Generic.List[object]]::new()
$summaryLines = [Collections.Generic.List[string]]::new()
$selectedCount = 0
$skippedGpu = 0

function Say([string]$line) {
    Write-Host $line
    $summaryLines.Add($line)
}
function Finish([int]$code, [string]$reason) {
    $clock.Stop()
    $counts = [ordered]@{}
    foreach ($row in $results) {
        if (-not $counts.Contains($row.status)) { $counts[$row.status] = 0 }
        $counts[$row.status]++
    }
    Say ("TOTAL {0:N2}s | {1} executed | {2} GPU skipped | {3}" -f $clock.Elapsed.TotalSeconds,$results.Count,$skippedGpu,$reason)
    Say ('RESULTS: ' + (($counts.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ', '))
    Say "Report: $runDir\summary.json"
    $report = [ordered]@{
        version=1; mode=$Mode; subsystem=$Subsystem; test=$Test; godot=$Godot; python=$Python; started=$started.ToString('o'); duration_seconds=[Math]::Round($clock.Elapsed.TotalSeconds,3); selected=$selectedCount; executed=$results.Count; skipped_gpu=$skippedGpu; counts=$counts; exit_code=$code; reason=$reason; results=@($results.ToArray())
    }
    $report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $runDir 'summary.json') -Encoding UTF8
    $summaryLines | Set-Content -LiteralPath (Join-Path $runDir 'summary.txt') -Encoding UTF8
    exit $code
}

function Invoke-Case($case, [string]$backend, [string]$resolution) {
    $suffix = if ($backend -eq 'headless') { 'headless' } else { "gpu-$resolution" }
    $name = "$($case.id)-$suffix"
    $dir = Join-Path $runDir $name
    $artifacts = Join-Path $dir 'artifacts'
    $profile = Join-Path $dir 'profile'
    New-Item -ItemType Directory -Path $artifacts,$profile -Force | Out-Null
    $executable = $Godot
    if ($case.PSObject.Properties.Name -contains 'runner' -and $case.runner -eq 'python') {
        $executable = $Python
        $argv = @('-X','utf8',(Join-Path $root $case.file.Substring(6)))
    } else {
        $argv = @('--path',$root,'--log-file',(Join-Path $dir 'godot.log'))
        if ($backend -eq 'headless') { $argv += '--headless' }
        else {
            $argv += @('--resolution',$resolution,'--position','20,20')
        }
        if ($case.file.EndsWith('.gd')) { $argv += @('--script',$case.file) }
        else { $argv += $case.file }
        $extra = @($case.args | Where-Object { $null -ne $_ })
        if ($backend -eq 'gpu' -and $case.PSObject.Properties.Name -contains 'gpu_args') { $extra += @($case.gpu_args) }
        if ($extra.Count -gt 0) { $argv += '--'; $argv += $extra }
    }
    # Windows argument quoting; arguments are separate fixed flags/paths, not shell text.
    $psi = [Diagnostics.ProcessStartInfo]::new()
    $psi.FileName = $executable
    $psi.Arguments = ($argv | ForEach-Object { '"' + ($_ -replace '"','\"') + '"' }) -join ' '
    $psi.WorkingDirectory = $root
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $psi.EnvironmentVariables['GGD_TEST_ARTIFACTS'] = $artifacts.Replace('\','/')
    $psi.EnvironmentVariables['GGD_TEST_USER_ROOT'] = $profile.Replace('\','/')
    $psi.EnvironmentVariables['APPDATA'] = $profile
    $p = [Diagnostics.Process]::new()
    $p.StartInfo = $psi
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $timedOut = $false
    $rawExit = $null
    $stdout = ''
    $stderr = ''
    try {
        if (-not $p.Start()) { throw 'Test process did not start' }
        [ordered]@{test=$name;pid=$p.Id;running=$true} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $runDir 'current.json') -Encoding UTF8
        $stdoutTask = $p.StandardOutput.ReadToEndAsync()
        $stderrTask = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit([int]$case.timeout * 1000)) {
            $timedOut = $true
            # Only terminate this specific launched process and its descendants, never other Godot editors.
            if (-not $p.HasExited) {
                try { $p.Kill($true) }
                catch { & "$env:SystemRoot\System32\taskkill.exe" /PID $p.Id /T /F | Out-Null }
            }
            $null = $p.WaitForExit(10000)
        }
        if ($p.HasExited) { $rawExit = $p.ExitCode }
        if ($stdoutTask.Wait(5000)) { $stdout = $stdoutTask.Result }
        if ($stderrTask.Wait(5000)) { $stderr = $stderrTask.Result }
    } catch { $stderr += "`nRUNNER ERROR: $($_.Exception.Message)" }
    finally { $timer.Stop(); $p.Dispose(); [ordered]@{test=$name;running=$false} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $runDir 'current.json') -Encoding UTF8 }
    $stdout | Set-Content -LiteralPath (Join-Path $dir 'stdout.log') -Encoding UTF8
    $stderr | Set-Content -LiteralPath (Join-Path $dir 'stderr.log') -Encoding UTF8
    $engineLog = Join-Path $dir 'godot.log'
    $logText = if (Test-Path -LiteralPath $engineLog) { Get-Content -LiteralPath $engineLog -Raw -Encoding UTF8 } else { '' }
    $lines = @((($stdout + "`n" + $stderr + "`n" + $logText) -split '\r?\n') | Where-Object { $_ -ne '' })
    $warningLines = @($lines | Where-Object { $_ -match '^\s*WARNING:' } | Sort-Object -Unique)
    $knownCleanup = @($lines | Where-Object { $_ -match '^\s*ERROR: \d+ resources? still in use at exit\b' } | Sort-Object -Unique)
    $errors = @($lines | Where-Object { $_ -match '^\s*(SCRIPT ERROR|ERROR|RUNNER ERROR|FATAL ERROR)\s*:' -and $_ -notmatch '^\s*ERROR: \d+ resources? still in use at exit\b' } | Sort-Object -Unique)
    $fails = @($lines | Where-Object { $_ -match '(?i)\bFAIL(?:\b|:)' -and $_ -notmatch '^\s*PASS:' } | Sort-Object -Unique)
    $status = 'PASS'
    $knownReason = ''
    if ($timedOut) { $status = 'TIMEOUT' }
    elseif ($null -eq $rawExit -or $rawExit -ne 0 -or $errors.Count -gt 0 -or $fails.Count -gt 0) {
        $status = 'FAIL'
        if ($case.PSObject.Properties.Name -contains 'known_failure' -and $rawExit -in @($case.known_exit_codes) -and $errors.Count -eq 0 -and $fails.Count -eq 1 -and ($fails[0] -match $case.known_failure)) {
            $status = 'KNOWN_FAILURE'
            $knownReason = $case.known_failure_reason
        }
    }
    elseif ($knownCleanup.Count -gt 0 -or $warningLines.Count -gt 0) { $status = 'PASS_WITH_WARNINGS' }
    $row = [pscustomobject]@{
        id=$case.id; backend=$backend; resolution=$resolution; groups=@($case.groups); status=$status; seconds=[Math]::Round($timer.Elapsed.TotalSeconds,3); exit_code=$rawExit; timed_out=$timedOut; timeout_seconds=$case.timeout; warnings=$warningLines; baseline_cleanup_errors=$knownCleanup; errors=$errors; failures=$fails; known_failure_reason=$knownReason; command=@($executable)+$argv; output=$dir; artifacts=$artifacts
    }
    $results.Add($row)
    [ordered]@{mode=$Mode;subsystem=$Subsystem;selected=$selectedCount;executed=$results.Count;seconds=[Math]::Round($clock.Elapsed.TotalSeconds,3);results=@($results.ToArray())} | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $runDir 'progress.json') -Encoding UTF8
    Say ("{0,-18} {1,-46} {2,7:N2}s exit={3} warn={4} cleanup={5} error={6} fail={7}" -f $status,$name,$row.seconds,$rawExit,$warningLines.Count,$knownCleanup.Count,$errors.Count,$fails.Count)
    if ($status -in @('FAIL','KNOWN_FAILURE','TIMEOUT')) {
        if ($knownReason) { Say "  $knownReason" }
        foreach ($line in @($errors)+@($fails) | Select-Object -First 4) { Say "  $line" }
    }
}

try {
    $manifest = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'dev_tests.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $validGroups = @('all') + @($manifest.groups)
    if ($Mode -notin @('Quick','Full')) { Finish 2 "Invalid mode '$Mode'; use Quick or Full" }
    if ($Subsystem -notin $validGroups) { Finish 2 "Invalid subsystem '$Subsystem'; use $($validGroups -join ', ')" }
    $all = @($manifest.tests)
    $ids = @($all | ForEach-Object { $_.id })
    if (($ids | Sort-Object -Unique).Count -ne $ids.Count) { Finish 2 'Duplicate test ID in manifest' }
    $covered = @($all | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_.file) }) + @($manifest.excluded.PSObject.Properties.Name) + @($manifest.helpers | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_) })
    $unregistered = @(Get-ChildItem -LiteralPath (Join-Path $root 'tests') -File | Where-Object { $_.Extension -in @('.gd','.tscn') -and $_.BaseName -notin $covered } | Select-Object -ExpandProperty Name)
    if ($unregistered.Count -gt 0) { Finish 2 "Audit new tests before running: $($unregistered -join ', ')" }
    if ($Test -in @('runner_fixture_exit','runner_fixture_error','runner_fixture_timeout','runner_fixture_profile')) {
        $fixtureMode = $Test.Replace('runner_fixture_','')
        $all = @([pscustomobject]@{id=$Test;file='res://tools/test_runner_fixture.gd';groups=@('all');quick=$true;headless=$true;args=@($fixtureMode);timeout=if($fixtureMode -eq 'timeout'){2}else{30}})
    } elseif ($Test -and $Test -notin $ids) { Finish 2 "Unknown test '$Test'" }
    $selected = @($all | Where-Object { ($Subsystem -eq 'all' -or $Subsystem -in $_.groups) -and (-not $Test -or $_.id -eq $Test) -and ($Test -or $Mode -eq 'Full' -or $_.quick) })
    if ($selected.Count -eq 0) { Finish 2 'No tests selected' }
    $selectedCount = $selected.Count
    if ($List) {
        foreach ($case in $selected) { Say ("{0,-40} {1}" -f $case.id,($case.groups -join ', ')) }
        Finish 0 'Listed only'
    }
    if (-not $Godot) {
        $command = Get-Command godot -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command -and $command.CommandType -eq 'Application') { $Godot = $command.Source }
        else { $Godot = 'D:\godot\Godot_v4.8-stable_win64_console.exe' }
    }
    if (-not (Test-Path -LiteralPath $Godot -PathType Leaf)) { Finish 2 "Godot executable not found: $Godot" }
    $Godot = (Resolve-Path -LiteralPath $Godot).Path
    if (@($selected | Where-Object { $_.PSObject.Properties.Name -contains 'runner' -and $_.runner -eq 'python' }).Count -gt 0) {
        if (-not $Python) {
            if (Test-Path -LiteralPath 'D:\python\python.exe') { $Python = 'D:\python\python.exe' }
            else {
                $py = Get-Command python -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($py -and $py.CommandType -eq 'Application') { $Python = $py.Source }
            }
        }
        if (-not $Python -or -not (Test-Path -LiteralPath $Python -PathType Leaf)) { Finish 2 'Existing Python required for tools/check_content_keys.py; provide -Python or select another test' }
        $Python = (Resolve-Path -LiteralPath $Python).Path
    }
    Say "GGD | $Mode | subsystem=$Subsystem | $selectedCount selected | run=$runId"
    foreach ($case in $selected) {
        $relative = $case.file.Substring(6).Replace('/','\')
        if (-not (Test-Path -LiteralPath (Join-Path $root $relative) -PathType Leaf)) { Finish 2 "Missing test file $($case.file)" }
        if ($case.headless) { Invoke-Case $case 'headless' '' }
        if ($case.PSObject.Properties.Name -contains 'gpu') {
            if ($Mode -eq 'Full' -and -not $NoGpu) {
                foreach ($resolution in $case.gpu) { Invoke-Case $case 'gpu' $resolution }
            } else { $skippedGpu += @($case.gpu).Count }
        }
    }
    if ($results.Count -eq 0) { Finish 2 'No runnable cases (GPU disabled or Quick mode)' }
    $bad = @($results | Where-Object { $_.status -in @('FAIL','KNOWN_FAILURE','TIMEOUT') })
    if ($bad.Count -gt 0) { Finish 1 "$($bad.Count) failing case(s), including known failures" }
    Finish 0 'No failing cases'
} catch { Finish 2 "Runner/config error: $($_.Exception.Message)" }
