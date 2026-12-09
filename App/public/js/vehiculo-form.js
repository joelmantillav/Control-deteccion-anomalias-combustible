// Formulario de vehiculo: el origen (nacional o extranjero) muestra u oculta la ficha de Aduana y el RFID.
// Sin JavaScript todo queda visible y el servidor ignora la ficha de un extranjero.
(function () {
  const radios = document.querySelectorAll('[data-origen]');
  const seccion = document.querySelector('[data-seccion-ficha]');
  if (!radios.length || !seccion) return;
  function actualizar() {
    const nacional = document.querySelector('[data-origen]:checked');
    seccion.hidden = !(nacional && nacional.value === 'S');
  }
  radios.forEach(function (r) { r.addEventListener('change', actualizar); });
  actualizar();
})();
