/*
================================================================================
Script Name:    Remediate_Instance_Baseline.sql
Author:         José Jorge Martínez Suárez
Description:    Dynamic remediation script to apply SQL Server best-practice 
                configurations based on server hardware (Memory, MAXDOP, 
                Cost Threshold, Ad Hoc Workloads, Backup Compression, TempDB).
Safety:         Defaults to Dry-Run mode (@ExecuteChanges = 0). Set to 1 to apply.
Compatibility:  SQL Server 2017+
================================================================================
*/

SET NOCOUNT ON;

--------------------------------------------------------------------------------
-- CONFIGURATION PARAMETERS
--------------------------------------------------------------------------------
DECLARE @ExecuteChanges     BIT = 0;    -- 0 = Preview commands only (Safe) | 1 = Execute changes
DECLARE @MinTempDBSizeMB    INT = 64;   -- Minimum uniform size (MB) per TempDB data file
DECLARE @TempDBGrowthMB     INT = 64;   -- Fixed autogrowth (MB) for TempDB data files

--------------------------------------------------------------------------------
-- 1. DETECT HARDWARE & CALCULATE RECOMMENDED VALUES
--------------------------------------------------------------------------------
DECLARE @PhysicalMemoryMB   INT;
DECLARE @LogicalCPUs        INT;
DECLARE @OSReserveMB        INT;
DECLARE @TargetMaxMemoryMB  INT;
DECLARE @TargetMAXDOP       INT;
DECLARE @TargetTempDBFiles  INT;
DECLARE @SQL                NVARCHAR(MAX);

SELECT 
    @PhysicalMemoryMB = CAST(physical_memory_kb / 1024 AS INT),
    @LogicalCPUs = cpu_count
FROM sys.dm_os_sys_info;

-- Calculate OS Memory Reserve (Standard DBA Rule of Thumb)
SET @OSReserveMB = CASE 
    WHEN @PhysicalMemoryMB <= 8192  THEN 2048  -- Reserve 2 GB on <= 8 GB servers
    WHEN @PhysicalMemoryMB <= 16384 THEN 4096  -- Reserve 4 GB on <= 16 GB servers
    ELSE 4096 + ((@PhysicalMemoryMB - 16384) / 8192) * 1024 -- 4 GB + 1 GB per extra 8 GB
END;

SET @TargetMaxMemoryMB = @PhysicalMemoryMB - @OSReserveMB;

-- Calculate MAXDOP & TempDB file count (1 per CPU, capped at 8)
SET @TargetMAXDOP = CASE WHEN @LogicalCPUs > 8 THEN 8 ELSE @LogicalCPUs END;
SET @TargetTempDBFiles = CASE WHEN @LogicalCPUs > 8 THEN 8 ELSE @LogicalCPUs END;

PRINT '=== HARDWARE DETECTED ===';
PRINT 'Physical RAM (MB):     ' + CAST(@PhysicalMemoryMB AS VARCHAR(20));
PRINT 'Logical CPUs:          ' + CAST(@LogicalCPUs AS VARCHAR(10));
PRINT 'Recommended Max Mem:   ' + CAST(@TargetMaxMemoryMB AS VARCHAR(20)) + ' MB';
PRINT 'Recommended MAXDOP:    ' + CAST(@TargetMAXDOP AS VARCHAR(10));
PRINT 'Target TempDB Files:   ' + CAST(@TargetTempDBFiles AS VARCHAR(10));
PRINT 'Execution Mode:        ' + CASE WHEN @ExecuteChanges = 1 THEN 'LIVE (APPLYING CHANGES)' ELSE 'DRY-RUN (PREVIEW ONLY)' END;
PRINT '=========================================================' + CHAR(13);

--------------------------------------------------------------------------------
-- 2. BUILD & APPLY INSTANCE CONFIGURATIONS (sp_configure)
--------------------------------------------------------------------------------
SET @SQL = N'
EXEC sp_configure ''show advanced options'', 1;
RECONFIGURE;

EXEC sp_configure ''max server memory (MB)'', ' + CAST(@TargetMaxMemoryMB AS NVARCHAR(20)) + N';
RECONFIGURE;

EXEC sp_configure ''max degree of parallelism'', ' + CAST(@TargetMAXDOP AS NVARCHAR(10)) + N';
RECONFIGURE;

