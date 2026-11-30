USE EmpresaDB;
GO

/*
  Versión ORIGINAL (fila a fila), extendida con el inventario.
  Procesa UNA venta por llamada. Se conserva para uso manual y para
  comparar contra la versión por conjuntos.
*/
CREATE OR ALTER PROCEDURE dbo.sp_RegistrarAuditoria
    @VentaID INT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Producto VARCHAR(100), @Cantidad INT;

    SELECT @Producto = Producto, @Cantidad = Cantidad
    FROM dbo.Ventas
    WHERE VentaID = @VentaID;

    IF NOT EXISTS (SELECT 1 FROM dbo.Inventario
                   WHERE Producto = @Producto AND Existencias >= @Cantidad)
        THROW 50001, 'Existencias insuficientes o producto inexistente en Inventario.', 1;

    UPDATE dbo.Inventario
    SET Existencias = Existencias - @Cantidad,
        UltimaActualizacion = GETDATE()
    WHERE Producto = @Producto;

    INSERT INTO dbo.AuditoriaVentas(VentaID, Mensaje)
    VALUES (@VentaID, 'Venta registrada automáticamente');
END;
GO

/*
  Versión POR CONJUNTOS (set-based). Es la que usa el trigger.
  Recibe todas las ventas del INSERT en un parámetro tipo tabla y:
    1. Valida existencias de todo el lote.
    2. Descuenta inventario con un solo UPDATE.
    3. Registra la auditoría con un solo INSERT ... SELECT.
*/
CREATE OR ALTER PROCEDURE dbo.sp_RegistrarAuditoriaLote
    @Ventas dbo.TipoVentas READONLY
AS
BEGIN
    SET NOCOUNT ON;

    -- Se suma por producto: un mismo INSERT puede traer el mismo producto
    -- en varias filas, y un UPDATE con JOIN directo solo descontaría una.
    IF EXISTS (
        SELECT 1
        FROM (SELECT Producto, SUM(Cantidad) AS Total
              FROM @Ventas GROUP BY Producto) AS v
        LEFT JOIN dbo.Inventario AS i ON i.Producto = v.Producto
        WHERE i.Producto IS NULL OR i.Existencias < v.Total
    )
        THROW 50001, 'Existencias insuficientes o producto inexistente en Inventario.', 1;

    UPDATE i
    SET i.Existencias = i.Existencias - v.Total,
        i.UltimaActualizacion = GETDATE()
    FROM dbo.Inventario AS i
    INNER JOIN (SELECT Producto, SUM(Cantidad) AS Total
                FROM @Ventas GROUP BY Producto) AS v
        ON v.Producto = i.Producto;

    INSERT INTO dbo.AuditoriaVentas(VentaID, Mensaje)
    SELECT VentaID, 'Venta registrada automáticamente'
    FROM @Ventas;
END;
GO
