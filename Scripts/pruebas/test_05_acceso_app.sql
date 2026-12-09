-- ============================================================
-- test_05_acceso_app.sql
-- Pruebas de autenticacion de la aplicacion (plan: T39):
--   politica de claves, bloqueo de la cuenta tras 5 intentos fallidos con
--   registro en bitacora_acceso_app, rechazo de una cuenta bloqueada y
--   desbloqueo por el administrador.
-- La autenticacion confirma sus intentos en una transaccion autonoma (para
-- que un ROLLBACK de quien llama no borre el rastro): por eso la prueba usa
-- la cuenta sintetica analista02 (su clave no la conoce nadie) y al final la
-- desbloquea con pkg_usuarios.p_desbloquear, como lo haria el administrador.
-- Quedan, a proposito, los 6 registros de la bitacora de accesos.
-- Uso: Scripts/pruebas/ejecutar_pruebas.sh
--      o Scripts/conectar.sh < Scripts/pruebas/test_05_acceso_app.sql
-- Autor: Joel Mantilla
-- Fecha: 2026-12-09
-- ============================================================
SET FEEDBACK OFF
SET DEFINE OFF
SET LINESIZE 250
ALTER SESSION SET CONTAINER = FREEPDB1;
ALTER SESSION SET CURRENT_SCHEMA = combustible;
-- SERVEROUTPUT despues de cambiar de contenedor (el cambio lo desactiva)
SET SERVEROUTPUT ON SIZE UNLIMITED FORMAT WRAPPED

DECLARE
  c_usuario CONSTANT VARCHAR2(30) := 'analista02';
  g_ok     PLS_INTEGER := 0;
  g_fallo  PLS_INTEGER := 0;
  l_id     NUMBER;
  l_res    NUMBER;
  l_n      NUMBER;
  l_antes  NUMBER;
  l_desde  TIMESTAMP;
  l_estado usuario_app.estado%TYPE;
  l_txt    VARCHAR2(400);
  l_nuevo  NUMBER;

  PROCEDURE ok(p_id IN VARCHAR2, p_txt IN VARCHAR2) IS
  BEGIN
    DBMS_OUTPUT.PUT_LINE(RPAD(p_id, 5) || 'OK     ' || p_txt);
    g_ok := g_ok + 1;
  END ok;

  PROCEDURE fallo(p_id IN VARCHAR2, p_txt IN VARCHAR2, p_motivo IN VARCHAR2) IS
  BEGIN
    DBMS_OUTPUT.PUT_LINE(RPAD(p_id, 5) || 'FALLO  ' || p_txt || ' -> ' || p_motivo);
    g_fallo := g_fallo + 1;
  END fallo;

  PROCEDURE chequear(p_id IN VARCHAR2, p_txt IN VARCHAR2, p_cond IN BOOLEAN, p_obtenido IN VARCHAR2 DEFAULT NULL) IS
  BEGIN
    IF p_cond THEN ok(p_id, p_txt);
    ELSE fallo(p_id, p_txt, NVL('obtenido: ' || p_obtenido, 'resultado distinto al esperado'));
    END IF;
  END chequear;
