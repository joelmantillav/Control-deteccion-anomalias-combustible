#!/bin/bash
# ============================================================
# monitorear.sh
# Foto del estado de la solucion: infraestructura (monitoreo_servidor.sh)
# y Oracle (monitoreo_oracle.sql, con la cuenta u_monitor).
# Uso: Scripts/monitoreo/monitorear.sh [--guardar]
#   --guardar  ademas guarda la salida con fecha en
#              Documentacion/pruebas/resultados/monitoreo_<fecha>.txt
# Para seguirlo en el tiempo (por ejemplo cada 15 minutos) se puede
# programar con cron:  */15 * * * * <repo>/Scripts/monitoreo/monitorear.sh --guardar
# Autor: Joel Mantilla
# Fecha: 2026-12-09
# ============================================================
set -uo pipefail
source "$(dirname "$0")/../comun.sh"
[ -f "$RAIZ/.env" ] || error "falta el archivo .env"
set -a; source "$RAIZ/.env"; set +a

monitorear() {
  echo "Monitoreo del sistema de control de abastecimiento de combustible"
  echo "Fecha: $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo
  echo "################ Infraestructura ################"
  bash "$(dirname "$0")/monitoreo_servidor.sh"
  echo
  echo "################ Oracle (cuenta u_monitor) ################"
  if contenedor_activo; then
    # La clave viaja por la entrada estandar, no en la linea de comandos
    { echo "CONNECT u_monitor/\"$MONITOR_PWD\"@//localhost:1521/FREEPDB1"
      cat "$(dirname "$0")/monitoreo_oracle.sql"
    } | docker exec -i "$CONTENEDOR" sqlplus -s -l /nolog 2>&1
  else
    echo "  la base no esta en ejecucion"
  fi
}

if [ "${1:-}" = "--guardar" ]; then
  DIR_RESULTADOS="$RAIZ/Documentacion/pruebas/resultados"
  mkdir -p "$DIR_RESULTADOS"
  SALIDA="$DIR_RESULTADOS/monitoreo_$(date +%Y-%m-%d_%H%M).txt"
  monitorear | tee "$SALIDA"
  echo; echo "Resultado guardado en ${SALIDA#$RAIZ/}"
else
  monitorear
fi
