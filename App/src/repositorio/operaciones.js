// Operaciones de abastecimiento. Las escrituras pasan solo por pkg_abastecimiento (Oracle decide
// precios, alertas y estado); las lecturas salen de vistas, siempre con parametros enlazados.
const db = require('../db');

const { oracledb } = db;
const SALIDAS = {
  idTransaccion: { dir: oracledb.BIND_OUT, type: oracledb.NUMBER },
  ticket: { dir: oracledb.BIND_OUT, type: oracledb.NUMBER },
  estado: { dir: oracledb.BIND_OUT, type: oracledb.STRING, maxSize: 10 },
  repetida: { dir: oracledb.BIND_OUT, type: oracledb.STRING, maxSize: 1 },
};

async function surtidoresActivos(idEstacion) {
  const filas = await db.consultar(
    `SELECT id_surtidor, codigo FROM combustible.v_catalogo_surtidor
      WHERE id_estacion = :idEstacion AND estado = 'ACTIVO' ORDER BY codigo`, { idEstacion });
  return filas.map(db.aCamel);
}

async function combustibles(idEstacion) {
  const filas = await db.consultar(
    `SELECT id_combustible, combustible, unidad FROM combustible.v_catalogo_combustible_estacion
      WHERE id_estacion = :idEstacion ORDER BY combustible`, { idEstacion });
  return filas.map(db.aCamel);
}

function resultado(o) {
  return { idTransaccion: o.idTransaccion, ticket: o.ticket, estado: o.estado, repetida: o.repetida === 'S' };
}

// Registra y confirma en una sola transaccion: si Oracle lanza un error no se guarda nada.
async function registrarCarga(usuario, d) {
  const o = await db.ejecutar(
    `BEGIN combustible.pkg_abastecimiento.p_registrar_carga(:usuario, :token, :surtidor, :placa, :persona,
       :combustible, :cantidad, :huella, :rfid, :idTransaccion, :ticket, :estado, :repetida); END;`,
    {
      usuario, token: d.token, surtidor: d.idSurtidor, placa: d.placa, persona: d.idPersona,
      combustible: d.idCombustible, cantidad: d.cantidad, huella: d.huella, rfid: d.rfid, ...SALIDAS,
    },
    { confirmar: true });
  return resultado(o);
}

async function registrarBidon(usuario, d) {
  const o = await db.ejecutar(
    `BEGIN combustible.pkg_abastecimiento.p_registrar_bidon(:usuario, :token, :surtidor, :persona,
       :combustible, :cantidad, :recipientes, :motivo, :huella, :idTransaccion, :ticket, :estado, :repetida); END;`,
    {
      usuario, token: d.token, surtidor: d.idSurtidor, persona: d.idPersona, combustible: d.idCombustible,
      cantidad: d.cantidad, recipientes: d.nroRecipientes, motivo: d.motivo || null, huella: d.huella, ...SALIDAS,
    },
    { confirmar: true });
  return resultado(o);
}

// Ficha de una operacion por numero de ticket (sin filtrar por estacion: lo decide el servicio)
async function ficha(ticket) {
  const filas = await db.consultar(
    'SELECT * FROM combustible.v_ficha_operacion WHERE nro_ticket = :ticket', { ticket });
  if (!filas.length) return null;
  const alertas = await db.consultar(
    `SELECT codigo_regla, gravedad, bloqueante, descripcion
       FROM combustible.v_alerta_detalle WHERE id_transaccion = :id
      ORDER BY orden_gravedad, codigo_regla`, { id: filas[0].ID_TRANSACCION });
  return { ...db.aCamel(filas[0]), alertas: alertas.map(db.aCamel) };
}

module.exports = { surtidoresActivos, combustibles, registrarCarga, registrarBidon, ficha };
