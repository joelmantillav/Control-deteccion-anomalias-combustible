#!/bin/bash
# ============================================================
# respaldo_fisico.sh
# Respaldo fisico EN FRIO: detiene la base, empaqueta el volumen completo
# de datos (CDB, PDB, archivos de control, redo y dir_backup) en un .tar.gz
# y vuelve a levantar la base. Es la copia exacta de la instancia: sirve
# para recuperarla entera aunque el volumen se pierda o se dane.
# La base queda fuera de servicio mientras dura (unos minutos).
# Usa la misma imagen de Oracle como contenedor auxiliar (no descarga nada).
# Politica: semanal; se conservan los 4 mas recientes en backups/fisico/.
# Uso: Scripts/respaldo/respaldo_fisico.sh
# ============================================================
set -euo pipefail
source "$(dirname "$0")/../comun.sh"

contenedor_activo || error "el contenedor $CONTENEDOR no esta en ejecucion"
VOLUMEN=$(volumen_datos)
IMAGEN=$(imagen_bd)
[ -n "$VOLUMEN" ] || error "no se encontro el volumen de datos de $CONTENEDOR"
mkdir -p "$DIR_FISICO"
NOMBRE=oradata_$(date +%Y%m%d_%H%M%S).tar.gz

msg "Deteniendo la base (cierre ordenado, hasta 5 minutos)"
docker stop -t 300 "$CONTENEDOR" >/dev/null
# Pase lo que pase con la copia, la base vuelve a levantarse
trap 'msg "Levantando la base"; docker start "$CONTENEDOR" >/dev/null; esperar_bd 15; msg "Base en linea"' EXIT

msg "Empaquetando el volumen $VOLUMEN -> $NOMBRE"
docker run --rm --user root --entrypoint bash \
  -v "$VOLUMEN":/datos:ro -v "$DIR_FISICO":/destino "$IMAGEN" \
  -c "tar -czf /destino/$NOMBRE -C /datos . && chown $(id -u):$(id -g) /destino/$NOMBRE"

(cd "$DIR_FISICO" && sha256sum "$NOMBRE" > "$NOMBRE.sha256")
msg "OK  $(du -h "$DIR_FISICO/$NOMBRE" | cut -f1) -> $DIR_FISICO/$NOMBRE"
podar "$DIR_FISICO" 'oradata_*.tar.gz' "$RETENCION_FISICO"
