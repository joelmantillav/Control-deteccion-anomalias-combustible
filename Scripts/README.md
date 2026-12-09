# Scripts

Utilitarios que se ejecutan a mano sobre la base ya creada. Todos se corren desde la raíz del repositorio,
en la máquina donde corre Docker. `comun.sh` tiene las variables y funciones que comparten.

## Operación

| Script | Qué hace |
|---|---|
| `iniciar.sh` | Verifica `.env` e imagen, levanta la base y la aplicación y espera a que ambas estén listas (en la primera creación muestra cada script de `Sql/`). Termina mostrando el estado |
| `detener.sh` | Detiene la aplicación y luego la base con cierre ordenado (`SHUTDOWN IMMEDIATE`, hasta 5 minutos); los datos quedan en el volumen |
| `reiniciar.sh` | `detener.sh` + `iniciar.sh` |
| `reconstruir.sh` | Borra contenedores y volumen, recrea la base desde `Sql/`, reconstruye la imagen de la aplicación y muestra el tiempo, los errores del log y la verificación de los datos. Pide escribir `RECONSTRUIR` (o `--si`) |
| `estado.sh` | Contenedores de la base y de la aplicación (salud, puertos, red, volumen, `/salud`), instancia, tablespace, esquema, cuentas y últimos respaldos |
| `desplegar.sh` | Nube: agrega Caddy (HTTPS, único puerto público 443) a la base y la aplicación con `Despliegue/docker-compose.prod.yml`. Requiere `DOMINIO` en el `.env` |
| `conectar.sh [usuario]` | SQL*Plus dentro del contenedor: sin argumento, como administrador en `FREEPDB1` con el esquema `combustible`; con un usuario, pide su clave. Acepta SQL por la entrada estándar |

```bash
Scripts/conectar.sh                                   # sesion interactiva de administrador
echo "SELECT COUNT(*) FROM transaccion;" | Scripts/conectar.sh
Scripts/conectar.sh u_backup                          # como otra cuenta (pide la clave)
```

## Pruebas (`pruebas/`)

| Script | Qué prueba |
|---|---|
| `ejecutar_pruebas.sh [--rapido] [test_NN ...]` | Corre todas (o las indicadas), guarda la salida con fecha en `Documentacion/pruebas/resultados/` y resume OK y FALLO por archivo. `--rapido` omite la de recuperación |
| `test_01_integridad.sql` | Claves foráneas, únicos, CHECK, NOT NULL, inserción y actualización válidas, historial inmutable, beneficios, vigencias de reglas y precios, categorías, versionado de reglas |
| `test_02_operaciones.sql` | Motivos de precio, validaciones, bidón, cuota por fecha y por departamento, bloqueo que no suma, tickets y tiempo de respuesta |
| `test_03_alertas.sql` | Cada regla de detección de punta a punta (estado guardado y alerta), conciliación con YPFB y revisión de alertas |
| `test_04_consultas.sql` | Vistas del dashboard, agregados, `RANK`, `LAG`, `RATIO_TO_REPORT`, `HAVING`, vistas materializadas, `pkg_analisis` e invariantes |
| `test_05_acceso_app.sql` | Política de claves y bloqueo de la cuenta tras 5 intentos fallidos |
| `test_06_seguridad.sh` | Cada cuenta (con su clave del `.env`): lo permitido funciona y lo prohibido falla; acceso por fila, enmascaramiento, puertos y cifrado |
| `test_07_auditoria.sh` | Quién, cuándo, qué objeto y qué operación; inicios fallidos; datos sensibles; actividad administrativa; la auditoría no se puede borrar |
| `test_08_recuperacion.sh` | Datos iguales tras reiniciar y tras recrear los contenedores, y respaldo lógico restaurado en un esquema de prueba |

Detalle de los códigos de cada prueba en [Documentacion/pruebas/](../Documentacion/pruebas/README.md).

## Optimización y monitoreo

