-- ============================================================
-- test_03_alertas.sql
-- Pruebas de deteccion de anomalias y generacion de alertas, de punta a
-- punta: cada caso registra operaciones con pkg_transacciones (como la
-- aplicacion) y comprueba el estado guardado (APROBADA o BLOQUEADA) y las
-- alertas registradas (plan: T12 a T17, T19, T28 a T30, T32, T33 y T40).
-- Cada caso usa su propio vehiculo para no mezclar historiales.
-- Escenario TST- en la semana del lunes 2026-11-16. Todo se deshace.
-- Uso: Scripts/pruebas/ejecutar_pruebas.sh
--      o Scripts/conectar.sh < Scripts/pruebas/test_03_alertas.sql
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
  l_gas    NUMBER; l_auto NUMBER; l_moto NUMBER;
  l_est_a  NUMBER; l_est_b NUMBER; l_est_d NUMBER; l_est_c NUMBER;
  l_sur_a  NUMBER; l_sur_b NUMBER; l_sur_d NUMBER; l_sur_c NUMBER;
  l_p1     NUMBER; l_p9 NUMBER;
  l_v      NUMBER;
  l_veh    SYS.ODCINUMBERLIST := SYS.ODCINUMBERLIST();
  l_regla_max NUMBER;
  l_fiscal NUMBER;
  l_alerta NUMBER;
  l_tx     NUMBER;
  l_tk     NUMBER;
  l_est    VARCHAR2(10);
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

  -- Codigos de las alertas de una operacion, separados por coma
  FUNCTION alertas(p_id IN NUMBER) RETURN VARCHAR2 IS
    l_txt VARCHAR2(4000);
  BEGIN
    SELECT LISTAGG(tr.codigo, ',') WITHIN GROUP (ORDER BY tr.codigo) INTO l_txt
      FROM alerta a JOIN regla r ON r.id_regla = a.id_regla
      JOIN tipo_regla tr ON tr.id_tipo_regla = r.id_tipo_regla
     WHERE a.id_transaccion = p_id;
    RETURN NVL(l_txt, '(sin alertas)');
  END alertas;

  FUNCTION cuenta(p_id IN NUMBER, p_codigo IN VARCHAR2) RETURN NUMBER IS
    l_c NUMBER;
  BEGIN
    SELECT COUNT(*) INTO l_c
      FROM alerta a JOIN regla r ON r.id_regla = a.id_regla
      JOIN tipo_regla tr ON tr.id_tipo_regla = r.id_tipo_regla
     WHERE a.id_transaccion = p_id AND tr.codigo = p_codigo;
    RETURN l_c;
  END cuenta;

  FUNCTION nueva_estacion(p_muni IN VARCHAR2, p_nombre IN VARCHAR2, p_front IN CHAR,
                          p_surtidor OUT NUMBER) RETURN NUMBER IS
    l_id NUMBER;
    l_mu NUMBER;
  BEGIN
    SELECT id_municipio INTO l_mu FROM municipio WHERE nombre = p_muni;
    INSERT INTO estacion (id_municipio, nombre, nit, zona, latitud, longitud, es_fronteriza)
      VALUES (l_mu, p_nombre, 'NIT-' || p_nombre, 'Prueba', -17, -66, p_front)
      RETURNING id_estacion INTO l_id;
    INSERT INTO surtidor (id_estacion, codigo) VALUES (l_id, 'S1') RETURNING id_surtidor INTO p_surtidor;
    RETURN l_id;
  END nueva_estacion;

  FUNCTION nueva_persona(p_doc IN VARCHAR2) RETURN NUMBER IS
    l_id NUMBER;
  BEGIN
    INSERT INTO persona (tipo_documento, nro_documento, nombres, apellido_paterno, nacionalidad, fecha_registro)
      VALUES ('CI', p_doc, 'Prueba', p_doc, 'BOLIVIANA', DATE '2026-01-01')
      RETURNING id_persona INTO l_id;
    INSERT INTO huella_digital (id_persona, plantilla, fecha_enrolamiento)
      VALUES (l_id, TO_BLOB(HEXTORAW('00')), DATE '2026-01-01');
    RETURN l_id;
  END nueva_persona;

  -- Vehiculo nacional a nombre de una persona nueva (sin historial)
  FUNCTION vehiculo(p_placa IN VARCHAR2, p_tipo IN NUMBER, p_cc IN NUMBER, p_tanque IN NUMBER) RETURN NUMBER IS
    l_ficha NUMBER;
    l_id    NUMBER;
    l_duenio NUMBER := nueva_persona('TST-D-' || p_placa);
  BEGIN
    INSERT INTO ficha_aduana (nro_chasis, id_combustible, marca, modelo, anio_fabricacion, cilindrada, capacidad_tanque)
      VALUES ('CH-' || p_placa, l_gas, 'Marca', 'Modelo', 2018, p_cc, p_tanque) RETURNING id_ficha INTO l_ficha;
    INSERT INTO vehiculo (id_tipo_vehiculo, id_ficha, placa, codigo_rfid, fecha_registro)
      VALUES (p_tipo, l_ficha, p_placa, 'RFID-' || p_placa, DATE '2026-01-01') RETURNING id_vehiculo INTO l_id;
    INSERT INTO registro_ruat (id_vehiculo, id_persona, clase, servicio, fecha_alta)
      VALUES (l_id, l_duenio, 'AUTOMOVIL', 'PARTICULAR', DATE '2026-01-01');
    INSERT INTO registro_beneficio (id_vehiculo, id_persona, id_regla, fecha_inicio)
      VALUES (l_id, l_duenio, l_regla_max, DATE '2026-01-01');
    RETURN l_id;
  END vehiculo;

  PROCEDURE carga(p_sur IN NUMBER, p_veh IN NUMBER, p_cant IN NUMBER, p_ts IN TIMESTAMP,
                  p_per IN NUMBER DEFAULT NULL) IS
    l_per NUMBER := p_per;
  BEGIN
    IF l_per IS NULL THEN   -- carga el propietario
      SELECT id_persona INTO l_per FROM registro_ruat WHERE id_vehiculo = p_veh AND fecha_baja IS NULL;
    END IF;
    pkg_transacciones.p_registrar_carga_vehicular(
      p_id_surtidor => p_sur, p_id_vehiculo => p_veh, p_id_persona => l_per,
      p_id_combustible => l_gas, p_cantidad => p_cant, p_fecha_hora => p_ts,
      p_id_transaccion => l_tx, p_nro_ticket => l_tk, p_estado => l_est);
  END carga;
