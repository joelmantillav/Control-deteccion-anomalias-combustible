-- ============================================================
-- optimizacion.sql
-- Prueba de optimizacion (enunciado 3.11): consulta costosa, tiempo, plan
-- de ejecucion, problema, tecnica aplicada, nueva medicion y comparacion.
--
-- Caso 1 - REESCRITURA. Vista v_consumo_esperado_vs_real (indicadores 1 y 2
--   del dashboard). Antes llamaba a la funcion PL/SQL
--   pkg_reglas.f_consumo_esperado_dia una vez por vehiculo y mes (~11.000
--   llamadas, cada una con 4 consultas internas). El esperado depende solo
--   de (mes, tipo de vehiculo, categoria): la version actual pide la regla
--   en una subconsulta escalar con esas claves y Oracle la resuelve una vez
--   por combinacion (cache de subconsultas escalares). La consulta "antes"
--   es la definicion anterior de la vista, copiada aqui tal cual.
-- Caso 2 - INDICE. Top 10 de vehiculos por consumo en una semana, con el
--   indice ix_transaccion_fecha (fecha_hora, estado) invisible y visible.
--
-- Cada consulta se ejecuta una vez para calentar la cache y otra para medir
-- (tiempo y estadisticas de AUTOTRACE). Luego se muestra su plan real con
-- DBMS_XPLAN.DISPLAY_CURSOR (columnas Starts y A-Rows: cuantas veces se
-- ejecuto cada paso y cuantas filas produjo).
-- No modifica datos. El indice vuelve a quedar VISIBLE al terminar.
-- Uso: Scripts/optimizacion/ejecutar_optimizacion.sh
-- Autor: Joel Mantilla
-- Fecha: 2026-12-09
-- ============================================================
SET DEFINE OFF
SET FEEDBACK OFF
SET LINESIZE 200
SET PAGESIZE 200
SET TRIMSPOOL ON
ALTER SESSION SET CONTAINER = FREEPDB1;
ALTER SESSION SET CURRENT_SCHEMA = combustible;
ALTER SESSION SET STATISTICS_LEVEL = ALL;
ALTER INDEX ix_transaccion_fecha VISIBLE;
COLUMN plan_table_output FORMAT A190

