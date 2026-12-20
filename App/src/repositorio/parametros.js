// Reglas de negocio y precios (solo ADMIN). Lecturas: vistas v_gestion_reglas, v_gestion_tipos_regla,
// v_gestion_precios y catalogos. Escrituras: solo pkg_parametros, que nunca modifica una version:
// crea una nueva (la anterior se cierra en la fecha de inicio de la nueva) o cierra la vigente.
const db = require('../db');

const { oracledb } = db;
const salida = { dir: oracledb.BIND_OUT, type: oracledb.NUMBER };
// Fecha de inicio o de baja: NULL = ahora (la base rechaza fechas pasadas)
const FECHA = "TO_DATE(:fecha, 'YYYY-MM-DD')";

const COLUMNAS_REGLA = `id_regla, codigo_regla, nombre_regla, familia, evaluacion, tipo_vehiculo, combustible, unidad,
  periodo, solo_fronteriza, categoria_cilindrada, departamento, valor, valor_secundario, gravedad, bloqueante,
  TO_CHAR(fecha_inicio, 'YYYY-MM-DD HH24:MI') AS fecha_inicio, TO_CHAR(fecha_fin, 'YYYY-MM-DD HH24:MI') AS fecha_fin,
  estado, nro_alertas, clave_ambito`;

// ---------- Catalogos ----------
const tiposRegla = async () => (await db.consultar(`
  SELECT id_tipo_regla, codigo, nombre, familia, evaluacion, descripcion, usa_periodo, usa_secundario,
         se_puede_cerrar, vigentes
    FROM combustible.v_gestion_tipos_regla
   ORDER BY CASE familia WHEN 'ANOMALIA' THEN 1 WHEN 'PRECIO' THEN 2 WHEN 'REGISTRO' THEN 3
                         WHEN 'OPERATIVA' THEN 4 ELSE 5 END, codigo`)).map(db.aCamel);

async function catalogosAmbito() {
  const [tipos, combustibles, periodos, categorias, departamentos] = await Promise.all([
    db.consultar('SELECT id_tipo_vehiculo AS id, nombre FROM combustible.v_catalogo_tipo_vehiculo ORDER BY nombre'),
    db.consultar('SELECT id_combustible AS id, nombre FROM combustible.v_catalogo_combustible ORDER BY nombre'),
    db.consultar(`SELECT id_tipo_periodo AS id, codigo AS nombre FROM combustible.v_catalogo_tipo_periodo
                   ORDER BY CASE codigo WHEN 'DIA' THEN 1 WHEN 'SEMANA' THEN 2 ELSE 3 END`),
    db.consultar('SELECT id_categoria_cilindrada AS id, codigo AS nombre FROM combustible.v_catalogo_categoria_cilindrada ORDER BY cc_min'),
    db.consultar('SELECT id_departamento AS id, nombre FROM combustible.v_catalogo_departamento ORDER BY nombre'),
  ]);
  const lista = (filas) => filas.map(db.aCamel);
  return {
    tiposVehiculo: lista(tipos), combustibles: lista(combustibles), periodos: lista(periodos),
    categorias: lista(categorias), departamentos: lista(departamentos),
  };
}

// ---------- Reglas ----------
// Vigentes y programadas (y cerradas si se piden), opcionalmente de un tipo
function listarReglas({ codigo, cerradas }) {
  const where = [];
  const binds = {};
  if (!cerradas) where.push("estado <> 'CERRADA'");
  if (codigo) { where.push('codigo_regla = :codigo'); binds.codigo = codigo; }
  return db.consultar(`
    SELECT ${COLUMNAS_REGLA}
      FROM combustible.v_gestion_reglas
     ${where.length ? `WHERE ${where.join(' AND ')}` : ''}
     ORDER BY CASE familia WHEN 'ANOMALIA' THEN 1 WHEN 'PRECIO' THEN 2 WHEN 'REGISTRO' THEN 3
                           WHEN 'OPERATIVA' THEN 4 ELSE 5 END,
              codigo_regla, clave_ambito, fecha_inicio DESC`, binds).then((f) => f.map(db.aCamel));
}

async function obtenerRegla(id) {
  const [r] = await db.consultar(`SELECT ${COLUMNAS_REGLA} FROM combustible.v_gestion_reglas WHERE id_regla = :id`, { id });
  return r ? db.aCamel(r) : null;
}

// Todas las versiones del mismo ambito, la mas reciente primero
const versiones = async (claveAmbito) => (await db.consultar(`
  SELECT ${COLUMNAS_REGLA}
    FROM combustible.v_gestion_reglas
   WHERE clave_ambito = :clave
   ORDER BY fecha_inicio DESC, id_regla DESC`, { clave: claveAmbito })).map(db.aCamel);

async function nuevaVersion(admin, idRegla, d) {
  const o = await db.ejecutar(
    `BEGIN combustible.pkg_parametros.p_nueva_version_regla(:admin, :id, :valor, :sec, :grav, ${FECHA}, :nueva); END;`,
    { admin, id: idRegla, valor: d.valor, sec: d.valorSecundario, grav: d.gravedad, fecha: d.fecha, nueva: salida },
    { confirmar: true });
  return o.nueva;
}

async function crearRegla(admin, d) {
  const o = await db.ejecutar(
    `BEGIN combustible.pkg_parametros.p_crear_regla(:admin, :codigo, :tipo, :comb, :periodo, :fron, :cat, :depto,
       :valor, :sec, :grav, ${FECHA}, :id); END;`,
    {
      admin, codigo: d.codigo, tipo: d.idTipoVehiculo, comb: d.idCombustible, periodo: d.idTipoPeriodo,
      fron: d.soloFronteriza, cat: d.idCategoria, depto: d.idDepartamento, valor: d.valor, sec: d.valorSecundario,
      grav: d.gravedad, fecha: d.fecha, id: salida,
    },
    { confirmar: true });
  return o.id;
}

const cerrarRegla = (admin, idRegla, fecha) => db.ejecutar(
  `BEGIN combustible.pkg_parametros.p_cerrar_regla(:admin, :id, ${FECHA}); END;`,
  { admin, id: idRegla, fecha }, { confirmar: true });

// ---------- Precios ----------
const listarPrecios = async () => (await db.consultar(`
  SELECT id_precio, id_combustible, combustible, unidad, tipo_precio, precio_unitario,
         TO_CHAR(fecha_inicio, 'YYYY-MM-DD HH24:MI') AS fecha_inicio, TO_CHAR(fecha_fin, 'YYYY-MM-DD HH24:MI') AS fecha_fin,
         estado, nro_usos
    FROM combustible.v_gestion_precios
   ORDER BY combustible, tipo_precio, v_gestion_precios.fecha_inicio DESC`)).map(db.aCamel);

async function nuevoPrecio(admin, d) {
  const o = await db.ejecutar(
    `BEGIN combustible.pkg_parametros.p_nuevo_precio(:admin, :comb, :tipo, :precio, ${FECHA}, :id); END;`,
    { admin, comb: d.idCombustible, tipo: d.tipoPrecio, precio: d.precio, fecha: d.fecha, id: salida },
    { confirmar: true });
  return o.id;
}

module.exports = {
  tiposRegla, catalogosAmbito, listarReglas, obtenerRegla, versiones, nuevaVersion, crearRegla, cerrarRegla,
  listarPrecios, nuevoPrecio,
};
