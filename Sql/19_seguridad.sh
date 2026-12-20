#!/bin/bash
# ============================================================
# 19_seguridad.sh
# Seguridad de la base: perfiles, roles por funcion, cuentas con
# privilegios minimos, duenio sin inicio de sesion, proteccion de datos
# sensibles, cifrado de red, tareas programadas, claves iniciales de
# las cuentas demo de la aplicacion y cierre (recompilar el esquema y
# refrescar las vistas materializadas).
# Autor: Joel Mantilla (base de respaldo y rol_app: Paul Choconi)
# Fecha: 2026-12-09
#
# Es .sh (y no .sql) para leer las contrasenias desde variables de
# entorno (archivo .env, que NO se sube a git).
# Va al final (despues de todos los objetos del esquema) porque concentra
# TODOS los permisos del proyecto: ningun otro script hace GRANT. Asi la
# matriz de seguridad se revisa en un solo lugar.
# El contenedor lo ejecuta con "source", como usuario oracle, la primera
# vez (volumen vacio). Es re-ejecutable: crea lo que falte, ajusta lo que
# exista y sincroniza las claves con el .env.
#   docker exec -i oracle-combustible bash /opt/oracle/scripts/setup/19_seguridad.sh
# Re-ejecutarlo despues de crear vistas o paquetes nuevos.
#
# Cuentas (una por funcion; ninguna es SYS ni el duenio):
#   u_dba           rol_administrador      personas  cuentas, perfiles y espacio; NO lee datos
#   u_estacion      rol_operador_estacion  servicio  registra operaciones (pkg_transacciones)
#   u_fiscalizador  rol_fiscalizador       personas  lee vistas de control (documento enmascarado)
#   u_analista      rol_analista           personas  lee solo vistas agregadas (sin datos personales)
#   u_auditor       rol_auditor            personas  lee la auditoria y las bitacoras
#   u_monitor       rol_monitor            servicio  lee vistas de rendimiento (V$)
#   u_backup        rol_backup             servicio  exporta con Data Pump
#   u_app           rol_app                servicio  aplicacion: vistas + 7 paquetes de la app
#   combustible     (duenio)               sin inicio de sesion (NO AUTHENTICATION)
# ============================================================

for v in DBA_PWD APP_DB_PWD ANALISTA_PWD AUDITOR_PWD MONITOR_PWD BACKUP_PWD DEMO_PWD ADMIN_APP_PWD; do
  if [ -z "${!v:-}" ]; then
    echo "[ERROR] 19_seguridad.sh: falta la variable $v (ver .env.example)"
    return 1 2>/dev/null || exit 1
  fi
done

# ------------------------------------------------------------
# Cifrado de red (Oracle Native Network Encryption).
# sqlnet.ora vive en el volumen (dbconfig), asi que persiste.
# REQUESTED: cifra con AES256 y verifica integridad con SHA256 a todo
# cliente que lo soporte (SQL*Plus, SQL Developer, Data Pump). El driver
# de la aplicacion (node-oracledb en modo thin) no soporta este cifrado:
# con REQUIRED no podria conectarse. Su trafico no sale de la red interna
# de Docker y el acceso remoto de administracion va por tunel SSH.
# ------------------------------------------------------------
SQLNET="$(readlink -f "$ORACLE_HOME/network/admin/sqlnet.ora")"
if [ -f "$SQLNET" ]; then
  sed -i '/^SQLNET\.ENCRYPTION_/d; /^SQLNET\.CRYPTO_CHECKSUM_/d; /^# Cifrado de red (19_seguridad.sh)/d' "$SQLNET"
  cat >> "$SQLNET" <<'NET'
# Cifrado de red (19_seguridad.sh)
SQLNET.ENCRYPTION_SERVER = REQUESTED
SQLNET.ENCRYPTION_TYPES_SERVER = (AES256)
SQLNET.CRYPTO_CHECKSUM_SERVER = REQUESTED
SQLNET.CRYPTO_CHECKSUM_TYPES_SERVER = (SHA256)
NET
  echo "Cifrado de red configurado en $SQLNET"
else
  echo "[ERROR] 19_seguridad.sh: no existe $SQLNET"
  return 1 2>/dev/null || exit 1
fi

# ------------------------------------------------------------
# Listener en todas las interfaces del contenedor.
# listener.ora tambien vive en el volumen y la imagen lo genera con el
# nombre del contenedor que creo la base. Si el contenedor se recrea
# (docker compose down / up, cambio de imagen, nueva VM) su nombre cambia y
# el listener deja de aceptar conexiones por la red: la aplicacion y los
# clientes ya no entran. Con 0.0.0.0 escucha sin depender del nombre.
# No expone nada: fuera del contenedor el 1521 solo se publica en
# 127.0.0.1 (docker-compose.yml) y la nube no abre ese puerto.
# ------------------------------------------------------------
LISTENER="$(readlink -f "$ORACLE_HOME/network/admin/listener.ora")"
if [ -f "$LISTENER" ]; then
  sed -i -E 's/\(HOST = [^)]*\)\(PORT = 1521\)/(HOST = 0.0.0.0)(PORT = 1521)/' "$LISTENER"
  # Reinicio completo (si la direccion no servia, el listener ni siquiera arranco)
  "$ORACLE_HOME"/bin/lsnrctl stop >/dev/null 2>&1 || true
  "$ORACLE_HOME"/bin/lsnrctl start >/dev/null
  echo "ALTER SYSTEM REGISTER;" | "$ORACLE_HOME"/bin/sqlplus -s / as sysdba >/dev/null
  for i in $(seq 1 30); do
    "$ORACLE_HOME"/bin/lsnrctl services 2>/dev/null | grep -qi 'freepdb1' && break
    sleep 2
  done
  echo "Listener escuchando en 0.0.0.0:1521 ($LISTENER)"
else
  echo "[ERROR] 19_seguridad.sh: no existe $LISTENER"
  return 1 2>/dev/null || exit 1
fi

"$ORACLE_HOME"/bin/sqlplus -s / as sysdba <<EOF
WHENEVER SQLERROR EXIT SQL.SQLCODE
SET DEFINE OFF
SET FEEDBACK OFF
ALTER SESSION SET CONTAINER = FREEPDB1;
SET SERVEROUTPUT ON

