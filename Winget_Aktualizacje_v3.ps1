
# ============================================================
# MOTOHOUSE - AUTOMATYCZNE AKTUALIZACJE v3
# Uruchamianie: SYSTEM / PowerShell 7
# Skrypty pobierane z GitHub, bez lokalnych plikow PS1
# ============================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Dir = 'C:\!APP'
$Log = Join-Path $Dir 'Likwidacja_Podatnosci.txt'
$Pwsh = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'

$UserUrl = 'https://raw.githubusercontent.com/omegapk206-tech/Sysmon-Wazuh/main/Winget_Aktualizacje_v2.ps1'

$SevenZipVersion = '26.06'
$SevenZipUrl = 'https://github.com/ip7z/7zip/releases/download/26.06/7z2606-x64.exe'
$SevenZipHash = '9B697F65ECC2D9B0152F5EE96D72DDE522A7827690349D9307935DACF40F42EC'

New-Item -Path $Dir -ItemType Directory -Force | Out-Null

if (-not (Test-Path -LiteralPath $Log)) {
    New-Item -Path $Log -ItemType File -Force | Out-Null
}

function Log {
    param([string]$Message)

    Add-Content -LiteralPath $Log -Encoding UTF8 -Value (
        '{0} | SYSTEM | {1}' -f
        (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),
        $Message
    )
}

Log '========== START WDROZENIA V3 =========='

# ------------------------------------------------------------
# SPRAWDZENIE POWERSHELL 7
# ------------------------------------------------------------

if (-not (Test-Path -LiteralPath $Pwsh)) {
    Log "KRYTYCZNY BLAD: brak PowerShell 7: $Pwsh"
    throw "Nie znaleziono PowerShell 7: $Pwsh"
}

Log "PowerShell 7: $Pwsh"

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
# USUNIECIE STAREGO ZADANIA I STAREGO SKRYPTU
# ------------------------------------------------------------

try {
    $OldTask = Get-ScheduledTask `
        -TaskName 'Motohouse-WinGet-Aktualizacje' `
        -ErrorAction SilentlyContinue

    if ($OldTask) {
        Unregister-ScheduledTask `
            -TaskName 'Motohouse-WinGet-Aktualizacje' `
            -Confirm:$false

        Log 'USUNIETO stare zadanie Motohouse-WinGet-Aktualizacje.'
    }
    else {
        Log 'Stare zadanie Motohouse-WinGet-Aktualizacje nie istnieje.'
    }

    $OldScript = Join-Path $Dir 'Winget_Aktualizacje.ps1'

    if (Test-Path -LiteralPath $OldScript) {
        Remove-Item -LiteralPath $OldScript -Force
        Log 'USUNIETO stary lokalny Winget_Aktualizacje.ps1.'
    }
}
catch {
    Log "BLAD usuwania starego mechanizmu: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 1. AKTUALIZACJA 7-ZIP - SYSTEM
# ------------------------------------------------------------

$InstallerPath = Join-Path $env:TEMP '7z2606-x64.exe'

try {
    Log '7-ZIP: sprawdzanie wersji.'

    $RegistryPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    $InstalledEntries = @(
        foreach ($Path in $RegistryPaths) {
            Get-ItemProperty -Path $Path -ErrorAction SilentlyContinue |
                Where-Object { $_.DisplayName -match '^7-Zip' }
        }
    )

    $Installed7Zip = $InstalledEntries |
        Sort-Object {
            try { [version]$_.DisplayVersion }
            catch { [version]'0.0' }
        } -Descending |
        Select-Object -First 1

    if (-not $Installed7Zip) {
        Log '7-ZIP: nie znaleziono instalacji maszynowej. Pomijam.'
    }
    else {
        $CurrentVersion = [version]$Installed7Zip.DisplayVersion
        $TargetVersion = [version]$SevenZipVersion

        Log "7-ZIP: obecna wersja: $CurrentVersion"

        if ($CurrentVersion -ge $TargetVersion) {
            Log "7-ZIP: wersja $CurrentVersion jest aktualna."
        }
        else {
            Log "7-ZIP: aktualizacja do $SevenZipVersion."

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

            $File = Get-Item -LiteralPath $InstallerPath

            if ($File.Length -lt 100000) {
                throw "Nieprawidlowa wielkosc instalatora: $($File.Length)"
            }

            $ActualHash = (
                Get-FileHash -LiteralPath $InstallerPath -Algorithm SHA256
            ).Hash.ToUpperInvariant()

            if ($ActualHash -ne $SevenZipHash) {
                throw "Nieprawidlowy SHA256. Oczekiwano $SevenZipHash, otrzymano $ActualHash"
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
                throw "Blad instalatora 7-Zip: $($Process.ExitCode)"
            }

            Start-Sleep -Seconds 3

            $VerifiedEntries = @(
                foreach ($Path in $RegistryPaths) {
                    Get-ItemProperty -Path $Path -ErrorAction SilentlyContinue |
                        Where-Object { $_.DisplayName -match '^7-Zip' }
                }
            )

            $Verified = $VerifiedEntries |
                Sort-Object {
                    try { [version]$_.DisplayVersion }
                    catch { [version]'0.0' }
                } -Descending |
                Select-Object -First 1

            if (-not $Verified -or [version]$Verified.DisplayVersion -lt $TargetVersion) {
                throw 'Nie potwierdzono aktualizacji 7-Zip w rejestrze.'
            }

            Log "7-ZIP: AKTUALIZACJA OK. Wersja $($Verified.DisplayVersion)."
        }
    }
}
catch {
    Log "BLAD 7-ZIP: $($_.Exception.Message)"
}
finally {
    if (Test-Path -LiteralPath $InstallerPath) {
        Remove-Item -LiteralPath $InstallerPath -Force -ErrorAction SilentlyContinue
        Log '7-ZIP: usunieto instalator tymczasowy.'
    }
}

# ------------------------------------------------------------
# 2. NATYWNE AKTUALIZATORY CHROME I EDGE
# ------------------------------------------------------------

try {
    $UpdateTasks = Get-ScheduledTask -ErrorAction SilentlyContinue |
        Where-Object {
            $_.TaskName -match 'GoogleUpdateTaskMachine(Core|UA)' -or
            $_.TaskName -match 'MicrosoftEdgeUpdateTaskMachine(Core|UA)'
        }

    foreach ($Task in $UpdateTasks) {
        try {
            Start-ScheduledTask -InputObject $Task
            Log "URUCHOMIONO aktualizator: $($Task.TaskPath)$($Task.TaskName)"
        }
        catch {
            Log "BLAD aktualizatora $($Task.TaskName): $($_.Exception.Message)"
        }
    }

    if (-not $UpdateTasks) {
        Log 'Nie znaleziono zadan aktualizacyjnych Chrome/Edge.'
    }
}
catch {
    Log "BLAD Chrome/Edge: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 3. AKTUALIZACJA ESET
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

        Log "ESET: uruchomiono aktualizacje. Kod: $($P.ExitCode)"
    }
    else {
        Log 'ESET: nie znaleziono ermm.exe.'
    }
}
catch {
    Log "BLAD ESET: $($_.Exception.Message)"
}