EXEC sp_configure ''cost threshold for parallelism'', 50;
RECONFIGURE;

EXEC sp_configure ''optimize for ad hoc workloads'', 1;
RECONFIGURE;

EXEC sp_configure ''backup compression default'', 1;
RECONFIGURE;

EXEC sp_configure ''show advanced options'', 0;
RECONFIGURE;
';

PRINT '-- [1] INSTANCE CONFIGURATIONS SCRIPT:';
PRINT @SQL;

IF @ExecuteChanges = 1
BEGIN
    EXEC sp_executesql @SQL;
    PRINT '>> Instance configurations applied successfully.' + CHAR(13);
END

--------------------------------------------------------------------------------
-- 3. STANDARDIZE EXISTING TEMPDB DATA FILES (EQUAL SIZE + FIXED MB GROWTH)
--------------------------------------------------------------------------------
DECLARE @CurrentTempDBFiles INT;
DECLARE @CurrentMaxSizeMB   INT;
DECLARE @UniformSizeMB      INT;
DECLARE @TempDBPath         NVARCHAR(500);

SELECT 
    @CurrentTempDBFiles = COUNT(*),
    @CurrentMaxSizeMB = MAX(size * 8 / 1024)
FROM tempdb.sys.database_files
WHERE type = 0; -- Data files only

-- Ensure we never attempt to shrink an existing file
SET @UniformSizeMB = CASE 
    WHEN @CurrentMaxSizeMB > @MinTempDBSizeMB THEN @CurrentMaxSizeMB 
    ELSE @MinTempDBSizeMB 
END;

-- Get physical folder path of primary TempDB file
SELECT @TempDBPath = LEFT(physical_name, LEN(physical_name) - CHARINDEX('\', REVERSE(physical_name)) + 1)
FROM tempdb.sys.database_files
WHERE file_id = 1;

DECLARE @FileName NVARCHAR(128);
DECLARE @TempSQL  NVARCHAR(MAX) = N'';

DECLARE cur_tempdb CURSOR LOCAL FAST_FORWARD FOR
SELECT name
FROM tempdb.sys.database_files
WHERE type = 0;

OPEN cur_tempdb;
FETCH NEXT FROM cur_tempdb INTO @FileName;

WHILE @@FETCH_STATUS = 0
BEGIN
    SET @TempSQL += N'ALTER DATABASE [tempdb] MODIFY FILE (NAME = N''' + @FileName 
                  + N''', SIZE = ' + CAST(@UniformSizeMB AS NVARCHAR(20)) + N'MB, FILEGROWTH = ' 
                  + CAST(@TempDBGrowthMB AS NVARCHAR(20)) + N'MB);' + CHAR(13);
    FETCH NEXT FROM cur_tempdb INTO @FileName;
END

CLOSE cur_tempdb;
DEALLOCATE cur_tempdb;

--------------------------------------------------------------------------------
-- 4. ADD MISSING TEMPDB DATA FILES (IF NEEDED)
--------------------------------------------------------------------------------
DECLARE @Counter INT = @CurrentTempDBFiles + 1;

WHILE @Counter <= @TargetTempDBFiles
BEGIN
    DECLARE @NewLogicalName NVARCHAR(128) = N'tempdev_data_' + CAST(@Counter AS NVARCHAR(10));
    DECLARE @NewPhysicalFile NVARCHAR(500) = @TempDBPath + @NewLogicalName + N'.ndf';

    SET @TempSQL += N'ALTER DATABASE [tempdb] ADD FILE (NAME = N''' + @NewLogicalName 
                  + N''', FILENAME = N''' + @NewPhysicalFile 
                  + N''', SIZE = ' + CAST(@UniformSizeMB AS NVARCHAR(20)) 
                  + N'MB, FILEGROWTH = ' + CAST(@TempDBGrowthMB AS NVARCHAR(20)) + N'MB);' + CHAR(13);

    SET @Counter += 1;
END

PRINT '-- [2] TEMPDB REMEDIATION SCRIPT:';
PRINT @TempSQL;

IF @ExecuteChanges = 1 AND LEN(@TempSQL) > 0
BEGIN
    EXEC sp_executesql @TempSQL;
    PRINT '>> TempDB files standardized successfully.';
END