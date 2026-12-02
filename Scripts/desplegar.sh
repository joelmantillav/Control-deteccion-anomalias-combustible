#!/bin/bash
# Despliegue en la nube: Oracle + aplicacion + Caddy (HTTPS).
# Construye la imagen de la aplicacion y levanta los tres contenedores.
# Requiere en el .env las variables de siempre mas DOMINIO.
# Uso: Scripts/desplegar.sh
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -f .env ]; then
  echo "[ERROR] Falta .env: copiar .env.example y completar las claves"
  exit 1
fi
if ! grep -q '^DOMINIO=.' .env; then
  echo "[ERROR] Falta DOMINIO en el .env (por ejemplo DOMINIO=144-33-20-80.sslip.io)"
  exit 1
fi

COMPOSE=(docker compose -f docker-compose.yml -f Despliegue/docker-compose.prod.yml)

echo "== Construyendo y levantando oracle, app y caddy"
"${COMPOSE[@]}" up -d --build

echo "== Esperando a que la aplicacion responda"
for i in $(seq 1 60); do
  estado=$(docker inspect -f '{{.State.Health.Status}}' app-combustible 2>/dev/null || echo "sin-estado")
  [ "$estado" = "healthy" ] && break
  sleep 5
done
"${COMPOSE[@]}" ps --format 'table {{.Name}}\t{{.Status}}\t{{.Ports}}'

dominio=$(grep '^DOMINIO=' .env | cut -d= -f2-)
echo
echo "Sitio: https://${dominio}"
echo "Logs:  docker logs -f app-combustible   |   docker logs -f caddy-combustible"
