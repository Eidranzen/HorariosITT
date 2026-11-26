"""Conexion a SQL Server.

Toda la logica (algoritmos, validaciones) vive en la base de datos.
Este modulo solo ejecuta consultas y procedimientos almacenados y
regresa los resultados como listas de diccionarios.
"""
import os
import re

import pyodbc


class ErrorBD(Exception):
    """Error que viene de SQL Server (THROW, CHECK, triggers...)."""


def _driver():
    preferido = os.getenv("DB_DRIVER")
    if preferido:
        return preferido
    disponibles = [d for d in pyodbc.drivers() if "SQL Server" in d]
    for candidato in ("ODBC Driver 18 for SQL Server", "ODBC Driver 17 for SQL Server"):
        if candidato in disponibles:
            return candidato
    if disponibles:
        return disponibles[-1]
    raise ErrorBD(
        "No se encontro un driver ODBC de SQL Server. "
        "Instala 'ODBC Driver 18 for SQL Server' de Microsoft."
    )


def cadena_conexion():
    servidor = os.getenv("DB_SERVER", "localhost")
    base = os.getenv("DB_NAME", "HorariosITT")
    usuario = os.getenv("DB_USER", "").strip()
    password = os.getenv("DB_PASS", "")
    cad = (
        f"DRIVER={{{_driver()}}};SERVER={servidor};DATABASE={base};"
        "TrustServerCertificate=yes;"
    )
    if usuario:
        cad += f"UID={usuario};PWD={password};"
    else:
        cad += "Trusted_Connection=yes;"   # autenticacion de Windows
    return cad


def conectar():
    try:
        return pyodbc.connect(cadena_conexion(), autocommit=True, timeout=10)
    except pyodbc.Error as e:
        raise ErrorBD(_mensaje(e)) from e


def _mensaje(error):
    """Deja solo el texto del error de SQL Server, sin los prefijos [Microsoft][ODBC...]."""
    texto = str(error.args[1] if len(error.args) > 1 else error)
    texto = re.sub(r"\(\d+\)\s*\(SQL\w+\)", "", texto)
    partes = re.split(r"\[SQL Server\]", texto)
    texto = partes[-1] if len(partes) > 1 else texto
    texto = re.sub(r"\[[^\]]*\]", "", texto)
    return texto.split(";")[0].strip() or "Error en la base de datos."


def _filas(cursor):
    columnas = [c[0] for c in cursor.description]
    return [dict(zip(columnas, fila)) for fila in cursor.fetchall()]


def consultar(sql, *params):
    """SELECT -> lista de diccionarios."""
    cn = conectar()
    try:
        cur = cn.cursor()
        cur.execute(sql, params)
        return _filas(cur) if cur.description else []
    except pyodbc.Error as e:
        raise ErrorBD(_mensaje(e)) from e
    finally:
        cn.close()


def uno(sql, *params):
    filas = consultar(sql, *params)
    return filas[0] if filas else None


def ejecutar(sql, *params):
    """EXEC de un procedimiento. Regresa todas las tablas de resultados."""
    cn = conectar()
    try:
        cur = cn.cursor()
        cur.execute(sql, params)
        tablas = []
        while True:
            if cur.description:
                tablas.append(_filas(cur))
            if not cur.nextset():
                break
        return tablas
    except pyodbc.Error as e:
        raise ErrorBD(_mensaje(e)) from e
    finally:
        cn.close()
