#!/bin/bash
# ============================================================
# test_06_seguridad.sh
# Pruebas de seguridad (plan: S01 a S08), conectandose por la red del
# contenedor con cada cuenta real y su clave del .env: lo permitido debe
# funcionar y lo prohibido debe fallar con el error de Oracle esperado.
#   S01 gestion de usuarios        S05 acceso a objetos por rol
#   S02 privilegio minimo (u_app)  S06 acceso por fila (VPD)
#   S03 autenticacion y perfiles   S07 proteccion de datos
#   S04 separacion admin/operativo S08 red: puertos y cifrado
# No modifica datos (lo que crea para probar, lo borra o lo deshace).
# Uso: Scripts/pruebas/ejecutar_pruebas.sh  o  Scripts/pruebas/test_06_seguridad.sh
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
# chequear ID "descripcion" "obtenido" "esperado(regex)"
chequear() { if [[ "$3" =~ $4 ]]; then ok "$1" "$2"; else fallo "$1" "$2" "obtenido: ${3:0:150}"; fi; }

# Ejecuta SQL (entrada estandar) conectado como una cuenta por el listener.
# La clave viaja por la entrada estandar, no en la linea de comandos.
como() {
  { echo "SET PAGESIZE 0 FEEDBACK OFF HEADING OFF LINESIZE 250 TRIMOUT ON"
    echo "CONNECT $1/\"$2\"@//localhost:1521/FREEPDB1"
    cat
    echo "EXIT"
  } | docker exec -i "$CONTENEDOR" sqlplus -s -l /nolog 2>&1 | grep -v '^$'
}
# Primer codigo ORA-/PLS- de la salida, o "sin error"
codigo() { grep -oE '(ORA|PLS)-[0-9]{5}' <<<"$1" | head -1 || true; }
primer() { local c; c=$(codigo "$1"); echo "${c:-sin error}"; }

# ---------- S01 Gestion de usuarios ----------
r=$(sql_pdb <<'EOF'
SELECT COUNT(*) FROM dba_users
 WHERE username IN ('U_DBA','U_APP','U_ESTACION','U_FISCALIZADOR','U_ANALISTA','U_AUDITOR','U_MONITOR','U_BACKUP')
   AND account_status = 'OPEN';
EOF
)
chequear S01 "las 8 cuentas del proyecto existen y estan abiertas" "$(echo $r)" '^8$'
r=$(sql_pdb <<<"SELECT authentication_type FROM dba_users WHERE username = 'COMBUSTIBLE';")
chequear S01 "la cuenta duenia del esquema no tiene autenticacion (NONE)" "$(echo $r)" '^NONE$'
r=$(como combustible "$COMBUSTIBLE_PWD" <<<"SELECT 1 FROM dual;")
chequear S01 "la cuenta duenia no puede iniciar sesion ni con su clave original (ORA-01017)" "$(primer "$r")" '^ORA-01017$'

# ---------- S02 Privilegio minimo de la cuenta de la aplicacion ----------
r=$(sql_pdb <<'EOF'
SELECT (SELECT COUNT(*) FROM dba_tab_privs WHERE grantee = 'U_APP')
     + (SELECT COUNT(*) FROM dba_sys_privs WHERE grantee = 'U_APP' AND privilege <> 'CREATE SESSION') FROM dual;
EOF
)
chequear S02 "u_app no tiene privilegios directos (todo le llega por rol_app)" "$(echo $r)" '^0$'
r=$(sql_pdb <<'EOF'
SELECT COUNT(*) FROM dba_tab_privs p JOIN dba_objects o ON o.owner = p.owner AND o.object_name = p.table_name
 WHERE p.grantee = 'ROL_APP' AND o.object_type = 'TABLE'
   -- una vista materializada tambien figura como TABLE (guarda sus filas): no cuenta
   AND NOT EXISTS (SELECT 1 FROM dba_mviews m WHERE m.owner = o.owner AND m.mview_name = o.object_name);
EOF
)
chequear S02 "rol_app no tiene ningun permiso sobre tablas (solo vistas y paquetes)" "$(echo $r)" '^0$'
r=$(como u_app "$APP_DB_PWD" <<<"SELECT COUNT(*) FROM combustible.transaccion;")
chequear S02 "u_app no puede leer una tabla directamente" "$(primer "$r")" '^ORA-(00942|01031)$'
r=$(como u_app "$APP_DB_PWD" <<<"INSERT INTO combustible.estacion (id_municipio, nombre, nit, latitud, longitud) VALUES (1, 'x', 'x', 0, 0);")
chequear S02 "u_app no puede insertar directamente en una tabla" "$(primer "$r")" '^ORA-(00942|01031)$'
r=$(como u_app "$APP_DB_PWD" <<<"SELECT COUNT(*) FROM combustible.v_ind_autonomia;")
chequear S02 "u_app si lee las vistas" "$(echo $r)" '^[0-9]+$'

