# Convenciones de esquema

Reglas que debe cumplir toda tabla nueva de un módulo en `supabase/esquema`. Las funciones están en `00b-contrato-tabla.sql`; las vigilan `src/lib/__tests__/contrato-tabla.test.ts` (sin base de datos), las comprobaciones 15 y 16 de `verificar.sql` y la sección 16 de `supabase/pruebas/rls-simulacion.sql`. La numeración y los estados de los documentos están en `09b-numeracion.sql` y `09c-estados.sql`; los vigilan `src/lib/__tests__/numeracion-estados.test.ts`, las comprobaciones 17 y 18 y las secciones 17 y 18. La unidad y el factor de las líneas que cuentan productos están en `22-catalogo.sql` (comprobaciones 19 a 26 y sección 19). La fecha de bloqueo está en `09d-bloqueo.sql` (comprobación 29 y sección 21) y el libro de existencias en `24-inventario.sql` (comprobaciones 30 a 42 y sección 22). Los totales de un documento y los puentes entre módulos nacen con Compras: `29-compras.sql`, `24b-inventario-externa.sql` y `29b-compras-inventario.sql` (comprobaciones 50 a 60 y sección 24).

## Contrato base de tabla (PP-DEC-23)

Toda tabla de negocio de un módulo lleva estas columnas y el trigger `zz_contrato_sellar` (función `contrato_sellar`):

| Columna | Tipo | Quién la escribe |
|---|---|---|
| `created_by` | `uuid` | el trigger, con `auth.uid()` en el alta; no cambia |
| `updated_by` | `uuid` | el trigger, con `auth.uid()` en cada alta y cambio |
| `created_at` | `timestamptz not null` | el trigger, `now()` en el alta; no cambia |
| `updated_at` | `timestamptz not null` | el trigger, `now()` en cada alta y cambio |
| `creado_via` | `via_creacion not null` | quien inserta: `manual` (por defecto), `importacion`, `api`, `regla` o `sistema`; no cambia |
| `archivado_en` | `timestamptz` | quien archiva; null es activo |

- Lo que el cliente mande en autoría y fechas se ignora. Sin sesión (service role, instalador, SQL Editor) `auth.uid()` es null y la autoría queda null.
- El trigger se llama `zz_contrato_sellar` para dispararse el último de los BEFORE de la tabla: Postgres los ordena por nombre y uno posterior podría reescribir lo sellado. Ningún trigger BEFORE puede llevar un nombre posterior; lo rechazan `contrato-tabla.test.ts` y la comprobación 15 de `verificar.sql`.
- `creado_via` describe el canal; no es una garantía de seguridad: un miembro puede declarar `importacion`.
- No se llama `origen`: en el CRM `origen` es el canal de captación de una cuenta.
- El archivo del módulo, después de crear la tabla, llama a `select public.contrato_aplicar('public.<tabla>');`. La función añade las columnas que falten con su valor por defecto, comprueba el tipo de las que ya estaban y pone el trigger. Solo la ejecuta el dueño de la base (el instalador).
- Una tabla puede omitir `created_by` (tiene su propia columna de autor) o `archivado_en` (no se archiva) con `contrato_aplicar('public.<tabla>', array['created_by'])`; el motivo se anota en `PARCIALES` de la prueba. Hoy: `crm_actividades` (autor en `autor_id`; una actividad se borra, no se archiva), `productos_conversiones` (una conversión se quita, no se archiva) y, sin `archivado_en`, los documentos, líneas, costos de líneas, lotes y niveles de Existencias.
- Exentas, con su motivo en `EXENTAS` de la prueba: historial, registros de acceso, configuración y datos que solo escriben funciones propias. Hoy: `crm_campos_def`, `crm_cambios`, `crm_vinculos_externos`, `crm_salud`, `crm_consentimientos`, `crm_accesos_salud`, `productos_cambios`, `productos_lineas`, `inventario_movimientos`, `inventario_movimientos_valor`, `inventario_saldos` e `inventario_costos`.
- Un historial por trigger no anota `updated_by` ni `creado_via` como campos cambiados.
- Las tablas del núcleo (00 a 09) no entran en el contrato.

