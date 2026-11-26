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
