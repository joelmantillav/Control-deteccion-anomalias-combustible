#!/bin/bash
# ============================================================
# estado.sh
# Resumen del estado de la solucion: contenedores de la base y de la
# aplicacion (salud, puertos, red, volumen), instancia Oracle (version, PDB, tablespace, sesiones),
# esquema (objetos invalidos, vistas materializadas, volumen de datos),
# cuentas y ultimos respaldos en el host.
# Uso: Scripts/estado.sh
# ============================================================
set -euo pipefail
source "$(dirname "$0")/comun.sh"

echo "== Contenedor"
if ! docker inspect "$CONTENEDOR" >/dev/null 2>&1; then
  echo "  $CONTENEDOR no existe (crearlo con Scripts/iniciar.sh)"
  exit 1
fi
docker inspect -f '  estado: {{.State.Status}}   salud: {{if .State.Health}}{{.State.Health.Status}}{{else}}-{{end}}   desde: {{.State.StartedAt}}
  imagen: {{.Config.Image}}   reinicio: {{.HostConfig.RestartPolicy.Name}}' "$CONTENEDOR"
echo "  puertos: $(docker port "$CONTENEDOR" 2>/dev/null | tr '\n' ' ')"
echo "  red: $(docker inspect -f '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$CONTENEDOR")"
echo "  volumen: $(volumen_datos)"
contenedor_activo || { echo "  (detenido: Scripts/iniciar.sh)"; exit 0; }
echo "  datos en el volumen: $(docker exec "$CONTENEDOR" du -sh /opt/oracle/oradata 2>/dev/null | cut -f1)"

echo "== Aplicacion"
if docker inspect "$CONTENEDOR_APP" >/dev/null 2>&1; then
  docker inspect -f '  estado: {{.State.Status}}   salud: {{if .State.Health}}{{.State.Health.Status}}{{else}}-{{end}}   desde: {{.State.StartedAt}}
  imagen: {{.Config.Image}}   reinicio: {{.HostConfig.RestartPolicy.Name}}' "$CONTENEDOR_APP"
  echo "  puertos: $(docker port "$CONTENEDOR_APP" 2>/dev/null | tr '\n' ' ')"
  echo "  /salud: $(curl -s --max-time 5 http://127.0.0.1:3000/salud 2>/dev/null || echo 'sin respuesta')"
else
  echo "  $CONTENEDOR_APP no existe (crearla con Scripts/iniciar.sh)"
fi
echo "== Oracle"
sql_pdb <<'EOF' | sed 's/^/  /'
SELECT 'instancia: ' || instance_name || ' ' || status || '   version: ' || version_full
       || '   arranque: ' || TO_CHAR(startup_time, 'YYYY-MM-DD HH24:MI') FROM v$instance;
SELECT 'PDB: ' || name || ' ' || open_mode FROM v$pdbs;
SELECT 'tablespace ' || tablespace_name || ': ' || ROUND(used_space * 8 / 1024) || ' MB usados ('
       || ROUND(used_percent, 1) || ' % del maximo)'
  FROM dba_tablespace_usage_metrics WHERE tablespace_name = 'TBS_COMBUSTIBLE';
SELECT 'sesiones de usuario: ' || COUNT(*) FROM v$session WHERE type = 'USER';
EOF

echo "== Esquema combustible"
sql_pdb <<'EOF' | sed 's/^/  /'
SELECT 'tablas: ' || COUNT(*) FROM dba_tables WHERE owner = 'COMBUSTIBLE' AND table_name NOT LIKE 'MV\_%' ESCAPE '\';
SELECT 'objetos invalidos: ' || COUNT(*) FROM dba_objects WHERE owner = 'COMBUSTIBLE' AND status <> 'VALID';
SELECT 'vista materializada ' || LOWER(mview_name) || ': ' || staleness
       || ' (refrescada ' || TO_CHAR(last_refresh_date, 'YYYY-MM-DD HH24:MI') || ')'
  FROM dba_mviews WHERE owner = 'COMBUSTIBLE' ORDER BY mview_name;
SELECT 'operaciones: ' || COUNT(*) || '   desde ' || TO_CHAR(MIN(fecha_hora), 'YYYY-MM-DD')
       || ' hasta ' || TO_CHAR(MAX(fecha_hora), 'YYYY-MM-DD') FROM combustible.transaccion;
SELECT 'alertas: ' || COUNT(*) || '   pendientes de revision: '
       || SUM(CASE WHEN estado_revision = 'PENDIENTE' THEN 1 ELSE 0 END) FROM combustible.alerta;
EOF

echo "== Cuentas"
sql_pdb <<'EOF' | sed 's/^/  /'
SELECT RPAD(LOWER(username), 14) || RPAD(account_status, 18) || 'perfil ' || LOWER(profile)
  FROM dba_users
 WHERE username IN ('COMBUSTIBLE', 'U_DBA', 'U_APP', 'U_ESTACION', 'U_FISCALIZADOR', 'U_ANALISTA',
                    'U_AUDITOR', 'U_MONITOR', 'U_BACKUP')
 ORDER BY username;
EOF

echo "== Ultimos respaldos en el host"
ultimo() { ls -1t $1 2>/dev/null | head -1; }
L=$(ultimo "$DIR_LOGICO/combustible_*.dmp"); F=$(ultimo "$DIR_FISICO/oradata_*.tar.gz")
describir() { if [ -n "$1" ]; then echo "$(basename "$1") ($(du -h "$1" | cut -f1))"; else echo "ninguno"; fi; }
echo "  logico: $(describir "$L")"
echo "  fisico: $(describir "$F")"
