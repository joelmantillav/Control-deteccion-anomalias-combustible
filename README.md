# Sistema inteligente para el control y análisis del abastecimiento de combustibles en Bolivia

Proyecto final del **Taller de Base de Datos (G:2)**, Facultad de Ciencias y Tecnología, Universidad Mayor de
San Simón, II-2026. Docente: Ing. Efraín Luna.

Base de datos nacional unificada en **Oracle Database 26ai Free sobre Docker** que relaciona personas,
propietarios, vehículos, estaciones y cada operación de abastecimiento, y aplica reglas versionadas en el
tiempo para detectar y bloquear patrones de contrabando y acopio.

## Integrantes

| Integrante | Cuenta de GitHub |
|---|---|
| Choconi Mamani Paul | `Stirven7` |
| Mantilla Villaca Joel Matias | `joelmantillav` |
| Viraca Rodriguez Gerson Jared | `gersonJviracaR` |

## Guía para la evaluación

Dónde encontrar cada punto del enunciado y su estado. Los números de entregable corresponden a la
sección 5 del enunciado; el entregable 18 es este repositorio.

| Punto del enunciado | Dónde verlo | Entregables | Estado |
|---|---|---|---|
| 3.1 Requerimientos | [Informe, sección 1](Informes/Informe_proyecto.pdf#page=5) · [casos de uso](Diagramas/1_8_casos_de_uso.png) | 1 | ✅ |
| 3.2 Diseño y modelado | [Informe, sección 2](Informes/Informe_proyecto.pdf#page=23) · [Diagramas/](Diagramas/) (E-R, lógico, físico) · [diccionario de datos](Informes/Informe_proyecto.pdf#page=42) (sección 2.10, también en la base con `COMMENT ON`) | 2, 3, 4 | ✅ |
| 3.3 Docker + Oracle | [Informe, sección 3](Informes/Informe_proyecto.pdf#page=55) · [docker-compose.yml](docker-compose.yml) · [.env.example](.env.example) · [Instalación](#instalación) · [Operación](#operación) · [respaldo y recuperación](Scripts/README.md) · [arquitectura física](Diagramas/3_12_arquitectura_fisica.png) y [lógica](Diagramas/3_12_arquitectura_logica.png) | 8 | ✅ |
| 3.4 Datos sintéticos | [Informe, sección 4](Informes/Informe_proyecto.pdf#page=64) · [Sql/02_tablas.sql](Sql/02_tablas.sql) (estructura) · [Sql/11_datos_simulados.sql](Sql/11_datos_simulados.sql) (población) · [Sql/README.md](Sql/README.md) | 5, 6 | ✅ |
| 3.5 Cloud | [Informe, sección 5](Informes/Informe_proyecto.pdf#page=69) · [Despliegue/](Despliegue/) · [Scripts/desplegar.sh](Scripts/desplegar.sh) · https://144-33-20-80.sslip.io | 9 | ✅ |
| 3.6 Seguridad | [Seguridad y auditoría](Documentacion/seguridad/Seguridad_y_auditoria.pdf) ([matriz de controles](Documentacion/seguridad/Seguridad_y_auditoria.pdf#page=8)) · [Informe, sección 6](Informes/Informe_proyecto.pdf#page=74) · [Sql/19_seguridad.sh](Sql/19_seguridad.sh) | 12 | ✅ |
| 3.7 Interfaz gráfica | [Informe, sección 7](Informes/Informe_proyecto.pdf#page=81) · [App/](App/) · [capturas](Documentacion/pruebas/capturas/) | 10 | ✅ |
| 3.8 Dashboard | [Informe, sección 8](Informes/Informe_proyecto.pdf#page=94) · [App/](App/) (9 indicadores: vistas `v_ind_*` de [Sql/05_vistas.sql](Sql/05_vistas.sql)) | 11 | ✅ |
| 3.9 SQL y PL/SQL | [Informe, sección 9](Informes/Informe_proyecto.pdf#page=105) · [Sql/04](Sql/04_pkg_reglas.sql) a [Sql/18](Sql/18_pkg_parametros.sql): 12 paquetes, 58 vistas, 2 vistas materializadas, 29 triggers | 7 | ✅ |
| 3.10 Auditoría | [Seguridad y auditoría, sección 10](Documentacion/seguridad/Seguridad_y_auditoria.pdf#page=11) · [Informe, sección 10](Informes/Informe_proyecto.pdf#page=115) · [Sql/20_auditoria.sql](Sql/20_auditoria.sql) | 13 | ✅ |
| 3.11 Monitoreo y optimización | [Informe, sección 11](Informes/Informe_proyecto.pdf#page=119) · [prueba de optimización](Informes/Informe_proyecto.pdf#page=121) · [Scripts/monitoreo/](Scripts/monitoreo/) · [Scripts/optimizacion/](Scripts/optimizacion/) · [resultados](Documentacion/pruebas/resultados/) | 14 | ✅ |
| 4 Repositorio y trabajo colaborativo | Este repositorio · [CHANGELOG.md](CHANGELOG.md) · [CONTRIBUTING.md](CONTRIBUTING.md) · [pull requests](https://github.com/joelmantillav/Control-deteccion-anomalias-combustible/pulls?q=is%3Apr) | 18 | ✅ |
| 6 Pruebas | [Informe, sección 12](Informes/Informe_proyecto.pdf#page=125) · [Documentacion/pruebas/](Documentacion/pruebas/) · [ejecución del 23 de diciembre](Documentacion/pruebas/resultados/pruebas_2026-12-23_1341.txt): 199 comprobaciones aprobadas, 0 fallos | 15 | ✅ |
| Manuales | [Manual técnico](Documentacion/manuales/Manual_tecnico.pdf) · [Manual de usuario](Documentacion/manuales/Manual_usuario.pdf) | 16, 17 | ✅ |

## Estructura del repositorio

| Carpeta o archivo | Contenido |
|---|---|
| [Sql/](Sql/) | Scripts de creación de la base, ejecutados en orden al crear el contenedor: estructura, datos base, paquetes PL/SQL, vistas, triggers, datos simulados y seguridad |
| [Scripts/](Scripts/) | Operación (iniciar, detener, reconstruir, estado, conectar, desplegar), respaldo y recuperación, pruebas, monitoreo y optimización |
| [App/](App/) | Aplicación web y dashboard |
| [Despliegue/](Despliegue/) | Despliegue en la nube (OCI): Caddy, pasos y costos |
| [Documentacion/](Documentacion/) | Documento de seguridad y auditoría, evidencias de pruebas (resultados y capturas) y manuales técnico y de usuario |
| [Diagramas/](Diagramas/) | Casos de uso, modelos E-R, lógico y físico, y arquitectura |
| [Informes/](Informes/) | Informe del proyecto (secciones 1 a 12) |
| `docker-compose.yml`, `.env.example` | Contenedores de Oracle y de la aplicación, red, volumen, puertos y plantilla de claves |
| `CHANGELOG.md`, `CONTRIBUTING.md` | Registro de cambios y reglas de trabajo del equipo |

## El problema

En Bolivia, el combustible es un recurso estratégico y subvencionado. Su precio, más bajo que en los países vecinos, incentiva el desvío y el contrabando hacia mercados transfronterizos. Hoy las estaciones de servicio operan con bases de datos fragmentadas por estación y por departamento. Cada punto de venta solo ve sus propias transacciones, y eso deja "puntos ciegos" que los contrabandistas aprovechan con **cargas fraccionadas**: compras pequeñas y aparentemente legales repartidas entre distintas estaciones, horarios y zonas.

Este repositorio busca resolver esa problemática con el **diseño e implementación de una Base de Datos Nacional Unificada**. La base integra la información de consumidores, vehículos, estaciones de servicio y transacciones, para detectar automáticamente patrones irregulares de abastecimiento.

## Objetivo

Diseñar un modelo de base de datos relacional que permita:

- Vincular de forma integral al **consumidor**, el **vehículo** y la **estación de servicio** en cada transacción.
- Consolidar el **historial nacional** de cargas de cada usuario y vehículo.
- Generar **alertas automáticas** ante comportamientos sospechosos.
- Aplicar **reglas de control dinámicas y parametrizables** que puedan cambiar con el tiempo sin perder la trazabilidad histórica.

## Funcionamiento general

El sistema trabaja en tres etapas:

1. **Registro integral:** vincula al consumidor (CI, datos de contacto), el vehículo (placa, capacidad del tanque) y la estación de servicio.
2. **Análisis de historial:** consulta el comportamiento del par usuario-vehículo a nivel nacional, no solo por estación.
3. **Generación de alertas:** notifica o bloquea automáticamente cuando detecta patrones irregulares.

## Reglas de detección de anomalías

Cada carga se evalúa **antes** de registrarse con la versión de cada regla vigente en su fecha. Las reglas de gravedad ALTA bloquean la operación.

| Regla | Detecta | Efecto |
|---|---|---|
| Exceso de volumen | El vehículo supera el volumen permitido en el día, la semana o el mes (umbral más estricto en frontera y en cilindradas bajas) | Alerta; bloquea en frontera |
| Múltiples estaciones | Un mismo vehículo carga en varias estaciones el mismo día | Alerta |
| Frecuencia de cargas | Más cargas de las permitidas en un periodo | Alerta |
| Tanque excedido | Carga mayor que la capacidad registrada del tanque | Bloqueo |
| Tanque acumulado | Más de dos tanques en 24 horas | Bloqueo |
| Ubicación imposible | Cargas en estaciones distantes en menos tiempo del necesario para viajar | Bloqueo |
| Consumo frente al esperado | Consumo semanal muy superior al esperado para su tipo y cilindrada | Alerta |
| Concentración por persona | Una persona carga varios vehículos distintos en la semana | Alerta |
| Bidón sin permiso / excede permiso | Compra en bidones sin permiso ANH vigente o por encima de lo autorizado | Bloqueo / alerta |
| Desbalance con YPFB | La estación vende más de lo recibido más su saldo | Alerta de estación |

## Consideraciones de diseño

- **Reglas temporales:** la base de datos guarda la regla vigente en la fecha y hora exacta de cada transacción. Una carga histórica no se evalúa con la normativa actual.
- **Umbrales parametrizables:** los límites dependen de variables como ubicación, frecuencia y tipo de vehículo, en lugar de un promedio estático.

## Tecnologías

- **Oracle Database 26ai Free** como gestor de base de datos relacional
- **SQL** y **PL/SQL** (paquetes, vistas, vistas materializadas y *triggers*) para las reglas, la detección y el análisis
- **Docker** y **Docker Compose** para desplegar Oracle en un contenedor con datos persistentes
- **Node.js + Express** para la aplicación y el dashboard, y **Oracle Cloud Infrastructure** para el despliegue

## Requisitos

| Requisito | Detalle |
|---|---|
| Sistema | Linux x86_64 (probado en Ubuntu); en Windows, WSL2 con Docker |
| Docker | Docker Engine 24 o superior con Compose v2 (probado con Docker 29 y Compose 5) |
| Memoria | 4 GB libres (Oracle Free usa hasta 2 GB) |
| Disco | 20 GB libres: la imagen ocupa unos 8,5 GB y el volumen de datos unos 5 GB |
| Herramientas | `git` y `bash` |

## Instalación

### 1. Construir la imagen de Oracle (una sola vez por máquina)

Oracle no publica la imagen lista en Docker Hub: se construye con los scripts oficiales de
[oracle/docker-images](https://github.com/oracle/docker-images). La construcción descarga Oracle Database Free y
tarda unos 10 minutos.

```bash
git clone https://github.com/oracle/docker-images.git
cd docker-images
git checkout 6a8129a                       # versión de los scripts con la que se probó
cd OracleDatabase/SingleInstance/dockerfiles
./buildContainerImage.sh -v 23.26.0 -f     # -f = edición Free
docker images oracle/database              # debe aparecer oracle/database:23.26.0-free
```

La etiqueta `23.26.0` es la del script; adentro se instala la última actualización de esa versión (por ejemplo,
23.26.2).

### 2. Clonar el repositorio y configurar las claves

```bash
git clone https://github.com/joelmantillav/Control-deteccion-anomalias-combustible.git
cd Control-deteccion-anomalias-combustible
cp .env.example .env
```

Editar `.env` y cambiar **todas** las claves. Cada una debe tener al menos 15 caracteres, con mayúsculas,
minúsculas, números y un símbolo, y no usar comillas, espacios ni `$`. El archivo `.env` está en `.gitignore` y
nunca se sube.
`SESSION_SECRET` (firma de la cookie de sesión de la aplicación) se genera con `openssl rand -hex 32`.

### 3. Crear y levantar la base y la aplicación

```bash
Scripts/iniciar.sh
```

La primera vez Oracle crea la base y ejecuta en orden los scripts de `Sql/`: usuario, tablas, datos base,
paquetes, vistas, triggers, unas 62.000 operaciones simuladas, la seguridad y la auditoría. Tarda unos 8 a 10 minutos
y el script muestra cada paso. También construye la imagen de la aplicación (`App/`) y la levanta en su propio
contenedor, que espera a que la base esté creada. Al terminar presenta el estado de la solución.

La aplicación queda en **http://localhost:3000** (solo desde la propia máquina). Cuentas de prueba: `admin`
(clave `ADMIN_APP_PWD` del `.env`) y `operador01`, `fiscal01`, `analista01` (clave `DEMO_PWD`).

Equivale a `docker compose up -d` seguido de `docker logs -f oracle-combustible` hasta que aparezca
`DATABASE IS READY TO USE!`. Después de cambiar el código de la aplicación: `docker compose up -d --build app`.

### 4. Verificar

```bash
Scripts/estado.sh       # contenedores, aplicacion, instancia, esquema, cuentas y respaldos
Scripts/conectar.sh     # SQL*Plus como administrador en FREEPDB1, esquema combustible
```

Una instalación correcta muestra 32 tablas, 0 objetos inválidos y unas 62.000 operaciones, y el log de creación
no tiene errores:

```bash
docker logs oracle-combustible 2>&1 | grep -c -E "ORA-|PLS-|SP2-"     # debe dar 0
```

## Operación

| Tarea | Comando | Datos |
|---|---|---|
| Iniciar | `Scripts/iniciar.sh` | Levanta la base y la aplicación con los datos guardados en el volumen |
| Detener | `Scripts/detener.sh` | Detiene la aplicación y la base (cierre ordenado); los datos se conservan |
| Reiniciar | `Scripts/reiniciar.sh` | Se conservan |
| Ver el estado | `Scripts/estado.sh` | — |
| Conectarse | `Scripts/conectar.sh [usuario]` | — |
| Reconstruir desde cero | `Scripts/reconstruir.sh` | **Se borran** y se vuelven a generar (unos 10 minutos) |
| Respaldar y recuperar | `Scripts/respaldo/` | Ver [Scripts/README.md](Scripts/README.md) |

La base conserva sus datos al reiniciar o recrear el contenedor (`docker compose down` sin `-v`) porque viven en
el volumen `oracle-data`. Solo `Scripts/reconstruir.sh` (o `docker compose down -v`) borra el volumen. El
contenedor se reinicia solo si se cae (`restart: unless-stopped`), y al detenerlo Docker espera hasta 5 minutos el
cierre ordenado de Oracle.

## Despliegue en la nube

El sistema está publicado en **https://144-33-20-80.sslip.io** (OCI, Ubuntu 24.04, Caddy con HTTPS). Los pasos están
en [Despliegue/README.md](Despliegue/README.md) y en el [Manual técnico](Documentacion/manuales/Manual_tecnico.pdf);
el uso de la aplicación por rol, en el [Manual de usuario](Documentacion/manuales/Manual_usuario.pdf).

## Acceso a la base

- **En la misma máquina:** el puerto 1521 se publica solo en `127.0.0.1`. Cadena de conexión:
  `localhost:1521/FREEPDB1`.
- **Desde otra máquina:** nunca se abre el puerto 1521 a Internet. Se usa un túnel SSH hacia el servidor y luego
  se conecta a `localhost:1521/FREEPDB1` desde el equipo local:

  ```bash
  ssh -L 1521:localhost:1521 usuario@servidor
  ```

- **Aplicación:** se conecta a `oracle:1521/FREEPDB1` por la red interna `red-combustible`, sin pasar por el
  puerto publicado.

## Solución de problemas

| Síntoma | Causa y solución |
|---|---|
| `Falta ORACLE_PWD, copia .env.example a .env` | No existe `.env`: copiar la plantilla y cambiar las claves |
| `no existe la imagen oracle/database:23.26.0-free` | Falta el paso 1 de la instalación |
| `DATABASE SETUP WAS NOT SUCCESSFUL` | Revisar `docker logs oracle-combustible`; corregir el script de `Sql/` que falló y reconstruir (`Scripts/reconstruir.sh`) |
| `port is already allocated` al iniciar | Otro proceso usa el puerto 1521 (por ejemplo, otro Oracle): detenerlo |
| La primera creación tarda mucho más de 15 minutos | Verificar memoria y disco libres (`free -h`, `df -h`) |
