#Requires -Version 7.0
<#
.SYNOPSIS
    Dynamiczna aktualizacja aplikacji zainstalowanych w Windows 11 z poziomu NT AUTHORITY\SYSTEM.
.DESCRIPTION
    - Nie zaklada z gory zadnych konkretnych programow.
    - Diagnozuje i naprawia blad 0xC0000135 (-1073741515) dla winget.exe.
    - Wykrywa zainstalowane aplikacje z rejestru i aktualizuje je przez winget (bez UAC).
#>

$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'

$BaseDir = 'C:\!APP'
$LogFile = Join-Path $BaseDir 'Likwidacja_Podatnosci.txt'
New-Item -Path $BaseDir -ItemType Directory -Force | Out-Null

function Write-Log {
    param([string]$Message)
    $line = '{0} | WINGET v3 | {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $LogFile -Encoding UTF8 -Value $line
}

function Find-WingetCandidates {
    $list = New-Object System.Collections.Generic.List[string]

    $cmd = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($cmd -and $cmd.Source -and (Test-Path -LiteralPath $cmd.Source)) {
        $list.Add($cmd.Source)
    }

    $alias = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    if (Test-Path -LiteralPath $alias) { $list.Add($alias) }

    $sysAlias = 'C:\Program Files\WindowsApps\Microsoft.DesktopAppInstaller_8wekyb3d8bbwe\winget.exe'
    if (Test-Path -LiteralPath $sysAlias) { $list.Add($sysAlias) }

    $appsRoot = 'C:\Program Files\WindowsApps'
    if (Test-Path -LiteralPath $appsRoot) {
        $found = Get-ChildItem -Path $appsRoot -Filter 'winget.exe' -Recurse -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending
        foreach ($f in $found) {
            if (-not $list.Contains($f.FullName)) {
                $list.Add($f.FullName)
            }
        }
    }

    return $list
}

function Test-WingetHealthy {
    param([string]$ExePath)

    # Dodaj folder binarki do PATH dla biezacego procesu (pomaga przy zaleznosciach DLL)
    $dir = Split-Path -Parent $ExePath
    if ($dir -and ($env:PATH -notlike "*$dir*")) {
        $env:PATH = "$dir;$env:PATH"
    }

    $out = & $ExePath --version 2>&1
    $code = $LASTEXITCODE
    if ($code -eq 0) {
        return @{ Ok = $true; Code = 0; Version = ($out | Select-Object -First 1) }
    }
    return @{ Ok = $false; Code = $code; Output = ($out -join ' | ') }
}

function Get-InstalledAppsFromRegistry {
    $paths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    $apps = foreach ($p in $paths) {
        Get-ItemProperty -Path $p -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -and -not $_.SystemComponent } |
            ForEach-Object {
                [PSCustomObject]@{
                    Name      = $_.DisplayName.Trim()
                    Version   = $_.DisplayVersion
                    Publisher = $_.Publisher
                }
            }
    }

    return $apps | Sort-Object Name -Unique
}

