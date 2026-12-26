#Requires -Version 7.0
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

function Repair-WingetFromGitHub {
    Write-Log 'START naprawy winget przez GitHub releases (z pominieciem blokowanego vc_redist)...'
    New-Item -Path $WorkDir -ItemType Directory -Force | Out-Null

    try {
        $headers = @{ 'User-Agent' = 'ESET-Winget-Updater' }
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/microsoft/winget-cli/releases/latest' -Headers $headers -TimeoutSec 60

        $depsAsset = $release.assets | Where-Object { $_.name -like '*Dependencies.zip' } | Select-Object -First 1
        $msixAsset = $release.assets | Where-Object { $_.name -like '*.msixbundle' } | Select-Object -First 1

        if ($depsAsset) {
            $depsZip = Join-Path $WorkDir 'Dependencies.zip'
            $depsDir = Join-Path $WorkDir 'deps'
            Invoke-WebRequest -Uri $depsAsset.browser_download_url -OutFile $depsZip -UseBasicParsing -TimeoutSec 180
            if (Test-Path -LiteralPath $depsDir) { Remove-Item -LiteralPath $depsDir -Recurse -Force }
            Expand-Archive -LiteralPath $depsZip -DestinationPath $depsDir -Force

            $x64Deps = Get-ChildItem -Path $depsDir -Recurse -Include '*.appx', '*.msix' |
                Where-Object { $_.FullName -match '\\x64\\' -or $_.Name -match '_x64_' }
            foreach ($dep in $x64Deps) {
                try {
                    Add-AppxPackage -Path $dep.FullName -ErrorAction Stop
                    Write-Log ("Zainstalowano zaleznosc: {0}" -f $dep.Name)
                } catch {
                    Write-Log ("Pominieto zaleznosc {0}: {1}" -f $dep.Name, $_.Exception.Message)
                }
            }
        }

        if ($msixAsset) {
            $msixPath = Join-Path $WorkDir $msixAsset.name
            Invoke-WebRequest -Uri $msixAsset.browser_download_url -OutFile $msixPath -UseBasicParsing -TimeoutSec 180
            try {
                Add-AppxProvisionedPackage -Online -PackagePath $msixPath -SkipLicense -ErrorAction Stop | Out-Null
                Write-Log 'Add-AppxProvisionedPackage OK.'
            } catch {
                Write-Log ("Add-AppxProvisionedPackage info: {0}" -f $_.Exception.Message)
            }
            try {
                Add-AppxPackage -Path $msixPath -ForceUpdateFromAnyVersion -ErrorAction Stop
                Write-Log 'Add-AppxPackage OK.'
            } catch {
                Write-Log ("Add-AppxPackage info: {0}" -f $_.Exception.Message)
            }
        }
    }
    catch {
        Write-Log ("Naprawa winget nieudana (prawdopodobnie blokada ESET/proxy): {0}" -f $_.Exception.Message)
    }
    finally {
        Remove-Item -LiteralPath $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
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
                    Name    = $_.DisplayName.Trim()
                    Version = $_.DisplayVersion
                }
            }
    }
    return $apps | Sort-Object Name -Unique
}

