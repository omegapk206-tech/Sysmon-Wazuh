#winget upgrade --all


# ============================================================
# MOTOHOUSE - WINGET AUTOMATIC UPDATES
# ESET PROTECT ON-PREM
# Windows PowerShell 5.1 + PowerShell 7
#
# TRYB:
#   SYSTEM - aktualizacje aplikacji maszynowych
#   USER   - aktualizacje aplikacji użytkownika
#   AUTO   - tryb wdrożeniowy ESET
#
# RESTART KOMPUTERA: NIE JEST WYWOŁYWANY
# ============================================================

param(
    [ValidateSet("Auto", "Machine", "User")]
    [string]$Mode = "Auto"
)

$ErrorActionPreference = "Stop"

$Folder   = "C:\!APP"
$Log      = Join-Path $Folder "Likwidacja_Podatnosci.txt"
$TaskName = "Motohouse-WinGet-Aktualizacje"

New-Item -ItemType Directory -Path $Folder -Force | Out-Null

function Write-Log {
    param([string]$Message)

    Add-Content -LiteralPath $Log -Encoding UTF8 -Value (
        "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') | $Message"
    )
}

function Write-Section {
    param([string]$Name)

    Write-Log ""
    Write-Log "================================================"
    Write-Log $Name
    Write-Log "================================================"
}

function Get-PowerShell7 {
    $Candidates = @(
        "$env:ProgramFiles\PowerShell\7\pwsh.exe",
        "$env:ProgramFiles\PowerShell\7-preview\pwsh.exe",
        "$env:ProgramFiles(x86)\PowerShell\7\pwsh.exe"
    )

    $Command = Get-Command pwsh.exe -ErrorAction SilentlyContinue

    if ($Command) {
        return $Command.Source
    }

    foreach ($Candidate in $Candidates) {
        if (Test-Path -LiteralPath $Candidate) {
            return $Candidate
        }
    }

    return $null
}


