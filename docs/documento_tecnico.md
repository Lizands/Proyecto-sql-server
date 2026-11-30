# Documento técnico

**Proyecto:** GitHub Actions + Docker + Microsoft SQL Server
**Autor:** Fernando Otero Muñiz (183246)

## 1. Tecnologías involucradas

### GitHub Actions
Plataforma de integración y entrega continua (CI/CD) de GitHub. Los flujos se definen en archivos YAML dentro de `.github/workflows/`. Cada workflow tiene **disparadores** (`on:`), **jobs** que corren en una máquina virtual (*runner*, aquí `ubuntu-latest`) y **steps** que ejecutan comandos o acciones reutilizables (`actions/checkout`, `actions/upload-artifact`).

En este proyecto hay dos workflows:
- `deploy.yml`: se dispara con cada `push` a `main` o de forma manual (`workflow_dispatch`). Crea la base y ejecuta las pruebas.
- `report.yml`: se dispara por calendario (`schedule` con sintaxis cron) y de forma manual. Genera un CSV y lo publica como **Artifact**, es decir, un archivo que queda adjunto a la ejecución y se puede descargar durante 30 días.

### Docker
Plataforma de contenedores: empaqueta una aplicación con todo lo que necesita para correr de forma aislada y reproducible. El runner de GitHub ya trae Docker instalado, así que el workflow levanta SQL Server con `docker run` usando la imagen oficial `mcr.microsoft.com/mssql/server:2022-latest`. La carpeta `sql/` se monta dentro del contenedor (`-v ...:/sql:ro`) y los scripts se ejecutan con `docker exec`.

### Microsoft SQL Server 2022
Sistema gestor de bases de datos relacional de Microsoft. Se usa la edición **Developer** (`MSSQL_PID=Developer`), gratuita y con todas las funciones, pero sin licencia para producción. `ACCEPT_EULA=Y` acepta la licencia, requisito para que el contenedor arranque.

### sqlcmd
Cliente de línea de comandos de SQL Server, incluido en la imagen en `/opt/mssql-tools18/bin/sqlcmd`. Opciones usadas:

| Opción | Uso |
|---|---|
| `-S localhost -U sa -P ...` | Servidor y credenciales |
| `-C` | Confía en el certificado autofirmado del contenedor (obligatorio con mssql-tools18) |
| `-b` | Devuelve código de error si falla un script, lo que hace fallar el workflow |
| `-f 65001` | Lee los archivos como UTF-8 (para acentos) |
| `-i` / `-Q` | Ejecuta un archivo o una consulta |
| `-s "," -W -o` | Separador por comas, sin espacios de relleno y salida a archivo (CSV) |

### GitHub Secrets
Almacenan valores sensibles cifrados. El secret `MSSQL_SA_PASSWORD` se inyecta como variable de entorno (`SA_PASSWORD: ${{ secrets.MSSQL_SA_PASSWORD }}`), nunca aparece en el código y GitHub lo reemplaza por `***` en los logs. El workflow verifica al inicio que el secret exista para dar un error claro si falta.

### T-SQL: procedimientos almacenados y triggers
- **Procedimiento almacenado:** bloque de T-SQL guardado en el servidor que se invoca con `EXEC`. Centraliza la lógica de negocio.
- **Trigger:** código que SQL Server ejecuta automáticamente ante un evento. `trg_AuditarVenta` es `AFTER INSERT` sobre `Ventas`: se dispara después de cada `INSERT`, dentro de la misma transacción.
- **Tipo tabla (`TipoVentas`):** permite pasar un conjunto de filas como parámetro (`READONLY`) a un procedimiento.

## 2. Reto principal

### 2.1 El problema del trigger original

```sql
DECLARE @VentaID INT;
SELECT @VentaID = VentaID FROM inserted;
EXEC sp_RegistrarAuditoria @VentaID;
```

En SQL Server un trigger se dispara **una vez por sentencia**, no una vez por fila. Si se ejecuta:

```sql
INSERT INTO Ventas(Producto, Cantidad) VALUES ('Teclado',2), ('Mouse',4), ('Teclado',1);
```

