-- 1. CREACIÓN DE LA BASE DE DATOS
-- Sistema de mantenimiento industrial: administra equipos, técnicos, órdenes,
-- intervenciones, inventario de repuestos y auditoría de operaciones.
-- Script T-SQL para SQL Server. Las consultas finales son pruebas manuales,
-- no un único bloque de instalación.
CREATE DATABASE MantenimientoIndustrial

-- Selecciona la base de datos en la que se crearán los objetos siguientes.
USE MantenimientoIndustrial

-- 2. Se conservan CertificadoMantenimiento y ClaveMantenimiento.

-- Crear llave maestra
-- La llave maestra protege las claves privadas de los certificados de la base.
-- La contraseña se conserva del original; no debe exponerse en producción.
CREATE MASTER KEY
ENCRYPTION BY PASSWORD = 'seguridad123#fuerte'

-- Crear certificado
-- El certificado protege la clave simétrica utilizada para cifrar las notas técnicas.
CREATE CERTIFICATE CertificadoMantenimiento
WITH SUBJECT = 'Certificado para cifrar'

-- Crear clave simetrica
-- AES_256 cifra y descifra los datos con una clave simétrica de 256 bits.
CREATE SYMMETRIC KEY ClaveMantenimiento
WITH ALGORITHM = AES_256
ENCRYPTION BY CERTIFICATE CertificadoMantenimiento;

-- 3. SECUENCIA PARA FOLIOS
-- Genera folios consecutivos desde 1000, independientemente del ID de la orden.
-- NEXT VALUE FOR obtiene el siguiente folio; pueden existir saltos por reversiones.
CREATE SEQUENCE seq_FolioOrden
    AS BIGINT
    START WITH 1000
    INCREMENT BY 1
    MINVALUE 1000

-- 4. ELIMINACIÓN PREVIA DE TABLAS
-- Elimina primero las tablas dependientes para respetar las claves foráneas.
-- Advertencia: DROP TABLE elimina también los datos almacenados.
DROP TABLE IF EXISTS RegistroErrores
DROP TABLE IF EXISTS AuditoriaRepuestos
DROP TABLE IF EXISTS AuditoriaIntervenciones
DROP TABLE IF EXISTS AuditoriaOrdenes
DROP TABLE IF EXISTS Consumos
DROP TABLE IF EXISTS IntervencionesNotas
DROP TABLE IF EXISTS Intervenciones
DROP TABLE IF EXISTS Ordenes
DROP TABLE IF EXISTS Repuestos
DROP TABLE IF EXISTS Tecnicos
DROP TABLE IF EXISTS Equipos
DROP TABLE IF EXISTS Areas

-- 5. TABLAS PRINCIPALES Y FRAGMENTACIÓN VERTICAL
-- Catálogo de áreas de la planta. El nombre es obligatorio y no se puede repetir.
CREATE TABLE Areas
(
    IdArea INT PRIMARY KEY,
    Nombre NVARCHAR(80) NOT NULL UNIQUE
)

-- Catálogo de equipos: cada equipo pertenece a un área y tiene un código único.
CREATE TABLE Equipos 
(
    IdEquipo INT PRIMARY KEY,
    IdArea INT NOT NULL,
    Codigo VARCHAR(20) NOT NULL UNIQUE,
    -- CHECK limita el estado a los tres valores definidos para el equipo.
    Estado VARCHAR(20) NOT NULL CHECK (Estado IN ('Operativo', 'En Mantenimiento', 'Fuera de Servicio')),
    FOREIGN KEY (IdArea) REFERENCES Areas(IdArea)
)

-- Catálogo de técnicos: el correo identifica al técnico y Activo indica su disponibilidad (1 o 0).
CREATE TABLE Tecnicos
(
    IdTecnico INT PRIMARY KEY,
    Nombre NVARCHAR(100) NOT NULL,
    Correo VARCHAR(150) NOT NULL UNIQUE,
    Activo BIT NOT NULL
)

-- Registro de órdenes de mantenimiento. IDENTITY genera el identificador interno;
-- el folio se asigna mediante la secuencia al abrir una orden.
CREATE TABLE Ordenes
(
    IdOrden INT IDENTITY(1,1) PRIMARY KEY,
    Folio BIGINT NOT NULL UNIQUE,
    IdEquipo INT NOT NULL,
    -- El técnico puede ser NULL mientras la orden no tenga asignación.
    IdTecnico INT NULL,
    Apertura DATETIME2 NOT NULL DEFAULT GETDATE(),
    Estado VARCHAR(20) NOT NULL CHECK (Estado IN ('Abierta', 'Asignada', 'Cerrada')),
    -- La prioridad se limita a cuatro niveles mediante CHECK.
    Prioridad TINYINT NOT NULL CHECK (Prioridad BETWEEN 1 AND 4),
    -- Si no se proporciona usuario, CURRENT_USER registra el usuario actual de la base.
    UsuarioApertura NVARCHAR(254) NOT NULL DEFAULT CURRENT_USER,
    FOREIGN KEY (IdEquipo) REFERENCES Equipos(IdEquipo),
    FOREIGN KEY (IdTecnico) REFERENCES Tecnicos(IdTecnico)
)

-- Fragmentación Vertical: Datos operativos de la intervención
-- Se separan los datos operativos de las notas sensibles en dos tablas.
-- UNIQUE en IdOrden permite como máximo una intervención por orden.
CREATE TABLE Intervenciones 
(
    IdIntervencion INT IDENTITY(1,1) PRIMARY KEY,
    IdOrden INT NOT NULL UNIQUE,
    Fecha DATETIME2 NOT NULL DEFAULT GETDATE(),
    FOREIGN KEY (IdOrden) REFERENCES Ordenes(IdOrden)
)

-- Fragmentación Vertical: Evidencia técnica cifrada
-- Usa la misma clave primaria de Intervenciones como clave foránea (relación 1 a 0/1).
-- VARBINARY guarda el resultado binario del cifrado, no el texto en claro.
CREATE TABLE IntervencionesNotas 
(
    IdIntervencion INT PRIMARY KEY,
    Diagnostico VARBINARY(8000) NOT NULL,
    NotaTecnica VARBINARY(8000) NOT NULL,
    FOREIGN KEY (IdIntervencion) REFERENCES Intervenciones(IdIntervencion)
)

-- Inventario de repuestos identificado por SKU; CHECK impide existencias negativas.
CREATE TABLE Repuestos 
(
    IdRepuesto INT PRIMARY KEY,
    SKU VARCHAR(30) NOT NULL UNIQUE,
    Existencia INT NOT NULL CONSTRAINT CK_Repuestos_Existencia CHECK (Existencia >= 0)
)

