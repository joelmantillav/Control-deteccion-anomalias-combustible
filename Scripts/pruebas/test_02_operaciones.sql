-- ============================================================
-- test_02_operaciones.sql
-- Pruebas de reglas de negocio del registro de operaciones, por la unica
-- puerta de entrada (pkg_transacciones), como lo hace la aplicacion
-- (plan: T01 a T11, T18, T31, T34, T35 y P01):
--   motivos de precio, validaciones de entrada, compra en bidon, cuota
--   vigente en la fecha de la carga, cuota por departamento, intento
--   bloqueado que no suma, tickets correlativos y tiempo de respuesta.
-- Escenario propio (estaciones, personas y vehiculos TST-) en la semana del
-- lunes 2026-11-16 (cuota AUTO = 40 L/dia). Todo se deshace al final.
-- Uso: Scripts/pruebas/ejecutar_pruebas.sh
--      o Scripts/conectar.sh < Scripts/pruebas/test_02_operaciones.sql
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
  g_ok     PLS_INTEGER := 0;
  g_fallo  PLS_INTEGER := 0;
  l_n      NUMBER;
  l_gas    NUMBER; l_diesel NUMBER; l_prem NUMBER; l_kero NUMBER;
  l_auto   NUMBER; l_moto NUMBER;
  l_est_a  NUMBER; l_est_p NUMBER;
  l_sur_a  NUMBER; l_sur_p NUMBER; l_sur_x NUMBER;
  l_p1     NUMBER; l_p2 NUMBER; l_p3 NUMBER;
  l_v1     NUMBER; l_v3 NUMBER; l_v4 NUMBER; l_v5 NUMBER; l_v6 NUMBER;
  l_regla_max NUMBER;
  l_tx     NUMBER;
  l_tk     NUMBER;
  l_tk_ant NUMBER;
  l_est    VARCHAR2(10);
  l_t0     TIMESTAMP;
  l_ms     NUMBER;
  l_max_ms NUMBER := 0;
  c_lunes  CONSTANT TIMESTAMP := TIMESTAMP '2026-11-16 00:00:00';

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

  FUNCTION h(p_horas IN NUMBER) RETURN TIMESTAMP IS
  BEGIN
    RETURN c_lunes + NUMTODSINTERVAL(p_horas, 'HOUR');
  END h;

  -- Detalle de precios: 'MOTIVO:cantidad|MOTIVO:cantidad' en orden de linea
  FUNCTION lineas(p_id IN NUMBER) RETURN VARCHAR2 IS
    l_txt VARCHAR2(4000);
  BEGIN
    SELECT LISTAGG(motivo_precio || ':' || RTRIM(RTRIM(TO_CHAR(cantidad, 'FM9999999990.000'), '0'), '.'), '|')
             WITHIN GROUP (ORDER BY nro_linea)
      INTO l_txt
      FROM detalle_transaccion WHERE id_transaccion = p_id;
    RETURN l_txt;
  END lineas;

  FUNCTION valor_cuota(p_id IN NUMBER) RETURN NUMBER IS
    l_v NUMBER;
  BEGIN
    SELECT r.valor INTO l_v
      FROM carga_vehicular cv JOIN regla r ON r.id_regla = cv.id_regla_cuota
     WHERE cv.id_transaccion = p_id;
    RETURN l_v;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN RETURN NULL;
  END valor_cuota;

  FUNCTION alertas_de(p_id IN NUMBER, p_codigo IN VARCHAR2) RETURN NUMBER IS
    l_c NUMBER;
  BEGIN
    SELECT COUNT(*) INTO l_c
      FROM alerta a JOIN regla r ON r.id_regla = a.id_regla
      JOIN tipo_regla tr ON tr.id_tipo_regla = r.id_tipo_regla
     WHERE a.id_transaccion = p_id AND tr.codigo = p_codigo;
    RETURN l_c;
  END alertas_de;

  FUNCTION nueva_estacion(p_muni IN VARCHAR2, p_nombre IN VARCHAR2, p_surtidor OUT NUMBER) RETURN NUMBER IS
    l_id NUMBER;
    l_mu NUMBER;
  BEGIN
    SELECT id_municipio INTO l_mu FROM municipio WHERE nombre = p_muni;
    INSERT INTO estacion (id_municipio, nombre, nit, zona, latitud, longitud, es_fronteriza)
      VALUES (l_mu, p_nombre, 'NIT-' || p_nombre, 'Prueba', -17, -66, 'N')
      RETURNING id_estacion INTO l_id;
    INSERT INTO surtidor (id_estacion, codigo) VALUES (l_id, 'S1') RETURNING id_surtidor INTO p_surtidor;
    RETURN l_id;
  END nueva_estacion;

  FUNCTION nueva_persona(p_tipo IN VARCHAR2, p_doc IN VARCHAR2) RETURN NUMBER IS
    l_id NUMBER;
  BEGIN
    INSERT INTO persona (tipo_documento, nro_documento, nombres, apellido_paterno, nacionalidad, fecha_registro)
      VALUES (p_tipo, p_doc, 'Prueba', p_doc, 'BOLIVIANA', DATE '2026-01-01')
      RETURNING id_persona INTO l_id;
    INSERT INTO huella_digital (id_persona, plantilla, fecha_enrolamiento)
      VALUES (l_id, TO_BLOB(HEXTORAW('00')), DATE '2026-01-01');
    RETURN l_id;
  END nueva_persona;

  -- Vehiculo nacional con propietario RUAT y, si p_benef = 'S', beneficio
  FUNCTION nuevo_vehiculo(p_placa IN VARCHAR2, p_tipo IN NUMBER, p_comb IN NUMBER, p_cc IN NUMBER,
                          p_tanque IN NUMBER, p_duenio IN NUMBER, p_benef IN CHAR) RETURN NUMBER IS
    l_ficha NUMBER;
    l_id    NUMBER;
  BEGIN
    INSERT INTO ficha_aduana (nro_chasis, id_combustible, marca, modelo, anio_fabricacion, cilindrada, capacidad_tanque)
      VALUES ('CH-' || p_placa, p_comb, 'Marca', 'Modelo', 2018, p_cc, p_tanque) RETURNING id_ficha INTO l_ficha;
    INSERT INTO vehiculo (id_tipo_vehiculo, id_ficha, placa, codigo_rfid, fecha_registro)
      VALUES (p_tipo, l_ficha, p_placa, 'RFID-' || p_placa, DATE '2026-01-01') RETURNING id_vehiculo INTO l_id;
    INSERT INTO registro_ruat (id_vehiculo, id_persona, clase, servicio, fecha_alta)
      VALUES (l_id, p_duenio, 'AUTOMOVIL', 'PARTICULAR', DATE '2026-01-01');
    IF p_benef = 'S' THEN
      INSERT INTO registro_beneficio (id_vehiculo, id_persona, id_regla, fecha_inicio)
        VALUES (l_id, p_duenio, l_regla_max, DATE '2026-01-01');
    END IF;
    RETURN l_id;
  END nuevo_vehiculo;

  PROCEDURE carga(p_sur IN NUMBER, p_veh IN NUMBER, p_per IN NUMBER, p_comb IN NUMBER,
                  p_cant IN NUMBER, p_ts IN TIMESTAMP, p_huella IN CHAR DEFAULT 'S') IS
  BEGIN
    l_tk_ant := l_tk;
    pkg_transacciones.p_registrar_carga_vehicular(
      p_id_surtidor => p_sur, p_id_vehiculo => p_veh, p_id_persona => p_per,
      p_id_combustible => p_comb, p_cantidad => p_cant, p_fecha_hora => p_ts,
      p_huella_verificada => p_huella, p_rfid_leido => 'S',
      p_id_transaccion => l_tx, p_nro_ticket => l_tk, p_estado => l_est);
  END carga;

  PROCEDURE bidon(p_sur IN NUMBER, p_per IN NUMBER, p_cant IN NUMBER, p_recip IN NUMBER, p_ts IN TIMESTAMP) IS
  BEGIN
    pkg_transacciones.p_registrar_compra_bidon(
      p_id_surtidor => p_sur, p_id_persona => p_per, p_id_combustible => l_gas,
      p_cantidad => p_cant, p_nro_recipientes => p_recip, p_motivo_declarado => 'Generador',
      p_fecha_hora => p_ts, p_id_transaccion => l_tx, p_nro_ticket => l_tk, p_estado => l_est);
  END bidon;

  -- Una carga que debe rechazarse con el codigo indicado
  PROCEDURE rechaza_carga(p_txt IN VARCHAR2, p_codigo IN NUMBER, p_sur IN NUMBER, p_veh IN NUMBER,
                          p_per IN NUMBER, p_comb IN NUMBER, p_cant IN NUMBER) IS
  BEGIN
    carga(p_sur, p_veh, p_per, p_comb, p_cant, h(150));
    fallo('T08', p_txt, 'se acepto (se esperaba ' || p_codigo || ')');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = p_codigo THEN ok('T08', p_txt || ' (' || p_codigo || ')');
      ELSE fallo('T08', p_txt, 'error ' || SQLCODE || ' en lugar de ' || p_codigo);
      END IF;
  END rechaza_carga;
