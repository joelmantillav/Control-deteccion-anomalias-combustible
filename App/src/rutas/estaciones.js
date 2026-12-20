// Estaciones y surtidores. Solo ADMIN: el control de rol se aplica al montar el router.
const express = require('express');
const servicio = require('../servicios/estaciones');
const { verificarCsrf } = require('../middleware/sesion');

const rutas = express.Router();

const numeroDe = (v) => (/^\d{1,9}$/.test(v) ? Number(v) : null);
rutas.param('id', (req, res, next, valor) => {
  req.idObjetivo = numeroDe(valor);
  return req.idObjetivo === null ? next('route') : next();
});
rutas.param('sid', (req, res, next, valor) => {
  req.idSurtidor = numeroDe(valor);
  return req.idSurtidor === null ? next('route') : next();
});

const noEncontrado = (res, titulo = 'Estación no encontrada') => res.status(404).render('error', { titulo, detalle: 'El registro que busca no existe.' });

const VACIO = { nombre: '', nit: '', id_municipio: '', zona: '', direccion: '', latitud: '', longitud: '', es_fronteriza: 'N' };
const valoresDeBody = (b) => Object.fromEntries(Object.keys(VACIO).map((k) => [k, typeof b[k] === 'string' ? b[k] : VACIO[k]]));
const valoresDe = (e) => ({
  nombre: e.nombre, nit: e.nit, id_municipio: String(e.idMunicipio), zona: e.zona || '', direccion: e.direccion || '',
  latitud: String(e.latitud), longitud: String(e.longitud), es_fronteriza: e.esFronteriza,
});

const formulario = async (res, estado, extra) => res.status(estado).render('estaciones/form', {
  titulo: extra.estacion ? `Editar ${extra.estacion.nombre}` : 'Nueva estación',
  municipios: await servicio.municipios(), estacion: null, error: null, errores: {}, ...extra,
});

rutas.get('/', async (req, res, next) => {
  try {
    res.render('estaciones/lista', { titulo: 'Estaciones', ...(await servicio.listar(req.query)) });
  } catch (err) {
    next(err);
  }
});

rutas.get('/nueva', async (req, res, next) => {
  try { await formulario(res, 200, { valores: VACIO }); } catch (err) { next(err); }
});

rutas.post('/nueva', verificarCsrf, async (req, res, next) => {
  try {
    const r = await servicio.crear(req.usuario.id, req.body);
    if (r.resultado) {
      req.flash('success', `Estación «${r.datos.nombre}» registrada. Agregue sus surtidores.`);
      return res.redirect(303, `/estaciones/${r.resultado}`);
    }
    await formulario(res, 400, { valores: valoresDeBody(req.body), errores: r.errores || {}, error: r.error || null });
  } catch (err) {
    next(err);
  }
});

async function mostrar(req, res, extra = {}, estado = 200) {
  const f = await servicio.ficha(req.idObjetivo);
  if (!f) return noEncontrado(res);
  return res.status(estado).render('estaciones/ficha', { titulo: f.estacion.nombre, errorSurtidor: null, codigoNuevo: '', ...f, ...extra });
}

rutas.get('/:id', async (req, res, next) => {
  try { await mostrar(req, res); } catch (err) { next(err); }
});

rutas.get('/:id/editar', async (req, res, next) => {
  try {
    const estacion = await servicio.obtener(req.idObjetivo);
    if (!estacion) return noEncontrado(res);
    await formulario(res, 200, { estacion, valores: valoresDe(estacion) });
  } catch (err) {
    next(err);
  }
});

rutas.post('/:id/editar', verificarCsrf, async (req, res, next) => {
  try {
    const estacion = await servicio.obtener(req.idObjetivo);
    if (!estacion) return noEncontrado(res);
    const r = await servicio.actualizar(req.usuario.id, req.idObjetivo, req.body);
    if (r.resultado !== undefined) {
      req.flash('success', 'Cambios guardados.');
      return res.redirect(303, `/estaciones/${req.idObjetivo}`);
    }
    await formulario(res, 400, { estacion, valores: valoresDeBody(req.body), errores: r.errores || {}, error: r.error || null });
  } catch (err) {
    next(err);
  }
});

// ---- Surtidores ----
rutas.post('/:id/surtidores', verificarCsrf, async (req, res, next) => {
  try {
    const r = await servicio.crearSurtidor(req.usuario.id, req.idObjetivo, req.body);
    if (r.resultado) {
      req.flash('success', `Surtidor ${r.codigo} agregado.`);
      return res.redirect(303, `/estaciones/${req.idObjetivo}`);
    }
    await mostrar(req, res, { errorSurtidor: r.error, codigoNuevo: r.codigo || '' }, 400);
  } catch (err) {
    next(err);
  }
});

// El surtidor debe pertenecer a la estacion de la ruta
async function surtidorDe(req, res) {
  const s = await servicio.obtenerSurtidor(req.idSurtidor);
  if (!s || s.idEstacion !== req.idObjetivo) { noEncontrado(res, 'Surtidor no encontrado'); return null; }
  return s;
}

rutas.get('/:id/surtidores/:sid/editar', async (req, res, next) => {
  try {
    const s = await surtidorDe(req, res);
    if (!s) return;
    const estacion = await servicio.obtener(req.idObjetivo);
    res.render('estaciones/surtidor', { titulo: `Editar surtidor ${s.codigo}`, estacion, surtidor: s, codigo: s.codigo, error: null });
  } catch (err) {
    next(err);
  }
});

rutas.post('/:id/surtidores/:sid/editar', verificarCsrf, async (req, res, next) => {
  try {
    const s = await surtidorDe(req, res);
    if (!s) return;
    const r = await servicio.editarSurtidor(req.usuario.id, req.idSurtidor, req.body);
    if (r.resultado) {
      req.flash('success', 'Código del surtidor actualizado.');
      return res.redirect(303, `/estaciones/${req.idObjetivo}`);
    }
    const estacion = await servicio.obtener(req.idObjetivo);
    res.status(400).render('estaciones/surtidor', { titulo: `Editar surtidor ${s.codigo}`, estacion, surtidor: s, codigo: r.codigo, error: r.error });
  } catch (err) {
    next(err);
  }
});

rutas.post('/:id/surtidores/:sid/estado', verificarCsrf, async (req, res, next) => {
  try {
    const s = await surtidorDe(req, res);
    if (!s) return;
    const r = await servicio.cambiarEstadoSurtidor(req.usuario.id, req.idSurtidor, req.body.accion);
    req.flash(r.error ? 'danger' : 'success', r.error || (req.body.accion === 'DESACTIVAR'
      ? `Surtidor ${s.codigo} desactivado: ya no admite nuevas operaciones y conserva las anteriores.`
      : `Surtidor ${s.codigo} activado.`));
    res.redirect(303, `/estaciones/${req.idObjetivo}`);
  } catch (err) {
    next(err);
  }
});

module.exports = rutas;