-- Registra qué repuesto y qué cantidad se utilizaron en cada intervención.
CREATE TABLE Consumos 
(
    IdConsumo INT IDENTITY(1,1) PRIMARY KEY,
    IdIntervencion INT NOT NULL,
    IdRepuesto INT NOT NULL,
    Cantidad INT NOT NULL CHECK (Cantidad > 0),
    FOREIGN KEY (IdIntervencion) REFERENCES Intervenciones(IdIntervencion),
    FOREIGN KEY (IdRepuesto) REFERENCES Repuestos(IdRepuesto)
)


-- 6. TABLAS DE AUDITORÍA Y REGISTRO DE ERRORES
-- Historial de inserciones, actualizaciones y eliminaciones de órdenes.
-- Guarda valores anteriores y nuevos, usuario de aplicación, usuario SQL y fecha.
CREATE TABLE AuditoriaOrdenes
(
    IdRegistro INT IDENTITY(1,1) PRIMARY KEY,
    IdOrden INT,
    Operacion VARCHAR(20),
    FolioAnterior BIGINT,
    FolioNuevo BIGINT,
    EquipoAnterior INT,
    EquipoNuevo INT,
    AperturaAnterior DATETIME2,
    AperturaNueva DATETIME2,
    EstadoAnterior VARCHAR(20),
    EstadoNuevo VARCHAR(20),
    TecnicoAnterior INT,
    TecnicoNuevo INT,
    PrioridadAnterior INT,
    PrioridadNueva INT,
    Usuario NVARCHAR(254),
    UsuarioSQL NVARCHAR(254) DEFAULT CURRENT_USER,
    Fecha DATETIME DEFAULT GETDATE()
)

-- Historial de cambios de las intervenciones: conserva orden y fecha antes y después.
CREATE TABLE AuditoriaIntervenciones 
(
    IdRegistro INT IDENTITY(1,1) PRIMARY KEY,
    IdIntervencion INT,
    IdOrden INT,
    OrdenAnterior INT,
    OrdenNueva INT,
    Operacion VARCHAR(20),
    FechaAnterior DATETIME2,
    FechaNueva DATETIME2,
    Usuario NVARCHAR(254),
    UsuarioSQL NVARCHAR(254) DEFAULT CURRENT_USER,
    Fecha DATETIME DEFAULT GETDATE()
)

--
-- Historial de cambios de repuestos: registra SKU y existencias anteriores y nuevas.
CREATE TABLE AuditoriaRepuestos 
(
    IdRegistro INT IDENTITY(1,1) PRIMARY KEY,
    IdRepuesto INT,
    Operacion VARCHAR(20),
    SKUAnterior VARCHAR(30),
    SKUNuevo VARCHAR(30),
    ExistenciaAnterior INT,
    ExistenciaNueva INT,
    Usuario NVARCHAR(254),
    UsuarioSQL NVARCHAR(254) DEFAULT CURRENT_USER,
    Fecha DATETIME DEFAULT GETDATE()
)

-- Bitácora de errores de los procedimientos, con mensaje, usuario y fecha.
CREATE TABLE RegistroErrores 
(
    IdError INT IDENTITY(1,1) PRIMARY KEY,
    Procedimiento NVARCHAR(100),
    MensajeError NVARCHAR(4000),
    Usuario NVARCHAR(254),
    UsuarioSQL NVARCHAR(254) DEFAULT CURRENT_USER,
    Fecha DATETIME DEFAULT GETDATE()
)

-- 7. ÍNDICES REQUERIDOS (omitir este bloque inicialmente si se compararán planes)
-- Índice no agrupado para búsquedas por correo de técnico.
-- La restricción UNIQUE de Correo ya crea un índice único; este índice puede ser redundante.
CREATE INDEX IndiceCorreoTecnico
ON Tecnicos(Correo)

-- Facilita búsquedas y filtros por el estado de las órdenes.
CREATE INDEX IndiceEstadoOrden
ON Ordenes(Estado)

-- Facilita consultas por fecha de apertura y rangos temporales.
CREATE INDEX IndiceAperturaOrden
ON Ordenes(Apertura)

-- 8. TRIGGERS DE AUDITORÍA Y ACTUALIZACIÓN DE EQUIPO
-- AFTER INSERT se ejecuta después de insertar órdenes.
-- inserted contiene las filas nuevas; los campos anteriores se registran como NULL.
CREATE TRIGGER tgr_ins_Ordenes
ON Ordenes
AFTER INSERT
AS
BEGIN
    INSERT INTO AuditoriaOrdenes (IdOrden, Operacion, FolioAnterior, FolioNuevo, EquipoAnterior, EquipoNuevo, AperturaAnterior, AperturaNueva, EstadoAnterior, EstadoNuevo, TecnicoAnterior, TecnicoNuevo, PrioridadAnterior, PrioridadNueva, Usuario)
    SELECT IdOrden, 'INSERT', NULL, Folio, NULL, IdEquipo, NULL, Apertura, NULL, Estado, NULL, IdTecnico, NULL, Prioridad, UsuarioApertura
    FROM inserted

    -- Marca en mantenimiento los equipos de las órdenes nuevas abiertas o asignadas.
    UPDATE Equipos
    SET Estado = 'En Mantenimiento'
    WHERE IdEquipo IN (SELECT IdEquipo FROM inserted WHERE Estado IN ('Abierta', 'Asignada'))
END