BEGIN
  SELECT id_combustible   INTO l_gas  FROM combustible   WHERE nombre = 'Gasolina Especial';
  SELECT id_tipo_vehiculo INTO l_auto FROM tipo_vehiculo WHERE nombre = 'AUTO';
  SELECT id_tipo_vehiculo INTO l_moto FROM tipo_vehiculo WHERE nombre = 'MOTO';
  l_regla_max := pkg_reglas.f_id_regla_vigente('MAX_VEHICULOS_PERSONA', c_lunes);

  -- Escenario: A, B y D en Cochabamba a 30 min entre si; C en Desaguadero
  -- (fronteriza) a 7 h de A
  l_est_a := nueva_estacion('Cochabamba',  'TST-A', 'N', l_sur_a);
  l_est_b := nueva_estacion('Quillacollo', 'TST-B', 'N', l_sur_b);
  l_est_d := nueva_estacion('Sacaba',      'TST-D', 'N', l_sur_d);
  l_est_c := nueva_estacion('Desaguadero', 'TST-C', 'S', l_sur_c);
  INSERT INTO tiempo_viaje VALUES (l_est_a, l_est_b, 30,  DATE '2026-01-01');
  INSERT INTO tiempo_viaje VALUES (l_est_a, l_est_d, 30,  DATE '2026-01-01');
  INSERT INTO tiempo_viaje VALUES (l_est_b, l_est_d, 30,  DATE '2026-01-01');
  INSERT INTO tiempo_viaje VALUES (l_est_a, l_est_c, 420, DATE '2026-01-01');
  l_p1 := nueva_persona('TST-P1');
  INSERT INTO usuario_app (username, password_hash, sal, rol)
    VALUES ('tst_fiscal', 'x', 'x', 'FISCALIZADOR') RETURNING id_usuario INTO l_fiscal;

  -- T12 Exceso de volumen diario: se aprueba con alerta, una por operacion ----
  BEGIN
    l_v := vehiculo('TST-012', l_auto, 1600, 70);
    carga(l_sur_a, l_v, 45, h(8));
    chequear('T12', 'primera carga de 45 L sin alertas', alertas(l_tx) = '(sin alertas)', alertas(l_tx));
    carga(l_sur_a, l_v, 45, h(12));
    chequear('T12', '45 + 45 L en el dia (umbral 80): APROBADA con alerta EXCESO_VOLUMEN',
             l_est = 'APROBADA' AND cuenta(l_tx, 'EXCESO_VOLUMEN') = 1, l_est || ' ' || alertas(l_tx));
    l_alerta := NULL;
    SELECT MIN(id_alerta) INTO l_alerta FROM alerta WHERE id_transaccion = l_tx;
    carga(l_sur_a, l_v, 45, h(16));
    chequear('T12', 'la tercera carga vuelve a generar EXCESO_VOLUMEN (una sola alerta por regla)',
             l_est = 'APROBADA' AND cuenta(l_tx, 'EXCESO_VOLUMEN') = 1, l_est || ' ' || alertas(l_tx));
  EXCEPTION
    WHEN OTHERS THEN fallo('T12', 'exceso de volumen', SQLERRM);
  END;

  -- T13 Multiples estaciones en el dia ----------------------------------------
  BEGIN
    l_v := vehiculo('TST-013', l_auto, 1600, 50);
    carga(l_sur_a, l_v, 10, h(8));
    carga(l_sur_b, l_v, 10, h(12));
    carga(l_sur_d, l_v, 10, h(16));
    chequear('T13', 'tercera estacion distinta en el dia (umbral 2): alerta MULTIPLES_ESTACIONES',
             l_est = 'APROBADA' AND cuenta(l_tx, 'MULTIPLES_ESTACIONES') = 1, l_est || ' ' || alertas(l_tx));
  EXCEPTION
    WHEN OTHERS THEN fallo('T13', 'multiples estaciones', SQLERRM);
  END;

  -- T14 Frecuencia de cargas en el dia ----------------------------------------
  BEGIN
    l_v := vehiculo('TST-014', l_moto, 150, 12);
    carga(l_sur_a, l_v, 3, h(7));
    carga(l_sur_a, l_v, 3, h(10));
    carga(l_sur_a, l_v, 3, h(13));
    chequear('T14', 'tercera carga del dia sin alerta de frecuencia', cuenta(l_tx, 'FRECUENCIA_CARGAS') = 0, alertas(l_tx));
    carga(l_sur_a, l_v, 3, h(16));
    chequear('T14', 'cuarta carga del dia (umbral 3): alerta FRECUENCIA_CARGAS',
             cuenta(l_tx, 'FRECUENCIA_CARGAS') = 1, alertas(l_tx));
  EXCEPTION
    WHEN OTHERS THEN fallo('T14', 'frecuencia de cargas', SQLERRM);
  END;

  -- T15 Carga mayor al tanque: bloquea ----------------------------------------
  BEGIN
    l_v := vehiculo('TST-015', l_auto, 1600, 50);
    carga(l_sur_a, l_v, 60, h(8));
    chequear('T15', '60 L en tanque de 50: BLOQUEADA con alerta TANQUE_EXCEDIDO',
             l_est = 'BLOQUEADA' AND cuenta(l_tx, 'TANQUE_EXCEDIDO') = 1, l_est || ' ' || alertas(l_tx));
    SELECT COUNT(*) INTO l_n FROM detalle_transaccion WHERE id_transaccion = l_tx;
    chequear('T15', 'la operacion bloqueada no tiene detalle de precios', l_n = 0, l_n);
  EXCEPTION
    WHEN OTHERS THEN fallo('T15', 'tanque excedido', SQLERRM);
  END;

  -- T16 Ubicacion imposible: bloquea; T17 viaje posible: no -------------------
  BEGIN
    l_v := vehiculo('TST-016', l_auto, 1600, 50);
    carga(l_sur_a, l_v, 20, h(8));
    carga(l_sur_c, l_v, 10, h(8.5));
    chequear('T16', 'A 08:00 y Desaguadero 08:30 (7 h de viaje): BLOQUEADA por UBICACION_IMPOSIBLE',
             l_est = 'BLOQUEADA' AND cuenta(l_tx, 'UBICACION_IMPOSIBLE') = 1, l_est || ' ' || alertas(l_tx));
    l_v := vehiculo('TST-017', l_auto, 1600, 50);
    carga(l_sur_a, l_v, 20, h(8));
    carga(l_sur_b, l_v, 10, h(12));
    chequear('T17', 'A 08:00 y B 12:00 (30 min de viaje): APROBADA sin UBICACION_IMPOSIBLE',
             l_est = 'APROBADA' AND cuenta(l_tx, 'UBICACION_IMPOSIBLE') = 0, l_est || ' ' || alertas(l_tx));
  EXCEPTION
    WHEN OTHERS THEN fallo('T16', 'ubicacion imposible', SQLERRM);
  END;

  -- T28 Tanque acumulado en 24 h: bloquea ---------------------------------------
  BEGIN
    l_v := vehiculo('TST-028', l_auto, 1600, 50);
    carga(l_sur_a, l_v, 30, h(0));
    carga(l_sur_a, l_v, 30, h(5));
    carga(l_sur_a, l_v, 30, h(10));
    carga(l_sur_a, l_v, 30, h(15));
    chequear('T28', '120 L en 24 h con tanque de 50 (umbral 100): BLOQUEADA por TANQUE_ACUMULADO',
             l_est = 'BLOQUEADA' AND cuenta(l_tx, 'TANQUE_ACUMULADO') = 1, l_est || ' ' || alertas(l_tx));
  EXCEPTION
    WHEN OTHERS THEN fallo('T28', 'tanque acumulado', SQLERRM);
  END;

  -- T29 Exceso de volumen en estacion fronteriza: bloquea ----------------------
  BEGIN
    l_v := vehiculo('TST-029', l_auto, 1600, 70);
    carga(l_sur_c, l_v, 50, h(8));
    chequear('T29', '50 L en frontera (umbral 60): APROBADA sin exceso',
             l_est = 'APROBADA' AND cuenta(l_tx, 'EXCESO_VOLUMEN') = 0, l_est || ' ' || alertas(l_tx));
    l_v := vehiculo('TST-030', l_auto, 1600, 70);
    carga(l_sur_c, l_v, 65, h(8));
    chequear('T29', '65 L en frontera: BLOQUEADA por EXCESO_VOLUMEN (gravedad ALTA)',
             l_est = 'BLOQUEADA' AND cuenta(l_tx, 'EXCESO_VOLUMEN') = 1, l_est || ' ' || alertas(l_tx));
  EXCEPTION
    WHEN OTHERS THEN fallo('T29', 'exceso fronterizo', SQLERRM);
  END;

  -- T30 Umbral de exceso segun la cilindrada --------------------------------------
  BEGIN
    l_v := vehiculo('TST-031', l_auto, 1000, 40);
    carga(l_sur_a, l_v, 30, h(8));
    carga(l_sur_a, l_v, 30, h(18));
    chequear('T30', 'auto de 1.000 cc con 60 L en el dia (umbral de su categoria 50): EXCESO_VOLUMEN',
             l_est = 'APROBADA' AND cuenta(l_tx, 'EXCESO_VOLUMEN') = 1, l_est || ' ' || alertas(l_tx));
  EXCEPTION
    WHEN OTHERS THEN fallo('T30', 'umbral por cilindrada', SQLERRM);
  END;

  -- T32 Consumo semanal frente al esperado -----------------------------------------
  BEGIN
    l_v := vehiculo('TST-032', l_auto, 1600, 70);
    carga(l_sur_a, l_v, 45, h(8));
    carga(l_sur_a, l_v, 45, h(56));
    chequear('T32', '90 L en la semana (esperado 8 L/dia x 7 x 1,5 = 84): CONSUMO_VS_ESPERADO',
             l_est = 'APROBADA' AND cuenta(l_tx, 'CONSUMO_VS_ESPERADO') = 1, l_est || ' ' || alertas(l_tx));
    chequear('T32', 'sin exceso diario (45 L por dia)', cuenta(l_tx, 'EXCESO_VOLUMEN') = 0, alertas(l_tx));
  EXCEPTION
    WHEN OTHERS THEN fallo('T32', 'consumo frente al esperado', SQLERRM);
  END;

  -- T33 Concentracion: una persona carga 4 vehiculos en la semana --------------------
  BEGIN
    l_p9 := nueva_persona('TST-P9');
    FOR i IN 1 .. 4 LOOP
      l_veh.EXTEND;
      l_veh(i) := vehiculo('TST-33' || i, l_auto, 1600, 50);
      carga(l_sur_a, l_veh(i), 10, h(8 + 24 * (i - 1)), l_p9);
    END LOOP;
    chequear('T33', 'cuarto vehiculo distinto en la semana (umbral 3): CONCENTRACION_PROPIETARIO',
             cuenta(l_tx, 'CONCENTRACION_PROPIETARIO') = 1, alertas(l_tx));
  EXCEPTION
    WHEN OTHERS THEN fallo('T33', 'concentracion por persona', SQLERRM);
  END;

  -- T19 Conciliacion con YPFB: vender mas de lo disponible -------------------------
  BEGIN
    INSERT INTO tanque_estacion VALUES (l_est_d, l_gas, 20000, 100, DATE '2026-11-02');
    INSERT INTO recepcion_combustible (id_estacion, id_combustible, nro_guia_ypfb, nro_lote, cantidad, fecha_hora)
      VALUES (l_est_d, l_gas, 'GUIA-TST-1', 'LOTE-TST-1', 50, TIMESTAMP '2026-11-03 09:00:00');
    FOR i IN 1 .. 5 LOOP     -- 5 x 40 L = 200 L vendidos; disponible 150 (+5 % = 157,5)
      carga(l_sur_d, vehiculo('TST-19' || i, l_auto, 1600, 50), 40, TIMESTAMP '2026-11-04 10:00:00' + NUMTODSINTERVAL(i, 'HOUR'));
    END LOOP;
    pkg_deteccion.p_conciliar_estacion(l_est_d, DATE '2026-11-02', DATE '2026-11-16', l_n);
    chequear('T19', 'la conciliacion semanal genera 1 alerta DESBALANCE_YPFB', l_n = 1, l_n);
    SELECT COUNT(*) INTO l_n FROM alerta
     WHERE id_estacion = l_est_d AND periodo_inicio = DATE '2026-11-02' AND id_transaccion IS NULL;
    chequear('T19', 'la alerta es de la estacion y de la semana, sin operacion asociada', l_n = 1, l_n);
    pkg_deteccion.p_conciliar_estacion(l_est_d, DATE '2026-11-02', DATE '2026-11-16', l_n);
    chequear('T19', 'repetir la conciliacion no duplica la alerta', l_n = 0, l_n);
  EXCEPTION
    WHEN OTHERS THEN fallo('T19', 'conciliacion con YPFB', SQLERRM);
  END;

  -- T40 Revision de alertas: una alerta revisada no cambia ------------------------
  BEGIN
    pkg_deteccion.p_revisar_alerta(l_alerta, 'CONFIRMADA', l_fiscal, 'Prueba');
    SELECT COUNT(*) INTO l_n FROM alerta
     WHERE id_alerta = l_alerta AND estado_revision = 'REVISADA'
       AND resultado_revision = 'CONFIRMADA' AND id_usuario_revision = l_fiscal AND fecha_revision IS NOT NULL;
    chequear('T40', 'el fiscalizador revisa una alerta: queda REVISADA con quien y cuando', l_n = 1, l_n);
    BEGIN
      pkg_deteccion.p_revisar_alerta(l_alerta, 'FALSO_POSITIVO', l_fiscal);
      fallo('T40', 'volver a revisar una alerta ya revisada', 'se acepto');
    EXCEPTION
      WHEN OTHERS THEN
        chequear('T40', 'volver a revisar una alerta ya revisada (-20008)', SQLCODE = -20008, SQLCODE);
    END;
    BEGIN
      UPDATE alerta SET resultado_revision = 'FALSO_POSITIVO' WHERE id_alerta = l_alerta;
      fallo('T40', 'cambiar directamente el resultado de una alerta revisada', 'se acepto');
    EXCEPTION
      WHEN OTHERS THEN
        chequear('T40', 'cambiar directamente el resultado de una alerta revisada (-20107)', SQLCODE = -20107, SQLCODE);
    END;
  EXCEPTION
    WHEN OTHERS THEN fallo('T40', 'revision de alertas', SQLERRM);
  END;

  ROLLBACK;
  SELECT COUNT(*) INTO l_n FROM estacion WHERE nombre LIKE 'TST-%';
  chequear('T12', 'no quedaron datos de prueba', l_n = 0);
  DBMS_OUTPUT.PUT_LINE('RESUMEN test_03_alertas: ' || g_ok || ' OK, ' || g_fallo || ' FALLO');
EXCEPTION
  WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('T12  FALLO  error inesperado en la prueba -> ' || SQLERRM);
    DBMS_OUTPUT.PUT_LINE('RESUMEN test_03_alertas: ' || g_ok || ' OK, ' || (g_fallo + 1) || ' FALLO');
END;
/
EXIT
