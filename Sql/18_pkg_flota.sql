-- ============================================================
-- 18_pkg_flota.sql
-- Vehiculos, titularidad, estaciones y surtidores desde la aplicacion
-- (altas, ediciones y cambios: solo ADMIN).
-- Contiene:
--   * Vistas de lectura para rol_app (sin datos de credenciales):
--       v_catalogo_tipo_vehiculo, v_catalogo_combustible, v_catalogo_municipio,
--       v_gestion_vehiculos, v_gestion_titularidad_vehiculo,
--       v_gestion_estaciones_det, v_gestion_surtidores.
--   * Paquete pkg_flota: unica puerta de ESCRITURA de estos modulos. Cada
--     procedimiento recibe el id del administrador, comprueba que siga siendo
--     ADMIN y ACTIVO, fija el contexto de auditoria y deja constancia en
--     bitacora_operacion de lo que los triggers no cubren (altas, ficha de
--     Aduana, estaciones, surtidores y titularidad).
--   * Titularidad: cambiar el titular cierra la propiedad vigente (fecha_baja =
--     fecha efectiva) y abre la nueva (fecha_alta = fecha efectiva) en la misma
--     transaccion. El vehiculo se bloquea (FOR UPDATE) y la app envia la
--     titularidad que la persona vio: si otra solicitud ya la cambio, se
--     rechaza (-20035). El indice unico ux_ruat_vigente es la ultima barrera.
--     Los beneficios abiertos del vehiculo se cierran en la fecha efectiva:
--     el beneficio pertenece al titular anterior y el nuevo debe solicitarlo.
--   * Surtidores: un surtidor INACTIVO conserva sus operaciones historicas y
--     lo rechazan los registros nuevos (pkg_transacciones -20002 y
--     pkg_abastecimiento -20022), asi que no hace falta tocar esos paquetes.
-- Re-ejecutable (CREATE OR REPLACE). No hace COMMIT ni ROLLBACK: confirma la app.
-- Errores: -20033 datos no validos, -20034 valor duplicado (placa y pais, RFID,
--          chasis, NIT, codigo de surtidor), -20035 titularidad (fecha o cambio
--          concurrente), -20019 quien llama no es un administrador activo.
-- Se ejecuta despues de 12_seguridad.sh y 14_pkg_gestion.sql.
-- ============================================================
ALTER SESSION SET CONTAINER = FREEPDB1;
ALTER SESSION SET CURRENT_SCHEMA = combustible;
SET DEFINE OFF
SET SERVEROUTPUT ON

-- ------------------------------------------------------------
-- Vistas
-- ------------------------------------------------------------
CREATE OR REPLACE VIEW v_catalogo_tipo_vehiculo AS
SELECT id_tipo_vehiculo, nombre FROM tipo_vehiculo;

CREATE OR REPLACE VIEW v_catalogo_combustible AS
SELECT c.id_combustible, c.nombre FROM combustible c;

CREATE OR REPLACE VIEW v_catalogo_municipio AS
SELECT m.id_municipio, m.nombre AS municipio, d.id_departamento, d.nombre AS departamento
  FROM municipio m JOIN departamento d ON d.id_departamento = m.id_departamento;

-- Un vehiculo por fila, con su ficha de Aduana (si es nacional) y su titular vigente
CREATE OR REPLACE VIEW v_gestion_vehiculos AS
SELECT v.id_vehiculo,
       v.placa,
       v.pais_placa,
       v.id_tipo_vehiculo,
       tv.nombre                       AS tipo_vehiculo,
       v.codigo_rfid,
       v.fecha_registro,
       CASE WHEN v.id_ficha IS NULL THEN 'N' ELSE 'S' END AS nacional,
       f.nro_chasis,
       f.nro_dui,
       f.id_combustible,
       c.nombre                        AS combustible,
       f.marca,
       f.modelo,
       f.anio_fabricacion,
       f.cilindrada,
       f.capacidad_tanque,
       f.pais_procedencia,
       f.fecha_nacionalizacion,
       ru.id_ruat                      AS id_ruat_vigente,
       ru.id_persona                   AS id_propietario,
       pe.nombre_completo              AS propietario,
       pe.documento                    AS documento_propietario
  FROM vehiculo v
  JOIN tipo_vehiculo tv        ON tv.id_tipo_vehiculo = v.id_tipo_vehiculo
  LEFT JOIN ficha_aduana f     ON f.id_ficha = v.id_ficha
  LEFT JOIN combustible c      ON c.id_combustible = f.id_combustible
  LEFT JOIN registro_ruat ru   ON ru.id_vehiculo = v.id_vehiculo AND ru.fecha_baja IS NULL
  LEFT JOIN v_gestion_personas pe ON pe.id_persona = ru.id_persona;

CREATE OR REPLACE VIEW v_gestion_titularidad_vehiculo AS
SELECT r.id_ruat,
       r.id_vehiculo,
       r.id_persona,
       pe.nombre_completo AS persona,
       pe.documento,
       r.clase,
       r.servicio,
       r.fecha_alta,
       r.fecha_baja,
       CASE WHEN r.fecha_baja IS NULL THEN 'VIGENTE' ELSE 'HISTORICO' END AS estado
  FROM registro_ruat r
  JOIN v_gestion_personas pe ON pe.id_persona = r.id_persona;

CREATE OR REPLACE VIEW v_gestion_estaciones_det AS
SELECT e.id_estacion,
       e.nombre,
       e.nit,
       e.id_municipio,
       m.nombre        AS municipio,
       d.id_departamento,
       d.nombre        AS departamento,
       e.zona,
       e.direccion,
       e.latitud,
       e.longitud,
       e.es_fronteriza,
       (SELECT COUNT(*) FROM surtidor s WHERE s.id_estacion = e.id_estacion)                      AS surtidores,
       (SELECT COUNT(*) FROM surtidor s WHERE s.id_estacion = e.id_estacion AND s.estado = 'ACTIVO') AS surtidores_activos
  FROM estacion e
  JOIN municipio m    ON m.id_municipio = e.id_municipio
  JOIN departamento d ON d.id_departamento = m.id_departamento;

CREATE OR REPLACE VIEW v_gestion_surtidores AS
SELECT s.id_surtidor,
       s.id_estacion,
       s.codigo,
       s.estado,
       (SELECT COUNT(*) FROM transaccion t WHERE t.id_surtidor = s.id_surtidor) AS operaciones
  FROM surtidor s;

GRANT SELECT ON v_catalogo_tipo_vehiculo      TO rol_app;
GRANT SELECT ON v_catalogo_combustible        TO rol_app;
GRANT SELECT ON v_catalogo_municipio          TO rol_app;
GRANT SELECT ON v_gestion_vehiculos           TO rol_app;
GRANT SELECT ON v_gestion_titularidad_vehiculo TO rol_app;
GRANT SELECT ON v_gestion_estaciones_det      TO rol_app;
GRANT SELECT ON v_gestion_surtidores          TO rol_app;

