// Comportamientos comunes de las pantallas internas (sin scripts en linea, por la politica de seguridad).
(function () {
  // <form data-confirm="..."> pide confirmacion antes de enviar
  document.addEventListener('submit', function (e) {
    const mensaje = e.target.getAttribute && e.target.getAttribute('data-confirm');
    if (mensaje && !window.confirm(mensaje)) e.preventDefault();
  });

  // Un solo envio por formulario: evita duplicar altas con un doble clic
  document.addEventListener('submit', function (e) {
    if (e.defaultPrevented) return;
    const boton = e.target.querySelector && e.target.querySelector('button[type="submit"]');
    if (boton) setTimeout(function () { boton.disabled = true; }, 0);
  });
  // Al volver con "atras" los botones deben quedar activos
  window.addEventListener('pageshow', function () {
    document.querySelectorAll('button[type="submit"]:disabled').forEach(function (b) { b.disabled = false; });
  });
})();
