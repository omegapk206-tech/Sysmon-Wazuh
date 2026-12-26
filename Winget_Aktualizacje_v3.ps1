#Requires -Version 7.0
<#
.SYNOPSIS
    Automatyczna aktualizacja aplikacji w Windows 11 z poziomu NT AUTHORITY\SYSTEM (ESET PROTECT).
.DESCRIPTION
    1. Odnajduje najnowszy winget.exe w kontekscie SYSTEM (WindowsApps).
    2. Aktualizuje zrodla winget.
    3. Aktualizuje kluczowe aplikacje (Chrome, Edge, 7-Zip, Firefox itp.) w trybie machine/silent.
    4. Uruchamia zbiorcze winget upgrade --all --include-unknown dla pozostalych wykrytych pakietow.
    5. Loguje inwentaryzacje rejestru Uninstall (64-bit / 32-bit) dla pelnej diagnostyki.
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

function Resolve-WingetPath {
    $cmd = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($cmd -and (Test-Path -LiteralPath $cmd.Source)) {
        return $cmd.Source
    }

    $windowsApps = 'C:\Program Files\WindowsApps'
    if (Test-Path -LiteralPath $windowsApps) {
        $candidates = Get-ChildItem -Path $windowsApps -Filter 'winget.exe' -Recurse -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending
        if ($candidates) {
            return $candidates[0].FullName
        }
    }

    return $null
}

function Invoke-WingetUpgrade {
    param(
        [string]$WingetExe,
        [string]$PackageId,
        [string]$Scope = 'machine'
    )

    Write-Log "Proba aktualizacji: $PackageId (scope=$Scope)"
    $argsList = @(
        'upgrade',
        '--id', $PackageId,
        '--exact',
        '--silent',
        '--accept-package-agreements',
        '--accept-source-agreements',
        '--disable-interactivity'
    )
    if ($Scope) {
        $argsList += @('--scope', $Scope)
    }

    $output = & $WingetExe @argsList 2>&1
    $code = $LASTEXITCODE
    Write-Log "Wynik $PackageId (scope=$Scope): ExitCode=$code"

    if ($code -ne 0) {
        $tail = ($output | Select-Object -Last 3) -join ' | '
        if ($tail) { Write-Log "  Szczegoly: $tail" }
    }

    return $code
}

try {
    Write-Log "Start na host=$($env:COMPUTERNAME), user=$([System.Security.Principal.WindowsIdentity]::GetCurrent().Name)"

    $WingetExe = Resolve-WingetPath
    if (-not $WingetExe) {
        Write-Log 'BLAD KRYTYCZNY: Nie znaleziono winget.exe w PATH ani w WindowsApps.'
        exit 2
    }
    Write-Log "Uzywam winget.exe: $WingetExe"

    # Wymuszenie UTF-8 w wyjsciu konsoli
    try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

    # 1. Aktualizacja zrodel winget
    Write-Log 'Aktualizacja zrodel winget...'
    & $WingetExe source update --disable-interactivity 2>&1 | Out-Null
    Write-Log "Zrodla zaktualizowane (ExitCode=$LASTEXITCODE)"

    # 2. Lista dostepnych aktualizacji przed operacja (w tym Unknown)
    Write-Log 'Sprawdzanie listy aktualizacji (--include-unknown)...'
    $upgradeBefore = & $WingetExe upgrade --include-unknown --accept-source-agreements --disable-interactivity 2>&1
    $beforeLines = $upgradeBefore | Where-Object { $_ -and $_ -notmatch '^[\s\-]+$' }
    Write-Log ("Wykryte linie przed aktualizacja: {0}" -f ($beforeLines | Measure-Object).Count)
    foreach ($ln in ($beforeLines | Select-Object -First 40)) {
        Write-Log "  [BEFORE] $ln"
    }

    # 3. Kluczowe pakiety (czesto pomijane bez jawnego --scope machine)
    $priorityPackages = @(
        @{ Id = 'Google.Chrome';              Scope = 'machine' },
        @{ Id = 'Microsoft.Edge';             Scope = 'machine' },
        @{ Id = '7zip.7zip';                  Scope = 'machine' },
        @{ Id = 'Mozilla.Firefox';            Scope = 'machine' },
        @{ Id = 'Adobe.Acrobat.Reader.64-bit';Scope = 'machine' },
        @{ Id = 'Notepad++.Notepad++';        Scope = 'machine' }
    )

    foreach ($pkg in $priorityPackages) {
        $code = Invoke-WingetUpgrade -WingetExe $WingetExe -PackageId $pkg.Id -Scope $pkg.Scope
        # Jesli --scope machine nie dopasowal pakietu, sprobuj bez jawnego scope
        if ($code -ne 0) {
            $null = Invoke-WingetUpgrade -WingetExe $WingetExe -PackageId $pkg.Id -Scope ''
        }
    }

    # 4. Aktualizacja zbiorcza wszystkich pozostalych aplikacji wykrytych przez winget
    Write-Log 'Uruchamianie zbiorczego winget upgrade --all --include-unknown...'
    $allOut = & $WingetExe upgrade --all --include-unknown --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1
    $allCode = $LASTEXITCODE
    Write-Log "Zbiorcze upgrade zakonczone (ExitCode=$allCode)"
    foreach ($ln in ($allOut | Where-Object { $_ } | Select-Object -Last 25)) {
        Write-Log "  [ALL] $ln"
    }

    # 5. Audyt aplikacji z rejestru Uninstall (wykrywa rowniez programy spoza winget)
    $regPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $installed = foreach ($path in $regPaths) {
        Get-ItemProperty -Path $path -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -and $_.DisplayVersion } |
            Select-Object DisplayName, DisplayVersion, Publisher
    }
    $uniqueInstalled = $installed | Sort-Object DisplayName -Unique
    Write-Log ("Inwentaryzacja rejestru HKLM: znaleziono {0} aplikacji z wersja." -f $uniqueInstalled.Count)

    # 6. Stan po aktualizacji
    Write-Log 'Sprawdzanie pozostalych aktualizacji po operacji...'
    $upgradeAfter = & $WingetExe upgrade --include-unknown --accept-source-agreements --disable-interactivity 2>&1
    $afterLines = $upgradeAfter | Where-Object { $_ -and $_ -notmatch '^[\s\-]+$' }
    foreach ($ln in ($afterLines | Select-Object -First 30)) {
        Write-Log "  [AFTER] $ln"
    }

    Write-Log 'Zakonczono Winget_Aktualizacje_v3 pomyslnie.'
    exit 0
}
catch {
    Write-Log ("KRYTYCZNY BLAD v3: {0}" -f $_.Exception.Message)
    exit 1
}
