// Repositorio del dashboard: solo lee vistas del esquema combustible.
// Las reglas y los calculos viven en la base (vistas v_ind_*, seccion G de 05_vistas.sql);
// aqui solo se filtra y se agrupa por mes para la tendencia y la comparacion.
//
// Los meses y semanas viajan como texto ('YYYY-MM', 'YYYY-MM-DD') para no depender de la zona
// horaria del proceso de Node.
const { consultar } = require('../db');

const MES = "TO_DATE(:mes, 'YYYY-MM')";
const EN_MES = `semana >= ${MES} AND semana < ADD_MONTHS(${MES}, 1)`;

// Condiciones de filtro: solo las que vienen con valor. Los nombres de columna son constantes
// de este archivo (nunca del usuario); los valores van siempre como bind.
function condiciones(f, columnas) {
  const where = [];
  const binds = {};
  for (const [clave, columna] of Object.entries(columnas)) {
    if (f[clave] !== null && f[clave] !== undefined) {
      where.push(`${columna} = :${clave}`);
      binds[clave] = f[clave];
    }
  }
  return { sql: where.map((w) => ` AND ${w}`).join(''), binds };
}

const POR_ESTACION = { depto: 'departamento', idEstacion: 'id_estacion', combustible: 'combustible' };

// ---------- Opciones de los filtros (tipo y categoria salen de las filas de consumo) ----------
async function opciones() {
  const [meses, estaciones, combustibles, [corte]] = await Promise.all([
    consultar(`SELECT DISTINCT TO_CHAR(TRUNC(dia, 'MM'), 'YYYY-MM') AS mes
                 FROM combustible.mv_ventas_estacion_dia ORDER BY mes`),
    consultar(`SELECT DISTINCT id_estacion, estacion, departamento
                 FROM combustible.v_ind_autonomia ORDER BY departamento, estacion`),
    consultar(`SELECT DISTINCT combustible FROM combustible.v_ind_autonomia ORDER BY combustible`),
    consultar(`SELECT TO_CHAR(MIN(dia), 'YYYY-MM-DD') AS desde, TO_CHAR(MAX(dia), 'YYYY-MM-DD') AS hasta
                 FROM combustible.mv_ventas_estacion_dia`),
  ]);
  return {
    meses: meses.map((m) => m.MES),
    estaciones: estaciones.map((e) => ({ id: e.ID_ESTACION, nombre: e.ESTACION, depto: e.DEPARTAMENTO })),
    departamentos: [...new Set(estaciones.map((e) => e.DEPARTAMENTO))].sort(),
    combustibles: combustibles.map((c) => c.COMBUSTIBLE),
    desde: corte.DESDE,
    hasta: corte.HASTA,
  };
}

