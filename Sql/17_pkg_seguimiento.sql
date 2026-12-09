-- ============================================================
-- 17_pkg_seguimiento.sql
-- Seguimiento de alertas desde la aplicacion.
-- Contiene:
--   * v_catalogo_regla_alerta: reglas de anomalia (para el filtro de la bandeja).
--   * v_resumen_alerta_estado: alertas por dia de deteccion, estacion, regla y
--     gravedad, contadas por estado de gestion. Es la unica fuente del rol
--     ANALISTA para alertas: sin placas, personas, vehiculos ni tickets.
--   * Paquete pkg_seguimiento: unica puerta de ESCRITURA de la aplicacion para
--     revisar alertas. Exige un FISCALIZADOR activo (pkg_deteccion tambien
--     admite al ADMIN, pero la politica de la aplicacion es que solo el
--     fiscalizador confirma o descarta), exige observacion para descartar,
--     fija el contexto de auditoria y delega en pkg_deteccion.p_revisar_alerta,
--     que bloquea la fila (FOR UPDATE) y usa la hora de Oracle: si dos
--     fiscalizadores revisan la misma alerta a la vez, gana la primera y la
--     segunda recibe el error -20008 "ya fue revisada".
-- Re-ejecutable. No hace COMMIT ni ROLLBACK: la aplicacion confirma al terminar.
-- Errores: -20031 observacion obligatoria para descartar,
--          -20032 quien llama no es un fiscalizador activo,
--          -20008 (de pkg_deteccion) alerta inexistente o ya revisada.
-- Se ejecuta despues de 06_pkg_deteccion.sql y 12_seguridad.sh.
-- ============================================================
ALTER SESSION SET CONTAINER = FREEPDB1;
ALTER SESSION SET CURRENT_SCHEMA = combustible;
SET DEFINE OFF
SET SERVEROUTPUT ON

CREATE OR REPLACE VIEW v_catalogo_regla_alerta AS
SELECT tr.codigo AS codigo_regla, tr.nombre, tr.evaluacion
  FROM tipo_regla tr
 WHERE tr.familia = 'ANOMALIA';

CREATE OR REPLACE VIEW v_resumen_alerta_estado AS
SELECT TRUNC(CAST(d.fecha_deteccion AS DATE)) AS dia,
       d.id_estacion,
       d.estacion,
       d.codigo_regla,
       d.gravedad,
       d.orden_gravedad,
       d.bloqueante,
       COUNT(*)                                                         AS total,
       SUM(CASE WHEN d.estado_gestion = 'PENDIENTE'  THEN 1 ELSE 0 END) AS pendientes,
       SUM(CASE WHEN d.estado_gestion = 'ATENDIDA'   THEN 1 ELSE 0 END) AS atendidas,
       SUM(CASE WHEN d.estado_gestion = 'DESCARTADA' THEN 1 ELSE 0 END) AS descartadas
  FROM v_alerta_detalle d
 GROUP BY TRUNC(CAST(d.fecha_deteccion AS DATE)), d.id_estacion, d.estacion,
          d.codigo_regla, d.gravedad, d.orden_gravedad, d.bloqueante;

GRANT SELECT ON v_catalogo_regla_alerta TO rol_app;
GRANT SELECT ON v_resumen_alerta_estado TO rol_app;

CREATE OR REPLACE PACKAGE pkg_seguimiento AUTHID DEFINER AS
  -- p_resultado: CONFIRMADA o FALSO_POSITIVO (descartar). La observacion es opcional al confirmar.
  PROCEDURE p_revisar(
    p_usuario     IN NUMBER,
    p_id_alerta   IN NUMBER,
    p_resultado   IN VARCHAR2,
    p_observacion IN VARCHAR2 DEFAULT NULL);
END pkg_seguimiento;
/
SHOW ERRORS

CREATE OR REPLACE PACKAGE BODY pkg_seguimiento AS

  PROCEDURE p_revisar(
    p_usuario     IN NUMBER,
    p_id_alerta   IN NUMBER,
    p_resultado   IN VARCHAR2,
    p_observacion IN VARCHAR2 DEFAULT NULL) IS
    l_n   NUMBER;
    l_obs VARCHAR2(4000) := TRIM(p_observacion);
  BEGIN
    SELECT COUNT(*) INTO l_n FROM usuario_app
     WHERE id_usuario = p_usuario AND rol = 'FISCALIZADOR' AND estado = 'ACTIVO';
    IF l_n = 0 THEN
      RAISE_APPLICATION_ERROR(-20032, 'Solo un fiscalizador activo puede revisar alertas');
    END IF;
    IF p_resultado = 'FALSO_POSITIVO' AND l_obs IS NULL THEN
      RAISE_APPLICATION_ERROR(-20031, 'Para descartar una alerta escriba una observacion');
    END IF;

    pkg_usuarios.p_fijar_contexto(p_usuario);
    -- fecha NULL = SYSTIMESTAMP de Oracle
    pkg_deteccion.p_revisar_alerta(p_id_alerta, p_resultado, p_usuario, l_obs, NULL);
    pkg_usuarios.p_limpiar_contexto;
  EXCEPTION
    WHEN OTHERS THEN
      pkg_usuarios.p_limpiar_contexto;
      RAISE;
  END p_revisar;

