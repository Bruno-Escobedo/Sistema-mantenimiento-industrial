# Prueba de concurrencia

## Inicio e idea

Repuesto REP-ROD-001: 3 piezas. Carlos y Laura necesitan 2 cada uno para dos órdenes distintas. La prueba consecutiva del original no confirma que las transacciones se superpongan.

## Preparación

Usar una instalación nueva de prueba, con los catálogos del SQL principal y sin órdenes. No ejecutar antes pruebas_sql.sql. En SSMS, ejecutar:

```sql
EXEC AbrirOrden 2, 3, 'Supervisor', 'supervisor@planta.com'
EXEC AsignarTecnico 1, 1, 3, 'Supervisor', 'supervisor@planta.com'
EXEC AbrirOrden 3, 2, 'Supervisor', 'supervisor@planta.com'
EXEC AsignarTecnico 2, 2, 2, 'Supervisor', 'supervisor@planta.com'
SELECT * FROM Ordenes
SELECT * FROM Repuestos
```

Confirmar los identificadores, técnicos y las 3 piezas antes de continuar. Si los IDs no son 1 y 2, ajustar los EXEC de acuerdo con el SELECT.

## Ejecución: dos conexiones independientes

Abrir dos ventanas New Query de SSMS apuntando a la misma base de prueba. No utilizar dos bloques dentro de la misma conexión.

### Ventana A (Carlos)

```sql
BEGIN TRANSACTION
EXEC CerrarOrdenConIntervencion
    @IdOrden = 1,
    @Diagnostico = 'Desgaste de rodamiento',
    @NotaTecnica = 'Cambio de dos piezas',
    @IdRepuesto = 1,
    @Cantidad = 2,
    @Rol = 'Tecnico',
    @Usuario = 'carlos.mendoza@planta.com'
```

Ejecutar únicamente este bloque. Si aparece un error, detener la prueba; no ejecutar COMMIT. Si termina correctamente, la transacción exterior permanece abierta: el COMMIT interno del procedimiento no confirma todavía la transacción exterior.

### Ventana B (Laura)

```sql
EXEC CerrarOrdenConIntervencion
    @IdOrden = 2,
    @Diagnostico = 'Vibracion de eje',
    @NotaTecnica = 'Cambio de dos piezas',
    @IdRepuesto = 1,
    @Cantidad = 2,
    @Rol = 'Tecnico',
    @Usuario = 'laura.gomez@planta.com'
```

Ejecutar mientras la ventana A mantiene la transacción abierta. B debería esperar por los bloqueos. Capturar evidencia de la espera. Volver a A y ejecutar solamente:

```sql
COMMIT TRANSACTION
```

La ventana B debería terminar con un error de inventario y ROLLBACK. Si se interrumpe la prueba, no dejar A abierta; revertir la transacción pendiente en esa sesión antes de reintentar. No usar este procedimiento en una base de producción.

### Verificación

Cuando ambas sesiones hayan terminado:

```sql
SELECT * FROM Repuestos WHERE IdRepuesto = 1
SELECT * FROM Ordenes
SELECT * FROM Intervenciones
SELECT * FROM IntervencionesNotas
SELECT * FROM Consumos
SELECT * FROM RegistroErrores
SELECT * FROM AuditoriaRepuestos
```

## Resultado esperado

Una pieza restante; una orden cerrada, otra asignada; una intervención y un consumo de 2 piezas; no quedan registros parciales del cierre rechazado. El error se registra después del ROLLBACK. Los identificadores IDENTITY pueden presentar saltos tras un intento revertido; eso no significa que queden registros parciales.

Resultado obtenido: pendiente de ejecución y captura. No se han simulado evidencias reales.
