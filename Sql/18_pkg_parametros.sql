-- ============================================================
-- 18_pkg_parametros.sql
-- Reglas de negocio y precios desde la aplicacion (solo ADMIN).
-- Contiene:
--   * Vistas de lectura para la cuenta de servicio u_app (rol_app):
--       v_gestion_reglas (todas las versiones, con su estado y alertas),
--       v_gestion_tipos_regla (que admite cada tipo), v_gestion_precios,
--       y catalogos de periodo, categoria de cilindrada y departamento.
--   * Paquete pkg_parametros: unica puerta de ESCRITURA de reglas y precios
--     para la aplicacion. Nunca modifica una version: crea una nueva con
--     pkg_reglas.p_crear_version_regla (que cierra la anterior en la fecha
--     de inicio de la nueva) o cierra la vigente. Asi cada operacion sigue
--     juzgada con la regla y el precio que regian en su fecha.
--   * Reglas de este paquete:
--       - Nada rige hacia atras: la fecha de inicio (o de cierre) es "ahora"
--         (NULL) o una fecha futura.
--       - Una version nueva conserva el ambito de la que reemplaza y debe
--         cambiar algun valor.
--       - Un tipo de regla admite periodo y valor secundario solo si sus
--         reglas ya los usan (la deteccion lee el periodo solo en las reglas
--         por periodo y el valor secundario solo en las de ventana de horas).
--       - Solo las reglas de deteccion (familia ANOMALIA) se dan de baja; las
--         de cuota, consumo esperado y demas siempre deben tener un valor.
--       - Un precio nuevo reemplaza al del mismo combustible y tipo; no se
--         crea un tipo de precio que el combustible no tenia (p. ej. un
--         precio subvencionado para la gasolina premium).
--   * Cada procedimiento recibe el id del administrador que actua, comprueba
--     que sea ADMIN y ACTIVO y fija el contexto de auditoria (CLIENT_IDENTIFIER)
--     antes de modificar: trg_aud_regla y trg_aud_precio lo copian a
--     bitacora_operacion. Si llama u_app, ademas debe coincidir con el usuario
--     que la aplicacion fijo en la sesion (pkg_sesion): la aplicacion no puede
--     actuar en nombre de otro administrador.
-- Re-ejecutable (CREATE OR REPLACE). Los procedimientos no hacen COMMIT ni
-- ROLLBACK: quien llama (la aplicacion) confirma la transaccion.
-- Errores: -20019 quien llama no es un administrador activo (como pkg_gestion),
--          -20036 fecha hacia atras,
--          -20037 datos de regla no validos,
--          -20038 datos de precio no validos,
--          -20039 la regla no se puede dar de baja.
--          (mas -20011, -20012 y -20102 de pkg_reglas y -20113 de los triggers)
-- Se ejecuta despues de 17_pkg_flota.sql. Los permisos los da 19_seguridad.sh.
-- Autor: Joel Mantilla
-- Fecha: 2026-12-17
-- ============================================================
ALTER SESSION SET CONTAINER = FREEPDB1;
ALTER SESSION SET CURRENT_SCHEMA = combustible;
SET DEFINE OFF
SET SERVEROUTPUT ON

-- ------------------------------------------------------------
-- Vistas de lectura
-- ------------------------------------------------------------

-- Catalogos para el ambito de una regla
CREATE OR REPLACE VIEW v_catalogo_tipo_periodo AS
SELECT id_tipo_periodo, codigo FROM tipo_periodo;

CREATE OR REPLACE VIEW v_catalogo_categoria_cilindrada AS
SELECT id_categoria_cilindrada, codigo, cc_min, cc_max FROM categoria_cilindrada;

CREATE OR REPLACE VIEW v_catalogo_departamento AS
SELECT id_departamento, nombre FROM departamento;

-- Que admite cada tipo de regla. Se deduce de las reglas que ya existen:
-- usa_periodo / usa_secundario = 'S' si alguna version del tipo los usa.
CREATE OR REPLACE VIEW v_gestion_tipos_regla AS
SELECT tr.id_tipo_regla,
       tr.codigo,
       tr.nombre,
       tr.familia,
       tr.evaluacion,
       tr.descripcion,
       CASE WHEN EXISTS (SELECT 1 FROM regla r WHERE r.id_tipo_regla = tr.id_tipo_regla
                            AND r.id_tipo_periodo IS NOT NULL) THEN 'S' ELSE 'N' END AS usa_periodo,
       CASE WHEN EXISTS (SELECT 1 FROM regla r WHERE r.id_tipo_regla = tr.id_tipo_regla
                            AND r.valor_secundario IS NOT NULL) THEN 'S' ELSE 'N' END AS usa_secundario,
       CASE WHEN tr.familia = 'ANOMALIA' THEN 'S' ELSE 'N' END                    AS se_puede_cerrar,
       (SELECT COUNT(*) FROM regla r WHERE r.id_tipo_regla = tr.id_tipo_regla
           AND r.fecha_inicio <= SYSDATE AND (r.fecha_fin IS NULL OR r.fecha_fin > SYSDATE)) AS vigentes
  FROM tipo_regla tr;

