-- Ejecutar después de crear las tablas y cargar catálogos. Base limpia sin órdenes.
-- USE MantenimientoIndustrial por separado si es necesario.

-- Flujo completo: Abrir -> Asignar -> Cerrar con intervención cifrada
EXEC AbrirOrden 1, 3, 'Supervisor', 'supervisor@planta.com'
EXEC AsignarTecnico 1, 1, 4, 'Supervisor', 'supervisor@planta.com'
EXEC CerrarOrdenConIntervencion 
    @IdOrden = 1,
    @Diagnostico = 'Falla en sensor optico de banda transportadora',
    @NotaTecnica = 'Se reemplazo sensor y se calibro voltaje a 24V',
    @IdRepuesto = 2,
    @Cantidad = 2,
    @Rol = 'Tecnico',
    @Usuario = 'carlos.mendoza@planta.com',
    @IdRepuesto2 = 3,
    @Cantidad2 = 1

-- Consulta con rol autorizado (descifra) vs rol sin permiso (devuelve NULL)
EXEC ConsultarIntervencionDescifrada 1, 'Supervisor'
EXEC ConsultarIntervencionDescifrada 1, 'SinPermiso'
EXEC ConsultarIntervencionDescifrada 1, 'Tecnico', 'carlos.mendoza@planta.com'
EXEC ConsultarIntervencionDescifrada 1, 'Tecnico', 'laura.gomez@planta.com'

-- Reportes analíticos
EXEC HistorialEquipos
EXEC ReporteFallasPorArea
-- Ajustar estas fechas al año en que se realiza la prueba.
EXEC ReporteCierresPivot '2026-01-01', '2027-01-01'

-- Prueba consecutiva de inventario (NO es concurrencia real).
-- Para concurrencia real, usar las instrucciones en pruebas/concurrencia.md en una instalación limpia.
EXEC AbrirOrden 2, 3, 'Supervisor', 'supervisor@planta.com'
EXEC AsignarTecnico 2, 1, 3, 'Supervisor', 'supervisor@planta.com'

EXEC AbrirOrden 3, 2, 'Supervisor', 'supervisor@planta.com'
EXEC AsignarTecnico 3, 2, 2, 'Supervisor', 'supervisor@planta.com'

-- Prueba de propiedad: Laura no puede cerrar la orden de Carlos.
EXEC CerrarOrdenConIntervencion @IdOrden = 2, @Diagnostico = 'Prueba', @NotaTecnica = 'Prueba', @Rol = 'Tecnico', @Usuario = 'laura.gomez@planta.com'

-- Técnico 1 consume 2 piezas (quedan 3 - 2 = 1 pieza) -> COMMIT
EXEC CerrarOrdenConIntervencion 
    @IdOrden = 2,
    @Diagnostico = 'Desgaste de rodamiento principal',
    @NotaTecnica = 'Cambio de 2 rodamientos REP-ROD-001',
    @IdRepuesto = 1,
    @Cantidad = 2,
    @Rol = 'Tecnico',
    @Usuario = 'carlos.mendoza@planta.com'

-- Técnico 2 intenta consumir 2 piezas cuando solo queda 1 -> ROLLBACK y registro en RegistroErrores
EXEC CerrarOrdenConIntervencion 
    @IdOrden = 3,
    @Diagnostico = 'Vibracion en eje de prensa',
    @NotaTecnica = 'Intento de cambio de 2 rodamientos REP-ROD-001',
    @IdRepuesto = 1,
    @Cantidad = 2,
    @Rol = 'Tecnico',
    @Usuario = 'laura.gomez@planta.com'

-- Prueba de cuenta sin permiso intentando operar
EXEC AbrirOrden 4, 2, 'SinPermiso', 'invitado@planta.com'

-- Verificación final de tablas, auditoría y errores
SELECT * FROM Repuestos
SELECT * FROM Ordenes
SELECT * FROM Equipos
SELECT * FROM RegistroErrores
SELECT * FROM AuditoriaOrdenes
SELECT * FROM AuditoriaIntervenciones
SELECT * FROM AuditoriaRepuestos

-- Consultas para validar uso de índices (Activar Ctrl+M en SSMS)
SELECT * FROM Tecnicos WHERE Correo = 'carlos.mendoza@planta.com'
SELECT * FROM Ordenes WHERE Estado = 'Cerrada' AND Apertura >= '2026-01-01'