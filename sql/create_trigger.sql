USE EmpresaDB;
GO

/*
  Versión original (NO soporta inserciones múltiples):

    DECLARE @VentaID INT;
    SELECT @VentaID = VentaID FROM inserted;   -- solo se queda con UNA fila
    EXEC sp_RegistrarAuditoria @VentaID;

  Con INSERT ... VALUES (...), (...), (...) el trigger se dispara UNA vez
  e "inserted" trae 3 filas; la variable solo guarda una y las otras dos
  ventas se quedan sin auditoría.

  Versión corregida: copia TODAS las filas de "inserted" a una variable
  tipo tabla y las procesa por conjuntos.
*/
CREATE OR ALTER TRIGGER dbo.trg_AuditarVenta
ON dbo.Ventas
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;

    -- Un INSERT que afecta 0 filas también dispara el trigger
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    DECLARE @Ventas dbo.TipoVentas;

    INSERT INTO @Ventas(VentaID, Producto, Cantidad)
    SELECT VentaID, Producto, Cantidad
    FROM inserted;

    EXEC dbo.sp_RegistrarAuditoriaLote @Ventas = @Ventas;
END;
GO