BEGIN
  SELECT id_combustible   INTO l_gas    FROM combustible   WHERE nombre = 'Gasolina Especial';
  SELECT id_combustible   INTO l_diesel FROM combustible   WHERE nombre = 'Diesel Oil';
  SELECT id_combustible   INTO l_prem   FROM combustible   WHERE nombre = 'Gasolina Premium';
  SELECT id_tipo_vehiculo INTO l_auto   FROM tipo_vehiculo WHERE nombre = 'AUTO';
  SELECT id_tipo_vehiculo INTO l_moto   FROM tipo_vehiculo WHERE nombre = 'MOTO';
  l_regla_max := pkg_reglas.f_id_regla_vigente('MAX_VEHICULOS_PERSONA', c_lunes);

  -- Escenario: A en Cochabamba, P en Cobija (Pando), un surtidor inactivo en A
  l_est_a := nueva_estacion('Cochabamba', 'TST-A', l_sur_a);
  l_est_p := nueva_estacion('Cobija',     'TST-P', l_sur_p);
  INSERT INTO surtidor (id_estacion, codigo, estado) VALUES (l_est_a, 'S9', 'INACTIVO')
    RETURNING id_surtidor INTO l_sur_x;
  INSERT INTO tiempo_viaje VALUES (l_est_a, l_est_p, 1500, DATE '2026-01-01');
  l_p1 := nueva_persona('CI', 'TST-P1');
  l_p2 := nueva_persona('CI', 'TST-P2');
  l_p3 := nueva_persona('PASAPORTE', 'TST-P3');
  l_v1 := nuevo_vehiculo('TST-001', l_auto, l_gas,  1600, 50, l_p1, 'S');   -- con beneficio
  l_v4 := nuevo_vehiculo('TST-004', l_moto, l_gas,  150,  12, l_p2, 'N');   -- sin beneficio
  l_v5 := nuevo_vehiculo('TST-005', l_auto, l_prem, 2000, 60, l_p2, 'S');   -- gasolina premium
  l_v6 := nuevo_vehiculo('TST-006', l_auto, l_gas,  1600, 50, l_p3, 'N');   -- para la medicion
  INSERT INTO vehiculo (id_tipo_vehiculo, placa, pais_placa, fecha_registro)  -- extranjero
    VALUES (l_auto, 'TST-003', 'PER', DATE '2026-01-01') RETURNING id_vehiculo INTO l_v3;
  INSERT INTO permiso_bidon (id_persona, id_combustible, id_tipo_periodo, nro_resolucion_anh, motivo,
                             cantidad_autorizada, fecha_emision, fecha_inicio, fecha_fin)
    VALUES (l_p2, l_gas, pkg_reglas.f_id_tipo_periodo('DIA'), 'ANH-TST-1', 'Generador agricola',
            100, DATE '2026-10-25', DATE '2026-11-01', DATE '2026-12-01');

  -- T01 a T07: motivo de precio de cada caso ---------------------------------
  BEGIN
    carga(l_sur_a, l_v1, l_p1, l_gas, 30, h(8));
    chequear('T01', 'carga dentro de la cuota: APROBADA y precio de CUOTA', l_est = 'APROBADA'
             AND lineas(l_tx) = 'CUOTA:30', l_est || ' ' || lineas(l_tx));
    chequear('T01', 'se aplica la cuota vigente de AUTO (40 L/dia)', valor_cuota(l_tx) = 40, valor_cuota(l_tx));
    carga(l_sur_a, l_v1, l_p1, l_gas, 20, h(10));
    chequear('T02', 'lo que excede la cuota del dia se cobra aparte', lineas(l_tx) = 'CUOTA:10|EXCEDE_CUOTA:10', lineas(l_tx));
    carga(l_sur_a, l_v3, l_p3, l_gas, 30, h(11));
    chequear('T03', 'vehiculo extranjero paga precio internacional', lineas(l_tx) = 'EXTRANJERO:30', lineas(l_tx));
    carga(l_sur_a, l_v4, l_p2, l_gas, 5, h(12));
    chequear('T04', 'vehiculo sin beneficio paga sin subvencion', lineas(l_tx) = 'SIN_BENEFICIO:5', lineas(l_tx));
    carga(l_sur_a, l_v1, l_p2, l_gas, 10, h(32));
    chequear('T05', 'carga una persona que no es la titular', lineas(l_tx) = 'NO_TITULAR:10', lineas(l_tx));
    carga(l_sur_a, l_v1, l_p1, l_gas, 10, h(56), 'N');
    chequear('T06', 'huella no verificada: precio por falla de identificacion',
             lineas(l_tx) = 'FALLA_IDENTIFICACION:10', lineas(l_tx));
    carga(l_sur_a, l_v5, l_p2, l_prem, 20, h(57));
    chequear('T07', 'combustible sin precio subvencionado (Premium)', lineas(l_tx) = 'SIN_SUBVENCION:20', lineas(l_tx));
  EXCEPTION
    WHEN OTHERS THEN fallo('T01', 'motivos de precio', SQLERRM);
  END;

  -- T08 Validaciones de entrada -----------------------------------------------
  rechaza_carga('cantidad cero',                     -20001, l_sur_a, l_v1, l_p1, l_gas, 0);
  rechaza_carga('surtidor inactivo',                 -20002, l_sur_x, l_v1, l_p1, l_gas, 10);
  rechaza_carga('vehiculo inexistente',              -20003, l_sur_a, -1,   l_p1, l_gas, 10);
  rechaza_carga('combustible distinto al de la ficha', -20004, l_sur_a, l_v1, l_p1, l_diesel, 10);
  rechaza_carga('persona inexistente',               -20006, l_sur_a, l_v1, -1,   l_gas, 10);
  INSERT INTO combustible (id_unidad, nombre)
    VALUES ((SELECT id_unidad FROM unidad_medida WHERE simbolo = 'L'), 'TST Kerosene')
    RETURNING id_combustible INTO l_kero;
  rechaza_carga('combustible sin precio internacional', -20005, l_sur_a, l_v3, l_p3, l_kero, 10);

  -- T09 a T11: compra en bidon -------------------------------------------------
  BEGIN
    bidon(l_sur_a, l_p2, 50, 2, h(104));
    chequear('T09', 'bidon dentro del permiso de la ANH', l_est = 'APROBADA' AND lineas(l_tx) = 'CUOTA:50',
             l_est || ' ' || lineas(l_tx));
    bidon(l_sur_a, l_p1, 20, 1, h(107));
    chequear('T10', 'bidon sin permiso: BLOQUEADA y sin detalle', l_est = 'BLOQUEADA' AND lineas(l_tx) IS NULL, l_est);
    chequear('T10', 'bidon sin permiso: alerta BIDON_SIN_PERMISO', alertas_de(l_tx, 'BIDON_SIN_PERMISO') = 1);
    bidon(l_sur_a, l_p2, 60, 3, h(106));
    chequear('T11', 'bidon que excede el permiso diario (100 L)', lineas(l_tx) = 'CUOTA:50|EXCEDE_PERMISO:10', lineas(l_tx));
    chequear('T11', 'exceso de permiso genera alerta BIDON_EXCEDE_PERMISO', alertas_de(l_tx, 'BIDON_EXCEDE_PERMISO') = 1);
  EXCEPTION
    WHEN OTHERS THEN fallo('T09', 'compra en bidon', SQLERRM);
  END;
  BEGIN
    bidon(l_sur_a, l_p2, 20, 4, h(108));
    fallo('T11', 'mas recipientes que el maximo (3)', 'se acepto');
  EXCEPTION
    WHEN OTHERS THEN
      chequear('T11', 'mas recipientes que el maximo (3) (-20007)', SQLCODE = -20007, SQLCODE);
  END;

  -- T34 El intento bloqueado no suma al consumo; T35 tickets ------------------
  BEGIN
    carga(l_sur_a, l_v1, l_p1, l_gas, 60, h(80));    -- 60 L en tanque de 50: bloqueada
    chequear('T34', 'carga mayor al tanque queda BLOQUEADA', l_est = 'BLOQUEADA', l_est);
    carga(l_sur_a, l_v1, l_p1, l_gas, 40, h(81));
    chequear('T34', 'la carga siguiente tiene la cuota completa (el bloqueo no sumo)',
             l_est = 'APROBADA' AND lineas(l_tx) = 'CUOTA:40', l_est || ' ' || lineas(l_tx));
    chequear('T35', 'el ticket es mayor al de la operacion anterior', l_tk > l_tk_ant, l_tk_ant || ' -> ' || l_tk);
    SELECT COUNT(*) - COUNT(DISTINCT nro_ticket) INTO l_n FROM transaccion;
    chequear('T35', 'no hay tickets repetidos en toda la base', l_n = 0, l_n);
  EXCEPTION
    WHEN OTHERS THEN fallo('T34', 'bloqueo que no suma y tickets', SQLERRM);
  END;

  -- T31 Cuota por departamento; T18 cuota vigente en la fecha de la carga ------
  BEGIN
    carga(l_sur_p, l_v1, l_p1, l_gas, 35, h(130));
    chequear('T31', 'Pando: cuota de 30 L y el resto excede', lineas(l_tx) = 'CUOTA:30|EXCEDE_CUOTA:5', lineas(l_tx));
    chequear('T31', 'se aplica la regla del departamento (30)', valor_cuota(l_tx) = 30, valor_cuota(l_tx));
    carga(l_sur_a, l_v1, l_p1, l_gas, 30, TIMESTAMP '2026-06-15 10:00:00');
    chequear('T18', 'carga de junio usa la cuota de junio (50)', valor_cuota(l_tx) = 50, valor_cuota(l_tx));
    carga(l_sur_a, l_v1, l_p1, l_gas, 30, h(150));
    chequear('T18', 'carga de noviembre usa la cuota vigente (40)', valor_cuota(l_tx) = 40, valor_cuota(l_tx));
    chequear('T18', 'cuota disponible del dia ya consumido = 0',
             pkg_transacciones.f_cuota_disponible(l_v1, l_sur_a, l_gas, h(23)) = 0);
    chequear('T18', 'cuota disponible de un dia sin cargas = 40',
             pkg_transacciones.f_cuota_disponible(l_v1, l_sur_a, l_gas, h(26)) = 40);
  EXCEPTION
    WHEN OTHERS THEN fallo('T31', 'cuotas por departamento y por fecha', SQLERRM);
  END;

  -- P01 Tiempo de respuesta de un registro con la base poblada (< 2 s) --------
  BEGIN
    -- 5 cargas del mismo vehiculo separadas 5 horas (cada una evalua todas las reglas)
    FOR i IN 1 .. 5 LOOP
      l_t0 := SYSTIMESTAMP;
      carga(l_sur_a, l_v6, l_p3, l_gas, 8, h(170 + 5 * i));
      l_ms := EXTRACT(SECOND FROM (SYSTIMESTAMP - l_t0)) * 1000;
      l_max_ms := GREATEST(l_max_ms, l_ms);
    END LOOP;
    chequear('P01', 'registrar una carga tarda como maximo ' || ROUND(l_max_ms) || ' ms (limite 2000 ms)',
             l_max_ms < 2000, ROUND(l_max_ms) || ' ms');
  EXCEPTION
    WHEN OTHERS THEN fallo('P01', 'tiempo de respuesta del registro', SQLERRM);
  END;

  ROLLBACK;
  SELECT COUNT(*) INTO l_n FROM estacion WHERE nombre LIKE 'TST-%';
  chequear('T01', 'no quedaron datos de prueba', l_n = 0);
  DBMS_OUTPUT.PUT_LINE('RESUMEN test_02_operaciones: ' || g_ok || ' OK, ' || g_fallo || ' FALLO');
EXCEPTION
  WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('T01  FALLO  error inesperado en la prueba -> ' || SQLERRM);
    DBMS_OUTPUT.PUT_LINE('RESUMEN test_02_operaciones: ' || g_ok || ' OK, ' || (g_fallo + 1) || ' FALLO');
END;
/
EXIT
