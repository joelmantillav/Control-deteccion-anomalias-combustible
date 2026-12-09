# Seguridad

Matriz de controles de seguridad (punto 3.6 del enunciado) y evidencias de hardening y de auditoría
(punto 3.10).

> **Estado:** la base está lista: perfiles, roles, cuentas, protección de datos (acceso por fila con VPD y
> enmascaramiento por columna con Data Redaction), cifrado y tareas en
> [Sql/18_seguridad.sh](../../Sql/18_seguridad.sh), y auditoría unificada en
> [Sql/19_auditoria.sql](../../Sql/19_auditoria.sql). Falta la matriz y las evidencias.

## Contenido previsto

- `matriz_seguridad.pdf`: los 10 controles mínimos del enunciado, cada uno con su referencia (CIS,
  Oracle Security Guide, DBSAT, ISO/IEC 27001/27002:2022, NIST CSF), riesgo que mitiga,
  implementación, evidencia y resultado.
- `evidencias/`: salidas de las pruebas de privilegios y de auditoría.
