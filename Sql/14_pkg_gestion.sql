-- ============================================================
-- 14_pkg_gestion.sql
-- Gestion de usuarios y propietarios desde la aplicacion (solo ADMIN).
-- Contiene:
--   * Vistas de lectura para la cuenta de servicio u_app (rol_app):
--       v_gestion_usuarios, v_gestion_personas, v_gestion_titularidad,
--       v_gestion_estaciones. No exponen hash, sal ni nada de credenciales.
--   * Paquete pkg_gestion: unica puerta de ESCRITURA de estos modulos.
--     Cada procedimiento recibe el id del administrador que actua, comprueba
--     que siga siendo ADMIN y ACTIVO y fija el contexto de auditoria
--     (CLIENT_IDENTIFIER = su usuario) antes de modificar; los triggers de
--     10_triggers.sql lo copian a bitacora_operacion. Reutiliza pkg_usuarios.
--   * Regla del ultimo administrador: no se puede quitar el rol ADMIN ni
--     desactivar al unico ADMIN activo. Se comprueba dentro de la misma
--     transaccion, con los ADMIN activos bloqueados (FOR UPDATE), asi que dos
--     administradores no pueden dejarse sin cuenta a la vez.
--     (El bloqueo automatico por intentos fallidos de f_autenticar no pasa
--     por aqui: un administrador bloqueado se recupera con "Desbloquear".)
-- Re-ejecutable (CREATE OR REPLACE). Los procedimientos no hacen COMMIT ni
-- ROLLBACK: quien llama (la aplicacion) confirma la transaccion.
-- Errores: -20016 ultimo administrador activo,
--          -20017 documento de persona duplicado,
--          -20018 datos de persona o accion no validos,
--          -20019 quien llama no es un administrador activo.
--          (mas los -20013, -20014 y -20015 de pkg_usuarios)
-- Se ejecuta despues de 12_seguridad.sh (crea rol_app) y de 13_pkg_acceso.sql.
-- ============================================================
ALTER SESSION SET CONTAINER = FREEPDB1;
ALTER SESSION SET CURRENT_SCHEMA = combustible;
SET DEFINE OFF
SET SERVEROUTPUT ON

-- ------------------------------------------------------------
-- Vistas de lectura
-- ------------------------------------------------------------
CREATE OR REPLACE VIEW v_gestion_usuarios AS
SELECT u.id_usuario,
       u.username,
       u.rol,
       u.estado,
       u.id_estacion,
       e.nombre AS estacion,
       u.id_persona,
       CASE WHEN p.id_persona IS NULL THEN NULL
            ELSE REGEXP_REPLACE(TRIM(p.nombres || ' ' || p.apellido_paterno || ' ' || p.apellido_materno), ' +', ' ')
       END AS persona,
       u.intentos_fallidos,
       u.fecha_creacion,
       u.ultimo_acceso
  FROM usuario_app u
  LEFT JOIN estacion e ON e.id_estacion = u.id_estacion
  LEFT JOIN persona  p ON p.id_persona  = u.id_persona;

CREATE OR REPLACE VIEW v_gestion_personas AS
SELECT p.id_persona,
       p.tipo_documento,
       p.nro_documento,
       p.complemento,
       p.tipo_documento || ' ' || p.nro_documento || CASE WHEN p.complemento IS NOT NULL THEN '-' || p.complemento END
         AS documento,
       p.nombres,
       p.apellido_paterno,
       p.apellido_materno,
       REGEXP_REPLACE(TRIM(p.nombres || ' ' || p.apellido_paterno || ' ' || p.apellido_materno), ' +', ' ')
         AS nombre_completo,
       p.nacionalidad,
       p.fecha_registro,
       (SELECT COUNT(*) FROM registro_ruat r
         WHERE r.id_persona = p.id_persona AND r.fecha_baja IS NULL) AS vehiculos_vigentes
  FROM persona p;

-- Titularidad (RUAT) de cada vehiculo: vigente si no tiene fecha de baja
CREATE OR REPLACE VIEW v_gestion_titularidad AS
SELECT r.id_ruat,
       r.id_persona,
       r.id_vehiculo,
       v.placa,
       v.pais_placa,
       r.clase,
       r.servicio,
       r.fecha_alta,
       r.fecha_baja,
       CASE WHEN r.fecha_baja IS NULL THEN 'VIGENTE' ELSE 'HISTORICO' END AS estado
  FROM registro_ruat r
  JOIN vehiculo v ON v.id_vehiculo = r.id_vehiculo;

