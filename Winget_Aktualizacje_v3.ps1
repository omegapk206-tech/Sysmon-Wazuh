
# ============================================================
# MOTOHOUSE - AUTOMATYCZNE AKTUALIZACJE APLIKACJI v3
# Uruchamianie: SYSTEM przez ESET PROTECT
# Wymagany: PowerShell 7
# Skrypty pobierane bezposrednio z GitHub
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

# Firefox - oficjalny instalator Mozilla, wersja stabilna PL x64
$FirefoxVersionUrl = 'https://product-details.mozilla.org/1.0/firefox_versions.json'
$FirefoxDownloadUrl = 'https://download.mozilla.org/?product=firefox-latest-ssl&os=win64&lang=pl'

# ------------------------------------------------------------
# LOGOWANIE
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

Log '========== START WDROZENIA V3 =========='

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
    Log 'Przyznano grupie Users prawo zapisu do logu.'
}
catch {
    Log "BLAD uprawnien logu: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# USUWANIE STAREGO ZADANIA
# ------------------------------------------------------------

try {
    $OldTasks = Get-ScheduledTask -ErrorAction SilentlyContinue |
        Where-Object { $_.TaskName -eq 'Motohouse-WinGet-Aktualizacje' }

    foreach ($OldTask in $OldTasks) {
        Unregister-ScheduledTask `
            -TaskName $OldTask.TaskName `
            -TaskPath $OldTask.TaskPath `
            -Confirm:$false

        Log "USUNIETO stare zadanie: $($OldTask.TaskName)"
    }

    if (-not $OldTasks) {
        Log 'Stare zadanie Motohouse-WinGet-Aktualizacje nie istnieje.'
    }
}
catch {
    Log "BLAD usuwania starego zadania: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 1. 7-ZIP - AKTUALIZACJA MASZYNOWA
# Oficjalny instalator + kontrola SHA256
# ------------------------------------------------------------

$InstallerPath = Join-Path $env:TEMP '7z2606-x64.exe'

try {
    Log '7-ZIP: sprawdzanie wersji.'

    $UninstallPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    $Installed7Zip = foreach ($Path in $UninstallPaths) {
        Get-ItemProperty -Path $Path -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -match '^7-Zip' }
    }

    $Installed7Zip = $Installed7Zip |
        Sort-Object DisplayVersion -Descending |
        Select-Object -First 1

    if (-not $Installed7Zip) {
        Log '7-ZIP: nie znaleziono instalacji maszynowej.'
    }
    else {
        $CurrentVersion = [version]$Installed7Zip.DisplayVersion
        $TargetVersion = [version]$SevenZipVersion

        Log "7-ZIP: obecna wersja: $($Installed7Zip.DisplayVersion)"

        if ($CurrentVersion -ge $TargetVersion) {
            Log '7-ZIP: wersja aktualna.'
        }
        else {
            Log "7-ZIP: aktualizacja do $SevenZipVersion."

            Remove-Item -LiteralPath $InstallerPath -Force -ErrorAction SilentlyContinue

            Invoke-WebRequest -Uri $SevenZipUrl -OutFile $InstallerPath -UseBasicParsing

            if (-not (Test-Path -LiteralPath $InstallerPath)) {
                throw 'Nie pobrano instalatora 7-Zip.'
            }

            $ActualHash = (
                Get-FileHash -LiteralPath $InstallerPath -Algorithm SHA256
            ).Hash.ToUpperInvariant()

            if ($ActualHash -ne $SevenZipHash) {
                throw "Nieprawidlowy SHA256 instalatora 7-Zip: $ActualHash"
            }

            Log '7-ZIP: SHA256 prawidlowy.'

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

            $Verified7Zip = foreach ($Path in $UninstallPaths) {
                Get-ItemProperty -Path $Path -ErrorAction SilentlyContinue |
                    Where-Object { $_.DisplayName -match '^7-Zip' }
            }

            $Verified7Zip = $Verified7Zip |
                Sort-Object DisplayVersion -Descending |
                Select-Object -First 1

            if (-not $Verified7Zip -or [version]$Verified7Zip.DisplayVersion -lt $TargetVersion) {
                throw 'Nie potwierdzono aktualizacji 7-Zip.'
            }

            Log "7-ZIP: AKTUALIZACJA OK. Wersja $($Verified7Zip.DisplayVersion)"
        }
    }
}
catch {
    Log "BLAD 7-ZIP: $($_.Exception.Message)"
}
finally {
    Remove-Item -LiteralPath $InstallerPath -Force -ErrorAction SilentlyContinue
    Log '7-ZIP: usunieto instalator tymczasowy.'
}

# ------------------------------------------------------------
# 2. FIREFOX - AKTUALIZACJA MASZYNOWA
# Oficjalny instalator Mozilla + kontrola podpisu cyfrowego
# ------------------------------------------------------------

$FirefoxPath = 'C:\Program Files\Mozilla Firefox\firefox.exe'
$FirefoxInstaller = Join-Path $env:TEMP 'Firefox-Update-PL.exe'

try {
    Log 'FIREFOX: sprawdzanie instalacji.'

    if (-not (Test-Path -LiteralPath $FirefoxPath)) {
        Log 'FIREFOX: nie znaleziono instalacji w Program Files.'
    }
    else {
        $FirefoxCurrentText = (Get-Item -LiteralPath $FirefoxPath).VersionInfo.ProductVersion
        $FirefoxCurrent = [version]$FirefoxCurrentText

        Log "FIREFOX: obecna wersja: $FirefoxCurrentText"

        Log 'FIREFOX: pobieranie informacji o najnowszej wersji.'

        $VersionInfo = Invoke-RestMethod `
            -Uri $FirefoxVersionUrl `
            -TimeoutSec 60

        $FirefoxLatestText = [string]$VersionInfo.LATEST_FIREFOX_VERSION
        $FirefoxLatest = [version]$FirefoxLatestText

        Log "FIREFOX: najnowsza wersja Mozilla: $FirefoxLatestText"

        if ($FirefoxCurrent -ge $FirefoxLatest) {
            Log 'FIREFOX: zainstalowana wersja jest aktualna.'
        }
        else {
            Log "FIREFOX: aktualizacja $FirefoxCurrentText -> $FirefoxLatestText."

            Remove-Item -LiteralPath $FirefoxInstaller -Force -ErrorAction SilentlyContinue

            Invoke-WebRequest `
                -Uri $FirefoxDownloadUrl `
                -OutFile $FirefoxInstaller `
                -UseBasicParsing `
                -TimeoutSec 300

            if (-not (Test-Path -LiteralPath $FirefoxInstaller)) {
                throw 'Nie pobrano instalatora Firefox.'
            }

            $InstallerInfo = Get-Item -LiteralPath $FirefoxInstaller

            if ($InstallerInfo.Length -lt 50000000) {
                throw "Instalator Firefox ma nieprawidlowa wielkosc: $($InstallerInfo.Length)"
            }

            $Signature = Get-AuthenticodeSignature -FilePath $FirefoxInstaller

            if ($Signature.Status -ne 'Valid') {
                throw "Nieprawidlowy podpis instalatora Firefox: $($Signature.Status)"
            }

            if ($Signature.SignerCertificate.Subject -notmatch 'Mozilla Corporation') {
                throw "Nieprawidlowy wydawca instalatora Firefox: $($Signature.SignerCertificate.Subject)"
            }

            Log 'FIREFOX: podpis cyfrowy prawidlowy. Wydawca Mozilla Corporation.'

            $FirefoxProcess = Start-Process `
                -FilePath $FirefoxInstaller `
                -ArgumentList '/S', '/RemoveDistributionDir=false', '/PreventRebootRequired=true' `
                -Wait `
                -PassThru `
                -WindowStyle Hidden

            Log "FIREFOX: kod instalatora: $($FirefoxProcess.ExitCode)"

            if ($FirefoxProcess.ExitCode -notin @(0, 3010)) {
                throw "Instalator Firefox zakonczyl sie kodem $($FirefoxProcess.ExitCode)."
            }

            Start-Sleep -Seconds 5

            if (-not (Test-Path -LiteralPath $FirefoxPath)) {
                throw 'Nie znaleziono firefox.exe po aktualizacji.'
            }

            $FirefoxAfterText = (Get-Item -LiteralPath $FirefoxPath).VersionInfo.ProductVersion
            $FirefoxAfter = [version]$FirefoxAfterText

            Log "FIREFOX: wersja po aktualizacji: $FirefoxAfterText"

            if ($FirefoxAfter -lt $FirefoxLatest) {
                throw "Aktualizacja Firefox nie zostala potwierdzona. Oczekiwano $FirefoxLatestText, otrzymano $FirefoxAfterText."
            }

            Log "FIREFOX: AKTUALIZACJA OK. Wersja $FirefoxAfterText."
        }
    }
}
catch {
    Log "BLAD FIREFOX: $($_.Exception.Message)"
}
finally {
    Remove-Item -LiteralPath $FirefoxInstaller -Force -ErrorAction SilentlyContinue
    Log 'FIREFOX: usunieto instalator tymczasowy.'
}

