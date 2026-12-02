// Graficos del dashboard. Los datos llegan en el bloque JSON #datos
// (sin scripts en linea, para respetar la politica de seguridad de contenido).
(function () {
  const datos = JSON.parse(document.getElementById('datos').textContent);
  const azul = '#1f4e79';
  const rojo = '#b42318';
  const azulClaro = '#5b8fc7';
  const numero = new Intl.NumberFormat('es-BO');

  Chart.defaults.font.family = 'system-ui, -apple-system, "Segoe UI", Roboto, sans-serif';
  Chart.defaults.color = '#5b6675';
  Chart.defaults.animation = false;

  // El ultimo mes puede estar incompleto (los datos llegan hasta "hasta")
  const hasta = datos.hasta ? new Date(datos.hasta) : null;
  const meses = datos.meses.map((m, i) => {
    const [anio, mes] = m.split('-').map(Number);
    let etiqueta = new Date(anio, mes - 1, 1).toLocaleDateString('es-BO', { month: 'short', year: '2-digit' });
    const finDeMes = new Date(anio, mes, 0).getDate();
    if (hasta && i === datos.meses.length - 1 && hasta.getDate() < finDeMes) {
      return [etiqueta, '(parcial)'];
    }
    return etiqueta;
  });

  new Chart(document.getElementById('graficoMes'), {
    type: 'bar',
    data: {
      labels: meses,
      datasets: [
        { label: 'Aprobadas', data: datos.aprobadas, backgroundColor: azul, borderRadius: 3 },
        { label: 'Bloqueadas', data: datos.bloqueadas, backgroundColor: rojo, borderRadius: 3 },
      ],
    },
    options: {
      maintainAspectRatio: false,
      scales: {
        x: { stacked: true, grid: { display: false }, ticks: { maxRotation: 0, autoSkip: false } },
        y: { stacked: true, ticks: { callback: (v) => numero.format(v) } },
      },
      plugins: {
        legend: { position: 'bottom' },
        tooltip: { callbacks: { label: (c) => `${c.dataset.label}: ${numero.format(c.parsed.y)}` } },
      },
    },
  });

  new Chart(document.getElementById('graficoRegla'), {
    type: 'bar',
    data: {
      labels: datos.reglas,
      datasets: [{
        label: 'Alertas',
        data: datos.totalesRegla,
        backgroundColor: datos.bloqueanteRegla.map((b) => (b ? rojo : azulClaro)),
        borderRadius: 3,
      }],
    },
    options: {
      indexAxis: 'y',
      maintainAspectRatio: false,
      scales: {
        x: { ticks: { callback: (v) => numero.format(v) } },
        y: { grid: { display: false }, ticks: { autoSkip: false } },
      },
      plugins: {
        legend: { display: false },
        tooltip: { callbacks: { label: (c) => `${numero.format(c.parsed.x)} alertas` } },
        subtitle: {
          display: true,
          text: 'Rojo: la regla puede bloquear la operación · Azul: solo alerta',
          position: 'bottom',
          font: { size: 11 },
        },
      },
    },
  });
})();