PROMPT
PROMPT ################################################################
PROMPT # Caso 1 - Reescritura: consumo esperado por vehiculo y mes
PROMPT ################################################################
PROMPT
PROMPT === ANTES: funcion PL/SQL por fila (definicion anterior de la vista)
SET TERMOUT OFF
SELECT COUNT(*), SUM(consumo_esperado) FROM (
  SELECT x.id_vehiculo,
         x.placa,
         x.tipo_vehiculo,
         x.categoria_cilindrada,
         x.cilindrada,
         x.mes,
         x.nro_cargas,
         x.consumo_real,
         x.esperado_dia,
         x.dias,
         x.esperado_dia * x.dias                                   AS consumo_esperado,
         x.consumo_real - x.esperado_dia * x.dias                  AS diferencia,
         ROUND((x.consumo_real / NULLIF(x.esperado_dia * x.dias, 0) - 1) * 100, 2) AS porcentaje_sobre_esperado,
         CASE WHEN x.consumo_real > x.esperado_dia * x.dias * 1.5 THEN 'S' ELSE 'N' END AS supera_50
    FROM (SELECT c.id_vehiculo,
                 vd.placa,
                 vd.tipo_vehiculo,
                 vd.categoria_cilindrada,
                 vd.cilindrada,
                 c.mes,
                 c.nro_cargas,
                 c.consumo_real,
                 pkg_reglas.f_consumo_esperado_dia(c.id_vehiculo, CAST(c.mes AS TIMESTAMP)) AS esperado_dia,
                 LEAST(ADD_MONTHS(c.mes, 1), TRUNC(SYSDATE) + 1) - c.mes                 AS dias
            FROM (SELECT cv.id_vehiculo,
                         TRUNC(CAST(t.fecha_hora AS DATE), 'MM') AS mes,
                         COUNT(*)                                AS nro_cargas,
                         SUM(t.cantidad_total)                   AS consumo_real
                    FROM carga_vehicular cv
                    JOIN transaccion t ON t.id_transaccion = cv.id_transaccion
                   WHERE t.estado = 'APROBADA'
                   GROUP BY cv.id_vehiculo, TRUNC(CAST(t.fecha_hora AS DATE), 'MM')) c
            JOIN v_vehiculo_detalle vd ON vd.id_vehiculo = c.id_vehiculo) x
);
SET TERMOUT ON
SET TIMING ON
SET AUTOTRACE ON STATISTICS
SELECT COUNT(*) AS filas, SUM(consumo_esperado) AS consumo_esperado_total FROM (
  SELECT x.id_vehiculo,
         x.placa,
         x.tipo_vehiculo,
         x.categoria_cilindrada,
         x.cilindrada,
         x.mes,
         x.nro_cargas,
         x.consumo_real,
         x.esperado_dia,
         x.dias,
         x.esperado_dia * x.dias                                   AS consumo_esperado,
         x.consumo_real - x.esperado_dia * x.dias                  AS diferencia,
         ROUND((x.consumo_real / NULLIF(x.esperado_dia * x.dias, 0) - 1) * 100, 2) AS porcentaje_sobre_esperado,
         CASE WHEN x.consumo_real > x.esperado_dia * x.dias * 1.5 THEN 'S' ELSE 'N' END AS supera_50
    FROM (SELECT c.id_vehiculo,
                 vd.placa,
                 vd.tipo_vehiculo,
                 vd.categoria_cilindrada,
                 vd.cilindrada,
                 c.mes,
                 c.nro_cargas,
                 c.consumo_real,
                 pkg_reglas.f_consumo_esperado_dia(c.id_vehiculo, CAST(c.mes AS TIMESTAMP)) AS esperado_dia,
                 LEAST(ADD_MONTHS(c.mes, 1), TRUNC(SYSDATE) + 1) - c.mes                 AS dias
            FROM (SELECT cv.id_vehiculo,
                         TRUNC(CAST(t.fecha_hora AS DATE), 'MM') AS mes,
                         COUNT(*)                                AS nro_cargas,
                         SUM(t.cantidad_total)                   AS consumo_real
                    FROM carga_vehicular cv
                    JOIN transaccion t ON t.id_transaccion = cv.id_transaccion
                   WHERE t.estado = 'APROBADA'
                   GROUP BY cv.id_vehiculo, TRUNC(CAST(t.fecha_hora AS DATE), 'MM')) c
            JOIN v_vehiculo_detalle vd ON vd.id_vehiculo = c.id_vehiculo) x
);
SET AUTOTRACE OFF
SET TIMING OFF
PROMPT --- Plan real (el costo de la funcion no aparece en el plan: esta en las "recursive calls" de arriba)
SELECT /*+ GATHER_PLAN_STATISTICS */ COUNT(*), SUM(consumo_esperado) FROM (
  SELECT x.id_vehiculo,
         x.placa,
         x.tipo_vehiculo,
         x.categoria_cilindrada,
         x.cilindrada,
         x.mes,
         x.nro_cargas,
         x.consumo_real,
         x.esperado_dia,
         x.dias,
         x.esperado_dia * x.dias                                   AS consumo_esperado,
         x.consumo_real - x.esperado_dia * x.dias                  AS diferencia,
         ROUND((x.consumo_real / NULLIF(x.esperado_dia * x.dias, 0) - 1) * 100, 2) AS porcentaje_sobre_esperado,
         CASE WHEN x.consumo_real > x.esperado_dia * x.dias * 1.5 THEN 'S' ELSE 'N' END AS supera_50
    FROM (SELECT c.id_vehiculo,
                 vd.placa,
                 vd.tipo_vehiculo,
                 vd.categoria_cilindrada,
                 vd.cilindrada,
                 c.mes,
                 c.nro_cargas,
                 c.consumo_real,
                 pkg_reglas.f_consumo_esperado_dia(c.id_vehiculo, CAST(c.mes AS TIMESTAMP)) AS esperado_dia,
                 LEAST(ADD_MONTHS(c.mes, 1), TRUNC(SYSDATE) + 1) - c.mes                 AS dias
            FROM (SELECT cv.id_vehiculo,
                         TRUNC(CAST(t.fecha_hora AS DATE), 'MM') AS mes,
                         COUNT(*)                                AS nro_cargas,
                         SUM(t.cantidad_total)                   AS consumo_real
                    FROM carga_vehicular cv
                    JOIN transaccion t ON t.id_transaccion = cv.id_transaccion
                   WHERE t.estado = 'APROBADA'
                   GROUP BY cv.id_vehiculo, TRUNC(CAST(t.fecha_hora AS DATE), 'MM')) c
            JOIN v_vehiculo_detalle vd ON vd.id_vehiculo = c.id_vehiculo) x
);
SELECT plan_table_output FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST -ROWS -BYTES'));

PROMPT
PROMPT === DESPUES: subconsulta escalar por (mes, tipo, categoria) - vista actual
SET TERMOUT OFF
SELECT COUNT(*), SUM(consumo_esperado) FROM v_consumo_esperado_vs_real;
SET TERMOUT ON
SET TIMING ON
SET AUTOTRACE ON STATISTICS
SELECT COUNT(*) AS filas, SUM(consumo_esperado) AS consumo_esperado_total FROM v_consumo_esperado_vs_real;
SET AUTOTRACE OFF
SET TIMING OFF
PROMPT --- Plan real: en la linea de REGLA, Starts = veces que se resolvio la regla (una por combinacion)
SELECT /*+ GATHER_PLAN_STATISTICS */ COUNT(*), SUM(consumo_esperado) FROM v_consumo_esperado_vs_real;
SELECT plan_table_output FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST -ROWS -BYTES'));

