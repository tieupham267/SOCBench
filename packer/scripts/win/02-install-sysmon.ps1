# Bước 2: Cài Sysmon với olafhartong's sysmon-modular config
# Sysmon được Wazuh agent forward về manager qua channel Microsoft-Windows-Sysmon/Operational

$ErrorActionPreference = "Stop"

$sysmonZip = "C:\Lab\Sysmon.zip"
$sysmonDir = "C:\Lab\Sysmon"
$configUrl = "https://raw.githubusercontent.com/olafhartong/sysmon-modular/master/sysmonconfig.xml"

Invoke-WebRequest -Uri "https://download.sysinternals.com/files/Sysmon.zip" -OutFile $sysmonZip
Expand-Archive -Path $sysmonZip -DestinationPath $sysmonDir -Force

Invoke-WebRequest -Uri $configUrl -OutFile "$sysmonDir\sysmonconfig.xml"

& "$sysmonDir\Sysmon64.exe" -accepteula -i "$sysmonDir\sysmonconfig.xml"

# Verify
$sv = Get-Service Sysmon64 -ErrorAction SilentlyContinue
if (-not $sv -or $sv.Status -ne 'Running') {
    Write-Error "Sysmon service không chạy"
    exit 1
}

Write-Host "02-install-sysmon done"
