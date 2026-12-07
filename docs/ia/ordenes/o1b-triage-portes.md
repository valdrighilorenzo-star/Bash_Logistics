# Orden O1 — Triage de portes de seguridad de team-portal a Bash Logistics

Solo lectura (no edites ni comitees nada). Responde en español, sin emojis. Informe final en markdown, máximo 1.500 palabras.

## Contexto
- Directorio de trabajo: Bash Logistics (ERP modular nacido de team-portal; React + Supabase + Netlify Functions; una instalación por cliente). Lee `AGENTS.md`, `docs/portes.md`, `docs/portes-al-origen.md` y `docs/origen.md` antes de empezar.
- Origen: `~/IA/luce-design/team-portal`, rama `portal-main` (9b4395c, versión 2.2.23). El último hash de team-portal revisado por Bash es 9d1524b.
- Ya portados: 1.12.60 (escáner `\bsk-`, en Bash 0.2.19), 1.12.61 (build falla con clave secreta, en Bash 0.2.28). La guarda del último administrador (migración 102 del portal) nació en Bash (0.2.22, `01b-ultimo-administrador.sql`).

## Qué hacer
1. `git -C ~/IA/luce-design/team-portal log --oneline 9d1524b..portal-main -- netlify/lib supabase netlify.toml vite.config.ts tools/seguridad` (103 commits). Mira el diff de cada uno lo necesario (`git show --stat`, y el contenido solo si toca seguridad).
2. Clasifica cada commit en: SEGURIDAD (autorización, RLS, grants, CSP y cabeceras, secretos, validación de entradas, idempotencia, fugas de datos por permiso) o NO SEGURIDAD (funcionalidad, del rubro de Luce Design: Radar, licitaciones, lector de pliegos, BID, ENDE, WhatsApp, marcas, competencia, blog, servidores, divisas EUR).
3. Para cada commit SEGURIDAD, compara con el código de Bash (`supabase/esquema/*.sql`, `netlify/`, `vite.config.ts`, `netlify.toml`, `tools/seguridad/`, `src/lib/`) y decide: «portar» (Bash tiene el mismo hueco), «ya cubierto» (cita el archivo y línea de Bash que lo cubre), o «no aplica» (motivo en una línea, p. ej. la tabla no existe en Bash).
4. Revisa en especial: migración 125 (idempotencia de altas), 104/105/112 (importes ocultos a quien no ve el valor, `sinImportes`), 97 (resumen de seguridad), 100 (enlaces https ≤ 2000), funciones con zod estricto y errores genéricos, tope mensual de IA que falla cerrado, descargador seguro compartido (a481a1e), registro de errores del navegador (2.2.19, migración 121), pruebas de autorización B10.

## Entrega
- Tabla 1: commits SEGURIDAD — hash, versión, qué arregla, veredicto (portar / ya cubierto / no aplica), archivos de Bash afectados, esfuerzo S/M/L.
- Tabla 2: la lista de «portar» agrupada en paquetes coherentes (un paquete = un paso de Bash), con el orden recomendado y, para cada uno, qué archivo nuevo de esquema con letra haría falta (los archivos aplicados no se editan; la corrección va en `NNx-…sql`).
- Lista corta: hallazgos de `docs/portes-al-origen.md` que el portal ya corrigió (con hash).
- Una línea con cuántos commits quedaron NO SEGURIDAD.
No modifiques ningún archivo.
