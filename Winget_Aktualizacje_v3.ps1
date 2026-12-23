
# ============================================================
# MOTOHOUSE - AUTOMATYCZNE AKTUALIZACJE APLIKACJI v3
# Uruchamianie: SYSTEM
# Wymagany: PowerShell 7
# Skrypty: pobierane bezposrednio z GitHub
# ============================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Dir = 'C:\!APP'
$Log = Join-Path $Dir 'Likwidacja_Podatnosci.txt'
$Pwsh = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'

# ------------------------------------------------------------
# KONFIGURACJA
# ------------------------------------------------------------

$SevenZipVersion = '26.06'
$SevenZipUrl = 'https://github.com/ip7z/7zip/releases/download/26.06/7z2606-x64.exe'
$SevenZipHash = '9B697F65ECC2D9B0152F5EE96D72DDE522A7827690349D9307935DACF40F42EC'

$UserScriptUrl = 'https://raw.githubusercontent.com/omegapk206-tech/Sysmon-Wazuh/main/Winget_Aktualizacje_v2.ps1'

# ------------------------------------------------------------
# PRZYGOTOWANIE LOGU
# ------------------------------------------------------------

New-Item -Path $Dir -ItemType Directory -Force | Out-Null

if (-not (Test-Path -LiteralPath $Log)) {
    New-Item -Path $Log -ItemType File -Force | Out-Null
}

