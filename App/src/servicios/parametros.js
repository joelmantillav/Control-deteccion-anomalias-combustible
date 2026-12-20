// Reglas de negocio y precios (solo ADMIN). Aqui se valida el formato de lo que llega del formulario;
// las reglas de fondo (nada hacia atras, sin solapes, que admite cada tipo, quien puede) las aplica
// Oracle en pkg_parametros y en los triggers de regla y precio.
const repo = require('../repositorio/parametros');
const { intentar, RANGO_PARAMETROS } = require('../errores');
const { entero, texto, fechaValida } = require('../validacion');

const GRAVEDADES = ['BAJA', 'MEDIA', 'ALTA'];
const TIPOS_PRECIO = ['SUBVENCIONADO', 'INTERNACIONAL'];

// Numero positivo con hasta `enteros` cifras y `decimales` decimales (acepta coma o punto); null si no
function numero(v, enteros, decimales) {
  const t = texto(v, 20).replace(',', '.');
  const re = new RegExp(`^\\d{1,${enteros}}(\\.\\d{1,${decimales}})?$`);
  return re.test(t) ? Number(t) : null;
}

// Vigencia: "ahora" (null para la base) o una fecha futura (la base rechaza las pasadas)
function leerVigencia(body, e, campo = 'fecha') {
  if (body.vigencia !== 'fecha') return { vigencia: 'ahora', fecha: null };
  const fecha = fechaValida(body[campo]);
  if (!fecha) e[campo] = 'Elija la fecha desde la que rige.';
  return { vigencia: 'fecha', fecha };
}

// Ambito legible de una regla: lo que no esta acotado aplica a todos
function ambito(r) {
  const partes = [];
  if (r.tipoVehiculo) partes.push(r.tipoVehiculo);
  if (r.combustible) partes.push(r.combustible);
  if (r.categoriaCilindrada) partes.push(`cilindrada ${r.categoriaCilindrada.replace('_', '–')}`);
  if (r.departamento) partes.push(r.departamento);
  if (r.soloFronteriza === 'S') partes.push('estaciones fronterizas');
  if (r.soloFronteriza === 'N') partes.push('estaciones no fronterizas');
  return partes.length ? partes.join(' · ') : 'General (todos)';
}
const conAmbito = (r) => ({ ...r, ambito: ambito(r) });

// Para qué sirve cada tipo de regla, en una frase (la descripción técnica queda en tipo_regla.descripcion).
const PARA_QUE = {
  CUOTA_SUBVENCIONADA: 'Cuánto puede cargar un vehículo a precio subvencionado; lo que pase se cobra a precio internacional.',
  MAX_VEHICULOS_PERSONA: 'Evita que una persona acumule el beneficio de la subvención en muchos vehículos.',
  MAX_RECIPIENTES_BIDON: 'Limita cuántos recipientes se pueden llenar en una compra en bidón.',
  CONSUMO_ESPERADO: 'Consumo diario normal de un vehículo; es la referencia para detectar consumos excesivos.',
  AUTONOMIA_MINIMA: 'Avisa cuando a una estación le quedan pocos días de combustible.',
  VARIACION_VENTAS: 'Señala estaciones cuyas ventas suben de forma inusual.',
  EXCESO_VOLUMEN: 'Detecta vehículos que cargan más combustible del normal.',
  MULTIPLES_ESTACIONES: 'Detecta vehículos que recorren varias estaciones para juntar combustible.',
  FRECUENCIA_CARGAS: 'Detecta vehículos que cargan demasiadas veces.',
  TANQUE_EXCEDIDO: 'Detecta cargas que no caben en el tanque del vehículo.',
  TANQUE_ACUMULADO: 'Detecta vehículos que llenan varias veces su tanque en poco tiempo.',
  UBICACION_IMPOSIBLE: 'Detecta un vehículo que carga en lugares distantes sin tiempo para viajar (placa clonada).',
  CONSUMO_VS_ESPERADO: 'Detecta vehículos que consumen mucho más de lo esperado para su tipo y cilindrada.',
  CONCENTRACION_PROPIETARIO: 'Detecta personas que cargan con muchos vehículos distintos (posible acopio).',
  BIDON_SIN_PERMISO: 'Impide comprar en bidón sin permiso de la ANH.',
  BIDON_EXCEDE_PERMISO: 'Detecta compras en bidón que superan lo autorizado en el permiso.',
  DESBALANCE_YPFB: 'Detecta estaciones que venden más de lo que reciben de YPFB.',
};
const tiposRegla = async () => (await repo.tiposRegla())
  .map((t) => ({ ...t, descripcion: PARA_QUE[t.codigo] || t.descripcion }));

const tipoDe = async (codigo) => (await tiposRegla()).find((t) => t.codigo === codigo) || null;

// ---------- Lista ----------
async function listar(query) {
  const tipos = await tiposRegla();
  const codigo = tipos.some((t) => t.codigo === query.tipo) ? query.tipo : null;
  const cerradas = query.cerradas === 'S';
  const filas = (await repo.listarReglas({ codigo, cerradas })).map(conAmbito);
  // Una seccion por tipo de regla, en el orden de la consulta
  const grupos = [];
  for (const r of filas) {
    let g = grupos[grupos.length - 1];
    if (!g || g.tipo.codigo !== r.codigoRegla) {
      g = { tipo: tipos.find((t) => t.codigo === r.codigoRegla), filas: [] };
      grupos.push(g);
    }
    g.filas.push(r);
  }
  return { grupos, tipos, filtro: { tipo: codigo || '', cerradas } };
}

