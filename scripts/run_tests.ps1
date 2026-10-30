#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Runner unique pour tous les tests headless Godot du projet.

.DESCRIPTION
    Enchaîne tous les scripts de test présents dans game/scripts/tests/.
    Chaque test est lancé SANS `--quit` (les tests asynchrones appellent
    eux-mêmes `quit()` : `--quit` les tronquait, ce qui produisait de faux
    PASS) avec un délai maximum, puis vérifie à la fois le code de sortie et
    l'absence de ligne `FAIL` dans la sortie.

.EXAMPLE
    ./scripts/run_tests.ps1
#>

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$testsDir = Join-Path $projectRoot 'game\scripts\tests'
$godotBin = if ($env:GODOT_BIN) { $env:GODOT_BIN } else { 'godot' }
$userDataDir = if ($env:GODOT_USER_DATA) { $env:GODOT_USER_DATA } else { Join-Path $projectRoot '.test_userdata' }
$timeoutSeconds = if ($env:GODOT_TEST_TIMEOUT) { [int]$env:GODOT_TEST_TIMEOUT } else { 180 }

$tests = Get-ChildItem -Path $testsDir -Filter '*.gd' | Where-Object { $_.Name -notmatch '\.uid$' }
$results = @()
$failed = 0

foreach ($test in $tests) {
    Write-Host "→ $($test.BaseName)" -ForegroundColor Cyan
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $godotBin
    $arguments = @(
        '--headless',
        '--path', "`"$projectRoot\game`"",
        '--user-data-dir', "`"$userDataDir`"",
        '--script', "res://scripts/tests/$($test.Name)"
    )
    $psi.Arguments = $arguments -join ' '
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $process = [System.Diagnostics.Process]::Start($psi)
    $stdoutTask = $process.StandardOutput.ReadToEndAsync()
    $stderrTask = $process.StandardError.ReadToEndAsync()
    if (-not $process.WaitForExit($timeoutSeconds * 1000)) {
        $process.Kill()
        $code = 124
        $timeoutNote = "timeout ${timeoutSeconds}s"
    } else {
        $code = $process.ExitCode
        $timeoutNote = ''
    }
    $stdout = $stdoutTask.Result
    $stderr = $stderrTask.Result
    $hasFailLine = ($stdout + $stderr) -match ':\s*FAIL'
    $skipped = ($stdout + $stderr) -match ':\s*SKIP'
    if ($code -ne 0 -or $hasFailLine) {
        $failed++
        $reason = if ($code -ne 0) { "exit $code $timeoutNote" } else { 'ligne FAIL' }
        Write-Host "  ✗ FAIL ($reason)" -ForegroundColor Red
        ($stdout + $stderr) -split "`r?`n" | Select-Object -Last 25
    } elseif ($skipped) {
        Write-Host '  ~ SKIP' -ForegroundColor Yellow
    } else {
        Write-Host '  ✓ PASS' -ForegroundColor Green
    }
    $results += [PSCustomObject]@{ Name = $test.BaseName; Exit = $code }
}

Write-Host ''
Write-Host '─────────────────────────────────' -ForegroundColor Yellow
Write-Host "Tests exécutés : $($tests.Count)   Échecs : $failed" -ForegroundColor $(if ($failed -gt 0) { 'Red' } else { 'Green' })
$results | Format-Table -AutoSize

exit $failed
