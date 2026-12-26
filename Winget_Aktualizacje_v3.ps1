#Requires -Version 7.0
<#
.SYNOPSIS
    Samonaprawiajacy sie skrypt aktualizacji aplikacji (Windows 11, NT AUTHORITY\SYSTEM, ESET PROTECT).
.DESCRIPTION
    1. Inwentaryzuje aplikacje z rejestru HKLM (32/64-bit).
    2. Testuje winget.exe; przy bledzie 0xC0000135 (-1073741515) sam instaluje zaleznosci (VC++ Redist + winget-cli dependencies + DesktopAppInstaller).
    3. Dynamicznie wykrywa i aktualizuje wszystkie aplikacje z poziomu SYSTEM (bez UAC).
#>

$ErrorActionPreference = 'Continue'
$ProgressPreference    = 'SilentlyContinue'

$BaseDir = 'C:\!APP'
$WorkDir = Join-Path $BaseDir 'winget_repair'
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

function Repair-WingetDependencies {
    Write-Log 'START automatycznej naprawy srodowiska winget (0xC0000135)...'
    New-Item -Path $WorkDir -ItemType Directory -Force | Out-Null

    try {
        # 1. Visual C++ Redistributable x64 (czesto brakuje MSVCP140/VCRUNTIME140 w kontekscie SYSTEM)
        $vcUrl = 'https://aka.ms/vs/17/release/vc_redist.x64.exe'
        $vcExe = Join-Path $WorkDir 'vc_redist.x64.exe'
        Write-Log 'Pobieranie vc_redist.x64.exe...'
        Invoke-WebRequest -Uri $vcUrl -OutFile $vcExe -UseBasicParsing -TimeoutSec 120
        $vcProc = Start-Process -FilePath $vcExe -ArgumentList '/install', '/quiet', '/norestart' -Wait -PassThru
        Write-Log ("Zainstalowano vc_redist.x64.exe (ExitCode={0})" -f $vcProc.ExitCode)

        # 2. Najnowszy release microsoft/winget-cli (paczki msixbundle + DesktopAppInstaller_Dependencies.zip)
        Write-Log 'Pobieranie informacji o najnowszym winget-cli z GitHub API...'
        $headers = @{ 'User-Agent' = 'ESET-Winget-Updater' }
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/microsoft/winget-cli/releases/latest' -Headers $headers -TimeoutSec 60

        $msixAsset = $release.assets | Where-Object { $_.name -like '*.msixbundle' } | Select-Object -First 1
        $depsAsset = $release.assets | Where-Object { $_.name -like '*Dependencies.zip' } | Select-Object -First 1

        if ($depsAsset) {
            $depsZip = Join-Path $WorkDir 'Dependencies.zip'
            $depsDir = Join-Path $WorkDir 'deps'
            Write-Log ("Pobieranie {0}..." -f $depsAsset.name)
            Invoke-WebRequest -Uri $depsAsset.browser_download_url -OutFile $depsZip -UseBasicParsing -TimeoutSec 180
            if (Test-Path -LiteralPath $depsDir) { Remove-Item -LiteralPath $depsDir -Recurse -Force }
            Expand-Archive -LiteralPath $depsZip -DestinationPath $depsDir -Force

            # Instalacja wszystkich zaleznosci x64 (.appx / .msix)
            $x64Deps = Get-ChildItem -Path $depsDir -Recurse -Include '*.appx', '*.msix' |
                Where-Object { $_.FullName -match '\\x64\\' -or $_.Name -match '_x64_' }
            foreach ($dep in $x64Deps) {
                try {
                    Write-Log ("Instalacja zaleznosci: {0}" -f $dep.Name)
                    Add-AppxPackage -Path $dep.FullName -ErrorAction Stop
                } catch {
                    Write-Log ("  Uwaga przy {0}: {1}" -f $dep.Name, $_.Exception.Message)
                }
            }
        }

        if ($msixAsset) {
            $msixPath = Join-Path $WorkDir $msixAsset.name
            Write-Log ("Pobieranie {0}..." -f $msixAsset.name)
            Invoke-WebRequest -Uri $msixAsset.browser_download_url -OutFile $msixPath -UseBasicParsing -TimeoutSec 180

            try {
                Write-Log 'Proba Add-AppxProvisionedPackage dla DesktopAppInstaller...'
                Add-AppxProvisionedPackage -Online -PackagePath $msixPath -SkipLicense -ErrorAction Stop | Out-Null
                Write-Log 'Add-AppxProvisionedPackage zakonczone pomyslnie.'
            } catch {
                Write-Log ("Uwaga Add-AppxProvisionedPackage: {0}" -f $_.Exception.Message)
            }

            try {
                Write-Log 'Proba Add-AppxPackage dla DesktopAppInstaller...'
                Add-AppxPackage -Path $msixPath -ForceUpdateFromAnyVersion -ErrorAction Stop
                Write-Log 'Add-AppxPackage zakonczone pomyslnie.'
            } catch {
                Write-Log ("Uwaga Add-AppxPackage: {0}" -f $_.Exception.Message)
            }
        }

        # Sprzatanie po naprawie
        Remove-Item -LiteralPath $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Log 'KONIEC procedury naprawy winget.'
    }
    catch {
        Write-Log ("BLAD podczas naprawy winget: {0}" -f $_.Exception.Message)
    }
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

    # 1. Inwentaryzacja faktycznie zainstalowanych aplikacji
    $installedApps = Get-InstalledAppsFromRegistry
    Write-Log ("Wykryto aplikacji w rejestrze (HKLM 32/64): {0}" -f $installedApps.Count)
    foreach ($a in ($installedApps | Select-Object -First 50)) {
        Write-Log ("  [APP] {0} | {1}" -f $a.Name, $a.Version)
    }

    # 2. Sprawdzenie winget.exe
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

    # 3. Jesli winget nie dziala (np. -1073741515), wykonaj samonaprawe i sprawdz ponownie
    if (-not $workingWinget) {
        Repair-WingetDependencies
        $candidates = Find-WingetCandidates
        foreach ($cand in $candidates) {
            $check = Test-WingetHealthy -ExePath $cand
            Write-Log ("Ponowny test winget [{0}]: ExitCode={1} Ok={2}" -f $cand, $check.Code, $check.Ok)
            if ($check.Ok) {
                $workingWinget = $cand
                Write-Log ("Po naprawie wybrano sprawny winget: {0} (wersja: {1})" -f $cand, $check.Version)
                break
            }
        }
    }

    if (-not $workingWinget) {
        Write-Log 'BLAD KRYTYCZNY: Nawet po probie naprawy winget.exe nie uruchomil sie poprawnie.'
        exit 126
    }

    # 4. Odswiezenie zrodel winget
    $srcOut = & $workingWinget source update --disable-interactivity 2>&1
    Write-Log ("source update ExitCode={0}" -f $LASTEXITCODE)

    # 5. Wykrycie wszystkich dostepnych aktualizacji w systemie
    $upgradeRaw = & $workingWinget upgrade --include-unknown --accept-source-agreements --disable-interactivity 2>&1
    Write-Log ("winget upgrade (lista) ExitCode={0}" -f $LASTEXITCODE)

    $lines = $upgradeRaw | Where-Object { $_ -and $_ -notmatch '^[\s\-]+$' }
    $upgradeIds = New-Object System.Collections.Generic.List[string]

    foreach ($ln in $lines) {
        if ($ln -match '^(Name|Nazwa|Id|Version|Wersja|Available|Dost.pne|Source|.+ upgrades available|.+ dost.pnych aktualizacji)') {
            continue
        }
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

    # 6. Aktualizacja kazdego wykrytego ID
    $updatedCount = 0
    foreach ($id in $upgradeIds) {
        $null = & $workingWinget upgrade --id $id --exact --scope machine --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
        $codeM = $LASTEXITCODE
        Write-Log ("Upgrade {0} (machine): ExitCode={1}" -f $id, $codeM)

        if ($codeM -eq 0) {
            $updatedCount++
            continue
        }

        $null = & $workingWinget upgrade --id $id --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
        $codeU = $LASTEXITCODE
        Write-Log ("Upgrade {0} (default): ExitCode={1}" -f $id, $codeU)
        if ($codeU -eq 0) {
            $updatedCount++
        }
    }

    # 7. Zbiorczy przebieg --all --include-unknown
    $null = & $workingWinget upgrade --all --include-unknown --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
    Write-Log ("Zbiorcze upgrade --all --include-unknown ExitCode={0}" -f $LASTEXITCODE)
    Write-Log ("Podsumowanie: zaktualizowano ID={0} z {1}" -f $updatedCount, $upgradeIds.Count)

    exit 0
}
catch {
    Write-Log ("KRYTYCZNY BLAD v3: {0}" -f $_.Exception.Message)
    exit 1
}
