-- Base limpia: no ejecutar junto con otras pruebas de IDs fijos.
EXEC AbrirOrden 1, 3, 'Supervisor', 'supervisor@planta.com'
EXEC AsignarTecnico 1, 1, 3, 'Supervisor', 'supervisor@planta.com'
-- El primer repuesto tiene 3; el segundo tiene 15. Pedir 16 debe revertir todo.
EXEC CerrarOrdenConIntervencion @IdOrden=1,
    @Diagnostico='Prueba de inventario', @NotaTecnica='Prueba de rollback',
    @IdRepuesto=1, @Cantidad=2, @IdRepuesto2=2, @Cantidad2=16,
    @Rol='Tecnico', @Usuario='carlos.mendoza@planta.com'
SELECT * FROM Repuestos
SELECT * FROM Ordenes
SELECT * FROM Intervenciones
SELECT * FROM IntervencionesNotas
SELECT * FROM Consumos
SELECT * FROM RegistroErrores
-- Esperado: existencias originales (3,15,8), orden Asignada, cero intervención/consumos/notas y un error.
