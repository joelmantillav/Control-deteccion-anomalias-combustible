const repo = require('../repositorio/personas');
const { intentar } = require('../errores');
const { paginar, enlaces } = require('../paginacion');

const texto = (v, max) => (typeof v === 'string' ? v.trim().slice(0, max) : '');

async function listar(query) {
  const q = texto(query.q, 40);
  const p = paginar(await repo.contar(q), query.pagina);
  const filas = await repo.listar(q, p.desde, p.tam);
  return { filas, filtro: { q }, paginacion: p, enlaces: enlaces('/propietarios', { q }, p) };
}

// La validacion de fondo (formatos, duplicados) la hace Oracle en pkg_gestion; aqui solo se limpian
// los datos y se avisa de lo obligatorio para dar mensajes por campo.
function leer(body) {
  const datos = {
    tipoDocumento: texto(body.tipo_documento, 10),
    nroDocumento: texto(body.nro_documento, 20),
    complemento: texto(body.complemento, 5),
    nombres: texto(body.nombres, 100),
    apellidoPaterno: texto(body.apellido_paterno, 60),
    apellidoMaterno: texto(body.apellido_materno, 60),
    nacionalidad: texto(body.nacionalidad, 50),
  };
  const errores = {};
  if (!['CI', 'PASAPORTE'].includes(datos.tipoDocumento)) errores.tipo_documento = 'Elija el tipo de documento.';
  if (!datos.nroDocumento) errores.nro_documento = 'Ingrese el número de documento.';
  if (datos.tipoDocumento === 'PASAPORTE' && datos.complemento) errores.complemento = 'El complemento solo corresponde a la CI.';
  if (!datos.nombres) errores.nombres = 'Ingrese los nombres.';
  if (!datos.apellidoPaterno && !datos.apellidoMaterno) errores.apellido_paterno = 'Ingrese al menos un apellido.';
  if (!datos.nacionalidad) errores.nacionalidad = 'Ingrese la nacionalidad.';
  return { datos, errores };
}

function ubicarError(mensaje) {
  if (/documento|CI|pasaporte/i.test(mensaje)) return { nro_documento: mensaje };
  if (/complemento/i.test(mensaje)) return { complemento: mensaje };
  if (/nombres/i.test(mensaje)) return { nombres: mensaje };
  if (/apellido/i.test(mensaje)) return { apellido_paterno: mensaje };
  if (/nacionalidad/i.test(mensaje)) return { nacionalidad: mensaje };
  return null;
}

async function guardar(fn, body) {
  const { datos, errores } = leer(body);
  if (Object.keys(errores).length) return { errores, datos };
  const r = await intentar(() => fn(datos));
  if (r.error) {
    const campo = ubicarError(r.error);
    return { errores: campo || {}, error: campo ? null : r.error, datos };
  }
  return { datos, resultado: r.resultado };
}

const crear = (admin, body) => guardar((d) => repo.crear(admin, d), body);
const actualizar = (admin, id, body) => guardar((d) => repo.actualizar(admin, id, d), body);

async function ficha(id) {
  const persona = await repo.obtener(id);
  if (!persona) return null;
  const vehiculos = await repo.titularidad(id);
  return { persona, vehiculos, vigentes: vehiculos.filter((v) => v.estado === 'VIGENTE').length };
}

module.exports = { listar, crear, actualizar, ficha, obtener: repo.obtener };
