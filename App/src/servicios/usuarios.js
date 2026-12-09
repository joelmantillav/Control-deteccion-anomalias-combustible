const repo = require('../repositorio/usuarios');
const { ROLES } = require('../menu');
const { intentar } = require('../errores');
const { paginar, enlaces } = require('../paginacion');

const ESTADOS = ['ACTIVO', 'BLOQUEADO', 'INACTIVO'];
const ACCIONES = ['ACTIVAR', 'DESACTIVAR', 'DESBLOQUEAR'];
const MENSAJES_ACCION = {
  ACTIVAR: 'Cuenta activada.',
  DESACTIVAR: 'Cuenta desactivada. Se conservan su historial y sus datos.',
  DESBLOQUEAR: 'Cuenta desbloqueada.',
};
const RE_USUARIO = /^[a-z][a-z0-9._]{2,29}$/;

const texto = (v, max) => (typeof v === 'string' ? v.trim().slice(0, max) : '');
const entero = (v) => (/^\d{1,9}$/.test(String(v ?? '')) ? Number(v) : null);

async function listar(query) {
  const filtro = {
    q: texto(query.q, 30),
    rol: ROLES.includes(query.rol) ? query.rol : '',
    estado: ESTADOS.includes(query.estado) ? query.estado : '',
  };
  const p = paginar(await repo.contar(filtro), query.pagina);
  const filas = await repo.listar(filtro, p.desde, p.tam);
  return { filas, filtro, paginacion: p, enlaces: enlaces('/usuarios', filtro, p), roles: ROLES, estados: ESTADOS };
}

// Valida el formulario de alta o de edicion. Devuelve { datos, errores }.
function validar(body, { alta }) {
  const errores = {};
  const datos = {
    username: texto(body.username, 40).toLowerCase(),
    rol: texto(body.rol, 20),
    idPersona: entero(body.id_persona),
    idEstacion: entero(body.id_estacion),
    clave: typeof body.clave === 'string' ? body.clave : '',
    confirmacion: typeof body.confirmacion === 'string' ? body.confirmacion : '',
  };
  if (alta && !RE_USUARIO.test(datos.username)) {
    errores.username = 'Use minúsculas, números, punto o guion bajo; de 3 a 30 caracteres y que empiece con letra.';
  }
  if (!ROLES.includes(datos.rol)) errores.rol = 'Elija un rol.';
  if (datos.rol === 'OPERADOR' && !datos.idEstacion) errores.id_estacion = 'El operador debe tener una estación asignada.';
  if (datos.rol !== 'OPERADOR') datos.idEstacion = null;
  if (body.id_persona && datos.idPersona === null) errores.id_persona = 'La persona elegida no es válida.';
  if (alta) {
    Object.assign(errores, validarClave(datos.clave, datos.confirmacion));
  }
  return { datos, errores };
}

function validarClave(clave, confirmacion) {
  const errores = {};
  if (!clave) errores.clave = 'Ingrese la contraseña.';
  else if (clave.length > 64) errores.clave = 'La contraseña debe tener como máximo 64 caracteres.';
  if (!errores.clave && clave !== confirmacion) errores.confirmacion = 'La confirmación no coincide con la contraseña.';
  return errores;
}

// El mensaje de Oracle sobre un campo concreto se muestra junto a ese campo
function ubicarError(mensaje) {
  if (/^Contraseña no válida/.test(mensaje)) return { clave: mensaje };
  if (/usuario/i.test(mensaje) && /Ya existe|Nombre de usuario/.test(mensaje)) return { username: mensaje };
  if (/estacion/i.test(mensaje)) return { id_estacion: mensaje };
  if (/Persona inexistente|Estacion inexistente/i.test(mensaje)) return { id_persona: mensaje };
  return null;
}

async function crear(admin, body) {
  const { datos, errores } = validar(body, { alta: true });
  if (Object.keys(errores).length) return { errores, datos };
  const r = await intentar(() => repo.crear(admin, datos));
  if (r.error) return { errores: ubicarError(r.error) || {}, error: ubicarError(r.error) ? null : r.error, datos };
  return { id: r.resultado, datos };
}

async function actualizar(admin, id, body) {
  const { datos, errores } = validar(body, { alta: false });
  if (Object.keys(errores).length) return { errores, datos };
  const r = await intentar(() => repo.actualizar(admin, id, datos));
  if (r.error) return { errores: ubicarError(r.error) || {}, error: ubicarError(r.error) ? null : r.error, datos };
  return { datos };
}

async function cambiarEstado(admin, id, accion) {
  if (!ACCIONES.includes(accion)) return { error: 'Acción no válida.' };
  const r = await intentar(() => repo.cambiarEstado(admin, id, accion));
  return r.error ? { error: r.error } : { mensaje: MENSAJES_ACCION[accion] };
}

async function restablecerClave(admin, id, body) {
  const clave = typeof body.clave === 'string' ? body.clave : '';
  const confirmacion = typeof body.confirmacion === 'string' ? body.confirmacion : '';
  const errores = validarClave(clave, confirmacion);
  if (Object.keys(errores).length) return { errores };
  const r = await intentar(() => repo.restablecerClave(admin, id, clave));
  if (r.error) return { errores: ubicarError(r.error) || {}, error: ubicarError(r.error) ? null : r.error };
  return { mensaje: 'Contraseña restablecida. La cuenta queda con intentos en cero.' };
}

module.exports = {
  listar, crear, actualizar, cambiarEstado, restablecerClave, entero,
  obtener: repo.obtener, estaciones: repo.estaciones, etiquetaPersona: repo.etiquetaPersona,
  buscarPersonas: (q) => (q.length >= 2 ? repo.buscarPersonas(q.slice(0, 40)) : []),
};
