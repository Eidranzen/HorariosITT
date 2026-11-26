/* =====================================================================
   Archivo 02: Funciones y vistas
   ===================================================================== */
USE HorariosITT;
GO
SET NOCOUNT ON;
GO

/* ---------------------------------------------------------------------
   FUNCIONES AUXILIARES
   --------------------------------------------------------------------- */

-- Periodo activo (el que esta en reinscripcion)
CREATE OR ALTER FUNCTION dbo.fn_PeriodoActivo()
RETURNS VARCHAR(10)
AS
BEGIN
    RETURN (SELECT TOP (1) Clave_periodo FROM dbo.Periodo WHERE Activo = 1);
END;
GO

-- Convierte un rango de horas a texto: 08:00-09:00 -> '08-09'
CREATE OR ALTER FUNCTION dbo.fn_Etiqueta(@Hora_inicio TIME(0), @Hora_fin TIME(0))
RETURNS VARCHAR(5)
AS
BEGIN
    RETURN CONVERT(VARCHAR(2), @Hora_inicio, 108) + '-' + CONVERT(VARCHAR(2), @Hora_fin, 108);
END;
GO

-- Horario de un grupo en texto corto: 'LMMJ 08-09'
CREATE OR ALTER FUNCTION dbo.fn_HorarioGrupo(@Id_grupo INT)
RETURNS VARCHAR(40)
AS
BEGIN
    DECLARE @r VARCHAR(40);
    SELECT @r = STRING_AGG(SUBSTRING('LMMJVS', Dia, 1), '') WITHIN GROUP (ORDER BY Dia)
              + ' ' + CONVERT(VARCHAR(2), MIN(Hora_inicio), 108)
              + '-' + CONVERT(VARCHAR(2), MAX(Hora_fin), 108)
    FROM dbo.Grupo_horario
    WHERE Id_grupo = @Id_grupo;
    RETURN @r;
END;
GO

