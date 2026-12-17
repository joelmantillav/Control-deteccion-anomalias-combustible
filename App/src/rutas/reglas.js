// Reglas de negocio y precios. Solo ADMIN: el control de rol se aplica al montar el router, y la base
// lo vuelve a comprobar (pkg_parametros exige un administrador activo que sea el usuario de la sesion).
const express = require('express');
const servicio = require('../servicios/parametros');
const { verificarCsrf } = require('../middleware/sesion');

const rutas = express.Router();

rutas.param('id', (req, res, next, valor) => {
  req.idRegla = /^\d{1,9}$/.test(valor) ? Number(valor) : null;
  return req.idRegla === null ? next('route') : next();
});

const noEncontrada = (res) => res.status(404).render('error', { titulo: 'Regla no encontrada', detalle: 'La regla que busca no existe.' });

// ---------- Reglas ----------
rutas.get('/', async (req, res, next) => {
  try {
    res.render('reglas/lista', { titulo: 'Reglas de negocio', ...(await servicio.listar(req.query)) });
  } catch (err) {
    next(err);
  }
});

const formularioNueva = async (res, estado, extra = {}) => res.status(estado).render('reglas/nueva', {
  titulo: 'Nueva regla', scripts: ['/static/js/reglas.js'], valores: { vigencia: 'ahora' }, errores: {}, error: null,
  ...(await servicio.formularioNueva()), ...extra,
});

rutas.get('/nueva', async (req, res, next) => {
  try {
    await formularioNueva(res, 200, { valores: { vigencia: 'ahora', codigo: req.query.tipo || '' } });
  } catch (err) {
    next(err);
  }
});

rutas.post('/nueva', verificarCsrf, async (req, res, next) => {
  try {
    const r = await servicio.crear(req.usuario.id, req.body);
    if (r.resultado) {
      req.flash('success', 'Regla creada. Así quedan las versiones de su ámbito.');
      return res.redirect(303, `/reglas/${r.resultado}`);
    }
    await formularioNueva(res, 400, { valores: r.valores, errores: r.errores || {}, error: r.error || null });
  } catch (err) {
    next(err);
  }
});

// ---------- Precios ----------
const paginaPrecios = async (res, estado, extra = {}) => res.status(estado).render('reglas/precios', {
  titulo: 'Precios de los combustibles', scripts: ['/static/js/reglas.js'], series: await servicio.precios(),
  valores: { vigencia: 'ahora' }, errores: {}, error: null, ...extra,
});

rutas.get('/precios', async (req, res, next) => {
  try {
    await paginaPrecios(res, 200, { valores: { vigencia: 'ahora', serie: req.query.serie || '' } });
  } catch (err) {
    next(err);
  }
});

rutas.post('/precios', verificarCsrf, async (req, res, next) => {
  try {
    const r = await servicio.nuevoPrecio(req.usuario.id, req.body);
    if (r.resultado) {
      req.flash('success', `Precio ${r.serie.tipoPrecio.toLowerCase()} de ${r.serie.combustible} registrado.`);
      return res.redirect(303, '/reglas/precios');
    }
    await paginaPrecios(res, 400, { series: r.series, valores: r.valores, errores: r.errores || {}, error: r.error || null });
  } catch (err) {
    next(err);
  }
});

// ---------- Ficha de una regla: versiones, version nueva y baja ----------
async function mostrar(req, res, extra = {}, estado = 200) {
  const f = extra.ficha || await servicio.ficha(req.idRegla);
  if (!f) return noEncontrada(res);
  const u = f.ultima;
  return res.status(estado).render('reglas/ficha', {
    titulo: `${f.tipo.nombre}`, scripts: ['/static/js/reglas.js'], errores: {}, error: null,
    valores: {
      valor: u.valor, valor_secundario: u.valorSecundario ?? '', gravedad: u.gravedad || '', vigencia: 'ahora',
    },
    ...f, ...extra,
  });
}

rutas.get('/:id', async (req, res, next) => {
  try { await mostrar(req, res); } catch (err) { next(err); }
});

rutas.post('/:id/version', verificarCsrf, async (req, res, next) => {
  try {
    const r = await servicio.nuevaVersion(req.usuario.id, req.idRegla, req.body);
    if (!r) return noEncontrada(res);
    if (r.resultado) {
      req.flash('success', req.body.vigencia === 'fecha'
        ? 'Versión nueva programada: la actual sigue rigiendo hasta esa fecha.'
        : 'Versión nueva vigente desde ahora; la anterior quedó cerrada y conserva sus alertas.');
      return res.redirect(303, `/reglas/${r.resultado}`);
    }
    await mostrar(req, res, { ficha: r.ficha, valores: r.valores, errores: r.errores || {}, error: r.error || null, formulario: 'version' }, 400);
  } catch (err) {
    next(err);
  }
});

rutas.post('/:id/baja', verificarCsrf, async (req, res, next) => {
  try {
    const r = await servicio.cerrar(req.usuario.id, req.idRegla, req.body);
    if (!r) return noEncontrada(res);
    if (r.resultado) {
      req.flash('success', req.body.vigencia === 'fecha' ? 'Baja programada.' : 'Regla dada de baja: deja de aplicarse desde ahora.');
      return res.redirect(303, `/reglas/${req.idRegla}`);
    }
    await mostrar(req, res, {
      ficha: r.ficha, valoresBaja: r.valores, errores: r.errores || {}, error: r.error || null, formulario: 'baja',
    }, 400);
  } catch (err) {
    next(err);
  }
});

module.exports = rutas;
