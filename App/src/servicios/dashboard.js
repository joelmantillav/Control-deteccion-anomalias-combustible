// Servicio del dashboard: valida los filtros, arma los 9 indicadores (3 por integrante) y
// reutiliza el resultado unos segundos para no consultar la base en cada visita.
// El ANALISTA recibe solo agregados: sin placas, personas ni alertas individuales. Cada alcance
// y cada combinacion de filtros tiene su propia copia en memoria.
const repo = require('../repositorio/dashboard');
const config = require('../config');

const MAX_COPIAS = 50;
const copias = new Map(); // clave -> { hasta, datos }

async function enCache(clave, producir) {
  const ahora = Date.now();
  const copia = copias.get(clave);
  if (copia && ahora < copia.hasta) return copia.datos;
  const datos = await producir();
  for (const [k, v] of copias) if (ahora >= v.hasta) copias.delete(k);
  if (copias.size >= MAX_COPIAS) copias.delete(copias.keys().next().value);
  copias.set(clave, { hasta: ahora + config.cacheSegundos * 1000, datos });
  return datos;
}

// ---------- Filtros ----------
const diasDelMes = (mes) => {
  const [a, m] = mes.split('-').map(Number);
  return new Date(Date.UTC(a, m, 0)).getUTCDate();
};
const esParcial = (mes, hasta) =>
  Boolean(hasta) && hasta.slice(0, 7) === mes && Number(hasta.slice(8, 10)) < diasDelMes(mes);

const opcional = (v) => (typeof v === 'string' && v.trim() ? v.trim() : null);

// Solo se aceptan valores que existen en las opciones; cualquier otro se ignora
function leerFiltros(q, op) {
  const elegido = (v, lista) => (opcional(v) && lista.includes(opcional(v)) ? opcional(v) : null);
  let mesPorDefecto = op.meses[op.meses.length - 1] || null;
  if (mesPorDefecto && esParcial(mesPorDefecto, op.hasta) && op.meses.length > 1) {
    mesPorDefecto = op.meses[op.meses.length - 2]; // ultimo mes completo: compara meses enteros
  }
  const idEstacion = Number(q.estacion);
  return {
    mes: elegido(q.mes, op.meses) || mesPorDefecto,
    depto: elegido(q.depto, op.departamentos),
    idEstacion: op.estaciones.some((e) => e.id === idEstacion) ? idEstacion : null,
    combustible: elegido(q.combustible, op.combustibles),
    tipo: elegido(q.tipo, op.tipos),
    categoria: elegido(q.categoria, op.categorias),
  };
}

// ---------- Ayudas para comparar periodos ----------
const fila = (serie, mes) => serie.find((s) => s.MES === mes) || null;
const div = (a, b) => (b ? (100 * a) / b : null);

function comparar(serie, mes, anterior, valor) {
  const actual = fila(serie, mes);
  const previo = anterior ? fila(serie, anterior) : null;
  return {
    actual: actual ? valor(actual) : null,
    anterior: previo ? valor(previo) : null,
    serie: serie.map((s) => ({ mes: s.MES, valor: valor(s) })),
  };
}

// Suma columnas por mes: campos = { NOMBRE_SALIDA: 'COLUMNA' }
function sumarPorMes(filas, campos) {
  const meses = new Map();
  for (const r of filas) {
    const m = meses.get(r.MES) || Object.fromEntries([['MES', r.MES], ...Object.keys(campos).map((k) => [k, 0])]);
    for (const [salida, columna] of Object.entries(campos)) m[salida] += r[columna] || 0;
    meses.set(r.MES, m);
  }
  return [...meses.values()].sort((a, b) => a.MES.localeCompare(b.MES));
}

// Mapa de calor dia x hora: nivel 0 a 5 segun las operaciones con alerta
function mapaDeCalor(franjas) {
  const max = Math.max(0, ...franjas.map((r) => r.OPERACIONES_CON_ALERTA));
  const celdas = Array.from({ length: 7 }, () => Array.from({ length: 24 }, () => null));
  for (const r of franjas) {
    const valor = r.OPERACIONES_CON_ALERTA;
    celdas[r.DIA_SEMANA - 1][r.HORA] = {
      valor,
      operaciones: r.OPERACIONES,
      tasa: r.TASA_ALERTA_PORCENTAJE,
      nivel: valor && max ? Math.max(1, Math.ceil((5 * valor) / max)) : 0,
    };
  }
  return celdas;
}

