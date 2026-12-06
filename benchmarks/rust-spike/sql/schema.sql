IF DB_ID(N'DabBench') IS NULL
BEGIN
    CREATE DATABASE DabBench;
END;
GO

USE DabBench;
GO

DROP TABLE IF EXISTS dbo.authors;
GO

CREATE TABLE dbo.authors
(
    id int NOT NULL PRIMARY KEY,
    name varchar(200) NOT NULL,
    birthdate varchar(10) NOT NULL
);
GO

WITH numbers AS
(
    SELECT TOP (10000)
        ROW_NUMBER() OVER (ORDER BY first_column.[object_id]) AS value
    FROM sys.all_columns AS first_column
    CROSS JOIN sys.all_columns AS second_column
)
INSERT dbo.authors (id, name, birthdate)
SELECT
    value,
    CONCAT('Author ', value),
    CONCAT(1950 + (value % 70), '-', RIGHT(CONCAT('0', 1 + (value % 12)), 2), '-', RIGHT(CONCAT('0', 1 + (value % 28)), 2))
FROM numbers;
GO

UPDATE STATISTICS dbo.authors;
GO