-- AFTER UPDATE registra los cambios comparando las filas de inserted y deleted.
CREATE TRIGGER tgr_act_Ordenes
ON Ordenes
AFTER UPDATE
AS
BEGIN
    -- Relaciona la versión anterior y nueva de cada orden mediante IdOrden.
    INSERT INTO AuditoriaOrdenes (IdOrden, Operacion, FolioAnterior, FolioNuevo, EquipoAnterior, EquipoNuevo, AperturaAnterior, AperturaNueva, EstadoAnterior, EstadoNuevo, TecnicoAnterior, TecnicoNuevo, PrioridadAnterior, PrioridadNueva, Usuario)
    SELECT i.IdOrden, 'UPDATE', d.Folio, i.Folio, d.IdEquipo, i.IdEquipo, d.Apertura, i.Apertura, d.Estado, i.Estado, d.IdTecnico, i.IdTecnico, d.Prioridad, i.Prioridad, CURRENT_USER
    FROM inserted i
    INNER JOIN deleted d ON i.IdOrden = d.IdOrden

    -- Al cerrar una orden, actualiza el equipo según las órdenes que sigan abiertas
    -- Si se cierra una orden y no hay otras activas para el equipo, lo marca operativo.
    UPDATE Equipos
    SET Estado = 'Operativo'
    WHERE IdEquipo IN (SELECT IdEquipo FROM inserted WHERE Estado = 'Cerrada')
      AND IdEquipo NOT IN (SELECT IdEquipo FROM Ordenes WHERE Estado IN ('Abierta', 'Asignada'))

    -- Si aún hay órdenes abiertas o asignadas, el equipo permanece en mantenimiento.
    UPDATE Equipos
    SET Estado = 'En Mantenimiento'
    WHERE IdEquipo IN (SELECT IdEquipo FROM inserted WHERE Estado = 'Cerrada')
      AND IdEquipo IN (SELECT IdEquipo FROM Ordenes WHERE Estado IN ('Abierta', 'Asignada'))
END

-- AFTER DELETE guarda los valores de las órdenes eliminadas a partir de deleted.
CREATE TRIGGER tgr_eli_Ordenes
ON Ordenes
AFTER DELETE
AS
BEGIN
    INSERT INTO AuditoriaOrdenes (IdOrden, Operacion, FolioAnterior, FolioNuevo, EquipoAnterior, EquipoNuevo, AperturaAnterior, AperturaNueva, EstadoAnterior, EstadoNuevo, TecnicoAnterior, TecnicoNuevo, PrioridadAnterior, PrioridadNueva, Usuario)
    SELECT IdOrden, 'DELETE', Folio, NULL, IdEquipo, NULL, Apertura, NULL, Estado, NULL, IdTecnico, NULL, Prioridad, NULL, CURRENT_USER
    FROM deleted

    -- Devuelve el equipo a operativo si se eliminó una orden activa y no quedan otras.
    UPDATE Equipos
    SET Estado = 'Operativo'
    WHERE IdEquipo IN (SELECT IdEquipo FROM deleted WHERE Estado IN ('Abierta', 'Asignada'))
      AND IdEquipo NOT IN (SELECT IdEquipo FROM Ordenes WHERE Estado IN ('Abierta', 'Asignada'))
END

-- Registra las intervenciones nuevas; los valores anteriores no existen.
CREATE TRIGGER tgr_ins_Intervenciones
ON Intervenciones
AFTER INSERT
AS
BEGIN
    INSERT INTO AuditoriaIntervenciones (IdIntervencion, IdOrden, OrdenAnterior, OrdenNueva, Operacion, FechaAnterior, FechaNueva, Usuario)
    SELECT IdIntervencion, IdOrden, NULL, IdOrden, 'INSERT', NULL, Fecha, CURRENT_USER
    FROM inserted
END

-- Conserva los datos anteriores y nuevos de las intervenciones modificadas.
CREATE TRIGGER tgr_act_Intervenciones
ON Intervenciones
AFTER UPDATE
AS
BEGIN
    INSERT INTO AuditoriaIntervenciones (IdIntervencion, IdOrden, OrdenAnterior, OrdenNueva, Operacion, FechaAnterior, FechaNueva, Usuario)
    SELECT i.IdIntervencion, i.IdOrden, d.IdOrden, i.IdOrden, 'UPDATE', d.Fecha, i.Fecha, CURRENT_USER
    FROM inserted i
    INNER JOIN deleted d ON i.IdIntervencion = d.IdIntervencion
END

-- Registra los datos de la intervención eliminada aunque ya no esté en su tabla.
CREATE TRIGGER tgr_eli_Intervenciones
ON Intervenciones
AFTER DELETE
AS
BEGIN
    INSERT INTO AuditoriaIntervenciones (IdIntervencion, IdOrden, OrdenAnterior, OrdenNueva, Operacion, FechaAnterior, FechaNueva, Usuario)
    SELECT IdIntervencion, IdOrden, IdOrden, NULL, 'DELETE', Fecha, NULL, CURRENT_USER
    FROM deleted
END

-- Audita la creación de repuestos y su existencia inicial.
CREATE TRIGGER tgr_ins_Repuestos
ON Repuestos
AFTER INSERT
AS
BEGIN
    INSERT INTO AuditoriaRepuestos (IdRepuesto, Operacion, SKUAnterior, SKUNuevo, ExistenciaAnterior, ExistenciaNueva, Usuario)
    SELECT IdRepuesto, 'INSERT', NULL, SKU, NULL, Existencia, CURRENT_USER
    FROM inserted
END

-- Audita las modificaciones del SKU o inventario, incluidos los descuentos por consumo.
CREATE TRIGGER tgr_act_Repuestos
ON Repuestos
AFTER UPDATE
AS
BEGIN
    INSERT INTO AuditoriaRepuestos (IdRepuesto, Operacion, SKUAnterior, SKUNuevo, ExistenciaAnterior, ExistenciaNueva, Usuario)
    SELECT i.IdRepuesto, 'UPDATE', d.SKU, i.SKU, d.Existencia, i.Existencia, CURRENT_USER
    FROM inserted i
    INNER JOIN deleted d ON i.IdRepuesto = d.IdRepuesto
END

-- Audita la eliminación de repuestos con sus últimos valores conocidos.
CREATE TRIGGER tgr_eli_Repuestos
ON Repuestos
AFTER DELETE
AS
BEGIN
    INSERT INTO AuditoriaRepuestos (IdRepuesto, Operacion, SKUAnterior, SKUNuevo, ExistenciaAnterior, ExistenciaNueva, Usuario)
    SELECT IdRepuesto, 'DELETE', SKU, NULL, Existencia, NULL, CURRENT_USER
    FROM deleted
END


-- 9. PROCEDIMIENTOS ALMACENADOS Y CONSULTAS

-- 9.1 Abrir orden con SEQUENCE y TRY/CATCH
-- Recibe equipo, prioridad, rol y usuario para abrir una orden de mantenimiento.
CREATE PROCEDURE AbrirOrden
    @IdEquipo INT,
    @Prioridad INT,
    @Rol NVARCHAR(30),
    @Usuario NVARCHAR(254)
