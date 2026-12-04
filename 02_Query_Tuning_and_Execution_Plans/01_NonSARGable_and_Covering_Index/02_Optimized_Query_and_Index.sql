/*
================================================================================
Case Study:     01 - Non-SARGable Predicate & Missing Covering Index
Script:         02_Optimized_Query_and_Index.sql
Author:         José Jorge Martínez Suárez
Description:    Creates a covering index and rewrites the predicate to be 
                SARGable, transforming a Clustered Index Scan into an Index Seek.
================================================================================
*/

USE StackOverflow;
GO

-- 1. Create Covering Index (includes output columns to avoid Key Lookups)
IF NOT EXISTS (
    SELECT 1 
    FROM sys.indexes 
    WHERE name = 'IX_Posts_CreationDate_Score_Covering' 
      AND object_id = OBJECT_ID('dbo.Posts')
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_Posts_CreationDate_Score_Covering
    ON dbo.Posts (CreationDate, Score)
    INCLUDE (Title, ViewCount);
END
GO

-- 2. Execute SARGable Query and measure improvements
SET STATISTICS IO, TIME ON;
GO

-- Turn on Actual Execution Plan (Ctrl + M) before running
SELECT 
    Id,
    Title,
    CreationDate,
    Score,
    ViewCount
FROM dbo.Posts
WHERE CreationDate >= '2013-01-01' 
  AND CreationDate < '2014-01-01'
  AND Score > 50
ORDER BY Score DESC;
GO

SET STATISTICS IO, TIME OFF;
GO