/* ---------------------------------------------------------------------
   VISTA DE TRASLAPES
   Pares de grupos del mismo periodo que se imparten el mismo dia
   con horas encimadas. Es la base para detectar CHOQUES de horario
   (de alumno, de maestro, de aula y de paquete).
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.vw_Traslape
AS
SELECT DISTINCT h1.Id_grupo AS Id_grupo1, h2.Id_grupo AS Id_grupo2
FROM dbo.Grupo_horario h1
JOIN dbo.Grupo_horario h2
     ON  h2.Dia = h1.Dia
     AND h2.Id_grupo <> h1.Id_grupo
     AND h1.Hora_inicio < h2.Hora_fin
     AND h2.Hora_inicio < h1.Hora_fin
JOIN dbo.Grupo g1 ON g1.Id_grupo = h1.Id_grupo
JOIN dbo.Grupo g2 ON g2.Id_grupo = h2.Id_grupo
                 AND g2.Clave_periodo = g1.Clave_periodo;
GO

/* ---------------------------------------------------------------------
   PASO 1-3 DEL ALGORITMO DE ALUMNOS
   Materias que el alumno puede cursar y su prioridad:
     * Se quitan las materias ya aprobadas (calificacion >= 70).
     * Se quitan las materias cuyo prerrequisito no esta aprobado
       (ej. si A no esta aprobada, B no se incluye; si B no, E tampoco).
     * Prioridad 1 = materias reprobadas (deben recursarse primero).
     * Las demas: 1 + distancia al semestre mas bajo pendiente
       (las mas cercanas tienen mayor prioridad).
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION dbo.fn_MateriasACursar(@Num_control CHAR(4))
RETURNS TABLE
AS
RETURN
WITH Aprobadas AS (
    SELECT DISTINCT Clave_materia
    FROM dbo.HistorialCalificacion
    WHERE Num_control = @Num_control AND Aprobada = 1
),
Intentos AS (
    SELECT Clave_materia, COUNT(*) AS Veces
    FROM dbo.HistorialCalificacion
    WHERE Num_control = @Num_control
    GROUP BY Clave_materia
),
Candidatas AS (
    SELECT m.Clave_materia, m.Nombre, m.Semestre, m.Creditos, i.Veces
    FROM dbo.Materia m
    LEFT JOIN Intentos i ON i.Clave_materia = m.Clave_materia
    WHERE NOT EXISTS (SELECT 1 FROM Aprobadas a WHERE a.Clave_materia = m.Clave_materia)
      AND NOT EXISTS (SELECT 1
                      FROM dbo.Reticula r
                      WHERE r.Clave_materia = m.Clave_materia
                        AND NOT EXISTS (SELECT 1 FROM Aprobadas a WHERE a.Clave_materia = r.Prerequisito))
)
SELECT c.Clave_materia,
       c.Nombre,
       c.Semestre,
       c.Creditos,
       CONVERT(TINYINT, CASE WHEN c.Veces IS NOT NULL THEN 1
                             ELSE c.Semestre - MIN(c.Semestre) OVER () + 1 END) AS Prioridad,
       CONVERT(VARCHAR(10), CASE WHEN c.Veces >= 2 THEN 'ESPECIAL'
                                 WHEN c.Veces = 1  THEN 'REPETICION'
                                 ELSE 'NORMAL' END) AS Tipo_curso
FROM Candidatas c;
GO

-- Estado de cada materia de la reticula para un alumno (para la reticula grafica)
CREATE OR ALTER FUNCTION dbo.fn_EstadoReticula(@Num_control CHAR(4))
RETURNS TABLE
AS
RETURN
SELECT m.Clave_materia,
       m.Nombre,
       m.Semestre,
       m.Creditos,
       ult.Calificacion AS Calificacion,
       ult.Clave_periodo AS Periodo_cursada,
       CONVERT(VARCHAR(10),
           CASE WHEN ult.Aprobada = 1            THEN 'APROBADA'
                WHEN ult.Calificacion IS NOT NULL THEN 'REPROBADA'
                WHEN mc.Clave_materia IS NOT NULL THEN 'DISPONIBLE'
                ELSE 'BLOQUEADA' END) AS Estado,
       mc.Prioridad,
       pr.Prerequisitos
FROM dbo.Materia m
OUTER APPLY (SELECT TOP (1) h.Calificacion, h.Aprobada, h.Clave_periodo
             FROM dbo.HistorialCalificacion h
             WHERE h.Num_control = @Num_control AND h.Clave_materia = m.Clave_materia
             ORDER BY h.Aprobada DESC, h.Calificacion DESC) ult
LEFT JOIN dbo.fn_MateriasACursar(@Num_control) mc ON mc.Clave_materia = m.Clave_materia
OUTER APPLY (SELECT STRING_AGG(r.Prerequisito, ',') WITHIN GROUP (ORDER BY r.Prerequisito) AS Prerequisitos
             FROM dbo.Reticula r
             WHERE r.Clave_materia = m.Clave_materia) pr;
GO

/* ---------------------------------------------------------------------
   PASO 4: Grupos del periodo que corresponden a las materias a cursar
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION dbo.fn_GruposDisponibles(@Num_control CHAR(4), @Clave_periodo VARCHAR(10))
RETURNS TABLE
AS
RETURN
SELECT g.Id_grupo,
       g.Clave_materia,
       mc.Nombre AS Materia,
       mc.Semestre,
       mc.Prioridad,
       mc.Tipo_curso,
       g.Grupo,
       g.Paquete,
       g.Clave_maestro,
       g.Clave_aula,
       au.Accesible,
       g.Cupo,
       g.Inscritos,
       CONVERT(SMALLINT, g.Cupo - g.Inscritos) AS Lugares
FROM dbo.fn_MateriasACursar(@Num_control) mc
JOIN dbo.Grupo g ON g.Clave_materia = mc.Clave_materia
                AND g.Clave_periodo = @Clave_periodo
LEFT JOIN dbo.Aula au ON au.Clave_aula = g.Clave_aula
WHERE EXISTS (SELECT 1 FROM dbo.Grupo_horario h WHERE h.Id_grupo = g.Id_grupo);
GO

/* ---------------------------------------------------------------------
   VISTAS
   --------------------------------------------------------------------- */

