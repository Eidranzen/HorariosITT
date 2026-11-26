/* =====================================================================
   Archivo 03: Triggers (restricciones que involucran varias tablas)
   ===================================================================== */
USE HorariosITT;
GO
SET NOCOUNT ON;
GO

/* Un prerrequisito debe ser de un semestre anterior a la materia */
CREATE OR ALTER TRIGGER dbo.TR_Reticula_Semestre
ON dbo.Reticula
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.Materia m ON m.Clave_materia = i.Clave_materia
               JOIN dbo.Materia p ON p.Clave_materia = i.Prerequisito
               WHERE p.Semestre >= m.Semestre)
        THROW 50001, N'Reticula invalida: el prerrequisito debe ser de un semestre anterior.', 1;
END;
GO

/* No se puede registrar una materia que el alumno ya habia aprobado
   en otro periodo, y la oportunidad debe ser consecutiva */
CREATE OR ALTER TRIGGER dbo.TR_Historial_Validar
ON dbo.HistorialCalificacion
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.HistorialCalificacion h
                    ON  h.Num_control = i.Num_control
                    AND h.Clave_materia = i.Clave_materia
                    AND h.Clave_periodo <> i.Clave_periodo
                    AND h.Aprobada = 1)
        THROW 50002, N'El alumno ya tiene aprobada esa materia en otro periodo.', 1;

    IF EXISTS (SELECT 1
               FROM inserted i
               WHERE i.Oportunidad > (SELECT COUNT(*)
                                      FROM dbo.HistorialCalificacion h
                                      WHERE h.Num_control = i.Num_control
                                        AND h.Clave_materia = i.Clave_materia))
        THROW 50003, N'La oportunidad no corresponde a las veces que se ha cursado la materia.', 1;
END;
GO

/* Choques al asignar maestro o aula a un grupo */
CREATE OR ALTER TRIGGER dbo.TR_Grupo_Choques
ON dbo.Grupo
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.vw_Traslape t ON t.Id_grupo1 = i.Id_grupo
               JOIN dbo.Grupo g2      ON g2.Id_grupo = t.Id_grupo2
               WHERE i.Clave_maestro IS NOT NULL
                 AND g2.Clave_maestro = i.Clave_maestro)
        THROW 50010, N'Choque de horario: el maestro ya tiene otro grupo a esa hora.', 1;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.vw_Traslape t ON t.Id_grupo1 = i.Id_grupo
               JOIN dbo.Grupo g2      ON g2.Id_grupo = t.Id_grupo2
               WHERE i.Clave_aula IS NOT NULL
                 AND g2.Clave_aula = i.Clave_aula)
        THROW 50011, N'Choque de horario: el aula ya esta ocupada a esa hora.', 1;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.Maestro ma ON ma.Clave_maestro = i.Clave_maestro
               WHERE ma.Max_grupos IS NOT NULL
                 AND ma.Max_grupos < (SELECT COUNT(*) FROM dbo.Grupo g
                                      WHERE g.Clave_maestro = i.Clave_maestro
                                        AND g.Clave_periodo = i.Clave_periodo))
        THROW 50012, N'El maestro rebasa su maximo de grupos permitidos.', 1;
END;
GO