// ---------- Resumen general (todo el periodo, sin filtros) ----------
async function indicadores() {
  const [operaciones] = await consultar(`
    SELECT NVL(SUM(operaciones_aprobadas), 0) AS aprobadas,
           NVL(SUM(operaciones_bloqueadas), 0) AS bloqueadas,
           NVL(SUM(monto_bs), 0)               AS monto_bs
      FROM combustible.v_rendimiento_estacion`);
  const [alertas] = await consultar(`
    SELECT NVL(SUM(total), 0) AS total, NVL(SUM(pendientes), 0) AS pendientes
      FROM combustible.v_resumen_anomalias`);
  return {
    aprobadas: operaciones.APROBADAS,
    bloqueadas: operaciones.BLOQUEADAS,
    montoBs: operaciones.MONTO_BS,
    alertas: alertas.TOTAL,
    pendientes: alertas.PENDIENTES,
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

// ---------- Situaciones criticas (estado actual) ----------
function situacionesCriticas(f) {
  const c = condiciones(f, POR_ESTACION);
  return consultar(`
    SELECT tipo, id_estacion, estacion, departamento, combustible, valor,
           TO_CHAR(fecha, 'YYYY-MM-DD') AS fecha
      FROM combustible.v_situaciones_criticas
     WHERE 1 = 1${c.sql}
     ORDER BY CASE tipo WHEN 'AUTONOMIA_INCONSISTENTE' THEN 1 WHEN 'AUTONOMIA_CRITICA' THEN 2
                        WHEN 'DESBALANCE_YPFB' THEN 3 WHEN 'VENTAS_INUSUALES' THEN 4 ELSE 5 END,
              valor DESC NULLS LAST, estacion`, c.binds);
}

// ---------- 1 y 2. Consumo por tipo de vehiculo y cilindrada ----------
// Las dos vistas devuelven pocas filas (mes x tipo x categoria) pero calcularlas recorre todo el
// historial: se leen completas una vez y el servicio las filtra y agrupa en memoria.
function filasSobreEsperado() {
  return consultar(`
    SELECT TO_CHAR(mes, 'YYYY-MM') AS mes, tipo_vehiculo, categoria_cilindrada, nro_vehiculos,
           vehiculos_sobre_50, porcentaje_sobre_50, variacion_puntos, puesto
      FROM combustible.v_ind_consumo_sobre_esperado`);
}

function filasCilindrada() {
  return consultar(`
    SELECT TO_CHAR(mes, 'YYYY-MM') AS mes, tipo_vehiculo, categoria_cilindrada, nro_vehiculos,
           consumo_real, consumo_esperado, promedio_diario_real, promedio_diario_esperado,
           porcentaje_sobre_esperado, participacion_porcentaje, variacion_porcentaje, puesto
      FROM combustible.v_ind_consumo_cilindrada`);
}

// ---------- 3. Concentracion por persona ----------
function serieConcentracion() {
  return consultar(`
    SELECT TO_CHAR(semana, 'YYYY-MM-DD') AS semana, semana_completa, personas_activas,
           personas_sobre_umbral, porcentaje_sobre_umbral, max_vehiculos, variacion
      FROM combustible.v_ind_concentracion_propietario
     ORDER BY semana`);
}

// Personas del mes (datos personales: no se usa para el ANALISTA)
function personasConcentracion(f, limite = 8) {
  return consultar(`
    SELECT TO_CHAR(semana, 'YYYY-MM-DD') AS semana, persona, nro_vehiculos, nro_cargas, cantidad_total, umbral
      FROM combustible.v_concentracion_persona_semana
     WHERE ${EN_MES}
     ORDER BY nro_vehiculos DESC, cantidad_total DESC, semana
     FETCH FIRST :limite ROWS ONLY`, { mes: f.mes, limite });
}

// ---------- 4. Control volumetrico (YPFB) ----------
function serieVolumetrico(f) {
  const c = condiciones(f, POR_ESTACION);
  return consultar(`
    SELECT TO_CHAR(TRUNC(semana, 'MM'), 'YYYY-MM')                    AS mes,
           SUM(CASE WHEN con_alerta_desbalance = 'S' THEN 1 ELSE 0 END) AS desbalances,
           COUNT(*)                                                    AS controles
      FROM combustible.v_ind_control_volumetrico
     WHERE 1 = 1${c.sql}
     GROUP BY TRUNC(semana, 'MM') ORDER BY 1`, c.binds);
}

function rankingVolumetrico(f, limite = 8) {
  const c = condiciones(f, POR_ESTACION);
  return consultar(`
    SELECT TO_CHAR(semana, 'YYYY-MM-DD') AS semana, estacion, departamento, combustible,
           disponible, vendido, porcentaje_vendido, porcentaje_semana_anterior, con_alerta_desbalance
      FROM combustible.v_ind_control_volumetrico
     WHERE ${EN_MES}${c.sql}
     ORDER BY con_alerta_desbalance DESC, porcentaje_vendido DESC NULLS LAST, estacion
     FETCH FIRST :limite ROWS ONLY`, { mes: f.mes, limite, ...c.binds });
}

// ---------- 5. Autonomia de estaciones (estado actual) ----------
function nivelesAutonomia(f) {
  const c = condiciones(f, POR_ESTACION);
  return consultar(`
    SELECT nivel, COUNT(*) AS cantidad
      FROM combustible.v_ind_autonomia
     WHERE 1 = 1${c.sql}
     GROUP BY nivel`, c.binds);
}

function rankingAutonomia(f, limite = 8) {
  const c = condiciones(f, POR_ESTACION);
  return consultar(`
    SELECT estacion, departamento, combustible, saldo_actual, capacidad, porcentaje_ocupacion,
           promedio_diario_7d, dias_autonomia, dias_criticos, dias_bajos, nivel, puesto
      FROM combustible.v_ind_autonomia
     WHERE 1 = 1${c.sql}
     ORDER BY puesto, estacion
     FETCH FIRST :limite ROWS ONLY`, { limite, ...c.binds });
}

// ---------- 6. Incremento inusual de ventas ----------
function serieVentas(f) {
  const c = condiciones(f, POR_ESTACION);
  return consultar(`
    SELECT TO_CHAR(TRUNC(semana, 'MM'), 'YYYY-MM')       AS mes,
           SUM(CASE WHEN inusual = 'S' THEN 1 ELSE 0 END) AS inusuales,
           COUNT(*)                                      AS controles
      FROM combustible.v_ind_incremento_ventas
     WHERE 1 = 1${c.sql}
     GROUP BY TRUNC(semana, 'MM') ORDER BY 1`, c.binds);
}

function rankingVentas(f, limite = 8) {
  const c = condiciones(f, POR_ESTACION);
  return consultar(`
    SELECT TO_CHAR(semana, 'YYYY-MM-DD') AS semana, estacion, departamento, combustible,
           vendido, promedio_4_semanas, variacion_porcentaje, umbral_porcentaje, inusual
      FROM combustible.v_ind_incremento_ventas
     WHERE ${EN_MES} AND variacion_porcentaje IS NOT NULL${c.sql}
     ORDER BY variacion_porcentaje DESC, estacion
     FETCH FIRST :limite ROWS ONLY`, { mes: f.mes, limite, ...c.binds });
}

// ---------- 7. Anomalias por regla y bloqueos ----------
function serieAnomalias() {
  return consultar(`
    SELECT TO_CHAR(mes, 'YYYY-MM')   AS mes,
           SUM(total)                AS total,
           SUM(en_cargas_bloqueadas) AS bloqueadas
      FROM combustible.v_ind_anomalias_regla
     GROUP BY mes ORDER BY mes`);
}

function reglasDelMes(f) {
  return consultar(`
    SELECT codigo_regla, bloqueante, total, en_cargas_bloqueadas, porcentaje_bloqueo,
           participacion_porcentaje, variacion_porcentaje, puesto
      FROM combustible.v_ind_anomalias_regla
     WHERE mes = ${MES}
     ORDER BY puesto, codigo_regla`, { mes: f.mes });
}

// ---------- 8. Gestion de alertas ----------
function serieGestion() {
  return consultar(`
    SELECT TO_CHAR(mes, 'YYYY-MM')        AS mes,
           SUM(total)                     AS total,
           SUM(atendidas + descartadas)   AS revisadas,
           SUM(descartadas)               AS descartadas,
           SUM(pendientes)                AS pendientes,
           SUM(pendientes_mas_7_dias)     AS pendientes_7
      FROM combustible.v_ind_gestion_alertas
     GROUP BY mes ORDER BY mes`);
}

function gestionDelMes(f) {
  return consultar(`
    SELECT gravedad, total, pendientes, atendidas, descartadas, porcentaje_revisadas,
           porcentaje_falsos_positivos, horas_promedio_revision, pendientes_mas_7_dias,
           porcentaje_revisadas_mes_anterior
      FROM combustible.v_ind_gestion_alertas
     WHERE mes = ${MES}
     ORDER BY CASE gravedad WHEN 'ALTA' THEN 1 WHEN 'MEDIA' THEN 2 ELSE 3 END`, { mes: f.mes });
}

// ---------- 9. Comportamiento temporal ----------
function serieTemporal() {
  return consultar(`
    SELECT TO_CHAR(mes, 'YYYY-MM')     AS mes,
           SUM(operaciones)            AS operaciones,
           SUM(operaciones_con_alerta) AS con_alerta
      FROM combustible.v_ind_comportamiento_temporal
     GROUP BY mes ORDER BY mes`);
}

function franjasDelMes(f) {
  return consultar(`
    SELECT dia_semana, hora, operaciones, operaciones_con_alerta, bloqueadas,
           tasa_alerta_porcentaje, puesto
      FROM combustible.v_ind_comportamiento_temporal
     WHERE mes = ${MES}`, { mes: f.mes });
}

module.exports = {
  opciones,
  indicadores,
  operacionesPorMes,
  estacionesConMasBloqueos,
  vehiculosConMasAlertas,
  alertasPendientesRecientes,
  alertasPendientesAgrupadas,
  situacionesCriticas,
  filasSobreEsperado,
  filasCilindrada,
  serieConcentracion,
  personasConcentracion,
  serieVolumetrico,
  rankingVolumetrico,
  nivelesAutonomia,
  rankingAutonomia,
  serieVentas,
  rankingVentas,
  serieAnomalias,
  reglasDelMes,
  serieGestion,
  gestionDelMes,
  serieTemporal,
  franjasDelMes,
};
