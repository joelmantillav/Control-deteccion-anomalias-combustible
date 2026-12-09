// Historial de consumo. El alcance de cada rol se decide AQUI, en el servidor, antes de consultar:
//  * OPERADOR: solo su estacion (la de la sesion; el parametro del navegador se ignora);
//  * ADMIN y FISCALIZADOR: historial individual de todas las estaciones;
//  * ANALISTA: solo resumenes (periodo, estacion, combustible, regla); nunca se leen filas individuales.
const repo = require('../repositorio/historial');
const { paginar, enlaces } = require('../paginacion');

const FECHA = /^\d{4}-\d{2}-\d{2}$/;
const entero = (v) => (typeof v === 'string' && /^\d{1,10}$/.test(v) ? Number(v) : null);
const texto = (v, max) => (typeof v === 'string' ? v.trim().slice(0, max) : '');

function fechaValida(v) {
  if (typeof v !== 'string' || !FECHA.test(v)) return null;
  const d = new Date(`${v}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === v ? v : null;
}

function restarDias(iso, dias) {
  const d = new Date(`${iso}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() - dias);
  return d.toISOString().slice(0, 10);
}

// Primera visita (sin el marcador f): ultimos 30 dias, o 6 meses para el analista. Si la persona
// envia el formulario, se respeta lo que escribio (incluidas fechas vacias).
async function fechas(query, diasPorDefecto) {
  if (query.f === undefined) {
    const hoy = await repo.hoy();
    return { desde: restarDias(hoy, diasPorDefecto), hasta: hoy, error: null };
  }
  const desde = fechaValida(query.desde);
  const hasta = fechaValida(query.hasta);
  let error = null;
  if (texto(query.desde, 10) && !desde) error = 'La fecha inicial no es válida.';
  else if (texto(query.hasta, 10) && !hasta) error = 'La fecha final no es válida.';
  else if (desde && hasta && desde > hasta) error = 'La fecha inicial no puede ser posterior a la final.';
  return { desde, hasta, error };
}


// ---------- OPERADOR, ADMIN, FISCALIZADOR ----------
async function individual(usuario, query) {
  const esOperador = usuario.rol === 'OPERADOR';
  const [estaciones, combustibles, { desde, hasta, error }] = await Promise.all([
    esOperador ? [] : repo.estaciones(),
    repo.combustibles(esOperador ? usuario.idEstacion : null),
    fechas(query, 29),
  ]);
  const idEstacion = esOperador ? usuario.idEstacion : estaciones.some((e) => e.idEstacion === entero(query.estacion)) ? entero(query.estacion) : null;
  const idCombustible = combustibles.some((c) => c.idCombustible === entero(query.combustible)) ? entero(query.combustible) : null;
  const filtro = {
    desde, hasta, idEstacion, idCombustible,
    placa: texto(query.placa, 15).toUpperCase(),
    persona: texto(query.persona, 40),
    estado: ['APROBADA', 'BLOQUEADA'].includes(query.estado) ? query.estado : '',
    tipo: ['VEHICULAR', 'BIDON'].includes(query.tipo) ? query.tipo : '',
  };
  const totales = error ? [] : await repo.totalesIndividual(filtro);
  const total = totales.reduce((s, t) => s + t.aprobadas + t.bloqueadas, 0);
  const pag = paginar(total, query.pagina);
  const filas = total ? await repo.listarIndividual(filtro, pag.desde, pag.tam) : [];
  const enlacesFiltro = {
    f: '1', desde: filtro.desde || '', hasta: filtro.hasta || '', estacion: esOperador ? '' : filtro.idEstacion || '',
    combustible: filtro.idCombustible || '', placa: filtro.placa, persona: filtro.persona, estado: filtro.estado, tipo: filtro.tipo,
  };
  return {
    vista: 'historial/individual',
    datos: {
      filas, filtro, totales, error, estaciones, combustibles, esOperador,
      estacionFija: esOperador ? usuario.estacion : null,
      paginacion: pag, enlaces: enlaces('/historial', enlacesFiltro, pag),
    },
  };
}

// ---------- ANALISTA: resumenes ----------
async function resumen(query) {
  const [estaciones, combustibles, { desde, hasta, error }] = await Promise.all([
    repo.estaciones(), repo.combustibles(), fechas(query, 180)]);
  const filtro = {
    desde, hasta,
    idEstacion: estaciones.some((e) => e.idEstacion === entero(query.estacion)) ? entero(query.estacion) : null,
    idCombustible: combustibles.some((c) => c.idCombustible === entero(query.combustible)) ? entero(query.combustible) : null,
    agrupar: query.agrupar === 'dia' ? 'dia' : 'mes',
  };
  const vacio = { totales: [], reglas: [], alertas: { total: 0, bloqueadas: 0 }, filas: [] };
  let datos = vacio;
  const pag = paginar(error ? 0 : await repo.contarPeriodos(filtro), query.pagina);
  if (!error && pag.total) {
    const [totales, reglas, alertas, filas] = await Promise.all([
      repo.totalesResumen(filtro), repo.reglasResumen(filtro), repo.operacionesConAlerta(filtro),
      repo.resumenPeriodos(filtro, pag.desde, pag.tam)]);
    datos = { totales, reglas, alertas, filas };
  }
  const enlacesFiltro = {
    f: '1', desde: filtro.desde || '', hasta: filtro.hasta || '', estacion: filtro.idEstacion || '',
    combustible: filtro.idCombustible || '', agrupar: filtro.agrupar,
  };
  return {
    vista: 'historial/resumen',
    datos: { ...datos, filtro, error, estaciones, combustibles, paginacion: pag, enlaces: enlaces('/historial', enlacesFiltro, pag) },
  };
}

const consultar = (usuario, query) => (usuario.rol === 'ANALISTA' ? resumen(query) : individual(usuario, query));

module.exports = { consultar, entero, texto, fechaValida };
