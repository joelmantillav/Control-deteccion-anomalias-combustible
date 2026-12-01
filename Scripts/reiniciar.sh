#!/bin/bash
# ============================================================
# reiniciar.sh
# Detiene la base con cierre ordenado y la vuelve a levantar con los
# mismos datos (por ejemplo, despues de cambiar el .env o el compose).
# Uso: Scripts/reiniciar.sh
# ============================================================
set -euo pipefail
"$(dirname "$0")/detener.sh"
"$(dirname "$0")/iniciar.sh"
