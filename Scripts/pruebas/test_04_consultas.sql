-- ============================================================
-- test_04_consultas.sql
-- Pruebas de consultas analiticas y de consistencia de los datos:
--   C01 a C09: las vistas del dashboard, los agregados, las funciones
--     analiticas (RANK, LAG, RATIO_TO_REPORT), HAVING, las vistas
--     materializadas y las funciones de pkg_analisis devuelven lo mismo
--     que un calculo independiente sobre las tablas.
--   I1 a I9: invariantes del modelo (deben dar 0 filas).
-- Solo lee: no modifica datos.
-- Uso: Scripts/pruebas/ejecutar_pruebas.sh
--      o Scripts/conectar.sh < Scripts/pruebas/test_04_consultas.sql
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
  g_ok    PLS_INTEGER := 0;
  g_fallo PLS_INTEGER := 0;
  l_n     NUMBER;
  l_m     NUMBER;
  l_veh   NUMBER;
  l_txt   VARCHAR2(4000);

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

  -- Invariante: la consulta debe devolver 0
  PROCEDURE invariante(p_id IN VARCHAR2, p_txt IN VARCHAR2, p_sql IN VARCHAR2) IS
    l_c NUMBER;
  BEGIN
    EXECUTE IMMEDIATE p_sql INTO l_c;
    chequear(p_id, p_txt || ' = 0', l_c = 0, l_c);
  EXCEPTION
    WHEN OTHERS THEN fallo(p_id, p_txt, SQLERRM);
  END invariante;
