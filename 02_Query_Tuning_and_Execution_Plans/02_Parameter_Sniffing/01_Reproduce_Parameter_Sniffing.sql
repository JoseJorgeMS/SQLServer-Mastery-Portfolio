/*
================================================================================
Case Study:     02 - Parameter Sniffing in Stored Procedures
Script:         01_Reproduce_Parameter_Sniffing.sql
Author:         José Jorge Martínez Suárez
Description:    Demonstrates how a cached execution plan optimized for a rare 
                parameter value (Reputation = 2) causes severe I/O degradation 
                when reused for a high-volume value (Reputation = 1).
================================================================================
*/

USE StackOverflow;
GO

-- 1. Create a NonClustered Index on Reputation (intentionally NOT covering)
IF NOT EXISTS (
    SELECT 1 
    FROM sys.indexes 
    WHERE name = 'IX_Users_Reputation' 
      AND object_id = OBJECT_ID('dbo.Users')
)
BEGIN
    CREATE NONCLUSTERED INDEX IX_Users_Reputation
    ON dbo.Users (Reputation);
END
GO

-- 2. Create the Stored Procedure vulnerable to Parameter Sniffing
CREATE OR ALTER PROCEDURE dbo.usp_GetUsersByReputation
    @Reputation INT
AS
BEGIN
    SET NOCOUNT ON;

    SELECT 
        Id,
        DisplayName,
        Reputation,
        CreationDate,
        Views
    FROM dbo.Users
    WHERE Reputation = @Reputation
    ORDER BY CreationDate DESC;
END
GO

-- 3. Clear only this procedure's plan or test fresh (Lab environment only)
DBCC FREEPROCCACHE;
GO

SET STATISTICS IO, TIME ON;
GO

-- STEP A: Warm up the cache with a RARE value (few rows -> Index Seek + Key Lookup)
EXEC dbo.usp_GetUsersByReputation @Reputation = 2;
GO

-- STEP B: Execute with a SKEWED value (hundreds of thousands of rows)
-- Turn on Actual Execution Plan (Ctrl + M) to see the reused Key Lookup plan!
EXEC dbo.usp_GetUsersByReputation @Reputation = 1;
GO

SET STATISTICS IO, TIME OFF;
GO