CREATE OR REPLACE VIEW v_gestion_estaciones AS
SELECT e.id_estacion,
       e.nombre,
       e.nit,
       m.nombre AS municipio
  FROM estacion e
  JOIN municipio m ON m.id_municipio = e.id_municipio;

-- ------------------------------------------------------------
-- Especificacion
-- ------------------------------------------------------------
CREATE OR REPLACE PACKAGE pkg_gestion AUTHID DEFINER AS
  -- ---- Usuarios
  PROCEDURE p_crear_usuario(
    p_admin       IN  NUMBER,
    p_username    IN  VARCHAR2,
    p_clave       IN  VARCHAR2,
    p_rol         IN  VARCHAR2,
    p_id_persona  IN  NUMBER,
    p_id_estacion IN  NUMBER,
    p_id_usuario  OUT NUMBER);

  -- Cambia rol, persona vinculada y estacion. No cambia el estado ni la clave.
  PROCEDURE p_actualizar_usuario(
    p_admin       IN NUMBER,
    p_id_usuario  IN NUMBER,
    p_rol         IN VARCHAR2,
    p_id_persona  IN NUMBER,
    p_id_estacion IN NUMBER);

  -- p_accion: ACTIVAR (INACTIVO -> ACTIVO), DESACTIVAR (ACTIVO o BLOQUEADO -> INACTIVO)
  -- o DESBLOQUEAR (BLOQUEADO -> ACTIVO)
  PROCEDURE p_cambiar_estado(
    p_admin       IN NUMBER,
    p_id_usuario  IN NUMBER,
    p_accion      IN VARCHAR2);

  PROCEDURE p_restablecer_clave(
    p_admin       IN NUMBER,
    p_id_usuario  IN NUMBER,
    p_clave_nueva IN VARCHAR2);

  -- ---- Propietarios (personas)
  PROCEDURE p_crear_persona(
    p_admin            IN  NUMBER,
    p_tipo_documento   IN  VARCHAR2,
    p_nro_documento    IN  VARCHAR2,
    p_complemento      IN  VARCHAR2,
    p_nombres          IN  VARCHAR2,
    p_apellido_paterno IN  VARCHAR2,
    p_apellido_materno IN  VARCHAR2,
    p_nacionalidad     IN  VARCHAR2,
    p_id_persona       OUT NUMBER);

  PROCEDURE p_actualizar_persona(
    p_admin            IN NUMBER,
    p_id_persona       IN NUMBER,
    p_tipo_documento   IN VARCHAR2,
    p_nro_documento    IN VARCHAR2,
    p_complemento      IN VARCHAR2,
    p_nombres          IN VARCHAR2,
    p_apellido_paterno IN VARCHAR2,
    p_apellido_materno IN VARCHAR2,
    p_nacionalidad     IN VARCHAR2);
END pkg_gestion;
/
SHOW ERRORS

