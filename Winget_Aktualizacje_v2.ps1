
# Aktualizacje_User.ps1
$ErrorActionPreference = 'Continue'
$Log = 'C:\!APP\Likwidacja_Podatnosci.txt'

function Write-Log {
    param([string]$Message)
    Add-Content -LiteralPath $Log -Value (
        '{0} | USER [{1}] | {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $env:USERNAME, $Message
    )
}

Write-Log 'START aktualizacji aplikacji użytkownika'

try {
    $WingetCommand = Get-Command winget.exe -ErrorAction SilentlyContinue |
        Select-Object -First 1

    if (-not $WingetCommand) {
        $WingetPath = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    } else {
        $WingetPath = $WingetCommand.Source
    }

    if (Test-Path -LiteralPath $WingetPath) {
        Write-Log "URUCHAMIAM WinGet: $WingetPath"

        $Output = & $WingetPath upgrade --all --scope user `
            --silent --disable-interactivity `
            --accept-source-agreements --accept-package-agreements 2>&1

        foreach ($Line in $Output) {
            Write-Log ([string]$Line)
        }

        $Code = $LASTEXITCODE
        if ($Code -eq 0) {
            Write-Log 'WinGet zakończył pracę kodem 0.'
        } else {
            Write-Log "BLAD WinGet. Kod zakończenia: $Code"
        }
    } else {
        Write-Log 'POMINIĘTO WinGet: brak dostępnego winget.exe dla tego użytkownika.'
    }
}
catch {
    Write-Log "BLAD WinGet: $($_.Exception.Message)"
}

# Aktualizacja pakietów AppX/MSIX – jeśli system udostępnia zadanie
try {
    $AppUpdateTask = Get-ScheduledTask `
        -TaskPath '\Microsoft\Windows\WindowsUpdate\' `
        -TaskName 'Automatic App Update' `
        -ErrorAction SilentlyContinue

    if ($AppUpdateTask) {
        Start-ScheduledTask -InputObject $AppUpdateTask
        Write-Log 'URUCHOMIONO zadanie Automatic App Update.'
    } else {
        Write-Log 'BRAK zadania Automatic App Update – aktualizacje Store pozostają w mechanizmie Microsoft Store.'
    }
}
catch {
    Write-Log "BLAD uruchamiania aktualizacji AppX: $($_.Exception.Message)"
}

Write-Log 'KONIEC aktualizacji użytkownika'
