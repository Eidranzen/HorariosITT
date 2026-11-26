/* =====================================================================
   Archivo 07: Pruebas automaticas
   Ejecutar despues de 06_demostracion.sql. Cada prueba muestra OK o FALLA.
   ===================================================================== */
USE HorariosITT;
GO
SET NOCOUNT ON;
GO

IF OBJECT_ID('tempdb..#Prueba') IS NOT NULL DROP TABLE #Prueba;
CREATE TABLE #Prueba (Num INT IDENTITY(1,1), Prueba NVARCHAR(200), Resultado VARCHAR(5), Detalle NVARCHAR(200));
GO

/* ---------------- Reglas de los algoritmos ---------------- */

-- 1. Materias a cursar de E001 iguales al ejemplo del profesor (A1 D2 G2 H2 J1 K3 L3)
DECLARE @r VARCHAR(100) = (SELECT STRING_AGG(Clave_materia + CONVERT(VARCHAR(2), Prioridad), ' ')
                                  WITHIN GROUP (ORDER BY Clave_materia)
                           FROM dbo.fn_MateriasACursar('E001'));
INSERT #Prueba VALUES (N'Materias a cursar E001 = ejemplo del profesor',
                       IIF(@r = 'A1 D2 G2 H2 J1 K3 L3', 'OK', 'FALLA'), @r);

-- 2. E002 (B2 C1 D2 F1 H2 K3 L3) y E003 (B1 D1 G1 H1 K2 L2)
SET @r = (SELECT STRING_AGG(Clave_materia + CONVERT(VARCHAR(2), Prioridad), ' ') WITHIN GROUP (ORDER BY Clave_materia)
          FROM dbo.fn_MateriasACursar('E002'));
INSERT #Prueba VALUES (N'Materias a cursar E002 = ejemplo del profesor',
                       IIF(@r = 'B2 C1 D2 F1 H2 K3 L3', 'OK', 'FALLA'), @r);
SET @r = (SELECT STRING_AGG(Clave_materia + CONVERT(VARCHAR(2), Prioridad), ' ') WITHIN GROUP (ORDER BY Clave_materia)
          FROM dbo.fn_MateriasACursar('E003'));
INSERT #Prueba VALUES (N'Materias a cursar E003 = ejemplo del profesor',
                       IIF(@r = 'B1 D1 G1 H1 K2 L2', 'OK', 'FALLA'), @r);

-- 3. Ninguna opcion tiene choques de horario
DECLARE @n INT = (SELECT COUNT(*)
                  FROM dbo.Opcion_horario_detalle d1
                  JOIN dbo.Opcion_horario_detalle d2 ON d2.Id_opcion = d1.Id_opcion AND d2.Id_grupo <> d1.Id_grupo
                  JOIN dbo.vw_Traslape t ON t.Id_grupo1 = d1.Id_grupo AND t.Id_grupo2 = d2.Id_grupo);
INSERT #Prueba VALUES (N'Opciones sin choques de horario', IIF(@n = 0, 'OK', 'FALLA'), CONCAT(@n, N' choques'));

-- 4. Ninguna opcion repite materia
SET @n = (SELECT COUNT(*) FROM (SELECT d.Id_opcion, g.Clave_materia
                                FROM dbo.Opcion_horario_detalle d JOIN dbo.Grupo g ON g.Id_grupo = d.Id_grupo
                                GROUP BY d.Id_opcion, g.Clave_materia HAVING COUNT(*) > 1) x);
INSERT #Prueba VALUES (N'Opciones sin materias repetidas', IIF(@n = 0, 'OK', 'FALLA'), CONCAT(@n, N' repetidas'));

-- 5. Las opciones solo contienen materias permitidas al alumno
SET @n = (SELECT COUNT(*)
          FROM dbo.Opcion_horario o
          JOIN dbo.Opcion_horario_detalle d ON d.Id_opcion = o.Id_opcion
          JOIN dbo.Grupo g ON g.Id_grupo = d.Id_grupo
          WHERE NOT EXISTS (SELECT 1 FROM dbo.fn_MateriasACursar(o.Num_control) mc
                            WHERE mc.Clave_materia = g.Clave_materia));
