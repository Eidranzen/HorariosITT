# Portal de Horarios ITT — Proyecto final de Bases de Datos

Sistema que genera **paquetes de horarios** al estilo de la reinscripción del Tec:

1. **Crea los paquetes (grupos)** de cada semestre según cuántos grupos se necesitan y la disponibilidad de los maestros.
2. **Asigna maestros** a grupos que ya existen (los que nadie puede dar quedan como *PENDIENTE*).
3. **Arma varias opciones de horario para cada alumno** según su kárdex, la retícula (prerrequisitos) y los grupos abiertos, sin choques y con las reprobadas primero.

Toda la lógica está en **SQL Server** (tablas, restricciones, triggers, funciones, vistas y procedimientos almacenados). La página web en **Flask** solo llama a esos procedimientos y muestra los resultados.

---

## Estructura

```
HorariosITT/
├── database/
│   ├── 00_INSTALAR_TODO.sql      ← un solo archivo con todo (01 a 07)
│   ├── 01_esquema.sql            tablas, llaves y restricciones
│   ├── 02_funciones_vistas.sql   funciones y vistas
│   ├── 03_triggers.sql           reglas entre tablas (choques, cupo, prerrequisitos)
│   ├── 04_procedimientos.sql     los algoritmos
│   ├── 05_datos.sql              datos del profesor + maestros, aulas y usuarios
│   ├── 06_demostracion.sql       corre los 3 algoritmos y muestra resultados
│   ├── 07_pruebas.sql            24 pruebas automáticas (OK / FALLA)
│   └── 08_reinicio_demo.sql      sp_ReiniciarDemo: deja todo en cero sin borrar usuarios
├── app.py                        rutas de la página web
├── db.py                         conexión a SQL Server
├── templates/                    pantallas (HTML)
├── static/css/estilo.css
├── requirements.txt
├── .env.example                  configuración para correrlo en Windows
├── iniciar.bat                   instala y arranca en Windows
├── Dockerfile                    imagen de la página (gunicorn + ODBC 18)
├── docker-compose.yml            SQL Server 2025 + instalación de la base + página
├── docker.env.example            configuración para Docker
└── deploy/
    ├── DESPLIEGUE.md             guía para el servidor con Nginx Proxy Manager
    ├── init-db.sh                instala la base automáticamente en Docker
    └── post-install.sql          usuario de la app y contraseña del admin
```

---

## Instalación

Hay dos formas de correrlo:

| Forma | Para qué | Cómo |
|---|---|---|
| **Local en Windows** | Trabajar y demostrar desde tu laptop con SSMS | Pasos 1 y 2 de abajo |
| **Docker** | El servidor (`horarios.eidranzen.com` con Nginx Proxy Manager) o tu PC con Docker Desktop | [`deploy/DESPLIEGUE.md`](deploy/DESPLIEGUE.md) |

Las dos usan exactamente los mismos scripts SQL y la misma página.

### 1. Base de datos (SSMS)
1. Abre **SQL Server Management Studio** y conéctate a tu servidor.
2. *File → Open → File…* y abre `database/00_INSTALAR_TODO.sql`.
3. Ejecuta con **F5**. Se crea la base `HorariosITT` desde cero, se cargan los datos, se corren los algoritmos y al final aparece la tabla de **pruebas**: deben salir **24 de 24 OK**.