function Install-PowerShell7 {

    Write-Log "SPRAWDZANIE POWERSHELL 7..."

    $Existing = Get-PowerShell7

    if ($Existing) {
        Write-Log "POWERSHELL 7 JEST ZAINSTALOWANY: $Existing"
        return $Existing
    }

    Write-Log "BRAK POWERSHELL 7 - ROZPOCZYNAM INSTALACJE."

    $Architecture = $env:PROCESSOR_ARCHITECTURE

    switch ($Architecture) {
        "AMD64" { $MsiName = "PowerShell-7-win-x64.msi" }
        "ARM64" { $MsiName = "PowerShell-7-win-arm64.msi" }
        default {
            throw "Nieobslugiwana architektura procesora: $Architecture"
        }
    }

    $MsiPath = Join-Path $Folder $MsiName
    $LogPath = Join-Path $Folder "PowerShell7_Install.log"

    $DownloadUrl = "https://aka.ms/powershell-release?tag=stable"

    try {
        # Pobranie aktualnego instalatora MSI
        Invoke-WebRequest `
            -Uri $DownloadUrl `
            -OutFile $MsiPath `
            -UseBasicParsing `
            -ErrorAction Stop

        if (-not (Test-Path $MsiPath)) {
            throw "Nie znaleziono pobranego instalatora MSI."
        }

        if ((Get-Item $MsiPath).Length -lt 1MB) {
            throw "Pobrany instalator jest zbyt maly."
        }

        Write-Log "POBRANO INSTALATOR POWERSHELL 7."

        # Instalacja dla wszystkich użytkowników
        $Arguments = @(
            "/i"
            "`"$MsiPath`""
            "/qn"
            "/norestart"
            "ADD_PATH=1"
            "ENABLE_MU=1"
            "USE_MU=1"
            "REGISTER_MANIFEST=1"
            "/L*v"
            "`"$LogPath`""
        )

        $Process = Start-Process `
            -FilePath "$env:SystemRoot\System32\msiexec.exe" `
            -ArgumentList $Arguments `
            -Wait `
            -PassThru `
            -WindowStyle Hidden

        if ($Process.ExitCode -notin @(0, 3010)) {
            throw "Instalacja PowerShell 7 nie powiodla sie. Kod MSI: $($Process.ExitCode)"
        }

        if ($Process.ExitCode -eq 3010) {
            Write-Log "MSI ZGLOSIL POTRZEBE RESTARTU - RESTART NIE ZOSTANIE WYKONANY."
        }

        # Ponowne wykrycie instalacji
        $PowerShell7 = Install-PowerShell7

        if (-not $PowerShell7) {
            throw "Instalacja zakonczona, ale nie znaleziono pwsh.exe."
        }

        Write-Log "POWERSHELL 7 ZAINSTALOWANY: $PowerShell7"

        return $PowerShell7
    }
    catch {
        Write-Log "BLAD INSTALACJI POWERSHELL 7: $($_.Exception.Message)"
        throw
    }
}

$Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$IsSystem = $Identity.User.Value -eq "S-1-5-18"

Write-Section "START SKRYPTU WINGET"
Write-Log "KOMPUTER: $env:COMPUTERNAME"
Write-Log "KONTO: $($Identity.Name)"
Write-Log "TRYB: $Mode"

# ============================================================
# TRYB AUTO - URUCHOMIENIE PRZEZ ESET JAKO SYSTEM
# ============================================================

if ($Mode -eq "Auto") {

    if (-not $IsSystem) {
        Write-Log "BLAD: Tryb Auto wymaga uruchomienia jako SYSTEM."
        exit 1
    }

    Write-Section "ETAP 1 - AKTUALIZACJE MASZYNOWE"

    $PowerShell7 = Get-PowerShell7

    if ($PowerShell7) {
        Write-Log "ZNALEZIONO POWERSHELL 7: $PowerShell7"

        try {
            $Arguments = @(
                "-NoProfile",
                "-NonInteractive",
                "-ExecutionPolicy Bypass",
                "-File `"$PSCommandPath`"",
                "-Mode Machine"
            ) -join " "

            $Process = Start-Process `
                -FilePath $PowerShell7 `
                -ArgumentList $Arguments `
                -Wait `
                -PassThru `
                -WindowStyle Hidden

            Write-Log "KOD PROCESU AKTUALIZACJI MASZYNOWYCH: $($Process.ExitCode)"
        }
        catch {
            Write-Log "BLAD URUCHOMIENIA POWERSHELL 7: $($_.Exception.Message)"
        }
    }
    else {
        Write-Log "POMINIETO AKTUALIZACJE MASZYNOWE: BRAK POWERSHELL 7."
        Write-Log "Windows PowerShell 5.1 nie bedzie uzywany do tego etapu."
    }

    # --------------------------------------------------------
    # UTWORZENIE ZADANIA DLA ZALOGOWANEGO UZYTKOWNIKA
    # --------------------------------------------------------

    Write-Section "ETAP 2 - PRZYGOTOWANIE ZADANIA USER"

    try {
        $PowerShell51 = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

        $Action = New-ScheduledTaskAction `
            -Execute $PowerShell51 `
            -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Mode User"

        $Trigger = New-ScheduledTaskTrigger -AtLogOn

        # Zadanie działa w kontekście zalogowanego użytkownika.
        # Nie otrzymuje uprawnień administratora.

        $Principal = New-ScheduledTaskPrincipal `
            -GroupId "S-1-5-4" `
            -RunLevel Limited

        $Settings = New-ScheduledTaskSettingsSet `
            -ExecutionTimeLimit (New-TimeSpan -Hours 3) `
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
            -Force `
            -ErrorAction Stop | Out-Null

        Write-Log "ZADANIE USER UTWORZONE POPRAWNIE."

        try {
            Start-ScheduledTask -TaskName $TaskName -ErrorAction Stop
            Write-Log "WYSŁANO POLECENIE URUCHOMIENIA ZADANIA USER."
        }
        catch {
            Write-Log "ZADANIE ZAPISANE - URUCHOMI SIE PRZY LOGOWANIU UZYTKOWNIKA."
            Write-Log "INFORMACJA: $($_.Exception.Message)"
        }
    }
    catch {
        Write-Log "BLAD TWORZENIA ZADANIA USER: $($_.Exception.Message)"
        exit 1
    }

    Write-Section "KONIEC WDROZENIA SYSTEM"
    exit 0
}

# ============================================================
# TRYB MACHINE - POWERSHELL 7 - SYSTEM
# ============================================================

