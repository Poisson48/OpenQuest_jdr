#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Lance la suite complète headless et compare les échecs à la liste attendue.

.DESCRIPTION
    Encapsule `scripts/run_tests.ps1` (toute la suite, captures exclues) :
      1. exécute la suite (~25 min) et conserve le log horodaté ;
      2. parse les tests en échec ;
      3. compare à `tools/refactor/expected_failures.txt` (échecs connus) ;
      4. code retour 0 si aucun échec INATTENDU, 1 sinon (régression).

    Les tests rouges connus exclus du run (`scripts/known_broken_tests.txt`)
    restent hors périmètre : la liste est vide aujourd'hui.

.PARAMETER TimeoutSeconds
    Timeout par test (défaut 180 s, comme le runner).

.PARAMETER SkipWatch
    Ne lance pas la suite : analyse simplement `-LogPath` déjà produit.

.EXAMPLE
    ./tools/refactor/full_suite.ps1
    ./tools/refactor/full_suite.ps1 -LogPath docs/refactor/logs/godot_suite_round7_final.log -SkipWatch
#>
param(
    [int]$TimeoutSeconds = 180,
    [string]$LogPath = '',
    [switch]$SkipWatch
)

$ErrorActionPreference = 'Continue'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$expectedPath = Join-Path $root 'tools\refactor\expected_failures.txt'

function Read-ExpectedFailures([string]$path) {
    if (-not (Test-Path $path)) { return @() }
    return Get-Content $path |
        ForEach-Object { (($_ -split '#')[0]).Trim() } |
        Where-Object { $_ }
}

$expected = Read-ExpectedFailures $expectedPath

if ([string]::IsNullOrWhiteSpace($LogPath)) {
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $LogPath = Join-Path $root "docs\refactor\logs\godot_suite_full_$stamp.log"
}
elseif (-not [System.IO.Path]::IsPathRooted($LogPath)) {
    $LogPath = Join-Path $root $LogPath
}

if (-not $SkipWatch) {
    if (-not $env:GODOT_BIN) {
        $cmd = Get-Command godot -ErrorAction SilentlyContinue
        if ($cmd) { $env:GODOT_BIN = $cmd.Source }
    }
    Write-Host "Suite complète -> $LogPath" -ForegroundColor Cyan
    Push-Location $root
    try {
        & ./scripts/run_tests.ps1 -TimeoutSeconds $TimeoutSeconds *>&1 |
            ForEach-Object { '{0:yyyy-MM-dd HH:mm:ss} {1}' -f (Get-Date), $_ } |
            Out-File -FilePath $LogPath -Encoding UTF8
        $runnerExit = $LASTEXITCODE
        "EXIT=$runnerExit" | Out-File -Append -FilePath $LogPath -Encoding UTF8
    }
    finally {
        Pop-Location
    }
}
elseif (-not (Test-Path $LogPath)) {
    Write-Host "Log introuvable : $LogPath" -ForegroundColor Red
    exit 2
}

if (-not (Test-Path $LogPath)) {
    Write-Host "La suite n'a produit aucun log : $LogPath" -ForegroundColor Red
    exit 2
}

$lines = Get-Content $LogPath -Encoding UTF8
$summary = $lines | Select-String -Pattern 'Tests exécutés\s*:\s*(\d+)\s*Échecs\s*:\s*(\d+)' | Select-Object -Last 1
$executed = 0
$failedCount = 0
if ($null -ne $summary) {
    if ($summary.Line -match 'Tests exécutés\s*:\s*(\d+)') { $executed = [int]$Matches[1] }
    if ($summary.Line -match 'Échecs\s*:\s*(\d+)') { $failedCount = [int]$Matches[1] }
}

$failedNames = @()
foreach ($line in $lines) {
    if ($line -match '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\s+FAIL\s+(\S+)\s*$') {
        $failedNames += $Matches[1]
    }
}
$failedNames = $failedNames | Sort-Object -Unique

$unexpected = $failedNames | Where-Object { $expected -notcontains $_ }
$missing = $expected | Where-Object { $failedNames -notcontains $_ }

Write-Host ''
Write-Host '=== Suite complète ===' -ForegroundColor Cyan
Write-Host ("Tests exécutés : {0}   Échecs : {1}   Log : {2}" -f $executed, $failedCount, $LogPath)
Write-Host ("Échecs attendus ({0}) : {1}" -f $expected.Count, (($expected | ForEach-Object { $_ }) -join ', '))
Write-Host ("Échecs réels     ({0}) : {1}" -f $failedNames.Count, (($failedNames | ForEach-Object { $_ }) -join ', '))

if ($missing.Count -gt 0) {
    Write-Host ("INFO : échecs attendus NON observés (peut être bon signe) : {0}" -f ($missing -join ', ')) -ForegroundColor Yellow
}

if ($unexpected.Count -gt 0) {
    Write-Host ("RÉGRESSION : échec(s) non attendu(s) : {0}" -f ($unexpected -join ', ')) -ForegroundColor Red
    exit 1
}

Write-Host 'SUITE: PASS (aucun échec inattendu)' -ForegroundColor Green
exit 0
