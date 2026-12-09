-- ============================================================
-- 15_pkg_abastecimiento.sql
-- Registro de abastecimientos desde la aplicacion (solo OPERADOR) y
-- lectura de operaciones para la ficha, el historial y los resumenes.
-- Contiene:
--   * Tabla solicitud_operacion: una fila por solicitud del formulario
--     (token unico). Hace idempotente el registro: repetir la misma
--     solicitud (doble clic, reintento, "atras" y reenviar) devuelve el
--     mismo ticket sin duplicar la operacion.
--   * Vistas de lectura para la cuenta de servicio u_app (rol_app):
--       v_catalogo_surtidor, v_catalogo_combustible_estacion, v_ficha_operacion,
--       v_resumen_operaciones_dia, v_resumen_reglas_dia.
--     Las dos ultimas son agregadas (sin personas, placas ni tickets): son
--     las unicas que lee el rol ANALISTA. La ficha y el historial
--     individual usan v_historial_carga y v_alerta_detalle (05_vistas.sql).
--   * Paquete pkg_abastecimiento: unica puerta de ESCRITURA de la
--     aplicacion para operaciones. Comprueba que quien llama sea un
--     OPERADOR activo con estacion, que el surtidor sea de esa estacion y
--     este activo, y delega en pkg_transacciones (que decide precios,
--     alertas y estado). Usa la fecha y hora de Oracle. Una operacion
--     BLOQUEADA no es un error: se guarda con sus alertas.
-- Re-ejecutable (CREATE OR REPLACE; la tabla se crea solo si falta).
-- El paquete no hace COMMIT ni ROLLBACK: la aplicacion confirma al terminar
-- el bloque, de modo que operacion, alertas y solicitud van en una sola
-- transaccion; ante cualquier error Oracle deshace todo.
-- Errores: -20021 quien llama no es un operador activo con estacion,
--          -20022 surtidor ajeno a la estacion o inactivo,
--          -20023 solicitud (token) no valida o de otro usuario,
--          -20024 placa no registrada,
--          -20025 la estacion no maneja ese combustible.
--          (mas los -20001 a -20007 de pkg_transacciones)
-- Se ejecuta despues de 07_pkg_transacciones.sql, 12_seguridad.sh y 14_pkg_gestion.sql.
-- ============================================================
ALTER SESSION SET CONTAINER = FREEPDB1;
ALTER SESSION SET CURRENT_SCHEMA = combustible;
SET DEFINE OFF
SET SERVEROUTPUT ON

-- ------------------------------------------------------------
-- Tabla de solicitudes (idempotencia)
-- ------------------------------------------------------------
DECLARE
  l_n NUMBER;
BEGIN
  SELECT COUNT(*) INTO l_n FROM all_tables WHERE owner = 'COMBUSTIBLE' AND table_name = 'SOLICITUD_OPERACION';
  IF l_n = 0 THEN
    EXECUTE IMMEDIATE '
      CREATE TABLE solicitud_operacion (
        token           VARCHAR2(32) NOT NULL,
        id_usuario      NUMBER(6)    NOT NULL,
        id_transaccion  NUMBER(12),
        fecha_hora      TIMESTAMP DEFAULT SYSTIMESTAMP NOT NULL,
        CONSTRAINT pk_solicitud_operacion PRIMARY KEY (token),
        CONSTRAINT fk_solicitud_usuario FOREIGN KEY (id_usuario)
          REFERENCES usuario_app (id_usuario),
        CONSTRAINT fk_solicitud_transaccion FOREIGN KEY (id_transaccion)
          REFERENCES transaccion (id_transaccion),
        CONSTRAINT ck_solicitud_token CHECK (REGEXP_LIKE(token, ''^[0-9a-f]{32}$''))
      )';
    EXECUTE IMMEDIATE 'CREATE INDEX ix_solicitud_transaccion ON solicitud_operacion (id_transaccion)';
    EXECUTE IMMEDIATE 'CREATE INDEX ix_solicitud_usuario ON solicitud_operacion (id_usuario)';
  END IF;
END;
/

