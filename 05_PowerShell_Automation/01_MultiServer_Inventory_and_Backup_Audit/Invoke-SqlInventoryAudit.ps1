<#
.SYNOPSIS
    Automated multi-server SQL Server inventory, backup health, and failed job audit using dbatools.

.DESCRIPTION
    Reads a list of SQL Server instances from a text file, collects instance metadata,
    last backup dates per database, and failed SQL Agent jobs from the last 24 hours,
    and exports timestamped CSV reports for DBA review or consulting audits.

.PARAMETER ServerListPath
    Path to a text file containing one SQL Server instance name per line.

.PARAMETER OutputFolder
    Directory where CSV reports will be saved. Defaults to .\Reports.

.EXAMPLE
    .\Invoke-SqlInventoryAudit.ps1 -ServerListPath ".\servers.txt"

.NOTES
    Author: José Jorge Martínez Suárez
    Requires: dbatools module (Install-Module dbatools)
#>

[CmdletBinding()]
param (
    [Parameter(Mandatory = $false)]
    [string]$ServerListPath = ".\servers.txt",

    [Parameter(Mandatory = $false)]
    [string]$OutputFolder = ".\Reports"
)

# 1. Verify dbatools module is available
if (-not (Get-Module -ListAvailable -Name dbatools)) {
    Write-Error "The 'dbatools' module is not installed. Run: Install-Module dbatools -Scope CurrentUser"
    exit 1
}

# Trust local/self-signed certificates for lab and internal environments (dbatools v2+)
Set-DbatoolsConfig -FullName sql.connection.trustcert -Value $true | Out-Null

# 2. Validate server list and prepare output folder
if (-not (Test-Path -Path $ServerListPath)) {
    Write-Error "Server list file not found: $ServerListPath"
    exit 1
}

if (-not (Test-Path -Path $OutputFolder)) {
    New-Item -ItemType Directory -Path $OutputFolder | Out-Null
}

$Servers = Get-Content -Path $ServerListPath | Where-Object { $_.Trim() -ne "" -and $_ -notmatch "^#" }
$Timestamp = Get-Date -Format "yyyyMMdd_HHmm"

Write-Host "Starting SQL Server audit for $($Servers.Count) instance(s)..." -ForegroundColor Cyan

# 3. Collect Instance Inventory
try {
    Write-Host "[1/3] Collecting instance metadata..." -ForegroundColor Yellow
    $InstanceReport = Get-DbaInstanceProperty -SqlInstance $Servers -ErrorAction SilentlyContinue |
        Where-Object Name -in @('Edition', 'ProductVersion', 'ProductLevel', 'ProductUpdateLevel') |
        Group-Object SqlInstance | ForEach-Object {
            $props = @{}
            foreach ($item in $_.Group) { $props[$item.Name] = $item.Value }
            [PSCustomObject]@{
                SqlInstance   = $_.Name
                Edition       = $props['Edition']
                Version       = $props['ProductVersion']
                ProductLevel  = $props['ProductLevel']
                CU_Level      = $props['ProductUpdateLevel']
                AuditDate     = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
            }
        }

    $InstanceCsv = Join-Path $OutputFolder "01_Instance_Inventory_$Timestamp.csv"
    $InstanceReport | Export-Csv -Path $InstanceCsv -NoTypeInformation -Encoding UTF8
    Write-Host "   -> Saved: $InstanceCsv" -ForegroundColor Green
}
catch {
    Write-Warning "Error collecting instance metadata: $_"
}

# 4. Collect Backup Health (Last Full, Diff, Log)
try {
    Write-Host "[2/3] Auditing last backups per database..." -ForegroundColor Yellow
    $BackupReport = Get-DbaLastBackup -SqlInstance $Servers -ErrorAction SilentlyContinue |
        Select-Object SqlInstance, Database, RecoveryModel, LastFullBackup, LastDiffBackup, LastLogBackup,
            @{Name = 'FullBackupStatus'; Expression = {
                if (-not $_.LastFullBackup) { 'CRITICAL: Never Backed Up' }
                elseif ($_.LastFullBackup -lt (Get-Date).AddDays(-7)) { 'WARNING: Older than 7 days' }
                else { 'OK' }
            }}

    $BackupCsv = Join-Path $OutputFolder "02_Backup_Health_$Timestamp.csv"
    $BackupReport | Export-Csv -Path $BackupCsv -NoTypeInformation -Encoding UTF8
    Write-Host "   -> Saved: $BackupCsv" -ForegroundColor Green
}
catch {
    Write-Warning "Error auditing backups: $_"
}

# 5. Collect Failed SQL Agent Jobs (Last 24 Hours)
try {
    Write-Host "[3/3] Checking failed SQL Agent jobs (last 24 hours)..." -ForegroundColor Yellow
    $FailedJobs = Get-DbaAgentJobHistory -SqlInstance $Servers -StartDate (Get-Date).AddDays(-1) -ExcludeJobSteps -ErrorAction SilentlyContinue |
        Where-Object Status -eq 'Failed' |
        Select-Object SqlInstance, Job, Status, RunDate, Duration, Message

    $JobsCsv = Join-Path $OutputFolder "03_Failed_Jobs_$Timestamp.csv"
    if ($FailedJobs) {
        $FailedJobs | Export-Csv -Path $JobsCsv -NoTypeInformation -Encoding UTF8
        Write-Host "   -> Saved ($($FailedJobs.Count) failures found): $JobsCsv" -ForegroundColor Red
    }
    else {
        Write-Host "   -> OK: No failed SQL Agent jobs in the last 24 hours." -ForegroundColor Green
    }
}
catch {
    Write-Warning "Error checking SQL Agent jobs: $_"
}

Write-Host "Audit completed." -ForegroundColor Cyan