function Log {
    param([string]$Message)

    Add-Content -LiteralPath $Log -Encoding UTF8 -Value (
        '{0} | SYSTEM | {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    )
}

Log '========== START WDROZENIA =========='

try {
    if (-not (Test-Path -LiteralPath $Pwsh)) {
        throw "Nie znaleziono PowerShell 7: $Pwsh"
    }

    Log "PowerShell 7: $Pwsh"
}
catch {
    Log "KRYTYCZNY BLAD: $($_.Exception.Message)"
    throw
}

# ------------------------------------------------------------
# UPRAWNIENIA DO LOGU
# ------------------------------------------------------------

try {
    & icacls.exe $Log /grant '*S-1-5-32-545:(M)' /C | Out-Null
    Log 'Przyznano uzytkownikom prawo zapisu do logu.'
}
catch {
    Log "BLAD uprawnien logu: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 1. AKTUALIZACJA 7-ZIP - SYSTEM
# Bez WinGet. Oficjalny instalator GitHub + SHA256.
# ------------------------------------------------------------

$InstallerPath = Join-Path $env:TEMP '7z2606-x64.exe'

try {
    Log '7-ZIP: sprawdzanie zainstalowanej wersji.'

    $UninstallPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    $Installed7Zip = foreach ($Path in $UninstallPaths) {
        Get-ItemProperty -Path $Path -ErrorAction SilentlyContinue |
            Where-Object {
                $_.DisplayName -match '^7-Zip'
            }
    }

    $Installed7Zip = $Installed7Zip |
        Sort-Object DisplayVersion -Descending |
        Select-Object -First 1

    if (-not $Installed7Zip) {
        Log '7-ZIP: nie znaleziono instalacji maszynowej. Pomijam aktualizacje.'
    }
    else {
        $CurrentVersionText = [string]$Installed7Zip.DisplayVersion
        Log "7-ZIP: zainstalowana wersja: $CurrentVersionText"

        try {
            $CurrentVersion = [version]$CurrentVersionText
            $TargetVersion = [version]$SevenZipVersion
        }
        catch {
            throw "Nie mozna odczytac wersji 7-Zip: $CurrentVersionText"
        }

        if ($CurrentVersion -ge $TargetVersion) {
            Log "7-ZIP: wersja $CurrentVersionText jest aktualna."
        }
        else {
            Log "7-ZIP: dostepna aktualizacja do $SevenZipVersion."
            Log "7-ZIP: pobieranie $SevenZipUrl"

            if (Test-Path -LiteralPath $InstallerPath) {
                Remove-Item -LiteralPath $InstallerPath -Force
            }

            Invoke-WebRequest `
                -Uri $SevenZipUrl `
                -OutFile $InstallerPath `
                -UseBasicParsing

            if (-not (Test-Path -LiteralPath $InstallerPath)) {
                throw 'Nie pobrano instalatora 7-Zip.'
            }

            $DownloadedFile = Get-Item -LiteralPath $InstallerPath

            if ($DownloadedFile.Length -lt 100000) {
                throw "Instalator ma nieprawidlowa wielkosc: $($DownloadedFile.Length) bajtow."
            }

            Log "7-ZIP: pobrano plik: $($DownloadedFile.Length) bajtow."

            # Kontrola SHA256 zamiast Authenticode.
            # Oficjalny instalator EXE 7-Zip 26.06 nie ma podpisu cyfrowego.

            $ActualHash = (
                Get-FileHash -LiteralPath $InstallerPath -Algorithm SHA256
            ).Hash.ToUpperInvariant()

            if ($ActualHash -ne $SevenZipHash) {
                throw "NIEPRAWIDLOWY SHA256 instalatora. Oczekiwano: $SevenZipHash ; otrzymano: $ActualHash"
            }

            Log '7-ZIP: SHA256 prawidlowy.'

            Log '7-ZIP: uruchamiam instalator w trybie cichym jako SYSTEM.'

            $Process = Start-Process `
                -FilePath $InstallerPath `
                -ArgumentList '/S' `
                -Wait `
                -PassThru `
                -WindowStyle Hidden

            Log "7-ZIP: kod instalatora: $($Process.ExitCode)"

            if ($Process.ExitCode -notin @(0, 3010)) {
                throw "Instalator 7-Zip zakonczyl sie kodem $($Process.ExitCode)."
            }

            Start-Sleep -Seconds 3

            # Ponowna kontrola wersji w rejestrze.

            $Verified7Zip = foreach ($Path in $UninstallPaths) {
                Get-ItemProperty -Path $Path -ErrorAction SilentlyContinue |
                    Where-Object {
                        $_.DisplayName -match '^7-Zip'
                    }
            }

            $Verified7Zip = $Verified7Zip |
                Sort-Object DisplayVersion -Descending |
                Select-Object -First 1

            if (-not $Verified7Zip) {
                throw 'Nie znaleziono 7-Zip w rejestrze po instalacji.'
            }

            Log "7-ZIP: wersja po instalacji: $($Verified7Zip.DisplayVersion)"

            if ([version]$Verified7Zip.DisplayVersion -lt $TargetVersion) {
                throw "Aktualizacja nie zostala potwierdzona. Wersja: $($Verified7Zip.DisplayVersion)"
            }

            Log "7-ZIP: AKTUALIZACJA ZAKONCZONA POMYSLNIE. Wersja $($Verified7Zip.DisplayVersion)."
        }
    }
}
catch {
    Log "BLAD 7-ZIP: $($_.Exception.Message)"
}
finally {
    if (Test-Path -LiteralPath $InstallerPath) {
        Remove-Item -LiteralPath $InstallerPath -Force -ErrorAction SilentlyContinue
        Log '7-ZIP: usunieto pobrany instalator tymczasowy.'
    }
}

# ------------------------------------------------------------
# 2. CHROME I EDGE - NATYWNE AKTUALIZATORY
# ------------------------------------------------------------

try {
    Log 'CHROME/EDGE: wyszukiwanie zadan aktualizacyjnych.'

    $Tasks = Get-ScheduledTask -ErrorAction SilentlyContinue |
        Where-Object {
            $_.TaskName -match 'GoogleUpdateTaskMachine(Core|UA)' -or
            $_.TaskName -match 'MicrosoftEdgeUpdateTaskMachine(Core|UA)'
        }

    if (-not $Tasks) {
        Log 'Nie znaleziono zadan aktualizacji Chrome/Edge.'
    }

    foreach ($Task in $Tasks) {
        try {
            Start-ScheduledTask -InputObject $Task
            Log "URUCHOMIONO: $($Task.TaskPath)$($Task.TaskName)"
        }
        catch {
            Log "BLAD zadania $($Task.TaskName): $($_.Exception.Message)"
        }
    }
}
catch {
    Log "BLAD Chrome/Edge: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 3. ESET ENDPOINT SECURITY
# ------------------------------------------------------------

try {
    $ErmmCandidates = @(
        "$env:ProgramFiles\ESET\ESET Security\ermm.exe",
        "$env:ProgramFiles\ESET\ESET Endpoint Security\ermm.exe",
        "${env:ProgramFiles(x86)}\ESET\ESET Security\ermm.exe",
        "${env:ProgramFiles(x86)}\ESET\ESET Endpoint Security\ermm.exe"
    )

    $Ermm = $ErmmCandidates |
        Where-Object { $_ -and (Test-Path -LiteralPath $_) } |
        Select-Object -First 1

    if ($Ermm) {
        Log "ESET: uruchamiam aktualizacje: $Ermm"

        $P = Start-Process `
            -FilePath $Ermm `
            -ArgumentList 'start update' `
            -Wait `
            -PassThru `
            -WindowStyle Hidden

        Log "ESET Endpoint: kod: $($P.ExitCode)"
    }
    else {
        Log 'ESET: nie znaleziono ermm.exe.'
    }
}
catch {
    Log "BLAD ESET: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 4. AKTUALIZACJE APLIKACJI UZYTKOWNIKA
# Skrypt v2 pobierany z GitHub.
# Nie tworzymy lokalnego pliku PS1.
# ------------------------------------------------------------

try {
    Log 'USER: wyszukiwanie profili uzytkownikow.'

    $Profiles = Get-CimInstance Win32_UserProfile |
        Where-Object {
            -not $_.Special -and
            $_.SID -match '^S-1-5-21-' -and
            $_.LocalPath
        }

    foreach ($Profile in $Profiles) {
        $Sid = $Profile.SID
        $SafeSid = $Sid -replace '[^A-Za-z0-9]', '_'
        $TaskName = "Motohouse-UserUpdate-$SafeSid"

        try {
            $SidObject = New-Object System.Security.Principal.SecurityIdentifier($Sid)

            $Account = $SidObject.Translate(
                [System.Security.Principal.NTAccount]
            ).Value

            # Kod uruchamiany bezposrednio w sesji uzytkownika.
            # Skrypt v2 jest pobierany z GitHub przy kazdym uruchomieniu.

            $UserCommand = @'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Log = 'C:\!APP\Likwidacja_Podatnosci.txt'
$Url = 'https://raw.githubusercontent.com/omegapk206-tech/Sysmon-Wazuh/main/Winget_Aktualizacje_v2.ps1'

function LogUser {
    param([string]$Message)

    Add-Content -LiteralPath $Log -Encoding UTF8 -Value (
        '{0} | USER [{1}] | {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $env:USERNAME, $Message
    )
}

try {
    LogUser 'START pobierania v2 z GitHub.'

    $Response = Invoke-WebRequest -Uri $Url -UseBasicParsing

    if ($Response.StatusCode -ne 200 -or [string]::IsNullOrWhiteSpace($Response.Content)) {
        throw 'Nie udalo sie pobrac poprawnej zawartosci v2.'
    }

    $Tokens = $null
    $ParseErrors = $null

    [System.Management.Automation.Language.Parser]::ParseInput(
        $Response.Content,
        [ref]$Tokens,
        [ref]$ParseErrors
    ) | Out-Null

    if ($ParseErrors.Count -gt 0) {
        throw "Blad skladni v2: $($ParseErrors[0].Message)"
    }

    LogUser 'Pobrano i sprawdzono skladnie v2. Uruchamiam.'

    $ScriptBlock = [scriptblock]::Create($Response.Content)
    & $ScriptBlock

    LogUser 'KONIEC wykonywania v2.'
}
catch {
    LogUser "BLAD aktualizacji uzytkownika: $($_.Exception.Message)"
}
'@

            $EncodedCommand = [Convert]::ToBase64String(
                [System.Text.Encoding]::Unicode.GetBytes($UserCommand)
            )

            $Principal = New-ScheduledTaskPrincipal `
                -UserId $Sid `
                -LogonType Interactive `
                -RunLevel Limited

            $Action = New-ScheduledTaskAction `
                -Execute $Pwsh `
                -Argument "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $EncodedCommand"

            $Trigger = New-ScheduledTaskTrigger -AtLogOn -User $Account

            $Settings = New-ScheduledTaskSettingsSet `
                -StartWhenAvailable `
                -ExecutionTimeLimit (New-TimeSpan -Hours 2) `
                -AllowStartIfOnBatteries `
                -DontStopIfGoingOnBatteries

            Register-ScheduledTask `
                -TaskName $TaskName `
                -Action $Action `
                -Principal $Principal `
                -Trigger $Trigger `
                -Settings $Settings `
                -Description 'Motohouse - aktualizacje aplikacji uzytkownika' `
                -Force | Out-Null

            Log "UTWORZONO zadanie: $Account ($Sid)"

            if ($Profile.Loaded) {
                try {
                    Start-ScheduledTask -TaskName $TaskName
                    Log "URUCHOMIONO zadanie dla zalogowanego profilu: $Account"
                }
                catch {
                    Log "BLAD uruchamiania zadania $Account : $($_.Exception.Message)"
                }
            }
        }
        catch {
            Log "BLAD profilu $Sid : $($_.Exception.Message)"
        }
    }
}
catch {
    Log "BLAD zadan uzytkownikow: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# KONIEC
# ------------------------------------------------------------

Log '========== KONIEC WDROZENIA =========='

