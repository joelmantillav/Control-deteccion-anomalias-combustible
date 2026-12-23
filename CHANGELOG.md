# Registro de cambios

Cambios relevantes del proyecto, de lo más reciente a lo más antiguo. Sigue el formato de
[Keep a Changelog](https://keepachangelog.com/es-ES/1.1.0/) y numeración `MAYOR.MENOR.PARCHE`:
cada versión publicada en `main` lleva una etiqueta de git con su número.

Cada PR agrega su línea en **Sin publicar**, dentro del grupo que corresponda (Agregado, Cambiado,
Corregido, Eliminado), con el número de la PR y el autor.

## [Sin publicar]

## [1.0.4] - 2026-12-23

### Corregido
- `Informes/Informe_proyecto.pdf`, sección 8.1: la lectura del indicador 3 (concentración por persona) usaba semanas
  de otros meses; en noviembre son entre 6 y 10 personas por semana (0,6-1,0 %), como muestra el dashboard (44 casos).
  Sección 7.11: errata de puntuación (Joel).

## [1.0.3] - 2026-12-23

### Agregado
- `Documentacion/seguridad/Seguridad_y_auditoria.pdf`: documento propio de seguridad y auditoría (entregables 12 y 13)
  con las secciones 6 y 10 del informe: referencias aplicadas, los 10 controles, la matriz de controles y Unified
  Auditing; `README.md` y `Documentacion/` enlazan a él (Joel).

## [1.0.2] - 2026-12-23

### Cambiado
- `Informes/Informe_proyecto.pdf` y `Documentacion/manuales/Manual_usuario.pdf`: las capturas de la aplicación, el
  dashboard y la consola de OCI van en color, porque el color distingue gravedades, estados y series; tablas,
  diagramas y código siguen en blanco y negro (Joel).

## [1.0.1] - 2026-12-23

### Cambiado
- `Documentacion/pruebas/capturas/7_ingreso.png`: captura de la pantalla de ingreso tomada de la VM ya actualizada,
  con el fondo más claro de la versión 1.0.0; informe y manual de usuario regenerados (Joel).

## [1.0.0] - 2026-12-23

Versión de entrega: sistema completo y documentación final.

### Agregado
- `Informes/Informe_proyecto.pdf`: informe completo con índice, secciones 1 a 12 (una por punto del enunciado 3.1 a 3.11,
  más pruebas y validación técnica). Nuevas: 6 seguridad con la matriz de controles, 9 SQL y PL/SQL con los 10 ejemplos y
  sus salidas reales, 10 auditoría, 11 monitoreo y prueba de optimización, 12 pruebas (escenario, esperado y obtenido);
  rehechas: 5 nube (evidencia de la VM, costo real según el reporte de OCI y presupuesto), 7 interfaz y 8 dashboard (Joel).
- `Documentacion/manuales/`: `Manual_tecnico.pdf` y `Manual_usuario.pdf` (Joel).
- `Documentacion/pruebas/capturas/`: 25 capturas de la aplicación y el dashboard por rol y 5 de la consola de OCI
  (instancia, presupuesto, reglas de alerta y Monitoring) (Joel).
- `Documentacion/pruebas/resultados/`: evidencias del 23 de diciembre de 2026: pruebas completas (199 OK, 0 FALLO),
  optimización, monitoreo local y monitoreo de la VM de OCI (Joel).

### Cambiado
- Informe, secciones 1 a 4, al día con lo implementado: 32 tablas (con `solicitud_operacion`), 42 índices, 52 CHECK,
  51 FK, 17 tipos de regla y 35 versiones, scripts 19 y 20, servicio `app` en Docker, volúmenes y tiempos actuales,
  códigos de prueba reales en los criterios de aceptación. Diagramas E-R, lógico, físico y de arquitectura regenerados (Joel).
- `Despliegue/README.md`: despliegue real en lugar del previsto, y costo corregido con el reporte de OCI (USD 39,42 al mes:
  el disco de arranque está en el nivel gratuito) (Joel).
- `README.md`: guía para la evaluación con enlaces a cada sección del informe y a los manuales; claves de 15 caracteres;
  versión fija de `oracle/docker-images` (Joel).
- `Scripts/pruebas/ejecutar_pruebas.sh`: el archivo de resultados lleva fecha, hora y segundos en el nombre, sin sufijo
  aleatorio, y se crea con permisos normales de lectura (Joel).
- Se documentaron los supuestos y precios del despliegue en OCI y se corrigieron referencias a módulos, privilegios y
  evidencias. El despliegue ahora informa el fallo si la app agota la espera. El ejecutor de pruebas evita duplicados y
  conserva cada corrida por separado (Paul).
- Se aclaró el fondo del login y se documentaron el despliegue en OCI, la interfaz por rol y los nueve indicadores del
  dashboard en el informe del proyecto (Paul).

## [0.6.0] - 2026-12-20

Este hito integra la aplicación web por roles, el dashboard con filtros,
la administración de reglas y precios y el despliegue en OCI. Las evidencias incluyen
199 comprobaciones aprobadas en la ejecución local del 17 de diciembre.

### Agregado
- `Despliegue/`: la IP pública de la VM de OCI (`144.33.20.80`) pasa de efímera a reservada, para que no cambie antes de la evaluación.
- `Sql/18_pkg_parametros.sql` y pantalla **Reglas y precios** (`/reglas`, solo ADMIN): el administrador cambia una regla creando
  una versión nueva (desde ahora o una fecha futura; la anterior se cierra y conserva sus alertas), crea una regla para un ámbito
  nuevo (p. ej. un umbral por departamento), da de baja reglas de detección y registra precios nuevos. Nada rige hacia atrás y
  ninguna versión se modifica. `pkg_parametros` vuelve a exigir en la base un administrador activo que sea el usuario de la sesión
  de la aplicación, y cada cambio queda en la bitácora y en la auditoría unificada. Pruebas T41 y S05 (Joel).

- `Sql/19_seguridad.sh`: seguridad completa. Perfiles `prof_personas` (5 intentos, vence a 90 días, verificación STIG) y
  `prof_servicio`; 8 roles por función con su cuenta (`u_dba`, `u_estacion`, `u_fiscalizador`, `u_analista`, `u_auditor`,
  `u_monitor`, `u_backup`, `u_app`) y sin escritura directa sobre tablas; el analista solo lee vistas sin datos personales; dueño
  `combustible` sin inicio de sesión; documento enmascarado con Data Redaction para fiscalizador y analista; cifrado de red
  AES256/SHA256; tareas programadas (refresco nocturno de vistas materializadas y conciliación semanal); claves de las cuentas
  demo de la aplicación desde el `.env` (Joel).
- `Sql/19_seguridad.sh`: control de acceso por fila (VPD) con `DBMS_RLS` y el contexto `ctx_combustible`, que solo escribe el nuevo
  `pkg_sesion`: un operador de estación ve únicamente las operaciones, alertas, tanques, recepciones, reclamos y ventas de su
  estación; sin usuario fijado `u_app` no ve filas. La aplicación debe llamar `pkg_sesion.p_iniciar` y `p_terminar` en cada
  pedido; la verificación lo prueba conectada como `u_app` (Joel).
- `App/src/db.js`: cada consulta fija en Oracle el usuario del pedido (`pkg_sesion`) para el acceso por fila y la auditoría (Joel).
- `App/`: dashboard con filtro por placa y por rango de fechas: sin placa, ranking de los 10 vehículos con más volumen en
  el periodo (veces el tanque, carga máxima, estaciones, bloqueos y alertas); con placa, ficha del vehículo, totales y sus
  operaciones con las reglas que incumplió. Los indicadores 7, 8 y 9 ahora responden al filtro de departamento y estación (Joel).
- `App/`: dashboard con los 9 indicadores del enunciado (3 por integrante) sobre las vistas `v_ind_*`: filtros por mes,
  departamento, estación, combustible, tipo de vehículo y categoría; comparación con el mes anterior, tendencia, rankings, mapa
  de calor día-hora, panel de situaciones críticas y la decisión que habilita cada indicador. Se conserva el resumen general (Joel).
- `docker-compose.yml`: la aplicación corre en su propio contenedor junto a la base (`http://localhost:3000`, solo local); los
  scripts de operación la levantan, detienen, esperan y muestran su estado. El compose de producción solo agrega Caddy (Joel).
- `Sql/20_auditoria.sql`: auditoría unificada con sesiones, inicios fallidos, cuentas y privilegios, recomendaciones CIS, DML sobre
  22 tablas críticas, lectura de datos sensibles fuera de la aplicación y toda la actividad de SYS, SYSTEM y `u_dba`; solo SYS la
  administra y la verificación comprueba de punta a punta quién, cuándo, qué objeto y qué operación (Joel).
- `Sql/05_vistas.sql`: sección G con una vista por cada uno de los 9 indicadores del dashboard (`v_ind_*`) más
  `v_situaciones_criticas` y `v_concentracion_persona_semana`, con comparación con el periodo anterior (`LAG`), ranking (`RANK`),
  participación (`RATIO_TO_REPORT`) y `HAVING` (Joel).
- `Sql/03_datos_base.sql`: tipos de regla de referencia `AUTONOMIA_MINIMA` (3 y 7 días) y `VARIACION_VENTAS` (50 %), umbrales de los
  indicadores de estaciones (Joel).

- `Scripts/pruebas/`: pruebas funcionales y técnicas con los códigos del plan (T01–T40, P01, C01–C09, I1–I9, S01–S08,
  A01–A06, R01–R03): integridad, reglas de negocio, alertas de punta a punta, consultas analíticas, autenticación,
  seguridad con cada cuenta, auditoría y recuperación. `ejecutar_pruebas.sh` las corre y guarda la salida con fecha en
  `Documentacion/pruebas/resultados/` (Joel).

- `Scripts/optimizacion/`: prueba de optimización con medición antes y después (tiempo, llamadas recursivas, bloques
  leídos y plan real): reescritura de `v_consumo_esperado_vs_real` e índice `ix_transaccion_fecha` (Joel).
- `Scripts/monitoreo/`: monitoreo del servidor (CPU, memoria, disco, E/S, red, contenedores) y de Oracle con `u_monitor`
  (instancia, sesiones, tablespaces, memoria, carga, esperas, lecturas/escrituras, consultas más costosas); `rol_monitor`
  lee además `v$con_sysmetric` (métricas del PDB) (Joel).

- Despliegue en OCI de la versión actual: base recreada con los scripts de hoy, aplicación y Caddy en
  https://144-33-20-80.sslip.io, 180 comprobaciones en OK en la VM y respaldos programados con `cron` (Joel).

### Cambiado
- `Sql/`: la seguridad y la auditoría pasan a `19_seguridad.sh` y `20_auditoria.sql` para que `18_pkg_parametros.sql` se cree
  antes de dar los permisos (Joel).
- `Sql/`: los scripts de la aplicación pasan de 13-18 a 12-17 y la seguridad de 12 a 18, al final, porque concentra **todos** los
  `GRANT` del proyecto (12 a 17 ya no otorgan permisos). Re-ejecutar `19_seguridad.sh` después de crear vistas o paquetes (Joel).
- `Sql/02_tablas.sql`: la tabla `solicitud_operacion` (antes en el script de abastecimiento) pasa a la estructura: 32 tablas y 42
  índices (Joel).
- Encabezados de los scripts con autor y fecha; `02_tablas.sql` con `SET DEFINE OFF` (Joel).
- `Sql/05_vistas.sql`: `v_consumo_esperado_vs_real` (indicadores 1 y 2 del dashboard) pide la regla de consumo esperado una
  vez por mes, tipo y categoría en lugar de llamar a una función por vehículo y mes: de 0,86 s a 0,09 s y de 43.600 a 650
  consultas internas, con el mismo resultado (Joel).
- Depuración sin cambios de comportamiento: `v_concentracion_persona_semana` y el indicador 3 se calculan sobre
  `v_uso_vehiculos_persona_semana` (antes repetían su agregación); `pkg_sesion` fija el usuario para la auditoría con
  `pkg_usuarios`, como los paquetes de escritura; en la app, los validadores de entrada repetidos en cuatro servicios pasan a
  `App/src/validacion.js`, y se quitan exportaciones sin uso. README de la app y estado de los puntos 3.5, 3.7 y 3.8 al día (Joel).

### Corregido
- `Sql/05_vistas.sql`: la verificación contaba todas las vistas del esquema y fallaba al re-ejecutarlo sobre una base con los
  scripts 12 a 17 (Joel).
- Las vistas materializadas quedaban `NEEDS_COMPILE` y algunos paquetes inválidos al terminar la creación: `19_seguridad.sh`
  recompila el esquema, refresca las vistas materializadas y verifica que no quede nada inválido (Joel).
- `App/src/servidor.js`: la app ignoraba `docker stop` mientras esperaba a Oracle (sin manejador de la señal siendo el proceso 1) y
  Docker la mataba a los 5 minutos; ahora se cierra al instante (Joel).
- `App/src/db.js`: al crear la base desde cero la app quedaba escuchando sin haberse conectado (el pool se crea sin probar la
  conexión) y la primera petición fallaba; ahora prueba una conexión real y reintenta hasta que exista `u_app` (Joel).
- `Sql/19_seguridad.sh`: al recrear el contenedor (`docker compose down` y `up`, nueva imagen o nueva VM) el listener quedaba
  con el nombre del contenedor anterior y nadie podía conectarse por la red, ni la aplicación; ahora escucha en
  `0.0.0.0` dentro del contenedor (fuera sigue publicado solo en `127.0.0.1`) y el compose fija el nombre del equipo (Joel).
- `Sql/19_seguridad.sh`: con el acceso por fila el respaldo lógico terminaba con `ORA-39181` (datos posiblemente
  parciales); `rol_backup` queda como única cuenta exenta de esas políticas (Joel).
- `App/src/db.js`: tras reiniciar Oracle (por ejemplo en un respaldo físico) la primera petición podía fallar con
  `ORA-01109`; la app vuelve a pedir la conexión una vez (Joel).

- `App/`: módulos de vehículos (búsqueda, alta, edición, ficha de Aduana y RFID, vehículos extranjeros), cambio de titular con historial,
  estaciones (búsqueda, alta y edición) y surtidores (agregar, editar código, activar y desactivar), todos solo para el administrador. Un
  surtidor inactivo conserva su historial y no admite operaciones nuevas (Paul).
- `Sql/17_pkg_flota.sql`: paquete `pkg_flota` (única puerta de escritura de la app sobre vehículos, titularidad, estaciones y surtidores) y vistas
  `v_gestion_*` y `v_catalogo_*` de lectura (Paul).
- `App/`: seguimiento de alertas con bandeja paginada (pendientes primero, por gravedad y antigüedad), filtros por estado, gravedad, regla,
  estación y fecha, detalle con enlace a la ficha del ticket o periodo afectado, y revisión (confirmar o descartar con observación) solo
  para el fiscalizador. El administrador consulta y el analista ve únicamente cifras agregadas (Paul).
- `Sql/16_pkg_seguimiento.sql`: paquete `pkg_seguimiento` (única puerta de escritura de la app sobre alertas, sobre `pkg_deteccion`) y vistas
  `v_catalogo_regla_alerta` y `v_resumen_alerta_estado` (Paul).
- `App/`: historial de consumo paginado con filtros por fecha, estación, combustible, placa, persona, estado y modalidad. El operador ve solo
  su estación; el administrador y el fiscalizador, todas; el analista recibe únicamente resúmenes por periodo, estación, combustible y regla
  (sin personas, placas ni tickets). Separa la cantidad solicitada del volumen despachado, suma solo aprobadas y muestra litros y m³ por
  separado. El dashboard del analista deja de mostrar placas y filas individuales (Paul).
- `Sql/15_historial.sql`: vista `v_resumen_alertas_dia` (cada operación con alerta cuenta una vez) y comprobaciones de que los resúmenes
  coinciden con las tablas y no exponen datos individuales (Paul).
- `App/`: registro de abastecimientos (solo `OPERADOR`, en la estación de su cuenta) con las modalidades carga vehicular y compra
  en bidón, verificación de huella y RFID simulada, y ficha de ticket reutilizable (aprobada con importe en Bs, bloqueada con el
  motivo y sin importe). El `ADMIN` y el `FISCALIZADOR` consultan fichas de todas las estaciones; el operador, solo las de la suya.
  Un doble envío recupera el mismo ticket sin duplicar la operación (Paul).
- `Sql/14_pkg_abastecimiento.sql`: paquete `pkg_abastecimiento` (valida operador, estación y surtidor, usa la hora de Oracle,
  delega en `pkg_transacciones` y reserva la solicitud en `solicitud_operacion`), más vistas de catálogo, ficha y resúmenes
  agregados. `rol_app` lo ejecuta sin acceso a tablas ni a `pkg_transacciones` (Paul).
- `App/`: gestión de usuarios y propietarios (solo `ADMIN`). Usuarios: listado paginado con búsqueda y filtros, alta con
  confirmación de contraseña, edición de rol, persona y estación, activar, desactivar, desbloquear y restablecer contraseña.
  Propietarios: listado paginado, alta y edición de la persona (incluso sin vehículos) y ficha con la titularidad vigente e
  histórica de sus vehículos, en modo consulta (Paul).
- `Sql/13_pkg_gestion.sql`: vistas `v_gestion_*` y paquete `pkg_gestion` con la escritura de estos módulos. Comprueba al
  administrador, fija el contexto de auditoría para que `bitacora_operacion` guarde quién hizo el cambio y protege al
  último administrador activo dentro de la misma transacción. `rol_app` lo ejecuta sin tocar tablas ni `pkg_usuarios` (Paul).
- `App/`: acceso y navegación por roles. Pantalla de inicio de sesión (fondo con tres fotos y logo), sesiones del lado
  del servidor con expiración, protección CSRF, cierre de sesión por `POST`, dashboard protegido en `/`, página
  `/inicio` y menú según el rol (`ADMIN`, `OPERADOR`, `FISCALIZADOR`, `ANALISTA`). Nueva variable `SESSION_SECRET` (Paul).
- `Sql/12_pkg_acceso.sql`: paquete `pkg_acceso` (inicio de sesión y perfil sobre `pkg_usuarios.f_autenticar`). `rol_app`
  ejecuta solo este paquete, sin acceso a `pkg_usuarios` ni a las tablas de credenciales; `19_seguridad.sh` lo verifica (Paul).
- `App/`: dashboard básico de solo lectura (Node.js 22 + Express + EJS + Chart.js) con 5 indicadores,
  operaciones por mes, alertas por regla, estaciones con más bloqueos, vehículos con más alertas y últimas
  alertas pendientes; contenedor sin root y healthcheck `/salud` (Paul).
- `Sql/19_seguridad.sh`: rol `rol_app` y cuenta `u_app` que solo leen las vistas del esquema, con su
  verificación (Paul).
- `Despliegue/`: `docker-compose.prod.yml` (app y Caddy) y `Caddyfile` con HTTPS automático por el 443;
  `Scripts/desplegar.sh` y variable `DOMINIO` en `.env.example` (Paul).

## [0.4.1] - 2026-11-30

Informe completo hasta el punto 3.4 del enunciado.

### Agregado
- Informe: secciones 3 (arquitectura Docker + Oracle) y 4 (datos sintéticos), con evidencias de
  persistencia, puertos, red interna, respaldo y recuperación (Joel).

### Cambiado
- Informe: secciones 1 y 2 más compactas (casos de uso críticos y tecnologías en tablas; claves foráneas
  e índices agrupados), justificación de las claves foráneas sin índice y volumen de datos actualizado
  (Joel).
- Diagramas de arquitectura renombrados a `3_12_arquitectura_*.png` por su sección en el informe (Joel).

## [0.4.0] - 2026-11-30

Base de datos en Docker completa hasta el punto 3.4 del enunciado, y estructura final del repositorio.

### Agregado
- Estructura final del repositorio: `App/`, `Despliegue/` y `Documentacion/` (seguridad, pruebas,
  manuales), con un README en cada carpeta (Joel).
- README principal como guía para la evaluación: dónde está cada punto del enunciado y cada entregable
  (Joel).
- `CHANGELOG.md`, `CONTRIBUTING.md` (ramas, commits, PR y conflictos) y plantilla de PR (Joel).
- `Sql/12_seguridad.sh`: perfil de cuentas de servicio, rol `rol_backup` y cuenta `u_backup` que solo
  puede exportar (#5, Joel).
- `Scripts/respaldo/`: respaldo lógico con Data Pump y respaldo físico en frío, con sus restauraciones,
  verificación SHA-256 y retención; política de respaldo en `Scripts/README.md` (#5, Joel).
- `Scripts/`: `iniciar.sh`, `detener.sh`, `reiniciar.sh`, `reconstruir.sh`, `estado.sh` y
  `conectar.sh` (#6, Joel).
- Guía de instalación, operación, acceso y solución de problemas en `README.md`; descripción de los
  scripts de creación en `Sql/README.md` (#6, Joel).
- Descripción (`COMMENT ON`) de las 208 columnas en `02_tablas.sql` y verificación de que ninguna quede
  sin describir (#4, Joel).
- Diagramas de arquitectura física y lógica (Joel).
- Informe con las secciones 1 (requerimientos) y 2 (diseño), diagramas de casos de uso y modelos E-R,
  lógico y físico (Joel, 2026-11-25).

### Cambiado
- `11_datos_simulados.sql`: unas 62.000 operaciones (antes ~112.000), un segundo conductor fijo por
  vehículo y estadísticas del optimizador durante la carga. La reconstrucción completa baja de más de
  6 horas a unos 6 minutos (#4, Joel).
- `docker-compose.yml`: `stop_grace_period: 5m` para el cierre ordenado de Oracle (#6, Joel).

### Corregido
- Prueba del ejemplo 3 en `08_pkg_analisis.sql`, que fallaba al re-ejecutarla sobre la base con datos
  (Joel).
- `10_triggers.sql` recompila el esquema al final: las vistas materializadas quedaban por compilar al
  re-ejecutar los paquetes (Joel).
- Los mensajes de `01_usuario.sh` no se mostraban (#5, Joel).

## [0.3.0] - 2026-11-22

### Agregado
- `09_pkg_usuarios.sql`: usuarios de la aplicación, autenticación con bloqueo por intentos y cambio de
  clave (Paul).
- `10_triggers.sql`: triggers de integridad, inmutabilidad del historial y bitácora (Paul).
- `11_datos_simulados.sql`: generador de datos sintéticos coherentes de 6 meses (Joel).

### Corregido
- Errores de compilación del generador de datos simulados (Jared).

## [0.2.0] - 2026-11-21

### Agregado
- `06_pkg_deteccion.sql`, `07_pkg_transacciones.sql` y `08_pkg_analisis.sql`: detección de anomalías,
  registro de operaciones y análisis, con pruebas que se deshacen al terminar (Jared).
- `03_datos_base.sql`: catálogos, ubicación, precios y reglas versionadas (Jared, 2026-11-18).

### Cambiado
- Modelo rehecho con 31 tablas, reglas por cilindrada y departamento, 22 vistas y 2 vistas
  materializadas; `pkg_reglas` antes de las vistas; claves leídas desde `.env` (Jared, 2026-11-18).

## [0.1.0] - 2026-11-04

### Agregado
- `docker-compose.yml` y primeros scripts SQL del modelo (Jared).
- Investigación comparativa del problema (LG4) y primer modelo E-R (LG5) (Joel, 2026-10-15).

[Sin publicar]: https://github.com/joelmantillav/Control-deteccion-anomalias-combustible/compare/v1.0.4...working
[1.0.4]: https://github.com/joelmantillav/Control-deteccion-anomalias-combustible/releases/tag/v1.0.4
[1.0.3]: https://github.com/joelmantillav/Control-deteccion-anomalias-combustible/releases/tag/v1.0.3
[1.0.2]: https://github.com/joelmantillav/Control-deteccion-anomalias-combustible/releases/tag/v1.0.2
[1.0.1]: https://github.com/joelmantillav/Control-deteccion-anomalias-combustible/releases/tag/v1.0.1
[1.0.0]: https://github.com/joelmantillav/Control-deteccion-anomalias-combustible/releases/tag/v1.0.0
[0.6.0]: https://github.com/joelmantillav/Control-deteccion-anomalias-combustible/releases/tag/v0.6.0
[0.4.1]: https://github.com/joelmantillav/Control-deteccion-anomalias-combustible/releases/tag/v0.4.1
[0.4.0]: https://github.com/joelmantillav/Control-deteccion-anomalias-combustible/releases/tag/v0.4.0
