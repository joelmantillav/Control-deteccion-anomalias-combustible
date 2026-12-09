-- ============================================================
-- 16_historial.sql
-- Vistas de lectura del historial de consumo para la aplicacion.
--   v_resumen_alertas_dia: por dia, estacion y combustible, cuantas
--     operaciones activaron al menos una regla (cada operacion cuenta una
--     sola vez aunque haya activado varias). Complementa a
--     v_resumen_reglas_dia (que cuenta por regla) y a
--     v_resumen_operaciones_dia (15_pkg_abastecimiento.sql).
-- Las tres vistas agregadas son las unicas que usa el rol ANALISTA: no
-- tienen personas, documentos, placas, vehiculos ni tickets. El historial
-- individual (v_historial_carga) y la ficha (v_ficha_operacion) quedan
-- para OPERADOR (solo su estacion), ADMIN y FISCALIZADOR; esa separacion
-- la aplica la aplicacion en cada consulta y en cada ruta.
-- Re-ejecutable (CREATE OR REPLACE). Se ejecuta despues de 15_pkg_abastecimiento.sql.
-- ============================================================
ALTER SESSION SET CONTAINER = FREEPDB1;
ALTER SESSION SET CURRENT_SCHEMA = combustible;
SET DEFINE OFF
SET SERVEROUTPUT ON

CREATE OR REPLACE VIEW v_resumen_alertas_dia AS
SELECT TRUNC(CAST(t.fecha_hora AS DATE)) AS dia,
       e.id_estacion,
       e.nombre                          AS estacion,
       c.id_combustible,
       c.nombre                          AS combustible,
       u.simbolo                         AS unidad,
       COUNT(DISTINCT a.id_transaccion)  AS operaciones_con_alerta,
       COUNT(DISTINCT CASE WHEN t.estado = 'BLOQUEADA' THEN a.id_transaccion END) AS bloqueadas_con_alerta
  FROM alerta a
  JOIN transaccion t   ON t.id_transaccion = a.id_transaccion
  JOIN surtidor s      ON s.id_surtidor = t.id_surtidor
  JOIN estacion e      ON e.id_estacion = s.id_estacion
  JOIN combustible c   ON c.id_combustible = t.id_combustible
  JOIN unidad_medida u ON u.id_unidad = c.id_unidad
 GROUP BY TRUNC(CAST(t.fecha_hora AS DATE)), e.id_estacion, e.nombre,
          c.id_combustible, c.nombre, u.simbolo;

GRANT SELECT ON v_resumen_alertas_dia TO rol_app;

-- ------------------------------------------------------------
-- Verificacion
-- ------------------------------------------------------------
DECLARE
  l_n  NUMBER;
  l_a  NUMBER;
  l_b  NUMBER;

  PROCEDURE chequear(p_nombre IN VARCHAR2, p_ok IN BOOLEAN) IS
  BEGIN
    IF p_ok THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre);
    ELSE
      RAISE_APPLICATION_ERROR(-20999, '16_historial: FALLO ' || p_nombre);
    END IF;
  END chequear;
BEGIN
  SELECT COUNT(*) INTO l_n FROM all_objects
   WHERE owner = 'COMBUSTIBLE' AND object_type = 'VIEW' AND status = 'VALID'
     AND object_name IN ('V_RESUMEN_OPERACIONES_DIA', 'V_RESUMEN_REGLAS_DIA', 'V_RESUMEN_ALERTAS_DIA');
  chequear('las 3 vistas de resumen VALID', l_n = 3);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND privilege = 'SELECT' AND owner = 'COMBUSTIBLE'
     AND table_name IN ('V_RESUMEN_OPERACIONES_DIA', 'V_RESUMEN_REGLAS_DIA', 'V_RESUMEN_ALERTAS_DIA');
  chequear('rol_app lee las 3 vistas de resumen', l_n = 3);

  -- Las vistas agregadas no exponen datos individuales
  SELECT COUNT(*) INTO l_n FROM all_tab_columns
   WHERE owner = 'COMBUSTIBLE'
     AND table_name IN ('V_RESUMEN_OPERACIONES_DIA', 'V_RESUMEN_REGLAS_DIA', 'V_RESUMEN_ALERTAS_DIA')
     AND (column_name LIKE '%PLACA%' OR column_name LIKE '%PERSONA%' OR column_name LIKE '%TICKET%'
          OR column_name LIKE '%VEHICULO%' OR column_name LIKE '%TRANSACCION%' OR column_name LIKE '%DOCUMENTO%');
  chequear('los resumenes no tienen placas, personas, vehiculos ni tickets', l_n = 0);

  -- Cada operacion se cuenta una vez: el resumen coincide con las tablas
  SELECT NVL(SUM(aprobadas), 0), NVL(SUM(bloqueadas), 0) INTO l_a, l_b FROM v_resumen_operaciones_dia;
  SELECT COUNT(*) INTO l_n FROM transaccion;
  chequear('aprobadas + bloqueadas del resumen = operaciones registradas', l_a + l_b = l_n);
  SELECT COUNT(*) INTO l_n FROM transaccion WHERE estado = 'APROBADA';
  chequear('aprobadas del resumen = aprobadas en transaccion', l_a = l_n);

  SELECT NVL(SUM(volumen_despachado), 0) INTO l_a FROM v_resumen_operaciones_dia;
  SELECT NVL(SUM(cantidad_total), 0) INTO l_b FROM transaccion WHERE estado = 'APROBADA';
  chequear('el volumen despachado suma solo las aprobadas', l_a = l_b);

  -- Una operacion con varias reglas cuenta una vez en "operaciones con alerta"
  SELECT NVL(SUM(operaciones_con_alerta), 0) INTO l_a FROM v_resumen_alertas_dia;
  SELECT COUNT(DISTINCT id_transaccion) INTO l_b FROM alerta WHERE id_transaccion IS NOT NULL;
  chequear('operaciones con alerta = transacciones distintas con alerta', l_a = l_b);
  SELECT NVL(SUM(operaciones), 0) INTO l_n FROM v_resumen_reglas_dia;
  chequear('la suma por regla no es menor que las operaciones distintas', l_n >= l_b);

  DBMS_OUTPUT.PUT_LINE('OK    historial configurado');
END;
/
EXIT
