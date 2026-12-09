// Vehiculos y titularidad (solo ADMIN). Aqui se limpian y se parsean los datos; las reglas de fondo
// (unicidad de placa y pais, RFID, ficha de Aduana, fechas) las aplica Oracle en pkg_flota.
const repo = require('../repositorio/flota');
const usuarios = require('../repositorio/usuarios');
const { intentar } = require('../errores');
const { paginar, enlaces } = require('../paginacion');
const { entero, texto, fechaValida } = require('./historial');

const PAISES = ['BOL', 'ARG', 'BRA', 'CHL', 'PER', 'PRY', 'URY'];
const CLASES = ['AUTOMOVIL', 'CAMIONETA', 'CAMION', 'MOTOCICLETA'];
const SERVICIOS = ['PARTICULAR', 'PUBLICO', 'OFICIAL'];

const numero = (v) => {
  const t = texto(v, 20).replace(',', '.');
  return /^\d+(\.\d{1,2})?$/.test(t) ? Number(t) : null;
};

async function catalogos() {
  const [tipos, combustibles] = await Promise.all([repo.tipos(), repo.combustibles()]);
  return { tipos, combustibles, paises: PAISES, clases: CLASES, servicios: SERVICIOS };
}

async function listar(query) {
  const placa = texto(query.placa, 15).toUpperCase();
  const paises = await repo.paisesUsados();
  const pais = paises.includes(query.pais) ? query.pais : '';
  const filtro = { placa, pais };
  const p = paginar(await repo.contarVehiculos(filtro), query.pagina);
  const filas = await repo.listarVehiculos(filtro, p.desde, p.tam);
  return { filas, filtro, paises, paginacion: p, enlaces: enlaces('/vehiculos', { placa, pais }, p) };
}

// Lee el formulario de vehiculo. nacionalFijo: en edicion el origen no se cambia.
function leer(body, nacionalFijo) {
  const nacional = nacionalFijo || (body.nacional === 'N' ? 'N' : 'S');
  const d = {
    placa: texto(body.placa, 15).toUpperCase(),
    pais: texto(body.pais, 3).toUpperCase(),
    idTipo: entero(body.id_tipo),
    nacional,
    rfid: texto(body.codigo_rfid, 40) || null,
    chasis: null, dui: null, idCombustible: null, marca: null, modelo: null, anio: null, cilindrada: null, tanque: null,
    paisProc: null, fechaNac: null,
    idPersona: entero(body.id_persona), clase: texto(body.clase, 30), servicio: texto(body.servicio, 20),
    fechaEfectiva: fechaValida(body.fecha_efectiva),
  };
  const e = {};
  if (!d.placa) e.placa = 'Ingrese la placa.';
  if (!PAISES.includes(d.pais)) e.pais = 'Elija el país de la placa.';
  if (!d.idTipo) e.id_tipo = 'Elija el tipo de vehículo.';
  if (nacional === 'S') {
    d.chasis = texto(body.nro_chasis, 30) || null;
    d.dui = texto(body.nro_dui, 30) || null;
    d.idCombustible = entero(body.id_combustible);
    d.marca = texto(body.marca, 50) || null;
    d.modelo = texto(body.modelo, 50) || null;
    d.anio = entero(body.anio_fabricacion);
    d.cilindrada = entero(body.cilindrada);
    d.tanque = numero(body.capacidad_tanque);
    d.paisProc = texto(body.pais_procedencia, 50) || null;
    d.fechaNac = fechaValida(body.fecha_nacionalizacion);
    if (!d.chasis) e.nro_chasis = 'Ingrese el número de chasis.';
    if (!d.idCombustible) e.id_combustible = 'Elija el combustible.';
    if (!d.marca) e.marca = 'Ingrese la marca.';
    if (!d.modelo) e.modelo = 'Ingrese el modelo.';
    if (!d.anio) e.anio_fabricacion = 'Ingrese el año de fabricación.';
    if (!d.cilindrada) e.cilindrada = 'Ingrese la cilindrada en cc (entero).';
    if (d.tanque === null || d.tanque <= 0) e.capacidad_tanque = 'Ingrese la capacidad del tanque (número mayor que 0).';
    if (texto(body.fecha_nacionalizacion, 10) && !d.fechaNac) e.fecha_nacionalizacion = 'La fecha no es válida.';
  } else {
    d.rfid = null; // un extranjero no lleva RFID ni ficha
  }
  return { d, e };
}

