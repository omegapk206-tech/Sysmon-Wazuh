
# ============================================================
# MOTOHOUSE - WDROZENIE AKTUALIZACJI APLIKACJI v3
# Uruchamianie: SYSTEM
# PowerShell 7
# ============================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Dir      = 'C:\!APP'
$Log      = Join-Path $Dir 'Likwidacja_Podatnosci.txt'
$UserFile = Join-Path $Dir 'Aktualizacje_User.ps1'
$Pwsh     = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'

New-Item -Path $Dir -ItemType Directory -Force | Out-Null
if (-not (Test-Path $Log)) {
    New-Item -Path $Log -ItemType File -Force | Out-Null
}

function Log {
    param([string]$Message)
    Add-Content -LiteralPath $Log -Value (
        '{0} | SYSTEM | {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    )
}

Log '========== START WDROZENIA =========='

# ------------------------------------------------------------
# 1. SKRYPT AKTUALIZACJI UZYTKOWNIKA
# ------------------------------------------------------------

$UserScript = @'
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$Log = 'C:\!APP\Likwidacja_Podatnosci.txt'

function LogUser {
    param([string]$Message)
    Add-Content -LiteralPath $Log -Value (
        '{0} | USER [{1}] | {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $env:USERNAME, $Message
    )
}

LogUser 'START aktualizacji aplikacji użytkownika'

try {
    $Winget = Get-Command winget.exe -ErrorAction SilentlyContinue |
        Select-Object -First 1

    $WingetPath = $null

    if ($Winget) {
        $WingetPath = $Winget.Source
    }

    if (-not $WingetPath) {
        $Candidate = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
        if (Test-Path $Candidate) {
            $WingetPath = $Candidate
        }
    }

    if ($WingetPath -and (Test-Path $WingetPath)) {
        LogUser "URUCHAMIAM WinGet: $WingetPath"

        $Output = & $WingetPath upgrade --all --scope user `
            --silent --disable-interactivity `
            --accept-source-agreements `
            --accept-package-agreements 2>&1

        $Code = $LASTEXITCODE

        foreach ($Line in $Output) {
            LogUser ([string]$Line)
        }

        LogUser "WinGet kod zakończenia: $Code"

        if ($Code -ne 0) {
            LogUser "OSTRZEZENIE: WinGet zwrócił kod $Code"
        }
    }
    else {
        LogUser 'POMINIĘTO WinGet: brak winget.exe w profilu użytkownika.'
    }
}
catch {
    LogUser "BLAD WinGet: $($_.Exception.Message)"
}

LogUser 'KONIEC aktualizacji użytkownika'
'@

try {
    Set-Content -LiteralPath $UserFile -Value $UserScript -Encoding UTF8 -Force
    Log "UTWORZONO skrypt użytkownika: $UserFile"
}
catch {
    Log "BLAD tworzenia skryptu użytkownika: $($_.Exception.Message)"
    throw
}

# ------------------------------------------------------------
# 2. UPRAWNIENIA DO SKRYPTU I LOGU
# ------------------------------------------------------------

& icacls.exe $UserFile /inheritance:r /grant:r `
    '*S-1-5-18:(F)' `
    '*S-1-5-32-544:(F)' `
    '*S-1-5-32-545:(RX)' /C | Out-Null

& icacls.exe $Log /grant '*S-1-5-32-545:(M)' /C | Out-Null

# ------------------------------------------------------------
# 3. AKTUALIZACJA 7-ZIP PRZEZ WINGET - SYSTEM
# ------------------------------------------------------------

try {
    Log '7-ZIP: rozpoczęcie aktualizacji maszynowej'

    $AppInstaller = Get-AppxPackage -AllUsers -Name Microsoft.DesktopAppInstaller |
        Sort-Object Version -Descending |
        Select-Object -First 1

    if (-not $AppInstaller) {
        throw 'Nie znaleziono Microsoft.DesktopAppInstaller.'
    }

    $WingetPath = Join-Path $AppInstaller.InstallLocation 'winget.exe'

    Log "APP INSTALLER: $($AppInstaller.Version)"
    Log "WINGET: $WingetPath"

    if (-not (Test-Path $WingetPath)) {
        throw "Nie znaleziono pliku winget.exe: $WingetPath"
    }

    Log '7-ZIP: sprawdzanie dostępności aktualizacji'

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
        throw "Aktualizacja 7-Zip nie powiodła się. Kod: $Code"
    }

    Log '7-ZIP: zakończono operację WinGet'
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
        Log 'Nie znaleziono zadań aktualizacji Chrome/Edge.'
    }
}
catch {
    Log "BLAD wykrywania zadań Chrome/Edge: $($_.Exception.Message)"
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
        Where-Object { $_ -and (Test-Path $_) } |
        Select-Object -First 1

    if ($Ermm) {
        $P = Start-Process -FilePath $Ermm `
            -ArgumentList 'start update' `
            -Wait -PassThru -WindowStyle Hidden

        Log "ESET Endpoint: uruchomiono aktualizację. Kod: $($P.ExitCode)"
    }
    else {
        Log 'Nie znaleziono ermm.exe – pominięto aktualizację ESET.'
    }
}
catch {
    Log "BLAD ESET: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 6. ZADANIA DLA PROFILI UZYTKOWNIKOW
# ------------------------------------------------------------

try {
    if (-not (Test-Path $Pwsh)) {
        throw "Nie znaleziono PowerShell 7: $Pwsh"
    }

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

            $Principal = New-ScheduledTaskPrincipal `
                -UserId $Sid `
                -LogonType Interactive `
                -RunLevel Limited

            $Action = New-ScheduledTaskAction `
                -Execute $Pwsh `
                -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$UserFile`""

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
                -Description 'Motohouse - aktualizacje aplikacji użytkownika' `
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
    Log "BLAD tworzenia zadań użytkowników: $($_.Exception.Message)"
}

Log '========== KONIEC WDROZENIA =========='
