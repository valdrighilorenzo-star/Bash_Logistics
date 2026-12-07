# Módulo Existencias (`inventario`, fase 0.7): diseño

Documento que siguen los implementadores del módulo `inventario`, nombre visible «Existencias». No es SQL ejecutable ni código: fija el modelo, los permisos, las funciones, la concurrencia, el costo, las pantallas, las pruebas y el plan de archivos. Redactado el 2026-12-07 sobre la rama `bl/diseno-inv` (último paso 0.7.11, b78ee20), con `docs/modulos/productos.md` como plantilla y los valores por defecto que fijó la directora (sección 1.3). Lo que es del usuario está en la sección 10.

El slug es `inventario` y el nombre en pantalla «Existencias»: desde 0.7.9 el módulo `productos` se llama «Inventario» en pantalla. En el código, en el SQL y en este documento, «inventario» es siempre el slug de este módulo.

## Cómo leer

| Si eres… | Lee |
|---|---|
| Quien escribe `09d-bloqueo.sql` | 1, 2.1, 3.3, 4.1, 8.1 (sección 20) y 8.2 (comprobación 27) |
| Quien escribe `24-inventario.sql` | 1, 2, 3, 4, 5, 6 y 9 |
| Quien escribe las pantallas | 1, 3 (permisos), 4 (firmas), 6.1 (fórmula) y 7 |
| Quien escribe las pruebas | 6 y 8 |
| Quien revisa | 1, 5, 6, 9, 10 y 11 |
| El usuario | 1 y 10 |

## Reglas para agentes

- Dos archivos de esquema: `supabase/esquema/09d-bloqueo.sql` (núcleo, lo aplica `aplicar.mjs` sin `--archivo`) y `supabase/esquema/24-inventario.sql` (módulo, lo aplica `modulos.mjs --activar inventario`). Los dos idempotentes, con bloque 0 de requisitos y bloque final de verificación que aborta, como `22-catalogo.sql`.
- No hay `22b`: la columna `seguimiento` de `productos` la añade `24-inventario.sql` (2.11). Motivo: `archivosDeModulo` de `tools/instalar/modulos.mjs` elige los archivos por el número del `sql` del módulo, así que un `22b` solo se aplica al activar `productos`; una instalación con Productos ya activo que activara Existencias quedaría sin la columna.
- «Aplicado» significa lo mismo que en `productos.md`: registrado en `esquema_aplicado` con su sha256. Antes, el archivo se itera con `tools/instalar/ensayar.mjs --simular` hasta que las secciones 20 y 21 de la simulación salgan enteras en OK. Después no se edita: un cambio va en `09e-…` o en `24b-…` (PP-DEC-02).
- Toda tabla nueva aplica el contrato (`contrato_aplicar`) salvo las exentas de 2.10; todo importe va como par (`public.importe` y `<col>_moneda public.codigo_moneda`) con su check de pareja. Ninguna columna `numeric` lleva un nombre que empiece por una palabra de `NOMBRE_DINERO` (`contrato-tabla.test.ts`): la cantidad en existencia se llama `cantidad`, nunca `saldo`.
- Ninguna función `security definer` fuera de las tres de 4.1. Cada función lleva `set search_path = public, pg_temp`, `revoke … from public, anon` y su grant explícito. Las definer comprueban a mano lo que la RLS no les aplica: sesión, módulo activo, permiso y `mfa_ok()`.
- El costo no sale por la API a quien no tiene `ver_costos`: vive en tablas propias con su RLS (3.2), no en columnas que la pantalla oculta.
- Las pantallas no llevan leyendas explicativas ni emojis; las acciones son botones; todo `<input>` lleva `autoComplete="off"` y los `placeholder` son ejemplos inventados y neutros.
- Las decisiones de la sección 10 se implementan con la opción recomendada mientras el usuario no diga otra cosa, y se anotan como PP-DEC al cerrar el paso. Las marcadas «antes del primer documento real» cambian cómo se valora la historia: se confirman con el asesor contable antes de que un cliente publique.

## 1. En resumen y alcance

> **En resumen.** Existencias por producto, bodega y lote, movidas solo por documentos. Cuatro documentos (entrada, salida, traslado y ajuste por conteo) nacen en borrador, con número de una serie con huecos al publicarse y la máquina de estados del núcleo (borrador, publicado, anulado). Publicar escribe un libro de movimientos de solo inserción entre ubicaciones (bodegas internas y tres virtuales: proveedor, cliente y ajuste) y actualiza en la misma transacción el saldo materializado y el costo promedio ponderado del producto, con bloqueo de fila por producto en orden fijo. Anular escribe el reverso; nada se borra ni se edita. Existencias negativas prohibidas salvo ajuste de la instalación. El costo solo lo ven quienes tienen `ver_costos`. Una fecha de bloqueo del núcleo impide publicar o anular con fecha cerrada, también al administrador.

### 1.1 Qué entra

| Pieza | Qué es |
|---|---|
| Bodegas | Lista plana de bodegas internas con código y nombre; tres ubicaciones virtuales del sistema (proveedor, cliente, ajuste) |
| Documentos | Entrada (proveedor → bodega), salida (bodega → cliente), traslado (bodega → bodega) y ajuste por conteo (diferencia contra ajuste), con borrador, publicación y anulación por reverso |
| Líneas | Con `productos_aplicar_linea`: producto, unidad, factor y cantidad base congelados; lote o serie según el producto |
| Libro de movimientos | Una fila por cantidad que se mueve de una ubicación a otra; solo inserción; el reverso apunta al movimiento que revierte |
| Saldo | Cantidad por producto, bodega y lote, materializada y actualizada con bloqueo |
| Costo promedio | Ponderado, por producto y global (no por bodega), con su valor total; visible con `ver_costos` |
| Lotes y series | Seguimiento por producto (ninguno, lote, serie); el lote lleva vencimiento opcional; la serie es un lote de cantidad 1 |
| Mínimo y máximo | Por producto y bodega, con aviso en la lista de saldos |
| Kardex | Movimientos de un producto con saldo acumulado y, con `ver_costos`, costo y valor |
| Saldos iniciales | Importación CSV que crea ajustes por conteo en borrador |
| Exportación | Saldos y kardex a CSV |
| Fecha de bloqueo | Núcleo (`09d-bloqueo.sql`): fecha global y de impuestos, sin paso libre del administrador |

### 1.2 Qué queda fuera y por qué

| Fuera | Por qué | Cómo queda la puerta abierta |
|---|---|---|
| Bodegas en árbol | Valor fijado: lista | `padre_id uuid` nulo con llave a la misma tabla, añadido en un `24b` cuando un cliente lo pida; los saldos son por bodega hoja y no cambian |
| Ubicaciones dentro de la bodega (estante, pasillo) | Ningún cliente lo pidió | Serían bodegas hijas cuando exista el árbol |
| Existencias proyectadas y reposición automática (BL-55) | Necesitan pedidos de compra y de venta, y el trabajo programado de BL-38 | La lista de saldos ya marca bajo mínimo; la proyección será una vista sobre saldos más pedidos abiertos |
| Costo por bodega, FIFO o por lote, reproceso hacia atrás | Valor fijado: promedio global (D-11 opción a) | `inventario_costos` tiene clave `producto_id`; un costo por bodega añade `bodega_id` a la clave en un `24b` y migra |
| Valoración a una fecha pasada | El promedio se calcula en orden de registro; reconstruirlo a una fecha es otro cálculo | Cada movimiento guarda valor, cantidad y costo después (2.7): el valor a una fecha es el último `valor_despues` de cada producto antes de esa fecha, en una función futura |
| Puente con Compras (BL-01b) | Se implementa con Compras | Contrato en 4.8 y columnas `origen`, `origen_id` en el documento |
| Reservas, pedidos, producción, kits | Son de Ventas y de una fase de producción | Ubicación virtual `produccion` añadible como fila del sistema |
| Recepción con rechazados y tolerancias (BL-58) | Es de Compras | La entrada del puente recibe solo lo aceptado |
| Aprobación por monto de un ajuste (BL-57) | BL-57 nace para las órdenes de compra | Un estado `por_aprobar` y su transición se añaden al catálogo de 09c sin tocar tablas |
| Visibilidad por bodega (D-12) | Recomendación de no hacerlo hasta que un cliente con sedes lo pida | Una política restrictiva por bodega sobre saldos, documentos y movimientos |
| Rol exento de la fecha de bloqueo (BL-69a) | Nadie lo pidió y D-9 b lo desaconseja para el administrador | Decisión 10.8; un permiso explícito como `crm_perm_explicito` |
| `inventariable` en el producto | `tipo = 'bien'` ya lo dice: un servicio no mueve existencias | Columna booleana con defecto verdadero si aparece un bien que no se cuenta |
| Multimoneda | Una moneda por instalación (PP-DEC-24, D-15 a) | El costo ya es un par |
| Códigos de barras y lectores | No están en el alcance | Los selectores usan `productos_buscar`, que ya pone primero el código exacto |
| Seguimiento en el importador y exportador de Productos | Es otro módulo | Columna «Seguimiento» en la plantilla de Productos cuando se pida |

### 1.3 Valores por defecto de la directora

El usuario pidió avanzar sin preguntas; todos son reversibles y se registran como PP-DEC al implementarse:

1. Libro de solo inserción; anulación por reverso; ubicaciones virtuales proveedor, cliente y ajuste.
2. Saldo materializado por producto, bodega y lote con bloqueo de fila; existencias negativas prohibidas por defecto, con ajuste por instalación.
3. Bodegas en lista, sin árbol.
4. Seguimiento por producto (`ninguno`, `lote`, `serie`) con defecto `ninguno`; el lote lleva vencimiento opcional.
5. Costo promedio ponderado por producto, global, visible solo con `ver_costos`, cerrado en la API (BL-43).
6. Documentos entrada, salida, traslado y ajuste por conteo, numeración `con_huecos` y máquina de estados (borrador → publicado → anulado por reverso). El movimiento nace al publicar. Líneas con `productos_aplicar_linea`.
7. Mínimo y máximo por producto y bodega con aviso en la lista de saldos; sin trabajo programado.
8. Fecha de bloqueo en el núcleo (`09d-bloqueo.sql`): no se publica ni anula con fecha cerrada; sin paso libre del administrador (D-9).
9. Slug `inventario`, nombre «Existencias»; permisos `app_inventario`, `edit_inventario`, `publicar_inventario`, `ver_costos`.
10. Puente con Compras: solo el contrato.

### 1.4 Decisiones técnicas que fija este diseño

Se registran como PP-DEC al implementarse; no son del usuario. Las de negocio que tomé con una recomendación están en la sección 10.

1. Un movimiento va de una ubicación a otra (`desde_id`, `hacia_id`), como en Odoo: un traslado es una sola fila y el saldo de cada lado se deriva. Las ubicaciones virtuales son filas del sistema de `inventario_bodegas` con `tipo` distinto de `interna`, para que las dos columnas sean llaves simples.
2. El costo vive en tablas aparte (`inventario_costos`, `inventario_movimientos_valor`, `inventario_lineas_costos`) con RLS `ver_costos`, no en columnas ocultas: `select *` sigue funcionando para quien no las ve y ninguna vista o función puede filtrarlas por descuido.
3. El orden del costo es el orden de registro (el `id` del movimiento), no la fecha del documento: no hay reproceso (D-11). Un documento con fecha anterior a otros ya publicados se valora con el promedio vigente al publicarse.
4. Bloqueo por producto: publicar y anular bloquean primero la fila de `inventario_costos` de cada producto, en orden de `producto_id`. Eso serializa todo lo que mueve un mismo producto y evita interbloqueos (sección 5).
5. El lote lo escribe la línea como texto (`lote_codigo`) y lo resuelve la publicación: crea el lote en una entrada, lo exige existente en una salida. La API no inserta lotes.
6. El ajuste por conteo guarda el saldo que vio quien contó (`cantidad_sistema`) y la publicación falla si cambió (BL-54); el movimiento es la diferencia contra el saldo al publicar.
7. La fecha de bloqueo es un historial de solo inserción (`bloqueos`): la vigente es la última fila de su ámbito. Así queda quién la movió, cuándo y por qué, sin auditoría aparte.
8. Una sola función interna, `inventario_aplicar`, hace el trabajo de publicar y anular; las dos de la API son envoltorios que comprueban permisos. El puente de Compras usará la misma función interna.
9. Las tablas de Existencias con llave a `productos(id)` que no son líneas (lotes, movimientos, saldos, costos, niveles) quedan como excepción nombrada de la comprobación 24 (2.12).
10. Un producto con existencias distintas de cero no se archiva, y su `tipo` y su `seguimiento` no cambian una vez que tiene movimientos (2.11).
11. Fecha del documento: no futura (en la zona de la instalación) y posterior a la fecha de bloqueo, comprobadas al publicar.

