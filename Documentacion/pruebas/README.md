# Pruebas

Evidencias de las pruebas funcionales y técnicas (punto 6 del enunciado) y de monitoreo y optimización
(punto 3.11).

> **Estado:** pruebas en [Scripts/pruebas/](../../Scripts/pruebas/), prueba de optimización en
> [Scripts/optimizacion/](../../Scripts/optimizacion/) y monitoreo en [Scripts/monitoreo/](../../Scripts/monitoreo/).
> Última ejecución completa: [23 de diciembre de 2026](resultados/pruebas_2026-12-23_1341.txt), **199 OK y 0 FALLO**.
> Los escenarios, resultados esperados y obtenidos están en la [sección 12 del informe](../../Informes/Informe_proyecto.pdf#page=125).
> Además, cada script de `Sql/` trae pruebas internas que se ejecutan al crear la base.

## Cómo ejecutarlas

```bash
Scripts/pruebas/ejecutar_pruebas.sh            # todas (unos minutos: test_08 reinicia los contenedores)
Scripts/pruebas/ejecutar_pruebas.sh --rapido   # sin test_08_recuperacion
Scripts/pruebas/ejecutar_pruebas.sh test_06    # solo una
```

Cada corrida guarda su salida completa en `resultados/pruebas_AAAA-MM-DD_HHMMSS.txt` y termina con un resumen por
archivo. Las pruebas no dejan datos: las `.sql` deshacen sus cambios (`ROLLBACK`) y las `.sh` borran lo que crean.
Quedan, a propósito, los registros de auditoría y de las bitácoras que generan, y un respaldo nuevo en `backups/logico/`.

## Cómo se organizan

| Capa | Dónde | Qué es |
|---|---|---|
| Scripts | `Scripts/pruebas/` | Un archivo por tema; cada comprobación imprime `ID OK descripción` o `ID FALLO descripción -> motivo` |
| Resultados | [resultados/](resultados/) | Salida completa de cada corrida, en texto, con fecha en el nombre |
| Capturas | [capturas/](capturas/) | Solo lo que no tiene salida de texto (aplicación, dashboard, nube) |
| Informe | Informe del proyecto, sección 12 | Tabla de escenario, resultado esperado y resultado obtenido de cada prueba |

## Tipos de prueba exigidos

Integridad referencial, inserción y actualización, restricciones, reglas de negocio, generación de
alertas, auditoría, acceso y privilegios, recuperación de información, consultas analíticas y rendimiento.

| Tipo de prueba | Archivo | Códigos |
|---|---|---|
| Integridad referencial, inserción y actualización, restricciones | `test_01_integridad.sql` | T20–T27, T36–T38, T41 |
| Reglas de negocio (precios, cuotas, bidón, tickets) y rendimiento del registro | `test_02_operaciones.sql` | T01–T11, T18, T31, T34, T35, P01 |
| Generación de alertas y bloqueos | `test_03_alertas.sql` | T12–T17, T19, T28–T30, T32, T33, T40 |
| Consultas analíticas e invariantes del modelo | `test_04_consultas.sql` | C01–C09, I1–I9 |
| Autenticación de la aplicación | `test_05_acceso_app.sql` | T39 |
| Acceso y privilegios (10 controles de seguridad) | `test_06_seguridad.sh` | S01–S08 |
| Auditoría | `test_07_auditoria.sh` | A01–A06 |
| Recuperación de información | `test_08_recuperacion.sh` | R01–R03 |

Los códigos son los de los criterios de aceptación de la sección 1.11 del informe.