# ------------------------------------------------------------
# 3. CHROME I EDGE - NATYWNE AKTUALIZATORY
# ------------------------------------------------------------

try {
    Log 'CHROME/EDGE: wyszukiwanie zadan aktualizacyjnych.'

    $Tasks = Get-ScheduledTask -ErrorAction SilentlyContinue |
        Where-Object {
            $_.TaskName -match 'GoogleUpdateTaskMachine(Core|UA)' -or
            $_.TaskName -match 'MicrosoftEdgeUpdateTaskMachine(Core|UA)'
        }

    foreach ($Task in $Tasks) {
        try {
            Start-ScheduledTask -InputObject $Task
            Log "URUCHOMIONO aktualizator: $($Task.TaskPath)$($Task.TaskName)"
        }
        catch {
            Log "BLAD zadania $($Task.TaskName): $($_.Exception.Message)"
        }
    }

    if (-not $Tasks) {
        Log 'Nie znaleziono zadan aktualizacji Chrome/Edge.'
    }
}
catch {
    Log "BLAD Chrome/Edge: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 4. ESET ENDPOINT SECURITY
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
        Log 'ESET: uruchamiam aktualizacje.'

        $P = Start-Process `
            -FilePath $Ermm `
            -ArgumentList 'start update' `
            -Wait `
            -PassThru `
            -WindowStyle Hidden

        Log "ESET: kod aktualizacji: $($P.ExitCode)"
    }
    else {
        Log 'ESET: nie znaleziono ermm.exe.'
    }
}
catch {
    Log "BLAD ESET: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 5. AKTUALIZACJE APLIKACJI UZYTKOWNIKOW
# Skrypt v2 pobierany bezposrednio z GitHub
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

    $Response = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 120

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

    LogUser 'Pobrano v2. Uruchamiam.'

    $ScriptBlock = [scriptblock]::Create($Response.Content)
    & $ScriptBlock

    LogUser 'KONIEC v2.'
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

            Log "UTWORZONO zadanie: $Account."

            if ($Profile.Loaded) {
                try {
                    Start-ScheduledTask -TaskName $TaskName
                    Log "URUCHOMIONO aktualizacje dla zalogowanego uzytkownika: $Account."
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

Log '========== KONIEC WDROZENIA V3 =========='
