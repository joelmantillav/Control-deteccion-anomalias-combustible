// Persistencia: pool de conexiones a Oracle (node-oracledb en modo thin,
// sin Instant Client). La cuenta u_app lee vistas y ejecuta paquetes; nunca toca tablas.
//
// Acceso por fila: la base filtra las operaciones, alertas y ventas segun el usuario de la
// aplicacion (un OPERADOR solo ve su estacion) y, sin usuario fijado, u_app no ve ninguna fila.
// Por eso cada consulta fija primero en su conexion el usuario del pedido en curso
// (pkg_sesion.p_iniciar, que tambien deja CLIENT_IDENTIFIER para la auditoria) y lo limpia
// antes de devolverla al pool (pkg_sesion.p_terminar).
const { AsyncLocalStorage } = require('async_hooks');
const oracledb = require('oracledb');
const config = require('./config');

oracledb.outFormat = oracledb.OUT_FORMAT_OBJECT;

let pool;
const pedido = new AsyncLocalStorage();

// Crea el pool y prueba una conexion real: el driver crea el pool sin conectarse, y sin esta
// prueba la app quedaria escuchando aunque la cuenta u_app aun no exista (mientras se crea la base)
async function iniciar() {
  const nuevo = await oracledb.createPool(config.db);
  try {
    const conexion = await nuevo.getConnection();
    await conexion.close();
  } catch (err) {
    await nuevo.close(0).catch(() => {});
    throw err;
  }
  pool = nuevo;
}

// Middleware: todo lo que haga el resto del pedido corre con el id del usuario de la sesion
function usuarioDelPedido(req, res, next) {
  pedido.run({ idUsuario: req.usuario ? req.usuario.id : null }, next);
}

// Pide una conexion al pool. Si Oracle se reinicio, el pool puede entregar una vez el error de un
// intento de conexion hecho en segundo plano mientras la base abria: pedirla de nuevo no tiene
// efectos (aun no se ejecuto nada), asi que se reintenta una sola vez.
async function pedirConexion() {
  try {
    return await pool.getConnection();
  } catch (err) {
    await new Promise((r) => setTimeout(r, 1000));
    return pool.getConnection();
  }
}

// Toma una conexion con el usuario del pedido fijado y la devuelve limpia al pool
async function conConexion(trabajo) {
  const idUsuario = pedido.getStore()?.idUsuario ?? null;
  const conexion = await pedirConexion();
  try {
    if (idUsuario !== null) {
      await conexion.execute('BEGIN combustible.pkg_sesion.p_iniciar(:id); END;', { id: idUsuario });
    } else {
      await conexion.execute('BEGIN combustible.pkg_sesion.p_terminar; END;');
    }
    return await trabajo(conexion);
  } finally {
    try {
      if (idUsuario !== null) await conexion.execute('BEGIN combustible.pkg_sesion.p_terminar; END;');
    } finally {
      await conexion.close();
    }
  }
}

function consultar(sql, binds = {}) {
  return conConexion(async (conexion) => (await conexion.execute(sql, binds)).rows);
}

// Ejecuta un bloque PL/SQL y devuelve los parametros OUT (outBinds).
// Los paquetes no confirman: con { confirmar: true } se hace COMMIT solo si el bloque termino bien;
// si falla, la conexion vuelve al pool y Oracle deshace lo pendiente.
function ejecutar(sql, binds = {}, { confirmar = false } = {}) {
  return conConexion(async (conexion) => (await conexion.execute(sql, binds, { autoCommit: confirmar })).outBinds);
}

// COLUMNA_UNO -> columnaUno (las filas de Oracle llegan con los nombres en mayusculas)
const camel = (clave) => clave.toLowerCase().replace(/_([a-z0-9])/g, (_, c) => c.toUpperCase());
const aCamel = (fila) => Object.fromEntries(Object.entries(fila).map(([k, v]) => [camel(k), v]));

async function cerrar() {
  if (pool) {
    await pool.close(10);
  }
}

module.exports = { iniciar, consultar, ejecutar, aCamel, cerrar, oracledb, usuarioDelPedido };