## Moneda como par (PP-DEC-24)

Un importe son dos columnas que van juntas o vacías:

```sql
total public.importe not null,
total_moneda public.codigo_moneda not null,
constraint <tabla>_total_moneda_check check ((total is null) = (total_moneda is null))
```

- `importe` es `numeric(18,4)` sin NaN: hasta 14 cifras enteras y 4 decimales. `codigo_moneda` es el código ISO 4217 en tres letras mayúsculas, la misma regla de `instalacion.moneda_base`.
- El check de pareja va siempre, también si las dos columnas son obligatorias.
- Dos columnas y no un tipo compuesto: la API filtra, ordena y suma columnas simples; un compuesto llega como objeto y su `not null` no mira los campos.
- La moneda por defecto es `instalacion.moneda_base`: la pone el cliente al escribir. Con una sola moneda por instalación (D-15, opción a) no hay tasas.
- Una columna `numeric` con nombre de dinero (`importe`, `precio`, `valor`, `total`, `saldo`, `costo`, `impuesto`, `descuento`, `pago`…) la rechaza la prueba: va en `public.importe` con su moneda.
- La API entrega el importe como número JSON: el navegador lo lee exacto hasta 15 cifras significativas. Un módulo con importes de más cifras los lee como texto (`select('total::text')`) y los valida como cadena: `validarImporte` cuenta las cifras del texto. Un número con más de 4 decimales (una suma hecha en el navegador, 0.1 + 0.2) se redondea a 4, como al guardarse en la base.
- En el navegador: `esCodigoMoneda`, `validarImporte` y `fmtImporte` de `src/lib/moneda.ts` (formato es-CO, «COP $ 1.234.567»).

## Numeración de documentos (PP-DEC-25)

Un consecutivo sale de una serie de `public.series` (`09b-numeracion.sql`) con `series_siguiente(clave, fecha)`, nunca de un `max() + 1` en el navegador ni en una función.

| Columna | Qué |
|---|---|
| `clave` | nombre de la serie (`factura`, `cotizacion`): minúsculas, cifras y `_`, hasta 40 |
| `prefijo`, `relleno` | `'F-'` y 4 dan `F-0001`; un número más largo que el relleno no se corta |
| `actual` | último número entregado de una serie sin huecos; solo lo escribe `series_siguiente` |
| `tope` | último número permitido (rango de una resolución); null es sin tope |
| `vigente_desde`, `vigente_hasta` | fechas en las que la serie numera; null es sin límite |
| `reinicio` | `nunca`, `anual` o `mensual`; con reinicio el número lleva el periodo: `COT-2026-0001` |
| `modo` | `con_huecos` o `sin_huecos`; se fija al crear la serie |

- `con_huecos` (cotizaciones, pedidos): cada serie tiene su secuencia `serie_<clave>` y, con reinicio, una por periodo (`serie_<clave>-2026`, `serie_<clave>-2026-01`) que se crea al pedir el primer número del periodo. Nada se reinicia con `setval`, que no se deshace con la transacción. No bloquea a nadie, salvo el primer número de un periodo pedido a la vez por dos documentos: el segundo espera hasta 2 s. Un número entregado no vuelve aunque la transacción se deshaga.
- `sin_huecos` (lo fiscal): bloquea la fila de la serie dentro de la transacción del documento; si esa transacción se deshace, el número también. Espera hasta 2 s (`lock_timeout`) a que termine otro documento y luego falla con la pista `series_ocupada`.
- Fuera de vigencia (`series_fuera_de_vigencia`), con el tope agotado (`series_agotada`) o con una fecha de un periodo ya pasado (`series_periodo`) no entrega número: el documento no se publica.
- La fecha del documento decide la vigencia y el periodo. Sin fecha, `series_siguiente` usa hoy en la zona de la instalación (`instalacion.zona_horaria`, por defecto America/Bogota), no la de la sesión, que en Supabase es UTC.
- El número fiscal se asigna al publicar, no al crear el borrador. La función `security definer` que publica el documento pide el número en la misma transacción en la que cambia su estado:

