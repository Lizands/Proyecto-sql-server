-- Crea la base de datos solo si no existe (el script se puede volver a ejecutar)
IF DB_ID('EmpresaDB') IS NULL
    CREATE DATABASE EmpresaDB;
GO
