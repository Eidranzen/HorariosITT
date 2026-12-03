"""Portal de horarios ITT - Proyecto final de Bases de Datos.

Interfaz web (Flask) sobre la base de datos HorariosITT.
Los algoritmos estan en SQL Server; aqui solo se llaman los
procedimientos almacenados y se muestran los resultados.
"""
import os
from collections import OrderedDict
from functools import wraps

from dotenv import load_dotenv
from flask import (Flask, flash, redirect, render_template, request,
                   session, url_for)
from werkzeug.middleware.proxy_fix import ProxyFix

import db
from db import ErrorBD

load_dotenv()

app = Flask(__name__)
app.secret_key = os.getenv("SECRET_KEY", "cambia-esta-clave")

# Detras de un proxy inverso (Nginx Proxy Manager) se respetan https y el dominio original
if os.getenv("DETRAS_DE_PROXY") == "1":
    app.wsgi_app = ProxyFix(app.wsgi_app, x_for=1, x_proto=1, x_host=1)
if os.getenv("COOKIE_SEGURA") == "1":
    app.config.update(SESSION_COOKIE_SECURE=True, SESSION_COOKIE_HTTPONLY=True,
                      SESSION_COOKIE_SAMESITE="Lax")

# Que usuarios de prueba se muestran en el login:
#   completo = alumnos y admin (local) · alumnos = solo alumnos (servidor publico) · ninguno
DEMO_LOGIN = os.getenv("DEMO_LOGIN", "completo")
# Contrasena del admin que se muestra en el login (en Docker viene de ADMIN_PASSWORD del .env)
DEMO_ADMIN_PASSWORD = os.getenv("DEMO_ADMIN_PASSWORD", "admin123")

DIAS = [("Hor_lun", "Lunes"), ("Hor_mar", "Martes"), ("Hor_mie", "Miércoles"),
        ("Hor_jue", "Jueves"), ("Hor_vie", "Viernes")]

PROCESOS = {
    "ASIGNAR_MAESTROS": "Asignación de maestros",
    "ASIGNAR_AULAS": "Asignación de aulas",
    "REASIGNAR_AULAS": "Reasignación de aulas accesibles",
    "CREAR_PAQUETES": "Creación de paquetes",
    "OPCIONES_ALUMNO": "Opciones de horario",
    "INSCRIPCION": "Inscripciones",
    "REINICIO": "Reinicio de la demostración",
}

# Paleta para colorear materias (una por letra)
PALETA = ["#1f6feb", "#2da44e", "#bf3989", "#d4a72c", "#8250df", "#cf222e",
          "#0a7ea4", "#bc4c00", "#57606a", "#1a7f37", "#6e40c9", "#953800"]


@app.template_filter("color")
def color_materia(clave):
    if not clave:
        return "#8c959f"
    return PALETA[(ord(str(clave)[0]) - 65) % len(PALETA)]


# ---------------------------------------------------------------------
# Utilidades
# ---------------------------------------------------------------------
def requiere(rol):
    def decorador(vista):
        @wraps(vista)
        def envuelta(*args, **kwargs):
            if "usuario" not in session:
                return redirect(url_for("login"))
            if session.get("rol") != rol:
                flash("No tienes permiso para ver esa página.", "error")
                return redirect(url_for("inicio"))
            return vista(*args, **kwargs)
        return envuelta
    return decorador


def periodo_activo():
    return db.uno("SELECT Clave_periodo, Descripcion FROM dbo.Periodo WHERE Activo = 1")


def periodos():
    return db.consultar("SELECT Clave_periodo, Descripcion, Activo FROM dbo.Periodo ORDER BY Fecha_inicio")


def periodo_elegido():
    """Periodo de la URL (?periodo=) o el activo."""
    p = request.values.get("periodo")
    if p:
        return p
    act = periodo_activo()
    return act["Clave_periodo"] if act else None


def etiquetas_bloques():
    return [b["Etiqueta"] for b in db.consultar("SELECT Etiqueta FROM dbo.Bloque ORDER BY Id_bloque")]


def rejilla_semanal(filas):
    """Convierte grupos con columnas Hor_lun..Hor_vie en una tabla hora x dia."""
    horas = set(etiquetas_bloques())
    for f in filas:
        for col, _ in DIAS:
            if f.get(col):
                horas.add(f[col])
    horas = sorted(horas)
    tabla = OrderedDict((h, {col: [] for col, _ in DIAS}) for h in horas)
    for f in filas:
        for col, _ in DIAS:
            if f.get(col):
                tabla[f[col]][col].append(f)
    return tabla