AS
BEGIN
    -- TRY/CATCH maneja errores; la transacción agrupa las operaciones de escritura.
    BEGIN TRY
        BEGIN TRANSACTION

        -- Valida el rol recibido: solo Administrador y Supervisor pueden abrir órdenes.
        IF @Rol IS NULL OR @Rol NOT IN ('Administrador', 'Supervisor')
        BEGIN
            -- Revierte la transacción antes de registrar el error, para conservar la bitácora.
            ROLLBACK TRANSACTION

            INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
            VALUES ('AbrirOrden', 'Acceso denegado: rol sin permiso para abrir ordenes.', @Usuario)

            SELECT 'Acceso denegado: rol sin permiso para abrir ordenes.' AS Error
        END
        ELSE
        BEGIN
            -- Genera el folio, registra la fecha actual y crea la orden abierta sin técnico.
            INSERT INTO Ordenes (Folio, IdEquipo, IdTecnico, Apertura, Estado, Prioridad, UsuarioApertura)
            VALUES (NEXT VALUE FOR seq_FolioOrden, @IdEquipo, NULL, GETDATE(), 'Abierta', @Prioridad, @Usuario)

            -- Confirma los cambios cuando la operación concluye correctamente.
            COMMIT TRANSACTION
        END
    END TRY
    -- Captura errores de ejecución, intenta revertir y devuelve el mensaje al solicitante.
    BEGIN CATCH
        BEGIN TRY
            ROLLBACK TRANSACTION
        END TRY
        BEGIN CATCH
            PRINT 'La transaccion ya fue revertida.'
        END CATCH

        INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
        VALUES ('AbrirOrden', ERROR_MESSAGE(), @Usuario)

        SELECT ERROR_MESSAGE() AS Error
    END CATCH
END

-- 9.2 Asignar técnico activo a una orden abierta
-- Asigna una orden abierta a un técnico activo y establece la prioridad indicada.
CREATE PROCEDURE AsignarTecnico
    @IdOrden INT,
    @IdTecnico INT,
    @Prioridad INT,
    @Rol NVARCHAR(30),
    @Usuario NVARCHAR(254)
AS
BEGIN
    BEGIN TRY
        BEGIN TRANSACTION

        -- Restringe la asignación a los roles Administrador y Supervisor recibidos.
        IF @Rol IS NULL OR @Rol NOT IN ('Administrador', 'Supervisor')
        BEGIN
            ROLLBACK TRANSACTION

            INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
            VALUES ('AsignarTecnico', 'Acceso denegado: rol sin permiso para asignar ordenes.', @Usuario)

            SELECT 'Acceso denegado: rol sin permiso para asignar ordenes.' AS Error
        END
        -- Comprueba que el técnico exista y tenga Activo = 1.
        ELSE IF @IdTecnico NOT IN (SELECT IdTecnico FROM Tecnicos WHERE Activo = 1) OR @IdTecnico IS NULL
        BEGIN
            ROLLBACK TRANSACTION

            INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
            VALUES ('AsignarTecnico', 'El tecnico no existe o se encuentra inactivo.', @Usuario)

            SELECT 'El tecnico no existe o se encuentra inactivo.' AS Error
        END
        -- Comprueba que la orden exista y se encuentre abierta.
        ELSE IF @IdOrden NOT IN (SELECT IdOrden FROM Ordenes WHERE Estado = 'Abierta') OR @IdOrden IS NULL
        BEGIN
            ROLLBACK TRANSACTION

            INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
            VALUES ('AsignarTecnico', 'La orden no existe o no esta en estado Abierta.', @Usuario)

            SELECT 'La orden no existe o no esta en estado Abierta.' AS Error
        END
        ELSE
        BEGIN
            -- Actualiza técnico, prioridad y estado. NoValida no cumple el CHECK de Estado.
            UPDATE Ordenes
            SET IdTecnico = @IdTecnico,
                Prioridad = @Prioridad,
                Estado = CASE WHEN Estado = 'Abierta' THEN 'Asignada' ELSE 'NoValida' END
            WHERE IdOrden = @IdOrden

            -- Completa con el usuario de aplicación el registro de auditoría más reciente de la orden.
            UPDATE AuditoriaOrdenes
            SET Usuario = @Usuario
            WHERE IdRegistro = (SELECT MAX(IdRegistro) FROM AuditoriaOrdenes WHERE IdOrden = @IdOrden)

            COMMIT TRANSACTION
        END
    END TRY
    -- Si falla la asignación, revierte los cambios y registra el error.
    BEGIN CATCH
        BEGIN TRY
            ROLLBACK TRANSACTION
        END TRY
        BEGIN CATCH
            PRINT 'La transaccion ya fue revertida.'
        END CATCH

        INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
        VALUES ('AsignarTecnico', ERROR_MESSAGE(), @Usuario)

        SELECT ERROR_MESSAGE() AS Error
    END CATCH
END

-- 9.3 Cerrar orden en una sola transacción con cifrado y descuento de repuestos
-- Cierra una orden asignada, registra la intervención, descuenta hasta tres repuestos
-- y cifra las notas técnicas. Todas las escrituras se agrupan en una transacción.
CREATE PROCEDURE CerrarOrdenConIntervencion
    @IdOrden INT,
    @Diagnostico NVARCHAR(500),
    @NotaTecnica NVARCHAR(500),
    @IdRepuesto INT = NULL,
    @Cantidad INT = NULL,
    @Rol NVARCHAR(30),
    @Usuario NVARCHAR(254),
    @IdRepuesto2 INT = NULL,
    @Cantidad2 INT = NULL,
    @IdRepuesto3 INT = NULL,
    @Cantidad3 INT = NULL
