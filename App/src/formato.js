// Formato de numeros y fechas para las vistas (estilo de Bolivia)
const numero = new Intl.NumberFormat('es-BO', { maximumFractionDigits: 0 });
const decimal = new Intl.NumberFormat('es-BO', { minimumFractionDigits: 1, maximumFractionDigits: 1 });
const fecha = new Intl.DateTimeFormat('es-BO', { day: '2-digit', month: '2-digit', year: 'numeric', timeZone: 'America/La_Paz' });
const fechaHora = new Intl.DateTimeFormat('es-BO', {
  day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit', timeZone: 'America/La_Paz',
});

// Nombre legible de cada regla (los codigos de la base no llevan tildes)
const REGLAS = {
  EXCESO_VOLUMEN: 'Exceso de volumen',
  MULTIPLES_ESTACIONES: 'Múltiples estaciones',
  FRECUENCIA_CARGAS: 'Frecuencia de cargas',
  TANQUE_EXCEDIDO: 'Tanque excedido',
  TANQUE_ACUMULADO: 'Tanque acumulado',
  UBICACION_IMPOSIBLE: 'Ubicación imposible',
  CONSUMO_VS_ESPERADO: 'Consumo frente al esperado',
  CONCENTRACION_PROPIETARIO: 'Concentración por persona',
  BIDON_SIN_PERMISO: 'Bidón sin permiso',
  BIDON_EXCEDE_PERMISO: 'Bidón excede permiso',
  DESBALANCE_YPFB: 'Desbalance con YPFB',
};

const CLASES = { AUTOMOVIL: 'Automóvil', CAMION: 'Camión', CAMIONETA: 'Camioneta', MOTOCICLETA: 'Motocicleta' };
const SERVICIOS = { PARTICULAR: 'Particular', PUBLICO: 'Público', OFICIAL: 'Oficial' };
const ROLES = { ADMIN: 'Administrador', OPERADOR: 'Operador', FISCALIZADOR: 'Fiscalizador', ANALISTA: 'Analista' };
const ESTADOS = { ACTIVO: 'Activo', BLOQUEADO: 'Bloqueado', INACTIVO: 'Inactivo' };
const mes = new Intl.DateTimeFormat('es-BO', { month: 'long', year: 'numeric', timeZone: 'America/La_Paz' });
const cantidad = new Intl.NumberFormat('es-BO', { minimumFractionDigits: 2, maximumFractionDigits: 3 });
const bs = new Intl.NumberFormat('es-BO', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
const UNIDADES = { L: 'L', m3: 'm³' };
const titulo = (t) => (t || '').toLowerCase().replace(/(^|\s)\S/g, (c) => c.toUpperCase());

module.exports = {
  clase: (v) => CLASES[v] || titulo(v),
  servicio: (v) => SERVICIOS[v] || titulo(v),
  rol: (v) => ROLES[v] || titulo(v),
  estado: (v) => ESTADOS[v] || titulo(v),
  titulo,
  mes: (v) => (v ? mes.format(v).replace(/^./, (c) => c.toUpperCase()) : '—'),
  ticket: (v) => `TK-${String(v ?? '').padStart(6, '0')}`,
  unidad: (u) => UNIDADES[u] || u || '',
  cant: (v, u) => `${cantidad.format(v ?? 0)} ${UNIDADES[u] || u || ''}`.trim(),
  bs: (v) => `Bs ${bs.format(v ?? 0)}`,
  n: (v) => numero.format(v ?? 0),
  pct: (v) => `${decimal.format(v ?? 0)} %`,
  fecha: (v) => (v ? fecha.format(v) : '—'),
  fechaHora: (v) => (v ? fechaHora.format(v) : '—'),
  regla: (codigo) =>
    REGLAS[codigo] || (codigo || '').toLowerCase().replace(/_/g, ' ').replace(/^./, (c) => c.toUpperCase()),
};