def hora_de(fila):
    for col, _ in DIAS:
        if fila.get(col):
            return fila[col]
    return ""


def rejilla_paquetes(grupos):
    """Tabla hora x paquete (como en la presentacion del profesor)."""
    paquetes = sorted({g["paquete"] for g in grupos})
    horas = sorted(set(etiquetas_bloques()) | {hora_de(g) for g in grupos if hora_de(g)})
    tabla = OrderedDict((h, {p: None for p in paquetes}) for h in horas)
    for g in grupos:
        h = hora_de(g)
        if h:
            tabla[h][g["paquete"]] = g
    return paquetes, tabla


@app.context_processor
def contexto_global():
    return {"DIAS": DIAS, "PROCESOS": PROCESOS, "DEMO_LOGIN": DEMO_LOGIN,
            "DEMO_ADMIN_PASSWORD": DEMO_ADMIN_PASSWORD}


@app.errorhandler(ErrorBD)
def error_bd(e):
    return render_template("error.html", mensaje=str(e)), 500


# ---------------------------------------------------------------------
# Sesion
# ---------------------------------------------------------------------
@app.route("/")
def inicio():
    if "usuario" not in session:
        return redirect(url_for("login"))
    return redirect(url_for("admin_inicio" if session["rol"] == "ADMIN" else "alumno_inicio"))


@app.route("/salud")
def salud():
    """Para revisar que la app y la base de datos responden."""
    try:
        db.consultar("SELECT 1 AS ok")
        return {"app": "ok", "base_de_datos": "ok"}
    except ErrorBD as e:
        return {"app": "ok", "base_de_datos": str(e)}, 503


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        usuario = request.form.get("usuario", "").strip().upper()
        password = request.form.get("password", "")
        if usuario.lower() == "admin":
            usuario = "admin"
        filas = db.ejecutar("EXEC dbo.sp_ValidarLogin @Usuario = ?, @Password = ?", usuario, password)
        datos = filas[0][0] if filas and filas[0] else None
        if not datos:
            flash("Usuario o contraseña incorrectos.", "error")
            return render_template("login.html", usuario=usuario)
        session.clear()
        session.update(usuario=datos["Usuario"], rol=datos["Rol"],
                       num_control=datos["Num_control"], nombre=datos["Nombre"])
        return redirect(url_for("inicio"))
    return render_template("login.html")


@app.route("/logout")
def logout():
    session.clear()
    return redirect(url_for("login"))


# ---------------------------------------------------------------------
# ALUMNO
# ---------------------------------------------------------------------
@app.route("/alumno")
@requiere("ALUMNO")
def alumno_inicio():
    nc = session["num_control"]
    per = periodo_activo()
    clave = per["Clave_periodo"] if per else None
    alumno = db.uno("SELECT * FROM dbo.Alumno WHERE Num_control = ?", nc)
    resumen = db.uno("""
        SELECT
          (SELECT ISNULL(SUM(m.Creditos), 0) FROM dbo.Materia m
            WHERE EXISTS (SELECT 1 FROM dbo.HistorialCalificacion h
                          WHERE h.Num_control = ? AND h.Clave_materia = m.Clave_materia AND h.Aprobada = 1)) AS Creditos,
          (SELECT SUM(Creditos) FROM dbo.Materia) AS Creditos_total,
          (SELECT CONVERT(DECIMAL(5,2), AVG(CONVERT(DECIMAL(5,2), Calificacion)))
             FROM dbo.HistorialCalificacion WHERE Num_control = ? AND Aprobada = 1) AS Promedio,
          (SELECT COUNT(*) FROM dbo.fn_EstadoReticula(?) WHERE Estado = 'APROBADA')   AS Aprobadas,
          (SELECT COUNT(*) FROM dbo.fn_EstadoReticula(?) WHERE Estado = 'REPROBADA')  AS Reprobadas,
          (SELECT COUNT(*) FROM dbo.fn_MateriasACursar(?))                            AS A_cursar,
          (SELECT COUNT(*) FROM dbo.Opcion_horario WHERE Num_control = ? AND Clave_periodo = ?) AS Opciones,
          (SELECT COUNT(*) FROM dbo.vw_HorarioAlumno WHERE Num_control = ? AND Clave_periodo = ?) AS Inscritas
    """, nc, nc, nc, nc, nc, nc, clave, nc, clave)
    return render_template("alumno/inicio.html", alumno=alumno, r=resumen, periodo=per)


