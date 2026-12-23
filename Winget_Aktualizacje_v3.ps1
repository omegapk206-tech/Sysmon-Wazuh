
# ============================================================
# MOTOHOUSE - WDROZENIE AKTUALIZACJI APLIKACJI v3
# Uruchamianie: SYSTEM przez ESET
# PowerShell 7
# Skrypty uzytkownika: Winget_Aktualizacje_v2.ps1 z GitHub
# Bez lokalnego pliku Aktualizacje_User.ps1
# ============================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Dir = 'C:\!APP'
$Log = Join-Path $Dir 'Likwidacja_Podatnosci.txt'

$UserScriptUrl = 'https://raw.githubusercontent.com/omegapk206-tech/Sysmon-Wazuh/main/Winget_Aktualizacje_v2.ps1'

# PowerShell 7 - lokalizacja aktualnie uruchomionego pwsh.exe
$Pwsh = Join-Path $PSHOME 'pwsh.exe'

New-Item -Path $Dir -ItemType Directory -Force | Out-Null

if (-not (Test-Path -LiteralPath $Log)) {
    New-Item -Path $Log -ItemType File -Force | Out-Null
}

function Log {
    param([string]$Message)

    Add-Content -LiteralPath $Log -Value (
        '{0} | SYSTEM | {1}' -f
        (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),
        $Message
    )
}

Log '========== START WDROZENIA =========='

# ------------------------------------------------------------
# 1. KONTROLA POWERSHELL 7
# ------------------------------------------------------------

if (-not (Test-Path -LiteralPath $Pwsh)) {
    throw "Nie znaleziono PowerShell 7: $Pwsh"
}

Log "PowerShell 7: $Pwsh"

# ------------------------------------------------------------
# 2. UPRAWNIENIA DO LOGU
# ------------------------------------------------------------

try {
    & icacls.exe $Log /grant '*S-1-5-32-545:(M)' /C | Out-Null
    Log 'Przyznano uzytkownikom prawo zapisu do logu.'
}
catch {
    Log "BLAD uprawnien logu: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 3. AKTUALIZACJA 7-ZIP PRZEZ WINGET - SYSTEM
# ------------------------------------------------------------

try {
    Log '7-ZIP: rozpoczecie aktualizacji maszynowej.'

    $AppInstaller = Get-AppxPackage -AllUsers -Name Microsoft.DesktopAppInstaller |
        Sort-Object Version -Descending |
        Select-Object -First 1

    if (-not $AppInstaller) {
        throw 'Nie znaleziono Microsoft.DesktopAppInstaller.'
    }

    $WingetPath = Join-Path $AppInstaller.InstallLocation 'winget.exe'

    Log "APP INSTALLER: $($AppInstaller.Version)"
    Log "WINGET: $WingetPath"

    if (-not (Test-Path -LiteralPath $WingetPath)) {
        throw "Nie znaleziono winget.exe: $WingetPath"
    }

    Log '7-ZIP: sprawdzanie dostepnosci aktualizacji.'

    $Output = & $WingetPath upgrade `
        --id 7zip.7zip `
        --exact `
        --scope machine `
        --silent `
        --accept-source-agreements `
        --accept-package-agreements `
        --disable-interactivity `
        --source winget 2>&1

    $Code = $LASTEXITCODE

    foreach ($Line in $Output) {
        Log "7-ZIP WINGET: $Line"
    }

    Log "7-ZIP: kod WinGet: $Code"

    if ($Code -ne 0) {
        throw "Aktualizacja 7-Zip nie powiodla sie. Kod: $Code"
    }

    Log '7-ZIP: zakonczono operacje WinGet.'
}
catch {
    Log "BLAD 7-ZIP: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 4. CHROME I EDGE - NATYWNE AKTUALIZATORY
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
    Log "BLAD wykrywania zadan Chrome/Edge: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 5. ESET ENDPOINT SECURITY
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
        $P = Start-Process -FilePath $Ermm `
            -ArgumentList 'start update' `
            -Wait -PassThru -WindowStyle Hidden

        Log "ESET Endpoint: uruchomiono aktualizacje. Kod: $($P.ExitCode)"
    }
    else {
        Log 'Nie znaleziono ermm.exe - pomijam aktualizacje ESET.'
    }
}
catch {
    Log "BLAD ESET: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 6. ZADANIA UZYTKOWNIKOW - V2 BEZPOSREDNIO Z GITHUB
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

            # Zadanie pobiera Winget_Aktualizacje_v2.ps1
            # z GitHuba i wykonuje go bez zapisywania pliku PS1.

            $UserCommand = @'
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Url = 'https://raw.githubusercontent.com/omegapk206-tech/Sysmon-Wazuh/main/Winget_Aktualizacje_v2.ps1'
$Log = 'C:\!APP\Likwidacja_Podatnosci.txt'

try {
    Add-Content -LiteralPath $Log -Value (
        '{0} | USER [{1}] | START pobierania v2 z GitHub' -f
        (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),
        $env:USERNAME
    )

    $Response = Invoke-WebRequest -Uri $Url -UseBasicParsing

    if ($Response.StatusCode -ne 200 -or
        [string]::IsNullOrWhiteSpace($Response.Content)) {
        throw "Nieprawidlowa odpowiedz GitHub: $($Response.StatusCode)"
    }

    Add-Content -LiteralPath $Log -Value (
        '{0} | USER [{1}] | Pobrano v2 z GitHub. Uruchamiam.' -f
        (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),
        $env:USERNAME
    )

    & ([scriptblock]::Create($Response.Content))

}
catch {
    try {
        Add-Content -LiteralPath $Log -Value (
            '{0} | USER [{1}] | BLAD pobierania/wykonania v2: {2}' -f
            (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),
            $env:USERNAME,
            $_.Exception.Message
        )
    }
    catch {}

    exit 1
}
'@

            $EncodedCommand = [Convert]::ToBase64String(
                [Text.Encoding]::Unicode.GetBytes($UserCommand)
            )

            $Action = New-ScheduledTaskAction `
                -Execute $Pwsh `
                -Argument "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $EncodedCommand"

            $Principal = New-ScheduledTaskPrincipal `
                -UserId $Sid `
                -LogonType Interactive `
                -RunLevel Limited

            $Trigger = New-ScheduledTaskTrigger `
                -AtLogOn `
                -User $Account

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
                -Description 'Motohouse - aktualizacje Winget z GitHub' `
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
    Log "BLAD tworzenia zadan uzytkownikow: $($_.Exception.Message)"
}

Log '========== KONIEC WDROZENIA =========='