// Lleva un mensaje de Oracle al campo que corresponde
function ubicar(mensaje) {
  const m = [
    [/pa[ií]s de la placa/i, 'pais'], [/placa/i, 'placa'], [/RFID/i, 'codigo_rfid'], [/chasis/i, 'nro_chasis'],
    [/tipo de veh/i, 'id_tipo'], [/combustible/i, 'id_combustible'], [/anio|año/i, 'anio_fabricacion'],
    [/cilindrada/i, 'cilindrada'], [/tanque/i, 'capacidad_tanque'], [/nacionalizacion|nacionalización/i, 'fecha_nacionalizacion'],
    [/marca/i, 'marca'], [/modelo/i, 'modelo'], [/DUI/i, 'nro_dui'],
    [/persona/i, 'id_persona'], [/servicio/i, 'servicio'], [/clase/i, 'clase'], [/fecha/i, 'fecha_efectiva'],
  ].find(([re]) => re.test(mensaje));
  return m ? { [m[1]]: mensaje } : null;
}

async function guardar(fn, d, e) {
  if (Object.keys(e).length) return { errores: e, datos: d };
  const r = await intentar(() => fn(d));
  if (r.error) {
    const campo = ubicar(r.error);
    return { errores: campo || {}, error: campo ? null : r.error, datos: d };
  }
  return { datos: d, resultado: r.resultado === undefined ? true : r.resultado };
}

// Titular inicial opcional al crear: si se elige persona, hacen falta clase, servicio y fecha
function crear(admin, body) {
  const { d, e } = leer(body);
  if (d.idPersona) {
    if (!CLASES.includes(d.clase)) e.clase = 'Elija la clase.';
    if (!SERVICIOS.includes(d.servicio)) e.servicio = 'Elija el servicio.';
    if (!d.fechaEfectiva) e.fecha_efectiva = 'Indique la fecha desde la que es titular.';
  }
  return guardar((x) => repo.crearVehiculo(admin, x), d, e);
}

const actualizar = (admin, id, nacional, body) => {
  const { d, e } = leer(body, nacional);
  return guardar((x) => repo.actualizarVehiculo(admin, id, x), d, e);
};

async function ficha(id) {
  const vehiculo = await repo.obtenerVehiculo(id);
  if (!vehiculo) return null;
  return { vehiculo, titulares: await repo.titulares(id) };
}

// Cambio de titular: la persona manda la titularidad que vio (idRuatEsperado) para detectar cambios concurrentes
function leerTitular(body) {
  const d = {
    idPersona: entero(body.id_persona), clase: texto(body.clase, 30), servicio: texto(body.servicio, 20),
    fechaEfectiva: fechaValida(body.fecha_efectiva), idRuatEsperado: entero(body.id_ruat_esperado),
  };
  const e = {};
  if (!d.idPersona) e.id_persona = 'Elija una persona de la lista.';
  if (!CLASES.includes(d.clase)) e.clase = 'Elija la clase.';
  if (!SERVICIOS.includes(d.servicio)) e.servicio = 'Elija el servicio.';
  if (!d.fechaEfectiva) e.fecha_efectiva = 'Indique una fecha efectiva válida.';
  return { d, e };
}

async function cambiarTitular(admin, idVehiculo, body) {
  const { d, e } = leerTitular(body);
  if (Object.keys(e).length) return { errores: e, datos: d };
  const r = await intentar(() => repo.cambiarTitular(admin, idVehiculo, d));
  if (r.error) {
    const campo = ubicar(r.error);
    return { errores: campo || {}, error: campo ? null : r.error, datos: d, obsoleto: /cambi[oó] mientras tanto/i.test(r.error) };
  }
  return { datos: d, resultado: true };
}

const etiquetaPersona = usuarios.etiquetaPersona;

module.exports = {
  catalogos, listar, crear, actualizar, ficha, cambiarTitular, etiquetaPersona, entero, hoy: repo.hoy,
  buscarPersonas: (q) => (q.length >= 2 ? usuarios.buscarPersonas(q.slice(0, 40)) : []),
  obtener: repo.obtenerVehiculo, titulares: repo.titulares,
  PAISES, CLASES, SERVICIOS,
};