END pkg_seguimiento;
/
SHOW ERRORS

GRANT EXECUTE ON pkg_seguimiento TO rol_app;

-- ------------------------------------------------------------
-- Verificacion (SAVEPOINT, se deshace)
-- ------------------------------------------------------------
DECLARE
  l_n      NUMBER;
  l_fisc   NUMBER;
  l_admin  NUMBER;
  l_a1     NUMBER;
  l_a2     NUMBER;
  l_a3     NUMBER;
  l_est    alerta.estado_revision%TYPE;
  l_res    alerta.resultado_revision%TYPE;
  l_obs    alerta.observacion_revision%TYPE;

  PROCEDURE chequear(p_nombre IN VARCHAR2, p_ok IN BOOLEAN) IS
  BEGIN
    IF p_ok THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre);
    ELSE
      RAISE_APPLICATION_ERROR(-20999, '17_pkg_seguimiento: FALLO ' || p_nombre);
    END IF;
  END chequear;

  PROCEDURE espera(p_nombre IN VARCHAR2, p_esperado IN NUMBER, p_obtenido IN NUMBER) IS
  BEGIN
    IF p_esperado = p_obtenido THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre || ' (' || p_esperado || ')');
    ELSE
      RAISE_APPLICATION_ERROR(-20999, '17_pkg_seguimiento: FALLO ' || p_nombre
                                      || ' (esperado ' || p_esperado || ', obtenido ' || p_obtenido || ')');
    END IF;
  END espera;
