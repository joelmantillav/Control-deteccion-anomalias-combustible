// Lecturas de alertas (solo vistas, parametros enlazados) y su revision (pkg_seguimiento).
//  * Bandeja y detalle: v_alerta_detalle (FISCALIZADOR y ADMIN).
//  * Resumen: v_resumen_alerta_estado, sin placas ni tickets (ANALISTA).
const db = require('../db');

// Orden de la bandeja: mas graves primero y, dentro de la misma gravedad, las mas antiguas
const ORDEN = 'ORDER BY orden_gravedad, fecha_deteccion, id_alerta';

function condiciones(f) {
  const where = [];
  const binds = {};
  if (f.estado) { where.push('estado_gestion = :estado'); binds.estado = f.estado; }
  if (f.gravedad) { where.push('gravedad = :gravedad'); binds.gravedad = f.gravedad; }
  if (f.regla) { where.push('codigo_regla = :regla'); binds.regla = f.regla; }
  if (f.idEstacion) { where.push('id_estacion = :idEstacion'); binds.idEstacion = f.idEstacion; }
  if (f.desde) { where.push("fecha_deteccion >= TO_DATE(:desde, 'YYYY-MM-DD')"); binds.desde = f.desde; }
  if (f.hasta) { where.push("fecha_deteccion < TO_DATE(:hasta, 'YYYY-MM-DD') + 1"); binds.hasta = f.hasta; }
  return { donde: where.length ? `WHERE ${where.join(' AND ')}` : '', binds };
}

async function reglas() {
  return (await db.consultar('SELECT codigo_regla FROM combustible.v_catalogo_regla_alerta ORDER BY codigo_regla')).map(db.aCamel);
}

async function estaciones() {
  return (await db.consultar('SELECT id_estacion, nombre FROM combustible.v_gestion_estaciones ORDER BY nombre')).map(db.aCamel);
}

async function contar(f) {
  const { donde, binds } = condiciones(f);
  const filas = await db.consultar(`SELECT COUNT(*) AS n FROM combustible.v_alerta_detalle ${donde}`, binds);
  return filas[0].N;
}

async function listar(f, salto, tam) {
  const { donde, binds } = condiciones(f);
  const filas = await db.consultar(
    `SELECT id_alerta, codigo_regla, gravedad, bloqueante, estado_gestion, fecha_deteccion, valor_observado,
            valor_umbral, periodo_inicio, id_transaccion, nro_ticket, estacion, placa
       FROM combustible.v_alerta_detalle ${donde} ${ORDEN}
      OFFSET :salto ROWS FETCH NEXT :tam ROWS ONLY`, { ...binds, salto, tam });
  return filas.map(db.aCamel);
}

async function detalle(idAlerta) {
  const filas = await db.consultar(
    `SELECT id_alerta, codigo_regla, gravedad, bloqueante, evaluacion, estado_gestion, resultado_revision,
            fecha_deteccion, valor_observado, valor_umbral, periodo_inicio, descripcion, id_transaccion, nro_ticket,
            estado_transaccion, fecha_hora_transaccion, estacion, departamento, placa, revisado_por, fecha_revision,
            observacion_revision
       FROM combustible.v_alerta_detalle WHERE id_alerta = :idAlerta`, { idAlerta });
  return filas[0] ? db.aCamel(filas[0]) : null;
}

// Revision: la identidad es la de la sesion y la fecha la pone Oracle. Sin COMMIT en la base: confirma la app.
async function revisar(idUsuario, idAlerta, resultado, observacion) {
  await db.ejecutar(
    'BEGIN combustible.pkg_seguimiento.p_revisar(:u, :a, :r, :o); END;',
    { u: idUsuario, a: idAlerta, r: resultado, o: observacion || null },
    { confirmar: true });
}

// Totales por estado (ANALISTA y cabecera de la bandeja)
async function totalesPorEstado(f) {
  const { donde, binds } = condiciones({ ...f, estado: '' });
  const filas = await db.consultar(
    `SELECT estado_gestion, COUNT(*) AS n FROM combustible.v_alerta_detalle ${donde} GROUP BY estado_gestion`, binds);
  const t = { PENDIENTE: 0, ATENDIDA: 0, DESCARTADA: 0 };
  filas.forEach((r) => { t[r.ESTADO_GESTION] = r.N; });
  return t;
}

// ---- Resumen del analista (vista agregada) ----
function condicionesResumen(f) {
  const where = [];
  const binds = {};
  if (f.gravedad) { where.push('gravedad = :gravedad'); binds.gravedad = f.gravedad; }
  if (f.regla) { where.push('codigo_regla = :regla'); binds.regla = f.regla; }
  if (f.idEstacion) { where.push('id_estacion = :idEstacion'); binds.idEstacion = f.idEstacion; }
  if (f.desde) { where.push("dia >= TO_DATE(:desde, 'YYYY-MM-DD')"); binds.desde = f.desde; }
  if (f.hasta) { where.push("dia <= TO_DATE(:hasta, 'YYYY-MM-DD')"); binds.hasta = f.hasta; }
  return { donde: where.length ? `WHERE ${where.join(' AND ')}` : '', binds };
}

async function resumenPorRegla(f) {
  const { donde, binds } = condicionesResumen(f);
  const filas = await db.consultar(
    `SELECT codigo_regla, gravedad, bloqueante, SUM(total) AS total, SUM(pendientes) AS pendientes,
            SUM(atendidas) AS atendidas, SUM(descartadas) AS descartadas
       FROM combustible.v_resumen_alerta_estado ${donde}
      GROUP BY codigo_regla, gravedad, orden_gravedad, bloqueante ORDER BY orden_gravedad, total DESC, codigo_regla`, binds);
  return filas.map(db.aCamel);
}

async function resumenPorEstacion(f) {
  const { donde, binds } = condicionesResumen(f);
  const filas = await db.consultar(
    `SELECT estacion, SUM(total) AS total, SUM(pendientes) AS pendientes, SUM(atendidas) AS atendidas,
            SUM(descartadas) AS descartadas
       FROM combustible.v_resumen_alerta_estado ${donde}
      GROUP BY id_estacion, estacion ORDER BY pendientes DESC, total DESC, estacion
      FETCH FIRST 15 ROWS ONLY`, binds);
  return filas.map(db.aCamel);
}

async function totalesResumen(f) {
  const { donde, binds } = condicionesResumen(f);
  const filas = await db.consultar(
    `SELECT NVL(SUM(total), 0) AS total, NVL(SUM(pendientes), 0) AS pendientes, NVL(SUM(atendidas), 0) AS atendidas,
            NVL(SUM(descartadas), 0) AS descartadas FROM combustible.v_resumen_alerta_estado ${donde}`, binds);
  return db.aCamel(filas[0]);
}

module.exports = {
  reglas, estaciones, contar, listar, detalle, revisar, totalesPorEstado,
  resumenPorRegla, resumenPorEstacion, totalesResumen,
};
