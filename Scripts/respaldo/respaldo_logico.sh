#!/bin/bash
# ============================================================
# respaldo_logico.sh
# Respaldo logico del esquema "combustible" con Data Pump (expdp),
# usando la cuenta u_backup (solo exporta; ver Sql/12_seguridad.sh).
# La exportacion es consistente a un instante (FLASHBACK_TIME) y se hace
# con la base en linea. El archivo queda en el volumen (dir_backup) y se
# copia al host en backups/logico/ con su suma SHA-256.
# Politica: diario; se conservan los 7 mas recientes en el host.
# Uso: Scripts/respaldo/respaldo_logico.sh
# ============================================================
set -euo pipefail
source "$(dirname "$0")/../comun.sh"

contenedor_activo || error "el contenedor $CONTENEDOR no esta en ejecucion"
esperar_bd 1
mkdir -p "$DIR_LOGICO"

BASE=combustible_$(date +%Y%m%d_%H%M%S)
msg "Exportando el esquema combustible como u_backup -> $BASE.dmp"

# La clave se lee dentro del contenedor (variable BACKUP_PWD) y va en un
# archivo de parametros temporal con permisos 600: no aparece en la linea
# de comandos ni en la lista de procesos.
docker exec -i -e BASE="$BASE" "$CONTENEDOR" bash -s <<'EOF'
set -e
umask 077
P=$(mktemp)
trap 'rm -f "$P"' EXIT
cat > "$P" <<PAR
USERID=u_backup/"$BACKUP_PWD"@//localhost:1521/FREEPDB1
SCHEMAS=combustible
DIRECTORY=dir_backup
DUMPFILE=$BASE.dmp
LOGFILE=${BASE}_exp.log
FLASHBACK_TIME=SYSTIMESTAMP
PAR
expdp parfile="$P" >/dev/null 2>&1 || true
EOF

LOG_BD=$DIR_BD/${BASE}_exp.log
if ! docker exec "$CONTENEDOR" grep -q "successfully completed" "$LOG_BD" 2>/dev/null; then
  docker exec "$CONTENEDOR" tail -20 "$LOG_BD" 2>/dev/null || true
  error "la exportacion no termino bien (log: $LOG_BD dentro del contenedor)"
fi

# Copia al host y suma de verificacion
docker cp "$CONTENEDOR:$DIR_BD/$BASE.dmp" "$DIR_LOGICO/" >/dev/null
docker cp "$CONTENEDOR:$LOG_BD" "$DIR_LOGICO/" >/dev/null
(cd "$DIR_LOGICO" && sha256sum "$BASE.dmp" > "$BASE.dmp.sha256")

TABLAS=$(grep -c '^\. \. exported "COMBUSTIBLE"' "$DIR_LOGICO/${BASE}_exp.log" || true)
FILAS=$(grep '^\. \. exported "COMBUSTIBLE"' "$DIR_LOGICO/${BASE}_exp.log" | awk '{s += $(NF-1)} END {print s + 0}')
msg "OK  $TABLAS tablas, $FILAS filas, $(du -h "$DIR_LOGICO/$BASE.dmp" | cut -f1) -> $DIR_LOGICO/$BASE.dmp"

# Retencion: en el host la politica; dentro del volumen solo los ultimos
podar "$DIR_LOGICO" 'combustible_*.dmp' "$RETENCION_LOGICO"
docker exec "$CONTENEDOR" bash -c "ls -1t $DIR_BD/combustible_*.dmp 2>/dev/null | tail -n +$((RETENCION_BD + 1)) \
  | while read -r f; do rm -f \"\$f\" \"\${f%.dmp}_exp.log\"; done"