AS
BEGIN
    BEGIN TRY
        BEGIN TRANSACTION

        -- Solo admite los roles Administrador y Tecnico recibidos.
        IF @Rol IS NULL OR @Rol NOT IN ('Administrador', 'Tecnico')
        BEGIN
            ROLLBACK TRANSACTION

            INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
            VALUES ('CerrarOrdenConIntervencion', 'Acceso denegado: rol sin permiso para cerrar ordenes.', @Usuario)

            SELECT 'Acceso denegado: rol sin permiso para cerrar ordenes.' AS Error
        END
        -- Exige que la orden exista y se encuentre asignada antes de cerrarla.
        ELSE IF @IdOrden NOT IN (SELECT IdOrden FROM Ordenes WHERE Estado = 'Asignada') OR @IdOrden IS NULL
        BEGIN
            ROLLBACK TRANSACTION

            INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
            VALUES ('CerrarOrdenConIntervencion', 'La orden debe estar en estado Asignada para poder cerrarse.', @Usuario)

            SELECT 'La orden debe estar en estado Asignada para poder cerrarse.' AS Error
        END
        -- Si el rol es Tecnico, comprueba el correo del técnico asignado y que esté activo.
        ELSE IF @Rol = 'Tecnico' AND @IdOrden NOT IN (
            SELECT Ordenes.IdOrden FROM Ordenes
            INNER JOIN Tecnicos ON Ordenes.IdTecnico = Tecnicos.IdTecnico
            WHERE Tecnicos.Correo = @Usuario AND Tecnicos.Activo = 1
        )
        BEGIN
            ROLLBACK TRANSACTION
            INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
            VALUES ('CerrarOrdenConIntervencion', 'Acceso denegado: la orden no pertenece al tecnico activo.', @Usuario)
            SELECT 'Acceso denegado: la orden no pertenece al tecnico activo.' AS Error
        END
        -- El diagnóstico y la nota técnica son obligatorios; no se aceptan NULL ni cadenas vacías.
        ELSE IF @Diagnostico IS NULL OR @Diagnostico = '' OR @NotaTecnica IS NULL OR @NotaTecnica = ''
        BEGIN
            ROLLBACK TRANSACTION
            INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
            VALUES ('CerrarOrdenConIntervencion', 'Se requiere diagnostico y nota tecnica.', @Usuario)
            SELECT 'Se requiere diagnostico y nota tecnica.' AS Error
        END
        -- Valida cada pareja repuesto/cantidad: ambos ausentes o ambos presentes con cantidad positiva.
        ELSE IF (@IdRepuesto IS NOT NULL AND (@Cantidad IS NULL OR @Cantidad <= 0)) OR (@IdRepuesto IS NULL AND @Cantidad IS NOT NULL)
             OR (@IdRepuesto2 IS NOT NULL AND (@Cantidad2 IS NULL OR @Cantidad2 <= 0)) OR (@IdRepuesto2 IS NULL AND @Cantidad2 IS NOT NULL)
             OR (@IdRepuesto3 IS NOT NULL AND (@Cantidad3 IS NULL OR @Cantidad3 <= 0)) OR (@IdRepuesto3 IS NULL AND @Cantidad3 IS NOT NULL)
        BEGIN
            ROLLBACK TRANSACTION
            INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
            VALUES ('CerrarOrdenConIntervencion', 'Cantidad o repuesto invalido.', @Usuario)
            SELECT 'Cantidad o repuesto invalido.' AS Error
        END
        -- Comprueba que existan todos los repuestos indicados.
        ELSE IF (@IdRepuesto IS NOT NULL AND @IdRepuesto NOT IN (SELECT IdRepuesto FROM Repuestos)) OR (@IdRepuesto2 IS NOT NULL AND @IdRepuesto2 NOT IN (SELECT IdRepuesto FROM Repuestos)) OR (@IdRepuesto3 IS NOT NULL AND @IdRepuesto3 NOT IN (SELECT IdRepuesto FROM Repuestos))
        BEGIN
            ROLLBACK TRANSACTION

            INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
            VALUES ('CerrarOrdenConIntervencion', 'El repuesto especificado no existe.', @Usuario)

            SELECT 'El repuesto especificado no existe.' AS Error
        END
        ELSE
        BEGIN
            -- Insertar datos operativos de la intervención
            -- Crea la intervención asociada a la orden y registra su fecha.
            INSERT INTO Intervenciones (IdOrden, Fecha)
            VALUES (@IdOrden, GETDATE())

            -- La restricción UNIQUE de IdOrden identifica la intervención, sin MAX + 1 ni variables locales.
            -- Actualiza la auditoría de inserción con el usuario recibido desde la aplicación.
            UPDATE AuditoriaIntervenciones
            SET Usuario = @Usuario
            WHERE IdIntervencion = (SELECT IdIntervencion FROM Intervenciones WHERE IdOrden = @IdOrden)
              AND Operacion = 'INSERT'

            -- La restricción CHECK impide existencias negativas incluso en operaciones simultáneas.
            IF @IdRepuesto IS NOT NULL
            BEGIN
                -- Descuenta las piezas del primer repuesto. CHECK rechaza un saldo negativo.
                UPDATE Repuestos
                SET Existencia = Existencia - @Cantidad
                WHERE IdRepuesto = @IdRepuesto

                -- Asocia al usuario de aplicación con el registro de auditoría más reciente del repuesto.
                UPDATE AuditoriaRepuestos
                SET Usuario = @Usuario
                WHERE IdRegistro = (SELECT MAX(IdRegistro) FROM AuditoriaRepuestos WHERE IdRepuesto = @IdRepuesto)

                -- Registra la cantidad consumida y la intervención a la que pertenece.
                INSERT INTO Consumos (IdIntervencion, IdRepuesto, Cantidad)
                SELECT IdIntervencion, @IdRepuesto, @Cantidad
                FROM Intervenciones WHERE IdOrden = @IdOrden
            END

            -- La restricción CHECK impide existencias negativas incluso en operaciones simultáneas.
            IF @IdRepuesto2 IS NOT NULL
            BEGIN
                -- Repite el descuento para el segundo repuesto, si se indicó.
                UPDATE Repuestos
                SET Existencia = Existencia - @Cantidad2
                WHERE IdRepuesto = @IdRepuesto2

                -- Actualiza la auditoría del segundo repuesto.
                UPDATE AuditoriaRepuestos
                SET Usuario = @Usuario
                WHERE IdRegistro = (SELECT MAX(IdRegistro) FROM AuditoriaRepuestos WHERE IdRepuesto = @IdRepuesto2)

                -- Registra el segundo consumo.
                INSERT INTO Consumos (IdIntervencion, IdRepuesto, Cantidad)
                SELECT IdIntervencion, @IdRepuesto2, @Cantidad2
                FROM Intervenciones WHERE IdOrden = @IdOrden
            END

            -- La restricción CHECK impide existencias negativas incluso en operaciones simultáneas.
            IF @IdRepuesto3 IS NOT NULL
            BEGIN
                -- Repite el descuento para el tercer repuesto, si se indicó.
                UPDATE Repuestos
                SET Existencia = Existencia - @Cantidad3
                WHERE IdRepuesto = @IdRepuesto3

                -- Actualiza la auditoría del tercer repuesto.
                UPDATE AuditoriaRepuestos
                SET Usuario = @Usuario
                WHERE IdRegistro = (SELECT MAX(IdRegistro) FROM AuditoriaRepuestos WHERE IdRepuesto = @IdRepuesto3)

                -- Registra el tercer consumo.
                INSERT INTO Consumos (IdIntervencion, IdRepuesto, Cantidad)
                SELECT IdIntervencion, @IdRepuesto3, @Cantidad3
                FROM Intervenciones WHERE IdOrden = @IdOrden
            END

            -- Cifrar una vez validados y descontados todos los repuestos.
            -- Abre la clave simétrica en la sesión utilizando el certificado que la protege.
            OPEN SYMMETRIC KEY ClaveMantenimiento
            DECRYPTION BY CERTIFICATE CertificadoMantenimiento

            -- Key_GUID identifica la clave; EncryptByKey cifra diagnóstico y nota técnica.
            -- Los datos cifrados se guardan en la tabla separada IntervencionesNotas.
            INSERT INTO IntervencionesNotas (IdIntervencion, Diagnostico, NotaTecnica)
            SELECT IdIntervencion,
                EncryptByKey(Key_GUID('ClaveMantenimiento'), @Diagnostico),
                EncryptByKey(Key_GUID('ClaveMantenimiento'), @NotaTecnica)
            FROM Intervenciones WHERE IdOrden = @IdOrden

            -- Cierra la clave simétrica para que deje de estar abierta en esta sesión.
            CLOSE SYMMETRIC KEY ClaveMantenimiento

            -- Cerrar la orden (dispara trigger que actualiza estado del equipo)
            -- Cambia el estado de la orden; el trigger registra el cambio y actualiza el equipo.
            UPDATE Ordenes
            SET Estado = 'Cerrada'
            WHERE IdOrden = @IdOrden

            -- Asocia al usuario de aplicación con el último registro de auditoría de la orden.
            UPDATE AuditoriaOrdenes
            SET Usuario = @Usuario
            WHERE IdRegistro = (SELECT MAX(IdRegistro) FROM AuditoriaOrdenes WHERE IdOrden = @IdOrden)

            -- Confirma intervención, consumos, inventario, notas y cierre de la orden.
            COMMIT TRANSACTION
        END
    END TRY
    -- Si falla una operación, intenta revertir la transacción completa.
    BEGIN CATCH
        BEGIN TRY
            ROLLBACK TRANSACTION
        END TRY
        BEGIN CATCH
            PRINT 'La transaccion ya fue revertida.'
        END CATCH

        -- Si el error ocurrió al cifrar, cerrar la llave antes de devolver el control.
        BEGIN TRY
            CLOSE SYMMETRIC KEY ClaveMantenimiento
        END TRY
        BEGIN CATCH
            PRINT 'La llave ya estaba cerrada.'
        END CATCH

        -- Se registra el error DESPUÉS de revertir la transacción (sin datos sensibles)
        -- Distingue falta de existencias por el nombre de la restricción; evita divulgar notas sensibles.
        INSERT INTO RegistroErrores (Procedimiento, MensajeError, Usuario)
        VALUES ('CerrarOrdenConIntervencion',
            CASE WHEN ERROR_MESSAGE() LIKE '%CK_Repuestos_Existencia%' THEN 'Existencia insuficiente'
                 ELSE 'No se pudo cerrar la orden. Transaccion revertida.' END, @Usuario)

        SELECT CASE WHEN ERROR_MESSAGE() LIKE '%CK_Repuestos_Existencia%' THEN 'Existencia insuficiente'
                    ELSE 'No se pudo cerrar la orden. Transaccion revertida.' END AS Error
    END CATCH
