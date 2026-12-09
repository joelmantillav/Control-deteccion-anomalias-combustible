// Registro y ficha de operaciones de abastecimiento. Aqui se limpian y validan los datos del
// formulario y se aplican los permisos; las reglas de fondo (alertas, precios, estado) son de Oracle.
const crypto = require('crypto');
const repo = require('../repositorio/operaciones');
const usuarios = require('../repositorio/usuarios');
const { intentar, RANGO_OPERACIONES } = require('../errores');

const MODALIDADES = ['VEHICULAR', 'BIDON'];
const TOKEN = /^[0-9a-f]{32}$/;
const PLACA = /^[A-Za-z0-9-]{3,15}$/;
const CANTIDAD = /^\d{1,7}([.,]\d{1,3})?$/;
const entero = (v) => (typeof v === 'string' && /^\d{1,10}$/.test(v) ? Number(v) : null);
const texto = (v, max) => (typeof v === 'string' ? v.trim().slice(0, max) : '');

const nuevoToken = () => crypto.randomBytes(16).toString('hex');

// Catalogos de la estacion del operador (salen de la sesion, nunca del formulario)
async function catalogos(usuario) {
  const [surtidores, combustibles] = await Promise.all([
    repo.surtidoresActivos(usuario.idEstacion), repo.combustibles(usuario.idEstacion)]);
  return { surtidores, combustibles };
}

async function formulario(usuario, valores = null, errores = {}, error = null) {
  const cat = await catalogos(usuario);
  return {
    ...cat,
    valores: valores || { modalidad: 'VEHICULAR', huella: 'S', rfid: 'S', token: nuevoToken() },
    errores,
    error,
  };
}

async function leer(body, cat) {
  const v = {
    modalidad: MODALIDADES.includes(body.modalidad) ? body.modalidad : 'VEHICULAR',
    token: TOKEN.test(body.token) ? body.token : nuevoToken(),
    id_surtidor: texto(body.id_surtidor, 10),
    id_persona: texto(body.id_persona, 10),
    id_combustible: texto(body.id_combustible, 5),
    cantidad: texto(body.cantidad, 12),
    placa: texto(body.placa, 15).toUpperCase(),
    nro_recipientes: texto(body.nro_recipientes, 4),
    motivo: texto(body.motivo, 200),
    huella: body.huella === 'S' ? 'S' : 'N',
    rfid: body.rfid === 'S' ? 'S' : 'N',
  };
  v.personaEtiqueta = entero(v.id_persona) ? await usuarios.etiquetaPersona(entero(v.id_persona)) : '';
  const e = {};
  const surtidor = cat.surtidores.find((s) => s.idSurtidor === entero(v.id_surtidor));
  if (!surtidor) e.id_surtidor = 'Elija un surtidor activo de su estación.';
  if (!TOKEN.test(body.token)) e.general = 'El formulario venció. Revise los datos y vuelva a enviarlo.';
  if (!entero(v.id_persona) || !v.personaEtiqueta) e.id_persona = 'Busque y elija a la persona de la lista.';
  const comb = cat.combustibles.find((c) => c.idCombustible === entero(v.id_combustible));
  if (!comb) e.id_combustible = 'Elija un combustible de su estación.';
  if (!CANTIDAD.test(v.cantidad) || Number(v.cantidad.replace(',', '.')) <= 0) {
    e.cantidad = 'Ingrese una cantidad mayor a cero (hasta 3 decimales).';
  }
  if (v.modalidad === 'VEHICULAR') {
    if (!PLACA.test(v.placa)) e.placa = 'Ingrese la placa (letras, números y guion).';
  } else {
    const n = entero(v.nro_recipientes);
    if (!n || n < 1 || n > 999) e.nro_recipientes = 'Ingrese el número de recipientes (1 o más).';
  }
  return { v, e };
}

// Devuelve { ticket, repetida } si se registro (aprobada o bloqueada), o { valores, errores, error }
async function registrar(usuario, body) {
  const cat = await catalogos(usuario);
  const { v, e } = await leer(body, cat);
  if (Object.keys(e).length) return { valores: v, errores: e, error: e.general || null };
  const comun = {
    token: v.token,
    idSurtidor: entero(v.id_surtidor),
    idPersona: entero(v.id_persona),
    idCombustible: entero(v.id_combustible),
    cantidad: Number(v.cantidad.replace(',', '.')),
    huella: v.huella,
  };
  const r = await intentar(() => (v.modalidad === 'VEHICULAR'
    ? repo.registrarCarga(usuario.id, { ...comun, placa: v.placa, rfid: v.rfid })
    : repo.registrarBidon(usuario.id, { ...comun, nroRecipientes: entero(v.nro_recipientes), motivo: v.motivo })),
  RANGO_OPERACIONES);
  if (r.error) {
    const errores = {};
    let general = null;
    if (/placa/i.test(r.error)) errores.placa = r.error;
    else if (/recipientes/i.test(r.error)) errores.nro_recipientes = r.error;
    else if (/persona/i.test(r.error)) errores.id_persona = r.error;
    else if (/cantidad/i.test(r.error)) errores.cantidad = r.error;
    else if (/surtidor/i.test(r.error)) errores.id_surtidor = r.error;
    else general = r.error;
    return { valores: v, errores, error: general };
  }
  return { ticket: r.resultado.ticket, repetida: r.resultado.repetida };
}

// Ficha de un ticket. El operador solo ve los de su estacion (para el resto responde como si no existiera).
async function ficha(usuario, ticket) {
  const f = await repo.ficha(ticket);
  if (!f) return null;
  if (usuario.rol === 'OPERADOR' && f.idEstacion !== usuario.idEstacion) return null;
  // La descripcion de Oracle empieza con el codigo de la regla: se separa para mostrar el nombre legible
  const detalle = (a) => ({ ...a, texto: (a.descripcion || '').replace(new RegExp(`^${a.codigoRegla}:\\s*`), '') });
  const alertas = f.alertas.map(detalle);
  return { ...f, motivosBloqueo: alertas.filter((a) => a.bloqueante === 'S'), otrasAlertas: alertas.filter((a) => a.bloqueante !== 'S') };
}

const buscarPersonas = (q) => usuarios.buscarPersonas(q);

module.exports = { formulario, registrar, ficha, buscarPersonas, entero };
