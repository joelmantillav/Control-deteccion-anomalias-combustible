# Despliegue

Configuración del despliegue en la nube (punto 3.5 del enunciado).

El despliegue documentado en OCI corresponde a la VM `tbd-combustible` en `sa-vinhedo-1`. El 9 de diciembre de 2026 la corrida rápida en la VM registró [180 comprobaciones aprobadas](../Documentacion/pruebas/resultados/pruebas_nube_2026-12-09_1701.txt). El [ensayo de reinicio](../Documentacion/pruebas/resultados/reinicio_nube_2026-12-09_1710.txt) verificó el acceso por HTTPS y la persistencia de los datos. El detalle económico figura en la sección [Costos y presupuesto](#costos-y-presupuesto).

## Diseño previsto

Ver [Diagramas/3_12_arquitectura_fisica.png](../Diagramas/3_12_arquitectura_fisica.png).

| Elemento | Detalle |
|---|---|
| Proveedor | Oracle Cloud Infrastructure (OCI) |
| Máquina virtual | Ubuntu 24.04 LTS, forma Flex x86, 2 vCPU, 8 GB de RAM previstos en el diseño |
| Red | Solo los puertos 22 (SSH con clave, una por integrante) y 443 (HTTPS) abiertos |
| Contenedores | `caddy` (HTTPS), `app` (Node.js) y `oracle-combustible`; Oracle nunca se expone a Internet |
| Respaldos | `cron` del host con los scripts de `Scripts/respaldo/` |

El [monitoreo de la VM del 9 de diciembre de 2026](../Documentacion/pruebas/resultados/monitoreo_nube_2026-12-09_1701.txt) registró 11 GiB de RAM total en Linux (valor redondeado) y un límite de 11,67 GiB en Docker.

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

### Estimación mensual en USD

Estimación del 23 de diciembre de 2026 a precios públicos de lista. El escenario supone una VM Standard E5 Flex activa 730 horas al mes, 1 OCPU, 12 GB de memoria facturable y un volumen de arranque de 50 GB con rendimiento Balanced (10 VPU/GB). La forma y el tamaño de disco proceden del diseño. Los 12 GB son una hipótesis compatible con la medición del sistema invitado. La forma, memoria asignada, volumen y nivel de rendimiento efectivos deben contrastarse con los detalles de la instancia y del volumen en OCI.

| Recurso | Cálculo mensual | USD |
|---|---|---:|
| CPU E5 | 1 OCPU × 730 h × 0,0300 | 21,90 |
| Memoria E5 | 12 GB × 730 h × 0,0020 | 17,52 |
| Capacidad del volumen | 50 GB × 0,0255 | 1,275 |
| Rendimiento Balanced | 50 GB × 10 VPU/GB × 0,0017 | 0,85 |
| **Total de lista** | **Redondeado al centavo al final** | **41,55** |

El total cubre cómputo y un volumen de arranque. El importe de la cuenta puede variar por horas reales, créditos, impuestos, transferencia facturable, copias externas u otros recursos. Los respaldos locales que comparten ese volumen ya están incluidos en su capacidad. [Lista pública de Oracle, cómputo E5](https://www.oracle.com/africa/a/ocom/docs/corporate/pricing/oracle-paas-and-iaas-global-price-list.pdf#page=54) · [Tarifas de capacidad y rendimiento de volumen](https://blogs.oracle.com/cloud-infrastructure/300000-iops-per-volume-with-ultra-high-performance-oracle-cloud-infrastructure-block-volumes)

### Configuración propuesta

1. En **Billing & Cost Management → Budgets**, revisa si ya hay un presupuesto para el proyecto. Si falta y el equipo aprueba el importe, crea uno mensual de **USD 50** para el compartimento del proyecto, con inicio el día 1. Si comparten el compartimento con otros proyectos, usa una etiqueta de seguimiento de costos aplicada a los recursos pertinentes. Confirma primero la moneda de la cuenta.
2. En el detalle del presupuesto, abre **Budget Alert Rules**. Define una regla de gasto real (**Actual Spend**) al **80 %** (USD 40) y otra de gasto previsto (**Forecast Spend**) al **100 %** (USD 50). Indica el correo del equipo que debe recibir los avisos. OCI evalúa las alertas periódicamente, aproximadamente cada 24 horas. Los servicios pueden seguir generando gasto después de superar el presupuesto.
3. En **Cost Analysis**, selecciona las fechas del proyecto, aplica el mismo alcance que el presupuesto y agrupa por servicio. Descarga la tabla como CSV o la pestaña como PDF. Conserva el periodo, moneda, filtros y total. Si el gasto es cero, registra el valor mostrado y documenta los créditos solo si la cuenta los identifica.

[Crear un presupuesto](https://docs.oracle.com/en-us/iaas/Content/Billing/Tasks/create-budget.htm) · [Reglas de alerta](https://docs.oracle.com/en-us/iaas/Content/Billing/Tasks/create-alert-rule.htm) · [Exportar Cost Analysis](https://docs.oracle.com/en-us/iaas/Content/Billing/Concepts/costanalysisoverview.htm)

### Evidencia pendiente de la cuenta

- **Recursos contratados.** Detalle de la instancia con forma, OCPU y memoria, y detalle del volumen de arranque con GB y VPU/GB.
- **Gasto real.** Exportación o captura de Cost Analysis con el alcance y periodo visibles.
- **Presupuesto y alertas.** Captura del detalle con el importe, periodicidad, alcance y reglas. Una captura puede cubrir ambos puntos si los campos se ven juntos.
- **Validación del medio de pago.** Comprobante original recortado o redactado con comercio, fecha, moneda, importe y estado, incluida la reversión si consta. Este movimiento se presenta por separado del consumo de infraestructura. Antes de compartir la evidencia, oculta números de tarjeta, correos personales e identificadores de cuenta.
