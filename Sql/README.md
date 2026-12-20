# Sql

Scripts de creación de la base. El contenedor los ejecuta **una sola vez**, en orden alfabético, cuando el volumen
de datos está vacío (primera creación o `Scripts/reconstruir.sh`). Los `.sh` leen claves del `.env`.

| Script | Contenido | Re-ejecutable |
|---|---|---|
| `01_usuario.sh` | Tablespace `tbs_combustible`, usuario dueño `combustible` y directorio de respaldo `dir_backup` | No |
| `02_tablas.sql` | **Estructura**: 32 tablas, secuencia, restricciones, índices y descripción de cada columna | No |
| `03_datos_base.sql` | Catálogos, departamentos, municipios, precios, 17 tipos de regla y 35 reglas versionadas | No |
| `04_pkg_reglas.sql` | Paquete de reglas y precios vigentes en una fecha, y versionado de reglas | Sí |
| `05_vistas.sql` | 33 vistas (entre ellas una por cada indicador del dashboard, `v_ind_*`, y `v_situaciones_criticas`) y 2 vistas materializadas | Sí |
| `06_pkg_deteccion.sql` | Detección de anomalías, alertas, conciliación con YPFB y revisión de alertas | Sí |
| `07_pkg_transacciones.sql` | Única entrada de operaciones: valida, evalúa, aprueba o bloquea y aplica precios | Sí |
| `08_pkg_analisis.sql` | Consumo acumulado y esperado, historial, alertas por exceso, reportes y clasificación | Sí |
| `09_pkg_usuarios.sql` | Usuarios de la aplicación: alta, autenticación con bloqueo y cambio de clave | Sí |
| `10_triggers.sql` | Triggers de integridad, inmutabilidad del historial y bitácora | Sí |
| `11_datos_simulados.sql` | **Población**: 6 meses de datos sintéticos coherentes (unas 62.000 operaciones) | No |
| `12_pkg_acceso.sql` | Paquete `pkg_acceso`: inicio de sesión de la aplicación y lectura del perfil | Sí |
| `13_pkg_gestion.sql` | Gestión de usuarios y propietarios: 4 vistas `v_gestion_*` y el paquete `pkg_gestion` (escritura con auditoría y regla del último administrador) | Sí |
| `14_pkg_abastecimiento.sql` | Registro de abastecimientos de la aplicación (idempotente con la tabla `solicitud_operacion`): vistas `v_catalogo_*`, `v_ficha_operacion` y `v_resumen_*`, y el paquete `pkg_abastecimiento`, que delega en `pkg_transacciones` | Sí |
| `15_historial.sql` | Vista `v_resumen_alertas_dia` y verificación de los agregados del historial (sin datos personales) para el rol `ANALISTA` | Sí |
| `16_pkg_seguimiento.sql` | Paquete `pkg_seguimiento` (revisión de alertas por el fiscalizador) y vistas `v_catalogo_regla_alerta` y `v_resumen_alerta_estado` | Sí |
| `17_pkg_flota.sql` | Paquete `pkg_flota` (vehículos, titularidad, estaciones y surtidores; solo ADMIN) y 7 vistas de lectura | Sí |
| `18_pkg_parametros.sql` | Paquete `pkg_parametros` (reglas y precios desde la aplicación; solo ADMIN): versión nueva desde ahora o una fecha futura, regla para un ámbito nuevo, baja de reglas de detección y precio nuevo; nunca modifica una versión ni cambia el pasado. 6 vistas de lectura | Sí |
| `19_seguridad.sh` | **Seguridad**: perfiles, 8 roles y cuentas con privilegios mínimos (todos los `GRANT` del proyecto), dueño sin inicio de sesión, documento enmascarado (Data Redaction), cifrado de red, tareas programadas y claves de las cuentas demo de la aplicación. Al final recompila el esquema y refresca las vistas materializadas | Sí |
| `20_auditoria.sql` | **Auditoría unificada**: sesiones, inicios fallidos, cuentas y privilegios, recomendaciones CIS, DML sobre tablas críticas, lectura de datos sensibles y actividad administrativa | Sí |

