
# ============================================================
# MOTOHOUSE - WDROZENIE AKTUALIZACJI APLIKACJI
# Uruchamianie: SYSTEM
# ============================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Dir      = 'C:\!APP'
$Log      = Join-Path $Dir 'Likwidacja_Podatnosci.txt'
$UserFile = Join-Path $Dir 'Aktualizacje_User.ps1'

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
# 1. UTWORZENIE SKRYPTU UZYTKOWNIKA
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

    if (-not $Winget) {
        $Candidate = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
        if (Test-Path $Candidate) {
            $WingetPath = $Candidate
        }
    } else {
        $WingetPath = $Winget.Source
    }

    if ($WingetPath -and (Test-Path $WingetPath)) {
        LogUser "URUCHAMIAM WinGet: $WingetPath"

        $Output = & $WingetPath upgrade --all --scope user `
            --silent --disable-interactivity `
            --accept-source-agreements --accept-package-agreements 2>&1

        foreach ($Line in $Output) {
            LogUser ([string]$Line)
        }

        $Code = $LASTEXITCODE
        LogUser "WinGet kod zakończenia: $Code"
    } else {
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

# Uprawnienia: użytkownicy mogą czytać skrypt i dopisywać do logu.
& icacls.exe $UserFile /inheritance:r /grant:r '*S-1-5-18:(F)' '*S-1-5-32-544:(F)' '*S-1-5-32-545:(RX)' /C | Out-Null
& icacls.exe $Log /grant '*S-1-5-32-545:(M)' /C | Out-Null

# ------------------------------------------------------------
# 2. AKTUALIZACJA 7-ZIP
# ------------------------------------------------------------

try {
    $SevenZip = 'C:\Program Files\7-Zip\7z.exe'
    $CurrentVersion = [version]'0.0'

    if (Test-Path $SevenZip) {
        $VersionText = (Get-Item $SevenZip).VersionInfo.ProductVersion
        if ($VersionText -match '\d+\.\d+') {
            $CurrentVersion = [version]$Matches[0]
        }
    }

    $TargetVersion = [version]'26.06'

    if ($CurrentVersion -lt $TargetVersion) {
        Log "7-ZIP: aktualizacja $CurrentVersion -> $TargetVersion"

        $Installer = Join-Path $env:TEMP '7z2606-x64.exe'
        $Url = 'https://sourceforge.net/projects/sevenzip/files/7-Zip/26.06/7z2606-x64.exe/download'
        $ExpectedHash = '9B697F65ECC2D9B0152F5EE96D72DDE522A7827690349D9307935DACF40F42EC'

        Invoke-WebRequest -Uri $Url -OutFile $Installer -UseBasicParsing

        if (-not (Test-Path $Installer) -or (Get-Item $Installer).Length -lt 1MB) {
            throw 'Nieprawidłowy plik instalatora 7-Zip.'
        }

        $ActualHash = (Get-FileHash $Installer -Algorithm SHA256).Hash

        if ($ActualHash -ne $ExpectedHash) {
            throw "Nieprawidłowy SHA256: $ActualHash"
        }

        $P = Start-Process -FilePath $Installer -ArgumentList '/S' -Wait -PassThru

        if ($P.ExitCode -ne 0) {
            throw "Instalator zakończył się kodem $($P.ExitCode)."
        }

        Start-Sleep -Seconds 3

        if (-not (Test-Path $SevenZip)) {
            throw 'Brak 7z.exe po instalacji.'
        }

        Log "7-ZIP: zakończono instalację. Wersja: $((Get-Item $SevenZip).VersionInfo.ProductVersion)"
        Remove-Item $Installer -Force -ErrorAction SilentlyContinue
    } else {
        Log "7-ZIP: wersja $CurrentVersion – bez aktualizacji."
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
        Log 'Nie znaleziono zadań aktualizacji Chrome/Edge.'
    }
}
catch {
    Log "BLAD wykrywania zadań Chrome/Edge: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 4. ESET ENDPOINT SECURITY - AKTUALIZACJA MODULOW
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
            -ArgumentList 'start update' -Wait -PassThru -WindowStyle Hidden

        Log "ESET Endpoint: uruchomiono aktualizację. Kod: $($P.ExitCode)"
    } else {
        Log 'Nie znaleziono ermm.exe – pominięto aktualizację ESET.'
    }
}
catch {
    Log "BLAD ESET: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 5. ZADANIA DLA PROFILI UZYTKOWNIKOW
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

            $Principal = New-ScheduledTaskPrincipal `
                -UserId $Sid `
                -LogonType Interactive `
                -RunLevel Limited

            $Action = New-ScheduledTaskAction `
                -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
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
                    Log "Nie uruchomiono od razu zadania $Account : $($_.Exception.Message)"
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