BEGIN
  -- C01 Las vistas de los 9 indicadores y las situaciones criticas tienen datos
  FOR v IN (SELECT column_value AS vista FROM TABLE(SYS.ODCIVARCHAR2LIST(
              'V_IND_CONSUMO_SOBRE_ESPERADO', 'V_IND_CONSUMO_CILINDRADA', 'V_IND_CONCENTRACION_PROPIETARIO',
              'V_IND_CONTROL_VOLUMETRICO', 'V_IND_AUTONOMIA', 'V_IND_INCREMENTO_VENTAS',
              'V_IND_ANOMALIAS_REGLA', 'V_IND_GESTION_ALERTAS', 'V_IND_COMPORTAMIENTO_TEMPORAL',
              'V_SITUACIONES_CRITICAS'))) LOOP
    BEGIN
      EXECUTE IMMEDIATE 'SELECT COUNT(*) FROM ' || v.vista INTO l_n;
      chequear('C01', LOWER(v.vista) || ' devuelve filas (' || l_n || ')', l_n > 0, l_n);
    EXCEPTION
      WHEN OTHERS THEN fallo('C01', LOWER(v.vista), SQLERRM);
    END;
  END LOOP;

  -- C02 Agregados por estacion: suman todas las operaciones
  SELECT SUM(operaciones_aprobadas + operaciones_bloqueadas) INTO l_n FROM v_rendimiento_estacion;
  SELECT COUNT(*) INTO l_m FROM transaccion;
  chequear('C02', 'v_rendimiento_estacion suma todas las operaciones (' || l_m || ')', l_n = l_m, l_n || ' de ' || l_m);
  SELECT SUM(total) INTO l_n FROM v_resumen_anomalias;
  SELECT COUNT(*) INTO l_m FROM alerta;
  chequear('C02', 'v_resumen_anomalias suma todas las alertas (' || l_m || ')', l_n = l_m, l_n || ' de ' || l_m);

  -- C03 RATIO_TO_REPORT: la participacion de las reglas suma 100 % cada mes
  SELECT COUNT(*) INTO l_n FROM (
    SELECT mes FROM v_ind_anomalias_regla GROUP BY mes HAVING ABS(SUM(participacion_porcentaje) - 100) > 0.1);
  chequear('C03', 'participacion de las reglas suma 100 % en cada mes', l_n = 0, l_n || ' meses distintos');
  SELECT COUNT(*) INTO l_n FROM (
    SELECT mes, tipo_vehiculo FROM v_ind_consumo_cilindrada
     GROUP BY mes, tipo_vehiculo HAVING ABS(SUM(participacion_porcentaje) - 100) > 0.1);
  chequear('C03', 'participacion de las categorias suma 100 % por mes y tipo', l_n = 0, l_n || ' grupos distintos');

  -- C04 RANK: el puesto 1 de cada mes es la regla con mas alertas
  SELECT COUNT(*) INTO l_n FROM v_ind_anomalias_regla x
   WHERE x.puesto = 1 AND x.total <> (SELECT MAX(y.total) FROM v_ind_anomalias_regla y WHERE y.mes = x.mes);
  chequear('C04', 'el puesto 1 de cada mes tiene el mayor numero de alertas', l_n = 0, l_n);

  -- C05 LAG: el total del mes anterior es el del mes anterior de la misma regla
  SELECT COUNT(*) INTO l_n FROM v_ind_anomalias_regla x
    JOIN v_ind_anomalias_regla p ON p.codigo_regla = x.codigo_regla AND p.mes = ADD_MONTHS(x.mes, -1)
   WHERE x.total_mes_anterior <> p.total;
  chequear('C05', 'total_mes_anterior coincide con el mes anterior de cada regla', l_n = 0, l_n);

  -- C06 HAVING: el detalle de concentracion solo trae personas sobre el umbral
  SELECT COUNT(*) INTO l_n FROM v_concentracion_persona_semana WHERE nro_vehiculos <= umbral;
  chequear('C06', 'v_concentracion_persona_semana solo trae personas sobre el umbral', l_n = 0, l_n);
  SELECT COUNT(*) INTO l_n FROM v_concentracion_persona_semana;
  SELECT COUNT(*) INTO l_m FROM (
    SELECT TRUNC(CAST(t.fecha_hora AS DATE), 'IW'), t.id_persona
      FROM transaccion t JOIN carga_vehicular cv ON cv.id_transaccion = t.id_transaccion
     WHERE t.estado = 'APROBADA'
     GROUP BY TRUNC(CAST(t.fecha_hora AS DATE), 'IW'), t.id_persona
    HAVING COUNT(DISTINCT cv.id_vehiculo) > 3);
  chequear('C06', 'mismo numero de casos que el calculo directo con HAVING (' || l_m || ')', l_n = l_m, l_n);

  -- C07 Vistas materializadas: frescas e iguales a la consulta de origen
  SELECT COUNT(*) INTO l_n FROM all_mviews WHERE owner = 'COMBUSTIBLE' AND staleness <> 'FRESH';
  chequear('C07', 'las 2 vistas materializadas estan al dia (FRESH)', l_n = 0, l_n);
  SELECT SUM(vendido) INTO l_n FROM mv_ventas_estacion_dia;
  SELECT SUM(cantidad_total) INTO l_m FROM transaccion WHERE estado = 'APROBADA';
  chequear('C07', 'mv_ventas_estacion_dia suma lo vendido en operaciones aprobadas', l_n = l_m, l_n || ' de ' || l_m);

  -- C08 pkg_analisis coincide con el calculo directo
  SELECT MAX(cv.id_vehiculo) KEEP (DENSE_RANK LAST ORDER BY COUNT(*)) INTO l_veh
    FROM carga_vehicular cv GROUP BY cv.id_vehiculo;
  SELECT NVL(SUM(t.cantidad_total), 0) INTO l_m
    FROM transaccion t JOIN carga_vehicular cv ON cv.id_transaccion = t.id_transaccion
   WHERE cv.id_vehiculo = l_veh AND t.estado = 'APROBADA'
     AND t.fecha_hora >= DATE '2026-09-01' AND t.fecha_hora < DATE '2026-10-01';
  l_n := pkg_analisis.f_consumo_acumulado(l_veh, DATE '2026-09-01', DATE '2026-10-01');
  chequear('C08', 'f_consumo_acumulado de un vehiculo en septiembre = suma directa (' || l_m || ')', l_n = l_m, l_n);
  l_n := pkg_analisis.f_diferencia_consumo(l_veh, DATE '2026-09-01', DATE '2026-10-01');
  l_m := pkg_analisis.f_consumo_acumulado(l_veh, DATE '2026-09-01', DATE '2026-10-01')
         - pkg_analisis.f_consumo_esperado(l_veh, DATE '2026-09-01', DATE '2026-10-01');
  chequear('C08', 'f_diferencia_consumo = consumo real - consumo esperado', l_n = l_m, l_n || ' vs ' || l_m);
  -- falso positivo -> DESCARTADA; el resto -> CRITICA, ALTA, MEDIA o BAJA
  SELECT COUNT(*) INTO l_n FROM (SELECT id_alerta, resultado_revision FROM alerta FETCH FIRST 500 ROWS ONLY) a
   WHERE CASE WHEN a.resultado_revision = 'FALSO_POSITIVO'
              THEN DECODE(pkg_analisis.f_clasificar_alerta(a.id_alerta), 'DESCARTADA', 1, 0)
              ELSE CASE WHEN pkg_analisis.f_clasificar_alerta(a.id_alerta) IN ('CRITICA', 'ALTA', 'MEDIA', 'BAJA')
                        THEN 1 ELSE 0 END
         END = 0;
  chequear('C08', 'f_clasificar_alerta: falso positivo -> DESCARTADA; el resto -> CRITICA, ALTA, MEDIA o BAJA',
           l_n = 0, l_n);

  -- C09 Comparacion de periodos del dashboard: variacion = actual - anterior
  SELECT COUNT(*) INTO l_n FROM v_ind_consumo_sobre_esperado
   WHERE porcentaje_mes_anterior IS NOT NULL
     AND ABS(variacion_puntos - (porcentaje_sobre_50 - porcentaje_mes_anterior)) > 0.001;
  chequear('C09', 'variacion_puntos = porcentaje del mes - porcentaje del mes anterior', l_n = 0, l_n);

  -- I1 a I9 Invariantes del modelo -------------------------------------------
  invariante('I1', 'operaciones APROBADA cuyo total no suma su detalle',
    'SELECT COUNT(*) FROM transaccion t WHERE t.estado = ''APROBADA'' AND t.cantidad_total <>'
    || ' (SELECT NVL(SUM(d.cantidad), 0) FROM detalle_transaccion d WHERE d.id_transaccion = t.id_transaccion)');
  invariante('I2', 'operaciones BLOQUEADA con detalle de precios',
    'SELECT COUNT(*) FROM transaccion t WHERE t.estado = ''BLOQUEADA'''
    || ' AND EXISTS (SELECT 1 FROM detalle_transaccion d WHERE d.id_transaccion = t.id_transaccion)');
  invariante('I3', 'operaciones cuya especializacion no coincide con su tipo',
    'SELECT COUNT(*) FROM transaccion t WHERE'
    || ' (t.tipo_transaccion = ''VEHICULAR'' AND (NOT EXISTS (SELECT 1 FROM carga_vehicular c WHERE c.id_transaccion = t.id_transaccion)'
    || '   OR EXISTS (SELECT 1 FROM compra_bidon b WHERE b.id_transaccion = t.id_transaccion)))'
    || ' OR (t.tipo_transaccion = ''BIDON'' AND (NOT EXISTS (SELECT 1 FROM compra_bidon b WHERE b.id_transaccion = t.id_transaccion)'
    || '   OR EXISTS (SELECT 1 FROM carga_vehicular c WHERE c.id_transaccion = t.id_transaccion)))');
  invariante('I4', 'alertas de reglas que no son de anomalia',
    'SELECT COUNT(*) FROM alerta a JOIN regla r ON r.id_regla = a.id_regla'
    || ' JOIN tipo_regla tr ON tr.id_tipo_regla = r.id_tipo_regla WHERE tr.familia <> ''ANOMALIA''');
  invariante('I5', 'versiones de una misma regla con vigencias solapadas',
    'SELECT COUNT(*) FROM regla a JOIN regla b ON a.id_tipo_regla = b.id_tipo_regla AND a.id_regla < b.id_regla'
    || ' AND DECODE(a.id_tipo_vehiculo, b.id_tipo_vehiculo, 1, 0) = 1 AND DECODE(a.id_combustible, b.id_combustible, 1, 0) = 1'
    || ' AND DECODE(a.id_tipo_periodo, b.id_tipo_periodo, 1, 0) = 1 AND DECODE(a.solo_fronteriza, b.solo_fronteriza, 1, 0) = 1'
    || ' AND DECODE(a.id_categoria_cilindrada, b.id_categoria_cilindrada, 1, 0) = 1'
    || ' AND DECODE(a.id_departamento, b.id_departamento, 1, 0) = 1'
    || ' WHERE a.fecha_inicio < NVL(b.fecha_fin, DATE ''9999-12-31'') AND b.fecha_inicio < NVL(a.fecha_fin, DATE ''9999-12-31'')');
  invariante('I6', 'reglas de anomalia sin gravedad',
    'SELECT COUNT(*) FROM regla r JOIN tipo_regla tr ON tr.id_tipo_regla = r.id_tipo_regla'
    || ' WHERE tr.familia = ''ANOMALIA'' AND r.gravedad IS NULL');
  invariante('I7', 'operaciones BLOQUEADA sin una alerta que bloquee',
    'SELECT COUNT(*) FROM transaccion t WHERE t.estado = ''BLOQUEADA'' AND NOT EXISTS ('
    || ' SELECT 1 FROM alerta a JOIN regla r ON r.id_regla = a.id_regla JOIN tipo_regla tr ON tr.id_tipo_regla = r.id_tipo_regla'
    || ' WHERE a.id_transaccion = t.id_transaccion AND tr.familia = ''ANOMALIA'' AND tr.evaluacion = ''TRANSACCION'''
    || ' AND r.gravedad = ''ALTA'')');
  invariante('I8', 'operaciones APROBADA con una alerta que debio bloquear',
    'SELECT COUNT(*) FROM transaccion t WHERE t.estado = ''APROBADA'' AND EXISTS ('
    || ' SELECT 1 FROM alerta a JOIN regla r ON r.id_regla = a.id_regla JOIN tipo_regla tr ON tr.id_tipo_regla = r.id_tipo_regla'
    || ' WHERE a.id_transaccion = t.id_transaccion AND tr.familia = ''ANOMALIA'' AND tr.evaluacion = ''TRANSACCION'''
    || ' AND r.gravedad = ''ALTA'')');
  invariante('I9', 'operaciones APROBADA sin detalle de precios',
    'SELECT COUNT(*) FROM transaccion t WHERE t.estado = ''APROBADA'''
    || ' AND NOT EXISTS (SELECT 1 FROM detalle_transaccion d WHERE d.id_transaccion = t.id_transaccion)');

  DBMS_OUTPUT.PUT_LINE('RESUMEN test_04_consultas: ' || g_ok || ' OK, ' || g_fallo || ' FALLO');
EXCEPTION
  WHEN OTHERS THEN
    DBMS_OUTPUT.PUT_LINE('C01  FALLO  error inesperado en la prueba -> ' || SQLERRM);
    DBMS_OUTPUT.PUT_LINE('RESUMEN test_04_consultas: ' || g_ok || ' OK, ' || (g_fallo + 1) || ' FALLO');
END;
/
EXIT