async function armar(rol, f, op, consumo) {
  const individual = rol !== 'ANALISTA';
  const anterior = op.meses[op.meses.indexOf(f.mes) - 1] || null;

  const [
    resumen, porMes, estaciones, vehiculos, pendientes, criticas,
    s3, p3, s4, r4, n5, r5, s6, r6, s7, d7, s8, d8, s9, d9,
  ] = await Promise.all([
    repo.indicadores(),
    repo.operacionesPorMes(),
    repo.estacionesConMasBloqueos(),
    individual ? repo.vehiculosConMasAlertas() : [],
    individual ? repo.alertasPendientesRecientes() : repo.alertasPendientesAgrupadas(),
    repo.situacionesCriticas(f),
    repo.serieConcentracion(), individual ? repo.personasConcentracion(f) : [],
    repo.serieVolumetrico(f), repo.rankingVolumetrico(f),
    repo.nivelesAutonomia(f), repo.rankingAutonomia(f),
    repo.serieVentas(f), repo.rankingVentas(f),
    repo.serieAnomalias(), repo.reglasDelMes(f),
    repo.serieGestion(), repo.gestionDelMes(f),
    repo.serieTemporal(), repo.franjasDelMes(f),
  ]);

  // 1 y 2: filtro por tipo y categoria y agrupacion por mes sobre las filas ya leidas
  const deVehiculo = (r) => (!f.tipo || r.TIPO_VEHICULO === f.tipo) && (!f.categoria || r.CATEGORIA_CILINDRADA === f.categoria);
  const porTipoYCategoria = (a, b) =>
    a.TIPO_VEHICULO.localeCompare(b.TIPO_VEHICULO) || a.CATEGORIA_CILINDRADA.localeCompare(b.CATEGORIA_CILINDRADA);
  const c1 = consumo.sobre.filter(deVehiculo);
  const c2 = consumo.cilindrada.filter(deVehiculo);
  const s1 = sumarPorMes(c1, { SOBRE_50: 'VEHICULOS_SOBRE_50', VEHICULOS: 'NRO_VEHICULOS' });
  const s2 = sumarPorMes(c2, { CONSUMO_REAL: 'CONSUMO_REAL', CONSUMO_ESPERADO: 'CONSUMO_ESPERADO' });
  const r1 = c1.filter((r) => r.MES === f.mes).sort((a, b) => a.PUESTO - b.PUESTO || porTipoYCategoria(a, b));
  const d2 = c2.filter((r) => r.MES === f.mes).sort(porTipoYCategoria);

  // 3: semanas que empiezan en el mes; la semana en curso no se compara (esta incompleta)
  const semanasDe = (mes) => s3.filter((s) => s.SEMANA.startsWith(mes) && s.SEMANA_COMPLETA === 'S');
  const sumaSemanas = (mes) => (mes ? semanasDe(mes).reduce((t, s) => t + s.PERSONAS_SOBRE_UMBRAL, 0) : null);

  const totalOps = resumen.aprobadas + resumen.bloqueadas;
  const niveles = Object.fromEntries(n5.map((n) => [n.NIVEL, n.CANTIDAD]));

  return {
    individual,
    filtros: f,
    opciones: op,
    periodo: {
      mes: f.mes, anterior, parcial: esParcial(f.mes, op.hasta), desde: op.desde, hasta: op.hasta,
      mesParcial: op.hasta && esParcial(op.hasta.slice(0, 7), op.hasta) ? op.hasta.slice(0, 7) : null,
    },
    resumen: { ...resumen, operaciones: totalOps, tasaBloqueo: totalOps ? (100 * resumen.bloqueadas) / totalOps : 0 },
    porMes,
    estaciones,
    vehiculos,
    pendientes,
    criticas,
    ind: {
      sobreEsperado: { ...comparar(s1, f.mes, anterior, (s) => div(s.SOBRE_50, s.VEHICULOS)), filas: r1,
        vehiculos: fila(s1, f.mes)?.VEHICULOS ?? 0, sobre50: fila(s1, f.mes)?.SOBRE_50 ?? 0 },
      cilindrada: { ...comparar(s2, f.mes, anterior, (s) => div(s.CONSUMO_REAL, s.CONSUMO_ESPERADO)), filas: d2 },
      concentracion: {
        actual: sumaSemanas(f.mes),
        anterior: sumaSemanas(anterior),
        semanas: semanasDe(f.mes),
        serie: s3.map((s) => ({ semana: s.SEMANA, valor: s.PERSONAS_SOBRE_UMBRAL, completa: s.SEMANA_COMPLETA === 'S' })),
        personas: p3,
      },
      volumetrico: { ...comparar(s4, f.mes, anterior, (s) => s.DESBALANCES), filas: r4,
        controles: fila(s4, f.mes)?.CONTROLES ?? 0 },
      autonomia: { niveles, filas: r5, total: n5.reduce((t, n) => t + n.CANTIDAD, 0) },
      ventas: { ...comparar(s6, f.mes, anterior, (s) => s.INUSUALES), filas: r6,
        controles: fila(s6, f.mes)?.CONTROLES ?? 0 },
      anomalias: { ...comparar(s7, f.mes, anterior, (s) => s.TOTAL), filas: d7,
        bloqueadas: fila(s7, f.mes)?.BLOQUEADAS ?? 0 },
      gestion: { ...comparar(s8, f.mes, anterior, (s) => div(s.REVISADAS, s.TOTAL)), filas: d8,
        mes: fila(s8, f.mes),
        falsos: comparar(s8, f.mes, anterior, (s) => div(s.DESCARTADAS, s.REVISADAS)).serie },
      temporal: { ...comparar(s9, f.mes, anterior, (s) => div(s.CON_ALERTA, s.OPERACIONES)),
        calor: mapaDeCalor(d9),
        franjas: [...d9].sort((a, b) => a.PUESTO - b.PUESTO || a.DIA_SEMANA - b.DIA_SEMANA || a.HORA - b.HORA).slice(0, 5) },
    },
    generado: new Date(),
  };
}

async function obtener(rol, consulta = {}) {
  // Datos comunes a todos los filtros: opciones y filas de consumo (las consultas mas costosas)
  const [base, consumo] = await Promise.all([
    enCache('opciones', () => repo.opciones()),
    enCache('consumo', async () => {
      const [sobre, cilindrada] = await Promise.all([repo.filasSobreEsperado(), repo.filasCilindrada()]);
      return { sobre, cilindrada };
    }),
  ]);
  const op = {
    ...base,
    tipos: [...new Set(consumo.cilindrada.map((r) => r.TIPO_VEHICULO))].sort(),
    categorias: [...new Set(consumo.cilindrada.map((r) => r.CATEGORIA_CILINDRADA))].sort(),
  };
  const f = leerFiltros(consulta, op);
  const alcance = rol === 'ANALISTA' ? 'agregado' : 'completo';
  return enCache(JSON.stringify([alcance, f]), () => armar(rol, f, op, consumo));
}

module.exports = { obtener };
