-- ============================================================
-- 13_pkg_acceso.sql
-- Paquete pkg_acceso: la unica puerta por la que la cuenta de servicio
-- u_app (rol_app) inicia sesion a las personas y lee su perfil.
-- La aplicacion NO recibe EXECUTE sobre pkg_usuarios, que incluye
-- funciones administrativas (crear usuarios, restablecer claves,
-- desbloquear). Aqui solo se expone lo necesario para el acceso:
--   p_iniciar_sesion: valida con pkg_usuarios.f_autenticar y devuelve el perfil.
--   p_perfil:         vuelve a leer el perfil de un usuario ACTIVO
--                     (la aplicacion lo usa para detectar cuentas
--                     bloqueadas o desactivadas durante una sesion).
-- Nunca devuelve hash, sal ni intentos. Credenciales invalidas, cuenta
-- inexistente, bloqueada o inactiva se devuelven igual (id NULL): la
-- aplicacion no debe revelar cual de los casos ocurrio. El motivo real
-- queda en bitacora_acceso_app (lo registra f_autenticar).
-- Re-ejecutable (CREATE OR REPLACE). No hace COMMIT ni ROLLBACK
-- (f_autenticar es autonoma y confirma su propio registro).
-- Se ejecuta despues de 12_seguridad.sh, que crea rol_app.
-- ============================================================
ALTER SESSION SET CONTAINER = FREEPDB1;
ALTER SESSION SET CURRENT_SCHEMA = combustible;
SET DEFINE OFF
SET SERVEROUTPUT ON

CREATE OR REPLACE PACKAGE pkg_acceso AUTHID DEFINER AS
  -- p_id_usuario es NULL si no se pudo iniciar sesion; los demas OUT quedan NULL.
  PROCEDURE p_iniciar_sesion(
    p_username    IN  VARCHAR2,
    p_clave       IN  VARCHAR2,
    p_ip          IN  VARCHAR2,
    p_id_usuario  OUT NUMBER,
    p_nombre      OUT VARCHAR2,
    p_rol         OUT VARCHAR2,
    p_id_estacion OUT NUMBER,
    p_estacion    OUT VARCHAR2);

  -- Perfil de un usuario solo si sigue ACTIVO; si no, p_nombre queda NULL.
  PROCEDURE p_perfil(
    p_id_usuario  IN  NUMBER,
    p_nombre      OUT VARCHAR2,
    p_rol         OUT VARCHAR2,
    p_id_estacion OUT NUMBER,
    p_estacion    OUT VARCHAR2);
END pkg_acceso;
/
SHOW ERRORS

CREATE OR REPLACE PACKAGE BODY pkg_acceso AS

  PROCEDURE p_perfil(
    p_id_usuario  IN  NUMBER,
    p_nombre      OUT VARCHAR2,
    p_rol         OUT VARCHAR2,
    p_id_estacion OUT NUMBER,
    p_estacion    OUT VARCHAR2) IS
  BEGIN
    p_nombre := NULL; p_rol := NULL; p_id_estacion := NULL; p_estacion := NULL;
    BEGIN
      SELECT u.username, u.rol, u.id_estacion, e.nombre
        INTO p_nombre, p_rol, p_id_estacion, p_estacion
        FROM usuario_app u
        LEFT JOIN estacion e ON e.id_estacion = u.id_estacion
       WHERE u.id_usuario = p_id_usuario
         AND u.estado = 'ACTIVO';
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        NULL;   -- no existe o ya no esta activo
    END;
  END p_perfil;

  PROCEDURE p_iniciar_sesion(
    p_username    IN  VARCHAR2,
    p_clave       IN  VARCHAR2,
    p_ip          IN  VARCHAR2,
    p_id_usuario  OUT NUMBER,
    p_nombre      OUT VARCHAR2,
    p_rol         OUT VARCHAR2,
    p_id_estacion OUT NUMBER,
    p_estacion    OUT VARCHAR2) IS
  BEGIN
    p_id_usuario := NULL; p_nombre := NULL; p_rol := NULL; p_id_estacion := NULL; p_estacion := NULL;
    BEGIN
      p_id_usuario := pkg_usuarios.f_autenticar(p_username, p_clave, p_ip);
    EXCEPTION
      WHEN OTHERS THEN
        IF SQLCODE = -20013 THEN   -- cuenta bloqueada o inactiva: mismo resultado que clave incorrecta
          p_id_usuario := NULL;
        ELSE
          RAISE;
        END IF;
    END;
    IF p_id_usuario IS NOT NULL THEN
      p_perfil(p_id_usuario, p_nombre, p_rol, p_id_estacion, p_estacion);
      IF p_nombre IS NULL THEN
        p_id_usuario := NULL;      -- dejo de estar activo entre la clave y la lectura
      END IF;
    END IF;
  END p_iniciar_sesion;

END pkg_acceso;
/
SHOW ERRORS

-- ------------------------------------------------------------
-- Permisos: rol_app solo ejecuta pkg_acceso (no pkg_usuarios).
-- ------------------------------------------------------------
GRANT EXECUTE ON pkg_acceso TO rol_app;

-- ------------------------------------------------------------
-- Verificacion. f_autenticar es autonoma y deja registro en la
-- bitacora, asi que aqui no se la invoca: el inicio de sesion se prueba
-- de punta a punta desde la aplicacion (App/README.md, seccion Pruebas).
-- ------------------------------------------------------------
DECLARE
  l_n  NUMBER;
  l_nom VARCHAR2(30);
  l_rol VARCHAR2(15);
  l_ide NUMBER;
  l_est VARCHAR2(150);

  PROCEDURE chequear(p_nombre IN VARCHAR2, p_ok IN BOOLEAN) IS
  BEGIN
    IF p_ok THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre);
    ELSE
      RAISE_APPLICATION_ERROR(-20999, '13_pkg_acceso: FALLO ' || p_nombre);
    END IF;
  END chequear;
BEGIN
  SELECT COUNT(*) INTO l_n FROM all_objects
   WHERE owner = 'COMBUSTIBLE' AND object_name = 'PKG_ACCESO' AND status = 'VALID';
  chequear('pkg_acceso (especificacion y cuerpo) VALID', l_n = 2);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND owner = 'COMBUSTIBLE' AND table_name = 'PKG_ACCESO' AND privilege = 'EXECUTE';
  chequear('rol_app ejecuta pkg_acceso', l_n = 1);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND table_name = 'PKG_USUARIOS';
  chequear('rol_app no tiene acceso a pkg_usuarios', l_n = 0);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND privilege = 'EXECUTE' AND table_name NOT IN ('PKG_ACCESO', 'PKG_GESTION', 'PKG_ABASTECIMIENTO', 'PKG_SEGUIMIENTO', 'PKG_FLOTA');
  chequear('rol_app no ejecuta ningun otro objeto (solo pkg_acceso, pkg_gestion, pkg_abastecimiento, pkg_seguimiento y pkg_flota)', l_n = 0);

  -- Un usuario inexistente no devuelve perfil (no escribe nada)
  pkg_acceso.p_perfil(-1, l_nom, l_rol, l_ide, l_est);
  chequear('p_perfil de un usuario inexistente devuelve NULL', l_nom IS NULL AND l_rol IS NULL);

  DBMS_OUTPUT.PUT_LINE('OK    pkg_acceso configurado');
END;
/
EXIT