-- Misma forma que la tabla Horario_grupos original del profesor,
-- mas maestro y aula (que el profesor indico que faltaban)
CREATE OR ALTER VIEW dbo.vw_Horario_grupos
AS
SELECT g.Id_grupo,
       g.Clave_periodo AS periodo,
       g.Paquete       AS paquete,
       g.Clave_materia AS Materia,
       m.Nombre        AS Nombre_materia,
       m.Semestre,
       g.Grupo,
       MAX(CASE WHEN h.Dia = 1 THEN dbo.fn_Etiqueta(h.Hora_inicio, h.Hora_fin) END) AS Hor_lun,
       MAX(CASE WHEN h.Dia = 2 THEN dbo.fn_Etiqueta(h.Hora_inicio, h.Hora_fin) END) AS Hor_mar,
       MAX(CASE WHEN h.Dia = 3 THEN dbo.fn_Etiqueta(h.Hora_inicio, h.Hora_fin) END) AS Hor_mie,
       MAX(CASE WHEN h.Dia = 4 THEN dbo.fn_Etiqueta(h.Hora_inicio, h.Hora_fin) END) AS Hor_jue,
       MAX(CASE WHEN h.Dia = 5 THEN dbo.fn_Etiqueta(h.Hora_inicio, h.Hora_fin) END) AS Hor_vie,
       MIN(h.Hora_inicio) AS Hora_inicio,
       ISNULL(g.Clave_maestro, 'PEND') AS Maestro,
       ISNULL(ma.Nombre, 'PENDIENTE')  AS Nombre_maestro,
       g.Clave_aula AS Aula,
       g.Cupo,
       g.Inscritos
FROM dbo.Grupo g
JOIN dbo.Materia m        ON m.Clave_materia = g.Clave_materia
LEFT JOIN dbo.Grupo_horario h ON h.Id_grupo = g.Id_grupo
LEFT JOIN dbo.Maestro ma  ON ma.Clave_maestro = g.Clave_maestro
GROUP BY g.Id_grupo, g.Clave_periodo, g.Paquete, g.Clave_materia, m.Nombre, m.Semestre,
         g.Grupo, g.Clave_maestro, ma.Nombre, g.Clave_aula, g.Cupo, g.Inscritos;
GO

-- Kardex con nombres
CREATE OR ALTER VIEW dbo.vw_Kardex
AS
SELECT h.Num_control,
       a.Nombre AS Alumno,
       h.Clave_periodo,
       h.Clave_materia,
       m.Nombre AS Materia,
       m.Semestre,
       m.Creditos,
       h.Calificacion,
       h.Oportunidad,
       CASE h.Oportunidad WHEN 1 THEN 'ORDINARIO' WHEN 2 THEN 'REPETICION' ELSE 'ESPECIAL' END AS Tipo_curso,
       CASE WHEN h.Aprobada = 1 THEN 'APROBADA' ELSE 'REPROBADA' END AS Estado
FROM dbo.HistorialCalificacion h
JOIN dbo.Alumno a  ON a.Num_control = h.Num_control
JOIN dbo.Materia m ON m.Clave_materia = h.Clave_materia;
GO

-- Detalle de las opciones de horario generadas
CREATE OR ALTER VIEW dbo.vw_OpcionesHorario
AS
SELECT o.Id_opcion,
       o.Num_control,
       o.Clave_periodo,
       o.Letra,
       o.Num_materias,
       o.Materias_prio1,
       o.Puntaje,
       d.Prioridad,
       hg.Id_grupo,
       hg.Materia AS Clave_materia,
       hg.Nombre_materia,
       hg.Semestre,
       hg.Grupo,
       hg.paquete AS Paquete,
       hg.Hor_lun, hg.Hor_mar, hg.Hor_mie, hg.Hor_jue, hg.Hor_vie,
       hg.Hora_inicio,
       hg.Maestro,
       hg.Nombre_maestro,
       hg.Aula,
       au.Accesible AS Aula_accesible,
       CONVERT(SMALLINT, hg.Cupo - hg.Inscritos) AS Lugares