-- ------------------------------------------------------------
-- Vistas de lectura
-- ------------------------------------------------------------
CREATE OR REPLACE VIEW v_catalogo_surtidor AS
SELECT s.id_surtidor, s.id_estacion, s.codigo, s.estado
  FROM surtidor s;

-- Combustibles que maneja cada estacion (tienen tanque) y su unidad
CREATE OR REPLACE VIEW v_catalogo_combustible_estacion AS
SELECT t.id_estacion, c.id_combustible, c.nombre AS combustible, u.simbolo AS unidad
  FROM tanque_estacion t
  JOIN combustible c   ON c.id_combustible = t.id_combustible
  JOIN unidad_medida u ON u.id_unidad = c.id_unidad;

-- Ficha de una operacion: el historial aplanado mas el motivo declarado de la compra en bidon
CREATE OR REPLACE VIEW v_ficha_operacion AS
SELECT h.*, cb.motivo_declarado
  FROM v_historial_carga h
  LEFT JOIN compra_bidon cb ON cb.id_transaccion = h.id_transaccion;

-- Resumen por dia, estacion y combustible. Una fila de v_historial_carga es una
-- operacion, asi que contar y sumar aqui no duplica nada. El volumen despachado
-- suma solo las APROBADAS; lo solicitado en las BLOQUEADAS va aparte y nunca es consumo.
CREATE OR REPLACE VIEW v_resumen_operaciones_dia AS
SELECT TRUNC(CAST(h.fecha_hora AS DATE)) AS dia,
       h.id_estacion,
       h.estacion,
       h.id_combustible,
       h.combustible,
       h.unidad,
       SUM(CASE WHEN h.estado = 'APROBADA'  THEN 1 ELSE 0 END)                 AS aprobadas,
       SUM(CASE WHEN h.estado = 'BLOQUEADA' THEN 1 ELSE 0 END)                 AS bloqueadas,
       SUM(CASE WHEN h.estado = 'APROBADA'  THEN h.cantidad_total ELSE 0 END)  AS volumen_despachado,
       SUM(CASE WHEN h.estado = 'BLOQUEADA' THEN h.cantidad_total ELSE 0 END)  AS volumen_bloqueado
  FROM v_historial_carga h
 GROUP BY TRUNC(CAST(h.fecha_hora AS DATE)), h.id_estacion, h.estacion,
          h.id_combustible, h.combustible, h.unidad;

-- Operaciones que activaron cada regla de deteccion (por transaccion). Una operacion con
-- varias reglas aparece en cada una de ellas: sirve para ver cada regla por separado, no para
-- sumar entre reglas (para totales usar v_resumen_operaciones_dia). No lleva volumen
-- por regla justamente para que nadie lo sume dos veces.
CREATE OR REPLACE VIEW v_resumen_reglas_dia AS
SELECT TRUNC(CAST(t.fecha_hora AS DATE)) AS dia,
       e.id_estacion,
       e.nombre                          AS estacion,
       c.id_combustible,
       c.nombre                          AS combustible,
       u.simbolo                         AS unidad,
       a.codigo_regla,
       a.bloqueante,
       COUNT(DISTINCT a.id_transaccion)  AS operaciones,
       COUNT(DISTINCT CASE WHEN t.estado = 'APROBADA'  THEN a.id_transaccion END) AS aprobadas,
       COUNT(DISTINCT CASE WHEN t.estado = 'BLOQUEADA' THEN a.id_transaccion END) AS bloqueadas
  FROM v_alerta_detalle a
  JOIN transaccion t   ON t.id_transaccion = a.id_transaccion
  JOIN surtidor s      ON s.id_surtidor = t.id_surtidor
  JOIN estacion e      ON e.id_estacion = s.id_estacion
  JOIN combustible c   ON c.id_combustible = t.id_combustible
  JOIN unidad_medida u ON u.id_unidad = c.id_unidad
 WHERE a.id_transaccion IS NOT NULL
 GROUP BY TRUNC(CAST(t.fecha_hora AS DATE)), e.id_estacion, e.nombre,
          c.id_combustible, c.nombre, u.simbolo, a.codigo_regla, a.bloqueante;