-- Todas las versiones de regla con su ambito legible, su estado y cuantas
-- alertas generaron. clave_ambito agrupa las versiones de un mismo ambito.
CREATE OR REPLACE VIEW v_gestion_reglas AS
SELECT r.id_regla,
       tr.codigo                AS codigo_regla,
       tr.nombre                AS nombre_regla,
       tr.familia,
       tr.evaluacion,
       r.id_tipo_vehiculo,
       tv.nombre                AS tipo_vehiculo,
       r.id_combustible,
       c.nombre                 AS combustible,
       u.simbolo                AS unidad,
       r.id_tipo_periodo,
       tp.codigo                AS periodo,
       r.solo_fronteriza,
       r.id_categoria_cilindrada,
       cc.codigo                AS categoria_cilindrada,
       r.id_departamento,
       d.nombre                 AS departamento,
       r.valor,
       r.valor_secundario,
       r.gravedad,
       CASE WHEN tr.familia = 'ANOMALIA' AND tr.evaluacion = 'TRANSACCION'
                 AND r.gravedad = 'ALTA' THEN 'S' ELSE 'N' END                   AS bloqueante,
       r.fecha_inicio,
       r.fecha_fin,
       CASE WHEN r.fecha_inicio > SYSDATE                             THEN 'PROGRAMADA'
            WHEN r.fecha_fin IS NULL OR r.fecha_fin > SYSDATE         THEN 'VIGENTE'
            ELSE 'CERRADA' END                                                   AS estado,
       (SELECT COUNT(*) FROM alerta a WHERE a.id_regla = r.id_regla)              AS nro_alertas,
       tr.codigo || '|' || r.id_tipo_vehiculo || '|' || r.id_combustible || '|' || r.id_tipo_periodo
         || '|' || r.solo_fronteriza || '|' || r.id_categoria_cilindrada || '|' || r.id_departamento
                                                                                 AS clave_ambito
  FROM regla r
  JOIN tipo_regla tr                ON tr.id_tipo_regla = r.id_tipo_regla
  LEFT JOIN tipo_vehiculo tv        ON tv.id_tipo_vehiculo = r.id_tipo_vehiculo
  LEFT JOIN combustible c           ON c.id_combustible = r.id_combustible
  LEFT JOIN unidad_medida u         ON u.id_unidad = c.id_unidad
  LEFT JOIN tipo_periodo tp         ON tp.id_tipo_periodo = r.id_tipo_periodo
  LEFT JOIN categoria_cilindrada cc ON cc.id_categoria_cilindrada = r.id_categoria_cilindrada
  LEFT JOIN departamento d          ON d.id_departamento = r.id_departamento;

-- Precios con su estado y cuantas lineas de detalle los usaron
CREATE OR REPLACE VIEW v_gestion_precios AS
SELECT p.id_precio,
       p.id_combustible,
       c.nombre                 AS combustible,
       u.simbolo                AS unidad,
       p.tipo_precio,
       p.precio_unitario,
       p.fecha_inicio,
       p.fecha_fin,
       CASE WHEN p.fecha_inicio > SYSDATE                     THEN 'PROGRAMADO'
            WHEN p.fecha_fin IS NULL OR p.fecha_fin > SYSDATE THEN 'VIGENTE'
            ELSE 'CERRADO' END                                AS estado,
       (SELECT COUNT(*) FROM detalle_transaccion dt WHERE dt.id_precio = p.id_precio) AS nro_usos
  FROM precio_combustible p
  JOIN combustible c   ON c.id_combustible = p.id_combustible
  JOIN unidad_medida u ON u.id_unidad = c.id_unidad;