-- ------------------------------------------------------------
-- Especificacion
-- ------------------------------------------------------------
CREATE OR REPLACE PACKAGE pkg_flota AUTHID DEFINER AS
  -- ---- Vehiculos. p_nacional = 'S' exige ficha de Aduana (el RFID es opcional);
  --      'N' (extranjero) no lleva ficha ni RFID. p_id_persona opcional: titular inicial.
  PROCEDURE p_crear_vehiculo(
    p_admin            IN  NUMBER,
    p_placa            IN  VARCHAR2,
    p_pais             IN  VARCHAR2,
    p_id_tipo          IN  NUMBER,
    p_nacional         IN  VARCHAR2,
    p_rfid             IN  VARCHAR2,
    p_nro_chasis       IN  VARCHAR2,
    p_nro_dui          IN  VARCHAR2,
    p_id_combustible   IN  NUMBER,
    p_marca            IN  VARCHAR2,
    p_modelo           IN  VARCHAR2,
    p_anio             IN  NUMBER,
    p_cilindrada       IN  NUMBER,
    p_tanque           IN  NUMBER,
    p_pais_procedencia IN  VARCHAR2,
    p_fecha_nac        IN  DATE,
    p_id_persona       IN  NUMBER,
    p_clase            IN  VARCHAR2,
    p_servicio         IN  VARCHAR2,
    p_fecha_efectiva   IN  DATE,
    p_id_vehiculo      OUT NUMBER);

  -- No cambia el origen (nacional o extranjero) ni la titularidad.
  PROCEDURE p_actualizar_vehiculo(
    p_admin            IN NUMBER,
    p_id_vehiculo      IN NUMBER,
    p_placa            IN VARCHAR2,
    p_pais             IN VARCHAR2,
    p_id_tipo          IN NUMBER,
    p_rfid             IN VARCHAR2,
    p_nro_chasis       IN VARCHAR2,
    p_nro_dui          IN VARCHAR2,
    p_id_combustible   IN NUMBER,
    p_marca            IN VARCHAR2,
    p_modelo           IN VARCHAR2,
    p_anio             IN NUMBER,
    p_cilindrada       IN NUMBER,
    p_tanque           IN NUMBER,
    p_pais_procedencia IN VARCHAR2,
    p_fecha_nac        IN DATE);

  -- p_id_ruat_esperado: titularidad vigente que vio quien cambia (NULL si no habia).
  PROCEDURE p_cambiar_titular(
    p_admin            IN NUMBER,
    p_id_vehiculo      IN NUMBER,
    p_id_ruat_esperado IN NUMBER,
    p_id_persona       IN NUMBER,
    p_clase            IN VARCHAR2,
    p_servicio         IN VARCHAR2,
    p_fecha_efectiva   IN DATE);

  -- ---- Estaciones
  PROCEDURE p_crear_estacion(
    p_admin        IN  NUMBER,
    p_nombre       IN  VARCHAR2,
    p_nit          IN  VARCHAR2,
    p_id_municipio IN  NUMBER,
    p_zona         IN  VARCHAR2,
    p_direccion    IN  VARCHAR2,
    p_latitud      IN  NUMBER,
    p_longitud     IN  NUMBER,
    p_fronteriza   IN  VARCHAR2,
    p_id_estacion  OUT NUMBER);

  PROCEDURE p_actualizar_estacion(
    p_admin        IN NUMBER,
    p_id_estacion  IN NUMBER,
    p_nombre       IN VARCHAR2,
    p_nit          IN VARCHAR2,
    p_id_municipio IN NUMBER,
    p_zona         IN VARCHAR2,
    p_direccion    IN VARCHAR2,
    p_latitud      IN NUMBER,
    p_longitud     IN NUMBER,
    p_fronteriza   IN VARCHAR2);

  -- ---- Surtidores
  PROCEDURE p_crear_surtidor(
    p_admin       IN  NUMBER,
    p_id_estacion IN  NUMBER,
    p_codigo      IN  VARCHAR2,
    p_id_surtidor OUT NUMBER);

  PROCEDURE p_actualizar_surtidor(
    p_admin       IN NUMBER,
    p_id_surtidor IN NUMBER,
    p_codigo      IN VARCHAR2);

  -- p_accion: ACTIVAR o DESACTIVAR
  PROCEDURE p_cambiar_estado_surtidor(
    p_admin       IN NUMBER,
    p_id_surtidor IN NUMBER,
    p_accion      IN VARCHAR2);
END pkg_flota;
/
SHOW ERRORS