el trigger corre una sola vez y `inserted` trae 3 filas. La variable escalar `@VentaID` solo puede guardar un valor (el de una fila cualquiera), así que **dos de las tres ventas quedan sin auditoría** y sin error visible.

### 2.2 Solución

```sql
CREATE OR ALTER TRIGGER dbo.trg_AuditarVenta
ON dbo.Ventas
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM inserted) RETURN;

    DECLARE @Ventas dbo.TipoVentas;
    INSERT INTO @Ventas(VentaID, Producto, Cantidad)
    SELECT VentaID, Producto, Cantidad FROM inserted;

    EXEC dbo.sp_RegistrarAuditoriaLote @Ventas = @Ventas;
END;
```

El trigger copia **todas** las filas de `inserted` a una variable tipo tabla y se las pasa al procedimiento, que las procesa con sentencias por conjuntos. El `IF NOT EXISTS ... RETURN` evita trabajo inútil cuando un `INSERT` afecta 0 filas (también dispara el trigger).

`inserted` no se puede pasar directo a un procedimiento porque solo existe dentro del trigger; por eso se copia al tipo tabla.

### 2.3 La tabla lógica `inserted`

- Es una tabla virtual que SQL Server crea automáticamente durante la ejecución de un trigger DML.
- Tiene **las mismas columnas que la tabla del trigger** (`Ventas`) y contiene las filas nuevas, ya con los valores generados (`VentaID` de `IDENTITY`, `Fecha` del `DEFAULT`).
- Es de **solo lectura** y solo existe mientras corre el trigger.
- Su pareja es `deleted`:

| Operación | `inserted` | `deleted` |
|---|---|---|
| `INSERT` | Filas nuevas | Vacía |
| `DELETE` | Vacía | Filas borradas |
| `UPDATE` | Valores nuevos | Valores anteriores |

- Puede tener **0, 1 o muchas filas**. Un trigger correcto siempre debe asumir que trae varias.

### 2.4 Procesamiento por conjuntos (set-based)

SQL es un lenguaje declarativo: se describe **qué** resultado se quiere sobre un conjunto de filas y el motor decide **cómo** obtenerlo (índices, orden, paralelismo). Procesar por conjuntos significa operar sobre todas las filas con una sola sentencia (`INSERT ... SELECT`, `UPDATE ... JOIN`) en vez de recorrerlas una por una.

En `sp_RegistrarAuditoriaLote`, todo el lote se resuelve con tres sentencias sin importar si llegan 1 o 10,000 ventas:

```sql
-- 1. Validar existencias del lote completo
IF EXISTS (SELECT 1
           FROM (SELECT Producto, SUM(Cantidad) AS Total FROM @Ventas GROUP BY Producto) v
           LEFT JOIN dbo.Inventario i ON i.Producto = v.Producto
           WHERE i.Producto IS NULL OR i.Existencias < v.Total)
    THROW 50001, 'Existencias insuficientes o producto inexistente en Inventario.', 1;

-- 2. Descontar inventario
UPDATE i SET i.Existencias = i.Existencias - v.Total, i.UltimaActualizacion = GETDATE()
FROM dbo.Inventario i
JOIN (SELECT Producto, SUM(Cantidad) AS Total FROM @Ventas GROUP BY Producto) v
  ON v.Producto = i.Producto;

-- 3. Auditar
INSERT INTO dbo.AuditoriaVentas(VentaID, Mensaje)
SELECT VentaID, 'Venta registrada automáticamente' FROM @Ventas;
```

**Detalle importante:** se agrupa con `SUM(...) GROUP BY Producto` antes del `UPDATE`. Si el mismo producto aparece dos veces en un `INSERT` y se hiciera el `UPDATE ... JOIN` directo, SQL Server actualizaría la fila de inventario **una sola vez** con uno de los valores, y se perdería un descuento. La prueba con `('Teclado',2), ('Teclado',1)` verifica esto (50 − 3 = 47).

### 2.5 Fila a fila vs. por conjuntos

La versión fila a fila sería el procedimiento original `sp_RegistrarAuditoria @VentaID` llamado con un cursor o un `WHILE` por cada fila de `inserted`.

