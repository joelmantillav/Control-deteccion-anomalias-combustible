// Errores de negocio que Oracle devuelve con RAISE_APPLICATION_ERROR: se muestran al usuario.
// Gestion (administrador): -20013 a -20019. Abastecimientos (operador): -20001 a -20007 y -20021 a -20025.
// Cualquier otro error sigue su camino y termina en la pagina 500.
const FIJOS = {
  20013: 'La cuenta está bloqueada o inactiva.',
  20016: 'Debe quedar al menos un administrador activo: no se puede quitar el rol ni desactivar al último.',
  20019: 'Operación no autorizada: se requiere un administrador activo.',
  20021: 'Solo un operador activo con estación asignada puede registrar abastecimientos.',
  20023: 'La solicitud no es válida o ya venció. Vuelva a abrir el formulario.',
};

const RANGO_GESTION = [[20013, 20019]];
const RANGO_OPERACIONES = [[20001, 20007], [20021, 20025]];

function mensajeNegocio(err, rangos = RANGO_GESTION) {
  const n = err && err.errorNum;
  if (!n || !rangos.some(([desde, hasta]) => n >= desde && n <= hasta)) return null;
  if (FIJOS[n]) return FIJOS[n];
  const m = /ORA-\d+:\s*([^\n]*)/.exec(err.message || '');
  const texto = m ? m[1].trim() : 'La operación no es válida.';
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

module.exports = { mensajeNegocio, intentar, RANGO_GESTION, RANGO_OPERACIONES };
