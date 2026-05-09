# C:\Lab\user-simulator.ps1
# Mô phỏng user activity bình thường để tạo benign noise trong logs
# Chạy ẩn dưới SYSTEM hoặc user account

$ErrorActionPreference = "SilentlyContinue"
Start-Sleep -Seconds 30  # đợi system stable sau boot

while ($true) {
    try {
        # Random hoạt động
        $action = Get-Random -Min 1 -Max 8

        switch ($action) {
            1 {
                # Mở/đóng notepad
                $p = Start-Process notepad.exe -PassThru
                Start-Sleep -Seconds (Get-Random -Min 20 -Max 60)
                $p | Stop-Process -Force -EA SilentlyContinue
            }
            2 {
                # DNS query nội bộ
                @("intranet.local", "fileserver.local", "mail.company.local",
                  "wiki.local", "jira.local", "api-staging.local") |
                  Get-Random | ForEach-Object {
                    Resolve-DnsName $_ -EA SilentlyContinue | Out-Null
                  }
            }
            3 {
                # PS commands bình thường
                Get-Process | Where-Object {$_.WS -gt 50MB} | Out-Null
                Get-Service | Where-Object {$_.Status -eq "Running"} | Out-Null
                Get-EventLog -LogName Application -Newest 5 -EA SilentlyContinue | Out-Null
            }
            4 {
                # File system activity
                Get-ChildItem C:\Users\Public -Recurse -EA SilentlyContinue | Out-Null
                $tmp = "$env:TEMP\noise-$(Get-Random).txt"
                "Lab noise data $(Get-Date)" | Out-File $tmp
                Start-Sleep -Seconds 5
                Remove-Item $tmp -EA SilentlyContinue
            }
            5 {
                # WMI query (mimic mgmt tools)
                Get-CimInstance Win32_OperatingSystem | Out-Null
                Get-CimInstance Win32_LogicalDisk | Out-Null
            }
            6 {
                # Network ping
                @("192.168.56.10", "192.168.56.21") | ForEach-Object {
                    Test-Connection -ComputerName $_ -Count 1 -EA SilentlyContinue | Out-Null
                }
            }
            7 {
                # Registry query benign
                Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion" -EA SilentlyContinue | Out-Null
                Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer" -EA SilentlyContinue | Out-Null
            }
        }

        # Sleep ngẫu nhiên 30s - 3min
        Start-Sleep -Seconds (Get-Random -Min 30 -Max 180)

    } catch {
        Start-Sleep -Seconds 60
    }
}
