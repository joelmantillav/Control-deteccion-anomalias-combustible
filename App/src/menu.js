// Pantallas de la aplicacion y roles que pueden verlas. Cada tarea nueva agrega aqui
// sus pantallas y protege su ruta con requiereRol(...): el menu y la autorizacion salen
// de la misma lista, asi que un enlace nunca apunta a una pantalla prohibida.
const ROLES = ['ADMIN', 'OPERADOR', 'FISCALIZADOR', 'ANALISTA'];

const pantallas = [
  { id: 'inicio', texto: 'Inicio', ruta: '/inicio', descripcion: 'Resumen de su cuenta y accesos disponibles.', roles: ROLES },
  {
    id: 'dashboard',
    texto: 'Dashboard',
    ruta: '/',
    descripcion: 'Indicadores de abastecimiento, alertas y estaciones con más bloqueos.',
    roles: ['ADMIN', 'FISCALIZADOR', 'ANALISTA'],
  },
  {
    id: 'abastecimientos',
    texto: 'Abastecimientos',
    ruta: '/abastecimientos/nuevo',
    descripcion: 'Registrar una carga vehicular o una compra en bidón en su estación.',
    roles: ['OPERADOR'],
  },
  {
    id: 'historial',
    texto: 'Historial',
    ruta: '/historial',
    descripcion: 'Historial de consumo: operaciones aprobadas y bloqueadas según el alcance de su rol.',
    roles: ROLES,
  },
  {
    id: 'alertas',
    texto: 'Alertas',
    ruta: '/alertas',
    descripcion: 'Seguimiento de alertas: bandeja, detalle y revisión (el analista solo ve cifras agregadas).',
    roles: ['ADMIN', 'FISCALIZADOR', 'ANALISTA'],
  },
  {
    id: 'vehiculos',
    texto: 'Vehículos',
    ruta: '/vehiculos',
    descripcion: 'Altas, ediciones, ficha de Aduana y cambios de titular de los vehículos.',
    roles: ['ADMIN'],
  },
  {
    id: 'estaciones',
    texto: 'Estaciones',
    ruta: '/estaciones',
    descripcion: 'Estaciones de servicio, sus datos y sus surtidores.',
    roles: ['ADMIN'],
  },
  {
    id: 'reglas',
    texto: 'Reglas y precios',
    ruta: '/reglas',
    descripcion: 'Reglas de detección, cuotas y precios: versiones nuevas desde ahora o una fecha futura, sin cambiar el pasado.',
    roles: ['ADMIN'],
  },
  {
    id: 'usuarios',
    texto: 'Usuarios',
    ruta: '/usuarios',
    descripcion: 'Altas, roles, estados y contraseñas de las cuentas de la aplicación.',
    roles: ['ADMIN'],
  },
  {
    id: 'propietarios',
    texto: 'Propietarios',
    ruta: '/propietarios',
    descripcion: 'Datos de las personas y sus vehículos vinculados (titularidad vigente e histórica).',
    roles: ['ADMIN'],
  },
];

const ETIQUETA_ROL = {
  ADMIN: 'Administrador',
  OPERADOR: 'Operador de estación',
  FISCALIZADOR: 'Fiscalizador',
  ANALISTA: 'Analista',
};

const menuPara = (rol) => pantallas.filter((p) => p.roles.includes(rol));

// Primera pantalla tras iniciar sesion: el dashboard si el rol lo ve; si no, el inicio
const inicioPara = (rol) => (menuPara(rol).some((p) => p.id === 'dashboard') ? '/' : '/inicio');

module.exports = { ROLES, ETIQUETA_ROL, menuPara, inicioPara };