-- ------------------------------------------------------------
-- Cuerpo
-- ------------------------------------------------------------
CREATE OR REPLACE PACKAGE BODY pkg_flota AS

  PROCEDURE iniciar(p_admin IN NUMBER) IS
    l_n NUMBER;
  BEGIN
    SELECT COUNT(*) INTO l_n FROM usuario_app
     WHERE id_usuario = p_admin AND rol = 'ADMIN' AND estado = 'ACTIVO';
    IF l_n = 0 THEN
      RAISE_APPLICATION_ERROR(-20019, 'Operacion no autorizada: se requiere un administrador activo');
    END IF;
    pkg_usuarios.p_fijar_contexto(p_admin);
  END iniciar;

  PROCEDURE terminar IS
  BEGIN
    pkg_usuarios.p_limpiar_contexto;
  END terminar;

  PROCEDURE invalido(p_texto IN VARCHAR2) IS
  BEGIN
    RAISE_APPLICATION_ERROR(-20033, p_texto);
  END invalido;

  PROCEDURE auditar(p_tabla IN VARCHAR2, p_op IN VARCHAR2, p_id IN NUMBER, p_antes IN VARCHAR2, p_despues IN VARCHAR2) IS
  BEGIN
    INSERT INTO bitacora_operacion (tabla, operacion, id_registro, datos_anteriores, datos_nuevos,
                                    usuario_bd, usuario_app, equipo, ip, modulo)
    VALUES (p_tabla, p_op, TO_CHAR(p_id), p_antes, p_despues,
      SYS_CONTEXT('USERENV', 'SESSION_USER'), SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER'),
      SYS_CONTEXT('USERENV', 'HOST'), SYS_CONTEXT('USERENV', 'IP_ADDRESS'), SYS_CONTEXT('USERENV', 'MODULE'));
  END auditar;

  -- Texto de una columna: recortado, NULL si queda vacio, y dentro del largo permitido
  FUNCTION texto(p_valor IN VARCHAR2, p_max IN PLS_INTEGER, p_nombre IN VARCHAR2, p_obligatorio IN BOOLEAN) RETURN VARCHAR2 IS
    l_t VARCHAR2(4000) := TRIM(p_valor);
  BEGIN
    IF l_t IS NULL THEN
      IF p_obligatorio THEN invalido(p_nombre || ' es obligatorio'); END IF;
      RETURN NULL;
    END IF;
    IF LENGTH(l_t) > p_max THEN
      invalido(p_nombre || ' admite hasta ' || p_max || ' caracteres');
    END IF;
    RETURN l_t;
  END texto;

  -- ---------------- Vehiculos ----------------
  PROCEDURE validar_ficha(
    p_id_combustible IN NUMBER, p_anio IN NUMBER, p_cilindrada IN NUMBER, p_tanque IN NUMBER,
    p_fecha_nac IN DATE) IS
    l_n NUMBER;
  BEGIN
    SELECT COUNT(*) INTO l_n FROM combustible WHERE id_combustible = p_id_combustible;
    IF p_id_combustible IS NULL OR l_n = 0 THEN invalido('El combustible de la ficha no es valido'); END IF;
    IF p_anio IS NULL OR p_anio <> TRUNC(p_anio) OR p_anio < 1900 OR p_anio > EXTRACT(YEAR FROM SYSDATE) + 1 THEN
      invalido('El anio de fabricacion debe estar entre 1900 y ' || (EXTRACT(YEAR FROM SYSDATE) + 1));
    END IF;
    IF p_cilindrada IS NULL OR p_cilindrada <> TRUNC(p_cilindrada) OR p_cilindrada <= 0 OR p_cilindrada > 999999 THEN
      invalido('La cilindrada debe ser un entero positivo (cc)');
    END IF;
    IF p_tanque IS NULL OR p_tanque <= 0 OR p_tanque > 999999.99 THEN
      invalido('La capacidad del tanque debe ser mayor que cero');
    END IF;
    IF p_fecha_nac IS NOT NULL AND p_fecha_nac > TRUNC(SYSDATE) THEN
      invalido('La fecha de nacionalizacion no puede ser futura');
    END IF;
  END validar_ficha;

  FUNCTION placa_ok(p_placa IN VARCHAR2) RETURN VARCHAR2 IS
    l_p VARCHAR2(40) := UPPER(TRIM(p_placa));
  BEGIN
    IF l_p IS NULL OR NOT REGEXP_LIKE(l_p, '^[A-Z0-9-]{4,15}$') THEN
      invalido('La placa debe tener de 4 a 15 letras, numeros o guiones');
    END IF;
    RETURN l_p;
  END placa_ok;

  FUNCTION pais_ok(p_pais IN VARCHAR2) RETURN VARCHAR2 IS
    l_p VARCHAR2(10) := UPPER(TRIM(p_pais));
  BEGIN
    IF l_p IS NULL OR NOT REGEXP_LIKE(l_p, '^[A-Z]{3}$') THEN
      invalido('El pais de la placa debe ser un codigo de 3 letras (por ejemplo BOL)');
    END IF;
    RETURN l_p;
  END pais_ok;

  FUNCTION rfid_ok(p_rfid IN VARCHAR2) RETURN VARCHAR2 IS
    l_r VARCHAR2(100) := TRIM(p_rfid);
  BEGIN
    IF l_r IS NOT NULL AND NOT REGEXP_LIKE(l_r, '^[A-Za-z0-9-]{4,40}$') THEN
      invalido('El codigo RFID debe tener de 4 a 40 letras, numeros o guiones');
    END IF;
    RETURN l_r;
  END rfid_ok;

  PROCEDURE tipo_existe(p_id_tipo IN NUMBER) IS
    l_n NUMBER;
  BEGIN
    SELECT COUNT(*) INTO l_n FROM tipo_vehiculo WHERE id_tipo_vehiculo = p_id_tipo;
    IF p_id_tipo IS NULL OR l_n = 0 THEN invalido('El tipo de vehiculo no es valido'); END IF;
  END tipo_existe;

  -- Traduce la violacion de unicidad al mensaje que corresponde
  PROCEDURE duplicado(p_sqlerrm IN VARCHAR2) IS
  BEGIN
    IF INSTR(p_sqlerrm, 'UQ_VEHICULO_PLACA') > 0 THEN
      RAISE_APPLICATION_ERROR(-20034, 'Ya existe un vehiculo con esa placa en ese pais');
    ELSIF INSTR(p_sqlerrm, 'UQ_VEHICULO_RFID') > 0 THEN
      RAISE_APPLICATION_ERROR(-20034, 'Ese codigo RFID pertenece a otro vehiculo');
    ELSIF INSTR(p_sqlerrm, 'UQ_FICHA_CHASIS') > 0 THEN
      RAISE_APPLICATION_ERROR(-20034, 'Ya existe una ficha de Aduana con ese numero de chasis');
    ELSIF INSTR(p_sqlerrm, 'UQ_ESTACION_NIT') > 0 THEN
      RAISE_APPLICATION_ERROR(-20034, 'Ya existe una estacion con ese NIT');
    ELSIF INSTR(p_sqlerrm, 'UQ_SURTIDOR_ESTACION_CODIGO') > 0 THEN
      RAISE_APPLICATION_ERROR(-20034, 'Esa estacion ya tiene un surtidor con ese codigo');
    ELSE
      RAISE_APPLICATION_ERROR(-20034, 'Ya existe un registro con esos datos');
    END IF;
  END duplicado;

  -- Valida persona, clase y servicio de una titularidad ANTES de modificar nada
  PROCEDURE validar_titular(p_id_persona IN NUMBER, p_clase IN VARCHAR2, p_servicio IN VARCHAR2) IS
    l_n NUMBER;
  BEGIN
    SELECT COUNT(*) INTO l_n FROM persona WHERE id_persona = p_id_persona;
    IF p_id_persona IS NULL OR l_n = 0 THEN invalido('La persona elegida no existe'); END IF;
    IF p_servicio IS NULL OR p_servicio NOT IN ('PARTICULAR', 'PUBLICO', 'OFICIAL') THEN
      invalido('El servicio debe ser PARTICULAR, PUBLICO u OFICIAL');
    END IF;
    IF TRIM(p_clase) IS NULL OR LENGTH(TRIM(p_clase)) > 30 THEN
      invalido('La clase del vehiculo es obligatoria (hasta 30 caracteres)');
    END IF;
  END validar_titular;

  -- Abre la titularidad p_id_persona sobre p_id_vehiculo desde p_fecha. Quien llama ya bloqueo el vehiculo
  -- y valido los datos con validar_titular.
  PROCEDURE abrir_titular(p_id_vehiculo IN NUMBER, p_id_persona IN NUMBER, p_clase IN VARCHAR2,
                          p_servicio IN VARCHAR2, p_fecha IN DATE) IS
    l_id  NUMBER;
  BEGIN
    INSERT INTO registro_ruat (id_vehiculo, id_persona, clase, servicio, fecha_alta)
      VALUES (p_id_vehiculo, p_id_persona, UPPER(TRIM(p_clase)), p_servicio, p_fecha)
      RETURNING id_ruat INTO l_id;
    auditar('REGISTRO_RUAT', 'INSERT', l_id, NULL,
            JSON_OBJECT('id_vehiculo' VALUE p_id_vehiculo, 'id_persona' VALUE p_id_persona,
                        'clase' VALUE UPPER(TRIM(p_clase)), 'servicio' VALUE p_servicio,
                        'fecha_alta' VALUE TO_CHAR(p_fecha, 'YYYY-MM-DD')));
  END abrir_titular;

  PROCEDURE p_crear_vehiculo(
    p_admin            IN  NUMBER,
    p_placa            IN  VARCHAR2,
    p_pais             IN  VARCHAR2,
    p_id_tipo          IN  NUMBER,
    p_nacional         IN  VARCHAR2,
    p_rfid             IN  VARCHAR2,
    p_nro_chasis       IN  VARCHAR2,
    p_nro_dui          IN  VARCHAR2,
    p_id_combustible   IN  NUMBER,
    p_marca            IN  VARCHAR2,
    p_modelo           IN  VARCHAR2,
    p_anio             IN  NUMBER,
    p_cilindrada       IN  NUMBER,
    p_tanque           IN  NUMBER,
    p_pais_procedencia IN  VARCHAR2,
    p_fecha_nac        IN  DATE,
    p_id_persona       IN  NUMBER,
    p_clase            IN  VARCHAR2,
    p_servicio         IN  VARCHAR2,
    p_fecha_efectiva   IN  DATE,
    p_id_vehiculo      OUT NUMBER) IS
    l_placa  vehiculo.placa%TYPE;
    l_pais   vehiculo.pais_placa%TYPE;
    l_rfid   vehiculo.codigo_rfid%TYPE;
    l_ficha  NUMBER;
    l_chasis VARCHAR2(4000);
    l_marca  VARCHAR2(4000);
    l_modelo VARCHAR2(4000);
    l_dui    VARCHAR2(4000);
    l_proc   VARCHAR2(4000);
    l_fecha  DATE := TRUNC(p_fecha_efectiva);
  BEGIN
    iniciar(p_admin);
    IF p_nacional IS NULL OR p_nacional NOT IN ('S', 'N') THEN invalido('Indique si el vehiculo es nacional o extranjero'); END IF;
    l_placa := placa_ok(p_placa);
    l_pais  := pais_ok(p_pais);
    l_rfid  := rfid_ok(p_rfid);
    tipo_existe(p_id_tipo);
    IF p_nacional = 'N' AND l_rfid IS NOT NULL THEN
      invalido('Un vehiculo extranjero no lleva codigo RFID ni ficha de Aduana');
    END IF;
    IF p_id_persona IS NOT NULL THEN
      IF l_fecha IS NULL OR l_fecha > TRUNC(SYSDATE) THEN invalido('La fecha efectiva del titular es obligatoria y no puede ser futura'); END IF;
      validar_titular(p_id_persona, p_clase, p_servicio);
    END IF;

    BEGIN
      IF p_nacional = 'S' THEN
        l_chasis := texto(p_nro_chasis, 30, 'El numero de chasis', TRUE);
        l_marca  := texto(p_marca, 50, 'La marca', TRUE);
        l_modelo := texto(p_modelo, 50, 'El modelo', TRUE);
        l_dui    := texto(p_nro_dui, 30, 'El numero de DUI', FALSE);
        l_proc   := texto(p_pais_procedencia, 50, 'El pais de procedencia', FALSE);
        validar_ficha(p_id_combustible, p_anio, p_cilindrada, p_tanque, p_fecha_nac);
        INSERT INTO ficha_aduana (nro_chasis, nro_dui, id_combustible, marca, modelo, anio_fabricacion, cilindrada,
                                  capacidad_tanque, pais_procedencia, fecha_nacionalizacion)
          VALUES (l_chasis, l_dui, p_id_combustible, l_marca, l_modelo, p_anio, p_cilindrada, p_tanque, l_proc,
                  TRUNC(p_fecha_nac))
          RETURNING id_ficha INTO l_ficha;
        auditar('FICHA_ADUANA', 'INSERT', l_ficha, NULL,
                JSON_OBJECT('nro_chasis' VALUE l_chasis, 'marca' VALUE l_marca, 'modelo' VALUE l_modelo,
                            'id_combustible' VALUE p_id_combustible, 'anio_fabricacion' VALUE p_anio,
                            'cilindrada' VALUE p_cilindrada, 'capacidad_tanque' VALUE p_tanque));
      END IF;
      INSERT INTO vehiculo (id_tipo_vehiculo, id_ficha, placa, pais_placa, codigo_rfid, fecha_registro)
        VALUES (p_id_tipo, l_ficha, l_placa, l_pais, l_rfid, TRUNC(SYSDATE))
        RETURNING id_vehiculo INTO p_id_vehiculo;
    EXCEPTION
      WHEN DUP_VAL_ON_INDEX THEN duplicado(SQLERRM);
    END;
    auditar('VEHICULO', 'INSERT', p_id_vehiculo, NULL,
            JSON_OBJECT('id_tipo_vehiculo' VALUE p_id_tipo, 'id_ficha' VALUE l_ficha, 'placa' VALUE l_placa,
                        'pais_placa' VALUE l_pais, 'codigo_rfid' VALUE l_rfid));
    IF p_id_persona IS NOT NULL THEN
      abrir_titular(p_id_vehiculo, p_id_persona, p_clase, p_servicio, l_fecha);
    END IF;
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_crear_vehiculo;

  PROCEDURE p_actualizar_vehiculo(
    p_admin            IN NUMBER,
    p_id_vehiculo      IN NUMBER,
    p_placa            IN VARCHAR2,
    p_pais             IN VARCHAR2,
    p_id_tipo          IN NUMBER,
    p_rfid             IN VARCHAR2,
    p_nro_chasis       IN VARCHAR2,
    p_nro_dui          IN VARCHAR2,
    p_id_combustible   IN NUMBER,
    p_marca            IN VARCHAR2,
    p_modelo           IN VARCHAR2,
    p_anio             IN NUMBER,
    p_cilindrada       IN NUMBER,
    p_tanque           IN NUMBER,
    p_pais_procedencia IN VARCHAR2,
    p_fecha_nac        IN DATE) IS
    l_ficha  vehiculo.id_ficha%TYPE;
    l_placa  vehiculo.placa%TYPE;
    l_pais   vehiculo.pais_placa%TYPE;
    l_rfid   vehiculo.codigo_rfid%TYPE;
    l_chasis VARCHAR2(4000);
    l_marca  VARCHAR2(4000);
    l_modelo VARCHAR2(4000);
    l_dui    VARCHAR2(4000);
    l_proc   VARCHAR2(4000);
  BEGIN
    iniciar(p_admin);
    BEGIN
      SELECT id_ficha INTO l_ficha FROM vehiculo WHERE id_vehiculo = p_id_vehiculo FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN invalido('El vehiculo no existe');
    END;
    l_placa := placa_ok(p_placa);
    l_pais  := pais_ok(p_pais);
    l_rfid  := rfid_ok(p_rfid);
    tipo_existe(p_id_tipo);
    IF l_ficha IS NULL AND l_rfid IS NOT NULL THEN
      invalido('Un vehiculo extranjero no lleva codigo RFID ni ficha de Aduana');
    END IF;
    BEGIN
      IF l_ficha IS NOT NULL THEN
        l_chasis := texto(p_nro_chasis, 30, 'El numero de chasis', TRUE);
        l_marca  := texto(p_marca, 50, 'La marca', TRUE);
        l_modelo := texto(p_modelo, 50, 'El modelo', TRUE);
        l_dui    := texto(p_nro_dui, 30, 'El numero de DUI', FALSE);
        l_proc   := texto(p_pais_procedencia, 50, 'El pais de procedencia', FALSE);
        validar_ficha(p_id_combustible, p_anio, p_cilindrada, p_tanque, p_fecha_nac);
        UPDATE ficha_aduana
           SET nro_chasis = l_chasis, nro_dui = l_dui, id_combustible = p_id_combustible, marca = l_marca,
               modelo = l_modelo, anio_fabricacion = p_anio, cilindrada = p_cilindrada,
               capacidad_tanque = p_tanque, pais_procedencia = l_proc, fecha_nacionalizacion = TRUNC(p_fecha_nac)
         WHERE id_ficha = l_ficha;
        auditar('FICHA_ADUANA', 'UPDATE', l_ficha, NULL,
                JSON_OBJECT('nro_chasis' VALUE l_chasis, 'marca' VALUE l_marca, 'modelo' VALUE l_modelo,
                            'id_combustible' VALUE p_id_combustible, 'anio_fabricacion' VALUE p_anio,
                            'cilindrada' VALUE p_cilindrada, 'capacidad_tanque' VALUE p_tanque));
      END IF;
      -- trg_aud_vehiculo copia el antes y el despues a la bitacora
      UPDATE vehiculo SET placa = l_placa, pais_placa = l_pais, id_tipo_vehiculo = p_id_tipo, codigo_rfid = l_rfid
       WHERE id_vehiculo = p_id_vehiculo;
    EXCEPTION
      WHEN DUP_VAL_ON_INDEX THEN duplicado(SQLERRM);
    END;
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_actualizar_vehiculo;

  PROCEDURE p_cambiar_titular(
    p_admin            IN NUMBER,
    p_id_vehiculo      IN NUMBER,
    p_id_ruat_esperado IN NUMBER,
    p_id_persona       IN NUMBER,
    p_clase            IN VARCHAR2,
    p_servicio         IN VARCHAR2,
    p_fecha_efectiva   IN DATE) IS
    l_fecha     DATE := TRUNC(p_fecha_efectiva);
    l_id_ruat   registro_ruat.id_ruat%TYPE;
    l_persona   registro_ruat.id_persona%TYPE;
    l_alta      registro_ruat.fecha_alta%TYPE;
    l_ultima    DATE;
    l_benef     DATE;
    l_vehiculo  vehiculo.id_vehiculo%TYPE;
  BEGIN
    iniciar(p_admin);
    BEGIN
      SELECT id_vehiculo INTO l_vehiculo FROM vehiculo WHERE id_vehiculo = p_id_vehiculo FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN invalido('El vehiculo no existe');
    END;
    validar_titular(p_id_persona, p_clase, p_servicio);
    IF l_fecha IS NULL THEN
      RAISE_APPLICATION_ERROR(-20035, 'La fecha efectiva es obligatoria');
    END IF;
    IF l_fecha > TRUNC(SYSDATE) THEN
      RAISE_APPLICATION_ERROR(-20035, 'La fecha efectiva no puede ser futura');
    END IF;

    -- Titularidad vigente, con el vehiculo ya bloqueado: nadie la cambia mientras tanto
    BEGIN
      SELECT id_ruat, id_persona, fecha_alta INTO l_id_ruat, l_persona, l_alta
        FROM registro_ruat WHERE id_vehiculo = p_id_vehiculo AND fecha_baja IS NULL;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN l_id_ruat := NULL;
    END;
    IF (l_id_ruat IS NULL AND p_id_ruat_esperado IS NOT NULL)
       OR (l_id_ruat IS NOT NULL AND (p_id_ruat_esperado IS NULL OR p_id_ruat_esperado <> l_id_ruat)) THEN
      RAISE_APPLICATION_ERROR(-20035, 'La titularidad del vehiculo cambio mientras tanto: revise la ficha y vuelva a intentarlo');
    END IF;

    IF l_id_ruat IS NOT NULL THEN
      IF l_persona = p_id_persona THEN
        RAISE_APPLICATION_ERROR(-20035, 'Esa persona ya es la titular vigente del vehiculo');
      END IF;
      IF l_fecha <= l_alta THEN
        RAISE_APPLICATION_ERROR(-20035, 'La fecha efectiva debe ser posterior al inicio de la titularidad vigente ('
                                        || TO_CHAR(l_alta, 'DD/MM/YYYY') || ')');
      END IF;
      SELECT MAX(fecha_inicio) INTO l_benef FROM registro_beneficio
       WHERE id_vehiculo = p_id_vehiculo AND fecha_fin IS NULL;
      IF l_benef IS NOT NULL AND l_fecha <= l_benef THEN
        RAISE_APPLICATION_ERROR(-20035, 'La fecha efectiva debe ser posterior al inicio del beneficio vigente ('
                                        || TO_CHAR(l_benef, 'DD/MM/YYYY') || ')');
      END IF;
      UPDATE registro_ruat SET fecha_baja = l_fecha WHERE id_ruat = l_id_ruat;
      auditar('REGISTRO_RUAT', 'UPDATE', l_id_ruat,
              JSON_OBJECT('fecha_baja' VALUE CAST(NULL AS VARCHAR2) NULL ON NULL),
              JSON_OBJECT('fecha_baja' VALUE TO_CHAR(l_fecha, 'YYYY-MM-DD')));
      -- El beneficio es del titular anterior: se cierra y el nuevo debe solicitarlo
      UPDATE registro_beneficio SET fecha_fin = l_fecha WHERE id_vehiculo = p_id_vehiculo AND fecha_fin IS NULL;
    ELSE
      -- Sin titular vigente: la nueva no puede empezar antes de que termine la ultima
      SELECT MAX(fecha_baja) INTO l_ultima FROM registro_ruat WHERE id_vehiculo = p_id_vehiculo;
      IF l_ultima IS NOT NULL AND l_fecha < l_ultima THEN
        RAISE_APPLICATION_ERROR(-20035, 'La fecha efectiva no puede ser anterior al fin de la ultima titularidad ('
                                        || TO_CHAR(l_ultima, 'DD/MM/YYYY') || ')');
      END IF;
    END IF;

    BEGIN
      abrir_titular(p_id_vehiculo, p_id_persona, p_clase, p_servicio, l_fecha);
    EXCEPTION
      WHEN DUP_VAL_ON_INDEX THEN
        RAISE_APPLICATION_ERROR(-20035, 'La titularidad del vehiculo cambio mientras tanto: revise la ficha y vuelva a intentarlo');
    END;
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_cambiar_titular;

  -- ---------------- Estaciones ----------------
  PROCEDURE validar_estacion(
    p_nombre IN VARCHAR2, p_nit IN VARCHAR2, p_id_municipio IN NUMBER, p_zona IN VARCHAR2, p_direccion IN VARCHAR2,
    p_latitud IN NUMBER, p_longitud IN NUMBER, p_fronteriza IN VARCHAR2,
    o_nombre OUT VARCHAR2, o_nit OUT VARCHAR2, o_zona OUT VARCHAR2, o_direccion OUT VARCHAR2) IS
    l_n NUMBER;
  BEGIN
    o_nombre    := texto(p_nombre, 150, 'El nombre', TRUE);
    o_nit       := texto(p_nit, 20, 'El NIT', TRUE);
    IF NOT REGEXP_LIKE(o_nit, '^[0-9]{5,20}$') THEN invalido('El NIT debe tener de 5 a 20 digitos'); END IF;
    o_zona      := texto(p_zona, 60, 'La zona', FALSE);
    o_direccion := texto(p_direccion, 250, 'La direccion', FALSE);
    SELECT COUNT(*) INTO l_n FROM municipio WHERE id_municipio = p_id_municipio;
    IF p_id_municipio IS NULL OR l_n = 0 THEN invalido('El municipio no es valido'); END IF;
    IF p_latitud IS NULL OR p_latitud < -90 OR p_latitud > 90 THEN invalido('La latitud debe estar entre -90 y 90'); END IF;
    IF p_longitud IS NULL OR p_longitud < -180 OR p_longitud > 180 THEN invalido('La longitud debe estar entre -180 y 180'); END IF;
    IF p_fronteriza IS NULL OR p_fronteriza NOT IN ('S', 'N') THEN invalido('Indique si la estacion es fronteriza'); END IF;
  END validar_estacion;

  PROCEDURE p_crear_estacion(
    p_admin        IN  NUMBER,
    p_nombre       IN  VARCHAR2,
    p_nit          IN  VARCHAR2,
    p_id_municipio IN  NUMBER,
    p_zona         IN  VARCHAR2,
    p_direccion    IN  VARCHAR2,
    p_latitud      IN  NUMBER,
    p_longitud     IN  NUMBER,
    p_fronteriza   IN  VARCHAR2,
    p_id_estacion  OUT NUMBER) IS
    l_nombre VARCHAR2(4000); l_nit VARCHAR2(4000); l_zona VARCHAR2(4000); l_dir VARCHAR2(4000);
  BEGIN
    iniciar(p_admin);
    validar_estacion(p_nombre, p_nit, p_id_municipio, p_zona, p_direccion, p_latitud, p_longitud, p_fronteriza,
                     l_nombre, l_nit, l_zona, l_dir);
    BEGIN
      INSERT INTO estacion (id_municipio, nombre, nit, zona, direccion, latitud, longitud, es_fronteriza)
        VALUES (p_id_municipio, l_nombre, l_nit, l_zona, l_dir, p_latitud, p_longitud, p_fronteriza)
        RETURNING id_estacion INTO p_id_estacion;
    EXCEPTION
      WHEN DUP_VAL_ON_INDEX THEN duplicado(SQLERRM);
    END;
    auditar('ESTACION', 'INSERT', p_id_estacion, NULL,
            JSON_OBJECT('nombre' VALUE l_nombre, 'nit' VALUE l_nit, 'id_municipio' VALUE p_id_municipio,
                        'latitud' VALUE p_latitud, 'longitud' VALUE p_longitud, 'es_fronteriza' VALUE p_fronteriza));
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_crear_estacion;

  PROCEDURE p_actualizar_estacion(
    p_admin        IN NUMBER,
    p_id_estacion  IN NUMBER,
    p_nombre       IN VARCHAR2,
    p_nit          IN VARCHAR2,
    p_id_municipio IN NUMBER,
    p_zona         IN VARCHAR2,
    p_direccion    IN VARCHAR2,
    p_latitud      IN NUMBER,
    p_longitud     IN NUMBER,
    p_fronteriza   IN VARCHAR2) IS
    l_nombre VARCHAR2(4000); l_nit VARCHAR2(4000); l_zona VARCHAR2(4000); l_dir VARCHAR2(4000);
    l_antes  VARCHAR2(4000);
    l_id     NUMBER;
  BEGIN
    iniciar(p_admin);
    BEGIN
      SELECT id_estacion,
             JSON_OBJECT('nombre' VALUE nombre, 'nit' VALUE nit, 'id_municipio' VALUE id_municipio,
                         'latitud' VALUE latitud, 'longitud' VALUE longitud, 'es_fronteriza' VALUE es_fronteriza)
        INTO l_id, l_antes FROM estacion WHERE id_estacion = p_id_estacion FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN invalido('La estacion no existe');
    END;
    validar_estacion(p_nombre, p_nit, p_id_municipio, p_zona, p_direccion, p_latitud, p_longitud, p_fronteriza,
                     l_nombre, l_nit, l_zona, l_dir);
    BEGIN
      UPDATE estacion
         SET nombre = l_nombre, nit = l_nit, id_municipio = p_id_municipio, zona = l_zona, direccion = l_dir,
             latitud = p_latitud, longitud = p_longitud, es_fronteriza = p_fronteriza
       WHERE id_estacion = p_id_estacion;
    EXCEPTION
      WHEN DUP_VAL_ON_INDEX THEN duplicado(SQLERRM);
    END;
    auditar('ESTACION', 'UPDATE', p_id_estacion, l_antes,
            JSON_OBJECT('nombre' VALUE l_nombre, 'nit' VALUE l_nit, 'id_municipio' VALUE p_id_municipio,
                        'latitud' VALUE p_latitud, 'longitud' VALUE p_longitud, 'es_fronteriza' VALUE p_fronteriza));
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_actualizar_estacion;

  -- ---------------- Surtidores ----------------
  FUNCTION codigo_ok(p_codigo IN VARCHAR2) RETURN VARCHAR2 IS
    l_c VARCHAR2(100) := UPPER(TRIM(p_codigo));
  BEGIN
    IF l_c IS NULL OR NOT REGEXP_LIKE(l_c, '^[A-Z0-9-]{1,20}$') THEN
      invalido('El codigo del surtidor debe tener de 1 a 20 letras, numeros o guiones');
    END IF;
    RETURN l_c;
  END codigo_ok;

  PROCEDURE p_crear_surtidor(
    p_admin       IN  NUMBER,
    p_id_estacion IN  NUMBER,
    p_codigo      IN  VARCHAR2,
    p_id_surtidor OUT NUMBER) IS
    l_codigo surtidor.codigo%TYPE;
    l_id     NUMBER;
  BEGIN
    iniciar(p_admin);
    l_codigo := codigo_ok(p_codigo);
    BEGIN
      SELECT id_estacion INTO l_id FROM estacion WHERE id_estacion = p_id_estacion FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN invalido('La estacion no existe');
    END;
    BEGIN
      INSERT INTO surtidor (id_estacion, codigo, estado) VALUES (p_id_estacion, l_codigo, 'ACTIVO')
        RETURNING id_surtidor INTO p_id_surtidor;
    EXCEPTION
      WHEN DUP_VAL_ON_INDEX THEN duplicado(SQLERRM);
    END;
    auditar('SURTIDOR', 'INSERT', p_id_surtidor, NULL,
            JSON_OBJECT('id_estacion' VALUE p_id_estacion, 'codigo' VALUE l_codigo, 'estado' VALUE 'ACTIVO'));
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_crear_surtidor;

  PROCEDURE p_actualizar_surtidor(
    p_admin       IN NUMBER,
    p_id_surtidor IN NUMBER,
    p_codigo      IN VARCHAR2) IS
    l_codigo surtidor.codigo%TYPE;
    l_antes  surtidor.codigo%TYPE;
  BEGIN
    iniciar(p_admin);
    l_codigo := codigo_ok(p_codigo);
    BEGIN
      SELECT codigo INTO l_antes FROM surtidor WHERE id_surtidor = p_id_surtidor FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN invalido('El surtidor no existe');
    END;
    BEGIN
      UPDATE surtidor SET codigo = l_codigo WHERE id_surtidor = p_id_surtidor;
    EXCEPTION
      WHEN DUP_VAL_ON_INDEX THEN duplicado(SQLERRM);
    END;
    auditar('SURTIDOR', 'UPDATE', p_id_surtidor, JSON_OBJECT('codigo' VALUE l_antes), JSON_OBJECT('codigo' VALUE l_codigo));
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_actualizar_surtidor;

  PROCEDURE p_cambiar_estado_surtidor(
    p_admin       IN NUMBER,
    p_id_surtidor IN NUMBER,
    p_accion      IN VARCHAR2) IS
    l_estado surtidor.estado%TYPE;
    l_nuevo  surtidor.estado%TYPE;
  BEGIN
    iniciar(p_admin);
    IF p_accion IS NULL OR p_accion NOT IN ('ACTIVAR', 'DESACTIVAR') THEN invalido('La accion no es valida'); END IF;
    l_nuevo := CASE p_accion WHEN 'ACTIVAR' THEN 'ACTIVO' ELSE 'INACTIVO' END;
    BEGIN
      SELECT estado INTO l_estado FROM surtidor WHERE id_surtidor = p_id_surtidor FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN invalido('El surtidor no existe');
    END;
    IF l_estado = l_nuevo THEN
      invalido('El surtidor ya esta ' || CASE l_nuevo WHEN 'ACTIVO' THEN 'activo' ELSE 'inactivo' END);
    END IF;
    UPDATE surtidor SET estado = l_nuevo WHERE id_surtidor = p_id_surtidor;
    auditar('SURTIDOR', 'UPDATE', p_id_surtidor, JSON_OBJECT('estado' VALUE l_estado), JSON_OBJECT('estado' VALUE l_nuevo));
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_cambiar_estado_surtidor;

