param(
    [string]$GameRoot = ""
)

$ErrorActionPreference = "Stop"
$rootDir = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path))
Set-Location $rootDir

$ownedGameRoot = $false
if ([string]::IsNullOrWhiteSpace($GameRoot)) {
    $GameRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("thestra-g3-capture-" + [guid]::NewGuid().ToString("N"))
    & node "tools/ci/stage-project-gates.js" --output $GameRoot
    if ($LASTEXITCODE -ne 0) { throw "Could not stage default Project for G3 capture" }
    $ownedGameRoot = $true
}
$game = [System.IO.Path]::GetFullPath($GameRoot)

try {
    $output = & lovec $game validate golden-ui
    $inBlock = $false
    $log = @()
    foreach ($line in $output) {
        if ($line -match "UI GOLDEN BEGIN") {
            $inBlock = $true
        } elseif ($line -match "UI GOLDEN END") {
            $inBlock = $false
        } elseif ($inBlock) {
            $log += $line
        }
    }

    # Split by scene key: first line of each block is "scene|<key>|name|<name>"
    $currentScene = ""
    $currentLog = @()
    $sceneLogs = @{}
    foreach ($line in $log) {
        if ($line -match "^scene\|(.+?)\|name\|") {
            if ($currentScene -ne "" -and $currentLog.Count -gt 0) {
                $sceneLogs[$currentScene] = $currentLog
            }
            $currentScene = $matches[1]
            $currentLog = @($line)
        } else {
            $currentLog += $line
        }
    }
    if ($currentScene -ne "" -and $currentLog.Count -gt 0) {
        $sceneLogs[$currentScene] = $currentLog
    }

    if ($sceneLogs.Count -eq 0) {
        throw "No golden UI scenes produced any output"
    }

    foreach ($key in $sceneLogs.Keys) {
        $path = "tools/golden/scene_$key.log"
        # Prepend UI GOLDEN BEGIN/END markers for the reference file
        $refContent = @("UI GOLDEN BEGIN") + $sceneLogs[$key] + @("UI GOLDEN END")
        [System.IO.File]::WriteAllLines((Join-Path $rootDir $path), $refContent)
        Write-Host "Captured golden UI log for scene '$key' -> $path"
    }
} finally {
    if ($ownedGameRoot) {
        Remove-Item $game -Recurse -Force -ErrorAction SilentlyContinue
    }
}
