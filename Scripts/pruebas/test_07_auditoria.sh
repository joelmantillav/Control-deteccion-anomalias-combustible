#!/bin/bash
# ============================================================
# test_07_auditoria.sh
# Pruebas de auditoria (plan: A01 a A06): cada prueba hace una accion con
# la cuenta que corresponde y luego busca su registro en la auditoria
# unificada (UNIFIED_AUDIT_TRAIL) o en la bitacora de la aplicacion.
#   A01 cambio hecho desde la aplicacion: quien, cuando, objeto, operacion
#   A02 bitacora de la aplicacion con valores antes y despues
#   A03 inicios de sesion fallidos
#   A04 los usuarios operativos no pueden borrar ni alterar la auditoria
#   A05 lectura de datos sensibles fuera de la aplicacion
#   A06 actividad administrativa y politicas activas
# Los cambios de prueba se deshacen (ROLLBACK); los registros de auditoria
# quedan, que es justamente lo que se prueba.
# Uso: Scripts/pruebas/ejecutar_pruebas.sh  o  Scripts/pruebas/test_07_auditoria.sh
# Autor: Joel Mantilla
# Fecha: 2026-12-09
# ============================================================
set -uo pipefail
source "$(dirname "$0")/../comun.sh"
contenedor_activo || error "la base no esta en ejecucion (Scripts/iniciar.sh)"
set -a; source "$RAIZ/.env"; set +a

OK=0; FALLO=0
ok()    { printf '%-5sOK     %s\n' "$1" "$2"; OK=$((OK + 1)); }
fallo() { printf '%-5sFALLO  %s -> %s\n' "$1" "$2" "$3"; FALLO=$((FALLO + 1)); }
chequear() { if [[ "$3" =~ $4 ]]; then ok "$1" "$2"; else fallo "$1" "$2" "obtenido: ${3:0:200}"; fi; }

como() {
  { echo "SET PAGESIZE 0 FEEDBACK OFF HEADING OFF LINESIZE 250 TRIMOUT ON SERVEROUTPUT ON"
    echo "CONNECT $1/\"$2\"@//localhost:1521/FREEPDB1"
    cat
    echo "EXIT"
  } | docker exec -i "$CONTENEDOR" sqlplus -s -l /nolog 2>&1 | grep -v '^$'
}
primer() { local c; c=$(grep -oE '(ORA|PLS)-[0-9]{5}' <<<"$1" | head -1 || true); echo "${c:-sin error}"; }
# Marca de tiempo de la base, para buscar solo lo que genera esta prueba
ahora() { sql_pdb <<<"SELECT TO_CHAR(SYSTIMESTAMP, 'YYYY-MM-DD HH24:MI:SS.FF6') FROM dual;" | tr -d ' \n'; }
desde() { echo "event_timestamp >= TO_TIMESTAMP('$1', 'YYYY-MM-DD HH24:MI:SS.FF6')"; }

# ---------- A01 Cambio desde la aplicacion ----------
T0=$(ahora)
r=$(como u_app "$APP_DB_PWD" <<'EOF'
DECLARE l_f NUMBER; l_a NUMBER; BEGIN
  SELECT id_usuario INTO l_f FROM combustible.v_gestion_usuarios WHERE username = 'fiscal01';
  combustible.pkg_sesion.p_iniciar(l_f);
  SELECT MIN(id_alerta) INTO l_a FROM combustible.v_alertas_pendientes;
  combustible.pkg_seguimiento.p_revisar(l_f, l_a, 'CONFIRMADA', 'Prueba de auditoria');
  DBMS_OUTPUT.PUT_LINE('revisada=' || l_a);
END;
/
ROLLBACK;
EOF
)
alerta=$(grep -oE 'revisada=[0-9]+' <<<"$r" | cut -d= -f2)
chequear A01 "u_app revisa una alerta como fiscal01 (y la prueba la deshace)" "${alerta:-}" '^[0-9]+$'
r=$(sql_pdb <<EOF
SELECT dbusername || '|' || client_identifier || '|' || action_name || '|' || object_schema || '.' || object_name
       || '|' || CASE WHEN event_timestamp IS NOT NULL THEN 'con_fecha' END
  FROM unified_audit_trail
 WHERE $(desde "$T0") AND object_name = 'ALERTA' AND action_name = 'UPDATE'
 ORDER BY event_timestamp DESC FETCH FIRST 1 ROWS ONLY;
EOF
)
chequear A01 "la auditoria dice quien (U_APP + usuario fiscal01), que operacion, sobre que objeto y cuando" \
  "$(echo $r)" '^U_APP\|fiscal01\|UPDATE\|COMBUSTIBLE\.ALERTA\|con_fecha$'
