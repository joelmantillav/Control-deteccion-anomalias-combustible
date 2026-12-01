# Cómo contribuir

Reglas de trabajo del equipo. Cada integrante trabaja con su propia cuenta de GitHub y todo cambio entra
por una PR, para que cada aporte quede registrado y revisado.

## Ramas

| Rama | Uso | Quién escribe |
|---|---|---|
| `main` | Versión entregable. **Protegida**: solo recibe cambios por PR desde `working`, con una etiqueta de versión (`v0.4.0`, `v0.5.0`, ...) | Nadie directamente |
| `working` | Integración: aquí se juntan las ramas de trabajo | Por PR (excepción: retoques menores de documentación) |
| `feat/<tema>` | Funcionalidad nueva (`feat/pkg-gestion`, `feat/seguridad`, `feat/app-login`) | Quien hace la tarea |
| `fix/<tema>` | Corrección de un error | Quien lo corrige |
| `docs/<tema>` | Documentación, informe y diagramas | Quien documenta |

Una rama por tarea, creada desde `working` actualizada:

```bash
git checkout working && git pull
git checkout -b feat/mi-tarea
```

## Commits

- En español, en imperativo y cortos: `Agregar vistas de indicadores de estaciones`,
  `Corregir validacion de cuota en pkg_transacciones`.
- Un commit por cambio con sentido propio; si hace falta explicar el porqué, va en una segunda línea
  (`git commit -m "titulo" -m "detalle"`).
- Cada uno commitea con su propia cuenta (`git config user.name` y `user.email` de su cuenta de GitHub).

## Pull requests

1. Subir la rama: `git push -u origin feat/mi-tarea`.
2. Abrir la PR **hacia `working`** (no hacia `main`) y completar la plantilla.
3. Agregar la línea del cambio en `CHANGELOG.md`, sección **Sin publicar**.
4. Pedir revisión a otro integrante. Quien revisa reconstruye la base si la PR toca `Sql/`.
5. Unir con **Create a merge commit** y borrar la rama.

### Antes de abrir una PR que toque `Sql/` o `Scripts/`

- `Scripts/reconstruir.sh` termina sin errores (0 líneas `ORA-`, `PLS-` o `SP2-` en el log).
- Los `.sql` y `.sh` no tienen tildes ni eñes.
- No se corrige con scripts parche: se modifica el archivo original y se reconstruye.
- Cada script nuevo termina con su verificación (`-20999` si algo no cuadra).
- Los paquetes no hacen `COMMIT` ni `ROLLBACK`.

### Nunca se sube

- El archivo `.env` ni ninguna clave, token o llave SSH privada.
- Respaldos (`*.dmp`, `*.tar.gz`), logs ni datos personales reales.

## Conflictos

Cuando dos ramas tocan las mismas líneas (por ejemplo, ambas agregan su línea al `CHANGELOG.md`),
GitHub avisa que la PR tiene conflictos. Se resuelven en la rama de trabajo, no en `working`:

```bash
git checkout feat/mi-tarea
git pull origin working          # trae lo nuevo de working y marca los conflictos
# editar los archivos: dejar lo correcto de ambos lados y quitar las marcas <<<<<<< ======= >>>>>>>
git add archivo_resuelto
git commit                       # commit de merge con la resolución
git push
```

En la descripción de la PR se anota qué conflicto hubo y cómo se resolvió, para que quede registrado.

## Versiones

Cuando `working` alcanza un hito, se abre una PR de `working` a `main`. Al unirla se crea la etiqueta y
se mueve la sección **Sin publicar** del `CHANGELOG.md` a la nueva versión:

```bash
git checkout main && git pull
git tag -a v0.5.0 -m "Base de datos completa"
git push origin v0.5.0
```
