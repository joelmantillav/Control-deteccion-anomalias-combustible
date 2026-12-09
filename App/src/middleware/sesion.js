// Sesiones del lado del servidor, CSRF y autorizacion por rol.
const crypto = require('crypto');
const session = require('express-session');
const MemoryStore = require('memorystore')(session);
const config = require('../config');
const servicio = require('../servicios/acceso');
const { ETIQUETA_ROL, menuPara, inicioPara } = require('../menu');

const NOMBRE_COOKIE = 'sid';
// HttpOnly: el JavaScript de la pagina no la lee. SameSite=Lax: no viaja en POST de otros sitios.
// Secure 'auto': solo por HTTPS (detras de Caddy, con TRUST_PROXY=1); en local por HTTP sigue funcionando.
const opcionesCookie = { httpOnly: true, sameSite: 'lax', secure: 'auto', path: '/' };

const sesion = session({
  name: NOMBRE_COOKIE,
  secret: config.sesion.secreto,
  resave: false,
  saveUninitialized: false,
  rolling: true, // cada peticion renueva el plazo de inactividad
  // Almacen en memoria que elimina las sesiones vencidas (se pierden al reiniciar la app)
  store: new MemoryStore({ checkPeriod: 10 * 60 * 1000 }),
  cookie: { ...opcionesCookie, maxAge: config.sesion.minutosInactividad * 60 * 1000 },
});

// ---------- CSRF (token por sesion, campo oculto _csrf) ----------
function tokenCsrf(req) {
  if (!req.session.csrf) req.session.csrf = crypto.randomBytes(32).toString('hex');
  return req.session.csrf;
}

function verificarCsrf(req, res, next) {
  const enviado = req.body && req.body._csrf;
  const esperado = req.session && req.session.csrf;
  if (
    typeof enviado === 'string' && typeof esperado === 'string' &&
    enviado.length === esperado.length &&
    crypto.timingSafeEqual(Buffer.from(enviado), Buffer.from(esperado))
  ) {
    return next();
  }
  res.status(403).render('error', {
    titulo: 'Solicitud no válida',
    detalle: 'El formulario venció o no es válido. Vuelva a la página e intente de nuevo.',
  });
}

// ---------- Carga del usuario de la sesion ----------
// Borra la sesion en el servidor y la cookie. Deja una sesion vacia en req.session (sin guardar)
// para que el resto de la peticion, que sigue usando req.session, no falle.
function destruir(req, res, cb) {
  req.session.destroy(() => {
    // 'auto' no vale al borrar: Secure solo si esta peticion llego por HTTPS
    res.clearCookie(NOMBRE_COOKIE, { ...opcionesCookie, secure: req.secure });
    req.sessionStore.generate(req);
    cb();
  });
}

// Pone el usuario en req.usuario y en las vistas. Cierra la sesion si vencio su duracion maxima
// o si Oracle dice que la cuenta ya no esta activa; refresca el rol y la estacion cada tanto.
async function cargarUsuario(req, res, next) {
  res.locals.usuario = null;
  res.locals.csrf = () => tokenCsrf(req);
  res.locals.inicioUrl = '/';
  res.locals.rutaActual = req.path;
  // Mensaje de una sola vez (patron "post/redirect/get"): req.flash('success', 'Guardado')
  res.locals.flash = req.session.flash || null;
  if (req.session.flash) delete req.session.flash;
  req.flash = (tipo, texto) => {
    req.session.flash = { tipo, texto };
  };
  const actual = req.session.usuario;
  if (!actual) return next();
  try {
    const ahora = Date.now();
    let vigente = ahora - req.session.creadaEn < config.sesion.horasMaximo * 3600 * 1000;
    if (vigente && ahora - req.session.verificadaEn >= config.sesion.segundosRevalidar * 1000) {
      const perfil = await servicio.perfilActivo(actual.id);
      if (perfil) {
        req.session.usuario = perfil;
        req.session.verificadaEn = ahora;
      } else {
        vigente = false;
      }
    }
    if (!vigente) return destruir(req, res, next);
    req.usuario = req.session.usuario;
    res.locals.usuario = req.usuario;
    res.locals.etiquetaRol = ETIQUETA_ROL[req.usuario.rol] || req.usuario.rol;
    res.locals.menu = menuPara(req.usuario.rol);
    res.locals.inicioUrl = inicioPara(req.usuario.rol);
    next();
  } catch (err) {
    next(err);
  }
}

// ---------- Autorizacion ----------
// Ruta interna segura para volver tras el login (evita redirecciones a otros sitios)
function rutaInterna(ruta) {
  return typeof ruta === 'string' && /^\/(?![/\\])[\w\-./?=&%]*$/.test(ruta) ? ruta : null;
}

function requiereSesion(req, res, next) {
  if (req.usuario) return next();
  if (req.method === 'GET') req.session.siguiente = rutaInterna(req.originalUrl);
  res.redirect('/login');
}

// Uso: rutas.get('/', requiereRol('ADMIN', 'ANALISTA'), ...). Incluye requiereSesion.
function requiereRol(...roles) {
  return (req, res, next) =>
    requiereSesion(req, res, (err) => {
      if (err) return next(err);
      if (roles.includes(req.usuario.rol)) return next();
      res.status(403).render('error', {
        titulo: 'Acceso denegado',
        detalle: 'Su rol no tiene permiso para ver esta página.',
      });
    });
}

module.exports = {
  NOMBRE_COOKIE, opcionesCookie, sesion, cargarUsuario, verificarCsrf,
  requiereSesion, requiereRol, rutaInterna, tokenCsrf, destruir,
};
