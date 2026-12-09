// Vehiculos y titularidad. Solo ADMIN: el control de rol se aplica al montar el router.
const express = require('express');
const servicio = require('../servicios/vehiculos');
const { verificarCsrf } = require('../middleware/sesion');

const rutas = express.Router();

rutas.param('id', (req, res, next, valor) => {
  req.idObjetivo = /^\d{1,9}$/.test(valor) ? Number(valor) : null;
  return req.idObjetivo === null ? next('route') : next();
});

const noEncontrado = (res) => res.status(404).render('error', { titulo: 'Vehículo no encontrado', detalle: 'El vehículo que busca no existe.' });

const VACIO = {
  placa: '', pais: 'BOL', id_tipo: '', nacional: 'S', codigo_rfid: '', nro_chasis: '', nro_dui: '', id_combustible: '', marca: '', modelo: '',
  anio_fabricacion: '', cilindrada: '', capacidad_tanque: '', pais_procedencia: '', fecha_nacionalizacion: '',
  id_persona: '', personaEtiqueta: '', clase: 'AUTOMOVIL', servicio: 'PARTICULAR', fecha_efectiva: '',
};

const campos = Object.keys(VACIO).filter((k) => k !== 'personaEtiqueta');
const valoresDeBody = async (b) => {
  const v = Object.fromEntries(campos.map((k) => [k, typeof b[k] === 'string' ? b[k] : VACIO[k]]));
  const idPersona = servicio.entero(b.id_persona);
  v.personaEtiqueta = idPersona ? await servicio.etiquetaPersona(idPersona) : '';
  return v;
};

const valoresDe = (v) => ({
  ...VACIO,
  placa: v.placa, pais: v.paisPlaca, id_tipo: String(v.idTipoVehiculo), nacional: v.nacional, codigo_rfid: v.codigoRfid || '',
  nro_chasis: v.nroChasis || '', nro_dui: v.nroDui || '', id_combustible: v.idCombustible ? String(v.idCombustible) : '',
  marca: v.marca || '', modelo: v.modelo || '', anio_fabricacion: v.anioFabricacion ? String(v.anioFabricacion) : '',
  cilindrada: v.cilindrada ? String(v.cilindrada) : '', capacidad_tanque: v.capacidadTanque != null ? String(v.capacidadTanque) : '',
  pais_procedencia: v.paisProcedencia || '',
  fecha_nacionalizacion: v.fechaNacIso || '',
});

rutas.get('/', async (req, res, next) => {
  try {
    res.render('vehiculos/lista', { titulo: 'Vehículos', ...(await servicio.listar(req.query)) });
  } catch (err) {
    next(err);
  }
});

rutas.get('/personas/buscar', async (req, res, next) => {
  try {
    res.json(await servicio.buscarPersonas(typeof req.query.q === 'string' ? req.query.q.trim() : ''));
  } catch (err) {
    next(err);
  }
});

const formulario = async (res, estado, extra) => res.status(estado).render('vehiculos/form', {
  titulo: extra.vehiculo ? `Editar vehículo ${extra.vehiculo.placa}` : 'Nuevo vehículo',
  ...(await servicio.catalogos()), vehiculo: null, error: null, errores: {}, ...extra,
});

rutas.get('/nuevo', async (req, res, next) => {
  try {
    await formulario(res, 200, { valores: { ...VACIO, fecha_efectiva: await servicio.hoy() } });
  } catch (err) {
    next(err);
  }
});

rutas.post('/nuevo', verificarCsrf, async (req, res, next) => {
  try {
    const r = await servicio.crear(req.usuario.id, req.body);
    if (r.resultado) {
      req.flash('success', `Vehículo ${r.datos.placa} registrado.`);
      return res.redirect(303, `/vehiculos/${r.resultado}`);
    }
    await formulario(res, 400, { valores: await valoresDeBody(req.body), errores: r.errores || {}, error: r.error || null });
  } catch (err) {
    next(err);
  }
});