GRANT SELECT ON v_ficha_operacion              TO rol_app;
GRANT SELECT ON v_catalogo_surtidor            TO rol_app;
GRANT SELECT ON v_catalogo_combustible_estacion TO rol_app;
GRANT SELECT ON v_resumen_operaciones_dia      TO rol_app;
GRANT SELECT ON v_resumen_reglas_dia           TO rol_app;

-- ------------------------------------------------------------
-- Especificacion
-- ------------------------------------------------------------
CREATE OR REPLACE PACKAGE pkg_abastecimiento AUTHID DEFINER AS
  -- p_usuario: id del operador de la sesion. p_token: 32 hex minusculas, uno por formulario.
  -- p_repetida = 'S' si la solicitud ya estaba registrada (se devuelve la misma operacion).
  PROCEDURE p_registrar_carga(
    p_usuario        IN  NUMBER,
    p_token          IN  VARCHAR2,
    p_id_surtidor    IN  NUMBER,
    p_placa          IN  VARCHAR2,
    p_id_persona     IN  NUMBER,
    p_id_combustible IN  NUMBER,
    p_cantidad       IN  NUMBER,
    p_huella         IN  CHAR,
    p_rfid           IN  CHAR,
    p_id_transaccion OUT NUMBER,
    p_nro_ticket     OUT NUMBER,
    p_estado         OUT VARCHAR2,
    p_repetida       OUT CHAR);

  PROCEDURE p_registrar_bidon(
    p_usuario         IN  NUMBER,
    p_token           IN  VARCHAR2,
    p_id_surtidor     IN  NUMBER,
    p_id_persona      IN  NUMBER,
    p_id_combustible  IN  NUMBER,
    p_cantidad        IN  NUMBER,
    p_nro_recipientes IN  NUMBER,
    p_motivo          IN  VARCHAR2,
    p_huella          IN  CHAR,
    p_id_transaccion  OUT NUMBER,
    p_nro_ticket      OUT NUMBER,
    p_estado          OUT VARCHAR2,
    p_repetida        OUT CHAR);
END pkg_abastecimiento;
/
SHOW ERRORS