# ---------- S03 Autenticacion: perfiles y politica de claves ----------
r=$(sql_pdb <<'EOF'
SELECT LISTAGG(resource_name || '=' || limit, ' ') WITHIN GROUP (ORDER BY resource_name) FROM dba_profiles
 WHERE profile = 'PROF_PERSONAS'
   AND resource_name IN ('FAILED_LOGIN_ATTEMPTS', 'PASSWORD_LIFE_TIME', 'PASSWORD_VERIFY_FUNCTION');
EOF
)
chequear S03 "prof_personas: 5 intentos, vence a los 90 dias, verificacion STIG" "$(echo $r)" \
  'FAILED_LOGIN_ATTEMPTS=5 PASSWORD_LIFE_TIME=90 PASSWORD_VERIFY_FUNCTION=ORA12C_STIG_VERIFY_FUNCTION'
r=$(sql_pdb <<'EOF'
SELECT LISTAGG(username || '=' || profile, ' ') WITHIN GROUP (ORDER BY username) FROM dba_users
 WHERE username IN ('U_DBA', 'U_APP');
EOF
)
chequear S03 "personas con prof_personas y servicios con prof_servicio" "$(echo $r)" '^U_APP=PROF_SERVICIO U_DBA=PROF_PERSONAS$'
r=$( { echo "WHENEVER SQLERROR CONTINUE"; echo 'CREATE USER u_tst_clave IDENTIFIED BY "clave123" PROFILE prof_personas;'; } | sql_pdb 2>&1)
chequear S03 "una clave debil se rechaza al crear una cuenta" "$(primer "$r")" '^ORA-(28003|20000|28219)$'
sql_pdb >/dev/null 2>&1 <<<"DROP USER u_tst_clave;" || true

# ---------- S04 Separacion entre administracion y operacion ----------
r=$(como u_dba "$DBA_PWD" <<'EOF'
CREATE USER u_tst_separacion NO AUTHENTICATION;
SELECT 'creado' FROM dba_users WHERE username = 'U_TST_SEPARACION';
DROP USER u_tst_separacion;
EOF
)
chequear S04 "u_dba administra cuentas (crea y borra un usuario)" "$(echo $r)" 'creado'
r=$(como u_dba "$DBA_PWD" <<<"SELECT COUNT(*) FROM combustible.transaccion;")
chequear S04 "u_dba no lee los datos de las operaciones" "$(primer "$r")" '^ORA-(00942|01031)$'
r=$(como u_app "$APP_DB_PWD" <<<"CREATE USER u_tst_intruso NO AUTHENTICATION;")
chequear S04 "u_app no puede crear usuarios" "$(primer "$r")" '^ORA-01031$'
r=$(como u_analista "$ANALISTA_PWD" <<<"ALTER USER u_app ACCOUNT LOCK;")
chequear S04 "u_analista no puede modificar cuentas" "$(primer "$r")" '^ORA-01031$'

# ---------- S05 Acceso a objetos segun el rol ----------
r=$(como u_analista "$ANALISTA_PWD" <<<"SELECT COUNT(*) FROM combustible.v_ind_anomalias_regla;")
chequear S05 "u_analista lee las vistas agregadas de los indicadores" "$(echo $r)" '^[0-9]+$'
r=$(como u_analista "$ANALISTA_PWD" <<<"SELECT COUNT(*) FROM combustible.v_historial_carga;")
chequear S05 "u_analista no lee vistas con datos personales (historial)" "$(primer "$r")" '^ORA-(00942|01031)$'
r=$(como u_app "$APP_DB_PWD" <<<"EXEC combustible.pkg_usuarios.p_desbloquear(1)")
chequear S05 "u_app no ejecuta pkg_usuarios (gestiona cuentas solo por pkg_gestion)" "$(primer "$r")" '^(PLS-00201|ORA-06550)$'
r=$(como u_app "$APP_DB_PWD" <<<"EXEC combustible.pkg_reglas.p_crear_version_regla('EXCESO_VOLUMEN', NULL, NULL, NULL, NULL, NULL, NULL, 1, NULL, 'BAJA', SYSDATE + 1)")
chequear S05 "u_app no ejecuta pkg_reglas (cambia reglas solo por pkg_parametros)" "$(primer "$r")" '^(PLS-00201|ORA-06550)$'
r=$(como u_app "$APP_DB_PWD" <<<"SELECT 'ADMIN=' || MIN(id_usuario) FROM combustible.v_gestion_usuarios WHERE rol = 'ADMIN' AND estado = 'ACTIVO';")
admin=$(grep -oE 'ADMIN=[0-9]+' <<<"$r" | cut -d= -f2)
r=$(como u_app "$APP_DB_PWD" <<<"EXEC combustible.pkg_parametros.p_cerrar_regla(${admin:-0}, 1, NULL)")
chequear S05 "u_app sin la sesion del administrador no cambia reglas en su nombre" "$(primer "$r")" '^ORA-20019$'
r=$(como u_fiscalizador "$DEMO_PWD" <<<"SELECT COUNT(*) FROM combustible.v_gestion_usuarios;")
chequear S05 "u_fiscalizador no lee las vistas de administracion" "$(primer "$r")" '^ORA-(00942|01031)$'
r=$(como u_auditor "$AUDITOR_PWD" <<<"SELECT COUNT(*) FROM unified_audit_trail WHERE ROWNUM <= 5;")
chequear S05 "u_auditor lee la auditoria" "$(echo $r)" '^[0-9]+$'