@app.route("/alumno/reticula")
@requiere("ALUMNO")
def alumno_reticula():
    nc = session["num_control"]
    estado = db.consultar("SELECT * FROM dbo.fn_EstadoReticula(?) ORDER BY Semestre, Clave_materia", nc)
    semestres = OrderedDict()
    for m in estado:
        semestres.setdefault(m["Semestre"], []).append(m)
    kardex = db.consultar("""SELECT * FROM dbo.vw_Kardex WHERE Num_control = ?
                             ORDER BY Clave_periodo, Semestre, Clave_materia""", nc)
    return render_template("alumno/reticula.html", semestres=semestres, kardex=kardex)


@app.route("/alumno/opciones")
@requiere("ALUMNO")
def alumno_opciones():
    nc = session["num_control"]
    per = periodo_activo()
    clave = per["Clave_periodo"] if per else None
    alumno = db.uno("SELECT * FROM dbo.Alumno WHERE Num_control = ?", nc)
    materias = db.consultar("SELECT * FROM dbo.fn_MateriasACursar(?) ORDER BY Prioridad, Clave_materia", nc)
    filas = db.consultar("""SELECT * FROM dbo.vw_OpcionesHorario
                            WHERE Num_control = ? AND Clave_periodo = ?
                            ORDER BY Letra, Hora_inicio""", nc, clave)
    inscritos = {f["Id_grupo"] for f in db.consultar(
        "SELECT Id_grupo FROM dbo.vw_HorarioAlumno WHERE Num_control = ? AND Clave_periodo = ?", nc, clave)}

    opciones = OrderedDict()
    for f in filas:
        op = opciones.setdefault(f["Letra"], {"letra": f["Letra"], "num_materias": f["Num_materias"],
                                              "prio1": f["Materias_prio1"], "puntaje": f["Puntaje"],
                                              "grupos": []})
        op["grupos"].append(f)
    for op in opciones.values():
        op["rejilla"] = rejilla_semanal(op["grupos"])
        op["inscrita"] = bool(inscritos) and {g["Id_grupo"] for g in op["grupos"]} == inscritos
        op["avisos"] = []
        if any(g["Maestro"] == "PEND" for g in op["grupos"]):
            op["avisos"].append("Incluye grupos con maestro por asignar.")
        if alumno["Requiere_accesibilidad"] and any(g["Aula_accesible"] == 0 for g in op["grupos"]):
            op["avisos"].append("Tiene aulas en planta alta; al inscribirte se solicitará reasignación a aula accesible.")
    return render_template("alumno/opciones.html", materias=materias, opciones=opciones,
                           periodo=per, alumno=alumno)


@app.route("/alumno/opciones/generar", methods=["POST"])
@requiere("ALUMNO")
def alumno_generar():
    try:
        db.ejecutar("EXEC dbo.sp_GenerarOpcionesHorario @Num_control = ?, @Mostrar = 0",
                    session["num_control"])
        flash("Se generaron tus opciones de horario.", "ok")
    except ErrorBD as e:
        flash(str(e), "error")
    return redirect(url_for("alumno_opciones"))


@app.route("/alumno/opciones/inscribir", methods=["POST"])
@requiere("ALUMNO")
def alumno_inscribir():
    letra = request.form.get("letra", "")
    try:
        db.ejecutar("EXEC dbo.sp_InscribirOpcion @Num_control = ?, @Letra = ?", session["num_control"], letra)
        alumno = db.uno("SELECT Requiere_accesibilidad FROM dbo.Alumno WHERE Num_control = ?",
                        session["num_control"])
        if alumno and alumno["Requiere_accesibilidad"]:
            db.ejecutar("EXEC dbo.sp_ReasignarAulasAccesibles @Mostrar = 0")
        flash(f"Quedaste inscrito con la opción {letra}.", "ok")
        return redirect(url_for("alumno_horario"))
    except ErrorBD as e:
        flash(str(e), "error")
        return redirect(url_for("alumno_opciones"))


@app.route("/alumno/horario")
@requiere("ALUMNO")
def alumno_horario():
    nc = session["num_control"]
    per = periodo_activo()
    clave = per["Clave_periodo"] if per else None
    grupos = db.consultar("""SELECT * FROM dbo.vw_HorarioAlumno
                             WHERE Num_control = ? AND Clave_periodo = ? ORDER BY Hora_inicio""", nc, clave)
    return render_template("alumno/horario.html", grupos=grupos, rejilla=rejilla_semanal(grupos), periodo=per)


