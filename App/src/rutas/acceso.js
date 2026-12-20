const express = require('express');
const servicio = require('../servicios/acceso');
const { verificarCsrf, rutaInterna, destruir } = require('../middleware/sesion');
const { inicioPara, menuPara } = require('../menu');

const rutas = express.Router();

const MENSAJE_INVALIDO =
  'No se pudo iniciar sesión. Verifique su usuario y contraseña, o consulte con el administrador.';

const mostrarLogin = (res, estado, extra = {}) =>
  res.status(estado).render('login', { titulo: 'Ingresar', error: null, usuarioIngresado: '', ...extra });

rutas.get('/login', (req, res) => {
  if (req.usuario) return res.redirect(res.locals.inicioUrl);
  mostrarLogin(res, 200);
});

rutas.post('/login', verificarCsrf, async (req, res, next) => {
  const usuario = req.body.usuario;
  const clave = req.body.clave;
  const siguiente = rutaInterna(req.session.siguiente);
  let perfil;
  try {
    perfil = await servicio.iniciarSesion(usuario, clave, req.ip);
  } catch (err) {
    console.error(new Date().toISOString(), 'login', err.message);
    return mostrarLogin(res, 503, {
      error: 'El servicio no está disponible por ahora. Intente de nuevo en unos minutos.',
      usuarioIngresado: typeof usuario === 'string' ? usuario.slice(0, 64) : '',
    });
  }
  if (!perfil) {
    return mostrarLogin(res, 401, {
      error: MENSAJE_INVALIDO,
      usuarioIngresado: typeof usuario === 'string' ? usuario.slice(0, 64) : '',
    });
  }
  // Identificador nuevo al autenticar: impide la fijacion de sesion
  req.session.regenerate((err) => {
    if (err) return next(err);
    req.session.usuario = perfil;
    req.session.creadaEn = Date.now();
    req.session.verificadaEn = Date.now();
    req.session.save((errGuardar) => {
      if (errGuardar) return next(errGuardar);
      // Solo se vuelve a la pagina pedida si el rol del usuario puede verla; si no, a su inicio
      const permitida = siguiente && menuPara(perfil.rol).some((p) => p.ruta === siguiente.split('?')[0]);
      res.redirect(permitida ? siguiente : inicioPara(perfil.rol));
    });
  });
});

rutas.post('/logout', verificarCsrf, (req, res) => {
  destruir(req, res, () => res.redirect('/login'));
});

module.exports = rutas;
