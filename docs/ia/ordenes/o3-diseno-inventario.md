# Orden O3 — Diseño del módulo Existencias (`inventario`)

Eres el diseñador del módulo. Escribe UN archivo: `docs/modulos/inventario.md`. No escribas SQL ejecutable ni código. Español, sin emojis, directo.

## Lee antes
`AGENTS.md` (decisiones PP-DEC), `docs/modulos/productos.md` (es la plantilla: copia su estructura de secciones, «Cómo leer», «Reglas para agentes», tablas «Qué entra / Qué queda fuera», plan de archivos, pruebas, decisiones del usuario y riesgos), `docs/esquema.md`, `supabase/esquema/00b-contrato-tabla.sql`, `09b-numeracion.sql`, `09c-estados.sql`, `22-catalogo.sql` (sobre todo `productos_aplicar_linea` y `productos_puede_leer`), `src/lib/modulos.ts`, `tools/instalar/modulos.mjs` (`archivosDeModulo`), `supabase/pruebas/rls-simulacion.sql` (estructura de secciones) y `supabase/esquema/verificar.sql`. Del análisis: `docs/analisis/erp-crm-opensource/backlog.md` (BL-53, BL-55, BL-69a, BL-01b, BL-43, BL-57) y `comparativa.md` (D-9, D-11, D-15).

## Valores por defecto fijados por la directora (el usuario pidió avanzar sin preguntas; todos reversibles y se registran como PP-DEC)
- Libro de movimientos de solo inserción; anulación por reverso; ubicaciones virtuales proveedor, cliente y ajuste. Saldo materializado por producto, bodega y lote con bloqueo de fila; existencias negativas prohibidas por defecto, ajuste por instalación.
- Bodegas en lista (sin árbol; la puerta queda abierta).
- Seguimiento por producto: ninguno, lote o serie (`add column` con defecto `ninguno` sobre `productos`, en archivo nuevo, nunca editando 22). El lote lleva vencimiento opcional.
- Costo promedio ponderado por producto (global, no por bodega), visible solo con un permiso propio (`ver_costos`), siguiendo la idea del portal de ocultar importes a quien no ve el valor (BL-43): el costo no sale por la API a quien no lo tiene (vista o función, no solo la pantalla).
- Documentos: entrada, salida, traslado y ajuste por conteo, con numeración `con_huecos` (09b) y máquina de estados (09c: borrador → publicado → anulado por reverso). El movimiento nace al publicar. Líneas con `productos_aplicar_linea`.
- Mínimo y máximo por producto y bodega con aviso en la lista de saldos; sin trabajo programado.
- Fecha de bloqueo en el núcleo (BL-69a) como archivo `09d-bloqueo.sql`: no se publica ni anula un movimiento con fecha anterior; sin paso libre para el administrador (D-9).
- Archivos: `09d-bloqueo.sql`, `24-inventario.sql` (y si hace falta tocar productos, `22b-…sql`). Slug `inventario`, nombre visible «Existencias». Permisos: `app_inventario`, `edit_inventario`, `publicar_inventario`, `ver_costos`.
- Puente con Compras (BL-01b): solo se deja descrito el contrato (función que Compras llamará para crear una entrada al recibir); se implementa en la fase de Compras.

## Qué debe traer el documento
Modelo de datos tabla por tabla (columnas, checks, índices, contrato `contrato_aplicar` o motivo de exención), permisos y RLS tabla por tabla, funciones (cuáles security definer y por qué; mínimo posible), concurrencia (bloqueo de saldo, orden de bloqueo para evitar interbloqueos en traslados), cálculo del costo promedio (fórmula, redondeo, salida al costo promedio vigente, reverso), pantallas (saldos, kardex por producto, documentos, bodegas, lotes, importación de saldos iniciales, exportación), sección nueva de `rls-simulacion.sql` con casos concretos (incluidos negativos con cuenta de solo miembro), comprobaciones nuevas de `verificar.sql`, plan de archivos por paso, decisiones de negocio pendientes para el usuario con la opción recomendada, y riesgos.

Comitea tú mismo el archivo al terminar con el mensaje `bl/diseno-inv: diseño de Existencias` (por encargo expreso de la directora). Sin push. Informe final de 300 palabras como máximo: resumen, decisiones que tomaste fuera de la lista de arriba y dudas abiertas.
