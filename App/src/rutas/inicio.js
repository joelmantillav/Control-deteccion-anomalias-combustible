const express = require('express');
const { requiereSesion } = require('../middleware/sesion');

const rutas = express.Router();

// Pagina de inicio comun a todos los roles: datos de la cuenta y pantallas disponibles
rutas.get('/inicio', requiereSesion, (req, res) => {
  res.render('inicio', { titulo: 'Inicio' });
});

module.exports = rutas;
