// Acceso a Oracle para el inicio de sesion. u_app solo puede ejecutar el paquete
// pkg_acceso (que a su vez llama a pkg_usuarios.f_autenticar): no lee tablas de credenciales.
const db = require('../db');

const { oracledb } = db;
const salidas = {
  id: { dir: oracledb.BIND_OUT, type: oracledb.NUMBER },
  nombre: { dir: oracledb.BIND_OUT, type: oracledb.STRING, maxSize: 30 },
  rol: { dir: oracledb.BIND_OUT, type: oracledb.STRING, maxSize: 15 },
  idEstacion: { dir: oracledb.BIND_OUT, type: oracledb.NUMBER },
  estacion: { dir: oracledb.BIND_OUT, type: oracledb.STRING, maxSize: 150 },
};

function perfil(o) {
  if (o.id === null || o.nombre === null) return null;
  return { id: o.id, nombre: o.nombre, rol: o.rol, idEstacion: o.idEstacion, estacion: o.estacion };
}

// Devuelve el perfil o null (clave incorrecta, usuario inexistente, cuenta bloqueada o inactiva)
async function iniciarSesion(username, clave, ip) {
  const o = await db.ejecutar(
    `BEGIN
       combustible.pkg_acceso.p_iniciar_sesion(:usuario, :clave, :ip,
         :id, :nombre, :rol, :idEstacion, :estacion);
     END;`,
    { usuario: username, clave, ip, ...salidas },
  );
  return perfil(o);
}

// Perfil de un usuario solo si sigue ACTIVO
async function perfilActivo(id) {
  const o = await db.ejecutar(
    `BEGIN
       combustible.pkg_acceso.p_perfil(:id, :nombre, :rol, :idEstacion, :estacion);
     END;`,
    {
      id: { dir: oracledb.BIND_IN, type: oracledb.NUMBER, val: id },
      nombre: salidas.nombre,
      rol: salidas.rol,
      idEstacion: salidas.idEstacion,
      estacion: salidas.estacion,
    },
  );
  return perfil({ ...o, id });
}

module.exports = { iniciarSesion, perfilActivo };