> Puedes volver a ejecutarlo cuando quieras; borra la base y la crea otra vez.
>
> Para una demostración desde cero, después ejecuta `EXEC dbo.sp_ReiniciarDemo;` (o usa el botón *Reiniciar demostración* del admin): quedan los grupos del profesor sin maestro ni aula y todo se hace desde la página. El flujo en orden está en [`deploy/DESPLIEGUE.md`](deploy/DESPLIEGUE.md#7-demostración-en-equipo-todo-desde-la-plataforma).

### 2. Página web
Necesitas **Python 3.10+** y el **ODBC Driver 18 for SQL Server** (normalmente ya viene con SSMS; si no, se descarga de Microsoft).

**Opción rápida (Windows):** doble clic en `iniciar.bat`.

**Opción manual:**
```bash
python -m venv venv
venv\Scripts\activate
pip install -r requirements.txt
copy .env.example .env
python app.py
```
Abre **http://127.0.0.1:5000**

Por defecto se conecta a `localhost` con **autenticación de Windows** (igual que SSMS). Si tu servidor tiene otro nombre (por ejemplo `localhost\SQLEXPRESS`) o usas usuario `sa`, edita el archivo `.env`.

### Usuarios de prueba
| Usuario | Contraseña | Rol |
|---|---|---|
| E001, E002, E003, E004 | 1234 | Alumno |
| admin | admin123 (en Docker es la que pongas en `ADMIN_PASSWORD`) | Administrador |

E004 es un alumno de nuevo ingreso que **requiere aula accesible** (sirve para demostrar la reasignación de aulas).

---

## Cambios a las tablas del profesor

Lo que pedía el ejercicio: *llaves primarias, llaves foráneas, restricciones, campos adicionales y cambio de tipos*.

| Tabla original | Qué se cambió |
|---|---|
| `Alumno` | CHECK del formato del número de control, estatus, máximo de materias, **requiere accesibilidad** |
| `Materia` | `Periodo` → `Semestre` (con CHECK 1–12), créditos, horas, **requiere laboratorio**, CHECK de clave |
| `HistorialCalificacion` | PK (alumno, materia, periodo), FKs, CHECK 0–100, **periodo** y **oportunidad** (ordinario/repetición/especial), columna calculada `Aprobada` (≥ 70) |
| `Reticula` | Tipos homologados a `CHAR(1)`, PK compuesta, FKs, ya no se guardan NULL (permite varios prerrequisitos), trigger: el prerrequisito debe ser de un semestre anterior |
| `Horario_grupos` | Se normalizó en **`Grupo`** + **`Grupo_horario`** (un renglón por día, horas tipo `TIME`). Se agregaron **maestro**, **aula**, cupo e inscritos. La vista `vw_Horario_grupos` lo muestra con el formato original (`Hor_lun … Hor_vie`). Los datos se cargan desde el `INSERT` original del profesor |

**Tablas nuevas:** `Periodo`, `Maestro`, `Maestro_materia` (materias por preferencia), `Bloque` (horas), `Maestro_disponibilidad`, `Aula`, `Demanda_grupo`, `Opcion_horario` + `Opcion_horario_detalle`, `Inscripcion`, `Usuario` (contraseñas con hash SHA2_512 + salt) y `Bitacora` (registro paso a paso).

**Triggers (restricciones entre tablas):** no permiten que un maestro o un aula tengan dos grupos a la misma hora, ni dos materias del mismo paquete encimadas. Tampoco dejan inscribir una materia ya aprobada, una sin prerrequisito, una que choque con el horario del alumno o un grupo lleno.

---

## Los algoritmos (y a qué presentación corresponden)

### 1. Opciones de horario por alumno — `sp_GenerarOpcionesHorario`
*Presentación “Algoritmo de creación de paquetes para alumnos”*

| Paso de la presentación | En la base de datos |
|---|---|
| Asociar retícula con kárdex; quitar aprobadas y materias cuyo prerrequisito no está aprobado | `fn_MateriasACursar` |
| Prioridad: reprobadas = 1, las más cercanas = 2, las más lejanas = 3 | `fn_MateriasACursar` (columna `Prioridad`) |
| Seleccionar de los horarios solo las materias a cursar | `fn_GruposDisponibles` |
| Tomar el primer registro, pasarlo a la opción, eliminar la misma materia y lo que choque, repetir | ciclo con tablas temporales `#Disp` / `#Sel` |
| Opciones A, B, C… | se repite empezando desde cada grupo; se quitan las repetidas y se ordenan (más materias → más reprobadas → menor suma de prioridades) |

Resultado con los datos del profesor: E001 = A1 J1 D2 G2 H2 K3 L3; E002 = C1 F1 B2 D2 H2 K3 L3; E003 = B1 D1 G1 H1 K2 L2 (igual a su Excel). Cada uno recibe 5 opciones sin choques.

### 2. Asignación de maestros a paquetes existentes — `sp_AsignarMaestros`
*Presentación “Algoritmo de asignación de maestros en paquetes existentes”*

1. Se cruzan los grupos con las materias/horas de cada maestro (las opciones sin necesidad se descartan solas).
2. Se asigna primero el **grupo más restringido** (menos maestros posibles), por ejemplo M008 es el único que puede dar J a las 09-10.
3. Se cancelan las opciones que chocan.
4. Los grupos sin maestro posible quedan **PENDIENTE**.

Resultado: **5 grupos pendientes**, que es el mínimo posible con esa disponibilidad (a las 08-09 y 11-12 hay más grupos que maestros).

### 3. Creación de paquetes desde cero — `sp_CrearPaquetes`
*Presentación “Algoritmo de creación de paquetes de horarios”*

1. Grupos por materia (`Demanda_grupo`: 3 de 1er semestre, 2 de 2º, 1 de 3º; o `sp_CalcularDemanda` desde el kárdex).
2. Disponibilidad y preferencias de cada maestro.
3. Paquetes 1A, 1B, 1C, 2A, 2B, 3A con sus horas libres.
4. Se acomoda primero la materia más restringida, en un paquete con esa hora libre; se marca al maestro ocupado y se incrementa el contador.

Resultado: **igual que la presentación, queda 1 grupo de F sin maestro**.

### Extra: aulas — `sp_AsignarAulas` y `sp_ReasignarAulasAccesibles`
El profesor mencionó que el aula importa si un alumno tiene dificultad para trasladarse. Se asignan aulas sin choques (laboratorios para Programación y Base de datos). Si un alumno que requiere accesibilidad queda en planta alta, su grupo se cambia a un aula accesible libre o se intercambia con otro grupo.

Cada proceso deja su paso a paso en la tabla **`Bitacora`** (se ve en la página, menú *Bitácora*).

---

## Comandos útiles en SSMS

```sql
USE HorariosITT;

SELECT * FROM dbo.fn_MateriasACursar('E001');                 -- materias y prioridad
EXEC dbo.sp_GenerarOpcionesHorario @Num_control = 'E001';      -- opciones A..E
EXEC dbo.sp_InscribirOpcion @Num_control = 'E001', @Letra = 'A';
EXEC dbo.sp_AsignarMaestros @Clave_periodo = 'E-J 26', @Reiniciar = 1;
EXEC dbo.sp_CrearPaquetes  @Clave_periodo = 'A-D 26';
SELECT * FROM dbo.vw_Horario_grupos WHERE periodo = 'E-J 26';  -- formato original
SELECT * FROM dbo.Bitacora ORDER BY Id_bitacora;               -- paso a paso
```
