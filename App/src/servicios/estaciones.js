// Estaciones y surtidores (solo ADMIN). Las reglas de fondo las aplica Oracle en pkg_flota.
const repo = require('../repositorio/flota');
const { intentar } = require('../errores');
const { paginar, enlaces } = require('../paginacion');
const { entero, texto } = require('../validacion');

const coordenada = (v) => {
  const t = texto(v, 20).replace(',', '.');
  return /^-?\d+(\.\d+)?$/.test(t) ? Number(t) : null;
};

async function listar(query) {
  const q = texto(query.q, 40);
  const p = paginar(await repo.contarEstaciones(q), query.pagina);
  const filas = await repo.listarEstaciones(q, p.desde, p.tam);
  return { filas, filtro: { q }, paginacion: p, enlaces: enlaces('/estaciones', { q }, p) };
}

function leer(body) {
  const d = {
    nombre: texto(body.nombre, 150), nit: texto(body.nit, 20), idMunicipio: entero(body.id_municipio),
    zona: texto(body.zona, 60) || null, direccion: texto(body.direccion, 250) || null,
    latitud: coordenada(body.latitud), longitud: coordenada(body.longitud),
    fronteriza: body.es_fronteriza === 'S' ? 'S' : 'N',
  };
  const e = {};
  if (!d.nombre) e.nombre = 'Ingrese el nombre.';
  if (!d.nit) e.nit = 'Ingrese el NIT.';
  else if (!/^\d{5,20}$/.test(d.nit)) e.nit = 'El NIT debe tener de 5 a 20 dígitos.';
  if (!d.idMunicipio) e.id_municipio = 'Elija el municipio.';
  if (d.latitud === null) e.latitud = 'Ingrese la latitud (número).';
  else if (d.latitud < -90 || d.latitud > 90) e.latitud = 'La latitud debe estar entre -90 y 90.';
  if (d.longitud === null) e.longitud = 'Ingrese la longitud (número).';
  else if (d.longitud < -180 || d.longitud > 180) e.longitud = 'La longitud debe estar entre -180 y 180.';
  return { d, e };
}

function ubicar(mensaje) {
  const m = [
    [/NIT/i, 'nit'], [/nombre/i, 'nombre'], [/municipio/i, 'id_municipio'], [/latitud/i, 'latitud'],
    [/longitud/i, 'longitud'], [/zona/i, 'zona'], [/direccion|dirección/i, 'direccion'],
  ].find(([re]) => re.test(mensaje));
  return m ? { [m[1]]: mensaje } : null;
}

async function guardar(fn, d, e) {
  if (Object.keys(e).length) return { errores: e, datos: d };
  const r = await intentar(() => fn(d));
  if (r.error) {
    const campo = ubicar(r.error);
    return { errores: campo || {}, error: campo ? null : r.error, datos: d };
  }
  return { datos: d, resultado: r.resultado === undefined ? true : r.resultado };
}

const crear = (admin, body) => { const { d, e } = leer(body); return guardar((x) => repo.crearEstacion(admin, x), d, e); };
const actualizar = (admin, id, body) => { const { d, e } = leer(body); return guardar((x) => repo.actualizarEstacion(admin, id, x), d, e); };

async function ficha(id) {
  const estacion = await repo.obtenerEstacion(id);
  if (!estacion) return null;
  return { estacion, surtidores: await repo.surtidores(id) };
}

// ---- Surtidores ----
const codigo = (body) => texto(body.codigo, 20).toUpperCase();

async function crearSurtidor(admin, idEstacion, body) {
  const c = codigo(body);
  if (!c) return { error: 'Ingrese el código del surtidor.' };
  const r = await intentar(() => repo.crearSurtidor(admin, idEstacion, c));
  return r.error ? { error: r.error, codigo: c } : { resultado: r.resultado, codigo: c };
}

async function editarSurtidor(admin, id, body) {
  const c = codigo(body);
  if (!c) return { error: 'Ingrese el código del surtidor.', codigo: c };
  const r = await intentar(() => repo.actualizarSurtidor(admin, id, c));
  return r.error ? { error: r.error, codigo: c } : { resultado: true, codigo: c };
}

async function cambiarEstadoSurtidor(admin, id, accion) {
  if (!['ACTIVAR', 'DESACTIVAR'].includes(accion)) return { error: 'La acción no es válida.' };
  const r = await intentar(() => repo.estadoSurtidor(admin, id, accion));
  return r.error ? { error: r.error } : { resultado: true };
}

module.exports = {
  listar, crear, actualizar, ficha, crearSurtidor, editarSurtidor, cambiarEstadoSurtidor,
  municipios: repo.municipios, obtener: repo.obtenerEstacion, obtenerSurtidor: repo.obtenerSurtidor, entero,
};