@app.route("/alumno/horario/cancelar", methods=["POST"])
@requiere("ALUMNO")
def alumno_cancelar():
    db.ejecutar("EXEC dbo.sp_CancelarInscripcion @Num_control = ?", session["num_control"])
    flash("Se canceló tu inscripción. Puedes elegir otra opción.", "ok")
    return redirect(url_for("alumno_opciones"))


# ---------------------------------------------------------------------
# ADMINISTRADOR
# ---------------------------------------------------------------------
@app.route("/admin")
@requiere("ADMIN")
def admin_inicio():
    p = periodo_elegido()
    r = db.uno("""
        SELECT
          (SELECT COUNT(*) FROM dbo.Grupo WHERE Clave_periodo = ?)                                AS Grupos,
          (SELECT COUNT(*) FROM dbo.Grupo WHERE Clave_periodo = ? AND Clave_maestro IS NULL)      AS Sin_maestro,
          (SELECT COUNT(*) FROM dbo.Grupo WHERE Clave_periodo = ? AND Clave_aula IS NULL)         AS Sin_aula,
          (SELECT COUNT(DISTINCT Paquete) FROM dbo.Grupo WHERE Clave_periodo = ?)                 AS Paquetes,
          (SELECT COUNT(DISTINCT Num_control) FROM dbo.Opcion_horario WHERE Clave_periodo = ?)    AS Con_opciones,
          (SELECT COUNT(DISTINCT Num_control) FROM dbo.vw_HorarioAlumno WHERE Clave_periodo = ?)  AS Inscritos,
          (SELECT COUNT(*) FROM dbo.Alumno WHERE Estatus = 'VIGENTE')                             AS Alumnos
    """, p, p, p, p, p, p)
    return render_template("admin/inicio.html", r=r, periodo=p, periodos=periodos())


@app.route("/admin/reiniciar", methods=["POST"])
@requiere("ADMIN")
def admin_reiniciar():
    """Deja la base en el estado inicial para volver a hacer la demostracion."""
    if request.form.get("confirmar") != "REINICIAR":
        flash("Para reiniciar escribe REINICIAR en el cuadro de confirmación.", "error")
        return redirect(url_for("admin_inicio"))
    try:
        db.ejecutar("EXEC dbo.sp_ReiniciarDemo")
        flash("Base reiniciada: grupos sin maestro ni aula, sin opciones ni inscripciones. "
              "Sigue el flujo desde el paso 1.", "ok")
    except ErrorBD as e:
        flash(str(e), "error")
    return redirect(url_for("admin_inicio"))


@app.route("/admin/grupos")
@requiere("ADMIN")
def admin_grupos():
    p = periodo_elegido()
    grupos = db.consultar("""SELECT hg.*, a.Accesible, a.Tipo AS Tipo_aula
                             FROM dbo.vw_Horario_grupos hg
                             LEFT JOIN dbo.Aula a ON a.Clave_aula = hg.Aula
                             WHERE hg.periodo = ? ORDER BY hg.paquete, hg.Hora_inicio""", p)
    paquetes, tabla = rejilla_paquetes(grupos)
    return render_template("admin/grupos.html", grupos=grupos, paquetes=paquetes, tabla=tabla,
                           periodo=p, periodos=periodos())


@app.route("/admin/accion", methods=["POST"])
@requiere("ADMIN")
def admin_accion():
    p = request.form.get("periodo")
    accion = request.form.get("accion")
    acciones = {
        "asignar_maestros": ("EXEC dbo.sp_AsignarMaestros @Clave_periodo = ?, @Reiniciar = 1, @Mostrar = 0",
                             "ASIGNAR_MAESTROS"),
        "asignar_aulas": ("EXEC dbo.sp_AsignarAulas @Clave_periodo = ?, @Reiniciar = 1, @Mostrar = 0",
                          "ASIGNAR_AULAS"),
        "reasignar_aulas": ("EXEC dbo.sp_ReasignarAulasAccesibles @Clave_periodo = ?, @Mostrar = 0",
                            "REASIGNAR_AULAS"),
        "generar_opciones": ("EXEC dbo.sp_GenerarOpcionesTodos @Clave_periodo = ?", "OPCIONES_ALUMNO"),
    }
    if accion not in acciones:
        flash("Acción no válida.", "error")
        return redirect(url_for("admin_grupos", periodo=p))
    sql, proceso = acciones[accion]
    try:
        db.ejecutar(sql, p)
        flash(f"{PROCESOS[proceso]} terminada para {p}.", "ok")
    except ErrorBD as e:
        flash(str(e), "error")
    return redirect(url_for("admin_bitacora", periodo=p, proceso=proceso))