| Criterio | Fila a fila (cursor / `WHILE` + `sp_RegistrarAuditoria`) | Por conjuntos (`sp_RegistrarAuditoriaLote`) |
|---|---|---|
| Sentencias ejecutadas para N filas | ~4·N (SELECT, validación, UPDATE, INSERT por fila) | 3, sin importar N |
| Rendimiento | Crece linealmente y con mucha sobrecarga por llamada, bloqueos y registro en el log | El optimizador elige el mejor plan para todo el lote |
| Duración de bloqueos | Más larga: la transacción del `INSERT` queda abierta mientras se recorren las filas | Más corta |
| Código | Más largo (cursor, `FETCH`, variables, cierre) | Más corto y declarativo |
| Validación de stock | Por fila; un error a la mitad revierte todo de todas formas | Del lote completo antes de modificar nada |
| Cuándo conviene | Lógica que de verdad depende de cada fila: llamar a un sistema externo, enviar un correo, reglas que cambian según la fila anterior | Casi todo lo demás en SQL |

Conclusión: en un trigger, el procesamiento por conjuntos es la opción correcta. Además de ser más rápido, es la única forma de que el trigger sea correcto con inserciones múltiples sin agregar un cursor.

## 3. Reto avanzado: Inventario

```sql
CREATE TABLE dbo.Inventario(
    Producto            VARCHAR(100) PRIMARY KEY,
    Existencias         INT NOT NULL CONSTRAINT CK_Inventario_Existencias CHECK (Existencias >= 0),
    UltimaActualizacion DATETIME NOT NULL DEFAULT GETDATE()
);
```

Cada venta pasa por el trigger, que llama a `sp_RegistrarAuditoriaLote`; este descuenta las existencias y registra la auditoría.

Si un producto no existe en `Inventario` o no hay existencias suficientes, el procedimiento lanza `THROW 50001`. Como el trigger corre **dentro de la transacción del `INSERT`**, el error revierte todo: la venta, el descuento y la auditoría. No quedan datos a medias. El `CHECK (Existencias >= 0)` es una segunda línea de defensa por si alguien modifica la tabla a mano.

`test_data.sql` lo comprueba intentando vender 999 laptops: la venta se rechaza y Laptop se queda en 17 existencias.

## 4. Flujo de los workflows

### `deploy.yml`
1. `actions/checkout@v4` descarga el repositorio.
2. Verifica que el secret exista.
3. `docker run` inicia SQL Server con las variables de entorno y monta `sql/`.
4. Un ciclo de hasta 30 intentos (5 s cada uno) espera a que el servidor responda a `SELECT 1`. SQL Server tarda unos segundos en arrancar después de que el contenedor inicia.
5. Ejecuta los cinco scripts en orden con `sqlcmd -b`. Si una verificación de `test_data.sql` falla, el job queda en rojo.
6. Si algo falló, imprime los logs del contenedor; al final siempre lo elimina.

### `report.yml`
1. Mismo arranque que `deploy.yml`.
2. Ejecuta una consulta que une `Ventas`, `AuditoriaVentas` e `Inventario` y la exporta con `sqlcmd -s "," -W -o`.
3. Elimina con `sed` la línea de guiones que `sqlcmd` agrega bajo los encabezados.
4. Publica `reporte_ventas.csv` con `actions/upload-artifact@v4` (retención: 30 días).

Programación: `cron: '0 13 * * 1'` = lunes 13:00 UTC (7:00 en el centro de México). GitHub usa UTC y puede retrasar las ejecuciones programadas varios minutos.

## 5. Limitaciones y mejoras posibles

- **La base es efímera:** cada ejecución crea un contenedor nuevo y lo destruye al final. El reporte refleja los datos de prueba, no un historial real. En un entorno real, el workflow programado se conectaría a un servidor persistente (por ejemplo, Azure SQL) usando un secret con la cadena de conexión.
- **Uso de `sa`:** se usa la cuenta administradora por simplicidad. En producción se crearía un usuario con permisos mínimos.
- **Integridad referencial:** `AuditoriaVentas.VentaID` no tiene llave foránea hacia `Ventas`; se respetó el esquema del enunciado. Agregarla es una mejora directa.
- **Workflows programados:** solo corren desde la rama por defecto, y GitHub los desactiva en repositorios públicos sin actividad por 60 días.
