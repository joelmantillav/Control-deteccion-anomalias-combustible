#!/bin/bash
# ============================================================
# 12_seguridad.sh
# Perfiles, roles y cuentas Oracle con privilegios minimos.
# Es .sh (y no .sql) para leer las contrasenias desde variables de
# entorno (archivo .env, que NO se sube a git).
# El contenedor lo ejecuta con "source", como usuario oracle, la primera
# vez (volumen vacio), despues del 11. Es re-ejecutable:
#   docker exec -i oracle-combustible bash /opt/oracle/scripts/setup/12_seguridad.sh
# Al re-ejecutarlo crea lo que falte y sincroniza las claves con el .env.
#
# Contenido actual:
#   - prof_servicio: perfil de las cuentas de servicio (no personas).
#   - rol_backup y u_backup: exportacion Data Pump del esquema.
#   - rol_app y u_app: cuenta de servicio de la aplicacion; lee las
#     vistas (dashboard) y ejecuta solo pkg_acceso (13_pkg_acceso.sql,
#     inicio de sesion) y pkg_gestion (14_pkg_gestion.sql, usuarios y
#     propietarios). EXECUTE sobre los demas paquetes se agrega cuando
#     la aplicacion registre operaciones.
# Pendiente en este mismo script: perfil de personas, demas roles y
# cuentas (u_dba, u_analista, u_auditor, u_monitor...), duenio
# sin login, datos sensibles y jobs.
# ============================================================

for v in BACKUP_PWD APP_DB_PWD; do
  if [ -z "${!v:-}" ]; then
    echo "[ERROR] 12_seguridad.sh: falta la variable $v (ver .env.example)"
    return 1 2>/dev/null || exit 1
  fi
done

"$ORACLE_HOME"/bin/sqlplus -s / as sysdba <<EOF
WHENEVER SQLERROR EXIT SQL.SQLCODE
SET DEFINE OFF
SET FEEDBACK OFF
ALTER SESSION SET CONTAINER = FREEPDB1;
SET SERVEROUTPUT ON

-- ------------------------------------------------------------
-- Perfil de cuentas de servicio (respaldo, aplicacion, monitoreo).
-- La clave no expira (la rotacion es manual: una expiracion detendria el
-- servicio), pero se bloquea por intentos fallidos, no se reutiliza y
-- debe cumplir la funcion de verificacion de Oracle.
-- CREATE PROFILE no admite IF NOT EXISTS: se crea o se ajusta.
-- ------------------------------------------------------------
DECLARE
  l_n NUMBER;
  c_limites CONSTANT VARCHAR2(400) :=
    ' LIMIT FAILED_LOGIN_ATTEMPTS 10'
    || ' PASSWORD_LOCK_TIME 1/24'
    || ' PASSWORD_LIFE_TIME UNLIMITED'
    || ' PASSWORD_REUSE_TIME 365'
    || ' PASSWORD_REUSE_MAX 5'
    || ' PASSWORD_VERIFY_FUNCTION ORA12C_VERIFY_FUNCTION';
BEGIN
  SELECT COUNT(*) INTO l_n FROM dba_profiles WHERE profile = 'PROF_SERVICIO';
  IF l_n = 0 THEN
    EXECUTE IMMEDIATE 'CREATE PROFILE prof_servicio' || c_limites;
    DBMS_OUTPUT.PUT_LINE('Perfil prof_servicio creado');
  ELSE
    EXECUTE IMMEDIATE 'ALTER PROFILE prof_servicio' || c_limites;
    DBMS_OUTPUT.PUT_LINE('Perfil prof_servicio actualizado');
  END IF;
END;
/

-- ------------------------------------------------------------
-- Respaldo: rol_backup y u_backup.
-- Exportar un esquema ajeno exige DATAPUMP_EXP_FULL_DATABASE (Oracle no
-- ofrece un privilegio menor para eso). Para limitar el riesgo:
--   - u_backup solo EXPORTA: no recibe DATAPUMP_IMP_FULL_DATABASE; la
--     restauracion la hace un administrador (separacion de funciones).
--   - solo escribe en dir_backup y solo tiene cuota para la tabla
--     maestra del trabajo Data Pump.
-- ------------------------------------------------------------
CREATE ROLE IF NOT EXISTS rol_backup;
GRANT CREATE SESSION TO rol_backup;
GRANT DATAPUMP_EXP_FULL_DATABASE TO rol_backup;
GRANT READ, WRITE ON DIRECTORY dir_backup TO rol_backup;

DECLARE
  l_n NUMBER;
