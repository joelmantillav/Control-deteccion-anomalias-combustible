const express = require('express');
const servicio = require('../servicios/dashboard');
const { requiereRol } = require('../middleware/sesion');

const rutas = express.Router();

// Datos de todas las estaciones: no se muestran al operador de estacion
rutas.get('/', requiereRol('ADMIN', 'FISCALIZADOR', 'ANALISTA'), async (req, res, next) => {
  try {
    res.render('dashboard', await servicio.obtener(req.usuario.rol, req.query));
  } catch (err) {
    next(err);
  }
});

module.exports = rutas;