-- ------------------------------------------------------------
-- Especificacion
-- ------------------------------------------------------------
CREATE OR REPLACE PACKAGE pkg_parametros AS

  -- Version nueva de la regla p_id_regla, con su mismo ambito y otros valores.
  -- p_fecha_inicio NULL = ahora; si no, debe ser futura. La version que rige
  -- en esa fecha queda cerrada en ella (pkg_reglas.p_crear_version_regla).
  PROCEDURE p_nueva_version_regla(
    p_admin            IN NUMBER,
    p_id_regla         IN NUMBER,
    p_valor            IN NUMBER,
    p_valor_secundario IN NUMBER,
    p_gravedad         IN VARCHAR2,
    p_fecha_inicio     IN DATE,
    p_id_regla_nueva   OUT NUMBER);

  -- Regla para un ambito que hoy no tiene ninguna version vigente ni
  -- programada (p. ej. un umbral propio para un departamento). Ambito con
  -- NULL = todos.
  PROCEDURE p_crear_regla(
    p_admin                   IN NUMBER,
    p_codigo_regla            IN VARCHAR2,
    p_id_tipo_vehiculo        IN NUMBER,
    p_id_combustible          IN NUMBER,
    p_id_tipo_periodo         IN NUMBER,
    p_solo_fronteriza         IN CHAR,
    p_id_categoria_cilindrada IN NUMBER,
    p_id_departamento         IN NUMBER,
    p_valor                   IN NUMBER,
    p_valor_secundario        IN NUMBER,
    p_gravedad                IN VARCHAR2,
    p_fecha_inicio            IN DATE,
    p_id_regla                OUT NUMBER);

  -- Da de baja una regla de deteccion vigente desde p_fecha_fin (NULL = ahora).
  PROCEDURE p_cerrar_regla(
    p_admin     IN NUMBER,
    p_id_regla  IN NUMBER,
    p_fecha_fin IN DATE);

  -- Precio nuevo para un combustible y tipo de precio que ya existen; el
  -- vigente en p_fecha_inicio (NULL = ahora) queda cerrado en esa fecha.
  PROCEDURE p_nuevo_precio(
    p_admin          IN NUMBER,
    p_id_combustible IN NUMBER,
    p_tipo_precio    IN VARCHAR2,
    p_precio         IN NUMBER,
    p_fecha_inicio   IN DATE,
    p_id_precio      OUT NUMBER);
END pkg_parametros;
/
SHOW ERRORS

