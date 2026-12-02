# App

Aplicación web: interfaz gráfica (punto 3.7 del enunciado) y dashboard gerencial (punto 3.8).

> **Estado:** en curso. Hay un **dashboard básico de solo lectura** (página `/`); faltan el inicio de sesión,
> los formularios de operaciones y los 9 indicadores del equipo (3 por integrante).

## Qué hay hoy

| Parte | Archivo | Qué hace |
|---|---|---|
| Rutas | `src/rutas/dashboard.js` | `GET /` muestra el dashboard |
| Servicio | `src/servicios/dashboard.js` | Junta los datos y los reutiliza 60 s (`CACHE_SEGUNDOS`) |
| Repositorio | `src/repositorio/dashboard.js` | Consultas **solo a vistas**: `v_rendimiento_estacion`, `v_resumen_anomalias`, `v_ranking_vehiculos_alertas`, `v_alertas_pendientes`, `mv_ventas_estacion_dia` |
| Vistas | `views/dashboard.ejs` | 5 indicadores, 2 gráficos (operaciones por mes, alertas por regla) y 3 tablas |
| Salud | `GET /salud` | Responde `ok` si la base contesta; lo usa el healthcheck del contenedor |

La cuenta `u_app` (creada en `Sql/12_seguridad.sh`) solo tiene `SELECT` sobre las vistas del esquema: no lee
tablas ni escribe. Bootstrap y Chart.js se sirven desde `node_modules` (sin CDN) y la página no tiene scripts en
línea, para cumplir la política de seguridad de contenido.

## Ejecutar en local (contra la base del contenedor)

```bash
cd App && npm install
DB_CLAVE='clave de APP_DB_PWD' DB_CADENA=localhost:1521/FREEPDB1 npm run dev    # http://localhost:3000
```

En la nube corre en su propio contenedor junto a Oracle y Caddy: ver [Despliegue/](../Despliegue/).

## Diseño previsto

Ver [Diagramas/3_12_arquitectura_logica.png](../Diagramas/3_12_arquitectura_logica.png).

| Capa | Tecnología | Responsabilidad |
|---|---|---|
| Presentación | EJS + Bootstrap + Chart.js | Páginas, formularios, tablas y gráficos del dashboard |
| Lógica | Node.js 22 LTS + Express | Rutas, sesión, autorización por rol, validación de entradas |
| Persistencia | node-oracledb (modo thin) | Pool de conexiones con la cuenta `u_app`: **solo llama paquetes y lee vistas**, nunca escribe directo en las tablas |

La aplicación corre en su propio contenedor, en la red interna `red-combustible`, y se conecta a
`oracle:1521/FREEPDB1` sin pasar por el puerto publicado.

## Módulos previstos

Autenticación, gestión de usuarios, propietarios, vehículos, estaciones, operaciones (cargas y bidones),
historial, revisión de alertas y dashboard con 9 indicadores (3 por integrante).
