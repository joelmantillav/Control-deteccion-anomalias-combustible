# App

Aplicación web: interfaz gráfica (punto 3.7 del enunciado) y dashboard gerencial (punto 3.8).

> **Estado:** completa. Acceso con sesión y menú por rol; gestión de usuarios, propietarios, vehículos, estaciones,
> surtidores, reglas y precios (`ADMIN`); registro de abastecimientos con ficha de ticket (`OPERADOR`); historial con el alcance de cada rol;
> seguimiento y revisión de alertas (`FISCALIZADOR`), y el dashboard con los 9 indicadores del equipo. La interfaz es para
> escritorio.

## Módulos

| Parte | Archivo | Qué hace |
|---|---|---|
| Acceso | `src/rutas/acceso.js` | `GET/POST /login` y `POST /logout` |
| Inicio | `src/rutas/inicio.js` | `GET /inicio`: datos de la cuenta y pantallas disponibles (todos los roles) |
| Dashboard | `src/rutas/dashboard.js` | `GET /` (solo `ADMIN`, `FISCALIZADOR` y `ANALISTA`) |
| Usuarios | `src/rutas/usuarios.js`, `src/servicios/usuarios.js`, `src/repositorio/usuarios.js` | Listado, alta, edición, estados y contraseña (solo `ADMIN`) |
| Abastecimientos | `src/rutas/operaciones.js`, `src/servicios/operaciones.js`, `src/repositorio/operaciones.js` | Formulario (solo `OPERADOR`) y ficha de ticket (`ADMIN`, `FISCALIZADOR` y `OPERADOR`) |
| Reglas y precios | `src/rutas/reglas.js`, `src/servicios/parametros.js`, `src/repositorio/parametros.js`, `public/js/reglas.js` | Versiones nuevas de reglas, reglas para un ámbito nuevo, bajas y precios, siempre desde ahora o una fecha futura (solo `ADMIN`; la base lo vuelve a comprobar en `pkg_parametros`) |
| Vehículos y estaciones | `src/rutas/vehiculos.js`, `src/rutas/estaciones.js`, `src/servicios/vehiculos.js`, `src/servicios/estaciones.js`, `src/repositorio/flota.js` | Altas, ediciones, titularidad, estaciones y surtidores (solo `ADMIN`) |
| Alertas | `src/rutas/alertas.js`, `src/servicios/alertas.js`, `src/repositorio/alertas.js` | Bandeja, detalle y revisión de alertas (`FISCALIZADOR` revisa, `ADMIN` consulta, `ANALISTA` ve cifras) |
| Historial | `src/rutas/historial.js`, `src/servicios/historial.js`, `src/repositorio/historial.js` | Historial individual (`OPERADOR`, `ADMIN`, `FISCALIZADOR`) y resúmenes (`ANALISTA`) |
| Propietarios | `src/rutas/propietarios.js`, `src/servicios/personas.js`, `src/repositorio/personas.js` | Listado, alta, edición y ficha con titularidad (solo `ADMIN`) |
| Sesión y roles | `src/middleware/sesion.js` | Sesión, CSRF, `requiereSesion` y `requiereRol(...)` |
| Menú | `src/menu.js` | Pantallas y roles que las ven; de aquí salen el menú y la pantalla de inicio de cada rol |
| Autenticación | `src/servicios/acceso.js`, `src/repositorio/acceso.js` | Llama a `combustible.pkg_acceso` (que usa `pkg_usuarios.f_autenticar`) |
| Dashboard (servicio) | `src/servicios/dashboard.js` | Valida los filtros, arma los 9 indicadores y la comparación con el mes anterior, y reutiliza el resultado 60 s (`CACHE_SEGUNDOS`) |
| Dashboard (repositorio) | `src/repositorio/dashboard.js` | Consultas **solo a vistas**: las `v_ind_*` de cada indicador, `v_situaciones_criticas` y, para el resumen general, `v_rendimiento_estacion`, `v_resumen_anomalias`, `v_ranking_vehiculos_alertas`, `v_alertas_pendientes` y `mv_ventas_estacion_dia` |
| Vistas | `views/login.ejs`, `views/inicio.ejs`, `views/dashboard.ejs`, `views/usuarios/`, `views/propietarios/`, `views/abastecimientos/`, `views/operaciones/`, `views/historial/`, `views/alertas/`, `views/vehiculos/`, `views/estaciones/`, `views/reglas/` | Una carpeta por módulo; `parciales/` tiene la cabecera, el pie, la paginación y la comparación de periodos del dashboard |
| Salud | `GET /salud` | Responde `ok` si la base contesta; sin sesión, lo usa el healthcheck del contenedor |

Bootstrap y Chart.js se sirven desde `node_modules` (sin CDN) y las páginas no tienen scripts ni estilos en línea,
para cumplir la política de seguridad de contenido.

## Acceso y roles

