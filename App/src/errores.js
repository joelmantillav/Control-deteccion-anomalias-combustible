// Errores de negocio que Oracle devuelve con RAISE_APPLICATION_ERROR (-20013 a -20019):
// se muestran al administrador. Cualquier otro error sigue su camino y termina en la pagina 500.
const FIJOS = {
  20013: 'La cuenta está bloqueada o inactiva.',
  20016: 'Debe quedar al menos un administrador activo: no se puede quitar el rol ni desactivar al último.',
  20019: 'Operación no autorizada: se requiere un administrador activo.',
};

function mensajeNegocio(err) {
  const n = err && err.errorNum;
  if (!n || n < 20013 || n > 20019) return null;
  if (FIJOS[n]) return FIJOS[n];
  const m = /ORA-\d+:\s*([^\n]*)/.exec(err.message || '');
  const texto = m ? m[1].trim() : 'La operación no es válida.';
  if (n === 20014) return `Contraseña no válida: ${texto.replace(/^Clave invalida:\s*/i, '')}`;
  return texto;
}

// Resuelve con { error } si fue un error de negocio; si no, relanza
async function intentar(fn) {
  try {
    return { resultado: await fn() };
  } catch (err) {
    const mensaje = mensajeNegocio(err);
    if (!mensaje) throw err;
    return { error: mensaje };
  }
}

module.exports = { mensajeNegocio, intentar };