## 2. Modelo de datos

Todas las tablas de Existencias viven en `public`, con RLS, la política restrictiva `modulo_inventario` (`aplicar_politica_modulo`) y `exigir_mfa` (`aplicar_exigir_mfa()` al final del archivo). Se crean en este orden por sus llaves: bodegas, lotes, documentos, líneas, costos de líneas, movimientos, valor de movimientos, saldos, costos y niveles. El bloque 0 de `24-inventario.sql` exige `22-catalogo.sql` (`productos_aplicar_linea`), `09b`, `09c`, `09d` y `server_version_num >= 150000` (por `nulls not distinct`).

### 2.1 `bloqueos` (núcleo, `09d-bloqueo.sql`)

Historial de la fecha de bloqueo. Es núcleo: no lleva contrato (`docs/esquema.md`) ni política de módulo.

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `id` | `bigint generated always as identity` | PK | Orden de registro: la vigente es la de mayor `id` de su ámbito |
| `ambito` | `text not null` | check `ambito in ('global', 'impuestos')` | BL-69a: global para todo, impuestos para Facturación (0.9) |
| `fecha` | `date not null` | check en el trigger: no posterior a hoy en la zona de la instalación | Último día cerrado: se rechaza todo con fecha igual o anterior |
| `motivo` | `text not null` | check `char_length(btrim(motivo)) between 3 and 300` | Quien cierra o reabre dice por qué |
| `autor_id` | `uuid` | | `auth.uid()`, lo pone el trigger |
| `created_at` | `timestamptz not null default now()` | | Lo pone el trigger |

- Trigger `bloqueos_sellar` (BEFORE INSERT, invoker): pone `autor_id` y `created_at`, ignora lo que mande el cliente y rechaza una fecha futura (pista `bloqueo_futuro`, 23514).
- Índice `bloqueos_ambito_idx` sobre `(ambito, id desc)`.
- Sin `update` ni `delete` para nadie de la API ni para la service role; tampoco `truncate`. Mover la fecha es insertar otra fila. Reabrir (una fecha anterior a la vigente) se admite y queda registrado (decisión 10.7).
- Sin semilla: sin filas no hay bloqueo.
- Funciones en 4.1 y 4.7: `bloqueo_fecha(ambito)` y `bloqueo_exigir(fecha, ambito)`.

### 2.2 `inventario_bodegas`

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `id` | `uuid` | PK, `gen_random_uuid()` | Lo que referencian documentos, movimientos, saldos y niveles |
| `codigo` | `text not null` | único; check `codigo ~ '^[A-Z0-9][A-Z0-9_-]{0,19}$'`; inmutable (sin grant de `update`) | Corto para el CSV y la importación («PRINCIPAL», «B2») |
| `nombre` | `text not null` | check 1 a 80 caracteres | Editable |
| `tipo` | `text not null default 'interna'` | check `tipo in ('interna', 'proveedor', 'cliente', 'ajuste')`; sin grant para la API | Solo las internas tienen saldo |
| `sistema` | `boolean not null default false` | sin grant para la API | Las tres virtuales: no se editan, no se archivan, no se borran |
| contrato | | `contrato_aplicar('public.inventario_bodegas')` | `archivado_en`: una bodega archivada no se ofrece y no admite publicar |

- Índice único `inventario_bodegas_nombre_unico` sobre `lower(btrim(nombre))` entre las no archivadas.
- Trigger `inventario_bodegas_validar` (BEFORE INSERT OR UPDATE OR DELETE, invoker): normaliza `codigo` (mayúsculas, sin espacios); rechaza cualquier cambio o borrado de una fila `sistema` (pista `inventario_bodega_sistema`, 23514); rechaza archivar una interna con alguna fila de `inventario_saldos` distinta de cero (pista `inventario_bodega_con_existencias`).
- Semilla (`on conflict (codigo) do nothing`, `creado_via 'sistema'`): `PROVEEDOR` Proveedores (proveedor, sistema), `CLIENTE` Clientes (cliente, sistema), `AJUSTE` Ajustes de inventario (ajuste, sistema) y `PRINCIPAL` Bodega principal (interna, no sistema: se renombra o se archiva). Tras la semilla, el archivo comprueba que las tres virtuales existen con su tipo y `sistema` y aborta si no.

### 2.3 `inventario_lotes`

Un lote o una serie de un producto. Lo crea la publicación de una entrada o de un ajuste positivo (4.5).

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `id` | `uuid` | PK | |
| `producto_id` | `uuid not null` | FK a `productos(id) on delete restrict` | |
| `codigo` | `text not null` | check `codigo ~ '^[A-Z0-9][A-Z0-9._/-]{0,39}$'`; único `(producto_id, codigo)` | Normalizado como el código de producto (mayúsculas, sin espacios). Una serie es un lote de cantidad 1 |
| `vencimiento` | `date` | | Opcional; editable (corrige un error de digitación) |
| contrato | | `contrato_aplicar('public.inventario_lotes', array['archivado_en'])` | Un lote no se archiva: se agota |

- Índice `inventario_lotes_vencimiento_idx` sobre `(vencimiento) where vencimiento is not null` para «por vencer».
- Grants: `select` y `update (vencimiento)` a `authenticated`; sin `insert` ni `delete`.

### 2.4 `inventario_documentos`

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `id` | `uuid` | PK | Lo que pide `estados_registrar` |
| `tipo` | `text not null` | check `tipo in ('entrada', 'salida', 'traslado', 'conteo')`; inmutable (sin grant de `update`) | `conteo` es «Ajuste por conteo» en pantalla |
| `estado` | `text not null default 'borrador'` | máquina de 09c, entidad `inventario_documento` | |
| `numero` | `text` | único; nulo en borrador | Lo pone la publicación con `series_siguiente('inventario_<tipo>', fecha)` |
| `fecha` | `date not null` | por defecto hoy en la zona de la instalación (`zona_instalacion()`) | Fecha del movimiento; la comprueba la publicación (1.4.11) |
| `bodega_id` | `uuid not null` | FK a `inventario_bodegas(id) on delete restrict` | Destino de la entrada; origen de la salida y del traslado; la contada en el conteo |
| `bodega_destino_id` | `uuid` | FK igual; check `(tipo = 'traslado') = (bodega_destino_id is not null)` y `bodega_destino_id is distinct from bodega_id` | Solo el traslado |
| `referencia` | `text` | check hasta 80 caracteres | Número de remisión o factura del tercero |
| `notas` | `text` | check hasta 2000 caracteres | |
| `origen` | `text not null default 'manual'` | check `origen in ('manual', 'compras', 'ventas')`; sin grant | El puente (4.8) |
| `origen_id` | `uuid` | índice único `(origen, origen_id) where origen_id is not null`; sin grant | Idempotencia del puente |
| `publicado_en`, `publicado_por` | `timestamptz`, `uuid` | sin grant | Los pone la publicación |
| `anulado_en`, `anulado_por`, `anulacion_motivo` | `timestamptz`, `uuid`, `text` | motivo de 3 a 300 caracteres; sin grant | Los pone la anulación |
| contrato | | `contrato_aplicar('public.inventario_documentos', array['archivado_en'])` | Un documento no se archiva: se borra en borrador o se anula |

- `select public.estados_registrar('inventario_documento', 'public.inventario_documentos');` y el catálogo de estados: `borrador` (Borrador, categoría `borrador`, inicial), `publicado` (Publicado, `hecho`), `anulado` (Anulado, `anulado`); transiciones `borrador → publicado` y `publicado → anulado`, ambas con `publicar_inventario`. Se siembran con `on conflict do nothing` y el archivo comprueba después que son exactamente esas.
- Trigger `inventario_documentos_validar` (BEFORE INSERT OR UPDATE, invoker, anterior a `zy_` y `zz_`): bodegas existentes, internas y activas al crear o cambiar (pistas `inventario_bodega_virtual`, `inventario_bodega_archivada`); `fecha` nula toma hoy de la instalación.
- Grants por columna: `insert (tipo, fecha, bodega_id, bodega_destino_id, referencia, notas, creado_via)` y `update (fecha, bodega_id, bodega_destino_id, referencia, notas)`. Sin `update (estado)`: ni siquiera quien tiene `publicar_inventario` puede llamar `aplicar_transicion` por su cuenta y dejar un documento publicado sin movimientos; solo `inventario_publicar` cambia el estado (4.4).
- Índices: `(estado, fecha desc)`, `(tipo, fecha desc)`, `bodega_id`, `bodega_destino_id`.
- Series (`on conflict do nothing`, modo `con_huecos`, reinicio `nunca`, relleno 5): `inventario_entrada` `EN-`, `inventario_salida` `SA-`, `inventario_traslado` `TR-`, `inventario_conteo` `AJ-`. El archivo comprueba modo y reinicio y aborta si no coinciden (`docs/esquema.md`, «Numeración»).

### 2.5 `inventario_lineas`

Se crea con `id`, `documento_id` y sus columnas propias, y luego `select public.productos_aplicar_linea('public.inventario_lineas', 'inventario', false);` añade producto, copias, unidad, factor, cantidad y `cantidad_base` (contrato de `docs/esquema.md`, «Unidad y factor en las líneas»). Sin impuesto: un movimiento de bodega no liquida impuestos.

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `id` | `uuid` | PK | |
| `documento_id` | `uuid not null` | FK a `inventario_documentos(id) on delete cascade` | Borrar un borrador borra sus líneas; un publicado no se borra (guarda de 09c) |
| `orden` | `int not null default 0` | | Orden en el documento y en la publicación |
| `lote_codigo` | `text` | check igual que `inventario_lotes.codigo` | Normalizado por el trigger |
| `lote_vencimiento` | `date` | | Solo en entradas y conteos con lote |
| `cantidad_sistema` | `numeric(18,6)` | | Solo conteo: saldo en unidad base que vio quien contó; lo escribe el trigger |
| las de `productos_aplicar_linea` | | | `producto_id`, `producto_codigo`, `producto_nombre`, `unidad`, `factor`, `cantidad`, `cantidad_base` |
| contrato | | `contrato_aplicar('public.inventario_lineas', array['archivado_en'])` | Una línea se quita, no se archiva |

