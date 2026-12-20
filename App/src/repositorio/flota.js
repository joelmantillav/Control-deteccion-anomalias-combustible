// Vehiculos, titularidad, estaciones y surtidores. Lecturas: vistas v_gestion_* y v_catalogo_*.
// Escrituras: solo pkg_flota (valida al administrador y la base aplica las reglas); sin SQL de escritura aqui.
const db = require('../db');

const { oracledb } = db;
const patron = (q) => `%${q.toLowerCase().replace(/[\\%_]/g, '\\$&')}%`;
const salida = { dir: oracledb.BIND_OUT, type: oracledb.NUMBER };
const FECHA = "TO_DATE(:fecha, 'YYYY-MM-DD')";

// ---------- Catalogos ----------
const tipos = async () => (await db.consultar('SELECT id_tipo_vehiculo, nombre FROM combustible.v_catalogo_tipo_vehiculo ORDER BY nombre')).map(db.aCamel);
const combustibles = async () => (await db.consultar('SELECT id_combustible, nombre FROM combustible.v_catalogo_combustible ORDER BY nombre')).map(db.aCamel);
const municipios = async () => (await db.consultar(
  'SELECT id_municipio, municipio, departamento FROM combustible.v_catalogo_municipio ORDER BY departamento, municipio')).map(db.aCamel);
const paisesUsados = async () => (await db.consultar('SELECT DISTINCT pais_placa FROM combustible.v_gestion_vehiculos ORDER BY pais_placa')).map((f) => f.PAIS_PLACA);
const hoy = async () => (await db.consultar("SELECT TO_CHAR(SYSDATE, 'YYYY-MM-DD') AS hoy FROM dual"))[0].HOY;

// ---------- Vehiculos ----------
function condVehiculos({ placa, pais }) {
  const where = [];
  const binds = {};
  if (placa) { where.push("UPPER(placa) LIKE :placa ESCAPE '\\'"); binds.placa = patron(placa).toUpperCase(); }
  if (pais) { where.push('pais_placa = :pais'); binds.pais = pais; }
  return { donde: where.length ? `WHERE ${where.join(' AND ')}` : '', binds };
}

async function contarVehiculos(f) {
  const { donde, binds } = condVehiculos(f);
  return (await db.consultar(`SELECT COUNT(*) AS n FROM combustible.v_gestion_vehiculos ${donde}`, binds))[0].N;
}

async function listarVehiculos(f, salto, tam) {
  const { donde, binds } = condVehiculos(f);
  const filas = await db.consultar(
    `SELECT id_vehiculo, placa, pais_placa, tipo_vehiculo, nacional, marca, modelo, id_propietario, propietario
       FROM combustible.v_gestion_vehiculos ${donde} ORDER BY placa, pais_placa
     OFFSET :salto ROWS FETCH NEXT :tam ROWS ONLY`, { ...binds, salto, tam });
  return filas.map(db.aCamel);
}

async function obtenerVehiculo(id) {
  const filas = await db.consultar(
    `SELECT v.*, TO_CHAR(fecha_nacionalizacion, 'YYYY-MM-DD') AS fecha_nac_iso
       FROM combustible.v_gestion_vehiculos v WHERE id_vehiculo = :id`, { id });
  return filas[0] ? db.aCamel(filas[0]) : null;
}

async function titulares(idVehiculo) {
  const filas = await db.consultar(
    `SELECT id_ruat, id_persona, persona, documento, clase, servicio, fecha_alta, fecha_baja, estado
       FROM combustible.v_gestion_titularidad_vehiculo WHERE id_vehiculo = :id
      ORDER BY CASE estado WHEN 'VIGENTE' THEN 0 ELSE 1 END, fecha_alta DESC, id_ruat DESC`, { id: idVehiculo });
  return filas.map(db.aCamel);
}

const fichaBinds = (d) => ({
  chasis: d.chasis, dui: d.dui, comb: d.idCombustible, marca: d.marca, modelo: d.modelo, anio: d.anio,
  cc: d.cilindrada, tanque: d.tanque, proc: d.paisProc, fnac: d.fechaNac,
});

async function crearVehiculo(admin, d) {
  const o = await db.ejecutar(
    `BEGIN combustible.pkg_flota.p_crear_vehiculo(:admin, :placa, :pais, :tipo, :nac, :rfid, :chasis, :dui, :comb, :marca,
       :modelo, :anio, :cc, :tanque, :proc, TO_DATE(:fnac, 'YYYY-MM-DD'), :persona, :clase, :servicio,
       TO_DATE(:fecha, 'YYYY-MM-DD'), :id); END;`,
    {
      admin, placa: d.placa, pais: d.pais, tipo: d.idTipo, nac: d.nacional, rfid: d.rfid, ...fichaBinds(d),
      persona: d.idPersona, clase: d.clase, servicio: d.servicio, fecha: d.fechaEfectiva, id: salida,
    }, { confirmar: true });
  return o.id;
}

