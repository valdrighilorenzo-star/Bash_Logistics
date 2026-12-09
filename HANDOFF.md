# Handoff — Bash Logistics

Estado al 2026-12-09 (Bogotá). Sesión directora: orquesta unidades de agentes en el nodo del Ryzen (PP-DEC-29) y revisiones de Codex por el canal síncrono desde el PC. Handoffs anteriores en `docs/handoffs/`.

## Repos y ramas
- Fase 0.7 cerrada en local: `main` avanzó por fast-forward hasta 0.7.31 y lleva la etiqueta anotada `v0.7`. GitHub sigue en 0.7.8: el push publica la demo de Netlify y se confirma aparte con el usuario.
- Rama de trabajo `pruebas/0.7-existencias`, worktree `personal\wt\bl-07` (node_modules es un junction al repo principal: desmontarlo antes de quitar el worktree). Worktree viejo `personal\wt\bash-pruebas`, sin tocar.
- La historia de la rama incluye commits 0.7.11 intermedios que versionaron órdenes de agentes con el nombre del origen (luego retiradas a `docs/ia/`, ignorada). El repo es privado; si se quiere limpiar antes del push, juntar esos commits es trabajo manual del usuario (rebase interactivo).

## Base de pruebas (proyecto propio del usuario)
- Aplicados además de lo anterior: 02b, 02c, 02d, 02e, 09d, 24-inventario, 24b, 25-terceros, 29-compras y 29b. Módulos activos: crm, productos, inventario (Existencias), terceros y compras.
- `--verificar` en OK. Simulación: 290 OK, 0 OMITIDO; la única FALLA posible es la 19.21 (y a veces la 23.23): pruebas de estrés de lotes de 500 filas que tardan 6-7,4 s con un umbral de 6 s y un corte real de 8 s. La interfaz envía lotes de 100, así que no afecta el uso; queda como aviso de latencia de la base de pruebas.
- Datos de los recorridos: cuenta del CRM «Prueba recorrido», bodega PRB1, entrada EN-00015 anulada, tercero «Proveedor de prueba SAS» (NIT 900123456), orden OC-00061 recibida en parte (RC-00029 y su entrada EN-00293).

## Qué trae la fase 0.7 (desde 0.7.11)
- Herramientas: nodo del Ryzen (`tools/nodo/`), excepción del canal de Codex solo para este proyecto.
- Del portal 2.x: interfaz común (diálogos con descarte, ficha inexistente, resumen en rejilla, zonas de clic, letra mínima, Reintentar), confirmación propia en lugar de `confirm()`, altas idempotentes, freno de la auditoría y resumen de seguridad v3, buscador sincronizado con la URL.
- Módulos: Existencias (con fecha de cierre del núcleo), Terceros y Compras con su puente a Existencias. Decisiones PP-DEC-29 a 81.

## Verificado
- Recorridos a 1280 y 375 px con testadmin: interfaz común, Existencias (entrada, publicar, saldo, kardex, anular), Cierre y Seguimiento, Terceros (alta con NIT y DV, duplicado), Compras (orden con IVA, emitir, recepción parcial que entra a Existencias, confirmación propia al borrar).
- Revisiones de Codex aplicadas en cada esquema y en las pantallas. CSP del build presente y sin violaciones en el ingreso (las pantallas internas en el build no se recorrieron: el origen 4190 no tiene sesión).

## Pendiente, en orden
1. Preguntar al usuario el push de `main` y la etiqueta `v0.7` a GitHub (publica la demo).
2. Confirmar con el asesor contable: PP-DEC-41 y 45 (reverso de entradas) y PP-DEC-74 (costo sin IVA) antes del primer documento real.
3. Puente de Terceros con el CRM (`25b`, `21e`, PP-DEC-56) y el bajo de Codex sobre `02d`/`02e` (contrastar firmas exentas con `to_regprocedure`).
4. Lote 2 del CRM y pendientes del lote 1 (`crm_buscar` sin `exportar_crm`, guarda del último administrador en Auth, regla de planeados en el servidor).
5. Portes: cotejo commit a commit de team-portal 9d1524b..9b4395c (el triage se hizo por entradas del CHANGELOG). Evaluar en team-portal las funciones definer nuevas de Bash y la corrección de la pila (02e, 24b).
6. Siguiente fase: Ventas (0.8) sobre el mismo método.

## Herramientas
- `bash tools/nodo/verificar-en-ryzen.sh [commit]`: typecheck, vitest, build, escáner y bash -n en unos 20 s.
- `bash tools/nodo/unidad.sh preparar|claude|esperar|traer <bloque> ...`: unidades de Claude en el Ryzen, separadas del SSH. Codex no corre en el Ryzen (sandbox): las revisiones van por `herramientas\pedir-codex.ps1 -Incrustar` desde el PC, con los contextos dentro del worktree y rutas relativas.
- Ensayo: `node --env-file=.env tools/instalar/ensayar.mjs --simular crm,productos,inventario,terceros,compras`.
- Órdenes, informes, diffs e hilos en `docs/ia/` (ignorado).