-- ------------------------------------------------------------
-- Cuerpo
-- ------------------------------------------------------------
CREATE OR REPLACE PACKAGE BODY pkg_gestion AS

  -- Comprueba al administrador y marca la sesion de base de datos con su nombre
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

  -- La conexion vuelve al pool: no debe quedar con el nombre del administrador
  PROCEDURE terminar IS
  BEGIN
    pkg_usuarios.p_limpiar_contexto;
  END terminar;

  -- Falla si, descontando a p_id_usuario, no queda ningun ADMIN activo.
  -- Bloquea a los ADMIN activos para que dos cambios simultaneos no se salten la regla.
  PROCEDURE exigir_otro_admin(p_id_usuario IN NUMBER) IS
    l_otros PLS_INTEGER := 0;
  BEGIN
    FOR r IN (SELECT id_usuario FROM usuario_app
               WHERE rol = 'ADMIN' AND estado = 'ACTIVO'
                 FOR UPDATE) LOOP
      IF r.id_usuario <> p_id_usuario THEN
        l_otros := l_otros + 1;
      END IF;
    END LOOP;
    IF l_otros = 0 THEN
      RAISE_APPLICATION_ERROR(-20016,
        'Debe quedar al menos un administrador activo: no se puede quitar el rol ni desactivar al ultimo');
    END IF;
  END exigir_otro_admin;

  -- Normaliza y valida los datos de una persona (valores NULL si vienen vacios)
  PROCEDURE normalizar_persona(
    p_tipo   IN     VARCHAR2,
    p_nro    IN OUT VARCHAR2,
    p_compl  IN OUT VARCHAR2,
    p_nom    IN OUT VARCHAR2,
    p_ap_pat IN OUT VARCHAR2,
    p_ap_mat IN OUT VARCHAR2,
    p_nac    IN OUT VARCHAR2) IS
    c_nombre CONSTANT VARCHAR2(60) := '^[[:alpha:]][[:alpha:] .''-]*$';
  BEGIN
    IF p_tipo IS NULL OR p_tipo NOT IN ('CI', 'PASAPORTE') THEN
      RAISE_APPLICATION_ERROR(-20018, 'El tipo de documento debe ser CI o PASAPORTE');
    END IF;
    p_nro    := UPPER(TRIM(p_nro));
    p_compl  := UPPER(TRIM(p_compl));
    p_nom    := REGEXP_REPLACE(TRIM(p_nom), ' +', ' ');
    p_ap_pat := REGEXP_REPLACE(TRIM(p_ap_pat), ' +', ' ');
    p_ap_mat := REGEXP_REPLACE(TRIM(p_ap_mat), ' +', ' ');
    p_nac    := UPPER(REGEXP_REPLACE(TRIM(p_nac), ' +', ' '));

    IF p_tipo = 'CI' AND (p_nro IS NULL OR NOT REGEXP_LIKE(p_nro, '^[0-9]{5,10}$')) THEN
      RAISE_APPLICATION_ERROR(-20018, 'El numero de CI debe tener entre 5 y 10 digitos');
    ELSIF p_tipo = 'PASAPORTE' AND (p_nro IS NULL OR NOT REGEXP_LIKE(p_nro, '^[A-Z0-9]{5,20}$')) THEN
      RAISE_APPLICATION_ERROR(-20018, 'El numero de pasaporte debe tener entre 5 y 20 letras o numeros');
    END IF;
    IF p_compl IS NOT NULL THEN
      IF p_tipo <> 'CI' THEN
        RAISE_APPLICATION_ERROR(-20018, 'El complemento solo corresponde a la CI');
      ELSIF NOT REGEXP_LIKE(p_compl, '^[A-Z0-9]{1,5}$') THEN
        RAISE_APPLICATION_ERROR(-20018, 'El complemento debe tener de 1 a 5 letras o numeros');
      END IF;
    END IF;
    IF p_nom IS NULL OR LENGTH(p_nom) > 100 OR NOT REGEXP_LIKE(p_nom, c_nombre) THEN
      RAISE_APPLICATION_ERROR(-20018, 'Los nombres son obligatorios (solo letras, hasta 100 caracteres)');
    END IF;
    IF p_ap_pat IS NULL AND p_ap_mat IS NULL THEN
      RAISE_APPLICATION_ERROR(-20018, 'Ingrese al menos un apellido');
    END IF;
    IF (p_ap_pat IS NOT NULL AND (LENGTH(p_ap_pat) > 60 OR NOT REGEXP_LIKE(p_ap_pat, c_nombre)))
       OR (p_ap_mat IS NOT NULL AND (LENGTH(p_ap_mat) > 60 OR NOT REGEXP_LIKE(p_ap_mat, c_nombre))) THEN
      RAISE_APPLICATION_ERROR(-20018, 'Los apellidos solo pueden tener letras (hasta 60 caracteres)');
    END IF;
    IF p_nac IS NULL OR LENGTH(p_nac) > 50 OR NOT REGEXP_LIKE(p_nac, c_nombre) THEN
      RAISE_APPLICATION_ERROR(-20018, 'La nacionalidad es obligatoria (solo letras, hasta 50 caracteres)');
    END IF;
  END normalizar_persona;

  -- ----------------------------------------------------------
  -- Usuarios
  -- ----------------------------------------------------------
  PROCEDURE p_crear_usuario(
    p_admin       IN  NUMBER,
    p_username    IN  VARCHAR2,
    p_clave       IN  VARCHAR2,
    p_rol         IN  VARCHAR2,
    p_id_persona  IN  NUMBER,
    p_id_estacion IN  NUMBER,
    p_id_usuario  OUT NUMBER) IS
  BEGIN
    iniciar(p_admin);
    pkg_usuarios.p_crear_usuario(p_username, p_clave, p_rol, p_id_persona,
                                 CASE WHEN p_rol = 'OPERADOR' THEN p_id_estacion END, p_id_usuario);
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_crear_usuario;

  PROCEDURE p_actualizar_usuario(
    p_admin       IN NUMBER,
    p_id_usuario  IN NUMBER,
    p_rol         IN VARCHAR2,
    p_id_persona  IN NUMBER,
    p_id_estacion IN NUMBER) IS
    l_rol    usuario_app.rol%TYPE;
    l_estado usuario_app.estado%TYPE;
  BEGIN
    iniciar(p_admin);
    BEGIN
      SELECT rol, estado INTO l_rol, l_estado FROM usuario_app
       WHERE id_usuario = p_id_usuario FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20015, 'Usuario inexistente: ' || p_id_usuario);
    END;
    IF l_rol = 'ADMIN' AND l_estado = 'ACTIVO' AND NVL(p_rol, '?') <> 'ADMIN' THEN
      exigir_otro_admin(p_id_usuario);
    END IF;
    -- La estacion solo aplica al operador
    pkg_usuarios.p_actualizar_usuario(p_id_usuario, p_rol, p_id_persona,
                                      CASE WHEN p_rol = 'OPERADOR' THEN p_id_estacion END);
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_actualizar_usuario;

  PROCEDURE p_cambiar_estado(
    p_admin       IN NUMBER,
    p_id_usuario  IN NUMBER,
    p_accion      IN VARCHAR2) IS
    l_rol    usuario_app.rol%TYPE;
    l_estado usuario_app.estado%TYPE;
  BEGIN
    iniciar(p_admin);
    BEGIN
      SELECT rol, estado INTO l_rol, l_estado FROM usuario_app
       WHERE id_usuario = p_id_usuario FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20015, 'Usuario inexistente: ' || p_id_usuario);
    END;

    IF p_accion = 'ACTIVAR' THEN
      IF l_estado <> 'INACTIVO' THEN
        RAISE_APPLICATION_ERROR(-20018, 'Solo se puede activar una cuenta inactiva (esta ' || l_estado || ')');
      END IF;
      pkg_usuarios.p_cambiar_estado(p_id_usuario, 'ACTIVO');
    ELSIF p_accion = 'DESBLOQUEAR' THEN
      IF l_estado <> 'BLOQUEADO' THEN
        RAISE_APPLICATION_ERROR(-20018, 'Solo se puede desbloquear una cuenta bloqueada (esta ' || l_estado || ')');
      END IF;
      pkg_usuarios.p_desbloquear(p_id_usuario);
    ELSIF p_accion = 'DESACTIVAR' THEN
      IF l_estado = 'INACTIVO' THEN
        RAISE_APPLICATION_ERROR(-20018, 'La cuenta ya esta inactiva');
      END IF;
      IF l_rol = 'ADMIN' AND l_estado = 'ACTIVO' THEN
        exigir_otro_admin(p_id_usuario);
      END IF;
      pkg_usuarios.p_cambiar_estado(p_id_usuario, 'INACTIVO');
    ELSE
      RAISE_APPLICATION_ERROR(-20018, 'Accion no valida: ' || NVL(p_accion, 'NULL'));
    END IF;
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_cambiar_estado;

  PROCEDURE p_restablecer_clave(
    p_admin       IN NUMBER,
    p_id_usuario  IN NUMBER,
    p_clave_nueva IN VARCHAR2) IS
  BEGIN
    iniciar(p_admin);
    pkg_usuarios.p_restablecer_clave(p_id_usuario, p_clave_nueva);
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_restablecer_clave;

  -- ----------------------------------------------------------
  -- Propietarios (personas)
  -- ----------------------------------------------------------
  PROCEDURE p_crear_persona(
    p_admin            IN  NUMBER,
    p_tipo_documento   IN  VARCHAR2,
    p_nro_documento    IN  VARCHAR2,
    p_complemento      IN  VARCHAR2,
    p_nombres          IN  VARCHAR2,
    p_apellido_paterno IN  VARCHAR2,
    p_apellido_materno IN  VARCHAR2,
    p_nacionalidad     IN  VARCHAR2,
    p_id_persona       OUT NUMBER) IS
    l_nro   persona.nro_documento%TYPE   := p_nro_documento;
    l_compl persona.complemento%TYPE     := p_complemento;
    l_nom   persona.nombres%TYPE         := p_nombres;
    l_pat   persona.apellido_paterno%TYPE := p_apellido_paterno;
    l_mat   persona.apellido_materno%TYPE := p_apellido_materno;
    l_nac   persona.nacionalidad%TYPE    := p_nacionalidad;
  BEGIN
    iniciar(p_admin);
    normalizar_persona(p_tipo_documento, l_nro, l_compl, l_nom, l_pat, l_mat, l_nac);
    BEGIN
      INSERT INTO persona (tipo_documento, nro_documento, complemento, nombres,
                           apellido_paterno, apellido_materno, nacionalidad, fecha_registro)
        VALUES (p_tipo_documento, l_nro, l_compl, l_nom, l_pat, l_mat, l_nac, TRUNC(SYSDATE))
        RETURNING id_persona INTO p_id_persona;
    EXCEPTION
      WHEN DUP_VAL_ON_INDEX THEN
        RAISE_APPLICATION_ERROR(-20017, 'Ya existe una persona con el documento '
          || p_tipo_documento || ' ' || l_nro || CASE WHEN l_compl IS NOT NULL THEN '-' || l_compl END);
    END;
    -- El trigger de persona solo copia cambios y bajas: el alta se registra aqui
    INSERT INTO bitacora_operacion (tabla, operacion, id_registro, datos_anteriores, datos_nuevos,
                                    usuario_bd, usuario_app, equipo, ip, modulo)
    VALUES ('PERSONA', 'INSERT', TO_CHAR(p_id_persona), NULL,
      JSON_OBJECT('tipo_documento' VALUE p_tipo_documento, 'nro_documento' VALUE l_nro,
                  'complemento' VALUE l_compl, 'nombres' VALUE l_nom,
                  'apellido_paterno' VALUE l_pat, 'apellido_materno' VALUE l_mat,
                  'nacionalidad' VALUE l_nac),
      SYS_CONTEXT('USERENV', 'SESSION_USER'), SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER'),
      SYS_CONTEXT('USERENV', 'HOST'), SYS_CONTEXT('USERENV', 'IP_ADDRESS'), SYS_CONTEXT('USERENV', 'MODULE'));
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_crear_persona;

  PROCEDURE p_actualizar_persona(
    p_admin            IN NUMBER,
    p_id_persona       IN NUMBER,
    p_tipo_documento   IN VARCHAR2,
    p_nro_documento    IN VARCHAR2,
    p_complemento      IN VARCHAR2,
    p_nombres          IN VARCHAR2,
    p_apellido_paterno IN VARCHAR2,
    p_apellido_materno IN VARCHAR2,
    p_nacionalidad     IN VARCHAR2) IS
    l_nro   persona.nro_documento%TYPE   := p_nro_documento;
    l_compl persona.complemento%TYPE     := p_complemento;
    l_nom   persona.nombres%TYPE         := p_nombres;
    l_pat   persona.apellido_paterno%TYPE := p_apellido_paterno;
    l_mat   persona.apellido_materno%TYPE := p_apellido_materno;
    l_nac   persona.nacionalidad%TYPE    := p_nacionalidad;
    l_id    persona.id_persona%TYPE;
  BEGIN
    iniciar(p_admin);
    BEGIN
      SELECT id_persona INTO l_id FROM persona WHERE id_persona = p_id_persona FOR UPDATE;
    EXCEPTION
      WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20018, 'Persona inexistente: ' || p_id_persona);
    END;
    normalizar_persona(p_tipo_documento, l_nro, l_compl, l_nom, l_pat, l_mat, l_nac);
    BEGIN
      UPDATE persona
         SET tipo_documento   = p_tipo_documento,
             nro_documento    = l_nro,
             complemento      = l_compl,
             nombres          = l_nom,
             apellido_paterno = l_pat,
             apellido_materno = l_mat,
             nacionalidad     = l_nac
       WHERE id_persona = p_id_persona;
    EXCEPTION
      WHEN DUP_VAL_ON_INDEX THEN
        RAISE_APPLICATION_ERROR(-20017, 'Ya existe otra persona con el documento '
          || p_tipo_documento || ' ' || l_nro || CASE WHEN l_compl IS NOT NULL THEN '-' || l_compl END);
    END;
    terminar;
  EXCEPTION
    WHEN OTHERS THEN
      terminar;
      RAISE;
  END p_actualizar_persona;

