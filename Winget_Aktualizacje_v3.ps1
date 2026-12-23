
# ============================================================
# MOTOHOUSE - AKTUALIZACJE APLIKACJI v3
# Uruchamianie: SYSTEM
# PowerShell 7
# ============================================================

if ($Signature.Status -ne 'Valid') {
    throw "Nieprawidlowa sygnatura instalatora: $($Signature.Status)"
}

# Weryfikacja SHA-256 instalatora 7-Zip
$ExpectedHash = '9B697F65ECC2D9B0152F5EE96D72DDE522A7827690349D9307935DACF40F42EC'

$ActualHash = (Get-FileHash -LiteralPath $InstallerPath -Algorithm SHA256).Hash

if ($ActualHash -ne $ExpectedHash) {
    throw "NIEPRAWIDLOWY SHA256 instalatora 7-Zip. Instalacja przerwana."
}

$Process = Start-Process -FilePath $InstallerPath -ArgumentList '/S' -Wait -PassThru

if ($Process.ExitCode -ne 0) {
    throw "Instalator 7-Zip zakonczyl prace kodem $($Process.ExitCode)"
}

Log '7-ZIP: SHA-256 prawidlowy. Rozpoczynam instalacje.'

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Dir = 'C:\!APP'
$Log = Join-Path $Dir 'Likwidacja_Podatnosci.txt'
$Pwsh = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'

$V2Url = 'https://raw.githubusercontent.com/omegapk206-tech/Sysmon-Wazuh/main/Winget_Aktualizacje_v2.ps1'
$ReleaseApi = 'https://api.github.com/repos/ip7z/7zip/releases/latest'

New-Item -Path $Dir -ItemType Directory -Force | Out-Null

if (-not (Test-Path -LiteralPath $Log)) {
    New-Item -Path $Log -ItemType File -Force | Out-Null
}