END pkg_flota;
/
SHOW ERRORS

GRANT EXECUTE ON pkg_flota TO rol_app;

-- ------------------------------------------------------------
-- Verificacion (SAVEPOINT, se deshace)
-- ------------------------------------------------------------
DECLARE
  l_n      NUMBER;
  l_adm    NUMBER;
  l_op     NUMBER;
  l_mun    NUMBER;
  l_tipo   NUMBER;
  l_comb   NUMBER;
  l_p1     NUMBER;
  l_p2     NUMBER;
  l_p3     NUMBER;
  l_est    NUMBER;
  l_sur    NUMBER;
  l_sur2   NUMBER;
  l_v      NUMBER;
  l_vx     NUMBER;
  l_ruat   NUMBER;
  l_ruat2  NUMBER;
  l_hoy    DATE := TRUNC(SYSDATE);

  PROCEDURE chequear(p_nombre IN VARCHAR2, p_ok IN BOOLEAN) IS
  BEGIN
    IF p_ok THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre);
    ELSE
      RAISE_APPLICATION_ERROR(-20999, '18_pkg_flota: FALLO ' || p_nombre);
    END IF;
  END chequear;

  PROCEDURE espera(p_nombre IN VARCHAR2, p_esperado IN NUMBER, p_obtenido IN NUMBER) IS
  BEGIN
    IF p_esperado = p_obtenido THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre || ' (' || p_esperado || ')');
    ELSE
      RAISE_APPLICATION_ERROR(-20999, '18_pkg_flota: FALLO ' || p_nombre
                                      || ' (esperado ' || p_esperado || ', obtenido ' || p_obtenido || ')');
    END IF;
  END espera;
