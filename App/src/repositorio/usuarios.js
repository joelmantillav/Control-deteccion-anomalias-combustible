// Lectura: vistas v_gestion_* (sin credenciales). Escritura: solo pkg_gestion, que comprueba al
// administrador, fija el contexto de auditoria y aplica la regla del ultimo administrador.
const db = require('../db');

const { oracledb } = db;
const SALIDA_NUM = { dir: oracledb.BIND_OUT, type: oracledb.NUMBER };

// Texto para LIKE sin que el usuario pueda poner comodines
const patron = (q) => `%${q.toLowerCase().replace(/[\\%_]/g, '\\$&')}%`;

function condiciones({ q, rol, estado }) {
  const where = [];
  const binds = {};
  if (q) {
    where.push("LOWER(username) LIKE :q ESCAPE '\\'");
    binds.q = patron(q);
  }
  if (rol) {
    where.push('rol = :rol');
    binds.rol = rol;
  }
  if (estado) {
    where.push('estado = :estado');
    binds.estado = estado;
  }
  return { donde: where.length ? `WHERE ${where.join(' AND ')}` : '', binds };
}

async function contar(filtro) {
  const { donde, binds } = condiciones(filtro);
  const [fila] = await db.consultar(`SELECT COUNT(*) AS total FROM combustible.v_gestion_usuarios ${donde}`, binds);
  return fila.TOTAL;
}

async function listar(filtro, desde, cantidad) {
  const { donde, binds } = condiciones(filtro);
  const filas = await db.consultar(
    `SELECT id_usuario, username, rol, estado, id_estacion, estacion, id_persona, persona, ultimo_acceso
       FROM combustible.v_gestion_usuarios ${donde}
      ORDER BY username
     OFFSET :desde ROWS FETCH NEXT :cantidad ROWS ONLY`,
    { ...binds, desde, cantidad });
  return filas.map(db.aCamel);
}

async function obtener(id) {
  const filas = await db.consultar(
    `SELECT id_usuario, username, rol, estado, id_estacion, estacion, id_persona, persona,
            intentos_fallidos, fecha_creacion, ultimo_acceso
       FROM combustible.v_gestion_usuarios WHERE id_usuario = :id`, { id });
  return filas.length ? db.aCamel(filas[0]) : null;
}

async function estaciones() {
  const filas = await db.consultar(
    'SELECT id_estacion, nombre, municipio FROM combustible.v_gestion_estaciones ORDER BY nombre');
  return filas.map(db.aCamel);
}

async function etiquetaPersona(id) {
  const filas = await db.consultar(
    'SELECT nombre_completo, documento FROM combustible.v_gestion_personas WHERE id_persona = :id', { id });
  return filas.length ? `${filas[0].NOMBRE_COMPLETO} · ${filas[0].DOCUMENTO}` : null;
}

async function buscarPersonas(q) {
  const filas = await db.consultar(
    `SELECT id_persona, nombre_completo, documento
       FROM combustible.v_gestion_personas
      WHERE LOWER(nombre_completo) LIKE :q ESCAPE '\\' OR LOWER(documento) LIKE :q ESCAPE '\\'
      ORDER BY nombre_completo
      FETCH FIRST 8 ROWS ONLY`, { q: patron(q) });
  return filas.map((f) => ({ id: f.ID_PERSONA, texto: `${f.NOMBRE_COMPLETO} · ${f.DOCUMENTO}` }));
}

async function crear(admin, d) {
  const o = await db.ejecutar(
    `BEGIN combustible.pkg_gestion.p_crear_usuario(:admin, :usuario, :clave, :rol, :persona, :estacion, :id); END;`,
    { admin, usuario: d.username, clave: d.clave, rol: d.rol, persona: d.idPersona, estacion: d.idEstacion, id: SALIDA_NUM },
    { confirmar: true });
  return o.id;
}

const actualizar = (admin, id, d) => db.ejecutar(
  `BEGIN combustible.pkg_gestion.p_actualizar_usuario(:admin, :id, :rol, :persona, :estacion); END;`,
  { admin, id, rol: d.rol, persona: d.idPersona, estacion: d.idEstacion }, { confirmar: true });

const cambiarEstado = (admin, id, accion) => db.ejecutar(
  `BEGIN combustible.pkg_gestion.p_cambiar_estado(:admin, :id, :accion); END;`,
  { admin, id, accion }, { confirmar: true });

const restablecerClave = (admin, id, clave) => db.ejecutar(
  `BEGIN combustible.pkg_gestion.p_restablecer_clave(:admin, :id, :clave); END;`,
  { admin, id, clave }, { confirmar: true });

module.exports = {
  contar, listar, obtener, estaciones, etiquetaPersona, buscarPersonas, crear, actualizar, cambiarEstado, restablecerClave,
};
