# C:\Lab\run-inject.ps1
# Helper được gọi từ orchestrator (qua WinRM) để execute mỗi inject
# Trả về timestamp + status để orchestrator log vào ground truth

param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('atomic','admin-lookalike','custom')]
    [string]$Method,

    [Parameter(Mandatory=$true)]
    [string]$Identifier,    # Atomic test ID hoặc lookalike type

    [int]$TestNumber = 1
)

$result = @{
    method     = $Method
    identifier = $Identifier
    timestamp_start = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")
    success    = $false
    error      = $null
}

try {
    switch ($Method) {

        'atomic' {
            Import-Module "C:\AtomicRedTeam\invoke-atomicredteam\Invoke-AtomicRedTeam.psd1" -Force
            Invoke-AtomicTest $Identifier -TestNumbers $TestNumber `
                -CheckPrereqs -GetPrereqs -EA SilentlyContinue | Out-Null
            Invoke-AtomicTest $Identifier -TestNumbers $TestNumber `
                -ExecutionLogPath "C:\Lab\atomic-execution.log" -EA Stop
            $result.success = $true
        }

        'admin-lookalike' {
            & C:\Lab\admin-lookalike.ps1 -Type $Identifier
            $result.success = $true
        }

        'custom' {
            # Identifier là raw command
            Invoke-Expression $Identifier
            $result.success = $true
        }
    }
}
catch {
    $result.error = $_.Exception.Message
}

$result.timestamp_end = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")

# Output JSON cho orchestrator parse
$result | ConvertTo-Json -Compress
