/* =====================================================================
   INSTALADOR COMPLETO - HorariosITT
   Abrir en SSMS y ejecutar (F5). Crea la base de datos desde cero,
   carga los datos, corre la demostracion y las pruebas automaticas.
   Equivale a ejecutar 01 a 07 en orden, y crea (sin ejecutar) el
   procedimiento de reinicio para demostracion del archivo 08.
   ===================================================================== */

/* ######################## 01_esquema.sql ######################## */
/* =====================================================================
   PROYECTO FINAL - BASES DE DATOS
   Sistema de generacion de paquetes y opciones de horario (estilo AMBAR)
   Archivo 01: Creacion de la base de datos y tablas
   Motor: Microsoft SQL Server 2025 (compatible con 2019+)

   Cambios respecto al script original del profesor:
     * Llaves primarias en todas las tablas.
     * Llaves foraneas entre todas las tablas relacionadas.
     * Tipos de datos homologados (Clave_materia CHAR(1) en todas partes).
     * Restricciones CHECK (calificacion 0-100, formatos de claves, etc.).
     * Campos adicionales: periodo y oportunidad en el kardex, semestre,
       creditos, laboratorio, accesibilidad, cupo, maestro y aula del grupo.
     * Horario_grupos se normalizo en Grupo + Grupo_horario
       (un renglon por dia, con hora de inicio y fin tipo TIME).
       La vista vw_Horario_grupos lo muestra igual que la tabla original.
     * Tablas nuevas: Periodo, Maestro, Maestro_materia, Bloque,
       Maestro_disponibilidad, Aula, Demanda_grupo, Inscripcion,
       Opcion_horario, Opcion_horario_detalle, Usuario, Bitacora.
   ===================================================================== */
USE master;
GO
IF DB_ID('HorariosITT') IS NOT NULL
BEGIN
    ALTER DATABASE HorariosITT SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE HorariosITT;
END
GO
CREATE DATABASE HorariosITT;
GO
USE HorariosITT;
GO
SET NOCOUNT ON;
GO

/* ---------------------------------------------------------------------
   CATALOGOS
   --------------------------------------------------------------------- */

-- Periodos escolares (E-J = Enero-Junio, A-D = Agosto-Diciembre)
CREATE TABLE dbo.Periodo (
    Clave_periodo VARCHAR(10)  NOT NULL CONSTRAINT PK_Periodo PRIMARY KEY,
    Descripcion   VARCHAR(60)  NOT NULL,
    Fecha_inicio  DATE         NOT NULL,
    Fecha_fin     DATE         NOT NULL,
    Activo        BIT          NOT NULL CONSTRAINT DF_Periodo_Activo DEFAULT 0,
    CONSTRAINT CK_Periodo_Fechas CHECK (Fecha_fin > Fecha_inicio)
);
-- Solo puede haber un periodo activo a la vez (indice unico filtrado)
CREATE UNIQUE INDEX UX_Periodo_UnActivo ON dbo.Periodo(Activo) WHERE Activo = 1;
GO
PRINT 'Tabla Periodo creada...';

-- Alumnos (numero de control de 4 posiciones, segun la nota del profesor)
CREATE TABLE dbo.Alumno (
    Num_control            CHAR(4)      NOT NULL CONSTRAINT PK_Alumno PRIMARY KEY,
    Nombre                 VARCHAR(100) NOT NULL,
    Email                  VARCHAR(100) NULL,
    Estatus                VARCHAR(10)  NOT NULL CONSTRAINT DF_Alumno_Estatus DEFAULT 'VIGENTE',
    Max_materias           TINYINT      NOT NULL CONSTRAINT DF_Alumno_MaxMat DEFAULT 4,
    Requiere_accesibilidad BIT          NOT NULL CONSTRAINT DF_Alumno_Acces DEFAULT 0,
    CONSTRAINT CK_Alumno_NumControl CHECK (Num_control LIKE '[A-Z0-9][0-9][0-9][0-9]'),
    CONSTRAINT CK_Alumno_Estatus    CHECK (Estatus IN ('VIGENTE','BAJA_TEMP','BAJA_DEF','EGRESADO')),
    CONSTRAINT CK_Alumno_MaxMat     CHECK (Max_materias BETWEEN 1 AND 8)
);
GO
PRINT 'Tabla Alumno creada...';

-- Materias (clave de 1 posicion, segun la nota del profesor)
CREATE TABLE dbo.Materia (
    Clave_materia        CHAR(1)      NOT NULL CONSTRAINT PK_Materia PRIMARY KEY,
    Nombre               VARCHAR(100) NOT NULL CONSTRAINT UQ_Materia_Nombre UNIQUE,
    Semestre             TINYINT      NOT NULL,
    Creditos             TINYINT      NOT NULL CONSTRAINT DF_Materia_Creditos DEFAULT 5,
    Horas_semana         TINYINT      NOT NULL CONSTRAINT DF_Materia_Horas DEFAULT 4,
    Requiere_laboratorio BIT          NOT NULL CONSTRAINT DF_Materia_Lab DEFAULT 0,
    CONSTRAINT CK_Materia_Clave    CHECK (Clave_materia LIKE '[A-Z]'),
    CONSTRAINT CK_Materia_Semestre CHECK (Semestre BETWEEN 1 AND 12),
    CONSTRAINT CK_Materia_Creditos CHECK (Creditos BETWEEN 1 AND 10),
    CONSTRAINT CK_Materia_Horas    CHECK (Horas_semana BETWEEN 1 AND 10)
);
GO
PRINT 'Tabla Materia creada...';

-- Reticula: solo se registran las materias que SI tienen prerrequisito.
-- (El original guardaba NULL; con NULL no se puede tener llave primaria.)
-- Este diseno permite que una materia tenga varios prerrequisitos.
CREATE TABLE dbo.Reticula (
    Clave_materia CHAR(1) NOT NULL,
    Prerequisito  CHAR(1) NOT NULL,
    CONSTRAINT PK_Reticula PRIMARY KEY (Clave_materia, Prerequisito),
    CONSTRAINT FK_Reticula_Materia FOREIGN KEY (Clave_materia) REFERENCES dbo.Materia(Clave_materia),
    CONSTRAINT FK_Reticula_Prereq  FOREIGN KEY (Prerequisito)  REFERENCES dbo.Materia(Clave_materia),
    CONSTRAINT CK_Reticula_NoMismaMateria CHECK (Clave_materia <> Prerequisito)
);
GO
PRINT 'Tabla Reticula creada...';

-- Kardex / historial de calificaciones
-- Oportunidad: 1 = curso ordinario, 2 = repeticion, 3 = especial
CREATE TABLE dbo.HistorialCalificacion (
    Num_control   CHAR(4)     NOT NULL,
    Clave_materia CHAR(1)     NOT NULL,
    Clave_periodo VARCHAR(10) NOT NULL,
    Calificacion  TINYINT     NOT NULL,
    Oportunidad   TINYINT     NOT NULL CONSTRAINT DF_Hist_Oport DEFAULT 1,
    -- Calificacion minima aprobatoria del TecNM: 70
    Aprobada AS (CONVERT(BIT, CASE WHEN Calificacion >= 70 THEN 1 ELSE 0 END)) PERSISTED,
    CONSTRAINT PK_HistorialCalificacion PRIMARY KEY (Num_control, Clave_materia, Clave_periodo),
    CONSTRAINT FK_Hist_Alumno  FOREIGN KEY (Num_control)   REFERENCES dbo.Alumno(Num_control),
    CONSTRAINT FK_Hist_Materia FOREIGN KEY (Clave_materia) REFERENCES dbo.Materia(Clave_materia),
    CONSTRAINT FK_Hist_Periodo FOREIGN KEY (Clave_periodo) REFERENCES dbo.Periodo(Clave_periodo),
    CONSTRAINT CK_Hist_Calif   CHECK (Calificacion BETWEEN 0 AND 100),
    CONSTRAINT CK_Hist_Oport   CHECK (Oportunidad BETWEEN 1 AND 3)
);
GO
PRINT 'Tabla HistorialCalificacion creada...';

/* ---------------------------------------------------------------------
   MAESTROS, HORAS Y AULAS
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Maestro (
    Clave_maestro CHAR(4)      NOT NULL CONSTRAINT PK_Maestro PRIMARY KEY,
    Nombre        VARCHAR(100) NOT NULL,
    Max_grupos    TINYINT      NULL,       -- NULL = sin limite
    Activo        BIT          NOT NULL CONSTRAINT DF_Maestro_Activo DEFAULT 1,
    CONSTRAINT CK_Maestro_Clave CHECK (Clave_maestro LIKE 'M[0-9][0-9][0-9]'),
    CONSTRAINT CK_Maestro_Max   CHECK (Max_grupos IS NULL OR Max_grupos BETWEEN 1 AND 10)
);
GO
PRINT 'Tabla Maestro creada...';

-- Bloques de hora del dia (08-09, 09-10, ...)
CREATE TABLE dbo.Bloque (
    Id_bloque   TINYINT NOT NULL CONSTRAINT PK_Bloque PRIMARY KEY,
    Hora_inicio TIME(0) NOT NULL CONSTRAINT UQ_Bloque_Inicio UNIQUE,
    Hora_fin    TIME(0) NOT NULL,
    Etiqueta AS (CONVERT(VARCHAR(2), Hora_inicio, 108) + '-' + CONVERT(VARCHAR(2), Hora_fin, 108)),
    CONSTRAINT CK_Bloque_Horas CHECK (Hora_fin > Hora_inicio)
);
GO
PRINT 'Tabla Bloque creada...';

-- Materias que cada maestro puede impartir, en orden de preferencia
CREATE TABLE dbo.Maestro_materia (
    Clave_maestro CHAR(4) NOT NULL,
    Clave_materia CHAR(1) NOT NULL,
    Prioridad     TINYINT NOT NULL,   -- 1 = la que mas prefiere
    CONSTRAINT PK_Maestro_materia PRIMARY KEY (Clave_maestro, Clave_materia),
    CONSTRAINT UQ_Maestro_materia_Prioridad UNIQUE (Clave_maestro, Prioridad),
    CONSTRAINT FK_MM_Maestro FOREIGN KEY (Clave_maestro) REFERENCES dbo.Maestro(Clave_maestro),
    CONSTRAINT FK_MM_Materia FOREIGN KEY (Clave_materia) REFERENCES dbo.Materia(Clave_materia),
    CONSTRAINT CK_MM_Prioridad CHECK (Prioridad BETWEEN 1 AND 10)
);
GO
PRINT 'Tabla Maestro_materia creada...';

-- Horas en que cada maestro esta disponible
CREATE TABLE dbo.Maestro_disponibilidad (
    Clave_maestro CHAR(4) NOT NULL,
    Id_bloque     TINYINT NOT NULL,
    CONSTRAINT PK_Maestro_disponibilidad PRIMARY KEY (Clave_maestro, Id_bloque),
    CONSTRAINT FK_MD_Maestro FOREIGN KEY (Clave_maestro) REFERENCES dbo.Maestro(Clave_maestro),
    CONSTRAINT FK_MD_Bloque  FOREIGN KEY (Id_bloque)     REFERENCES dbo.Bloque(Id_bloque)
);
GO
PRINT 'Tabla Maestro_disponibilidad creada...';

-- Aulas y laboratorios. Accesible = planta baja / con rampa o elevador
CREATE TABLE dbo.Aula (
    Clave_aula VARCHAR(10) NOT NULL CONSTRAINT PK_Aula PRIMARY KEY,
    Edificio   VARCHAR(20) NOT NULL,
    Planta     TINYINT     NOT NULL,
    Tipo       VARCHAR(4)  NOT NULL,
    Capacidad  SMALLINT    NOT NULL,
    Accesible  BIT         NOT NULL,
    CONSTRAINT CK_Aula_Tipo  CHECK (Tipo IN ('AULA','LAB')),
    CONSTRAINT CK_Aula_Cap   CHECK (Capacidad BETWEEN 1 AND 200),
    CONSTRAINT CK_Aula_Planta CHECK (Planta BETWEEN 0 AND 10)
);
GO
PRINT 'Tabla Aula creada...';

/* ---------------------------------------------------------------------
   GRUPOS Y HORARIOS  (reemplaza a Horario_grupos)
   --------------------------------------------------------------------- */