Cada script termina con una verificación que falla con `-20999` si algo no cuadra, y los paquetes incluyen pruebas
que se deshacen al terminar.

Re-ejecutar un script re-ejecutable sobre la base ya creada:

```bash
echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/06_pkg_deteccion.sql
docker exec -i oracle-combustible bash /opt/oracle/scripts/setup/19_seguridad.sh
```

**Permisos.** Solo `19_seguridad.sh` hace `GRANT`, y va al final para cubrir todos los objetos. `CREATE OR REPLACE`
conserva los permisos, así que re-ejecutar un script de paquetes o vistas no los pierde; pero si se crea una vista o un
paquete **nuevo**, hay que volver a ejecutar `19_seguridad.sh` para que los roles lo reciban.

Aplicar los paquetes de la aplicación (12 a 17) sobre una base que ya existe, sin perder el volumen:

```bash
for f in 12_pkg_acceso 13_pkg_gestion 14_pkg_abastecimiento 15_historial 16_pkg_seguimiento 17_pkg_flota 18_pkg_parametros; do
  echo exit | docker exec -i oracle-combustible sqlplus -s / as sysdba @/opt/oracle/scripts/setup/$f.sql
done
docker exec -i oracle-combustible bash /opt/oracle/scripts/setup/19_seguridad.sh
```

La verificación de `13_pkg_gestion.sql`, `14_pkg_abastecimiento.sql`, `16_pkg_seguimiento.sql`, `17_pkg_flota.sql` y `18_pkg_parametros.sql` crea
datos de prueba dentro de un `SAVEPOINT` y los deshace: no deja datos.

## Qué usa la aplicación

La cuenta `u_app` (rol `rol_app`) **lee vistas y ejecuta paquetes; nunca toca tablas**. Lee todas las vistas `v_*` y `mv_*`
y ejecuta solo estos paquetes:

| Módulo de la aplicación | Paquete (escritura) | Vistas principales (lectura) |
|---|---|---|
| Inicio de sesión | `pkg_acceso` | — |
| Usuario de cada pedido (obligatorio) | `pkg_sesion` | — |
| Usuarios y propietarios (ADMIN) | `pkg_gestion` | `v_gestion_usuarios`, `v_gestion_personas`, `v_gestion_titularidad` |
| Vehículos, estaciones y surtidores (ADMIN) | `pkg_flota` | `v_gestion_vehiculos`, `v_gestion_estaciones_det`, `v_gestion_surtidores`, `v_catalogo_*` |
| Abastecimientos (OPERADOR) | `pkg_abastecimiento` | `v_catalogo_surtidor`, `v_catalogo_combustible_estacion`, `v_ficha_operacion` |
| Historial | — | `v_historial_carga`; agregados para ANALISTA: `v_resumen_operaciones_dia`, `v_resumen_reglas_dia`, `v_resumen_alertas_dia` |
| Alertas (FISCALIZADOR revisa) | `pkg_seguimiento` | `v_alerta_detalle`, `v_alertas_pendientes`, `v_resumen_alerta_estado` |

**Acceso por fila (VPD).** `19_seguridad.sh` aplica políticas `DBMS_RLS` a `transaccion`, `alerta`, `recepcion_combustible`,
`tanque_estacion`, `reclamo_calidad` y las dos vistas materializadas. Para `u_app` el filtro depende del usuario de la aplicación
fijado en el contexto `ctx_combustible`: un `OPERADOR` solo ve las filas de **su estación** (también en historial, alertas e
indicadores, porque las vistas leen esas tablas); los demás roles ven todo; **sin usuario fijado no ve ninguna fila**. Por eso
la aplicación, en cada pedido y sobre la misma conexión del pool:

