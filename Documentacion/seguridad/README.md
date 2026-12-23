# Seguridad

Matriz de controles de seguridad (punto 3.6 del enunciado) y evidencias de hardening y de auditoría
(punto 3.10).

> **Estado:** la base está lista: perfiles, roles, cuentas, protección de datos (acceso por fila con VPD y
> enmascaramiento por columna con Data Redaction), cifrado y tareas en
> [Sql/19_seguridad.sh](../../Sql/19_seguridad.sh), y auditoría unificada en
> [Sql/20_auditoria.sql](../../Sql/20_auditoria.sql). Las [pruebas S01–S08 y A01–A06](../pruebas/resultados/pruebas_2026-12-17_1458.txt) registran los resultados. Falta consolidar la matriz de controles.

## Contenido previsto

- `matriz_seguridad.pdf`: los 10 controles mínimos del enunciado, cada uno con su referencia (CIS,
  Oracle Security Guide, DBSAT, ISO/IEC 27001/27002:2022, NIST CSF), riesgo que mitiga,
  implementación, evidencia y resultado.
- `evidencias/`: salidas de las pruebas de privilegios y de auditoría.