function Invoke-FallbackUpdates {
    param([array]$Apps)

    Write-Log 'START fallbacku aktualizacji bez winget (dla wykrytych aplikacji poza ESET)...'
    New-Item -Path $WorkDir -ItemType Directory -Force | Out-Null

    foreach ($app in $Apps) {
        if ($app.Name -match '^ESET\s') {
            Write-Log ("Pominieto komponent ESET: {0}" -f $app.Name)
            continue
        }

        if ($app.Name -like 'Google Chrome*') {
            try {
                $url = 'https://dl.google.com/dl/chrome/install/googlechrom EnterpriseStandaloneEnterprise64.msi' -replace ' ', ''
                $msi = Join-Path $WorkDir 'ChromeEnterprise64.msi'
                Invoke-WebRequest -Uri $url -OutFile $msi -UseBasicParsing -TimeoutSec 180
                $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/i `"$msi`" /qn /norestart" -Wait -PassThru
                Write-Log ("Fallback Google Chrome MSI ExitCode={0}" -f $p.ExitCode)
            } catch {
                Write-Log ("Fallback Google Chrome blad: {0}" -f $_.Exception.Message)
            }
        }
        elseif ($app.Name -like 'Microsoft Edge*') {
            try {
                $url = 'https://go.microsoft.com/fwlink/?linkid=2093504'
                $msi = Join-Path $WorkDir 'MicrosoftEdgeEnterpriseX64.msi'
                Invoke-WebRequest -Uri $url -OutFile $msi -UseBasicParsing -TimeoutSec 180
                $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/i `"$msi`" /qn /norestart" -Wait -PassThru
                Write-Log ("Fallback Microsoft Edge MSI ExitCode={0}" -f $p.ExitCode)
            } catch {
                Write-Log ("Fallback Microsoft Edge blad: {0}" -f $_.Exception.Message)
            }
        }
        elseif ($app.Name -like '7-Zip*') {
            try {
                $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/ip7z/7zip/releases/latest' -Headers @{ 'User-Agent' = 'ESET-Updater' } -TimeoutSec 60
                $asset = $rel.assets | Where-Object { $_.name -match '-x64\.exe$' } | Select-Object -First 1
                if ($asset) {
                    $exe = Join-Path $WorkDir $asset.name
                    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $exe -UseBasicParsing -TimeoutSec 180
                    $p = Start-Process -FilePath $exe -ArgumentList '/S' -Wait -PassThru
                    Write-Log ("Fallback 7-Zip ExitCode={0}" -f $p.ExitCode)
                }
            } catch {
                Write-Log ("Fallback 7-Zip blad: {0}" -f $_.Exception.Message)
            }
        }
        elseif ($app.Name -like 'PowerShell 7*') {
            try {
                $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/PowerShell/PowerShell/releases/latest' -Headers @{ 'User-Agent' = 'ESET-Updater' } -TimeoutSec 60
                $asset = $rel.assets | Where-Object { $_.name -match 'win-x64\.msi$' } | Select-Object -First 1
                if ($asset) {
                    $msi = Join-Path $WorkDir $asset.name
                    Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $msi -UseBasicParsing -TimeoutSec 180
                    $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList "/i `"$msi`" /qn /norestart" -Wait -PassThru
                    Write-Log ("Fallback PowerShell 7 ExitCode={0}" -f $p.ExitCode)
                }
            } catch {
                Write-Log ("Fallback PowerShell 7 blad: {0}" -f $_.Exception.Message)
            }
        }
    }

    Remove-Item -LiteralPath $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
}

try {
    Write-Log "Start na host=$($env:COMPUTERNAME), user=$([System.Security.Principal.WindowsIdentity]::GetCurrent().Name)"
    $installedApps = Get-InstalledAppsFromRegistry
    Write-Log ("Wykryto aplikacji w rejestrze (HKLM 32/64): {0}" -f $installedApps.Count)
    foreach ($a in $installedApps) {
        Write-Log ("  [APP] {0} | {1}" -f $a.Name, $a.Version)
    }

    $workingWinget = $null
    foreach ($cand in (Find-WingetCandidates)) {
        $chk = Test-WingetHealthy -ExePath $cand
        Write-Log ("Test winget [{0}]: ExitCode={1} Ok={2}" -f $cand, $chk.Code, $chk.Ok)
        if ($chk.Ok) { $workingWinget = $cand; break }
    }

    if (-not $workingWinget) {
        Repair-WingetFromGitHub
        foreach ($cand in (Find-WingetCandidates)) {
            $chk = Test-WingetHealthy -ExePath $cand
            Write-Log ("Ponowny test winget [{0}]: ExitCode={1} Ok={2}" -f $cand, $chk.Code, $chk.Ok)
            if ($chk.Ok) { $workingWinget = $cand; break }
        }
    }

    if ($workingWinget) {
        & $workingWinget source update --disable-interactivity 2>&1 | Out-Null
        $outAll = & $workingWinget upgrade --all --include-unknown --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
        Write-Log ("winget upgrade --all ExitCode={0}" -f $LASTEXITCODE)
    }
    else {
        Write-Log 'winget niedostepny (0xC0000135) - uruchamiam fallback dla wykrytych aplikacji.'
        Invoke-FallbackUpdates -Apps $installedApps
    }

    exit 0
}
catch {
    Write-Log ("KRYTYCZNY BLAD v3: {0}" -f $_.Exception.Message)
    exit 1
}
