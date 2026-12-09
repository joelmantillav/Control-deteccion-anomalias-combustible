// Lecturas del historial de consumo (solo vistas, parametros enlazados). Hay dos familias:
//  * individual: v_historial_carga, una fila por operacion (OPERADOR de su estacion, ADMIN y FISCALIZADOR);
//  * resumen: vistas v_resumen_*_dia, ya agregadas y sin personas, placas ni tickets (ANALISTA).
// Una fila de v_historial_carga es una operacion (no se une con alertas), asi que contar y sumar aqui
// no duplica nada aunque la operacion haya activado varias reglas.
const db = require('../db');

// Texto para LIKE sin que el usuario pueda poner comodines
const patron = (q) => `%${q.toLowerCase().replace(/[\\%_]/g, '\\$&')}%`;

const hoy = async () => (await db.consultar("SELECT TO_CHAR(SYSDATE, 'YYYY-MM-DD') AS hoy FROM dual"))[0].HOY;

async function estaciones() {
  const filas = await db.consultar('SELECT id_estacion, nombre FROM combustible.v_gestion_estaciones ORDER BY nombre');
  return filas.map(db.aCamel);
}

async function combustibles(idEstacion = null) {
  const filas = idEstacion
    ? await db.consultar(
      `SELECT id_combustible, combustible, unidad FROM combustible.v_catalogo_combustible_estacion
        WHERE id_estacion = :idEstacion ORDER BY combustible`, { idEstacion })
    : await db.consultar(
      `SELECT DISTINCT id_combustible, combustible, unidad FROM combustible.v_catalogo_combustible_estacion
        ORDER BY combustible`);
  return filas.map(db.aCamel);
}

// ---------- Historial individual ----------
function condicionesIndividual(f) {
  const where = [];
  const binds = {};
  if (f.desde) { where.push("fecha_hora >= TO_DATE(:desde, 'YYYY-MM-DD')"); binds.desde = f.desde; }
  if (f.hasta) { where.push("fecha_hora < TO_DATE(:hasta, 'YYYY-MM-DD') + 1"); binds.hasta = f.hasta; }
  if (f.idEstacion) { where.push('id_estacion = :idEstacion'); binds.idEstacion = f.idEstacion; }
  if (f.idCombustible) { where.push('id_combustible = :idCombustible'); binds.idCombustible = f.idCombustible; }
  if (f.placa) { where.push("UPPER(placa) LIKE :placa ESCAPE '\\'"); binds.placa = patron(f.placa).toUpperCase(); }
  if (f.persona) {
    where.push(`id_persona IN (SELECT id_persona FROM combustible.v_gestion_personas
                                WHERE LOWER(nombre_completo) LIKE :persona ESCAPE '\\'
                                   OR LOWER(documento) LIKE :persona ESCAPE '\\')`);
    binds.persona = patron(f.persona);
  }
  if (f.estado) { where.push('estado = :estado'); binds.estado = f.estado; }
  if (f.tipo) { where.push('tipo_transaccion = :tipo'); binds.tipo = f.tipo; }
  return { donde: where.length ? `WHERE ${where.join(' AND ')}` : '', binds };
}

// Totales del conjunto filtrado, separados por unidad (litros y m3 nunca se suman).
// Consumo = solo APROBADAS; lo solicitado en las BLOQUEADAS va aparte.
async function totalesIndividual(f) {
  const { donde, binds } = condicionesIndividual(f);
  const filas = await db.consultar(
    `SELECT unidad,
            SUM(CASE WHEN estado = 'APROBADA'  THEN 1 ELSE 0 END)                AS aprobadas,
            SUM(CASE WHEN estado = 'BLOQUEADA' THEN 1 ELSE 0 END)                AS bloqueadas,
            SUM(CASE WHEN estado = 'APROBADA'  THEN cantidad_total ELSE 0 END)   AS despachado,
            SUM(CASE WHEN estado = 'BLOQUEADA' THEN cantidad_total ELSE 0 END)   AS bloqueado
       FROM combustible.v_historial_carga ${donde}
      GROUP BY unidad ORDER BY unidad`, binds);
  return filas.map(db.aCamel);
}