BEGIN
  SELECT COUNT(*) INTO l_n FROM dba_users WHERE username = 'U_BACKUP';
  IF l_n = 0 THEN
    EXECUTE IMMEDIATE 'CREATE USER u_backup IDENTIFIED BY "${BACKUP_PWD}"'
                      || ' DEFAULT TABLESPACE users QUOTA 50M ON users PROFILE prof_servicio';
    DBMS_OUTPUT.PUT_LINE('Usuario u_backup creado');
  ELSE
    BEGIN
      EXECUTE IMMEDIATE 'ALTER USER u_backup IDENTIFIED BY "${BACKUP_PWD}" ACCOUNT UNLOCK';
      DBMS_OUTPUT.PUT_LINE('Usuario u_backup: clave sincronizada con el .env');
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE = -28007 THEN   -- la clave no cambio (no se puede reutilizar)
          EXECUTE IMMEDIATE 'ALTER USER u_backup ACCOUNT UNLOCK';
          DBMS_OUTPUT.PUT_LINE('Usuario u_backup: clave sin cambios');
        ELSE
          RAISE;
        END IF;
    END;
    EXECUTE IMMEDIATE 'ALTER USER u_backup DEFAULT TABLESPACE users QUOTA 50M ON users PROFILE prof_servicio';
  END IF;
END;
/
GRANT rol_backup TO u_backup;
ALTER USER u_backup DEFAULT ROLE ALL;

-- ------------------------------------------------------------
-- Aplicacion: rol_app y u_app.
-- La aplicacion nunca lee ni escribe las tablas directamente: rol_app
-- recibe SELECT solo sobre las vistas (V_%) y vistas materializadas
-- (MV_%) del esquema combustible. Se recorre el catalogo para que una
-- vista nueva quede cubierta al re-ejecutar este script.
-- Los unicos EXECUTE que tendra son sobre pkg_acceso, pkg_gestion, pkg_abastecimiento, pkg_seguimiento y pkg_flota, que
-- otorgan 13_pkg_acceso.sql, 14_pkg_gestion.sql, 15_pkg_abastecimiento.sql, 17_pkg_seguimiento.sql y 18_pkg_flota.sql (corren despues de este script).
-- u_app no tiene cuota: no puede crear objetos.
-- ------------------------------------------------------------
CREATE ROLE IF NOT EXISTS rol_app;
GRANT CREATE SESSION TO rol_app;

