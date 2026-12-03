#!/bin/bash
# Instala la base HorariosITT en el contenedor de SQL Server (solo si no existe),
# crea el usuario de la app con permisos limitados y fija la contrasena del admin.
set -euo pipefail

SQLCMD=(/opt/mssql-tools18/bin/sqlcmd -C -I -b -S sqlserver -U sa -P "$SA_PASSWORD")

existe=$("${SQLCMD[@]}" -h -1 -W -Q "SET NOCOUNT ON; SELECT CASE WHEN DB_ID('HorariosITT') IS NULL THEN 0 ELSE 1 END" | tr -d '[:space:]')

if [ "$existe" = "1" ] && [ "${REINSTALAR:-0}" != "1" ]; then
    echo "La base HorariosITT ya existe; no se reinstala (REINSTALAR=1 para empezar de cero)."
else
    echo "Instalando HorariosITT (esquema, datos, demostracion y pruebas)..."
    if ! "${SQLCMD[@]}" -f 65001 -i /database/00_INSTALAR_TODO.sql -o /tmp/instalacion.log; then
        echo "ERROR en la instalacion. Ultimas lineas:"
        tail -n 60 /tmp/instalacion.log
        exit 1
    fi
    echo "Resultado de las pruebas:"
    grep -E "pruebas OK" /tmp/instalacion.log || echo "(no se encontro el resumen de pruebas)"
    if grep -q "FALLA" /tmp/instalacion.log; then
        echo "ATENCION: alguna prueba marco FALLA:"
        grep "FALLA" /tmp/instalacion.log
    fi
fi

# El procedimiento de reinicio se instala/actualiza siempre (no borra nada por si solo)
"${SQLCMD[@]}" -f 65001 -i /database/08_reinicio_demo.sql > /dev/null

if [ "${REINICIAR_DEMO:-0}" = "1" ]; then
    echo "Reiniciando la demostracion (todo en cero, sin borrar usuarios)..."
    "${SQLCMD[@]}" -d HorariosITT -W -Q "EXEC dbo.sp_ReiniciarDemo"
fi

echo "Configurando usuario de la app y contrasena del administrador..."
"${SQLCMD[@]}" -f 65001 -i /deploy/post-install.sql \
    -v APP_PASS="$APP_DB_PASSWORD" ADMIN_PASS="$ADMIN_PASSWORD"

echo "Listo."