# ---------- S06 Acceso por fila (VPD) ----------
r=$(como u_app "$APP_DB_PWD" <<'EOF'
SELECT 'sin_usuario=' || COUNT(*) FROM combustible.v_historial_carga;
DECLARE l_op NUMBER; BEGIN
  SELECT id_usuario INTO l_op FROM combustible.v_gestion_usuarios WHERE username = 'operador01';
  combustible.pkg_sesion.p_iniciar(l_op);
END;
/
SELECT 'estaciones_operador=' || COUNT(DISTINCT id_estacion) FROM combustible.v_historial_carga;
DECLARE l_ad NUMBER; BEGIN
  SELECT id_usuario INTO l_ad FROM combustible.v_gestion_usuarios WHERE username = 'admin';
  combustible.pkg_sesion.p_iniciar(l_ad);
END;
/
SELECT 'estaciones_admin=' || COUNT(DISTINCT id_estacion) FROM combustible.v_historial_carga;
EOF
)
chequear S06 "u_app sin usuario de la aplicacion no ve operaciones" "$(echo $r)" 'sin_usuario=0 '
chequear S06 "con un OPERADOR solo ve su estacion" "$(echo $r)" 'estaciones_operador=1 '
chequear S06 "con el ADMIN ve todas las estaciones" "$(echo $r)" 'estaciones_admin=(2[0-9]|[3-9][0-9])$'

# ---------- S07 Proteccion de datos ----------
consulta="SELECT nro_documento FROM combustible.v_beneficio_vigente ORDER BY id_persona FETCH FIRST 1 ROWS ONLY;"
r=$(como u_fiscalizador "$DEMO_PWD" <<<"$consulta")
chequear S07 "el fiscalizador ve el documento enmascarado (Data Redaction)" "$(echo $r)" '^\*+[0-9A-Za-z]{3}$'
r2=$(sql_pdb <<<"$consulta")
chequear S07 "la vista guarda el documento completo (solo se enmascara al mostrarlo)" "$(echo $r2)" '^[0-9A-Za-z-]{5,}$'
r=$(como u_app "$APP_DB_PWD" <<<"SELECT password_hash FROM combustible.usuario_app WHERE ROWNUM = 1;")
chequear S07 "u_app no lee los hash de las claves" "$(primer "$r")" '^ORA-(00942|01031)$'
r=$(como u_fiscalizador "$DEMO_PWD" <<<"SELECT COUNT(*) FROM combustible.huella_digital;")
chequear S07 "nadie fuera del duenio lee las huellas digitales" "$(primer "$r")" '^ORA-(00942|01031)$'

# ---------- S08 Red: puertos y cifrado ----------
puertos=$(docker port "$CONTENEDOR" 2>/dev/null | tr '\n' ' ')
chequear S08 "Oracle (1521) publicado solo en 127.0.0.1" "$puertos" '^1521/tcp -> 127\.0\.0\.1:1521 *$'
puertos=$(docker port "$CONTENEDOR_APP" 2>/dev/null | tr '\n' ' ')
chequear S08 "la aplicacion (3000) publicada solo en 127.0.0.1" "$puertos" '^3000/tcp -> 127\.0\.0\.1:3000 *$'
# Una sesion de u_monitor por la red queda abierta 6 s mientras SYS mira su cifrado
como u_monitor "$MONITOR_PWD" <<<"EXEC DBMS_SESSION.SLEEP(6)" >/dev/null &
sleep 3
r=$(sql_pdb <<'EOF'
SELECT LISTAGG(DISTINCT CASE WHEN i.network_service_banner LIKE '%AES256%' THEN 'AES256'
                             WHEN i.network_service_banner LIKE '%SHA256%' THEN 'SHA256' END, ' ')
       WITHIN GROUP (ORDER BY 1)
  FROM v$session s JOIN v$session_connect_info i ON i.sid = s.sid AND i.serial# = s.serial#
 WHERE s.username = 'U_MONITOR';
EOF
)
wait
chequear S08 "una sesion por la red viaja cifrada (AES256) y con integridad (SHA256)" "$(echo $r)" 'AES256 SHA256'

echo "RESUMEN test_06_seguridad: $OK OK, $FALLO FALLO"