BEGIN
  SELECT COUNT(*) INTO l_n FROM all_objects
   WHERE owner = 'COMBUSTIBLE' AND status = 'VALID'
     AND ((object_name = 'PKG_FLOTA' AND object_type IN ('PACKAGE', 'PACKAGE BODY'))
          OR (object_type = 'VIEW' AND object_name IN ('V_CATALOGO_TIPO_VEHICULO', 'V_CATALOGO_COMBUSTIBLE',
              'V_CATALOGO_MUNICIPIO', 'V_GESTION_VEHICULOS', 'V_GESTION_TITULARIDAD_VEHICULO',
              'V_GESTION_ESTACIONES_DET', 'V_GESTION_SURTIDORES')));
  chequear('paquete (2) y 7 vistas VALID', l_n = 9);
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND owner = 'COMBUSTIBLE'
     AND ((table_name = 'PKG_FLOTA' AND privilege = 'EXECUTE')
          OR (privilege = 'SELECT' AND table_name IN ('V_CATALOGO_TIPO_VEHICULO', 'V_CATALOGO_COMBUSTIBLE',
              'V_CATALOGO_MUNICIPIO', 'V_GESTION_VEHICULOS', 'V_GESTION_TITULARIDAD_VEHICULO',
              'V_GESTION_ESTACIONES_DET', 'V_GESTION_SURTIDORES')));
  chequear('rol_app: EXECUTE pkg_flota y SELECT en las 7 vistas', l_n = 8);
  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND table_name IN ('VEHICULO', 'FICHA_ADUANA', 'REGISTRO_RUAT', 'ESTACION', 'SURTIDOR');
  chequear('rol_app no accede a las tablas', l_n = 0);

  SAVEPOINT sp_18;
  pkg_usuarios.p_crear_usuario('tst_fadm', 'Prueba_2026x', 'ADMIN', p_id_usuario => l_adm);
  pkg_usuarios.p_crear_usuario('tst_fope', 'Prueba_2026x', 'FISCALIZADOR', p_id_usuario => l_op);
  SELECT MIN(id_municipio) INTO l_mun FROM municipio;
  SELECT MIN(id_tipo_vehiculo) INTO l_tipo FROM tipo_vehiculo;
  SELECT MIN(id_combustible) INTO l_comb FROM combustible;
  INSERT INTO persona (tipo_documento, nro_documento, nombres, apellido_paterno, nacionalidad, fecha_registro)
    VALUES ('CI', 'TST-F1', 'Prueba', 'Uno', 'BOLIVIANA', l_hoy) RETURNING id_persona INTO l_p1;
  INSERT INTO persona (tipo_documento, nro_documento, nombres, apellido_paterno, nacionalidad, fecha_registro)
    VALUES ('CI', 'TST-F2', 'Prueba', 'Dos', 'BOLIVIANA', l_hoy) RETURNING id_persona INTO l_p2;
  INSERT INTO persona (tipo_documento, nro_documento, nombres, apellido_paterno, nacionalidad, fecha_registro)
    VALUES ('CI', 'TST-F3', 'Prueba', 'Tres', 'BOLIVIANA', l_hoy) RETURNING id_persona INTO l_p3;

  -- Permisos: solo un administrador activo escribe
  BEGIN
    pkg_flota.p_crear_estacion(l_op, 'No debe', '9900000001', l_mun, NULL, NULL, -17, -66, 'N', l_est);
    chequear('un no administrador no crea estaciones', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('un no administrador no crea estaciones', -20019, SQLCODE); END;
  BEGIN
    pkg_flota.p_crear_vehiculo(-1, 'TSTA001', 'BOL', l_tipo, 'N', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL,
                               NULL, NULL, NULL, NULL, l_vx);
    chequear('un usuario inexistente no crea vehiculos', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('un usuario inexistente no crea vehiculos', -20019, SQLCODE); END;

  -- Estaciones
  pkg_flota.p_crear_estacion(l_adm, '  EESS Prueba Flota ', '9900000001', l_mun, 'Centro', 'Av. Prueba 1', -17.3895, -66.1568, 'N', l_est);
  SELECT COUNT(*) INTO l_n FROM estacion WHERE id_estacion = l_est AND nombre = 'EESS Prueba Flota' AND es_fronteriza = 'N';
  chequear('crear estacion (nombre recortado)', l_n = 1);
  BEGIN pkg_flota.p_crear_estacion(l_adm, 'Otra', '9900000001', l_mun, NULL, NULL, -17, -66, 'N', l_n);
        chequear('NIT duplicado', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('NIT duplicado se rechaza', -20034, SQLCODE); END;
  BEGIN pkg_flota.p_crear_estacion(l_adm, 'Otra', '9900000002', l_mun, NULL, NULL, 91, -66, 'N', l_n);
        chequear('latitud invalida', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('latitud 91 se rechaza', -20033, SQLCODE); END;
  BEGIN pkg_flota.p_crear_estacion(l_adm, 'Otra', '9900000002', l_mun, NULL, NULL, -17, -181, 'N', l_n);
        chequear('longitud invalida', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('longitud -181 se rechaza', -20033, SQLCODE); END;
  BEGIN pkg_flota.p_crear_estacion(l_adm, 'Otra', '9900000002', l_mun, NULL, NULL, -17, -66, 'X', l_n);
        chequear('fronteriza invalida', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('fronteriza X se rechaza', -20033, SQLCODE); END;
  BEGIN pkg_flota.p_crear_estacion(l_adm, 'Otra', 'ABC', l_mun, NULL, NULL, -17, -66, 'N', l_n);
        chequear('NIT con letras', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('NIT no numerico se rechaza', -20033, SQLCODE); END;
  pkg_flota.p_actualizar_estacion(l_adm, l_est, 'EESS Prueba Flota 2', '9900000001', l_mun, NULL, NULL, -17.4, -66.2, 'S');
  SELECT COUNT(*) INTO l_n FROM estacion WHERE id_estacion = l_est AND nombre = 'EESS Prueba Flota 2' AND es_fronteriza = 'S' AND zona IS NULL;
  chequear('editar estacion', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM bitacora_operacion WHERE tabla = 'ESTACION' AND usuario_app = 'tst_fadm' AND id_registro = TO_CHAR(l_est);
  chequear('la bitacora registra alta y edicion de la estacion', l_n = 2);
  chequear('el contexto de auditoria se limpia', SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER') IS NULL);

  -- Surtidores
  pkg_flota.p_crear_surtidor(l_adm, l_est, ' s1 ', l_sur);
  SELECT COUNT(*) INTO l_n FROM surtidor WHERE id_surtidor = l_sur AND codigo = 'S1' AND estado = 'ACTIVO';
  chequear('crear surtidor (codigo en mayusculas, activo)', l_n = 1);
  BEGIN pkg_flota.p_crear_surtidor(l_adm, l_est, 'S1', l_n);
        chequear('codigo duplicado', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('codigo de surtidor duplicado en la estacion', -20034, SQLCODE); END;
  pkg_flota.p_crear_surtidor(l_adm, l_est, 'S2', l_sur2);
  BEGIN pkg_flota.p_actualizar_surtidor(l_adm, l_sur2, 's1');
        chequear('editar a codigo duplicado', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('editar a un codigo existente se rechaza', -20034, SQLCODE); END;
  pkg_flota.p_actualizar_surtidor(l_adm, l_sur2, 'S9');
  SELECT COUNT(*) INTO l_n FROM surtidor WHERE id_surtidor = l_sur2 AND codigo = 'S9';
  chequear('editar el codigo del surtidor', l_n = 1);
  BEGIN pkg_flota.p_crear_surtidor(l_adm, l_est, 'mal codigo!', l_n);
        chequear('codigo con simbolos', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('codigo con simbolos se rechaza', -20033, SQLCODE); END;
  pkg_flota.p_cambiar_estado_surtidor(l_adm, l_sur, 'DESACTIVAR');
  SELECT COUNT(*) INTO l_n FROM surtidor WHERE id_surtidor = l_sur AND estado = 'INACTIVO';
  chequear('desactivar surtidor', l_n = 1);
  BEGIN pkg_flota.p_cambiar_estado_surtidor(l_adm, l_sur, 'DESACTIVAR');
        chequear('desactivar dos veces', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('desactivar un surtidor inactivo se rechaza', -20033, SQLCODE); END;
  pkg_flota.p_cambiar_estado_surtidor(l_adm, l_sur, 'ACTIVAR');
  SELECT COUNT(*) INTO l_n FROM surtidor WHERE id_surtidor = l_sur AND estado = 'ACTIVO';
  chequear('activar surtidor', l_n = 1);

  -- Vehiculos: nacional con ficha y titular inicial, extranjero sin ficha
  pkg_flota.p_crear_vehiculo(l_adm, ' tsta001 ', 'bol', l_tipo, 'S', 'RFID-TSTA001', 'CH-TSTA001', NULL, l_comb, 'Marca', 'Modelo',
                             2020, 1600, 45, 'Japon', l_hoy - 400, l_p1, 'automovil', 'PARTICULAR', l_hoy - 100, l_v);
  SELECT COUNT(*) INTO l_n FROM vehiculo v JOIN ficha_aduana f ON f.id_ficha = v.id_ficha
   WHERE v.id_vehiculo = l_v AND v.placa = 'TSTA001' AND v.pais_placa = 'BOL' AND v.codigo_rfid = 'RFID-TSTA001' AND f.capacidad_tanque = 45;
  chequear('crear vehiculo nacional (placa y pais normalizados, ficha creada)', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM registro_ruat WHERE id_vehiculo = l_v AND id_persona = l_p1 AND fecha_baja IS NULL AND clase = 'AUTOMOVIL';
  chequear('titular inicial vigente', l_n = 1);
  BEGIN pkg_flota.p_crear_vehiculo(l_adm, 'TSTA001', 'BOL', l_tipo, 'N', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL,
                                   NULL, NULL, NULL, NULL, l_n);
        chequear('placa duplicada', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('misma placa y pais se rechaza', -20034, SQLCODE); END;
  pkg_flota.p_crear_vehiculo(l_adm, 'TSTA001', 'PER', l_tipo, 'N', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL,
                             NULL, NULL, NULL, NULL, l_vx);
  SELECT COUNT(*) INTO l_n FROM vehiculo WHERE id_vehiculo = l_vx AND id_ficha IS NULL AND codigo_rfid IS NULL AND pais_placa = 'PER';
  chequear('misma placa en otro pais es otro vehiculo (extranjero sin ficha ni RFID)', l_n = 1);
  BEGIN pkg_flota.p_crear_vehiculo(l_adm, 'TSTA002', 'PER', l_tipo, 'N', 'RFID-X-1', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL,
                                   NULL, NULL, NULL, NULL, l_n);
        chequear('extranjero con RFID', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('un extranjero no lleva RFID', -20033, SQLCODE); END;
  BEGIN pkg_flota.p_crear_vehiculo(l_adm, 'TSTA003', 'BOL', l_tipo, 'S', 'RFID-TSTA001', 'CH-TSTA003', NULL, l_comb, 'M', 'M',
                                   2020, 1600, 45, NULL, NULL, NULL, NULL, NULL, NULL, l_n);
        chequear('RFID duplicado', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('RFID duplicado se rechaza', -20034, SQLCODE); END;
  BEGIN pkg_flota.p_crear_vehiculo(l_adm, 'TSTA003', 'BOL', l_tipo, 'S', NULL, 'CH-TSTA001', NULL, l_comb, 'M', 'M',
                                   2020, 1600, 45, NULL, NULL, NULL, NULL, NULL, NULL, l_n);
        chequear('chasis duplicado', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('chasis duplicado se rechaza', -20034, SQLCODE); END;
  SELECT COUNT(*) INTO l_n FROM vehiculo WHERE placa = 'TSTA003';
  chequear('un alta rechazada no deja nada a medias', l_n = 0);
  BEGIN pkg_flota.p_crear_vehiculo(l_adm, 'TSTA003', 'BOL', l_tipo, 'S', NULL, 'CH-TSTA003', NULL, l_comb, 'M', 'M',
                                   1800, 1600, 45, NULL, NULL, NULL, NULL, NULL, NULL, l_n);
        chequear('anio invalido', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('anio de fabricacion 1800 se rechaza', -20033, SQLCODE); END;
  BEGIN pkg_flota.p_crear_vehiculo(l_adm, 'TSTA003', 'BOL', 9999, 'N', NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL,
                                   NULL, NULL, NULL, NULL, l_n);
        chequear('tipo invalido', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('tipo de vehiculo inexistente se rechaza', -20033, SQLCODE); END;
  pkg_flota.p_actualizar_vehiculo(l_adm, l_v, 'TSTA001', 'BOL', l_tipo, 'RFID-TSTA001', 'CH-TSTA001', NULL, l_comb, 'Marca2', 'Modelo',
                                  2021, 1800, 50, 'Japon', NULL);
  SELECT COUNT(*) INTO l_n FROM vehiculo v JOIN ficha_aduana f ON f.id_ficha = v.id_ficha
   WHERE v.id_vehiculo = l_v AND f.marca = 'Marca2' AND f.cilindrada = 1800 AND f.capacidad_tanque = 50;
  chequear('editar vehiculo nacional (ficha)', l_n = 1);
  BEGIN pkg_flota.p_actualizar_vehiculo(l_adm, l_vx, 'TSTA001', 'BOL', l_tipo, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL);
        chequear('editar a placa duplicada', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('editar a una placa y pais existentes se rechaza', -20034, SQLCODE); END;

  -- Titularidad
  SELECT id_ruat INTO l_ruat FROM registro_ruat WHERE id_vehiculo = l_v AND fecha_baja IS NULL;
  BEGIN pkg_flota.p_cambiar_titular(l_adm, l_v, l_ruat, l_p2, 'AUTOMOVIL', 'PARTICULAR', l_hoy + 1);
        chequear('fecha futura', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('fecha efectiva futura se rechaza', -20035, SQLCODE); END;
  BEGIN pkg_flota.p_cambiar_titular(l_adm, l_v, l_ruat, l_p2, 'AUTOMOVIL', 'PARTICULAR', l_hoy - 100);
        chequear('fecha igual al inicio', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('fecha igual al inicio de la vigente se rechaza', -20035, SQLCODE); END;
  BEGIN pkg_flota.p_cambiar_titular(l_adm, l_v, l_ruat, l_p2, 'AUTOMOVIL', 'PARTICULAR', l_hoy - 200);
        chequear('fecha anterior', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('fecha anterior al inicio se rechaza', -20035, SQLCODE); END;
  BEGIN pkg_flota.p_cambiar_titular(l_adm, l_v, l_ruat, l_p1, 'AUTOMOVIL', 'PARTICULAR', l_hoy - 10);
        chequear('mismo titular', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('el mismo titular se rechaza', -20035, SQLCODE); END;
  BEGIN pkg_flota.p_cambiar_titular(l_adm, l_v, l_ruat, 999999999, 'AUTOMOVIL', 'PARTICULAR', l_hoy - 10);
        chequear('persona inexistente', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('persona inexistente se rechaza', -20033, SQLCODE); END;
  BEGIN pkg_flota.p_cambiar_titular(l_adm, l_v, l_ruat, l_p2, 'AUTOMOVIL', 'MILITAR', l_hoy - 10);
        chequear('servicio invalido', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('servicio invalido se rechaza', -20033, SQLCODE); END;
  SELECT COUNT(*) INTO l_n FROM registro_ruat WHERE id_vehiculo = l_v AND fecha_baja IS NULL AND id_persona = l_p1;
  chequear('los rechazos no cambian la titularidad', l_n = 1);

  INSERT INTO huella_digital (id_persona, plantilla, fecha_enrolamiento) VALUES (l_p1, TO_BLOB(HEXTORAW('00')), l_hoy - 400);
  INSERT INTO registro_beneficio (id_vehiculo, id_persona, id_regla, fecha_inicio)
    SELECT l_v, l_p1, MIN(r.id_regla), l_hoy - 90
      FROM regla r JOIN tipo_regla tr ON tr.id_tipo_regla = r.id_tipo_regla WHERE tr.codigo = 'MAX_VEHICULOS_PERSONA';
  pkg_flota.p_cambiar_titular(l_adm, l_v, l_ruat, l_p2, 'camioneta', 'PUBLICO', l_hoy - 10);
  SELECT COUNT(*) INTO l_n FROM registro_ruat WHERE id_vehiculo = l_v AND id_ruat = l_ruat AND fecha_baja = l_hoy - 10 AND id_persona = l_p1;
  chequear('cambio de titular: la anterior queda cerrada en la fecha efectiva', l_n = 1);
  SELECT id_ruat INTO l_ruat2 FROM registro_ruat WHERE id_vehiculo = l_v AND fecha_baja IS NULL;
  SELECT COUNT(*) INTO l_n FROM registro_ruat WHERE id_ruat = l_ruat2 AND id_persona = l_p2 AND fecha_alta = l_hoy - 10
     AND clase = 'CAMIONETA' AND servicio = 'PUBLICO';
  chequear('cambio de titular: la nueva abre en la misma fecha con su clase y servicio', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM registro_ruat WHERE id_vehiculo = l_v;
  chequear('el historial se conserva (2 titularidades)', l_n = 2);
  SELECT COUNT(*) INTO l_n FROM registro_ruat WHERE id_vehiculo = l_v AND fecha_baja IS NULL;
  chequear('un solo titular vigente', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM registro_beneficio WHERE id_vehiculo = l_v AND fecha_fin = l_hoy - 10;
  chequear('el beneficio del titular anterior se cierra', l_n = 1);
  BEGIN pkg_flota.p_cambiar_titular(l_adm, l_v, l_ruat, l_p3, 'AUTOMOVIL', 'PARTICULAR', l_hoy - 5);
        chequear('titularidad obsoleta', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('una solicitud con la titularidad vieja se rechaza (concurrencia)', -20035, SQLCODE); END;
  SELECT COUNT(*) INTO l_n FROM registro_ruat WHERE id_vehiculo = l_v AND fecha_baja IS NULL AND id_persona = l_p2;
  chequear('...y la titularidad vigente sigue siendo la del primer cambio', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM bitacora_operacion WHERE tabla = 'REGISTRO_RUAT' AND usuario_app = 'tst_fadm';
  chequear('la bitacora registra la titularidad', l_n >= 3);
  -- vehiculo sin titular (extranjero): primer titular sin esperado
  pkg_flota.p_cambiar_titular(l_adm, l_vx, NULL, l_p3, 'CAMION', 'PARTICULAR', l_hoy - 3);
  SELECT COUNT(*) INTO l_n FROM registro_ruat WHERE id_vehiculo = l_vx AND fecha_baja IS NULL AND id_persona = l_p3;
  chequear('vehiculo sin titular: se asigna el primero', l_n = 1);
  BEGIN pkg_flota.p_cambiar_titular(l_adm, l_vx, NULL, l_p1, 'CAMION', 'PARTICULAR', l_hoy - 1);
        chequear('esperado nulo con titular existente', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('esperar "sin titular" cuando ya hay uno se rechaza', -20035, SQLCODE); END;

  ROLLBACK TO sp_18;
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE username LIKE 'tst\_f%' ESCAPE '\';
  chequear('no quedaron usuarios de prueba', l_n = 0);
  SELECT COUNT(*) INTO l_n FROM vehiculo WHERE placa LIKE 'TSTA%';
  chequear('no quedaron vehiculos de prueba', l_n = 0);
  DBMS_OUTPUT.PUT_LINE('OK    pkg_flota configurado');
EXCEPTION
  WHEN OTHERS THEN
    ROLLBACK;
    RAISE;
END;
/
EXIT