@app.route("/admin/maestros")
@requiere("ADMIN")
def admin_maestros():
    p = periodo_elegido()
    horas = etiquetas_bloques()
    disp = db.consultar("SELECT * FROM dbo.vw_DisponibilidadMaestro ORDER BY Clave_maestro, Id_bloque")
    maestros = OrderedDict()
    for m in db.consultar("SELECT Clave_maestro, Nombre, Max_grupos FROM dbo.Maestro WHERE Activo = 1 ORDER BY Clave_maestro"):
        maestros[m["Clave_maestro"]] = {"info": m, "horas": {}, "carga": []}
    for d in disp:
        maestros[d["Clave_maestro"]]["horas"][d["Horario"]] = d["Materias_por_prioridad"]
    for c in db.consultar("SELECT * FROM dbo.vw_CargaMaestro WHERE Clave_periodo = ? ORDER BY Hora_inicio", p):
        if c["Clave_maestro"] in maestros:
            maestros[c["Clave_maestro"]]["carga"].append(c)
    return render_template("admin/maestros.html", maestros=maestros, horas=horas,
                           periodo=p, periodos=periodos())


@app.route("/admin/paquetes")
@requiere("ADMIN")
def admin_paquetes():
    p = periodo_elegido()
    demanda = db.consultar("""
        SELECT m.Clave_materia, m.Nombre, m.Semestre,
               d.Grupos_requeridos, d.Alumnos_estimados, d.Origen,
               (SELECT COUNT(*) FROM dbo.Grupo g WHERE g.Clave_periodo = ? AND g.Clave_materia = m.Clave_materia) AS Grupos_creados
        FROM dbo.Materia m
        LEFT JOIN dbo.Demanda_grupo d ON d.Clave_materia = m.Clave_materia AND d.Clave_periodo = ?
        ORDER BY m.Semestre, m.Clave_materia""", p, p)
    grupos = db.consultar("SELECT * FROM dbo.vw_Horario_grupos WHERE periodo = ? ORDER BY paquete, Hora_inicio", p)
    paquetes, tabla = rejilla_paquetes(grupos)
    inscritos = db.uno("""SELECT COUNT(*) AS N FROM dbo.Inscripcion i
                          JOIN dbo.Grupo g ON g.Id_grupo = i.Id_grupo WHERE g.Clave_periodo = ?""", p)["N"]
    return render_template("admin/paquetes.html", demanda=demanda, paquetes=paquetes, tabla=tabla,
                           periodo=p, periodos=periodos(), inscritos=inscritos)


@app.route("/admin/paquetes/demanda", methods=["POST"])
@requiere("ADMIN")
def admin_demanda():
    p = request.form.get("periodo")
    try:
        if request.form.get("accion") == "calcular":
            cupo = int(request.form.get("cupo") or 30)
            db.ejecutar("EXEC dbo.sp_CalcularDemanda @Clave_periodo = ?, @Cupo = ?, @Sobrescribir_manual = 1", p, cupo)
            flash("Demanda calculada a partir del kárdex de los alumnos.", "ok")
        else:
            for clave, valor in request.form.items():
                if not clave.startswith("req_"):
                    continue
                materia, n = clave[4:], int(valor or 0)
                if n <= 0:
                    db.consultar("DELETE FROM dbo.Demanda_grupo WHERE Clave_periodo = ? AND Clave_materia = ?", p, materia)
                else:
                    db.consultar("""
                        MERGE dbo.Demanda_grupo AS t
                        USING (SELECT ? AS Clave_periodo, ? AS Clave_materia, ? AS N) AS s
                           ON t.Clave_periodo = s.Clave_periodo AND t.Clave_materia = s.Clave_materia
                        WHEN MATCHED AND t.Grupos_requeridos <> s.N THEN
                             UPDATE SET Grupos_requeridos = s.N, Origen = 'MANUAL'
                        WHEN NOT MATCHED THEN
                             INSERT (Clave_periodo, Clave_materia, Grupos_requeridos, Origen)
                             VALUES (s.Clave_periodo, s.Clave_materia, s.N, 'MANUAL');""", p, materia, n)
            flash("Demanda guardada.", "ok")
    except (ErrorBD, ValueError) as e:
        flash(str(e), "error")
    return redirect(url_for("admin_paquetes", periodo=p))


