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
# Pendiente en este mismo script: perfil de personas, demas roles y
# cuentas (u_dba, u_app, u_analista, u_auditor, u_monitor...), duenio
# sin login, datos sensibles y jobs.
# ============================================================

if [ -z "${BACKUP_PWD:-}" ]; then
  echo "[ERROR] 12_seguridad.sh: falta la variable BACKUP_PWD (ver .env.example)"
  return 1 2>/dev/null || exit 1
fi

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

  IF l_falla IS NOT NULL THEN
    RAISE_APPLICATION_ERROR(-20999, '12_seguridad: ' || SUBSTR(l_falla, 1, 1500));
  END IF;
  DBMS_OUTPUT.PUT_LINE('OK    seguridad del respaldo configurada');
END;
/
EXIT
EOF
