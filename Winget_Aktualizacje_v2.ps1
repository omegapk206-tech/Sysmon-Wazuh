
# ============================================================
# MOTOHOUSE - AKTUALIZACJE APLIKACJI WINGET v3
# Uruchamianie: zalogowany uzytkownik
# Zrodlo: GitHub
# Zakres: wszystkie pakiety obslugiwane przez WinGet
# ============================================================

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$Log = 'C:\!APP\Likwidacja_Podatnosci.txt'

function Write-Log {
    param([string]$Message)

    try {
        Add-Content -LiteralPath $Log -Encoding UTF8 -Value (
            '{0} | USER [{1}] | {2}' -f
            (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),
            $env:USERNAME,
            $Message
        )
    }
    catch {
    }
}

Write-Log '========== START AKTUALIZACJI WINGET =========='

# ------------------------------------------------------------
# 1. WYSZUKIWANIE WINGET
# ------------------------------------------------------------

$WingetPath = $null

try {
    $WingetCommand = Get-Command winget.exe -ErrorAction SilentlyContinue |
        Select-Object -First 1

    if ($WingetCommand) {
        $WingetPath = $WingetCommand.Source
    }
    else {
        $WingetPath = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    }

    if (-not $WingetPath -or -not (Test-Path -LiteralPath $WingetPath)) {
        throw 'Nie znaleziono WinGet.'
    }

    Write-Log "WinGet: $WingetPath"

    $Version = & $WingetPath --version 2>&1
    Write-Log "Wersja WinGet: $Version"
}
catch {
    Write-Log "BLAD WINGET: $($_.Exception.Message)"
    return
}

# ------------------------------------------------------------
# 2. WYKRYWANIE DOSTEPNYCH AKTUALIZACJI
# ------------------------------------------------------------

try {
    Write-Log 'WINGET: sprawdzam wszystkie dostepne aktualizacje.'

    $CheckOutput = & $WingetPath upgrade `
        --accept-source-agreements `
        --disable-interactivity 2>&1

    $CheckCode = $LASTEXITCODE

    foreach ($Line in $CheckOutput) {
        Write-Log "WINGET CHECK: $Line"
    }

    Write-Log "WINGET CHECK: kod $CheckCode"
}
catch {
    Write-Log "BLAD sprawdzania aktualizacji: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 3. AKTUALIZACJA WSZYSTKICH PAKIETOW WINGET
# UWAGA: celowo bez parametru --scope user
# ------------------------------------------------------------

try {
    Write-Log 'WINGET: rozpoczynam aktualizacje wszystkich pakietow.'
    Write-Log 'WINGET: zakres user + machine, bez include-unknown.'

    $UpdateOutput = & $WingetPath upgrade --all `
        --silent `
        --disable-interactivity `
        --accept-source-agreements `
        --accept-package-agreements `
        --verbose 2>&1

    $UpdateCode = $LASTEXITCODE

    foreach ($Line in $UpdateOutput) {
        Write-Log "WINGET UPDATE: $Line"
    }

    if ($UpdateCode -eq 0) {
        Write-Log 'WINGET: zakonczono aktualizacje bez bledu.'
    }
    else {
        Write-Log "WINGET: kod zakonczenia $UpdateCode."
    }
}
catch {
    Write-Log "BLAD aktualizacji WinGet: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 4. AKTUALIZACJE MICROSOFT STORE / APPX
# ------------------------------------------------------------

try {
    $AppUpdateTask = Get-ScheduledTask `
        -TaskPath '\Microsoft\Windows\WindowsUpdate\' `
        -TaskName 'Automatic App Update' `
        -ErrorAction SilentlyContinue

    if ($AppUpdateTask) {
        Start-ScheduledTask -InputObject $AppUpdateTask
        Write-Log 'APPX: uruchomiono Automatic App Update.'
    }
    else {
        Write-Log 'APPX: brak zadania Automatic App Update.'
    }
}
catch {
    Write-Log "BLAD APPX: $($_.Exception.Message)"
}

Write-Log '========== KONIEC AKTUALIZACJI WINGET =========='
