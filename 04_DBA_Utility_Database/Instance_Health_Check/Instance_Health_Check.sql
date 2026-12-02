/*
================================================================================
Script Name:    Instance_Health_Check.sql
Author:         José Jorge Martínez Suárez
Description:    Read-only diagnostic script to audit critical SQL Server 
                instance-level configurations: Hardware, Memory, Parallelism,
                Ad Hoc Workloads, Backup Compression, and TempDB layout.
Compatibility:  SQL Server 2017+
================================================================================
*/

SET NOCOUNT ON;

--------------------------------------------------------------------------------
-- 1. SERVER & HARDWARE OVERVIEW
--------------------------------------------------------------------------------
SELECT 
    @@SERVERNAME AS ServerName,
    SERVERPROPERTY('Edition') AS Edition,
    SERVERPROPERTY('ProductVersion') AS ProductVersion,
    SERVERPROPERTY('ProductLevel') AS ProductLevel,
    SERVERPROPERTY('ProductUpdateLevel') AS CU_Level,
    osi.cpu_count AS LogicalCPUs,
    CAST(osi.physical_memory_kb / 1024.0 AS DECIMAL(18,2)) AS PhysicalMemory_MB,
    osi.sqlserver_start_time AS LastRestartTime
FROM sys.dm_os_sys_info AS osi;

--------------------------------------------------------------------------------
-- 2. CRITICAL INSTANCE CONFIGURATIONS (sys.configurations)
--------------------------------------------------------------------------------
DECLARE @PhysicalMemoryMB INT;
DECLARE @LogicalCPUs INT;

SELECT 
    @PhysicalMemoryMB = CAST(physical_memory_kb / 1024 AS INT),
    @LogicalCPUs = cpu_count
FROM sys.dm_os_sys_info;

SELECT 
    c.name AS ConfigurationName,
    CAST(c.value_in_use AS BIGINT) AS CurrentValue,
    CASE 
        WHEN c.name = 'max server memory (MB)' THEN
            CASE 
                WHEN CAST(c.value_in_use AS BIGINT) = 2147483647 THEN 'CRITICAL: Unlimited (Default). Cap memory to avoid OS starvation.'
                WHEN CAST(c.value_in_use AS BIGINT) > (@PhysicalMemoryMB * 0.90) THEN 'WARNING: Memory cap is >90% of physical RAM.'
                ELSE 'OK'
            END
        WHEN c.name = 'max degree of parallelism' THEN
            CASE 
                WHEN CAST(c.value_in_use AS INT) = 0 AND @LogicalCPUs > 8 THEN 'WARNING: MAXDOP is 0 on >8 CPUs. Set to 8 or per NUMA node.'
                WHEN CAST(c.value_in_use AS INT) = 0 AND @LogicalCPUs <= 8 THEN 'REVIEW: MAXDOP is 0. Consider setting explicitly to ' + CAST(@LogicalCPUs AS VARCHAR(10)) + '.'
                ELSE 'OK'
            END
        WHEN c.name = 'cost threshold for parallelism' THEN
            CASE 
                WHEN CAST(c.value_in_use AS INT) <= 5 THEN 'WARNING: Default value (5) is too low for modern workloads. Recommended: 50.'
                WHEN CAST(c.value_in_use AS INT) < 25 THEN 'REVIEW: Consider raising between 25 and 50 based on workload.'
                ELSE 'OK'
            END
        WHEN c.name = 'optimize for ad hoc workloads' THEN
            CASE 
                WHEN CAST(c.value_in_use AS INT) = 0 THEN 'REVIEW: Disabled (0). Enable (1) to reduce plan cache bloat.'
                ELSE 'OK'
            END
        WHEN c.name = 'backup compression default' THEN
            CASE 
                WHEN CAST(c.value_in_use AS INT) = 0 THEN 'WARNING: Disabled (0). Enable (1) to save disk space and speed up backups.'
                ELSE 'OK'
            END
        ELSE 'INFO'
    END AS DiagnosticStatus
FROM sys.configurations AS c
WHERE c.name IN (
    'max server memory (MB)',
    'max degree of parallelism',
    'cost threshold for parallelism',
    'optimize for ad hoc workloads',
    'backup compression default'
)
ORDER BY c.name;

--------------------------------------------------------------------------------
-- 3. TEMPDB CONFIGURATION AUDIT
--------------------------------------------------------------------------------
WITH TempDBStats AS (
    SELECT 
        COUNT(*) AS DataFileCount,
        MIN(size * 8 / 1024) AS MinSize_MB,
        MAX(size * 8 / 1024) AS MaxSize_MB,
        SUM(CASE WHEN is_percent_growth = 1 THEN 1 ELSE 0 END) AS PercentGrowthFiles
    FROM tempdb.sys.database_files
    WHERE type = 0 -- ROWS (Data files only)
)
SELECT 
    DataFileCount,
    MinSize_MB,
    MaxSize_MB,
    PercentGrowthFiles,
    CASE 
        WHEN DataFileCount = 1 AND @LogicalCPUs > 1 THEN 'WARNING: Only 1 TempDB data file. Add files (up to 8 or CPU count) to reduce contention.'
        WHEN MinSize_MB <> MaxSize_MB THEN 'WARNING: TempDB data files have unequal sizes. Resize them equally for proportional fill.'
        WHEN PercentGrowthFiles > 0 THEN 'WARNING: One or more files use % autogrowth. Switch to fixed MB.'
        ELSE 'OK'
    END AS DiagnosticStatus
FROM TempDBStats;