rutas.get('/:id', async (req, res, next) => {
  try {
    const f = await servicio.ficha(req.idObjetivo);
    if (!f) return noEncontrado(res);
    res.render('vehiculos/ficha', { titulo: `Vehículo ${f.vehiculo.placa}`, ...f });
  } catch (err) {
    next(err);
  }
});

rutas.get('/:id/editar', async (req, res, next) => {
  try {
    const vehiculo = await servicio.obtener(req.idObjetivo);
    if (!vehiculo) return noEncontrado(res);
    await formulario(res, 200, { vehiculo, valores: valoresDe(vehiculo) });
  } catch (err) {
    next(err);
  }
});

rutas.post('/:id/editar', verificarCsrf, async (req, res, next) => {
  try {
    const vehiculo = await servicio.obtener(req.idObjetivo);
    if (!vehiculo) return noEncontrado(res);
    const r = await servicio.actualizar(req.usuario.id, req.idObjetivo, vehiculo.nacional, req.body);
    if (r.resultado !== undefined) {
      req.flash('success', 'Cambios guardados.');
      return res.redirect(303, `/vehiculos/${req.idObjetivo}`);
    }
    await formulario(res, 400, { vehiculo, valores: { ...(await valoresDeBody(req.body)), nacional: vehiculo.nacional }, errores: r.errores || {}, error: r.error || null });
  } catch (err) {
    next(err);
  }
});

// ---- Cambio de titular ----
async function formTitular(res, estado, vehiculo, titulares, valores, errores = {}, error = null) {
  const vigente = titulares.find((t) => t.estado === 'VIGENTE') || null;
  res.status(estado).render('vehiculos/titular', {
    titulo: `Cambiar titular de ${vehiculo.placa}`, vehiculo, vigente, valores, errores, error,
    clases: servicio.CLASES, servicios: servicio.SERVICIOS,
  });
}

rutas.get('/:id/titular', async (req, res, next) => {
  try {
    const f = await servicio.ficha(req.idObjetivo);
    if (!f) return noEncontrado(res);
    const vigente = f.titulares.find((t) => t.estado === 'VIGENTE');
    await formTitular(res, 200, f.vehiculo, f.titulares, {
      id_persona: '', personaEtiqueta: '', clase: vigente ? vigente.clase : 'AUTOMOVIL', servicio: vigente ? vigente.servicio : 'PARTICULAR',
      fecha_efectiva: await servicio.hoy(), id_ruat_esperado: vigente ? String(vigente.idRuat) : '',
    });
  } catch (err) {
    next(err);
  }
});

rutas.post('/:id/titular', verificarCsrf, async (req, res, next) => {
  try {
    const f = await servicio.ficha(req.idObjetivo);
    if (!f) return noEncontrado(res);
    const r = await servicio.cambiarTitular(req.usuario.id, req.idObjetivo, req.body);
    if (r.resultado) {
      req.flash('success', 'Titularidad actualizada: la anterior quedó en el historial.');
      return res.redirect(303, `/vehiculos/${req.idObjetivo}`);
    }
    const idPersona = servicio.entero(req.body.id_persona);
    const valores = {
      id_persona: idPersona || '', personaEtiqueta: idPersona ? await servicio.etiquetaPersona(idPersona) : '',
      clase: typeof req.body.clase === 'string' ? req.body.clase : '', servicio: typeof req.body.servicio === 'string' ? req.body.servicio : '',
      fecha_efectiva: typeof req.body.fecha_efectiva === 'string' ? req.body.fecha_efectiva : '',
      id_ruat_esperado: typeof req.body.id_ruat_esperado === 'string' ? req.body.id_ruat_esperado : '',
    };
    await formTitular(res, 400, f.vehiculo, f.titulares, valores, r.errores || {}, r.error || null);
  } catch (err) {
    next(err);
  }
});

module.exports = rutas;
