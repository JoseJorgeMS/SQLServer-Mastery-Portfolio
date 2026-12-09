/*
================================================================================
Case Study:     02 - Parameter Sniffing in Stored Procedures
Script:         02_Fix_Parameter_Sniffing.sql
Author:         José Jorge Martínez Suárez
Description:    Resolves Parameter Sniffing using OPTION (RECOMPILE) so SQL 
                Server generates an optimal execution plan tailored to each 
                parameter value's data distribution.
================================================================================
*/

USE StackOverflow;
GO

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
    ORDER BY CreationDate DESC
    OPTION (RECOMPILE); -- Forces optimal plan per execution
END
GO