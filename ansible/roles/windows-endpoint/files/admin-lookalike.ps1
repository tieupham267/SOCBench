# C:\Lab\admin-lookalike.ps1
# Sinh FP look-alike — hoạt động admin hợp lệ nhưng giống TP
# Mỗi function được gọi từ orchestrator theo schedule

param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('encoded-ps','sched-task','run-key','defender-scan','reg-modify','user-create',
                 'wmi-query','bitsadmin-download','certutil-decode','rundll32-control-panel')]
    [string]$Type
)

switch ($Type) {

    'encoded-ps' {
        # FP look-alike T1059.001
        # Admin chạy encoded PS cho config script hợp lệ
        # ErrorAction/Progress = SilentlyContinue: ngăn child process leak plain-text
        # stderr (Get-Service "Cannot open SCM" warnings) khiến pywinrm fail CLIXML parse
        $cmd = @"
`$ErrorActionPreference = 'SilentlyContinue'
`$ProgressPreference   = 'SilentlyContinue'
Get-Service | Where-Object {`$_.Status -eq 'Running'} |
    Select-Object Name, DisplayName, Status |
    Export-Csv -Path C:\Lab\service-status.csv -NoTypeInformation
Write-Host "Service inventory completed"
"@
        $bytes = [System.Text.Encoding]::Unicode.GetBytes($cmd)
        $encoded = [Convert]::ToBase64String($bytes)
        powershell.exe -NoProfile -EncodedCommand $encoded 2>$null
    }

    'sched-task' {
        # FP look-alike T1053.005
        # Backup task hợp lệ cho IT operations
        schtasks /Create `
            /TN "BackupLogsDaily" `
            /TR "C:\Windows\System32\robocopy.exe C:\Windows\Logs C:\Lab\LogBackup /MIR /R:2" `
            /SC DAILY /ST 02:00 /RU SYSTEM /F | Out-Null

        Write-Host "Created legitimate backup scheduled task"
    }

    'run-key' {
        # FP look-alike T1547.001
        # Software install thêm Run key cho VPN tray (hợp lệ)
        $path = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run"
        New-ItemProperty -Path $path `
            -Name "CompanyVPNTray" `
            -Value "C:\Program Files\CompanyVPN\vpn-tray.exe --silent" `
            -PropertyType String -Force | Out-Null
        Write-Host "Added VPN tray to Run key"
    }

    'defender-scan' {
        # FP - Defender scan (touch nhiều file giống enumeration)
        Start-MpScan -ScanType QuickScan -EA SilentlyContinue
        Write-Host "Defender quick scan triggered"
    }

    'reg-modify' {
        # FP look-alike T1112
        # Admin tweak registry hợp lệ (e.g., disable telemetry)
        New-ItemProperty -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection" `
            -Name "AllowTelemetry" -Value 0 -PropertyType DWord -Force -EA SilentlyContinue | Out-Null
        Write-Host "Modified telemetry registry value"
    }

    'user-create' {
        # FP look-alike T1136.001
        # IT helpdesk tạo support account (có quy trình)
        $username = "svc-helpdesk-$(Get-Random -Max 999)"
        $pw = ConvertTo-SecureString "TempPass$(Get-Random)!" -AsPlainText -Force
        New-LocalUser -Name $username -Password $pw `
            -Description "IT helpdesk support (provisioned by automation)" `
            -EA SilentlyContinue | Out-Null
        Write-Host "Created helpdesk service account: $username"
    }

    'wmi-query' {
        # FP look-alike T1047
        # Admin/asset-mgmt query WMI cho inventory — read-only, KHÔNG execute
        # Pattern phân biệt với TP: wmic ... GET (vs CALL CREATE)
        wmic computersystem get model,name,manufacturer,domain /format:list | Out-Null
        wmic os get caption,version,buildnumber,osarchitecture /format:list | Out-Null
        wmic process get name,processid,parentprocessid /format:csv |
            Out-File C:\Lab\process-inventory.csv -Encoding ASCII
        Write-Host "WMI inventory snapshot taken"
    }

    'bitsadmin-download' {
        # FP look-alike T1197
        # Admin dùng BITS để pull file metadata từ Microsoft mirror (signed source)
        # Pattern phân biệt: target host = aka.ms / *.microsoft.com, file size nhỏ,
        # không spawn child process sau khi download
        $jobName = "VendorVersionCheck-$(Get-Random -Max 9999)"
        bitsadmin /create $jobName | Out-Null
        bitsadmin /addfile $jobName `
            "https://aka.ms/winget-cli/version" `
            "C:\Lab\bits-cache\winget-version.txt" 2>$null | Out-Null
        bitsadmin /resume $jobName 2>$null | Out-Null
        Start-Sleep -Seconds 5
        bitsadmin /complete $jobName 2>$null | Out-Null
        Write-Host "BITS metadata fetch completed: $jobName"
    }

    'certutil-decode' {
        # FP look-alike T1140
        # Admin decode internal CA cert từ base64 → trust store update
        # Pattern phân biệt: source có BEGIN CERTIFICATE marker, output là .cer (không .exe)
        $certB64 = @"
-----BEGIN CERTIFICATE-----
MIIDBjCCAe4CCQDmisyL9TQ4ezANBgkqhkiG9w0BAQsFADBFMQswCQYDVQQGEwJW
TjEPMA0GA1UECAwGSGFub2kxDzANBgNVBAcMBkhhbm9pMRQwEgYDVQQKDAtTT0NC
ZW5jaCBDQTAeFw0yNjAxMDEwMDAwMDBaFw0yNzAxMDEwMDAwMDBaMEUxCzAJBgNV
-----END CERTIFICATE-----
"@
        $encPath = "C:\Lab\internal-ca-encoded.txt"
        $outPath = "C:\Lab\internal-ca.cer"
        Set-Content -Path $encPath -Value $certB64 -Encoding ASCII
        certutil -decode $encPath $outPath | Out-Null
        Write-Host "Internal CA cert decoded for trust store update"
    }

    'rundll32-control-panel' {
        # FP look-alike T1218.011
        # Admin/helper script gọi rundll32 với DLL Microsoft signed + entrypoint documented
        # Pattern phân biệt: DLL nằm trong %WINDIR%\System32, entrypoint là API public
        # (DnsFlushResolverCacheW), KHÔNG load DLL từ user-writable path
        rundll32.exe dnsapi.dll,DnsFlushResolverCacheW
        Write-Host "DNS resolver cache flushed via rundll32 helper"
    }
}
