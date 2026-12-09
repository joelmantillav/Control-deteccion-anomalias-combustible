// Limpieza de datos que llegan del navegador (consulta, formularios). Lo que no cumple el formato
// se descarta aqui, antes de llegar a Oracle; las reglas de fondo las valida la base.

// Entero positivo de hasta 10 cifras (texto o numero) o null
const entero = (v) => {
  const s = typeof v === 'number' ? String(v) : v;
  return typeof s === 'string' && /^\d{1,10}$/.test(s) ? Number(s) : null;
};

// Texto sin espacios en los extremos y recortado a max caracteres ('' si no es texto)
const texto = (v, max) => (typeof v === 'string' ? v.trim().slice(0, max) : '');

// Fecha 'YYYY-MM-DD' que exista en el calendario, o null
const FECHA = /^\d{4}-\d{2}-\d{2}$/;
function fechaValida(v) {
  if (typeof v !== 'string' || !FECHA.test(v)) return null;
  const d = new Date(`${v}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === v ? v : null;
}

module.exports = { entero, texto, fechaValida };