```sql
update public.<documentos>
   set numero = public.series_siguiente('<serie>', fecha)
 where id = p_id;
```

- Una serie sin huecos no se pide suelta por la API (una ruta que termina en `/rpc/series_siguiente`): quedaría un número sin documento. `series_siguiente` solo la ejecutan la service role y las funciones `security definer`.
- Quien tiene `gestionar_series` (un administrador por serlo) ve las series, crea una y cambia prefijo, relleno, tope y vigencia. Nadie escribe `actual` ni `periodo` por la API, tampoco un administrador. En una serie con huecos `actual` queda en 0: el último número está en su secuencia.
- Quien tiene `gestionar_series` puede crear una serie con cualquier clave antes de que se active el módulo que la usa, y el modo no cambia después. Por eso el archivo de esquema de un módulo, después de sembrar su serie con `on conflict do nothing`, comprueba que el modo y el reinicio son los que espera y aborta si no coinciden.

## Máquina de estados (PP-DEC-26)

Los estados de un documento se declaran como datos (`09c-estados.sql`) y cambian solo con `aplicar_transicion`:

- `estados_entidades`: la entidad (`factura`) y su tabla, que lleva `id uuid` y `estado text`. Se registra con `select public.estados_registrar('factura', 'public.facturas');` desde el archivo del módulo; solo la ejecuta el dueño.
- `estados`: clave, nombre, categoría fija (`borrador`, `en_curso`, `aprobado`, `hecho` o `anulado`), orden y un solo `inicial` por entidad.
- `estados_transiciones`: desde, hacia y el permiso que exige (`has_perm`). Lo que no está en la tabla no se puede hacer.
- `aplicar_transicion(entidad, id, desde, hacia)` comprueba la transición y el permiso, hace `update … where id = … and estado = desde` y exige exactamente una fila: si no, error `40001` con la pista `estados_conflicto` (otro lo cambió antes, no existe o la RLS no lo deja cambiar) y la pantalla recarga. Cada cambio deja una fila `estados.transicion` en `audit_log`. Es `security invoker`: la RLS de la tabla del documento decide quién lo toca, y quien llama necesita `update` sobre su columna `estado`.
- El trigger `zy_estados_guardia` (función `estados_guardia`) obliga a crear el registro en el estado inicial, rechaza cualquier `update` del estado que no venga de `aplicar_transicion` y solo deja borrar un registro cuyo estado es de la categoría `borrador` (pista `estados_borrado`): un documento aprobado, hecho o anulado no sale de la máquina borrándose. Un administrador tampoco se salta una transición que no está en el catálogo ni borra fuera de borrador (D-9); sin sesión (service role, SQL Editor) no hay permiso y nada cambia.
- La guarda se dispara en todo `update`, no solo en los que nombran `estado`, y su nombre la pone después de los BEFORE de los módulos y justo antes de `zz_contrato_sellar`: ve el estado final de la fila aunque otro trigger lo haya cambiado.
- La tabla registrada es una tabla simple: ni particionada ni partición. No admite altas sin sesión (anon): la guarda lee el catálogo con los permisos de quien escribe.
- Las pantallas leen los tres catálogos para pintar el estado y los botones; la API no los escribe.

## Unidad y factor en las líneas

Toda tabla de Inventario, Compras, Ventas o Facturación que cuente un producto se crea en el archivo de su módulo y luego llama:

```sql
select public.productos_aplicar_linea('public.<tabla>', '<modulo>', <con_impuesto>);
```

