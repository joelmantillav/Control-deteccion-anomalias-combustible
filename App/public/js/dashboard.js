// Graficos del dashboard. Los datos llegan en el bloque JSON #datos
// (sin scripts en linea, para respetar la politica de seguridad de contenido).
(function () {
  const datos = JSON.parse(document.getElementById('datos').textContent);
  const azul = '#1f4e79';
  const azulClaro = '#5b8fc7';
  const rojo = '#b42318';
  const rojoClaro = '#e8a29b';
  const gris = '#9aa4b2';
  const numero = new Intl.NumberFormat('es-BO');
  const decimal = new Intl.NumberFormat('es-BO', { maximumFractionDigits: 1 });

  Chart.defaults.font.family = 'system-ui, -apple-system, "Segoe UI", Roboto, sans-serif';
  Chart.defaults.color = '#5b6675';
  Chart.defaults.animation = false;
  Chart.defaults.maintainAspectRatio = false;

  // '2026-11' -> 'nov 26'; el mes en curso se marca como parcial
  function etiquetaMes(m) {
    const [anio, mes] = m.split('-').map(Number);
    const txt = new Date(anio, mes - 1, 1).toLocaleDateString('es-BO', { month: 'short', year: '2-digit' });
    return m === datos.mesParcial ? [txt, '(parcial)'] : txt;
  }
  const etiquetaSemana = (s) => `${s.slice(8, 10)}/${s.slice(5, 7)}`;

  // El mes elegido en los filtros se resalta; los demas quedan en un tono claro
  const resaltar = (serie, fuerte, claro) => serie.map((s) => (s.mes === datos.mes ? fuerte : claro));

  function lienzo(id) {
    return document.getElementById(id);
  }

  function lineaMensual(id, serie, etiqueta, formato) {
    if (!lienzo(id)) return;
    new Chart(lienzo(id), {
      type: 'line',
      data: {
        labels: serie.map((s) => etiquetaMes(s.mes)),
        datasets: [{
          label: etiqueta,
          data: serie.map((s) => s.valor),
          borderColor: azul,
          backgroundColor: azul,
          pointRadius: serie.map((s) => (s.mes === datos.mes ? 5 : 2)),
          pointBackgroundColor: resaltar(serie, rojo, azul),
          tension: 0.2,
        }],
      },
      options: {
        scales: {
          x: { grid: { display: false }, ticks: { maxRotation: 0, autoSkip: false, font: { size: 10 } } },
          y: { beginAtZero: true, ticks: { callback: (v) => formato(v) } },
        },
        plugins: {
          legend: { display: false },
          tooltip: { callbacks: { label: (c) => `${etiqueta}: ${formato(c.parsed.y)}` } },
        },
      },
    });
  }

  function barrasMensuales(id, serie, etiqueta) {
    if (!lienzo(id)) return;
    new Chart(lienzo(id), {
      type: 'bar',
      data: {
        labels: serie.map((s) => etiquetaMes(s.mes)),
        datasets: [{ label: etiqueta, data: serie.map((s) => s.valor), backgroundColor: resaltar(serie, rojo, azulClaro), borderRadius: 3 }],
      },
      options: {
        scales: {
          x: { grid: { display: false }, ticks: { maxRotation: 0, autoSkip: false, font: { size: 10 } } },
          y: { beginAtZero: true, ticks: { precision: 0 } },
        },
        plugins: {
          legend: { display: false },
          tooltip: { callbacks: { label: (c) => `${etiqueta}: ${numero.format(c.parsed.y)}` } },
        },
      },
    });
  }

  const pct = (v) => `${decimal.format(v)} %`;

  // 1. % de vehiculos sobre el 50 % del consumo esperado
  lineaMensual('g1', datos.g1, 'Vehículos sobre 50 %', pct);

  // 2. Real vs esperado por categoria (promedio por vehiculo y dia)
  if (lienzo('g2')) {
    new Chart(lienzo('g2'), {
      type: 'bar',
      data: {
        labels: datos.g2.map((r) => r.etiqueta),
        datasets: [
          { label: 'Real por día', data: datos.g2.map((r) => r.real), backgroundColor: azul, borderRadius: 3 },
          { label: 'Esperado por día', data: datos.g2.map((r) => r.esperado), backgroundColor: gris, borderRadius: 3 },
        ],
      },
      options: {
        indexAxis: 'y',
        scales: { x: { beginAtZero: true }, y: { grid: { display: false }, ticks: { autoSkip: false, font: { size: 10 } } } },
        plugins: {
          legend: { position: 'bottom' },
          tooltip: { callbacks: { label: (c) => `${c.dataset.label}: ${decimal.format(c.parsed.x)}` } },
        },
      },
    });
  }

  // 3. Personas sobre el umbral, por semana (la semana en curso va en gris)
  if (lienzo('g3')) {
    const delMes = (s) => s.semana.slice(0, 7) === datos.mes;
    new Chart(lienzo('g3'), {
      type: 'bar',
      data: {
        labels: datos.g3.map((s) => etiquetaSemana(s.semana)),
        datasets: [{
          label: 'Personas sobre el máximo',
          data: datos.g3.map((s) => s.valor),
          backgroundColor: datos.g3.map((s) => (!s.completa ? gris : delMes(s) ? rojo : azulClaro)),
          borderRadius: 2,
        }],
      },
      options: {
        scales: {
          x: { grid: { display: false }, ticks: { maxRotation: 0, font: { size: 9 } } },
          y: { beginAtZero: true, ticks: { precision: 0 } },
        },
        plugins: {
          legend: { display: false },
          tooltip: {
            callbacks: {
              title: (c) => `Semana del ${c[0].label}${datos.g3[c[0].dataIndex].completa ? '' : ' (en curso)'}`,
              label: (c) => `${numero.format(c.parsed.y)} personas`,
            },
          },
        },
      },
    });
  }

  // 4 y 6. Conteos mensuales
  barrasMensuales('g4', datos.g4, 'Desbalances');
  barrasMensuales('g6', datos.g6, 'Semanas inusuales');

  // 7. Alertas del mes por regla: en operaciones bloqueadas y el resto
  if (lienzo('g7')) {
    new Chart(lienzo('g7'), {
      type: 'bar',
      data: {
        labels: datos.g7.map((r) => r.regla),
        datasets: [
          { label: 'En operaciones bloqueadas', data: datos.g7.map((r) => r.bloqueadas), backgroundColor: rojo, borderRadius: 2 },
          { label: 'Solo alerta', data: datos.g7.map((r) => r.total - r.bloqueadas), backgroundColor: azulClaro, borderRadius: 2 },
        ],
      },
      options: {
        indexAxis: 'y',
        scales: {
          x: { stacked: true, ticks: { callback: (v) => numero.format(v) } },
          y: { stacked: true, grid: { display: false }, ticks: { autoSkip: false, font: { size: 10 } } },
        },
        plugins: {
          legend: { position: 'bottom' },
          tooltip: { callbacks: { label: (c) => `${c.dataset.label}: ${numero.format(c.parsed.x)}` } },
        },
      },
    });
  }

  // 8. % revisadas y % falsos positivos por mes
  if (lienzo('g8')) {
    const r = datos.g8.revisadas;
    new Chart(lienzo('g8'), {
      type: 'line',
      data: {
        labels: r.map((s) => etiquetaMes(s.mes)),
        datasets: [
          { label: 'Revisadas', data: r.map((s) => s.valor), borderColor: azul, backgroundColor: azul, tension: 0.2,
            pointRadius: r.map((s) => (s.mes === datos.mes ? 5 : 2)) },
          { label: 'Falsos positivos', data: datos.g8.falsos.map((s) => s.valor), borderColor: rojoClaro, backgroundColor: rojoClaro,
            borderDash: [4, 3], tension: 0.2, pointRadius: 2 },
        ],
      },
      options: {
        scales: {
          x: { grid: { display: false }, ticks: { maxRotation: 0, autoSkip: false, font: { size: 10 } } },
          y: { beginAtZero: true, max: 100, ticks: { callback: (v) => `${v} %` } },
        },
        plugins: {
          legend: { position: 'bottom' },
          tooltip: { callbacks: { label: (c) => `${c.dataset.label}: ${c.parsed.y === null ? '—' : pct(c.parsed.y)}` } },
        },
      },
    });
  }

  // Resumen general: operaciones por mes
  if (lienzo('graficoMes')) {
    const g = datos.general;
    new Chart(lienzo('graficoMes'), {
      type: 'bar',
      data: {
        labels: g.meses.map(etiquetaMes),
        datasets: [
          { label: 'Aprobadas', data: g.aprobadas, backgroundColor: azul, borderRadius: 3 },
          { label: 'Bloqueadas', data: g.bloqueadas, backgroundColor: rojo, borderRadius: 3 },
        ],
      },
      options: {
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
  }
})();
