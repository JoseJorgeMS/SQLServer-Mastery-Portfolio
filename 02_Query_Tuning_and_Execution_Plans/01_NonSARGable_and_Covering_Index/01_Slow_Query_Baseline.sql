/*
================================================================================
Case Study:     01 - Non-SARGable Predicate & Missing Covering Index
Script:         01_Slow_Query_Baseline.sql
Author:         José Jorge Martínez Suárez
Description:    Baseline query demonstrating a full Clustered Index Scan caused 
                by applying a function (YEAR) on a filtered column.
================================================================================
*/

USE StackOverflow;
GO

-- Enable I/O and CPU/Elapsed time metrics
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
WHERE YEAR(CreationDate) = 2013
  AND Score > 50
ORDER BY Score DESC;
GO

SET STATISTICS IO, TIME OFF;
GO