r=$(sql_pdb <<<"SELECT estado_revision FROM combustible.alerta WHERE id_alerta = ${alerta:-0};")
chequear A01 "el cambio se deshizo pero su registro de auditoria se conserva" "$(echo $r)" '^PENDIENTE$'

# ---------- A02 Bitacora de la aplicacion (antes y despues) ----------
r=$(sql_pdb <<'EOF'
EXEC DBMS_SESSION.SET_IDENTIFIER('prueba_auditoria')
UPDATE combustible.tanque_estacion SET capacidad = capacidad + 1
 WHERE (id_estacion, id_combustible) IN (SELECT id_estacion, id_combustible FROM combustible.tanque_estacion FETCH FIRST 1 ROWS ONLY);
SELECT tabla || '|' || operacion || '|' || usuario_bd || '|' || usuario_app || '|'
       || CASE WHEN datos_anteriores IS NOT NULL AND datos_nuevos IS NOT NULL AND datos_anteriores <> datos_nuevos
               THEN 'antes_y_despues' END
  FROM combustible.bitacora_operacion
 WHERE id_bitacora = (SELECT MAX(id_bitacora) FROM combustible.bitacora_operacion);
ROLLBACK;
EXEC DBMS_SESSION.CLEAR_IDENTIFIER
EOF
)
chequear A02 "la bitacora guarda tabla, operacion, usuario de base, usuario de la aplicacion y valores antes/despues" \
  "$(echo $r)" '^TANQUE_ESTACION\|UPDATE\|SYS\|prueba_auditoria\|antes_y_despues$'

# ---------- A03 Inicio de sesion fallido ----------
T0=$(ahora)
como u_analista "ClaveEquivocada2026" <<<"SELECT 1 FROM dual;" >/dev/null
como u_analista "$ANALISTA_PWD" <<<"SELECT 1 FROM dual;" >/dev/null   # reinicia el contador de fallos
r=$(sql_pdb <<EOF
SELECT COUNT(*) FROM unified_audit_trail
 WHERE $(desde "$T0") AND action_name = 'LOGON' AND dbusername = 'U_ANALISTA' AND return_code = 1017;
EOF
)
chequear A03 "el inicio de sesion fallido de u_analista queda auditado (ORA-01017)" "$(echo $r)" '^[1-9][0-9]*$'
r=$(sql_pdb <<EOF
SELECT COUNT(*) FROM unified_audit_trail
 WHERE $(desde "$T0") AND action_name = 'LOGON' AND dbusername = 'U_ANALISTA' AND return_code = 0;
EOF
)
chequear A03 "el inicio de sesion correcto tambien queda auditado" "$(echo $r)" '^[1-9][0-9]*$'