La función (`22-catalogo.sql`, solo la ejecuta el dueño) añade lo que falte, comprueba el tipo de lo que ya estaba, pone las llaves `on delete restrict`, el índice `<tabla>_producto_idx` y el trigger `productos_linea_preparar`, y registra la tabla en `productos_lineas`:

| Columna de la línea | Qué |
|---|---|
| `producto_id uuid not null` | Llave a `productos(id)`: un producto con líneas no se borra, se archiva |
| `producto_codigo`, `producto_nombre` | Copia al crear la línea: el documento no cambia si se renombra el producto |
| `unidad text not null` | Llave a `productos_unidades(clave)`; nula al insertar es la unidad base |
| `factor numeric(18,6) not null` | Copia de `productos_factor` al crear la línea; corregir el catálogo después no la cambia |
| `cantidad numeric(18,6) not null` | En la unidad de la línea |
| `cantidad_base` | Generada: `round(cantidad * factor, 6)`, la que suman inventario y avance |
| `impuesto`, `porcentaje_impuesto` | Solo con `con_impuesto`: la clase (nula al insertar, la del producto) y la copia de su porcentaje |

- Lo que el cliente mande en las copias se ignora; en un cambio solo se recalcula lo que depende de lo que cambió. Si cambia el producto, la unidad y la clase que no cambian en el mismo `update` se toman del producto nuevo. La unidad base y la clase del propio producto valen aunque estén archivadas.
- El factor es 1 o más, o el inverso de un entero (`0.001` sí, `0.083333` no): la unidad base es la menor en la que se cuenta el producto y así todo factor guardado es exacto.
- La unidad base de un producto no cambia si tiene conversiones, precio de lista o líneas en cualquier tabla registrada; su código tampoco cambia con líneas. Una línea nueva y un cambio de unidad base o de código no se cruzan: el trigger de la línea toma un bloqueo compartido por producto y el cambio de unidad uno exclusivo (un `for share` no sirve aquí: exige la política de update de `productos`, que no tiene quien escribe una línea).
- Una tabla con llave hacia `productos(id)` sin pasar por la función la detectan la comprobación 24 de `verificar.sql` y `esquema.test.ts`, salvo las de la lista cerrada `NO_LINEAS` (ver «Libro de existencias»).

## Fecha de bloqueo (PP-DEC-37)

La fecha de bloqueo es el último día cerrado: nada se publica ni se anula con fecha igual o anterior, tampoco un administrador. Es del núcleo (`09d-bloqueo.sql`), no de un módulo.

- `bloqueos` es un historial de solo inserción: la vigente es la fila de mayor `id` de su ámbito. Mover la fecha, hacia delante o hacia atrás (reabrir), es insertar otra fila con motivo de 3 a 300 caracteres; autor y hora los pone el trigger `bloqueos_sellar`. Sin filas no hay bloqueo.
- La lee todo miembro, la inserta un administrador (Administración → Cierre) y nadie de la API la cambia ni la borra, tampoco la service role. No admite una fecha futura.
- Todo lo que publique o anule un documento con fecha llama `perform public.bloqueo_exigir(fecha, 'global');` en su transacción, antes de escribir. Falla con la pista `bloqueo_periodo`, también con fecha nula. `bloqueo_fecha('global')` devuelve la vigente para las pantallas.
- Cerrar y publicar no se cruzan: `bloqueo_exigir` toma un bloqueo asesor compartido hasta el fin de la transacción y `bloqueos_sellar` el exclusivo de la misma llave.
- Solo existe el ámbito `global`; el de impuestos lo añade Facturación en un `09e`.

## Terceros en los documentos

Toda tabla de Compras, Ventas o Facturación que nombre un tercero se crea en el archivo de su módulo y luego llama a una de las dos formas (diseño en `docs/modulos/terceros.md`, 2.6; comprobaciones 43 a 48 de `verificar.sql` y sección 23 de la simulación):