| Script | Qué hace |
|---|---|
| `optimizacion/ejecutar_optimizacion.sh` | Prueba de optimización: corre `optimizacion.sql` (consulta costosa antes y después, con tiempo, estadísticas y plan real) y guarda la salida con un resumen en `Documentacion/pruebas/resultados/` |
| `monitoreo/monitorear.sh [--guardar]` | Foto del servidor (`monitoreo_servidor.sh`: CPU, memoria, disco, E/S, red y contenedores) y de Oracle con la cuenta `u_monitor` (`monitoreo_oracle.sql`: instancia, sesiones, tablespaces, memoria, carga, esperas, lecturas/escrituras y consultas más costosas). `--guardar` deja la salida con fecha en `Documentacion/pruebas/resultados/` |

## Respaldo y recuperación (`respaldo/`)

| Script | Qué hace | Base en línea |
|---|---|---|
| `respaldo_logico.sh` | Exporta el esquema `combustible` con Data Pump (`expdp`) usando la cuenta `u_backup`. Copia el `.dmp`, su log y su suma SHA-256 a `backups/logico/` | Sí |
| `restaurar_logico.sh` | Importa un `.dmp` en el esquema de prueba `combustible_rest` y compara filas por tabla y objetos con el original. Con `--reemplazar` recupera el esquema `combustible` desde el respaldo | Sí |
| `respaldo_fisico.sh` | Respaldo en frío: detiene la base, empaqueta el volumen completo en `backups/fisico/oradata_*.tar.gz` y la vuelve a levantar | No (2 min aprox.) |
| `restaurar_fisico.sh` | Detiene la base, reemplaza el volumen con un `.tar.gz` y la vuelve a levantar | No (1 min aprox.) |

```bash
Scripts/respaldo/respaldo_logico.sh                         # respaldo diario
Scripts/respaldo/restaurar_logico.sh                        # prueba el ultimo respaldo sin tocar la base
Scripts/respaldo/restaurar_logico.sh archivo.dmp --reemplazar   # recuperacion del esquema
Scripts/respaldo/respaldo_fisico.sh                         # respaldo semanal
Scripts/respaldo/restaurar_fisico.sh archivo.tar.gz         # recuperacion de la instancia completa
```

Sin archivo, los scripts de restauración usan el respaldo más reciente. Antes de restaurar verifican la suma SHA-256,
y las recuperaciones reales piden escribir `RESTAURAR`.

### Política

| Tipo | Frecuencia | Retención | Protege contra |
|---|---|---|---|
| Lógico (`expdp`) | Diario | 7 en el host, 2 dentro del volumen | Borrado o daño de datos del esquema; se puede restaurar en otro esquema para comparar |
| Físico en frío | Semanal | 4 en el host | Pérdida o daño del volumen o de la instancia completa |

La programación se hace con `cron` en el host (por ejemplo, en la VM de la nube):

```cron
# respaldo logico todos los dias a las 02:00 y fisico los domingos a las 03:00
0 2 * * * cd /ruta/al/repositorio && Scripts/respaldo/respaldo_logico.sh >> backups/respaldo.log 2>&1
0 3 * * 0 cd /ruta/al/repositorio && Scripts/respaldo/respaldo_fisico.sh >> backups/respaldo.log 2>&1
```

### Seguridad del respaldo

- `u_backup` (creada en `Sql/18_seguridad.sh`) solo puede **exportar**. Restaurar exige privilegios de importación
  que tiene solo un administrador (`SYSTEM`): quien respalda no puede sobrescribir la base.
- Las claves se leen dentro del contenedor desde las variables del `.env` y van en un archivo de parámetros
  temporal con permisos 600: no aparecen en la línea de comandos ni en la lista de procesos.
- `backups/` está en `.gitignore`: los respaldos contienen datos y nunca se suben al repositorio.
- La restauración lógica vuelve a otorgar `EXECUTE` sobre `DBMS_CRYPTO`, que no viaja en una exportación por
  esquema. Por eso el log de `impdp` muestra un aviso `ORA-39082` sobre `pkg_usuarios`, que se corrige al recompilar.
