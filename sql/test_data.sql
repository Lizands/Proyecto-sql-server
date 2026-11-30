USE EmpresaDB;
GO
SET NOCOUNT ON;
GO

-- Inventario inicial (reto avanzado)
INSERT INTO dbo.Inventario(Producto, Existencias)
VALUES ('Laptop', 20), ('Monitor', 30), ('Teclado', 50), ('Mouse', 50);
GO

-- Datos de prueba del enunciado (una fila por INSERT)
INSERT INTO dbo.Ventas(Producto, Cantidad) VALUES ('Laptop', 3);
INSERT INTO dbo.Ventas(Producto, Cantidad) VALUES ('Monitor', 5);
GO

-- Reto principal: inserción múltiple (3 filas, mismo producto repetido)
INSERT INTO dbo.Ventas(Producto, Cantidad)
VALUES ('Teclado', 2), ('Mouse', 4), ('Teclado', 1);
GO

-- Reto avanzado: una venta sin existencias debe rechazarse y revertirse
BEGIN TRY
    INSERT INTO dbo.Ventas(Producto, Cantidad) VALUES ('Laptop', 999);
    THROW 50099, 'ERROR: se esperaba rechazo por existencias insuficientes.', 1;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    IF ERROR_NUMBER() <> 50001 THROW;
    PRINT 'OK: venta sin existencias rechazada -> ' + ERROR_MESSAGE();
END CATCH;
GO

-- Verificaciones: si algo no cuadra, sqlcmd -b hace fallar el workflow
DECLARE @ventas INT = (SELECT COUNT(*) FROM dbo.Ventas);
DECLARE @auditorias INT = (SELECT COUNT(*) FROM dbo.AuditoriaVentas);

IF @ventas <> 5
    THROW 50100, 'Se esperaban 5 ventas.', 1;
IF @auditorias <> @ventas
    THROW 50101, 'Cada venta debe tener exactamente una auditoría.', 1;
IF (SELECT Existencias FROM dbo.Inventario WHERE Producto = 'Laptop') <> 17
    THROW 50102, 'Inventario de Laptop incorrecto (esperado 17).', 1;
IF (SELECT Existencias FROM dbo.Inventario WHERE Producto = 'Teclado') <> 47
    THROW 50103, 'Inventario de Teclado incorrecto (esperado 47).', 1;

PRINT 'Todas las verificaciones pasaron.';
GO

SELECT * FROM dbo.Ventas;
SELECT * FROM dbo.AuditoriaVentas;
SELECT * FROM dbo.Inventario;
GO
