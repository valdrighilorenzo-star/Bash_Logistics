# Módulo Compras (`compras`, fase 0.7): diseño

Documento que siguen los implementadores del módulo `compras`. No es SQL ejecutable ni código: fija el modelo, los permisos, las funciones, los totales, la concurrencia, el puente con Existencias, las pantallas, las pruebas y el plan de archivos. Redactado el 2026-12-07 sobre la rama `bl/diseno-com` (último paso 0.7.21, 9914c37), con `docs/modulos/inventario.md` como plantilla, `docs/modulos/terceros.md` como módulo del que depende y los valores que fijó la directora (sección 1.3). Lo que es del usuario está en la sección 11. Revisado el 2026-12-07 en la rama `bl/diseno-com2` con dos críticas (A, implementación y concurrencia; B, seguridad y modelo): lo aceptado está incorporado en el texto y cada hallazgo, con su resultado, en la sección 13.

## Cómo leer

| Si eres… | Lee |
|---|---|
| Quien cambia el instalador (puentes, BL-01b) | 1.4, 7.1, 7.2, 7.6 y 10 (paso 1) |
| Quien escribe `29-compras.sql` | 1, 2, 3, 4, 5 y 6 |
| Quien escribe `24b-inventario-externa.sql` y `29b-compras-inventario.sql` | 1.4, 4.6, 6 y 7 |
| Quien escribe las pantallas | 1, 3.1, 4 (firmas), 5 y 8 |
| Quien escribe las pruebas | 5, 9 y 10 |
| Quien revisa | 1, 4, 6, 7, 11 y 12 |
| El usuario | 1 y 11 |

## Reglas para agentes

- Archivos de esquema: `supabase/esquema/29-compras.sql` (módulo, lo aplica `modulos.mjs --activar compras`), `24b-inventario-externa.sql` (corrección de Existencias: su interfaz para documentos de otros módulos, se aplica con `--activar inventario`) y `29b-compras-inventario.sql` (puente, lo aplica el instalador solo cuando Compras y Existencias están activos, sección 7). Los números 23, 26, 27 y 28 están reservados. Los tres idempotentes, con bloque 0 de requisitos y bloque final de verificación que aborta, como `24-inventario.sql`.
- `29-compras.sql` no nombra ninguna tabla de Existencias fuera de cuerpos `plpgsql` que solo se ejecutan con Existencias activo: el módulo se activa sin Existencias. `bodega_id` y `entrada_id` de la recepción son `uuid` sin llave en el 29; las llaves las pone el 29b.
- «Aplicado» significa lo mismo que en `productos.md`: registrado en `esquema_aplicado` con su sha256. Antes, cada archivo se itera con `tools/instalar/ensayar.mjs --simular inventario,terceros,compras` hasta que la sección 24 de la simulación salga entera en OK. Después no se edita: un cambio va en `29c-…` (PP-DEC-02).
- Toda tabla nueva aplica el contrato (`contrato_aplicar`) salvo la exenta de 2.3; todo importe va como par (`public.importe` y `<col>_moneda public.codigo_moneda`) con su check de pareja. Ninguna columna `numeric` lleva un nombre de dinero (`NOMBRE_DINERO`): lo recibido se llama `cantidad_recibida_base`.
- `TOPE_LINEAS` es como mucho 500: es el tope de `inventario_aplicar` (`24-inventario.sql`), y una recepción de más líneas no podría publicarse con Existencias.
- Ninguna función `security definer` de Compras fuera de las dos de 4.1. Cada función lleva `set search_path = public, pg_temp`, `revoke … from public, anon` y su grant explícito. Las definer comprueban a mano lo que la RLS no les aplica: sesión, módulo activo, permiso y `mfa_ok()`.
- Ninguna función de Compras inserta en `audit_log`: la única fila que dejan es `estados.transicion`, que escribe `aplicar_transicion` y ya está exenta del freno (`02b`). Así Compras no toca la lista de exentas (`02b`, `02d`).
- Altas idempotentes como en Existencias y Terceros: el formulario genera el `id` (`src/lib/idAlta.ts`) y `insert` lo incluye en su grant; un reintento recibe 23505 de `<tabla>_pkey` y `src/lib/altas.ts` devuelve la fila ya creada.
- Las pantallas no llevan leyendas explicativas ni emojis; las acciones son botones; todo `<input>` lleva `autoComplete="off"`; los `placeholder` son ejemplos inventados y neutros. El selector de proveedor no lleva `placeholder` (datos de personas, como en Terceros).
- Las decisiones de la sección 11 se implementan con la recomendada mientras el usuario no diga otra cosa, y se anotan como PP-DEC al cerrar el paso. Las marcadas «antes del paso N» se confirman antes de ese paso.

## 1. En resumen y alcance

> **En resumen.** Una orden de compra a un proveedor (un tercero) con líneas de producto por `productos_aplicar_linea`: cantidad, unidad, precio unitario sin IVA en la moneda base y clase de impuesto (la del producto, cambiable en borrador, congelada al emitir). La base calcula subtotal, impuesto por clase y total al emitir. Emitir asigna el número `OC-`, el rol proveedor del tercero y decide la aprobación: si el total supera el umbral de la instalación, la orden queda «por aprobar» y la aprueba quien tiene `aprobar_compras`, que no puede ser quien la creó, la editó o la emitió salvo que no haya otro aprobador (queda registrado como autoaprobación), y aprueba la versión que vio. Una recepción contra una orden aprobada registra cantidades recibidas por línea, en parciales y sin pasar de lo pedido. Al publicarla, si Existencias está activo, crea y publica en la misma transacción una entrada de Existencias con el costo del precio de la línea por unidad base; si no, solo cambia lo recibido. El puente es un archivo propio que el instalador aplica cuando los dos módulos coexisten, en cualquier orden de activación. Sin factura de proveedor ni cuentas por pagar.

### 1.1 Qué entra

| Pieza | Qué es |
|---|---|
| Orden de compra | Proveedor, fecha, fecha esperada, condición de pago, referencia de la cotización, notas, totales congelados al emitir, rastro de emisión, aprobación, devolución, cierre y anulación |
| Líneas de la orden | Producto comprable, unidad, factor y cantidad base congelados; precio unitario sin IVA; clase de impuesto y su porcentaje congelados; subtotal; cantidad recibida |
| Desglose de impuestos | Base y valor por clase de impuesto y porcentaje, escrito al emitir |
| Aprobación por monto (BL-57 simple) | Umbral por instalación; por aprobar sobre el umbral; sin autoaprobación si hay otro aprobador que no es autor de la orden; autoaprobación registrada si no lo hay; aprobación contra la versión vista |
| Recepción | Documento contra una orden aprobada, con cantidades recibidas por línea, parcial, con número `RC-`; borrador, publicada, anulada |
| Puente con Existencias (BL-01b) | Entrada de Existencias creada y publicada al publicar la recepción, anulada al anularla; archivo `29b` aplicado por el instalador cuando los dos módulos están activos |
| Rol a demanda (BL-35) | `terceros_rol_asegurar(tercero, 'proveedor')` al emitir |

### 1.2 Qué queda fuera y por qué

| Fuera | Por qué | Cómo queda la puerta abierta |
|---|---|---|
| Factura de proveedor, cuentas por pagar, pagos | Son de Facturación (0.9) y Cartera | La orden guarda totales y condición de pago; la factura de proveedor se casará con recepciones por línea (`orden_linea_id`) |
| Recepción con rechazados, bodega de rechazo y tolerancia (BL-58) | Valor fijado: recepción por cantidades, sin pasar de lo pedido (decisión 11.3) | Columnas `cantidad_rechazada` y `tolerancia` en un `29c`; la entrada recibe solo lo aceptado |
| Devolución al proveedor | Nadie la pidió; con Existencias sería `inventario_salida_externa` (4.8 de `inventario.md`) | Mientras tanto, anular la recepción si la mercancía no salió, o una salida manual de Existencias |
| Reglas de aprobación por usuario, rol o descuento, varios niveles (BL-57 completo, BL-45) | Valor fijado: un umbral por instalación | `instalacion.ajustes.compras` admite más claves; la regla vive en una sola función (4.3) |
| Autoaprobación configurable por instalación (D-9 c) | Valor fijado: prohibida con más de un aprobador, registrada si es el único | Clave `instalacion.ajustes.compras.autoaprobacion` leída por la misma función |
| Descuentos por línea o globales | No están en el alcance | Columna `descuento_porcentaje` en la línea; el subtotal la aplica antes del impuesto |
| Retenciones (retefuente, reteIVA, reteICA) | Son de Facturación (BL-62) | Leerán los campos tributarios del tercero |
| IVA no descontable como mayor valor del costo | Depende del régimen del comprador y del asesor contable (decisión 11.4) | Un ajuste `compras.iva_al_costo` en un `29c` |
| Multimoneda | Una moneda por instalación (PP-DEC-24, D-15 a) | Todo importe es un par; la orden avisa si el rol del proveedor dice otra moneda |
| Solicitudes de compra y reposición automática (BL-55) | Necesitan el trabajo programado de BL-38 | Una orden en borrador es lo que una regla de reposición crearía con `creado_via = 'regla'` |
| Editar una orden aprobada | Invalida la aprobación (decisión 11.10) | Anular y Duplicar |
| Ctrl+K | No hace falta para el primer cliente | Proveedor de búsqueda en `rutas.tsx` por número o referencia |
| Visibilidad por bodega o por comprador (D-12) | Nadie con sedes lo pidió | Política restrictiva por `created_by` o bodega |

### 1.3 Valores fijados por la directora

Reversibles; se registran como PP-DEC al implementarse:

1. Orden de compra a un proveedor (tercero; al emitirla se le asigna el rol proveedor), con líneas de producto por `productos_aplicar_linea`, cantidad, unidad, precio unitario sin IVA como par en la moneda base, clase de impuesto congelada y totales calculados en la base (subtotal, impuesto por clase con el porcentaje de la clase, total), condición de pago y fecha esperada.
2. Estados borrador, por aprobar, aprobada, recibida parcial, recibida, cerrada y anulada; transiciones con permisos por 09c. Numeración `con_huecos` `OC-`.
3. Aprobación por monto: umbral en `instalacion.ajustes.compras.umbral_aprobacion`; si el total lo supera, pasa a por aprobar y la aprueba quien tiene `aprobar_compras`; quien la creó no la aprueba si hay más de un aprobador; autoaprobación registrada si es el único.
4. Recepción contra una orden aprobada por cantidades recibidas por línea (parciales); al publicarla, con Existencias activo, se crea y publica una entrada por el puente con costo = precio de la línea convertido a la unidad base; sin Existencias, solo cambian las cantidades recibidas. Puente declarado en `integra`, aplicado por archivo con letra cuando los dos módulos coexisten (BL-01b), en cualquier orden de activación.
5. Sin factura de proveedor ni cuentas por pagar.
6. Permisos `app_compras`, `edit_compras`, `aprobar_compras`, `recibir_compras`. Archivo `29-compras.sql`, puente `29b-…`. Depende de `productos` y `terceros`; integra `inventario`.
7. Freno de auditoría, fecha de bloqueo (09d) y altas idempotentes como en Existencias.

«Publicar» la orden es **emitirla**: salir de borrador con número. La palabra Publicar queda para la recepción, como en Existencias.

### 1.4 Decisiones técnicas que fija este diseño

Se registran como PP-DEC al implementarse; no son del usuario.

1. **Dos definer de API**, una por documento: `compras_orden_cambiar(p_id, p_accion, p_version, p_motivo)` (emitir, aprobar, devolver, anular, cerrar) y `compras_recepcion_cambiar(p_id, p_accion, p_motivo)` (publicar, anular). Cada acción exige su permiso antes de nada. Ninguna otra escribe estado, número, totales ni cantidades recibidas: la API no tiene `update` sobre esas columnas, así que `aplicar_transicion` llamada por su cuenta falla por privilegio (como 22.7 en Existencias) y nadie salta el umbral ni la regla de autoaprobación.
2. **Totales congelados al emitir**, no mantenidos por trigger. Un trigger en las líneas que reescribiera la cabecera tendría que ser definer (la API no tiene `update` sobre los totales). En borrador la pantalla los pide a `compras_orden_desglose` (invoker, misma función que usa emitir); al emitir se escriben en la cabecera y en `compras_ordenes_impuestos`, y como fuera de borrador las líneas no cambian, siguen valiendo. Devolver a borrador los borra.
3. **Impuesto por clase, no por línea**: el valor de cada clase y porcentaje es `round(base × porcentaje / 100, 2)` sobre la suma de los subtotales de sus líneas. Así el redondeo no se acumula por línea y el total coincide con la forma usual de la factura del proveedor (sección 5).
4. **Lo recibido materializado** en `compras_ordenes_lineas.cantidad_recibida_base`, actualizado en la transacción de la recepción con la orden bloqueada. Es siempre la suma de las líneas de las recepciones publicadas (comprobación 54), y la sobre-recepción se compara contra ese valor bajo bloqueo (sección 6).
5. **Estado de la orden derivado de lo recibido** al publicar o anular una recepción: todo recibido, `recibida`; algo, `recibida_parcial`; nada, `aprobada`. Lo aplica la misma definer con `aplicar_transicion` y el permiso `recibir_compras` en las transiciones de recepción.
6. **La interfaz de Existencias para otros módulos vive en Existencias** (`24b-inventario-externa.sql`): `inventario_entrada_externa` e `inventario_anular_externa` con la firma de 4.8 de `inventario.md`, genéricas por `origen`, para que Ventas las use sin depender de Compras. Cambio respecto de 4.8: son **invoker y solo del dueño**, no definer. La comprobación 30 exige que las únicas definer `inventario_%` sean tres, y quien las llama (la definer de Compras) ya corre como el dueño.
7. **El puente (`29b`) solo pone lo que necesita los dos módulos**: las llaves de `compras_recepciones.bodega_id` y `entrada_id` hacia Existencias, la guarda que impide desactivar Existencias con recepciones que lo movieron (7.4) y su verificación. Lo aplica el instalador por una declaración `puentes` en el registro (7.1); la publicación de una recepción falla cerrado si falta (pista `compras_puente_pendiente`), y sin la llave no se acepta `bodega_id` (2.4).
8. **Quien recibe con Existencias activo necesita además `app_inventario` y `publicar_inventario`.** Son los dos que pide `inventario_publicar` (`24-inventario.sql`): `puede_ver_app('inventario')` y `has_perm('publicar_inventario')`. `inventario_aplicar` cambia el estado de la entrada con `aplicar_transicion`, y la transición `borrador → publicado` de `inventario_documento` exige `publicar_inventario` a la sesión (`has_perm` lee `auth.uid()`, no el rol efectivo); el acceso al módulo lo comprueba Compras. Las dos comprobaciones van antes de escribir nada, al publicar y al anular (pista `compras_sin_permiso_existencias`). La alternativa, que Existencias acepte una transición ya autorizada, exige redefinir `inventario_aplicar` en un `24c` (decisión 11.2).
9. **Una entrada de Existencias nacida de Compras solo se anula desde Compras.** Un trigger de `24b` sobre `inventario_documentos` rechaza el paso a `anulado` de un documento con `origen` distinto de `manual` salvo que la pila de llamadas (`PG_CONTEXT`) muestre que lo pide `inventario_anular_externa(text,uuid,text)` de `public`, con el mismo criterio que la exención de `02b-auditoria-freno.sql`: la sesión no puede fabricar una línea de la pila, y si existe una función con ese nombre fuera de `public` no hay paso. No hay marca que fijar: ni variable de sesión (`set_config`) ni tabla temporal. Solo el dueño ejecuta `inventario_anular_externa`, así que el único camino es la definer de Compras. Si no, la recepción seguiría publicada con su mercancía fuera.
10. **La línea de recepción usa el factor de la orden, y la entrada va en unidad base.** `productos_linea_preparar` calcula el factor con el catálogo del día en cada alta, y una conversión se puede cambiar (`productos_conversiones_validar` no lo impide): si la caja pasa de 12 a 24, recibir 3 cajas contaría 72. Por eso una línea de recepción va en la unidad de la línea de la orden, y el trigger `validar_compras_recepcion_linea` (después de `productos_linea_preparar`) reemplaza el factor por el congelado en la orden, o en la unidad base (factor 1); otra unidad falla (`compras_unidad_recepcion`). `cantidad_base` es columna generada (`round(cantidad × factor, 6)`), así que se calcula con el factor ya reemplazado. La entrada lleva cantidad = `cantidad_base` y costo por unidad base = `round(precio_unitario / factor de la línea de la orden, 4)`; la unidad base no cambia mientras haya líneas (22). El redondeo se documenta en 5.4.
11. **Fecha de bloqueo** en emitir, publicar y anular la recepción (`bloqueo_exigir`). Anular la orden no la pide: una orden aprobada sin recepciones con fecha en un periodo cerrado no se podría anular ni cerrar, y la orden no mueve valores. Aprobar, devolver y cerrar tampoco la piden (decisión 11.11).
12. **El costo de una entrada nacida de Compras no exige `ver_costos`.** Es una excepción a PP-DEC-44: el costo no lo escribe quien recibe, lo toma la definer del precio de la orden, que el receptor ya ve (decisión 11.1). Quien recibe sigue sin ver el costo promedio de Existencias. Se registra como PP-DEC propia al cerrar el paso 3.
13. **Cada acción sobre la orden lleva la versión que vio quien la pide** (`p_version`, la huella de `compras_orden_huella`, 4.5): emitir, aprobar, devolver, anular y cerrar la comparan con la de la orden bloqueada y, si difiere, fallan con 40001. Así nadie aprueba una orden que se devolvió, se editó y se reemitió mientras la tenía abierta, ni emite líneas que otro cambió después de ver el total.
14. **Activar y desactivar se serializan** con un bloqueo asesor de instalación que toma `modulos.mjs` antes de leer qué módulos están activos (7.2); el puente toma el suyo dentro de su transacción (7.4).