function Log {
    param([string]$Message)
    Add-Content -LiteralPath $Log -Value (
        '{0} | SYSTEM | {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    )
}

function Get-7ZipRegistration {
    $Paths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    Get-ItemProperty -Path $Paths -ErrorAction SilentlyContinue |
        Where-Object {
            $_.DisplayName -match '^7-Zip' -and $_.DisplayVersion
        } |
        Select-Object -First 1
}

Log '========== START WDROZENIA =========='

try {
    if (-not (Test-Path -LiteralPath $Pwsh)) {
        throw "Nie znaleziono PowerShell 7: $Pwsh"
    }

    Log "PowerShell 7: $Pwsh"
}
catch {
    Log "BLAD KRYTYCZNY: $($_.Exception.Message)"
    throw
}

# ------------------------------------------------------------
# 1. UPRAWNIENIA DO LOGU
# ------------------------------------------------------------

try {
    & icacls.exe $Log /grant '*S-1-5-32-545:(M)' /C | Out-Null
    Log 'Przyznano uzytkownikom prawo zapisu do logu.'
}
catch {
    Log "BLAD uprawnien logu: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 2. AKTUALIZACJA 7-ZIP - OFICJALNY INSTALATOR GITHUB
# ------------------------------------------------------------

try {
    Log '7-ZIP: rozpoczecie aktualizacji.'

    $Installed = Get-7ZipRegistration

    if (-not $Installed) {
        Log '7-ZIP: nie znaleziono instalacji. Pomijam.'
    }
    else {
        $CurrentVersion = [string]$Installed.DisplayVersion
        Log "7-ZIP: zainstalowana wersja $CurrentVersion"

        $Headers = @{
            'User-Agent' = 'Motohouse-Software-Updater'
            'Accept' = 'application/vnd.github+json'
        }

        $Release = Invoke-RestMethod `
            -Uri $ReleaseApi `
            -Headers $Headers `
            -TimeoutSec 60

        $LatestVersion = ([string]$Release.tag_name) -replace '^[vV]', ''

        if ([string]::IsNullOrWhiteSpace($LatestVersion)) {
            throw 'GitHub nie zwrocil numeru najnowszej wersji 7-Zip.'
        }

        $CurrentNumber = [int]($CurrentVersion -replace '[^0-9]', '')
        $LatestNumber = [int]($LatestVersion -replace '[^0-9]', '')

        Log "7-ZIP: najnowsza wersja GitHub $LatestVersion"

        if ($CurrentNumber -ge $LatestNumber) {
            Log '7-ZIP: program jest aktualny. Pomijam instalacje.'
        }
        else {
            $Asset = $Release.assets |
                Where-Object { $_.name -match '^7z\d+-x64\.exe$' } |
                Select-Object -First 1

            if (-not $Asset) {
                throw 'Nie znaleziono instalatora 64-bitowego w wydaniu GitHub.'
            }

            $TempDir = Join-Path $env:TEMP 'Motohouse-7zip'
            New-Item -Path $TempDir -ItemType Directory -Force | Out-Null

            $Installer = Join-Path $TempDir (
                '7zip-' + [guid]::NewGuid().ToString('N') + '.exe'
            )

            try {
                Log "7-ZIP: pobieranie $($Asset.browser_download_url)"

                Invoke-WebRequest `
                    -Uri $Asset.browser_download_url `
                    -OutFile $Installer `
                    -TimeoutSec 180

                if (-not (Test-Path -LiteralPath $Installer)) {
                    throw 'Nie pobrano instalatora 7-Zip.'
                }

                $File = Get-Item -LiteralPath $Installer

                if ($File.Length -lt 100000) {
                    throw 'Pobrany instalator jest zbyt maly.'
                }

                $Signature = Get-AuthenticodeSignature -FilePath $Installer

                if ($Signature.Status -ne 'Valid') {
                    throw "Nieprawidlowa sygnatura instalatora: $($Signature.Status)"
                }

                Log '7-ZIP: podpis cyfrowy instalatora jest prawidlowy.'
                Log '7-ZIP: uruchamiam instalacje cicha jako SYSTEM.'

                $Process = Start-Process `
                    -FilePath $Installer `
                    -ArgumentList '/S' `
                    -Wait `
                    -PassThru `
                    -WindowStyle Hidden

                Log "7-ZIP: kod instalatora $($Process.ExitCode)"

                if ($Process.ExitCode -ne 0) {
                    throw "Instalator 7-Zip zwrocil kod $($Process.ExitCode)."
                }

                Start-Sleep -Seconds 3

                $Updated = Get-7ZipRegistration

                if (-not $Updated) {
                    throw 'Nie znaleziono 7-Zip po instalacji.'
                }

                Log "7-ZIP: wersja po instalacji $($Updated.DisplayVersion)"

                if ([int]($Updated.DisplayVersion -replace '[^0-9]', '') -lt $LatestNumber) {
                    throw 'Wersja po instalacji jest nizsza od najnowszej.'
                }

                Log '7-ZIP: AKTUALIZACJA ZAKONCZONA POMYSLNIE.'
            }
            finally {
                if (Test-Path -LiteralPath $Installer) {
                    Remove-Item -LiteralPath $Installer -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }
}
catch {
    Log "BLAD 7-ZIP: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 3. CHROME I EDGE - NATYWNE AKTUALIZATORY
# ------------------------------------------------------------

try {
    $Tasks = Get-ScheduledTask -ErrorAction SilentlyContinue |
        Where-Object {
            $_.TaskName -match 'GoogleUpdateTaskMachine(Core|UA)' -or
            $_.TaskName -match 'MicrosoftEdgeUpdateTaskMachine(Core|UA)'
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
    $Candidates = @(
        "$env:ProgramFiles\ESET\ESET Security\ermm.exe",
        "$env:ProgramFiles\ESET\ESET Endpoint Security\ermm.exe",
        "${env:ProgramFiles(x86)}\ESET\ESET Security\ermm.exe",
        "${env:ProgramFiles(x86)}\ESET\ESET Endpoint Security\ermm.exe"
    )

    $Ermm = $Candidates |
        Where-Object { $_ -and (Test-Path -LiteralPath $_) } |
        Select-Object -First 1

    if ($Ermm) {
        $Process = Start-Process `
            -FilePath $Ermm `
            -ArgumentList 'start update' `
            -Wait `
            -PassThru `
            -WindowStyle Hidden

        Log "ESET Endpoint: kod $($Process.ExitCode)"
    }
    else {
        Log 'Nie znaleziono ermm.exe.'
    }
}
catch {
    Log "BLAD ESET: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 5. ZADANIA AKTUALIZACJI UZYTKOWNIKOW - BEZ LOKALNEGO PS1
# ------------------------------------------------------------

try {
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

            $UserBootstrap = @'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Log = 'C:\!APP\Likwidacja_Podatnosci.txt'

function LogUser {
    param([string]$Message)
    Add-Content -LiteralPath $Log -Value (
        '{0} | USER [{1}] | {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $env:USERNAME, $Message
    )
}

try {
    LogUser 'START pobierania v2 z GitHub'

    $Url = 'https://raw.githubusercontent.com/omegapk206-tech/Sysmon-Wazuh/main/Winget_Aktualizacje_v2.ps1'
    $Response = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 60

    if ($Response.StatusCode -ne 200 -or [string]::IsNullOrWhiteSpace($Response.Content)) {
        throw 'Nie udalo sie pobrac skryptu v2.'
    }

    LogUser 'Pobrano v2 z GitHub. Uruchamiam.'

    & ([scriptblock]::Create($Response.Content))

    LogUser 'KONIEC wykonywania v2'
}
catch {
    LogUser "BLAD pobierania lub uruchamiania v2: $($_.Exception.Message)"
}
'@

            $Encoded = [Convert]::ToBase64String(
                [System.Text.Encoding]::Unicode.GetBytes($UserBootstrap)
            )

            $Principal = New-ScheduledTaskPrincipal `
                -UserId $Sid `
                -LogonType Interactive `
                -RunLevel Limited

            $Action = New-ScheduledTaskAction `
                -Execute $Pwsh `
                -Argument "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $Encoded"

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
                Start-ScheduledTask -TaskName $TaskName
                Log "URUCHOMIONO zadanie dla zalogowanego profilu: $Account"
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

Log '========== KONIEC WDROZENIA =========='
