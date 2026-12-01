#!/bin/bash
# ============================================================
# comun.sh
# Variables y funciones compartidas por los scripts de respaldo.
# No se ejecuta solo: lo cargan los demas con "source".
# ============================================================

RAIZ=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
CONTENEDOR=${CONTENEDOR:-oracle-combustible}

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

# Ejecuta SQL (por la entrada estandar) como SYSDBA dentro del PDB
sql_pdb() {
  { echo "SET PAGESIZE 0 FEEDBACK OFF HEADING OFF TRIMSPOOL ON LINESIZE 300"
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