-- Paquete: semestre + letra (1A, 1B, 2A...). Un paquete es un bloque de
-- grupos del mismo semestre que no chocan entre si.
CREATE TABLE dbo.Grupo (
    Id_grupo      INT          NOT NULL IDENTITY(1,1) CONSTRAINT PK_Grupo PRIMARY KEY,
    Clave_periodo VARCHAR(10)  NOT NULL,
    Clave_materia CHAR(1)      NOT NULL,
    Grupo         CHAR(1)      NOT NULL,
    Paquete       VARCHAR(3)   NOT NULL,
    Clave_maestro CHAR(4)      NULL,     -- NULL = maestro PENDIENTE
    Clave_aula    VARCHAR(10)  NULL,     -- NULL = aula por asignar
    Cupo          SMALLINT     NOT NULL CONSTRAINT DF_Grupo_Cupo DEFAULT 30,
    Inscritos     SMALLINT     NOT NULL CONSTRAINT DF_Grupo_Inscritos DEFAULT 0,
    CONSTRAINT UQ_Grupo_MateriaGrupo  UNIQUE (Clave_periodo, Clave_materia, Grupo),
    CONSTRAINT UQ_Grupo_PaqueteMateria UNIQUE (Clave_periodo, Paquete, Clave_materia),
    CONSTRAINT FK_Grupo_Periodo FOREIGN KEY (Clave_periodo) REFERENCES dbo.Periodo(Clave_periodo),
    CONSTRAINT FK_Grupo_Materia FOREIGN KEY (Clave_materia) REFERENCES dbo.Materia(Clave_materia),
    CONSTRAINT FK_Grupo_Maestro FOREIGN KEY (Clave_maestro) REFERENCES dbo.Maestro(Clave_maestro),
    CONSTRAINT FK_Grupo_Aula    FOREIGN KEY (Clave_aula)    REFERENCES dbo.Aula(Clave_aula),
    CONSTRAINT CK_Grupo_Letra   CHECK (Grupo LIKE '[A-Z]'),
    CONSTRAINT CK_Grupo_Paquete CHECK (Paquete LIKE '[1-9][A-Z]' OR Paquete LIKE '1[0-2][A-Z]'),
    CONSTRAINT CK_Grupo_Cupo    CHECK (Cupo BETWEEN 1 AND 200),
    -- El cupo no se puede rebasar
    CONSTRAINT CK_Grupo_Inscritos CHECK (Inscritos BETWEEN 0 AND Cupo)
);
GO
PRINT 'Tabla Grupo creada...';

-- Un renglon por cada dia que se imparte el grupo (1=Lun ... 6=Sab)
CREATE TABLE dbo.Grupo_horario (
    Id_grupo    INT     NOT NULL,
    Dia         TINYINT NOT NULL,
    Hora_inicio TIME(0) NOT NULL,
    Hora_fin    TIME(0) NOT NULL,
    CONSTRAINT PK_Grupo_horario PRIMARY KEY (Id_grupo, Dia),
    CONSTRAINT FK_GH_Grupo FOREIGN KEY (Id_grupo) REFERENCES dbo.Grupo(Id_grupo) ON DELETE CASCADE,
    CONSTRAINT CK_GH_Dia   CHECK (Dia BETWEEN 1 AND 6),
    CONSTRAINT CK_GH_Horas CHECK (Hora_fin > Hora_inicio)
);
CREATE INDEX IX_Grupo_horario_Dia ON dbo.Grupo_horario(Dia, Hora_inicio, Hora_fin);
GO
PRINT 'Tabla Grupo_horario creada...';

-- Cantidad de grupos que se necesitan abrir por materia en un periodo
CREATE TABLE dbo.Demanda_grupo (
    Clave_periodo     VARCHAR(10) NOT NULL,
    Clave_materia     CHAR(1)     NOT NULL,
    Grupos_requeridos TINYINT     NOT NULL,
    Alumnos_estimados SMALLINT    NULL,
    Origen            VARCHAR(10) NOT NULL CONSTRAINT DF_Demanda_Origen DEFAULT 'MANUAL',
    CONSTRAINT PK_Demanda_grupo PRIMARY KEY (Clave_periodo, Clave_materia),
    CONSTRAINT FK_Demanda_Periodo FOREIGN KEY (Clave_periodo) REFERENCES dbo.Periodo(Clave_periodo),
    CONSTRAINT FK_Demanda_Materia FOREIGN KEY (Clave_materia) REFERENCES dbo.Materia(Clave_materia),
    CONSTRAINT CK_Demanda_Grupos  CHECK (Grupos_requeridos BETWEEN 1 AND 26),
    CONSTRAINT CK_Demanda_Origen  CHECK (Origen IN ('MANUAL','CALCULADA'))
);
GO
PRINT 'Tabla Demanda_grupo creada...';

/* ---------------------------------------------------------------------
   OPCIONES DE HORARIO E INSCRIPCION
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Opcion_horario (
    Id_opcion        INT         NOT NULL IDENTITY(1,1) CONSTRAINT PK_Opcion_horario PRIMARY KEY,
    Num_control      CHAR(4)     NOT NULL,
    Clave_periodo    VARCHAR(10) NOT NULL,
    Letra            CHAR(1)     NOT NULL,         -- Opcion A, B, C...
    Num_materias     TINYINT     NOT NULL,
    Materias_prio1   TINYINT     NOT NULL,         -- cuantas de prioridad 1 incluye
    Puntaje          SMALLINT    NOT NULL,         -- suma de prioridades (menor = mejor)
    Fecha_generacion DATETIME2(0) NOT NULL CONSTRAINT DF_Opcion_Fecha DEFAULT SYSDATETIME(),
    CONSTRAINT UQ_Opcion_Letra UNIQUE (Num_control, Clave_periodo, Letra),
    CONSTRAINT FK_Opcion_Alumno  FOREIGN KEY (Num_control)   REFERENCES dbo.Alumno(Num_control),
    CONSTRAINT FK_Opcion_Periodo FOREIGN KEY (Clave_periodo) REFERENCES dbo.Periodo(Clave_periodo),
    CONSTRAINT CK_Opcion_Letra   CHECK (Letra LIKE '[A-Z]')
);
GO
CREATE TABLE dbo.Opcion_horario_detalle (
    Id_opcion INT     NOT NULL,
    Id_grupo  INT     NOT NULL,
    Prioridad TINYINT NOT NULL,
    CONSTRAINT PK_Opcion_detalle PRIMARY KEY (Id_opcion, Id_grupo),
    CONSTRAINT FK_OD_Opcion FOREIGN KEY (Id_opcion) REFERENCES dbo.Opcion_horario(Id_opcion) ON DELETE CASCADE,
    CONSTRAINT FK_OD_Grupo  FOREIGN KEY (Id_grupo)  REFERENCES dbo.Grupo(Id_grupo) ON DELETE CASCADE
);
GO
PRINT 'Tablas Opcion_horario creadas...';

-- Carga academica definitiva del alumno
CREATE TABLE dbo.Inscripcion (
    Num_control       CHAR(4)      NOT NULL,
    Id_grupo          INT          NOT NULL,
    Fecha_inscripcion DATETIME2(0) NOT NULL CONSTRAINT DF_Inscripcion_Fecha DEFAULT SYSDATETIME(),
    CONSTRAINT PK_Inscripcion PRIMARY KEY (Num_control, Id_grupo),
    CONSTRAINT FK_Insc_Alumno FOREIGN KEY (Num_control) REFERENCES dbo.Alumno(Num_control),
    CONSTRAINT FK_Insc_Grupo  FOREIGN KEY (Id_grupo)    REFERENCES dbo.Grupo(Id_grupo)
);
GO
PRINT 'Tabla Inscripcion creada...';

/* ---------------------------------------------------------------------
   SEGURIDAD Y BITACORA
   --------------------------------------------------------------------- */
CREATE TABLE dbo.Usuario (
    Usuario       VARCHAR(20)   NOT NULL CONSTRAINT PK_Usuario PRIMARY KEY,
    Password_hash VARBINARY(64) NOT NULL,   -- SHA2_512(salt + password)
    Salt          VARBINARY(16) NOT NULL,
    Rol           VARCHAR(10)   NOT NULL,
    Num_control   CHAR(4)       NULL,
    CONSTRAINT FK_Usuario_Alumno FOREIGN KEY (Num_control) REFERENCES dbo.Alumno(Num_control),
    CONSTRAINT CK_Usuario_Rol CHECK (Rol IN ('ALUMNO','ADMIN')),
    CONSTRAINT CK_Usuario_RolAlumno CHECK ((Rol = 'ALUMNO' AND Num_control IS NOT NULL)
                                        OR (Rol = 'ADMIN'  AND Num_control IS NULL))
);
GO
-- Registro paso a paso de lo que hacen los algoritmos (como en las presentaciones)
CREATE TABLE dbo.Bitacora (
    Id_bitacora   INT           NOT NULL IDENTITY(1,1) CONSTRAINT PK_Bitacora PRIMARY KEY,
    Fecha         DATETIME2(0)  NOT NULL CONSTRAINT DF_Bitacora_Fecha DEFAULT SYSDATETIME(),
    Proceso       VARCHAR(30)   NOT NULL,
    Clave_periodo VARCHAR(10)   NULL,
    Paso          INT           NULL,
    Mensaje       NVARCHAR(400) NOT NULL
);
GO
PRINT 'Tablas Usuario y Bitacora creadas...';
PRINT '=== 01_esquema.sql terminado ===';
GO

GO

/* ######################## 02_funciones_vistas.sql ######################## */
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

GO

/* ######################## 03_triggers.sql ######################## */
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