## 2. Modelo de datos

Todas las tablas viven en `public`, con RLS, la política restrictiva `modulo_compras` (`aplicar_politica_modulo`) y `exigir_mfa` (`aplicar_exigir_mfa()` al final del archivo). Orden de creación en `29-compras.sql`: órdenes, líneas de órdenes, desglose de impuestos, recepciones, líneas de recepciones, triggers, funciones. El bloque 0 exige como postgres: `00b` (contrato, `importe`, `codigo_moneda`), `04` (`aplicar_politica_modulo`, `instalacion`), `09b`, `09c`, `09d` (`bloqueo_exigir`), `22-catalogo.sql` (`productos_aplicar_linea`, `productos_buscar` con `p_uso`) y `25-terceros.sql` (`terceros_aplicar_referencia`, `terceros_rol_asegurar`). Aborta sin cambiar nada si falta algo. No exige `24`.

### 2.1 `compras_ordenes`

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `id` | `uuid` | PK, `gen_random_uuid()` | Lo genera el formulario (alta idempotente) |
| `estado` | `text not null default 'borrador'` | máquina de 09c, entidad `compras_orden` | |
| `numero` | `text` | único; nulo hasta emitir | `series_siguiente('compras_orden', fecha)` al emitir por primera vez; devolver no lo quita |
| `fecha` | `date not null` | nula al insertar toma hoy en la zona de la instalación (trigger) | Fecha de la orden; no futura al emitir |
| `fecha_entrega` | `date` | check `fecha_entrega is null or fecha_entrega >= fecha` | Fecha esperada |
| `tercero_id` y copias | | `terceros_aplicar_referencia('public.compras_ordenes', 'compras')`, obligatoria | El proveedor, con nombre y documento congelados (2.6 de `terceros.md`) |
| `condicion_pago_dias` | `smallint` | check 0 a 365 o nulo | La propone la pantalla desde el rol proveedor; editable en borrador |
| `referencia` | `text` | hasta 80 caracteres | Número de la cotización del proveedor |
| `notas` | `text` | hasta 2000 caracteres | |
| `subtotal`, `subtotal_moneda` | par | nulo en borrador; sin grant | Suma de los subtotales de las líneas (5.1) |
| `impuestos`, `impuestos_moneda` | par | igual | Suma del desglose |
| `total`, `total_moneda` | par | igual; check: los tres pares nulos o los tres no nulos | `subtotal + impuestos` |
| `umbral_aprobacion`, `umbral_aprobacion_moneda` | par | nulo si no había umbral; sin grant | El umbral vigente al emitir: queda la regla con que se decidió |
| `aprobacion` | `text` | check `aprobacion in ('automatica', 'aprobador', 'autoaprobada')` o nulo; sin grant | Cómo llegó a aprobada |
| `emitida_en`, `emitida_por` | `timestamptz`, `uuid` | sin grant | La última emisión |
| `editores` | `uuid[] not null default '{}'` | sin grant | Quien editó la cabecera en borrador; lo suma el trigger `compras_orden_validar` |
| `autores` | `uuid[]` | nulo en borrador; sin grant | Quien creó, editó o emitió la orden o sus líneas, fijado al emitir (4.2); es contra quien se mide la autoaprobación |
| `aprobada_en`, `aprobada_por` | `timestamptz`, `uuid` | sin grant | Nulos con aprobación automática |
| `devuelta_en`, `devuelta_por`, `devolucion_motivo` | | motivo de 3 a 300; sin grant | La última devolución |
| `cerrada_en`, `cerrada_por`, `cierre_motivo` | | motivo hasta 300; sin grant | |
| `anulada_en`, `anulada_por`, `anulacion_motivo` | | motivo de 3 a 300; sin grant | |
| contrato | | `contrato_aplicar('public.compras_ordenes', array['archivado_en'])` | Una orden se borra en borrador o se anula |

- `select public.estados_registrar('compras_orden', 'public.compras_ordenes');` y el catálogo de 2.6.
- Trigger `compras_orden_validar` (BEFORE INSERT OR UPDATE, invoker, anterior a `terceros_referencia_preparar`, `zy_` y `zz_`): `fecha` nula toma hoy de la instalación (`zona_instalacion()`). En un `update` con `old.estado = 'borrador'` y `new.estado = 'borrador'` (una edición del borrador, no una transición ni una devolución), suma `auth.uid()` a `editores` si no está; lo que mande el cliente en `editores` se ignora. Un trigger BEFORE puede escribir una columna sin grant: el privilegio se mira sobre las columnas de la sentencia.
- Grants por columna: `insert (id, fecha, fecha_entrega, tercero_id, condicion_pago_dias, referencia, notas, creado_via)`; `update (fecha, fecha_entrega, tercero_id, tercero_nombre, condicion_pago_dias, referencia, notas)` (`tercero_nombre` en nulo refresca la copia, 2.6 de `terceros.md`); `select` y `delete`. Sin `update (estado)`.
- Índices: `(estado, fecha desc)`, `(fecha desc)`; `<tabla>_tercero_idx` lo pone `terceros_aplicar_referencia`.

### 2.2 `compras_ordenes_lineas`

Se crea con sus columnas propias y luego `select public.productos_aplicar_linea('public.compras_ordenes_lineas', 'compras', true);` añade producto, copias, unidad, factor, cantidad, `cantidad_base`, `impuesto` y `porcentaje_impuesto` (contrato de `docs/esquema.md`).

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `id` | `uuid` | PK | Lo genera el formulario |
| `orden_id` | `uuid not null` | FK a `compras_ordenes(id) on delete cascade` | Borrar un borrador borra sus líneas; fuera de borrador la guarda de 09c impide borrar la orden |
| `orden` | `int not null default 0` | | Orden en el documento |
| `notas` | `text` | hasta 500 caracteres | Especificación para el proveedor |
| `precio_unitario`, `precio_unitario_moneda` | par | nulo en borrador; check `precio_unitario >= 0`; moneda sin grant | Por **unidad de la línea**, sin IVA. La moneda la pone el trigger con `moneda_base` |
| `subtotal`, `subtotal_moneda` | par | sin grant | `round(cantidad × precio_unitario, 2)`, lo escribe el trigger; nulo sin precio |
| `cantidad_recibida_base` | `numeric(18,6) not null default 0` | check `>= 0`; sin grant para nadie de la API ni para la service role | Suma de lo recibido en recepciones publicadas, en unidad base (1.4.4) |
| las de `productos_aplicar_linea` | | | `impuesto` y `porcentaje_impuesto` se copian del producto al crear la línea o cambiar el producto: la clase queda congelada |
| contrato | | `contrato_aplicar('public.compras_ordenes_lineas', array['archivado_en'])` | Una línea se quita |

- Índice `compras_ordenes_lineas_orden_idx` sobre `(orden_id, orden)`.
- Trigger `validar_compras_orden_linea` (función `compras_orden_linea_validar`, BEFORE INSERT OR UPDATE OR DELETE, invoker). El nombre empieza por `v`: se dispara después de `productos_linea_preparar` (ve unidad y factor resueltos) y antes de `zy_` y `zz_`:
  1. Lee la orden con `select estado … for share` (quien escribe la línea tiene la política de `update` de la orden en borrador). En el borrado, si la orden ya no existe, devuelve `old` (cascada). Si no está en borrador, 42501 pista `compras_no_borrador`.
  2. En el borrado termina ahí.
  3. Producto `comprable` (pista `compras_no_comprable`) en el alta o al cambiar de producto.
  4. `cantidad > 0` (pista `compras_cantidad`) y `cantidad = round(cantidad, decimales)` de la unidad (pista `compras_decimales`). Además, `cantidad × factor` cabe en los decimales de la unidad base del producto (pista `compras_decimales_base`): un factor menor que 1 o con decimales podría dar una cantidad base que Existencias rechazaría al recibir (`inventario_decimales`).
  5. `precio_unitario_moneda := moneda_base` si hay precio, nulo si no; `subtotal` y `subtotal_moneda` según 5.1, ignorando lo que mande el cliente.
- El trigger es `BEFORE INSERT OR DELETE OR UPDATE OF orden, producto_id, unidad, cantidad, precio_unitario, impuesto, notas`: el `update` de `cantidad_recibida_base` que hace la recepción sobre una orden aprobada no lo dispara (si lo disparara, el paso 1 lo rechazaría por no estar en borrador). La API no puede aprovecharlo: no tiene grant sobre ninguna otra columna y la RLS no le deja tocar líneas fuera de borrador.
- `cantidad_recibida_base` no tiene grant de escritura para `authenticated` ni para `service_role`: solo la escribe `compras_recepcion_cambiar` como dueño, igual que los saldos de Existencias.
- Grants por columna: `insert (id, orden_id, orden, producto_id, unidad, cantidad, precio_unitario, impuesto, notas, creado_via)`, `update (orden, producto_id, unidad, cantidad, precio_unitario, impuesto, notas)`, `select`, `delete`. `impuesto` nulo toma la clase del producto; otra clase la acepta `productos_linea_preparar` (`22-catalogo.sql`) si existe y no está archivada, y fija `porcentaje_impuesto`. Sirve para un proveedor que no cobra IVA: la clase de la línea es la de la compra, no la del producto. Al emitir queda congelada (valor 1 de 1.3), porque fuera de borrador la línea no cambia.
### 2.3 `compras_ordenes_impuestos` (exenta del contrato)

Desglose de impuestos de una orden emitida. Solo lo escribe `compras_orden_cambiar` (emitir) y lo borra al devolver.

| Columna | Tipo | Restricción |
|---|---|---|
| `orden_id` | `uuid not null` | FK a `compras_ordenes(id) on delete cascade` |
| `impuesto` | `text not null` | FK a `productos_impuestos(clave) on delete restrict` |
| `impuesto_nombre`, `impuesto_tipo` | `text not null` | copias de la clase al emitir (`iva`, `inc`, `otro`) |
| `porcentaje` | `numeric(7,4) not null` | el `porcentaje_impuesto` de las líneas |
| `base`, `base_moneda` | par `not null` | suma de subtotales de la clase y porcentaje |
| `valor`, `valor_moneda` | par `not null` | `round(base × porcentaje / 100, 2)` |
| `created_at` | `timestamptz not null default now()` | |

- PK `(orden_id, impuesto, porcentaje)`: dos líneas de la misma clase con porcentajes distintos (la clase cambió de tarifa entre una línea y otra) van en dos filas.
- Grants: `select` a `authenticated` y `service_role`; nada más.
- En `EXENTAS` de `contrato-tabla.test.ts`: «desglose derivado: solo lo escribe compras_orden_cambiar al emitir».

### 2.4 `compras_recepciones`

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `id` | `uuid` | PK | Lo genera el formulario; es el `origen_id` de la entrada de Existencias |
| `orden_id` | `uuid not null` | FK a `compras_ordenes(id) on delete restrict`; sin grant de `update` | |
| `estado` | `text not null default 'borrador'` | entidad `compras_recepcion` | |
| `numero` | `text` | único; nulo en borrador | `series_siguiente('compras_recepcion', fecha)` al publicar |
| `fecha` | `date not null` | nula toma hoy | No futura y no anterior a la fecha de la orden al publicar |
| `bodega_id` | `uuid` | sin llave en el 29; FK a `inventario_bodegas(id) on delete restrict` en el 29b; no nula solo si esa llave existe | Destino de la entrada; obligatoria al publicar con Existencias activo |
| `referencia` | `text` | hasta 80 caracteres | Remisión del proveedor |
| `notas` | `text` | hasta 2000 caracteres | |
| `mueve_existencias` | `boolean` | nulo en borrador; sin grant | Lo fija la publicación: si creó una entrada |
| `entrada_id` | `uuid` | sin llave en el 29; FK a `inventario_documentos(id) on delete restrict` en el 29b; sin grant | La entrada creada |
| `publicada_en`, `publicada_por` | | sin grant | |
| `anulada_en`, `anulada_por`, `anulacion_motivo` | | motivo de 3 a 300; sin grant | |
| contrato | | `contrato_aplicar('public.compras_recepciones', array['archivado_en'])` | |

- `select public.estados_registrar('compras_recepcion', 'public.compras_recepciones');`
- Trigger `compras_recepcion_validar` (BEFORE INSERT OR UPDATE, invoker): `fecha` nula toma hoy; un `bodega_id` no nulo exige que exista la llave `compras_recepciones_bodega_id_fkey` en `pg_constraint` (si no, 23514 pista `compras_bodega_sin_puente`): sin el 29b nada valida la bodega, y un `uuid` inventado haría abortar el 29b al aplicarse; en el alta, la orden existe para quien escribe y está en `aprobada` o `recibida_parcial` (pista `compras_orden_no_recibe`). Sin `for share` sobre la orden: exigiría la política de `update` de la orden, que quien recibe no tiene (mismo motivo que en `productos_linea_preparar`); la publicación lo vuelve a comprobar con la orden bloqueada.
- Grants por columna: `insert (id, orden_id, fecha, bodega_id, referencia, notas, creado_via)`, `update (fecha, bodega_id, referencia, notas)`, `select`, `delete`.
- Índices: `(orden_id)`, `(estado, fecha desc)`.

### 2.5 `compras_recepciones_lineas`

Se crea con sus columnas y luego `select public.productos_aplicar_linea('public.compras_recepciones_lineas', 'compras', false);`. Cuenta productos, así que es una línea registrada (comprobación 24 sin excepción nueva).

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `id` | `uuid` | PK | |
| `recepcion_id` | `uuid not null` | FK a `compras_recepciones(id) on delete cascade` | |
| `orden_linea_id` | `uuid not null` | FK a `compras_ordenes_lineas(id) on delete restrict`; sin grant de `update` | La línea de la orden que se recibe |
| `orden` | `int not null default 0` | | |
| `lote_codigo` | `text` | check igual a `inventario_lotes.codigo` | Lo exige Existencias según el seguimiento del producto; normalizado por el trigger |
| `lote_vencimiento` | `date` | solo con lote | |
| las de `productos_aplicar_linea` | | | `producto_id` lo pone el trigger desde la línea de la orden; `unidad` nula es la base; solo la unidad de la línea de la orden o la base, con el factor de la orden (1.4.10) |
| contrato | | `contrato_aplicar('public.compras_recepciones_lineas', array['archivado_en'])` | |

- Varias líneas por línea de orden: una serie es una línea de cantidad 1.
- Trigger `compras_recepcion_linea_preparar` (BEFORE INSERT, invoker; su nombre va antes de `productos_linea_preparar`): `producto_id := ` el de la línea de la orden, ignorando lo que mande el cliente (no tiene grant sobre esa columna). Si la línea de la orden no existe para quien escribe, 23503 pista `compras_linea_no_existe`.
- Trigger `validar_compras_recepcion_linea` (BEFORE INSERT OR UPDATE OR DELETE, invoker, después de `productos_linea_preparar`): recepción `for share` en borrador (cascada: devuelve `old` si no existe; si no está en borrador, 42501 `compras_no_borrador`); la línea de la orden es de la misma orden que la recepción (pista `compras_linea_ajena`); unidad y factor (1.4.10): si `new.unidad` es la de la línea de la orden, `new.factor := ` el factor de esa línea; si es la unidad base del producto, el factor es 1; otra unidad, 23514 pista `compras_unidad_recepcion`; `cantidad > 0` y decimales de la unidad, y `cantidad × factor` en los decimales de la unidad base (`compras_decimales_base`); normaliza `lote_codigo` (mayúsculas, sin espacios); `lote_vencimiento` solo con lote (pista `compras_vencimiento`). El seguimiento lo valida Existencias al publicar: la columna `seguimiento` solo existe con `24-inventario.sql`.
- Grants por columna: `insert (id, recepcion_id, orden_linea_id, orden, unidad, cantidad, lote_codigo, lote_vencimiento, creado_via)`, `update (orden, unidad, cantidad, lote_codigo, lote_vencimiento)`, `select`, `delete`.
- Índices: `(recepcion_id, orden)`, `(orden_linea_id)`.

### 2.6 Estados, transiciones y series

`compras_orden`:

| Clave | Nombre | Categoría | Inicial |
|---|---|---|---|
| `borrador` | Borrador | `borrador` | sí |
| `por_aprobar` | Por aprobar | `en_curso` | |
| `aprobada` | Aprobada | `aprobado` | |
| `recibida_parcial` | Recibida en parte | `en_curso` | |
| `recibida` | Recibida | `hecho` | |
| `cerrada` | Cerrada | `hecho` | |
| `anulada` | Anulada | `anulado` | |