- Índice `inventario_lineas_documento_idx` sobre `(documento_id, orden)`; `inventario_lineas_producto_idx` lo pone `productos_aplicar_linea`.
- Trigger `validar_inventario_linea` (función `inventario_linea_validar`, BEFORE INSERT OR UPDATE OR DELETE, invoker). Su nombre empieza por `v` para dispararse después de `productos_linea_preparar` (ve la unidad, el factor y la cantidad base ya resueltos) y antes de `zz_contrato_sellar`:
  1. Lee el documento con `select estado, tipo, bodega_id … for share` (quien escribe una línea tiene la política de `update` del documento en borrador, así que el `for share` pasa): si no está en borrador, 42501 (pista `inventario_no_borrador`). El `for share` choca con el `for update` de la publicación (sección 5).
  2. En el borrado, termina ahí.
  3. Producto de tipo `bien` (pista `inventario_servicio`).
  4. `cantidad > 0`, salvo en `conteo`, donde `cantidad >= 0` (pista `inventario_cantidad`).
  5. Decimales: `cantidad = round(cantidad, decimales)` de la unidad de la línea en `productos_unidades` (pista `inventario_decimales`; es lo que `productos.md` dejó para Inventario).
  6. Lote según `productos.seguimiento`: `ninguno` exige `lote_codigo` nulo (pista `inventario_sin_seguimiento`); `lote` y `serie` lo exigen (pista `inventario_lote_requerido`); `serie` exige `cantidad_base = 1` (pista `inventario_serie_unitaria`). Normaliza `lote_codigo`. `lote_vencimiento` solo en `entrada` y `conteo` (pista `inventario_vencimiento`).
  7. En `conteo`, en toda alta y todo cambio, `cantidad_sistema` = cantidad del saldo de (producto, bodega del documento, lote del código) o 0 si no hay fila; lo que mande el cliente se ignora. «Actualizar saldos del conteo» en la pantalla es un `update` de `cantidad_sistema` de las líneas del documento.
- La publicación vuelve a comprobar 3 y 6: un producto puede haber cambiado de seguimiento mientras el borrador esperaba (la guarda de 2.11 solo lo impide con movimientos).
- Grants por columna: `insert (documento_id, orden, producto_id, unidad, cantidad, lote_codigo, lote_vencimiento, creado_via)`, `update (orden, producto_id, unidad, cantidad, lote_codigo, lote_vencimiento, cantidad_sistema)`, `select` y `delete`.

### 2.6 `inventario_lineas_costos`

Costo que se escribe en una línea de entrada o de conteo. Tabla aparte para que la RLS `ver_costos` la cierre entera.

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `linea_id` | `uuid` | PK; FK a `inventario_lineas(id) on delete cascade` | Una por línea |
| `costo_unitario` | `public.importe not null` | check `costo_unitario >= 0` | Por **unidad de la línea** (lo que dice la remisión: «caja a 120 000») |
| `costo_unitario_moneda` | `public.codigo_moneda not null` | check de pareja | La pone el trigger con `moneda_base`; otra moneda falla (pista `inventario_moneda`) |
| contrato | | `contrato_aplicar('public.inventario_lineas_costos', array['archivado_en'])` | |

- Trigger `inventario_linea_costo_validar` (BEFORE INSERT OR UPDATE OR DELETE, invoker): la línea es de un documento en borrador de tipo `entrada` o `conteo` (pista `inventario_costo_tipo`), con el mismo `for share` del documento.

### 2.7 `inventario_movimientos` (exenta del contrato)

El libro. Solo inserción.

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `id` | `bigint generated always as identity` | PK | Orden de registro: el del kardex y el del costo (1.4.3) |
| `documento_id` | `uuid not null` | FK a `inventario_documentos(id) on delete restrict` | |
| `linea_id` | `uuid not null` | FK a `inventario_lineas(id) on delete restrict` | Todo movimiento nace de una línea: por eso la guarda de unidad base de `productos_preparar` (que mira `inventario_lineas`) lo cubre |
| `producto_id` | `uuid not null` | FK a `productos(id) on delete restrict` | |
| `lote_id` | `uuid` | FK a `inventario_lotes(id) on delete restrict` | |
| `desde_id`, `hacia_id` | `uuid not null` | FK a `inventario_bodegas(id) on delete restrict`; check `desde_id <> hacia_id` | |
| `cantidad` | `numeric(18,6) not null` | check `cantidad > 0` | Siempre en unidad base y positiva: el sentido lo dan desde y hacia |
| `fecha` | `date not null` | | La del documento; el reverso lleva la del documento original (decisión 10.5) |
| `revierte_id` | `bigint` | FK a `inventario_movimientos(id) on delete restrict`; índice único parcial `where revierte_id is not null` | Un movimiento se revierte una sola vez |
| `autor_id` | `uuid` | | Quien publicó o anuló |
| `created_at` | `timestamptz not null default now()` | | |

- Índices: `(producto_id, id)` (kardex), `(desde_id, producto_id)`, `(hacia_id, producto_id)`, `documento_id`, `lote_id`, `(fecha)`.
- Trigger `inventario_libro_inmutable` (BEFORE UPDATE OR DELETE, invoker): siempre falla (pista `inventario_libro_inmutable`, 42501), también para el dueño y la service role. Corregir es anular.
- Grants: `select` a `authenticated` y `service_role`; nada más. Sin `truncate` para nadie de la API.

### 2.8 `inventario_movimientos_valor` (exenta del contrato)

El costo de cada movimiento y el estado del producto después. Solo inserción, mismo trigger inmutable.

| Columna | Tipo | Restricción |
|---|---|---|
| `movimiento_id` | `bigint` | PK; FK a `inventario_movimientos(id) on delete restrict` |
| `costo_unitario`, `costo_unitario_moneda` | `public.importe`, `public.codigo_moneda` | par; por unidad base; nulo solo en una salida sin costo conocido (6.3) |
| `valor`, `valor_moneda` | `public.importe not null`, `public.codigo_moneda not null` | par; efecto con signo sobre el valor del producto: positivo entra, negativo sale, 0 en traslado |
| `cantidad_despues` | `numeric(18,6) not null` | cantidad global del producto (bodegas internas) después |
| `valor_despues`, `valor_despues_moneda` | `public.importe not null`, `public.codigo_moneda not null` | par |
| `costo_promedio_despues`, `costo_promedio_despues_moneda` | `public.importe`, `public.codigo_moneda` | par; nulo si el producto nunca tuvo una entrada valorada |

### 2.9 `inventario_saldos` y `inventario_costos` (exentas del contrato)

`inventario_saldos`: cantidad por producto, bodega interna y lote.

| Columna | Tipo | Restricción |
|---|---|---|
| `id` | `bigint generated always as identity` | PK |
| `producto_id` | `uuid not null` | FK a `productos(id) on delete restrict` |
| `bodega_id` | `uuid not null` | FK a `inventario_bodegas(id) on delete restrict` |
| `lote_id` | `uuid` | FK a `inventario_lotes(id) on delete restrict` |
| `cantidad` | `numeric(18,6) not null default 0` | sin check de signo: las negativas las decide la publicación (6.4) |
| `updated_at` | `timestamptz not null default now()` | |

- Único `inventario_saldos_clave` sobre `(producto_id, bodega_id, lote_id) nulls not distinct`. Índices `(bodega_id, producto_id)` y `lote_id`.
- Las filas en 0 se conservan; las listas filtran `cantidad <> 0` por defecto.

`inventario_costos`: el estado del costo de cada producto que se ha movido.

| Columna | Tipo | Restricción |
|---|---|---|
| `producto_id` | `uuid` | PK; FK a `productos(id) on delete restrict` |
| `cantidad` | `numeric(18,6) not null default 0` | suma de los saldos internos del producto, bajo el mismo bloqueo |
| `valor`, `valor_moneda` | `public.importe not null default 0`, `public.codigo_moneda not null` | par |
| `costo_promedio`, `costo_promedio_moneda` | `public.importe`, `public.codigo_moneda` | par; check `costo_promedio is null or costo_promedio >= 0` |
| `updated_at` | `timestamptz not null default now()` | |

- Las dos solo las escribe `inventario_aplicar` (4.5). Grants: `select` a `authenticated` y `service_role`.

### 2.10 `inventario_niveles`

| Columna | Tipo | Restricción |
|---|---|---|
| `producto_id` | `uuid not null` | FK a `productos(id) on delete restrict` |
| `bodega_id` | `uuid not null` | FK a `inventario_bodegas(id) on delete restrict` |
| `minimo`, `maximo` | `numeric(18,6)` | `>= 0`; check `maximo is null or minimo is null or maximo >= minimo`; check `minimo is not null or maximo is not null` |
| contrato | | `contrato_aplicar('public.inventario_niveles', array['archivado_en'])` |

- PK `(producto_id, bodega_id)`. En unidad base. La bodega tiene que ser interna (trigger `inventario_niveles_validar`, pista `inventario_bodega_virtual`).
- Exentas y parciales para `contrato-tabla.test.ts`: `EXENTAS` suma `inventario_movimientos` y `inventario_movimientos_valor` («libro de solo inserción: solo lo escribe inventario_aplicar, con autor_id y created_at propios»), `inventario_saldos` e `inventario_costos` («estado derivado del libro: solo lo escribe inventario_aplicar»). `PARCIALES` suma `archivado_en` de documentos, líneas, costos de líneas, lotes y niveles, con su motivo.

### 2.11 Cambios sobre `productos`

`24-inventario.sql` hace, como dueño:

- `alter table public.productos add column if not exists seguimiento text not null default 'ninguno'` con check `productos_seguimiento_check` `seguimiento in ('ninguno', 'lote', 'serie')`. Un `add column` con defecto constante no reescribe la tabla. La escriben las políticas de Productos (`edit_productos`); `productos_buscar` la devuelve sin recrearse porque devuelve la fila compuesta.
- Trigger `productos_validar_inventario` en `productos` (BEFORE UPDATE, **definer**, nombre posterior a `productos_preparar` para que el permiso de Productos se compruebe antes y anterior a `zz_`):
  - rechaza cambiar `seguimiento` o `tipo` si el producto tiene filas en `inventario_movimientos` (pistas `inventario_seguimiento_fijo`, `inventario_tipo_fijo`);
  - rechaza archivar (`archivado_en` de nulo a no nulo) si alguna fila de `inventario_saldos` del producto es distinta de cero (pista `inventario_con_existencias`).
  - Es definer porque quien edita un producto puede no tener `app_inventario` y con su RLS no vería los movimientos: la guarda pasaría sin ver nada (el mismo motivo del paso 4 de `productos_preparar`).
- La comprobación del historial: `productos_registrar_cambio` debe registrar `seguimiento` como cualquier columna. Se confirma en el paso 2 (caso 21.18).

### 2.12 Excepción en la comprobación 24

La comprobación 24 de `verificar.sql` y `esquema.test.ts` exigen que toda tabla con llave a `productos(id)` sea una línea registrada. `inventario_lotes`, `inventario_movimientos`, `inventario_saldos`, `inventario_costos` e `inventario_niveles` no lo son: no cuentan en una unidad elegida y no deben copiar nombre ni rechazar un producto archivado (un reverso de un producto archivado tiene que poder escribirse). Se añaden a una lista cerrada `NO_LINEAS` con motivo, en `verificar.sql` y en `esquema.test.ts`: «guarda la cantidad en unidad base y nace de una línea registrada (inventario_lineas) o de la publicación». La guarda de unidad base sigue cubierta: todo movimiento tiene `linea_id`.

## 3. Permisos y RLS

### 3.1 Registro

| Clave | Etiqueta | Qué da |
|---|---|---|
| `app_inventario` | Ver Existencias | Ver el módulo, saldos, documentos, líneas, movimientos (cantidades), bodegas, lotes y niveles; leer el catálogo de productos (`productos_puede_leer()` ya incluye `inventario`); exportar saldos y kardex sin costos |
| `edit_inventario` | Crear y editar documentos de existencias | Crear, editar y borrar borradores y sus líneas; bodegas; niveles; vencimiento de lotes; importar saldos iniciales |
| `publicar_inventario` | Publicar y anular documentos de existencias | Publicar y anular |
| `ver_costos` | Ver costos | Leer costo promedio, valor de existencias y valor de movimientos; escribir el costo de una línea de entrada o de conteo. Nombre genérico: Compras y Ventas lo reutilizarán |

- Ninguno es solo-admin. Un administrador los tiene por `has_perm`; D-9 no aplica a ver costos. Sí aplica a la fecha de bloqueo (3.3).
- Exportar no es un permiso aparte, por el mismo motivo que en Productos: quien lee lo recorre por la API.
- `edit_inventario` y `publicar_inventario` separados: quien cuenta o recibe no tiene por qué publicar. Un rol que tenga los dos puede publicar lo que él mismo hizo (sin segundo firmante; BL-57 queda fuera, 1.2).
- Los cuatro van también en `src/types.ts` (catálogo del shell).

