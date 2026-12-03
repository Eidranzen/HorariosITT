# Despliegue en servidor con Docker y Nginx Proxy Manager

Con Docker Compose se levantan tres contenedores:

| Contenedor | Qué hace |
|---|---|
| `horarios-sqlserver` | SQL Server 2025 en Linux (edición Developer, gratis). Los datos viven en el volumen `sqldata`. |
| `horarios-db-init` | Corre una sola vez: instala la base con `database/00_INSTALAR_TODO.sql` (si no existe), crea el usuario `horarios_app` y pone la contraseña del admin. Después se apaga. |
| `horarios-web` | La página en Flask con gunicorn, en el puerto 8000. Nginx Proxy Manager apunta aquí. |

La página **no usa `sa`**: se conecta con `horarios_app`, que solo puede leer y escribir datos y ejecutar procedimientos, sin poder crear o borrar tablas.

---

## 1. Requisitos del servidor
- VM o servidor Linux **x86-64** (SQL Server no corre en ARM), por ejemplo Ubuntu Server en Proxmox.
- **Docker** con el plugin **compose** (`docker compose version`).
- Al menos **2 GB de RAM libres** para SQL Server (4 GB en la VM es cómodo).

## 2. Clonar y configurar
```bash
git clone https://github.com/Eidranzen/HorariosITT.git
cd HorariosITT
cp docker.env.example .env
nano .env        # cambia TODAS las contraseñas y SECRET_KEY
```
El repo es privado: en el servidor inicia sesión con `gh auth login` o usa un token de acceso personal al clonar.

Reglas de las contraseñas: SQL Server pide **8 o más caracteres con mayúsculas, minúsculas, números y símbolos** para `SA_PASSWORD` y `APP_DB_PASSWORD`. No uses comillas ni `$`.

Para generar una `SECRET_KEY`:
```bash
openssl rand -hex 32
```

## 3. Levantar
```bash
docker compose up -d --build
docker compose logs -f db-init      # espera "24 de 24 pruebas OK" y "Listo."
curl http://localhost:8000/salud    # {"app":"ok","base_de_datos":"ok"}
```
La primera vez tarda unos minutos: descarga SQL Server (~1.5 GB) y construye la imagen de la página.

## 4. Dominio con Nginx Proxy Manager
1. **DNS**: crea el registro `horarios.eidranzen.com` apuntando a donde llega tu Nginx Proxy Manager (igual que tus otros subdominios).
2. En NPM → **Hosts → Proxy Hosts → Add Proxy Host**:
   - **Domain Names:** `horarios.eidranzen.com`
   - **Scheme:** `http`
   - **Forward Hostname / IP:** la IP de la VM donde corre Docker
   - **Forward Port:** `8000`
   - Activa **Block Common Exploits**
