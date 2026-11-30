USE EmpresaDB;
GO

-- Ventas
IF OBJECT_ID('dbo.Ventas', 'U') IS NULL
CREATE TABLE dbo.Ventas(
    VentaID  INT IDENTITY(1,1) PRIMARY KEY,
    Producto VARCHAR(100),
    Cantidad INT,
    Fecha    DATETIME DEFAULT GETDATE()
);
GO

-- AuditoriaVentas
IF OBJECT_ID('dbo.AuditoriaVentas', 'U') IS NULL
CREATE TABLE dbo.AuditoriaVentas(
    AuditoriaID   INT IDENTITY(1,1) PRIMARY KEY,
    VentaID       INT,
    FechaRegistro DATETIME DEFAULT GETDATE(),
    Mensaje       VARCHAR(255)
);
GO

-- Reto avanzado: Inventario
-- El CHECK impide existencias negativas aunque alguien actualice la tabla a mano.
IF OBJECT_ID('dbo.Inventario', 'U') IS NULL
CREATE TABLE dbo.Inventario(
    Producto            VARCHAR(100) PRIMARY KEY,
    Existencias         INT NOT NULL
        CONSTRAINT CK_Inventario_Existencias CHECK (Existencias >= 0),
    UltimaActualizacion DATETIME NOT NULL DEFAULT GETDATE()
);
GO

-- Tipo tabla para pasar un lote de ventas (las filas de "inserted")
-- del trigger al procedimiento almacenado.
IF TYPE_ID('dbo.TipoVentas') IS NULL
CREATE TYPE dbo.TipoVentas AS TABLE(
    VentaID  INT PRIMARY KEY,
    Producto VARCHAR(100),
    Cantidad INT
);
GO