/* Choques al registrar el horario de un grupo */
CREATE OR ALTER TRIGGER dbo.TR_GrupoHorario_Choques
ON dbo.Grupo_horario
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    -- mismo maestro a la misma hora
    IF EXISTS (SELECT 1
               FROM (SELECT DISTINCT Id_grupo FROM inserted) i
               JOIN dbo.Grupo g1      ON g1.Id_grupo = i.Id_grupo
               JOIN dbo.vw_Traslape t ON t.Id_grupo1 = i.Id_grupo
               JOIN dbo.Grupo g2      ON g2.Id_grupo = t.Id_grupo2
               WHERE g1.Clave_maestro IS NOT NULL
                 AND g2.Clave_maestro = g1.Clave_maestro)
        THROW 50020, N'Choque de horario: el maestro ya tiene otro grupo a esa hora.', 1;

    -- misma aula a la misma hora
    IF EXISTS (SELECT 1
               FROM (SELECT DISTINCT Id_grupo FROM inserted) i
               JOIN dbo.Grupo g1      ON g1.Id_grupo = i.Id_grupo
               JOIN dbo.vw_Traslape t ON t.Id_grupo1 = i.Id_grupo
               JOIN dbo.Grupo g2      ON g2.Id_grupo = t.Id_grupo2
               WHERE g1.Clave_aula IS NOT NULL
                 AND g2.Clave_aula = g1.Clave_aula)
        THROW 50021, N'Choque de horario: el aula ya esta ocupada a esa hora.', 1;

    -- dos materias del mismo paquete a la misma hora
    IF EXISTS (SELECT 1
               FROM (SELECT DISTINCT Id_grupo FROM inserted) i
               JOIN dbo.Grupo g1      ON g1.Id_grupo = i.Id_grupo
               JOIN dbo.vw_Traslape t ON t.Id_grupo1 = i.Id_grupo
               JOIN dbo.Grupo g2      ON g2.Id_grupo = t.Id_grupo2
               WHERE g2.Paquete = g1.Paquete)
        THROW 50022, N'Choque de horario: dos materias del mismo paquete coinciden en hora.', 1;
END;
GO

/* Inscripcion: valida que el alumno pueda llevar la materia, que no
   tenga choques, que no repita materia y que haya cupo. Actualiza
   el contador de inscritos del grupo. */
CREATE OR ALTER TRIGGER dbo.TR_Inscripcion
ON dbo.Inscripcion
AFTER INSERT, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT 1 FROM inserted)
    BEGIN
        -- materia permitida (no aprobada y con prerrequisitos cubiertos)
        IF EXISTS (SELECT 1
                   FROM inserted i
                   JOIN dbo.Grupo g ON g.Id_grupo = i.Id_grupo
                   WHERE NOT EXISTS (SELECT 1
                                     FROM dbo.fn_MateriasACursar(i.Num_control) mc
                                     WHERE mc.Clave_materia = g.Clave_materia))
            THROW 50030, N'El alumno no puede cursar esa materia (ya aprobada o falta prerrequisito).', 1;

        -- misma materia dos veces en el periodo
        IF EXISTS (SELECT 1
                   FROM inserted i
                   JOIN dbo.Grupo g  ON g.Id_grupo = i.Id_grupo
                   JOIN dbo.Inscripcion x ON x.Num_control = i.Num_control AND x.Id_grupo <> i.Id_grupo
                   JOIN dbo.Grupo gx ON gx.Id_grupo = x.Id_grupo
                   WHERE gx.Clave_periodo = g.Clave_periodo
                     AND gx.Clave_materia = g.Clave_materia)
            THROW 50031, N'El alumno ya esta inscrito en otro grupo de esa materia.', 1;

        -- choque de horario del alumno
        IF EXISTS (SELECT 1
                   FROM inserted i
                   JOIN dbo.Inscripcion x ON x.Num_control = i.Num_control AND x.Id_grupo <> i.Id_grupo
                   JOIN dbo.vw_Traslape t ON t.Id_grupo1 = i.Id_grupo AND t.Id_grupo2 = x.Id_grupo)
            THROW 50032, N'Choque de horario: el alumno ya tiene otra materia a esa hora.', 1;

        -- cupo
        IF EXISTS (SELECT 1
                   FROM (SELECT DISTINCT Id_grupo FROM inserted) i
                   JOIN dbo.Grupo g ON g.Id_grupo = i.Id_grupo
                   WHERE g.Cupo < (SELECT COUNT(*) FROM dbo.Inscripcion x WHERE x.Id_grupo = g.Id_grupo))
            THROW 50033, N'El grupo ya no tiene lugares disponibles.', 1;
    END;

    -- recalcular inscritos de los grupos afectados
    UPDATE g
       SET Inscritos = (SELECT COUNT(*) FROM dbo.Inscripcion x WHERE x.Id_grupo = g.Id_grupo)
    FROM dbo.Grupo g
    WHERE g.Id_grupo IN (SELECT Id_grupo FROM inserted UNION SELECT Id_grupo FROM deleted);
END;
GO

PRINT '=== 03_triggers.sql terminado ===';
GO