- **Autenticación:** `POST /login` llama a `combustible.pkg_acceso.p_iniciar_sesion`, que valida con
  `pkg_usuarios.f_autenticar` (hash con sal, bloqueo a los 5 intentos fallidos y registro en `bitacora_acceso_app`) y
  devuelve el ID, el nombre de usuario, el rol y la estación asignada. Los datos viajan como parámetros enlazados.
  Credenciales incorrectas, usuario inexistente y cuenta bloqueada o inactiva dan **el mismo mensaje**.
- **Mínimo privilegio:** `u_app` lee las vistas del esquema y ejecuta solo `pkg_sesion`, `pkg_acceso`, `pkg_gestion`,
  `pkg_abastecimiento`, `pkg_seguimiento` y `pkg_flota`; no tiene ningún permiso directo sobre tablas. No ve `usuario_app`
  (donde están el hash y la sal) ni puede ejecutar `pkg_usuarios`: la gestión de cuentas pasa por `pkg_gestion`.
- **Acceso por fila:** en cada consulta `src/db.js` fija el usuario del pedido en Oracle (`pkg_sesion`); la base filtra
  así lo que ve cada rol (un `OPERADOR` solo su estación) y la auditoría registra el usuario de la aplicación.
- **Sesión:** del lado del servidor (cookie `sid` con el identificador firmado). Se cierra a los
  `SESION_MINUTOS` de inactividad (30) o a las `SESION_HORAS_MAX` de haber iniciado (8). El identificador se
  **regenera al iniciar sesión**. Cada `SESION_REVALIDAR_SEG` (60 s) se vuelve a consultar a Oracle: si la cuenta se
  bloqueó o desactivó, la sesión se cierra, y si cambió el rol o la estación, se actualiza. Las sesiones viven en
  memoria: **se pierden al reiniciar la app** (hay que volver a ingresar).
- **Cookie:** `HttpOnly`, `SameSite=Lax` y `Secure` cuando la petición llegó por HTTPS. Detrás de Caddy se define
  `TRUST_PROXY=1` (ya está en `docker-compose.prod.yml`); en local por HTTP no se define y la cookie funciona sin `Secure`.
- **CSRF:** cada sesión tiene un token que viaja en el campo oculto `_csrf` de los formularios de ingreso y cierre de
  sesión; un `POST` sin token válido recibe 403.
- **Cierre de sesión:** solo por `POST /logout`: destruye la sesión en el servidor, borra la cookie y vuelve al login.
- **Roles:** `ADMIN`, `OPERADOR`, `FISCALIZADOR` y `ANALISTA`. Para proteger una ruta nueva:

  ```js
  rutas.get('/algo', requiereRol('ADMIN', 'FISCALIZADOR'), handler)   // 403 si el rol no coincide; al login si no hay sesión
  ```

  y registrar la pantalla en `src/menu.js` con los mismos roles, para que el enlace aparezca solo a quien puede entrar.

| Rol | Entra a | Pantalla inicial |
|---|---|---|
| `ADMIN` | `/inicio`, el dashboard `/`, `/historial`, `/alertas` (consulta), `/usuarios`, `/propietarios`, `/vehiculos`, `/estaciones` y `/reglas` (reglas y precios) | `/` |
| `FISCALIZADOR` | `/inicio`, el dashboard `/`, `/historial` y `/alertas` (revisa) | `/` |
| `ANALISTA` | `/inicio`, el dashboard `/`, `/historial` y `/alertas` (solo cifras agregadas) | `/` |
| `OPERADOR` | `/inicio`, `/abastecimientos/nuevo` y `/historial` de su estación (el dashboard muestra todas las estaciones, por eso `/` le da 403) | `/inicio` |

`/usuarios`, `/propietarios`, `/vehiculos` y `/estaciones` se montan con `requiereRol('ADMIN')` en `src/servidor.js`:
**todas** sus rutas (lectura, escritura y búsquedas JSON) dan 403 a los demás roles y redirigen al login sin sesión.

### Variables de entorno

| Variable | Obligatoria | Por defecto | Qué es |
|---|---|---|---|
| `DB_CLAVE` | Sí | | Clave de `u_app` (`APP_DB_PWD` del `.env`) |
| `SESSION_SECRET` | Sí | | Firma la cookie de sesión. Mínimo 32 caracteres: `openssl rand -hex 32` |
| `DB_USUARIO` / `DB_CADENA` | No | `u_app` / `oracle:1521/FREEPDB1` | Usuario y cadena de conexión |
| `PUERTO` | No | `3000` | Puerto de la app |
| `SESION_MINUTOS` | No | `30` | Inactividad máxima |
| `SESION_HORAS_MAX` | No | `8` | Duración máxima de una sesión |
| `SESION_REVALIDAR_SEG` | No | `60` | Cada cuánto se comprueba en Oracle que la cuenta sigue activa |
| `TRUST_PROXY` | No | sin definir | `1` detrás de Caddy |
| `CACHE_SEGUNDOS` | No | `60` | Cache del dashboard |

