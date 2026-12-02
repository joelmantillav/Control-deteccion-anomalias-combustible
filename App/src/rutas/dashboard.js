const express = require('express');
const servicio = require('../servicios/dashboard');

const rutas = express.Router();

rutas.get('/', async (req, res, next) => {
  try {
    res.render('dashboard', await servicio.obtener());
  } catch (err) {
    next(err);
  }
});

module.exports = rutas;