3. Pestaña **SSL**: *Request a new SSL Certificate* (Let's Encrypt), activa **Force SSL** y **HTTP/2 Support**. Guarda.
4. Abre https://horarios.eidranzen.com

**Si NPM corre en el mismo Docker que la app**, en lugar de la IP puedes usar el nombre del contenedor. Conecta la app a la red de NPM (cambia `npm_default` por el nombre real, que ves con `docker network ls`):
```bash
docker network connect npm_default horarios-web
```
y en NPM pon **Forward Hostname** = `horarios-web`, **Port** = `8000`. En ese caso puedes poner `WEB_BIND=127.0.0.1` en `.env` para que el puerto 8000 no quede abierto en la red. Esa conexión se pierde cuando el contenedor se recrea (por ejemplo con `--build`); repite el comando después de actualizar.

> **Nunca** abras el puerto 1433 (SQL Server) a internet. Para la página solo se publica HTTPS a través de NPM.

## 5. Conectarte con SSMS (desde tu red de casa)
1. En `.env` pon `SQL_BIND=` con la **IP de la VM en tu red local** (ej. `SQL_BIND=192.168.1.50`) y ejecuta `docker compose up -d`.
2. En SSMS:
   - **Server name:** `192.168.1.50,1433` (con coma)
   - **Authentication:** SQL Server Authentication · **Login:** `sa` · **Password:** tu `SA_PASSWORD`
   - En *Options / Connection Security* marca **Trust server certificate**
3. No hagas port forward del 1433 en OPNsense. Para enseñar el SQL en la escuela, usa tu instalación local de SQL Server en la laptop: es la misma base.

## 6. Tareas comunes
| Quiero… | Comando |
|---|---|
| Ver si todo está corriendo | `docker compose ps` |
| Ver errores de la página | `docker compose logs -f web` |
| Actualizar después de un `git pull` | `docker compose up -d --build` |
| **Dejar todo en cero para la demostración** (no borra usuarios ni contraseñas) | `docker compose run --rm -e REINICIAR_DEMO=1 db-init` — o el botón *Reiniciar demostración* del admin |
| Reinstalar la base completa (corre las 24 pruebas y la deja resuelta) | `docker compose run --rm -e REINSTALAR=1 db-init` |
| Reinstalar y dejar en cero | `docker compose run --rm -e REINSTALAR=1 -e REINICIAR_DEMO=1 db-init` |
| Apagar todo | `docker compose down` |
| Apagar y **borrar la base** | `docker compose down -v` |

## 7. Demostración en equipo (todo desde la plataforma)
Antes de empezar, deja la base en cero (botón *Reiniciar demostración* en el Resumen del admin, o el comando de arriba). Una persona entra como **admin** y cada quien como un alumno (**E001–E004**, contraseña `1234`).

| # | Quién | Dónde | Qué hacer |
|---|---|---|---|
| 1 | Admin | Crear paquetes · periodo **A-D 26** | Revisar la demanda (3/2/1) → **Crear paquetes** → leer la bitácora (queda 1 grupo de F pendiente) |
| 2 | Admin | Maestros | Mostrar la disponibilidad (igual que el Excel) |
| 3 | Admin | Grupos y horarios · **E-J 26** | **Asignar maestros** → bitácora (5 pendientes) |
| 4 | Admin | Grupos y horarios · **E-J 26** | **Asignar aulas** |
| 5 | Alumnos | Inicio y Retícula | Cada uno explica su avance: reprobadas en rojo, bloqueadas en gris |
| 6 | Alumnos | Opciones de horario | **Generar opciones** → comparar A–E → **Inscribirme** |
| 7 | E004 | Mi horario | Sus aulas quedan en planta baja (se reasignan solas al inscribirse) |
| 8 | Admin | Alumnos, Grupos, Bitácora | Ver quién se inscribió, inscritos por grupo y el paso a paso |

Los pasos 3 y 4 van antes del 6 para que las opciones ya muestren maestro y aula.

## 8. Problemas comunes
- **`horarios-sqlserver` se reinicia en bucle:** casi siempre es que `SA_PASSWORD` no cumple las reglas de complejidad, o que falta RAM. Revisa con `docker compose logs sqlserver`.
- **NPM muestra 502 Bad Gateway:** la IP o el puerto del Proxy Host están mal, o `horarios-web` no está corriendo. Prueba `curl http://IP_DE_LA_VM:8000/salud` desde la máquina de NPM.
- **El login regresa a la misma pantalla sin error:** entraste por `http://` con `COOKIE_SEGURA=1`. Entra por `https://` (o pon `COOKIE_SEGURA=0` si pruebas sin NPM).
- **`db-init` termina con error:** `docker compose logs db-init` muestra las últimas líneas del instalador.

---

## Probar con Docker en tu PC (opcional)
Con Docker Desktop en Windows funciona igual que en el servidor, sin necesidad de tener SQL Server instalado:
```bash
copy docker.env.example .env      # pon COOKIE_SEGURA=0 y DEMO_LOGIN=completo
docker compose up -d --build
```
Abre http://localhost:8000. Si ya tienes SQL Server de Windows usando el puerto 1433, pon `SQL_PORT=1434` en `.env`.
