// Gestion de usuarios (solo ADMIN: el control de rol se aplica al montar el router en servidor.js)
const express = require('express');
const servicio = require('../servicios/usuarios');
const { verificarCsrf } = require('../middleware/sesion');

const rutas = express.Router();

// :id debe ser un numero; si no, la ruta no existe
rutas.param('id', (req, res, next, valor) => {
  req.idObjetivo = servicio.entero(valor);
  return req.idObjetivo === null ? next('route') : next();
});

const noEncontrado = (res) => res.status(404).render('error', {
  titulo: 'Usuario no encontrado',
  detalle: 'La cuenta que busca no existe.',
});

// Valores del formulario para volver a mostrarlo tras un error (nunca las contraseñas)
async function valoresForm(body) {
  const idPersona = servicio.entero(body.id_persona);
  return {
    username: typeof body.username === 'string' ? body.username : '',
    rol: body.rol || '',
    id_estacion: body.id_estacion || '',
    id_persona: idPersona || '',
    personaEtiqueta: idPersona ? await servicio.etiquetaPersona(idPersona) : '',
  };
}

rutas.get('/', async (req, res, next) => {
  try {
    res.render('usuarios/lista', { titulo: 'Usuarios', ...(await servicio.listar(req.query)) });
  } catch (err) {
    next(err);
  }
});

// Busqueda de personas para vincular (JSON)
rutas.get('/personas/buscar', async (req, res, next) => {
  try {
    res.json(await servicio.buscarPersonas(typeof req.query.q === 'string' ? req.query.q.trim() : ''));
  } catch (err) {
    next(err);
  }
});

rutas.get('/nuevo', async (req, res, next) => {
  try {
    res.render('usuarios/form', {
      titulo: 'Nuevo usuario', estaciones: await servicio.estaciones(),
      valores: { username: '', rol: 'ANALISTA', id_estacion: '', id_persona: '', personaEtiqueta: '' },
      errores: {}, error: null,
    });
  } catch (err) {
    next(err);
  }
});

rutas.post('/nuevo', verificarCsrf, async (req, res, next) => {
  try {
    const r = await servicio.crear(req.usuario.id, req.body);
    if (r.id) {
      req.flash('success', `Usuario «${r.datos.username}» creado.`);
      return res.redirect(`/usuarios/${r.id}`);
    }
    res.status(400).render('usuarios/form', {
      titulo: 'Nuevo usuario', estaciones: await servicio.estaciones(),
      valores: await valoresForm(req.body), errores: r.errores || {}, error: r.error || null,
    });
  } catch (err) {
    next(err);
  }
});

async function mostrarDetalle(req, res, usuario, extra = {}) {
  res.render('usuarios/detalle', {
    titulo: `Usuario ${usuario.username}`,
    usuarioObjetivo: usuario,
    esYo: usuario.idUsuario === req.usuario.id,
    estaciones: await servicio.estaciones(),
    valores: {
      rol: usuario.rol, id_estacion: usuario.idEstacion || '', id_persona: usuario.idPersona || '',
      personaEtiqueta: usuario.idPersona ? await servicio.etiquetaPersona(usuario.idPersona) : '',
    },
    errores: {}, error: null, erroresClave: {}, errorClave: null,
    ...extra,
  });
}

rutas.get('/:id', async (req, res, next) => {
  try {
    const usuario = await servicio.obtener(req.idObjetivo);
    if (!usuario) return noEncontrado(res);
    await mostrarDetalle(req, res, usuario);
  } catch (err) {
    next(err);
  }
});

rutas.post('/:id', verificarCsrf, async (req, res, next) => {
  try {
    const usuario = await servicio.obtener(req.idObjetivo);
    if (!usuario) return noEncontrado(res);
    const r = await servicio.actualizar(req.usuario.id, req.idObjetivo, req.body);
    if (!r.errores && !r.error) {
      req.flash('success', 'Cambios guardados.');
      return res.redirect(`/usuarios/${req.idObjetivo}`);
    }
    res.status(400);
    await mostrarDetalle(req, res, usuario, {
      valores: await valoresForm(req.body), errores: r.errores || {}, error: r.error || null,
    });
  } catch (err) {
    next(err);
  }
});

rutas.post('/:id/estado', verificarCsrf, async (req, res, next) => {
  try {
    const r = await servicio.cambiarEstado(req.usuario.id, req.idObjetivo, req.body.accion);
    req.flash(r.error ? 'danger' : 'success', r.error || r.mensaje);
    res.redirect(`/usuarios/${req.idObjetivo}`);
  } catch (err) {
    next(err);
  }
});

rutas.post('/:id/clave', verificarCsrf, async (req, res, next) => {
  try {
    const usuario = await servicio.obtener(req.idObjetivo);
    if (!usuario) return noEncontrado(res);
    const r = await servicio.restablecerClave(req.usuario.id, req.idObjetivo, req.body);
    if (r.mensaje) {
      req.flash('success', r.mensaje);
      return res.redirect(`/usuarios/${req.idObjetivo}`);
    }
    res.status(400);
    await mostrarDetalle(req, res, usuario, { erroresClave: r.errores || {}, errorClave: r.error || null });
  } catch (err) {
    next(err);
  }
});

module.exports = rutas;