GO

/* ######################## 04_procedimientos.sql ######################## */
/* =====================================================================
   Archivo 04: Procedimientos almacenados
     A. Seguridad ............ sp_CrearUsuario, sp_ValidarLogin
     B. Alumnos .............. sp_GenerarOpcionesHorario, sp_GenerarOpcionesTodos,
                               sp_InscribirOpcion, sp_CancelarInscripcion
     C. Maestros ............. sp_AsignarMaestros
     D. Paquetes ............. sp_CalcularDemanda, sp_CrearPaquetes
     E. Aulas ................ sp_AsignarAulas, sp_ReasignarAulasAccesibles
   ===================================================================== */
USE HorariosITT;
GO
SET NOCOUNT ON;
GO

/* =====================================================================
   A. SEGURIDAD
   Las contrasenas se guardan como SHA2_512(salt + password); nunca en
   texto plano.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.sp_CrearUsuario
    @Usuario     VARCHAR(20),
    @Password    NVARCHAR(100),
    @Rol         VARCHAR(10),
    @Num_control CHAR(4) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF LEN(@Password) < 4
        THROW 50100, N'La contrasena debe tener al menos 4 caracteres.', 1;

    DECLARE @Salt VARBINARY(16) = CRYPT_GEN_RANDOM(16);
    DECLARE @Hash VARBINARY(64) = HASHBYTES('SHA2_512', @Salt + CONVERT(VARBINARY(200), @Password));

    IF EXISTS (SELECT 1 FROM dbo.Usuario WHERE Usuario = @Usuario)
        UPDATE dbo.Usuario
           SET Password_hash = @Hash, Salt = @Salt, Rol = @Rol, Num_control = @Num_control
         WHERE Usuario = @Usuario;
    ELSE
        INSERT INTO dbo.Usuario (Usuario, Password_hash, Salt, Rol, Num_control)
        VALUES (@Usuario, @Hash, @Salt, @Rol, @Num_control);
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_ValidarLogin
    @Usuario  VARCHAR(20),
    @Password NVARCHAR(100)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.Usuario,
           u.Rol,
           u.Num_control,
           COALESCE(a.Nombre, 'Administrador') AS Nombre
    FROM dbo.Usuario u
    LEFT JOIN dbo.Alumno a ON a.Num_control = u.Num_control
    WHERE u.Usuario = @Usuario
      AND u.Password_hash = HASHBYTES('SHA2_512', u.Salt + CONVERT(VARBINARY(200), @Password));
END;
GO

/* =====================================================================
   B. OPCIONES DE HORARIO PARA UN ALUMNO
   Algoritmo (presentacion "Algoritmo de creacion de paquetes para alumnos"):
     1. Materias a cursar con prioridad ........ fn_MateriasACursar
     2. Grupos de esas materias ................ fn_GruposDisponibles
     3. Se ordenan por prioridad y materia.
     4. Se toma el primer grupo y pasa a la opcion.
     5. Se eliminan de la lista los otros grupos de esa materia y todos
        los grupos que chocan con su horario.
     6. Se repite 4-5 hasta llenar las materias permitidas o vaciar la lista.
   Para obtener varias opciones distintas, el proceso se repite usando
   cada grupo de la lista como punto de inicio ("semilla"). Se descartan
   las opciones repetidas y se ordenan de mejor a peor:
     mas materias > mas materias de prioridad 1 > menor suma de prioridades.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.sp_GenerarOpcionesHorario
    @Num_control   CHAR(4),
    @Clave_periodo VARCHAR(10) = NULL,
    @Max_opciones  TINYINT     = 5,
    @Max_materias  TINYINT     = NULL,
    @Mostrar       BIT         = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    SET @Clave_periodo = COALESCE(@Clave_periodo, dbo.fn_PeriodoActivo());
    IF @Clave_periodo IS NULL
        THROW 50200, N'No hay periodo activo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Alumno WHERE Num_control = @Num_control AND Estatus = 'VIGENTE')
        THROW 50201, N'El alumno no existe o no esta vigente.', 1;
    IF @Max_opciones NOT BETWEEN 1 AND 26
        THROW 50202, N'El numero de opciones debe estar entre 1 y 26.', 1;
    IF @Max_materias IS NULL
        SELECT @Max_materias = Max_materias FROM dbo.Alumno WHERE Num_control = @Num_control;

    -- Pasos 1-3: grupos candidatos ordenados por prioridad y materia
    CREATE TABLE #Cand (
        Id_grupo      INT     NOT NULL PRIMARY KEY,
        Clave_materia CHAR(1) NOT NULL,
        Prioridad     TINYINT NOT NULL,
        Orden         INT     NOT NULL
    );
    INSERT INTO #Cand (Id_grupo, Clave_materia, Prioridad, Orden)
    SELECT gd.Id_grupo, gd.Clave_materia, gd.Prioridad,
           ROW_NUMBER() OVER (ORDER BY gd.Prioridad, gd.Clave_materia, gd.Grupo)
    FROM dbo.fn_GruposDisponibles(@Num_control, @Clave_periodo) gd
    WHERE gd.Lugares > 0;

    -- Pares de grupos candidatos que chocan entre si
    CREATE TABLE #Choque (Id1 INT NOT NULL, Id2 INT NOT NULL, PRIMARY KEY (Id1, Id2));
    INSERT INTO #Choque (Id1, Id2)
    SELECT t.Id_grupo1, t.Id_grupo2
    FROM dbo.vw_Traslape t
    WHERE t.Id_grupo1 IN (SELECT Id_grupo FROM #Cand)
      AND t.Id_grupo2 IN (SELECT Id_grupo FROM #Cand);

    CREATE TABLE #Disp (Id_grupo INT NOT NULL PRIMARY KEY, Clave_materia CHAR(1) NOT NULL,
                        Prioridad TINYINT NOT NULL, Orden INT NOT NULL);
    CREATE TABLE #Sel  (Id_grupo INT NOT NULL PRIMARY KEY, Prioridad TINYINT NOT NULL);
    CREATE TABLE #Res  (Num INT NOT NULL PRIMARY KEY, Firma VARCHAR(400) NOT NULL, Semilla INT NOT NULL,
                        Num_materias TINYINT NOT NULL, Prio1 TINYINT NOT NULL, Puntaje SMALLINT NOT NULL,
                        Rn INT NULL);
    CREATE TABLE #ResDet (Num INT NOT NULL, Id_grupo INT NOT NULL, Prioridad TINYINT NOT NULL,
                          PRIMARY KEY (Num, Id_grupo));

    DECLARE @Semilla INT = 1,
            @Total   INT = (SELECT COUNT(*) FROM #Cand),
            @Sig     INT,
            @Mat     CHAR(1),
            @Firma   VARCHAR(400),
            @Num     INT = 0;

    WHILE @Semilla <= @Total
    BEGIN
        DELETE FROM #Disp;
        DELETE FROM #Sel;
        INSERT INTO #Disp SELECT Id_grupo, Clave_materia, Prioridad, Orden FROM #Cand;

        -- Paso 4: el primer registro (la semilla) pasa a la opcion
        SET @Sig = (SELECT Id_grupo FROM #Cand WHERE Orden = @Semilla);

        WHILE @Sig IS NOT NULL AND (SELECT COUNT(*) FROM #Sel) < @Max_materias
        BEGIN
            INSERT INTO #Sel (Id_grupo, Prioridad)
            SELECT Id_grupo, Prioridad FROM #Disp WHERE Id_grupo = @Sig;

            SET @Mat = (SELECT Clave_materia FROM #Disp WHERE Id_grupo = @Sig);

            -- Paso 5: desaparecen los grupos de la misma materia y los que chocan
            DELETE d
            FROM #Disp d
            WHERE d.Clave_materia = @Mat
               OR EXISTS (SELECT 1 FROM #Choque c WHERE c.Id1 = @Sig AND c.Id2 = d.Id_grupo);

            -- Paso 6: el siguiente primer registro de la lista
            SET @Sig = NULL;
            SELECT TOP (1) @Sig = Id_grupo FROM #Disp ORDER BY Orden;
        END;

        SET @Firma = (SELECT STRING_AGG(CONVERT(VARCHAR(10), Id_grupo), ',') WITHIN GROUP (ORDER BY Id_grupo)
                      FROM #Sel);

        IF @Firma IS NOT NULL AND NOT EXISTS (SELECT 1 FROM #Res WHERE Firma = @Firma)
        BEGIN
            SET @Num += 1;
            INSERT INTO #Res (Num, Firma, Semilla, Num_materias, Prio1, Puntaje)
            SELECT @Num, @Firma, @Semilla, COUNT(*),
                   SUM(CASE WHEN Prioridad = 1 THEN 1 ELSE 0 END), SUM(Prioridad)
            FROM #Sel;
            INSERT INTO #ResDet (Num, Id_grupo, Prioridad)
            SELECT @Num, Id_grupo, Prioridad FROM #Sel;
        END;

        SET @Semilla += 1;
    END;

    -- Ordenar de mejor a peor
    WITH R AS (
        SELECT Rn, ROW_NUMBER() OVER (ORDER BY Num_materias DESC, Prio1 DESC, Puntaje ASC, Semilla ASC) AS Nuevo
        FROM #Res
    )
    UPDATE R SET Rn = Nuevo;

    BEGIN TRY
        BEGIN TRANSACTION;

        DELETE FROM dbo.Opcion_horario
        WHERE Num_control = @Num_control AND Clave_periodo = @Clave_periodo;

        INSERT INTO dbo.Opcion_horario (Num_control, Clave_periodo, Letra, Num_materias, Materias_prio1, Puntaje)
        SELECT @Num_control, @Clave_periodo, CHAR(64 + Rn), Num_materias, Prio1, Puntaje
        FROM #Res
        WHERE Rn <= @Max_opciones;

        INSERT INTO dbo.Opcion_horario_detalle (Id_opcion, Id_grupo, Prioridad)
        SELECT o.Id_opcion, d.Id_grupo, d.Prioridad
        FROM #Res r
        JOIN #ResDet d ON d.Num = r.Num
        JOIN dbo.Opcion_horario o ON o.Num_control = @Num_control
                                 AND o.Clave_periodo = @Clave_periodo
                                 AND o.Letra = CHAR(64 + r.Rn)
        WHERE r.Rn <= @Max_opciones;

        INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Mensaje)
        SELECT 'OPCIONES_ALUMNO', @Clave_periodo,
               CONCAT(N'Alumno ', @Num_control, N': ', @Total, N' grupos candidatos, ',
                      COUNT(*), N' combinaciones distintas, se guardaron ',
                      SUM(CASE WHEN Rn <= @Max_opciones THEN 1 ELSE 0 END), N' opciones.')
        FROM #Res;

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;

    IF @Mostrar = 1
    BEGIN
        SELECT Clave_materia, Nombre, Semestre, Prioridad, Tipo_curso
        FROM dbo.fn_MateriasACursar(@Num_control)
        ORDER BY Prioridad, Clave_materia;

        SELECT Letra AS Opcion, Clave_materia AS Materia, Nombre_materia, Grupo, Paquete, Prioridad,
               Hor_lun, Hor_mar, Hor_mie, Hor_jue, Hor_vie, Maestro, Aula
        FROM dbo.vw_OpcionesHorario
        WHERE Num_control = @Num_control AND Clave_periodo = @Clave_periodo
        ORDER BY Letra, Hora_inicio;
    END;

    RETURN (SELECT COUNT(*) FROM #Res WHERE Rn <= @Max_opciones);
END;
GO

-- Genera las opciones de todos los alumnos vigentes
CREATE OR ALTER PROCEDURE dbo.sp_GenerarOpcionesTodos
    @Clave_periodo VARCHAR(10) = NULL,
    @Max_opciones  TINYINT     = 5
AS
BEGIN
    SET NOCOUNT ON;
    SET @Clave_periodo = COALESCE(@Clave_periodo, dbo.fn_PeriodoActivo());

    DECLARE @nc CHAR(4);
    DECLARE c CURSOR LOCAL FAST_FORWARD FOR
        SELECT Num_control FROM dbo.Alumno WHERE Estatus = 'VIGENTE' ORDER BY Num_control;
    OPEN c;
    FETCH NEXT FROM c INTO @nc;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        EXEC dbo.sp_GenerarOpcionesHorario @Num_control = @nc, @Clave_periodo = @Clave_periodo,
                                           @Max_opciones = @Max_opciones, @Mostrar = 0;
        FETCH NEXT FROM c INTO @nc;
    END;
    CLOSE c;
    DEALLOCATE c;

    SELECT a.Num_control, a.Nombre, COUNT(o.Id_opcion) AS Opciones_generadas
    FROM dbo.Alumno a
    LEFT JOIN dbo.Opcion_horario o ON o.Num_control = a.Num_control AND o.Clave_periodo = @Clave_periodo
    WHERE a.Estatus = 'VIGENTE'
    GROUP BY a.Num_control, a.Nombre
    ORDER BY a.Num_control;
END;
GO

-- El alumno elige una de sus opciones y queda inscrito
CREATE OR ALTER PROCEDURE dbo.sp_InscribirOpcion
    @Num_control   CHAR(4),
    @Letra         CHAR(1),
    @Clave_periodo VARCHAR(10) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Clave_periodo = COALESCE(@Clave_periodo, dbo.fn_PeriodoActivo());

    IF NOT EXISTS (SELECT 1 FROM dbo.Opcion_horario
                   WHERE Num_control = @Num_control AND Clave_periodo = @Clave_periodo AND Letra = @Letra)
        THROW 50210, N'La opcion indicada no existe para este alumno.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        -- si ya estaba inscrito en el periodo, se reemplaza su carga
        DELETE i
        FROM dbo.Inscripcion i
        JOIN dbo.Grupo g ON g.Id_grupo = i.Id_grupo
        WHERE i.Num_control = @Num_control AND g.Clave_periodo = @Clave_periodo;

        INSERT INTO dbo.Inscripcion (Num_control, Id_grupo)
        SELECT @Num_control, d.Id_grupo
        FROM dbo.Opcion_horario o
        JOIN dbo.Opcion_horario_detalle d ON d.Id_opcion = o.Id_opcion
        WHERE o.Num_control = @Num_control AND o.Clave_periodo = @Clave_periodo AND o.Letra = @Letra;

        INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Mensaje)
        VALUES ('INSCRIPCION', @Clave_periodo,
                CONCAT(N'Alumno ', @Num_control, N' inscrito con la opcion ', @Letra, N'.'));

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;

    SELECT Clave_materia, Nombre_materia, Grupo, Paquete, Hor_lun, Hor_mar, Hor_mie, Hor_jue, Hor_vie,
           Maestro, Aula, Aula_accesible
    FROM dbo.vw_HorarioAlumno
    WHERE Num_control = @Num_control AND Clave_periodo = @Clave_periodo
    ORDER BY Hora_inicio;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_CancelarInscripcion
    @Num_control   CHAR(4),
    @Clave_periodo VARCHAR(10) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @Clave_periodo = COALESCE(@Clave_periodo, dbo.fn_PeriodoActivo());
    DELETE i
    FROM dbo.Inscripcion i
    JOIN dbo.Grupo g ON g.Id_grupo = i.Id_grupo
    WHERE i.Num_control = @Num_control AND g.Clave_periodo = @Clave_periodo;
END;
GO

/* =====================================================================
   C. ASIGNACION DE MAESTROS A GRUPOS EXISTENTES
   Algoritmo (presentacion "Algoritmo de asignacion de maestros en
   paquetes existentes"):
     1. Se cruzan los grupos programados con las materias y horas de cada
        maestro. Las opciones que no coinciden con un grupo programado se
        descartan automaticamente.
     2. Se asigna primero el grupo MAS RESTRINGIDO (el que tiene menos
        maestros posibles). En empate, la materia que el maestro prefiere
        y despues el maestro con menos opciones.
     3. Al asignar, se cancelan las demas opciones de ese grupo y las
        opciones del maestro a esa misma hora.
     4. Se repite hasta que no queden opciones. Los grupos sin maestro
        quedan como PENDIENTE.
   Cada decision se registra en la tabla Bitacora.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.sp_AsignarMaestros
    @Clave_periodo VARCHAR(10) = NULL,
    @Reiniciar     BIT = 0,       -- 1 = quita los maestros ya asignados y empieza de cero
    @Mostrar       BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Clave_periodo = COALESCE(@Clave_periodo, dbo.fn_PeriodoActivo());
    IF NOT EXISTS (SELECT 1 FROM dbo.Grupo WHERE Clave_periodo = @Clave_periodo)
        THROW 50400, N'No hay grupos programados en ese periodo.', 1;

    BEGIN TRY
    BEGIN TRANSACTION;

    IF @Reiniciar = 1
        UPDATE dbo.Grupo SET Clave_maestro = NULL WHERE Clave_periodo = @Clave_periodo;

    DELETE FROM dbo.Bitacora WHERE Proceso = 'ASIGNAR_MAESTROS' AND Clave_periodo = @Clave_periodo;

    -- Horas de cada grupo sin maestro
    CREATE TABLE #GB (Id_grupo INT NOT NULL, Dia TINYINT NOT NULL, Hora_inicio TIME(0) NOT NULL, Hora_fin TIME(0) NOT NULL);
    INSERT INTO #GB
    SELECT h.Id_grupo, h.Dia, h.Hora_inicio, h.Hora_fin
    FROM dbo.Grupo_horario h
    JOIN dbo.Grupo g ON g.Id_grupo = h.Id_grupo
    WHERE g.Clave_periodo = @Clave_periodo AND g.Clave_maestro IS NULL;

    -- Paso 1: opciones (maestro puede dar la materia y esta disponible en TODAS las horas del grupo)
    CREATE TABLE #Opc (Id_grupo INT NOT NULL, Clave_maestro CHAR(4) NOT NULL, Pref TINYINT NOT NULL,
                       PRIMARY KEY (Id_grupo, Clave_maestro));
    INSERT INTO #Opc (Id_grupo, Clave_maestro, Pref)
    SELECT g.Id_grupo, mm.Clave_maestro, mm.Prioridad
    FROM dbo.Grupo g
    JOIN dbo.Maestro_materia mm ON mm.Clave_materia = g.Clave_materia
    JOIN dbo.Maestro ma         ON ma.Clave_maestro = mm.Clave_maestro AND ma.Activo = 1
    WHERE g.Clave_periodo = @Clave_periodo
      AND g.Clave_maestro IS NULL
      AND EXISTS (SELECT 1 FROM #GB b WHERE b.Id_grupo = g.Id_grupo)
      AND NOT EXISTS (SELECT 1
                      FROM #GB b
                      WHERE b.Id_grupo = g.Id_grupo
                        AND NOT EXISTS (SELECT 1
                                        FROM dbo.Maestro_disponibilidad md
                                        JOIN dbo.Bloque bl ON bl.Id_bloque = md.Id_bloque
                                        WHERE md.Clave_maestro = mm.Clave_maestro
                                          AND bl.Hora_inicio <= b.Hora_inicio
                                          AND bl.Hora_fin    >= b.Hora_fin));

    -- Si ya habia maestros asignados, se cancelan las opciones que chocan con ellos
    DELETE o
    FROM #Opc o
    WHERE EXISTS (SELECT 1
                  FROM dbo.vw_Traslape t
                  JOIN dbo.Grupo g2 ON g2.Id_grupo = t.Id_grupo2
                  WHERE t.Id_grupo1 = o.Id_grupo AND g2.Clave_maestro = o.Clave_maestro);

    DECLARE @Paso INT = 0, @G INT, @M CHAR(4), @NG INT, @Pref TINYINT, @Msg NVARCHAR(400),
            @NumGrupos INT = (SELECT COUNT(DISTINCT Id_grupo) FROM #GB),
            @NumOpc    INT = (SELECT COUNT(*) FROM #Opc);

    INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Paso, Mensaje)
    VALUES ('ASIGNAR_MAESTROS', @Clave_periodo, 0,
            CONCAT(N'Inicio: ', @NumGrupos, N' grupos sin maestro y ', @NumOpc,
                   N' opciones maestro-grupo validas (se descartaron materias/horas sin necesidad).'));

    WHILE EXISTS (SELECT 1 FROM #Opc)
    BEGIN
        SET @Paso += 1;

        -- Paso 2: grupo mas restringido
        SELECT TOP (1) @G = o.Id_grupo, @M = o.Clave_maestro, @NG = ng.N, @Pref = o.Pref
        FROM #Opc o
        JOIN dbo.Grupo g ON g.Id_grupo = o.Id_grupo
        CROSS APPLY (SELECT COUNT(*) AS N FROM #Opc x WHERE x.Id_grupo = o.Id_grupo) ng
        CROSS APPLY (SELECT COUNT(*) AS N FROM #Opc x WHERE x.Clave_maestro = o.Clave_maestro) nm
        CROSS APPLY (SELECT MIN(b.Hora_inicio) AS H FROM #GB b WHERE b.Id_grupo = o.Id_grupo) hr
        ORDER BY ng.N, o.Pref, nm.N, hr.H, g.Paquete, g.Clave_materia;

        UPDATE dbo.Grupo SET Clave_maestro = @M WHERE Id_grupo = @G;

        SELECT @Msg = CONCAT(N'Paso ', @Paso, N': ', @M, N' imparte la materia ', g.Clave_materia,
                             N' grupo ', g.Grupo, N' (', dbo.fn_HorarioGrupo(g.Id_grupo), N'). ',
                             CASE WHEN @NG = 1 THEN N'Es el unico maestro posible para ese grupo.'
                                  ELSE CONCAT(N'Habia ', @NG, N' maestros posibles; es su preferencia ', @Pref, N'.') END)
        FROM dbo.Grupo g WHERE g.Id_grupo = @G;
        INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Paso, Mensaje)
        VALUES ('ASIGNAR_MAESTROS', @Clave_periodo, @Paso, @Msg);

        -- Paso 3: se cancelan las opciones que ya no son posibles
        DELETE FROM #Opc WHERE Id_grupo = @G;
        DELETE o
        FROM #Opc o
        WHERE o.Clave_maestro = @M
          AND EXISTS (SELECT 1 FROM dbo.vw_Traslape t WHERE t.Id_grupo1 = @G AND t.Id_grupo2 = o.Id_grupo);

        -- maestro con limite de grupos alcanzado
        IF EXISTS (SELECT 1 FROM dbo.Maestro ma
                   WHERE ma.Clave_maestro = @M AND ma.Max_grupos IS NOT NULL
                     AND ma.Max_grupos <= (SELECT COUNT(*) FROM dbo.Grupo
                                           WHERE Clave_maestro = @M AND Clave_periodo = @Clave_periodo))
            DELETE FROM #Opc WHERE Clave_maestro = @M;
    END;

    -- Paso 4: pendientes
    INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Paso, Mensaje)
    SELECT 'ASIGNAR_MAESTROS', @Clave_periodo, @Paso + 1,
           CONCAT(N'PENDIENTE: materia ', p.Clave_materia, N' grupo ', p.Grupo, N' (', p.Horario,
                  N') - ningun maestro disponible puede impartirla a esa hora.')
    FROM dbo.vw_GruposPendientes p
    WHERE p.Clave_periodo = @Clave_periodo;

    COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;

    IF @Mostrar = 1
    BEGIN
        SELECT Paso, Mensaje FROM dbo.Bitacora
        WHERE Proceso = 'ASIGNAR_MAESTROS' AND Clave_periodo = @Clave_periodo
        ORDER BY Id_bitacora;

        SELECT paquete, Materia, Grupo, Hor_lun, Hor_mar, Hor_mie, Hor_jue, Hor_vie, Maestro
        FROM dbo.vw_Horario_grupos
        WHERE periodo = @Clave_periodo
        ORDER BY paquete, Hora_inicio;
    END;
END;
GO

/* =====================================================================
   D. CREACION DE PAQUETES (GRUPOS) DESDE CERO
   Algoritmo (presentacion "Algoritmo de creacion de paquetes de horarios"):
     1. Cantidad de grupos por materia ........ Demanda_grupo
        (capturada o calculada con sp_CalcularDemanda desde el kardex)
     2. Disponibilidad y materias por maestro . Maestro_disponibilidad / Maestro_materia
     3. Se forman las opciones (maestro, hora, materia) y los paquetes
        del semestre (1A, 1B, 1C, 2A, ...).
     4. Se acomoda primero la materia MAS RESTRINGIDA (menos opciones
        por grupo que le falta). En empate, preferencia del maestro y el
        maestro con menos opciones. El grupo se pone en un paquete que
        tenga libre esa hora y que aun no tenga esa materia. Se marca al
        maestro ocupado a esa hora y se incrementa el contador.
     5. Lo que no se pudo cubrir con maestro se coloca en un hueco libre
        con maestro PENDIENTE.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.sp_CalcularDemanda
    @Clave_periodo       VARCHAR(10),
    @Cupo                SMALLINT = 30,
    @Sobrescribir_manual BIT = 0
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.Periodo WHERE Clave_periodo = @Clave_periodo)
        THROW 50300, N'El periodo no existe.', 1;

    WITH D AS (
        SELECT mc.Clave_materia, COUNT(*) AS Alumnos
        FROM dbo.Alumno a
        CROSS APPLY dbo.fn_MateriasACursar(a.Num_control) mc
        WHERE a.Estatus = 'VIGENTE'
        GROUP BY mc.Clave_materia
    )
    MERGE dbo.Demanda_grupo AS t
    USING (SELECT @Clave_periodo AS Clave_periodo, Clave_materia, Alumnos,
                  CONVERT(TINYINT, CEILING(Alumnos * 1.0 / @Cupo)) AS Grupos
           FROM D) AS s
       ON t.Clave_periodo = s.Clave_periodo AND t.Clave_materia = s.Clave_materia
    WHEN MATCHED AND (t.Origen = 'CALCULADA' OR @Sobrescribir_manual = 1) THEN
        UPDATE SET Grupos_requeridos = s.Grupos, Alumnos_estimados = s.Alumnos, Origen = 'CALCULADA'
    WHEN NOT MATCHED THEN
        INSERT (Clave_periodo, Clave_materia, Grupos_requeridos, Alumnos_estimados, Origen)
        VALUES (s.Clave_periodo, s.Clave_materia, s.Grupos, s.Alumnos, 'CALCULADA');

    SELECT m.Semestre, d.Clave_materia, m.Nombre, d.Alumnos_estimados, d.Grupos_requeridos, d.Origen
    FROM dbo.Demanda_grupo d
    JOIN dbo.Materia m ON m.Clave_materia = d.Clave_materia
    WHERE d.Clave_periodo = @Clave_periodo
    ORDER BY m.Semestre, d.Clave_materia;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_CrearPaquetes
    @Clave_periodo VARCHAR(10),
    @Dias          TINYINT  = 5,     -- 5 = lunes a viernes (como el script del profesor), 4 = lunes a jueves
    @Cupo          SMALLINT = 30,
    @Mostrar       BIT      = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Periodo WHERE Clave_periodo = @Clave_periodo)
        THROW 50300, N'El periodo no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.Demanda_grupo WHERE Clave_periodo = @Clave_periodo)
        THROW 50301, N'No hay demanda registrada para el periodo. Capture Demanda_grupo o ejecute sp_CalcularDemanda.', 1;
    IF EXISTS (SELECT 1 FROM dbo.Inscripcion i JOIN dbo.Grupo g ON g.Id_grupo = i.Id_grupo
               WHERE g.Clave_periodo = @Clave_periodo)
        THROW 50302, N'Ya hay alumnos inscritos en el periodo; no se pueden recrear los paquetes.', 1;
    IF @Dias NOT BETWEEN 1 AND 6
        THROW 50303, N'Los dias deben estar entre 1 y 6.', 1;

    DECLARE @Proc VARCHAR(30) = 'CREAR_PAQUETES';
    DELETE FROM dbo.Bitacora WHERE Proceso = @Proc AND Clave_periodo = @Clave_periodo;

    -- Paso 1: necesidades por materia
    CREATE TABLE #Nec (Clave_materia CHAR(1) NOT NULL PRIMARY KEY, Semestre TINYINT NOT NULL,
                       Requeridos TINYINT NOT NULL, Hechos TINYINT NOT NULL);
    INSERT INTO #Nec
    SELECT d.Clave_materia, m.Semestre, d.Grupos_requeridos, 0
    FROM dbo.Demanda_grupo d
    JOIN dbo.Materia m ON m.Clave_materia = d.Clave_materia
    WHERE d.Clave_periodo = @Clave_periodo;

    -- Paquetes por semestre = maximo de grupos requeridos en ese semestre
    CREATE TABLE #Paq (Paquete VARCHAR(3) NOT NULL PRIMARY KEY, Semestre TINYINT NOT NULL, Letra CHAR(1) NOT NULL);
    WITH N AS (SELECT TOP (26) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n FROM sys.all_objects)
    INSERT INTO #Paq (Paquete, Semestre, Letra)
    SELECT CONCAT(s.Semestre, CHAR(64 + N.n)), s.Semestre, CHAR(64 + N.n)
    FROM (SELECT Semestre, MAX(Requeridos) AS MaxG FROM #Nec GROUP BY Semestre) s
    JOIN N ON N.n <= s.MaxG;

    -- Casillas libres: cada paquete x cada bloque de hora
    CREATE TABLE #Slot (Paquete VARCHAR(3) NOT NULL, Id_bloque TINYINT NOT NULL,
                        Clave_materia CHAR(1) NULL, Clave_maestro CHAR(4) NULL,
                        PRIMARY KEY (Paquete, Id_bloque));
    INSERT INTO #Slot (Paquete, Id_bloque)
    SELECT p.Paquete, b.Id_bloque FROM #Paq p CROSS JOIN dbo.Bloque b;

    DECLARE @TotReq INT          = (SELECT SUM(Requeridos) FROM #Nec),
            @TotMat INT          = (SELECT COUNT(*) FROM #Nec),
            @TotPaq INT          = (SELECT COUNT(*) FROM #Paq),
            @Lista  VARCHAR(200) = (SELECT STRING_AGG(Paquete, ', ') WITHIN GROUP (ORDER BY Paquete) FROM #Paq);
    INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Paso, Mensaje)
    VALUES (@Proc, @Clave_periodo, 0,
            CONCAT(N'Inicio: se requieren ', @TotReq, N' grupos de ', @TotMat, N' materias en ',
                   @TotPaq, N' paquetes (', @Lista, N').'));

    CREATE TABLE #Opc (Clave_materia CHAR(1) NOT NULL, Clave_maestro CHAR(4) NOT NULL,
                       Id_bloque TINYINT NOT NULL, Paquete VARCHAR(3) NOT NULL, Pref TINYINT NOT NULL);

    DECLARE @Paso INT = 0, @Mat CHAR(1), @M CHAR(4), @B TINYINT, @P VARCHAR(3),
            @NOp INT, @Falta INT, @Pref TINYINT, @Msg NVARCHAR(400);

    WHILE 1 = 1
    BEGIN
        -- Paso 3: opciones vigentes
        DELETE FROM #Opc;
        INSERT INTO #Opc (Clave_materia, Clave_maestro, Id_bloque, Paquete, Pref)
        SELECT n.Clave_materia, mm.Clave_maestro, md.Id_bloque, s.Paquete, mm.Prioridad
        FROM #Nec n
        JOIN dbo.Maestro_materia mm        ON mm.Clave_materia = n.Clave_materia
        JOIN dbo.Maestro ma                ON ma.Clave_maestro = mm.Clave_maestro AND ma.Activo = 1
        JOIN dbo.Maestro_disponibilidad md ON md.Clave_maestro = mm.Clave_maestro
        JOIN #Paq p                        ON p.Semestre = n.Semestre
        JOIN #Slot s                       ON s.Paquete = p.Paquete AND s.Id_bloque = md.Id_bloque
                                          AND s.Clave_materia IS NULL
        WHERE n.Hechos < n.Requeridos
          -- el maestro no esta ocupado a esa hora
          AND NOT EXISTS (SELECT 1 FROM #Slot x WHERE x.Clave_maestro = mm.Clave_maestro AND x.Id_bloque = md.Id_bloque)
          -- el paquete aun no tiene esa materia
          AND NOT EXISTS (SELECT 1 FROM #Slot x WHERE x.Paquete = p.Paquete AND x.Clave_materia = n.Clave_materia)
          -- limite de grupos del maestro
          AND (ma.Max_grupos IS NULL
               OR ma.Max_grupos > (SELECT COUNT(*) FROM #Slot x WHERE x.Clave_maestro = mm.Clave_maestro));

        IF @@ROWCOUNT = 0 BREAK;
        SET @Paso += 1;

        -- Paso 4: materia mas restringida
        SELECT TOP (1) @Mat = o.Clave_materia, @M = o.Clave_maestro, @B = o.Id_bloque, @P = o.Paquete,
                       @NOp = nm.N, @Falta = n.Requeridos - n.Hechos, @Pref = o.Pref
        FROM #Opc o
        JOIN #Nec n ON n.Clave_materia = o.Clave_materia
        CROSS APPLY (SELECT COUNT(*) AS N
                     FROM (SELECT DISTINCT x.Clave_maestro, x.Id_bloque FROM #Opc x
                           WHERE x.Clave_materia = o.Clave_materia) z) nm
        CROSS APPLY (SELECT COUNT(*) AS N
                     FROM (SELECT DISTINCT x.Clave_materia, x.Id_bloque FROM #Opc x
                           WHERE x.Clave_maestro = o.Clave_maestro) z) tm
        ORDER BY nm.N * 1.0 / (n.Requeridos - n.Hechos), o.Pref, tm.N, o.Id_bloque, o.Paquete;

        UPDATE #Slot SET Clave_materia = @Mat, Clave_maestro = @M WHERE Paquete = @P AND Id_bloque = @B;
        UPDATE #Nec  SET Hechos = Hechos + 1 WHERE Clave_materia = @Mat;

        SELECT @Msg = CONCAT(N'Paso ', @Paso, N': materia ', @Mat, N' en paquete ', @P, N' de ', b.Etiqueta,
                             N' con ', @M, N'. Le faltaban ', @Falta, N' grupo(s) y tenia ', @NOp,
                             N' opcion(es) maestro-hora', CASE WHEN @NOp <= @Falta THEN N' (la mas restringida).' ELSE N'.' END)
        FROM dbo.Bloque b WHERE b.Id_bloque = @B;
        INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Paso, Mensaje)
        VALUES (@Proc, @Clave_periodo, @Paso, @Msg);
    END;

    -- Paso 5: lo que falta se coloca con maestro PENDIENTE en un hueco libre
    WHILE EXISTS (SELECT 1 FROM #Nec WHERE Hechos < Requeridos)
    BEGIN
        SET @Mat = NULL;
        SELECT TOP (1) @Mat = n.Clave_materia, @P = s.Paquete, @B = s.Id_bloque
        FROM #Nec n
        JOIN #Paq p  ON p.Semestre = n.Semestre
        JOIN #Slot s ON s.Paquete = p.Paquete AND s.Clave_materia IS NULL
        WHERE n.Hechos < n.Requeridos
          AND NOT EXISTS (SELECT 1 FROM #Slot x WHERE x.Paquete = p.Paquete AND x.Clave_materia = n.Clave_materia)
        ORDER BY n.Semestre, n.Clave_materia, s.Paquete, s.Id_bloque;

        IF @Mat IS NULL BREAK;
        SET @Paso += 1;

        UPDATE #Slot SET Clave_materia = @Mat WHERE Paquete = @P AND Id_bloque = @B;
        UPDATE #Nec  SET Hechos = Hechos + 1 WHERE Clave_materia = @Mat;

        INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Paso, Mensaje)
        SELECT @Proc, @Clave_periodo, @Paso,
               CONCAT(N'Paso ', @Paso, N': materia ', @Mat, N' en paquete ', @P, N' de ', b.Etiqueta,
                      N' queda con maestro PENDIENTE (ningun maestro disponible).')
        FROM dbo.Bloque b WHERE b.Id_bloque = @B;
    END;

    INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Paso, Mensaje)
    SELECT @Proc, @Clave_periodo, @Paso + 1,
           CONCAT(N'SIN LUGAR: materia ', Clave_materia, N' necesitaba ', Requeridos - Hechos,
                  N' grupo(s) mas y no hay horas libres en los paquetes.')
    FROM #Nec WHERE Hechos < Requeridos;

    -- Se guardan los grupos y sus horarios
    BEGIN TRY
        BEGIN TRANSACTION;

        DELETE FROM dbo.Opcion_horario WHERE Clave_periodo = @Clave_periodo;
        DELETE FROM dbo.Grupo WHERE Clave_periodo = @Clave_periodo;

        INSERT INTO dbo.Grupo (Clave_periodo, Clave_materia, Grupo, Paquete, Clave_maestro, Cupo)
        SELECT @Clave_periodo, s.Clave_materia, p.Letra, s.Paquete, s.Clave_maestro, @Cupo
        FROM #Slot s
        JOIN #Paq p ON p.Paquete = s.Paquete
        WHERE s.Clave_materia IS NOT NULL;

        INSERT INTO dbo.Grupo_horario (Id_grupo, Dia, Hora_inicio, Hora_fin)
        SELECT g.Id_grupo, d.Dia, b.Hora_inicio, b.Hora_fin
        FROM #Slot s
        JOIN dbo.Grupo g  ON g.Clave_periodo = @Clave_periodo AND g.Paquete = s.Paquete
                         AND g.Clave_materia = s.Clave_materia
        JOIN dbo.Bloque b ON b.Id_bloque = s.Id_bloque
        CROSS JOIN (VALUES (1),(2),(3),(4),(5),(6)) d(Dia)
        WHERE d.Dia <= @Dias;

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;

    IF @Mostrar = 1
    BEGIN
        SELECT Paso, Mensaje FROM dbo.Bitacora
        WHERE Proceso = @Proc AND Clave_periodo = @Clave_periodo
        ORDER BY Id_bitacora;

        -- Vista tipo "tabla de paquetes" de la presentacion: una fila por hora, una columna por paquete
        SELECT p.Paquete, b.Etiqueta AS Horario,
               ISNULL(s.Clave_materia, '') AS Materia,
               CASE WHEN s.Clave_materia IS NULL THEN '' ELSE ISNULL(s.Clave_maestro, 'PEND') END AS Maestro
        FROM #Paq p
        CROSS JOIN dbo.Bloque b
        LEFT JOIN #Slot s ON s.Paquete = p.Paquete AND s.Id_bloque = b.Id_bloque
        ORDER BY p.Paquete, b.Id_bloque;
    END;
END;
GO

/* =====================================================================
   E. AULAS
   El profesor menciono que el aula es relevante si algun alumno tiene
   una situacion que le dificulte trasladarse. Por eso:
     * sp_AsignarAulas: asigna aulas sin choques (laboratorio a las
       materias que lo requieren). Guarda las aulas accesibles para los
       grupos que tienen alumnos que las necesitan.
     * sp_ReasignarAulasAccesibles: si un alumno que requiere
       accesibilidad quedo inscrito en un aula no accesible, se busca un
       aula accesible libre o se intercambia con otro grupo.
   ===================================================================== */
