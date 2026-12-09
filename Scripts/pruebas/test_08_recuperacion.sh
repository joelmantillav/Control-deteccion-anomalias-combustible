#!/bin/bash
# ============================================================
# test_08_recuperacion.sh
# Pruebas de recuperacion de informacion (plan: R01 a R03):
#   R01 reiniciar la base y la aplicacion conserva todos los datos
#   R02 borrar y recrear los contenedores (sin borrar el volumen) tambien
#   R03 un respaldo logico se restaura en un esquema de prueba con las
#       mismas filas en cada tabla y objetos validos
# Detiene y vuelve a levantar los contenedores (unos minutos) y deja un
# respaldo nuevo en backups/logico/. No modifica los datos.
# Uso: Scripts/pruebas/ejecutar_pruebas.sh  o  Scripts/pruebas/test_08_recuperacion.sh
# Autor: Joel Mantilla
# Fecha: 2026-12-09
# ============================================================
set -uo pipefail
source "$(dirname "$0")/../comun.sh"
contenedor_activo || error "la base no esta en ejecucion (Scripts/iniciar.sh)"

OK=0; FALLO=0
ok()    { printf '%-5sOK     %s\n' "$1" "$2"; OK=$((OK + 1)); }
fallo() { printf '%-5sFALLO  %s -> %s\n' "$1" "$2" "$3"; FALLO=$((FALLO + 1)); }

# Filas por tabla del esquema y salud de la aplicacion
foto() { conteo_tablas combustible | sort; }
total() { awk '{s += $2} END {print s + 0}' <<<"$1"; }
app_ok() { [ "$(curl -s --max-time 10 http://127.0.0.1:3000/salud)" = '{"estado":"ok"}' ]; }

comparar() {   # comparar ID "descripcion" "antes" "despues"
  if [ "$3" = "$4" ]; then
    ok "$1" "$2 ($(wc -l <<<"$3") tablas, $(total "$3") filas iguales)"
  else
    fallo "$1" "$2" "tablas distintas: $(diff <(echo "$3") <(echo "$4") | grep '^[<>]' | head -3 | tr '\n' ' ')"
  fi
}

ANTES=$(foto)
VOLUMEN=$(volumen_datos)

# ---------- R01 Reinicio ----------
"$RAIZ/Scripts/reiniciar.sh" >/dev/null 2>&1 || fallo R01 "reiniciar la base y la aplicacion" "Scripts/reiniciar.sh fallo"
comparar R01 "tras reiniciar los contenedores los datos son los mismos" "$ANTES" "$(foto)"
if app_ok; then ok R01 "la aplicacion responde despues del reinicio"; else fallo R01 "la aplicacion responde despues del reinicio" "sin respuesta en /salud"; fi

# ---------- R02 Contenedores recreados, mismo volumen ----------
(cd "$RAIZ" && docker compose down -t 300 >/dev/null 2>&1)
if docker inspect "$CONTENEDOR" >/dev/null 2>&1; then
  fallo R02 "docker compose down elimina los contenedores" "el contenedor sigue existiendo"
else
  ok R02 "docker compose down (sin -v) elimina los contenedores y conserva el volumen $VOLUMEN"
fi
"$RAIZ/Scripts/iniciar.sh" >/dev/null 2>&1 || fallo R02 "volver a crear los contenedores" "Scripts/iniciar.sh fallo"
if [ "$(volumen_datos)" = "$VOLUMEN" ]; then
  ok R02 "el contenedor nuevo usa el mismo volumen de datos"
else
  fallo R02 "el contenedor nuevo usa el mismo volumen de datos" "volumen $(volumen_datos)"
fi
comparar R02 "con contenedores nuevos los datos son los mismos" "$ANTES" "$(foto)"
if app_ok; then ok R02 "la aplicacion responde con el contenedor nuevo"; else fallo R02 "la aplicacion responde con el contenedor nuevo" "sin respuesta en /salud"; fi

# ---------- R03 Respaldo logico y restauracion de prueba ----------
salida=$("$RAIZ/Scripts/respaldo/respaldo_logico.sh" 2>&1)
if grep -q "OK  " <<<"$salida"; then
  ok R03 "respaldo logico con Data Pump: $(grep -o 'OK  .*' <<<"$salida" | sed 's/^OK  //; s| -> .*||')"
else
  fallo R03 "respaldo logico con Data Pump" "$(tail -1 <<<"$salida")"
fi
salida=$("$RAIZ/Scripts/respaldo/restaurar_logico.sh" 2>&1)
if grep -q "restauracion verificada" <<<"$salida"; then
  ok R03 "restaurado en el esquema de prueba: mismas filas en cada tabla y objetos validos"
else
  fallo R03 "restauracion del respaldo en el esquema de prueba" "$(grep -E 'ERROR|filas distintas' <<<"$salida" | head -1)"
fi
r=$(sql_pdb <<<"SELECT COUNT(*) FROM dba_users WHERE username = 'COMBUSTIBLE_REST';")
if [ "$(echo $r)" = "0" ]; then ok R03 "el esquema de prueba se elimina al terminar"; else fallo R03 "el esquema de prueba se elimina al terminar" "sigue existiendo"; fi
comparar R03 "el esquema original no cambio" "$ANTES" "$(foto)"

echo "RESUMEN test_08_recuperacion: $OK OK, $FALLO FALLO"
