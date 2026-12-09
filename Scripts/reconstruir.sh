#!/bin/bash
# ============================================================
# reconstruir.sh
# Reconstruye la base DESDE CERO: borra el contenedor y el volumen
# (docker compose down -v), la vuelve a crear y ejecuta Sql/01..19.
# Tambien reconstruye la imagen de la aplicacion y espera a que responda.
# Se pierden todos los datos y los respaldos que esten dentro del volumen
# (los de backups/ en el host se conservan). Pide confirmacion (o --si).
# Al final muestra el tiempo, los errores del log y la verificacion del
# script de datos simulados.
# Uso: Scripts/reconstruir.sh [--si]
# ============================================================
set -euo pipefail
source "$(dirname "$0")/comun.sh"

[ -f "$RAIZ/.env" ] || error "falta el archivo .env: cp .env.example .env y cambiar todas las claves"
if [ "${1:-}" != "--si" ]; then
  echo "ATENCION: se BORRARAN el contenedor $CONTENEDOR y su volumen de datos."
  read -r -p "Escriba RECONSTRUIR para continuar: " r
  [ "$r" = "RECONSTRUIR" ] || error "cancelado"
fi

INICIO=$(date +%s)
msg "Eliminando contenedor y volumen"
compose down -v -t 300
msg "Creando la base (unos 10 minutos)"
compose up -d --build
esperar_listo "$INICIO" 60
DURACION=$(( $(date +%s) - INICIO ))

echo
docker logs "$CONTENEDOR" 2>&1 | sed -n '/--- Volumen ---/,/datos simulados completos/p'
echo
msg "Reconstruccion terminada en $((DURACION / 60)) min $((DURACION % 60)) s; lineas con errores en el log: $ERRORES_LOG"
[ "$ERRORES_LOG" = 0 ] || error "revisar el log: docker logs $CONTENEDOR 2>&1 | grep -E 'ORA-|PLS-|SP2-'"
esperar_app 10
msg "Aplicacion lista: http://localhost:3000"
