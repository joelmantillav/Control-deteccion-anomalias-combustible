-- ============================================================
-- 19_auditoria.sql
-- Auditoria unificada (Unified Auditing) del proyecto: quien, cuando,
-- desde donde, sobre que objeto y que operacion.
-- Autor: Joel Mantilla
-- Fecha: 2026-12-09
--
-- Politicas activas al terminar:
--   ORA_LOGIN_LOGOUT        (predefinida) inicios de sesion fallidos de todas las cuentas
--   pol_sesiones            inicio y cierre de sesion de las cuentas del proyecto
--   ORA_ACCOUNT_MGMT        (predefinida) cuentas, roles y privilegios (CREATE/ALTER/DROP USER, GRANT, REVOKE...)
--   ORA_CIS_RECOMMENDATIONS (predefinida) acciones que recomienda auditar CIS (perfiles, sinonimos, ALTER SYSTEM...)
--   ORA_SECURECONFIG        (predefinida, ya activa) configuracion segura de la base
--   pol_dml_criticas        INSERT, UPDATE y DELETE sobre las tablas criticas
--   pol_datos_sensibles     lectura de personas, huellas, credenciales y vistas con personas fuera de la aplicacion
--   pol_actividad_admin     toda accion de primer nivel de SYS, SYSTEM y u_dba
-- Ademas Oracle audita siempre (sin politica) los cambios a la propia
-- auditoria: AUDIT/NOAUDIT, CREATE/ALTER/DROP AUDIT POLICY y DBMS_AUDIT_MGMT.
--
-- Proteccion: el registro vive en el esquema AUDSYS (solo lectura, no se
-- puede modificar con DML). Solo AUDIT_ADMIN (SYS) cambia politicas o
-- purga; rol_auditor lee con AUDIT_VIEWER. Ninguna cuenta operativa tiene
-- AUDIT_ADMIN ni privilegios ANY (lo verifica 18_seguridad.sh y este script).
--
-- La aplicacion fija CLIENT_IDENTIFIER (usuario de la app) con
-- pkg_usuarios.p_fijar_contexto: queda en UNIFIED_AUDIT_TRAIL.CLIENT_IDENTIFIER
-- y en bitacora_operacion.usuario_app.
--
-- Re-ejecutable: desactiva y vuelve a crear las politicas propias.
-- Se ejecuta despues de 18_seguridad.sh (las cuentas ya existen).
-- ============================================================
ALTER SESSION SET CONTAINER = FREEPDB1;
SET DEFINE OFF
SET SERVEROUTPUT ON

-- ------------------------------------------------------------
-- Borrar las politicas propias si existen (para re-ejecutar)
-- ------------------------------------------------------------
BEGIN
  FOR p IN (SELECT DISTINCT policy_name FROM audit_unified_policies
             WHERE policy_name IN ('POL_SESIONES', 'POL_DML_CRITICAS', 'POL_DATOS_SENSIBLES',
                                   'POL_ACTIVIDAD_ADMIN')) LOOP
    FOR e IN (SELECT entity_name, enabled_option FROM audit_unified_enabled_policies
               WHERE policy_name = p.policy_name) LOOP
      IF e.enabled_option = 'BY USER' AND e.entity_name <> 'ALL USERS' THEN
        EXECUTE IMMEDIATE 'NOAUDIT POLICY ' || p.policy_name || ' BY "' || e.entity_name || '"';
      ELSE
        EXECUTE IMMEDIATE 'NOAUDIT POLICY ' || p.policy_name;
      END IF;
    END LOOP;
    EXECUTE IMMEDIATE 'DROP AUDIT POLICY ' || p.policy_name;
  END LOOP;
END;
/

-- ------------------------------------------------------------
-- Sesiones de las cuentas del proyecto (exitosas y fallidas).
-- ------------------------------------------------------------
CREATE AUDIT POLICY pol_sesiones
  ACTIONS LOGON, LOGOFF;