```sql
select public.terceros_aplicar_referencia('public.<tabla>', '<modulo>');                          -- obligatoria
select public.terceros_aplicar_referencia('public.<tabla>', '<modulo>', p_obligatoria => false);  -- opcional
```

La función (`25-terceros.sql`, solo la ejecuta el dueño) añade lo que falte, pone la llave `on delete restrict`, el índice `<tabla>_tercero_idx` y el trigger `terceros_referencia_preparar`:

| Columna del documento | Qué |
|---|---|
| `tercero_id uuid` | Llave a `terceros(id)`: un tercero con documentos no se borra, se archiva. `not null` si es obligatoria |
| `tercero_nombre` | Copia del nombre; `not null` si es obligatoria |
| `tercero_tipo_documento`, `tercero_numero_documento`, `tercero_dv` | Copia de la identificación; el tipo y el número son `not null` si es obligatoria |

- En la opcional, el check `<tabla>_tercero_copia_check` exige que sin tercero no haya copias. El modo no cambia después: volver a llamar con el otro falla (`terceros_referencia_modo`).
- Las copias se escriben en el alta y al cambiar de tercero; lo que mande el cliente se ignora. Corregir el tercero no cambia lo ya escrito. Poner `tercero_nombre` en nulo refresca la copia.
- Un tercero archivado no entra en un alta ni en un cambio de tercero (`terceros_archivado`).
- **Copia cerrada fuera de borrador.** Cambiar de tercero o refrescar la copia solo se admite en borrador. En una tabla registrada en `estados_entidades` lo cierra el trigger (`terceros_referencia_cerrada`); en una sin máquina de estados lo tiene que cerrar el módulo, y la comprobación 47 la marca con AVISO.
- La publicación que quiera llevar los datos del día refresca la copia antes de `aplicar_transicion`.
- Una sola referencia por tabla, con la columna `tercero_id`.
- El rol de cliente o proveedor lo asegura la función `security definer` que publica el documento, con `terceros_rol_asegurar(tercero, rol)`.

## Totales e impuestos de un documento

Los totales de un documento los calcula la base. Hoy los tiene la orden de compra (diseño en `docs/modulos/compras.md`, sección 5); Ventas y Facturación siguen la misma regla. Todo importe usa `round` de Postgres (la mitad, lejos de cero) y la moneda base.

| Qué | Cálculo |
|---|---|
| Subtotal de la línea | `round(cantidad × precio_unitario, 2)`, en la unidad de la línea |
| Base de una clase | suma de los subtotales de las líneas con la misma clase de impuesto y porcentaje |
| Valor de una clase | `round(base × porcentaje / 100, 2)` |
| Subtotal del documento | suma de los subtotales de las líneas |
| Impuestos del documento | suma de los valores del desglose |
| Total | subtotal más impuestos |

- Dos decimales, aunque `importe` guarde cuatro.
- El impuesto se calcula por clase, no por línea: el redondeo no se acumula y el total coincide con la forma usual de la factura.
- Una clase exenta o excluida aparece en el desglose con su base y valor 0.
- El tipo de la clase (`iva`, `inc`, `otro`) solo se copia: todas se calculan como porcentaje sobre la base.
- Una sola definición del cálculo, `compras_orden_desglose` (invoker): la usan la pantalla en borrador y la emisión. `src/modulos/compras/lib/totales.ts` es solo la vista previa de la línea que se escribe.
- Los totales se congelan al salir de borrador, en la cabecera y en una tabla de desglose (`compras_ordenes_impuestos`) que la API no escribe. Volver a borrador los borra. No los mantiene un trigger.

### Umbral de aprobación

- Vive en `instalacion.ajustes.compras.umbral_aprobacion` como número JSON; lo cambia un administrador en Administración → Compras, y la pantalla no guarda sobre una fila de `instalacion` que cambió desde que la leyó.
- Se compara con el total, impuestos incluidos, y es estricto: un total igual al umbral no pasa por aprobación.
- Clave ausente o `null`: sin aprobación por monto. Cualquier otra cosa que no sea un número entre 0 y el máximo de `importe` (un texto, un negativo) falla cerrado: umbral 0.
- Se copia en la orden al emitir: cambiarlo después no mueve las órdenes ya emitidas.

