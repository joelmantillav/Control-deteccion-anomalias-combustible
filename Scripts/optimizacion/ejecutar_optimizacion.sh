#!/bin/bash
# ============================================================
# ejecutar_optimizacion.sh
# Corre la prueba de optimizacion (optimizacion.sql), guarda la salida
# completa con fecha en Documentacion/pruebas/resultados/ y termina con un
# resumen de tiempo, llamadas recursivas y bloques leidos antes y despues.
# Uso: Scripts/optimizacion/ejecutar_optimizacion.sh
# Autor: Joel Mantilla
# Fecha: 2026-12-09
# ============================================================
set -uo pipefail
source "$(dirname "$0")/../comun.sh"
contenedor_activo || error "la base no esta en ejecucion (Scripts/iniciar.sh)"

DIR_RESULTADOS="$RAIZ/Documentacion/pruebas/resultados"
mkdir -p "$DIR_RESULTADOS"
SALIDA="$DIR_RESULTADOS/optimizacion_$(date +%Y-%m-%d_%H%M).txt"

{
  echo "Prueba de optimizacion"
  echo "Fecha:        $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo "Version:      $(cd "$RAIZ" && git describe --tags --always --dirty 2>/dev/null || echo 'sin git')"
  echo "Operaciones:  $(sql_pdb <<<"SELECT COUNT(*) FROM combustible.transaccion;" | tr -d ' ')"
  docker exec -i "$CONTENEDOR" sqlplus -s / as sysdba @/opt/oracle/scripts/proyecto/optimizacion/optimizacion.sql 2>&1
} > "$SALIDA"

# Resumen: por cada bloque "=== ..." toma su tiempo y estadisticas de AUTOTRACE
RESUMEN=$(awk '
  /^=== (ANTES|DESPUES|SIN|CON)/ { if (n) print linea; n++; titulo = substr($0, 5, 60); t = ""; r = ""; g = ""; }
  /^Elapsed:/          && t == "" { t = $2 }
  /recursive calls/    && r == "" { r = $1 }
  /consistent gets/    && g == "" { g = $1; linea = sprintf("%-60s %12s %10s %12s", titulo, t, r, g) }
  END { if (n) print linea }
' "$SALIDA")
{
  echo
  echo "==================== RESUMEN ===================="
  printf '%-60s %12s %10s %12s\n' "Consulta" "Tiempo" "Recursivas" "Bloques"
  echo "$RESUMEN"
  grep -A2 "SOLO_ANTES SOLO_DESPUES" "$SALIDA" | tail -1 | awk '{print "Filas distintas entre antes y despues: " $1 " y " $2}'
  grep -o "ix_transaccion_fecha: [A-Z]*" "$SALIDA"
  echo "Errores en la salida: $(grep -cE 'ORA-|SP2-' "$SALIDA")"
} | tee -a "$SALIDA"
echo
echo "Resultado guardado en ${SALIDA#$RAIZ/}"