-- ------------------------------------------------------------
-- Tablas criticas: reglas, precios, alertas, beneficios, permisos,
-- existencias, personas, vehiculos, estaciones y cuentas de la app.
-- Sobre el historial (transaccion, detalle, especializaciones) se
-- auditan UPDATE y DELETE: los triggers los rechazan, pero el intento
-- queda registrado. Los INSERT del historial son el propio negocio
-- (ya quedan en la tabla con fecha, persona y surtidor).
-- ------------------------------------------------------------
CREATE AUDIT POLICY pol_dml_criticas
  ACTIONS INSERT ON combustible.regla,               UPDATE ON combustible.regla,               DELETE ON combustible.regla,
          INSERT ON combustible.tipo_regla,          UPDATE ON combustible.tipo_regla,          DELETE ON combustible.tipo_regla,
          INSERT ON combustible.precio_combustible,  UPDATE ON combustible.precio_combustible,  DELETE ON combustible.precio_combustible,
          INSERT ON combustible.categoria_cilindrada, UPDATE ON combustible.categoria_cilindrada, DELETE ON combustible.categoria_cilindrada,
          UPDATE ON combustible.alerta,              DELETE ON combustible.alerta,
          INSERT ON combustible.registro_beneficio,  UPDATE ON combustible.registro_beneficio,  DELETE ON combustible.registro_beneficio,
          INSERT ON combustible.permiso_bidon,       UPDATE ON combustible.permiso_bidon,       DELETE ON combustible.permiso_bidon,
          INSERT ON combustible.tanque_estacion,     UPDATE ON combustible.tanque_estacion,     DELETE ON combustible.tanque_estacion,
          INSERT ON combustible.usuario_app,         UPDATE ON combustible.usuario_app,         DELETE ON combustible.usuario_app,
          INSERT ON combustible.persona,             UPDATE ON combustible.persona,             DELETE ON combustible.persona,
          INSERT ON combustible.huella_digital,      UPDATE ON combustible.huella_digital,      DELETE ON combustible.huella_digital,
          INSERT ON combustible.vehiculo,            UPDATE ON combustible.vehiculo,            DELETE ON combustible.vehiculo,
          INSERT ON combustible.ficha_aduana,        UPDATE ON combustible.ficha_aduana,        DELETE ON combustible.ficha_aduana,
          INSERT ON combustible.registro_ruat,       UPDATE ON combustible.registro_ruat,       DELETE ON combustible.registro_ruat,
          INSERT ON combustible.estacion,            UPDATE ON combustible.estacion,            DELETE ON combustible.estacion,
          INSERT ON combustible.surtidor,            UPDATE ON combustible.surtidor,            DELETE ON combustible.surtidor,
          UPDATE ON combustible.transaccion,         DELETE ON combustible.transaccion,
          UPDATE ON combustible.detalle_transaccion, DELETE ON combustible.detalle_transaccion,
          UPDATE ON combustible.carga_vehicular,     DELETE ON combustible.carga_vehicular,
          UPDATE ON combustible.compra_bidon,        DELETE ON combustible.compra_bidon,
          UPDATE ON combustible.bitacora_operacion,  DELETE ON combustible.bitacora_operacion,
          UPDATE ON combustible.bitacora_acceso_app, DELETE ON combustible.bitacora_acceso_app;

-- ------------------------------------------------------------
-- Acceso a datos sensibles fuera de la aplicacion: lectura de huellas,
-- credenciales y personas, y de toda vista que muestre a una persona
-- (nombre o documento), por cualquier cuenta que no sea u_app. Oracle
-- audita el objeto que nombra la sentencia (la vista, no la tabla de
-- abajo), por eso se incluyen las vistas; se toman del catalogo para que
-- una vista nueva quede cubierta al re-ejecutar este script.
-- La aplicacion deja su propio rastro (bitacora_acceso_app y
-- CLIENT_IDENTIFIER); auditar cada pantalla llenaria el registro sin
-- aportar. No se usa ONLY TOPLEVEL: con esa opcion una consulta con
-- FETCH FIRST (que Oracle reescribe por dentro) no quedaria auditada.
-- ------------------------------------------------------------
DECLARE
  l_acciones VARCHAR2(4000) := 'SELECT ON combustible.persona, SELECT ON combustible.huella_digital, '
                               || 'SELECT ON combustible.usuario_app';
