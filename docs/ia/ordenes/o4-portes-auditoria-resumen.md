# Orden O4 — Portes de seguridad: freno de la auditoría y resumen de seguridad v3

Eres implementador en Bash Logistics. Lee `AGENTS.md`, `docs/esquema.md`, `docs/ia/informes/o1-triage-portes.md` (paquetes 1 y 2 y sus avisos) y los archivos que cites. Español, sin emojis. Un archivo de esquema ya aplicado no se edita (PP-DEC-02): todo va en archivos nuevos con letra. Bash no tiene base a la que conectarse desde aquí: no intentes aplicar nada; la directora ensaya el SQL desde su PC.

## Paquete 1 — `supabase/esquema/02b-auditoria-freno.sql`
Origen: team-portal `~/IA/luce-design/team-portal` rama `portal-main`, migración 94 (`supabase/migration-94-*.sql`, freno de telemetría y de auditoría del cliente). Lee cómo lo hace y adáptalo, sin copiar nada del rubro.
- Trigger BEFORE INSERT sobre `public.audit_log` que limita las inserciones hechas desde la sesión de un usuario (no service role ni funciones del sistema) a 300 por hora por usuario usando `rate_limit_hit` de `01-seguridad.sql`, y fija `created_at` del servidor.
- OBLIGATORIO (aviso del informe): la exportación del CRM (`21c-crm-exportar.sql`), las transiciones de estado (`09c-estados.sql`, `aplicar_transicion`) y la importación del catálogo (`22-catalogo.sql`) escriben en `audit_log` desde la sesión del usuario. No pueden fallar por el freno. Decide el mecanismo (p. ej. eximir por `accion` en una lista cerrada, o un marcador de transacción `set_config('bl.auditoria_interna','1',true)` que solo esas funciones ponen) y justifícalo en la cabecera del archivo. Si el mecanismo exige cambiar esas funciones, hazlo con `create or replace` dentro de `02b` solo si la función vive en un archivo de núcleo ya aplicado y su cuerpo queda idéntico salvo esa línea; si no, explica en el informe qué falta.
- Bloque 0 de requisitos y bloque final de verificación que aborta, como los demás archivos (mira `01b-ultimo-administrador.sql`).
- Sección nueva en `supabase/pruebas/rls-simulacion.sql`: la inserción 301 de un miembro falla; 400 transiciones o exportaciones seguidas no fallan.

## Paquete 2 — `supabase/esquema/02c-seguridad-resumen.sql`
Origen: migración 97 del portal (`seguridad_resumen` v3). `seguridad_resumen()` de Bash está en `02-auditoria.sql:209-249` (v2).
- `create or replace` conservando las claves actuales de Bash (y su exigencia de política RESTRICTIVE, línea 235) y añadiendo `grants_anon`, `politicas_true`, `buckets_publicos`, `storage_select_anon` e `invoker_ejecutables_anon`. Sin `leads_24h` ni `svc_atributos` (Bash no tiene cuentas `svc_*`).
- Actualiza `netlify/functions/revision-seguridad.mts` (o donde se lea el resumen; búscalo) con la lista de aceptados real de Bash y su prueba en `src/**/__tests__` o `netlify/**/__tests__`: todo aceptado → 0 hallazgos; cada clave nueva con un elemento no aceptado → un hallazgo.
- Comprobación nueva en `supabase/esquema/verificar.sql` o en la sección 7 de `rls-simulacion.sql`, la que use el resumen hoy.

## Registro
- `src/lib/__tests__` tiene pruebas estáticas de esquema (busca `contrato-tabla.test.ts` y pruebas que leen `supabase/esquema`): si hay una lista de archivos de núcleo o de su orden, añade `02b` y `02c`. Comprueba que `tools/instalar/aplicar.mjs` los toma como núcleo (`esNucleo`).
- `docs/portes.md`: fila por cada porte (migración 94 → 02b, migración 97 → 02c) con «portado (0.7.12)».

## Antes de terminar
`npm run typecheck`, `npx vitest run --maxWorkers=8`, `npm run build`, `node tools/seguridad/escanear-secretos.mjs`, todo limpio. Un solo commit `bl/portes: freno de auditoría y resumen de seguridad v3` (por encargo expreso de la directora), sin push.

## Informe (máx. 400 palabras)
Mecanismo de exención elegido y por qué, archivos tocados, funciones redefinidas, casos nuevos de la simulación, y qué debe mirar la directora al ensayar.