PROMPT
PROMPT === Mismo resultado: filas que estan en una version y no en la otra (debe ser 0 y 0)
SELECT (SELECT COUNT(*) FROM (SELECT * FROM (
  SELECT x.id_vehiculo,
         x.placa,
         x.tipo_vehiculo,
         x.categoria_cilindrada,
         x.cilindrada,
         x.mes,
         x.nro_cargas,
         x.consumo_real,
         x.esperado_dia,
         x.dias,
         x.esperado_dia * x.dias                                   AS consumo_esperado,
         x.consumo_real - x.esperado_dia * x.dias                  AS diferencia,
         ROUND((x.consumo_real / NULLIF(x.esperado_dia * x.dias, 0) - 1) * 100, 2) AS porcentaje_sobre_esperado,
         CASE WHEN x.consumo_real > x.esperado_dia * x.dias * 1.5 THEN 'S' ELSE 'N' END AS supera_50
    FROM (SELECT c.id_vehiculo,
                 vd.placa,
                 vd.tipo_vehiculo,
                 vd.categoria_cilindrada,
                 vd.cilindrada,
                 c.mes,
                 c.nro_cargas,
                 c.consumo_real,
                 pkg_reglas.f_consumo_esperado_dia(c.id_vehiculo, CAST(c.mes AS TIMESTAMP)) AS esperado_dia,
                 LEAST(ADD_MONTHS(c.mes, 1), TRUNC(SYSDATE) + 1) - c.mes                 AS dias
            FROM (SELECT cv.id_vehiculo,
                         TRUNC(CAST(t.fecha_hora AS DATE), 'MM') AS mes,
                         COUNT(*)                                AS nro_cargas,
                         SUM(t.cantidad_total)                   AS consumo_real
                    FROM carga_vehicular cv
                    JOIN transaccion t ON t.id_transaccion = cv.id_transaccion
                   WHERE t.estado = 'APROBADA'
                   GROUP BY cv.id_vehiculo, TRUNC(CAST(t.fecha_hora AS DATE), 'MM')) c
            JOIN v_vehiculo_detalle vd ON vd.id_vehiculo = c.id_vehiculo) x
) MINUS SELECT * FROM v_consumo_esperado_vs_real)) AS solo_antes,
       (SELECT COUNT(*) FROM (SELECT * FROM v_consumo_esperado_vs_real MINUS SELECT * FROM (
  SELECT x.id_vehiculo,
         x.placa,
         x.tipo_vehiculo,
         x.categoria_cilindrada,
         x.cilindrada,
         x.mes,
         x.nro_cargas,
         x.consumo_real,
         x.esperado_dia,
         x.dias,
         x.esperado_dia * x.dias                                   AS consumo_esperado,
         x.consumo_real - x.esperado_dia * x.dias                  AS diferencia,
         ROUND((x.consumo_real / NULLIF(x.esperado_dia * x.dias, 0) - 1) * 100, 2) AS porcentaje_sobre_esperado,
         CASE WHEN x.consumo_real > x.esperado_dia * x.dias * 1.5 THEN 'S' ELSE 'N' END AS supera_50
    FROM (SELECT c.id_vehiculo,
                 vd.placa,
                 vd.tipo_vehiculo,
                 vd.categoria_cilindrada,
                 vd.cilindrada,
                 c.mes,
                 c.nro_cargas,
                 c.consumo_real,
                 pkg_reglas.f_consumo_esperado_dia(c.id_vehiculo, CAST(c.mes AS TIMESTAMP)) AS esperado_dia,
                 LEAST(ADD_MONTHS(c.mes, 1), TRUNC(SYSDATE) + 1) - c.mes                 AS dias
            FROM (SELECT cv.id_vehiculo,
                         TRUNC(CAST(t.fecha_hora AS DATE), 'MM') AS mes,
                         COUNT(*)                                AS nro_cargas,
                         SUM(t.cantidad_total)                   AS consumo_real
                    FROM carga_vehicular cv
                    JOIN transaccion t ON t.id_transaccion = cv.id_transaccion
                   WHERE t.estado = 'APROBADA'
                   GROUP BY cv.id_vehiculo, TRUNC(CAST(t.fecha_hora AS DATE), 'MM')) c
            JOIN v_vehiculo_detalle vd ON vd.id_vehiculo = c.id_vehiculo) x
))) AS solo_despues
  FROM dual;

