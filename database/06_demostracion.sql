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
