// Servicio del dashboard: arma los datos de la pagina y los reutiliza
// unos segundos para no consultar la base en cada visita.
// El ANALISTA recibe solo agregados: sin placas ni alertas individuales. Cada alcance tiene su propia copia
// en memoria para que lo preparado para un rol nunca se sirva a otro.
const repositorio = require('../repositorio/dashboard');
const config = require('../config');

const cache = { completo: null, agregado: null };
const cacheHasta = { completo: 0, agregado: 0 };

async function obtener(rol) {
  const alcance = rol === 'ANALISTA' ? 'agregado' : 'completo';
  if (cache[alcance] && Date.now() < cacheHasta[alcance]) {
    return cache[alcance];
  }
  const individual = alcance === 'completo';
  const [indicadores, porMes, porRegla, estaciones, vehiculos, pendientes] = await Promise.all([
    repositorio.indicadores(),
    repositorio.operacionesPorMes(),
    repositorio.alertasPorRegla(),
    repositorio.estacionesConMasBloqueos(),
    individual ? repositorio.vehiculosConMasAlertas() : [],
    individual ? repositorio.alertasPendientesRecientes() : repositorio.alertasPendientesAgrupadas(),
  ]);
  const total = indicadores.aprobadas + indicadores.bloqueadas;
  cache[alcance] = {
    individual,
    indicadores: {
      ...indicadores,
      operaciones: total,
      tasaBloqueo: total ? (100 * indicadores.bloqueadas) / total : 0,
    },
    porMes,
    porRegla,
    estaciones,
    vehiculos,
    pendientes,
    generado: new Date(),
  };
  cacheHasta[alcance] = Date.now() + config.cacheSegundos * 1000;
  return cache[alcance];
}

module.exports = { obtener };