Entrada que reemplaza a `planeado('inventario', 'Existencias', ['productos'], ['compras', 'ventas'])` en `src/lib/modulos.ts`:

```ts
{
  slug: 'inventario',
  nombre: 'Existencias',
  icono: 'inventario',
  ruta: '/inventario',
  estado: 'disponible',
  permisos: [
    { clave: 'app_inventario', etiqueta: 'Ver Existencias' },
    { clave: 'edit_inventario', etiqueta: 'Crear y editar documentos de existencias' },
    { clave: 'publicar_inventario', etiqueta: 'Publicar y anular documentos de existencias' },
    { clave: 'ver_costos', etiqueta: 'Ver costos' },
  ],
  widgets: [],
  acciones: [],
  tablas: [
    'inventario_bodegas', 'inventario_lotes', 'inventario_documentos', 'inventario_lineas',
    'inventario_lineas_costos', 'inventario_movimientos', 'inventario_movimientos_valor',
    'inventario_saldos', 'inventario_costos', 'inventario_niveles',
  ],
  sql: '24-inventario.sql',
  depende: ['productos'],
  integra: ['compras', 'ventas'],
  conectores: [],
  limites: {},
}
```

Si el icono `inventario` no existe en el shell, se usa `productos` y se anota.

### 3.2 Políticas, tabla por tabla

Todas `to authenticated`, cada función envuelta en `(select …)`. Además de las permisivas, cada tabla lleva `modulo_inventario` y `exigir_mfa` (restrictivas). Nada para `anon`. Abreviaturas: **ver** = `puede_ver_app('inventario')`; **edit** = `has_perm('edit_inventario') and` ver; **costos** = `has_perm('ver_costos') and` ver; **borrador(d)** = `exists (select 1 from inventario_documentos d where d.id = <documento> and d.estado = 'borrador')`.

| Tabla | select | insert | update | delete |
|---|---|---|---|---|
| `inventario_bodegas` | ver | edit (grants por columna: sin `tipo` ni `sistema`) | edit en `using` y `with check` (solo `nombre`, `archivado_en`) | `is_admin()`; las `sistema` las frena el trigger |
| `inventario_documentos` | ver | edit and `estado = 'borrador'` | edit and `estado = 'borrador'` en `using` y `with check` (grants por columna, sin `estado`) | edit and `estado = 'borrador'` (y la guarda de 09c) |
| `inventario_lineas` | ver | edit and borrador(`documento_id`) | lo mismo en `using` y `with check` | edit and borrador(`documento_id`) |
| `inventario_lineas_costos` | costos | `has_perm('edit_inventario') and` costos and borrador de su línea | lo mismo | lo mismo |
| `inventario_lotes` | ver | sin política ni grant | edit (grant solo `vencimiento`) | sin política ni grant |
| `inventario_movimientos` | ver | sin política ni grant | sin política ni grant | sin política ni grant |
| `inventario_movimientos_valor` | costos | sin política ni grant | sin política ni grant | sin política ni grant |
| `inventario_saldos` | ver | sin política ni grant | sin política ni grant | sin política ni grant |
| `inventario_costos` | costos | sin política ni grant | sin política ni grant | sin política ni grant |
| `inventario_niveles` | ver | edit | edit en `using` y `with check` | edit |

En prosa:

- Escribir exige también leer, como en Productos: los triggers invoker validan con lo que ve quien escribe.
- Quien tiene `edit_inventario` sin `ver_costos` crea una entrada pero no le pone costo; la publicación de una entrada sin costo falla (pista `inventario_sin_costo`). El flujo es: quien recibe arma el borrador, quien ve costos lo completa, quien publica lo publica (decisión 10.4).
- Quien no tiene `ver_costos` lee movimientos y saldos (cantidades) pero ninguna fila de las tres tablas de costo; `inventario_kardex` e `inventario_saldos_buscar` son invoker y le devuelven esas columnas en nulo, porque las leen con su RLS. Así el costo no sale por la API (BL-43), no solo de la pantalla.
- La fila del documento trae `created_by`, `updated_by`, `publicado_por` y `anulado_por` para todo el que ve Existencias. Se acepta, como en Productos.
- Grants: `revoke all … from anon, authenticated` en las diez; los de la tabla de arriba a `authenticated`; `service_role`: `select` en las diez, `insert, update, delete` sin `truncate` sobre bodegas, documentos, líneas, costos de líneas y niveles; nada de escritura sobre lotes, movimientos, valor, saldos y costos (la service role no publica: `inventario_publicar` exige sesión).
- El bloque de verificación del archivo aborta si alguna de las diez queda sin RLS, sin `modulo_inventario` o sin `exigir_mfa`; si `authenticated` tiene escritura sobre movimientos, valor, saldos o costos, `insert` sobre lotes, o `update` sobre `inventario_documentos.estado`, `numero`, `tipo`, `origen` o las columnas de publicación y anulación; si falta `inventario_libro_inmutable` en las dos tablas del libro; o si alguna función de trigger es ejecutable por la API.

### 3.3 `bloqueos` (núcleo)

| Tabla | select | insert | update | delete |
|---|---|---|---|---|
| `bloqueos` | `true` (todo miembro: las pantallas muestran hasta qué fecha está cerrado) | `is_admin()` | sin política ni grant | sin política ni grant |

- Lleva `exigir_mfa`. `service_role`: solo `select`.
- Mover la fecha es de un administrador, con motivo; publicar o anular dentro de lo cerrado no lo puede nadie, tampoco él (D-9 opción b). No hay rol exento (decisión 10.8).

## 4. Funciones de base

### 4.1 Cuáles son `security definer` y por qué

| Función | Tipo | Por qué |
|---|---|---|
| `inventario_publicar(p_id uuid)` | **definer** | Escribe libro, valor, saldos, costos y lotes, que la API no escribe; pide `series_siguiente`, que solo ejecutan la service role y las definer (PP-DEC-25) |
| `inventario_anular(p_id uuid, p_motivo text)` | **definer** | Escribe el reverso en las mismas tablas |
| `productos_validar_inventario()` | trigger, **definer** | Lee movimientos y saldos sin la RLS de quien edita el producto (2.11) |
| `inventario_aplicar(p_id uuid, p_anular boolean, p_motivo text)` | invoker, solo el dueño | El trabajo de publicar y anular; corre con los derechos de la definer que la llama. `revoke execute … from public, anon, authenticated, service_role` |
| `inventario_bodegas_validar()`, `inventario_documentos_validar()`, `inventario_linea_validar()`, `inventario_linea_costo_validar()`, `inventario_niveles_validar()`, `inventario_libro_inmutable()`, `bloqueos_sellar()` | trigger, invoker | Leen lo que quien escribe ya puede leer |
| `inventario_saldos_buscar`, `inventario_kardex`, `inventario_importar_conteo` | invoker | La RLS de quien llama decide filas y costos |
| `bloqueo_fecha(p_ambito text)`, `bloqueo_exigir(p_fecha date, p_ambito text)` | invoker | `bloqueos` es legible por todo miembro |

Las dos definer de la API comprueban en este orden, y si algo falta fallan con 42501 (pista `inventario_sin_permiso`) sin dejar rastro: `auth.uid()` no nulo; `has_modulo('inventario')`; `puede_ver_app('inventario')`; `has_perm('publicar_inventario')`; `mfa_ok()` (la política `exigir_mfa` no se les aplica). Grant de `execute` a `authenticated`; `revoke` de `public` y `anon`. `aplicar_transicion` vuelve a comprobar el permiso de la transición.

### 4.2 `inventario_saldos_buscar`

```text
inventario_saldos_buscar(p_q text default null, p_bodega uuid default null, p_categoria uuid default null,
                         p_por_lote boolean default false, p_nivel text default null,
                         p_con_cero boolean default false, p_limite int default 50, p_desde int default 0)
returns table (producto_id uuid, producto_codigo text, producto_nombre text, unidad_base text,
               bodega_id uuid, bodega_codigo text, bodega_nombre text, lote_id uuid, lote_codigo text,
               vencimiento date, cantidad numeric, minimo numeric, maximo numeric, nivel text,
               costo_promedio numeric, valor numeric, moneda text, total bigint)
language sql stable security invoker
```

- Agrupa por producto y bodega (o por producto, bodega y lote con `p_por_lote`). `p_q` busca en código y nombre del producto como `productos_buscar` (escape de `\ % _`); `p_categoria` incluye subcategorías.
- `nivel`: `'bajo'` si la cantidad de la bodega es menor que `minimo`, `'sobre'` si es mayor que `maximo`, nulo si no; `p_nivel` filtra por él. Los niveles se comparan siempre por producto y bodega, aunque se pida por lote.
- `costo_promedio` y `valor` (`round(cantidad × costo_promedio, 4)`) salen de `inventario_costos` con un `left join`: nulos para quien no tiene `ver_costos`. `moneda` es la del costo.
- Orden: código del producto, código de la bodega, vencimiento (nulos al final), código de lote. Tope 200 por página; `total` con `count(*) over ()`.

### 4.3 `inventario_kardex`

```text
inventario_kardex(p_producto uuid, p_bodega uuid default null, p_desde date default null,
                  p_hasta date default null, p_limite int default 100, p_despues bigint default null)
returns table (movimiento_id bigint, fecha date, documento_id uuid, documento_tipo text,
               documento_numero text, desde_codigo text, hacia_codigo text, lote_codigo text,
               entra numeric, sale numeric, cantidad_acumulada numeric, revierte_id bigint,
               costo_unitario numeric, valor numeric, costo_promedio_despues numeric, moneda text)
language sql stable security invoker
```

- Orden por `movimiento_id` (orden de registro), paginado por `p_despues` (el último id de la página anterior): el acumulado se arrastra sin recalcular desde el principio en cada página.
- Sin `p_bodega`: entra y sale respecto de las bodegas internas en conjunto (un traslado entre internas aparece con entra y sale iguales); `cantidad_acumulada` es la global. Con `p_bodega`: respecto de esa bodega; el acumulado es el de la bodega.
- El acumulado parte de la suma de los movimientos anteriores al primero de la página (o anteriores a `p_desde`), calculada en la misma consulta.
- Las columnas de costo salen de `inventario_movimientos_valor` con `left join`: nulas sin `ver_costos`.

### 4.4 `inventario_publicar` e `inventario_anular`

```text
inventario_publicar(p_id uuid) returns text                         -- el número asignado
inventario_anular(p_id uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public, pg_temp
```

Comprueban lo de 4.1, `p_motivo` de 3 a 300 caracteres en la anulación (pista `inventario_motivo`, 22023), y llaman `inventario_aplicar(p_id, false, null)` o `inventario_aplicar(p_id, true, p_motivo)`.

### 4.5 `inventario_aplicar` (interna)

Publicar (`p_anular = false`):

1. `select … from inventario_documentos where id = p_id for update`. No existe o no está en `borrador`: 40001, pista `estados_conflicto` (la pantalla recarga).
2. Fecha: no posterior a hoy en la zona de la instalación (pista `inventario_fecha_futura`, 22023); `perform bloqueo_exigir(fecha, 'global')`.
3. Bodegas del documento internas y no archivadas.
4. Líneas en orden `(orden, id)`: al menos una (pista `inventario_sin_lineas`), como mucho `TOPE_LINEAS` (pista `inventario_lineas_tope`; constante del archivo, 500 hasta medir con el caso 21.25). Vuelve a comprobar tipo `bien` y seguimiento contra el producto actual.
5. Arma la lista de movimientos (sin escribir):
   - entrada: PROVEEDOR → bodega, `cantidad_base`, valor `round(cantidad × costo_unitario, 4)` de `inventario_lineas_costos` (sin fila: pista `inventario_sin_costo`);
   - salida: bodega → CLIENTE; traslado: bodega → destino;
   - conteo: `cantidad_sistema` distinto del saldo actual en alguna línea, 40001 con pista `inventario_conteo_desactualizado` y la lista de códigos; si no, diferencia `d = cantidad_base − saldo`: positiva AJUSTE → bodega, negativa bodega → AJUSTE, cero sin movimiento. Una diferencia positiva se valora con el costo de la línea si lo tiene, si no con el promedio vigente; sin ninguno de los dos, pista `inventario_sin_costo`.
   - Un conteo sin ninguna diferencia se publica igual, sin movimientos: deja constancia del conteo.
