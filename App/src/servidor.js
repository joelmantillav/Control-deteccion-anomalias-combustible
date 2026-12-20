const path = require('path');
const express = require('express');
const config = require('./config');
const db = require('./db');
const formato = require('./formato');
const { sesion, cargarUsuario, requiereRol } = require('./middleware/sesion');

const app = express();
const raiz = path.join(__dirname, '..');

app.disable('x-powered-by');
app.set('view engine', 'ejs');
app.set('views', path.join(raiz, 'views'));
app.locals.f = formato;

// Encabezados de seguridad basicos (Caddy agrega HSTS)
app.use((req, res, next) => {
  res.set({
    'X-Content-Type-Options': 'nosniff',
    'X-Frame-Options': 'DENY',
    'Referrer-Policy': 'same-origin',
    'Content-Security-Policy':
      "default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'; object-src 'none'; frame-ancestors 'none'; form-action 'self'; base-uri 'self'",
  });
  next();
});

// Archivos estaticos propios y librerias servidas desde node_modules (sin CDN)
app.use('/static', express.static(path.join(raiz, 'public')));
app.use('/vendor/bootstrap', express.static(path.join(raiz, 'node_modules/bootstrap/dist'), { maxAge: '7d' }));
app.use('/vendor/chart.js', express.static(path.join(raiz, 'node_modules/chart.js/dist'), { maxAge: '7d' }));

// Salud: la usa el healthcheck del contenedor (comprueba tambien la base)
app.get('/salud', async (req, res) => {
  try {
    await db.consultar('SELECT 1 AS ok FROM dual');
    res.json({ estado: 'ok' });
  } catch {
    res.status(503).json({ estado: 'sin base de datos' });
  }
});

// Desde aqui todo es dinamico: detras de Caddy, cookies Secure y sin cache de paginas con datos
if (config.confiarProxy) app.set('trust proxy', config.confiarProxy);
app.use((req, res, next) => {
  res.set('Cache-Control', 'no-store');
  next();
});
app.use(express.urlencoded({ extended: false, limit: '4kb' }));
app.use(sesion);
app.use(cargarUsuario);
// Fija en Oracle el usuario de cada pedido (acceso por fila y auditoria): ver db.js
app.use(db.usuarioDelPedido);

app.use('/', require('./rutas/acceso'));
app.use('/', require('./rutas/inicio'));
app.use('/', require('./rutas/dashboard'));
app.use('/', require('./rutas/operaciones'));
app.use('/', require('./rutas/historial'));
app.use('/', require('./rutas/alertas'));

// Modulos de administracion: todas sus rutas (lectura y escritura) exigen el rol ADMIN
app.use('/usuarios', requiereRol('ADMIN'), require('./rutas/usuarios'));
app.use('/propietarios', requiereRol('ADMIN'), require('./rutas/propietarios'));
app.use('/vehiculos', requiereRol('ADMIN'), require('./rutas/vehiculos'));
app.use('/estaciones', requiereRol('ADMIN'), require('./rutas/estaciones'));
app.use('/reglas', requiereRol('ADMIN'), require('./rutas/reglas'));

app.use((req, res) => {
  res.status(404).render('error', { titulo: 'Página no encontrada', detalle: 'La dirección no existe.' });
});

// Errores: el detalle va al log del contenedor, nunca al navegador
app.use((err, req, res, next) => {
  console.error(new Date().toISOString(), req.method, req.originalUrl, err);
  res.status(500).render('error', {
    titulo: 'No se pudieron cargar los datos',
    detalle: 'La base de datos no respondió. Intente de nuevo en unos minutos.',
  });
});

// Cierre ordenado ante docker stop. Se registra antes de conectar: dentro del contenedor la app
// es el proceso 1 y, sin manejador, ignoraria la senal mientras espera a Oracle (y Docker la
// mataria al vencer el plazo).
let servidor = null;
async function detener() {
  if (servidor) servidor.close();
  try {
    await db.cerrar();
  } finally {
    process.exit(0);
  }
}
process.on('SIGTERM', detener);
process.on('SIGINT', detener);

async function arrancar() {
  // Oracle puede tardar en estar lista (crear la base desde cero toma unos 10 minutos y u_app se
  // crea al final): reintenta cada 10 s hasta 15 minutos antes de rendirse
  for (let intento = 1; ; intento++) {
    try {
      await db.iniciar();
      break;
    } catch (err) {
      if (intento >= 90) throw err;
      console.warn(`Base no disponible (intento ${intento}/90): ${err.message}`);
      await new Promise((r) => setTimeout(r, 10000));
    }
  }
  servidor = app.listen(config.puerto, () => {
    console.log(`App escuchando en el puerto ${config.puerto}`);
  });
}

arrancar().catch((err) => {
  console.error('No se pudo arrancar la app:', err.message);
  process.exit(1);
});