# ------------------------------------------------------------
# 4. ZADANIA AKTUALIZACJI UZYTKOWNIKOW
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
            $SidObject = [System.Security.Principal.SecurityIdentifier]::new($Sid)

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
        '{0} | USER [{1}] | {2}' -f
        (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),
        $env:USERNAME,
        $Message
    )
}

try {
    LogUser 'START pobierania v2 z GitHub.'

    $Response = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 60

    if ($Response.StatusCode -ne 200 -or [string]::IsNullOrWhiteSpace($Response.Content)) {
        throw 'Nie pobrano poprawnego v2.'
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

    & ([scriptblock]::Create($Response.Content))

    LogUser 'KONIEC v2.'
}
catch {
    LogUser "BLAD v2: $($_.Exception.Message)"
}
'@

            $Encoded = [Convert]::ToBase64String(
                [System.Text.Encoding]::Unicode.GetBytes($UserCommand)
            )

            $Action = New-ScheduledTaskAction `
                -Execute $Pwsh `
                -Argument "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -EncodedCommand $Encoded"

            $Trigger = New-ScheduledTaskTrigger -AtLogOn -User $Account

            $Principal = New-ScheduledTaskPrincipal `
                -UserId $Sid `
                -LogonType Interactive `
                -RunLevel Limited

            $Settings = New-ScheduledTaskSettingsSet `
                -StartWhenAvailable `
                -ExecutionTimeLimit (New-TimeSpan -Hours 2) `
                -AllowStartIfOnBatteries `
                -DontStopIfGoingOnBatteries

            Register-ScheduledTask `
                -TaskName $TaskName `
                -Action $Action `
                -Trigger $Trigger `
                -Principal $Principal `
                -Settings $Settings `
                -Description 'Motohouse - aktualizacje aplikacji uzytkownika' `
                -Force | Out-Null

            Log "UTWORZONO zadanie: $Account."

            if ($Profile.Loaded) {
                Start-ScheduledTask -TaskName $TaskName
                Log "URUCHOMIONO aktualizacje dla zalogowanego uzytkownika: $Account."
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

Log '========== KONIEC WDROZENIA V3 =========='
