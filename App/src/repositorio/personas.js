const db = require('../db');

const { oracledb } = db;
const patron = (q) => `%${q.toLowerCase().replace(/[\\%_]/g, '\\$&')}%`;

function condiciones(q) {
  if (!q) return { donde: '', binds: {} };
  // Por nombre completo, o por documento (con o sin el tipo: "CI 123", "123", "123-1A")
  return {
    donde: `WHERE LOWER(nombre_completo) LIKE :q ESCAPE '\\' OR LOWER(documento) LIKE :q ESCAPE '\\'`,
    binds: { q: patron(q) },
  };
}

async function contar(q) {
  const { donde, binds } = condiciones(q);
  const [fila] = await db.consultar(`SELECT COUNT(*) AS total FROM combustible.v_gestion_personas ${donde}`, binds);
  return fila.TOTAL;
}

async function listar(q, desde, cantidad) {
  const { donde, binds } = condiciones(q);
  const filas = await db.consultar(
    `SELECT id_persona, documento, nombre_completo, nacionalidad, vehiculos_vigentes
       FROM combustible.v_gestion_personas ${donde}
      ORDER BY nombre_completo, id_persona
     OFFSET :desde ROWS FETCH NEXT :cantidad ROWS ONLY`,
    { ...binds, desde, cantidad });
  return filas.map(db.aCamel);
}

async function obtener(id) {
  const filas = await db.consultar(
    `SELECT id_persona, tipo_documento, nro_documento, complemento, documento, nombres, apellido_paterno,
            apellido_materno, nacionalidad, fecha_registro
       FROM combustible.v_gestion_personas WHERE id_persona = :id`, { id });
  return filas.length ? db.aCamel(filas[0]) : null;
}

// Vigente primero; luego del mas reciente al mas antiguo
async function titularidad(idPersona) {
  const filas = await db.consultar(
    `SELECT id_ruat, id_vehiculo, placa, pais_placa, clase, servicio, fecha_alta, fecha_baja, estado
       FROM combustible.v_gestion_titularidad
      WHERE id_persona = :id
      ORDER BY CASE estado WHEN 'VIGENTE' THEN 0 ELSE 1 END, fecha_alta DESC, id_ruat DESC`,
    { id: idPersona });
  return filas.map(db.aCamel);
}

async function crear(admin, d) {
  const o = await db.ejecutar(
    `BEGIN combustible.pkg_gestion.p_crear_persona(:admin, :tipo, :nro, :compl, :nom, :pat, :mat, :nac, :id); END;`,
    { admin, ...enlaces(d), id: { dir: oracledb.BIND_OUT, type: oracledb.NUMBER } }, { confirmar: true });
  return o.id;
}

const actualizar = (admin, id, d) => db.ejecutar(
  `BEGIN combustible.pkg_gestion.p_actualizar_persona(:admin, :id, :tipo, :nro, :compl, :nom, :pat, :mat, :nac); END;`,
  { admin, id, ...enlaces(d) }, { confirmar: true });

const enlaces = (d) => ({
  tipo: d.tipoDocumento, nro: d.nroDocumento, compl: d.complemento,
  nom: d.nombres, pat: d.apellidoPaterno, mat: d.apellidoMaterno, nac: d.nacionalidad,
});

module.exports = { contar, listar, obtener, titularidad, crear, actualizar };
