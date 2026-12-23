
# ============================================================
# MOTOHOUSE - AKTUALIZACJE APLIKACJI UZYTKOWNIKA v2
# Uruchamianie: zalogowany uzytkownik
# Zrodlo: GitHub
# ============================================================

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$Log = 'C:\!APP\Likwidacja_Podatnosci.txt'

function Write-Log {
    param([string]$Message)

    try {
        Add-Content -LiteralPath $Log -Value (
            '{0} | USER [{1}] | {2}' -f
            (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),
            $env:USERNAME,
            $Message
        )
    }
    catch {
        # Brak dostepu do logu nie przerywa aktualizacji.
    }
}

Write-Log 'START aktualizacji aplikacji użytkownika'

# ------------------------------------------------------------
# 1. WINGET - AKTUALIZACJE APLIKACJI UZYTKOWNIKA
# ------------------------------------------------------------

try {
    $WingetCommand = Get-Command winget.exe -ErrorAction SilentlyContinue |
        Select-Object -First 1

    if ($WingetCommand) {
        $WingetPath = $WingetCommand.Source
    }
    else {
        $WingetPath = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    }

    if ($WingetPath -and (Test-Path -LiteralPath $WingetPath)) {
        Write-Log "URUCHAMIAM WinGet: $WingetPath"

        $Output = & $WingetPath upgrade --all --scope user `
            --silent `
            --disable-interactivity `
            --accept-source-agreements `
            --accept-package-agreements 2>&1

        $Code = $LASTEXITCODE

        foreach ($Line in $Output) {
            Write-Log ([string]$Line)
        }

        if ($Code -eq 0) {
            Write-Log 'WinGet zakonczyl prace kodem 0.'
        }
        else {
            Write-Log "BLAD WinGet. Kod zakonczenia: $Code"
        }
    }
    else {
        Write-Log 'POMINIETO WinGet: brak winget.exe dla tego uzytkownika.'
    }
}
catch {
    Write-Log "BLAD WinGet: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 2. AKTUALIZACJE APPX / MSIX
# ------------------------------------------------------------

try {
    $AppUpdateTask = Get-ScheduledTask `
        -TaskPath '\Microsoft\Windows\WindowsUpdate\' `
        -TaskName 'Automatic App Update' `
        -ErrorAction SilentlyContinue

    if ($AppUpdateTask) {
        Start-ScheduledTask -InputObject $AppUpdateTask
        Write-Log 'URUCHOMIONO zadanie Automatic App Update.'
    }
    else {
        Write-Log 'BRAK zadania Automatic App Update - aktualizacje Store pozostaja w mechanizmie Microsoft Store.'
    }
}
catch {
    Write-Log "BLAD aktualizacji AppX: $($_.Exception.Message)"
}

Write-Log 'KONIEC aktualizacji aplikacji uzytkownika'
