#!/bin/bash
# ============================================================
# monitoreo_servidor.sh
# Monitoreo de la infraestructura (enunciado 3.11): CPU, memoria, disco,
# entrada/salida y red de la maquina, y consumo de cada contenedor.
# Sirve igual en la maquina local y en la VM de la nube.
# Uso: Scripts/monitoreo/monitoreo_servidor.sh   (o Scripts/monitoreo/monitorear.sh)
# Autor: Joel Mantilla
# Fecha: 2026-12-09
# ============================================================
set -uo pipefail
source "$(dirname "$0")/../comun.sh"

titulo() { echo; echo "== $*"; }

titulo "Equipo"
echo "  nombre: $(hostname)   sistema: $(uname -sr)   nucleos: $(nproc)"
echo "  encendido: $(uptime -p 2>/dev/null || uptime)"
echo "  carga promedio (1, 5 y 15 min): $(cut -d' ' -f1-3 /proc/loadavg)"

titulo "CPU (5 muestras de 1 s; us = usuario, sy = sistema, id = libre, wa = espera de disco)"
vmstat 1 5 | sed 's/^/  /'

titulo "Memoria"
free -h | sed 's/^/  /'

titulo "Disco"
df -h / /var/lib/docker 2>/dev/null | awk 'NR == 1 || !seen[$0]++' | sed 's/^/  /'
if contenedor_activo; then
  echo "  datos de Oracle en el volumen: $(docker exec "$CONTENEDOR" du -sh /opt/oracle/oradata 2>/dev/null | cut -f1)"
fi
echo "  respaldos en el host: $(du -sh "$DIR_LOGICO" 2>/dev/null | cut -f1 || echo 0) logicos, $(du -sh "$DIR_FISICO" 2>/dev/null | cut -f1 || echo 0) fisicos"

titulo "Entrada/salida de disco (2 muestras de 1 s; la segunda es la actual)"
if command -v iostat >/dev/null; then
  iostat -dxk 1 2 | awk '/^Device/ {n++} n == 2 && NF' | grep -vE '^(loop|zram)' | sed 's/^/  /'
else
  echo "  (sin iostat) bloques leidos/escritos por segundo segun vmstat:"
  vmstat 1 2 | tail -1 | awk '{print "  bi=" $9 "  bo=" $10}'
fi

titulo "Red (trafico de cada interfaz en 2 s)"
# /proc/net/dev: "interfaz: bytes_recibidos ... (8 campos) bytes_enviados ..."
leer_red() { awk 'NR > 2 {sub(/^ +/, ""); split($0, p, ":"); split(p[2], c, " "); print p[1], c[1], c[9]}' /proc/net/dev; }
a=$(leer_red); sleep 2; b=$(leer_red)
join <(echo "$a" | sort) <(echo "$b" | sort) | awk '$1 !~ /^(lo|veth)/ {
  printf "  %-16s recibe %8.1f KB/s   envia %8.1f KB/s\n", $1, ($4 - $2) / 2048, ($5 - $3) / 2048 }'

titulo "Contenedores (CPU, memoria, red y disco acumulados desde que arrancaron)"
# solo los contenedores del proyecto (en la maquina puede haber otros)
docker stats --no-stream --format 'table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.NetIO}}\t{{.BlockIO}}' \
  $(docker ps --filter name=combustible --format '{{.Names}}') | sed 's/^/  /'
docker ps -a --filter name=combustible --format '  {{.Names}}: {{.Status}}'
