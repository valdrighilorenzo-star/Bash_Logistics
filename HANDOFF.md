# Handoff — Bash Logistics

Estado al 2026-12-07 (Bogotá). Sesión directora: orquesta unidades de agentes en el nodo del Ryzen (PP-DEC-29) y revisiones de Codex por el canal síncrono. El handoff anterior está en `docs/handoffs/2026-11-22.md`.

## Repos y ramas
- Rama de trabajo `pruebas/0.7-existencias`, worktree `personal\wt\bl-07` (node_modules es un junction al repo principal: desmontarlo antes de quitar el worktree). `main` local sigue en 0.7.10; GitHub en 0.7.8. Nada subido: el push publica la demo y se confirma aparte.
- Pasos en la rama: 0.7.11 (herramientas del nodo, varios commits que conviene juntar antes de subir, porque uno intermedio llevaba órdenes con el nombre del origen), 0.7.12 interfaz común del portal 2.x, 0.7.13 y 0.7.13b freno de auditoría y resumen de seguridad v3, 0.7.14 y 0.7.14b diseño de Existencias, 0.7.15 altas idempotentes, 0.7.16 y 0.7.16b diseño de Terceros, 0.7.17 esquema de Existencias, 0.7.18 y 0.7.18b pantallas de Existencias y arreglo de verificar, 0.7.19 diseño de Terceros revisado.
- Worktree viejo `personal\wt\bash-pruebas` sin tocar.

## Base de pruebas
- Aplicados además: 02b, 02c, 09d y 24-inventario.sql; módulo inventario activo. `--verificar` en OK; simulación 214 OK, 1 FALLA (19.21, tiempo de importar 500 productos: 6-7,4 s con umbral de 6 s y statement_timeout de 8 s; también falla en main, es latencia de la base y roza el límite real).
- Datos de prueba: cuenta del CRM «Prueba recorrido».
- testadmin: el usuario fijó su contraseña con cambiar-contrasena.mjs el 2026-12-07; el demo de Netlify usa otra base o clave (responde 401 fuera del navegador del usuario).

## Hecho y verificado
- Recorrido en navegador a 1280 y 375 px de 0.7.12 y 0.7.15 (diálogos, foco, doble clic, ficha inexistente): bien.
- Revisiones de Codex aplicadas en 0.7.12, 0.7.13, 0.7.15 y 0.7.17.

## Pendiente, en orden
1. Leer la revisión de Codex de las pantallas de Existencias (hilo `docs/ia/hilos/2026-12-07-bash-revision-pantallas-existencias.md`), corregir y hacer el recorrido de Existencias en el navegador (lista del informe de la unidad: entrada con costo, publicar y anular; conteo; series; importar y cancelar; móvil; permisos sin ver_costos ni publicar_inventario con testmiembro).
2. Paso 5 del diseño de Existencias (marcar seguimiento por lote o serie en Productos, pestañas Existencias y Cierre de Administración) y paso 6 (docs/esquema.md, glosario, origen, PP-DEC de las decisiones 1.3, 1.4 y 10, todas con la opción «a»).
3. Terceros: esquema 25-terceros.sql y pantallas según docs/modulos/terceros.md revisado; el puente con el CRM (21e) va después de Compras.
4. Compras (ola 5), cierre de la fase 0.7 con tag v0.7 en local.
5. Lote 2 del CRM y pendientes del lote 1.
6. Juntar los commits 0.7.11, integrar en main por fast-forward y preguntar al usuario el push.
7. Portes: docs/portes.md con el triage por entradas del CHANGELOG; falta cotejar commit a commit 9d1524b..9b4395c. Evaluar en team-portal las funciones definer nuevas de Bash.

## Herramientas
- `bash tools/nodo/verificar-en-ryzen.sh [commit]`: typecheck, vitest con 8 trabajadores, build, escáner y bash -n en unos 20 s.
- `bash tools/nodo/unidad.sh preparar|claude|esperar|traer <bloque> ...`: unidades de Claude en el Ryzen; corren separadas del SSH. Codex no corre en el Ryzen (su sandbox falla y correrlo sin sandbox lo bloquea el clasificador): las revisiones de Codex van por `herramientas\pedir-codex.ps1 -Incrustar` desde el PC, con los contextos dentro del worktree (rutas relativas), nunca en el scratchpad.
- Órdenes, informes, diffs e hilos en `docs/ia/` (ignorado).
