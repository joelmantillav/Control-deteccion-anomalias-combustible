#!/bin/bash
# ============================================================
# restaurar_logico.sh
# Restaura un respaldo logico (expdp) con impdp. La restauracion la hace
# la cuenta SYSTEM (administrador): u_backup solo puede exportar.
#
# Modos:
#   (por defecto) PRUEBA: importa en el esquema combustible_rest
#     (REMAP_SCHEMA), compara filas por tabla contra el log de la
#     exportacion y objetos contra el esquema original, y borra
#     combustible_rest. No toca el esquema combustible.
#   --reemplazar: RECUPERACION real. Borra el esquema combustible y lo
#     recrea desde el respaldo. Pide confirmacion.
#   --conservar: (modo prueba) no borra combustible_rest al terminar.
#
# Uso: Scripts/respaldo/restaurar_logico.sh [archivo.dmp] [--reemplazar] [--conservar]
#      Sin archivo usa el respaldo mas reciente de backups/logico/.
# ============================================================
set -euo pipefail
source "$(dirname "$0")/../comun.sh"

ARCHIVO=""; REEMPLAZAR=0; CONSERVAR=0
for a in "$@"; do
  case "$a" in
    --reemplazar) REEMPLAZAR=1 ;;
    --conservar)  CONSERVAR=1 ;;
    -*)           error "opcion desconocida: $a" ;;
    *)            ARCHIVO=$a ;;
  esac
done
[ -n "$ARCHIVO" ] || ARCHIVO=$(ls -1t "$DIR_LOGICO"/combustible_*.dmp 2>/dev/null | head -1 || true)
[ -n "$ARCHIVO" ] && [ -f "$ARCHIVO" ] || error "no hay archivo de respaldo (ver backups/logico/)"
BASE=$(basename "$ARCHIVO" .dmp)
LOG_EXP=$(dirname "$ARCHIVO")/${BASE}_exp.log
[ -f "$LOG_EXP" ] || error "falta el log de la exportacion: $LOG_EXP"

contenedor_activo || error "el contenedor $CONTENEDOR no esta en ejecucion"
esperar_bd 1

# Integridad del archivo
if [ -f "$ARCHIVO.sha256" ]; then
  (cd "$(dirname "$ARCHIVO")" && sha256sum -c --quiet "$BASE.dmp.sha256") || error "la suma SHA-256 no coincide"
  msg "Suma SHA-256 verificada"
fi

if [ "$REEMPLAZAR" = 1 ]; then
  DESTINO=COMBUSTIBLE
  echo "ATENCION: se BORRARA el esquema combustible y se recreara desde $BASE.dmp."
  echo "Se pierde todo lo registrado despues de ese respaldo."
  read -r -p "Escriba RESTAURAR para continuar: " r
  [ "$r" = "RESTAURAR" ] || error "cancelado"
else
  DESTINO=COMBUSTIBLE_REST
fi

# El archivo debe estar en dir_backup (dentro del volumen)
if ! docker exec "$CONTENEDOR" test -f "$DIR_BD/$BASE.dmp"; then
  docker cp "$ARCHIVO" "$CONTENEDOR:$DIR_BD/" >/dev/null
  docker exec -u root "$CONTENEDOR" chown oracle:oinstall "$DIR_BD/$BASE.dmp"
  msg "Archivo copiado al volumen"
fi

msg "Eliminando el esquema $DESTINO (si existe)"
sql_pdb <<EOF >/dev/null
DROP USER IF EXISTS $DESTINO CASCADE;
EOF

msg "Importando $BASE.dmp en $DESTINO"
REMAP=""
[ "$DESTINO" = COMBUSTIBLE ] || REMAP="REMAP_SCHEMA=combustible:$DESTINO"
docker exec -i -e BASE="$BASE" -e REMAP="$REMAP" "$CONTENEDOR" bash -s <<'EOF'
set -e
umask 077
P=$(mktemp)
trap 'rm -f "$P"' EXIT
cat > "$P" <<PAR
USERID=system/"$ORACLE_PWD"@//localhost:1521/FREEPDB1
DIRECTORY=dir_backup
DUMPFILE=$BASE.dmp
LOGFILE=${BASE}_imp.log
$REMAP
PAR
impdp parfile="$P" >/dev/null 2>&1 || true
EOF
LOG_IMP=$DIR_BD/${BASE}_imp.log
FIN=$(docker exec "$CONTENEDOR" grep -E "successfully completed|completed with" "$LOG_IMP" || true)
[ -n "$FIN" ] || { docker exec "$CONTENEDOR" tail -20 "$LOG_IMP"; error "la importacion no termino"; }
msg "impdp: $(echo "$FIN" | sed 's/ at .*//')"
docker exec "$CONTENEDOR" grep -E "^ORA-" "$LOG_IMP" | sort | uniq -c | head -10 || true
if docker exec "$CONTENEDOR" grep -q "ORA-39082" "$LOG_IMP"; then
  msg "ORA-39082 es esperado: se corrige abajo al otorgar DBMS_CRYPTO y recompilar"
