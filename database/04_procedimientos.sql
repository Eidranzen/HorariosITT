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
