// Fondo del login: alterna las fotos cada 8 s con un fundido (la transicion es CSS).
// Con "reducir movimiento" no hace nada: queda fija la primera foto.
(function () {
  const INTERVALO_MS = 8000;
  const fotos = Array.from(document.querySelectorAll('.login-foto'));
  const reducir = window.matchMedia('(prefers-reduced-motion: reduce)');
  let actual = 0;
  let temporizador = null;

  function siguiente() {
    fotos[actual].classList.remove('activa');
    actual = (actual + 1) % fotos.length;
    fotos[actual].classList.add('activa');
  }

  function iniciar() {
    detener();
    if (fotos.length < 2 || reducir.matches || document.hidden) return;
    temporizador = setInterval(siguiente, INTERVALO_MS);
  }

  function detener() {
    clearInterval(temporizador);
    temporizador = null;
  }

  function volverALaPrimera() {
    fotos.forEach((f, i) => f.classList.toggle('activa', i === 0));
    actual = 0;
  }

  // Si el usuario activa "reducir movimiento" con la pagina abierta, se detiene y vuelve a la primera
  reducir.addEventListener('change', () => {
    if (reducir.matches) volverALaPrimera();
    iniciar();
  });
  // En segundo plano el navegador pausa las animaciones: se pausa tambien la rotacion
  document.addEventListener('visibilitychange', iniciar);
  iniciar();
})();