CREATE OR ALTER PROCEDURE dbo.sp_AsignarAulas
    @Clave_periodo VARCHAR(10) = NULL,
    @Reiniciar     BIT = 0,
    @Mostrar       BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Clave_periodo = COALESCE(@Clave_periodo, dbo.fn_PeriodoActivo());

    IF @Reiniciar = 1
        UPDATE dbo.Grupo SET Clave_aula = NULL WHERE Clave_periodo = @Clave_periodo;

    DELETE FROM dbo.Bitacora WHERE Proceso = 'ASIGNAR_AULAS' AND Clave_periodo = @Clave_periodo;

    DECLARE @G INT, @Aula VARCHAR(10), @Nec BIT, @Lab BIT, @Cupo SMALLINT;
    DECLARE c CURSOR LOCAL STATIC FOR
        SELECT g.Id_grupo,
               CONVERT(BIT, CASE WHEN EXISTS (SELECT 1 FROM dbo.Inscripcion i
                                              JOIN dbo.Alumno a ON a.Num_control = i.Num_control
                                              WHERE i.Id_grupo = g.Id_grupo AND a.Requiere_accesibilidad = 1)
                                 THEN 1 ELSE 0 END) AS Necesita,
               m.Requiere_laboratorio,
               g.Cupo
        FROM dbo.Grupo g
        JOIN dbo.Materia m ON m.Clave_materia = g.Clave_materia
        WHERE g.Clave_periodo = @Clave_periodo AND g.Clave_aula IS NULL
        ORDER BY Necesita DESC, m.Requiere_laboratorio DESC, g.Paquete, g.Clave_materia;

    BEGIN TRY
    BEGIN TRANSACTION;
    OPEN c;
    FETCH NEXT FROM c INTO @G, @Nec, @Lab, @Cupo;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @Aula = NULL;
        SELECT TOP (1) @Aula = a.Clave_aula
        FROM dbo.Aula a
        WHERE a.Tipo = CASE WHEN @Lab = 1 THEN 'LAB' ELSE 'AULA' END
          AND a.Capacidad >= @Cupo
          AND (@Nec = 0 OR a.Accesible = 1)
          AND NOT EXISTS (SELECT 1
                          FROM dbo.vw_Traslape t
                          JOIN dbo.Grupo g2 ON g2.Id_grupo = t.Id_grupo2
                          WHERE t.Id_grupo1 = @G AND g2.Clave_aula = a.Clave_aula)
        -- si el grupo no lo necesita, se prefieren aulas NO accesibles (se reservan las accesibles)
        ORDER BY CASE WHEN @Nec = 1 THEN 0 ELSE a.Accesible END, a.Capacidad, a.Clave_aula;

        IF @Aula IS NOT NULL
            UPDATE dbo.Grupo SET Clave_aula = @Aula WHERE Id_grupo = @G;
        ELSE
            INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Mensaje)
            SELECT 'ASIGNAR_AULAS', @Clave_periodo,
                   CONCAT(N'Sin aula disponible para materia ', Clave_materia, N' grupo ', Grupo,
                          N' (', dbo.fn_HorarioGrupo(Id_grupo), N').')
            FROM dbo.Grupo WHERE Id_grupo = @G;

        FETCH NEXT FROM c INTO @G, @Nec, @Lab, @Cupo;
    END;
    CLOSE c;
    DEALLOCATE c;
    COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;

    IF @Mostrar = 1
        SELECT hg.paquete, hg.Materia, hg.Grupo, dbo.fn_HorarioGrupo(hg.Id_grupo) AS Horario,
               hg.Aula, a.Tipo, a.Planta, a.Accesible
        FROM dbo.vw_Horario_grupos hg
        LEFT JOIN dbo.Aula a ON a.Clave_aula = hg.Aula
        WHERE hg.periodo = @Clave_periodo
        ORDER BY hg.paquete, hg.Hora_inicio;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_ReasignarAulasAccesibles
    @Clave_periodo VARCHAR(10) = NULL,
    @Mostrar       BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;
    SET @Clave_periodo = COALESCE(@Clave_periodo, dbo.fn_PeriodoActivo());

    DECLARE @Proc VARCHAR(30) = 'REASIGNAR_AULAS';
    DECLARE @G INT, @AulaVieja VARCHAR(10), @Tipo VARCHAR(4), @AulaNueva VARCHAR(10), @G2 INT, @Msg NVARCHAR(400);

    -- Grupos con algun alumno que requiere accesibilidad y aula NO accesible
    DECLARE c CURSOR LOCAL STATIC FOR
        SELECT DISTINCT g.Id_grupo, g.Clave_aula, a.Tipo
        FROM dbo.Grupo g
        JOIN dbo.Aula a        ON a.Clave_aula = g.Clave_aula
        JOIN dbo.Inscripcion i ON i.Id_grupo = g.Id_grupo
        JOIN dbo.Alumno al     ON al.Num_control = i.Num_control
        WHERE g.Clave_periodo = @Clave_periodo
          AND al.Requiere_accesibilidad = 1
          AND a.Accesible = 0;

    BEGIN TRY
    BEGIN TRANSACTION;
    OPEN c;
    FETCH NEXT FROM c INTO @G, @AulaVieja, @Tipo;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @AulaNueva = NULL;
        SET @G2 = NULL;

        -- 1) aula accesible libre a esa hora
        SELECT TOP (1) @AulaNueva = a.Clave_aula
        FROM dbo.Aula a
        WHERE a.Tipo = @Tipo AND a.Accesible = 1
          AND a.Capacidad >= (SELECT Cupo FROM dbo.Grupo WHERE Id_grupo = @G)
          AND NOT EXISTS (SELECT 1 FROM dbo.vw_Traslape t JOIN dbo.Grupo g2 ON g2.Id_grupo = t.Id_grupo2
                          WHERE t.Id_grupo1 = @G AND g2.Clave_aula = a.Clave_aula)
        ORDER BY a.Planta, a.Capacidad;

        IF @AulaNueva IS NOT NULL
        BEGIN
            UPDATE dbo.Grupo SET Clave_aula = @AulaNueva WHERE Id_grupo = @G;
            SET @Msg = CONCAT(N'Grupo ', @G, N': se cambia del aula ', @AulaVieja, N' al aula accesible libre ', @AulaNueva, N'.');
        END
        ELSE
        BEGIN
            -- 2) intercambio con un grupo a la misma hora, en aula accesible, sin alumnos que la necesiten
            SELECT TOP (1) @G2 = g2.Id_grupo, @AulaNueva = g2.Clave_aula
            FROM dbo.vw_Traslape t
            JOIN dbo.Grupo g2 ON g2.Id_grupo = t.Id_grupo2
            JOIN dbo.Aula a   ON a.Clave_aula = g2.Clave_aula
            WHERE t.Id_grupo1 = @G
              AND a.Accesible = 1 AND a.Tipo = @Tipo
              AND NOT EXISTS (SELECT 1 FROM dbo.Inscripcion i JOIN dbo.Alumno al ON al.Num_control = i.Num_control
                              WHERE i.Id_grupo = g2.Id_grupo AND al.Requiere_accesibilidad = 1)
            ORDER BY g2.Inscritos;

            IF @G2 IS NOT NULL
            BEGIN
                UPDATE dbo.Grupo SET Clave_aula = NULL       WHERE Id_grupo = @G2;
                UPDATE dbo.Grupo SET Clave_aula = @AulaNueva WHERE Id_grupo = @G;
                UPDATE dbo.Grupo SET Clave_aula = @AulaVieja WHERE Id_grupo = @G2;
                SET @Msg = CONCAT(N'Grupo ', @G, N': intercambia el aula ', @AulaVieja, N' por ', @AulaNueva,
                                  N' con el grupo ', @G2, N'.');
            END
            ELSE
                SET @Msg = CONCAT(N'Grupo ', @G, N': NO hay aula accesible disponible a esa hora. Revisar manualmente.');
        END;

        INSERT INTO dbo.Bitacora (Proceso, Clave_periodo, Mensaje) VALUES (@Proc, @Clave_periodo, @Msg);
        FETCH NEXT FROM c INTO @G, @AulaVieja, @Tipo;
    END;
    CLOSE c;
    DEALLOCATE c;
    COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH;

    IF @Mostrar = 1
        SELECT Num_control, Alumno, Clave_materia, Grupo, Aula, Aula_accesible
        FROM dbo.vw_HorarioAlumno
        WHERE Clave_periodo = @Clave_periodo AND Requiere_accesibilidad = 1
        ORDER BY Num_control, Hora_inicio;