BEGIN
  SELECT COUNT(*) INTO l_n FROM all_objects
   WHERE owner = 'COMBUSTIBLE' AND status = 'VALID'
     AND ((object_name = 'PKG_SEGUIMIENTO' AND object_type IN ('PACKAGE', 'PACKAGE BODY'))
          OR (object_type = 'VIEW' AND object_name IN ('V_CATALOGO_REGLA_ALERTA', 'V_RESUMEN_ALERTA_ESTADO')));
  chequear('paquete (2) y 2 vistas VALID', l_n = 4);
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND owner = 'COMBUSTIBLE'
     AND ((table_name = 'PKG_SEGUIMIENTO' AND privilege = 'EXECUTE')
          OR (table_name IN ('V_CATALOGO_REGLA_ALERTA', 'V_RESUMEN_ALERTA_ESTADO') AND privilege = 'SELECT'));
  chequear('rol_app: EXECUTE pkg_seguimiento y SELECT en las 2 vistas', l_n = 3);
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs WHERE grantee = 'ROL_APP' AND table_name = 'PKG_DETECCION';
  chequear('rol_app no accede a pkg_deteccion', l_n = 0);
  SELECT COUNT(*) INTO l_n FROM all_tab_columns
   WHERE owner = 'COMBUSTIBLE' AND table_name = 'V_RESUMEN_ALERTA_ESTADO'
     AND (column_name LIKE '%PLACA%' OR column_name LIKE '%PERSONA%' OR column_name LIKE '%TICKET%'
          OR column_name LIKE '%VEHICULO%' OR column_name LIKE '%TRANSACCION%');
  chequear('el resumen de alertas no expone datos individuales', l_n = 0);

  SAVEPOINT sp_17;
  pkg_usuarios.p_crear_usuario('tst_sfisc', 'Prueba_2026x', 'FISCALIZADOR', p_id_usuario => l_fisc);
  pkg_usuarios.p_crear_usuario('tst_sadm', 'Prueba_2026x', 'ADMIN', p_id_usuario => l_admin);

  -- una alerta de transaccion y una de estacion, pendientes
  SELECT MIN(id_alerta) INTO l_a1 FROM alerta WHERE estado_revision = 'PENDIENTE' AND id_transaccion IS NOT NULL;
  SELECT MIN(id_alerta) INTO l_a2 FROM alerta WHERE estado_revision = 'PENDIENTE' AND id_transaccion IS NULL;
  SELECT MAX(id_alerta) INTO l_a3 FROM alerta WHERE estado_revision = 'PENDIENTE' AND id_transaccion IS NOT NULL;
  chequear('hay alertas pendientes de transaccion y de estacion para probar', l_a1 IS NOT NULL AND l_a2 IS NOT NULL AND l_a3 <> l_a1);

  -- Permisos: el ADMIN no revisa por esta puerta; un usuario inexistente tampoco
  BEGIN pkg_seguimiento.p_revisar(l_admin, l_a1, 'CONFIRMADA', NULL);
        chequear('rechaza al administrador', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza al administrador', -20032, SQLCODE); END;
  BEGIN pkg_seguimiento.p_revisar(-1, l_a1, 'CONFIRMADA', NULL);
        chequear('rechaza un usuario inexistente', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza un usuario inexistente', -20032, SQLCODE); END;

  -- Descartar exige observacion con texto
  BEGIN pkg_seguimiento.p_revisar(l_fisc, l_a1, 'FALSO_POSITIVO', NULL);
        chequear('descartar sin observacion', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('descartar sin observacion se rechaza', -20031, SQLCODE); END;
  BEGIN pkg_seguimiento.p_revisar(l_fisc, l_a1, 'FALSO_POSITIVO', '   ');
        chequear('descartar con observacion en blanco', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('descartar con observacion en blanco se rechaza', -20031, SQLCODE); END;
  SELECT estado_revision INTO l_est FROM alerta WHERE id_alerta = l_a1;
  chequear('los rechazos no cambian la alerta', l_est = 'PENDIENTE');

  -- Confirmar sin observacion (opcional) y con la hora de Oracle
  pkg_seguimiento.p_revisar(l_fisc, l_a1, 'CONFIRMADA', NULL);
  SELECT COUNT(*) INTO l_n FROM alerta
   WHERE id_alerta = l_a1 AND estado_revision = 'REVISADA' AND resultado_revision = 'CONFIRMADA'
     AND id_usuario_revision = l_fisc AND observacion_revision IS NULL
     AND fecha_revision > SYSTIMESTAMP - INTERVAL '5' MINUTE;
  chequear('confirmar sin observacion: queda revisada con revisor y fecha de Oracle', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM bitacora_operacion WHERE tabla = 'ALERTA' AND usuario_app = 'tst_sfisc' AND modulo = 'APP_COMBUSTIBLE';
  chequear('la bitacora registra al fiscalizador', l_n >= 1);
  chequear('el contexto de auditoria se limpia', SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER') IS NULL);

  -- Una alerta ya revisada no se revisa de nuevo ni se pisa
  BEGIN pkg_seguimiento.p_revisar(l_fisc, l_a1, 'FALSO_POSITIVO', 'otra opinion');
        chequear('revisar dos veces', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('una alerta revisada no se revisa de nuevo', -20008, SQLCODE); END;
  SELECT COUNT(*) INTO l_n FROM alerta WHERE id_alerta = l_a1 AND resultado_revision = 'CONFIRMADA';
  chequear('se conserva la primera revision', l_n = 1);

  -- Descartar con observacion; alerta de estacion (sin ticket)
  pkg_seguimiento.p_revisar(l_fisc, l_a3, 'FALSO_POSITIVO', '  Error de lectura del surtidor  ');
  SELECT resultado_revision, observacion_revision INTO l_res, l_obs FROM alerta WHERE id_alerta = l_a3;
  chequear('descartar con observacion (se guarda recortada)', l_res = 'FALSO_POSITIVO' AND l_obs = 'Error de lectura del surtidor');
  pkg_seguimiento.p_revisar(l_fisc, l_a2, 'CONFIRMADA', 'Conciliado con YPFB');
  SELECT COUNT(*) INTO l_n FROM alerta WHERE id_alerta = l_a2 AND id_transaccion IS NULL AND estado_revision = 'REVISADA';
  chequear('alerta de estacion sin ticket: se revisa igual', l_n = 1);
  BEGIN pkg_seguimiento.p_revisar(l_fisc, -1, 'CONFIRMADA', NULL);
        chequear('alerta inexistente', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('alerta inexistente', -20008, SQLCODE); END;

  ROLLBACK TO sp_17;
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE username LIKE 'tst\_s%' ESCAPE '\';
  chequear('no quedaron datos de prueba', l_n = 0);
  DBMS_OUTPUT.PUT_LINE('OK    pkg_seguimiento configurado');
EXCEPTION
  WHEN OTHERS THEN
    ROLLBACK;
    RAISE;
END;
/
EXIT