BEGIN
  -- Politica de claves de la aplicacion ---------------------------------------
  chequear('T39', 'clave corta rechazada por la politica', pkg_usuarios.f_validar_clave('abc123') IS NOT NULL);
  chequear('T39', 'clave sin numeros rechazada', pkg_usuarios.f_validar_clave('SoloLetrasAqui') IS NOT NULL);
  chequear('T39', 'clave de 10+ caracteres con letras y numeros aceptada',
           pkg_usuarios.f_validar_clave('Combustible2026') IS NULL);
  SAVEPOINT sp_clave;
  BEGIN
    pkg_usuarios.p_crear_usuario('tst_debil', 'abc', 'ANALISTA', NULL, NULL, l_nuevo);
    fallo('T39', 'crear un usuario con una clave debil', 'se acepto');
  EXCEPTION
    WHEN OTHERS THEN chequear('T39', 'crear un usuario con una clave debil (-20014)', SQLCODE = -20014, SQLCODE);
  END;
  ROLLBACK TO sp_clave;

  -- Bloqueo tras 5 intentos fallidos -----------------------------------------
  SELECT id_usuario INTO l_id FROM usuario_app WHERE username = c_usuario;
  UPDATE usuario_app SET estado = 'ACTIVO', intentos_fallidos = 0 WHERE id_usuario = l_id;   -- punto de partida
  COMMIT;
  l_desde := SYSTIMESTAMP;
  FOR i IN 1 .. 5 LOOP
    l_res := pkg_usuarios.f_autenticar(c_usuario, 'ClaveIncorrecta' || i, '10.0.0.99');
    IF i < 5 THEN
      SELECT estado INTO l_estado FROM usuario_app WHERE id_usuario = l_id;
      IF l_estado <> 'ACTIVO' THEN
        fallo('T39', 'la cuenta sigue ACTIVA despues de ' || i || ' intentos fallidos', l_estado);
      END IF;
    END IF;
  END LOOP;
  chequear('T39', 'ninguno de los 5 intentos con clave incorrecta inicia sesion', l_res IS NULL);
  SELECT estado INTO l_estado FROM usuario_app WHERE id_usuario = l_id;
  chequear('T39', 'tras 5 intentos fallidos la cuenta queda BLOQUEADA', l_estado = 'BLOQUEADO', l_estado);
  SELECT COUNT(*) INTO l_n FROM bitacora_acceso_app
   WHERE username = c_usuario AND exito = 'N' AND fecha_hora >= l_desde;
  chequear('T39', 'los 5 intentos quedan en la bitacora de accesos', l_n = 5, l_n);
  SELECT MAX(motivo) KEEP (DENSE_RANK LAST ORDER BY id_acceso) INTO l_txt FROM bitacora_acceso_app
   WHERE username = c_usuario AND fecha_hora >= l_desde;
  chequear('T39', 'el ultimo intento queda como CLAVE_INCORRECTA_CUENTA_BLOQUEADA',
           l_txt = 'CLAVE_INCORRECTA_CUENTA_BLOQUEADA', l_txt);
  BEGIN
    l_res := pkg_usuarios.f_autenticar(c_usuario, 'OtraClave2026', '10.0.0.99');
    fallo('T39', 'una cuenta bloqueada no puede iniciar sesion', 'no lanzo error');
  EXCEPTION
    WHEN OTHERS THEN chequear('T39', 'una cuenta bloqueada no puede iniciar sesion (-20013)', SQLCODE = -20013, SQLCODE);
  END;

  -- Desbloqueo por el administrador --------------------------------------------
  pkg_usuarios.p_desbloquear(l_id);
  COMMIT;
  SELECT estado || ' ' || intentos_fallidos INTO l_txt FROM usuario_app WHERE id_usuario = l_id;
  chequear('T39', 'el administrador desbloquea la cuenta (ACTIVO, 0 intentos)', l_txt = 'ACTIVO 0', l_txt);

  DBMS_OUTPUT.PUT_LINE('RESUMEN test_05_acceso_app: ' || g_ok || ' OK, ' || g_fallo || ' FALLO');
EXCEPTION
  WHEN OTHERS THEN
    ROLLBACK;
    UPDATE usuario_app SET estado = 'ACTIVO', intentos_fallidos = 0 WHERE username = c_usuario;
    COMMIT;
    DBMS_OUTPUT.PUT_LINE('T39  FALLO  error inesperado en la prueba -> ' || SQLERRM);
    DBMS_OUTPUT.PUT_LINE('RESUMEN test_05_acceso_app: ' || g_ok || ' OK, ' || (g_fallo + 1) || ' FALLO');
END;
/
EXIT
