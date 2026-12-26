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

function Install-ProvisionedPackageSafe {
    param(
        [string]$PackagePath,
        [string]$SkipLicensePath = $null
    )

    try {
        $params = @{
            Online      = $true
            PackagePath = $PackagePath
            ErrorAction = 'Stop'
        }
        if ($SkipLicensePath -and (Test-Path -LiteralPath $SkipLicensePath)) {
            $params['LicensePath'] = $SkipLicensePath
        }
        else {
            $params['SkipLicense'] = $true
        }

        Add-AppxProvisionedPackage @params | Out-Null
        return @{ Ok = $true; Method = 'Add-AppxProvisionedPackage' }
    }
    catch {
        $msg = $_.Exception.Message
        $dismArgs = @('/Online', '/Add-ProvisionedAppxPackage', "/PackagePath:$PackagePath")
        if ($SkipLicensePath -and (Test-Path -LiteralPath $SkipLicensePath)) {
            $dismArgs += "/LicensePath:$SkipLicensePath"
        }
        else {
            $dismArgs += '/SkipLicense'
        }

        $dismOut = & dism.exe @dismArgs 2>&1
        $code = $LASTEXITCODE
        if ($code -eq 0) {
            return @{ Ok = $true; Method = 'DISM' }
        }
        return @{ Ok = $false; Method = 'DISM'; Code = $code; Error = "$msg | DISM: $(($dismOut | Select-Object -Last 2) -join ' ')" }
    }
}

