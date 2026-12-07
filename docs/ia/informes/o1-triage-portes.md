# Triage de portes de seguridad: team-portal a Bash Logistics

## Límite de esta revisión

**No pude correr `git log` ni ver ningún diff.** La orden pidió aprobación y no la rodeé. Trabajé con `~/IA/luce-design/wt/verificar` (CHANGELOG en 2.2.23, migraciones hasta la 125; no comprobé que su HEAD sea 9b4395c). Por eso:

- La unidad es la **entrada del CHANGELOG**, no el commit. No cotejé los 103 commits.
- Casi toda la 2.x no trae hash («s/h»).
- Un arreglo de seguridad sin entrada propia puede haberse escapado.

**No actualizaría todavía el «último hash revisado» de `docs/portes.md`.**

## Tabla 1: entradas de seguridad

| Hash | Versión | Qué arregla | Veredicto | Bash | Esf. |
|---|---|---|---|---|---|
| 8883fb4 | 1.12.27 (94) | Freno de auditoría del cliente, 300 por hora | **portar** | `02-auditoria.sql:86-89` inserta sin tope | S |
| 8883fb4 | 1.12.27 (95) | Datos privados del perfil | no aplica: función no portada | — | — |
| 3609ffd | 1.12.38 (97) | Resumen de seguridad: permisos de anon, políticas `true`, buckets públicos, `svc_*` | **portar** | `02-auditoria.sql:209-249` sigue en v2; `revision-seguridad.mts` | M |
| s/h | 2.2.20 (125) | Alta idempotente con id fijado por el cliente | **portar** | `crm/lib/datos.ts:213,330,379,480`; `productos/lib/datos.ts:146` | M |
| bb06370, b1cc285, 04f67f4, 86b484e, fb948aa, db44fc8, dc97ece, c2acf9f | 1.12.23-25, 32-34, 50, 51 | CSP estricta de las apps estáticas | no aplica: no hay `/apps` | — | — |
| s/h | 1.12.43 (98) | Menos privilegios para servidores y workers | no aplica: no existen | — | — |
| s/h | 1.12.46 (99) | Límite por país | no aplica: función del portal | — | — |
| s/h | 1.12.47 (100) | Enlaces https de hasta 2000 caracteres | no aplica: no hay documentos con enlace | — | — |
| 6324fcd | 1.12.49 | Autorrelleno cruzado | ya cubierto: `src/lib/campos.ts`, PP-DEC-20 | — | — |
| de7ef68 | 1.12.59 (101) | Webhook de WhatsApp | no aplica | — | — |
| b221b58 | 1.12.60 | Escáner `\bsk-` | ya cubierto (0.2.19) | — | — |
| 94c02e9 | 1.12.61 | Clave secreta en el build | ya cubierto (0.2.28) | — | — |
| s/h | 1.12.62 (102) | Último administrador | ya cubierto: `01b-ultimo-administrador.sql` | — | — |
| s/h | 2.0.2 (108) | Publicar blog exige revisión humana | no aplica: sin esquema de blog | — | — |
| s/h; a481a1e | 2.0.4 (106) | Lector de pliegos y descargador anti-SSRF | no aplica hoy: Bash no descarga URL ajenas. Exigirlo al portar la importación de calendario | — | — |
| s/h | 2.0.5-2.0.8 (104, 105, 111-113) | Importes ocultos, `sinImportes`, asignación | no aplica: no hay proyectos ni reportes. `productos.precio_lista` lo ve todo lector; es decisión de producto | `22-catalogo.sql:179` | — |
| s/h | 2.0.19 | Tope mensual de IA | ya cubierto en código: cupo cerrado (`autorizacion.mts:371-412`, `connector-proxy.mts:62-67`). Falta confirmar el tope de gasto en Google por instalación | — | — |
| s/h | 2.1.12 (117) | Buzón con lista fija; permiso para borrar leads | no aplica | — | — |
| s/h | 2.1.15 (119) | Permisos de activos de marca | no aplica | — | — |
| s/h | 2.2.1 y 2.2.19 (121) | Registro de errores del navegador | no aplica: no existe (es función, no hueco) | — | — |
| s/h | 2.2.3 y 2.2.18 (122, 124) | Permisos de suscripciones | no aplica | — | — |
| s/h | 2.2.4 y 2.2.21 (123) | Acciones y alcance del asistente | no aplica | — | — |

