# ============================================================
# MOTOHOUSE - WDROZENIE AKTUALIZACJI APLIKACJI v3
# Uruchamianie: SYSTEM
# PowerShell 7
# Skrypty: GitHub - bez lokalnego zapisywania plikow PS1
# ============================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Dir = 'C:\!APP'
$Log = Join-Path $Dir 'Likwidacja_Podatnosci.txt'
$UserScriptUrl = 'https://raw.githubusercontent.com/omegapk206-tech/Sysmon-Wazuh/main/Winget_Aktualizacje_v2.ps1'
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
-----------------------------------------------------------
1. PRZYGOTOWANIE UPRAWNIEN DO LOGU
------------------------------------------------------------
try {
    & icacls.exe $Log /grant '*S-1-5-32-545:(M)' /C | Out-Null
    Log 'Przyznano uzytkownikom prawo zapisu do logu.'
}
catch {
    Log "BLAD uprawnien logu: $($_.Exception.Message)"
}
------------------------------------------------------------
2. POWERSHELL 7
------------------------------------------------------------
try {
    $PwshCommand = Get-Command pwsh.exe -ErrorAction Stop
    $Pwsh = $PwshCommand.Source
Log "PowerShell 7: $Pwsh"
}
catch {
    Log "KRYTYCZNY BLAD: Nie znaleziono PowerShell 7: $($_.Exception.Message)"
    throw
}
------------------------------------------------------------
3. AKTUALIZACJA 7-ZIP PRZEZ WINGET - SYSTEM
------------------------------------------------------------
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
Log '7-ZIP: WinGet zakonczyl operacje.'
}
catch {
    Log "BLAD 7-ZIP: $($_.Exception.Message)"
}
------------------------------------------------------------
4. CHROME I EDGE - NATYWNE AKTUALIZATORY
------------------------------------------------------------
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
------------------------------------------------------------
5. ESET ENDPOINT SECURITY
------------------------------------------------------------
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
------------------------------------------------------------
6. ZADANIA UZYTKOWNIKOW - V2 POBIERANY Z GITHUB
------------------------------------------------------------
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
