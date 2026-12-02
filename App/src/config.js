// Configuracion leida del entorno (docker-compose la toma del .env).
// Ninguna clave tiene valor por defecto: si falta, la app no arranca.

function requerida(nombre) {
  const valor = process.env[nombre];
  if (!valor) {
    throw new Error(`Falta la variable de entorno ${nombre}`);
  }
  return valor;
}

module.exports = {
  puerto: Number(process.env.PUERTO || 3000),
  db: {
    user: process.env.DB_USUARIO || 'u_app',
    password: requerida('DB_CLAVE'),
    connectString: process.env.DB_CADENA || 'oracle:1521/FREEPDB1',
    poolMin: 1,
    poolMax: 4,
    poolIncrement: 1,
  },
  // Segundos que se reutilizan los datos del dashboard antes de volver a consultar
  cacheSegundos: Number(process.env.CACHE_SEGUNDOS || 60),
};
