// Gestion de propietarios (personas). Solo ADMIN: el control de rol se aplica al montar el router.
const express = require('express');
const servicio = require('../servicios/personas');
const { verificarCsrf } = require('../middleware/sesion');

const rutas = express.Router();

rutas.param('id', (req, res, next, valor) => {
  req.idObjetivo = /^\d{1,9}$/.test(valor) ? Number(valor) : null;
  return req.idObjetivo === null ? next('route') : next();
});

const noEncontrado = (res) => res.status(404).render('error', {
  titulo: 'Propietario no encontrado',
  detalle: 'La persona que busca no existe.',
});

const VACIO = {
  tipo_documento: 'CI', nro_documento: '', complemento: '', nombres: '',
  apellido_paterno: '', apellido_materno: '', nacionalidad: 'Boliviana',
};

const valoresDe = (p) => ({
  tipo_documento: p.tipoDocumento, nro_documento: p.nroDocumento, complemento: p.complemento || '',
  nombres: p.nombres, apellido_paterno: p.apellidoPaterno || '', apellido_materno: p.apellidoMaterno || '',
  nacionalidad: p.nacionalidad.charAt(0) + p.nacionalidad.slice(1).toLowerCase(),
});

const valoresDeBody = (b) => Object.fromEntries(
  Object.keys(VACIO).map((k) => [k, typeof b[k] === 'string' ? b[k] : '']));

rutas.get('/', async (req, res, next) => {
  try {
    res.render('propietarios/lista', { titulo: 'Propietarios', ...(await servicio.listar(req.query)) });
  } catch (err) {
    next(err);
  }
});

rutas.get('/nuevo', (req, res) => {
  res.render('propietarios/form', { titulo: 'Nuevo propietario', persona: null, valores: VACIO, errores: {}, error: null });
});

rutas.post('/nuevo', verificarCsrf, async (req, res, next) => {
  try {
    const r = await servicio.crear(req.usuario.id, req.body);
    if (r.resultado) {
      req.flash('success', 'Propietario registrado. Aún no tiene vehículos vinculados.');
      return res.redirect(`/propietarios/${r.resultado}`);
    }
    res.status(400).render('propietarios/form', {
      titulo: 'Nuevo propietario', persona: null, valores: valoresDeBody(req.body),
      errores: r.errores || {}, error: r.error || null,
    });
  } catch (err) {
    next(err);
  }
});

rutas.get('/:id', async (req, res, next) => {
  try {
    const ficha = await servicio.ficha(req.idObjetivo);
    if (!ficha) return noEncontrado(res);
    res.render('propietarios/ficha', { titulo: 'Detalle del propietario', ...ficha });
  } catch (err) {
    next(err);
  }
});

rutas.get('/:id/editar', async (req, res, next) => {
  try {
    const persona = await servicio.obtener(req.idObjetivo);
    if (!persona) return noEncontrado(res);
    res.render('propietarios/form', {
      titulo: 'Editar propietario', persona, valores: valoresDe(persona), errores: {}, error: null,
    });
  } catch (err) {
    next(err);
  }
});

rutas.post('/:id/editar', verificarCsrf, async (req, res, next) => {
  try {
    const persona = await servicio.obtener(req.idObjetivo);
    if (!persona) return noEncontrado(res);
    const r = await servicio.actualizar(req.usuario.id, req.idObjetivo, req.body);
    if (!r.errores && !r.error) {
      req.flash('success', 'Cambios guardados.');
      return res.redirect(`/propietarios/${req.idObjetivo}`);
    }
    res.status(400).render('propietarios/form', {
      titulo: 'Editar propietario', persona, valores: valoresDeBody(req.body),
      errores: r.errores || {}, error: r.error || null,
    });
  } catch (err) {
    next(err);
  }
});

module.exports = rutas;