END


-- 9.4 Consultar notas técnicas descifradas (solo roles autorizados abren la llave)
-- Consulta datos operativos y notas de una intervención por el ID de la orden.
-- El acceso al texto descifrado depende del rol recibido y, para técnicos, de la asignación.
CREATE PROCEDURE ConsultarIntervencionDescifrada
    @IdOrden INT,
    @Rol NVARCHAR(30),
    @Usuario NVARCHAR(254) = NULL
AS
BEGIN
    -- Permite Administrador, Supervisor o el técnico activo asignado a la orden.
    IF @Rol IN ('Administrador', 'Supervisor') OR (@Rol = 'Tecnico' AND @IdOrden IN (
        SELECT Ordenes.IdOrden FROM Ordenes
        INNER JOIN Tecnicos ON Ordenes.IdTecnico = Tecnicos.IdTecnico
        WHERE Tecnicos.Correo = @Usuario AND Tecnicos.Activo = 1
    ))
    BEGIN
        -- Abre la clave simétrica únicamente en esta rama de autorización.
        OPEN SYMMETRIC KEY ClaveMantenimiento
        DECRYPTION BY CERTIFICATE CertificadoMantenimiento

        -- JOIN relaciona orden, equipo, intervención y notas; DecryptByKey recupera el texto.
        SELECT Ordenes.IdOrden, Ordenes.Folio, Equipos.Codigo AS Equipo,
            Intervenciones.IdIntervencion, Intervenciones.Fecha,
            IntervencionesNotas.Diagnostico AS DiagnosticoCifrado,
            CONVERT(NVARCHAR(500), DecryptByKey(IntervencionesNotas.Diagnostico)) AS DiagnosticoLegible,
            CONVERT(NVARCHAR(500), DecryptByKey(IntervencionesNotas.NotaTecnica)) AS NotaTecnicaLegible
        FROM Ordenes
        INNER JOIN Equipos ON Ordenes.IdEquipo = Equipos.IdEquipo
        INNER JOIN Intervenciones ON Ordenes.IdOrden = Intervenciones.IdOrden
        INNER JOIN IntervencionesNotas ON Intervenciones.IdIntervencion = IntervencionesNotas.IdIntervencion
        WHERE Ordenes.IdOrden = @IdOrden

        -- Cierra la clave después de consultar.
        CLOSE SYMMETRIC KEY ClaveMantenimiento
    END
    ELSE
    BEGIN
        -- Para otros roles devuelve información operativa y diagnóstico cifrado,
        -- con notas legibles en NULL. El filtro excluye a un técnico no autorizado.
        SELECT Ordenes.IdOrden, Ordenes.Folio, Equipos.Codigo AS Equipo,
            Intervenciones.IdIntervencion, Intervenciones.Fecha,
            IntervencionesNotas.Diagnostico AS DiagnosticoCifrado,
            NULL AS DiagnosticoLegible, NULL AS NotaTecnicaLegible
        FROM Ordenes
        INNER JOIN Equipos ON Ordenes.IdEquipo = Equipos.IdEquipo
        INNER JOIN Intervenciones ON Ordenes.IdOrden = Intervenciones.IdOrden
        INNER JOIN IntervencionesNotas ON Intervenciones.IdIntervencion = IntervencionesNotas.IdIntervencion
        WHERE Ordenes.IdOrden = @IdOrden
          AND (@Rol IS NULL OR @Rol <> 'Tecnico')
    END
