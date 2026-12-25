
# ============================================================
# MOTOHOUSE - AUTOMATYCZNE AKTUALIZACJE APLIKACJI v3
# Uruchamianie: SYSTEM przez ESET PROTECT
# Wymagany: PowerShell 7 x64
# ============================================================

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$Dir = 'C:\!APP'
$Log = Join-Path $Dir 'Likwidacja_Podatnosci.txt'
$Pwsh = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
$UserScriptUrl = 'https://raw.githubusercontent.com/omegapk206-tech/Sysmon-Wazuh/main/Winget_Aktualizacje_v2.ps1'

New-Item -Path $Dir -ItemType Directory -Force | Out-Null
if (-not (Test-Path -LiteralPath $Log)) {
    New-Item -Path $Log -ItemType File -Force | Out-Null
}

function Log {
    param([Parameter(Mandatory)][string]$Message)
    Add-Content -LiteralPath $Log -Encoding UTF8 -Value (
        '{0} | SYSTEM | {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    )
}

function Get-UninstallEntries {
    $paths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($path in $paths) {
        Get-ItemProperty -Path $path -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName }
    }
}

function Get-ChromeInstallations {
    $found = @()
