#!/bin/bash
# ============================================================
# iniciar.sh
# Levanta la base y la aplicacion con docker compose y espera a que esten listas.
# Si el volumen esta vacio, Oracle crea la base y ejecuta Sql/01..19 en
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
  compose up -d   # levanta la aplicacion si estaba detenida
else
  DESDE=$(date +%s)
  msg "Levantando $CONTENEDOR"
  compose up -d
  esperar_listo "$DESDE" 30
  [ "${ERRORES_LOG:-0}" = 0 ] || msg "ATENCION: el log tiene $ERRORES_LOG lineas con errores (docker logs $CONTENEDOR)"
  msg "Base lista"
fi
msg "Esperando a la aplicacion ($CONTENEDOR_APP)"
esperar_app 10
msg "Aplicacion lista: http://localhost:3000"

"$(dirname "$0")/estado.sh"