# ---------- A04 La auditoria no se puede borrar ni alterar ----------
# Rechazos validos: sin privilegio (01031; en 23ai tambien 41900 "missing DELETE privilege"), objeto no visible
# (00942), vista no modificable (01752), tabla de auditoria protegida (46385) o paquete no ejecutable (PLS-00201)
ERRORES='^(ORA-(00942|01031|41900|01752|46385|46000|06550)|PLS-00201)$'
r=$(como u_app "$APP_DB_PWD" <<<"DELETE FROM unified_audit_trail;")
chequear A04 "u_app no puede borrar la auditoria" "$(primer "$r")" "$ERRORES"
r=$(como u_analista "$ANALISTA_PWD" <<<"DELETE FROM audsys.aud\$unified;")
chequear A04 "u_analista no puede borrar la tabla interna de auditoria" "$(primer "$r")" "$ERRORES"
r=$(como u_auditor "$AUDITOR_PWD" <<<"DELETE FROM unified_audit_trail WHERE ROWNUM = 1;")
chequear A04 "u_auditor lee la auditoria pero no puede borrarla" "$(primer "$r")" "$ERRORES"
r=$(como u_auditor "$AUDITOR_PWD" <<<"NOAUDIT POLICY pol_dml_criticas;")
chequear A04 "u_auditor no puede desactivar una politica de auditoria" "$(primer "$r")" "$ERRORES"
r=$(como u_auditor "$AUDITOR_PWD" <<'EOF'
BEGIN DBMS_AUDIT_MGMT.CLEAN_AUDIT_TRAIL(audit_trail_type => DBMS_AUDIT_MGMT.AUDIT_TRAIL_UNIFIED, use_last_arch_timestamp => FALSE); END;
/
EOF
)
chequear A04 "u_auditor no puede purgar la auditoria" "$(primer "$r")" "$ERRORES"
r=$(como u_auditor "$AUDITOR_PWD" <<<"DELETE FROM combustible.bitacora_operacion WHERE ROWNUM = 1;")
chequear A04 "u_auditor no puede borrar la bitacora de operaciones" "$(primer "$r")" "$ERRORES"
r=$( { echo "WHENEVER SQLERROR CONTINUE"; echo "DELETE FROM combustible.bitacora_operacion WHERE ROWNUM = 1;"; echo "ROLLBACK;"; } | sql_pdb 2>&1)
chequear A04 "ni siquiera SYS puede borrar la bitacora de operaciones (trigger, -20112)" "$(primer "$r")" '^ORA-20112$'

# ---------- A05 Lectura de datos sensibles fuera de la aplicacion ----------
T0=$(ahora)
como u_fiscalizador "$DEMO_PWD" <<<"SELECT COUNT(*) FROM combustible.v_beneficio_vigente;" >/dev/null
r=$(sql_pdb <<EOF
SELECT COUNT(*) FROM unified_audit_trail
 WHERE $(desde "$T0") AND dbusername = 'U_FISCALIZADOR' AND action_name = 'SELECT'
   AND object_name = 'V_BENEFICIO_VIGENTE' AND unified_audit_policies LIKE '%POL_DATOS_SENSIBLES%';
EOF
)
chequear A05 "la lectura de una vista con datos personales por u_fiscalizador queda auditada" "$(echo $r)" '^[1-9][0-9]*$'

# ---------- A06 Actividad administrativa y politicas activas ----------
T0=$(ahora)
como u_dba "$DBA_PWD" <<'EOF' >/dev/null
CREATE USER u_tst_auditoria NO AUTHENTICATION;
DROP USER u_tst_auditoria;
EOF
r=$(sql_pdb <<EOF
SELECT LISTAGG(DISTINCT action_name, ',') WITHIN GROUP (ORDER BY action_name) FROM unified_audit_trail
 WHERE $(desde "$T0") AND dbusername = 'U_DBA' AND action_name IN ('CREATE USER', 'DROP USER');
EOF
)
chequear A06 "u_dba crea y borra una cuenta: ambas acciones quedan auditadas" "$(echo $r)" '^CREATE USER,DROP USER$'
r=$(sql_pdb <<'EOF'
SELECT LISTAGG(DISTINCT policy_name, ',') WITHIN GROUP (ORDER BY policy_name) FROM audit_unified_enabled_policies
 WHERE policy_name IN ('POL_SESIONES', 'POL_DML_CRITICAS', 'POL_DATOS_SENSIBLES', 'POL_ACTIVIDAD_ADMIN',
                       'ORA_ACCOUNT_MGMT', 'ORA_CIS_RECOMMENDATIONS', 'ORA_LOGIN_LOGOUT');
EOF
)
chequear A06 "las 7 politicas de auditoria estan activas" "$(echo $r)" \
  '^ORA_ACCOUNT_MGMT,ORA_CIS_RECOMMENDATIONS,ORA_LOGIN_LOGOUT,POL_ACTIVIDAD_ADMIN,POL_DATOS_SENSIBLES,POL_DML_CRITICAS,POL_SESIONES$'
r=$(sql_pdb <<<"SELECT value FROM v\$option WHERE parameter = 'Unified Auditing';")
chequear A06 "la base usa auditoria unificada pura" "$(echo $r)" '^TRUE$'

echo "RESUMEN test_07_auditoria: $OK OK, $FALLO FALLO"
