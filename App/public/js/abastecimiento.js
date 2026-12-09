// Formulario de abastecimiento: pestanas por modalidad y unidad de la cantidad segun el combustible.
// Sin JavaScript el servidor igual valida: solo se lee lo que corresponde a la modalidad enviada.
(function () {
  const formulario = document.querySelector('[data-form-abastecimiento]');
  if (!formulario) return;
  const campo = formulario.querySelector('[data-modalidad-campo]');
  const pestanas = Array.from(formulario.querySelectorAll('[data-modalidad]'));
  const boton = formulario.querySelector('[data-texto-boton]');
  const TEXTOS = { VEHICULAR: 'Registrar carga', BIDON: 'Registrar compra' };

  function mostrar(modalidad) {
    campo.value = modalidad;
    pestanas.forEach(function (p) { p.setAttribute('aria-selected', String(p.dataset.modalidad === modalidad)); });
    formulario.querySelectorAll('[data-solo]').forEach(function (bloque) {
      const activo = bloque.dataset.solo === modalidad;
      bloque.classList.toggle('d-none', !activo);
      bloque.querySelectorAll('input, select, textarea').forEach(function (c) { c.disabled = !activo; });
    });
    boton.textContent = TEXTOS[modalidad];
  }
  pestanas.forEach(function (p) { p.addEventListener('click', function () { mostrar(p.dataset.modalidad); }); });
  pestanas.forEach(function (p, i) {
    p.addEventListener('keydown', function (e) {
      if (e.key !== 'ArrowRight' && e.key !== 'ArrowLeft') return;
      const otra = pestanas[(i + (e.key === 'ArrowRight' ? 1 : pestanas.length - 1)) % pestanas.length];
      otra.focus();
      mostrar(otra.dataset.modalidad);
    });
  });

  // La cantidad se expresa en la unidad del combustible (litros o metros cubicos)
  const combustible = formulario.querySelector('[data-combustible]');
  const unidad = formulario.querySelector('[data-unidad-texto]');
  function actualizarUnidad() {
    const opcion = combustible.options[combustible.selectedIndex];
    unidad.textContent = (opcion && opcion.dataset.unidad) || 'L';
  }
  combustible.addEventListener('change', actualizarUnidad);
  actualizarUnidad();

  mostrar(campo.value === 'BIDON' ? 'BIDON' : 'VEHICULAR');
})();
