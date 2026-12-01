#!/bin/bash
# ============================================================
# iniciar.sh
# Levanta la base con docker compose y espera a que este lista.
# Si el volumen esta vacio, Oracle crea la base y ejecuta Sql/01..12 en
# orden (la primera vez tarda unos 10 minutos); si ya existe, solo la
# abre con los datos guardados.
# Uso: Scripts/iniciar.sh
# ============================================================
set -euo pipefail
source "$(dirname "$0")/comun.sh"

[ -f "$RAIZ/.env" ] || error "falta el archivo .env: cp .env.example .env y cambiar todas las claves"
IMAGEN=$(awk '/^ *image:/ {print $2; exit}' "$RAIZ/docker-compose.yml")
docker image inspect "$IMAGEN" >/dev/null 2>&1 \
  || error "no existe la imagen $IMAGEN; construirla primero (README, seccion Instalacion)"

if contenedor_activo; then
  msg "La base ya esta en ejecucion"
else
  DESDE=$(date +%s)
  msg "Levantando $CONTENEDOR"
  compose up -d
  esperar_listo "$DESDE" 30
  [ "${ERRORES_LOG:-0}" = 0 ] || msg "ATENCION: el log tiene $ERRORES_LOG lineas con errores (docker logs $CONTENEDOR)"
  msg "Base lista"
fi
"$(dirname "$0")/estado.sh"