| Desde | Hacia | Permiso | Quién la hace |
|---|---|---|---|
| `borrador` | `por_aprobar` | `edit_compras` | Emitir con total sobre el umbral |
| `borrador` | `aprobada` | `edit_compras` | Emitir sin umbral o con total que no lo supera |
| `por_aprobar` | `aprobada` | `aprobar_compras` | Aprobar |
| `por_aprobar` | `borrador` | `aprobar_compras` | Devolver (decisión 11.6) |
| `por_aprobar` | `anulada` | `edit_compras` | Anular |
| `aprobada` | `anulada` | `edit_compras` | Anular sin recepciones publicadas |
| `aprobada` | `recibida_parcial` | `recibir_compras` | Publicar una recepción |
| `aprobada` | `recibida` | `recibir_compras` | Ídem |
| `recibida_parcial` | `recibida` | `recibir_compras` | Ídem |
| `recibida` | `recibida_parcial` | `recibir_compras` | Anular una recepción |
| `recibida` | `aprobada` | `recibir_compras` | Ídem |
| `recibida_parcial` | `aprobada` | `recibir_compras` | Ídem |
| `recibida_parcial` | `cerrada` | `edit_compras` | Cerrar con pendiente |
| `recibida` | `cerrada` | `edit_compras` | Cerrar |

`compras_recepcion`: `borrador` (Borrador, `borrador`, inicial), `publicada` (Publicada, `hecho`), `anulada` (Anulada, `anulado`); `borrador → publicada` y `publicada → anulada`, ambas con `recibir_compras`.

Los dos catálogos se siembran con `on conflict do nothing` y el archivo comprueba después que son exactamente esos (si alguien sembró otra cosa, aborta).

Series (`on conflict do nothing`, `con_huecos`, reinicio `nunca`, relleno 5): `compras_orden` `OC-`, `compras_recepcion` `RC-`. El archivo comprueba modo y reinicio y aborta si no coinciden.

## 3. Permisos y RLS

### 3.1 Registro

| Clave | Etiqueta | Qué da |
|---|---|---|
| `app_compras` | Ver Compras | Ver el módulo, órdenes con precios y totales, recepciones; leer el catálogo (`productos_puede_leer()` ya incluye `compras`) y los terceros (`terceros_puede_leer()`, por `depende`) |
| `edit_compras` | Crear y editar órdenes de compra | Borradores de órdenes y sus líneas; emitir; anular; cerrar |
| `aprobar_compras` | Aprobar órdenes de compra | Aprobar y devolver órdenes por aprobar |
| `recibir_compras` | Recibir órdenes de compra | Borradores de recepciones y sus líneas; publicar y anular recepciones |

- Ninguno es solo-admin. Un administrador los tiene todos por `has_perm`; la regla de autoaprobación lo alcanza igual que a cualquiera (D-9 c).
- Escribir exige leer (`app_compras`), como en los demás módulos.
- Con Existencias activo, quien recibe necesita además `app_inventario` (para elegir la bodega y porque la base lo exige, como `inventario_publicar`) y `publicar_inventario` (1.4.8, decisión 11.2).
- Los cuatro van también en `src/types.ts` (catálogo del shell, con descripción).

Entrada que reemplaza a `planeado('compras', …)` en `src/lib/modulos.ts`:

```ts
{
  slug: 'compras',
  nombre: 'Compras',
  icono: 'compras',
  ruta: '/compras',
  estado: 'disponible',
  permisos: [
    { clave: 'app_compras', etiqueta: 'Ver Compras' },
    { clave: 'edit_compras', etiqueta: 'Crear y editar órdenes de compra' },
    { clave: 'aprobar_compras', etiqueta: 'Aprobar órdenes de compra' },
    { clave: 'recibir_compras', etiqueta: 'Recibir órdenes de compra' },
  ],
  widgets: [],
  acciones: [],
  tablas: [
    'compras_ordenes', 'compras_ordenes_lineas', 'compras_ordenes_impuestos',
    'compras_recepciones', 'compras_recepciones_lineas',
  ],
  sql: '29-compras.sql',
  depende: ['productos', 'terceros'],
  integra: ['inventario'],
  puentes: { inventario: ['29b-compras-inventario.sql'] },
  conectores: [],
  limites: {},
}
```

`puentes` es un campo nuevo del tipo `Modulo` (7.1). Si el icono `compras` no existe en el shell, se dibuja uno de línea o se usa `productos` y se anota.

### 3.2 Políticas, tabla por tabla

Todas `to authenticated`, cada función envuelta en `(select …)`, más `modulo_compras` y `exigir_mfa` (restrictivas). Nada para `anon`. Abreviaturas: **ver** = `puede_ver_app('compras')`; **edit** = `has_perm('edit_compras') and` ver; **recibir** = `has_perm('recibir_compras') and` ver; **ob(x)** = la orden `x` está en `borrador`; **rb(x)** = la recepción `x` está en `borrador`.

| Tabla | select | insert | update | delete |
|---|---|---|---|---|
| `compras_ordenes` | ver | edit and `estado = 'borrador'` | edit and `estado = 'borrador'` en `using` y `with check` | edit and `estado = 'borrador'` (y la guarda de 09c) |
| `compras_ordenes_lineas` | ver | edit and ob(`orden_id`) | lo mismo en `using` y `with check` | edit and ob(`orden_id`) |
| `compras_ordenes_impuestos` | ver | sin política ni grant | sin política ni grant | sin política ni grant |
| `compras_recepciones` | ver | recibir and `estado = 'borrador'` | recibir and `estado = 'borrador'` en `using` y `with check` | recibir and `estado = 'borrador'` |
| `compras_recepciones_lineas` | ver | recibir and rb(`recepcion_id`) | lo mismo | recibir and rb(`recepcion_id`) |

En prosa:

- Precios y totales los ve todo el que tiene `app_compras`, también quien solo recibe. `ver_costos` de Existencias no los cierra: el precio de compra es el documento que se envía al proveedor (decisión 11.1, antes del paso 2).
- Una orden devuelta a borrador vuelve a ser editable y borrable; si ya tenía número, borrarla deja un hueco en `OC-`, que la serie admite.
- La fila de la orden trae `created_by`, `emitida_por`, `aprobada_por` y los demás autores para todo el que ve Compras. Se acepta, como en Existencias.
- Grants: `revoke all … from anon, authenticated` en las cinco; los de 2.1 a 2.5 a `authenticated`; `service_role`: `select` en las cinco, `insert, update, delete` sin `truncate` sobre órdenes, líneas, recepciones y líneas de recepciones por columna, sin las columnas «sin grant» de 2.1 a 2.5 y sin `estado`; nada de escritura sobre `compras_ordenes_impuestos`. La service role no emite ni publica: las definer exigen sesión.
- El bloque final del archivo aborta si alguna de las cinco queda sin RLS, sin `modulo_compras` o sin `exigir_mfa`; si `authenticated` tiene `update` sobre `estado`, `numero`, totales, `umbral_aprobacion`, `aprobacion`, `editores`, `autores`, los rastros de emisión, aprobación, devolución, cierre y anulación, `cantidad_recibida_base`, `subtotal`, `porcentaje_impuesto`, `mueve_existencias` o `entrada_id`, o escritura sobre `compras_ordenes_impuestos`; o si alguna función de trigger es ejecutable por la API.

## 4. Funciones de base

### 4.1 Cuáles son `security definer` y por qué

| Función | Tipo | Por qué |
|---|---|---|
| `compras_orden_cambiar(p_id uuid, p_accion text, p_version text, p_motivo text default null)` | **definer** | Escribe estado, número, totales, desglose y rastros, que la API no escribe; pide `series_siguiente` (solo service role y definer, PP-DEC-25) y `terceros_rol_asegurar` (solo el dueño) |
| `compras_recepcion_cambiar(p_id uuid, p_accion text, p_motivo text default null)` | **definer** | Escribe lo recibido, el estado de la orden y de la recepción; llama al puente de Existencias |
| `compras_aprobadores(p_excluir uuid[])` | invoker, solo el dueño | Cuenta los miembros que pueden aprobar de verdad, sin los de `p_excluir` (4.3), leyendo `user_roles` y `roles` sin la RLS de quien llama; la llama la definer |
| `compras_orden_validar()`, `compras_orden_linea_validar()`, `compras_recepcion_validar()`, `compras_recepcion_linea_preparar()`, `compras_recepcion_linea_validar()` | trigger, invoker | Leen lo que quien escribe ya puede leer |
| `compras_inventario_desactivar_guardia()` | trigger, invoker, solo el dueño; en el 29b | Impide desactivar Existencias con recepciones que lo movieron (7.4) |
| `compras_orden_desglose(p_id uuid)`, `compras_orden_huella(p_id uuid)`, `compras_ordenes_buscar(…)`, `compras_pendiente(p_orden uuid)` | invoker | La RLS de quien llama decide filas |

Las dos definer comprueban en este orden y, si algo falta, fallan con 42501 (pista `compras_sin_permiso`) sin dejar rastro: `auth.uid()` no nulo; `has_modulo('compras')`; `puede_ver_app('compras')`; el permiso de la acción (tabla de 4.2 y 4.4); `mfa_ok()`. Una acción desconocida: 22023, pista `compras_accion`. Grant de `execute` a `authenticated`; `revoke` de `public` y `anon`. Fijan `lock_timeout = '3s'` y relanzan 55P03 y 40P01 con pista `compras_ocupado`.

Cadena de privilegios dentro de la definer, como en Existencias (4.1 de `inventario.md`): todo lo que llaman corre como el dueño; `aplicar_transicion` es invoker y su `update` no pasa por la RLS de la orden; lo sustituyen el `for update` con el estado ya comprobado y `has_perm`, que lee `auth.uid()` de la sesión, así que la transición vuelve a exigir el permiso del catálogo a quien llamó. La fila `estados.transicion` va a `audit_log` con la sesión y está exenta del freno por la pila (`02b`).

### 4.2 `compras_orden_cambiar`

```text
compras_orden_cambiar(p_id uuid, p_accion text, p_version text, p_motivo text default null) returns text  -- el número
language plpgsql security definer set search_path = public, pg_temp set lock_timeout = '3s'
```

| Acción | Permiso | Desde | Hacia | Motivo |
|---|---|---|---|---|
| `emitir` | `edit_compras` | `borrador` | `por_aprobar` o `aprobada` | no |
| `aprobar` | `aprobar_compras` | `por_aprobar` | `aprobada` | no |
| `devolver` | `aprobar_compras` | `por_aprobar` | `borrador` | 3 a 300 |
| `anular` | `edit_compras` | `por_aprobar`, `aprobada` | `anulada` | 3 a 300 |
| `cerrar` | `edit_compras` | `recibida_parcial`, `recibida` | `cerrada` | 3 a 300 en `recibida_parcial`; opcional en `recibida` |

Un motivo que falta o no cabe: 22023, pista `compras_motivo`. `p_version` nula o vacía: 22023, pista `compras_version`. En todas, primero `select … from compras_ordenes where id = p_id for update`; si no existe o no está en el estado de origen, 40001 pista `estados_conflicto`. En emitir, después de bloquear también las líneas (paso 2); en las demás, enseguida (fuera de borrador las líneas no cambian): `compras_orden_huella(p_id)` calculada como dueño debe ser igual a `p_version`; si no, 40001 pista `compras_version_cambio` («otra persona cambió esta orden; recarga para ver sus cambios»).

**Emitir**, después del bloqueo de la orden:

1. Fecha no futura (pista `compras_fecha_futura`, 22023); `perform bloqueo_exigir(fecha, 'global')`.
2. Líneas `for update` en orden `(orden, id)`: al menos una (`compras_sin_lineas`), como mucho `TOPE_LINEAS` (500 como máximo, 1.4 y reglas para agentes; menos si el caso 24.32 lo pide; `compras_lineas_tope`); todas con precio (`compras_sin_precio`, con los códigos). Con las líneas bloqueadas, la huella contra `p_version`.
3. Productos de las líneas `for share` en orden de `id`: no archivados (`compras_producto_archivado`) y comprables (`compras_no_comprable`), con los códigos. Tercero `for share`: no archivado (`compras_tercero_archivado`).
4. Moneda: cada `precio_unitario_moneda` es la `moneda_base` vigente (`compras_moneda`).
5. Refresca la copia del tercero (`update … set tercero_nombre = null`, decisión 11.9) mientras la orden sigue en borrador.
6. Desglose con `compras_orden_desglose(p_id)` (5.1): borra las filas de `compras_ordenes_impuestos` de la orden e inserta las nuevas; escribe `subtotal`, `impuestos`, `total` con la moneda base.
7. Umbral (5.3): lee `instalacion.ajustes #> '{compras,umbral_aprobacion}'`. `hacia := 'por_aprobar'` si hay umbral y `total > umbral`; si no, `'aprobada'` con `aprobacion = 'automatica'`. Escribe `umbral_aprobacion` (nulo sin umbral).
8. `numero := coalesce(numero, series_siguiente('compras_orden', fecha))`; `emitida_en`, `emitida_por`; `autores :=` los distintos de `created_by`, `editores`, `created_by` y `updated_by` de cada línea, y quien emite.
9. `perform terceros_rol_asegurar(tercero_id, 'proveedor')` (rol a demanda al emitir, 9.7 de `terceros.md`).
10. `perform aplicar_transicion('compras_orden', p_id, 'borrador', hacia)`.

**Aprobar**: `v_propia := auth.uid() = any (autores)`. No basta con `created_by` y `emitida_por`: un aprobador con `edit_compras` podría cambiar precios en el borrador de otro y luego aprobarlo. Quitar una línea no deja autor (la fila desaparece); se acepta porque solo baja el total, y el desglose que ve el aprobador es el emitido. Si `v_propia` y `compras_aprobadores(autores) > 0` (hay un aprobador que no es autor): 42501 pista `compras_autoaprobacion` («otro aprobador debe aprobar esta orden»). Si `v_propia` y no hay otro: `aprobacion = 'autoaprobada'`. Con un solo autor es la regla de la directora (1.3, valor 3: prohibida si hay más de un aprobador); con varios autores evita que una orden quede sin nadie que pueda aprobarla cuando todos los aprobadores la editaron. Si no: `'aprobador'`. `aprobada_en`, `aprobada_por`; transición `por_aprobar → aprobada`.

**Devolver**: borra el desglose, pone en nulo los tres totales, `umbral_aprobacion`, `aprobacion` y `autores` (`editores` se conserva: quien editó en cualquier vuelta sigue siendo autor); `devuelta_*` con el motivo; transición `por_aprobar → borrador`. El número y la emisión anterior se conservan hasta la siguiente emisión.

**Anular**: sin `bloqueo_exigir` (1.4.11, decisión 11.11); ninguna recepción publicada de la orden y todo `cantidad_recibida_base` en cero (si no, 23514 `compras_orden_con_recepciones`); `anulada_*`; transición. Las recepciones en borrador quedan y ya no se publican.

**Cerrar**: en `recibida_parcial` con motivo; `cerrada_*`; transición. Lo pendiente queda cancelado: no hay columna de cancelado porque el estado lo dice (`cantidad_base − cantidad_recibida_base` de una orden cerrada es lo que no llegó).

### 4.3 `compras_aprobadores` y el umbral

- `compras_aprobadores(p_excluir uuid[] default '{}') returns int`, `language sql stable`, invoker, solo el dueño: cuántos usuarios fuera de `p_excluir` pasan las dos comprobaciones de permiso de la definer al aprobar, `has_perm('aprobar_compras')` y `puede_ver_app('compras')`, con las mismas reglas de `00-base` y `04`: un usuario cuenta si tiene el rol `admin`, o si algún rol suyo da `aprobar_compras` y alguno (el mismo u otro) da `app_compras`. `count(distinct user_id)` sobre `user_roles join roles`. Quien tiene `aprobar_compras` sin `app_compras` no puede aprobar y no cuenta: si contara, una orden con un único aprobador real quedaría sin nadie que la apruebe. El módulo activo y `mfa_ok()` son iguales para todos o del momento, y no entran.
- Umbral: clave ausente o `null` en JSON es «sin aprobación por monto» (como `bloqueos` sin filas). Un número JSON entre 0 y el máximo de `importe` es el umbral. Cualquier otro valor (texto, negativo, fuera de rango) falla cerrado: umbral 0, toda orden con total mayor que cero pasa por aprobación. Una regla y un solo lugar: la acción `emitir`.

### 4.4 `compras_recepcion_cambiar`

```text
compras_recepcion_cambiar(p_id uuid, p_accion text, p_motivo text default null) returns text  -- el número
language plpgsql security definer set search_path = public, pg_temp set lock_timeout = '3s'
```

Las dos acciones exigen `recibir_compras`.

**Publicar** (`p_accion = 'publicar'`). Primero todos los bloqueos de Compras, en el orden de la sección 6; después se lee y se calcula.