-- ------------------------------------------------------------
-- Cuerpo
-- ------------------------------------------------------------
CREATE OR REPLACE PACKAGE BODY pkg_abastecimiento AS

  -- Valida al operador, el surtidor y el combustible, y reserva el token.
  -- Devuelve TRUE si la solicitud es nueva; FALSE si ya existia (y entonces
  -- devuelve la operacion original en los OUT).
  FUNCTION abrir(
    p_usuario        IN  NUMBER,
    p_token          IN  VARCHAR2,
    p_id_surtidor    IN  NUMBER,
    p_id_combustible IN  NUMBER,
    p_id_transaccion OUT NUMBER,
    p_nro_ticket     OUT NUMBER,
    p_estado         OUT VARCHAR2) RETURN BOOLEAN IS
    l_estacion  usuario_app.id_estacion%TYPE;
    l_sur_est   surtidor.id_estacion%TYPE;
    l_sur_estado surtidor.estado%TYPE;
    l_dueno     solicitud_operacion.id_usuario%TYPE;
    l_n         NUMBER;
  BEGIN
    BEGIN
      SELECT id_estacion INTO l_estacion
        FROM usuario_app
       WHERE id_usuario = p_usuario AND rol = 'OPERADOR' AND estado = 'ACTIVO' AND id_estacion IS NOT NULL;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20021, 'Solo un operador activo con estacion asignada puede registrar abastecimientos');
    END;

    IF p_token IS NULL OR NOT REGEXP_LIKE(p_token, '^[0-9a-f]{32}$') THEN
      RAISE_APPLICATION_ERROR(-20023, 'Solicitud no valida: recargue el formulario');
    END IF;

    pkg_usuarios.p_fijar_contexto(p_usuario);

    -- Reserva del token. Si otra sesion lo esta insertando en este instante, el INSERT espera
    -- su COMMIT y despues falla por duplicado: el segundo envio recupera la operacion del primero.
    BEGIN
      INSERT INTO solicitud_operacion (token, id_usuario) VALUES (p_token, p_usuario);
    EXCEPTION
      WHEN DUP_VAL_ON_INDEX THEN
        SELECT id_usuario, id_transaccion INTO l_dueno, p_id_transaccion
          FROM solicitud_operacion WHERE token = p_token;
        IF l_dueno <> p_usuario OR p_id_transaccion IS NULL THEN
          RAISE_APPLICATION_ERROR(-20023, 'Solicitud no valida: recargue el formulario');
        END IF;
        SELECT nro_ticket, estado INTO p_nro_ticket, p_estado
          FROM transaccion WHERE id_transaccion = p_id_transaccion;
        RETURN FALSE;
    END;

    -- Surtidor: de la estacion del operador y activo (se comprueba primero la pertenencia
    -- para no revelar el estado de surtidores ajenos)
    BEGIN
      SELECT id_estacion, estado INTO l_sur_est, l_sur_estado FROM surtidor WHERE id_surtidor = p_id_surtidor;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        l_sur_est := NULL;
    END;
    IF l_sur_est IS NULL OR l_sur_est <> l_estacion THEN
      RAISE_APPLICATION_ERROR(-20022, 'El surtidor no pertenece a su estacion');
    END IF;
    IF l_sur_estado <> 'ACTIVO' THEN
      RAISE_APPLICATION_ERROR(-20022, 'El surtidor esta inactivo');
    END IF;

    SELECT COUNT(*) INTO l_n FROM tanque_estacion
     WHERE id_estacion = l_estacion AND id_combustible = p_id_combustible;
    IF l_n = 0 THEN
      RAISE_APPLICATION_ERROR(-20025, 'La estacion no maneja ese combustible');
    END IF;
    RETURN TRUE;
  END abrir;

  PROCEDURE cerrar(p_token IN VARCHAR2, p_id_transaccion IN NUMBER) IS
  BEGIN
    UPDATE solicitud_operacion SET id_transaccion = p_id_transaccion WHERE token = p_token;
    pkg_usuarios.p_limpiar_contexto;
  END cerrar;

  PROCEDURE p_registrar_carga(
    p_usuario        IN  NUMBER,
    p_token          IN  VARCHAR2,
    p_id_surtidor    IN  NUMBER,
    p_placa          IN  VARCHAR2,
    p_id_persona     IN  NUMBER,
    p_id_combustible IN  NUMBER,
    p_cantidad       IN  NUMBER,
    p_huella         IN  CHAR,
    p_rfid           IN  CHAR,
    p_id_transaccion OUT NUMBER,
    p_nro_ticket     OUT NUMBER,
    p_estado         OUT VARCHAR2,
    p_repetida       OUT CHAR) IS
    l_vehiculo vehiculo.id_vehiculo%TYPE;
  BEGIN
    p_repetida := 'N';
    IF NOT abrir(p_usuario, p_token, p_id_surtidor, p_id_combustible,
                 p_id_transaccion, p_nro_ticket, p_estado) THEN
      p_repetida := 'S';
      pkg_usuarios.p_limpiar_contexto;
      RETURN;
    END IF;

    BEGIN
      SELECT id_vehiculo INTO l_vehiculo
        FROM (SELECT id_vehiculo FROM vehiculo
               WHERE placa = UPPER(TRIM(p_placa))
               ORDER BY CASE pais_placa WHEN 'BOL' THEN 0 ELSE 1 END, id_vehiculo)
       WHERE ROWNUM = 1;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20024, 'La placa no esta registrada');
    END;

    pkg_transacciones.p_registrar_carga_vehicular(
      p_id_surtidor => p_id_surtidor, p_id_vehiculo => l_vehiculo, p_id_persona => p_id_persona,
      p_id_combustible => p_id_combustible, p_cantidad => p_cantidad, p_fecha_hora => SYSTIMESTAMP,
      p_huella_verificada => p_huella, p_rfid_leido => p_rfid,
      p_id_transaccion => p_id_transaccion, p_nro_ticket => p_nro_ticket, p_estado => p_estado);
    cerrar(p_token, p_id_transaccion);
  EXCEPTION
    WHEN OTHERS THEN
      pkg_usuarios.p_limpiar_contexto;
      RAISE;
  END p_registrar_carga;

  PROCEDURE p_registrar_bidon(
    p_usuario         IN  NUMBER,
    p_token           IN  VARCHAR2,
    p_id_surtidor     IN  NUMBER,
    p_id_persona      IN  NUMBER,
    p_id_combustible  IN  NUMBER,
    p_cantidad        IN  NUMBER,
    p_nro_recipientes IN  NUMBER,
    p_motivo          IN  VARCHAR2,
    p_huella          IN  CHAR,
    p_id_transaccion  OUT NUMBER,
    p_nro_ticket      OUT NUMBER,
    p_estado          OUT VARCHAR2,
    p_repetida        OUT CHAR) IS
  BEGIN
    p_repetida := 'N';
    IF NOT abrir(p_usuario, p_token, p_id_surtidor, p_id_combustible,
                 p_id_transaccion, p_nro_ticket, p_estado) THEN
      p_repetida := 'S';
      pkg_usuarios.p_limpiar_contexto;
      RETURN;
    END IF;

    pkg_transacciones.p_registrar_compra_bidon(
      p_id_surtidor => p_id_surtidor, p_id_persona => p_id_persona, p_id_combustible => p_id_combustible,
      p_cantidad => p_cantidad, p_nro_recipientes => p_nro_recipientes,
      p_motivo_declarado => SUBSTR(TRIM(p_motivo), 1, 200), p_fecha_hora => SYSTIMESTAMP,
      p_huella_verificada => p_huella,
      p_id_transaccion => p_id_transaccion, p_nro_ticket => p_nro_ticket, p_estado => p_estado);
    cerrar(p_token, p_id_transaccion);
  EXCEPTION
    WHEN OTHERS THEN
      pkg_usuarios.p_limpiar_contexto;
      RAISE;
  END p_registrar_bidon;