-- ------------------------------------------------------------
-- 1. Perfiles
-- prof_personas: cuentas que usa una persona. Bloqueo de 1 hora tras 5
--   intentos fallidos, clave que vence a los 90 dias (7 de gracia), sin
--   reutilizar las 5 ultimas ni durante un anio, verificada con la
--   funcion STIG de Oracle (15+ caracteres con mayuscula, minuscula,
--   numero y simbolo), 3 sesiones a la vez, 30 min de inactividad y
--   bloqueo de la cuenta si no se usa en 120 dias.
-- prof_servicio: cuentas de servicio (aplicacion, respaldo, monitoreo,
--   estacion). La clave no expira (una expiracion detendria el servicio;
--   la rotacion es manual), pero se bloquea por intentos fallidos, no se
--   reutiliza y debe cumplir la funcion de verificacion de Oracle.
-- CREATE PROFILE no admite IF NOT EXISTS: se crea o se ajusta.
-- ------------------------------------------------------------
DECLARE
  PROCEDURE perfil(p_nombre IN VARCHAR2, p_limites IN VARCHAR2) IS
    l_n NUMBER;
  BEGIN
    SELECT COUNT(*) INTO l_n FROM dba_profiles WHERE profile = UPPER(p_nombre);
    IF l_n = 0 THEN
      EXECUTE IMMEDIATE 'CREATE PROFILE ' || p_nombre || ' LIMIT ' || p_limites;
      DBMS_OUTPUT.PUT_LINE('Perfil ' || p_nombre || ' creado');
    ELSE
      EXECUTE IMMEDIATE 'ALTER PROFILE ' || p_nombre || ' LIMIT ' || p_limites;
      DBMS_OUTPUT.PUT_LINE('Perfil ' || p_nombre || ' actualizado');
    END IF;
  END perfil;
BEGIN
  perfil('prof_personas',
         'FAILED_LOGIN_ATTEMPTS 5 PASSWORD_LOCK_TIME 1/24'
         || ' PASSWORD_LIFE_TIME 90 PASSWORD_GRACE_TIME 7'
         || ' PASSWORD_REUSE_TIME 365 PASSWORD_REUSE_MAX 5'
         || ' PASSWORD_VERIFY_FUNCTION ORA12C_STIG_VERIFY_FUNCTION'
         || ' SESSIONS_PER_USER 3 IDLE_TIME 30 INACTIVE_ACCOUNT_TIME 120');
  perfil('prof_servicio',
         'FAILED_LOGIN_ATTEMPTS 10 PASSWORD_LOCK_TIME 1/24'
         || ' PASSWORD_LIFE_TIME UNLIMITED'
         || ' PASSWORD_REUSE_TIME 365 PASSWORD_REUSE_MAX 5'
         || ' PASSWORD_VERIFY_FUNCTION ORA12C_VERIFY_FUNCTION');
END;
/

-- ------------------------------------------------------------
-- 1b. Sesion de la aplicacion: contexto ctx_combustible y pkg_sesion.
-- La aplicacion comparte conexiones (pool) con la cuenta u_app; antes de
-- cada pedido llama a pkg_sesion.p_iniciar(id de su usuario) y al
-- terminar a pkg_sesion.p_terminar. p_iniciar lee el rol y la estacion
-- de usuario_app (la aplicacion no puede inventarlos) y los guarda en el
-- contexto, que solo este paquete puede escribir. El control de acceso
-- por fila (seccion 5b) y la auditoria (CLIENT_IDENTIFIER) los usan.
-- ------------------------------------------------------------
CREATE OR REPLACE CONTEXT ctx_combustible USING combustible.pkg_sesion;

CREATE OR REPLACE PACKAGE combustible.pkg_sesion AS
  -- Fija el usuario de la aplicacion en la sesion (rol, estacion y
  -- CLIENT_IDENTIFIER). -20013 si no existe o no esta ACTIVO.
  PROCEDURE p_iniciar(p_id_usuario IN NUMBER);
  -- Limpia el contexto y el CLIENT_IDENTIFIER (al devolver la conexion al pool).
  PROCEDURE p_terminar;
  -- Funcion de la politica VPD: predicado segun quien consulta.
  FUNCTION f_filtro_estacion(p_esquema IN VARCHAR2, p_objeto IN VARCHAR2) RETURN VARCHAR2;
END pkg_sesion;
/
SHOW ERRORS

CREATE OR REPLACE PACKAGE BODY combustible.pkg_sesion AS

  c_ctx CONSTANT VARCHAR2(30) := 'CTX_COMBUSTIBLE';

  -- El identificador para la auditoria (CLIENT_IDENTIFIER y modulo) lo fija y
  -- lo limpia pkg_usuarios, igual que en los paquetes de escritura: un solo
  -- lugar decide como se identifica al usuario de la aplicacion.
  PROCEDURE p_terminar IS
  BEGIN
    DBMS_SESSION.CLEAR_ALL_CONTEXT(c_ctx);
    pkg_usuarios.p_limpiar_contexto;
  END p_terminar;

  PROCEDURE p_iniciar(p_id_usuario IN NUMBER) IS
    l_rol      usuario_app.rol%TYPE;
    l_estacion usuario_app.id_estacion%TYPE;
  BEGIN
    p_terminar;   -- nunca heredar el usuario anterior de la conexion
    SELECT rol, id_estacion
      INTO l_rol, l_estacion
      FROM usuario_app
     WHERE id_usuario = p_id_usuario AND estado = 'ACTIVO';
    DBMS_SESSION.SET_CONTEXT(c_ctx, 'ID_USUARIO', TO_CHAR(p_id_usuario));
    DBMS_SESSION.SET_CONTEXT(c_ctx, 'ROL', l_rol);
    DBMS_SESSION.SET_CONTEXT(c_ctx, 'ID_ESTACION', TO_CHAR(l_estacion));
    pkg_usuarios.p_fijar_contexto(p_id_usuario);
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(-20013, 'Usuario de la aplicacion inexistente o no activo: ' || p_id_usuario);
  END p_iniciar;

  -- Solo se filtra lo que la aplicacion (u_app) lee por las vistas. No se
  -- filtra:
  --   * dentro de los paquetes y tareas del duenio (POLICY_INVOKER =
  --     COMBUSTIBLE): la deteccion debe ver el historial de todas las
  --     estaciones aunque la carga la registre un operador;
  --   * a las demas cuentas: sus roles ya limitan que vistas leen.
  -- Para u_app: sin usuario fijado no ve filas (falla cerrado); OPERADOR
  -- solo ve su estacion; ADMIN, FISCALIZADOR y ANALISTA ven todo (que el
  -- analista solo vea agregados lo controla la aplicacion).
  FUNCTION f_filtro_estacion(p_esquema IN VARCHAR2, p_objeto IN VARCHAR2) RETURN VARCHAR2 IS
    c_estacion CONSTANT VARCHAR2(60) := 'SYS_CONTEXT(''CTX_COMBUSTIBLE'', ''ID_ESTACION'')';
    l_rol VARCHAR2(30) := SYS_CONTEXT(c_ctx, 'ROL');
  BEGIN
    IF SYS_CONTEXT('USERENV', 'POLICY_INVOKER') = 'COMBUSTIBLE'
       OR SYS_CONTEXT('USERENV', 'SESSION_USER') <> 'U_APP' THEN
      RETURN NULL;
    ELSIF l_rol IS NULL THEN
      RETURN '1 = 0';
    ELSIF l_rol <> 'OPERADOR' THEN
      RETURN NULL;
    END IF;

    CASE p_objeto
      WHEN 'TRANSACCION' THEN
        RETURN 'id_surtidor IN (SELECT s.id_surtidor FROM combustible.surtidor s WHERE s.id_estacion = '
               || c_estacion || ')';
      WHEN 'ALERTA' THEN
        RETURN 'id_estacion = ' || c_estacion
               || ' OR id_transaccion IN (SELECT t.id_transaccion FROM combustible.transaccion t)';
      WHEN 'MV_CONSUMO_VEHICULO_MES' THEN
        RETURN '1 = 0';   -- consumo por vehiculo de todo el pais: no es de una estacion
      ELSE
        RETURN 'id_estacion = ' || c_estacion;   -- tablas con id_estacion
    END CASE;
  END f_filtro_estacion;