END


-- 9.5 Reporte de fallas por área y equipo (GROUP BY + ORDER BY)
-- Cuenta órdenes por área y equipo para identificar dónde se concentran las fallas.
CREATE PROCEDURE ReporteFallasPorArea
AS
BEGIN
    SELECT 
        Areas.Nombre AS Area,
        Equipos.Codigo AS CodigoEquipo,
        Equipos.Estado AS EstadoActual,
        -- COUNT cuenta órdenes; DENSE_RANK asigna la misma posición a totales iguales sin saltos.
        COUNT(Ordenes.IdOrden) AS TotalFallas,
        DENSE_RANK() OVER (ORDER BY COUNT(Ordenes.IdOrden) DESC) AS Posicion
    -- INNER JOIN incluye equipos que tienen órdenes relacionadas.
    FROM Areas
    INNER JOIN Equipos ON Areas.IdArea = Equipos.IdArea
    INNER JOIN Ordenes ON Equipos.IdEquipo = Ordenes.IdEquipo
    -- Agrupa por área, código y estado actual; ordena de mayor a menor total.
    GROUP BY Areas.Nombre, Equipos.Codigo, Equipos.Estado
    ORDER BY TotalFallas DESC, Areas.Nombre ASC
END

-- 9.6 Historial de equipos con clasificación de prioridad (CASE + JOIN)
-- Consulta el historial de órdenes, equipo, área, técnico, fecha, estado y prioridad.
CREATE PROCEDURE HistorialEquipos
AS
BEGIN
    SELECT 
        Ordenes.IdOrden,
        Ordenes.Folio,
        Areas.Nombre AS Area,
        Equipos.Codigo AS Equipo,
        -- CASE muestra Sin Asignar cuando no hay técnico; si existe, consulta su nombre.
        CASE WHEN Ordenes.IdTecnico IS NULL THEN 'Sin Asignar'
             ELSE (SELECT Nombre FROM Tecnicos WHERE IdTecnico = Ordenes.IdTecnico) END AS Tecnico,
        Ordenes.Apertura,
        Ordenes.Estado,
        Ordenes.Prioridad,
        -- Traduce la prioridad numérica de 1 a 4 a una etiqueta legible.
        CASE Ordenes.Prioridad
            WHEN 1 THEN 'Baja'
            WHEN 2 THEN 'Media'
            WHEN 3 THEN 'Alta'
            WHEN 4 THEN 'Crítica'
            ELSE 'No Definida'
        END AS NivelPrioridad
    FROM Ordenes
    INNER JOIN Equipos ON Ordenes.IdEquipo = Equipos.IdEquipo
    INNER JOIN Areas ON Equipos.IdArea = Areas.IdArea
    -- Presenta primero las órdenes de apertura más reciente.
    ORDER BY Ordenes.Apertura DESC
END

-- 9.7 Reporte PIVOT de cierres por área y mes
-- Reporte mensual de órdenes cerradas por área, para un intervalo de fechas.
CREATE PROCEDURE ReporteCierresPivot
    @Inicio DATE,
    @Fin DATE
AS
BEGIN
    -- Cada columna del resultado representa un mes del año.
    SELECT 
        Area,
        [1] AS Ene,
        [2] AS Feb,
        [3] AS Mar,
        [4] AS Abr,
        [5] AS May,
        [6] AS Jun,
        [7] AS Jul,
        [8] AS Ago,
        [9] AS Sep,
        [10] AS Oct,
        [11] AS Nov,
        [12] AS Dic
    FROM (
        -- Construye la fuente con el área, el número de mes y el ID de la orden cerrada.
        SELECT 
            Areas.Nombre AS Area,
            MONTH(Intervenciones.Fecha) AS Mes,
            Ordenes.IdOrden
        FROM Ordenes
        INNER JOIN Equipos ON Ordenes.IdEquipo = Equipos.IdEquipo
        INNER JOIN Areas ON Equipos.IdArea = Areas.IdArea
        INNER JOIN Intervenciones ON Ordenes.IdOrden = Intervenciones.IdOrden
        -- El intervalo incluye @Inicio y excluye @Fin; usa la fecha de intervención.
        WHERE Ordenes.Estado = 'Cerrada'
          AND Intervenciones.Fecha >= @Inicio AND Intervenciones.Fecha < @Fin
    ) AS Fuente
    -- PIVOT convierte los meses en columnas y cuenta las órdenes de cada área.
    -- Si el rango abarca varios años, agrupa los meses del mismo número.
    PIVOT (
        COUNT(IdOrden)
        FOR Mes IN ([1], [2], [3], [4], [5], [6], [7], [8], [9], [10], [11], [12])
    ) AS TablaPivot
END


-- 10. DATOS INICIALES DE PRUEBA
-- Carga tres áreas de ejemplo.
INSERT INTO Areas (IdArea, Nombre) VALUES
(1, N'Línea de Ensamble'),
(2, N'Prensado Hidráulico'),
(3, 'Pintura y Acabados')

-- Carga cuatro equipos operativos y los vincula con sus áreas.
INSERT INTO Equipos (IdEquipo, IdArea, Codigo, Estado) VALUES
(1, 1, 'EQ-ENS-01', 'Operativo'),
(2, 1, 'EQ-ENS-02', 'Operativo'),
(3, 2, 'EQ-PRE-01', 'Operativo'),
(4, 3, 'EQ-PIN-01', 'Operativo')

-- Carga dos técnicos activos y uno inactivo para comprobar las validaciones.
INSERT INTO Tecnicos (IdTecnico, Nombre, Correo, Activo) VALUES
(1, 'Carlos Mendoza', 'carlos.mendoza@planta.com', 1),
(2, N'Laura Gómez', 'laura.gomez@planta.com', 1),
(3, N'Roberto Díaz', 'roberto.diaz@planta.com', 0)

-- Repuesto 1 inicia con 3 piezas para el caso de aceptación de concurrencia
-- Carga tres repuestos; el primero tiene existencias limitadas para la prueba.
INSERT INTO Repuestos (IdRepuesto, SKU, Existencia) VALUES
(1, 'REP-ROD-001', 3),
(2, 'REP-SEN-002', 15),
(3, 'REP-VAL-003', 8)

