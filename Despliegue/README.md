# Despliegue

Configuración del despliegue en la nube (punto 3.5 del enunciado).

> **Estado:** pendiente. El despliegue local con Docker ya funciona (ver el [README principal](../README.md)).

## Diseño previsto

Ver [Diagramas/3_12_arquitectura_fisica.png](../Diagramas/3_12_arquitectura_fisica.png).

| Elemento | Detalle |
|---|---|
| Proveedor | Oracle Cloud Infrastructure (OCI) |
| Máquina virtual | Ubuntu 24.04 LTS, forma Flex x86, 2 vCPU, 8 GB de RAM |
| Red | Solo los puertos 22 (SSH con clave, una por integrante) y 443 (HTTPS) abiertos |
| Contenedores | `caddy` (HTTPS), `app` (Node.js) y `oracle-combustible`; Oracle nunca se expone a Internet |
| Respaldos | `cron` del host con los scripts de `Scripts/respaldo/` |

## Contenido previsto

- `Caddyfile`: proxy inverso y certificado HTTPS.
- `docker-compose.prod.yml`: servicios de producción (Oracle, app y Caddy).
- `README.md`: guía paso a paso de la VM, costos y evidencias del despliegue.
