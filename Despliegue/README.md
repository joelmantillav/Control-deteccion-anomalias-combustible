# Despliegue

Configuración del despliegue en la nube (punto 3.5 del enunciado).

> **Estado:** desplegado en OCI (VM `tbd-combustible`, región `sa-vinhedo-1`): la versión actual de `working` corre en
> **https://144-33-20-80.sslip.io** con certificado de Let's Encrypt; desde Internet solo responden los puertos 22 y 443.
> En la VM pasan las 180 comprobaciones de `Scripts/pruebas/ejecutar_pruebas.sh --rapido` y los respaldos están
> programados con `cron`. Falta la evidencia de costos (presupuesto, alertas de gasto y el cobro de comprobación en USD).

## Diseño previsto

Ver [Diagramas/3_12_arquitectura_fisica.png](../Diagramas/3_12_arquitectura_fisica.png).

| Elemento | Detalle |
|---|---|
| Proveedor | Oracle Cloud Infrastructure (OCI) |
| Máquina virtual | Ubuntu 24.04 LTS, forma Flex x86, 2 vCPU, 8 GB de RAM |
| Red | Solo los puertos 22 (SSH con clave, una por integrante) y 443 (HTTPS) abiertos |
| Contenedores | `caddy` (HTTPS), `app` (Node.js) y `oracle-combustible`; Oracle nunca se expone a Internet |
| Respaldos | `cron` del host con los scripts de `Scripts/respaldo/` |

## Archivos

| Archivo | Contenido |
|---|---|
| `docker-compose.prod.yml` | Agrega `caddy` (HTTPS) al `docker-compose.yml` de la raíz (que ya trae Oracle y la app) y marca la app como detrás de un proxy (`TRUST_PROXY=1`). Solo publica el 443 |
| `Caddyfile` | Proxy inverso a `app:3000` y certificado de Let's Encrypt obtenido por el 443 (TLS-ALPN) |
| `../Scripts/desplegar.sh` | Construye la app y levanta los tres contenedores |

**Probado en local** con `DOMINIO=localhost` (Caddy firma con su propia autoridad): HTTPS con HTTP/2, cookie de sesión
`Secure` y `HttpOnly`, HSTS y política de contenido en las respuestas, y el puerto 80 cerrado.

## Pasos en la VM

1. **VM:** Ubuntu 24.04, forma `VM.Standard.E5.Flex` (1 OCPU = 2 vCPU), disco de 50 GB, subred **pública** con
   IP pública. Llave SSH por integrante.
2. **Lista de seguridad de la VCN:** entrada TCP **22** y **443** desde `0.0.0.0/0`. Nada más (nunca el 1521).
3. **Preparar Ubuntu:** zona horaria, actualizaciones, swap y Docker:

   ```bash
   sudo timedatectl set-timezone America/La_Paz
   sudo apt-get update && sudo apt-get -y upgrade && sudo apt-get -y install git
   sudo fallocate -l 4G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile
   echo "/swapfile none swap sw 0 0" | sudo tee -a /etc/fstab
   curl -fsSL https://get.docker.com | sudo sh && sudo usermod -aG docker ubuntu
   ```

4. **Imagen de Oracle y base:** igual que en el [README principal](../README.md#instalación) (pasos 1 a 3).
5. **Dominio:** agregar al `.env` `DOMINIO=<ip-con-guiones>.sslip.io` (sin dominio propio, sslip.io resuelve a la IP).
   También agregar `SESSION_SECRET` (firma la cookie de sesión de la app; generarla con `openssl rand -hex 32`, mínimo 32 caracteres).
   El compose de producción ya pasa `TRUST_PROXY=1` para que la cookie salga `Secure` detrás de Caddy.
6. **Aplicación y HTTPS:**

   ```bash
   Scripts/desplegar.sh
   ```

   El sitio queda en `https://<DOMINIO>`. La primera vez Caddy tarda unos segundos en obtener el certificado.

## Notas de operación en la VM

- Usuario `ubuntu`; cada integrante entra con su propia clave (una línea por persona en `~/.ssh/authorized_keys`).
- La IP pública es efímera: se conserva al reiniciar o detener la VM y solo cambia si la instancia se elimina.
- Pruebas: `Scripts/pruebas/ejecutar_pruebas.sh --rapido`. `test_08_recuperacion` recrea los contenedores sin Caddy, así
  que en la nube la persistencia se comprueba reiniciando la VM.
- Respaldos con `cron` (`crontab -l`): lógico a diario a las 02:00 y físico los domingos a las 03:00, con su registro en
  `backups/respaldo.log`.

## Pendiente

- Presupuesto con alertas de gasto y el cobro de comprobación en USD (evidencia de costos).