1. Recepción `for update`, en `borrador` (si no, 40001 `estados_conflicto`).
2. Orden `for update`, en `aprobada` o `recibida_parcial` (si no, 23514 `compras_orden_no_recibe`; si está `cerrada`, la misma pista con el estado).
3. Fecha: no futura (`compras_fecha_futura`), no anterior a la de la orden (`compras_fecha_orden`); `bloqueo_exigir(fecha, 'global')`.
4. Líneas de la recepción `for update` en `(orden, id)`: al menos una (`compras_sin_lineas`), como mucho `TOPE_LINEAS`; cada una de una línea de esta orden y con el mismo producto (`compras_linea_ajena`; el trigger ya lo exige, la publicación lo repite), y con el factor de la línea de la orden o 1 en la unidad base (`compras_unidad_recepcion`, 1.4.10).
5. Líneas de la orden `for update`, todas las de la orden, en orden de `id`. Después, los productos de las líneas de la recepción `for share` en orden de `id`: el tipo (`bien` o `servicio`) que decide el paso 7 no cambia hasta el final.
6. Sobre-recepción: por línea de la orden, `cantidad_recibida_base + Σ cantidad_base` de las líneas de la recepción `<= cantidad_base` de la línea de la orden; si no, 23514 pista `compras_sobre_recepcion` con los códigos (decisión 11.3).
7. Existencias: `v_mueve := has_modulo('inventario')` y alguna línea de un producto `bien`. Si `v_mueve`:
   - el puente está instalado: `to_regprocedure('public.inventario_entrada_externa(text,uuid,uuid,date,jsonb,text)')` no nulo y la llave `compras_recepciones_bodega_id_fkey` existe; si no, 55000 pista `compras_puente_pendiente` («aplica el puente con modulos.mjs --activar compras»);
   - `puede_ver_app('inventario')` y `has_perm('publicar_inventario')`, lo mismo que exige `inventario_publicar`; si falta uno, 42501 `compras_sin_permiso_existencias`;
   - `bodega_id` no nulo (`compras_sin_bodega`);
   - `total_moneda` de la orden igual a `instalacion.moneda_base` (si no, 23514 `compras_moneda`): si la moneda base cambió después de emitir, el precio de la orden no se puede pasar como costo sin convertir, y `inventario_linea_costo_validar` lo reetiquetaría con la moneda nueva porque `p_lineas` no lleva moneda. La salida es anular la orden y duplicarla.
8. `numero := series_siguiente('compras_recepcion', fecha)`.
9. Si `v_mueve`: arma `p_lineas` con las líneas de productos `bien`, en su orden: `producto_id`, `unidad` = unidad base del producto, `cantidad` = `cantidad_base`, `lote`, `vencimiento` y `costo_unitario = round(precio_unitario / factor, 4)` con el precio y el factor de la línea de la orden (1.4.10). `entrada_id := inventario_entrada_externa('compras', p_id, bodega_id, fecha, p_lineas, orden.numero || ' · ' || numero)`. Las reglas de Existencias (bodega interna y activa, lote o serie según el seguimiento, serie unitaria, fecha de bloqueo) fallan con sus propias pistas y deshacen todo. `mueve_existencias := v_mueve`.
10. Por línea de la orden, `cantidad_recibida_base += Σ` (el trigger de líneas no se dispara con esa columna, 2.2).
11. `publicada_en`, `publicada_por`; `aplicar_transicion('compras_recepcion', p_id, 'borrador', 'publicada')`.
12. Estado de la orden (1.4.5): si cambia, `aplicar_transicion('compras_orden', orden_id, desde, hacia)`.

**Anular** (`p_accion = 'anular'`, motivo de 3 a 300):

1. Recepción `for update` en `publicada`; orden `for update` en `recibida_parcial` o `recibida` (en `cerrada`: 23514 `compras_orden_cerrada`).
2. `bloqueo_exigir(fecha de la recepción, 'global')`.
3. Si `mueve_existencias`: `has_modulo('inventario')` (si no, 42501 `compras_existencias_inactivo`: la mercancía entró y no puede salir sin Existencias; la guarda del 29b ya impide llegar a este caso, 7.4, y esto queda como defensa), el puente instalado, `puede_ver_app('inventario')` y `has_perm('publicar_inventario')` como al publicar; `perform inventario_anular_externa('compras', p_id, p_motivo)`. Si la mercancía ya salió, Existencias falla con `inventario_sin_existencias` y nada cambia.
4. Líneas de la orden `for update`; `cantidad_recibida_base -= Σ`.
5. `anulada_*`; `aplicar_transicion('compras_recepcion', p_id, 'publicada', 'anulada')`; estado de la orden recalculado y transición si cambia.

Nada de lo anterior confía en el cliente: todo se lee de las tablas bajo bloqueo.

### 4.5 Funciones de consulta (invoker)

```text
compras_orden_desglose(p_id uuid)
returns table (impuesto text, impuesto_nombre text, impuesto_tipo text, porcentaje numeric,
               base numeric, valor numeric, moneda text)
language sql stable security invoker
```

- Agrupa las líneas de la orden por `(impuesto, porcentaje_impuesto)` con la fórmula de 5.1; ignora las líneas sin precio. Es la única definición del cálculo: la usan emitir (como dueño) y la pantalla en borrador (con la RLS de quien mira).

```text
compras_orden_huella(p_id uuid) returns text
language sql stable security invoker
```

- `md5` del texto de la fila de la orden y de `string_agg(l::text, ',' order by l.id)` de sus líneas, con `timezone`, `datestyle` e `intervalstyle` fijos en la función. Cambia con cualquier edición de cabecera o de línea, con un alta o un borrado de línea (cambia la lista), con cada emisión, devolución o transición y con cada recepción que suma a las líneas, también dentro de una misma transacción: `updated_at` es `now()`, fijo en toda ella, y por eso no basta (lo mostró el caso 24.36, que corre en una sola transacción). La pantalla la lee con la orden y la manda como `p_version` (1.4.13); la definer la calcula como dueño sobre las mismas filas que ve quien tiene `app_compras`, porque la política de `select` de órdenes y líneas es la misma para todos.

```text
compras_ordenes_buscar(p_q text default null, p_estado text default null, p_tercero uuid default null,
                       p_fecha_desde date default null, p_fecha_hasta date default null,
                       p_por_recibir boolean default false, p_limite int default 50, p_desde int default 0)
returns table (fila public.compras_ordenes, avance numeric, total_filas bigint)
language sql stable security invoker
```

- `p_q` busca en número, referencia y `tercero_nombre` (escape de `\ % _`). `p_por_recibir` es `estado in ('aprobada', 'recibida_parcial')`. `avance` es `Σ min(cantidad_recibida_base, cantidad_base) / Σ cantidad_base` de las líneas, en porcentaje con un decimal. Orden: `fecha desc, numero desc nulls first`. Tope 200 por página.

```text
compras_pendiente(p_orden uuid)
returns table (orden_linea_id uuid, producto_id uuid, producto_codigo text, producto_nombre text,
               producto_tipo text, unidad text, factor numeric, cantidad numeric, cantidad_base numeric,
               recibida_base numeric, en_borradores_base numeric, pendiente_base numeric, pendiente numeric,
               unidad_recibir text, cantidad_recibir numeric)
language sql stable security invoker
```

- `pendiente_base = cantidad_base − recibida_base`; `pendiente` en la unidad de la línea (`pendiente_base / factor`, redondeado a los decimales de la unidad). `unidad_recibir` y `cantidad_recibir` son lo que propone Recibir: la unidad de la línea y `pendiente` si `pendiente × factor = pendiente_base` exacto y la unidad sigue con conversión y sin archivar; si no, la unidad base y `pendiente_base` (1.4.10). `en_borradores_base` suma lo que está en recepciones en borrador de la misma orden: la pantalla avisa, no bloquea (la base bloquea al publicar). La usan el botón Recibir y la pantalla de la recepción.

### 4.6 Interfaz de Existencias para otros módulos (`24b-inventario-externa.sql`)

Implementa el contrato de 4.8 de `inventario.md` con el cambio de 1.4.6.

```text
inventario_entrada_externa(p_origen text, p_origen_id uuid, p_bodega uuid, p_fecha date,
                           p_lineas jsonb, p_referencia text default null) returns uuid
inventario_anular_externa(p_origen text, p_origen_id uuid, p_motivo text) returns void
language plpgsql security invoker set search_path = public, pg_temp set lock_timeout = '3s'
-- revoke execute … from public, anon, authenticated, service_role
```

Entrada externa:

1. `has_modulo('inventario')` (si no, 42501 `inventario_externa_inactivo`); `p_origen in ('compras', 'ventas')` (22023).
2. Idempotencia por `(origen, origen_id)` con el índice único existente: si hay un documento `publicado`, devuelve su `id` sin hacer nada; si lo hay en otro estado, 23514 `inventario_externa_estado`.
3. Inserta el documento `entrada` con `origen`, `origen_id`, `bodega_id`, `fecha`, `referencia` y `creado_via = 'regla'`. Lo validan sus triggers (bodega interna y activa); `created_by` es la sesión.
4. Por cada elemento de `p_lineas`, en orden: inserta la línea (`productos_aplicar_linea` copia producto y factor; `inventario_linea_validar` exige bien, lote o serie y decimales) y su costo en `inventario_lineas_costos`.
5. `perform inventario_aplicar(id, false, null)`: misma fecha de bloqueo, mismo bloqueo por producto, misma serie `inventario_entrada` y la transición con el permiso `publicar_inventario` de la sesión (1.4.8). Devuelve el `id`.

Anular externa: busca el documento `publicado` de `(p_origen, p_origen_id)` (si no hay, 23514 `inventario_externa_no_existe`) y llama `inventario_aplicar(id, true, p_motivo)`. No fija ninguna marca.

Guarda (1.4.9): trigger `inventario_externa_guardia` (función `inventario_externa_guardia()`, BEFORE UPDATE, invoker, `set search_path = public, pg_temp`, `revoke execute … from public, anon, authenticated, service_role`, como las demás de trigger de Existencias; sin `search_path` la comprobación 30 la daría por DIFIERE) sobre `inventario_documentos`. Si `old.origen <> 'manual'` y `new.estado = 'anulado'` y `old.estado <> 'anulado'`:

1. Si existe en `pg_proc` una función `inventario_anular_externa` fuera de `public`, 42501 pista `inventario_origen_externo` con « (sin paso: hay una función inventario_anular_externa fuera de public)».
2. `get diagnostics v_pila = pg_context`; si `v_pila ~ '\n[^\n\t" ]+ [^\n\t" ]+ (public\.)?inventario_anular_externa\(text,uuid,text\) [^\n"]* [0-9]+ '` (una línea de marco que no es la primera: empieza en la columna 0 con dos palabras, «PL/pgSQL function» o «función PL/pgSQL» según `lc_messages`, sigue con la función y su firma exactas y lleva el número de línea), deja pasar. El texto de una sentencia de varias líneas entra en la pila tal cual: con la expresión anterior (O16d), un comentario sangrado dentro de la sentencia que nombrara la firma casaba; ahora no casa, como tampoco una homónima con otra firma (caso 24.45).
3. Si no, 42501 pista `inventario_origen_externo` («se anula desde el documento que la creó»).

Es el criterio de `02b-auditoria-freno.sql` (líneas 23 a 44 y su trigger): la pila no la puede fabricar la sesión, una sentencia que cite el nombre aparece entre comillas y no casa, y una homónima en otro esquema cierra el paso. A diferencia de una variable de sesión (`set_config(…, true)`) o una tabla temporal, no hay nada que una función ejecutable por la API pueda dejar puesto: aunque exista o aparezca una que llame `set_config` con texto del cliente, la guarda no lo lee. Y `inventario_anular_externa` solo la ejecuta el dueño, así que en la pila solo aparece bajo la definer de Compras. Su nombre va antes de `zy_estados_guardia` y `zz_contrato_sellar`. Lo prueba el caso 24.24.

El bloque 0 de `24b` exige `24-inventario.sql` (`inventario_aplicar`, columnas `origen` y `origen_id`, índice único). Su verificación final comprueba que las dos funciones y la de la guarda existen, son invoker, tienen `search_path` y no las ejecuta ningún rol de la API, que la guarda está activa y que su código nombra `pg_context` y no nombra `current_setting` ni `set_config`. En `verificar.sql`, la comprobación 30 suma `public.inventario_externa_guardia()`, `public.inventario_entrada_externa(text,uuid,uuid,date,jsonb,text)` y `public.inventario_anular_externa(text,uuid,text)` a la lista de firmas que no ejecutan `authenticated` ni `service_role` (paso 3).

## 5. Totales e impuestos

### 5.1 Fórmula

Todo importe con `round` de Postgres (mitad lejos de cero) y la moneda base.

| Qué | Cálculo |
|---|---|
| Subtotal de la línea | `round(cantidad × precio_unitario, 2)`, en la unidad de la línea |
| Base de una clase | `Σ subtotal` de las líneas con esa `(impuesto, porcentaje_impuesto)` |
| Valor de una clase | `round(base × porcentaje / 100, 2)` |
| Subtotal de la orden | `Σ subtotal` de las líneas |
| Impuestos de la orden | `Σ valor` del desglose |
| Total | `subtotal + impuestos` |

- Dos decimales aunque `importe` guarde cuatro: es la precisión con que se escribe una orden y una factura en la moneda base (decisión 11.5).
- Las clases exentas o excluidas (porcentaje 0) aparecen en el desglose con su base y valor 0: la factura del proveedor las discrimina igual.
- El tipo de la clase (`iva`, `inc`, `otro`) solo se copia: todas se calculan como porcentaje sobre la base. El impuesto al consumo de una compra no es descontable; quien lo lea (Facturación, Contabilidad) usa el tipo.

### 5.2 Ejemplo

| Línea | Cantidad | Unidad | Precio | Subtotal | Clase |
|---|---|---|---|---|---|
| 1 | 10 | und | 12 345,67 | 123 456,70 | IVA 19 % |
| 2 | 3 | caja (factor 12) | 99 999,99 | 299 999,97 | IVA 19 % |
| 3 | 2,5 | kg | 4 000,00 | 10 000,00 | Excluido 0 % |

| Clase | Base | Valor |
|---|---|---|
| IVA 19 % | 423 456,67 | 80 456,77 |
| Excluido 0 % | 10 000,00 | 0,00 |

Subtotal 433 456,67; impuestos 80 456,77; total 513 913,44. Por línea, el IVA habría sido 23 456,77 + 56 999,99 = 80 456,76: un centavo menos. Por eso el desglose es por clase (1.4.3).

### 5.3 Umbral

- Se compara con el **total** (impuestos incluidos), estrictamente mayor: un total igual al umbral no pasa por aprobación.
- El umbral queda copiado en la orden al emitir: si el administrador lo cambia después, las órdenes por aprobar siguen su regla y la comprobación 57 la lee de la orden.

### 5.4 Costo de la entrada

- Costo por unidad base = `round(precio_unitario / factor, 4)` con el precio y el factor de la línea de la orden. Ejemplo: la línea 2 da `99 999,99 / 12 = 8 333,3325` exacto; recibir 3 cajas son 36 und y la entrada vale `36 × 8 333,3325 = 299 999,97`, el subtotal de la línea.
- Con un precio que no se divide exacto, el valor de la entrada difiere del subtotal en el redondeo: 1 caja de 12 a 100,00 da 8,3333 por und y una entrada de 99,9996. La diferencia es como mucho 0,00005 por unidad base recibida. Se acepta: el costo promedio de Existencias trabaja a 4 decimales (6.3 de `inventario.md`).
- El costo es el precio sin IVA (decisión 11.4: recomendada, pendiente de confirmar con el asesor contable antes del primer documento real).
- El costo lo pone la definer desde la orden, sin `ver_costos` de quien recibe (1.4.12).
- Una línea de servicio no entra en Existencias y no tiene costo de inventario.

## 6. Concurrencia

Lo que se protege: dos recepciones a la vez contra la misma orden (sobre-recepción), una recepción contra una orden que se cierra o se anula, una línea que entra en un borrador mientras se emite o se publica, y dos aprobadores a la vez.

Orden de bloqueo, siempre el mismo:

- Orden: orden (`for update`), líneas de la orden (`for update`, por `orden, id`), productos y tercero (`for share`).
- Recepción: recepción (`for update`), orden (`for update`), líneas de la recepción (`for update`), líneas de la orden (`for update`, por `id`), productos de la recepción (`for share`, por `id`; 4.4 paso 5), al publicar la fila `inventario` de `modulos_instalacion` (`for share`) y después los de Existencias dentro de `inventario_aplicar` (documento, líneas, bodegas y productos, costos por `producto_id`, lotes, saldos).

Ninguna función toma la orden antes que una recepción: la recepción siempre va primero.

