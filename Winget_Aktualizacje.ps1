#winget upgrade --all


# ============================================================
# MOTOHOUSE - AUTOMATYCZNA AKTUALIZACJA OPROGRAMOWANIA
# SYSTEM + USER / ESET PROTECT ON-PREM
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
Write-Log "Komputer: $env:COMPUTERNAME"
Write-Log "Uzytkownik: $($Identity.Name)"

# ============================================================
# CZESC 1 - URUCHOMIENIE JAKO SYSTEM
# ============================================================

if ($IsSystem) {

    Write-Log "TRYB: SYSTEM"

    # Instalacja modulu WinGet dla calego komputera

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

        if (!(Get-Module -ListAvailable -Name Microsoft.WinGet.Client)) {

            Write-Log "Instalowanie modulu Microsoft.WinGet.Client"

            Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force | Out-Null

            Install-Module Microsoft.WinGet.Client `
                -Repository PSGallery `
                -Scope AllUsers `
                -Force `
                -AllowClobber
        }

        Import-Module Microsoft.WinGet.Client -Force

        Write-Log "Modul WinGet zaladowany poprawnie"

        # Wykrywanie aktualizacji aplikacji systemowych

        $Packages = @(
            Get-WinGetPackage -AcceptSourceAgreements |
            Where-Object { $_.IsUpdateAvailable }
        )

        Write-Log "Liczba aktualizacji systemowych: $($Packages.Count)"

        foreach ($Package in $Packages) {

            try {
                Write-Log "AKTUALIZACJA SYSTEM: $($Package | Out-String)"

                $Result = Update-WinGetPackage `
                    -PSCatalogPackage $Package `
                    -Mode Silent `
                    -Scope System `
                    -ErrorAction Stop

                Write-Log "WYNIK SYSTEM: $($Result | Out-String)"
            }
            catch {
                Write-Log "BLAD SYSTEM: $($_.Exception.Message)"
            }
        }

        if ($Packages.Count -eq 0) {
            Write-Log "Brak aktualizacji systemowych"
        }
    }
    catch {
        Write-Log "BLAD MODULU SYSTEM: $($_.Exception.Message)"
    }

    # ========================================================
    # CZESC 2 - ZADANIE DLA ZALOGOWANYCH UZYTKOWNIKOW
    # ========================================================

    try {

        $Action = New-ScheduledTaskAction `
            -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
            -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`""

        $Trigger = New-ScheduledTaskTrigger -AtLogOn

        $Principal = New-ScheduledTaskPrincipal `
            -GroupId "S-1-5-4" `
            -RunLevel Limited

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
            -Force | Out-Null

        Write-Log "Zadanie aktualizacji uzytkownikow utworzone"

        # Proba uruchomienia dla aktualnie zalogowanego uzytkownika

        Start-ScheduledTask -TaskName $TaskName

        Write-Log "Wyslano polecenie uruchomienia zadania USER"

    }
    catch {
        Write-Log "BLAD ZADANIA USER: $($_.Exception.Message)"
    }

}

# ============================================================
# CZESC 3 - URUCHOMIENIE JAKO ZWYKLY UZYTKOWNIK
# ============================================================

else {

    Write-Log "TRYB: USER"

    try {

        $WingetCommand = Get-Command winget.exe -ErrorAction SilentlyContinue

        if ($WingetCommand) {
            $Winget = $WingetCommand.Source
        }
        else {
            $Winget = Join-Path $env:LOCALAPPDATA "Microsoft\WindowsApps\winget.exe"
        }

        if (!(Test-Path -LiteralPath $Winget)) {
            throw "Nie znaleziono winget.exe w profilu uzytkownika"
        }

        Write-Log "Winget: $Winget"

        Write-Log "===== DOSTEPNE AKTUALIZACJE USER ====="

        $Output = & $Winget upgrade `
            --scope user `
            --accept-source-agreements `
            --disable-interactivity 2>&1

        $ExitCode = $LASTEXITCODE

        foreach ($Line in $Output) {
            Write-Log "$Line"
        }

        if ($ExitCode -ne 0) {
            throw "Blad sprawdzania aktualizacji. Kod: $ExitCode"
        }

        Write-Log "===== ROZPOCZECIE AKTUALIZACJI USER ====="

        $Output = & $Winget upgrade `
            --all `
            --scope user `
            --silent `
            --disable-interactivity `
            --accept-source-agreements `
            --accept-package-agreements 2>&1

        $ExitCode = $LASTEXITCODE

        foreach ($Line in $Output) {
            Write-Log "$Line"
        }

        if ($ExitCode -ne 0) {
            Write-Log "BLAD AKTUALIZACJI USER. KOD: $ExitCode"
        }
        else {
            Write-Log "AKTUALIZACJE USER ZAKONCZONE POPRAWNIE"
        }

    }
    catch {
        Write-Log "BLAD USER: $($_.Exception.Message)"
    }
}

Write-Log "KONIEC SKRYPTU"
Write-Log "================================================"
