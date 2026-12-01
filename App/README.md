# App

Aplicación web: interfaz gráfica (punto 3.7 del enunciado) y dashboard gerencial (punto 3.8).

> **Estado:** pendiente. Se desarrolla cuando la base de datos esté completa.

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
