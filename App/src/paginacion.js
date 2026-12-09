// Paginacion de listados: calcula la pagina y arma los enlaces conservando los filtros
const TAM_PAGINA = 10;

function paginar(total, paginaPedida, tam = TAM_PAGINA) {
  const paginas = Math.max(1, Math.ceil(total / tam));
  const pagina = Math.min(Math.max(1, parseInt(paginaPedida, 10) || 1), paginas);
  return { total, tam, paginas, pagina, desde: (pagina - 1) * tam };
}

// Ventana de numeros alrededor de la pagina actual (con "…" donde se omiten)
function enlaces(base, filtros, p) {
  const url = (n) => {
    const qs = new URLSearchParams();
    Object.entries(filtros).forEach(([k, v]) => v && qs.set(k, v));
    if (n > 1) qs.set('pagina', n);
    const texto = qs.toString();
    return texto ? `${base}?${texto}` : base;
  };
  const numeros = [];
  for (let n = 1; n <= p.paginas; n++) {
    if (n === 1 || n === p.paginas || Math.abs(n - p.pagina) <= 2) numeros.push(n);
    else if (numeros[numeros.length - 1] !== '…') numeros.push('…');
  }
  return {
    anterior: p.pagina > 1 ? url(p.pagina - 1) : null,
    siguiente: p.pagina < p.paginas ? url(p.pagina + 1) : null,
    numeros: numeros.map((n) => (n === '…' ? { texto: n } : { texto: n, url: url(n), activa: n === p.pagina })),
    limpiar: base,
  };
}

module.exports = { TAM_PAGINA, paginar, enlaces };