- **Dos recepciones de la misma orden.** Cada una bloquea su recepción y luego pide la orden `for update`: la segunda espera a que la primera confirme y relee `cantidad_recibida_base` ya sumado. La comprobación de sobre-recepción (4.4 paso 6) corre con la orden y sus líneas bloqueadas, así que dos recepciones de 6 contra 10 pedidos no pasan las dos: la segunda falla con `compras_sobre_recepcion`.
- **Recepción y cierre o anulación de la orden.** Las dos toman la orden `for update`: si el cierre llega primero, la recepción ve `cerrada` y falla; si la recepción llega primero, el cierre ve el estado nuevo. Anular la orden exige que no haya recepciones publicadas, comprobado con la orden bloqueada.
- **Líneas y documento.** El trigger de líneas de la orden toma la orden `for share`; el de líneas de la recepción, la recepción `for share`. Emitir y publicar las piden `for update` antes de leer líneas. Si la línea llega primero, la publicación espera y la incluye; si la publicación llega primero, la línea ve otro estado y falla (`compras_no_borrador`). Un cruce entre el bloqueo de fila de una línea que se borra y el de la publicación sale como 40P01 y se relanza con `compras_ocupado`, sin trabajo a medias.
- **Dos aprobadores.** Los dos piden la orden `for update`; el segundo ve `aprobada` y recibe 40001.
- **Aprobar lo que ya cambió.** Si la orden se devuelve, se edita y se reemite mientras el aprobador la tiene abierta, sigue en `por_aprobar` pero su huella es otra: la aprobación compara `p_version` con la orden bloqueada y falla con 40001 `compras_version_cambio` (1.4.13). Lo mismo al emitir líneas que otro cambió después de que quien emite vio el total.
- **Activaciones a la vez.** `--activar compras` y `--activar inventario` en dos consolas: el bloqueo asesor de `modulos.mjs` deja correr una; la otra sale sin cambiar nada y, al repetirla, lee los activos con la primera ya marcada y aplica el puente (7.2). El 29b toma su propio bloqueo dentro de su transacción (7.4).
- **Producto y tercero.** Emitir los lee `for share`, que choca con el `update` que los archiva: quien llega segundo espera y relee.
- **Publicar mientras se desactiva Existencias** (O16d). Publicar toma la fila `inventario` de `modulos_instalacion` `for share` antes de leer si está activo, y lo relee en otra sentencia; el `update` o el `delete` que lo desactiva bloquea esa fila antes de disparar la guarda del 29b. Si la publicación llega primero, la desactivación espera a que confirme y su guarda, con una instantánea nueva, ve la recepción publicada y falla con `compras_existencias_vinculadas`; si la desactivación llega primero, la publicación espera y lee Existencias inactivo, y la recepción no mueve existencias. Se eligió el bloqueo de fila y no uno asesor porque cubre toda ruta que cambie la fila, también un `update` a mano en el SQL Editor, sin clave nueva; y `for share` no serializa dos publicaciones entre sí. Una sola sesión no puede provocar la carrera: la vigila la comprobación 59.
- **Existencias.** `inventario_aplicar` no toma filas de Compras, así que no hay ciclo entre los dos módulos. Dos recepciones de órdenes distintas con el mismo producto se serializan en `inventario_costos` del producto, como dos entradas manuales.
- **Fecha de bloqueo.** `bloqueo_exigir` toma el bloqueo asesor compartido (4.7 de `inventario.md`): un cierre de periodo espera a las emisiones y recepciones en curso.
- **Espera.** `lock_timeout` de 3 s en las dos definer y en las del puente; 55P03 y 40P01 salen con `compras_ocupado` («otra persona está trabajando sobre esta orden; inténtalo de nuevo»).
- La comprobación 59 exige estas guardas en el código, porque una carrera no se provoca en una sola sesión de la simulación.

## 7. Puente con Existencias (BL-01b)

### 7.1 Declaración en el registro

- El tipo `Modulo` de `src/lib/modulos.ts` suma `puentes?: Readonly<Record<string, readonly string[]>>`: por cada módulo de `integra` con el que hay archivos propios, la lista de archivos en orden de aplicación. Compras declara `{ inventario: ['29b-compras-inventario.sql'] }`. Una corrección posterior del puente (`29c-…`) se suma a la lista: si no, `archivosDeModulo` la tomaría por corrección de Compras y se aplicaría sin Existencias. El puente lo declara el módulo que llega después (el de número mayor), una sola vez por pareja.
- Reglas que vigila `modulos.test.ts`: toda clave de `puentes` está en `integra` del mismo módulo; la lista no está vacía ni repite archivos; cada archivo empieza por el número del `sql` del módulo seguido de una letra; existe en `supabase/esquema` si el módulo es `disponible`; la pareja no la declaran los dos módulos; el otro módulo no es `planeado` cuando el declarante es `disponible`.
- `docs/modulos.md` (regenerado) muestra la columna Puentes.

### 7.2 Cómo lo aplica el instalador

Cambios en `tools/instalar/modulos.mjs`:

- `archivosDeModulo(modulo)` sigue eligiendo los archivos del número del módulo, **sin** los que algún módulo del registro declara en una lista de `puentes`: el 29b ya no se aplica con el 29 sin más.
- Función nueva `puentesDe(slug, activos)`: por cada pareja que incluye `slug` y cuyo otro módulo está en `activos`, el otro módulo y la lista de archivos de puente. Recorre todas las declaraciones del registro (las propias de `slug` y las de otros que lo nombran).
- **Bloqueo de instalación.** `--activar`, `--desactivar` y `--limites` toman, con la conexión de `modulos.mjs` y antes de leer `modulos_instalacion`, `pg_try_advisory_lock(hashtext('bl.instalador.modulos'))` de sesión. Si no lo obtiene, «DIFIERE otra activación o desactivación está en curso; repítela cuando termine» y sale con 1 sin cambiar nada (falla cerrado, no espera). Con el bloqueo lee las filas, calcula `activos`, aplica y marca; lo suelta al final (`pg_advisory_unlock`, y el cierre de la conexión lo suelta igual si algo falla). Así dos activaciones a la vez, una de Compras y otra de Existencias, no pueden ver cada una a la otra inactiva: la segunda lee los activos después de que la primera marcó el suyo y aplica el puente. `--listar` no lo toma: solo lee.
- `--activar X`: aplica los archivos pendientes de X como hoy; después, por cada pareja de `puentesDe(X, activos ∪ {X})`, en orden de nombre: primero las correcciones pendientes del otro módulo (`pendientesDe(otro)`, que ya está activo, igual que si se corriera `--activar otro`), luego los archivos de puente pendientes, con `aplicarArchivo`. Así `--activar compras` en una instalación que tenía Existencias activo antes de existir el 24b aplica 29, 24b y 29b, en vez de fallar en el bloque 0 del 29b. Si algo falla, X no se marca activo (o queda con la corrección pendiente si ya lo estaba), con el mensaje «DIFIERE no se aplicó 24b-… (corrección de inventario, requisito del puente)» o «DIFIERE no se aplicó 29b-…»; repetir `--activar X` lo reintenta. Así un módulo nunca queda activo con su pareja activa y el puente sin aplicar.
- `aplicarArchivo` corre en otra conexión (`aplicar.mjs --archivo`), mientras `modulos.mjs` sostiene su bloqueo de sesión: por eso el puente usa otra clave (7.4); con la misma, la transacción del archivo esperaría a la conexión que la está esperando.
- `--listar`: por cada módulo activo, además de las correcciones, «puentes pendientes: …» de `puentesDe` con los activos, contando las correcciones del otro módulo que el puente necesita.
- `--desactivar` sigue igual en `modulos.mjs`, con el bloqueo: el puente aplicado se queda. Desactivar Existencias con recepciones publicadas que lo movieron lo impide la guarda del 29b (7.4), en la misma transacción que el `update` de `modulos_instalacion`; `modulos.mjs` muestra su mensaje y sale con 1.
- `aplicar.mjs` y `ensayar.mjs` no cambian. `ensayar.mjs` aplica todo lo pendiente por nombre (`24-`, `24b`, `25-`, `29-`, `29b`): el puente va después de sus requisitos. `aplicar.mjs --archivo 29b-…` a mano lo detiene el bloque 0 si falta alguno.
- La comprobación 58 detecta en `--verificar` una instalación con los dos módulos activos y el puente sin aplicar, y dice qué correr.

### 7.3 Órdenes de activación

| Caso | Qué pasa |
|---|---|
| Solo Compras | 29 aplicado; el 29b no (Existencias no está activo). Las recepciones solo cambian lo recibido; `mueve_existencias = false` |
| Existencias primero, Compras después | `--activar compras`: 29, las correcciones pendientes de Existencias (24b) y luego 29b |
| Compras primero, Existencias después | `--activar inventario`: 24 y 24b (correcciones del módulo), luego 29b |
| Existencias instalado pero inactivo; se activa Compras | El 29b no se aplica; al reactivar Existencias, `--activar inventario` lo aplica |
| Instalación con Existencias activo antes de existir el 24b | `--listar` muestra 24b como corrección pendiente de Existencias. Si Compras se activa ahora, `--activar compras` aplica 24b antes del 29b; si Compras ya estaba activo, `--activar inventario` o `--activar compras` aplican 24b y 29b. Mientras tanto la publicación falla con `compras_puente_pendiente` |
| Las dos activaciones a la vez | La que no obtiene el bloqueo sale con «otra activación o desactivación está en curso» sin cambiar nada; al repetirla ve a la primera activa y aplica el puente |
| Se desactiva Existencias con recepciones publicadas que lo movieron | `--desactivar inventario` (o `--desactivar productos --cascada`) falla con 23514 `compras_existencias_vinculadas` y nada cambia: primero se anulan esas recepciones, o Existencias sigue activo |
| Se desactiva Existencias sin recepciones que lo movieron | Se desactiva; desde ahí las recepciones solo cambian lo recibido, como en «Solo Compras» |
| El 29b falla | El módulo que se activaba queda inactivo; se corrige y se repite `--activar` |

### 7.4 `29b-compras-inventario.sql`

1. Bloque 0: como postgres; `perform pg_advisory_xact_lock(hashtext('bl.instalador.puente'))`, que serializa dos aplicaciones del archivo a la vez (dos instaladores, o `aplicar.mjs --archivo` a mano junto a `modulos.mjs`) y se suelta al confirmar; es otra clave que la de `modulos.mjs` (7.2). Con el bloqueo, exige `29-compras.sql` (`compras_recepciones`), `24-inventario.sql` (`inventario_bodegas`, `inventario_documentos`) y `24b-inventario-externa.sql` (las dos funciones). Aborta si una recepción tiene `bodega_id` o `entrada_id` que no existen en Existencias (no debería: sin la llave no se acepta `bodega_id`, 2.4, y sin puente no se publica con Existencias).
2. Llaves, con el bloqueo y leyendo `pg_constraint`: si `compras_recepciones_bodega_id_fkey` existe, es la esperada (`foreign key (bodega_id) references inventario_bodegas (id) on delete restrict`) y está validada (`convalidated`), no la toca; si existe con otra definición o `NOT VALID`, aborta (O16d); si no existe, la crea. Lo mismo para `compras_recepciones_entrada_id_fkey` hacia `inventario_documentos`. Índices con `create index if not exists` sobre las dos columnas. Sin `drop constraint`: dos aplicaciones nunca quitan la llave que puso la otra.
3. Guarda de desactivación (B3 de la revisión): función `compras_inventario_desactivar_guardia()` (trigger, invoker, `set search_path = public, pg_temp`, `revoke execute … from public, anon, authenticated, service_role`) y trigger `compras_inventario_desactivar_guardia` BEFORE UPDATE OR DELETE sobre `modulos_instalacion`. Si `old.slug = 'inventario'`, `old.activo` y la fila se borra o pasa a `activo = false`, y existe una recepción `publicada` con `mueve_existencias`, 23514 pista `compras_existencias_vinculadas` («hay recepciones de Compras que movieron existencias; anúlalas antes de desactivar Existencias»). Con Existencias inactivo, esas recepciones no se podrían anular y Compras seguiría publicando sin entrada sobre un inventario con historia. Se queda en el 29b porque solo tiene sentido con los dos módulos; sin puente no hay recepciones con `mueve_existencias`. La desactivación la hace quien instala con su conexión (PP-DEC-04), así que invoker basta. Contra una publicación en curso la protege el `for share` de la publicación sobre la misma fila (6, O16d).
4. Verificación final: la comprobación 58, con las llaves validadas.

No crea funciones de API ni políticas: la interfaz es de Existencias (`24b`) y la lógica de Compras (`29`). Por eso Ventas, con su propio puente, no dependerá de Compras.

### 7.5 Qué ve Existencias

- La entrada de una recepción es un documento `entrada` con `origen = 'compras'`, `origen_id` la recepción, `creado_via = 'regla'`, número `EN-` y `referencia` «OC-00012 · RC-00031». Su kardex y su costo son los de cualquier entrada.
- En la pantalla del documento (7.3 de `inventario.md`), Anular no se muestra para un documento con `origen` distinto de `manual`; en su lugar, un enlace a la recepción si el miembro ve Compras. La base lo cierra igual (1.4.9).

### 7.6 Lo que el puente no cubre

- La devolución al proveedor (`inventario_salida_externa`) y el tercero en la entrada (`terceros_aplicar_referencia` opcional en un `24c`, 10 de `terceros.md`).
- Recepciones publicadas mientras Existencias estaba inactivo no entran al activarlo: `mueve_existencias = false` queda como constancia. Si deben entrar, se registra una entrada manual (riesgo en 12).

## 8. Pantallas

Rutas bajo `/compras/*` (`src/modulos/compras/rutas.tsx` y `RutasCompras.tsx`), con el patrón de Existencias y Terceros: `CabeceraPagina`, `BarraFiltros`, `Dialogo` con `sucio`, `ErrorCarga`, `Resumen` en rejilla, filtros en la URL, `Cargar más` de 50 en 50. A 1280 px tablas; a 375 px tarjetas, filtros plegados y diálogos a pantalla completa. Importes con `fmtDinero` y dos decimales; cantidades con los decimales de la unidad. Documento del tercero con `formatearDocumento`.

### 8.1 Órdenes (`/compras`)

- Cabecera «Compras» con Nueva orden (con `edit_compras`).
- `Resumen`: Borradores, Por aprobar (destacado para quien tiene `aprobar_compras`), Por recibir, Recibidas; cada contador aplica o suelta el filtro; los que están en cero no se pintan.
- Filtros: búsqueda (número, referencia, proveedor), Estado, Proveedor (selector), Desde, Hasta.
- 1280 px: Número (o «Borrador»), Fecha, Proveedor, Entrega, Total, Estado, Recibido (porcentaje de `avance`). La fila abre la orden.
- 375 px: tarjeta con número y proveedor, fecha y total en la segunda línea, el estado.
- Estados: cargando, vacío sin filtros (con Nueva orden), vacío con filtros (Quitar filtros), error (Reintentar).

### 8.2 Orden (`/compras/ordenes/:id`)

- **Borrador** (con `edit_compras`): Proveedor (selector con `terceros_buscar(p_preferir => 'proveedor')`, sin `placeholder`; al elegirlo propone la condición de pago de su rol y avisa si su moneda no es la base), Fecha, Entrega, Condición de pago (días), Referencia, Notas. Líneas: Producto (selector `productos_buscar(p_uso => 'compra')`), Unidad (base y alternas), Cantidad, Precio unitario, Impuesto (selector de clases sin archivar; propone la del producto), Subtotal, Notas. Debajo, el desglose de `compras_orden_desglose` y los tres totales; se refresca tras cada guardado. Botones: Emitir (diálogo con total, umbral vigente y si quedará por aprobar), Borrar borrador, Duplicar.
- **Por aprobar**: solo lectura. Con `aprobar_compras`: Aprobar (diálogo con total y umbral; si quien mira está en `autores`, el diálogo dice «Autoaprobación» y la base decide) y Devolver (motivo obligatorio). Con `edit_compras`: Anular (motivo).
- **Aprobada, recibida en parte, recibida**: solo lectura con columnas Pedido, Recibido y Pendiente por línea. Con `recibir_compras`: Recibir (crea una recepción en borrador con lo pendiente de cada línea, en `unidad_recibir` y `cantidad_recibir` de `compras_pendiente`, y la abre).
- **Versión**: la página lee `compras_orden_huella` con la orden y la manda como `p_version` en toda acción; Emitir la vuelve a leer al abrir su diálogo, junto con el desglose que muestra. Un 40001 `compras_version_cambio` cierra el diálogo y recarga con «Otra persona cambió esta orden. Recarga para ver sus cambios.»
- **Imprimir** (toda orden fuera de borrador, con `app_compras`): ruta `/compras/ordenes/:id/imprimir`, una vista sin el marco del shell con nombre de la instalación, número, fecha, entrega, condición de pago, referencia, proveedor con su documento (`formatearDocumento`), líneas con unidad, cantidad, precio y subtotal, desglose de impuestos, totales y notas; hoja de estilo `@media print` y botón Imprimir (`window.print()`), desde donde el navegador también guarda en PDF. Es lo que se envía al proveedor (decisión 11.1); una anulada lleva la marca «Anulada». Con `edit_compras`: Cerrar (motivo si hay pendiente), Anular (solo aprobada sin recepciones).
- Pestañas: Líneas, Recepciones (número, fecha, estado, bodega), Rastro (emitida, aprobada con la marca «Autoaprobada» o «Automática», devuelta con motivo, cerrada, anulada; con autor y fecha, de las columnas de la orden).
- Duplicar crea un borrador nuevo con proveedor, condición, notas y líneas (sin precios si el producto cambió de unidad base), con altas idempotentes; sirve para cambiar una orden aprobada (decisión 11.10).
- Edición concurrente (BL-09): guardado con `.eq('updated_at', leido)`; con cero filas, «Otra persona cambió esta orden. Recarga para ver sus cambios.» El 40001 de una acción recarga con el mismo mensaje.
- Errores de la base traducidos por su pista (`traducirError`), en la línea cuando la pista trae códigos.