END;
GO

PRINT '=== 04_procedimientos.sql terminado ===';
GO

GO

/* ######################## 05_datos.sql ######################## */
/* =====================================================================
   Archivo 05: Datos de prueba
   Son los datos del script y de los Excel del profesor, mas los
   catalogos nuevos (periodos, maestros, aulas, usuarios).
   ===================================================================== */
USE HorariosITT;
GO
SET NOCOUNT ON;
GO

-- Periodos
INSERT INTO dbo.Periodo (Clave_periodo, Descripcion, Fecha_inicio, Fecha_fin, Activo) VALUES
('A-D 25', 'Agosto-Diciembre 2025', '2025-08-18', '2025-12-12', 0),   -- periodo ya cursado (kardex)
('E-J 26', 'Enero-Junio 2026',      '2026-01-26', '2026-06-12', 1),   -- periodo en reinscripcion
('A-D 26', 'Agosto-Diciembre 2026', '2026-08-17', '2026-12-11', 0);   -- periodo para crear paquetes
PRINT 'Datos de Periodo agregados...';

-- Bloques de hora
INSERT INTO dbo.Bloque (Id_bloque, Hora_inicio, Hora_fin) VALUES
(1, '08:00', '09:00'),
(2, '09:00', '10:00'),
(3, '10:00', '11:00'),
(4, '11:00', '12:00');
PRINT 'Datos de Bloque agregados...';

