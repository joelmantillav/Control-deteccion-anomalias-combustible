// Repositorio del dashboard: solo lee vistas del esquema combustible.
// Las reglas y los calculos viven en la base; aqui no hay logica de negocio.
const { consultar } = require('../db');

async function indicadores() {
  const [operaciones] = await consultar(`
    SELECT NVL(SUM(operaciones_aprobadas), 0) AS aprobadas,
           NVL(SUM(operaciones_bloqueadas), 0) AS bloqueadas,
           NVL(SUM(monto_bs), 0)               AS monto_bs
      FROM combustible.v_rendimiento_estacion`);
  const [alertas] = await consultar(`
    SELECT NVL(SUM(total), 0) AS total, NVL(SUM(pendientes), 0) AS pendientes
      FROM combustible.v_resumen_anomalias`);
  const [corte] = await consultar(`
    SELECT MIN(dia) AS desde, MAX(dia) AS hasta FROM combustible.mv_ventas_estacion_dia`);
  return {
    aprobadas: operaciones.APROBADAS,
    bloqueadas: operaciones.BLOQUEADAS,
    montoBs: operaciones.MONTO_BS,
    alertas: alertas.TOTAL,
    pendientes: alertas.PENDIENTES,
    desde: corte.DESDE,
    hasta: corte.HASTA,
  };
}

function operacionesPorMes() {
  return consultar(`
    SELECT TO_CHAR(mes, 'YYYY-MM')     AS mes,
           SUM(operaciones_aprobadas)  AS aprobadas,
           SUM(operaciones_bloqueadas) AS bloqueadas
      FROM combustible.v_rendimiento_estacion
     GROUP BY mes
     ORDER BY mes`);
}

function alertasPorRegla() {
  return consultar(`
    SELECT codigo_regla,
           MAX(bloqueante)  AS bloqueante,
           SUM(total)       AS total,
           SUM(pendientes)  AS pendientes
      FROM combustible.v_resumen_anomalias
     GROUP BY codigo_regla
     ORDER BY total DESC`);
}

function estacionesConMasBloqueos(limite = 10) {
  return consultar(`
    SELECT estacion, departamento,
           SUM(operaciones_aprobadas)  AS aprobadas,
           SUM(operaciones_bloqueadas) AS bloqueadas
      FROM combustible.v_rendimiento_estacion
     GROUP BY id_estacion, estacion, departamento
     ORDER BY bloqueadas DESC, estacion
     FETCH FIRST :limite ROWS ONLY`, { limite });
}

function vehiculosConMasAlertas(limite = 10) {
  return consultar(`
    SELECT puesto, placa, nro_alertas, nro_alertas_altas, en_cargas_bloqueadas, ultima_alerta
      FROM combustible.v_ranking_vehiculos_alertas
     ORDER BY puesto, placa
     FETCH FIRST :limite ROWS ONLY`, { limite });
}

function alertasPendientesRecientes(limite = 10) {
  return consultar(`
    SELECT fecha_deteccion, codigo_regla, gravedad, estacion, departamento, placa
      FROM combustible.v_alertas_pendientes
     ORDER BY fecha_deteccion DESC, orden_gravedad
     FETCH FIRST :limite ROWS ONLY`, { limite });
}

// Alertas pendientes agrupadas (sin placas ni filas individuales): para el rol ANALISTA
function alertasPendientesAgrupadas(limite = 10) {
  return consultar(`
    SELECT codigo_regla, gravedad, estacion, departamento, COUNT(*) AS pendientes,
           MAX(fecha_deteccion) AS ultima
      FROM combustible.v_alertas_pendientes
     GROUP BY codigo_regla, gravedad, orden_gravedad, estacion, departamento
     ORDER BY orden_gravedad, pendientes DESC, estacion
     FETCH FIRST :limite ROWS ONLY`, { limite });
}

module.exports = {
  alertasPendientesAgrupadas,
  indicadores,
  operacionesPorMes,
  alertasPorRegla,
  estacionesConMasBloqueos,
  vehiculosConMasAlertas,
  alertasPendientesRecientes,
};
