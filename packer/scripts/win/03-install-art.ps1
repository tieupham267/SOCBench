# Bước 3: Cài Atomic Red Team framework + Invoke-AtomicTest
# Reference: https://github.com/redcanaryco/invoke-atomicredteam

$ErrorActionPreference = "Stop"

# Cài module Invoke-AtomicRedTeam
Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force
Set-PSRepository -Name PSGallery -InstallationPolicy Trusted

IEX (IWR 'https://raw.githubusercontent.com/redcanaryco/invoke-atomicredteam/master/install-atomicredteam.ps1' -UseBasicParsing)
Install-AtomicRedTeam -getAtomics -Force

# Persist module path cho Ansible session sau
$profileScript = @'
Import-Module "C:\AtomicRedTeam\invoke-atomicredteam\Invoke-AtomicRedTeam.psd1" -Force
$env:PathToAtomicsFolder = "C:\AtomicRedTeam\atomics"
'@

$profileDir = "$env:WINDIR\System32\WindowsPowerShell\v1.0"
Set-Content -Path "$profileDir\profile.ps1" -Value $profileScript

Write-Host "03-install-art done"