### 8.3 Recepción (`/compras/recepciones/:id`) y lista (`/compras/recepciones`)

- Lista: Número (o «Borrador»), Fecha, Orden, Proveedor, Bodega, Estado. Filtros Estado, Desde, Hasta, búsqueda por número o remisión.
- **Borrador** (con `recibir_compras`): cabecera Orden (enlace), Fecha, Remisión, Notas y, con Existencias activo y el puente aplicado, Bodega (selector de internas activas con `app_inventario`). Líneas: Producto, Pedido, Recibido antes, En otros borradores, Pendiente, Recibir ahora (cantidad), Unidad (la de la línea de la orden o la base, 1.4.10) y, con Existencias activo y producto con seguimiento, Lote o Serie y Vence. Añadir series pide una serie por renglón y crea una línea de 1 por cada una. Botones: Publicar (diálogo con lo que se recibe por producto y, con Existencias, la bodega y «Entra a Existencias»), Borrar borrador.
- Recibir más de lo pendiente se marca en la línea antes de publicar; la base lo rechaza igual.
- **Publicada o anulada**: solo lectura; enlace a la entrada de Existencias (`entrada_id`) para quien la ve; Anular con motivo (con `recibir_compras`).

### 8.4 Fuera del módulo

- Administración, pestaña «Compras» (acceso `admin`): Umbral de aprobación (importe en la moneda base, vacío es sin umbral), que escribe `instalacion.ajustes.compras.umbral_aprobacion` con el mismo mecanismo que la pestaña «Existencias» y su control de concurrencia (BL-09).
- Existencias, detalle de documento: 7.5.
- Terceros, ficha: sección Compras con las órdenes del proveedor (con `app_compras`), por `compras_ordenes_buscar(p_tercero)`.
- Productos, ficha: sin botón Ver compras en esta fase; `compras_ordenes_buscar` no filtra por producto. Llega con un parámetro `p_producto` en un paso propio si se pide.
- Sin Ctrl+K en esta fase.

## 9. Pruebas de permisos y verificación

### 9.1 Sección 24 de `supabase/pruebas/rls-simulacion.sql`

**24) Compras.** Con el patrón de la 22 y la 23: activa `productos`, `terceros`, `compras` e `inventario` en la transacción; crea productos `PRUEBA-RLS-…` (comprable sin seguimiento, con caja de factor 12, con lote, con serie, un servicio y uno no comprable), un tercero proveedor, una bodega interna y roles `prueba-rls-com-ver` (`app_compras`), `prueba-rls-com-edit` (más `edit_compras`), `prueba-rls-com-apr` (más `aprobar_compras`), `prueba-rls-com-rec` (más `recibir_compras`), `prueba-rls-com-inv` (`app_inventario` y `publicar_inventario`), `prueba-rls-com-pub` (solo `publicar_inventario`) y `prueba-rls-com-solo-apr` (solo `aprobar_compras`), que se asignan y quitan a la cuenta miembro como postgres entre casos. **Membresías controladas** (B6 de la revisión): al empezar la sección, como postgres y dentro de la transacción que la simulación deshace al final, se borran de `user_roles` las filas de toda cuenta que no sea la miembro ni la admin de prueba, y se quitan `aprobar_compras` y `app_compras` de los roles que no son de prueba; así `compras_aprobadores()` depende solo de lo que arma cada caso, y el resultado no cambia con los administradores reales de la base. Sale `OMITIDO 24 compras · falta 29-compras.sql` si el archivo no está aplicado o faltan las cuentas miembro y admin; los casos del puente (24.20 a 24.27, 24.39 y 24.40) salen `OMITIDO` si falta `24b` o `29b`. Todo lo que emite, aprueba, publica o anula va por RPC como la cuenta miembro o la admin (`set role authenticated` con sus claims), con la huella leída antes como `p_version`. Después de cada publicación y anulación que entra, el caso corre las consultas de las comprobaciones 54 y 55 y, con Existencias, la 36, la 37 y la 58, y falla si alguna difiere. La cabecera del archivo suma la sección a su lista y a «Requiere».

| Caso | Qué | Resultado esperado |
|---|---|---|
| 24.1 | Cuenta de solo miembro, con el módulo activo y filas en todo: lee las cinco tablas; inserta una orden; llama las dos funciones | `0` en las cinco / `42501` / `42501 ×2` y nada cambia |
| 24.2 | Con `app_compras`: lee; inserta una orden; cambia una referencia | `lee ×5 / 42501 / 0 filas` |
| 24.3 | Con `edit_compras`: orden mandando `estado = 'aprobada'`; mandando `numero`; mandando `total`; válida con autoría falsa; repetir el mismo `insert` | `42501 ×3` (sin grant) / `entró` en borrador con `created_by` el miembro / `23505` que nombra `compras_ordenes_pkey` |
| 24.4 | Líneas: producto no comprable; cantidad 0; 1,5 en `und`; precio −1; mandando `subtotal`, `porcentaje_impuesto` o `cantidad_recibida_base`; válida sin `impuesto`; válida con `impuesto` excluido; `impuesto` archivado distinto del del producto | `23514 compras_no_comprable / 23514 / 23514 compras_decimales / 23514` / `42501` (sin grant) / `entró` con subtotal redondeado a 2, moneda base y la clase del producto / `entró` con la clase excluida y porcentaje 0 / `23514 productos_impuesto_archivado` |
| 24.5 | Las tres líneas de 5.2; `compras_orden_desglose` | dos filas: IVA base 423 456,67 valor 80 456,77; excluido base 10 000 valor 0 |
| 24.6 | Sin umbral: emitir | `aprobada`, `aprobacion automatica`, número `OC-`, total 513 913,44, desglose escrito, rol proveedor con `creado_via regla` y fila en `terceros_cambios`, fila `estados.transicion` del miembro |
| 24.7 | Umbral 100 000: emitir; `aplicar_transicion` directo de `por_aprobar` a `aprobada` como miembro con `aprobar_compras`; `has_function_privilege('authenticated', …)` sobre `series_siguiente`, `compras_aprobadores` y `terceros_rol_asegurar` | `por_aprobar` con `umbral_aprobacion` 100 000 / `42501` (sin `update (estado)`) / falso ×3 |
| 24.8 | Dos aprobadores (el miembro con `aprobar_compras` y el admin): el miembro, que la creó, aprueba; el admin aprueba | `42501 compras_autoaprobacion` / `aprobada` con `aprobacion aprobador` y `aprobada_por` el admin |
| 24.9 | Un solo aprobador, con las membresías controladas (la cuenta miembro sin `aprobar_compras`): el admin crea, emite sobre el umbral y aprueba, por RPC con sus claims | `compras_aprobadores('{}')` 1 y `compras_aprobadores(autores)` 0; `aprobada` con `aprobacion autoaprobada` y `aprobada_por` el admin. Ya no sale `OMITIDO` |
| 24.10 | Devolver sin motivo; con motivo; volver a emitir | `22023` / `borrador`, totales nulos, sin desglose, número conservado / el mismo número |
| 24.11 | Umbral `"abc"` (texto) con total 1; umbral `null` en JSON con total 10 000 000 | `por_aprobar` (falla cerrado) / `aprobada` automática |
| 24.12 | Emitir: sin líneas; con una línea sin precio; producto archivado; tercero archivado; fecha de mañana; fecha cerrada por `bloqueos`; precio en COP con `moneda_base` cambiada a USD | `compras_sin_lineas / compras_sin_precio / compras_producto_archivado / compras_tercero_archivado / 22023 compras_fecha_futura / 23514 bloqueo_periodo / compras_moneda`, y la orden sigue en borrador sin número nuevo |
| 24.13 | Orden aprobada: `update` de cabecera y de línea; `delete` de la orden; `tercero_nombre` en nulo; como postgres, el mismo `update` del tercero | `0 filas ×3` / `0 filas` / `42501 terceros_referencia_cerrada` |
| 24.14 | Recepción: con `app_compras` sin `recibir_compras`; contra una orden en borrador y en por aprobar; línea de otra orden; mandando `producto_id` falso | `42501 / 23514 compras_orden_no_recibe ×2 / 23514 compras_linea_ajena` / `42501` (sin grant) y, sin él, el producto de la línea de la orden |
| 24.15 | Sin Existencias (`inventario` inactivo en la transacción): recibir 4 de 10; recibir 6; recibir 1 más | `publicada` `RC-`, `mueve_existencias` falso, recibido 4, orden `recibida_parcial` / `recibida` / `23514 compras_sobre_recepcion` |
| 24.16 | Orden de 3 cajas (factor 12): recibir 30 `und`; después 7 `und` | `recibida_parcial`, recibido 30 / `compras_sobre_recepcion` (37 > 36) |
| 24.17 | Anular recepción sin motivo; anular la segunda de 24.15; anularla otra vez | `22023` / `anulada`, recibido 4, orden `recibida_parcial` / `40001` |
| 24.18 | Cerrar en `recibida_parcial` sin motivo; con motivo; publicar una recepción en borrador de esa orden; anular una recepción publicada de ella | `22023 / cerrada` / `23514 compras_orden_no_recibe` / `23514 compras_orden_cerrada` |
| 24.19 | Anular orden aprobada con una recepción publicada; sin recepciones; aprobada sin recepciones con fecha en un periodo cerrado por `bloqueos` | `23514 compras_orden_con_recepciones / anulada` / `anulada` (anular la orden no pide la fecha de bloqueo, 1.4.11) |
| 24.20 | Con Existencias: receptor sin `publicar_inventario` (solo `prueba-rls-com-rec`); con `publicar_inventario` sin `app_inventario` (`prueba-rls-com-pub`); sin bodega; con los dos, 3 cajas de 99 999,99 | `42501 compras_sin_permiso_existencias` ×2 y nada cambia / `23514 compras_sin_bodega` / entrada `EN-` con `origen compras`, `origen_id` la recepción, `creado_via regla`, 36 und a 8 333,3325, valor 299 999,97, `entrada_id` en la recepción y tres filas `estados.transicion` (recepción, orden, entrada) |
| 24.21 | Recepción con un bien y un servicio; recepción solo del servicio | la entrada lleva solo el bien / sin entrada, `mueve_existencias` falso |
| 24.22 | Producto con lote recibido sin lote; con lote `l-7` y vencimiento; serie en dos líneas de 1 | `23514 inventario_lote_requerido` y nada en Compras / lote `L-7` creado / dos lotes de 1 |
| 24.23 | Anular la recepción de 24.20 sin salidas; publicar otra, sacar la mercancía con una salida de Existencias y anularla | reverso en Existencias, recibido en 0, orden `aprobada` / `23514 inventario_sin_existencias` y la recepción sigue publicada |
| 24.24 | Guarda de la entrada externa (B5), como la cuenta miembro con `app_inventario` y `publicar_inventario`: a) `inventario_anular` sobre la entrada de una recepción; b) `select set_config('inventario.anular_externa', '<id de la entrada>', true)` y luego `inventario_anular` sobre ella; c) `inventario_entrada_externa` e `inventario_anular_externa` directas; d) como postgres, `create schema prueba_rls_com` con una función `prueba_rls_com.inventario_anular_externa(text,uuid,text)` vacía, y anular la recepción por `compras_recepcion_cambiar`; e) se borra esa función y se anula de nuevo | a) `42501 inventario_origen_externo` / b) el mismo `42501` y la entrada sigue `publicado`: la variable de sesión no abre nada / c) sin privilegio ×2 / d) `42501 inventario_origen_externo` con «sin paso: hay una función inventario_anular_externa fuera de public», y la recepción sigue publicada / e) `anulada` y reverso en Existencias: el paso lo abre solo la pila |
| 24.25 | Desactivar Existencias (como postgres, `update modulos_instalacion set activo = false` de `inventario`) con una recepción publicada que lo movió; anular la recepción y desactivar de nuevo; reactivar | `23514 compras_existencias_vinculadas` y Existencias sigue activo / desactivado / activo |
| 24.26 | Como postgres, `drop constraint compras_recepciones_bodega_id_fkey` en la transacción; publicar | `55000 compras_puente_pendiente` |
| 24.27 | Idempotencia de la entrada externa por la ruta autorizada (B6): como postgres se crea en la transacción una definer de prueba `prueba_rls_com_entrada(uuid)` (dueño postgres, `execute` solo a `authenticated`) que llama `inventario_entrada_externa('compras', p_id, …)`; la cuenta miembro con `app_inventario` y `publicar_inventario` la llama dos veces con el mismo `origen_id`; después, la cuenta miembro sin `app_inventario` publica una recepción | el mismo `id`, un solo documento y una sola fila `estados.transicion` de la entrada, del miembro / `42501 compras_sin_permiso_existencias` |
| 24.28 | Borrar un borrador de orden con líneas; un borrador de recepción con líneas | `1 fila` y sin líneas huérfanas (cascada) ×2 |
| 24.29 | Módulo inactivo: miembro con los cuatro permisos lee y emite | `0 filas / 42501` |
| 24.30 | `anon` lee las cinco tablas y ejecuta las funciones de la API | `42501` o sin privilegio |
| 24.31 | Privilegios efectivos de cada función `compras_%` y de las dos de `24b`: sin `PUBLIC` en `proacl`; las de la API y las de consulta por `authenticated`; `compras_aprobadores`, las de `24b` y las de trigger por ninguno de `anon`, `authenticated` y `service_role` | cada función con exactamente los roles previstos |
| 24.32 | Emitir una orden de `TOPE_LINEAS` líneas; publicar con Existencias una recepción de `TOPE_LINEAS` líneas, como `authenticated` con su `statement_timeout` | `OK` si terminan en menos de 4 s y 6 s; el detalle lleva las duraciones |
| 24.33 | Freno de la auditoría (con `02b`): el miembro llena su tope de 300 filas como en 20.1; luego emite y publica una recepción con Existencias | las dos entran, con sus filas `estados.transicion` |
| 24.34 | Rol a demanda: borrador de orden con un tercero sin rol; borrarlo; emitir otra | sin rol proveedor tras el borrador y tras borrarlo / rol creado al emitir |
| 24.35 | Factor congelado (A1): orden de 3 cajas (factor 12) aprobada; como postgres, la conversión caja pasa a 24; recepción de 3 cajas; de 1 en una tercera unidad con conversión; de 6 `und` | línea con factor 12 y `cantidad_base` 36, y publica `recibida` / `23514 compras_unidad_recepcion` / (otra orden) `cantidad_base` 6 con factor 1 |
| 24.36 | Versión (A2): emitir con una huella vieja tras cambiar el precio de una línea; aprobar con la huella leída antes de que la orden se devolviera, editara y reemitiera; aprobar sin `p_version`; aprobar con la huella vigente | `40001 compras_version_cambio` y sigue en borrador / `40001 compras_version_cambio` y sigue `por_aprobar` / `22023 compras_version` / `aprobada` |
| 24.37 | Autoaprobación por edición (A4), con dos aprobadores (la cuenta miembro con `prueba-rls-com-apr` y el admin): a) el admin crea el borrador, el miembro cambia un precio, el admin emite y el miembro aprueba; b) otra orden que el admin crea y emite sin que el miembro la toque: el miembro aprueba a) `autores` con los dos; `compras_aprobadores(autores)` 0; el miembro aprueba y queda `autoaprobada`, no `aprobador` (antes de la revisión habría salido como aprobación limpia) / b) el admin intenta aprobar: `42501 compras_autoaprobacion`; el miembro aprueba: `aprobada` con `aprobacion aprobador` |
| 24.38 | Aprobadores reales (A5, B4): con las membresías controladas, la cuenta miembro con `prueba-rls-com-solo-apr` (sin `app_compras`) y el admin; el admin crea, emite sobre el umbral y aprueba | `compras_aprobadores('{}')` 1; `aprobada` con `aprobacion autoaprobada`; el miembro llamando aprobar recibe `42501 compras_sin_permiso` |
| 24.39 | `bodega_id` sin puente (A7): como postgres, `drop constraint compras_recepciones_bodega_id_fkey` en la transacción; recepción con un `bodega_id` inventado; sin `bodega_id`; se restaura la llave y la recepción toma una bodega interna | `23514 compras_bodega_sin_puente` / `entró` / `entró` |
| 24.40 | Moneda al recibir (A9): orden emitida en la moneda base; como postgres, `moneda_base` cambia a otra; publicar con Existencias | `23514 compras_moneda` y nada cambia |
| 24.41 | Clase de la línea (A10): orden emitida con una línea excluida y otra con IVA; `update` de `impuesto` en la orden emitida | desglose con las dos clases según la línea / `0 filas` |
| 24.42 | Decimales en la unidad base (A13): producto en `und` (0 decimales) con unidad alterna de factor 0,5; línea de 3 de esa unidad; de 4 | `23514 compras_decimales_base` (1,5 und) / `entró` con `cantidad_base` 2 |
| 24.43 | Comprobación 56 ante un desglose desalineado (B7): como postgres, en la transacción, `update compras_ordenes set impuestos = impuestos + 0.01, total = total + 0.01` de una orden emitida (total sigue igual a subtotal más impuestos); se corre la consulta de la 56 | DIFIERE con «impuestos distinto de la suma del desglose» y el número de la orden |
| 24.44 | Fecha cerrada con Existencias (O16d): orden de hace 20 días y recepción de hace 15 con bodega; cierre a hace 10 días y publicar; reabrir y publicar; cerrar otra vez y anular; reabrir | `23514 bloqueo_periodo` en borrador, sin número, entrada ni movimientos y la orden aprobada sin recibido / publicada con su entrada publicada / `23514 bloqueo_periodo`, recepción y entrada siguen publicadas, sin movimientos, orden recibida; cuadre en cero |
| 24.45 | Variantes de la pila ante la guarda de 24b (O16d), como la miembro con `recibir_compras`, `app_inventario` y `publicar_inventario`, sobre la entrada de 24.44, cada una en una subtransacción que se deshace: a) definer de prueba que llama a `inventario_anular_externa` por `execute`; b) definer que la llama con comentarios dentro y fuera de la sentencia; c) definer que llama a `inventario_aplicar` directo con la firma de la externa en un comentario de la sentencia; d) homónima en `public` con firma `(text, uuid)`; e) homónima en `public` con firma `(text, uuid, text, text)`. Las homónimas existen durante a) y b) | anulado ×2 / `42501 inventario_origen_externo` ×3 y la entrada sigue publicada; al deshacer, publicada y una sola `inventario_anular_externa`; cuadre en cero |

