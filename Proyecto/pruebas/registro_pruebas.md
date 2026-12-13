# Registro de cambios y pruebas

| Prueba | Inicio | Idea / cambio | Ejecución | Resultado esperado | Resultado obtenido (SQL / integración) |
|---|---|---|---|---|---|
| P01 Identificadores | Python calculaba MAX + 1 | IDENTITY en tres tablas y SEQUENCE para folios | Abrir y cerrar órdenes; consultar Ordenes, Intervenciones y Consumos | IDs automáticos, folios únicos y relaciones válidas | Pendiente |
| P02 Integridad | Columnas sin UNIQUE y algunos tipos diferentes a la rúbrica | UNIQUE, NOT NULL, BIGINT, DATETIME2 y TINYINT | Crear tablas y ejecutar flujo | Valores válidos; stock nunca negativo | Pendiente |
| P03 Cierre | Se recibían IDs de intervención y consumo | Recuperar intervención por IdOrden único mediante INSERT SELECT, cifrar y descontar hasta tres repuestos dentro de la transacción | pruebas_sql.sql | Cierre completo y evidencia cifrada | Pendiente |
| P04 Propiedad | Un técnico podía intentar operar órdenes ajenas | Validar correo y técnico activo en Django y SQL | Ejecutar el intento de Laura sobre orden de Carlos | Rechazo; la orden permanece asignada | Pendiente |
| P05 Descifrado | La consulta dependía de que la llave estuviera cerrada | Separar SELECT autorizado del SELECT sin texto legible | Ejecutar consultas con supervisor, técnico propietario, otro técnico e invitado | Texto solo para autorizados; otro técnico sin registros | Pendiente |
| P06 Reportes | Faltaba DENSE_RANK y PIVOT usaba apertura | Agregar clasificación requerida y usar fecha de intervención | EXEC ReporteFallasPorArea y EXEC ReporteCierresPivot con inicio/fin del año | Posiciones por total de fallas y cierres por mes real | Pendiente |
| P07 Inventario | Pruebas consecutivas | Conservar CHECK, transacción y ROLLBACK | pruebas_sql.sql | 1 pieza, cierre rechazado sin registros parciales | Pendiente |
| P08 Concurrencia | No había superposición demostrada | Dos ventanas SSMS | concurrencia.md | Una confirmación, una reversión, 1 pieza | Pendiente |
| P09 Índices | Tres índices sin evidencia | Comparar los planes sobre los mismos datos | Ctrl+M, consultas de abajo antes y después de crear índices | Comparación real de operadores y costos | Pendiente |
| P10 Aplicación | Formularios visibles para cualquier rol | Mostrar opciones por rol, validar entradas, sincronizar EXEC | Abrir, asignar, cerrar y consultar desde cuentas separadas | Flujo completo; acceso ajeno rechazado | Pendiente |

## Comparación de índices

Omitir sección 7 de SQLProyecto.sql durante instalación limpia. Usar el mismo conjunto de datos para las dos mediciones. En SSMS activar plan de ejecución real (Ctrl+M), ejecutar:

```sql
SELECT * FROM Tecnicos WHERE Correo = 'carlos.mendoza@planta.com'
SELECT * FROM Ordenes WHERE Estado = 'Cerrada' AND Apertura >= '2026-01-01'
```

Guardar captura del plan. Ejecutar sección 7 del SQL principal, repetir ambas consultas y guardar captura. Con pocos registros, SQL Server puede elegir el mismo plan o usar el índice generado por UNIQUE; no afirmar una mejora que el plan no muestre.

## Referencias de clase y excepciones

- IDENTITY: SQLPractica7.sql, SQLPractica8.sql, SQLPractica9.sql, SQLPractica10.sql, SQLPractica11.sql.
- SEQUENCE y NEXT VALUE FOR: SQL_EjemploClase11.sql.
- SELECT, JOIN, COUNT, MONTH, procedimientos, transacciones y TRY/CATCH: SQLPractica4.sql, SQLPractica5.sql y otras prácticas.
- Fragmentación: SQL_EjemploClase9.sql y SQL_Ejemplo9.txt.
- AES_256: cifrado.txt y el requisito del proyecto.
- DENSE_RANK, BIGINT, UNIQUE, DATETIME2 y TINYINT: explícitos en el documento de requisitos.
- Sin DECLARE ni asignaciones de variables locales: el folio se obtiene directamente mediante NEXT VALUE FOR (SQL_EjemploClase11.sql); las notas y consumos se enlazan con INSERT SELECT (SQL_EjemploClase9.sql) por IdOrden único. MAX se usa únicamente para identificar auditorías, nunca para generar IDs.
- CURRENT_USER: no aparece en las prácticas; necesario para capturar el usuario de SQL Server solicitado en requisito 4. IF/ELSE y condiciones de validación materializan las reglas de negocio y permisos exigidos. Las comprobaciones de permiso no sustituyen la configuración de acceso de SQL Server.
- PIVOT y DENSE_RANK: exigidos en el documento; rango de fecha con parámetros (práctica 5) y MONTH (práctica 4). El índice UNIQUE del correo puede afectar la comparación del índice explícito.
- Decisiones: correo único para asociar cuenta y técnico, una intervención de cierre por orden, IDs manuales en catálogos, hasta tres tipos de repuesto y rol administrador operativo como en el original.

## Pruebas aisladas de Django

Ejecutadas con Django 6.1.3 extraído del ZIP original y configuración de pruebas sin SQL Server. `manage.py check` sin incidencias. Ocho pruebas: compilación de plantillas, rechazo de invitado, rechazo de cierre por supervisor, rechazo de reportes al técnico, agrupación y parámetros de consumos, rechazo de cantidad inválida y dos pruebas de resultados del procedimiento simulado. Resultado: 8/8 correctas. Las pruebas SQL, ODBC y web integradas siguen pendientes.

## Prueba adicional: varios consumos

En base limpia, ejecutar `rollback_varios_repuestos.sql`. Si el segundo repuesto no alcanza, el primer descuento, el consumo y la intervención también deben revertirse. Capturar datos antes y después; no asumir el resultado sin ejecutar.