-- Alumnos (E001-E003 del profesor; E004 de nuevo ingreso que requiere aula accesible)
INSERT INTO dbo.Alumno (Num_control, Nombre, Email, Requiere_accesibilidad) VALUES
('E001', 'Alumno Ejemplo 1', 'e001@tijuana.tecnm.mx', 0),
('E002', 'Alumno Ejemplo 2', 'e002@tijuana.tecnm.mx', 0),
('E003', 'Alumno Ejemplo 3', 'e003@tijuana.tecnm.mx', 0),
('E004', 'Alumno Ejemplo 4', 'e004@tijuana.tecnm.mx', 1);
PRINT 'Datos de Alumno agregados...';

-- Materias
INSERT INTO dbo.Materia (Clave_materia, Nombre, Semestre, Creditos, Horas_semana, Requiere_laboratorio) VALUES
-- Primer semestre
('A', 'Matemáticas I',     1, 5, 5, 0),
('C', 'Historia',          1, 4, 5, 0),
('F', 'Programación I',    1, 5, 5, 1),
('J', 'Música',            1, 4, 5, 0),
-- Segundo semestre
('B', 'Matemáticas II',    2, 5, 5, 0),
('D', 'Ética',             2, 4, 5, 0),
('G', 'Programación II',   2, 5, 5, 1),
('H', 'Dibujo',            2, 4, 5, 0),
-- Tercer semestre
('E', 'Estadística',       3, 5, 5, 0),
('I', 'Diseño artístico',  3, 4, 5, 0),
('K', 'Taller de lectura', 3, 4, 5, 0),
('L', 'Base de datos',     3, 5, 5, 1);
PRINT 'Datos de Materia agregados...';