-- ------------------------------------------------------------
-- Cuerpo
-- ------------------------------------------------------------
CREATE OR REPLACE PACKAGE BODY pkg_parametros AS

  -- Comprueba al administrador y marca la sesion con su nombre para la auditoria
  PROCEDURE iniciar(p_admin IN NUMBER) IS
    l_n NUMBER;
  BEGIN
    SELECT COUNT(*) INTO l_n FROM usuario_app
     WHERE id_usuario = p_admin AND rol = 'ADMIN' AND estado = 'ACTIVO';
    -- Desde la aplicacion, el administrador debe ser el usuario fijado en la sesion
    IF l_n = 0
       OR (SYS_CONTEXT('USERENV', 'SESSION_USER') = 'U_APP'
           AND NVL(SYS_CONTEXT('CTX_COMBUSTIBLE', 'ID_USUARIO'), '-') <> TO_CHAR(p_admin)) THEN
      RAISE_APPLICATION_ERROR(-20019, 'Operacion no autorizada: se requiere un administrador activo');
    END IF;
    pkg_usuarios.p_fijar_contexto(p_admin);
  END iniciar;

  PROCEDURE terminar IS
  BEGIN
    pkg_usuarios.p_limpiar_contexto;
  END terminar;

  -- NULL = ahora; una fecha anterior al momento actual se rechaza
  FUNCTION desde_ahora(p_fecha IN DATE, p_que IN VARCHAR2) RETURN DATE IS
  BEGIN
    IF p_fecha IS NULL THEN
      RETURN SYSDATE;
    ELSIF p_fecha < SYSDATE THEN
      RAISE_APPLICATION_ERROR(-20036, 'La fecha de ' || p_que || ' no puede ser anterior al momento actual: '
                                      || 'las reglas y los precios no se cambian hacia atras');
    END IF;
    RETURN p_fecha;
  END desde_ahora;

  -- Valores de una regla segun lo que admite su tipo
  PROCEDURE validar_valores(p_tipo IN v_gestion_tipos_regla%ROWTYPE, p_valor IN NUMBER,
                            p_valor_secundario IN NUMBER) IS
  BEGIN
    IF p_valor IS NULL OR p_valor < 0 OR (p_valor = 0 AND p_tipo.familia <> 'PRECIO') THEN
      RAISE_APPLICATION_ERROR(-20037, 'El valor de la regla debe ser mayor que cero'
                                      || CASE WHEN p_tipo.familia = 'PRECIO' THEN ' (o cero en una cuota)' END);
    END IF;
    IF p_tipo.usa_secundario = 'S' AND (p_valor_secundario IS NULL OR p_valor_secundario <= 0) THEN
      RAISE_APPLICATION_ERROR(-20037, 'La regla ' || p_tipo.codigo || ' necesita un valor secundario mayor que cero');
    ELSIF p_tipo.usa_secundario = 'N' AND p_valor_secundario IS NOT NULL THEN
      RAISE_APPLICATION_ERROR(-20037, 'La regla ' || p_tipo.codigo || ' no usa valor secundario');
    END IF;
  END validar_valores;

  FUNCTION tipo_de(p_codigo IN VARCHAR2) RETURN v_gestion_tipos_regla%ROWTYPE IS
    l_t v_gestion_tipos_regla%ROWTYPE;
  BEGIN
    SELECT * INTO l_t FROM v_gestion_tipos_regla WHERE codigo = p_codigo;
    RETURN l_t;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE_APPLICATION_ERROR(-20011, 'Tipo de regla inexistente: ' || p_codigo);
  END tipo_de;

  -- Igualdad de valores numericos donde NULL = NULL (los valores se guardan con 3 decimales)
  FUNCTION igual(p_a IN NUMBER, p_b IN NUMBER) RETURN BOOLEAN IS
  BEGIN
    RETURN (p_a IS NULL AND p_b IS NULL) OR ROUND(p_a, 3) = ROUND(p_b, 3);
  END igual;

  -- Id de la version recien creada (ambito y fecha de inicio la identifican)
  FUNCTION id_creada(p_r IN regla%ROWTYPE) RETURN NUMBER IS
    l_id NUMBER;
  BEGIN
    SELECT MAX(r.id_regla) INTO l_id
      FROM regla r
     WHERE r.id_tipo_regla = p_r.id_tipo_regla
       AND DECODE(r.id_tipo_vehiculo,        p_r.id_tipo_vehiculo,        1, 0) = 1
       AND DECODE(r.id_combustible,          p_r.id_combustible,          1, 0) = 1
       AND DECODE(r.id_tipo_periodo,         p_r.id_tipo_periodo,         1, 0) = 1
       AND DECODE(r.solo_fronteriza,         p_r.solo_fronteriza,         1, 0) = 1
       AND DECODE(r.id_categoria_cilindrada, p_r.id_categoria_cilindrada, 1, 0) = 1
       AND DECODE(r.id_departamento,         p_r.id_departamento,         1, 0) = 1
       AND r.fecha_inicio = p_r.fecha_inicio;
    RETURN l_id;
  END id_creada;

  PROCEDURE p_nueva_version_regla(
    p_admin            IN NUMBER,
    p_id_regla         IN NUMBER,
    p_valor            IN NUMBER,
    p_valor_secundario IN NUMBER,
    p_gravedad         IN VARCHAR2,
    p_fecha_inicio     IN DATE,
    p_id_regla_nueva   OUT NUMBER) IS
    l_r      regla%ROWTYPE;
    l_tipo   v_gestion_tipos_regla%ROWTYPE;
    l_codigo tipo_regla.codigo%TYPE;
  BEGIN
    iniciar(p_admin);
    BEGIN
      SELECT * INTO l_r FROM regla WHERE id_regla = p_id_regla;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20037, 'Regla inexistente: ' || p_id_regla);
    END;
    SELECT codigo INTO l_codigo FROM tipo_regla WHERE id_tipo_regla = l_r.id_tipo_regla;
    l_tipo := tipo_de(l_codigo);
    validar_valores(l_tipo, p_valor, p_valor_secundario);

    IF igual(l_r.valor, p_valor) AND igual(l_r.valor_secundario, p_valor_secundario)
       AND NVL(l_r.gravedad, '-') = NVL(p_gravedad, '-') THEN
      RAISE_APPLICATION_ERROR(-20037, 'La version nueva debe cambiar el valor, el valor secundario o la gravedad');
    END IF;

    l_r.fecha_inicio := desde_ahora(p_fecha_inicio, 'inicio');
    pkg_reglas.p_crear_version_regla(
      l_codigo, l_r.id_tipo_vehiculo, l_r.id_combustible, l_r.id_tipo_periodo, l_r.solo_fronteriza,
      l_r.id_categoria_cilindrada, l_r.id_departamento, p_valor, p_valor_secundario, p_gravedad,
      l_r.fecha_inicio);
    p_id_regla_nueva := id_creada(l_r);
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_nueva_version_regla;

  PROCEDURE p_crear_regla(
    p_admin                   IN NUMBER,
    p_codigo_regla            IN VARCHAR2,
    p_id_tipo_vehiculo        IN NUMBER,
    p_id_combustible          IN NUMBER,
    p_id_tipo_periodo         IN NUMBER,
    p_solo_fronteriza         IN CHAR,
    p_id_categoria_cilindrada IN NUMBER,
    p_id_departamento         IN NUMBER,
    p_valor                   IN NUMBER,
    p_valor_secundario        IN NUMBER,
    p_gravedad                IN VARCHAR2,
    p_fecha_inicio            IN DATE,
    p_id_regla                OUT NUMBER) IS
    l_tipo v_gestion_tipos_regla%ROWTYPE;
    l_r    regla%ROWTYPE;
    l_n    NUMBER;
  BEGIN
    iniciar(p_admin);
    l_tipo := tipo_de(p_codigo_regla);
    validar_valores(l_tipo, p_valor, p_valor_secundario);
    IF l_tipo.usa_periodo = 'N' AND p_id_tipo_periodo IS NOT NULL THEN
      RAISE_APPLICATION_ERROR(-20037, 'La regla ' || p_codigo_regla || ' no se evalua por periodo: deje el periodo vacio');
    END IF;
    IF p_solo_fronteriza IS NOT NULL AND p_solo_fronteriza NOT IN ('S', 'N') THEN
      RAISE_APPLICATION_ERROR(-20037, 'Estacion fronteriza: S, N o vacio');
    END IF;

    l_r.id_tipo_regla           := l_tipo.id_tipo_regla;
    l_r.id_tipo_vehiculo        := p_id_tipo_vehiculo;
    l_r.id_combustible          := p_id_combustible;
    l_r.id_tipo_periodo         := p_id_tipo_periodo;
    l_r.solo_fronteriza         := p_solo_fronteriza;
    l_r.id_categoria_cilindrada := p_id_categoria_cilindrada;
    l_r.id_departamento         := p_id_departamento;

    -- Si el ambito ya tiene una version vigente o programada, lo que corresponde es una version nueva
    SELECT COUNT(*) INTO l_n
      FROM regla r
     WHERE r.id_tipo_regla = l_r.id_tipo_regla
       AND DECODE(r.id_tipo_vehiculo,        l_r.id_tipo_vehiculo,        1, 0) = 1
       AND DECODE(r.id_combustible,          l_r.id_combustible,          1, 0) = 1
       AND DECODE(r.id_tipo_periodo,         l_r.id_tipo_periodo,         1, 0) = 1
       AND DECODE(r.solo_fronteriza,         l_r.solo_fronteriza,         1, 0) = 1
       AND DECODE(r.id_categoria_cilindrada, l_r.id_categoria_cilindrada, 1, 0) = 1
       AND DECODE(r.id_departamento,         l_r.id_departamento,         1, 0) = 1
       AND (r.fecha_fin IS NULL OR r.fecha_fin > SYSDATE);
    IF l_n > 0 THEN
      RAISE_APPLICATION_ERROR(-20037, 'Ya existe una regla ' || p_codigo_regla
                                      || ' vigente o programada para ese ambito: cree una version nueva de ella');
    END IF;

    l_r.fecha_inicio := desde_ahora(p_fecha_inicio, 'inicio');
    pkg_reglas.p_crear_version_regla(
      p_codigo_regla, p_id_tipo_vehiculo, p_id_combustible, p_id_tipo_periodo, p_solo_fronteriza,
      p_id_categoria_cilindrada, p_id_departamento, p_valor, p_valor_secundario, p_gravedad,
      l_r.fecha_inicio);
    p_id_regla := id_creada(l_r);
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_crear_regla;

  PROCEDURE p_cerrar_regla(
    p_admin     IN NUMBER,
    p_id_regla  IN NUMBER,
    p_fecha_fin IN DATE) IS
    l_r       v_gestion_reglas%ROWTYPE;
    l_fin     DATE;
  BEGIN
    iniciar(p_admin);
    BEGIN
      SELECT * INTO l_r FROM v_gestion_reglas WHERE id_regla = p_id_regla;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20037, 'Regla inexistente: ' || p_id_regla);
    END;
    IF l_r.familia <> 'ANOMALIA' THEN
      RAISE_APPLICATION_ERROR(-20039, 'Solo las reglas de deteccion se dan de baja; '
                                      || l_r.codigo_regla || ' se cambia con una version nueva');
    ELSIF l_r.estado <> 'VIGENTE' THEN
      RAISE_APPLICATION_ERROR(-20039, 'Solo se da de baja una regla vigente (esta esta ' || LOWER(l_r.estado) || ')');
    END IF;

    l_fin := desde_ahora(p_fecha_fin, 'baja');
    IF l_r.fecha_fin IS NOT NULL AND l_fin >= l_r.fecha_fin THEN
      RAISE_APPLICATION_ERROR(-20039, 'La regla ya deja de regir el ' || TO_CHAR(l_r.fecha_fin, 'YYYY-MM-DD HH24:MI')
                                      || ': la baja solo puede adelantar esa fecha');
    END IF;
    UPDATE regla SET fecha_fin = l_fin WHERE id_regla = p_id_regla;
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_cerrar_regla;

  PROCEDURE p_nuevo_precio(
    p_admin          IN NUMBER,
    p_id_combustible IN NUMBER,
    p_tipo_precio    IN VARCHAR2,
    p_precio         IN NUMBER,
    p_fecha_inicio   IN DATE,
    p_id_precio      OUT NUMBER) IS
    l_n      NUMBER;
    l_actual NUMBER;
    l_inicio DATE;
  BEGIN
    iniciar(p_admin);
    IF p_tipo_precio IS NULL OR p_tipo_precio NOT IN ('SUBVENCIONADO', 'INTERNACIONAL') THEN
      RAISE_APPLICATION_ERROR(-20038, 'Tipo de precio: SUBVENCIONADO o INTERNACIONAL');
    ELSIF p_precio IS NULL OR p_precio <= 0 THEN
      RAISE_APPLICATION_ERROR(-20038, 'El precio debe ser mayor que cero');
    END IF;
    SELECT COUNT(*) INTO l_n FROM precio_combustible
     WHERE id_combustible = p_id_combustible AND tipo_precio = p_tipo_precio;
    IF l_n = 0 THEN
      RAISE_APPLICATION_ERROR(-20038, 'Ese combustible no tiene precio ' || p_tipo_precio
                                      || ': no se crea un tipo de precio nuevo desde la aplicacion');
    END IF;

    l_inicio := desde_ahora(p_fecha_inicio, 'inicio');
    SELECT COUNT(*) INTO l_n FROM precio_combustible
     WHERE id_combustible = p_id_combustible AND tipo_precio = p_tipo_precio AND fecha_inicio >= l_inicio;
    IF l_n > 0 THEN
      RAISE_APPLICATION_ERROR(-20113, 'Ya hay un precio ' || p_tipo_precio
                                      || ' que empieza en esa fecha o despues: los precios no se solapan');
    END IF;

    -- El precio que rige en la fecha de inicio: debe cambiar, y se cierra en esa fecha
    SELECT MAX(precio_unitario) INTO l_actual FROM precio_combustible
     WHERE id_combustible = p_id_combustible AND tipo_precio = p_tipo_precio
       AND fecha_inicio <= l_inicio AND (fecha_fin IS NULL OR fecha_fin > l_inicio);
    IF l_actual = ROUND(p_precio, 4) THEN
      RAISE_APPLICATION_ERROR(-20038, 'El precio nuevo es igual al vigente');
    END IF;
    UPDATE precio_combustible SET fecha_fin = l_inicio
     WHERE id_combustible = p_id_combustible AND tipo_precio = p_tipo_precio
       AND fecha_inicio < l_inicio AND (fecha_fin IS NULL OR fecha_fin > l_inicio);

    INSERT INTO precio_combustible (id_combustible, tipo_precio, precio_unitario, fecha_inicio, fecha_fin)
      VALUES (p_id_combustible, p_tipo_precio, p_precio, l_inicio, NULL)
      RETURNING id_precio INTO p_id_precio;
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_nuevo_precio;

