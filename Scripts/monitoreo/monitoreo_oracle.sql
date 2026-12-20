-- ============================================================
-- monitoreo_oracle.sql
-- Monitoreo de Oracle (enunciado 3.11): instancia, sesiones, tablespaces,
-- memoria, carga, esperas, lecturas y escrituras, operaciones largas y las
-- consultas mas costosas. Se ejecuta con la cuenta u_monitor (rol_monitor:
-- solo lectura de vistas de rendimiento, sin acceso a los datos).
-- Uso: Scripts/monitoreo/monitorear.sh
-- Autor: Joel Mantilla
-- Fecha: 2026-12-09
-- ============================================================
SET FEEDBACK OFF
SET LINESIZE 200
SET PAGESIZE 100
SET TRIMOUT ON
SET TAB OFF

PROMPT
PROMPT == Instancia
COLUMN instancia FORMAT A10
COLUMN version   FORMAT A12
COLUMN estado    FORMAT A8
COLUMN arranque  FORMAT A17
COLUMN activa    FORMAT A14
SELECT i.instance_name AS instancia, i.version_full AS version, i.status AS estado,
       TO_CHAR(i.startup_time, 'YYYY-MM-DD HH24:MI') AS arranque,
       FLOOR(SYSDATE - i.startup_time) || ' d ' || TO_CHAR(TRUNC(SYSDATE) + (SYSDATE - i.startup_time), 'HH24:MI') AS activa,
       d.log_mode AS modo_redo, d.open_mode AS apertura
  FROM v$instance i CROSS JOIN v$database d;

PROMPT
PROMPT == Sesiones de usuario por cuenta y estado
COLUMN cuenta   FORMAT A16
COLUMN programa FORMAT A30
SELECT NVL(username, '(interna)') AS cuenta, status AS estado, COUNT(*) AS sesiones,
       MAX(SUBSTR(program, 1, 30)) AS programa
  FROM v$session WHERE type = 'USER'
 GROUP BY username, status ORDER BY sesiones DESC, cuenta;

PROMPT
PROMPT == Tablespaces (uso sobre el maximo permitido)
COLUMN tablespace FORMAT A18
SELECT m.tablespace_name AS tablespace,
       ROUND(m.used_space * t.block_size / 1048576) AS usado_mb,
       ROUND(m.tablespace_size * t.block_size / 1048576) AS maximo_mb,
       ROUND(m.used_percent, 2) AS porcentaje
  FROM dba_tablespace_usage_metrics m JOIN dba_tablespaces t ON t.tablespace_name = m.tablespace_name
 ORDER BY m.used_percent DESC;

PROMPT
PROMPT == Memoria (SGA y PGA)
COLUMN area FORMAT A30
SELECT 'SGA total' AS area, ROUND(SUM(bytes) / 1048576) AS mb FROM v$sgastat
UNION ALL
SELECT 'PGA asignada', ROUND(value / 1048576) FROM v$pgastat WHERE name = 'total PGA allocated'
UNION ALL
SELECT 'PGA maxima asignada', ROUND(value / 1048576) FROM v$pgastat WHERE name = 'maximum PGA allocated';

PROMPT
PROMPT == Carga en el ultimo minuto (metricas del PDB: v$con_sysmetric)
COLUMN metrica FORMAT A40
COLUMN valor   FORMAT 999999990.99
COLUMN unidad  FORMAT A40
SELECT metric_name AS metrica, value AS valor, metric_unit AS unidad
  FROM v$con_sysmetric
 WHERE group_id = (SELECT MAX(group_id) KEEP (DENSE_RANK LAST ORDER BY intsize_csec) FROM v$con_sysmetric)
   AND metric_name IN ('CPU Usage Per Sec', 'Database CPU Time Ratio', 'Average Active Sessions',
                       'Executions Per Sec', 'User Transaction Per Sec', 'SQL Service Response Time',
                       'Physical Reads Per Sec', 'Physical Writes Per Sec', 'Logical Reads Per Sec',
                       'Buffer Cache Hit Ratio')
 ORDER BY metric_name;

PROMPT
PROMPT == Esperas principales desde el arranque (sin las de reposo)
COLUMN evento FORMAT A42
COLUMN clase  FORMAT A14
SELECT * FROM (
  SELECT event AS evento, wait_class AS clase, total_waits AS esperas,
         ROUND(time_waited_micro / 1e6, 1) AS segundos,
         ROUND(time_waited_micro / NULLIF(total_waits, 0) / 1000, 2) AS ms_promedio
    FROM v$system_event WHERE wait_class <> 'Idle'
   ORDER BY time_waited_micro DESC)
 WHERE ROWNUM <= 10;

PROMPT
PROMPT == Lecturas y escrituras desde el arranque
COLUMN estadistica FORMAT A34
SELECT name AS estadistica, value AS valor FROM v$sysstat
 WHERE name IN ('session logical reads', 'physical reads', 'physical writes',
                'physical read total bytes', 'physical write total bytes', 'user commits', 'user rollbacks')
 ORDER BY name;
COLUMN archivo FORMAT A55
SELECT SUBSTR(f.name, INSTR(f.name, '/', -1) + 1) AS archivo, s.phyrds AS lecturas, s.phywrts AS escrituras,
       ROUND(s.readtim * 10 / NULLIF(s.phyrds, 0), 2) AS ms_lectura
  FROM v$filestat s JOIN v$datafile f ON f.file# = s.file#
 ORDER BY s.phyrds + s.phywrts DESC FETCH FIRST 6 ROWS ONLY;

PROMPT
PROMPT == Operaciones largas en curso
COLUMN operacion FORMAT A40
SELECT SUBSTR(opname || ' ' || target, 1, 40) AS operacion, ROUND(sofar / NULLIF(totalwork, 0) * 100) AS avance_pct,
       time_remaining AS seg_restantes
  FROM v$session_longops WHERE sofar < totalwork;

PROMPT
PROMPT == Consultas mas costosas de la aplicacion y las cuentas del proyecto (por tiempo total)
COLUMN cuenta  FORMAT A12
COLUMN sql_id  FORMAT A13
COLUMN texto   FORMAT A62
SELECT * FROM (
  SELECT parsing_schema_name AS cuenta, sql_id, executions AS ejecuciones,
         ROUND(elapsed_time / 1e6, 2) AS seg_total,
         ROUND(elapsed_time / NULLIF(executions, 0) / 1000, 1) AS ms_por_ejec,
         buffer_gets AS bloques,
         SUBSTR(REGEXP_REPLACE(sql_text, '\s+', ' '), 1, 62) AS texto
    FROM v$sql
   WHERE parsing_schema_name IN ('COMBUSTIBLE', 'U_APP', 'U_ESTACION', 'U_FISCALIZADOR', 'U_ANALISTA', 'U_BACKUP')
   ORDER BY elapsed_time DESC)
 WHERE ROWNUM <= 10;
EXIT
