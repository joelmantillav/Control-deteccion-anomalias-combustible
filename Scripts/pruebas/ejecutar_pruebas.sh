#!/bin/bash
# ============================================================
# ejecutar_pruebas.sh
# Corre las pruebas de Scripts/pruebas/ en orden y guarda la salida
# completa, con fecha, en Documentacion/pruebas/resultados/ (evidencia del
# informe de pruebas). Termina con un resumen por archivo y sale con
# codigo 1 si alguna comprobacion fallo.
#
# Uso: Scripts/pruebas/ejecutar_pruebas.sh [--rapido] [test_NN ...]
#   --rapido   omite test_08_recuperacion (reinicia y recrea los
#              contenedores y hace un respaldo: unos minutos)
#   test_NN    corre solo esas pruebas (por ejemplo: test_03 test_06)
#
# Cada prueba imprime una linea por comprobacion:
#   T20  OK     descripcion
#   T21  FALLO  descripcion -> motivo
# Las .sql corren como SYSDBA dentro del contenedor y deshacen sus cambios;
# las .sh se conectan con cada cuenta usando las claves del .env.
# Autor: Joel Mantilla
# Fecha: 2026-12-09
# ============================================================
set -uo pipefail
source "$(dirname "$0")/../comun.sh"
contenedor_activo || error "la base no esta en ejecucion (Scripts/iniciar.sh)"
[ -f "$RAIZ/.env" ] || error "falta el archivo .env"

DIR_PRUEBAS="$RAIZ/Scripts/pruebas"
DIR_RESULTADOS="$RAIZ/Documentacion/pruebas/resultados"
RAPIDO=0
ELEGIDAS=()
for a in "$@"; do
  case "$a" in
    --rapido) RAPIDO=1 ;;
    -*)       error "opcion desconocida: $a" ;;
    *)        ELEGIDAS+=("$a") ;;
  esac
done

PRUEBAS=()
for f in "$DIR_PRUEBAS"/test_*.sql "$DIR_PRUEBAS"/test_*.sh; do
  PRUEBAS+=("$(basename "$f")")
done
mapfile -t PRUEBAS < <(printf '%s\n' "${PRUEBAS[@]}" | sort)
if [ ${#ELEGIDAS[@]} -gt 0 ]; then
  filtradas=()
  for p in "${PRUEBAS[@]}"; do
    for e in "${ELEGIDAS[@]}"; do
      if [[ "$p" == "$e"* ]]; then
        filtradas+=("$p")
        break
      fi
    done
  done
  PRUEBAS=("${filtradas[@]}")
fi
[ ${#PRUEBAS[@]} -gt 0 ] || error "no hay pruebas que coincidan con: ${ELEGIDAS[*]}"

if [ "$RAPIDO" = 1 ] && [[ "${PRUEBAS[*]}" == test_08_* ]] && [ "${#PRUEBAS[@]}" = 1 ]; then
  error "--rapido omite la unica prueba seleccionada"
fi

mkdir -p "$DIR_RESULTADOS"
# Un archivo por corrida (con segundos, para que dos corridas seguidas no se pisen)
SALIDA="$DIR_RESULTADOS/pruebas_$(date +%Y-%m-%d_%H%M%S).txt"
[ -e "$SALIDA" ] && error "ya existe $SALIDA: espere un segundo y vuelva a ejecutar"
: > "$SALIDA" || error "no se pudo crear el archivo de resultados"
INICIO=$(date +%s)

{
  echo "Pruebas del sistema de control de abastecimiento de combustible"
  echo "Fecha:        $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo "Version:      $(cd "$RAIZ" && git describe --tags --always --dirty 2>/dev/null || echo 'sin git')"
  echo "Base:         $(sql_pdb <<<"SELECT version_full FROM v\$instance;" | tr -d ' ')"
  echo "Operaciones:  $(sql_pdb <<<"SELECT COUNT(*) FROM combustible.transaccion;" | tr -d ' ')"
  echo "Pruebas:      ${PRUEBAS[*]}$([ $RAPIDO = 1 ] && echo ' (sin test_08_recuperacion)')"
} | tee "$SALIDA"

RESUMEN=()
TOTAL_OK=0; TOTAL_FALLO=0
for p in "${PRUEBAS[@]}"; do
  if [ $RAPIDO = 1 ] && [[ "$p" == test_08_* ]]; then
    RESUMEN+=("$(printf '%-28s %s' "$p" 'omitida (--rapido)')")
    continue
  fi
  {
    echo
    echo "==================== $p ===================="
  } | tee -a "$SALIDA"
  t0=$(date +%s)
  if [[ "$p" == *.sql ]]; then
    salida=$(docker exec -i "$CONTENEDOR" sqlplus -s / as sysdba @/opt/oracle/scripts/proyecto/pruebas/"$p" 2>&1)
  else
    salida=$(bash "$DIR_PRUEBAS/$p" 2>&1)
  fi
  codigo=$?
  echo "$salida" | tee -a "$SALIDA"
  n_ok=$(grep -cE '^[A-Z][0-9]+ +OK ' <<<"$salida" || true)
  n_fallo=$(grep -cE '^[A-Z][0-9]+ +FALLO ' <<<"$salida" || true)
  if ! grep -q '^RESUMEN ' <<<"$salida"; then   # la prueba no llego al final
    n_fallo=$((n_fallo + 1))
    echo "FALLO  $p no termino (no imprimio su resumen)" | tee -a "$SALIDA"
  elif [ "$codigo" -ne 0 ] && [ "$n_fallo" -eq 0 ]; then
    n_fallo=1
    echo "FALLO  $p termino con codigo $codigo" | tee -a "$SALIDA"
  fi
  TOTAL_OK=$((TOTAL_OK + n_ok)); TOTAL_FALLO=$((TOTAL_FALLO + n_fallo))
  RESUMEN+=("$(printf '%-28s %4s OK %4s FALLO  %4s s' "$p" "$n_ok" "$n_fallo" "$(( $(date +%s) - t0 ))")")
done

{
  echo
  echo "==================== RESUMEN ===================="
  printf '%s\n' "${RESUMEN[@]}"
  echo "-------------------------------------------------"
  printf '%-28s %4s OK %4s FALLO  %4s s\n' "TOTAL" "$TOTAL_OK" "$TOTAL_FALLO" "$(( $(date +%s) - INICIO ))"
} | tee -a "$SALIDA"
echo
echo "Resultado guardado en ${SALIDA#$RAIZ/}"
[ "$TOTAL_FALLO" = 0 ]
