
param(
    [ValidateSet("Auto","User")]
    [string]$Mode = "Auto"
)

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$Dir = "C:\!APP"
$Log = Join-Path $Dir "Likwidacja_Podatnosci.txt"
$TaskName = "Motohouse-WinGet-Aktualizacje"

New-Item -ItemType Directory -Path $Dir -Force | Out-Null

function Write-Log {
    param([string]$Message)
    Add-Content -LiteralPath $Log -Encoding UTF8 -Value (
        "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | $Message"
    )
}

function Get-SevenZip {
    $paths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )

    Get-ItemProperty $paths -ErrorAction SilentlyContinue |
        Where-Object { $_.DisplayName -match "^7-Zip" } |
        Select-Object -First 1
}

$Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$IsSystem = $Identity.User.Value -eq "S-1-5-18"

Write-Log "=========================================="
Write-Log "START | TRYB: $Mode | KONTO: $($Identity.Name)"
Write-Log "=========================================="

# ==========================================================
# TRYB SYSTEM
# ==========================================================

if ($Mode -eq "Auto") {

    if (-not $IsSystem) {
        Write-Log "BLAD: AUTO WYMAGA SYSTEM."
        exit 1
    }

    $Failed = $false

    # ------------------------------------------------------
    # 7-ZIP
    # ------------------------------------------------------

    Write-Log "START AKTUALIZACJI 7-ZIP"

    try {
        $Target = [version]"26.06"

        $Url = "https://github.com/ip7z/7zip/releases/download/26.06/7z2606-x64.exe"

        $Hash = "9B697F65ECC2D9B0152F5EE96D72DDE522A7827690349D9307935DACF40F42EC"

        $Installer = Join-Path $Dir "7z2606-x64.exe"

        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

        $Installed = Get-SevenZip

        if (-not $Installed) {
            Write-Log "7-ZIP NIE JEST ZAINSTALOWANY - POMINIETO."
        }
        else {
            $Current = [version]$Installed.DisplayVersion

            Write-Log "7-ZIP OBECNA WERSJA: $Current"
            Write-Log "7-ZIP WERSJA DOCELOWA: $Target"

            if ($Current -ge $Target) {
                Write-Log "7-ZIP JEST AKTUALNY."
            }
            else {
                Write-Log "POBIERANIE INSTALATORA."

                Invoke-WebRequest `
                    -Uri $Url `
                    -OutFile $Installer `
                    -UseBasicParsing `
                    -ErrorAction Stop

                if (-not (Test-Path $Installer)) {
                    throw "Brak pobranego instalatora."
                }

                $ActualHash = (Get-FileHash $Installer -Algorithm SHA256).Hash

                if ($ActualHash -ne $Hash) {
                    throw "NIEZGODNA SUMA SHA256."
                }

                Write-Log "SHA256 POPRAWNY."

                $Process = Start-Process `
                    -FilePath $Installer `
                    -ArgumentList "/S" `
                    -Wait `
                    -PassThru `
                    -WindowStyle Hidden

                Write-Log "KOD INSTALATORA: $($Process.ExitCode)"

                if ($Process.ExitCode -ne 0) {
                    throw "Instalator zakonczyl sie kodem $($Process.ExitCode)."
                }

                Start-Sleep -Seconds 3

                $InstalledAfter = Get-SevenZip

                if (-not $InstalledAfter) {
                    throw "Nie znaleziono 7-Zip po instalacji."
                }

                $NewVersion = [version]$InstalledAfter.DisplayVersion

                Write-Log "WERSJA PO INSTALACJI: $NewVersion"

                if ($NewVersion -lt $Target) {
                    throw "Wersja po instalacji jest nizsza od docelowej."
                }

                Write-Log "SUKCES: 7-ZIP ZAKTUALIZOWANY."
            }
        }
    }
    catch {
        Write-Log "BLAD 7-ZIP: $($_.Exception.Message)"
        $Failed = $true
    }

    # ------------------------------------------------------
    # ZADANIE DLA ZALOGOWANEGO UZYTKOWNIKA
    # ------------------------------------------------------

    Write-Log "KONFIGURACJA ZADANIA USER."

    try {
        $PS51 = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        $Script = $PSCommandPath

        if (-not $Script -or -not (Test-Path $Script)) {
            throw "Nie znaleziono pliku skryptu."
        }

        $Action = New-ScheduledTaskAction `
            -Execute $PS51 `
            -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Script`" -Mode User"

        $Trigger = New-ScheduledTaskTrigger -AtLogOn

        $Principal = New-ScheduledTaskPrincipal `
            -GroupId "S-1-5-4" `
            -RunLevel Limited

        $Settings = New-ScheduledTaskSettingsSet `
            -ExecutionTimeLimit (New-TimeSpan -Hours 2) `
            -MultipleInstances IgnoreNew `
            -StartWhenAvailable `
            -AllowStartIfOnBatteries `
            -DontStopIfGoingOnBatteries

        Register-ScheduledTask `
            -TaskName $TaskName `
            -Action $Action `
            -Trigger $Trigger `
            -Principal $Principal `
            -Settings $Settings `
            -Force | Out-Null

        Write-Log "ZADANIE USER UTWORZONE."

        Start-ScheduledTask -TaskName $TaskName

        Write-Log "URUCHOMIONO ZADANIE USER."
    }
    catch {
        Write-Log "BLAD ZADANIA USER: $($_.Exception.Message)"
        $Failed = $true
    }

    if ($Failed) {
        Write-Log "KONIEC: WYSTAPILY BLEDY."
        exit 1
    }

    Write-Log "KONIEC ETAPU SYSTEM."
    exit 0
}

# ==========================================================
# TRYB USER
# ==========================================================

if ($Mode -eq "User") {

    if ($IsSystem) {
        Write-Log "BLAD: USER URUCHOMIONY JAKO SYSTEM."
        exit 1
    }

    Write-Log "START AKTUALIZACJI APLIKACJI UZYTKOWNIKA."
    Write-Log "UZYTKOWNIK: $($Identity.Name)"

    try {
        $Winget = Join-Path $env:LOCALAPPDATA "Microsoft\WindowsApps\winget.exe"

        if (-not (Test-Path $Winget)) {
            $Cmd = Get-Command winget.exe -ErrorAction SilentlyContinue

            if ($Cmd) {
                $Winget = $Cmd.Source
            }
        }

        if (-not (Test-Path $Winget)) {
            throw "Nie znaleziono WinGet w profilu uzytkownika."
        }

        Write-Log "WINGET: $Winget"

        Write-Log "AKTUALIZACJA ZRODEL."

        & $Winget source update --disable-interactivity 2>&1 |
            ForEach-Object { Write-Log ([string]$_) }

        Write-Log "KOD SOURCE UPDATE: $LASTEXITCODE"

        Write-Log "WYKRYWANIE AKTUALIZACJI."

        & $Winget upgrade `
            --scope user `
            --accept-source-agreements `
            --disable-interactivity 2>&1 |
            ForEach-Object { Write-Log ([string]$_) }

        $DetectCode = $LASTEXITCODE

        Write-Log "KOD WYKRYWANIA: $DetectCode"

        if ($DetectCode -ne 0) {
            throw "Blad wykrywania aktualizacji: $DetectCode"
        }

        Write-Log "ROZPOCZECIE AKTUALIZACJI."

        & $Winget upgrade `
            --all `
            --scope user `
            --silent `
            --disable-interactivity `
            --accept-source-agreements `
            --accept-package-agreements 2>&1 |
            ForEach-Object { Write-Log ([string]$_) }

        $UpdateCode = $LASTEXITCODE

        Write-Log "KOD AKTUALIZACJI: $UpdateCode"

        if ($UpdateCode -ne 0) {
            throw "Aktualizacja WinGet zakonczona bledem: $UpdateCode"
        }

        Write-Log "ZAKONCZONO AKTUALIZACJE APLIKACJI USER."
        exit 0
    }
    catch {
        Write-Log "BLAD USER: $($_.Exception.Message)"
        exit 1
    }
}