END pkg_abastecimiento;
/
SHOW ERRORS

-- ------------------------------------------------------------
-- Permisos: rol_app ejecuta pkg_abastecimiento (como pkg_acceso y pkg_gestion);
-- no recibe acceso a tablas ni a pkg_transacciones.
-- ------------------------------------------------------------
GRANT EXECUTE ON pkg_abastecimiento TO rol_app;

-- ------------------------------------------------------------
-- Verificacion (SAVEPOINT, se deshace: no deja datos).
-- ------------------------------------------------------------
DECLARE
  l_n       NUMBER;
  l_est     NUMBER;
  l_est_b   NUMBER;
  l_sur     NUMBER;
  l_sur_off NUMBER;
  l_sur_b   NUMBER;
  l_comb    NUMBER;
  l_otro    NUMBER;
  l_admin   NUMBER;
  l_op      NUMBER;
  l_op_b    NUMBER;
  l_pers    NUMBER;
  l_tipo    NUMBER;
  l_tx      NUMBER;
  l_tx2     NUMBER;
  l_tk      NUMBER;
  l_tk2     NUMBER;
  l_estado  VARCHAR2(10);
  l_rep     CHAR(1);
  l_tok1    CONSTANT VARCHAR2(32) := 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa1';
  l_tok2    CONSTANT VARCHAR2(32) := 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa2';
  l_tok3    CONSTANT VARCHAR2(32) := 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa3';
  l_tok4    CONSTANT VARCHAR2(32) := 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa4';
  l_seq     NUMBER := 0;

  FUNCTION tk RETURN VARCHAR2 IS
  BEGIN
    l_seq := l_seq + 1;
    RETURN 'bbbbbbbbbbbbbbbbbbbbbbbbbbbb' || LPAD(l_seq, 4, '0');
  END tk;

  PROCEDURE chequear(p_nombre IN VARCHAR2, p_ok IN BOOLEAN) IS
  BEGIN
    IF p_ok THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre);
    ELSE
      RAISE_APPLICATION_ERROR(-20999, '15_pkg_abastecimiento: FALLO ' || p_nombre);
    END IF;
  END chequear;

  PROCEDURE espera(p_nombre IN VARCHAR2, p_esperado IN NUMBER, p_obtenido IN NUMBER) IS
  BEGIN
    IF p_esperado = p_obtenido THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre || ' (' || p_esperado || ')');
    ELSE
      RAISE_APPLICATION_ERROR(-20999, '15_pkg_abastecimiento: FALLO ' || p_nombre
                                      || ' (esperado ' || p_esperado || ', obtenido ' || p_obtenido || ')');
    END IF;
  END espera;

  PROCEDURE carga(p_op IN NUMBER, p_tok IN VARCHAR2, p_sur IN NUMBER, p_placa IN VARCHAR2, p_cant IN NUMBER) IS
  BEGIN
    pkg_abastecimiento.p_registrar_carga(p_op, p_tok, p_sur, p_placa, l_pers, l_comb, p_cant, 'S', 'S',
                                         l_tx, l_tk, l_estado, l_rep);
  END carga;