PROMPT
PROMPT ################################################################
PROMPT # Caso 2 - Indice: top 10 de vehiculos por consumo en una semana
PROMPT ################################################################
PROMPT
PROMPT === SIN el indice ix_transaccion_fecha (invisible para el optimizador)
ALTER INDEX ix_transaccion_fecha INVISIBLE;
SET TERMOUT OFF
SELECT cv.id_vehiculo, SUM(t.cantidad_total) AS consumo
  FROM transaccion t
  JOIN carga_vehicular cv ON cv.id_transaccion = t.id_transaccion
 WHERE t.fecha_hora >= TIMESTAMP '2026-12-01 00:00:00'
   AND t.fecha_hora <  TIMESTAMP '2026-12-08 00:00:00'
   AND t.estado = 'APROBADA'
 GROUP BY cv.id_vehiculo
 ORDER BY consumo DESC
 FETCH FIRST 10 ROWS ONLY;
SET TERMOUT ON
SET TIMING ON
SET AUTOTRACE ON STATISTICS
SELECT cv.id_vehiculo, SUM(t.cantidad_total) AS consumo
  FROM transaccion t
  JOIN carga_vehicular cv ON cv.id_transaccion = t.id_transaccion
 WHERE t.fecha_hora >= TIMESTAMP '2026-12-01 00:00:00'
   AND t.fecha_hora <  TIMESTAMP '2026-12-08 00:00:00'
   AND t.estado = 'APROBADA'
 GROUP BY cv.id_vehiculo
 ORDER BY consumo DESC
 FETCH FIRST 10 ROWS ONLY;
SET AUTOTRACE OFF
SET TIMING OFF
SELECT /*+ GATHER_PLAN_STATISTICS */ x.* FROM (
SELECT cv.id_vehiculo, SUM(t.cantidad_total) AS consumo
  FROM transaccion t
  JOIN carga_vehicular cv ON cv.id_transaccion = t.id_transaccion
 WHERE t.fecha_hora >= TIMESTAMP '2026-12-01 00:00:00'
   AND t.fecha_hora <  TIMESTAMP '2026-12-08 00:00:00'
   AND t.estado = 'APROBADA'
 GROUP BY cv.id_vehiculo
 ORDER BY consumo DESC
 FETCH FIRST 10 ROWS ONLY
) x;
SELECT plan_table_output FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST -ROWS -BYTES'));

PROMPT
PROMPT === CON el indice ix_transaccion_fecha
ALTER INDEX ix_transaccion_fecha VISIBLE;
SET TERMOUT OFF
SELECT cv.id_vehiculo, SUM(t.cantidad_total) AS consumo
  FROM transaccion t
  JOIN carga_vehicular cv ON cv.id_transaccion = t.id_transaccion
 WHERE t.fecha_hora >= TIMESTAMP '2026-12-01 00:00:00'
   AND t.fecha_hora <  TIMESTAMP '2026-12-08 00:00:00'
   AND t.estado = 'APROBADA'
 GROUP BY cv.id_vehiculo
 ORDER BY consumo DESC
 FETCH FIRST 10 ROWS ONLY;
SET TERMOUT ON
SET TIMING ON
SET AUTOTRACE ON STATISTICS
SELECT cv.id_vehiculo, SUM(t.cantidad_total) AS consumo
  FROM transaccion t
  JOIN carga_vehicular cv ON cv.id_transaccion = t.id_transaccion
 WHERE t.fecha_hora >= TIMESTAMP '2026-12-01 00:00:00'
   AND t.fecha_hora <  TIMESTAMP '2026-12-08 00:00:00'
   AND t.estado = 'APROBADA'
 GROUP BY cv.id_vehiculo
 ORDER BY consumo DESC
 FETCH FIRST 10 ROWS ONLY;
SET AUTOTRACE OFF
SET TIMING OFF
SELECT /*+ GATHER_PLAN_STATISTICS */ x.* FROM (
SELECT cv.id_vehiculo, SUM(t.cantidad_total) AS consumo
  FROM transaccion t
  JOIN carga_vehicular cv ON cv.id_transaccion = t.id_transaccion
 WHERE t.fecha_hora >= TIMESTAMP '2026-12-01 00:00:00'
   AND t.fecha_hora <  TIMESTAMP '2026-12-08 00:00:00'
   AND t.estado = 'APROBADA'
 GROUP BY cv.id_vehiculo
 ORDER BY consumo DESC
 FETCH FIRST 10 ROWS ONLY
) x;
SELECT plan_table_output FROM TABLE(DBMS_XPLAN.DISPLAY_CURSOR(NULL, NULL, 'ALLSTATS LAST -ROWS -BYTES'));

ALTER INDEX ix_transaccion_fecha VISIBLE;
SELECT 'ix_transaccion_fecha: ' || visibility AS estado_final FROM all_indexes
 WHERE owner = 'COMBUSTIBLE' AND index_name = 'IX_TRANSACCION_FECHA';
EXIT
