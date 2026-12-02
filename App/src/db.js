// Persistencia: pool de conexiones a Oracle (node-oracledb en modo thin,
// sin Instant Client). La cuenta u_app solo puede leer vistas.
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

async function cerrar() {
  if (pool) {
    await pool.close(10);
  }
}

module.exports = { iniciar, consultar, cerrar };
