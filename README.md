# Proyecto Integrador: GitHub Actions + Docker + Microsoft SQL Server

Autor: Fernando Otero Muñiz (183246)

Integración continua que levanta SQL Server 2022 en un contenedor Docker dentro de GitHub Actions, crea la base `EmpresaDB` y ejecuta tablas, procedimientos almacenados, un trigger y pruebas automáticas. Un segundo workflow programado genera un reporte CSV y lo publica como Artifact.

## Estructura

```
proyecto-sqlserver-actions
├── .github/workflows
│   ├── deploy.yml        # CI: crea la BD y ejecuta las pruebas en cada push
│   └── report.yml        # Programado: genera reporte_ventas.csv como Artifact
├── sql
│   ├── create_database.sql
│   ├── create_tables.sql     # Ventas, AuditoriaVentas, Inventario, tipo TipoVentas
│   ├── create_procedure.sql  # sp_RegistrarAuditoria (fila a fila) y sp_RegistrarAuditoriaLote (conjuntos)
│   ├── create_trigger.sql    # trg_AuditarVenta, soporta inserciones múltiples
│   └── test_data.sql         # Datos de prueba + verificaciones automáticas
├── docs
│   └── documento_tecnico.md
└── README.md
```

## Configuración

1. Crear el repositorio y subir estos archivos a la rama `main`.
2. En GitHub: **Settings → Secrets and variables → Actions → New repository secret**
   - Nombre: `MSSQL_SA_PASSWORD`
   - Valor: `Str0ngP@ssword2026!`
3. Hacer push a `main` (o ir a **Actions → Deploy SQL Server → Run workflow**).
4. Para el reporte: **Actions → Reporte CSV programado → Run workflow**. Al terminar, el CSV aparece en la sección **Artifacts** de la ejecución. También corre solo cada lunes a las 7:00 (hora del centro de México).

## Qué prueba el workflow

`test_data.sql` falla el job (gracias a `sqlcmd -b`) si algo no cuadra:

| Prueba | Resultado esperado |
|---|---|
| 2 inserciones individuales (enunciado) | 2 ventas, 2 auditorías |
| 1 `INSERT` con 3 filas | 3 auditorías más (total 5 = 5 ventas) |
| Mismo producto repetido en un `INSERT` | Teclado: 50 − 2 − 1 = 47 |
| Venta de 999 laptops | Rechazada y revertida; Laptop se queda en 17 |

## Evidencias a capturar

1. Secret `MSSQL_SA_PASSWORD` creado (Settings → Secrets).
2. Ejecución de **Deploy SQL Server** en verde.
3. Paso *Ejecutar scripts SQL* desplegado, con "Todas las verificaciones pasaron" y las tablas resultantes.
4. Ejecución de **Reporte CSV programado** en verde con el Artifact `reporte-ventas-N`.
5. El CSV descargado y abierto.

Ver [docs/documento_tecnico.md](docs/documento_tecnico.md) para la explicación técnica.
