// Servicio del dashboard: arma los datos de la pagina y los reutiliza
// unos segundos para no consultar la base en cada visita.
const repositorio = require('../repositorio/dashboard');
const config = require('../config');

let cache = null;
let cacheHasta = 0;

async function obtener() {
  if (cache && Date.now() < cacheHasta) {
    return cache;
  }
  const [indicadores, porMes, porRegla, estaciones, vehiculos, pendientes] = await Promise.all([
    repositorio.indicadores(),
    repositorio.operacionesPorMes(),
    repositorio.alertasPorRegla(),
    repositorio.estacionesConMasBloqueos(),
    repositorio.vehiculosConMasAlertas(),
    repositorio.alertasPendientesRecientes(),
  ]);
  const total = indicadores.aprobadas + indicadores.bloqueadas;
  cache = {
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
  cacheHasta = Date.now() + config.cacheSegundos * 1000;
  return cache;
}

module.exports = { obtener };
