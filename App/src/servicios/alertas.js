// Seguimiento de alertas. Alcance por rol decidido aqui, en el servidor:
//  * FISCALIZADOR: bandeja, detalle y revision (unico que confirma o descarta);
//  * ADMIN: bandeja y detalle, sin revisar;
//  * ANALISTA: solo cifras agregadas (v_resumen_alerta_estado);
//  * OPERADOR: sin acceso (ve el motivo del bloqueo en el ticket de su estacion).
const repo = require('../repositorio/alertas');
const { paginar, enlaces } = require('../paginacion');
const { entero, texto, fechaValida } = require('../validacion');
const { intentar } = require('../errores');

const RANGO_ALERTAS = [[20008, 20008], [20031, 20032]];
const ESTADOS = ['PENDIENTE', 'ATENDIDA', 'DESCARTADA'];
const GRAVEDADES = ['ALTA', 'MEDIA', 'BAJA'];
const MAX_OBS = 400;

// Estado: por defecto PENDIENTE; 'TODAS' quita el filtro
function estadoDe(v) {
  if (v === undefined) return 'PENDIENTE';
  return ESTADOS.includes(v) ? v : '';
}

async function filtroDe(query, { conEstado }) {
  const [reglas, estaciones] = await Promise.all([repo.reglas(), repo.estaciones()]);
  const desde = fechaValida(query.desde);
  const hasta = fechaValida(query.hasta);
  let error = null;
  if (texto(query.desde, 10) && !desde) error = 'La fecha inicial no es válida.';
  else if (texto(query.hasta, 10) && !hasta) error = 'La fecha final no es válida.';
  else if (desde && hasta && desde > hasta) error = 'La fecha inicial no puede ser posterior a la final.';
  const filtro = {
    estado: conEstado ? estadoDe(query.estado) : '',
    gravedad: GRAVEDADES.includes(query.gravedad) ? query.gravedad : '',
    regla: reglas.some((r) => r.codigoRegla === query.regla) ? query.regla : '',
    idEstacion: estaciones.some((e) => e.idEstacion === entero(query.estacion)) ? entero(query.estacion) : null,
    desde: error ? null : desde, hasta: error ? null : hasta,
  };
  return { filtro, reglas, estaciones, error };
}

async function bandeja(usuario, query) {
  const { filtro, reglas, estaciones, error } = await filtroDe(query, { conEstado: true });
  const [total, totales] = await Promise.all([repo.contar(filtro), repo.totalesPorEstado(filtro)]);
  const pag = paginar(total, query.pagina);
  const filas = total ? await repo.listar(filtro, pag.desde, pag.tam) : [];
  const param = {
    estado: query.estado === undefined ? '' : filtro.estado || 'TODAS', gravedad: filtro.gravedad, regla: filtro.regla,
    estacion: filtro.idEstacion || '', desde: filtro.desde || '', hasta: filtro.hasta || '',
  };
  return {
    vista: 'alertas/bandeja',
    datos: { filas, filtro, reglas, estaciones, error, totales, paginacion: pag, enlaces: enlaces('/alertas', param, pag), puedeRevisar: usuario.rol === 'FISCALIZADOR' },
  };
}

async function resumen(query) {
  const { filtro, reglas, estaciones, error } = await filtroDe(query, { conEstado: false });
  const [totales, porRegla, porEstacion] = error ? [await repo.totalesResumen({}), [], []] : await Promise.all([
    repo.totalesResumen(filtro), repo.resumenPorRegla(filtro), repo.resumenPorEstacion(filtro)]);
  return { vista: 'alertas/resumen', datos: { filtro, reglas, estaciones, error, totales, porRegla, porEstacion } };
}

const consultar = (usuario, query) => (usuario.rol === 'ANALISTA' ? resumen(query) : bandeja(usuario, query));

async function detalle(idAlerta) {
  const a = await repo.detalle(idAlerta);
  if (!a) return null;
  return { ...a, revisada: a.estadoGestion !== 'PENDIENTE' };
}

// Valida y registra la revision. Devuelve { error } (mostrable) o { ok: true }
async function revisar(usuario, idAlerta, cuerpo) {
  const resultado = cuerpo.resultado === 'CONFIRMAR' ? 'CONFIRMADA' : cuerpo.resultado === 'DESCARTAR' ? 'FALSO_POSITIVO' : null;
  const observacion = typeof cuerpo.observacion === 'string' ? cuerpo.observacion.trim() : '';
  if (!resultado) return { error: 'Elija si desea confirmar o descartar la alerta.' };
  if (resultado === 'FALSO_POSITIVO' && !observacion) return { error: 'Para descartar una alerta escriba una observación.', observacion };
  if (observacion.length > MAX_OBS) return { error: `La observación admite hasta ${MAX_OBS} caracteres.`, observacion };
  const r = await intentar(() => repo.revisar(usuario.id, idAlerta, resultado, observacion), RANGO_ALERTAS);
  if (r.error) {
    // -20008 tambien cubre "ya fue revisada": el segundo fiscalizador ve la revision del primero
    const yaRevisada = /ya fue revisada/i.test(r.error);
    return { error: yaRevisada ? 'Esta alerta ya fue atendida por otra revisión: se conserva la primera.' : r.error, observacion, yaRevisada };
  }
  return { ok: true, resultado };
}

module.exports = { consultar, detalle, revisar, MAX_OBS };