END pkg_sesion;
/
SHOW ERRORS

-- ------------------------------------------------------------
-- 2. Roles por funcion
-- Ningun rol recibe INSERT, UPDATE ni DELETE sobre tablas: la escritura
-- pasa siempre por paquetes (definer rights) que validan reglas.
-- ------------------------------------------------------------
CREATE ROLE IF NOT EXISTS rol_administrador;
CREATE ROLE IF NOT EXISTS rol_operador_estacion;
CREATE ROLE IF NOT EXISTS rol_fiscalizador;
CREATE ROLE IF NOT EXISTS rol_analista;
CREATE ROLE IF NOT EXISTS rol_auditor;
CREATE ROLE IF NOT EXISTS rol_monitor;
CREATE ROLE IF NOT EXISTS rol_backup;
CREATE ROLE IF NOT EXISTS rol_app;

-- Todos inician sesion
GRANT CREATE SESSION TO rol_administrador, rol_operador_estacion, rol_fiscalizador,
                        rol_analista, rol_auditor, rol_monitor, rol_backup, rol_app;

-- Administrador operativo (separado de SYS y del duenio): administra
-- cuentas, perfiles y espacio, y lee el diccionario. No recibe SELECT ANY
-- TABLE (no lee los datos del negocio), ni AUDIT_ADMIN (no toca la
-- auditoria), ni GRANT ANY (los permisos solo se cambian en este script).
GRANT CREATE USER, ALTER USER, DROP USER, CREATE PROFILE, ALTER PROFILE,
      CREATE TABLESPACE, ALTER TABLESPACE TO rol_administrador;
GRANT SELECT_CATALOG_ROLE TO rol_administrador;

-- Respaldo: exportar un esquema ajeno exige DATAPUMP_EXP_FULL_DATABASE
-- (Oracle no ofrece un privilegio menor). Solo EXPORTA: no recibe
-- DATAPUMP_IMP_FULL_DATABASE; restaurar lo hace un administrador
-- (separacion de funciones). Solo escribe en dir_backup.
GRANT DATAPUMP_EXP_FULL_DATABASE TO rol_backup;
GRANT READ, WRITE ON DIRECTORY dir_backup TO rol_backup;
-- El respaldo debe exportar TODAS las filas: sin esta exencion Data Pump avisa
-- ORA-39181 (datos posiblemente parciales) en cada tabla con politica por
-- fila. No amplia lo que el rol ya puede leer (DATAPUMP_EXP_FULL_DATABASE
-- exporta la base completa); es la unica cuenta exenta.
GRANT EXEMPT ACCESS POLICY TO rol_backup;

-- Auditor: lee la auditoria unificada (AUDIT_VIEWER, no puede purgarla ni
-- cambiar politicas) y las dos bitacoras de la aplicacion. Son los unicos
-- permisos directos sobre tablas del proyecto, y solo de lectura.
GRANT AUDIT_VIEWER TO rol_auditor;
GRANT SELECT ON combustible.bitacora_operacion  TO rol_auditor;
GRANT SELECT ON combustible.bitacora_acceso_app TO rol_auditor;

-- Monitor: solo las vistas de rendimiento que usan los scripts de
-- monitoreo y DBMS_XPLAN (no SELECT_CATALOG_ROLE completo).
BEGIN
  FOR r IN (SELECT COLUMN_VALUE AS vista FROM TABLE(sys.odcivarchar2list(
              'V_\$INSTANCE', 'V_\$DATABASE', 'V_\$SESSION', 'V_\$PROCESS', 'V_\$SESSION_WAIT',
              'V_\$SYSTEM_EVENT', 'V_\$SESSION_LONGOPS', 'V_\$SYSSTAT', 'V_\$SYSMETRIC', 'V_\$CON_SYSMETRIC', 'V_\$OSSTAT',
              'V_\$FILESTAT', 'V_\$DATAFILE', 'V_\$TEMPFILE', 'V_\$SGASTAT', 'V_\$PGASTAT',
              'V_\$SQL', 'V_\$SQLSTATS', 'V_\$SQL_PLAN', 'V_\$SQL_PLAN_STATISTICS_ALL',
              'DBA_TABLESPACES', 'DBA_TABLESPACE_USAGE_METRICS', 'DBA_DATA_FILES', 'DBA_TEMP_FILES'))) LOOP
    EXECUTE IMMEDIATE 'GRANT SELECT ON sys.' || r.vista || ' TO rol_monitor';
  END LOOP;
END;
/

-- Vistas y paquetes del esquema. Se recorre el catalogo para que un
-- objeto nuevo quede cubierto al re-ejecutar este script.
--   rol_app:               todas las vistas + los 7 paquetes de la aplicacion
--                          (nunca pkg_usuarios ni pkg_transacciones directo).
--   rol_fiscalizador:      todas las vistas menos las de administracion
--                          (v_gestion_*: cuentas, personas, alta de flota).
--   rol_analista:          solo vistas SIN columnas que identifiquen a una
--                          persona, vehiculo u operacion (agregadas).
--   rol_operador_estacion: catalogos y precio vigente + pkg_transacciones
--                          (unica puerta de entrada de operaciones).
DECLARE
  l_n NUMBER;
