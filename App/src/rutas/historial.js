// Historial de consumo: todos los roles entran, pero cada uno ve solo su alcance (ver servicios/historial.js).
const express = require('express');
const servicio = require('../servicios/historial');
const { requiereSesion } = require('../middleware/sesion');

const rutas = express.Router();

rutas.get('/historial', requiereSesion, async (req, res, next) => {
  try {
    // Un operador sin estacion asignada no tiene alcance: no se le muestra nada
    if (req.usuario.rol === 'OPERADOR' && !req.usuario.idEstacion) {
      return res.status(403).render('error', {
        titulo: 'Sin estación asignada',
        detalle: 'Su cuenta no tiene una estación asignada. Pida al administrador que la configure.',
      });
    }
    const { vista, datos } = await servicio.consultar(req.usuario, req.query);
    res.render(vista, { titulo: 'Historial de consumo', ...datos });
  } catch (err) {
    next(err);
  }
});

module.exports = rutas;
