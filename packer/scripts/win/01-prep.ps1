# Bước 1: Prep host trước khi cài tool
# Tắt Defender real-time, set timezone, bật .NET cũ nếu cần

Set-MpPreference -DisableRealtimeMonitoring $true -ErrorAction SilentlyContinue
Set-MpPreference -DisableScriptScanning $true -ErrorAction SilentlyContinue

Set-TimeZone -Name "UTC"

# Bật legacy .NET 3.5 cho 1 số tool ART
Enable-WindowsOptionalFeature -Online -FeatureName NetFx3 -All -ErrorAction SilentlyContinue

# Mục Lab folder
New-Item -ItemType Directory -Path "C:\Lab" -Force | Out-Null

Write-Host "01-prep done"
