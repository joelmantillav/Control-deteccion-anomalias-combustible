# Pruebas

Evidencias de las pruebas funcionales y técnicas (punto 6 del enunciado) y de monitoreo y optimización
(punto 3.11).

> **Estado:** pendiente. Hoy cada script de `Sql/` ya trae pruebas internas que se ejecutan al crear la
> base y se deshacen al terminar (ver `docker logs oracle-combustible`).

## Cómo se organizan

| Capa | Dónde | Qué es |
|---|---|---|
| Scripts | `Scripts/pruebas/` | Una prueba por archivo; deshace sus cambios e imprime `ID OK` o `ID FALLO: motivo` |
| Resultados | [resultados/](resultados/) | Salida completa de cada corrida, en texto, con fecha en el nombre |
| Capturas | [capturas/](capturas/) | Solo lo que no tiene salida de texto (aplicación, dashboard, nube) |
| Informe | Informe del proyecto | Tabla de escenario, resultado esperado y resultado obtenido de cada prueba |

## Tipos de prueba exigidos

Integridad referencial, inserción y actualización, restricciones, reglas de negocio, generación de
alertas, auditoría, acceso y privilegios, recuperación de información, consultas analíticas y rendimiento.
