// Formulario de usuarios: la estacion solo se pide al operador.
(function () {
  const rol = document.querySelector('[data-rol-select]');
  const bloque = document.querySelector('[data-bloque-estacion]');
  if (rol && bloque) {
    const estacion = bloque.querySelector('select');
    const actualizar = function () {
      const operador = rol.value === 'OPERADOR';
      bloque.classList.toggle('d-none', !operador);
      estacion.required = operador;
    };
    rol.addEventListener('change', actualizar);
    actualizar();
  }
})();
