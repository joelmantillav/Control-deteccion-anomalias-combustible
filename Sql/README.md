# Sql

Scripts de creación de la base. El contenedor los ejecuta **una sola vez**, en orden alfabético, cuando el volumen
de datos está vacío (primera creación o `Scripts/reconstruir.sh`). Los `.sh` leen claves del `.env`.

| Script | Contenido | Re-ejecutable |
|---|---|---|
| `01_usuario.sh` | Tablespace `tbs_combustible`, usuario dueño `combustible` y directorio de respaldo `dir_backup` | No |
| `02_tablas.sql` | **Estructura**: 31 tablas, secuencia, restricciones, índices y descripción de cada columna | No |
| `03_datos_base.sql` | Catálogos, departamentos, municipios, precios, tipos de regla y reglas versionadas | No |
| `04_pkg_reglas.sql` | Paquete de reglas y precios vigentes en una fecha, y versionado de reglas | Sí |
| `05_vistas.sql` | 22 vistas y 2 vistas materializadas | Sí |
| `06_pkg_deteccion.sql` | Detección de anomalías, alertas, conciliación con YPFB y revisión de alertas | Sí |
| `07_pkg_transacciones.sql` | Única entrada de operaciones: valida, evalúa, aprueba o bloquea y aplica precios | Sí |
| `08_pkg_analisis.sql` | Consumo acumulado y esperado, historial, alertas por exceso, reportes y clasificación | Sí |
| `09_pkg_usuarios.sql` | Usuarios de la aplicación: alta, autenticación con bloqueo y cambio de clave | Sí |
| `10_triggers.sql` | Triggers de integridad, inmutabilidad del historial y bitácora | Sí |
| `11_datos_simulados.sql` | **Población**: 6 meses de datos sintéticos coherentes (unas 62.000 operaciones) | No |
| `12_seguridad.sh` | Perfiles, roles y cuentas con privilegios mínimos (cuentas de respaldo y de la aplicación) | Sí |
| `13_pkg_acceso.sql` | Paquete `pkg_acceso`: inicio de sesión de la aplicación y lectura del perfil | Sí |
| `14_pkg_gestion.sql` | Gestión de usuarios y propietarios: 4 vistas `v_gestion_*` y el paquete `pkg_gestion` (escritura con auditoría y regla del último administrador). `u_app` ejecuta solo este y `pkg_acceso` | Sí |
| `15_pkg_abastecimiento.sql` | Registro de abastecimientos de la aplicación: tabla `solicitud_operacion` (idempotencia), vistas `v_catalogo_*`, `v_ficha_operacion` y `v_resumen_*`, y el paquete `pkg_abastecimiento`, que delega en `pkg_transacciones` | Sí |
| `16_historial.sql` | Vista `v_resumen_alertas_dia` y verificación de los agregados del historial (sin datos personales) para el rol `ANALISTA` | Sí |
| `17_pkg_seguimiento.sql` | Paquete `pkg_seguimiento` (revisión de alertas por el fiscalizador) y vistas `v_catalogo_regla_alerta` y `v_resumen_alerta_estado` | Sí |
| `18_pkg_flota.sql` | Paquete `pkg_flota` (vehículos, titularidad, estaciones y surtidores; solo ADMIN) y 7 vistas de lectura | Sí |

Cada script termina con una verificación que falla con `-20999` si algo no cuadra, y los paquetes incluyen pruebas
que se deshacen al terminar.

Re-ejecutar un script re-ejecutable sobre la base ya creada:

```bash
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/06_pkg_deteccion.sql
docker exec -i oracle-combustible bash /opt/oracle/scripts/setup/12_seguridad.sh
```

**Acceso, gestión y abastecimientos de la aplicación (`pkg_acceso`, `pkg_gestion`, `pkg_abastecimiento`) sobre una base que ya
existe**, sin perder el volumen: `12_seguridad.sh` primero (ajusta `rol_app` y sus verificaciones), después `13_pkg_acceso.sql`,
`14_pkg_gestion.sql`, `15_pkg_abastecimiento.sql`, `16_historial.sql`, `17_pkg_seguimiento.sql` y `18_pkg_flota.sql` (crean los objetos y le dan `EXECUTE` o `SELECT` a `rol_app`). Con la base nueva el contenedor los ejecuta en ese mismo orden.
Cada script termina con su verificación y falla con `-20999` si algo no cuadra.

```bash
docker exec -i oracle-combustible bash /opt/oracle/scripts/setup/12_seguridad.sh
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/13_pkg_acceso.sql
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/14_pkg_gestion.sql
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/15_pkg_abastecimiento.sql
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/16_historial.sql
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/17_pkg_seguimiento.sql
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/18_pkg_flota.sql
```

`15_pkg_abastecimiento.sql` crea la tabla `solicitud_operacion` solo si falta y no toca los datos existentes (operaciones,
alertas, usuarios). Se puede ejecutar más de una vez. `16_historial.sql` solo crea una vista y comprueba que los resúmenes coinciden con las tablas.

La verificación de `14_pkg_gestion.sql` y la de `15_pkg_abastecimiento.sql` crean datos de prueba (usuarios, personas, estaciones y
operaciones) dentro de un `SAVEPOINT` y los deshacen: no dejan datos.

Los que no son re-ejecutables (01, 02, 03 y 11) se aplican reconstruyendo la base desde cero.
