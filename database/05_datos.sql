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