// ---------- Ficha de una regla: su ambito, sus versiones y que se puede hacer ----------
async function ficha(id) {
  const regla = await repo.obtenerRegla(id);
  if (!regla) return null;
  const [tipo, historial] = await Promise.all([tipoDe(regla.codigoRegla), repo.versiones(regla.claveAmbito)]);
  const ultima = historial[0];
  return {
    regla: conAmbito(regla),
    tipo,
    historial,
    ultima,
    // Version nueva: sobre la ultima del ambito (si hay una programada, la nueva debe empezar despues)
    puedeCerrar: tipo.sePuedeCerrar === 'S' && regla.estado === 'VIGENTE',
  };
}

function leerValores(body, tipo, e) {
  const d = {
    valor: numero(body.valor, 9, 3),
    valorSecundario: tipo.usaSecundario === 'S' ? numero(body.valor_secundario, 9, 3) : null,
    gravedad: tipo.familia === 'ANOMALIA' ? texto(body.gravedad, 5).toUpperCase() : null,
  };
  if (d.valor === null) e.valor = 'Ingrese un número (hasta 3 decimales).';
  if (tipo.usaSecundario === 'S' && d.valorSecundario === null) e.valor_secundario = 'Ingrese un número (hasta 3 decimales).';
  if (tipo.familia === 'ANOMALIA' && !GRAVEDADES.includes(d.gravedad)) e.gravedad = 'Elija la gravedad.';
  return d;
}

// Guarda con la base y devuelve { resultado } o { error, errores } para volver a mostrar el formulario
// (un error de la base sobre la fecha se muestra junto al campo de fecha)
async function guardar(fn, e, campoFecha = 'fecha') {
  if (Object.keys(e).length) return { errores: e };
  const r = await intentar(fn, RANGO_PARAMETROS);
  if (r.error && /^La fecha/.test(r.error)) return { errores: { [campoFecha]: r.error } };
  if (r.error) return { errores: {}, error: r.error };
  return { resultado: r.resultado === undefined ? true : r.resultado };
}

async function nuevaVersion(admin, idBase, body) {
  const f = await ficha(idBase);
  if (!f) return null;
  const e = {};
  const d = { ...leerValores(body, f.tipo, e), ...leerVigencia(body, e) };
  const r = await guardar(() => repo.nuevaVersion(admin, f.ultima.idRegla, d), e);
  return { ...r, valores: body, ficha: f };
}

async function cerrar(admin, id, body) {
  const f = await ficha(id);
  if (!f) return null;
  const e = {};
  const { fecha } = leerVigencia(body, e, 'fecha_baja');
  const r = await guardar(() => repo.cerrarRegla(admin, id, fecha), e, 'fecha_baja');
  return { ...r, valores: body, ficha: f };
}

// ---------- Regla para un ambito nuevo ----------
async function formularioNueva() {
  const [tipos, catalogos] = await Promise.all([tiposRegla(), repo.catalogosAmbito()]);
  return { tipos, catalogos };
}

async function crear(admin, body) {
  const datos = await formularioNueva();
  const tipo = datos.tipos.find((t) => t.codigo === body.codigo);
  const e = {};
  if (!tipo) e.codigo = 'Elija el tipo de regla.';
  const de = (lista, v) => (lista.some((x) => x.id === entero(v)) ? entero(v) : null);
  const c = datos.catalogos;
  const d = {
    codigo: tipo ? tipo.codigo : null,
    idTipoVehiculo: de(c.tiposVehiculo, body.id_tipo_vehiculo),
    idCombustible: de(c.combustibles, body.id_combustible),
    idTipoPeriodo: tipo && tipo.usaPeriodo === 'S' ? de(c.periodos, body.id_tipo_periodo) : null,
    soloFronteriza: ['S', 'N'].includes(body.solo_fronteriza) ? body.solo_fronteriza : null,
    idCategoria: de(c.categorias, body.id_categoria_cilindrada),
    idDepartamento: de(c.departamentos, body.id_departamento),
    ...(tipo ? leerValores(body, tipo, e) : {}),
    ...leerVigencia(body, e),
  };
  const r = await guardar(() => repo.crearRegla(admin, d), e);
  return { ...r, valores: body, ...datos };
}

// ---------- Precios ----------
// Una serie por combustible y tipo de precio, con su precio vigente y su historial
async function precios() {
  const filas = await repo.listarPrecios();
  const series = new Map();
  for (const p of filas) {
    const clave = `${p.idCombustible}|${p.tipoPrecio}`;
    if (!series.has(clave)) series.set(clave, { clave, combustible: p.combustible, unidad: p.unidad, tipoPrecio: p.tipoPrecio, versiones: [] });
    series.get(clave).versiones.push(p);
  }
  return [...series.values()].map((s) => ({
    ...s,
    vigente: s.versiones.find((v) => v.estado === 'VIGENTE') || null,
    programado: s.versiones.find((v) => v.estado === 'PROGRAMADO') || null,
  }));
}

async function nuevoPrecio(admin, body) {
  const series = await precios();
  const serie = series.find((s) => s.clave === body.serie);
  const e = {};
  if (!serie) e.serie = 'Elija el combustible y el tipo de precio.';
  const d = {
    idCombustible: serie ? Number(serie.clave.split('|')[0]) : null,
    tipoPrecio: serie && TIPOS_PRECIO.includes(serie.tipoPrecio) ? serie.tipoPrecio : null,
    precio: numero(body.precio, 6, 4),
    ...leerVigencia(body, e),
  };
  if (d.precio === null) e.precio = 'Ingrese el precio en bolivianos (hasta 4 decimales).';
  const r = await guardar(() => repo.nuevoPrecio(admin, d), e);
  return { ...r, valores: body, series, serie };
}

module.exports = { listar, ficha, nuevaVersion, cerrar, formularioNueva, crear, precios, nuevoPrecio, ambito };