BEGIN
  FOR r IN (SELECT o.object_name FROM dba_objects o
             WHERE o.owner = 'COMBUSTIBLE'
               AND o.object_type IN ('VIEW', 'MATERIALIZED VIEW')
               AND (o.object_name LIKE 'V\_%' ESCAPE '\' OR o.object_name LIKE 'MV\_%' ESCAPE '\')) LOOP
    EXECUTE IMMEDIATE 'GRANT SELECT ON combustible.' || r.object_name || ' TO rol_app';

    IF r.object_name NOT LIKE 'V\_GESTION\_%' ESCAPE '\' THEN
      EXECUTE IMMEDIATE 'GRANT SELECT ON combustible.' || r.object_name || ' TO rol_fiscalizador';
    END IF;

    SELECT COUNT(*) INTO l_n FROM dba_tab_columns c
     WHERE c.owner = 'COMBUSTIBLE' AND c.table_name = r.object_name
       AND c.column_name IN ('PLACA', 'ID_VEHICULO', 'ID_PERSONA', 'PERSONA', 'PROPIETARIO', 'ID_PROPIETARIO',
                             'TITULAR', 'NRO_DOCUMENTO', 'DOCUMENTO', 'DOCUMENTO_PROPIETARIO', 'NOMBRES',
                             'NOMBRE_COMPLETO', 'APELLIDO_PATERNO', 'APELLIDO_MATERNO', 'ID_TRANSACCION',
                             'NRO_TICKET', 'USERNAME', 'ID_USUARIO', 'REVISADO_POR', 'CODIGO_RFID',
                             'NRO_CHASIS', 'NRO_DUI', 'ID_RUAT', 'ID_BENEFICIO', 'ID_PERMISO');
    IF l_n = 0 THEN
      EXECUTE IMMEDIATE 'GRANT SELECT ON combustible.' || r.object_name || ' TO rol_analista';
    ELSE
      -- por si una version anterior de la vista era agregada
      SELECT COUNT(*) INTO l_n FROM dba_tab_privs
       WHERE grantee = 'ROL_ANALISTA' AND owner = 'COMBUSTIBLE' AND table_name = r.object_name;
      IF l_n > 0 THEN
        EXECUTE IMMEDIATE 'REVOKE SELECT ON combustible.' || r.object_name || ' FROM rol_analista';
      END IF;
    END IF;

    IF r.object_name LIKE 'V\_CATALOGO\_%' ESCAPE '\' OR r.object_name = 'V_PRECIO_VIGENTE' THEN
      EXECUTE IMMEDIATE 'GRANT SELECT ON combustible.' || r.object_name || ' TO rol_operador_estacion';
    END IF;
  END LOOP;

  FOR r IN (SELECT COLUMN_VALUE AS paquete FROM TABLE(sys.odcivarchar2list(
              'PKG_SESION', 'PKG_ACCESO', 'PKG_GESTION', 'PKG_ABASTECIMIENTO', 'PKG_SEGUIMIENTO', 'PKG_FLOTA',
              'PKG_PARAMETROS'))) LOOP
    EXECUTE IMMEDIATE 'GRANT EXECUTE ON combustible.' || r.paquete || ' TO rol_app';
  END LOOP;
  EXECUTE IMMEDIATE 'GRANT EXECUTE ON combustible.pkg_transacciones TO rol_operador_estacion';
END;
/

-- ------------------------------------------------------------
-- 3. Cuentas
-- Se crean o se ajustan (perfil, tablespace, desbloqueo) y la clave se
-- sincroniza con el .env (ORA-28007 = la clave no cambio).
-- Ninguna tiene cuota salvo u_backup (tabla maestra de Data Pump): no
-- pueden crear objetos.
-- ------------------------------------------------------------
DECLARE
  PROCEDURE cuenta(p_usuario IN VARCHAR2, p_clave IN VARCHAR2, p_perfil IN VARCHAR2,
                   p_rol IN VARCHAR2, p_cuota IN VARCHAR2 DEFAULT NULL) IS
    l_n     NUMBER;
    l_extra VARCHAR2(200) := ' DEFAULT TABLESPACE users PROFILE ' || p_perfil
                             || CASE WHEN p_cuota IS NOT NULL THEN ' QUOTA ' || p_cuota || ' ON users' END;
  BEGIN
    SELECT COUNT(*) INTO l_n FROM dba_users WHERE username = UPPER(p_usuario);
    IF l_n = 0 THEN
      EXECUTE IMMEDIATE 'CREATE USER ' || p_usuario || ' IDENTIFIED BY "' || p_clave || '"' || l_extra;
      DBMS_OUTPUT.PUT_LINE('Usuario ' || p_usuario || ' creado');
    ELSE
      EXECUTE IMMEDIATE 'ALTER USER ' || p_usuario || l_extra;
      BEGIN
        EXECUTE IMMEDIATE 'ALTER USER ' || p_usuario || ' IDENTIFIED BY "' || p_clave || '" ACCOUNT UNLOCK';
        DBMS_OUTPUT.PUT_LINE('Usuario ' || p_usuario || ': clave sincronizada con el .env');
      EXCEPTION
        WHEN OTHERS THEN
          IF SQLCODE = -28007 THEN
            EXECUTE IMMEDIATE 'ALTER USER ' || p_usuario || ' ACCOUNT UNLOCK';
            DBMS_OUTPUT.PUT_LINE('Usuario ' || p_usuario || ': clave sin cambios');
          ELSE
            RAISE;
          END IF;
      END;
    END IF;
    EXECUTE IMMEDIATE 'GRANT ' || p_rol || ' TO ' || p_usuario;
    EXECUTE IMMEDIATE 'ALTER USER ' || p_usuario || ' DEFAULT ROLE ALL';
  END cuenta;
BEGIN
  cuenta('u_dba',          q'~${DBA_PWD}~',      'prof_personas', 'rol_administrador');
  cuenta('u_estacion',     q'~${DEMO_PWD}~',     'prof_servicio', 'rol_operador_estacion');
  cuenta('u_fiscalizador', q'~${DEMO_PWD}~',     'prof_personas', 'rol_fiscalizador');
  cuenta('u_analista',     q'~${ANALISTA_PWD}~', 'prof_personas', 'rol_analista');
  cuenta('u_auditor',      q'~${AUDITOR_PWD}~',  'prof_personas', 'rol_auditor');
  cuenta('u_monitor',      q'~${MONITOR_PWD}~',  'prof_servicio', 'rol_monitor');
  cuenta('u_backup',       q'~${BACKUP_PWD}~',   'prof_servicio', 'rol_backup', '50M');
  cuenta('u_app',          q'~${APP_DB_PWD}~',   'prof_servicio', 'rol_app');
END;
/

-- ------------------------------------------------------------
-- 4. Duenio del esquema sin inicio de sesion (schema-only account).
-- Sus objetos siguen funcionando (paquetes con definer rights y tareas
-- programadas) pero nadie puede conectarse como "combustible": los
-- cambios de estructura se hacen como SYSDBA con CURRENT_SCHEMA.
-- ------------------------------------------------------------
ALTER USER combustible NO AUTHENTICATION;

-- ------------------------------------------------------------
-- 5. Datos sensibles
-- - huella_digital (plantilla biometrica) y usuario_app (hash y sal de
--   claves): ningun rol tiene permisos sobre ellas ni hay vistas que
--   expongan esas columnas; solo las usan los paquetes del duenio.
-- - Documento de identidad: Oracle Data Redaction lo muestra enmascarado
--   (*****123) a fiscalizadores y analistas en cualquier vista. La
--   aplicacion (u_app) lo ve completo: la gestion de propietarios lo
--   necesita y la propia aplicacion limita que rol lo ve.
-- ------------------------------------------------------------
DECLARE
  l_n NUMBER;
BEGIN
  SELECT COUNT(*) INTO l_n FROM redaction_policies
   WHERE object_owner = 'COMBUSTIBLE' AND object_name = 'PERSONA' AND policy_name = 'POL_REDACCION_DOCUMENTO';
  IF l_n > 0 THEN
    DBMS_REDACT.DROP_POLICY(object_schema => 'COMBUSTIBLE', object_name => 'PERSONA',
                            policy_name => 'POL_REDACCION_DOCUMENTO');
  END IF;
  DBMS_REDACT.ADD_POLICY(
    object_schema          => 'COMBUSTIBLE',
    object_name            => 'PERSONA',
    policy_name            => 'POL_REDACCION_DOCUMENTO',
    column_name            => 'NRO_DOCUMENTO',
    function_type          => DBMS_REDACT.REGEXP,
    expression             => q'[SYS_CONTEXT('SYS_SESSION_ROLES', 'ROL_FISCALIZADOR') = 'TRUE'
                                 OR SYS_CONTEXT('SYS_SESSION_ROLES', 'ROL_ANALISTA') = 'TRUE']',
    regexp_pattern         => '^.*(.{3})$',
    regexp_replace_string  => '*****\1',
    regexp_position        => 1,
    regexp_occurrence      => 0,
    regexp_match_parameter => 'n',
    policy_description     => 'Documento enmascarado para fiscalizadores y analistas');
  DBMS_OUTPUT.PUT_LINE('Politica de redaccion del documento aplicada');
END;
/

-- ------------------------------------------------------------
-- 5b. Control de acceso por fila (Virtual Private Database, DBMS_RLS).
-- Un operador de estacion solo ve las filas de SU estacion: operaciones,
-- alertas, recepciones de YPFB, tanques, reclamos y ventas diarias. Oracle
-- agrega el filtro a toda consulta de la aplicacion, por cualquier vista,
-- aunque la aplicacion tuviera un error. Las politicas son sensibles al
-- contexto: se reevalua el filtro cuando cambia el usuario de la conexion.
-- Solo SELECT: la escritura pasa por paquetes que ya validan la estacion.
-- ------------------------------------------------------------
DECLARE
  PROCEDURE politica(p_tabla IN VARCHAR2) IS
    l_nombre VARCHAR2(30) := 'POL_FILA_' || SUBSTR(p_tabla, 1, 21);
    l_n      NUMBER;
  BEGIN
    SELECT COUNT(*) INTO l_n FROM dba_policies
     WHERE object_owner = 'COMBUSTIBLE' AND object_name = p_tabla AND policy_name = l_nombre;
    IF l_n > 0 THEN
      DBMS_RLS.DROP_POLICY('COMBUSTIBLE', p_tabla, l_nombre);
    END IF;
    DBMS_RLS.ADD_POLICY(
      object_schema   => 'COMBUSTIBLE',
      object_name     => p_tabla,
      policy_name     => l_nombre,
      function_schema => 'COMBUSTIBLE',
      policy_function => 'PKG_SESION.F_FILTRO_ESTACION',
      statement_types => 'SELECT',
      policy_type     => DBMS_RLS.CONTEXT_SENSITIVE,
      namespace       => 'CTX_COMBUSTIBLE',
      attribute       => 'ROL');
    DBMS_RLS.ALTER_POLICY(
      object_schema   => 'COMBUSTIBLE',
      object_name     => p_tabla,
      policy_name     => l_nombre,
      alter_option    => DBMS_RLS.ADD_ATTRIBUTE_ASSOCIATION,
      namespace       => 'CTX_COMBUSTIBLE',
      attribute       => 'ID_ESTACION');
  END politica;
BEGIN
  politica('TRANSACCION');
  politica('ALERTA');
  politica('RECEPCION_COMBUSTIBLE');
  politica('TANQUE_ESTACION');
  politica('RECLAMO_CALIDAD');
  politica('MV_VENTAS_ESTACION_DIA');
  politica('MV_CONSUMO_VEHICULO_MES');
  DBMS_OUTPUT.PUT_LINE('Control de acceso por fila (VPD) aplicado a 7 objetos');
END;
/

-- ------------------------------------------------------------
-- 6. Tareas programadas (del duenio; corren aunque no tenga login)
--   job_refrescar_mv:     cada dia 02:00, refresca las 2 vistas
--                         materializadas del dashboard.
--   job_conciliar_semana: cada lunes 03:00, concilia YPFB de la semana
--                         ISO que termino (alertas DESBALANCE_YPFB).
-- Los paquetes no confirman: la accion hace COMMIT. Las acciones corren en
-- el esquema del duenio y NO llevan el prefijo "combustible.": existe una
-- tabla con ese nombre y Oracle lo resolveria como una columna de ella.
-- ------------------------------------------------------------
DECLARE
  PROCEDURE tarea(p_nombre IN VARCHAR2, p_accion IN VARCHAR2, p_intervalo IN VARCHAR2,
                  p_comentario IN VARCHAR2) IS
    l_n NUMBER;
  BEGIN
    SELECT COUNT(*) INTO l_n FROM dba_scheduler_jobs WHERE owner = 'COMBUSTIBLE' AND job_name = UPPER(p_nombre);
    IF l_n > 0 THEN
      DBMS_SCHEDULER.DROP_JOB('COMBUSTIBLE.' || p_nombre, force => TRUE);
    END IF;
    DBMS_SCHEDULER.CREATE_JOB(
      job_name        => 'COMBUSTIBLE.' || p_nombre,
      job_type        => 'PLSQL_BLOCK',
      job_action      => p_accion,
      start_date      => SYSTIMESTAMP,
      repeat_interval => p_intervalo,
      enabled         => TRUE,
      comments        => p_comentario);
    DBMS_OUTPUT.PUT_LINE('Tarea ' || p_nombre || ' programada');
  END tarea;
BEGIN
  tarea('job_refrescar_mv',
        'BEGIN pkg_analisis.p_refrescar_vistas_materializadas; END;',
        'FREQ=DAILY; BYHOUR=2; BYMINUTE=0; BYSECOND=0',
        'Refresca mv_ventas_estacion_dia y mv_consumo_vehiculo_mes');
  tarea('job_conciliar_semana',
        'DECLARE l_n NUMBER; BEGIN pkg_deteccion.p_conciliar_todas('
        || 'TRUNC(SYSDATE, ''IW'') - 7, TRUNC(SYSDATE, ''IW''), l_n); COMMIT; END;',
        'FREQ=WEEKLY; BYDAY=MON; BYHOUR=3; BYMINUTE=0; BYSECOND=0',
        'Conciliacion YPFB de la semana ISO anterior (DESBALANCE_YPFB)');
END;
/

-- ------------------------------------------------------------
-- 7. Cuentas demo de la aplicacion (usuario_app). 11_datos_simulados las
-- crea con claves aleatorias; aqui se fija la del administrador
-- (ADMIN_APP_PWD) y una por rol (DEMO_PWD) para la demostracion.
-- Las demas siguen con clave aleatoria.
-- ------------------------------------------------------------
ALTER SESSION SET CURRENT_SCHEMA = combustible;
DECLARE
  PROCEDURE clave(p_usuario IN VARCHAR2, p_clave IN VARCHAR2) IS
    l_id usuario_app.id_usuario%TYPE;
  BEGIN
    SELECT id_usuario INTO l_id FROM usuario_app WHERE username = p_usuario;
    pkg_usuarios.p_restablecer_clave(l_id, p_clave);
    DBMS_OUTPUT.PUT_LINE('Usuario de la aplicacion ' || p_usuario || ': clave fijada');
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      DBMS_OUTPUT.PUT_LINE('Usuario de la aplicacion ' || p_usuario || ' no existe (sin datos simulados)');
  END clave;
BEGIN
  clave('admin',      q'~${ADMIN_APP_PWD}~');
  clave('fiscal01',   q'~${DEMO_PWD}~');
  clave('analista01', q'~${DEMO_PWD}~');
  clave('operador01', q'~${DEMO_PWD}~');
  COMMIT;
END;
/

-- ------------------------------------------------------------
-- 8. Cierre: recompilar y refrescar.
-- La politica de redaccion (y cualquier cambio de estructura de los
-- scripts anteriores: triggers, claves foraneas) invalida los objetos que
-- dependen de esas tablas y deja las vistas materializadas en
-- NEEDS_COMPILE. Oracle los recompilaria en el primer uso, pero la base
-- debe quedar sin objetos invalidos: se recompila el esquema y se
-- refrescan las vistas materializadas (que tambien las compila).
-- Por eso, despues de re-ejecutar cualquier script, re-ejecutar este.
-- ------------------------------------------------------------
BEGIN
  DBMS_UTILITY.COMPILE_SCHEMA(schema => 'COMBUSTIBLE', compile_all => FALSE);
  pkg_analisis.p_refrescar_vistas_materializadas;   -- esquema actual: combustible
  DBMS_OUTPUT.PUT_LINE('Esquema recompilado y vistas materializadas refrescadas');
END;
/

-- ------------------------------------------------------------
-- Verificacion
-- ------------------------------------------------------------
DECLARE
  l_n     NUMBER;
  l_falla VARCHAR2(4000);

  PROCEDURE chequear(p_nombre IN VARCHAR2, p_ok IN BOOLEAN) IS
  BEGIN
    IF p_ok THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre);
    ELSE
      DBMS_OUTPUT.PUT_LINE('FALLO ' || p_nombre);
      l_falla := SUBSTR(l_falla || p_nombre || '; ', 1, 3000);
    END IF;
  END chequear;
