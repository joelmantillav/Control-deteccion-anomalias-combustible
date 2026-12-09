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

// Ejecuta un bloque PL/SQL y devuelve los parametros OUT (outBinds)
async function ejecutar(sql, binds = {}) {
  const conexion = await pool.getConnection();
  try {
    const resultado = await conexion.execute(sql, binds);
    return resultado.outBinds;
  } finally {
    await conexion.close();
  }
}

async function cerrar() {
  if (pool) {
    await pool.close(10);
  }
}

module.exports = { iniciar, consultar, ejecutar, cerrar, oracledb };