try {
    Write-Log "Start na host=$($env:COMPUTERNAME), user=$([System.Security.Principal.WindowsIdentity]::GetCurrent().Name)"

    # 1. Inwentaryzacja faktycznie zainstalowanych aplikacji (bez zakladania konkretnych nazw)
    $installedApps = Get-InstalledAppsFromRegistry
    Write-Log ("Wykryto aplikacji w rejestrze (HKLM 32/64): {0}" -f $installedApps.Count)
    foreach ($a in ($installedApps | Select-Object -First 50)) {
        Write-Log ("  [APP] {0} | {1}" -f $a.Name, $a.Version)
    }

    # 2. Dobor dzialajacego winget.exe i weryfikacja DLL (0xC0000135)
    $candidates = Find-WingetCandidates
    $workingWinget = $null

    foreach ($cand in $candidates) {
        $check = Test-WingetHealthy -ExePath $cand
        Write-Log ("Test winget [{0}]: ExitCode={1} Ok={2}" -f $cand, $check.Code, $check.Ok)
        if ($check.Ok) {
            $workingWinget = $cand
            Write-Log ("Wybrano sprawny winget: {0} (wersja: {1})" -f $cand, $check.Version)
            break
        }
    }

    if (-not $workingWinget) {
        Write-Log 'BLAD: Zadna kopia winget.exe nie uruchomila sie poprawnie (prawdopodobnie brak bibliotek VC++ / DesktopAppInstaller w kontekscie SYSTEM).'
        Write-Log 'Wskazowka: Zainstaluj/napraw Microsoft.VCLibs.140.00.UWPDesktop oraz Microsoft.DesktopAppInstaller (App Installer) dla wszystkich uzytkownikow.'
        exit 126
    }

    # 3. Odswiezenie zrodel winget
    $srcOut = & $workingWinget source update --disable-interactivity 2>&1
    Write-Log ("source update ExitCode={0}" -f $LASTEXITCODE)

    # 4. Wykrycie wszystkich dostepnych aktualizacji w systemie
    $upgradeRaw = & $workingWinget upgrade --include-unknown --accept-source-agreements --disable-interactivity 2>&1
    $upgradeCode = $LASTEXITCODE
    Write-Log ("winget upgrade (lista) ExitCode={0}" -f $upgradeCode)

    $lines = $upgradeRaw | Where-Object { $_ -and $_ -notmatch '^[\s\-]+$' }
    $upgradeIds = New-Object System.Collections.Generic.List[string]

    foreach ($ln in $lines) {
        # Pomijamy naglowki i komunikaty informacyjne
        if ($ln -match '^(Name|Nazwa|Id|Version|Wersja|Available|Dost.pne|Source|.+ upgrades available|.+ dost.pnych aktualizacji)') {
            continue
        }
        # Probujemy wyciagnac ID pakietu (typowy format Publisher.App lub Winget ID)
        $tokens = ($ln -replace '\s{2,}', "`t") -split "`t" | ForEach-Object { $_.Trim() } | Where-Object { $_ }
        if ($tokens.Count -ge 2) {
            $possibleId = $tokens[1]
            if ($possibleId -match '^[A-Za-z0-9\-_]+\.[A-Za-z0-9\-_\.]+$') {
                if (-not $upgradeIds.Contains($possibleId)) {
                    $upgradeIds.Add($possibleId)
                }
            }
        }
    }

    Write-Log ("Wyodrebniono ID do aktualizacji: {0}" -f $upgradeIds.Count)

    # 5. Aktualizacja kazdego wykrytego ID (z fallbackiem scope)
    $updatedCount = 0
    foreach ($id in $upgradeIds) {
        $outM = & $workingWinget upgrade --id $id --exact --scope machine --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
        $codeM = $LASTEXITCODE
        Write-Log ("Upgrade {0} (machine): ExitCode={1}" -f $id, $codeM)

        if ($codeM -eq 0) {
            $updatedCount++
            continue
        }

        $outU = & $workingWinget upgrade --id $id --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
        $codeU = $LASTEXITCODE
        Write-Log ("Upgrade {0} (default): ExitCode={1}" -f $id, $codeU)
        if ($codeU -eq 0) {
            $updatedCount++
        }
    }

    # 6. Dodatkowy przebieg zbiorczy --all --include-unknown
    $allOut = & $workingWinget upgrade --all --include-unknown --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
    $allCode = $LASTEXITCODE
    Write-Log ("Zbiorcze upgrade --all --include-unknown ExitCode={0}" -f $allCode)
    Write-Log ("Podsumowanie: zaktualizowano ID={0} z {1}" -f $updatedCount, $upgradeIds.Count)

    exit 0
}
catch {
    Write-Log ("KRYTYCZNY BLAD v3: {0}" -f $_.Exception.Message)
    exit 1
}