## Puentes entre módulos

Un puente es un archivo de esquema que solo tiene sentido con dos módulos activos. Ningún módulo nombra en su propio archivo las tablas de otro del que no depende (`depende`): lo que los une va en el puente.

### Declaración

El módulo de número mayor de la pareja lo declara en `src/lib/modulos.ts`, una sola vez:

```ts
integra: ['inventario'],
puentes: { inventario: ['29b-compras-inventario.sql'] },
```

La clave está en `integra`; cada archivo empieza por el número del módulo que lo declara seguido de una letra, y una corrección del puente se suma a la lista (si no, el instalador la tomaría por corrección del módulo y la aplicaría sin el otro). Lo vigila `modulos.test.ts`.

### Cómo lo aplica el instalador

- `modulos.mjs --activar X` aplica los archivos de X sin los puentes y después, por cada pareja de X que queda activa: las correcciones pendientes del otro módulo y los archivos de puente. Si algo falla, X no se marca activo; repetir la orden lo reintenta.
- `--activar`, `--desactivar` y `--limites` toman un bloqueo asesor de sesión antes de leer qué está activo; la segunda orden simultánea sale sin cambiar nada. El archivo de puente toma además el suyo, con otra clave, dentro de su transacción.
- `--listar` muestra los puentes pendientes. La comprobación 58 detecta los dos módulos activos con el puente sin aplicar.
- Desactivar un módulo no quita el puente. Si desactivarlo dejaría documentos del otro sin poder anularse, el puente lo impide con una guarda sobre `modulos_instalacion`.
- El código que necesita el puente falla cerrado si falta (`compras_puente_pendiente`).

| Caso (Compras y Existencias) | Qué pasa |
|---|---|
| Solo Compras | Se aplica `29`, no `29b`: las recepciones solo cambian lo recibido |
| Existencias primero | `--activar compras` aplica `29`, `24b` si faltaba y `29b` |
| Compras primero | `--activar inventario` aplica `24`, `24b` y `29b` |
| Existencias instalado pero inactivo | El puente espera a que se reactive con `--activar inventario` |
| Desactivar Existencias con recepciones publicadas que lo movieron | Falla (`compras_existencias_vinculadas`) y nada cambia |
| Desactivar Existencias sin ellas | Se desactiva; desde ahí las recepciones solo cambian lo recibido |

Las recepciones publicadas con Existencias inactivo no entran al activarlo.

### Interfaz externa de Existencias

Otro módulo mueve existencias solo con las dos funciones de `24b-inventario-externa.sql`; no escribe en sus tablas.

```text
inventario_entrada_externa(origen, origen_id, bodega, fecha, lineas jsonb, referencia) returns uuid
inventario_anular_externa(origen, origen_id, motivo) returns void
```

- `origen` es `compras` o `ventas`. La entrada es idempotente por `(origen, origen_id)`: repetirla devuelve el documento ya publicado.
- Pasan por `inventario_aplicar`: la misma fecha de bloqueo, los mismos bloqueos, la misma serie y la transición, que exige `publicar_inventario` a la sesión.
- Son `security invoker` y solo del dueño: las llama la función `security definer` del otro módulo, que ya comprobó su permiso. Ningún rol de la API las ejecuta.
- **Guarda.** El trigger `inventario_externa_guardia` impide anular un documento con `origen` distinto de `manual` si la pila de llamadas (`PG_CONTEXT`) no muestra `inventario_anular_externa` de `public` con su firma; con una función del mismo nombre en otro esquema no hay paso. No lee variables de sesión ni tablas temporales: la sesión no tiene ninguna marca que fijar. Así un documento nacido en otro módulo se anula solo desde él.

