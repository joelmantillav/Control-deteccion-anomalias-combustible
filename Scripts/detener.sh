#!/bin/bash
# ============================================================
# detener.sh
# Detiene la aplicacion y la base con un cierre ordenado (SHUTDOWN IMMEDIATE dentro del
# contenedor). Se espera hasta 5 minutos antes de forzar la detencion,
# para que Oracle no tenga que recuperarse al volver a iniciar.
# Los datos quedan en el volumen: Scripts/iniciar.sh los vuelve a abrir.
# Uso: Scripts/detener.sh
# ============================================================
set -euo pipefail
source "$(dirname "$0")/comun.sh"

if ! contenedor_activo; then
  msg "La base ya esta detenida"
  exit 0
fi
msg "Deteniendo $CONTENEDOR_APP y $CONTENEDOR (cierre ordenado)"
compose stop -t 300
msg "Base detenida; los datos se conservan en el volumen"