function Repair-WingetFromGitHub {
    Write-Log 'START naprawy winget przez GitHub releases (tryb ProvisionedPackage dla SYSTEM)...'
    New-Item -Path $WorkDir -ItemType Directory -Force | Out-Null

    try {
        $headers = @{ 'User-Agent' = 'ESET-Winget-Updater' }
        $release = Invoke-RestMethod -Uri 'https://api.github.com/repos/microsoft/winget-cli/releases/latest' -Headers $headers -TimeoutSec 60

        $depsAsset = $release.assets | Where-Object { $_.name -like '*Dependencies.zip' } | Select-Object -First 1
        $msixAsset = $release.assets | Where-Object { $_.name -like '*.msixbundle' } | Select-Object -First 1

        $depsDir = Join-Path $WorkDir 'deps'
        if ($depsAsset) {
            $depsZip = Join-Path $WorkDir 'Dependencies.zip'
            Invoke-WebRequest -Uri $depsAsset.browser_download_url -OutFile $depsZip -UseBasicParsing -TimeoutSec 180
            if (Test-Path -LiteralPath $depsDir) { Remove-Item -LiteralPath $depsDir -Recurse -Force }
            Expand-Archive -LiteralPath $depsZip -DestinationPath $depsDir -Force

            $x64Deps = Get-ChildItem -Path $depsDir -Recurse -Include '*.appx', '*.msix' |
                Where-Object { $_.FullName -match '\\x64\\' -or $_.Name -match '_x64_' }

            foreach ($dep in $x64Deps) {
                $res = Install-ProvisionedPackageSafe -PackagePath $dep.FullName
                if ($res.Ok) {
                    Write-Log ("Zainstalowano zaleznosc ({0}): {1}" -f $res.Method, $dep.Name)
                }
                else {
                    Write-Log ("Pominieto zaleznosc {0}: {1}" -f $dep.Name, $res.Error)
                }
            }
        }

        if ($msixAsset) {
            $msixPath = Join-Path $WorkDir $msixAsset.name
            Invoke-WebRequest -Uri $msixAsset.browser_download_url -OutFile $msixPath -UseBasicParsing -TimeoutSec 180

            $licFile = Get-ChildItem -Path $WorkDir -Filter '*.xml' -ErrorAction SilentlyContinue | Select-Object -First 1
            $res = Install-ProvisionedPackageSafe -PackagePath $msixPath -SkipLicensePath ($licFile.FullName)
            if ($res.Ok) {
                Write-Log ("Zainstalowano DesktopAppInstaller ({0})" -f $res.Method)
            }
            else {
                Write-Log ("Blad DesktopAppInstaller: {0}" -f $res.Error)
            }
        }
    }
    catch {
        Write-Log ("Naprawa winget nieudana: {0}" -f $_.Exception.Message)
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

function Invoke-FileDownloadSafe {
    param(
        [string]$Uri,
        [string]$OutFile
    )

    try {
        Invoke-WebRequest -Uri $Uri -OutFile $OutFile -UseBasicParsing -TimeoutSec 180
        return @{ Ok = $true }
    }
    catch {
        $msg = $_.Exception.Message
        $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
        if ($curl) {
            & $curl.Source -fsSL --max-time 180 -o $OutFile $Uri 2>&1 | Out-Null
            if ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $OutFile)) {
                return @{ Ok = $true; Method = 'curl' }
            }
        }
        return @{ Ok = $false; Error = $msg }
    }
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

        if ($app.Name -like '7-Zip*') {
            $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/ip7z/7zip/releases/latest' -Headers @{ 'User-Agent' = 'ESET-Updater' } -TimeoutSec 60
            $asset = $rel.assets | Where-Object { $_.name -match '-x64\.exe$' } | Select-Object -First 1
            if ($asset) {
                $exe = Join-Path $WorkDir $asset.name
                $dl = Invoke-FileDownloadSafe -Uri $asset.browser_download_url -OutFile $exe
                if ($dl.Ok) {
                    $p = Start-Process -FilePath $exe -ArgumentList '/S' -Wait -PassThru
                    Write-Log ("Fallback 7-Zip ExitCode={0}" -f $p.ExitCode)
                }
                else {
                    Write-Log ("Fallback 7-Zip pobieranie blad: {0}" -f $dl.Error)
                }
            }
        }
        elseif ($app.Name -like 'Google Chrome*') {
            $url = 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi'
            $msi = Join-Path $WorkDir 'ChromeEnterprise64.msi'
            $dl = Invoke-FileDownloadSafe -Uri $url -OutFile $msi
            if ($dl.Ok) {
                $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList @('/i', $msi, '/qn', '/norestart') -Wait -PassThru
                Write-Log ("Fallback Google Chrome MSI ExitCode={0}" -f $p.ExitCode)
            }
            else {
                Write-Log ("Fallback Google Chrome pobieranie blad: {0}" -f $dl.Error)
            }
        }
        elseif ($app.Name -like 'Microsoft Edge*') {
            $url = 'https://go.microsoft.com/fwlink/?linkid=2093504'
            $msi = Join-Path $WorkDir 'MicrosoftEdgeEnterpriseX64.msi'
            $dl = Invoke-FileDownloadSafe -Uri $url -OutFile $msi
            if ($dl.Ok) {
                $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList @('/i', $msi, '/qn', '/norestart') -Wait -PassThru
                Write-Log ("Fallback Microsoft Edge MSI ExitCode={0}" -f $p.ExitCode)
            }
            else {
                Write-Log ("Fallback Microsoft Edge pobieranie blad: {0}" -f $dl.Error)
            }
        }
        elseif ($app.Name -like 'PowerShell 7*') {
            $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/PowerShell/PowerShell/releases/latest' -Headers @{ 'User-Agent' = 'ESET-Updater' } -TimeoutSec 60
            $asset = $rel.assets | Where-Object { $_.name -match 'win-x64\.msi$' } | Select-Object -First 1
            if ($asset) {
                $msi = Join-Path $WorkDir $asset.name
                $dl = Invoke-FileDownloadSafe -Uri $asset.browser_download_url -OutFile $msi
                if ($dl.Ok) {
                    $p = Start-Process -FilePath 'msiexec.exe' -ArgumentList @('/qn', '/norestart', 'ADD_EXPLORER_CONTEXT_MENU_OPENPOWERSHELL=1', 'ENABLE_PSREMOTING=1', 'REGISTER_MANIFEST=1', '/i', $msi) -Wait -PassThru
                    Write-Log ("Fallback PowerShell 7 MSI ExitCode={0}" -f $p.ExitCode)
                }
                else {
                    Write-Log ("Fallback PowerShell 7 pobieranie blad: {0}" -f $dl.Error)
                }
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
        $null = & $workingWinget upgrade --all --include-unknown --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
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
