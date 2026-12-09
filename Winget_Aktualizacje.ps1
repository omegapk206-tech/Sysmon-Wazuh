#winget upgrade --all

# ============================================================
# MOTOHOUSE - WINGET AUTOMATIC UPDATES
# ESET PROTECT ON-PREM
# Windows PowerShell 5.1
# SYSTEM + USER
# ============================================================

$ErrorActionPreference = "Stop"

$Folder = "C:\!APP"
$Log = Join-Path $Folder "Likwidacja_Podatnosci.txt"
$TaskName = "Motohouse-WinGet-Aktualizacje"

New-Item -ItemType Directory -Path $Folder -Force | Out-Null

function Write-Log {
    param([string]$Message)

    Add-Content -LiteralPath $Log -Encoding UTF8 -Value (
        "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | $Message"
    )
}

$Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$IsSystem = $Identity.User.Value -eq "S-1-5-18"

Write-Log "================================================"
Write-Log "START AKTUALIZACJI"
Write-Log "KOMPUTER: $env:COMPUTERNAME"
Write-Log "KONTO: $($Identity.Name)"

# ============================================================
# CZESC 1 - SYSTEM
# ============================================================

if ($IsSystem) {

    Write-Log "TRYB SYSTEM - PRZYGOTOWANIE ZADANIA USER"

    try {

        $Action = New-ScheduledTaskAction `
            -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
            -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`""

        $Trigger = New-ScheduledTaskTrigger -AtLogOn

        $Principal = New-ScheduledTaskPrincipal `
            -GroupId "S-1-5-4" `
            -RunLevel Highest

        $Settings = New-ScheduledTaskSettingsSet `
            -ExecutionTimeLimit (New-TimeSpan -Hours 3) `
            -MultipleInstances IgnoreNew `
            -StartWhenAvailable

        Register-ScheduledTask `
            -TaskName $TaskName `
            -Action $Action `
            -Trigger $Trigger `
            -Principal $Principal `
            -Settings $Settings `
            -Force `
            -ErrorAction Stop | Out-Null

        Write-Log "ZADANIE UTWORZONE POPRAWNIE"

        Start-ScheduledTask -TaskName $TaskName -ErrorAction Stop

        Write-Log "WYSŁANO POLECENIE URUCHOMIENIA ZADANIA USER"

    }
    catch {
        Write-Log "BLAD SYSTEM: $($_.Exception.Message)"
    }
}

# ============================================================
# CZESC 2 - USER
# ============================================================

else {

    Write-Log "TRYB USER"
    Write-Log "UZYTKOWNIK: $($Identity.Name)"

    try {

        # Wyszukiwanie WinGet

        $WingetCommand = Get-Command winget.exe -ErrorAction SilentlyContinue

        if ($WingetCommand) {
            $Winget = $WingetCommand.Source
        }
        else {
            $Winget = Join-Path $env:LOCALAPPDATA "Microsoft\WindowsApps\winget.exe"
        }

        if (!(Test-Path -LiteralPath $Winget)) {
            throw "Nie znaleziono winget.exe"
        }

        Write-Log "WINGET: $Winget"

        # ----------------------------------------------------
        # RAPORT DOSTEPNYCH AKTUALIZACJI
        # ----------------------------------------------------

        Write-Log "===== DOSTEPNE AKTUALIZACJE ====="

        $Output = & $Winget upgrade `
            --accept-source-agreements `
            --disable-interactivity 2>&1

        $ListExitCode = $LASTEXITCODE

        foreach ($Line in $Output) {
            Write-Log ([string]$Line)
        }

        Write-Log "KOD SPRAWDZANIA: $ListExitCode"

        if ($ListExitCode -ne 0) {
            throw "Nie udalo sie pobrac listy aktualizacji. Kod: $ListExitCode"
        }

        # ----------------------------------------------------
        # AKTUALIZACJA WSZYSTKICH PAKIETOW
        # ----------------------------------------------------

        Write-Log "===== ROZPOCZECIE AKTUALIZACJI ====="

        $Output = & $Winget upgrade `
            --all `
            --silent `
            --disable-interactivity `
            --accept-source-agreements `
            --accept-package-agreements 2>&1

        $UpdateExitCode = $LASTEXITCODE

        foreach ($Line in $Output) {
            Write-Log ([string]$Line)
        }

        Write-Log "KOD AKTUALIZACJI: $UpdateExitCode"

        if ($UpdateExitCode -eq 0) {
            Write-Log "OPERACJA WINGET ZAKONCZONA KODEM 0"
        }
        else {
            Write-Log "BLAD AKTUALIZACJI. KOD: $UpdateExitCode"
        }

    }
    catch {
        Write-Log "BLAD USER: $($_.Exception.Message)"
    }
}

Write-Log "KONIEC SKRYPTU"
Write-Log "================================================"
