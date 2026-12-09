// Formulario de usuarios: la estacion solo se pide al operador y la persona se elige buscando.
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

  const buscador = document.querySelector('.persona-buscador');
  if (!buscador) return;
  const texto = buscador.querySelector('[data-persona-texto]');
  const id = buscador.querySelector('[data-persona-id]');
  const lista = buscador.querySelector('[data-persona-lista]');
  let temporizador = null;
  let peticion = 0;

  function cerrar() {
    lista.hidden = true;
    lista.textContent = '';
    texto.setAttribute('aria-expanded', 'false');
  }

  function elegir(item) {
    id.value = item.id;
    texto.value = item.texto;
    cerrar();
  }

  function mostrar(items) {
    lista.textContent = '';
    if (items.length === 0) {
      const vacio = document.createElement('li');
      vacio.className = 'list-group-item text-secondary small';
      vacio.textContent = 'Sin resultados';
      lista.appendChild(vacio);
    }
    items.forEach(function (item) {
      const li = document.createElement('li');
      li.setAttribute('role', 'presentation');
      const boton = document.createElement('button');
      boton.type = 'button';
      boton.className = 'list-group-item list-group-item-action';
      boton.setAttribute('role', 'option');
      boton.textContent = item.texto;
      boton.addEventListener('click', function () { elegir(item); texto.focus(); });
      li.appendChild(boton);
      lista.appendChild(li);
    });
    lista.hidden = false;
    texto.setAttribute('aria-expanded', 'true');
  }

  function buscar() {
    const q = texto.value.trim();
    if (q.length < 2) { cerrar(); return; }
    const actual = ++peticion;
    fetch(buscador.dataset.url + '?q=' + encodeURIComponent(q), { headers: { Accept: 'application/json' }, credentials: 'same-origin' })
      .then(function (r) { return r.ok ? r.json() : []; })
      .then(function (items) { if (actual === peticion) mostrar(items); })
      .catch(function () { if (actual === peticion) cerrar(); });
  }

  // Escribir de nuevo invalida la persona elegida
  texto.addEventListener('input', function () {
    id.value = '';
    clearTimeout(temporizador);
    temporizador = setTimeout(buscar, 250);
  });

  // Teclado: flecha abajo entra a la lista, flechas recorren, Escape cierra
  texto.addEventListener('keydown', function (e) {
    if (e.key === 'ArrowDown') {
      const primero = lista.querySelector('button');
      if (primero) { e.preventDefault(); primero.focus(); }
    } else if (e.key === 'Escape') {
      cerrar();
    }
  });
  lista.addEventListener('keydown', function (e) {
    const botones = Array.from(lista.querySelectorAll('button'));
    const i = botones.indexOf(document.activeElement);
    if (e.key === 'ArrowDown' && i < botones.length - 1) { e.preventDefault(); botones[i + 1].focus(); }
    else if (e.key === 'ArrowUp') { e.preventDefault(); (i > 0 ? botones[i - 1] : texto).focus(); }
    else if (e.key === 'Escape') { cerrar(); texto.focus(); }
  });
  document.addEventListener('click', function (e) { if (!buscador.contains(e.target)) cerrar(); });
})();