async function listarIndividual(f, desde, tam) {
  const { donde, binds } = condicionesIndividual(f);
  const filas = await db.consultar(
    `SELECT nro_ticket, fecha_hora, estacion, placa, tipo_transaccion, persona, combustible, unidad,
            cantidad_total, estado, id_estacion
       FROM combustible.v_historial_carga ${donde}
      ORDER BY fecha_hora DESC, id_transaccion DESC
      OFFSET :salto ROWS FETCH NEXT :tam ROWS ONLY`, { ...binds, salto: desde, tam });
  return filas.map(db.aCamel);
}

// ---------- Resumen (analista) ----------
function condicionesResumen(f) {
  const where = [];
  const binds = {};
  if (f.desde) { where.push("dia >= TO_DATE(:desde, 'YYYY-MM-DD')"); binds.desde = f.desde; }
  if (f.hasta) { where.push("dia <= TO_DATE(:hasta, 'YYYY-MM-DD')"); binds.hasta = f.hasta; }
  if (f.idEstacion) { where.push('id_estacion = :idEstacion'); binds.idEstacion = f.idEstacion; }
  if (f.idCombustible) { where.push('id_combustible = :idCombustible'); binds.idCombustible = f.idCombustible; }
  return { donde: where.length ? `WHERE ${where.join(' AND ')}` : '', binds };
}

// El periodo sale de una lista cerrada, nunca del texto del usuario
const PERIODO = { mes: "TRUNC(dia, 'MM')", dia: 'dia' };

async function contarPeriodos(f) {
  const { donde, binds } = condicionesResumen(f);
  const [fila] = await db.consultar(
    `SELECT COUNT(*) AS total FROM (
       SELECT 1 FROM combustible.v_resumen_operaciones_dia ${donde}
        GROUP BY ${PERIODO[f.agrupar]}, id_estacion, id_combustible)`, binds);
  return fila.TOTAL;
}

async function resumenPeriodos(f, desde, tam) {
  const { donde, binds } = condicionesResumen(f);
  const filas = await db.consultar(
    `SELECT ${PERIODO[f.agrupar]} AS periodo, estacion, combustible, unidad,
            SUM(aprobadas) AS aprobadas, SUM(bloqueadas) AS bloqueadas, SUM(volumen_despachado) AS despachado
       FROM combustible.v_resumen_operaciones_dia ${donde}
      GROUP BY ${PERIODO[f.agrupar]}, id_estacion, estacion, id_combustible, combustible, unidad
      ORDER BY periodo DESC, estacion, combustible
      OFFSET :salto ROWS FETCH NEXT :tam ROWS ONLY`, { ...binds, salto: desde, tam });
  return filas.map(db.aCamel);
}

async function totalesResumen(f) {
  const { donde, binds } = condicionesResumen(f);
  const filas = await db.consultar(
    `SELECT unidad, SUM(aprobadas) AS aprobadas, SUM(bloqueadas) AS bloqueadas, SUM(volumen_despachado) AS despachado
       FROM combustible.v_resumen_operaciones_dia ${donde}
      GROUP BY unidad ORDER BY unidad`, binds);
  return filas.map(db.aCamel);
}

// Por regla: una operacion con varias reglas aparece en cada una, asi que estas filas no se suman entre si
async function reglasResumen(f) {
  const { donde, binds } = condicionesResumen(f);
  const filas = await db.consultar(
    `SELECT codigo_regla, MAX(bloqueante) AS bloqueante, SUM(operaciones) AS operaciones,
            SUM(aprobadas) AS aprobadas, SUM(bloqueadas) AS bloqueadas
       FROM combustible.v_resumen_reglas_dia ${donde}
      GROUP BY codigo_regla ORDER BY operaciones DESC, codigo_regla`, binds);
  return filas.map(db.aCamel);
}

async function operacionesConAlerta(f) {
  const { donde, binds } = condicionesResumen(f);
  const [fila] = await db.consultar(
    `SELECT NVL(SUM(operaciones_con_alerta), 0) AS total, NVL(SUM(bloqueadas_con_alerta), 0) AS bloqueadas
       FROM combustible.v_resumen_alertas_dia ${donde}`, binds);
  return { total: fila.TOTAL, bloqueadas: fila.BLOQUEADAS };
}

module.exports = {
  hoy, estaciones, combustibles, totalesIndividual, listarIndividual,
  contarPeriodos, resumenPeriodos, totalesResumen, reglasResumen, operacionesConAlerta,
};
