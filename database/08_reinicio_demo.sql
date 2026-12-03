/* =====================================================================
   Archivo 08: Reinicio para demostracion
   Crea el procedimiento dbo.sp_ReiniciarDemo, que deja la base en el
   estado inicial ("todo en cero") SIN borrarla:
     * Se conservan: alumnos, kardex, materias, reticula, maestros,
       disponibilidad, aulas, periodos y usuarios (con sus contrasenas).
     * Se borran: inscripciones, opciones de horario, grupos, demanda
       y bitacora.
     * Se recargan: los 24 grupos originales del profesor en E-J 26
       (sin maestro ni aula) y la demanda 3/2/1 de A-D 26.
   Despues del reinicio todo se hace desde la plataforma:
     admin -> crear paquetes, asignar maestros, asignar aulas;
     alumnos -> generar opciones e inscribirse.

   Uso:   EXEC dbo.sp_ReiniciarDemo;
   (tambien con el boton "Reiniciar demostracion" del administrador)
   ===================================================================== */
USE HorariosITT;
GO
SET NOCOUNT ON;
GO

CREATE OR ALTER PROCEDURE dbo.sp_ReiniciarDemo
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @Original TABLE (
        paquete VARCHAR(3) NOT NULL, Materia CHAR(1) NOT NULL, Grupo CHAR(1) NOT NULL,
        Hor_lun VARCHAR(5) NULL, Hor_mar VARCHAR(5) NULL, Hor_mie VARCHAR(5) NULL,
        Hor_jue VARCHAR(5) NULL, Hor_vie VARCHAR(5) NULL
    );
    -- Horario_grupos original del profesor (periodo E-J 26)
    INSERT INTO @Original (paquete, Materia, Grupo, Hor_lun, Hor_mar, Hor_mie, Hor_jue, Hor_vie) VALUES
    ('1A','A','A','08-09','08-09','08-09','08-09','08-09'),
    ('1A','C','A','09-10','09-10','09-10','09-10','09-10'),
    ('1A','F','A','10-11','10-11','10-11','10-11','10-11'),
    ('1A','J','A','11-12','11-12','11-12','11-12','11-12'),
    ('1B','A','B','11-12','11-12','11-12','11-12','11-12'),
    ('1B','C','B','08-09','08-09','08-09','08-09','08-09'),
    ('1B','F','B','09-10','09-10','09-10','09-10','09-10'),
    ('1B','J','B','10-11','10-11','10-11','10-11','10-11'),
    ('1C','A','C','10-11','10-11','10-11','10-11','10-11'),
    ('1C','C','C','11-12','11-12','11-12','11-12','11-12'),
    ('1C','F','C','08-09','08-09','08-09','08-09','08-09'),
    ('1C','J','C','09-10','09-10','09-10','09-10','09-10'),
    ('2A','B','A','08-09','08-09','08-09','08-09','08-09'),
    ('2A','D','A','09-10','09-10','09-10','09-10','09-10'),
    ('2A','G','A','10-11','10-11','10-11','10-11','10-11'),
    ('2A','H','A','11-12','11-12','11-12','11-12','11-12'),
    ('2B','B','B','10-11','10-11','10-11','10-11','10-11'),
    ('2B','D','B','11-12','11-12','11-12','11-12','11-12'),
    ('2B','G','B','08-09','08-09','08-09','08-09','08-09'),
    ('2B','H','B','09-10','09-10','09-10','09-10','09-10'),
    ('3A','E','A','08-09','08-09','08-09','08-09','08-09'),
    ('3A','K','A','09-10','09-10','09-10','09-10','09-10'),
    ('3A','L','A','10-11','10-11','10-11','10-11','10-11'),
    ('3A','I','A','11-12','11-12','11-12','11-12','11-12');

    BEGIN TRY
        BEGIN TRANSACTION;

        -- 1. Lo que generan los algoritmos y los alumnos
        DELETE FROM dbo.Inscripcion;
        DELETE FROM dbo.Opcion_horario;          -- borra tambien el detalle (cascada)
        DELETE FROM dbo.Grupo;                   -- borra tambien sus horarios (cascada)
        DELETE FROM dbo.Demanda_grupo;
        DELETE FROM dbo.Bitacora;

        -- 2. E-J 26 queda como periodo activo (en reinscripcion)
        UPDATE dbo.Periodo SET Activo = 0 WHERE Activo = 1 AND Clave_periodo <> 'E-J 26';
        UPDATE dbo.Periodo SET Activo = 1 WHERE Clave_periodo = 'E-J 26';

        -- 3. Grupos originales del profesor, sin maestro ni aula
        INSERT INTO dbo.Grupo (Clave_periodo, Clave_materia, Grupo, Paquete)
        SELECT 'E-J 26', Materia, Grupo, paquete FROM @Original;

        INSERT INTO dbo.Grupo_horario (Id_grupo, Dia, Hora_inicio, Hora_fin)
        SELECT g.Id_grupo, d.Dia,
               CONVERT(TIME(0), LEFT(d.Hor, 2) + ':00'),
               CONVERT(TIME(0), RIGHT(d.Hor, 2) + ':00')
        FROM @Original o
        JOIN dbo.Grupo g ON g.Clave_periodo = 'E-J 26' AND g.Clave_materia = o.Materia AND g.Grupo = o.Grupo
        CROSS APPLY (VALUES (1, o.Hor_lun), (2, o.Hor_mar), (3, o.Hor_mie), (4, o.Hor_jue), (5, o.Hor_vie)) d(Dia, Hor)
        WHERE d.Hor IS NOT NULL;

        -- 4. Demanda para crear paquetes en A-D 26 (ejemplo de la presentacion)
        INSERT INTO dbo.Demanda_grupo (Clave_periodo, Clave_materia, Grupos_requeridos, Origen)
        SELECT 'A-D 26', Clave_materia, CASE Semestre WHEN 1 THEN 3 WHEN 2 THEN 2 ELSE 1 END, 'MANUAL'
        FROM dbo.Materia;

        INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Mensaje)
        VALUES ('REINICIO', NULL, N'Base reiniciada para demostracion: grupos originales sin maestro ni aula, sin opciones ni inscripciones.');

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;

    SELECT (SELECT COUNT(*) FROM dbo.Grupo WHERE Clave_periodo = 'E-J 26')                           AS Grupos_EJ26,
           (SELECT COUNT(*) FROM dbo.Grupo WHERE Clave_periodo = 'E-J 26' AND Clave_maestro IS NULL) AS Sin_maestro,
           (SELECT COUNT(*) FROM dbo.Grupo WHERE Clave_periodo = 'A-D 26')                           AS Grupos_AD26,
           (SELECT COUNT(*) FROM dbo.Opcion_horario)                                                 AS Opciones,
           (SELECT COUNT(*) FROM dbo.Inscripcion)                                                    AS Inscripciones;
END;
GO

PRINT '=== 08_reinicio_demo.sql terminado (procedimiento sp_ReiniciarDemo creado) ===';
GO