BEGIN
  SELECT COUNT(*) INTO l_n FROM all_objects
   WHERE owner = 'COMBUSTIBLE' AND status = 'VALID'
     AND ((object_name = 'PKG_ABASTECIMIENTO' AND object_type IN ('PACKAGE', 'PACKAGE BODY'))
          OR (object_type = 'VIEW' AND object_name IN ('V_CATALOGO_SURTIDOR', 'V_CATALOGO_COMBUSTIBLE_ESTACION',
                                                       'V_RESUMEN_OPERACIONES_DIA', 'V_RESUMEN_REGLAS_DIA', 'V_FICHA_OPERACION')));
  chequear('paquete (2) y 5 vistas VALID', l_n = 7);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND owner = 'COMBUSTIBLE'
     AND ((table_name = 'PKG_ABASTECIMIENTO' AND privilege = 'EXECUTE')
          OR (table_name IN ('V_CATALOGO_SURTIDOR', 'V_CATALOGO_COMBUSTIBLE_ESTACION',
                             'V_RESUMEN_OPERACIONES_DIA', 'V_RESUMEN_REGLAS_DIA', 'V_FICHA_OPERACION') AND privilege = 'SELECT'));
  chequear('rol_app: EXECUTE pkg_abastecimiento y SELECT en las 5 vistas', l_n = 6);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND table_name IN ('PKG_TRANSACCIONES', 'SOLICITUD_OPERACION', 'TRANSACCION');
  chequear('rol_app no accede a pkg_transacciones ni a las tablas de operaciones', l_n = 0);

  SAVEPOINT sp_15;

  -- Estacion de prueba con dos surtidores (uno inactivo) y un tanque, otra estacion con su surtidor
  SELECT MIN(id_municipio) INTO l_n FROM municipio;
  INSERT INTO estacion (id_municipio, nombre, nit, zona, latitud, longitud, es_fronteriza)
    VALUES (l_n, 'TST estacion A', 'NIT-TST-A', 'Prueba', -17, -66, 'S') RETURNING id_estacion INTO l_est;
  INSERT INTO estacion (id_municipio, nombre, nit, zona, latitud, longitud, es_fronteriza)
    VALUES (l_n, 'TST estacion B', 'NIT-TST-B', 'Prueba', -17.1, -66.1, 'N') RETURNING id_estacion INTO l_est_b;
  INSERT INTO surtidor (id_estacion, codigo) VALUES (l_est, 'S1') RETURNING id_surtidor INTO l_sur;
  INSERT INTO surtidor (id_estacion, codigo, estado) VALUES (l_est, 'S2', 'INACTIVO') RETURNING id_surtidor INTO l_sur_off;
  INSERT INTO surtidor (id_estacion, codigo) VALUES (l_est_b, 'S1') RETURNING id_surtidor INTO l_sur_b;
  SELECT MIN(id_combustible) INTO l_comb FROM combustible WHERE nombre = 'Gasolina Especial';
  INSERT INTO tanque_estacion (id_estacion, id_combustible, capacidad, saldo_inicial, fecha_saldo_inicial)
    VALUES (l_est, l_comb, 20000, 10000, TRUNC(SYSDATE) - 30);
  INSERT INTO persona (tipo_documento, nro_documento, nombres, apellido_paterno, nacionalidad, fecha_registro)
    VALUES ('CI', '9990001', 'Prueba', 'Abastecimiento', 'BOLIVIANA', DATE '2026-01-01') RETURNING id_persona INTO l_pers;
  INSERT INTO huella_digital (id_persona, plantilla, fecha_enrolamiento)
    VALUES (l_pers, TO_BLOB(HEXTORAW('00')), DATE '2026-01-01');
  SELECT id_tipo_vehiculo INTO l_tipo FROM tipo_vehiculo WHERE nombre = 'AUTO';
  INSERT INTO vehiculo (id_tipo_vehiculo, placa, pais_placa, fecha_registro)
    VALUES (l_tipo, 'TST9990', 'CHL', DATE '2026-01-01');

  pkg_usuarios.p_crear_usuario('tst_aop', 'Prueba_2026x', 'OPERADOR', p_id_estacion => l_est, p_id_usuario => l_op);
  pkg_usuarios.p_crear_usuario('tst_aopb', 'Prueba_2026x', 'OPERADOR', p_id_estacion => l_est_b, p_id_usuario => l_op_b);

  -- Carga vehicular valida (la hora la pone Oracle)
  carga(l_op, l_tok1, l_sur, 'tst9990', 10);
  chequear('carga: APROBADA con ticket y sin repeticion', l_estado = 'APROBADA' AND l_tk IS NOT NULL AND l_rep = 'N');
  SELECT COUNT(*) INTO l_n FROM transaccion
   WHERE id_transaccion = l_tx AND id_surtidor = l_sur AND fecha_hora > SYSTIMESTAMP - INTERVAL '5' MINUTE;
  chequear('la fecha y hora son las de Oracle', l_n = 1);
  chequear('el contexto de auditoria se limpia al terminar', SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER') IS NULL);

  -- Reintento con el mismo token: misma operacion, sin duplicar
  l_tx2 := l_tx; l_tk2 := l_tk;
  carga(l_op, l_tok1, l_sur, 'TST9990', 10);
  chequear('reintento: mismo ticket y marcado como repetido', l_tk = l_tk2 AND l_tx = l_tx2 AND l_rep = 'S');
  SELECT COUNT(*) INTO l_n FROM transaccion WHERE id_surtidor = l_sur;
  chequear('reintento: no se duplica la operacion', l_n = 1);

  -- Token de otro operador, token mal formado
  BEGIN
    pkg_abastecimiento.p_registrar_carga(l_op_b, l_tok1, l_sur_b, 'TST9990', l_pers, l_comb, 5, 'S', 'S', l_tx, l_tk, l_estado, l_rep);
    chequear('rechaza el token de otro usuario', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza el token de otro usuario', -20023, SQLCODE); END;
  BEGIN
    carga(l_op, 'no-es-un-token', l_sur, 'TST9990', 5);
    chequear('rechaza un token mal formado', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza un token mal formado', -20023, SQLCODE); END;

  -- Surtidor ajeno, inactivo o inexistente; placa; combustible; cantidad
  BEGIN carga(l_op, tk, l_sur_b, 'TST9990', 5);
        chequear('rechaza un surtidor de otra estacion', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza un surtidor de otra estacion', -20022, SQLCODE); END;
  BEGIN carga(l_op, tk, l_sur_off, 'TST9990', 5);
        chequear('rechaza un surtidor inactivo', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza un surtidor inactivo', -20022, SQLCODE); END;
  BEGIN carga(l_op, tk, -1, 'TST9990', 5);
        chequear('rechaza un surtidor inexistente', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza un surtidor inexistente', -20022, SQLCODE); END;
  BEGIN carga(l_op, tk, l_sur, 'NOEXISTE1', 5);
        chequear('rechaza una placa no registrada', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza una placa no registrada', -20024, SQLCODE); END;
  BEGIN carga(l_op, tk, l_sur, 'TST9990', 0);
        chequear('rechaza cantidad cero', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza cantidad cero', -20001, SQLCODE); END;
  SELECT MIN(id_combustible) INTO l_otro FROM combustible
   WHERE id_combustible NOT IN (SELECT id_combustible FROM tanque_estacion WHERE id_estacion = l_est);
  BEGIN
    pkg_abastecimiento.p_registrar_carga(l_op, tk, l_sur, 'TST9990', l_pers, l_otro, 5, 'S', 'S', l_tx, l_tk, l_estado, l_rep);
    chequear('rechaza un combustible que la estacion no maneja', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza un combustible que la estacion no maneja', -20025, SQLCODE); END;

  -- Quien llama debe ser un operador activo
  SELECT MIN(id_usuario) INTO l_admin FROM usuario_app WHERE rol = 'ADMIN';
  BEGIN
    pkg_abastecimiento.p_registrar_carga(l_admin,
      tk, l_sur, 'TST9990', l_pers, l_comb, 5, 'S', 'S', l_tx, l_tk, l_estado, l_rep);
    chequear('rechaza a quien no es operador', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza a quien no es operador', -20021, SQLCODE); END;
  UPDATE usuario_app SET estado = 'INACTIVO' WHERE id_usuario = l_op_b;
  BEGIN
    pkg_abastecimiento.p_registrar_carga(l_op_b, tk, l_sur_b, 'TST9990', l_pers, l_comb, 5, 'S', 'S', l_tx, l_tk, l_estado, l_rep);
    chequear('rechaza a un operador inactivo', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza a un operador inactivo', -20021, SQLCODE); END;

  -- Compra en bidon (sin permiso, la regla la decide Oracle: se registra aprobada o bloqueada)
  pkg_abastecimiento.p_registrar_bidon(l_op, l_tok3, l_sur, l_pers, l_comb, 20, 2, 'Generador', 'S',
                                       l_tx, l_tk, l_estado, l_rep);
  chequear('bidon: registrado con ticket (' || l_estado || ')', l_tk IS NOT NULL AND l_estado IN ('APROBADA', 'BLOQUEADA'));
  SELECT COUNT(*) INTO l_n FROM compra_bidon WHERE id_transaccion = l_tx AND nro_recipientes = 2 AND motivo_declarado = 'Generador';
  chequear('bidon: guarda recipientes y motivo declarado', l_n = 1);
  BEGIN
    pkg_abastecimiento.p_registrar_bidon(l_op, tk, l_sur, l_pers, l_comb, 20, 0, NULL, 'S', l_tx, l_tk, l_estado, l_rep);
    chequear('bidon: rechaza cero recipientes', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('bidon: rechaza cero recipientes', -20007, SQLCODE); END;

  -- Una operacion bloqueada es un resultado valido y deja su alerta
  carga(l_op, l_tok4, l_sur, 'TST9990', 5000);
  chequear('carga excesiva: BLOQUEADA y no lanza error', l_estado = 'BLOQUEADA' AND l_rep = 'N');
  SELECT COUNT(*) INTO l_n FROM alerta WHERE id_transaccion = l_tx;
  chequear('la bloqueada deja al menos una alerta', l_n >= 1);
  SELECT COUNT(*) INTO l_n FROM detalle_transaccion WHERE id_transaccion = l_tx;
  chequear('la bloqueada no tiene importe (sin detalle)', l_n = 0);

  ROLLBACK TO sp_15;
  SELECT COUNT(*) INTO l_n FROM estacion WHERE nit LIKE 'NIT-TST-%';
  chequear('no quedaron datos de prueba', l_n = 0);
  DBMS_OUTPUT.PUT_LINE('OK    pkg_abastecimiento configurado');
EXCEPTION
  WHEN OTHERS THEN
    ROLLBACK;
    RAISE;
END;
/
EXIT
