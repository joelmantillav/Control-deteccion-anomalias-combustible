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
// Alertas y operaciones (v_alerta_detalle, v_historial_carga): las alertas no tienen combustible
const POR_UBICACION = { depto: 'departamento', idEstacion: 'id_estacion' };

// Rango de fechas ('YYYY-MM-DD', ambos incluidos) sobre una columna de fecha y hora
const EN_RANGO = (columna) =>
  `${columna} >= TO_DATE(:desde, 'YYYY-MM-DD') AND ${columna} < TO_DATE(:hasta, 'YYYY-MM-DD') + 1`;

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

// ---------- 7, 8 y 9 filtrados por departamento o estacion ----------
// Las vistas v_ind_anomalias_regla, v_ind_gestion_alertas y v_ind_comportamiento_temporal agregan
// todas las estaciones. Con un filtro de ubicacion se hace el mismo calculo sobre las vistas de
// detalle (v_alerta_detalle, v_historial_carga) restringidas a esa ubicacion; sin filtro, ambas
// formas dan el mismo resultado (comprobado contra las vistas v_ind_*).
const MES_DETECCION = "TRUNC(CAST(fecha_deteccion AS DATE), 'MM')";

function serieAnomaliasFiltrada(f) {
  const c = condiciones(f, POR_UBICACION);
  return consultar(`
    SELECT TO_CHAR(${MES_DETECCION}, 'YYYY-MM')                              AS mes,
           COUNT(*)                                                        AS total,
           SUM(CASE WHEN estado_transaccion = 'BLOQUEADA' THEN 1 ELSE 0 END) AS bloqueadas
      FROM combustible.v_alerta_detalle
     WHERE 1 = 1${c.sql}
     GROUP BY ${MES_DETECCION} ORDER BY 1`, c.binds);
}

function reglasDelMesFiltrada(f) {
  const c = condiciones(f, POR_UBICACION);
  return consultar(`
    SELECT codigo_regla, bloqueante, total, en_cargas_bloqueadas, porcentaje_bloqueo,
           participacion_porcentaje, variacion_porcentaje, puesto
      FROM (SELECT mes, codigo_regla, bloqueante, total, en_cargas_bloqueadas,
                   ROUND(en_cargas_bloqueadas / total * 100, 2)                   AS porcentaje_bloqueo,
                   ROUND(RATIO_TO_REPORT(total) OVER (PARTITION BY mes) * 100, 2) AS participacion_porcentaje,
                   ROUND((total / NULLIF(LAG(total) OVER (PARTITION BY codigo_regla ORDER BY mes), 0) - 1) * 100, 2)
                                                                                  AS variacion_porcentaje,
                   RANK() OVER (PARTITION BY mes ORDER BY total DESC)             AS puesto
              FROM (SELECT ${MES_DETECCION} AS mes, codigo_regla, MAX(bloqueante) AS bloqueante,
                           COUNT(*) AS total,
                           SUM(CASE WHEN estado_transaccion = 'BLOQUEADA' THEN 1 ELSE 0 END) AS en_cargas_bloqueadas
                      FROM combustible.v_alerta_detalle
                     WHERE 1 = 1${c.sql}
                     GROUP BY ${MES_DETECCION}, codigo_regla))
     WHERE mes = ${MES}
     ORDER BY puesto, codigo_regla`, { mes: f.mes, ...c.binds });
}

function serieGestionFiltrada(f) {
  const c = condiciones(f, POR_UBICACION);
  return consultar(`
    SELECT TO_CHAR(${MES_DETECCION}, 'YYYY-MM')                                  AS mes,
           COUNT(*)                                                            AS total,
           SUM(CASE WHEN estado_gestion <> 'PENDIENTE' THEN 1 ELSE 0 END)      AS revisadas,
           SUM(CASE WHEN estado_gestion = 'DESCARTADA' THEN 1 ELSE 0 END)      AS descartadas,
           SUM(CASE WHEN estado_gestion = 'PENDIENTE' THEN 1 ELSE 0 END)       AS pendientes,
           SUM(CASE WHEN estado_gestion = 'PENDIENTE'
                     AND fecha_deteccion < SYSTIMESTAMP - INTERVAL '7' DAY THEN 1 ELSE 0 END) AS pendientes_7
      FROM combustible.v_alerta_detalle
     WHERE 1 = 1${c.sql}
     GROUP BY ${MES_DETECCION} ORDER BY 1`, c.binds);
}

