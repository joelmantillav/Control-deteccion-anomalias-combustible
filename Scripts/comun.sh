#!/bin/bash
# ============================================================
# comun.sh
# Variables y funciones compartidas por los scripts de operacion y de
# respaldo. No se ejecuta solo: lo cargan los demas con "source".
# ============================================================

RAIZ=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CONTENEDOR=${CONTENEDOR:-oracle-combustible}
CONTENEDOR_APP=${CONTENEDOR_APP:-app-combustible}

# Carpeta de Data Pump dentro del contenedor (directorio dir_backup)
DIR_BD=/opt/oracle/oradata/backup
# Copias en el host (backups/ esta en .gitignore: nunca se suben)
DIR_LOGICO=${DIR_LOGICO:-$RAIZ/backups/logico}
DIR_FISICO=${DIR_FISICO:-$RAIZ/backups/fisico}

# Politica de retencion: respaldos que se conservan
RETENCION_LOGICO=${RETENCION_LOGICO:-7}      # diario -> una semana
RETENCION_FISICO=${RETENCION_FISICO:-4}      # semanal -> un mes
RETENCION_BD=2                               # copias dentro del volumen

msg()   { echo "[$(date +%H:%M:%S)] $*"; }
error() { echo "[ERROR] $*" >&2; exit 1; }

# docker compose desde la raiz del repositorio (donde estan el compose y el .env)
compose() {
  (cd "$RAIZ" && docker compose "$@")
}

contenedor_activo() {
  [ "$(docker inspect -f '{{.State.Running}}' "$CONTENEDOR" 2>/dev/null)" = "true" ]
}

# Espera a que la base responda (maximo p_minutos, por defecto 10)
esperar_bd() {
  local limite=$(( $(date +%s) + ${1:-10} * 60 ))
  until docker exec "$CONTENEDOR" /opt/oracle/checkDBStatus.sh >/dev/null 2>&1; do
    [ "$(date +%s)" -lt "$limite" ] || error "la base no respondio a tiempo (ver: docker logs $CONTENEDOR)"
    sleep 10
  done
}

# Sigue el log desde el instante p_desde (segundos Unix) hasta que la base
# avisa que esta lista. En la primera creacion muestra cada script que
# ejecuta. Falla si la creacion no termino bien o si pasan p_minutos.
# (El healthcheck no sirve para esto: la base ya responde mientras aun
# corren los scripts de creacion.)
esperar_listo() {
  local desde=$1 limite=$(( $(date +%s) + ${2:-30} * 60 )) vistos=0 log n
  while true; do
    log=$(docker logs --since "$desde" "$CONTENEDOR" 2>&1 || true)
    n=$(echo "$log" | grep -c "running /opt/oracle/scripts/setup/" || true)
    if [ "$n" -gt "$vistos" ]; then
      echo "$log" | grep "running /opt/oracle/scripts/setup/" | tail -n +$((vistos + 1)) | sed 's|.*/setup/|    ejecutando |'
      vistos=$n
    fi
    if echo "$log" | grep -q "DATABASE SETUP WAS NOT SUCCESSFUL"; then
      error "la creacion de la base fallo (ver: docker logs $CONTENEDOR)"
    fi
    echo "$log" | grep -q "DATABASE IS READY TO USE" && break
    [ "$(date +%s)" -lt "$limite" ] || error "la base no estuvo lista a tiempo (ver: docker logs $CONTENEDOR)"
    sleep 10
  done
  ERRORES_LOG=$(echo "$log" | grep -c -E "ORA-|PLS-|SP2-" || true)
}

# Espera a que la aplicacion responda su healthcheck (maximo p_minutos, por defecto 5).
# Si la base se acaba de crear, la app pudo agotar sus reintentos y reiniciarse: se espera igual.
esperar_app() {
  local limite=$(( $(date +%s) + ${1:-5} * 60 )) estado
  while true; do
    estado=$(docker inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{end}}' "$CONTENEDOR_APP" 2>/dev/null || true)
    [ "$estado" = "healthy" ] && return 0
    [ "$(date +%s)" -lt "$limite" ] || error "la aplicacion no respondio a tiempo (ver: docker logs $CONTENEDOR_APP)"
    sleep 5
  done
}

# Ejecuta SQL (por la entrada estandar) como SYSDBA dentro del PDB
sql_pdb() {
  { echo "SET PAGESIZE 0 FEEDBACK OFF HEADING OFF TRIMSPOOL ON TAB OFF LINESIZE 300"
    echo "WHENEVER SQLERROR EXIT SQL.SQLCODE"
    echo "ALTER SESSION SET CONTAINER = FREEPDB1;"
    cat
    echo "EXIT"
  } | docker exec -i "$CONTENEDOR" sqlplus -s / as sysdba
}

# Volumen de datos y la imagen del contenedor (para el respaldo fisico)
volumen_datos() {
  docker inspect -f '{{range .Mounts}}{{if eq .Destination "/opt/oracle/oradata"}}{{.Name}}{{end}}{{end}}' "$CONTENEDOR"
}
imagen_bd() {
  docker inspect -f '{{.Config.Image}}' "$CONTENEDOR"
}

# Conserva los p_n archivos mas recientes que cumplen el patron p_patron
podar() {
  local dir=$1 patron=$2 n=$3
  ls -1t "$dir"/$patron 2>/dev/null | tail -n +$((n + 1)) | while read -r f; do
    rm -f "$f" "$f.sha256" "${f%.dmp}_exp.log"
    msg "retencion: eliminado $(basename "$f")"
  done
}

# Conteo de filas por tabla de un esquema: "TABLA filas" por linea
conteo_tablas() {
  sql_pdb <<EOF
SET SERVEROUTPUT ON
DECLARE
  l_n NUMBER;
BEGIN
  FOR t IN (SELECT table_name FROM dba_tables
             WHERE owner = UPPER('$1') AND table_name NOT LIKE 'MV\_%' ESCAPE '\'
             ORDER BY table_name) LOOP
    EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM "' || UPPER('$1') || '"."' || t.table_name || '"' INTO l_n;
    DBMS_OUTPUT.PUT_LINE(t.table_name || ' ' || l_n);
  END LOOP;
END;
/
EOF
}