END pkg_parametros;
/
SHOW ERRORS

-- ------------------------------------------------------------
-- Verificacion: todo dentro de un SAVEPOINT que se deshace al final.
-- Si algo no cuadra se lanza -20999.
-- ------------------------------------------------------------
DECLARE
  l_n       NUMBER;
  l_admin   NUMBER;
  l_fisc    NUMBER;
  l_base    NUMBER;
  l_nueva   NUMBER;
  l_otra    NUMBER;
  l_cuota   NUMBER;
  l_pando   NUMBER;
  l_gas     NUMBER;
  l_prem    NUMBER;
  l_precio  NUMBER;
  l_alertas NUMBER;
  l_valor   NUMBER;
  l_fin     DATE;
  l_futuro  DATE := TRUNC(SYSDATE) + 2;
  l_ident   VARCHAR2(64);

  PROCEDURE chequear(p_nombre IN VARCHAR2, p_ok IN BOOLEAN) IS
  BEGIN
    IF p_ok THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre);
    ELSE
      RAISE_APPLICATION_ERROR(-20999, '18_pkg_parametros: FALLO ' || p_nombre);
    END IF;
  END chequear;

  PROCEDURE espera(p_nombre IN VARCHAR2, p_codigo IN NUMBER, p_sqlcode IN NUMBER) IS
  BEGIN
    chequear(p_nombre || ' (' || p_codigo || ')', p_sqlcode = p_codigo);
  END espera;
