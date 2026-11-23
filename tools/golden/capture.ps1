param(
    [string]$GameRoot = ""
)

$ErrorActionPreference = "Stop"
$rootDir = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path))
Set-Location $rootDir

$ownedGameRoot = $false
if ([string]::IsNullOrWhiteSpace($GameRoot)) {
    $GameRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("thestra-g2-capture-" + [guid]::NewGuid().ToString("N"))
    & node "tools/ci/stage-project-gates.js" --output $GameRoot
    if ($LASTEXITCODE -ne 0) { throw "Could not stage default Project for G2 capture" }
    $ownedGameRoot = $true
}
$game = [System.IO.Path]::GetFullPath($GameRoot)

try {
    & powershell -NoProfile -ExecutionPolicy Bypass -File "tools/effekseer/check-provenance.ps1"
    if ($LASTEXITCODE -ne 0) {
        throw "Effekseer shim provenance check failed"
    }

    $output = & lovec $game validate golden
    $inBlock = $false
    $log = @()
    foreach ($line in $output) {
        if ($line -match "GOLDEN BEGIN") {
            $inBlock = $true
        } elseif ($line -match "GOLDEN END") {
            $inBlock = $false
        } elseif ($inBlock) {
            $log += $line
        }
    }

    # Split by fixture key: first line of each block is "battle|<key>|name|<name>"
    $currentKey = ""
    $currentLog = @()
    $fixtureLogs = @{}
    foreach ($line in $log) {
        if ($line -match "^battle\|(.+?)\|name\|") {
            if ($currentKey -ne "" -and $currentLog.Count -gt 0) {
                $fixtureLogs[$currentKey] = $currentLog
            }
            $currentKey = $matches[1]
            $currentLog = @($line)
        } else {
            $currentLog += $line
        }
    }
    if ($currentKey -ne "" -and $currentLog.Count -gt 0) {
        $fixtureLogs[$currentKey] = $currentLog
    }

    if ($fixtureLogs.Count -eq 0) {
        throw "No golden battle fixtures produced any output"
    }

    foreach ($key in $fixtureLogs.Keys) {
        $path = "tools/golden/battle_$key.log"
        $refContent = @("GOLDEN BEGIN") + $fixtureLogs[$key] + @("GOLDEN END")
        [System.IO.File]::WriteAllLines((Join-Path $rootDir $path), $refContent)
        Write-Host "Captured golden battle log for fixture '$key' -> $path"
    }
} finally {
    if ($ownedGameRoot) {
        Remove-Item $game -Recurse -Force -ErrorAction SilentlyContinue
    }
}