INSERT #Prueba VALUES (N'Opciones solo con materias permitidas', IIF(@n = 0, 'OK', 'FALLA'), CONCAT(@n, N' no permitidas'));

-- 6. No hay opciones duplicadas para un mismo alumno
SET @n = (SELECT COUNT(*) FROM (
            SELECT x.Num_control
            FROM (SELECT o.Num_control, o.Clave_periodo,
                         STRING_AGG(CONVERT(VARCHAR(10), d.Id_grupo), ',') WITHIN GROUP (ORDER BY d.Id_grupo) AS Firma
                  FROM dbo.Opcion_horario o JOIN dbo.Opcion_horario_detalle d ON d.Id_opcion = o.Id_opcion
                  GROUP BY o.Id_opcion, o.Num_control, o.Clave_periodo) x
            GROUP BY x.Num_control, x.Clave_periodo, x.Firma HAVING COUNT(*) > 1) y);
INSERT #Prueba VALUES (N'Opciones distintas entre si', IIF(ISNULL(@n, 0) = 0, 'OK', 'FALLA'), CONCAT(ISNULL(@n, 0), N' duplicadas'));

-- 7. Ningun maestro tiene dos grupos a la misma hora
SET @n = (SELECT COUNT(*) FROM dbo.vw_Traslape t
          JOIN dbo.Grupo g1 ON g1.Id_grupo = t.Id_grupo1 JOIN dbo.Grupo g2 ON g2.Id_grupo = t.Id_grupo2
          WHERE g1.Clave_maestro = g2.Clave_maestro);
INSERT #Prueba VALUES (N'Maestros sin choques', IIF(@n = 0, 'OK', 'FALLA'), CONCAT(@n, N' choques'));

-- 8. Ningun aula tiene dos grupos a la misma hora
SET @n = (SELECT COUNT(*) FROM dbo.vw_Traslape t
          JOIN dbo.Grupo g1 ON g1.Id_grupo = t.Id_grupo1 JOIN dbo.Grupo g2 ON g2.Id_grupo = t.Id_grupo2
          WHERE g1.Clave_aula = g2.Clave_aula);
INSERT #Prueba VALUES (N'Aulas sin choques', IIF(@n = 0, 'OK', 'FALLA'), CONCAT(@n, N' choques'));

-- 9. Cada maestro asignado puede dar la materia y esta disponible a esa hora
SET @n = (SELECT COUNT(*)
          FROM dbo.Grupo g
          JOIN dbo.Grupo_horario h ON h.Id_grupo = g.Id_grupo
          WHERE g.Clave_maestro IS NOT NULL
            AND (NOT EXISTS (SELECT 1 FROM dbo.Maestro_materia mm
                             WHERE mm.Clave_maestro = g.Clave_maestro AND mm.Clave_materia = g.Clave_materia)
              OR NOT EXISTS (SELECT 1 FROM dbo.Maestro_disponibilidad md JOIN dbo.Bloque b ON b.Id_bloque = md.Id_bloque
                             WHERE md.Clave_maestro = g.Clave_maestro
                               AND b.Hora_inicio <= h.Hora_inicio AND b.Hora_fin >= h.Hora_fin)));
INSERT #Prueba VALUES (N'Maestros asignados validos (materia y hora)', IIF(@n = 0, 'OK', 'FALLA'), CONCAT(@n, N' invalidos'));

-- 10. Asignacion en E-J 26: 5 pendientes (minimo posible con la disponibilidad del Excel)
SET @n = (SELECT COUNT(*) FROM dbo.vw_GruposPendientes WHERE Clave_periodo = 'E-J 26');
INSERT #Prueba VALUES (N'E-J 26: grupos con maestro pendiente = 5 (minimo posible)', IIF(@n = 5, 'OK', 'FALLA'), CONCAT(@n, N' pendientes'));