@app.route("/admin/paquetes/crear", methods=["POST"])
@requiere("ADMIN")
def admin_crear_paquetes():
    p = request.form.get("periodo")
    dias = int(request.form.get("dias") or 5)
    cupo = int(request.form.get("cupo") or 30)
    try:
        db.ejecutar("EXEC dbo.sp_CrearPaquetes @Clave_periodo = ?, @Dias = ?, @Cupo = ?, @Mostrar = 0", p, dias, cupo)
        db.ejecutar("EXEC dbo.sp_AsignarAulas @Clave_periodo = ?, @Mostrar = 0", p)
        flash(f"Paquetes creados para {p}. También se asignaron aulas.", "ok")
        return redirect(url_for("admin_bitacora", periodo=p, proceso="CREAR_PAQUETES"))
    except ErrorBD as e:
        flash(str(e), "error")
        return redirect(url_for("admin_paquetes", periodo=p))


@app.route("/admin/alumnos")
@requiere("ADMIN")
def admin_alumnos():
    p = periodo_elegido()
    alumnos = db.consultar("""
        SELECT a.Num_control, a.Nombre, a.Estatus, a.Requiere_accesibilidad,
               (SELECT COUNT(*) FROM dbo.fn_MateriasACursar(a.Num_control)) AS A_cursar,
               (SELECT COUNT(*) FROM dbo.fn_EstadoReticula(a.Num_control) WHERE Estado = 'REPROBADA') AS Reprobadas,
               (SELECT COUNT(*) FROM dbo.Opcion_horario o WHERE o.Num_control = a.Num_control AND o.Clave_periodo = ?) AS Opciones,
               (SELECT COUNT(*) FROM dbo.vw_HorarioAlumno h WHERE h.Num_control = a.Num_control AND h.Clave_periodo = ?) AS Inscritas
        FROM dbo.Alumno a ORDER BY a.Num_control""", p, p)
    return render_template("admin/alumnos.html", alumnos=alumnos, periodo=p, periodos=periodos())


@app.route("/admin/alumnos/<nc>")
@requiere("ADMIN")
def admin_alumno_detalle(nc):
    p = periodo_elegido()
    alumno = db.uno("SELECT * FROM dbo.Alumno WHERE Num_control = ?", nc)
    if not alumno:
        flash("Alumno no encontrado.", "error")
        return redirect(url_for("admin_alumnos", periodo=p))
    materias = db.consultar("SELECT * FROM dbo.fn_MateriasACursar(?) ORDER BY Prioridad, Clave_materia", nc)
    filas = db.consultar("""SELECT * FROM dbo.vw_OpcionesHorario WHERE Num_control = ? AND Clave_periodo = ?
                            ORDER BY Letra, Hora_inicio""", nc, p)
    opciones = OrderedDict()
    for f in filas:
        opciones.setdefault(f["Letra"], []).append(f)
    return render_template("admin/alumno_detalle.html", alumno=alumno, materias=materias,
                           opciones=opciones, periodo=p, periodos=periodos())


@app.route("/admin/bitacora")
@requiere("ADMIN")
def admin_bitacora():
    p = periodo_elegido()
    proceso = request.args.get("proceso") or "ASIGNAR_MAESTROS"
    registros = db.consultar("""SELECT Fecha, Paso, Mensaje FROM dbo.Bitacora
                                WHERE Proceso = ? AND (Clave_periodo = ? OR Clave_periodo IS NULL)
                                ORDER BY Id_bitacora""", proceso, p)
    return render_template("admin/bitacora.html", registros=registros, proceso=proceso,
                           periodo=p, periodos=periodos())


if __name__ == "__main__":
    try:
        db.consultar("SELECT 1 AS ok")
        print("Conexión a SQL Server correcta.")
    except ErrorBD as e:
        print("\nNO SE PUDO CONECTAR A SQL SERVER:\n ", e)
        print("Revisa DB_SERVER en el archivo .env y que la base HorariosITT exista.\n")
    app.run(debug=True, host="127.0.0.1", port=5000)