BEGIN
  FOR r IN (SELECT object_name FROM dba_objects
             WHERE owner = 'COMBUSTIBLE'
               AND object_type IN ('VIEW', 'MATERIALIZED VIEW')
               AND (object_name LIKE 'V\_%' ESCAPE '\' OR object_name LIKE 'MV\_%' ESCAPE '\')) LOOP
    EXECUTE IMMEDIATE 'GRANT SELECT ON combustible.' || r.object_name || ' TO rol_app';
  END LOOP;
END;
/

DECLARE
  l_n NUMBER;
BEGIN
  SELECT COUNT(*) INTO l_n FROM dba_users WHERE username = 'U_APP';
  IF l_n = 0 THEN
    EXECUTE IMMEDIATE 'CREATE USER u_app IDENTIFIED BY "${APP_DB_PWD}"'
                      || ' DEFAULT TABLESPACE users PROFILE prof_servicio';
    DBMS_OUTPUT.PUT_LINE('Usuario u_app creado');
  ELSE
    BEGIN
      EXECUTE IMMEDIATE 'ALTER USER u_app IDENTIFIED BY "${APP_DB_PWD}" ACCOUNT UNLOCK';
      DBMS_OUTPUT.PUT_LINE('Usuario u_app: clave sincronizada con el .env');
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE = -28007 THEN   -- la clave no cambio (no se puede reutilizar)
          EXECUTE IMMEDIATE 'ALTER USER u_app ACCOUNT UNLOCK';
          DBMS_OUTPUT.PUT_LINE('Usuario u_app: clave sin cambios');
        ELSE
          RAISE;
        END IF;
    END;
    EXECUTE IMMEDIATE 'ALTER USER u_app DEFAULT TABLESPACE users PROFILE prof_servicio';
  END IF;
END;
/
GRANT rol_app TO u_app;
ALTER USER u_app DEFAULT ROLE ALL;

-- ------------------------------------------------------------
-- Verificacion
-- ------------------------------------------------------------
DECLARE
  l_n     NUMBER;
  l_falla VARCHAR2(2000);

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
  SELECT COUNT(*) INTO l_n FROM dba_profiles
   WHERE profile = 'PROF_SERVICIO' AND resource_name = 'PASSWORD_VERIFY_FUNCTION'
     AND limit = 'ORA12C_VERIFY_FUNCTION';
  chequear('prof_servicio con funcion de verificacion de clave', l_n = 1);

  SELECT COUNT(*) INTO l_n FROM dba_users
   WHERE username = 'U_BACKUP' AND account_status = 'OPEN' AND profile = 'PROF_SERVICIO';
  chequear('u_backup abierto y con perfil prof_servicio', l_n = 1);

  SELECT COUNT(*) INTO l_n FROM dba_role_privs WHERE grantee = 'U_BACKUP';
  chequear('u_backup solo tiene el rol rol_backup', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM dba_role_privs WHERE grantee = 'U_BACKUP' AND granted_role = 'ROL_BACKUP';
  chequear('u_backup tiene rol_backup', l_n = 1);

  SELECT COUNT(*) INTO l_n FROM dba_sys_privs WHERE grantee = 'U_BACKUP';
  chequear('u_backup sin privilegios de sistema directos', l_n = 0);
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs WHERE grantee = 'U_BACKUP';
  chequear('u_backup sin permisos directos sobre objetos', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_role_privs
   WHERE grantee = 'ROL_BACKUP' AND granted_role LIKE '%IMP%';
  chequear('rol_backup no puede importar (restaurar)', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_BACKUP' AND table_name = 'DIR_BACKUP' AND privilege IN ('READ', 'WRITE');
  chequear('rol_backup lee y escribe en dir_backup', l_n = 2);

  SELECT COUNT(*) INTO l_n FROM dba_users
   WHERE username = 'U_APP' AND account_status = 'OPEN' AND profile = 'PROF_SERVICIO';
  chequear('u_app abierto y con perfil prof_servicio', l_n = 1);

  SELECT COUNT(*) INTO l_n FROM dba_role_privs WHERE grantee = 'U_APP';
  chequear('u_app solo tiene el rol rol_app', l_n = 1);

  SELECT COUNT(*) INTO l_n FROM dba_sys_privs WHERE grantee = 'U_APP';
  chequear('u_app sin privilegios de sistema directos', l_n = 0);
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs WHERE grantee = 'U_APP';
  chequear('u_app sin permisos directos sobre objetos', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_sys_privs WHERE grantee = 'ROL_APP';
  chequear('rol_app solo tiene CREATE SESSION como privilegio de sistema', l_n = 1);

  -- (una vista materializada figura tambien como TABLE con el mismo nombre)
  -- Excepcion: EXECUTE sobre pkg_acceso (13_pkg_acceso.sql) y pkg_gestion (14_pkg_gestion.sql)
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs p
   WHERE p.grantee = 'ROL_APP'
     AND NOT (p.privilege = 'EXECUTE' AND p.owner = 'COMBUSTIBLE' AND p.table_name IN ('PKG_ACCESO', 'PKG_GESTION', 'PKG_ABASTECIMIENTO', 'PKG_SEGUIMIENTO', 'PKG_FLOTA'))
     AND (p.privilege <> 'SELECT'
          OR NOT EXISTS (SELECT 1 FROM dba_objects o
                          WHERE o.owner = p.owner AND o.object_name = p.table_name
                            AND o.object_type IN ('VIEW', 'MATERIALIZED VIEW')));
  chequear('rol_app solo lee vistas y ejecuta pkg_acceso (sin tablas)', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND table_name = 'PKG_USUARIOS';
  chequear('rol_app sin acceso a pkg_usuarios (funciones administrativas)', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_objects o
   WHERE o.owner = 'COMBUSTIBLE' AND o.object_type IN ('VIEW', 'MATERIALIZED VIEW')
     AND (o.object_name LIKE 'V\_%' ESCAPE '\' OR o.object_name LIKE 'MV\_%' ESCAPE '\')
     AND NOT EXISTS (SELECT 1 FROM dba_tab_privs p
                      WHERE p.grantee = 'ROL_APP' AND p.owner = 'COMBUSTIBLE'
                        AND p.table_name = o.object_name AND p.privilege = 'SELECT');
  chequear('rol_app lee todas las vistas del esquema', l_n = 0);

  IF l_falla IS NOT NULL THEN
    RAISE_APPLICATION_ERROR(-20999, '12_seguridad: ' || SUBSTR(l_falla, 1, 1500));
  END IF;
  DBMS_OUTPUT.PUT_LINE('OK    seguridad del respaldo y de la aplicacion configurada');
END;
/
EXIT
EOF