## Ejecutar en local

La app ya está en el `docker-compose.yml` de la raíz: `Scripts/iniciar.sh` (o `docker compose up -d`) la construye y la
levanta en **http://localhost:3000**, conectada a `oracle:1521` por la red interna. Tras cambiar el código:

```bash
docker compose up -d --build app
```

Para desarrollar con recarga automática, fuera del contenedor (detener antes el de la app para liberar el puerto):

```bash
cd App && npm install
DB_CLAVE='clave de APP_DB_PWD' DB_CADENA=localhost:1521/FREEPDB1 \
SESSION_SECRET="$(openssl rand -hex 32)" npm run dev    # http://localhost:3000
```

En la nube corre en su propio contenedor junto a Oracle y Caddy: ver [Despliegue/](../Despliegue/).

**Usuario de cada pedido en Oracle.** La base filtra filas por estación (VPD, ver
[Sql/README](../Sql/README.md#qué-usa-la-aplicación)) y `u_app` sin usuario fijado no ve operaciones ni alertas. `src/db.js`
lo resuelve: el middleware `usuarioDelPedido` guarda el id del usuario de la sesión (`AsyncLocalStorage`) y cada
`consultar`/`ejecutar` llama `pkg_sesion.p_iniciar` al tomar la conexión y `p_terminar` antes de devolverla al pool. Así un
operador solo ve su estación aunque una consulta olvide filtrar, y la auditoría registra el usuario de la aplicación.

## Probar el acceso en local

**1. Cuenta de prueba.** `Sql/19_seguridad.sh` fija la clave de `admin` (`ADMIN_APP_PWD` del `.env`) y la de una cuenta
por rol: `fiscal01`, `analista01` y `operador01` (`DEMO_PWD`). Los demás usuarios sintéticos (`fiscal02`, `operador02`...)
quedan con claves aleatorias que nadie conoce. Para entrar con uno de ellos hay que fijar una clave (mínimo 10 caracteres,
con letra y número). Se pasa por una variable de entorno de la terminal, **nunca en un archivo del repositorio ni escrita
en el comando**:

```bash
read -rs CLAVE_PRUEBA; export CLAVE_PRUEBA        # escribir la clave; no se muestra
docker exec -i oracle-combustible sqlplus -s / as sysdba <<EOF
ALTER SESSION SET CONTAINER = FREEPDB1;
ALTER SESSION SET CURRENT_SCHEMA = combustible;
DECLARE l_id NUMBER;
BEGIN
  SELECT id_usuario INTO l_id FROM usuario_app WHERE username = 'analista01';
  pkg_usuarios.p_restablecer_clave(l_id, '${CLAVE_PRUEBA}');
  COMMIT;
END;
/
EOF
```

Repetir con otro `username` para probar cada rol (`operador01` tiene estación asignada). `p_restablecer_clave` también
desbloquea la cuenta. Para probar el rechazo de cuentas no disponibles, cambiar su estado con
`pkg_usuarios.p_cambiar_estado(l_id, 'BLOQUEADO')` o `'INACTIVO'` y volver a `'ACTIVO'` al terminar. Una cuenta se
bloquea sola con 5 claves incorrectas seguidas.

**2. Qué verificar en el navegador** (`http://localhost:3000`):

| Prueba | Resultado esperado |
|---|---|
| Abrir `/` sin sesión | Redirige a `/login` |
| `/salud` sin sesión | `{"estado":"ok"}` |
| Credenciales incorrectas, usuario inexistente, cuenta bloqueada o inactiva | El mismo mensaje genérico; el formulario no se mueve |
| Ingresar como `analista01`, `fiscal01` o `admin` | Va al dashboard; el menú muestra Inicio y Dashboard |
| Ingresar como `operador01` | Va a `/inicio`; abrir `/` da «Acceso denegado» (403) |
| Botón «Cerrar sesión» | Vuelve al login; «Atrás» del navegador no muestra el dashboard |
| Login con movimiento reducido (sistema operativo, o DevTools → Rendering → `prefers-reduced-motion`) | Queda fija la foto del altiplano |
| Login sin movimiento reducido | Las fotos cambian cada 8 s con fundido: altiplano, Cristo, catedral |

**3. Desde la terminal** (reglas de sesión y CSRF):

```bash
U=http://localhost:3000
curl -s -o /dev/null -w '%{http_code} %{redirect_url}\n' $U/                         # 302 .../login
curl -s -o /dev/null -w '%{http_code}\n' -X POST -d 'usuario=x&clave=y' $U/login      # 403 (sin _csrf)
curl -s $U/salud                                                                     # {"estado":"ok"}
```

## Usuarios y propietarios

**Usuarios** (`/usuarios`)

- Listado de 10 por página, con búsqueda por nombre de usuario (sin distinguir mayúsculas; `%` y `_` se toman literales) y
  filtros por rol y estado. Muestra usuario, rol, estación, estado y último acceso.
- Alta: usuario (minúsculas, números, punto o guion bajo; 3 a 30; empieza con letra), rol, persona vinculada opcional
  (se busca por nombre o documento), estación obligatoria solo para el operador, contraseña inicial y confirmación. La
  política de contraseña (10 a 64 caracteres, letra y número, sin espacios) la aplica `pkg_usuarios` y el mensaje sale junto al campo.
- Ficha de la cuenta: editar rol, persona y estación; acciones **Activar**, **Desactivar** y **Desbloquear** según el estado
  (inactiva: activar; activa: desactivar; bloqueada: desbloquear o desactivar); y **restablecer la contraseña** (también
  desbloquea). Las cuentas no se borran: al desactivarlas se conservan sus datos y su historial.
- **Último administrador:** no se puede quitar el rol `ADMIN` ni desactivar al único `ADMIN` activo. La regla está en
  `pkg_gestion` (Oracle), dentro de la misma transacción que modifica la cuenta y con los administradores activos bloqueados
  (`FOR UPDATE`), así que dos administradores que se degraden a la vez no pueden dejar el sistema sin ninguno. El bloqueo
  automático por 5 intentos fallidos no pasa por esa regla: un administrador bloqueado se recupera con «Desbloquear».

**Propietarios** (`/propietarios`)

- Listado de 10 por página con búsqueda por nombre o documento. Alta y edición de los datos de `persona`: tipo (CI o
  pasaporte), número, complemento (solo CI), nombres, apellidos (al menos uno) y nacionalidad. Se puede registrar a una
  persona sin vehículos. Un documento repetido da el mensaje «Ya existe una persona con el documento…».
- Ficha: datos personales y los vehículos vinculados (placa, clase, servicio Particular, Público u Oficial, fechas y estado).
  La titularidad **vigente** (sin fecha de baja) va primero y la **histórica** después. Es solo consulta: vincular vehículos,
  transferir y cambiar vigencias corresponde al módulo de vehículos.

**Oracle (mínimo privilegio).** `u_app` no escribe en ninguna tabla: lee las vistas `v_gestion_usuarios`, `v_gestion_personas`,
`v_gestion_titularidad` y `v_gestion_estaciones` (sin hash ni sal) y ejecuta `pkg_gestion` (además de `pkg_acceso`). Cada
procedimiento de `pkg_gestion` recibe el ID del administrador que actúa, comprueba que siga siendo `ADMIN` y `ACTIVO` y fija
`CLIENT_IDENTIFIER` con su usuario antes de modificar, así `bitacora_operacion` guarda quién hizo cada cambio (el alta de
persona se registra desde el propio paquete). Al terminar limpia el contexto para que la conexión vuelva limpia al pool.
Reutiliza `pkg_usuarios` y no hace `COMMIT`: la app confirma al terminar el bloque. Aplicar sobre una base existente:
ver [Sql/README.md](../Sql/README.md).

## Probar usuarios y propietarios

Requiere la base con `13_pkg_gestion.sql` aplicado y una clave para `admin` (ver «Cuenta de prueba» arriba). Entrar como `admin` y comprobar:

| Prueba | Resultado esperado |
|---|---|
| Menú como `admin` / como `analista01` | `admin` ve Usuarios y Propietarios; los demás roles no |
| `/usuarios` y `/propietarios` como `analista01`, `fiscal01` u `operador01` | «Acceso denegado» (403); sin sesión, redirige al login |
| Listado: buscar `operador0`, filtrar por rol y estado, ir a la página 2 | Los filtros se conservan al paginar; «Limpiar» los quita |
| Nuevo usuario: contraseña corta o confirmación distinta | Error junto al campo; no se crea nada |
| Nuevo usuario con rol Operador y sin estación | «El operador debe tener una estación asignada» |
| Nuevo usuario repetido | «Ya existe el usuario…» |
| Crear un usuario válido y entrar con él | Ingresa; su rol define el menú |
| Desactivar y activar una cuenta, desbloquear una bloqueada (`bloqueado01`) | El estado cambia y el botón siguiente depende del estado |
| Restablecer la contraseña | La anterior deja de servir; la nueva sirve |
| Desactivar a `admin` o cambiarle el rol, siendo el único administrador | «Debe quedar al menos un administrador activo…» |
| Nuevo propietario con un CI ya registrado | «Ya existe una persona con el documento CI…» |
| Propietario sin vehículos, y propietario con vehículos | La ficha avisa que no tiene vehículos / muestra Vigente antes que Histórico |

Comprobar la auditoría tras los cambios (como administrador de Oracle):

```bash
docker exec -i oracle-combustible sqlplus -s / as sysdba <<'SQL'
ALTER SESSION SET CONTAINER = FREEPDB1;
SELECT usuario_app, tabla, operacion, id_registro, modulo
  FROM combustible.bitacora_operacion
 WHERE tabla IN ('USUARIO_APP', 'PERSONA') ORDER BY id_bitacora DESC FETCH FIRST 10 ROWS ONLY;
SQL
```

`usuario_app` es el administrador que hizo el cambio y `modulo` es `APP_COMBUSTIBLE`.

## Registro de abastecimientos

**Formulario** (`/abastecimientos/nuevo`, solo `OPERADOR`). Dos modalidades en pestañas; ambas piden persona (se busca por
nombre o documento), surtidor, combustible y cantidad (en litros o m³ según el combustible):

- **Carga vehicular:** añade la placa y la lectura RFID.
- **Compra en bidón:** añade el número de recipientes y el motivo declarado (opcional).
- **Verificación simulada:** «Huella verificada» y «RFID leído» son casillas simuladas (no hay lector). Vienen marcadas;
  si se desmarcan, Oracle lo trata como falla de identificación y cobra a precio internacional.

**Permisos.** Solo el `OPERADOR` registra y únicamente en la estación de su cuenta: se toma de la sesión, se muestra como dato
fijo y el formulario no la envía. El servidor comprueba que el surtidor sea de esa estación y esté activo, y
`pkg_abastecimiento` lo vuelve a comprobar en Oracle (`-20022`), junto con que quien llama sea un operador activo (`-20021`) y que
la estación maneje el combustible (`-20025`). La fecha y la hora las pone Oracle.

**Oracle decide.** `pkg_abastecimiento` delega en `pkg_transacciones.p_registrar_carga_vehicular` y `p_registrar_compra_bidon`:
precios, alertas y estado (aprobada o bloqueada) salen de las reglas de la base, no de la aplicación. `u_app` no ejecuta
`pkg_transacciones` ni escribe en tablas; solo ejecuta `pkg_abastecimiento` y lee vistas.

**Una sola transacción.** La operación, su detalle, sus alertas y la reserva de la solicitud se guardan juntas con un solo
`COMMIT` al terminar el bloque. Una operación **bloqueada es un resultado válido**: se guarda con sus alertas y se muestra su
ficha. Ante un fallo técnico Oracle deshace todo (la persona ve un error genérico y puede reintentar).

**Doble envío y reintentos.** Cada formulario lleva un `token` único (32 hex). `solicitud_operacion` lo guarda junto al ticket:
repetir la misma solicitud (doble clic, «atrás» y reenviar, dos pestañas) devuelve el mismo ticket sin duplicar la operación,
incluso si llegan a la vez (la segunda espera a la primera). Un token de otro usuario se rechaza (`-20023`).

**Ficha de operación** (`/operaciones/:ticket`). Ticket, estado, fecha, estación, surtidor, modalidad, placa o bidón, persona,
combustible, cantidad y unidad. Aprobada: «Cantidad despachada» e **importe en Bs** (y cuánto fue a precio subvencionado e
internacional). Bloqueada: «Cantidad solicitada» y el **motivo del bloqueo**, sin importe por cobrar. Acceso:

| Rol | Fichas que puede abrir |
|---|---|
| `OPERADOR` | Solo las de su estación; un ticket ajeno responde 404 igual que uno inexistente |
| `ADMIN`, `FISCALIZADOR` | De todas las estaciones |
| `ANALISTA` | Ninguna (403) |

## Historial de consumo

`/historial` lo abren los cuatro roles, pero **cada rol ve solo su alcance y el servidor lo aplica en cada consulta** (no basta con
ocultar botones). Una operación es una fila de `v_historial_carga`; los totales se calculan sobre esas filas, así que una operación
que activó varias reglas se cuenta una sola vez.

| Rol | Qué recibe |
|---|---|
| `OPERADOR` | Historial individual **solo de su estación** (la de la sesión; un `?estacion=` del navegador se ignora). Fichas solo de su estación |
| `ADMIN`, `FISCALIZADOR` | Historial individual de **todas las estaciones** y fichas de cualquier ticket |
| `ANALISTA` | **Solo resúmenes**: por periodo (mes o día), estación y combustible, y por regla de detección. Conteo de aprobadas y bloqueadas y volumen despachado. Sin nombres, documentos, placas, tickets ni enlaces al detalle; los parámetros `placa`, `persona`, `estado` y `tipo` se ignoran y `/operaciones/:ticket` le da 403 |

**Historial individual.** Filtros por fecha (desde y hasta), estación (no para el operador), combustible, placa (parcial), persona (nombre o
documento), estado y modalidad. Por defecto muestra los últimos 30 días; al enviar el formulario se respeta lo escrito, incluidas
las fechas vacías. Diez filas por página y los enlaces de página conservan los filtros. Cada fila separa la **cantidad solicitada** del
**volumen despachado** (en una bloqueada el despachado es «—»). Las compras en bidón no tienen placa y se marcan «Bidón». «Ver detalle» abre la ficha de la tarea 3.

**Totales del filtro.** Consumo = solo operaciones **aprobadas**; lo solicitado en las bloqueadas se muestra aparte («no despachado») y nunca
suma al volumen despachado. Litros y metros cúbicos se muestran separados porque no se pueden sumar.

**Resumen del analista.** Sale de las vistas agregadas `v_resumen_operaciones_dia`, `v_resumen_reglas_dia` y `v_resumen_alertas_dia`, que no tienen
columnas de personas, placas, vehículos ni tickets. En «Por regla» una operación con varias reglas aparece en cada una, por eso esas filas no se suman entre sí;
«Operaciones que activaron al menos una regla» cuenta cada operación una sola vez.

**Dashboard.** Para el `ANALISTA` el dashboard ya no incluye el ranking de vehículos con placas ni las alertas pendientes una por una: recibe las
alertas pendientes agrupadas por regla y estación. `ADMIN` y `FISCALIZADOR` ven lo mismo que antes; cada alcance tiene su propia copia en memoria. El resto del dashboard no cambió.

## Probar el historial

Requiere `14_pkg_abastecimiento.sql` y `15_historial.sql` aplicados y las cuentas de prueba de «Cuenta de prueba».

| Prueba | Resultado esperado |
|---|---|
| Entrar como `operador01` y abrir Historial | Solo operaciones de su estación; sin selector ni columna de estación |
| Añadir `?estacion=<otra>` a la dirección | Se ignora: sigue mostrando su estación |
| Filtrar por estado, combustible, placa parcial, persona, modalidad y fechas, y combinarlos | El total coincide con la consulta equivalente en Oracle |
| Modalidad «Compra en bidón» | Filas con «Bidón» en lugar de placa |
| Ir a la página 2 y a una fuera de rango | Los filtros se conservan; una página inexistente muestra la última |
| Abrir `/operaciones/<ticket de otra estación>` como operador | 404 |
| Totales con y sin combustible | Aprobadas y bloqueadas separadas; el volumen despachado no incluye las bloqueadas; litros y m³ por separado |
| Entrar como `fiscal01` o `admin` | Todas las estaciones; filtro por estación; «Ver detalle» abre cualquier ticket |
| Entrar como `analista01` | Resúmenes sin placas, personas ni tickets; ni `Ver detalle` ni enlaces a `/operaciones/` |
| Como analista, añadir `?placa=...&persona=...` y abrir `/operaciones/<ticket>` | Los parámetros no cambian nada; la ficha da 403 |
| Dashboard como `analista01` / como `fiscal01` | El analista no ve placas ni el ranking de vehículos; el fiscalizador sí |

Comprobar los agregados contra Oracle (como administrador de la base):

```bash
docker exec -i oracle-combustible sqlplus -s / as sysdba <<'SQL'
ALTER SESSION SET CONTAINER = FREEPDB1;
SELECT estado, COUNT(*), SUM(cantidad_total) FROM combustible.transaccion
 WHERE fecha_hora >= DATE '2026-11-01' AND fecha_hora < DATE '2026-12-01' GROUP BY estado;
SQL
```

El volumen despachado de la pantalla es la suma de la fila `APROBADA` (por unidad); la fila `BLOQUEADA` no entra en el consumo.

## Seguimiento de alertas

`/alertas` abre con las alertas **pendientes**, de la más grave a la menos grave y, dentro de cada gravedad, de la más antigua a la más
reciente. Filtros: estado, gravedad, regla, estación y fecha de detección; diez filas por página y los filtros se conservan al paginar.
Cada fila muestra regla, gravedad, fecha, estación, placa (si hay), valor observado y umbral. El detalle (`/alertas/:id`) enlaza la
**ficha del ticket** existente cuando la alerta es de una transacción; si es de estación (por ejemplo `DESBALANCE_YPFB`) no hay ticket y muestra
la **semana afectada**.

| Rol | Qué puede hacer |
|---|---|
| `FISCALIZADOR` | Bandeja, detalle y **revisar** (confirmar o descartar) |
| `ADMIN` | Bandeja y detalle; no revisa (el servidor responde 403 al `POST`) |
| `ANALISTA` | Solo cifras agregadas por regla y estación (`v_resumen_alerta_estado`); sin placas, personas ni tickets; el detalle da 403 |
| `OPERADOR` | Sin acceso a Alertas (403). Conserva el motivo del bloqueo en la ficha del ticket de su estación |

**Revisión.** La aplicación llama a `pkg_seguimiento.p_revisar`, que solo admite a un fiscalizador activo, exige observación con texto para
**descartar** (confirmar la admite vacía), fija el contexto de auditoría y delega en `pkg_deteccion.p_revisar_alerta`. La identidad sale de
la sesión y la fecha la pone Oracle: lo que llegue en el formulario no cuenta. La alerta revisada conserva resultado, observación, revisor y
fecha, y ya no se modifica (un trigger lo impide). `p_revisar_alerta` bloquea la fila (`FOR UPDATE`): si dos fiscalizadores revisan a la
vez, gana la primera revisión confirmada y la segunda ve el aviso «ya fue atendida» sin pisarla.

### Aplicar en una base existente (conservando el volumen)

```bash
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/12_pkg_acceso.sql
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/16_pkg_seguimiento.sql
docker exec -i oracle-combustible bash /opt/oracle/scripts/setup/19_seguridad.sh
```

`16_pkg_seguimiento.sql` crea el paquete y las vistas `v_catalogo_regla_alerta` y `v_resumen_alerta_estado` y se autoverifica dentro de un `SAVEPOINT`. Es re-ejecutable.

## Vehículos, estaciones y surtidores

Solo el `ADMIN` entra a estos módulos (el servidor responde 403 a cualquier otro rol, también en los `POST`). Las consultas que los otros roles
necesitan (catálogo de surtidores del operador, filtros de estación en el historial y en alertas) siguen en sus propios flujos y no cambian.
Toda escritura pasa por `pkg_flota`, que comprueba que quien llama sea un administrador activo, aplica las reglas y deja constancia en
`bitacora_operacion`; la aplicación no tiene permisos sobre las tablas.

**Vehículos** (`/vehiculos`). Búsqueda por placa (parcial) y país; alta, edición y ficha de detalle. La placa es única **por país** (la misma
placa en otro país es otro vehículo). Un vehículo es *nacional* (ficha de Aduana obligatoria: chasis único, combustible, marca, modelo, año,
cilindrada y tanque; DUI, procedencia y fecha de nacionalización opcionales; RFID opcional y único) o *extranjero* (sin ficha ni RFID, como
exige el modelo). El origen no se cambia al editar. Al crear se puede registrar el titular inicial.

**Titularidad.** La ficha muestra el titular vigente y los anteriores con clase, servicio y fechas. «Cambiar titular» elige a una persona ya
registrada (buscador), clase, servicio y la **fecha efectiva**: cierra la titularidad anterior (`fecha_baja`) y abre la nueva (`fecha_alta`) en
esa misma fecha y en una sola transacción. La fecha no puede ser futura ni anterior o igual al inicio de la titularidad vigente. El vehículo
se bloquea durante el cambio y el formulario lleva la titularidad que la persona vio: si otra solicitud la cambió antes, se rechaza con el aviso
«cambió mientras tanto» y el índice único `ux_ruat_vigente` es la última barrera (un solo titular vigente). El cambio se ve en la ficha del
propietario (Propietarios) como vigente o histórico. **Los beneficios abiertos del vehículo se cierran en la fecha efectiva**: el beneficio
pertenece al titular anterior y el nuevo debe solicitarlo.

**Estaciones** (`/estaciones`). Búsqueda por nombre, NIT o municipio; alta y edición de nombre, NIT (5 a 20 dígitos, único), municipio, zona,
dirección, latitud (-90 a 90), longitud (-180 a 180) y condición fronteriza. El teléfono, el responsable y el número de cara de las maquetas no
existen en el modelo y no se muestran. La alta no crea tanques: los combustibles que maneja una estación (`tanque_estacion`) no se gestionan aquí.

**Surtidores.** Se agregan, se edita su código y se activan o desactivan desde la ficha de la estación; el código (letras, números y guiones,
en mayúsculas) es único por estación. Un surtidor **inactivo conserva sus operaciones** (el ticket anterior lo sigue mostrando) y queda fuera de
los registros nuevos: el formulario del operador no lo ofrece y, si alguien lo envía a mano, la aplicación y Oracle (`pkg_abastecimiento` -20022 y
`pkg_transacciones` -20002) lo rechazan.

### Aplicar en una base existente (conservando el volumen)

```bash
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/12_pkg_acceso.sql
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/17_pkg_flota.sql
docker exec -i oracle-combustible bash /opt/oracle/scripts/setup/19_seguridad.sh
```

`17_pkg_flota.sql` crea las vistas `v_catalogo_tipo_vehiculo`, `v_catalogo_combustible`, `v_catalogo_municipio`, `v_gestion_vehiculos`,
`v_gestion_titularidad_vehiculo`, `v_gestion_estaciones_det` y `v_gestion_surtidores`, y el paquete `pkg_flota`, y se
autoverifica dentro de un `SAVEPOINT`. No toca datos y se puede repetir.

## Probar vehículos y estaciones

| Prueba | Resultado esperado |
|---|---|
| `operador01`, `fiscal01` o `analista01` abren `/vehiculos` o `/estaciones` | 403; el menú no muestra esas pantallas |
| `admin` busca por placa y país | El total coincide con Oracle |
| Alta con placa y país ya existentes | Se rechaza; la misma placa en otro país se acepta |
| Alta con RFID o chasis repetidos, año 1800, cilindrada 0 | Mensaje por campo y nada queda a medias |
| Cambiar titular con fecha futura, igual al inicio, o a la misma persona | Se rechaza y la titularidad no cambia |
| Cambiar titular con una fecha válida | La anterior queda cerrada y la nueva abierta ese día; el historial se conserva y se ve en Propietarios |
| Dos cambios simultáneos con la misma titularidad vista | Uno se aplica y el otro avisa «cambió mientras tanto» |
| Estación con NIT repetido, latitud 91 o longitud -181 | Se rechaza con el mensaje del campo |
| Surtidor con código repetido en la misma estación | Se rechaza; el mismo código en otra estación se acepta |
| Desactivar un surtidor con operaciones | El ticket anterior lo sigue mostrando; el operador ya no lo ve y una petición directa se rechaza |

## Probar alertas

| Prueba | Resultado esperado |
|---|---|
| `fiscal01` abre Alertas | Pendientes primero; las de gravedad Alta y más antiguas arriba |
| Filtrar por estado, gravedad, regla, estación y fechas, solos y combinados | El total coincide con Oracle |
| Abrir una alerta de transacción | Enlace «Ver ficha del ticket» que abre la ficha |
| Abrir una alerta `DESBALANCE_YPFB` | Muestra la semana afectada y no hay enlace a ticket |
| Confirmar sin observación | Queda confirmada, con revisor y fecha de Oracle |
| Descartar sin observación | Se rechaza; la alerta sigue pendiente |
| Descartar con observación | Queda descartada y la observación visible |
| Enviar dos revisiones a la vez | Gana una; la otra ve «ya fue atendida» |
| `admin` abre el detalle / intenta revisar | Ve el detalle sin formulario; el `POST` da 403 |
| `analista01` abre Alertas / `/alertas/<id>` | Solo cifras / 403 |
| `operador01` abre `/alertas` | 403 |

## Probar abastecimientos

Requiere `14_pkg_abastecimiento.sql` aplicado y la contraseña de prueba de `operador01` (restablecerla como se explica en
«Cuenta de prueba»). Entrar como `operador01` y comprobar:

| Prueba | Resultado esperado |
|---|---|
| Menú como `operador01` / como `admin` | Solo el operador ve Abastecimientos; `/abastecimientos/nuevo` da 403 a los demás roles |
| Abrir el formulario | La estación aparece fija; el selector solo ofrece los surtidores activos de esa estación |
| Carga vehicular con una placa válida, 10 L | Ficha «Operación aprobada» con importe en Bs |
| Carga con 5000 L | Ficha «Operación bloqueada» con el motivo y sin importe; la alerta queda en `alerta` |
| Compra en bidón (2 recipientes, motivo libre) | Ficha con recipientes y motivo; sin placa |
| Combustible GNV | La cantidad se expresa en m³ |
| Recargar la ficha o reenviar el formulario con «atrás» | Mismo ticket; no se duplica la operación |
| Cantidad 0, placa inexistente, 0 recipientes, sin persona | Error junto al campo; no se crea nada |
| Abrir `/operaciones/<ticket de otra estación>` como operador | 404 |
| Abrir el mismo ticket como `admin` o `fiscal01` | 200 |

Comprobaciones en Oracle (como administrador de la base):

```bash
docker exec -i oracle-combustible sqlplus -s / as sysdba <<'SQL'
ALTER SESSION SET CONTAINER = FREEPDB1;
SELECT nro_ticket, estado, tipo_transaccion, cantidad_total, monto_bs FROM combustible.v_historial_carga
 ORDER BY id_transaccion DESC FETCH FIRST 5 ROWS ONLY;
SELECT COUNT(*) FROM combustible.solicitud_operacion;
SQL
```

## Diseño previsto

Ver [Diagramas/3_12_arquitectura_logica.png](../Diagramas/3_12_arquitectura_logica.png).

| Capa | Tecnología | Responsabilidad |
|---|---|---|
| Presentación | EJS + Bootstrap + Chart.js | Páginas, formularios, tablas y gráficos del dashboard |
| Lógica | Node.js 22 LTS + Express | Rutas, sesión, autorización por rol, validación de entradas |
| Persistencia | node-oracledb (modo thin) | Pool de conexiones con la cuenta `u_app`: **solo ejecuta los paquetes que se le autorizan (hoy `pkg_acceso`) y lee vistas**, nunca escribe directo en las tablas |

La aplicación corre en su propio contenedor, en la red interna `red-combustible`, y se conecta a
`oracle:1521/FREEPDB1` sin pasar por el puerto publicado.

## Módulos previstos

Vehículos, estaciones, revisión de alertas y dashboard con
9 indicadores (3 por integrante).
