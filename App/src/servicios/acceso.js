const repo = require('../repositorio/acceso');

const MAX_USUARIO = 64;
const MAX_CLAVE = 128;

// Perfil del usuario o null. Los datos fuera de rango se rechazan antes de llegar a Oracle.
async function iniciarSesion(usuario, clave, ip) {
  if (typeof usuario !== 'string' || typeof clave !== 'string') return null;
  usuario = usuario.trim();
  if (!usuario || !clave || usuario.length > MAX_USUARIO || clave.length > MAX_CLAVE) return null;
  return repo.iniciarSesion(usuario, clave, (ip || '').slice(0, 45) || null);
}

const perfilActivo = (id) => repo.perfilActivo(id);

module.exports = { iniciarSesion, perfilActivo };