END pkg_gestion;
/
SHOW ERRORS

-- ------------------------------------------------------------
-- Permisos: rol_app lee las cuatro vistas y ejecuta pkg_gestion.
-- (Las vistas V_ nuevas tambien las cubre 12_seguridad.sh al re-ejecutarse.)
-- ------------------------------------------------------------
GRANT SELECT ON v_gestion_usuarios    TO rol_app;
GRANT SELECT ON v_gestion_personas    TO rol_app;
GRANT SELECT ON v_gestion_titularidad TO rol_app;
GRANT SELECT ON v_gestion_estaciones  TO rol_app;
GRANT EXECUTE ON pkg_gestion          TO rol_app;

-- ------------------------------------------------------------
-- Verificacion (SAVEPOINT, se deshace). Todo pasa por pkg_gestion, que no
-- confirma: al terminar se hace ROLLBACK a sp_14.
-- ------------------------------------------------------------
DECLARE
  l_n      NUMBER;
  l_admin  NUMBER;
  l_otro   NUMBER;
  l_oper   NUMBER;
  l_est    NUMBER;
  l_per    NUMBER;
  l_per2   NUMBER;
  l_ident  VARCHAR2(64);

  PROCEDURE chequear(p_nombre IN VARCHAR2, p_ok IN BOOLEAN) IS
  BEGIN
    IF p_ok THEN
      DBMS_OUTPUT.PUT_LINE('OK    ' || p_nombre);
    ELSE
      RAISE_APPLICATION_ERROR(-20999, '14_pkg_gestion: FALLO ' || p_nombre);
    END IF;
  END chequear;

  PROCEDURE espera(p_nombre IN VARCHAR2, p_codigo IN NUMBER, p_sqlcode IN NUMBER) IS
  BEGIN
    chequear(p_nombre || ' (' || p_codigo || ')', p_sqlcode = p_codigo);
  END espera;
