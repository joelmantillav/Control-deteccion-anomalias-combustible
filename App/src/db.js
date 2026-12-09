// Persistencia: pool de conexiones a Oracle (node-oracledb en modo thin,
// sin Instant Client). La cuenta u_app lee vistas y ejecuta solo pkg_acceso (inicio de sesion).
const oracledb = require('oracledb');
const config = require('./config');

oracledb.outFormat = oracledb.OUT_FORMAT_OBJECT;

let pool;

async function iniciar() {
  pool = await oracledb.createPool(config.db);
}

async function consultar(sql, binds = {}) {
  const conexion = await pool.getConnection();
  try {
    const resultado = await conexion.execute(sql, binds);
    return resultado.rows;
  } finally {
    await conexion.close();
  }
}

// Ejecuta un bloque PL/SQL y devuelve los parametros OUT (outBinds).
// Los paquetes no confirman: con { confirmar: true } se hace COMMIT solo si el bloque termino bien;
// si falla, la conexion vuelve al pool y Oracle deshace lo pendiente.
async function ejecutar(sql, binds = {}, { confirmar = false } = {}) {
  const conexion = await pool.getConnection();
  try {
    const resultado = await conexion.execute(sql, binds, { autoCommit: confirmar });
    return resultado.outBinds;
  } finally {
    await conexion.close();
  }
}

// COLUMNA_UNO -> columnaUno (las filas de Oracle llegan con los nombres en mayusculas)
const camel = (clave) => clave.toLowerCase().replace(/_([a-z0-9])/g, (_, c) => c.toUpperCase());
const aCamel = (fila) => Object.fromEntries(Object.entries(fila).map(([k, v]) => [camel(k), v]));

async function cerrar() {
  if (pool) {
    await pool.close(10);
  }
}

module.exports = { iniciar, consultar, ejecutar, aCamel, cerrar, oracledb };