Si se porta el registro de errores (121), conviene copiar sus defensas: zod estricto, límite cerrado por usuario y global, limpieza de tokens, correos y query string, tabla sin acceso del cliente y purga a 90 días.

**Zod estricto y errores genéricos:** ya cubiertos en lo principal (`connector-proxy.mts:52`, `invitar-miembro.mts:30`, `notify-event.mts:60`).

**«Pruebas de autorización B10»: no las identifiqué.** En los documentos del portal que miré, B10 es el bloque de productos. No comparé a fondo los dos `pruebas-autorizacion.mjs`; necesito el hash o el archivo.

## Tabla 2: paquetes a portar, en orden

| Orden | Paquete | Esquema nuevo | Contenido y cuidado |
|---|---|---|---|
| 1 | Freno de la auditoría | `02b-auditoria-freno.sql` | Trigger sobre `audit_log` que usa `rate_limit_hit` (`01-seguridad.sql:246`) y fija `created_at`. Ver aviso abajo |
| 2 | Resumen de seguridad v3 | `02c-seguridad-resumen.sql` | Sumar `grants_anon`, `politicas_true`, `buckets_publicos`, `storage_select_anon`, `invoker_ejecutables_anon`. Definir los aceptados en `revision-seguridad.mts` y ampliar sus pruebas |
| 3 | Altas idempotentes | ninguno para CRM y productos | El id lo genera la ficha; ante `23505` se lee la fila ya creada |

**Aviso del paquete 1: no copiarlo literal.** En Bash, la exportación del CRM, las transiciones de estado y la importación del catálogo escriben en `audit_log` desde la sesión del usuario (`21c-crm-exportar.sql:106`, `09c-estados.sql:243`, `22-catalogo.sql:990`). Si lo hacen con `origen = 'cliente'`, como indican los comentarios de las dos primeras, 300 transiciones en una hora harían fallar la número 301 y revertirían la operación. Hay que eximir esas acciones o separar su origen, con una prueba.

En el paquete 2, conservar la exigencia de política `RESTRICTIVE` de Bash (`02-auditoria.sql:235`), más estricta que la del portal, y no traer `leads_24h`.

En el paquete 3, `crm_cuentas` y `productos` tienen `insert` sobre la tabla entera (`21-crm.sql:921`, `22-catalogo.sql:1115`), así que no hace falta SQL. La excepción es `productos_unidades`, con permiso por columnas sin `id` (`22-catalogo.sql:1119`): si se incluye, necesita `22b-…sql`. La importación masiva (`datos.ts:266`) merece el mismo tratamiento.

## Hallazgos de `portes-al-origen.md` ya corregidos en el portal

- Clave secreta fuera del build: 94c02e9 (1.12.61).
- Escáner `\bsk-`: b221b58 (1.12.60).
- Guarda del último administrador: 1.12.62, migración 102 (s/h).
- Radar cortado en 1000 filas: 2.0.16 (s/h); `licitaciones/app.js:32` ya usa `sbRESTTodo`.

No encontré con búsqueda de texto el control de edición simultánea (`updated_at`) fuera de Suscripciones, ni el índice único de `quote_drafts`, ni permisos de exportar productos o licitaciones. No revisé uno por uno los demás hallazgos.

## Fuera de seguridad

De 107 entradas del CHANGELOG posteriores a 9d1524b (1.12.23 a 2.2.23), **73 quedaron como NO SEGURIDAD**. Son entradas, no commits.

## Para cerrar la revisión

Hace falta que corras esto, o que autorices `git log` y `git show` sobre el portal:

```
git -C ~/IA/luce-design/team-portal log --oneline 9d1524b..portal-main -- netlify/lib supabase netlify.toml vite.config.ts tools/seguridad
```

Con la lista se cotejan los hashes y se detectan arreglos sin entrada propia. No modifiqué ningún archivo.
