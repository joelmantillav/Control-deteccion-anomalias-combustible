// Configuracion leida del entorno (docker-compose la toma del .env).
// Ninguna clave tiene valor por defecto: si falta, la app no arranca.

function requerida(nombre) {
  const valor = process.env[nombre];
  if (!valor) {
    throw new Error(`Falta la variable de entorno ${nombre}`);
  }
  return valor;
}

function secretoSesion() {
  const valor = requerida('SESSION_SECRET');
  if (valor.length < 32) {
    throw new Error('SESSION_SECRET debe tener al menos 32 caracteres (ej.: openssl rand -hex 32)');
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
  sesion: {
    secreto: secretoSesion(),
    // Inactividad maxima antes de cerrar la sesion, y duracion absoluta aunque haya actividad
    minutosInactividad: Number(process.env.SESION_MINUTOS || 30),
    horasMaximo: Number(process.env.SESION_HORAS_MAX || 8),
    // Cada cuantos segundos se vuelve a comprobar en Oracle que la cuenta sigue ACTIVA
    segundosRevalidar: Number(process.env.SESION_REVALIDAR_SEG || 60),
  },
  // 1 cuando hay un proxy de confianza delante (Caddy): permite saber que la peticion llego por HTTPS
  // y leer la IP real. En local por HTTP se deja sin definir.
  confiarProxy: process.env.TRUST_PROXY ? Number(process.env.TRUST_PROXY) : false,
  // Segundos que se reutilizan los datos del dashboard antes de volver a consultar
  cacheSegundos: Number(process.env.CACHE_SEGUNDOS || 60),
};