Los casos de aprobación (24.8, 24.9, 24.37 y 24.38) ya no dependen de los administradores reales: corren con las membresías controladas, y la comprobación 57 vigila además la regla sobre los datos. La carrera entre dos recepciones no cabe en una transacción: la vigila la comprobación 59 en el código y se prueba una vez a mano con dos sesiones en la base de pruebas (dos publicaciones de 6 contra 10 pedidos en transacciones abiertas a la vez: la segunda espera y falla con `compras_sobre_recepcion`). Igual, a mano, dos `modulos.mjs --activar` a la vez (`compras` e `inventario`) contra la base de pruebas: una sale con «otra activación o desactivación está en curso» y, repetida, aplica el 29b. Los resultados van en el mensaje del commit.

### 9.2 Comprobaciones nuevas de `supabase/esquema/verificar.sql`

Siguen a las de Terceros (49). Salen `OMITIDO` si `to_regclass('public.compras_ordenes')` es nulo («Compras no está instalado (29-compras.sql)»); la 58 también si falta `inventario_documentos`. Leen datos con `query_to_xml` y consultas fijas. Las genéricas 1, 2, 7, 15, 16, 24 y 47 cubren RLS, MFA, política de módulo, contrato, moneda, líneas y referencias a terceros sin cambios.

| N.º | Comprobación | DIFIERE (o AVISO) si |
|---|---|---|
| 50 | Funciones de Compras | las definer `compras_%` no son exactamente `compras_orden_cambiar` y `compras_recepcion_cambiar`; alguna sin `search_path`; `PUBLIC` o `anon` ejecutan alguna; `authenticated` o `service_role` ejecutan `compras_aprobadores(uuid[])` o una de trigger (también `compras_inventario_desactivar_guardia()` si existe); las dos definer no nombran `has_modulo('compras')`, `mfa_ok()`, `bloqueo_exigir(`, `aplicar_transicion(` y sus permisos (`edit_compras`, `aprobar_compras`, `recibir_compras`); `compras_orden_cambiar` no nombra `compras_orden_huella(` ni `compras_aprobadores(`; `compras_recepcion_cambiar` no nombra `puede_ver_app('inventario')`, `has_perm('publicar_inventario')`, `compras_sobre_recepcion` ni `compras_moneda` |
| 51 | Columnas cerradas | `authenticated` o `service_role` con `update` sobre `estado`, `numero`, totales, umbral, `aprobacion`, `editores`, `autores`, rastros, `subtotal`, `porcentaje_impuesto`, `cantidad_recibida_base`, `orden_id` de la recepción, `orden_linea_id`, `producto_id` de la línea de recepción, `mueve_existencias` o `entrada_id`; cualquier escritura sobre `compras_ordenes_impuestos` |
| 52 | Estados y series | las entidades `compras_orden` y `compras_recepcion` no apuntan a sus tablas, no tienen exactamente los estados de 2.6 con sus categorías y las transiciones con sus permisos, o falta `zy_estados_guardia`; alguna de las dos series falta o no es `con_huecos` sin reinicio |
| 53 | Llaves de Compras | alguna llave de las tablas `compras_*` no es `on delete restrict`, salvo `compras_ordenes_lineas.orden_id`, `compras_ordenes_impuestos.orden_id` y `compras_recepciones_lineas.recepcion_id` (`cascade`, documentadas) |
| 54 | Recibido contra recepciones | `full outer join` por línea de orden entre `cantidad_recibida_base` y la suma de `cantidad_base` de las líneas de recepciones `publicada`, con `coalesce(…, 0)`: alguna difiere; el detalle da cuántas |
| 55 | Estado contra recibido | alguna línea con recibido mayor que lo pedido; una orden `aprobada`, `por_aprobar` o `anulada` con algo recibido; una `recibida` con algo pendiente; una `recibida_parcial` sin nada recibido o sin nada pendiente; una recepción `publicada` de una orden en `borrador` o `por_aprobar` |
| 56 | Totales | una orden en `borrador` con totales o desglose; una fuera de borrador sin ellos; `subtotal` distinto de la suma de las líneas; el desglose distinto de `compras_orden_desglose`; `impuestos` distinto de la suma de `valor` de su desglose en `compras_ordenes_impuestos`; `total` distinto de `subtotal + impuestos` |
| 57 | Aprobación | una orden fuera de `borrador` y `por_aprobar`, con `umbral_aprobacion` y `total` mayor, sin `aprobacion` en (`aprobador`, `autoaprobada`); una fuera de borrador sin `autores` o con `autores` que no incluye `created_by` y `emitida_por`; una `aprobador` con `aprobada_por` en `autores`; una `autoaprobada` con `aprobada_por` fuera de `autores`. AVISO con cuántas autoaprobadas hay |
| 58 | Puente con Existencias | con `compras` e `inventario` activos (o con recepciones con `mueve_existencias`): faltan las funciones de `24b`, la guarda `inventario_externa_guardia`, las llaves del 29b (o alguna no está validada) o la guarda `compras_inventario_desactivar_guardia` sobre `modulos_instalacion` (el detalle dice «aplica con modulos.mjs --activar compras»); `inventario` inactivo con alguna recepción `publicada` con `mueve_existencias`; una recepción con `mueve_existencias` sin entrada, o con una entrada cuyo estado no corresponde (`publicada` con `publicado`, `anulada` con `anulado`), cuyo `origen` no es `compras` o cuyo `origen_id` no es la recepción; la suma por producto de la entrada distinta de la suma de `cantidad_base` de las líneas de bienes de la recepción |
| 59 | Guardas de concurrencia | el código de `compras_recepcion_cambiar` no bloquea la recepción antes que la orden ni toma `for update` sobre las líneas de la orden antes de comparar lo recibido, ni `for share` sobre productos; el de `compras_orden_cambiar` no bloquea las líneas `for update` ni toma `for share` sobre productos; los triggers de líneas no leen su documento `for share`; `compras_recepcion_cambiar` no toma la fila `inventario` de `modulos_instalacion` `for share` antes de leer si está activo, o la guarda `compras_inventario_desactivar_guardia` no es por fila, antes de cambiar y de borrar, y `volatile` (O16d). Como en la 40, los textos con «for» y el bloqueo exclusivo se arman por partes (`'for ' \|\| 'up' \|\| 'date'`): `verificar.sql` es de solo lectura y `aplicar.test.mjs` rechaza en él las palabras de escritura |
| 60 | Moneda (AVISO) | importes de Compras con moneda distinta de `instalacion.moneda_base`; el detalle da cuántos |

Las 50 a 53 y 59 van también en el bloque final de `29-compras.sql`; la parte de funciones y guarda de la 58, en el de `24b`; la 58 entera, en el de `29b`.

### 9.3 Pruebas sin base de datos

- `src/modulos/compras/lib/__tests__/totales.test.ts`: la fórmula de 5.1 con el ejemplo de 5.2, el centavo de diferencia por línea contra por clase, clases con porcentajes distintos, líneas sin precio fuera del cálculo. Es la vista previa de la línea que se escribe; el desglose guardado lo da la base.
- `pendiente.test.ts`: pendiente en unidad base y en la unidad de la línea (3 cajas, 30 und recibidas, 6 und pendientes = 0,5 caja, y Recibir propone 6 und, no 0,5 caja), sobre-recepción, líneas en otros borradores.
- `acciones.test.ts`: botones por estado y permiso (tabla de 4.2 y 4.4), Autoaprobación cuando quien mira está en `autores`, Imprimir fuera de borrador.
- `costo.test.ts`: costo por unidad base de 5.4 con los dos ejemplos.
- `src/modulos/compras/__tests__/compras.render.test.tsx`: sin `edit_compras` no hay Nueva orden ni Emitir; sin `aprobar_compras` no hay Aprobar ni Devolver; sin `recibir_compras` no hay Recibir; sin Existencias activo no hay Bodega ni Lote; la vista imprimible pinta número, proveedor, líneas, desglose y totales, y en borrador no hay Imprimir; cargando, vacío y error.
- `src/lib/__tests__/modulos.test.ts`: reglas de `puentes` de 7.1.
- `tools/instalar/__tests__/modulos.test.ts`, con cliente y `aplicarArchivo` falsos: `archivosDeModulo(compras)` no trae el 29b ni un `29c` declarado en `puentes`; las filas de 7.3 (qué archivos aplica `--activar` en cada orden, incluido 24b antes del 29b con `--activar compras`); un puente que falla deja el módulo inactivo; `--listar` muestra los puentes pendientes; el bloqueo asesor se pide antes de la primera lectura de `modulos_instalacion` y, si el cliente falso no lo concede, sale con 1 sin aplicar ni marcar nada; el error de la guarda al desactivar sale con 1 y su mensaje.

## 10. Plan de archivos

Requisito: Terceros implementado y aplicado (`25-terceros.sql`, pasos 1 y 2 de `terceros.md`), porque `29` llama `terceros_aplicar_referencia` y `terceros_rol_asegurar`. En este orden, un paso por bloque probado (`0.7.N — Área: qué cambia`, con viñeta en `CHANGELOG.md`):

| Paso | Archivos | Qué |
|---|---|---|
| 1 | `src/lib/modulos.ts` (tipo `puentes`), `tools/instalar/modulos.mjs`, `src/lib/__tests__/modulos.test.ts`, `tools/instalar/__tests__/modulos.test.ts`, `tools/producto/documentar-modulos.mjs` | Puentes en el registro (listas por pareja) y en el instalador (7.1, 7.2), con el bloqueo asesor de `modulos.mjs` y las correcciones de la pareja antes del puente, con un registro de prueba en las pruebas; ningún módulo los declara todavía |
| 2 | `supabase/esquema/29-compras.sql`; `verificar.sql` (50 a 57, 59 y 60); `rls-simulacion.sql` (sección 24 sin 24.20 a 24.27, 24.39 y 24.40); `src/lib/modulos.ts` (entrada de 3.1 sin `puentes`), `src/types.ts`, `docs/modulos.md`; `contrato-tabla.test.ts`, `esquema.test.ts`, `numeracion-estados.test.ts` si enumera entidades | Un solo paso, como en Terceros: `ensayar.mjs --simular` y `modulos.mjs --activar` rechazan un slug planeado sin archivo. Esquema de las secciones 2 a 6, iterado hasta que la 24 salga en OK; 24.32 fija `TOPE_LINEAS` y la medición va en el commit. Decisión 11.1 antes de este paso |
| 3 | `supabase/esquema/24b-inventario-externa.sql`, `29b-compras-inventario.sql` (llaves, bloqueo y guarda de desactivación); `verificar.sql` (58 y las tres firmas nuevas en la 30); `rls-simulacion.sql` (24.20 a 24.27, 24.39 y 24.40); `src/lib/modulos.ts` (`puentes` de Compras); `src/modulos/inventario/` (Anular oculto y enlace, 7.5); `esquema.test.ts` | Interfaz de Existencias y puente; ensayo con los dos órdenes de 7.3 (el de «Compras primero» con el `drop` de 24.26 y con las pruebas del instalador) y la carrera de 9.1 a mano. El usuario corre `--activar inventario` (aplica 24b) y `--activar compras` |
| 4 | `src/modulos/compras/` (abajo) | Pantallas 8.1 a 8.3, con la vista imprimible |
| 5 | Administración, pestaña «Compras»; ficha de Terceros | 8.4 |
| 6 | `docs/esquema.md`, `docs/glosario.md`, `docs/origen.md`, `AGENTS.md` | Secciones «Totales e impuestos de un documento» (5.1, 5.3) y «Puentes entre módulos» (7.1 a 7.3, y la interfaz externa de Existencias con su guarda); términos de 10.1; fila en «Portes de módulo» como código nuevo; PP-DEC de 1.3, 1.4 y lo que el usuario fije de la sección 11 |

Archivos de `src/modulos/compras/`:

| Archivo | Qué |
|---|---|
| `rutas.tsx` | `ModuloShell`: rutas perezosas y la pestaña de Administración «Compras» |
| `RutasCompras.tsx` | `index` (órdenes), `ordenes/:id`, `ordenes/:id/imprimir`, `recepciones`, `recepciones/:id` |
| `compras.css` | Solo lo que no da el shell |
| `lib/tipos.ts` | `Orden`, `LineaOrden`, `Impuesto`, `Recepcion`, `LineaRecepcion`, `Pendiente` |
| `lib/datos.ts` | Lecturas y escrituras, altas idempotentes, `traducirError` por pista |
| `lib/filtros.ts` | Filtros de la URL y parámetros de `compras_ordenes_buscar` |
| `lib/totales.ts`, `lib/pendiente.ts`, `lib/acciones.ts`, `lib/costo.ts` | Lógica pura de 9.3 |
| `paginas/Ordenes.tsx`, `Orden.tsx`, `OrdenImprimible.tsx`, `Recepciones.tsx`, `Recepcion.tsx` | Pantallas de la sección 8 |
| `admin/AjustesCompras.tsx` | Umbral de aprobación |
| `lib/__tests__/…`, `__tests__/compras.render.test.tsx` | Sección 9.3 |

Pruebas que cambian fuera del módulo:

- `contrato-tabla.test.ts`: `EXENTAS` suma `compras_ordenes_impuestos`; `PARCIALES` suma `archivado_en` de las otras cuatro («un documento se borra en borrador o se anula; una línea se quita»).
- `esquema.test.ts`, bloque `esquema: 29-compras`: cada tabla del registro aparece en un `create table` de `29-compras.sql` con `aplicar_politica_modulo(…, array['compras'])`; las únicas definer son las dos de 4.1; las dos tablas de líneas pasan por `productos_aplicar_linea` y la orden por `terceros_aplicar_referencia`; `29-compras.sql` no nombra `inventario_` fuera de cuerpos `plpgsql`; ninguna función de Compras inserta en `audit_log`; ningún grant ni política para `anon`; los textos de la sección 24. Bloques `24b` y `29b`: las funciones de `24b` son invoker con `revoke` a los cuatro roles; `inventario_externa_guardia` antes de `zy_`, con `search_path`, `revoke` a los cuatro roles, `pg_context` y sin `set_config` ni `current_setting`; el 29b solo añade el bloqueo asesor, llaves, índices y la guarda de desactivación, y no nombra `drop constraint`.
- `modulos.test.ts`, `rutas-modulos.test.ts`, `tablas-modulo.test.ts`, `formularios-neutros.test.ts` y `neutralidad.test.ts` cubren el registro, los puentes, las rutas, las tablas y los textos.

### 10.1 Glosario

| Término | Definición | No decir |
|---|---|---|
| Orden de compra | Documento con que la empresa pide productos a un proveedor | pedido de compra (en el código), OC suelto en pantalla |
| Emitir | Sacar una orden de borrador: le da número, calcula totales y decide la aprobación | publicar (para la orden), enviar |
| Aprobar | Autorizar una orden por aprobar | autorizar (en el código), firmar |
| Devolver | Regresar una orden por aprobar a borrador con un motivo | rechazar (en el código) |
| Autoaprobación | Aprobación de quien creó, editó o emitió la orden, admitida solo si no hay otro aprobador que no sea autor | — |
| Umbral de aprobación | Total a partir del cual una orden necesita aprobación | tope, límite (en el código) |
| Recepción | Documento con lo que llegó de una orden | entrada (es de Existencias), remisión (es del proveedor) |
| Pendiente | Lo pedido menos lo recibido en recepciones publicadas | saldo (es de Existencias) |
| Cerrar | Dar por terminada una orden recibida o recibida en parte; lo pendiente no llegará | cancelar, finalizar |
| Desglose de impuestos | Base y valor por clase de impuesto de una orden | liquidación |
| Puente | Archivo de esquema que une dos módulos y el instalador aplica cuando los dos están activos | integración (en el código) |

## 11. Decisiones de negocio que necesitan al usuario