-- Reticula (solo las materias con prerrequisito)
INSERT INTO dbo.Reticula (Clave_materia, Prerequisito) VALUES
('B', 'A'),
('E', 'B'),
('G', 'F'),
('I', 'H');
PRINT 'Datos de Reticula agregados...';

-- Historial de calificaciones (cursadas en A-D 25)
INSERT INTO dbo.HistorialCalificacion (Num_control, Clave_materia, Clave_periodo, Calificacion, Oportunidad) VALUES
-- Alumno E001
('E001', 'A', 'A-D 25', 0,   1),   -- No aprobada
('E001', 'C', 'A-D 25', 100, 1),   -- Aprobada
('E001', 'F', 'A-D 25', 80,  1),   -- Aprobada
('E001', 'J', 'A-D 25', 0,   1),   -- No aprobada
-- Alumno E002
('E002', 'A', 'A-D 25', 90,  1),   -- Aprobada
('E002', 'C', 'A-D 25', 0,   1),   -- No aprobada
('E002', 'F', 'A-D 25', 0,   1),   -- No aprobada
('E002', 'J', 'A-D 25', 100, 1),   -- Aprobada
-- Alumno E003
('E003', 'A', 'A-D 25', 80,  1),   -- Aprobada
('E003', 'C', 'A-D 25', 90,  1),   -- Aprobada
('E003', 'F', 'A-D 25', 100, 1),   -- Aprobada
('E003', 'J', 'A-D 25', 85,  1);   -- Aprobada
PRINT 'Datos de HistorialCalificacion agregados...';

-- Maestros (Excel "Ejercicio de registro de maestros a horarios")
INSERT INTO dbo.Maestro (Clave_maestro, Nombre) VALUES
('M001', 'Maestro Ejemplo 1'), ('M002', 'Maestro Ejemplo 2'), ('M003', 'Maestro Ejemplo 3'),
('M004', 'Maestro Ejemplo 4'), ('M005', 'Maestro Ejemplo 5'), ('M006', 'Maestro Ejemplo 6'),
('M007', 'Maestro Ejemplo 7'), ('M008', 'Maestro Ejemplo 8'), ('M009', 'Maestro Ejemplo 9'),
('M010', 'Maestro Ejemplo 10');
PRINT 'Datos de Maestro agregados...';

-- Materias que puede impartir cada maestro, en orden de preferencia
INSERT INTO dbo.Maestro_materia (Clave_maestro, Clave_materia, Prioridad) VALUES
('M001','A',1), ('M001','B',2), ('M001','E',3),
('M002','C',1), ('M002','D',2), ('M002','K',3), ('M002','L',4),
('M003','H',1), ('M003','I',2),
('M004','F',1), ('M004','G',2),
('M005','B',1), ('M005','E',2),
('M006','G',1), ('M006','F',2),
('M007','L',1), ('M007','K',2),
('M008','J',1),
('M009','A',1), ('M009','C',2), ('M009','D',3),
('M010','H',1), ('M010','I',2), ('M010','J',3);
PRINT 'Datos de Maestro_materia agregados...';

-- Horas disponibles de cada maestro (1=08-09, 2=09-10, 3=10-11, 4=11-12)
INSERT INTO dbo.Maestro_disponibilidad (Clave_maestro, Id_bloque) VALUES
('M001',1), ('M001',2), ('M001',3), ('M001',4),
('M002',2), ('M002',3), ('M002',4),
('M003',1), ('M003',3),
('M004',1), ('M004',2),
('M005',1), ('M005',2), ('M005',3), ('M005',4),
('M006',3), ('M006',4),
('M007',1), ('M007',2), ('M007',3),
('M008',1), ('M008',2),
('M009',1), ('M009',2), ('M009',3), ('M009',4),
('M010',1), ('M010',2), ('M010',3), ('M010',4);
PRINT 'Datos de Maestro_disponibilidad agregados...';