```sql
BEGIN combustible.pkg_sesion.p_iniciar(:id_usuario); END;   -- al tomar la conexión
-- ... consultas y llamadas del pedido ...
BEGIN combustible.pkg_sesion.p_terminar; END;               -- antes de devolverla al pool
```

`p_iniciar` también fija `CLIENT_IDENTIFIER`, así que la auditoría y la bitácora registran qué usuario de la aplicación hizo
cada operación. Los paquetes del dueño no se filtran (la detección necesita todo el historial) y las otras cuentas (`u_fiscalizador`,
`u_analista`, ...) tampoco: el filtro es solo para `u_app`.

**Dashboard: una vista por indicador** (sección G de `05_vistas.sql`). Ninguna tiene datos personales, así que sirven para
cualquier rol. Cada una trae columnas para filtrar, la comparación con el periodo anterior y el puesto en el periodo:

| N | Indicador | Vista | Filtros | Comparación y ranking | Situación crítica |
|---|---|---|---|---|---|
| 1 | Vehículos con consumo > 50 % del esperado | `v_ind_consumo_sobre_esperado` | `mes`, `tipo_vehiculo`, `categoria_cilindrada` | `porcentaje_mes_anterior`, `variacion_puntos`, `puesto` | — |
| 2 | Consumo por cilindrada | `v_ind_consumo_cilindrada` | `mes`, `tipo_vehiculo`, `categoria_cilindrada` | `promedio_mes_anterior`, `variacion_porcentaje`, `participacion_porcentaje`, `puesto` | — |
| 3 | Concentración por persona | `v_ind_concentracion_propietario` (detalle: `v_concentracion_persona_semana`, no apto para ANALISTA) | `semana`, `semana_completa` | `personas_semana_anterior`, `variacion` | — |
| 4 | Control volumétrico (YPFB) | `v_ind_control_volumetrico` | `semana`, `id_estacion`, `departamento`, `combustible` | `porcentaje_semana_anterior`, `puesto` | `con_alerta_desbalance = 'S'` |
| 5 | Autonomía de estaciones | `v_ind_autonomia` | `id_estacion`, `departamento`, `combustible` | `puesto` | `nivel` = `CRITICA` o `INCONSISTENTE` (regla `AUTONOMIA_MINIMA`) |
| 6 | Incremento inusual de ventas | `v_ind_incremento_ventas` | `semana`, `id_estacion`, `departamento`, `combustible` | `promedio_4_semanas`, `variacion_porcentaje`, `puesto` | `inusual = 'S'` (regla `VARIACION_VENTAS`) |
| 7 | Anomalías por regla y bloqueos | `v_ind_anomalias_regla` | `mes`, `codigo_regla` | `total_mes_anterior`, `variacion_porcentaje`, `participacion_porcentaje`, `puesto` | — |
| 8 | Gestión de alertas | `v_ind_gestion_alertas` | `mes`, `gravedad` | `porcentaje_revisadas_mes_anterior` | `pendientes_mas_7_dias` |
| 9 | Comportamiento temporal | `v_ind_comportamiento_temporal` | `mes`, `dia_semana` (1 = lunes), `hora` | `tasa_alerta_porcentaje`, `puesto` | — |
| — | Avisos del dashboard | `v_situaciones_criticas` | `tipo`, `id_estacion`, `departamento` | — | todas sus filas |

Tablas de detalle para el dashboard (solo ADMIN y FISCALIZADOR): `v_consumo_esperado_vs_real` (por vehículo), `v_ranking_vehiculos_alertas`,
`v_alertas_reincidentes`, `v_concentracion_persona_semana`. Los umbrales de los niveles viven en la tabla `regla` y se cambian con
`pkg_reglas.p_crear_version_regla`, sin tocar las vistas.

Los que no son re-ejecutables (01, 02, 03 y 11) se aplican reconstruyendo la base desde cero.