BEGIN
  FOR v IN (SELECT DISTINCT c.table_name FROM dba_tab_columns c
             WHERE c.owner = 'COMBUSTIBLE'
               AND (c.table_name LIKE 'V\_%' ESCAPE '\' OR c.table_name LIKE 'MV\_%' ESCAPE '\')
               AND c.column_name IN ('PERSONA', 'PROPIETARIO', 'TITULAR', 'NRO_DOCUMENTO', 'DOCUMENTO',
                                     'DOCUMENTO_PROPIETARIO', 'NOMBRE_COMPLETO', 'NOMBRES')
             ORDER BY 1) LOOP
    l_acciones := l_acciones || ', SELECT ON combustible.' || v.table_name;
  END LOOP;
  EXECUTE IMMEDIATE 'CREATE AUDIT POLICY pol_datos_sensibles ACTIONS ' || l_acciones
    || q'[ WHEN 'SYS_CONTEXT(''USERENV'', ''SESSION_USER'') <> ''U_APP''' EVALUATE PER SESSION]';
END;
/

-- ------------------------------------------------------------
-- Actividad administrativa: todo lo que hacen las cuentas con
-- privilegios de administracion (sentencias de primer nivel).
-- ------------------------------------------------------------
CREATE AUDIT POLICY pol_actividad_admin
  ACTIONS ALL
  ONLY TOPLEVEL;

-- ------------------------------------------------------------
-- Activacion
-- ------------------------------------------------------------
AUDIT POLICY pol_sesiones BY u_dba, u_estacion, u_fiscalizador, u_analista, u_auditor, u_monitor, u_backup, u_app;
AUDIT POLICY pol_dml_criticas;
AUDIT POLICY pol_datos_sensibles;
AUDIT POLICY pol_actividad_admin BY sys, system, u_dba;
AUDIT POLICY ORA_ACCOUNT_MGMT;
AUDIT POLICY ORA_CIS_RECOMMENDATIONS;
AUDIT POLICY ORA_LOGIN_LOGOUT WHENEVER NOT SUCCESSFUL;

-- ------------------------------------------------------------
-- Verificacion. Incluye una prueba de punta a punta: un UPDATE sobre una
-- tabla critica con CLIENT_IDENTIFIER fijado (se deshace) debe quedar en
-- UNIFIED_AUDIT_TRAIL aunque la transaccion se revierta.
-- ------------------------------------------------------------
DECLARE
  l_n     NUMBER;
  l_falla VARCHAR2(4000);
  l_marca VARCHAR2(64) := 'verificacion_19_' || TO_CHAR(SYSTIMESTAMP, 'YYYYMMDDHH24MISSFF3');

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
  SELECT COUNT(*) INTO l_n FROM v$option WHERE parameter = 'Unified Auditing' AND value = 'TRUE';
  chequear('auditoria unificada en modo puro', l_n = 1);

  SELECT COUNT(DISTINCT policy_name) INTO l_n FROM audit_unified_enabled_policies
   WHERE policy_name IN ('POL_SESIONES', 'POL_DML_CRITICAS', 'POL_DATOS_SENSIBLES', 'POL_ACTIVIDAD_ADMIN',
                         'ORA_ACCOUNT_MGMT', 'ORA_CIS_RECOMMENDATIONS', 'ORA_LOGIN_LOGOUT', 'ORA_SECURECONFIG');
  chequear('8 politicas activas', l_n = 8);

  SELECT COUNT(*) INTO l_n FROM audit_unified_enabled_policies
   WHERE policy_name = 'POL_SESIONES';
  chequear('pol_sesiones activa para las 8 cuentas del proyecto', l_n = 8);

  SELECT COUNT(*) INTO l_n FROM audit_unified_enabled_policies
   WHERE policy_name = 'POL_ACTIVIDAD_ADMIN' AND entity_name IN ('SYS', 'SYSTEM', 'U_DBA');
  chequear('pol_actividad_admin activa para SYS, SYSTEM y u_dba', l_n = 3);

  SELECT COUNT(DISTINCT object_name) INTO l_n FROM audit_unified_policies
   WHERE policy_name = 'POL_DML_CRITICAS' AND object_schema = 'COMBUSTIBLE';
  chequear('pol_dml_criticas cubre 22 tablas', l_n = 22);

  SELECT COUNT(DISTINCT object_name) INTO l_n FROM audit_unified_policies
   WHERE policy_name = 'POL_DATOS_SENSIBLES' AND object_schema = 'COMBUSTIBLE';
  chequear('pol_datos_sensibles cubre 3 tablas y las vistas con personas (' || l_n || ' objetos)', l_n >= 10);

  SELECT COUNT(*) INTO l_n FROM dba_role_privs
   WHERE granted_role = 'AUDIT_ADMIN' AND grantee <> 'SYS';
  chequear('solo SYS administra la auditoria (AUDIT_ADMIN)', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE owner = 'AUDSYS' AND (grantee LIKE 'ROL\_%' ESCAPE '\' OR grantee LIKE 'U\_%' ESCAPE '\');
  chequear('ninguna cuenta del proyecto tiene permisos sobre AUDSYS', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_sys_privs
   WHERE (grantee LIKE 'ROL\_%' ESCAPE '\' OR grantee LIKE 'U\_%' ESCAPE '\')
     AND (privilege LIKE '%AUDIT%' OR privilege LIKE '% ANY %');
  chequear('ninguna cuenta del proyecto puede auditar ni usar privilegios ANY', l_n = 0);

  -- Prueba de punta a punta (se deshace; el registro de auditoria queda)
  DBMS_SESSION.SET_IDENTIFIER(l_marca);
  SAVEPOINT sp_19;
  UPDATE combustible.estacion SET zona = zona WHERE ROWNUM = 1;
  ROLLBACK TO sp_19;
  DBMS_SESSION.CLEAR_IDENTIFIER;
  SELECT COUNT(*) INTO l_n FROM unified_audit_trail
   WHERE client_identifier = l_marca AND action_name = 'UPDATE'
     AND object_schema = 'COMBUSTIBLE' AND object_name = 'ESTACION'
     AND dbusername = 'SYS' AND event_timestamp > SYSTIMESTAMP - INTERVAL '10' MINUTE;
  chequear('un UPDATE revertido queda en la auditoria con quien, cuando, objeto y CLIENT_IDENTIFIER', l_n >= 1);

  IF l_falla IS NOT NULL THEN
    RAISE_APPLICATION_ERROR(-20999, '19_auditoria: ' || l_falla);
  END IF;
  DBMS_OUTPUT.PUT_LINE('OK    auditoria configurada');
END;
/
EXIT
