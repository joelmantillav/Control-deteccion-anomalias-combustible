// Registro de abastecimientos (solo OPERADOR, en su estacion) y ficha de operaciones.
const express = require('express');
const servicio = require('../servicios/operaciones');
const { requiereRol, verificarCsrf } = require('../middleware/sesion');

const rutas = express.Router();

// El operador debe tener estacion asignada (la sesion la trae de Oracle)
function conEstacion(req, res, next) {
  if (req.usuario.idEstacion) return next();
  res.status(403).render('error', {
    titulo: 'Sin estación asignada',
    detalle: 'Su cuenta no tiene una estación asignada. Pida al administrador que la configure.',
  });
}

rutas.get('/abastecimientos/nuevo', requiereRol('OPERADOR'), conEstacion, async (req, res, next) => {
  try {
    res.render('abastecimientos/form', { titulo: 'Nuevo abastecimiento', ...(await servicio.formulario(req.usuario)) });
  } catch (err) {
    next(err);
  }
});

rutas.get('/abastecimientos/personas/buscar', requiereRol('OPERADOR'), conEstacion, async (req, res, next) => {
  try {
    res.json(await servicio.buscarPersonas(typeof req.query.q === 'string' ? req.query.q.trim() : ''));
  } catch (err) {
    next(err);
  }
});

// Post/redirect/get: tras registrar (o recuperar una solicitud repetida) se muestra la ficha del ticket
rutas.post('/abastecimientos', requiereRol('OPERADOR'), conEstacion, verificarCsrf, async (req, res, next) => {
  try {
    const r = await servicio.registrar(req.usuario, req.body);
    if (r.ticket) {
      if (r.repetida) req.flash('info', 'Esta solicitud ya estaba registrada: se muestra el mismo ticket, sin duplicar la operación.');
      return res.redirect(303, `/operaciones/${r.ticket}?nueva=1`);
    }
    res.status(400).render('abastecimientos/form', {
      titulo: 'Nuevo abastecimiento',
      ...(await servicio.formulario(req.usuario, r.valores, r.errores, r.error)),
    });
  } catch (err) {
    next(err);
  }
});

rutas.get('/operaciones/:ticket', requiereRol('ADMIN', 'FISCALIZADOR', 'OPERADOR'), async (req, res, next) => {
  try {
    const ticket = /^\d{1,12}$/.test(req.params.ticket) ? Number(req.params.ticket) : null;
    const operacion = ticket && (await servicio.ficha(req.usuario, ticket));
    if (!operacion) {
      return res.status(404).render('error', { titulo: 'Operación no encontrada', detalle: 'No existe un ticket con ese número en su alcance.' });
    }
    // Recien registrada: se resalta Abastecimientos en el menu; si se consulta, Historial
    res.locals.rutaActual = req.query.nueva && req.usuario.rol === 'OPERADOR' ? '/abastecimientos/nuevo' : '/historial';
    res.render('operaciones/ficha', {
      titulo: `Ticket ${operacion.nroTicket}`,
      operacion,
      nueva: Boolean(req.query.nueva) && req.usuario.rol === 'OPERADOR',
    });
  } catch (err) {
    next(err);
  }
});

module.exports = rutas;
