# App

Aplicación web: interfaz gráfica (punto 3.7 del enunciado) y dashboard gerencial (punto 3.8).

> **Estado:** en curso. Hay **acceso con sesión y menú por rol**, y un **dashboard básico de solo lectura** (`/`).
> Faltan la gestión de usuarios y propietarios, los formularios de operaciones y los 9 indicadores del equipo
> (3 por integrante).

## Qué hay hoy

| Parte | Archivo | Qué hace |
|---|---|---|
| Acceso | `src/rutas/acceso.js` | `GET/POST /login` y `POST /logout` |
| Inicio | `src/rutas/inicio.js` | `GET /inicio`: datos de la cuenta y pantallas disponibles (todos los roles) |
| Dashboard | `src/rutas/dashboard.js` | `GET /` (solo `ADMIN`, `FISCALIZADOR` y `ANALISTA`) |
| Sesión y roles | `src/middleware/sesion.js` | Sesión, CSRF, `requiereSesion` y `requiereRol(...)` |
| Menú | `src/menu.js` | Pantallas y roles que las ven; de aquí salen el menú y la pantalla de inicio de cada rol |
| Autenticación | `src/servicios/acceso.js`, `src/repositorio/acceso.js` | Llama a `combustible.pkg_acceso` (que usa `pkg_usuarios.f_autenticar`) |
| Servicio | `src/servicios/dashboard.js` | Junta los datos y los reutiliza 60 s (`CACHE_SEGUNDOS`) |
| Repositorio | `src/repositorio/dashboard.js` | Consultas **solo a vistas**: `v_rendimiento_estacion`, `v_resumen_anomalias`, `v_ranking_vehiculos_alertas`, `v_alertas_pendientes`, `mv_ventas_estacion_dia` |
| Vistas | `views/login.ejs`, `views/inicio.ejs`, `views/dashboard.ejs` | Login, inicio y dashboard (5 indicadores, 2 gráficos y 3 tablas) |
| Salud | `GET /salud` | Responde `ok` si la base contesta; sin sesión, lo usa el healthcheck del contenedor |

Bootstrap y Chart.js se sirven desde `node_modules` (sin CDN) y las páginas no tienen scripts ni estilos en línea,
para cumplir la política de seguridad de contenido.

## Acceso y roles

- **Autenticación:** `POST /login` llama a `combustible.pkg_acceso.p_iniciar_sesion`, que valida con
  `pkg_usuarios.f_autenticar` (hash con sal, bloqueo a los 5 intentos fallidos y registro en `bitacora_acceso_app`) y
  devuelve el ID, el nombre de usuario, el rol y la estación asignada. Los datos viajan como parámetros enlazados.
  Credenciales incorrectas, usuario inexistente y cuenta bloqueada o inactiva dan **el mismo mensaje**.
- **Mínimo privilegio:** `u_app` solo lee las vistas del esquema y ejecuta `pkg_acceso`. No ve `usuario_app` (donde están
  el hash y la sal) y no puede ejecutar `pkg_usuarios` (crear usuarios, restablecer claves, desbloquear).
  Las funciones administrativas llegarán con la tarea 2 mediante paquetes propios, no abriendo `pkg_usuarios`.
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
| `ADMIN`, `FISCALIZADOR`, `ANALISTA` | `/inicio` y el dashboard `/` | `/` |
| `OPERADOR` | `/inicio` (el dashboard muestra todas las estaciones, por eso `/` le da 403) | `/inicio` |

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

## Ejecutar en local (contra la base del contenedor)

Requiere la base creada (ver [Sql/](../Sql/README.md)) con `13_pkg_acceso.sql` aplicado. Si la base ya existía antes de esta
tarea, aplicarlo sin perder el volumen:

```bash
docker exec -i oracle-combustible bash /opt/oracle/scripts/setup/12_seguridad.sh
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/13_pkg_acceso.sql
```

```bash
cd App && npm install
DB_CLAVE='clave de APP_DB_PWD' DB_CADENA=localhost:1521/FREEPDB1 \
SESSION_SECRET="$(openssl rand -hex 32)" npm run dev    # http://localhost:3000
```

En la nube corre en su propio contenedor junto a Oracle y Caddy: ver [Despliegue/](../Despliegue/).

## Probar el acceso en local

**1. Cuenta de prueba.** Los usuarios sintéticos (`admin`, `fiscal01`, `analista01`, `operador01`...) se crean con claves
aleatorias que nadie conoce. Para entrar hay que fijar una clave (mínimo 10 caracteres, con letra y número). Se pasa por
una variable de entorno de la terminal, **nunca en un archivo del repositorio ni escrita en el comando**:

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

Gestión de usuarios (tarea 2), propietarios, vehículos, estaciones, operaciones (cargas y bidones),
historial, revisión de alertas y dashboard con 9 indicadores (3 por integrante).