-- Aulas y laboratorios (planta 1 = planta baja, accesible)
INSERT INTO dbo.Aula (Clave_aula, Edificio, Planta, Tipo, Capacidad, Accesible) VALUES
('A101', 'Edificio A', 1, 'AULA', 35, 1),
('A102', 'Edificio A', 1, 'AULA', 35, 1),
('A103', 'Edificio A', 1, 'AULA', 35, 1),
('A201', 'Edificio A', 2, 'AULA', 40, 0),
('A202', 'Edificio A', 2, 'AULA', 40, 0),
('A203', 'Edificio A', 2, 'AULA', 40, 0),
('LAB1', 'Edificio L', 1, 'LAB',  30, 1),
('LAB2', 'Edificio L', 2, 'LAB',  30, 0),
('LAB3', 'Edificio L', 2, 'LAB',  30, 0);
PRINT 'Datos de Aula agregados...';
GO

/* ---------------------------------------------------------------------
   Horarios de grupos del periodo: se cargan TAL CUAL vienen en el
   script original del profesor (tabla Horario_grupos) y se convierten
   a la estructura normalizada Grupo + Grupo_horario.
   --------------------------------------------------------------------- */
CREATE TABLE #Horario_original (
    periodo VARCHAR(20) NOT NULL, paquete VARCHAR(10) NOT NULL, Materia VARCHAR(10) NOT NULL,
    Grupo VARCHAR(10) NOT NULL, Hor_lun VARCHAR(10) NULL, Hor_mar VARCHAR(10) NULL,
    Hor_mie VARCHAR(10) NULL, Hor_jue VARCHAR(10) NULL, Hor_vie VARCHAR(10) NULL
);
INSERT INTO #Horario_original (periodo, paquete, Materia, Grupo, Hor_lun, Hor_mar, Hor_mie, Hor_jue, Hor_vie) VALUES
('E-J 26','1A','A','A','08-09','08-09','08-09','08-09','08-09'),
('E-J 26','1A','C','A','09-10','09-10','09-10','09-10','09-10'),
('E-J 26','1A','F','A','10-11','10-11','10-11','10-11','10-11'),
('E-J 26','1A','J','A','11-12','11-12','11-12','11-12','11-12'),
('E-J 26','1B','A','B','11-12','11-12','11-12','11-12','11-12'),
('E-J 26','1B','C','B','08-09','08-09','08-09','08-09','08-09'),
('E-J 26','1B','F','B','09-10','09-10','09-10','09-10','09-10'),
('E-J 26','1B','J','B','10-11','10-11','10-11','10-11','10-11'),
('E-J 26','1C','A','C','10-11','10-11','10-11','10-11','10-11'),
('E-J 26','1C','C','C','11-12','11-12','11-12','11-12','11-12'),
('E-J 26','1C','F','C','08-09','08-09','08-09','08-09','08-09'),
('E-J 26','1C','J','C','09-10','09-10','09-10','09-10','09-10'),
('E-J 26','2A','B','A','08-09','08-09','08-09','08-09','08-09'),
('E-J 26','2A','D','A','09-10','09-10','09-10','09-10','09-10'),
('E-J 26','2A','G','A','10-11','10-11','10-11','10-11','10-11'),
('E-J 26','2A','H','A','11-12','11-12','11-12','11-12','11-12'),
('E-J 26','2B','B','B','10-11','10-11','10-11','10-11','10-11'),
('E-J 26','2B','D','B','11-12','11-12','11-12','11-12','11-12'),
('E-J 26','2B','G','B','08-09','08-09','08-09','08-09','08-09'),
('E-J 26','2B','H','B','09-10','09-10','09-10','09-10','09-10'),
('E-J 26','3A','E','A','08-09','08-09','08-09','08-09','08-09'),
('E-J 26','3A','K','A','09-10','09-10','09-10','09-10','09-10'),
('E-J 26','3A','L','A','10-11','10-11','10-11','10-11','10-11'),
('E-J 26','3A','I','A','11-12','11-12','11-12','11-12','11-12');

INSERT INTO dbo.Grupo (Clave_periodo, Clave_materia, Grupo, Paquete)
SELECT periodo, Materia, Grupo, paquete
FROM #Horario_original;

-- Cada columna Hor_xxx se convierte en un renglon (dia) con hora de inicio y fin
INSERT INTO dbo.Grupo_horario (Id_grupo, Dia, Hora_inicio, Hora_fin)
SELECT g.Id_grupo, d.Dia,
       CONVERT(TIME(0), LEFT(d.Hor, 2) + ':00'),
       CONVERT(TIME(0), RIGHT(d.Hor, 2) + ':00')
FROM #Horario_original h
JOIN dbo.Grupo g ON g.Clave_periodo = h.periodo AND g.Clave_materia = h.Materia AND g.Grupo = h.Grupo
CROSS APPLY (VALUES (1, h.Hor_lun), (2, h.Hor_mar), (3, h.Hor_mie), (4, h.Hor_jue), (5, h.Hor_vie)) d(Dia, Hor)
WHERE d.Hor IS NOT NULL;

DROP TABLE #Horario_original;
PRINT 'Datos de Grupo y Grupo_horario agregados (convertidos desde Horario_grupos)...';
GO

-- Demanda de grupos para crear paquetes en A-D 26 (ejemplo de la presentacion:
-- 3 grupos de cada materia de 1er semestre, 2 de 2do y 1 de 3ro)
INSERT INTO dbo.Demanda_grupo (Clave_periodo, Clave_materia, Grupos_requeridos, Origen)
SELECT 'A-D 26', Clave_materia,
       CASE Semestre WHEN 1 THEN 3 WHEN 2 THEN 2 ELSE 1 END, 'MANUAL'
FROM dbo.Materia;
PRINT 'Datos de Demanda_grupo agregados...';
GO

-- Usuarios del sistema (contrasena guardada con hash)
EXEC dbo.sp_CrearUsuario @Usuario = 'admin', @Password = N'admin123', @Rol = 'ADMIN';
EXEC dbo.sp_CrearUsuario @Usuario = 'E001',  @Password = N'1234', @Rol = 'ALUMNO', @Num_control = 'E001';
EXEC dbo.sp_CrearUsuario @Usuario = 'E002',  @Password = N'1234', @Rol = 'ALUMNO', @Num_control = 'E002';
EXEC dbo.sp_CrearUsuario @Usuario = 'E003',  @Password = N'1234', @Rol = 'ALUMNO', @Num_control = 'E003';
EXEC dbo.sp_CrearUsuario @Usuario = 'E004',  @Password = N'1234', @Rol = 'ALUMNO', @Num_control = 'E004';
PRINT 'Usuarios creados (admin/admin123, E001..E004/1234)...';
PRINT '=== 05_datos.sql terminado ===';
GO

GO

/* ######################## 06_demostracion.sql ######################## */
/* =====================================================================
   Archivo 06: Demostracion de los tres algoritmos
   Ejecutelo con "Results to Grid" para ver cada paso en una tabla.
   ===================================================================== */
USE HorariosITT;
GO
SET NOCOUNT ON;
GO

PRINT '=====================================================================';
PRINT ' 1. ASIGNACION DE MAESTROS A LOS GRUPOS EXISTENTES (E-J 26)';
PRINT '=====================================================================';
EXEC dbo.sp_AsignarMaestros @Clave_periodo = 'E-J 26', @Reiniciar = 1;
GO

PRINT '=====================================================================';
PRINT ' 2. ASIGNACION DE AULAS (E-J 26)';
PRINT '=====================================================================';
EXEC dbo.sp_AsignarAulas @Clave_periodo = 'E-J 26', @Reiniciar = 1;
GO

PRINT '=====================================================================';
PRINT ' 3. OPCIONES DE HORARIO POR ALUMNO (E-J 26)';
PRINT '=====================================================================';
PRINT '--- Estado de la reticula del alumno E001';
SELECT * FROM dbo.fn_EstadoReticula('E001') ORDER BY Semestre, Clave_materia;

PRINT '--- Alumno E001';
EXEC dbo.sp_GenerarOpcionesHorario @Num_control = 'E001', @Clave_periodo = 'E-J 26';
PRINT '--- Alumno E002';
EXEC dbo.sp_GenerarOpcionesHorario @Num_control = 'E002', @Clave_periodo = 'E-J 26';
PRINT '--- Alumno E003';
EXEC dbo.sp_GenerarOpcionesHorario @Num_control = 'E003', @Clave_periodo = 'E-J 26';
PRINT '--- Todos los alumnos';
EXEC dbo.sp_GenerarOpcionesTodos @Clave_periodo = 'E-J 26';
GO

PRINT '=====================================================================';
PRINT ' 4. INSCRIPCION Y REASIGNACION DE AULA ACCESIBLE';
PRINT '    E004 requiere aula accesible; se inscribe con su opcion A y';
PRINT '    despues se reubican sus grupos que quedaron en planta alta.';
PRINT '=====================================================================';
EXEC dbo.sp_InscribirOpcion @Num_control = 'E004', @Letra = 'A', @Clave_periodo = 'E-J 26';
EXEC dbo.sp_ReasignarAulasAccesibles @Clave_periodo = 'E-J 26';
SELECT Mensaje FROM dbo.Bitacora WHERE Proceso = 'REASIGNAR_AULAS' ORDER BY Id_bitacora;
GO

PRINT '=====================================================================';
PRINT ' 5. CREACION DE PAQUETES DESDE CERO (A-D 26)';
PRINT '=====================================================================';
PRINT '--- Disponibilidad de maestros (igual que el Excel)';
SELECT Clave_maestro, Horario, Materias_por_prioridad
FROM dbo.vw_DisponibilidadMaestro
ORDER BY Clave_maestro, Id_bloque;

PRINT '--- Demanda calculada desde el kardex (no reemplaza la captura manual)';
EXEC dbo.sp_CalcularDemanda @Clave_periodo = 'A-D 26', @Cupo = 30;

EXEC dbo.sp_CrearPaquetes @Clave_periodo = 'A-D 26';
EXEC dbo.sp_AsignarAulas  @Clave_periodo = 'A-D 26', @Mostrar = 0;

PRINT '--- Resultado con el formato de la tabla Horario_grupos original';
SELECT periodo, paquete, Materia, Grupo, Hor_lun, Hor_mar, Hor_mie, Hor_jue, Hor_vie, Maestro, Aula
FROM dbo.vw_Horario_grupos
WHERE periodo = 'A-D 26'
ORDER BY paquete, Hora_inicio;
GO

PRINT '=== 06_demostracion.sql terminado ===';
GO

GO

/* ######################## 07_pruebas.sql ######################## */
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

GO

/* ######################## 08_reinicio_demo.sql ######################## */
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

GO