## Funciones exentas del freno de auditoría

`audit_log_freno()` limita a 300 por hora y miembro las filas de auditoría de origen `cliente`. Las funciones de lote que escriben la suya con la sesión están en una lista de exentas, reconocidas por la pila de llamadas. La lista nace en `02b-auditoria-freno.sql`, `02d-auditoria-exentas.sql` la amplía y la definición vigente es la de `02e-auditoria-pila.sql`: `aplicar_transicion`, `crm_exportar`, `productos_importar`, `terceros_importar` y `terceros_exportar`. Desde `02e` la exención exige una línea de marco de la pila (columna 0, dos palabras, la firma exacta y el número de línea), con el criterio de la guarda de `24b`: un comentario que cite la firma dentro de una sentencia no exime.

Para añadir una:

1. Un archivo nuevo del núcleo (`02` con la letra siguiente), con bloque 0 que exija el anterior, que redefina `audit_log_freno()` con el cuerpo vigente idéntico salvo el `case`, donde suma la acción y la firma de la función, y con su verificación final. Un archivo aplicado no se edita.
2. El archivo del módulo que trae la función exige ese archivo en su bloque 0.
3. Se actualizan las pruebas del freno en `esquema.test.ts` (la lista esperada y los archivos donde buscan la definición vigente; exigen que toda función que escribe auditoría de cliente esté en la lista) y la simulación prueba la exención. La comprobación 28 de `verificar.sql` saca la lista de la función vigente.

Las filas de una función exenta no tienen tope: la función exige su propio permiso.

## Libro de existencias

Las existencias se mueven solo por documentos publicados (`24-inventario.sql`; diseño en `docs/modulos/inventario.md`).

- **Movimiento** (`inventario_movimientos`): una cantidad en unidad base que va de una ubicación (`desde_id`) a otra (`hacia_id`). Las ubicaciones son las bodegas internas y tres virtuales del sistema: proveedor, cliente y ajuste. Nace de una línea (`linea_id`) al publicar. El libro es de solo inserción, también para el dueño y la service role (`inventario_libro_inmutable`).
- **Saldo** (`inventario_saldos`): cantidad por producto, bodega interna y lote, materializada en la misma transacción que el movimiento. Es siempre la suma del libro (comprobación 36).
- **Costo** (`inventario_costos`, `inventario_movimientos_valor`, `inventario_lineas_costos`): promedio ponderado por producto, global, en orden de registro (no de fecha) y sin reproceso. Vive en tablas aparte con RLS `ver_costos`, no en columnas ocultas.
- **Reverso**: anular no borra ni edita; escribe el movimiento inverso, con la fecha del documento original y `revierte_id`. Cada movimiento se revierte una sola vez.
- Solo `inventario_publicar` e `inventario_anular` (definer) escriben libro, saldos, costos y lotes, a través de `inventario_aplicar`. La API no tiene `update` sobre el estado del documento.
- Orden de bloqueo, siempre el mismo: documento, líneas, bodegas y productos, costos por `producto_id`, lotes y saldos, con `lock_timeout` de 3 s. Nada se lee para calcular antes de tener su fila bloqueada.
- **`NO_LINEAS`**: `inventario_lotes`, `inventario_movimientos`, `inventario_saldos`, `inventario_costos` e `inventario_niveles` tienen llave a `productos(id)` sin ser líneas: guardan la cantidad en unidad base y un reverso de un producto archivado tiene que poder escribirse. La lista es cerrada y vive en `verificar.sql` y en `esquema.test.ts`.
- **`22-catalogo.sql` no se reejecuta después de `24-inventario.sql`.** Su bloque final no conoce `NO_LINEAS` y aborta. El instalador no lo reejecuta (salta lo ya aplicado por su sha256); no se pega a mano en el SQL Editor una concatenación de `22-catalogo.sql` sobre una base con Existencias instalado.