6. Bloqueos (sección 5): productos distintos en orden de `producto_id`, `insert … on conflict do nothing` y `select … for update` de `inventario_costos`; después lotes y saldos.
7. Lotes: en entrada y en conteo positivo, `insert into inventario_lotes … on conflict (producto_id, codigo) do nothing` y lectura; si el lote ya existía con otro vencimiento y la línea trae uno, pista `inventario_lote_vencimiento`. En salida, traslado y conteo negativo, el lote tiene que existir (pista `inventario_lote_no_existe`). Una serie que entra no puede existir ya con cantidad (pista `inventario_serie_repetida`).
8. Para cada movimiento, en el orden de las líneas: `insert … on conflict do nothing` y `select … for update` de los saldos que toca, en orden `(producto_id, bodega_id, lote_id)`; aplica la cantidad; calcula el valor con 6.1; inserta el movimiento y su fila de valor; actualiza `inventario_costos`.
9. Negativas (6.4): si algún saldo tocado queda menor que cero y no se admite, 23514 con pista `inventario_sin_existencias` y los códigos de producto, bodega y lote. En una serie, la suma del lote en todas las bodegas tiene que quedar en 0 o 1.
10. `numero := series_siguiente('inventario_' || tipo, fecha)`; `publicado_en`, `publicado_por`; `perform aplicar_transicion('inventario_documento', p_id, 'borrador', 'publicado')`. La transición deja `estados.transicion` en `audit_log`.

Anular (`p_anular = true`):

1. El documento `for update`, en `publicado` (si no, 40001 `estados_conflicto`); `bloqueo_exigir(fecha del documento, 'global')`: no se anula con fecha cerrada.
2. Los movimientos del documento sin reverso, en orden de `id` descendente (el último que entró es el primero que sale).
3. Mismos bloqueos que al publicar.
4. Por cada uno, un movimiento con `desde_id` y `hacia_id` intercambiados, la misma cantidad y lote, `fecha` la del documento original y `revierte_id` el original; valor según 6.2.
5. Negativas como al publicar: anular una entrada cuyo producto ya salió falla (pista `inventario_sin_existencias`).
6. `anulado_en`, `anulado_por`, `anulacion_motivo`; `aplicar_transicion(…, 'publicado', 'anulado')`.

Nada de lo anterior confía en el cliente: todo lo lee de las tablas bajo bloqueo.

### 4.6 `inventario_importar_conteo`

```text
inventario_importar_conteo(p_documento uuid, p_filas jsonb, p_simular boolean default true) returns jsonb
language plpgsql security invoker set search_path = public, pg_temp
```

- Exige `has_perm('edit_inventario')` y ver (pista `inventario_importar`, 42501); el documento es un `conteo` en borrador; como mucho `TOPE_LINEAS` filas por llamada y en el documento (pista `inventario_importar_lote`, 22023).
- Cada fila: `fila`, `codigo` (de producto, normalizado como en Productos), `cantidad` (texto decimal ya leído con el separador elegido), `unidad` (clave; nula es la base), `lote`, `vencimiento` (AAAA-MM-DD), `costo_unitario` (texto decimal, opcional).
- Empareja el código contra `productos` (archivados incluidos, para dar el error «archivado»). Inserta líneas por la misma RLS y los mismos triggers que el formulario, con `creado_via = 'importacion'`; una fila con costo exige `ver_costos` (si no, error de la fila «sin permiso para costos»).
- Cada fila en su bloque `begin … exception`, con su pista; simulacro con la excepción final atrapada, como `productos_importar`. Devuelve `{crear, error, filas: [{fila, accion, linea_id, errores}]}`.
- Repetidos (mismo producto y lote en el archivo) los marca el navegador sobre el archivo entero y la función en cada lote.

### 4.7 `bloqueo_fecha` y `bloqueo_exigir` (09d)

- `bloqueo_fecha(p_ambito text default 'global') returns date`, `sql stable invoker`: la `fecha` de la fila de mayor `id` del ámbito; nula si no hay.
- `bloqueo_exigir(p_fecha date, p_ambito text default 'global') returns void`, `plpgsql stable invoker`: con ámbito `impuestos` toma la mayor entre la global y la de impuestos. Si `p_fecha <= ` esa fecha, 23514 con pista `bloqueo_periodo` y el mensaje «el periodo está cerrado hasta el AAAA-MM-DD». Un `p_fecha` nulo también falla (fallar cerrado). Ámbito desconocido: 22023.
- Grant de `execute` a `authenticated` y `service_role`. Sin excepción para nadie.

### 4.8 Contrato del puente con Compras (BL-01b; no se implementa aquí)

Compras, al publicar una recepción, llamará en su misma transacción:

```text
inventario_entrada_externa(p_origen text, p_origen_id uuid, p_bodega uuid, p_fecha date,
                           p_lineas jsonb, p_referencia text default null) returns uuid
-- p_lineas: [{producto_id, unidad, cantidad, lote, vencimiento, costo_unitario}]
inventario_anular_externa(p_origen text, p_origen_id uuid, p_motivo text) returns void
```

- `security definer`, ejecutables solo por el dueño: las llaman las funciones definer de Compras, que ya comprobaron su propio permiso (por ejemplo `recibir_compras`). Exigen `has_modulo('inventario')`.
- Crean un documento `entrada` con `origen = p_origen`, `origen_id`, `creado_via = 'regla'`, sus líneas por `productos_aplicar_linea` y sus costos, y lo publican con `inventario_aplicar`: misma fecha de bloqueo, mismas negativas, mismo bloqueo y misma serie `inventario_entrada`. Idempotentes por `(origen, origen_id)`: una segunda llamada con un documento ya publicado devuelve su `id` sin hacer nada.
- Una devolución al proveedor será `inventario_salida_externa` con la misma forma.
- Dónde viven y cómo los aplica el instalador cuando coexisten los dos módulos lo decide BL-01b en la fase de Compras, porque exige cambiar `archivosDeModulo`.

## 5. Concurrencia

Lo que se protege: dos publicaciones o anulaciones que mueven el mismo producto, una línea que entra en un borrador mientras se publica, y un cambio del producto mientras se mueve.

- **Documento.** `inventario_aplicar` toma el documento `for update` antes de leer sus líneas. El trigger de líneas toma el documento `for share`. Si la línea llega primero, la publicación espera a que se confirme y la incluye; si la publicación llega primero, la línea espera, ve `publicado` y falla con `inventario_no_borrador`. Dos publicaciones del mismo documento: la segunda espera y ve `publicado` (40001).
- **Producto.** Cada publicación bloquea `inventario_costos` de sus productos `for update`, en orden ascendente de `producto_id`, antes de tocar lotes o saldos. Todo lo que mueve un producto pasa por esa fila: dos documentos con el mismo producto se serializan; con productos distintos corren a la vez. Como todas las funciones toman las filas en el mismo orden, dos documentos con los productos A y B no se cruzan (A luego B en los dos).
- **Traslado.** Origen y destino son dos filas de saldo del mismo producto, ya serializado por su fila de costo; aun así los saldos se bloquean en orden `(producto_id, bodega_id, lote_id)`, para que el orden no dependa de la dirección del traslado si un día cambia la regla de arriba.
- **Fila que no existe.** `insert … on conflict do nothing` y luego `select … for update`. Dos transacciones que crean la misma fila: la segunda espera en el índice único y luego la lee.
- **Producto y Existencias.** `productos_validar_inventario` lee los movimientos con los del producto ya bloqueados por el `update` de Productos; una publicación que lee el producto (`seguimiento`, `tipo`) lo hace con `for share` sobre `productos` dentro de la definer, que choca con ese `update`. Quien llega segundo espera y relee.
- **Fecha de bloqueo.** `bloqueo_exigir` lee la fila vigente sin bloquear: un administrador que cierra mientras alguien publica puede dejar pasar ese documento si la publicación leyó antes. Se acepta: la comprobación 37 lo detecta (un movimiento registrado después de un bloqueo que cubre su fecha) y el reverso es el arreglo.
- **Espera.** Las funciones fijan `lock_timeout = '3s'`; al agotarse, 55P03 con pista `inventario_ocupado` («otro documento está moviendo estos productos; inténtalo de nuevo»).
- La comprobación 38 exige estas guardas en el código de las funciones, porque una carrera no se provoca en una sola sesión de la simulación.

## 6. Costo promedio

### 6.1 Fórmula

Estado por producto en `inventario_costos`: **Q** (cantidad en bodegas internas, unidad base), **V** (valor), **C** (costo promedio). Todo importe con 4 decimales y `round` de Postgres (mitad lejos de cero). Movimiento de cantidad **q** en unidad base.

| Movimiento | Valor del movimiento | Después |
|---|---|---|
| Entrada valorada en **e** (entrada, conteo positivo, reverso de una salida) con Q ≥ 0 | `+e` | Q' = Q + q; V' = V + e; C' = round(V' / Q', 4) |
| Entrada con Q < 0 (solo con negativas) | `V' − V` | Q' = Q + q; C' = round(e / q, 4); V' = round(Q' × C', 4) |
| Salida (salida, conteo negativo, reverso de una entrada) con q = Q | `−V` | Q' = 0; V' = 0; C' = C |
| Salida con q ≠ Q y Q > 0 | `−round(V × q / Q, 4)` | Q' = Q − q; V' = V − valor; C' = C |
| Salida con Q ≤ 0 (solo con negativas) | `−round(q × C, 4)`, o 0 si C es nulo | Q' = Q − q; V' = V − valor; C' = C |
| Traslado | 0 | sin cambio |

- Una entrada vale `e = round(cantidad_línea × costo_unitario_línea, 4)`: el costo se escribe por unidad de la línea, como lo trae la remisión. `costo_unitario` del movimiento es `round(e / q, 4)` por unidad base, informativo.
- La salida usa la proporción `V × q / Q` y no `q × C`: así el redondeo de C no se acumula, y la salida que se lleva todo deja V en cero exacto.
- Invariante: con Q = 0, V es 0 (la salida que se lleva todo lo deja en cero, y una entrada que devuelve Q a cero desde negativo da `round(0 × C', 4)`). Por eso la primera entrada cae en la fila Q ≥ 0 y su valor es exactamente `e`. La comprobación 35 lo vigila.
- C se conserva cuando Q llega a cero: la próxima salida sin entrada (con negativas) o el próximo conteo positivo sin costo usan ese último promedio.
- El orden es el de registro (1.4.3). Un documento con fecha anterior a otros ya publicados no recalcula a los posteriores.
- Moneda: todo par lleva `instalacion.moneda_base`. Si `inventario_costos.valor_moneda` de un producto con V ≠ 0 es otra (el administrador cambió `moneda_base`), la publicación falla con pista `inventario_moneda` (riesgo en 11).

Ejemplo (una bodega salvo el traslado):

| Paso | Movimiento | Valor | Q | V | C |
|---|---|---|---|---|---|
| 1 | Entrada 10 a 100 | +1 000 | 10 | 1 000 | 100 |
| 2 | Entrada 10 a 130 | +1 300 | 20 | 2 300 | 115 |
| 3 | Salida 5 | −575 | 15 | 1 725 | 115 |
| 4 | Traslado 5 a otra bodega | 0 | 15 | 1 725 | 115 |
| 5 | Salida 15 (todo) | −1 725 | 0 | 0 | 115 |

### 6.2 Reverso