if ($Mode -eq "Machine") {

    if (-not $IsSystem) {
        Write-Log "BLAD: Tryb Machine wymaga konta SYSTEM."
        exit 1
    }

    if ($PSVersionTable.PSVersion.Major -lt 7) {
        Write-Log "BLAD: Aktualizacje maszynowe wymagaja PowerShell 7."
        exit 1
    }

    Write-Section "AKTUALIZACJE APLIKACJI MASZYNOWYCH"

    try {
        [Net.ServicePointManager]::SecurityProtocol =
            [Net.SecurityProtocolType]::Tls12

        if (-not (Get-Module -ListAvailable -Name Microsoft.WinGet.Client)) {
            Write-Log "BRAK MODULU Microsoft.WinGet.Client."
            Write-Log "PROBA INSTALACJI MODULU DLA WSZYSTKICH UZYTKOWNIKOW."

            Install-Module `
                -Name Microsoft.WinGet.Client `
                -Repository PSGallery `
                -Scope AllUsers `
                -Force `
                -AllowClobber `
                -ErrorAction Stop
        }

        Import-Module Microsoft.WinGet.Client -Force -ErrorAction Stop

        Write-Log "MODUL Microsoft.WinGet.Client ZALADOWANY."
        Write-Log "WERSJA POWERSHELL: $($PSVersionTable.PSVersion)"

        $Packages = @(
            Get-WinGetPackage -AcceptSourceAgreements -ErrorAction Stop |
            Where-Object { $_.IsUpdateAvailable }
        )

        Write-Log "LICZBA PAKIETOW Z WYKRYTA AKTUALIZACJA: $($Packages.Count)"

        if ($Packages.Count -eq 0) {
            Write-Log "BRAK WYKRYTYCH AKTUALIZACJI MASZYNOWYCH."
        }
        else {
            foreach ($Package in $Packages) {

                $PackageName = [string]$Package.Name
                $PackageId   = [string]$Package.Id

                Write-Log "----------------------------------------------"
                Write-Log "PAKIET: $PackageName"
                Write-Log "ID: $PackageId"

                try {
                    $Result = Update-WinGetPackage `
                        -PSCatalogPackage $Package `
                        -Mode Silent `
                        -Scope System `
                        -ErrorAction Stop

                    Write-Log "POLECENIE AKTUALIZACJI WYKONANE."
                    if ($null -ne $Result) {
                        $ResultText = ($Result | Out-String).Trim()
                        if ($ResultText) {
                            Write-Log "WYNIK: $ResultText"
                        }
                    }
                }
                catch {
                    Write-Log "BLAD AKTUALIZACJI PAKIETU: $($_.Exception.Message)"
                }
            }
        }
    }
    catch {
        Write-Log "BLAD ETAPU MACHINE: $($_.Exception.Message)"
        exit 1
    }

    Write-Section "KONIEC AKTUALIZACJI MACHINE"
    exit 0
}

# ============================================================
# TRYB USER - WINDOWS POWERSHELL 5.1
# ============================================================

if ($Mode -eq "User") {

    if ($IsSystem) {
        Write-Log "BLAD: Zadanie User zostalo uruchomione jako SYSTEM."
        exit 1
    }

    Write-Section "AKTUALIZACJE APLIKACJI UZYTKOWNIKA"

    Write-Log "UZYTKOWNIK: $($Identity.Name)"
    Write-Log "PROFIL: $env:USERPROFILE"

    try {
        $WingetCommand = Get-Command winget.exe -ErrorAction SilentlyContinue

        if ($WingetCommand) {
            $Winget = $WingetCommand.Source
        }
        else {
            $Winget = Join-Path $env:LOCALAPPDATA "Microsoft\WindowsApps\winget.exe"
        }

        if (-not (Test-Path -LiteralPath $Winget)) {
            throw "Nie znaleziono winget.exe w profilu uzytkownika."
        }

        Write-Log "WINGET: $Winget"

        # ----------------------------------------------------
        # WYKRYWANIE AKTUALIZACJI USER
        # ----------------------------------------------------

        Write-Section "WYKRYWANIE AKTUALIZACJI USER"

        $Output = & $Winget upgrade `
            --scope user `
            --accept-source-agreements `
            --disable-interactivity 2>&1

        $ListExitCode = $LASTEXITCODE

        foreach ($Line in $Output) {
            Write-Log ([string]$Line)
        }

        Write-Log "KOD WYKRYWANIA: $ListExitCode"

        if ($ListExitCode -ne 0) {
            throw "Nie udalo sie wykryc aktualizacji. Kod: $ListExitCode"
        }

        # ----------------------------------------------------
        # AKTUALIZACJA PAKIETOW USER
        # ----------------------------------------------------

        Write-Section "AKTUALIZACJE PAKIETOW USER"

        $Output = & $Winget upgrade `
            --all `
            --scope user `
            --silent `
            --disable-interactivity `
            --accept-source-agreements `
            --accept-package-agreements 2>&1

        $UpdateExitCode = $LASTEXITCODE

        foreach ($Line in $Output) {
            Write-Log ([string]$Line)
        }

        Write-Log "KOD AKTUALIZACJI USER: $UpdateExitCode"

        if ($UpdateExitCode -eq 0) {
            Write-Log "WINGET ZAKONCZYL OPERACJE KODEM 0."
        }
        else {
            Write-Log "BLAD AKTUALIZACJI USER. KOD: $UpdateExitCode"
            exit $UpdateExitCode
        }
    }
    catch {
        Write-Log "BLAD USER: $($_.Exception.Message)"
        exit 1
    }

    Write-Section "KONIEC AKTUALIZACJI USER"
    exit 0
}

Write-Log "BLAD: NIEZNANY TRYB PRACY."
exit 1