function gestionDelMesFiltrada(f) {
  const c = condiciones(f, POR_UBICACION);
  return consultar(`
    SELECT gravedad, total, pendientes, atendidas, descartadas, porcentaje_revisadas,
           porcentaje_falsos_positivos, horas_promedio_revision, pendientes_mas_7_dias,
           porcentaje_revisadas_mes_anterior
      FROM (SELECT mes, gravedad, total, pendientes, atendidas, descartadas,
                   ROUND((atendidas + descartadas) / total * 100, 2)                AS porcentaje_revisadas,
                   ROUND(descartadas / NULLIF(atendidas + descartadas, 0) * 100, 2) AS porcentaje_falsos_positivos,
                   horas_promedio_revision, pendientes_mas_7_dias,
                   LAG(ROUND((atendidas + descartadas) / total * 100, 2))
                     OVER (PARTITION BY gravedad ORDER BY mes)                      AS porcentaje_revisadas_mes_anterior
              FROM (SELECT ${MES_DETECCION} AS mes, gravedad, COUNT(*) AS total,
                           SUM(CASE WHEN estado_gestion = 'PENDIENTE'  THEN 1 ELSE 0 END) AS pendientes,
                           SUM(CASE WHEN estado_gestion = 'ATENDIDA'   THEN 1 ELSE 0 END) AS atendidas,
                           SUM(CASE WHEN estado_gestion = 'DESCARTADA' THEN 1 ELSE 0 END) AS descartadas,
                           ROUND(AVG((CAST(fecha_revision AS DATE) - CAST(fecha_deteccion AS DATE)) * 24), 1)
                                                                                          AS horas_promedio_revision,
                           SUM(CASE WHEN estado_gestion = 'PENDIENTE'
                                     AND fecha_deteccion < SYSTIMESTAMP - INTERVAL '7' DAY THEN 1 ELSE 0 END)
                                                                                          AS pendientes_mas_7_dias
                      FROM combustible.v_alerta_detalle
                     WHERE 1 = 1${c.sql}
                     GROUP BY ${MES_DETECCION}, gravedad))
     WHERE mes = ${MES}
     ORDER BY CASE gravedad WHEN 'ALTA' THEN 1 WHEN 'MEDIA' THEN 2 ELSE 3 END`, { mes: f.mes, ...c.binds });
}

// Operaciones por mes, dia de la semana y hora, y cuantas tuvieron al menos una alerta
const FRANJAS_FILTRADAS = (where) => `
  SELECT TRUNC(CAST(h.fecha_hora AS DATE), 'MM')                                          AS mes,
         TRUNC(CAST(h.fecha_hora AS DATE)) - TRUNC(CAST(h.fecha_hora AS DATE), 'IW') + 1 AS dia_semana,
         EXTRACT(HOUR FROM h.fecha_hora)                                                  AS hora,
         COUNT(*)                                                                         AS operaciones,
         COUNT(a.id_transaccion)                                                          AS operaciones_con_alerta,
         SUM(CASE WHEN a.id_transaccion IS NOT NULL AND h.estado = 'BLOQUEADA' THEN 1 ELSE 0 END) AS bloqueadas
    FROM combustible.v_historial_carga h
    LEFT JOIN (SELECT DISTINCT id_transaccion FROM combustible.v_alerta_detalle
                WHERE id_transaccion IS NOT NULL) a ON a.id_transaccion = h.id_transaccion
   WHERE 1 = 1${where}
   GROUP BY TRUNC(CAST(h.fecha_hora AS DATE), 'MM'),
            TRUNC(CAST(h.fecha_hora AS DATE)) - TRUNC(CAST(h.fecha_hora AS DATE), 'IW') + 1,
            EXTRACT(HOUR FROM h.fecha_hora)`;