-- 11. Paquetes A-D 26: se crearon todos los grupos requeridos y solo 1 queda pendiente (igual que la presentacion)
SET @n = (SELECT COUNT(*) FROM dbo.Grupo WHERE Clave_periodo = 'A-D 26');
DECLARE @req INT = (SELECT SUM(Grupos_requeridos) FROM dbo.Demanda_grupo WHERE Clave_periodo = 'A-D 26');
INSERT #Prueba VALUES (N'A-D 26: grupos creados = grupos requeridos', IIF(@n = @req, 'OK', 'FALLA'), CONCAT(@n, N' de ', @req));
SET @n = (SELECT COUNT(*) FROM dbo.vw_GruposPendientes WHERE Clave_periodo = 'A-D 26');
INSERT #Prueba VALUES (N'A-D 26: grupos sin maestro = 1 (igual que la presentacion)', IIF(@n = 1, 'OK', 'FALLA'), CONCAT(@n, N' pendientes'));

-- 12. Ningun paquete tiene dos materias a la misma hora
SET @n = (SELECT COUNT(*) FROM dbo.vw_Traslape t
          JOIN dbo.Grupo g1 ON g1.Id_grupo = t.Id_grupo1 JOIN dbo.Grupo g2 ON g2.Id_grupo = t.Id_grupo2
          WHERE g1.Paquete = g2.Paquete);
INSERT #Prueba VALUES (N'Paquetes sin choques internos', IIF(@n = 0, 'OK', 'FALLA'), CONCAT(@n, N' choques'));

-- 13. El alumno que requiere accesibilidad quedo en aulas accesibles
SET @n = (SELECT COUNT(*) FROM dbo.vw_HorarioAlumno WHERE Requiere_accesibilidad = 1 AND Aula_accesible = 0);
INSERT #Prueba VALUES (N'Alumnos con accesibilidad en aulas accesibles', IIF(@n = 0, 'OK', 'FALLA'), CONCAT(@n, N' en aula no accesible'));

-- 14. Login correcto e incorrecto
DECLARE @L TABLE (Usuario VARCHAR(20), Rol VARCHAR(10), Num_control CHAR(4), Nombre VARCHAR(100));
INSERT @L EXEC dbo.sp_ValidarLogin 'E001', N'1234';
INSERT #Prueba VALUES (N'Login con contrasena correcta', IIF((SELECT COUNT(*) FROM @L) = 1, 'OK', 'FALLA'), NULL);
DELETE @L;
INSERT @L EXEC dbo.sp_ValidarLogin 'E001', N'mala';
INSERT #Prueba VALUES (N'Login con contrasena incorrecta es rechazado', IIF((SELECT COUNT(*) FROM @L) = 0, 'OK', 'FALLA'), NULL);
GO

/* ---------------- Restricciones: deben RECHAZAR datos invalidos ---------------- */
DECLARE @err INT;

-- 15. Calificacion fuera de rango
SET @err = 0;
BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.HistorialCalificacion (Num_control, Clave_materia, Clave_periodo, Calificacion) VALUES ('E004','A','A-D 25',101);
    ROLLBACK;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); IF @@TRANCOUNT > 0 ROLLBACK; END CATCH;
INSERT #Prueba VALUES (N'Rechaza calificacion 101 (CHECK)', IIF(@err = 547, 'OK', 'FALLA'), CONCAT(N'error ', @err));

-- 16. Prerrequisito de un semestre posterior
SET @err = 0;
BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.Reticula (Clave_materia, Prerequisito) VALUES ('A','L');
    ROLLBACK;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); IF @@TRANCOUNT > 0 ROLLBACK; END CATCH;
INSERT #Prueba VALUES (N'Rechaza prerrequisito de semestre posterior (trigger)', IIF(@err = 50001, 'OK', 'FALLA'), CONCAT(N'error ', @err));

