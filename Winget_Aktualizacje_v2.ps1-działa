
# ============================================================
# MOTOHOUSE - AKTUALIZACJE APLIKACJI UZYTKOWNIKA v2
# Uruchamianie: zalogowany uzytkownik, bez administratora
# ============================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Log = 'C:\!APP\Likwidacja_Podatnosci.txt'

function Write-Log {
    param([string]$Message)

    Add-Content -LiteralPath $Log -Encoding UTF8 -Value (
        '{0} | USER [{1}] | {2}' -f
        (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),
        $env:USERNAME,
        $Message
    )
}

Write-Log '========== START AKTUALIZACJI USER =========='

try {
    $WingetPath = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'

    if (-not (Test-Path -LiteralPath $WingetPath)) {
        $Command = Get-Command winget.exe -ErrorAction SilentlyContinue
        if ($Command) {
            $WingetPath = $Command.Source
        }
    }

    if (-not (Test-Path -LiteralPath $WingetPath)) {
        throw 'Nie znaleziono WinGet dla zalogowanego uzytkownika.'
    }

    Write-Log "WinGet: $WingetPath"

    $VersionOutput = & $WingetPath --version 2>&1
    Write-Log "Wersja WinGet: $($VersionOutput -join ' ')"

    Write-Log 'Sprawdzam aktualizacje aplikacji zainstalowanych dla uzytkownika.'

    $Output = & $WingetPath upgrade --all --scope user `
        --silent `
        --disable-interactivity `
        --accept-source-agreements `
        --accept-package-agreements `
        --verbose 2>&1

    $ExitCode = $LASTEXITCODE

    foreach ($Line in $Output) {
        Write-Log ([string]$Line)
    }

    if ($ExitCode -eq 0) {
        Write-Log 'WinGet zakonczyl aktualizacje bez bledu.'
    }
    else {
        Write-Log "BLAD WinGet. Kod zakonczenia: $ExitCode"
    }
}
catch {
    Write-Log "BLAD aktualizacji WinGet: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# AKTUALIZACJE MICROSOFT STORE
# ------------------------------------------------------------

try {
    $AppUpdateTask = Get-ScheduledTask `
        -TaskPath '\Microsoft\Windows\WindowsUpdate\' `
        -TaskName 'Automatic App Update' `
        -ErrorAction SilentlyContinue

    if ($AppUpdateTask) {
        Start-ScheduledTask -InputObject $AppUpdateTask
        Write-Log 'Uruchomiono Automatic App Update.'
    }
    else {
        Write-Log 'Brak zadania Automatic App Update. Aktualizacje Store pozostaja w mechanizmie Microsoft Store.'
    }
}
catch {
    Write-Log "BLAD aktualizacji Microsoft Store: $($_.Exception.Message)"
}

Write-Log '========== KONIEC AKTUALIZACJI USER =========='