- Reverso de una salida (vuelve a entrar): entra con el valor que salió (`−valor` del original), como cualquier entrada.
- Reverso de una entrada (vuelve a salir): sale al promedio vigente, como cualquier salida (decisión 10.1). Nunca deja V negativo. Ejemplo: tras el paso 3 (Q 15, V 1 725), anular la entrada del paso 2 saca 10 a `round(1 725 × 10 / 15, 4) = 1 150`: Q 5, V 575, C 115. Con la opción b de 10.1 (al costo original, 1 300) quedaría V 425 y C 85.
- Reverso de un traslado: sin valor.
- Si lo que entró ya salió, el reverso dejaría la cantidad negativa y falla, salvo con negativas admitidas y sin lote (6.4).

### 6.3 Redondeo y casos borde

- Q 3, V 100, salida 1: valor `−33.3333`; V' 66.6667; C' `round(66.6667 / 2, 4) = 33.3334`. La siguiente salida de 2 se lleva 66.6667 exacto.
- Una salida de un producto que nunca tuvo entrada valorada solo es posible con negativas: valor 0 y `costo_unitario` nulo; el kardex lo muestra vacío.
- Cantidades con 6 decimales (`numeric(18,6)`), valores con 4 (`public.importe`). Un costo por unidad base muy pequeño en una moneda con pocos decimales (gramos en dólares) pierde precisión en C, no en V (riesgo en 11).

### 6.4 Existencias negativas

- Por defecto prohibidas. El ajuste vive en `instalacion.ajustes.inventario.negativas` (booleano; lo escribe un administrador, como los catálogos del CRM en `ajustes`). Un valor que no sea `true` en JSON se toma como falso: falla cerrado.
- Aun con negativas admitidas, un saldo con lote o serie nunca queda negativo: un lote es una cosa física con código.
- Con negativas, las reglas de Q ≤ 0 de 6.1 dan un valor definido; el costo deja de ser un promedio limpio hasta que la cantidad vuelve a ser positiva. La comprobación 36 avisa cuántos saldos negativos hay.

## 7. Pantallas

Rutas bajo `/inventario/*` (`src/modulos/inventario/rutas.tsx` y `RutasInventario.tsx`), con el patrón de Productos y del CRM: `CabeceraPagina`, `BarraFiltros`, `Dialogo`, filtros en la URL, `Cargar más`. A 1280 px tablas; a 375 px tarjetas, filtros plegados y diálogos a pantalla completa. Sin párrafos de ayuda ni leyendas, sin emojis, acciones como botones. Las cantidades se muestran con los decimales de la unidad; los importes con `fmtImporte`. Las columnas de costo solo se pintan con `ver_costos` (la API además no las entrega).

### 7.1 Saldos (`/inventario`)

- Cabecera «Existencias» con Nuevo documento (con `edit_inventario`), Importar saldos iniciales (con `edit_inventario`) y Exportar.
- Filtros: búsqueda (código o nombre), Bodega, Categoría, Por lote, Nivel (Bajo el mínimo, Sobre el máximo), Con cero.
- 1280 px: Código, Producto, Bodega, Lote y Vence (con Por lote), Cantidad con la unidad base, Mínimo y Máximo, una marca «Bajo el mínimo» o «Sobre el máximo», y con `ver_costos` Costo promedio y Valor. La fila abre el kardex.
- 375 px: tarjeta con código y producto, bodega y cantidad en la segunda línea, la marca de nivel si la hay.
- Estados: cargando (esqueleto), vacío sin filtros (con Nuevo documento), vacío con filtros (Quitar filtros), error (Reintentar).

### 7.2 Kardex (`/inventario/productos/:id`)

- Cabecera con código y nombre del producto, cantidad total y, con `ver_costos`, costo promedio y valor. Botón Exportar.
- Filtros: Bodega, Desde, Hasta.
- Tabla: Fecha, Documento (número y tipo, enlace), Desde, Hacia, Lote, Entra, Sale, Saldo; con `ver_costos`, Costo unitario, Valor y Costo promedio. Un reverso lleva la marca «Reverso».
- Pestaña Niveles: mínimo y máximo por bodega, editables con `edit_inventario`.

### 7.3 Documentos (`/inventario/documentos` y `/inventario/documentos/:id`)

- Lista: Número (o «Borrador»), Tipo, Fecha, Bodega (y destino), Estado, Líneas. Filtros: Tipo, Estado, Bodega, Desde, Hasta, búsqueda por número o referencia.
- Nuevo documento: diálogo con Tipo, Fecha, Bodega, Bodega destino (traslado), Referencia, Notas; abre el detalle.
- Detalle en borrador (con `edit_inventario`): cabecera editable; tabla de líneas con Producto (selector con `productos_buscar` y `p_tipo = 'bien'`), Unidad (base y alternas del producto), Cantidad, Lote o Serie y Vence según el seguimiento; con `ver_costos` y en entrada o conteo, Costo unitario. En conteo: columnas Cantidad en sistema, Contada y Diferencia; botones Añadir productos con saldo (todas las filas de saldo distintas de cero de la bodega, con la contada igual a la del sistema) y Actualizar saldos del conteo.
- Producto con seguimiento serie: Añadir series pide una serie por renglón y crea una línea de cantidad 1 por cada una.
- Botones: Publicar (con `publicar_inventario`; diálogo de confirmación con el resumen de cantidades por producto), Borrar borrador (con `edit_inventario`), Anular (con `publicar_inventario`, en publicado; diálogo con Motivo obligatorio).
- Detalle publicado o anulado: solo lectura, con Publicado por y fecha, Anulado por, fecha y motivo, y enlace al kardex de cada producto.
- Edición concurrente (BL-09): guardado con `.eq('updated_at', leido)`; con cero filas, «Otra persona cambió este documento. Recarga para ver sus cambios.» El 40001 de publicar o anular recarga con el mismo mensaje.
- Errores de la base traducidos por su pista (`traducirError`), junto al campo o en la línea que los causó cuando la pista trae códigos.

### 7.4 Bodegas (`/inventario/bodegas`)

- Tabla Código, Nombre, Cantidad de productos con saldo; Nueva bodega, Renombrar, Archivar (con `edit_inventario`). Las virtuales no se listan.
- Una bodega archivada se muestra con el filtro Archivadas y se restaura con Restaurar.

### 7.5 Lotes (`/inventario/lotes`)

- Tabla Producto, Lote o serie, Vence, Cantidad total; filtros búsqueda, Vencidos, Vencen en (30, 60, 90 días), Con cero. Editar vencimiento con `edit_inventario`.

### 7.6 Importar saldos iniciales (diálogo)

Mismas fases que el importador de Productos, con `ImportadorCsv` y `leerDecimal` de `src/lib`:

1. Archivo y Bodega; separador decimal (Coma por defecto). Plantilla: Código, Cantidad, Unidad, Lote, Vence, Costo unitario (la última solo con `ver_costos`), con una fila `EJEMPLO-`.
2. Mapeo y repetidos (mismo código y lote) sobre el archivo entero.
3. Vista previa: crea un ajuste por conteo en borrador por cada `TOPE_LINEAS` filas («Saldos iniciales 1 de N»), llama `inventario_importar_conteo` con `p_simular = true` y muestra Crear y Con error. Los documentos vacíos de la vista previa se borran al cancelar.
4. Escribiendo: los mismos lotes con `p_simular = false`.
5. Fin: conteos, Descargar reporte y enlace a los documentos creados. Publicarlos es el paso siguiente, con su revisión: la importación no publica.

Tope: 20 000 filas, como Productos.

### 7.7 Exportar

- Saldos: los filtros activos, paginando `inventario_saldos_buscar` de 200 en 200, con `escribirCsv` (`;`, BOM, fórmulas neutralizadas) y coma decimal: Código, Producto, Bodega, Lote, Vence, Cantidad, Unidad y, con `ver_costos`, Costo promedio, Valor y Moneda. Con Por lote, el archivo sirve de plantilla de saldos iniciales para otra bodega. Si el `total` cambia entre páginas, se detiene como en Productos.
- Kardex: el del producto y los filtros, paginando `inventario_kardex`.

### 7.8 Fuera del módulo

- Productos (ficha y formulario): campo Seguimiento (Ninguno, Lote, Serie) cuando Existencias está activo; si la base lo niega por movimientos, el error junto al campo. En la ficha, botón Ver existencias (con `app_inventario`) que abre el kardex.
- Administración, pestaña «Existencias» (acceso `admin`): Permitir existencias negativas (escribe `instalacion.ajustes.inventario.negativas`).
- Administración, pestaña «Cierre» (núcleo, acceso `admin`): fecha de bloqueo vigente global y de impuestos, historial (fecha, motivo, autor, cuándo) y Cerrar hasta con Fecha y Motivo. Visible aunque Existencias no esté activo.
- Ctrl+K: proveedor «Documentos de existencias» por número o referencia.

## 8. Pruebas de permisos y verificación

### 8.1 Secciones nuevas de `supabase/pruebas/rls-simulacion.sql`

Dos secciones, con el patrón de la 19. La cabecera del archivo suma las dos a su lista y a «Requiere» (`09d-bloqueo.sql` para la 20, `24-inventario.sql` para la 21). Las dos salen `OMITIDO` si falta su archivo o las cuentas miembro y admin.

**20) Fecha de bloqueo.**

| Caso | Qué | Resultado esperado |
|---|---|---|
| 20.1 | Miembro lee `bloqueos` e inserta una fila | `lee / 42501` |
| 20.2 | Admin inserta con motivo de dos letras; con fecha de mañana; con motivo válido y `autor_id` falso | `23514 / 23514 bloqueo_futuro / entró` con `autor_id` el admin |
| 20.3 | Admin hace `update` y `delete` de esa fila | `42501 / 42501` |
| 20.4 | `bloqueo_exigir` con la fecha cerrada, con el día siguiente y con nulo, como miembro y como admin | `23514 bloqueo_periodo / pasa / 23514`, igual para los dos |
| 20.5 | Global hasta el día 10 e impuestos hasta el 5: `bloqueo_exigir(día 8, 'impuestos')`; reabrir con una global anterior | `23514` (manda la mayor) / la nueva vigente es la anterior y queda la fila con su motivo |
| 20.6 | `anon` lee `bloqueos` y ejecuta las dos funciones | `42501` o sin privilegio |

**21) Existencias.** Activa `inventario` (y `productos`) en la transacción, crea productos `PRUEBA-RLS-…` (uno sin seguimiento, uno con lote, uno con serie, un servicio), una bodega interna más y roles `prueba-rls-inv-ver` (`app_inventario`), `prueba-rls-inv-edit` (más `edit_inventario`), `prueba-rls-inv-pub` (más `publicar_inventario`) y `prueba-rls-inv-cos` (más `ver_costos`), que se asignan y quitan a la cuenta miembro como postgres entre casos. Si un rol real de la cuenta miembro ya da el permiso que el caso niega, el caso sale `OMITIDO` con el motivo, como 19.1.