function serieTemporalFiltrada(f) {
  const c = condiciones(f, { depto: 'h.departamento', idEstacion: 'h.id_estacion' });
  return consultar(`
    SELECT TO_CHAR(mes, 'YYYY-MM') AS mes, SUM(operaciones) AS operaciones, SUM(operaciones_con_alerta) AS con_alerta
      FROM (${FRANJAS_FILTRADAS(c.sql)})
     GROUP BY mes ORDER BY mes`, c.binds);
}

function franjasDelMesFiltrada(f) {
  const c = condiciones(f, { depto: 'h.departamento', idEstacion: 'h.id_estacion' });
  return consultar(`
    SELECT dia_semana, hora, operaciones, operaciones_con_alerta, bloqueadas,
           ROUND(operaciones_con_alerta / operaciones * 100, 2)  AS tasa_alerta_porcentaje,
           RANK() OVER (ORDER BY operaciones_con_alerta DESC)    AS puesto
      FROM (${FRANJAS_FILTRADAS(`${c.sql} AND h.fecha_hora >= ${MES} AND h.fecha_hora < ADD_MONTHS(${MES}, 1)`)})`,
  { mes: f.mes, ...c.binds });
}

// ---------- Detalle por vehiculo en un rango de fechas (datos individuales: no para el ANALISTA) ----------
// Filtros de las operaciones: ubicacion, combustible, tipo y categoria. Los vehiculos extranjeros
// sin ficha no tienen categoria: la opcion SIN_FICHA los busca por categoria vacia.
function condicionesVehiculo(f) {
  const { categoria, ...resto } = f;
  const c = condiciones(resto, {
    depto: 'departamento', idEstacion: 'id_estacion', combustible: 'combustible', tipo: 'tipo_vehiculo',
  });
  if (categoria === 'SIN_FICHA') c.sql += ' AND categoria_cilindrada IS NULL';
  else if (categoria) { c.sql += ' AND categoria_cilindrada = :categoria'; c.binds.categoria = categoria; }
  return c;
}

// Ranking de vehiculos por volumen aprobado en el rango (desafio del examen: "top 10 en 30 dias")
function rankingVehiculosRango(f, limite = 10) {
  const c = condicionesVehiculo(f);
  return consultar(`
    SELECT r.puesto, r.placa, vd.tipo_vehiculo, vd.categoria_cilindrada, vd.capacidad_tanque, r.unidad,
           r.cargas, r.bloqueadas, r.volumen, r.carga_maxima, r.estaciones,
           (SELECT COUNT(*) FROM combustible.v_alerta_detalle a
             WHERE a.id_vehiculo = r.id_vehiculo AND ${EN_RANGO('a.fecha_hora_transaccion')}) AS alertas
      FROM (SELECT id_vehiculo, placa, MAX(unidad) AS unidad, COUNT(*) AS cargas,
                   SUM(CASE WHEN estado = 'BLOQUEADA' THEN 1 ELSE 0 END)              AS bloqueadas,
                   SUM(CASE WHEN estado = 'APROBADA' THEN cantidad_total ELSE 0 END)  AS volumen,
                   MAX(cantidad_total)                                                AS carga_maxima,
                   COUNT(DISTINCT id_estacion)                                        AS estaciones,
                   RANK() OVER (ORDER BY SUM(CASE WHEN estado = 'APROBADA' THEN cantidad_total ELSE 0 END) DESC)
                                                                                      AS puesto
              FROM combustible.v_historial_carga
             WHERE tipo_transaccion = 'VEHICULAR' AND ${EN_RANGO('fecha_hora')}${c.sql}
             GROUP BY id_vehiculo, placa) r
      JOIN combustible.v_vehiculo_detalle vd ON vd.id_vehiculo = r.id_vehiculo
     WHERE r.puesto <= :limite
     ORDER BY r.puesto, r.placa`, { desde: f.desde, hasta: f.hasta, limite, ...c.binds });
}

