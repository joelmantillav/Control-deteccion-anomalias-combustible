#!/bin/bash
# ============================================================
# conectar.sh
# Abre SQL*Plus dentro del contenedor (no hace falta instalar un cliente
# Oracle en el host).
#   Sin argumento: sesion de administrador (SYSDBA) en FREEPDB1 con el
#     esquema combustible por defecto (para consultar tablas, vistas y
#     paquetes sin anteponer "combustible.").
#   Con un usuario: se conecta como esa cuenta y pide su clave
#     (por ejemplo: Scripts/conectar.sh u_backup).
# Tambien acepta SQL por la entrada estandar:
#   echo "SELECT COUNT(*) FROM transaccion;" | Scripts/conectar.sh
# Uso: Scripts/conectar.sh [usuario]
# ============================================================
set -euo pipefail
source "$(dirname "$0")/comun.sh"

contenedor_activo || error "la base no esta en ejecucion (Scripts/iniciar.sh)"
# Interactivo: terminal y prompt. Con SQL por la entrada estandar: modo
# silencioso (solo resultados).
if [ -t 0 ]; then TTY=-it; SILENCIO=""; else TTY=-i; SILENCIO=-s; fi

if [ -z "${1:-}" ]; then
  exec docker exec $TTY "$CONTENEDOR" sqlplus $SILENCIO / as sysdba @/opt/oracle/scripts/proyecto/sql/sesion_admin.sql
else
  exec docker exec $TTY "$CONTENEDOR" sqlplus $SILENCIO -l "$1@//localhost:1521/FREEPDB1"
fi