fi

# Permisos que otorga SYS (01_usuario.sh) no viajan en una exportacion por
# esquema: sin DBMS_CRYPTO el cuerpo de pkg_usuarios queda invalido
# (ORA-39082 en el log). Se otorgan y se recompila. Si es la recuperacion
# real, ademas se refrescan las vistas materializadas. El esquema de
# prueba queda bloqueado (sin login).
sql_pdb <<EOF >/dev/null
GRANT EXECUTE ON SYS.DBMS_CRYPTO TO $DESTINO;
EXEC DBMS_UTILITY.COMPILE_SCHEMA(schema => '$DESTINO', compile_all => FALSE)
EOF
if [ "$DESTINO" = COMBUSTIBLE ]; then
  sql_pdb <<EOF >/dev/null
ALTER SESSION SET CURRENT_SCHEMA = combustible;
EXEC pkg_analisis.p_refrescar_vistas_materializadas
EOF
else
  sql_pdb <<EOF >/dev/null
ALTER USER $DESTINO ACCOUNT LOCK;
EOF
fi

# Verificacion 1: filas por tabla contra el log de la exportacion
msg "Comparando filas por tabla con el log de la exportacion"
ESPERADO=$(grep '^\. \. exported "COMBUSTIBLE"' "$LOG_EXP" \
  | sed -E 's/.*"COMBUSTIBLE"\."([A-Z0-9_$#]+)".* ([0-9]+) rows.*/\1 \2/' | sort)
OBTENIDO=$(conteo_tablas "$DESTINO" | sort)
DIFERENCIAS=$(join -a1 -a2 -e FALTA -o 0,1.2,2.2 <(echo "$ESPERADO") <(echo "$OBTENIDO") \
  | awk '$2 != $3 && $1 !~ /^MV_/')
printf "%-28s %10s %10s\n" TABLA EXPORTADAS RESTAURADAS
join -a1 -a2 -e FALTA -o 0,1.2,2.2 <(echo "$ESPERADO") <(echo "$OBTENIDO") \
  | awk '$1 !~ /^MV_/ {printf "%-28s %10s %10s\n", $1, $2, $3}'

# Verificacion 2: objetos por tipo contra el esquema original (modo prueba)
OBJ=$(sql_pdb <<EOF
SELECT o.object_type || '|' || SUM(CASE WHEN o.owner = 'COMBUSTIBLE' THEN 1 ELSE 0 END)
       || '|' || SUM(CASE WHEN o.owner = '$DESTINO' THEN 1 ELSE 0 END)
       || '|' || SUM(CASE WHEN o.owner = '$DESTINO' AND o.status <> 'VALID' THEN 1 ELSE 0 END)
  FROM dba_objects o
 WHERE o.owner IN ('COMBUSTIBLE', '$DESTINO') AND o.object_type NOT IN ('INDEX', 'LOB', 'SEQUENCE')
 GROUP BY o.object_type ORDER BY 1;
EOF
)
printf "\n%-28s %10s %10s %10s\n" OBJETO ORIGINAL RESTAURADO INVALIDOS
echo "$OBJ" | awk -F'|' 'NF == 4 {printf "%-28s %10s %10s %10s\n", $1, $2, $3, $4}'
INVALIDOS=$(echo "$OBJ" | awk -F'|' 'NF == 4 {s += $4} END {print s + 0}')
FALTAN=$(echo "$OBJ" | awk -F'|' -v d="$DESTINO" 'NF == 4 && d != "COMBUSTIBLE" && $2 != $3 {n++} END {print n + 0}')

if [ "$DESTINO" = COMBUSTIBLE_REST ] && [ "$CONSERVAR" = 0 ]; then
  sql_pdb <<EOF >/dev/null
DROP USER COMBUSTIBLE_REST CASCADE;
EOF
  msg "Esquema de prueba combustible_rest eliminado"
fi

[ -z "$DIFERENCIAS" ] || error "filas distintas en: $(echo "$DIFERENCIAS" | awk '{print $1}' | tr '\n' ' ')"
[ "$INVALIDOS" = 0 ] || error "$INVALIDOS objetos invalidos tras restaurar"
[ "$FALTAN" = 0 ]    || error "la cantidad de objetos no coincide con el original"
msg "OK  restauracion verificada: mismas filas en todas las tablas y objetos validos"