-- 17. Inscribir materia ya aprobada
SET @err = 0;
BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.Inscripcion (Num_control, Id_grupo)
    SELECT TOP (1) 'E003', Id_grupo FROM dbo.Grupo WHERE Clave_periodo = 'E-J 26' AND Clave_materia = 'A';
    ROLLBACK;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); IF @@TRANCOUNT > 0 ROLLBACK; END CATCH;
INSERT #Prueba VALUES (N'Rechaza inscribir materia ya aprobada (trigger)', IIF(@err = 50030, 'OK', 'FALLA'), CONCAT(N'error ', @err));

-- 18. Inscribir sin prerrequisito (E001 no aprobo A, no puede llevar B)
SET @err = 0;
BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.Inscripcion (Num_control, Id_grupo)
    SELECT TOP (1) 'E001', Id_grupo FROM dbo.Grupo WHERE Clave_periodo = 'E-J 26' AND Clave_materia = 'B';
    ROLLBACK;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); IF @@TRANCOUNT > 0 ROLLBACK; END CATCH;
INSERT #Prueba VALUES (N'Rechaza inscribir sin prerrequisito (trigger)', IIF(@err = 50030, 'OK', 'FALLA'), CONCAT(N'error ', @err));

-- 19. Inscribir dos materias que chocan (E001: A grupo A y G grupo B son de 08-09)
SET @err = 0;
BEGIN TRY
    BEGIN TRAN;
    EXEC dbo.sp_CancelarInscripcion 'E001', 'E-J 26';
    INSERT dbo.Inscripcion (Num_control, Id_grupo)
    SELECT 'E001', Id_grupo FROM dbo.Grupo
    WHERE Clave_periodo = 'E-J 26' AND ((Clave_materia = 'A' AND Grupo = 'A') OR (Clave_materia = 'G' AND Grupo = 'B'));
    ROLLBACK;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); IF @@TRANCOUNT > 0 ROLLBACK; END CATCH;
INSERT #Prueba VALUES (N'Rechaza inscripcion con choque de horario (trigger)', IIF(@err = 50032, 'OK', 'FALLA'), CONCAT(N'error ', @err));

-- 20. Asignar a un maestro dos grupos a la misma hora
SET @err = 0;
BEGIN TRY
    BEGIN TRAN;
    DECLARE @m CHAR(4) = (SELECT Clave_maestro FROM dbo.Grupo WHERE Clave_periodo = 'E-J 26' AND Clave_materia = 'B' AND Grupo = 'A');
    UPDATE dbo.Grupo SET Clave_maestro = @m
    WHERE Clave_periodo = 'E-J 26' AND Clave_materia = 'E' AND Grupo = 'A';   -- tambien es de 08-09
    ROLLBACK;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); IF @@TRANCOUNT > 0 ROLLBACK; END CATCH;
INSERT #Prueba VALUES (N'Rechaza maestro con dos grupos a la misma hora (trigger)', IIF(@err = 50010, 'OK', 'FALLA'), CONCAT(N'error ', @err));

-- 21. Materia con clave invalida (debe ser una letra)
SET @err = 0;
BEGIN TRY
    BEGIN TRAN;
    INSERT dbo.Materia (Clave_materia, Nombre, Semestre) VALUES ('1', 'Prueba', 1);
    ROLLBACK;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); IF @@TRANCOUNT > 0 ROLLBACK; END CATCH;
INSERT #Prueba VALUES (N'Rechaza clave de materia invalida (CHECK)', IIF(@err = 547, 'OK', 'FALLA'), CONCAT(N'error ', @err));
GO

SELECT Num, Prueba, Resultado, Detalle FROM #Prueba ORDER BY Num;
SELECT CONCAT((SELECT COUNT(*) FROM #Prueba WHERE Resultado = 'OK'), ' de ', COUNT(*), ' pruebas OK') AS Resumen FROM #Prueba;
GO