Las fijadas por la directora (1.3) no se preguntan. Estas se implementan con la recomendada; cambiarlas después cuesta lo que dice cada una. El 2026-12-07 el usuario fijó 11.1 y 11.2 con la recomendada, y 11.4 con la recomendada pendiente de confirmar con el asesor contable antes del primer documento real.

### 11.1 ¿Quién ve los precios de compra? (antes del paso 2)

- a) Todo el que tiene `app_compras`, también quien solo recibe.
- b) Solo quien tiene `ver_costos`: los precios y totales van en tablas aparte con su RLS, como el costo en Existencias.
- **Decidida por el usuario el 2026-12-07: a.** El precio es el contenido de la orden que se envía al proveedor y quien compra lo necesita; b duplica tablas y deja la recepción sin poder mostrar el documento. El costo promedio de Existencias sigue cerrado. Consecuencia de a: recibir exige `app_compras`, así que quien recibe ve los precios; si eso no se acepta, hay que elegir b antes del paso 2.
- Si se cambia después: mover columnas a tablas nuevas en un `29c` con migración de datos; caro.

### 11.2 ¿Quién recibe con Existencias activo?

- a) Quien tiene `recibir_compras` y además `app_inventario` y `publicar_inventario`.
- b) Solo `recibir_compras`: Existencias acepta una transición autorizada por Compras.
- **Decidida por el usuario el 2026-12-07: a.** Recibir con Existencias es mover existencias, y el catálogo de 09c pide `publicar_inventario` para esa transición. b exige redefinir `inventario_aplicar` en un `24c` (cuerpo ajeno y largo) y abre una vía de publicar entradas sin el permiso de Existencias.
- Si se cambia después: el `24c` de b; la comprobación del paso 7 de 4.4 se quita.

### 11.3 ¿Se admite recibir más de lo pedido?

- a) No: lo recibido nunca pasa de lo pedido por línea.
- b) Sí, con una tolerancia en porcentaje por instalación (y por producto con BL-58).
- **Recomendación: a.** Lo que sobra se pide en otra orden o se recibe por una entrada manual; b deja totales de la orden que no cuadran con lo recibido.
- Si se cambia después: la tolerancia en la comparación de 4.4 paso 6 y en la comprobación 55, en un `29c`.

### 11.4 ¿El costo de la entrada lleva el IVA? (antes del primer documento real)

- a) No: costo = precio sin IVA.
- b) Sí cuando el IVA no es descontable para la empresa (régimen o producto).
- **Fijada por el usuario el 2026-12-07: a, por confirmar con el asesor contable antes del primer documento real.** Si el asesor no la confirma, no se publica ninguna recepción real con Existencias hasta cambiarla: si la empresa no descuenta el IVA, ese IVA es mayor valor del costo y la opción b se activa por instalación.
- Si se cambia después: un ajuste y el cálculo del paso 9 de 4.4; las entradas hechas conservan su costo.

### 11.5 Redondeo

- a) Dos decimales en el subtotal de la línea y en el impuesto de cada clase.
- b) Sin decimales (pesos enteros).
- **Recomendación: a.** Sirve también si la moneda base es el dólar, y la factura del proveedor suele traer centavos; la pantalla puede mostrar sin decimales en COP.
- Si se cambia después: la fórmula de `compras_orden_desglose` en un `29c`; las órdenes emitidas conservan sus totales.

### 11.6 ¿Quién devuelve una orden por aprobar a borrador?

- a) Quien tiene `aprobar_compras`, con motivo (es el rechazo del aprobador). El comprador que quiere retirarla la anula y la duplica.
- b) Quien tiene `edit_compras`.
- **Recomendación: a.** La máquina de estados admite un permiso por transición; con b, el aprobador que rechaza necesitaría también `edit_compras`.
- Si se cambia después: una fila del catálogo.

### 11.7 ¿Una orden recibida se cierra sola?

- a) No: queda `recibida` y se cierra a mano.
- b) Sí, al recibir todo pasa a `cerrada`.
- **Recomendación: a.** Mientras está `recibida` se puede anular una recepción equivocada; cerrada, no.
- Si se cambia después: una transición más en la publicación.

### 11.8 Umbral ausente

- a) Sin umbral, ninguna orden pasa por aprobación.
- b) Sin umbral, toda orden pasa por aprobación.
- **Recomendación: a.** Una pyme sin regla no debería frenar sus compras; el administrador fija el umbral en la pestaña Compras. Un valor ilegible sí falla cerrado (5.3).
- Si se cambia después: una línea de la acción emitir.

### 11.9 ¿Emitir refresca los datos del proveedor en la orden?

- a) Sí: la orden lleva nombre y documento del día de emisión.
- b) No: los del día en que se creó el borrador.
- **Recomendación: a.** Si el NIT se corrigió mientras la orden esperaba, el documento que sale ya lo trae (2.6 de `terceros.md`).
- Si se cambia después: quitar un `update` de la acción emitir.

### 11.10 ¿Se puede cambiar una orden aprobada?

- a) No: se anula (si no tiene recepciones) y se duplica.
- b) Reabrir: volver a borrador y aprobar de nuevo.
- **Recomendación: a.** b deja recepciones contra líneas que cambian y obliga a otra regla para lo ya recibido.
- Si se cambia después: una transición `aprobada → borrador` sin recepciones.

### 11.11 ¿Qué acciones respetan la fecha de bloqueo?

- a) Emitir y anular la orden, publicar y anular la recepción.
- b) Solo publicar y anular la recepción (las que mueven existencias).
- c) Emitir la orden, publicar y anular la recepción; anular la orden no.
- **Recomendación: c** (cambiada en la revisión, A11). Con a, una orden aprobada sin recepciones y con fecha en un periodo cerrado no se puede anular ni cerrar (cerrar exige algo recibido): queda abierta para siempre o obliga a reabrir el periodo. Anular la orden no mueve valores ni existencias. Emitir sí la conserva: su fecha la usarán Facturación y los informes, y un borrador se puede cambiar de fecha, así que no se atasca.
- Si se cambia después: un `bloqueo_exigir` más o menos.

## 12. Riesgos y lo que queda

### Riesgos

| Riesgo | Qué se hace |
|---|---|
| Quien recibe ve los precios de compra | Decisión 11.1; aceptado con a. El costo promedio de Existencias sigue cerrado por `ver_costos` |
| Con Existencias activo, un receptor sin `publicar_inventario` no puede publicar | Mensaje claro antes de escribir (`compras_sin_permiso_existencias`); la entrega dice qué roles dar (decisión 11.2) |
| Dos recepciones a la vez superan lo pedido | Orden y líneas bloqueadas antes de comparar (sección 6); comprobaciones 54, 55 y 59; prueba a mano con dos sesiones |
| `cantidad_recibida_base` se desalinea de las recepciones | Solo la escribe la definer bajo bloqueo; la comprobación 54 en cada `--verificar`; se reconstruye de las recepciones publicadas |
| Una entrada de Compras anulada desde Existencias deja la recepción publicada sin mercancía | Guarda `inventario_externa_guardia` por la pila de llamadas, sin marca que la sesión pueda fijar (1.4.9), caso 24.24; la pantalla de Existencias no ofrece Anular |
| El puente falta con los dos módulos activos | El instalador lo aplica, con las correcciones de la pareja, antes de marcar activo, y serializa las activaciones (7.2); la publicación falla cerrado (`compras_puente_pendiente`); comprobación 58 |
| Existencias se desactiva con recepciones que lo movieron | Guarda del 29b sobre `modulos_instalacion` (7.4), caso 24.25, comprobación 58 |
| Se aprueba una orden distinta de la que se vio | `p_version` con la huella en toda acción (1.4.13), caso 24.36 |
| Un aprobador edita el borrador de otro y lo aprueba como ajeno | `autores` fijado al emitir (4.2), caso 24.37, comprobación 57. Quitar una línea no deja autor: aceptado, solo baja el total |
| La conversión de una unidad cambia entre la orden y la recepción | La recepción usa el factor de la orden (1.4.10), caso 24.35 |
| Recepciones publicadas con Existencias inactivo no entran al activarlo | `mueve_existencias = false` queda a la vista; la entrega dice que se registre una entrada manual por lo que haya en bodega (conteo inicial) |
| Diferencia de redondeo entre el subtotal de la línea y el valor de la entrada | Como mucho 0,00005 por unidad base (5.4); aceptada |
| El producto se archiva entre la orden y la recepción | La recepción falla (`productos_archivado` al crear la línea); se restaura el producto, se recibe y se vuelve a archivar |
| El administrador cambia `moneda_base` con borradores u órdenes emitidas | Emitir falla con `compras_moneda`; publicar con Existencias también (4.4 paso 7); comprobación 60 |
| Cuenta de aprobadores: un rol con el permiso pero sin miembros reales | Cuenta usuarios, no roles; un miembro con varios roles cuenta una vez |
| Una orden grande supera el `statement_timeout` al emitir o recibir | `TOPE_LINEAS` medido con 24.32 |
| `29-compras.sql` aborta sin Existencias si nombra sus tablas | Regla para agentes y prueba de `esquema.test.ts`; `bodega_id` y `entrada_id` sin llave en el 29 |
| Ventas necesitará la misma interfaz de Existencias | Vive en `24b`, genérica por `origen`; Ventas añade su puente con su número y su letra |

### Lo que queda para Facturación, Ventas y Contabilidad

- Factura de proveedor contra recepciones (línea por línea con `orden_linea_id`), con retenciones (BL-62) y la conciliación del precio facturado contra el de la orden.
- Cuentas por pagar con la condición de pago de la orden.
- IVA no descontable al costo (11.4) y la publicación contable de las entradas (BL-60).
- `inventario_salida_externa` para devoluciones al proveedor y para las salidas de Ventas.
- Reglas completas de aprobación (BL-57, BL-45) y tolerancias de recepción (BL-58).

## 13. Revisión de la crítica

Revisión del 2026-12-07 (O13b). Crítica A: implementación, concurrencia y contabilidad. Crítica B: seguridad y modelo. Cada hallazgo se contrastó con el código de la rama antes de aceptarlo; criterio de la directora: aceptar salvo que el código demuestre lo contrario. Ninguno quedó rechazado.

### Crítica A

- **A1 — aceptado.** Confirmado: `productos_linea_preparar` recalcula `factor` en cada alta (`22-catalogo.sql`, «`new.factor := public.productos_factor(…)`») y `productos_conversiones_validar` deja cambiar el factor de una conversión en uso. Cambió: la línea de recepción solo admite la unidad de la orden (con su factor congelado, que el trigger `validar_compras_recepcion_linea` pone sobre el del catálogo) o la base (1.4.10, 2.5, 4.4 paso 4); `cantidad_base` es generada y toma el factor reemplazado; `compras_pendiente` propone la base cuando el pendiente no es exacto en la unidad de la orden (4.5); caso 24.35.
- **A2 — aceptado.** Cambió: `compras_orden_cambiar` recibe `p_version`, la huella de `compras_orden_huella` (4.5), obligatoria en las cinco acciones y comparada bajo el `for update` (en emitir, con las líneas ya bloqueadas); 40001 `compras_version_cambio` (1.4.13, 4.2, 6, 8.2); caso 24.36.
- **A3 — aceptado** (igual que B1). Confirmado en `24-inventario.sql`: `inventario_publicar` e `inventario_anular` exigen `puede_ver_app('inventario')`. Cambió: la definer lo exige junto con `publicar_inventario` al publicar y al anular (1.4.8, 3.1, 4.4); comprobación 50; caso 24.20.
- **A4 — aceptado.** Cambió: columnas `editores` (las suma el trigger de la orden en ediciones de borrador) y `autores` (creador, editores de cabecera, autores de líneas y quien emite, fijado al emitir); la autoaprobación se mide contra `autores` (2.1, 4.2); comprobación 57; caso 24.37. Para no dejar una orden sin aprobador posible cuando todos los aprobadores son autores, la regla pasa a «prohibida si hay un aprobador que no es autor»; con un autor es la de la directora. Queda sin autor quien quita una línea: aceptado y anotado en 12.
- **A5 — aceptado** (igual que B4). Cambió: `compras_aprobadores` cuenta administradores o quien tiene `aprobar_compras` y `app_compras` (4.3); caso 24.38.
- **A6 — aceptado.** Confirmado: `archivosDeModulo` (`modulos.mjs`) solo toma los archivos del número del módulo, así que `--activar compras` no aplicaría 24b. Cambió: `--activar` aplica antes del puente las correcciones pendientes del otro módulo de la pareja (7.2, 7.3); prueba del instalador.
- **A7 — aceptado.** Cambió: `compras_recepcion_validar` rechaza `bodega_id` no nulo mientras no exista la llave del 29b (`compras_bodega_sin_puente`, 2.4); caso 24.39.
- **A8 — aceptado.** Cambió: `puentes` es `Record<string, readonly string[]>` y `archivosDeModulo` excluye todo archivo declarado (3.1, 7.1, 7.2).
- **A9 — aceptado.** Confirmado: `inventario_linea_costo_validar` pone la moneda base a un costo sin moneda. Cambió: publicar con Existencias exige `total_moneda` igual a la base (`compras_moneda`, 4.4 paso 7); caso 24.40.
- **A10 — aceptado.** Confirmado: `productos_linea_preparar` ya acepta otra clase y fija el porcentaje. Cambió: grant de `insert` y `update` sobre `impuesto` en las líneas de la orden, trigger con `impuesto` en `UPDATE OF`, selector en la pantalla (2.2, 3.2, 8.2); comprobación 51; casos 24.4 y 24.41.
- **A11 — aceptado.** Cambió: anular la orden no pide la fecha de bloqueo; emitir y la recepción sí (1.4.11, 4.2, decisión 11.11 con nueva opción c recomendada); caso 24.19.
- **A12 — aceptado.** Cambió: vista imprimible `/compras/ordenes/:id/imprimir` con `@media print` (8.2, 10); prueba de render.
- **A13 — aceptado.** Cambió: la línea de la orden y la de recepción exigen que `cantidad × factor` quepa en los decimales de la unidad base (`compras_decimales_base`, 2.2, 2.5); caso 24.42.
- **A14 — aceptado.** Cambió: sin botón Ver compras en la ficha de Productos en esta fase (8.4, 10).
- **A15 — aceptado.** Cambió: 4.4 paso 5 bloquea los productos de la recepción `for share`, como decía la sección 6, que ahora cita el paso.
- **A16 — aceptado.** Confirmado: la comprobación 30 da DIFIERE a toda `inventario_%` sin `search_path`. Cambió: `inventario_externa_guardia()` con `search_path` y `revoke` a los cuatro roles, y las tres firmas nuevas en la 30 (4.6, 10).
- **A17 — aceptado.** Confirmado: la 40 arma `for update` por partes. Cambió: la 59 lo hace igual (9.2).
- **A18 — aceptado.** Confirmado el tope de 500 en `inventario_aplicar`. Cambió: `TOPE_LINEAS` es como mucho 500 (reglas para agentes, 4.2).
- **A19 — aceptado.** Cambió: 1.4.12 registra la excepción a PP-DEC-44; será PP-DEC propia al cerrar el paso 3 (5.4).

### Crítica B

- **B1 — aceptado.** Es A3; mismo cambio.
- **B2 — aceptado.** Cambió: `modulos.mjs` toma `pg_try_advisory_lock` de sesión antes de leer `modulos_instalacion` en `--activar`, `--desactivar` y `--limites`, y sale sin cambiar nada si otra corrida lo tiene; los activos se leen bajo el bloqueo (1.4.14, 6, 7.2, 7.3); prueba del instalador y prueba a mano con dos consolas (9.1).
- **B3 — aceptado** con la opción que fijó la directora: el 29b pone una guarda sobre `modulos_instalacion` que impide desactivar o borrar Existencias mientras haya recepciones publicadas que lo movieron (`compras_existencias_vinculadas`, 7.4); la comprobación 58 detecta Existencias inactivo con esas recepciones; caso 24.25.
- **B4 — aceptado.** Es A5; mismo cambio.
- **B5 — aceptado.** Cambió: la guarda ya no lee una variable de sesión; deja pasar solo si la pila (`PG_CONTEXT`) muestra `inventario_anular_externa(text,uuid,text)` de `public` y no hay homónima en otro esquema, el criterio de `02b` (1.4.9, 4.6). `inventario_anular_externa` no fija nada. La simulación lo demuestra en 24.24: un `set_config` desde la sesión no abre el paso, una homónima lo cierra y, quitada, la anulación por Compras pasa.
- **B6 — aceptado.** Cambió: la sección 24 corre con membresías controladas dentro de su transacción, así que 24.9 ya no sale `OMITIDO`; 24.27 prueba la idempotencia como la cuenta miembro con sus claims por una definer de prueba creada en la transacción, y la denegación sin `app_inventario` (9.1).
- **B7 — aceptado.** Cambió: la 56 compara `impuestos` con la suma de `valor` del desglose; caso 24.43 con una discrepancia provocada.
- **B8 — aceptado.** Cambió: el 29b toma `pg_advisory_xact_lock(hashtext('bl.instalador.puente'))` (otra clave que la de `modulos.mjs`, que la sostiene en otra conexión mientras `aplicar.mjs` corre el archivo), y dentro lee `pg_constraint`: crea la llave si falta, no la toca si es la esperada y aborta si es otra; sin `drop constraint` (7.4).
