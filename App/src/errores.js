// Errores de negocio que Oracle devuelve con RAISE_APPLICATION_ERROR: se muestran al usuario.
// Gestion (administrador): -20013 a -20019 y -20033 a -20035 (vehiculos, titularidad, estaciones, surtidores). Abastecimientos (operador): -20001 a -20007 y -20021 a -20025.
// Reglas y precios (administrador): -20011, -20012, -20019, -20036 a -20039, -20102, -20108 y -20113.
// Cualquier otro error sigue su camino y termina en la pagina 500.
const FIJOS = {
  20013: 'La cuenta está bloqueada o inactiva.',
  20016: 'Debe quedar al menos un administrador activo: no se puede quitar el rol ni desactivar al último.',
  20019: 'Operación no autorizada: se requiere un administrador activo.',
  20021: 'Solo un operador activo con estación asignada puede registrar abastecimientos.',
  20023: 'La solicitud no es válida o ya venció. Vuelva a abrir el formulario.',
};

const RANGO_GESTION = [[20013, 20019], [20033, 20035]];
const RANGO_OPERACIONES = [[20001, 20007], [20021, 20025]];
const RANGO_PARAMETROS = [[20011, 20012], [20019, 20019], [20036, 20039], [20102, 20102], [20108, 20108], [20113, 20113]];

// Los mensajes de Oracle van sin tildes (los scripts SQL son ASCII): se acentua lo que ve la persona
const ACENTOS = {
  vehiculo: 'vehículo', vehiculos: 'vehículos', estacion: 'estación', codigo: 'código', pais: 'país', anio: 'año',
  fabricacion: 'fabricación', direccion: 'dirección', numero: 'número', numeros: 'números', nacionalizacion: 'nacionalización',
  digitos: 'dígitos', cambio: 'cambió', operacion: 'operación', ultima: 'última', valido: 'válido', valida: 'válida', ultimo: 'último', titulo: 'título',
  version: 'versión', deteccion: 'detección', evalua: 'evalúa', ambito: 'ámbito', vacio: 'vacío',
  atras: 'atrás', despues: 'después', aplicacion: 'aplicación',
};
const acentuar = (t) => t.replace(/\b[A-Za-z]+\b/g, (w) => {
  const a = ACENTOS[w.toLowerCase()];
  if (!a) return w;
  return w[0] === w[0].toUpperCase() ? a[0].toUpperCase() + a.slice(1) : a;
});

function mensajeNegocio(err, rangos = RANGO_GESTION) {
  const n = err && err.errorNum;
  if (!n || !rangos.some(([desde, hasta]) => n >= desde && n <= hasta)) return null;
  if (FIJOS[n]) return FIJOS[n];
  const m = /ORA-\d+:\s*([^\n]*)/.exec(err.message || '');
  const texto = m ? m[1].trim() : 'La operación no es válida.';
  if ((n >= 20033 && n <= 20039) || [20011, 20012, 20102, 20108, 20113].includes(n)) return acentuar(texto);
  if (n === 20014) return `Contraseña no válida: ${texto.replace(/^Clave invalida:\s*/i, '')}`;
  return texto;
}

// Resuelve con { error } si fue un error de negocio; si no, relanza
async function intentar(fn, rangos) {
  try {
    return { resultado: await fn() };
  } catch (err) {
    const mensaje = mensajeNegocio(err, rangos);
    if (!mensaje) throw err;
    return { error: mensaje };
  }
}

module.exports = { intentar, RANGO_OPERACIONES, RANGO_PARAMETROS };
