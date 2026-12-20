// Reglas y precios: vigencia (ahora o una fecha futura) y campos segun el tipo de regla elegido.
// Solo ayuda a llenar el formulario: la base valida todo de nuevo.
(function () {
  // Manana (fecha local) como minimo para "desde el dia": no se cambia nada hacia atras
  const manana = new Date(Date.now() + 86400000);
  const minimo = [manana.getFullYear(), String(manana.getMonth() + 1).padStart(2, '0'), String(manana.getDate()).padStart(2, '0')].join('-');

  document.querySelectorAll('[data-vigencia]').forEach(function (grupo) {
    const dia = grupo.querySelector('[data-vigencia-fecha]');
    dia.min = minimo;
    const actualizar = function () {
      const conFecha = grupo.querySelector('input[name="vigencia"]:checked').value === 'fecha';
      dia.disabled = !conFecha;
      dia.required = conFecha;
      if (conFecha && !dia.value) dia.value = minimo;
    };
    grupo.querySelectorAll('input[name="vigencia"]').forEach(function (r) { r.addEventListener('change', actualizar); });
    actualizar();
  });

  const form = document.querySelector('[data-form-regla]');
  if (!form) return;
  const tipo = form.querySelector('#codigo');
  const gravedad = form.querySelector('#gravedad');
  const descripcion = form.querySelector('[data-descripcion-tipo]');
  const avisoBloqueo = form.querySelector('[data-aviso-bloqueo]');

  // Muestra u oculta un bloque y desactiva sus campos (lo oculto no se envia)
  const mostrar = function (selector, visible) {
    form.querySelectorAll(selector).forEach(function (bloque) {
      bloque.hidden = !visible;
      bloque.querySelectorAll('input, select').forEach(function (c) { c.disabled = !visible; });
    });
  };

  const actualizar = function () {
    const op = tipo.selectedOptions[0];
    const elegido = Boolean(op && op.value);
    const d = elegido ? op.dataset : {};
    mostrar('[data-solo-periodo]', elegido && d.usaPeriodo === 'S');
    mostrar('[data-solo-secundario]', elegido && d.usaSecundario === 'S');
    mostrar('[data-solo-anomalia]', elegido && d.familia === 'ANOMALIA');
    descripcion.textContent = elegido ? d.descripcion : '';
    avisoBloqueo.hidden = !(elegido && d.familia === 'ANOMALIA' && d.evaluacion === 'TRANSACCION' && gravedad.value === 'ALTA');
  };
  tipo.addEventListener('change', actualizar);
  gravedad.addEventListener('change', actualizar);
  actualizar();
})();
