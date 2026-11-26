/* Se ejecuta en cada arranque del contenedor db-init (deploy/init-db.sh).
   - Crea el login horarios_app, que usa la pagina web en lugar de sa.
     Solo puede leer/escribir datos y ejecutar procedimientos del esquema dbo:
     no puede crear ni borrar tablas.
   - Cambia la contrasena del usuario "admin" de la pagina (ya no es admin123). */
SET NOCOUNT ON;

IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'horarios_app')
    CREATE LOGIN horarios_app WITH PASSWORD = N'$(APP_PASS)', DEFAULT_DATABASE = HorariosITT;
ELSE
    ALTER LOGIN horarios_app WITH PASSWORD = N'$(APP_PASS)';
GO

USE HorariosITT;
GO

IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'horarios_app')
    CREATE USER horarios_app FOR LOGIN horarios_app;
GO

GRANT SELECT, INSERT, UPDATE, DELETE, EXECUTE ON SCHEMA::dbo TO horarios_app;
GO

EXEC dbo.sp_CrearUsuario @Usuario = 'admin', @Password = N'$(ADMIN_PASS)', @Rol = 'ADMIN';
PRINT 'Usuario horarios_app listo y contrasena de admin actualizada.';
GO
