# Bước 4: Cleanup trước khi convert thành template

$ErrorActionPreference = "SilentlyContinue"

# Clear Event Log
wevtutil.exe el | ForEach-Object { wevtutil.exe cl "$_" }

# Clear temp
Remove-Item -Recurse -Force "$env:TEMP\*"
Remove-Item -Recurse -Force "C:\Windows\Temp\*"

# Sysprep generalize để boot lần sau gen lại SID/hostname
# Có thể skip nếu không cần (Terraform set hostname qua post-deploy script)
# & "$env:WINDIR\System32\Sysprep\sysprep.exe" /generalize /oobe /shutdown /unattend:"C:\Lab\unattend-sysprep.xml"

Write-Host "04-cleanup done"
