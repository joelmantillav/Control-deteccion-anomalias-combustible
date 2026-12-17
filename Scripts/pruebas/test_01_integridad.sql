-- ============================================================
-- test_01_integridad.sql
-- Pruebas de integridad referencial, insercion y actualizacion,
-- restricciones y reglas de integridad de los triggers (plan: T20 a T27
-- y T36 a T38) y cambio de reglas y precios desde la aplicacion (T41).
-- Cada comprobacion imprime "Txx OK" o "Txx FALLO -> motivo" y la prueba
-- sigue con las demas. Todo se deshace al final (ROLLBACK): no deja datos.
-- Uso: Scripts/pruebas/ejecutar_pruebas.sh
--      o Scripts/conectar.sh < Scripts/pruebas/test_01_integridad.sql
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
  l_txt    VARCHAR2(400);
  l_muni   NUMBER;
  l_est    NUMBER;
  l_est2   NUMBER;
  l_sur    NUMBER;
  l_gas    NUMBER;
  l_auto   NUMBER;
  l_per    NUMBER;
  l_otro   NUMBER;
  l_v1     NUMBER; l_v2 NUMBER; l_v3 NUMBER; l_v4 NUMBER;
  l_regla_max NUMBER;
  l_id     NUMBER;
  l_r      regla%ROWTYPE;
  l_nueva  NUMBER;
  l_codigo tipo_regla.codigo%TYPE;
  l_admin  NUMBER;
  l_fisc   NUMBER;
  l_base   NUMBER;
  l_valor  NUMBER;
  l_grav   regla.gravedad%TYPE;
  l_alert  NUMBER;
  l_precio NUMBER;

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

  PROCEDURE chequear(p_id IN VARCHAR2, p_txt IN VARCHAR2, p_cond IN BOOLEAN) IS
  BEGIN
    IF p_cond THEN ok(p_id, p_txt); ELSE fallo(p_id, p_txt, 'resultado distinto al esperado'); END IF;
  END chequear;

  -- Ejecuta una sentencia que debe fallar con el codigo indicado
  PROCEDURE rechaza(p_id IN VARCHAR2, p_txt IN VARCHAR2, p_sql IN VARCHAR2, p_codigo IN NUMBER) IS
  BEGIN
    EXECUTE IMMEDIATE p_sql;
    fallo(p_id, p_txt, 'se acepto (se esperaba ' || p_codigo || ')');
  EXCEPTION
    WHEN OTHERS THEN
      IF SQLCODE = p_codigo THEN
        ok(p_id, p_txt || ' (' || p_codigo || ')');
      ELSE
        fallo(p_id, p_txt, 'error ' || SQLCODE || ' en lugar de ' || p_codigo || ': ' || SUBSTR(SQLERRM, 1, 120));
      END IF;
  END rechaza;

  FUNCTION nuevo_vehiculo(p_placa IN VARCHAR2, p_duenio IN NUMBER) RETURN NUMBER IS
    l_ficha NUMBER;
    l_veh   NUMBER;
  BEGIN
    INSERT INTO ficha_aduana (nro_chasis, id_combustible, marca, modelo, anio_fabricacion, cilindrada, capacidad_tanque)
      VALUES ('CH-' || p_placa, l_gas, 'Marca', 'Modelo', 2018, 1600, 50) RETURNING id_ficha INTO l_ficha;
    INSERT INTO vehiculo (id_tipo_vehiculo, id_ficha, placa, codigo_rfid, fecha_registro)
      VALUES (l_auto, l_ficha, p_placa, 'RFID-' || p_placa, DATE '2026-01-01') RETURNING id_vehiculo INTO l_veh;
    INSERT INTO registro_ruat (id_vehiculo, id_persona, clase, servicio, fecha_alta)
      VALUES (l_veh, p_duenio, 'AUTOMOVIL', 'PARTICULAR', DATE '2026-01-01');
    RETURN l_veh;
  END nuevo_vehiculo;