| Caso | Qué | Resultado esperado |
|---|---|---|
| 21.1 | Cuenta de solo miembro (sin roles de prueba), con el módulo activo y filas en todo: lee las diez tablas; inserta un documento; llama `inventario_publicar`, `inventario_anular` e `inventario_importar_conteo` | `0` en las diez / `42501` / `42501 ×3` y nada cambia |
| 21.2 | Con `app_inventario`: lee saldos, documentos y movimientos; lee costos, valor y costos de líneas; `inventario_kardex` | `lee ×3 / 0 ×3` / columnas de costo nulas |
| 21.3 | Con `app_inventario`: crea un documento, cambia una bodega, pone un nivel, cambia un vencimiento | `42501 / 0 filas / 42501 / 0 filas` |
| 21.4 | Con `edit_inventario`: entrada mandando `estado = 'publicado'`; mandando `numero`; en borrador con autoría falsa; como postgres, alta con `estado = 'publicado'` | `42501` (sin grant) / `42501` / `entró` con número nulo y `created_by` el miembro / `23514 estados_inicial` |
| 21.5 | Líneas: de un servicio; cantidad 0 en una entrada; 1,5 en `und`; producto con lote sin lote; producto sin seguimiento con lote; serie con cantidad 2 | `23514` ×6 con sus pistas |
| 21.6 | Con `edit_inventario` sin `ver_costos` escribe el costo de una línea; con `ver_costos` | `42501 / entró` con la moneda base |
| 21.7 | Con `edit_inventario` sin `publicar_inventario`: `inventario_publicar`; `update` directo del estado; con `publicar_inventario`, `aplicar_transicion` directo de borrador a publicado | `42501 / 42501 / 42501` y el documento sigue en borrador sin movimientos |
| 21.8 | Con `publicar_inventario`: publicar la entrada sin costo; con costo 100 por 10 und | `23514 inventario_sin_costo / publicado` con número `EN-`, 1 movimiento PROVEEDOR → bodega, saldo 10, C 100 |
| 21.9 | Entrada de 10 a 130; salida de 5; salida de 20 | C 115 / valor −575, saldo 15 / `23514 inventario_sin_existencias` y saldo 15 |
| 21.10 | Traslado de 5; salida de 15 | saldos 10 y 5 con C 115 sin cambio / valor −1 725, V 0, C 115 |
| 21.11 | Como miembro con los cuatro permisos y como admin: `insert`, `update` y `delete` en movimientos, valor, saldos y costos; como postgres, `update` de un movimiento | `42501` en todos / error `inventario_libro_inmutable` |
| 21.12 | `update` y `delete` de una línea y del documento publicados, como miembro con `edit_inventario` y como admin | `0 filas` (RLS) / `0 filas` o `42501 estados_borrado` |
| 21.13 | Anular sin motivo; anular la entrada del 21.8 tras el 21.10; anular la salida del 21.9; anularla otra vez | `22023 / 23514 inventario_sin_existencias / reverso` con saldo +5 y valor +575 / `40001` |
| 21.14 | Con fecha de bloqueo en ayer: publicar con fecha de anteayer, como miembro y como admin; anular un documento con fecha de anteayer publicado antes del bloqueo; publicar con fecha de mañana | `23514 bloqueo_periodo` ×2 / `23514` / `22023 inventario_fecha_futura` |
| 21.15 | Lote: entrada con lote `l-1` y vencimiento; salida con `L-2`; otra entrada de `L-1` con otro vencimiento | `entró` con lote `L-1` creado / `23514 inventario_lote_no_existe` / `23514 inventario_lote_vencimiento` |
| 21.16 | Serie: entrada de la serie S1; otra entrada de S1; salida de S1 dos veces en el mismo documento | `entró / 23514 inventario_serie_repetida / 23514 inventario_sin_existencias` |
| 21.17 | Negativas admitidas en `ajustes`: salida mayor que el saldo de un producto sin lote; de un producto con lote; `ajustes` con `"negativas": "true"` (texto) | `entró` con saldo negativo / `23514` / `23514` (falla cerrado) |
| 21.18 | Con `edit_productos`: cambiar `seguimiento` y `tipo` de un producto con movimientos; archivar uno con existencias; cambiar `seguimiento` de uno sin movimientos | `23514 inventario_seguimiento_fijo / 23514 inventario_tipo_fijo / 23514 inventario_con_existencias / 1 fila` con fila en `productos_cambios` |
| 21.19 | Conteo: líneas con su `cantidad_sistema`; publicar otra salida del mismo producto; publicar el conteo; Actualizar saldos y publicar | `40001 inventario_conteo_desactualizado` / publicado con un movimiento a o desde AJUSTE por la diferencia |
| 21.20 | Conteo positivo de un producto sin costo previo y sin costo en la línea; con costo | `23514 inventario_sin_costo / entró` con C el de la línea |
| 21.21 | Bodegas: archivar una con saldo; insertar una con `tipo = 'proveedor'` o `sistema = true`; renombrar o borrar `PROVEEDOR` como admin | `23514 / 42501 / 23514 inventario_bodega_sistema` |
| 21.22 | Línea en un documento publicado por el `insert` directo; costo de una línea de salida | `42501 inventario_no_borrador` o `0 filas` / `23514 inventario_costo_tipo` |
| 21.23 | Módulo inactivo: miembro con los cuatro permisos lee y publica | `0 filas / 42501` |
| 21.24 | `anon` lee las diez tablas y ejecuta las funciones de la API | `42501` o sin privilegio |
| 21.25 | Publicar un documento de `TOPE_LINEAS` líneas como `authenticated`, con su `statement_timeout` | `OK` si termina en menos de 4 s; el detalle lleva la duración |
| 21.26 | `inventario_importar_conteo` simulado con tres filas (válida, código inexistente, lote faltante); luego real | `1 / 2 errores` y nada escrito / 1 línea con `creado_via importacion` |
| 21.27 | `inventario_aplicar` como miembro con todos los permisos | sin privilegio |

### 8.2 Comprobaciones nuevas de `supabase/esquema/verificar.sql`

Siguen la numeración (27 en adelante). La 27 sale `OMITIDO` si falta `bloqueos` («09d-bloqueo.sql no está aplicado»); de la 28 a la 39 si `to_regclass('public.inventario_movimientos')` es nulo («Existencias no está instalado (24-inventario.sql)»). Leen datos con `query_to_xml` y consultas fijas, como las de Productos. Las genéricas 1, 2, 7, 15 y 16 cubren RLS, MFA, política de módulo, contrato y moneda sin cambios.

| N.º | Comprobación | DIFIERE (o AVISO) si |
|---|---|---|
| 27 | Fecha de bloqueo | falta `bloqueos` o no tiene RLS o `exigir_mfa`; `authenticated`, `anon` o `service_role` tienen `update`, `delete` o `truncate`; falta `bloqueos_sellar`; `bloqueo_fecha` o `bloqueo_exigir` faltan, son definer o no tienen `search_path`; `anon` las ejecuta |
| 28 | Funciones de Existencias | las definer no son exactamente `inventario_publicar`, `inventario_anular` y `productos_validar_inventario`; alguna sin `search_path`; `anon` ejecuta alguna; `authenticated` o `service_role` ejecutan `inventario_aplicar` o una de trigger; `inventario_publicar` o `inventario_anular` no nombran `has_perm('publicar_inventario')`, `mfa_ok()` y `has_modulo('inventario')`; `inventario_aplicar` no nombra `bloqueo_exigir(` |
| 29 | Libro, saldos y costos cerrados | `authenticated` o `anon` con `insert`, `update` o `delete` sobre movimientos, valor, saldos o costos, o `insert` sobre lotes; `service_role` con escritura o `truncate` sobre esas cinco; `update` de `authenticated` sobre `inventario_documentos.estado`, `numero`, `tipo`, `origen`, `origen_id` o las de publicación y anulación; falta o está desactivado `inventario_libro_inmutable` en movimientos o valor |
| 30 | Costos con `ver_costos` | la política de select de `inventario_costos`, `inventario_movimientos_valor` o `inventario_lineas_costos` no nombra `has_perm('ver_costos')`, o hay otra política permisiva de select en ellas |
| 31 | Llaves de Existencias | alguna llave de las tablas `inventario_*` hacia productos, bodegas, lotes, documentos, líneas o movimientos no es `on delete restrict`, salvo `inventario_lineas.documento_id` y `inventario_lineas_costos.linea_id` (`cascade`, documentadas) |
| 32 | Estados y series | la entidad `inventario_documento` no apunta a `inventario_documentos`, no tiene exactamente los tres estados con sus categorías y las dos transiciones con `publicar_inventario`, o falta `zy_estados_guardia`; alguna de las cuatro series falta o no es `con_huecos` sin reinicio |
| 33 | Bodegas virtuales | no hay exactamente tres filas `sistema` (proveedor, cliente, ajuste) activas, o alguna interna es `sistema` |
| 34 | Saldos contra el libro | algún `(producto, bodega, lote)` cuya suma de movimientos (entra menos sale) difiere de `inventario_saldos.cantidad`; el detalle da cuántos |
| 35 | Costos contra saldos | algún producto con `inventario_costos.cantidad` distinta de la suma de sus saldos, o con V ≠ 0 y Q = 0 |
| 36 | Existencias negativas | DIFIERE si hay saldos negativos con lote, o negativos sin lote con `negativas` falso; AVISO con cuántos si están admitidas |
| 37 | Movimientos en periodo cerrado | algún movimiento con `fecha` igual o anterior a la fecha de bloqueo global vigente en su `created_at` (la última fila de `bloqueos` anterior a él) |
| 38 | Guardas de concurrencia | el código de `inventario_aplicar` no contiene `for update` y `order by` sobre `producto_id`, o el de `inventario_linea_validar` no lee el documento `for share` |
| 39 | Costos en otra moneda (AVISO) | hay filas de `inventario_costos` con `valor_moneda` distinta de `instalacion.moneda_base`; el detalle da cuántas |

Además cambian:

- **24**: la subconsulta de tablas con llave a `productos(id)` excluye la lista cerrada `NO_LINEAS` de 2.12, en `values` con su motivo en comentario.
- Las comprobaciones 28 a 33 y 38 van también en el bloque de verificación final de `24-inventario.sql`; la 27, en el de `09d-bloqueo.sql`.

## 9. Plan de archivos

En este orden, un paso por bloque probado (`0.7.N — Área: qué cambia`, con viñeta en `CHANGELOG.md`):

| Paso | Archivos | Qué |
|---|---|---|
| 1 | `supabase/esquema/09d-bloqueo.sql`; `verificar.sql` (27); `rls-simulacion.sql` (sección 20); `src/lib/__tests__/esquema.test.ts` | Fecha de bloqueo del núcleo (2.1, 3.3, 4.7), iterada con `ensayar.mjs --simular` hasta que la 20 salga en OK; la aplica el usuario con `aplicar.mjs` |
| 2 | `supabase/esquema/24-inventario.sql`; `verificar.sql` (24 y 28 a 39); `rls-simulacion.sql` (sección 21); `src/lib/__tests__/contrato-tabla.test.ts`, `esquema.test.ts`, `numeracion-estados.test.ts` si enumera entidades | Esquema de las secciones 2 a 6, iterado con `ensayar.mjs --simular` hasta que la 21 salga entera en OK; el caso 21.25 fija `TOPE_LINEAS` y la medición va en el mensaje del commit. Solo entonces se commitea y el usuario activa el módulo con `modulos.mjs --activar inventario` |
| 3 | `src/lib/modulos.ts`, `src/types.ts`, `docs/modulos.md` (regenerado con `node tools/producto/documentar-modulos.mjs`) | Entrada de 3.1 con estado `disponible` y los cuatro permisos |
| 4 | `src/modulos/inventario/` (abajo) | Pantallas 7.1 a 7.7 |
| 5 | `src/modulos/productos/` (ficha, formulario, `lib/tipos.ts`, `lib/datos.ts`); pestañas de Administración «Existencias» y «Cierre» | 7.8 |
| 6 | `docs/esquema.md`, `docs/glosario.md`, `docs/origen.md`, `AGENTS.md` | Secciones «Fecha de bloqueo» y «Libro de existencias» (movimiento, saldo, costo, reverso, `NO_LINEAS`); términos de 9.1; fila en «Portes de módulo» como código nuevo (team-portal no tiene existencias); PP-DEC de 1.3, 1.4 y lo que el usuario fije de la sección 10 |

Archivos de `src/modulos/inventario/`:

| Archivo | Qué |
|---|---|
| `rutas.tsx` | `ModuloShell`: rutas perezosas, Ctrl+K y la pestaña de Administración «Existencias» |
| `RutasInventario.tsx` | `index` (saldos), `productos/:id` (kardex), `documentos`, `documentos/:id`, `bodegas`, `lotes` |
| `inventario.css` | Solo lo que no da el shell |
| `lib/tipos.ts` | `Bodega`, `Documento`, `Linea`, `Movimiento`, `Saldo`, `Lote`, `Nivel` |
| `lib/datos.ts` | Lecturas y escrituras, `traducirError` por pista |
| `lib/filtros.ts` | Filtros de la URL y parámetros de las funciones de búsqueda |
| `lib/conteo.ts` | Diferencia contada menos sistema por línea y resumen para la confirmación |
| `lib/lotes.ts` | Normalización del código de lote (igual a la base) y lista de series a líneas |
| `lib/importador.ts` | Mapeo de la plantilla, repetidos y partición en documentos de `TOPE_LINEAS` |
| `lib/exportador.ts` | Paginación y filas de saldos y kardex |
| `paginas/Saldos.tsx`, `Kardex.tsx`, `Documentos.tsx`, `Documento.tsx`, `Bodegas.tsx`, `Lotes.tsx`, `ImportarSaldos.tsx`, `Exportar.tsx` | Pantallas de la sección 7 |
| `admin/AjustesExistencias.tsx` | Permitir existencias negativas |
| `lib/__tests__/conteo.test.ts`, `lotes.test.ts`, `importador.test.ts`, `exportador.test.ts`, `filtros.test.ts`, `costo.test.ts` | Lógica pura; `costo.test.ts` reproduce la fórmula de 6.1 con el ejemplo y los casos borde de 6.3 como especificación ejecutable (la pantalla no calcula costos, pero la tabla de la confirmación muestra el efecto esperado) |
| `__tests__/inventario.render.test.tsx` | Render estático: sin `edit_inventario` no hay Nuevo documento; sin `publicar_inventario` no hay Publicar ni Anular; sin `ver_costos` no hay columnas de costo; cargando y vacío |

La pestaña «Cierre» de Administración es del núcleo: vive en `src/paginas/admin/` (o donde estén las pestañas del núcleo), no en el módulo.

Pruebas que cambian fuera del módulo:

- `contrato-tabla.test.ts`: `EXENTAS` y `PARCIALES` de 2.10.
- `esquema.test.ts`: bloque `esquema: 24-inventario` con: cada tabla del registro crea su tabla y lleva `aplicar_politica_modulo(…, array['inventario'])`; las únicas definer son las tres de 4.1; `inventario_lineas` pasa por `productos_aplicar_linea`; la lista `NO_LINEAS` igual a la de `verificar.sql`; ningún grant ni política para `anon`; los textos de las secciones 20 y 21. Bloque `esquema: 09d-bloqueo` con su tabla y funciones.
- `permisos.test.ts` sin cambios (ningún permiso solo-admin).
- `modulos.test.ts`, `rutas-modulos.test.ts`, `tablas-modulo.test.ts`, `formularios-neutros.test.ts` y `neutralidad.test.ts` cubren el registro, las rutas, las tablas y los textos nuevos.

### 9.1 Glosario

| Término | Definición | No decir |
|---|---|---|
| Existencias | El módulo `inventario` y la cantidad de un producto en una bodega | stock; «Inventario» para este módulo (es el nombre en pantalla de Productos) |
| Bodega | Lugar interno donde hay existencias | almacén (en el código), depósito |
| Ubicación virtual | Proveedores, Clientes o Ajustes: el otro extremo de un movimiento que entra o sale de la empresa | bodega virtual en pantalla |
| Documento de existencias | Entrada, salida, traslado o ajuste por conteo | comprobante, nota |
| Publicar | Pasar un documento de borrador a publicado: crea sus movimientos | confirmar, contabilizar |
| Anular | Revertir un documento publicado con movimientos inversos; no borra nada | eliminar, cancelar |
| Movimiento | Fila del libro: una cantidad de un producto que va de una ubicación a otra | transacción |
| Libro de movimientos | Todos los movimientos, de solo inserción | log |
| Saldo | Cantidad por producto, bodega y lote | stock, existencia (para la fila) |
| Kardex | Movimientos de un producto con su saldo acumulado y su costo | tarjeta |
| Seguimiento | Si el producto se cuenta sin más, por lote o por serie | trazabilidad (en el código) |
| Lote | Grupo de unidades de un producto con un código y vencimiento opcional | partida |
| Serie | Código de una unidad individual; es un lote de cantidad 1 | serial, número de serie (en el código) |
| Costo promedio | Valor de las existencias de un producto dividido entre su cantidad | costo unitario (es del movimiento) |
| Fecha de bloqueo | Último día cerrado: nada se publica ni se anula con fecha igual o anterior | cierre contable (es BL-69b) |
| Mínimo y máximo | Niveles por producto y bodega que marcan la lista de saldos | punto de pedido |

## 10. Decisiones de negocio que necesitan al usuario

Las fijadas por la directora (1.3) no se preguntan. Estas se implementan con la recomendada; cambiarlas después cuesta lo que dice cada una.

### 10.1 Valor del reverso de una entrada (antes del primer documento real)

- a) Sale al costo promedio vigente, como cualquier salida.
- b) Sale al costo con que entró, si el valor del producto lo permite; si no, al promedio.
- **Recomendación: a.** Nunca deja un valor negativo y es una sola regla. b es más fiel a «deshacer» pero, si parte de lo que entró ya salió a otro costo, mueve el promedio de lo que queda (ejemplo en 6.2). Lo confirma el asesor contable (D-11).
- Si se cambia después: una función en un `24b`; los reversos ya hechos quedan como están.

### 10.2 ¿El ajuste por conteo cubre toda la bodega?

- a) Solo los productos y lotes que tiene el documento; el resto no cambia.
- b) Lo que no se contó en esa bodega queda en cero.
- **Recomendación: a**, con el botón Añadir productos con saldo para contar la bodega entera. b pone en cero por olvido.
- Si se cambia después: una opción por documento («conteo total») en un `24b`.

### 10.3 ¿Se admiten fechas futuras?

- a) No: la fecha es hoy o anterior (y posterior a la de bloqueo).
- b) Sí.
- **Recomendación: a.** Con el costo en orden de registro, un documento futuro se valora hoy con el promedio de hoy y el saldo «a la fecha» deja de ser verdad.
- Si se cambia después: quitar una comprobación.

### 10.4 ¿Quién pone el costo de una entrada manual?

- a) Solo quien tiene `ver_costos`; una entrada sin costo no se publica.
- b) Quien la registra; si no lo pone, entra al promedio vigente.
- **Recomendación: a.** b valora en silencio la primera entrada de un producto en cero o al promedio de otra compra. Con Compras, el costo vendrá de la orden y este caso casi desaparece.
- Si se cambia después: cambiar la pista `inventario_sin_costo` por el promedio en un `24b`.

### 10.5 Fecha del reverso (antes del primer documento real)

- a) La del documento original: el kardex a esa fecha queda como si no hubiera pasado.
- b) La de la anulación.
- **Recomendación: a**, porque la regla fijada es que no se anula con fecha cerrada; con b, la anulación se permitiría siempre y el error quedaría en el periodo cerrado. Lo confirma el asesor contable.
- Si se cambia después: la función; los reversos hechos conservan su fecha.

### 10.6 ¿Un producto con existencias se puede archivar?

- a) No, hasta que su cantidad sea cero en todas las bodegas.
- b) Sí, con aviso.
- **Recomendación: a.** Un producto archivado no entra en líneas nuevas: sus existencias quedarían sin forma de salir.
- Si se cambia después: quitar la comprobación del trigger.

### 10.7 ¿Se puede reabrir un periodo (fecha de bloqueo anterior a la vigente)?

- a) Sí, solo un administrador, con motivo, y queda en el historial.
- b) No: la fecha solo avanza.
- **Recomendación: a.** Un error encontrado tarde necesita corregirse en su fecha; el historial dice quién reabrió y por qué. BL-69b (0.10) traerá excepciones con vencimiento.
- Si se cambia después: un check en `bloqueos_sellar`.

### 10.8 ¿Hay un rol exento de la fecha de bloqueo (BL-69a)?

- a) No: nadie publica con fecha cerrada; se reabre (10.7) y se vuelve a cerrar.
- b) Sí, un permiso explícito `exento_bloqueo` que no se da al administrador por serlo.
- **Recomendación: a**, mientras no haya contador externo que lo pida. Es lo que dice D-9 b y deja un rastro más claro que una excepción silenciosa.
- Si se cambia después: un parámetro en `bloqueo_exigir` en un `09e`.

## 11. Riesgos y lo que queda para Compras

### Riesgos

| Riesgo | Qué se hace |
|---|---|
| Confusión entre el slug `inventario` (Existencias) y el nombre en pantalla de Productos («Inventario») | Glosario y comentario en el registro; toda pantalla de este módulo dice «Existencias» |
| El costo sigue el orden de registro: un documento con fecha atrasada se valora con el promedio de hoy | Aceptado (D-11, sin reproceso); fechas futuras prohibidas (10.3); la fecha de bloqueo cierra lo viejo. El kardex ordena por registro y muestra la fecha |
| Un producto muy movido serializa las publicaciones | Una pyme publica pocos documentos a la vez; `lock_timeout` de 3 s con mensaje claro. Si molesta, un documento por bodega no ayuda (el bloqueo es por producto): habría que separar costo y saldo |
| `statement_timeout` del rol `authenticated` con documentos grandes | `TOPE_LINEAS` fijado por el caso 21.25; la importación parte en documentos de ese tamaño |
| La excepción `NO_LINEAS` debilita la comprobación 24 | Lista cerrada con motivo en dos lugares; todo movimiento tiene `linea_id` hacia una línea registrada |
| `24-inventario.sql` añade una columna y un trigger a `productos`, de otro módulo | Anotado en `docs/esquema.md` y `docs/origen.md`; el bloque 0 comprueba que la columna no exista con otro tipo; un `22b` futuro lo tiene que saber |
| Una carrera entre cerrar el periodo y publicar deja pasar un documento | Comprobación 37; se corrige anulando |
| Precisión del costo (4 decimales por unidad base) con unidades pequeñas en monedas de pocos decimales | El valor (V) es exacto a 4 decimales; C es informativo. Si un cliente lo sufre, se usa una unidad base mayor |
| El administrador cambia `moneda_base` con existencias valoradas | La publicación falla con `inventario_moneda`; comprobación 39 avisa. Cambiar de moneda exige un proceso de revaloración que no existe (D-15) |
| Con negativas admitidas el promedio se degrada | Prohibidas por defecto; lotes y series nunca negativos; comprobación 36 |
| Los saldos materializados se desalinean del libro por un error de la función | Comprobaciones 34 y 35 en cada `--verificar`; el libro es la verdad y un script de reconstrucción es posible porque es de solo inserción |
| El libro crece sin plazo | Índices por producto y fecha; sin datos de personas no hay obligación de suprimir; particionar solo si una instalación lo pide |
| Una definer sin la política `exigir_mfa` | `mfa_ok()` explícito; comprobación 28 |
| Una serie con muchas unidades vuelve lenta la captura | Añadir series acepta una por renglón pegadas de una vez; un lector de códigos teclea y salta de línea |
| El conteo con muchos movimientos entre contar y publicar falla una y otra vez | Actualizar saldos del conteo; contar con la bodega quieta es una práctica que se dice en la entrega, no una regla del sistema |

### Lo que queda para Compras (y Ventas)

- El puente de 4.8 con BL-01b, incluido el cambio de `archivosDeModulo`.
- Recepción con aceptado y rechazado y tolerancias (BL-58): la entrada recibe solo lo aceptado; una bodega de rechazo es una interna más.
- Existencias proyectadas y reposición (BL-55) sobre saldos más pedidos abiertos, con el trabajo programado de BL-38.
- `ver_costos` reutilizado para el costo de las órdenes de compra y el margen de Ventas.
- Aprobación por monto (BL-57) si un cliente la pide también para ajustes.
- Publicación contable de los movimientos (BL-60) cuando exista Contabilidad: cada fila de `inventario_movimientos_valor` es el asiento de inventario.