FROM dbo.Opcion_horario o
JOIN dbo.Opcion_horario_detalle d ON d.Id_opcion = o.Id_opcion
JOIN dbo.vw_Horario_grupos hg     ON hg.Id_grupo = d.Id_grupo
LEFT JOIN dbo.Aula au             ON au.Clave_aula = hg.Aula;
GO

-- Horario inscrito (carga academica) de cada alumno
CREATE OR ALTER VIEW dbo.vw_HorarioAlumno
AS
SELECT i.Num_control,
       a.Nombre AS Alumno,
       a.Requiere_accesibilidad,
       hg.periodo AS Clave_periodo,
       hg.Id_grupo,
       hg.Materia AS Clave_materia,
       hg.Nombre_materia,
       hg.Grupo,
       hg.paquete AS Paquete,
       hg.Hor_lun, hg.Hor_mar, hg.Hor_mie, hg.Hor_jue, hg.Hor_vie,
       hg.Hora_inicio,
       hg.Maestro,
       hg.Nombre_maestro,
       hg.Aula,
       au.Accesible AS Aula_accesible,
       i.Fecha_inscripcion
FROM dbo.Inscripcion i
JOIN dbo.Alumno a             ON a.Num_control = i.Num_control
JOIN dbo.vw_Horario_grupos hg ON hg.Id_grupo = i.Id_grupo
LEFT JOIN dbo.Aula au         ON au.Clave_aula = hg.Aula;
GO

-- Disponibilidad de maestros (igual a la hoja "asigna maestro" del Excel)
CREATE OR ALTER VIEW dbo.vw_DisponibilidadMaestro
AS
SELECT ma.Clave_maestro,
       ma.Nombre,
       b.Id_bloque,
       b.Etiqueta AS Horario,
       STRING_AGG(mm.Clave_materia, ' ') WITHIN GROUP (ORDER BY mm.Prioridad) AS Materias_por_prioridad
FROM dbo.Maestro ma
JOIN dbo.Maestro_disponibilidad md ON md.Clave_maestro = ma.Clave_maestro
JOIN dbo.Bloque b                  ON b.Id_bloque = md.Id_bloque
JOIN dbo.Maestro_materia mm        ON mm.Clave_maestro = ma.Clave_maestro
GROUP BY ma.Clave_maestro, ma.Nombre, b.Id_bloque, b.Etiqueta;
GO

-- Carga de cada maestro en cada periodo
CREATE OR ALTER VIEW dbo.vw_CargaMaestro
AS
SELECT hg.periodo AS Clave_periodo,
       hg.Maestro AS Clave_maestro,
       hg.Nombre_maestro,
       hg.Id_grupo,
       hg.Materia AS Clave_materia,
       hg.Nombre_materia,
       hg.Grupo,
       hg.paquete AS Paquete,
       dbo.fn_HorarioGrupo(hg.Id_grupo) AS Horario,
       hg.Hora_inicio,
       hg.Aula
FROM dbo.vw_Horario_grupos hg
WHERE hg.Maestro <> 'PEND';
GO

-- Grupos que se quedaron sin maestro
CREATE OR ALTER VIEW dbo.vw_GruposPendientes
AS
SELECT hg.periodo AS Clave_periodo,
       hg.Id_grupo,
       hg.paquete AS Paquete,
       hg.Materia AS Clave_materia,
       hg.Nombre_materia,
       hg.Grupo,
       dbo.fn_HorarioGrupo(hg.Id_grupo) AS Horario,
       hg.Hora_inicio
FROM dbo.vw_Horario_grupos hg
WHERE hg.Maestro = 'PEND';
GO

PRINT '=== 02_funciones_vistas.sql terminado ===';
GO