const actualizarVehiculo = (admin, id, d) => db.ejecutar(
  `BEGIN combustible.pkg_flota.p_actualizar_vehiculo(:admin, :id, :placa, :pais, :tipo, :rfid, :chasis, :dui, :comb, :marca,
     :modelo, :anio, :cc, :tanque, :proc, TO_DATE(:fnac, 'YYYY-MM-DD')); END;`,
  { admin, id, placa: d.placa, pais: d.pais, tipo: d.idTipo, rfid: d.rfid, ...fichaBinds(d) }, { confirmar: true });

const cambiarTitular = (admin, idVehiculo, d) => db.ejecutar(
  `BEGIN combustible.pkg_flota.p_cambiar_titular(:admin, :veh, :esperado, :persona, :clase, :servicio, ${FECHA}); END;`,
  { admin, veh: idVehiculo, esperado: d.idRuatEsperado, persona: d.idPersona, clase: d.clase, servicio: d.servicio, fecha: d.fechaEfectiva },
  { confirmar: true });

// ---------- Estaciones ----------
function condEstaciones(q) {
  if (!q) return { donde: '', binds: {} };
  return {
    donde: `WHERE LOWER(nombre) LIKE :q ESCAPE '\\' OR LOWER(nit) LIKE :q ESCAPE '\\' OR LOWER(municipio) LIKE :q ESCAPE '\\'`,
    binds: { q: patron(q) },
  };
}

async function contarEstaciones(q) {
  const { donde, binds } = condEstaciones(q);
  return (await db.consultar(`SELECT COUNT(*) AS n FROM combustible.v_gestion_estaciones_det ${donde}`, binds))[0].N;
}

async function listarEstaciones(q, salto, tam) {
  const { donde, binds } = condEstaciones(q);
  const filas = await db.consultar(
    `SELECT id_estacion, nombre, nit, municipio, departamento, zona, es_fronteriza, surtidores, surtidores_activos
       FROM combustible.v_gestion_estaciones_det ${donde} ORDER BY nombre, id_estacion
     OFFSET :salto ROWS FETCH NEXT :tam ROWS ONLY`, { ...binds, salto, tam });
  return filas.map(db.aCamel);
}

async function obtenerEstacion(id) {
  const filas = await db.consultar('SELECT * FROM combustible.v_gestion_estaciones_det WHERE id_estacion = :id', { id });
  return filas[0] ? db.aCamel(filas[0]) : null;
}

const estBinds = (d) => ({
  nombre: d.nombre, nit: d.nit, mun: d.idMunicipio, zona: d.zona, dir: d.direccion, lat: d.latitud, lon: d.longitud, fron: d.fronteriza,
});

async function crearEstacion(admin, d) {
  const o = await db.ejecutar(
    `BEGIN combustible.pkg_flota.p_crear_estacion(:admin, :nombre, :nit, :mun, :zona, :dir, :lat, :lon, :fron, :id); END;`,
    { admin, ...estBinds(d), id: salida }, { confirmar: true });
  return o.id;
}

const actualizarEstacion = (admin, id, d) => db.ejecutar(
  `BEGIN combustible.pkg_flota.p_actualizar_estacion(:admin, :id, :nombre, :nit, :mun, :zona, :dir, :lat, :lon, :fron); END;`,
  { admin, id, ...estBinds(d) }, { confirmar: true });

// ---------- Surtidores ----------
async function surtidores(idEstacion) {
  const filas = await db.consultar(
    `SELECT id_surtidor, id_estacion, codigo, estado, operaciones FROM combustible.v_gestion_surtidores
      WHERE id_estacion = :id ORDER BY codigo, id_surtidor`, { id: idEstacion });
  return filas.map(db.aCamel);
}

async function obtenerSurtidor(id) {
  const filas = await db.consultar(
    'SELECT id_surtidor, id_estacion, codigo, estado, operaciones FROM combustible.v_gestion_surtidores WHERE id_surtidor = :id', { id });
  return filas[0] ? db.aCamel(filas[0]) : null;
}

async function crearSurtidor(admin, idEstacion, codigo) {
  const o = await db.ejecutar(
    'BEGIN combustible.pkg_flota.p_crear_surtidor(:admin, :est, :codigo, :id); END;',
    { admin, est: idEstacion, codigo, id: salida }, { confirmar: true });
  return o.id;
}

const actualizarSurtidor = (admin, id, codigo) => db.ejecutar(
  'BEGIN combustible.pkg_flota.p_actualizar_surtidor(:admin, :id, :codigo); END;', { admin, id, codigo }, { confirmar: true });

const estadoSurtidor = (admin, id, accion) => db.ejecutar(
  'BEGIN combustible.pkg_flota.p_cambiar_estado_surtidor(:admin, :id, :accion); END;', { admin, id, accion }, { confirmar: true });

module.exports = {
  tipos, combustibles, municipios, paisesUsados, hoy,
  contarVehiculos, listarVehiculos, obtenerVehiculo, titulares, crearVehiculo, actualizarVehiculo, cambiarTitular,
  contarEstaciones, listarEstaciones, obtenerEstacion, crearEstacion, actualizarEstacion,
  surtidores, obtenerSurtidor, crearSurtidor, actualizarSurtidor, estadoSurtidor,
};
