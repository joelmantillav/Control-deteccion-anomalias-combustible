## Integrantes

- Choconi Mamani Paul
- Mantilla Villaca Joel Matias 
- Viraca Rodriguez Gerson Jared

# Sistema de Base de Datos Nacional para el Control del Contrabando de Hidrocarburos

Proyecto académico del **Taller de Base de Datos (G:2)**, Facultad de Ciencias y Tecnología, Universidad Mayor de San Simón.

## Descripción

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

## Criterios de detección de anomalías

| Criterio | Ejemplo de alerta |
|---|---|
| Exceso de volumen | El vehículo supera el límite permitido en un periodo determinado |
| Múltiples estaciones | Un mismo vehículo carga en varias estaciones el mismo día |
| Frecuencia de abastecimiento | Muchas más cargas de las habituales en pocos días |
| Capacidad del tanque | Volumen cargado incompatible con la capacidad registrada del vehículo |
| Ubicación geográfica | Cargas en ciudades distantes en un intervalo de tiempo imposible |

## Consideraciones de diseño

- **Reglas temporales:** la base de datos guarda la regla vigente en la fecha y hora exacta de cada transacción. Una carga histórica no se evalúa con la normativa actual.
- **Umbrales parametrizables:** los límites dependen de variables como ubicación, frecuencia y tipo de vehículo, en lugar de un promedio estático.

## Tecnologías

- **Oracle Database** como gestor de base de datos relacional
- **SQL** para la definición y consulta de datos
- **PL/SQL** para procedimientos almacenados y *triggers* que automatizan las validaciones y alertas
- **Docker** y **Docker Compose** para desplegar Oracle Database 26ai Free en un contenedor con datos persistentes

## Estructura del repositorio

| Carpeta o archivo | Contenido |
|---|---|
| `docker-compose.yml` | Servicio `oracle`: contenedor, red, volumen, puerto y variables |
| `.env.example` | Plantilla de las claves (se copia a `.env`, que nunca se sube) |
| `Sql/` | Scripts de creación de la base, ejecutados en orden al crear el contenedor (ver [Sql/README.md](Sql/README.md)) |
| `Scripts/` | Operación, conexión, respaldo y recuperación (ver [Scripts/README.md](Scripts/README.md)) |
| `Diagramas/` | Modelos E-R, lógico y físico, y casos de uso |
| `Informes/` | Informe del proyecto |

## Requisitos

| Requisito | Detalle |
|---|---|
| Sistema | Linux x86_64 (probado en Ubuntu); en Windows, WSL2 con Docker |
| Docker | Docker Engine 24 o superior con Compose v2 (probado con 29.9 y Compose 5.6) |
| Memoria | 4 GB libres (Oracle Free usa hasta 2 GB) |
| Disco | 20 GB libres: la imagen ocupa unos 8,5 GB y el volumen de datos unos 4,5 GB |
| Herramientas | `git` y `bash` |

## Instalación

### 1. Construir la imagen de Oracle (una sola vez por máquina)

Oracle no publica la imagen lista en Docker Hub: se construye con los scripts oficiales de
[oracle/docker-images](https://github.com/oracle/docker-images). La construcción descarga Oracle Database Free y
tarda unos 10 minutos.

```bash
git clone https://github.com/oracle/docker-images.git
cd docker-images/OracleDatabase/SingleInstance/dockerfiles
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

Editar `.env` y cambiar **todas** las claves. Cada una debe tener al menos 12 caracteres, con mayúsculas,
minúsculas, números y un símbolo, y no usar comillas, espacios ni `$`. El archivo `.env` está en `.gitignore` y
nunca se sube.

### 3. Crear y levantar la base

```bash
Scripts/iniciar.sh
```

La primera vez Oracle crea la base y ejecuta en orden los scripts de `Sql/`: usuario, tablas, datos base,
paquetes, vistas, triggers, unas 62.000 operaciones simuladas y la seguridad del respaldo. Tarda unos 10 minutos
y el script muestra cada paso. Al terminar presenta el estado de la solución.

Equivale a `docker compose up -d` seguido de `docker logs -f oracle-combustible` hasta que aparezca
`DATABASE IS READY TO USE!`.

### 4. Verificar

```bash
Scripts/estado.sh       # contenedor, instancia, esquema, cuentas y respaldos
Scripts/conectar.sh     # SQL*Plus como administrador en FREEPDB1, esquema combustible
```

Una instalación correcta muestra 31 tablas, 0 objetos inválidos y unas 62.000 operaciones, y el log de creación
no tiene errores:

```bash
docker logs oracle-combustible 2>&1 | grep -c -E "ORA-|PLS-|SP2-"     # debe dar 0
```

## Operación

| Tarea | Comando | Datos |
|---|---|---|
| Iniciar | `Scripts/iniciar.sh` | Abre los datos guardados en el volumen |
| Detener | `Scripts/detener.sh` | Cierre ordenado; los datos se conservan |
| Reiniciar | `Scripts/reiniciar.sh` | Se conservan |
| Ver el estado | `Scripts/estado.sh` | — |
| Conectarse | `Scripts/conectar.sh [usuario]` | — |
| Reconstruir desde cero | `Scripts/reconstruir.sh` | **Se borran** y se vuelven a generar (unos 10 minutos) |
| Respaldar y recuperar | `Scripts/respaldo/` | Ver [Scripts/README.md](Scripts/README.md) |

La base conserva sus datos al reiniciar o recrear el contenedor (`docker compose down` sin `-v`) porque viven en
el volumen `oracle-data`. Solo `Scripts/reconstruir.sh` (o `docker compose down -v`) borra el volumen. El
contenedor se reinicia solo si se cae (`restart: unless-stopped`), y al detenerlo Docker espera hasta 5 minutos el
cierre ordenado de Oracle.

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
