// Seguimiento de alertas. Ver servicios/alertas.js para el alcance de cada rol.
const express = require('express');
const servicio = require('../servicios/alertas');
const { requiereRol, verificarCsrf } = require('../middleware/sesion');

const rutas = express.Router();
const idDe = (v) => (/^\d{1,12}$/.test(v) ? Number(v) : null);

rutas.get('/alertas', requiereRol('ADMIN', 'FISCALIZADOR', 'ANALISTA'), async (req, res, next) => {
  try {
    const { vista, datos } = await servicio.consultar(req.usuario, req.query);
    res.render(vista, { titulo: 'Seguimiento de alertas', ...datos });
  } catch (err) {
    next(err);
  }
});

// Detalle: solo quien ve alertas individuales (el analista no)
async function mostrar(req, res, extra = {}, estado = 200) {
  const alerta = idDe(req.params.id) && (await servicio.detalle(idDe(req.params.id)));
  if (!alerta) {
    return res.status(404).render('error', { titulo: 'Alerta no encontrada', detalle: 'No existe una alerta con ese número.' });
  }
  res.locals.rutaActual = '/alertas';
  return res.status(estado).render('alertas/detalle', {
    titulo: `Alerta ${alerta.idAlerta}`, alerta, puedeRevisar: req.usuario.rol === 'FISCALIZADOR',
    maxObs: servicio.MAX_OBS, error: null, observacion: '', ...extra,
  });
}

rutas.get('/alertas/:id', requiereRol('ADMIN', 'FISCALIZADOR'), async (req, res, next) => {
  try { await mostrar(req, res); } catch (err) { next(err); }
});

// Solo el FISCALIZADOR revisa; la identidad sale de la sesion, nunca del formulario
rutas.post('/alertas/:id/revisar', requiereRol('FISCALIZADOR'), verificarCsrf, async (req, res, next) => {
  try {
    const id = idDe(req.params.id);
    if (!id) return await mostrar(req, res);
    const r = await servicio.revisar(req.usuario, id, req.body);
    if (r.ok) {
      req.flash('success', r.resultado === 'CONFIRMADA' ? 'Alerta confirmada.' : 'Alerta descartada como falso positivo.');
      return res.redirect(303, `/alertas/${id}`);
    }
    if (r.yaRevisada) {
      req.flash('warning', r.error);
      return res.redirect(303, `/alertas/${id}`);
    }
    return await mostrar(req, res, { error: r.error, observacion: r.observacion || '' }, 400);
  } catch (err) {
    next(err);
  }
});

module.exports = rutas;
