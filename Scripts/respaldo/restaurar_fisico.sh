#!/bin/bash
# ============================================================
# restaurar_fisico.sh
# Recupera la instancia completa desde un respaldo fisico (.tar.gz de
# respaldo_fisico.sh): detiene la base, vacia el volumen, extrae la copia
# (conservando duenios y permisos) y vuelve a levantar la base.
# Se pierde todo lo registrado despues de ese respaldo. Pide confirmacion
# (o --si para uso no interactivo).
# Uso: Scripts/respaldo/restaurar_fisico.sh [archivo.tar.gz] [--si]
#      Sin archivo usa el respaldo mas reciente de backups/fisico/.
# ============================================================
set -euo pipefail
source "$(dirname "$0")/../comun.sh"

ARCHIVO=""; SI=0
for a in "$@"; do
  case "$a" in
    --si) SI=1 ;;
    -*)   error "opcion desconocida: $a" ;;
    *)    ARCHIVO=$a ;;
  esac
done
[ -n "$ARCHIVO" ] || ARCHIVO=$(ls -1t "$DIR_FISICO"/oradata_*.tar.gz 2>/dev/null | head -1 || true)
[ -n "$ARCHIVO" ] && [ -f "$ARCHIVO" ] || error "no hay archivo de respaldo (ver backups/fisico/)"
ARCHIVO=$(cd "$(dirname "$ARCHIVO")" && pwd)/$(basename "$ARCHIVO")

docker inspect "$CONTENEDOR" >/dev/null 2>&1 || error "no existe el contenedor $CONTENEDOR (crearlo con: docker compose up -d)"
VOLUMEN=$(volumen_datos)
IMAGEN=$(imagen_bd)
[ -n "$VOLUMEN" ] || error "no se encontro el volumen de datos de $CONTENEDOR"

if [ -f "$ARCHIVO.sha256" ]; then
  (cd "$(dirname "$ARCHIVO")" && sha256sum -c --quiet "$(basename "$ARCHIVO").sha256") \
    || error "la suma SHA-256 no coincide"
  msg "Suma SHA-256 verificada"
fi

if [ "$SI" = 0 ]; then
  echo "ATENCION: se REEMPLAZARA todo el volumen $VOLUMEN con $(basename "$ARCHIVO")."
  echo "Se pierde todo lo registrado despues de ese respaldo."
  read -r -p "Escriba RESTAURAR para continuar: " r
  [ "$r" = "RESTAURAR" ] || error "cancelado"
fi

msg "Deteniendo la base"
docker stop -t 300 "$CONTENEDOR" >/dev/null

msg "Reemplazando el contenido del volumen"
docker run --rm --user root --entrypoint bash \
  -v "$VOLUMEN":/datos -v "$(dirname "$ARCHIVO")":/origen:ro "$IMAGEN" \
  -c "find /datos -mindepth 1 -delete && tar -xzf /origen/$(basename "$ARCHIVO") -C /datos --same-owner"

msg "Levantando la base"
docker start "$CONTENEDOR" >/dev/null
esperar_bd 15
msg "OK  instancia recuperada desde $(basename "$ARCHIVO")"
sql_pdb <<EOF
SELECT 'Operaciones: ' || COUNT(*) FROM combustible.transaccion;
SELECT 'Objetos invalidos: ' || COUNT(*) FROM dba_objects WHERE owner = 'COMBUSTIBLE' AND status <> 'VALID';
EOF