BEGIN
  -- Perfiles
  SELECT COUNT(*) INTO l_n FROM dba_profiles
   WHERE profile = 'PROF_PERSONAS'
     AND ((resource_name = 'FAILED_LOGIN_ATTEMPTS' AND limit = '5')
          OR (resource_name = 'PASSWORD_LIFE_TIME' AND limit = '90')
          OR (resource_name = 'PASSWORD_VERIFY_FUNCTION' AND limit = 'ORA12C_STIG_VERIFY_FUNCTION'));
  chequear('prof_personas: 5 intentos, vence a 90 dias, verificacion STIG', l_n = 3);
  SELECT COUNT(*) INTO l_n FROM dba_profiles
   WHERE profile = 'PROF_SERVICIO' AND resource_name = 'PASSWORD_VERIFY_FUNCTION'
     AND limit = 'ORA12C_VERIFY_FUNCTION';
  chequear('prof_servicio con funcion de verificacion de clave', l_n = 1);

  -- Cuentas: abiertas, con su perfil y exactamente su rol, sin nada directo
  FOR c IN (SELECT u.column_value AS usuario,
                   DECODE(u.column_value, 'U_DBA', 'ROL_ADMINISTRADOR', 'U_ESTACION', 'ROL_OPERADOR_ESTACION',
                          'U_FISCALIZADOR', 'ROL_FISCALIZADOR', 'U_ANALISTA', 'ROL_ANALISTA',
                          'U_AUDITOR', 'ROL_AUDITOR', 'U_MONITOR', 'ROL_MONITOR',
                          'U_BACKUP', 'ROL_BACKUP', 'U_APP', 'ROL_APP') AS rol,
                   CASE WHEN u.column_value IN ('U_DBA', 'U_FISCALIZADOR', 'U_ANALISTA', 'U_AUDITOR')
                        THEN 'PROF_PERSONAS' ELSE 'PROF_SERVICIO' END AS perfil
              FROM TABLE(sys.odcivarchar2list('U_DBA', 'U_ESTACION', 'U_FISCALIZADOR', 'U_ANALISTA',
                                              'U_AUDITOR', 'U_MONITOR', 'U_BACKUP', 'U_APP')) u) LOOP
    SELECT COUNT(*) INTO l_n FROM dba_users
     WHERE username = c.usuario AND account_status = 'OPEN' AND profile = c.perfil;
    chequear(LOWER(c.usuario) || ' abierta con ' || LOWER(c.perfil), l_n = 1);
    SELECT COUNT(*) INTO l_n FROM dba_role_privs WHERE grantee = c.usuario
     HAVING COUNT(*) = 1 AND MAX(granted_role) = c.rol;
    chequear(LOWER(c.usuario) || ' solo tiene ' || LOWER(c.rol), l_n = 1);
    SELECT (SELECT COUNT(*) FROM dba_sys_privs WHERE grantee = c.usuario)
         + (SELECT COUNT(*) FROM dba_tab_privs WHERE grantee = c.usuario) INTO l_n FROM dual;
    chequear(LOWER(c.usuario) || ' sin privilegios directos', l_n = 0);
  END LOOP;

  SELECT COUNT(*) INTO l_n FROM dba_users WHERE username = 'COMBUSTIBLE' AND authentication_type = 'NONE';
  chequear('duenio combustible sin inicio de sesion (NO AUTHENTICATION)', l_n = 1);

  -- Minimo privilegio
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs p
   WHERE p.owner = 'COMBUSTIBLE' AND p.privilege IN ('INSERT', 'UPDATE', 'DELETE', 'ALTER', 'INDEX', 'REFERENCES');
  chequear('nadie escribe ni altera objetos del esquema directamente', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs p
   WHERE p.owner = 'COMBUSTIBLE' AND p.privilege = 'SELECT'
     AND EXISTS (SELECT 1 FROM dba_tables t WHERE t.owner = p.owner AND t.table_name = p.table_name)
     AND NOT EXISTS (SELECT 1 FROM dba_mviews m WHERE m.owner = p.owner AND m.mview_name = p.table_name)
     AND NOT (p.grantee = 'ROL_AUDITOR' AND p.table_name IN ('BITACORA_OPERACION', 'BITACORA_ACCESO_APP'));
  chequear('ninguna tabla se lee directamente (solo vistas; el auditor, las bitacoras)', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE owner = 'COMBUSTIBLE' AND table_name IN ('HUELLA_DIGITAL', 'USUARIO_APP');
  chequear('huellas y credenciales sin permisos para nadie', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_tab_columns
   WHERE owner = 'COMBUSTIBLE' AND (table_name LIKE 'V\_%' ESCAPE '\' OR table_name LIKE 'MV\_%' ESCAPE '\')
     AND column_name IN ('PASSWORD_HASH', 'SAL', 'PLANTILLA');
  chequear('ninguna vista expone hash, sal ni plantilla biometrica', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_sys_privs
   WHERE grantee IN ('ROL_ADMINISTRADOR', 'ROL_OPERADOR_ESTACION', 'ROL_FISCALIZADOR', 'ROL_ANALISTA',
                     'ROL_AUDITOR', 'ROL_MONITOR', 'ROL_BACKUP', 'ROL_APP')
     AND (privilege LIKE '% ANY %' OR privilege LIKE 'AUDIT%' OR privilege IN ('ALTER SYSTEM', 'ALTER DATABASE'));
  chequear('ningun rol tiene privilegios ANY, de auditoria ni ALTER SYSTEM', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_role_privs
   WHERE granted_role IN ('DBA', 'AUDIT_ADMIN', 'DATAPUMP_IMP_FULL_DATABASE', 'IMP_FULL_DATABASE')
     AND (grantee LIKE 'ROL\_%' ESCAPE '\' OR grantee LIKE 'U\_%' ESCAPE '\');
  chequear('nadie del proyecto tiene DBA, AUDIT_ADMIN ni importacion completa', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_role_privs WHERE grantee = 'ROL_AUDITOR' AND granted_role = 'AUDIT_VIEWER';
  chequear('rol_auditor lee la auditoria (AUDIT_VIEWER)', l_n = 1);

  -- Aplicacion
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND privilege = 'EXECUTE'
     AND table_name IN ('PKG_SESION', 'PKG_ACCESO', 'PKG_GESTION', 'PKG_ABASTECIMIENTO', 'PKG_SEGUIMIENTO', 'PKG_FLOTA',
              'PKG_PARAMETROS');
  chequear('rol_app ejecuta los 7 paquetes de la aplicacion', l_n = 7);
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND privilege = 'EXECUTE'
     AND table_name NOT IN ('PKG_SESION', 'PKG_ACCESO', 'PKG_GESTION', 'PKG_ABASTECIMIENTO', 'PKG_SEGUIMIENTO', 'PKG_FLOTA',
              'PKG_PARAMETROS');
  chequear('rol_app no ejecuta otros paquetes (pkg_usuarios, pkg_transacciones...)', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_objects o
   WHERE o.owner = 'COMBUSTIBLE' AND o.object_type IN ('VIEW', 'MATERIALIZED VIEW')
     AND (o.object_name LIKE 'V\_%' ESCAPE '\' OR o.object_name LIKE 'MV\_%' ESCAPE '\')
     AND NOT EXISTS (SELECT 1 FROM dba_tab_privs p
                      WHERE p.grantee = 'ROL_APP' AND p.owner = 'COMBUSTIBLE'
                        AND p.table_name = o.object_name AND p.privilege = 'SELECT');
  chequear('rol_app lee todas las vistas del esquema', l_n = 0);

  -- Analista: ninguna de sus vistas identifica personas, vehiculos u operaciones
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs p
   WHERE p.grantee = 'ROL_ANALISTA' AND p.owner = 'COMBUSTIBLE'
     AND EXISTS (SELECT 1 FROM dba_tab_columns c
                  WHERE c.owner = p.owner AND c.table_name = p.table_name
                    AND c.column_name IN ('PLACA', 'ID_VEHICULO', 'ID_PERSONA', 'PERSONA', 'PROPIETARIO',
                                          'NRO_DOCUMENTO', 'DOCUMENTO', 'NRO_TICKET', 'ID_TRANSACCION', 'USERNAME'));
  chequear('rol_analista solo lee vistas agregadas (sin datos personales)', l_n = 0);
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs WHERE grantee = 'ROL_ANALISTA';
  chequear('rol_analista lee al menos 10 vistas agregadas', l_n >= 10);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_FISCALIZADOR' AND table_name LIKE 'V\_GESTION\_%' ESCAPE '\';
  chequear('rol_fiscalizador no lee las vistas de administracion', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_OPERADOR_ESTACION' AND privilege = 'EXECUTE';
  chequear('rol_operador_estacion solo ejecuta pkg_transacciones', l_n = 1);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_BACKUP' AND table_name = 'DIR_BACKUP' AND privilege IN ('READ', 'WRITE');
  chequear('rol_backup lee y escribe solo en dir_backup', l_n = 2);
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs WHERE grantee = 'ROL_MONITOR' AND owner <> 'SYS';
  chequear('rol_monitor solo lee vistas de rendimiento de SYS', l_n = 0);

  -- Control de acceso por fila
  SELECT COUNT(*) INTO l_n FROM dba_context WHERE namespace = 'CTX_COMBUSTIBLE' AND package = 'PKG_SESION';
  chequear('contexto ctx_combustible solo lo escribe pkg_sesion', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM dba_policies
   WHERE object_owner = 'COMBUSTIBLE' AND policy_name LIKE 'POL\_FILA\_%' ESCAPE '\'
     AND enable = 'YES' AND sel = 'YES' AND function = 'F_FILTRO_ESTACION';
  chequear('7 politicas de acceso por fila activas', l_n = 7);
  SELECT COUNT(*) INTO l_n FROM dba_sys_privs
   WHERE privilege = 'EXEMPT ACCESS POLICY'
     AND (grantee LIKE 'ROL\_%' ESCAPE '\' OR grantee LIKE 'U\_%' ESCAPE '\' OR grantee = 'COMBUSTIBLE')
     AND grantee <> 'ROL_BACKUP';
  chequear('solo el respaldo (rol_backup) esta exento de las politicas por fila', l_n = 0);
  SELECT COUNT(*) INTO l_n FROM dba_sys_privs WHERE privilege = 'EXEMPT ACCESS POLICY' AND grantee = 'ROL_BACKUP';
  chequear('rol_backup exporta todas las filas (EXEMPT ACCESS POLICY)', l_n = 1);

  -- Datos sensibles, tareas y cuentas demo
  SELECT COUNT(*) INTO l_n FROM redaction_policies
   WHERE object_owner = 'COMBUSTIBLE' AND object_name = 'PERSONA'
     AND policy_name = 'POL_REDACCION_DOCUMENTO' AND enable LIKE 'YES%';
  chequear('documento enmascarado (pol_redaccion_documento activa)', l_n = 1);

  SELECT COUNT(*) INTO l_n FROM dba_scheduler_jobs
   WHERE owner = 'COMBUSTIBLE' AND job_name IN ('JOB_REFRESCAR_MV', 'JOB_CONCILIAR_SEMANA') AND enabled = 'TRUE';
  chequear('2 tareas programadas activas', l_n = 2);

  SELECT COUNT(*) INTO l_n FROM combustible.usuario_app
   WHERE username IN ('admin', 'fiscal01', 'analista01', 'operador01') AND estado = 'ACTIVO';
  chequear('cuentas demo de la aplicacion activas', l_n = 4 OR l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_objects WHERE owner = 'COMBUSTIBLE' AND status <> 'VALID';
  chequear('esquema sin objetos invalidos', l_n = 0);
  SELECT COUNT(*) INTO l_n FROM dba_mviews
   WHERE owner = 'COMBUSTIBLE' AND (compile_state <> 'VALID' OR staleness <> 'FRESH');
  chequear('vistas materializadas validas y al dia (FRESH)', l_n = 0);

  IF l_falla IS NOT NULL THEN
    RAISE_APPLICATION_ERROR(-20999, '19_seguridad: ' || l_falla);
  END IF;
  DBMS_OUTPUT.PUT_LINE('OK    seguridad configurada');
END;
/
EXIT
EOF

# ------------------------------------------------------------
# Prueba de punta a punta del acceso por fila, conectado como u_app (la
# cuenta de la aplicacion) por el listener: sin usuario fijado no ve
# operaciones; un operador solo ve su estacion; el administrador ve todas;
# al terminar vuelve a no ver nada. Se omite si no hay datos simulados.
# ------------------------------------------------------------
"$ORACLE_HOME"/bin/sqlplus -s -l "u_app/\"${APP_DB_PWD}\"@//localhost:1521/FREEPDB1" <<EOF
WHENEVER SQLERROR EXIT SQL.SQLCODE
SET DEFINE OFF
SET FEEDBACK OFF
SET SERVEROUTPUT ON
DECLARE
  l_op     NUMBER;
  l_est_op NUMBER;
  l_admin  NUMBER;
  l_comb   NUMBER;
  l_n      NUMBER;
  l_txt    VARCHAR2(64);
  l_falla  VARCHAR2(2000);

  PROCEDURE chequear(p_nombre IN VARCHAR2, p_ok IN BOOLEAN) IS
  BEGIN
    IF p_ok THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre);
    ELSE
      DBMS_OUTPUT.PUT_LINE('FALLO ' || p_nombre);
      l_falla := l_falla || p_nombre || '; ';
    END IF;
  END chequear;
BEGIN
  SELECT MAX(CASE WHEN username = 'operador01' THEN id_usuario END),
         MAX(CASE WHEN username = 'operador01' THEN id_estacion END),
         MAX(CASE WHEN username = 'admin' THEN id_usuario END)
    INTO l_op, l_est_op, l_admin
    FROM combustible.v_gestion_usuarios;
  IF l_op IS NULL OR l_admin IS NULL THEN
    DBMS_OUTPUT.PUT_LINE('Prueba de acceso por fila omitida (sin datos simulados)');
    RETURN;
  END IF;

  combustible.pkg_sesion.p_terminar;
  SELECT COUNT(*) INTO l_n FROM combustible.v_historial_carga;
  chequear('u_app sin usuario fijado no ve operaciones', l_n = 0);

  combustible.pkg_sesion.p_iniciar(l_op);
  SELECT COUNT(*) INTO l_n FROM combustible.v_historial_carga;
  chequear('operador01 ve operaciones de su estacion (' || l_n || ')', l_n > 0);
  SELECT COUNT(*) INTO l_n FROM combustible.v_historial_carga WHERE id_estacion <> l_est_op;
  chequear('operador01 no ve operaciones de otras estaciones', l_n = 0);
  SELECT COUNT(*) INTO l_n FROM combustible.v_alerta_detalle
   WHERE id_estacion IS NULL OR id_estacion <> l_est_op;
  chequear('operador01 no ve alertas de otras estaciones', l_n = 0);
  SELECT COUNT(DISTINCT id_estacion) INTO l_n FROM combustible.mv_ventas_estacion_dia;
  chequear('operador01 solo ve las ventas de su estacion', l_n = 1);
  SELECT COUNT(DISTINCT id_estacion) INTO l_n FROM combustible.v_ind_control_volumetrico;
  chequear('operador01: los indicadores tambien se limitan a su estacion', l_n = 1);
  SELECT id_combustible INTO l_comb FROM combustible.v_catalogo_combustible WHERE nombre = 'Gasolina Especial';
  BEGIN
    combustible.pkg_parametros.p_nuevo_precio(l_admin, l_comb, 'INTERNACIONAL', 0, NULL, l_n);
    chequear('con la sesion de operador01, u_app no cambia precios como admin', FALSE);
  EXCEPTION WHEN OTHERS THEN
    chequear('con la sesion de operador01, u_app no cambia precios como admin (-20019)', SQLCODE = -20019);
  END;

  combustible.pkg_sesion.p_iniciar(l_admin);
  SELECT COUNT(DISTINCT id_estacion) INTO l_n FROM combustible.v_historial_carga;
  chequear('admin ve operaciones de todas las estaciones (' || l_n || ')', l_n > 1);
  l_txt := SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER');
  chequear('CLIENT_IDENTIFIER = usuario de la aplicacion (admin)', l_txt = 'admin');
  -- Con la sesion del administrador pasa el control de rol y llega a validar el precio (0 no se acepta)
  BEGIN
    combustible.pkg_parametros.p_nuevo_precio(l_admin, l_comb, 'INTERNACIONAL', 0, NULL, l_n);
    chequear('con la sesion de admin, pkg_parametros valida el precio', FALSE);
  EXCEPTION WHEN OTHERS THEN
    chequear('con la sesion de admin, pkg_parametros valida el precio (-20038)', SQLCODE = -20038);
  END;

  combustible.pkg_sesion.p_terminar;
  SELECT COUNT(*) INTO l_n FROM combustible.v_historial_carga;
  chequear('al terminar la sesion vuelve a no ver operaciones', l_n = 0);

  IF l_falla IS NOT NULL THEN
    RAISE_APPLICATION_ERROR(-20999, '19_seguridad (acceso por fila): ' || l_falla);
  END IF;
  DBMS_OUTPUT.PUT_LINE('OK    control de acceso por fila verificado como u_app');
END;
/
EXIT
EOF