BEGIN
  SELECT id_combustible   INTO l_gas  FROM combustible   WHERE nombre = 'Gasolina Especial';
  SELECT id_tipo_vehiculo INTO l_auto FROM tipo_vehiculo WHERE nombre = 'AUTO';
  SELECT id_municipio     INTO l_muni FROM municipio     WHERE nombre = 'Cochabamba';
  l_regla_max := pkg_reglas.f_id_regla_vigente('MAX_VEHICULOS_PERSONA', SYSDATE);

  -- T20 Insercion y actualizacion validas -----------------------------------
  BEGIN
    INSERT INTO estacion (id_municipio, nombre, nit, zona, latitud, longitud, es_fronteriza)
      VALUES (l_muni, 'TST-Estacion', 'NIT-TST-1', 'Prueba', -17.39, -66.15, 'N')
      RETURNING id_estacion INTO l_est;
    INSERT INTO surtidor (id_estacion, codigo) VALUES (l_est, 'S1') RETURNING id_surtidor INTO l_sur;
    INSERT INTO persona (tipo_documento, nro_documento, nombres, apellido_paterno, nacionalidad, fecha_registro)
      VALUES ('CI', 'TST-100', 'Prueba', 'Integridad', 'BOLIVIANA', DATE '2026-01-01')
      RETURNING id_persona INTO l_per;
    chequear('T20', 'insercion de estacion, surtidor y persona con datos validos',
             l_est IS NOT NULL AND l_sur IS NOT NULL AND l_per IS NOT NULL);
    UPDATE estacion SET zona = 'Prueba modificada', direccion = 'Av. de prueba' WHERE id_estacion = l_est;
    SELECT zona INTO l_txt FROM estacion WHERE id_estacion = l_est;
    chequear('T20', 'actualizacion de una estacion se guarda', l_txt = 'Prueba modificada');
    UPDATE persona SET apellido_materno = 'Actualizado' WHERE id_persona = l_per;
    SELECT apellido_materno INTO l_txt FROM persona WHERE id_persona = l_per;
    chequear('T20', 'actualizacion de una persona se guarda', l_txt = 'Actualizado');
  EXCEPTION
    WHEN OTHERS THEN fallo('T20', 'insercion y actualizacion validas', SQLERRM);
  END;

  -- T21 Integridad referencial -----------------------------------------------
  rechaza('T21', 'surtidor de una estacion inexistente',
          'INSERT INTO surtidor (id_estacion, codigo) VALUES (-1, ''S1'')', -2291);
  rechaza('T21', 'operacion con un surtidor inexistente',
          'INSERT INTO transaccion (id_surtidor, id_combustible, fecha_hora, cantidad_total, tipo_transaccion, huella_verificada)'
          || ' VALUES (-1, ' || l_gas || ', SYSTIMESTAMP, 10, ''VEHICULAR'', ''S'')', -2291);
  SELECT MIN(id_estacion) INTO l_id FROM surtidor;
  rechaza('T21', 'borrar una estacion que tiene surtidores',
          'DELETE FROM estacion WHERE id_estacion = ' || l_id, -2292);
  SELECT MIN(id_persona) INTO l_id FROM transaccion;
  rechaza('T21', 'borrar una persona que tiene operaciones',
          'DELETE FROM persona WHERE id_persona = ' || l_id, -2292);

  -- T22 Unicidad -------------------------------------------------------------
  SELECT MIN(nit) INTO l_txt FROM estacion WHERE nit NOT LIKE 'NIT-TST%';
  rechaza('T22', 'estacion con un NIT ya registrado',
          'INSERT INTO estacion (id_municipio, nombre, nit, latitud, longitud) VALUES ('
          || l_muni || ', ''TST-Dup'', ''' || l_txt || ''', -17, -66)', -1);
  SELECT MIN(nro_documento) INTO l_txt FROM persona WHERE tipo_documento = 'CI' AND nro_documento NOT LIKE 'TST%';
  rechaza('T22', 'persona con un documento ya registrado',
          'INSERT INTO persona (tipo_documento, nro_documento, nombres, apellido_paterno, nacionalidad, fecha_registro)'
          || ' VALUES (''CI'', ''' || l_txt || ''', ''X'', ''X'', ''BOLIVIANA'', SYSDATE)', -1);
  SELECT MIN(placa) INTO l_txt FROM vehiculo WHERE pais_placa = 'BOL';
  rechaza('T22', 'vehiculo con una placa ya registrada',
          'INSERT INTO vehiculo (id_tipo_vehiculo, placa, fecha_registro) VALUES ('
          || l_auto || ', ''' || l_txt || ''', SYSDATE)', -1);

  -- T23 Restricciones CHECK y NOT NULL ---------------------------------------
  rechaza('T23', 'estacion con latitud fuera de rango',
          'INSERT INTO estacion (id_municipio, nombre, nit, latitud, longitud) VALUES ('
          || l_muni || ', ''TST-Lat'', ''NIT-TST-LAT'', 200, -66)', -2290);
  rechaza('T23', 'operacion con cantidad cero',
          'INSERT INTO transaccion (id_surtidor, id_combustible, fecha_hora, cantidad_total, tipo_transaccion, huella_verificada)'
          || ' VALUES (' || l_sur || ', ' || l_gas || ', SYSTIMESTAMP, 0, ''VEHICULAR'', ''S'')', -2290);
  rechaza('T23', 'operacion con un estado que no existe',
          'INSERT INTO transaccion (id_surtidor, id_combustible, fecha_hora, cantidad_total, tipo_transaccion, huella_verificada, estado)'
          || ' VALUES (' || l_sur || ', ' || l_gas || ', SYSTIMESTAMP, 5, ''VEHICULAR'', ''S'', ''ANULADA'')', -2290);
  rechaza('T23', 'usuario OPERADOR sin estacion asignada',
          'INSERT INTO usuario_app (username, password_hash, sal, rol) VALUES (''tst_op'', ''x'', ''x'', ''OPERADOR'')', -2290);
  rechaza('T23', 'persona sin nombres (NOT NULL)',
          'INSERT INTO persona (tipo_documento, nro_documento, apellido_paterno, nacionalidad, fecha_registro)'
          || ' VALUES (''CI'', ''TST-101'', ''X'', ''BOLIVIANA'', SYSDATE)', -1400);

  -- T24 El historial de operaciones no se modifica ni se borra ---------------
  SELECT MIN(id_transaccion) INTO l_id FROM transaccion WHERE estado = 'APROBADA';
  rechaza('T24', 'modificar una operacion registrada',
          'UPDATE transaccion SET cantidad_total = cantidad_total + 1 WHERE id_transaccion = ' || l_id, -20106);
  rechaza('T24', 'borrar una operacion registrada',
          'DELETE FROM transaccion WHERE id_transaccion = ' || l_id, -20106);
  rechaza('T24', 'modificar el detalle de precios de una operacion',
          'UPDATE detalle_transaccion SET cantidad = cantidad WHERE id_transaccion = ' || l_id, -20106);

  -- T25 Beneficio: maximo de vehiculos por persona y requisitos --------------
  BEGIN
    INSERT INTO huella_digital (id_persona, plantilla, fecha_enrolamiento)
      VALUES (l_per, TO_BLOB(HEXTORAW('00')), DATE '2026-01-01');
    l_v1 := nuevo_vehiculo('TST-101', l_per);
    l_v2 := nuevo_vehiculo('TST-102', l_per);
    l_v3 := nuevo_vehiculo('TST-103', l_per);
    INSERT INTO registro_beneficio (id_vehiculo, id_persona, id_regla, fecha_inicio)
      VALUES (l_v1, l_per, l_regla_max, DATE '2026-02-01');
    INSERT INTO registro_beneficio (id_vehiculo, id_persona, id_regla, fecha_inicio)
      VALUES (l_v2, l_per, l_regla_max, DATE '2026-02-01');
    ok('T25', 'beneficio para 2 vehiculos de la misma persona');
  EXCEPTION
    WHEN OTHERS THEN fallo('T25', 'beneficio para 2 vehiculos de la misma persona', SQLERRM);
  END;
  rechaza('T25', 'beneficio para un tercer vehiculo (maximo 2)',
          'INSERT INTO registro_beneficio (id_vehiculo, id_persona, id_regla, fecha_inicio) VALUES ('
          || l_v3 || ', ' || l_per || ', ' || l_regla_max || ', DATE ''2026-02-01'')', -20104);
  INSERT INTO persona (tipo_documento, nro_documento, nombres, apellido_paterno, nacionalidad, fecha_registro)
    VALUES ('CI', 'TST-102', 'Otra', 'Persona', 'BOLIVIANA', DATE '2026-01-01') RETURNING id_persona INTO l_otro;
  rechaza('T25', 'beneficio para un vehiculo del que no es propietario',
          'INSERT INTO registro_beneficio (id_vehiculo, id_persona, id_regla, fecha_inicio) VALUES ('
          || l_v3 || ', ' || l_otro || ', ' || l_regla_max || ', DATE ''2026-02-01'')', -20105);

  -- T26 Reglas y precios: gravedad y vigencias sin solaparse -----------------
  SELECT r.* INTO l_r FROM regla r WHERE r.id_regla = l_regla_max;
  rechaza('T26', 'regla de anomalia sin gravedad',
          'INSERT INTO regla (id_tipo_regla, valor, fecha_inicio) SELECT id_tipo_regla, 1, DATE ''2030-01-01'''
          || ' FROM tipo_regla WHERE codigo = ''EXCESO_VOLUMEN''', -20101);
  rechaza('T26', 'nueva version de regla que se solapa con la vigente',
          'INSERT INTO regla (id_tipo_regla, valor, fecha_inicio) VALUES ('
          || l_r.id_tipo_regla || ', 5, DATE ''2026-06-01'')', -20102);
  SELECT MIN(id_precio) INTO l_id FROM precio_combustible WHERE fecha_fin IS NULL AND tipo_precio = 'SUBVENCIONADO';
  rechaza('T26', 'precio que se solapa con el vigente del mismo combustible',
          'INSERT INTO precio_combustible (id_combustible, tipo_precio, precio_unitario, fecha_inicio)'
          || ' SELECT id_combustible, tipo_precio, 9, fecha_inicio + 1 FROM precio_combustible WHERE id_precio = ' || l_id,
          -20113);

  -- T27 Operacion bloqueada sin detalle y bitacoras inmutables ---------------
  SELECT MIN(id_transaccion) INTO l_id FROM transaccion WHERE estado = 'BLOQUEADA';
  SELECT MIN(id_precio) INTO l_n FROM precio_combustible;
  rechaza('T27', 'agregar detalle de precios a una operacion BLOQUEADA',
          'INSERT INTO detalle_transaccion (id_transaccion, nro_linea, id_precio, cantidad, motivo_precio) VALUES ('
          || l_id || ', 1, ' || l_n || ', 1, ''CUOTA'')', -20110);
  rechaza('T27', 'modificar la bitacora de operaciones',
          'UPDATE bitacora_operacion SET usuario_app = ''otro'' WHERE ROWNUM = 1', -20112);
  rechaza('T27', 'borrar la bitacora de accesos de la aplicacion',
          'DELETE FROM bitacora_acceso_app WHERE ROWNUM = 1', -20112);

  -- T36 Reclamo de calidad con un lote de otra estacion ----------------------
  SELECT MIN(id_recepcion) INTO l_id FROM recepcion_combustible;
  SELECT MIN(e.id_estacion) INTO l_est2 FROM estacion e
   WHERE e.id_estacion <> (SELECT id_estacion FROM recepcion_combustible WHERE id_recepcion = l_id);
  rechaza('T36', 'reclamo que cita un lote recibido por otra estacion',
          'INSERT INTO reclamo_calidad (id_estacion, id_combustible, id_recepcion, fecha_hora, tipo_reclamo, descripcion)'
          || ' SELECT ' || l_est2 || ', id_combustible, id_recepcion, SYSTIMESTAMP, ''ADULTERACION'', ''Prueba'''
          || ' FROM recepcion_combustible WHERE id_recepcion = ' || l_id, -20111);

  -- T37 Categorias de cilindrada sin solaparse --------------------------------
  rechaza('T37', 'categoria de cilindrada que se solapa con otra',
          'INSERT INTO categoria_cilindrada (codigo, nombre, cc_min, cc_max) VALUES (''TST'', ''Prueba'', 1200, 1300)',
          -20109);

  -- T38 Regla usada: no se modifica; se crea una version nueva ---------------
  SELECT MIN(cv.id_regla_cuota) INTO l_id FROM carga_vehicular cv WHERE cv.id_regla_cuota IS NOT NULL;
  rechaza('T38', 'modificar el valor de una regla ya usada por operaciones',
          'UPDATE regla SET valor = valor + 1 WHERE id_regla = ' || l_id, -20108);
  BEGIN
    SELECT r.* INTO l_r FROM regla r WHERE r.id_regla = l_id;
    SELECT COUNT(*) INTO l_n FROM carga_vehicular WHERE id_regla_cuota = l_id;
    IF l_r.fecha_fin IS NOT NULL THEN
      -- la cuota de la primera carga ya fue reemplazada: tomar la version vigente de esa misma regla
      SELECT r.* INTO l_r FROM regla r
       WHERE r.id_tipo_regla = l_r.id_tipo_regla
         AND DECODE(r.id_tipo_vehiculo, l_r.id_tipo_vehiculo, 1, 0) = 1
         AND DECODE(r.id_combustible, l_r.id_combustible, 1, 0) = 1
         AND DECODE(r.id_tipo_periodo, l_r.id_tipo_periodo, 1, 0) = 1
         AND DECODE(r.solo_fronteriza, l_r.solo_fronteriza, 1, 0) = 1
         AND DECODE(r.id_categoria_cilindrada, l_r.id_categoria_cilindrada, 1, 0) = 1
         AND DECODE(r.id_departamento, l_r.id_departamento, 1, 0) = 1
         AND r.fecha_fin IS NULL;
      SELECT COUNT(*) INTO l_n FROM carga_vehicular WHERE id_regla_cuota = l_r.id_regla;
    END IF;
    SELECT codigo INTO l_codigo FROM tipo_regla WHERE id_tipo_regla = l_r.id_tipo_regla;
    pkg_reglas.p_crear_version_regla(
      p_codigo_regla => l_codigo,
      p_id_tipo_vehiculo => l_r.id_tipo_vehiculo, p_id_combustible => l_r.id_combustible,
      p_id_tipo_periodo => l_r.id_tipo_periodo, p_solo_fronteriza => l_r.solo_fronteriza,
      p_id_categoria_cilindrada => l_r.id_categoria_cilindrada, p_id_departamento => l_r.id_departamento,
      p_valor => l_r.valor - 5, p_valor_secundario => l_r.valor_secundario, p_gravedad => l_r.gravedad,
      p_fecha_inicio => TRUNC(SYSDATE) + 1);
    SELECT TO_CHAR(fecha_fin, 'YYYY-MM-DD') INTO l_txt FROM regla WHERE id_regla = l_r.id_regla;
    chequear('T38', 'la version anterior se cierra el dia que empieza la nueva',
             l_txt = TO_CHAR(TRUNC(SYSDATE) + 1, 'YYYY-MM-DD'));
    SELECT MAX(id_regla) INTO l_nueva FROM regla
     WHERE id_tipo_regla = l_r.id_tipo_regla AND fecha_inicio = TRUNC(SYSDATE) + 1 AND valor = l_r.valor - 5;
    chequear('T38', 'la nueva version queda registrada con el nuevo valor', l_nueva IS NOT NULL);
    SELECT COUNT(*) INTO l_id FROM carga_vehicular WHERE id_regla_cuota = l_r.id_regla;
    chequear('T38', 'las operaciones anteriores siguen apuntando a la version original (' || l_n || ')', l_id = l_n);
  EXCEPTION
    WHEN OTHERS THEN fallo('T38', 'crear una version nueva de una regla usada', SQLERRM);
  END;

  -- T41 Reglas y precios desde la aplicacion (pkg_parametros, solo ADMIN) ----
  BEGIN
    pkg_usuarios.p_crear_usuario('tst_t41admin', 'Prueba_2026x', 'ADMIN', p_id_usuario => l_admin);
    pkg_usuarios.p_crear_usuario('tst_t41fisc', 'Prueba_2026x', 'FISCALIZADOR', p_id_usuario => l_fisc);
    SELECT id_regla, valor, gravedad, nro_alertas INTO l_base, l_valor, l_grav, l_alert FROM (
      SELECT id_regla, valor, gravedad, nro_alertas FROM v_gestion_reglas
       WHERE codigo_regla = 'EXCESO_VOLUMEN' AND estado = 'VIGENTE' AND fecha_fin IS NULL
       ORDER BY nro_alertas DESC, id_regla)
     WHERE ROWNUM = 1;

    BEGIN
      pkg_parametros.p_nueva_version_regla(l_fisc, l_base, l_valor + 5, NULL, l_grav, TRUNC(SYSDATE) + 2, l_nueva);
      fallo('T41', 'un fiscalizador cambia una regla', 'se acepto (se esperaba -20019)');
    EXCEPTION WHEN OTHERS THEN
      chequear('T41', 'un fiscalizador no puede cambiar reglas (-20019)', SQLCODE = -20019);
    END;
    BEGIN
      pkg_parametros.p_nueva_version_regla(l_admin, l_base, l_valor + 5, NULL, l_grav, TRUNC(SYSDATE) - 1, l_nueva);
      fallo('T41', 'una version hacia atras', 'se acepto (se esperaba -20036)');
    EXCEPTION WHEN OTHERS THEN
      chequear('T41', 'una regla no se cambia hacia atras (-20036)', SQLCODE = -20036);
    END;

    pkg_parametros.p_nueva_version_regla(l_admin, l_base, l_valor + 5, NULL, l_grav, TRUNC(SYSDATE) + 2, l_nueva);
    SELECT r.* INTO l_r FROM regla r WHERE r.id_regla = l_base;
    chequear('T41', 'el administrador programa una version nueva y rige desde su fecha',
             pkg_reglas.f_id_regla_vigente('EXCESO_VOLUMEN', TRUNC(SYSDATE) + 3, l_r.id_tipo_vehiculo,
               l_r.id_combustible, l_r.id_tipo_periodo, l_r.solo_fronteriza, l_r.id_categoria_cilindrada,
               l_r.id_departamento) = l_nueva);
    SELECT COUNT(*) INTO l_n FROM regla WHERE id_regla = l_base AND valor = l_valor AND fecha_fin = TRUNC(SYSDATE) + 2;
    SELECT COUNT(*) INTO l_id FROM alerta WHERE id_regla = l_base;
    chequear('T41', 'la version anterior conserva su valor y sus alertas (' || l_alert || ')', l_n = 1 AND l_id = l_alert);

    SELECT MIN(id_regla) INTO l_id FROM v_gestion_reglas WHERE codigo_regla = 'CUOTA_SUBVENCIONADA' AND estado = 'VIGENTE';
    rechaza('T41', 'dar de baja una cuota (solo se cambia con una version nueva)',
            'BEGIN pkg_parametros.p_cerrar_regla(' || l_admin || ', ' || l_id || ', NULL); END;', -20039);

    SELECT id_combustible INTO l_id FROM combustible WHERE nombre = 'Diesel Oil';
    pkg_parametros.p_nuevo_precio(l_admin, l_id, 'INTERNACIONAL', 8.75, TRUNC(SYSDATE) + 2, l_precio);
    chequear('T41', 'un precio nuevo programado rige desde su fecha y no antes',
             pkg_reglas.f_id_precio_vigente(l_id, 'INTERNACIONAL', TRUNC(SYSDATE) + 3) = l_precio
             AND pkg_reglas.f_id_precio_vigente(l_id, 'INTERNACIONAL', SYSTIMESTAMP) <> l_precio);
    SELECT COUNT(*) INTO l_n FROM bitacora_operacion
     WHERE usuario_app = 'tst_t41admin' AND tabla IN ('REGLA', 'PRECIO_COMBUSTIBLE');
    chequear('T41', 'la bitacora registra al administrador en cada cambio (' || l_n || ')', l_n = 4);
  EXCEPTION
    WHEN OTHERS THEN fallo('T41', 'cambiar reglas y precios desde la aplicacion', SQLERRM);
  END;

  ROLLBACK;
  SELECT COUNT(*) INTO l_n FROM estacion WHERE nombre LIKE 'TST-%';
  chequear('T20', 'no quedaron datos de prueba', l_n = 0);
  DBMS_OUTPUT.PUT_LINE('RESUMEN test_01_integridad: ' || g_ok || ' OK, ' || g_fallo || ' FALLO');
EXCEPTION
  WHEN OTHERS THEN
    ROLLBACK;
    DBMS_OUTPUT.PUT_LINE('T20  FALLO  error inesperado en la prueba -> ' || SQLERRM);
    DBMS_OUTPUT.PUT_LINE('RESUMEN test_01_integridad: ' || g_ok || ' OK, ' || (g_fallo + 1) || ' FALLO');
END;
/
EXIT