-- 11. CONSULTAS DE VERIFICACIÓN Y PRUEBAS MANUALES
-- Las pruebas siguientes presuponen que las órdenes 5 y 7 ya existen y están asignadas
-- a los técnicos indicados. Los datos iniciales de este script no crean esas órdenes.
-- Existencia final del repuesto
SELECT * FROM Repuestos
WHERE IdRepuesto = 1;

-- Estado de las dos ordenes
SELECT * FROM Ordenes
WHERE IdOrden IN (5, 7);

-- Intervenciones registradas
SELECT * FROM Intervenciones
WHERE IdOrden IN (5, 7);

-- Consumos registrados
SELECT * FROM Consumos;

-- Registro de errores
SELECT * FROM RegistroErrores;

-- Prueba de concurrencia: abre una transacción externa para mantener cambios y bloqueos
-- hasta su confirmación. Ejecutar los bloques de prueba en sesiones separadas según corresponda.
BEGIN TRANSACTION;

-- Intenta cerrar la orden 7 consumiendo dos unidades del repuesto 1.
EXEC CerrarOrdenConIntervencion
    @IdOrden = 7,
    @Diagnostico = 'Rodamientos desgastados',
    @NotaTecnica = 'Sustitucion de dos rodamientos',
    @IdRepuesto = 1,
    @Cantidad = 2,
    @Rol = 'Tecnico',
    @Usuario = 'carlos.mendoza@planta.com';

-- @@TRANCOUNT muestra las transacciones abiertas; @@SPID identifica la sesión actual.
SELECT @@TRANCOUNT AS TransaccionesAbiertas;
SELECT @@SPID AS IdSesion;

-- Verifica el identificador de sesión antes de la segunda operación.
SELECT @@SPID AS IdSesion;

-- Intenta cerrar la orden 5 utilizando el mismo repuesto. Con tres piezas iniciales,
-- si ambas solicitudes son válidas y una se confirma, la otra no debe dejar stock negativo.
EXEC CerrarOrdenConIntervencion
    @IdOrden = 5,
    @Diagnostico = 'Falla de rodamientos',
    @NotaTecnica = 'Sustitucion de dos rodamientos',
    @IdRepuesto = 1,
    @Cantidad = 2,
    @Rol = 'Tecnico',
    @Usuario = 'laura.gomez@planta.com';

    SELECT @@SPID AS IdSesion;
SELECT @@TRANCOUNT AS TransaccionesAbiertas;

-- Consulta el saldo y los estados de las órdenes durante la prueba.
SELECT * FROM Repuestos
WHERE IdRepuesto = 1;

SELECT * FROM Ordenes
WHERE IdOrden IN (5, 7);

-- Comprueba sesión y transacciones pendientes antes del siguiente intento.
SELECT @@SPID AS IdSesion;
SELECT @@TRANCOUNT AS TransaccionesAbiertas;

-- Inicio de otro bloque manual de prueba; no ejecutar automáticamente junto al anterior.
BEGIN TRANSACTION;

-- Repite el intento de cierre de la orden 7 para observar el comportamiento de bloqueo.
EXEC CerrarOrdenConIntervencion
    @IdOrden = 7,
    @Diagnostico = 'Rodamientos desgastados',
    @NotaTecnica = 'Sustitucion de dos rodamientos',
    @IdRepuesto = 1,
    @Cantidad = 2,
    @Rol = 'Tecnico',
    @Usuario = 'carlos.mendoza@planta.com';

SELECT @@SPID AS IdSesion;
SELECT @@TRANCOUNT AS TransaccionesAbiertas;

-- Consulta solicitudes activas, sesión bloqueadora y tipo de espera.
-- El valor 53 es un ID de sesión del ejemplo y debe coincidir con la sesión que se observa.
SELECT session_id,
       blocking_session_id,
       wait_type
FROM sys.dm_exec_requests
WHERE session_id = 53;

-- Confirma un nivel de transacción. Si hay transacciones anidadas, pueden quedar otras abiertas.
COMMIT TRANSACTION;

-- NOTA: la línea siguiente es código Python, no T-SQL. Se conserva tal como llegó.
-- Pertenece al contexto de un cursor de Python; no debe ejecutarse en el editor SQL.
print(cursor.fetchall())

-- Comprueba si quedaron transacciones abiertas en la sesión actual.
SELECT @@TRANCOUNT AS TransaccionesAbiertas;

-- Verifica el inventario después de las operaciones.
SELECT * FROM Repuestos
WHERE IdRepuesto = 1;

-- Verifica el estado final de las órdenes de prueba.
SELECT * FROM Ordenes
WHERE IdOrden IN (5, 7);

-- Comprueba qué intervenciones quedaron registradas.
SELECT * FROM Intervenciones
WHERE IdOrden IN (5, 7);

-- Consulta los consumos registrados.
SELECT * FROM Consumos;

-- Revisa errores, colocando los registros más recientes primero.
SELECT * FROM RegistroErrores
ORDER BY IdError DESC

-- Consulta un fragmento y longitud del hash de contraseña de auth_user.
-- Esta tabla no se crea en el script; debe existir previamente. No devuelve la contraseña en claro.
SELECT
    id,
    username,
    LEFT(password, 25) AS HashParcial,
    LEN(password) AS LongitudHash
FROM auth_user;

-- Consulta los triggers de eliminación y su estado (is_disabled: 1 deshabilitado, 0 habilitado).
SELECT
    name AS NombreTrigger,
    OBJECT_NAME(parent_id) AS Tabla,
    is_disabled AS Deshabilitado
FROM sys.triggers
WHERE name IN (
    'tgr_eli_Ordenes',
    'tgr_eli_Intervenciones',
    'tgr_eli_Repuestos'
);

-- Consulta el estado actual del equipo 1.
SELECT * FROM Equipos
WHERE IdEquipo = 1;

-- Consulta las órdenes vinculadas al equipo 1.
SELECT * FROM Ordenes
WHERE IdEquipo = 1;

-- Verifica si quedan transacciones pendientes.
SELECT @@TRANCOUNT AS TransaccionesAbiertas;

-- Consulta el historial de auditoría de órdenes.
SELECT * FROM AuditoriaOrdenes;

-- Consulta el historial de auditoría de intervenciones.
SELECT * FROM AuditoriaIntervenciones;

-- Consulta el historial de auditoría de repuestos.
SELECT * FROM AuditoriaRepuestos;

-- Consulta la bitácora general de errores.
SELECT * FROM RegistroErrores;