BEGIN
  SELECT COUNT(*) INTO l_n FROM all_objects
   WHERE owner = 'COMBUSTIBLE' AND object_name = 'PKG_PARAMETROS' AND status = 'VALID';
  chequear('pkg_parametros (especificacion y cuerpo) VALID', l_n = 2);
  SELECT COUNT(*) INTO l_n FROM all_objects
   WHERE owner = 'COMBUSTIBLE' AND status = 'VALID' AND object_name IN
     ('V_GESTION_REGLAS', 'V_GESTION_TIPOS_REGLA', 'V_GESTION_PRECIOS', 'V_CATALOGO_TIPO_PERIODO',
      'V_CATALOGO_CATEGORIA_CILINDRADA', 'V_CATALOGO_DEPARTAMENTO');
  chequear('las 6 vistas VALID', l_n = 6);

  -- Lo que admite cada tipo se deduce de las reglas cargadas
  SELECT COUNT(*) INTO l_n FROM v_gestion_tipos_regla
   WHERE (codigo = 'EXCESO_VOLUMEN' AND usa_periodo = 'S' AND usa_secundario = 'N')
      OR (codigo = 'TANQUE_EXCEDIDO' AND usa_periodo = 'N' AND usa_secundario = 'S')
      OR (codigo = 'CUOTA_SUBVENCIONADA' AND se_puede_cerrar = 'N');
  chequear('v_gestion_tipos_regla deduce periodo, valor secundario y baja', l_n = 3);

  SAVEPOINT sp_18;
  UPDATE usuario_app SET estado = 'INACTIVO' WHERE rol = 'ADMIN' AND estado = 'ACTIVO';
  pkg_usuarios.p_crear_usuario('tst_padmin', 'Prueba_2026x', 'ADMIN', p_id_usuario => l_admin);
  pkg_usuarios.p_crear_usuario('tst_pfisc', 'Prueba_2026x', 'FISCALIZADOR', p_id_usuario => l_fisc);

  -- Regla general de exceso de volumen de autos por dia (la que tiene mas alertas)
  SELECT id_regla, valor INTO l_base, l_valor FROM (
    SELECT id_regla, valor FROM v_gestion_reglas
     WHERE codigo_regla = 'EXCESO_VOLUMEN' AND estado = 'VIGENTE'
     ORDER BY nro_alertas DESC, id_regla)
   WHERE ROWNUM = 1;
  SELECT COUNT(*) INTO l_alertas FROM alerta WHERE id_regla = l_base;

  BEGIN pkg_parametros.p_nueva_version_regla(l_fisc, l_base, l_valor + 5, NULL, 'MEDIA', l_futuro, l_nueva);
        chequear('rechaza a quien no es ADMIN', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza a quien no es ADMIN', -20019, SQLCODE); END;
  BEGIN pkg_parametros.p_nueva_version_regla(l_admin, l_base, l_valor + 5, NULL, 'MEDIA', SYSDATE - 1, l_nueva);
        chequear('rechaza una version hacia atras', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza una version hacia atras', -20036, SQLCODE); END;
  BEGIN
    SELECT gravedad INTO l_ident FROM regla WHERE id_regla = l_base;
    pkg_parametros.p_nueva_version_regla(l_admin, l_base, l_valor, NULL, l_ident, l_futuro, l_nueva);
    chequear('rechaza una version sin cambios', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza una version sin cambios', -20037, SQLCODE); END;
  BEGIN pkg_parametros.p_nueva_version_regla(l_admin, l_base, l_valor + 5, 3, 'MEDIA', l_futuro, l_nueva);
        chequear('rechaza valor secundario en un tipo que no lo usa', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza valor secundario en un tipo que no lo usa', -20037, SQLCODE); END;
  BEGIN pkg_parametros.p_nueva_version_regla(l_admin, l_base, l_valor + 5, NULL, NULL, l_futuro, l_nueva);
        chequear('rechaza una regla de deteccion sin gravedad', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza una regla de deteccion sin gravedad', -20012, SQLCODE); END;

  -- Version nueva programada: la anterior sigue rigiendo hasta esa fecha y no cambia
  pkg_parametros.p_nueva_version_regla(l_admin, l_base, l_valor + 5, NULL, 'MEDIA', l_futuro, l_nueva);
  SELECT COUNT(*) INTO l_n FROM regla
   WHERE id_regla = l_base AND fecha_fin = l_futuro AND valor = l_valor;
  chequear('la version anterior se cierra en la fecha de la nueva sin cambiar su valor', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM v_gestion_reglas
   WHERE id_regla = l_nueva AND estado = 'PROGRAMADA' AND valor = l_valor + 5 AND fecha_fin IS NULL;
  chequear('la version nueva queda programada', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM alerta WHERE id_regla = l_base;
  chequear('las alertas siguen ligadas a la version con que se juzgaron', l_n = l_alertas);
  BEGIN pkg_parametros.p_nueva_version_regla(l_admin, l_base, l_valor + 9, NULL, 'MEDIA', l_futuro, l_otra);
        chequear('rechaza otra version en la misma fecha', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza otra version en la misma fecha', -20102, SQLCODE); END;
  SELECT COUNT(*) INTO l_n FROM bitacora_operacion
   WHERE tabla = 'REGLA' AND usuario_app = 'tst_padmin' AND id_registro IN (TO_CHAR(l_base), TO_CHAR(l_nueva));
  chequear('la bitacora registra al administrador (cierre y alta)', l_n = 2);
  l_ident := SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER');
  chequear('el contexto de auditoria se limpia al terminar', l_ident IS NULL);

  -- Regla para un ambito nuevo
  SELECT id_departamento INTO l_pando FROM departamento WHERE nombre = 'Pando';
  pkg_parametros.p_crear_regla(l_admin, 'TANQUE_EXCEDIDO', NULL, NULL, NULL, NULL, NULL, l_pando,
                               1.05, 3, 'ALTA', NULL, l_otra);
  SELECT COUNT(*) INTO l_n FROM v_gestion_reglas
   WHERE id_regla = l_otra AND estado = 'VIGENTE' AND departamento = 'Pando' AND bloqueante = 'S';
  chequear('crea una regla para un ambito nuevo (vigente desde ahora)', l_n = 1);
  BEGIN pkg_parametros.p_crear_regla(l_admin, 'TANQUE_EXCEDIDO', NULL, NULL, NULL, NULL, NULL, l_pando,
                                     1.2, 3, 'ALTA', l_futuro, l_n);
        chequear('rechaza un ambito que ya tiene regla', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza un ambito que ya tiene regla', -20037, SQLCODE); END;
  BEGIN pkg_parametros.p_crear_regla(l_admin, 'TANQUE_EXCEDIDO', NULL, NULL,
                                     pkg_reglas.f_id_tipo_periodo('DIA'), NULL, NULL, NULL, 1.2, 3, 'ALTA', NULL, l_n);
        chequear('rechaza periodo en una regla que no lo usa', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza periodo en una regla que no lo usa', -20037, SQLCODE); END;
  BEGIN pkg_parametros.p_crear_regla(l_admin, 'TANQUE_EXCEDIDO', NULL, NULL, NULL, NULL, NULL, NULL,
                                     1.2, NULL, 'ALTA', NULL, l_n);
        chequear('exige el valor secundario en una regla de ventana de horas', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('exige el valor secundario en una regla de ventana de horas', -20037, SQLCODE); END;
  BEGIN pkg_parametros.p_crear_regla(l_admin, 'NO_EXISTE', NULL, NULL, NULL, NULL, NULL, NULL,
                                     1, NULL, NULL, NULL, l_n);
        chequear('rechaza un tipo de regla inexistente', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza un tipo de regla inexistente', -20011, SQLCODE); END;

  -- Baja de una regla de deteccion; las demas no se dan de baja
  pkg_parametros.p_cerrar_regla(l_admin, l_otra, l_futuro);
  SELECT fecha_fin INTO l_fin FROM regla WHERE id_regla = l_otra;
  chequear('da de baja una regla de deteccion en una fecha futura', l_fin = l_futuro);
  BEGIN pkg_parametros.p_cerrar_regla(l_admin, l_otra, l_futuro + 1);
        chequear('la baja no posterga una fecha de cierre', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('la baja no posterga una fecha de cierre', -20039, SQLCODE); END;
  SELECT MIN(id_regla) INTO l_cuota FROM v_gestion_reglas
   WHERE codigo_regla = 'CUOTA_SUBVENCIONADA' AND estado = 'VIGENTE';
  BEGIN pkg_parametros.p_cerrar_regla(l_admin, l_cuota, NULL);
        chequear('no da de baja una cuota', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('no da de baja una cuota', -20039, SQLCODE); END;
  BEGIN pkg_parametros.p_cerrar_regla(l_admin, l_nueva, NULL);
        chequear('no da de baja una version programada', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('no da de baja una version programada', -20039, SQLCODE); END;
  BEGIN UPDATE regla SET valor = valor + 1 WHERE id_regla = l_base;
        chequear('la base sigue impidiendo editar una regla', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('la base sigue impidiendo editar una regla', -20108, SQLCODE); END;

  -- Precios
  SELECT id_combustible INTO l_gas FROM combustible WHERE nombre = 'Gasolina Especial';
  SELECT id_combustible INTO l_prem FROM combustible WHERE nombre = 'Gasolina Premium';
  pkg_parametros.p_nuevo_precio(l_admin, l_gas, 'INTERNACIONAL', 8.45, l_futuro, l_precio);
  chequear('precio programado: hoy rige el anterior',
           pkg_reglas.f_id_precio_vigente(l_gas, 'INTERNACIONAL', SYSTIMESTAMP) <> l_precio);
  chequear('precio programado: desde su fecha rige el nuevo',
           pkg_reglas.f_id_precio_vigente(l_gas, 'INTERNACIONAL', l_futuro + 1) = l_precio);
  BEGIN pkg_parametros.p_nuevo_precio(l_admin, l_gas, 'INTERNACIONAL', 8.6, l_futuro, l_n);
        chequear('rechaza un precio solapado', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza un precio solapado', -20113, SQLCODE); END;
  BEGIN pkg_parametros.p_nuevo_precio(l_admin, l_prem, 'SUBVENCIONADO', 4, NULL, l_n);
        chequear('no crea un precio subvencionado para la premium', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('no crea un precio subvencionado para la premium', -20038, SQLCODE); END;
  BEGIN pkg_parametros.p_nuevo_precio(l_admin, l_gas, 'SUBVENCIONADO', 0, NULL, l_n);
        chequear('rechaza un precio cero', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza un precio cero', -20038, SQLCODE); END;
  BEGIN pkg_parametros.p_nuevo_precio(l_admin, l_gas, 'SUBVENCIONADO', 1, SYSDATE - 1, l_n);
        chequear('rechaza un precio hacia atras', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza un precio hacia atras', -20036, SQLCODE); END;
  SELECT COUNT(*) INTO l_n FROM bitacora_operacion
   WHERE tabla = 'PRECIO_COMBUSTIBLE' AND usuario_app = 'tst_padmin';
  chequear('la bitacora registra el cambio de precio', l_n = 2);

  ROLLBACK TO sp_18;
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE username IN ('tst_padmin', 'tst_pfisc');
  chequear('la verificacion no deja datos', l_n = 0);
END;
/
