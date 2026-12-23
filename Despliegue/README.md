# Despliegue

Configuración del despliegue en la nube (punto 3.5 del enunciado).

El sistema está desplegado en OCI y publicado en **https://144-33-20-80.sslip.io**. La evidencia completa (instancia,
recursos, conectividad, persistencia, acceso de los integrantes, disponibilidad y costos) está en la
[sección 5 del informe](../Informes/Informe_proyecto.pdf#page=69).

## Instalación actual

Ver [Diagramas/3_12_arquitectura_fisica.png](../Diagramas/3_12_arquitectura_fisica.png).

| Elemento | Detalle |
|---|---|
| Proveedor y región | Oracle Cloud Infrastructure, `sa-vinhedo-1` |
| Máquina virtual | `tbd-combustible`: `VM.Standard.E5.Flex`, 1 OCPU (2 vCPU), 12 GB de RAM, disco de arranque de 50 GB, Ubuntu 24.04 LTS |
| Red | IP pública reservada `144.33.20.80`; lista de seguridad con solo 22 (SSH con clave, una por integrante) y 443 (HTTPS) |
| Contenedores | `caddy-combustible` (HTTPS), `app-combustible` (Node.js) y `oracle-combustible`; Oracle y la app solo escuchan en `127.0.0.1` |
| Respaldos | `cron` del host: lógico diario a las 02:00 y físico los domingos a las 03:00 |
| Evidencias | [Pruebas en la VM](../Documentacion/pruebas/resultados/pruebas_nube_2026-12-09_1701.txt) (180 OK), [reinicio completo](../Documentacion/pruebas/resultados/reinicio_nube_2026-12-09_1710.txt) (sitio de vuelta en 64 s, datos idénticos), [monitoreo](../Documentacion/pruebas/resultados/monitoreo_nube_2026-12-23_1404.txt) |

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
- La VM tiene asignada la IP pública reservada `144.33.20.80`.
- Pruebas: `Scripts/pruebas/ejecutar_pruebas.sh --rapido`. `test_08_recuperacion` recrea los contenedores sin Caddy, así
  que en la nube la persistencia se comprueba reiniciando la VM.
- Respaldos con `cron` (`crontab -l`): lógico a diario a las 02:00 y físico los domingos a las 03:00, con su registro en
  `backups/respaldo.log`.

## Costos y presupuesto

### Costo real

Según el reporte de costos de OCI, la instancia consume **USD 0,054 por hora**: USD 0,030 por la OCPU E5 y USD 0,024
por los 12 GB de memoria E5. El disco de arranque de 50 GB está dentro de los 200 GB gratuitos de Block Volume, y la
transferencia de salida y el monitoreo no tienen costo con este uso.

| Recurso | Cálculo mensual | USD |
|---|---|---:|
| CPU E5 | 1 OCPU × 730 h × 0,030 | 21,90 |
| Memoria E5 | 12 GB × 730 h × 0,002 | 17,52 |
| Disco de arranque | 50 GB, nivel gratuito | 0,00 |
| **Total** | | **39,42** |

### Presupuesto

Presupuesto mensual **Presupuesto_de_costo** de **USD 50** sobre el compartimento raíz (*Billing & Cost Management →
Budgets*). Reglas de alerta (*Budget Alert Rules*): gasto real al 80 % (USD 40) y gasto real al 100 % (USD 50),
con aviso por correo. OCI evalúa las alertas una vez al día aproximadamente, y los servicios siguen
generando gasto aunque se supere el presupuesto.

[Crear un presupuesto](https://docs.oracle.com/en-us/iaas/Content/Billing/Tasks/create-budget.htm) · [Reglas de alerta](https://docs.oracle.com/en-us/iaas/Content/Billing/Tasks/create-alert-rule.htm) · [Cost Analysis](https://docs.oracle.com/en-us/iaas/Content/Billing/Concepts/costanalysisoverview.htm)

Antes de compartir cualquier evidencia de la cuenta, ocultar números de tarjeta, correos e identificadores (OCID).