BEGIN
  SELECT COUNT(*) INTO l_n FROM all_objects
   WHERE owner = 'COMBUSTIBLE' AND object_name = 'PKG_GESTION' AND status = 'VALID';
  chequear('pkg_gestion (especificacion y cuerpo) VALID', l_n = 2);

  SELECT COUNT(*) INTO l_n FROM all_objects
   WHERE owner = 'COMBUSTIBLE' AND object_name IN
     ('V_GESTION_USUARIOS', 'V_GESTION_PERSONAS', 'V_GESTION_TITULARIDAD', 'V_GESTION_ESTACIONES')
     AND status = 'VALID';
  chequear('las 4 vistas de gestion VALID', l_n = 4);

  SELECT COUNT(*) INTO l_n FROM dba_tab_privs
   WHERE grantee = 'ROL_APP' AND owner = 'COMBUSTIBLE'
     AND ((table_name = 'PKG_GESTION' AND privilege = 'EXECUTE')
          OR (table_name LIKE 'V\_GESTION\_%' ESCAPE '\' AND privilege = 'SELECT'));
  chequear('rol_app: EXECUTE pkg_gestion y SELECT en las 4 vistas', l_n = 5);

  -- Las vistas no exponen credenciales
  SELECT COUNT(*) INTO l_n FROM all_tab_columns
   WHERE owner = 'COMBUSTIBLE' AND table_name = 'V_GESTION_USUARIOS'
     AND column_name IN ('PASSWORD_HASH', 'SAL');
  chequear('v_gestion_usuarios no expone hash ni sal', l_n = 0);

  SAVEPOINT sp_14;
  SELECT MIN(id_estacion) INTO l_est FROM estacion;
  chequear('hay al menos una estacion para la prueba', l_est IS NOT NULL);

  -- Administrador de prueba (unico ADMIN activo mientras dura la prueba: se desactivan los demas
  -- dentro del savepoint) y administrador no valido
  UPDATE usuario_app SET estado = 'INACTIVO' WHERE rol = 'ADMIN' AND estado = 'ACTIVO';
  pkg_usuarios.p_crear_usuario('tst_gadmin', 'Prueba_2026x', 'ADMIN', p_id_usuario => l_admin);
  pkg_usuarios.p_crear_usuario('tst_gfisc', 'Prueba_2026x', 'FISCALIZADOR', p_id_usuario => l_otro);

  BEGIN pkg_gestion.p_crear_usuario(l_otro, 'tst_gx', 'Prueba_2026x', 'ANALISTA', NULL, NULL, l_n);
        chequear('rechaza a quien no es ADMIN', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza a quien no es ADMIN', -20019, SQLCODE); END;

  -- Alta, operador sin estacion y duplicado
  pkg_gestion.p_crear_usuario(l_admin, 'TST_Gnuevo', 'Prueba_2026x', 'ANALISTA', NULL, NULL, l_n);
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE username = 'tst_gnuevo' AND rol = 'ANALISTA';
  chequear('alta de usuario', l_n = 1);
  BEGIN pkg_gestion.p_crear_usuario(l_admin, 'tst_gop', 'Prueba_2026x', 'OPERADOR', NULL, NULL, l_n);
        chequear('rechaza operador sin estacion', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza operador sin estacion', -20015, SQLCODE); END;
  BEGIN pkg_gestion.p_crear_usuario(l_admin, 'tst_gnuevo', 'Prueba_2026x', 'ANALISTA', NULL, NULL, l_n);
        chequear('rechaza usuario duplicado', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza usuario duplicado', -20015, SQLCODE); END;
  BEGIN pkg_gestion.p_crear_usuario(l_admin, 'tst_gdebil', 'corta1', 'ANALISTA', NULL, NULL, l_n);
        chequear('rechaza clave debil', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza clave debil', -20014, SQLCODE); END;
  pkg_gestion.p_crear_usuario(l_admin, 'tst_goper', 'Prueba_2026x', 'OPERADOR', NULL, l_est, l_oper);
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE id_usuario = l_oper AND id_estacion = l_est;
  chequear('operador con estacion', l_n = 1);
  -- La estacion se descarta si el rol no es OPERADOR
  pkg_gestion.p_actualizar_usuario(l_admin, l_oper, 'ANALISTA', NULL, l_est);
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE id_usuario = l_oper AND rol = 'ANALISTA' AND id_estacion IS NULL;
  chequear('al dejar de ser operador se quita la estacion', l_n = 1);

  -- Auditoria: queda el administrador que actuo, y el contexto se limpia
  SELECT COUNT(*) INTO l_n FROM bitacora_operacion
   WHERE tabla = 'USUARIO_APP' AND usuario_app = 'tst_gadmin' AND modulo = 'APP_COMBUSTIBLE';
  chequear('la bitacora registra al administrador que hizo el cambio', l_n >= 2);
  l_ident := SYS_CONTEXT('USERENV', 'CLIENT_IDENTIFIER');
  chequear('el contexto de auditoria se limpia al terminar', l_ident IS NULL);

  -- Estados
  pkg_gestion.p_cambiar_estado(l_admin, l_oper, 'DESACTIVAR');
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE id_usuario = l_oper AND estado = 'INACTIVO';
  chequear('desactivar', l_n = 1);
  BEGIN pkg_gestion.p_cambiar_estado(l_admin, l_oper, 'DESBLOQUEAR');
        chequear('no se desbloquea una cuenta inactiva', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('no se desbloquea una cuenta inactiva', -20018, SQLCODE); END;
  pkg_gestion.p_cambiar_estado(l_admin, l_oper, 'ACTIVAR');
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE id_usuario = l_oper AND estado = 'ACTIVO';
  chequear('activar', l_n = 1);
  UPDATE usuario_app SET estado = 'BLOQUEADO', intentos_fallidos = 5 WHERE id_usuario = l_oper;
  pkg_gestion.p_cambiar_estado(l_admin, l_oper, 'DESBLOQUEAR');
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE id_usuario = l_oper AND estado = 'ACTIVO' AND intentos_fallidos = 0;
  chequear('desbloquear', l_n = 1);
  BEGIN pkg_gestion.p_cambiar_estado(l_admin, l_oper, 'BORRAR');
        chequear('rechaza una accion desconocida', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza una accion desconocida', -20018, SQLCODE); END;

  -- Restablecer clave
  pkg_gestion.p_restablecer_clave(l_admin, l_oper, 'Otra_Clave_2027');
  BEGIN pkg_gestion.p_restablecer_clave(l_admin, l_oper, 'corta');
        chequear('restablecer exige la politica de clave', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('restablecer exige la politica de clave', -20014, SQLCODE); END;

  -- Ultimo administrador activo
  BEGIN pkg_gestion.p_cambiar_estado(l_admin, l_admin, 'DESACTIVAR');
        chequear('no se desactiva al ultimo administrador', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('no se desactiva al ultimo administrador', -20016, SQLCODE); END;
  BEGIN pkg_gestion.p_actualizar_usuario(l_admin, l_admin, 'ANALISTA', NULL, NULL);
        chequear('no se le quita el rol al ultimo administrador', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('no se le quita el rol al ultimo administrador', -20016, SQLCODE); END;
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE id_usuario = l_admin AND rol = 'ADMIN' AND estado = 'ACTIVO';
  chequear('el ultimo administrador sigue ADMIN y ACTIVO', l_n = 1);
  pkg_gestion.p_actualizar_usuario(l_admin, l_oper, 'ADMIN', NULL, NULL);
  pkg_gestion.p_cambiar_estado(l_admin, l_admin, 'DESACTIVAR');   -- ya hay otro administrador activo
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE id_usuario = l_admin AND estado = 'INACTIVO';
  chequear('con otro administrador activo si se puede desactivar', l_n = 1);

  -- Propietarios
  pkg_gestion.p_crear_persona(l_oper, 'CI', '9990001', '1a', 'Elena Maria', 'Rojas', 'Lima', 'Boliviana', l_per);
  SELECT COUNT(*) INTO l_n FROM persona
   WHERE id_persona = l_per AND complemento = '1A' AND nacionalidad = 'BOLIVIANA' AND nro_documento = '9990001';
  chequear('alta de persona sin vehiculo (complemento y nacionalidad normalizados)', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM bitacora_operacion
   WHERE tabla = 'PERSONA' AND operacion = 'INSERT' AND id_registro = TO_CHAR(l_per) AND usuario_app = 'tst_goper';
  chequear('el alta de persona queda en la bitacora con el administrador', l_n = 1);
  BEGIN pkg_gestion.p_crear_persona(l_oper, 'CI', '9990001', '1A', 'Otra', 'Persona', NULL, 'Boliviana', l_per2);
        chequear('rechaza documento duplicado', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza documento duplicado', -20017, SQLCODE); END;
  pkg_gestion.p_crear_persona(l_oper, 'CI', '9990001', NULL, 'Sin Complemento', 'Perez', NULL, 'Boliviana', l_per2);
  BEGIN pkg_gestion.p_crear_persona(l_oper, 'CI', '9990001', NULL, 'Duplicada', 'Perez', NULL, 'Boliviana', l_n);
        chequear('rechaza duplicado sin complemento', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza duplicado sin complemento', -20017, SQLCODE); END;
  BEGIN pkg_gestion.p_actualizar_persona(l_oper, l_per2, 'CI', '9990001', '1A', 'Sin Complemento', 'Perez', NULL, 'Boliviana');
        chequear('editar a un documento ya usado se rechaza', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('editar a un documento ya usado se rechaza', -20017, SQLCODE); END;
  BEGIN pkg_gestion.p_crear_persona(l_oper, 'DNI', '9990002', NULL, 'Ana', 'Perez', NULL, 'Boliviana', l_n);
        chequear('rechaza tipo de documento invalido', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('rechaza tipo de documento invalido', -20018, SQLCODE); END;
  BEGIN pkg_gestion.p_crear_persona(l_oper, 'PASAPORTE', 'AB123456', 'X', 'Ana', 'Perez', NULL, 'Peruana', l_n);
        chequear('el complemento no aplica al pasaporte', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('el complemento no aplica al pasaporte', -20018, SQLCODE); END;
  BEGIN pkg_gestion.p_crear_persona(l_oper, 'CI', '9990003', NULL, 'Ana', NULL, NULL, 'Boliviana', l_n);
        chequear('exige al menos un apellido', FALSE);
  EXCEPTION WHEN OTHERS THEN espera('exige al menos un apellido', -20018, SQLCODE); END;
  pkg_gestion.p_actualizar_persona(l_oper, l_per, 'CI', '9990001', '1A', 'Elena', 'Rojas', 'Lima', 'Boliviana');
  SELECT COUNT(*) INTO l_n FROM persona WHERE id_persona = l_per AND nombres = 'Elena';
  chequear('editar persona', l_n = 1);
  SELECT COUNT(*) INTO l_n FROM bitacora_operacion
   WHERE tabla = 'PERSONA' AND operacion = 'UPDATE' AND id_registro = TO_CHAR(l_per) AND usuario_app = 'tst_goper';
  chequear('la edicion de persona queda en la bitacora con el administrador', l_n = 1);

  ROLLBACK TO sp_14;
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE username LIKE 'tst\_g%' ESCAPE '\';
  chequear('no quedaron usuarios de prueba', l_n = 0);
  SELECT COUNT(*) INTO l_n FROM persona WHERE nro_documento = '9990001';
  chequear('no quedaron personas de prueba', l_n = 0);
  SELECT COUNT(*) INTO l_n FROM usuario_app WHERE rol = 'ADMIN' AND estado = 'ACTIVO';
  chequear('los administradores originales siguen activos', l_n >= 1);

  DBMS_OUTPUT.PUT_LINE('OK    pkg_gestion configurado');
END;
/
EXIT