// La placa es unica por pais: puede haber mas de un vehiculo con la misma placa
function fichasVehiculo(placa) {
  return consultar(`
    SELECT id_vehiculo, placa, pais_placa, es_extranjero, tipo_vehiculo, marca, modelo, anio_fabricacion,
           cilindrada, categoria_cilindrada, capacidad_tanque, combustible_ficha, propietario, con_beneficio
      FROM combustible.v_vehiculo_detalle
     WHERE placa = :placa
     ORDER BY pais_placa`, { placa });
}

// Las operaciones del vehiculo se buscan por placa y pais (columnas de la vista) y no por
// id_vehiculo: con el acceso por fila activo, el filtro por id_vehiculo de v_historial_carga
// tarda unos 450 ms y el de placa y pais unos 50 ms (mismo resultado: la placa es unica por pais).
const DEL_VEHICULO = 'placa = :placa AND pais_placa = :pais';
const bindsVehiculo = (v, f) => ({ placa: v.PLACA, pais: v.PAIS_PLACA, desde: f.desde, hasta: f.hasta });

// Totales del vehiculo en el rango (todas sus operaciones, sin otros filtros)
async function resumenVehiculoRango(v, f) {
  const [[r], [a]] = await Promise.all([
    consultar(`
      SELECT COUNT(*)                                                                  AS cargas,
             NVL(SUM(CASE WHEN estado = 'BLOQUEADA' THEN 1 ELSE 0 END), 0)             AS bloqueadas,
             NVL(SUM(CASE WHEN estado = 'APROBADA' THEN cantidad_total ELSE 0 END), 0) AS volumen,
             MAX(cantidad_total)                                                       AS carga_maxima,
             COUNT(DISTINCT id_estacion)                                               AS estaciones,
             MAX(unidad)                                                               AS unidad
        FROM combustible.v_historial_carga
       WHERE ${DEL_VEHICULO} AND ${EN_RANGO('fecha_hora')}`, bindsVehiculo(v, f)),
    consultar(`
      SELECT COUNT(*) AS alertas
        FROM combustible.v_alerta_detalle
       WHERE id_vehiculo = :idVehiculo AND ${EN_RANGO('fecha_hora_transaccion')}`,
    { idVehiculo: v.ID_VEHICULO, desde: f.desde, hasta: f.hasta }),
  ]);
  return { ...r, ALERTAS: a.ALERTAS };
}

// Operaciones del vehiculo con las reglas que incumplio cada una. Se leen por separado y se unen
// aqui: unidas en una sola consulta, el optimizador elige un plan mucho peor con el acceso por fila.
async function operacionesVehiculoRango(v, f, limite = 100) {
  const [operaciones, alertas] = await Promise.all([
    consultar(`
      SELECT id_transaccion, nro_ticket, TO_CHAR(fecha_hora, 'YYYY-MM-DD HH24:MI') AS fecha_hora, estacion,
             departamento, combustible, unidad, cantidad_total, estado
        FROM combustible.v_historial_carga
       WHERE ${DEL_VEHICULO} AND ${EN_RANGO('fecha_hora')}
       ORDER BY fecha_hora DESC
       FETCH FIRST :limite ROWS ONLY`, { ...bindsVehiculo(v, f), limite }),
    consultar(`
      SELECT id_transaccion, codigo_regla
        FROM combustible.v_alerta_detalle
       WHERE id_vehiculo = :idVehiculo AND ${EN_RANGO('fecha_hora_transaccion')}
       ORDER BY codigo_regla`, { idVehiculo: v.ID_VEHICULO, desde: f.desde, hasta: f.hasta }),
  ]);
  const porOperacion = new Map();
  for (const al of alertas) {
    porOperacion.set(al.ID_TRANSACCION, [...(porOperacion.get(al.ID_TRANSACCION) || []), al.CODIGO_REGLA]);
  }
  return operaciones.map((o) => ({ ...o, ALERTAS: porOperacion.get(o.ID_TRANSACCION) || [] }));
}

module.exports = {
  serieAnomaliasFiltrada,
  reglasDelMesFiltrada,
  serieGestionFiltrada,
  gestionDelMesFiltrada,
  serieTemporalFiltrada,
  franjasDelMesFiltrada,
  rankingVehiculosRango,
  fichasVehiculo,
  resumenVehiculoRango,
  operacionesVehiculoRango,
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
