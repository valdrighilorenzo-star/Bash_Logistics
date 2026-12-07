# Módulo Terceros (`terceros`, fase 0.7): diseño

Documento que siguen los implementadores del módulo `terceros`. No es SQL ejecutable ni código: fija el modelo, los permisos, las funciones, las pantallas, las pruebas y el plan de archivos. Redactado el 2026-12-07 sobre la rama `bl/diseno-ter` (último paso 0.7.14b, e88f20a), con `docs/modulos/productos.md` como plantilla, `docs/modulos/inventario.md` como módulo hermano y los valores que fijó la directora (sección 1.3). Sin revisión de críticos todavía. Lo que es del usuario está en la sección 9.

## Cómo leer

| Si eres… | Lee |
|---|---|
| Quien escribe `25-terceros.sql` y `21e-crm-terceros.sql` | 1, 2, 3, 4 y 10 |
| Quien escribe las pantallas | 1, 2.2 (identificación), 3 (permisos), 4 (firmas) y 5 |
| Quien escribe las pruebas | 2.2, 6 y 7 |
| Quien escribe Compras o Ventas | 2.6, 4.7, 4.8 y 10 |
| Quien revisa | 1, 2.5, 3, 8, 9 y 10 |
| El usuario | 1 y 9 |

## Reglas para agentes

- Dos archivos de esquema: `supabase/esquema/25-terceros.sql` (módulo, lo aplica `modulos.mjs --activar terceros`) y `supabase/esquema/21e-crm-terceros.sql` (corrección del CRM que solo llama al puente, 2.5). Los dos idempotentes, con bloque 0 de requisitos y bloque final de verificación que aborta, como `22-catalogo.sql`.
- «Aplicado» significa lo mismo que en `productos.md`: registrado en `esquema_aplicado` con su sha256. Antes, el archivo se itera con `tools/instalar/ensayar.mjs --simular` hasta que la sección 23 de la simulación salga entera en OK. Después no se edita: un cambio va en `25b-…` (PP-DEC-02).
- `25-terceros.sql` no nombra ninguna tabla del CRM fuera del cuerpo de `terceros_puente_crm` (plpgsql, que no valida tablas al crearse): el módulo se activa sin el CRM y una función `language sql` que nombrara `crm_cuentas` abortaría el archivo.
- Toda tabla nueva aplica el contrato (`contrato_aplicar`) salvo `terceros_cambios` (exenta, 2.7). Ninguna columna `numeric` lleva un nombre de dinero (`NOMBRE_DINERO`): el plazo se llama `condicion_pago_dias` y es `smallint`.
- Ninguna función `security definer` fuera de la de 4.1. Cada función lleva `set search_path = public, pg_temp`, `revoke … from public, anon` y su grant explícito.
- Datos de personas: todo campo de nombre, documento, correo, teléfono y dirección toma sus atributos de `campoPersona` (`src/lib/campos.ts`, PP-DEC-20). Ningún `placeholder` en los formularios de este módulo: un número de documento, un teléfono o una dirección inventados pueden coincidir con uno real. Nada de salud ni de datos sensibles: ninguna columna los pide y ninguna se copia de `crm_salud`.
- Las pantallas no llevan leyendas explicativas ni emojis; las acciones son botones; todo `<input>` y `<textarea>` lleva `autoComplete="off"`.
- Las decisiones de la sección 9 se implementan con la opción recomendada mientras el usuario no diga otra cosa, y se anotan como PP-DEC al cerrar el paso. Las marcadas «antes del paso N» se confirman antes de ese paso.

## 1. En resumen y alcance

> **En resumen.** Una tabla `terceros` neutral, propia del módulo, para toda persona natural o jurídica con la que la empresa compra, vende o se relaciona: identificación colombiana (tipo, número normalizado y dígito de verificación del NIT calculado y comprobado por la base), nombre o razón social, responsabilidades tributarias como campos simples, correo, teléfono y dirección principales. Cliente y proveedor son filas de rol que se asignan a mano o cuando el tercero entra en su primer documento publicado de Ventas o Compras, con su condición de pago y su moneda. Contactos adicionales en una tabla hija. Una cuenta del CRM se vincula uno a uno con un tercero por una tabla puente que solo existe si los dos módulos están instalados: Terceros no depende del CRM. Compras y Ventas pasan a depender de `terceros` en lugar de `crm`. Tres permisos: ver, editar y exportar. Importador por función de base con simulacro y exportador con permiso propio, tope y auditoría.

### 1.1 Qué entra

| Pieza | Qué es |
|---|---|
| Tercero | Naturaleza (natural o jurídica), tipo y número de documento, DV del NIT, razón social o nombres y apellidos, nombre comercial, responsable de IVA, régimen simple, gran contribuyente, autorretenedor, correo, teléfono, dirección, municipio, código de municipio, país, notas, activo o archivado |
| Roles | Cliente y proveedor como filas de `terceros_roles`, con condición de pago en días y moneda; asignados a mano, por importación o a demanda por el primer documento publicado |
| Contactos | Personas de contacto del tercero: nombre, cargo, correo, teléfono, notas |
| Vínculo con el CRM | Tabla puente uno a uno entre `terceros` y `crm_cuentas`, creada solo cuando ambos módulos están instalados |
| Contrato de referencias | `terceros_aplicar_referencia`: la función con la que Compras, Ventas y Facturación crean la llave a `terceros` con copias congeladas de nombre y documento |
| Historial | Cambios del tercero, sus roles, sus contactos y su vínculo, escrito solo por trigger, con supresión al borrar (Ley 1581) |
| Importador CSV | Alta y actualización por tipo y número desde un CSV, con vista previa, simulacro en la base y reporte |
| Exportador CSV | Lista filtrada en un CSV reimportable, por una función con `exportar_terceros`, tope y fila en la auditoría |

### 1.2 Qué queda fuera y por qué

| Fuera | Por qué | Cómo queda la puerta abierta |
|---|---|---|
| Varias direcciones (facturación, entrega, sucursales) | Valor fijado: una principal en la fila | Tabla hija `terceros_direcciones` con tipo y una principal cuando Ventas lo pida; la fila conserva la principal |
| Motor de impuestos y retenciones | Es de Facturación (BL-61, BL-62, fase 0.9) | Los cuatro campos tributarios son las entradas que ese motor necesita; Facturación los convierte en códigos de responsabilidad fiscal (2.1) |
| Cupo de crédito, listas de precios por cliente, descuentos | Dependen de Ventas y Cartera | Columnas en `terceros_roles` (rol cliente), con importes como par (PP-DEC-24) |
| Bloquear un proveedor o un cliente | Nadie lo pidió | Columna `bloqueado_en` en `terceros_roles`, que Compras y Ventas leerían al publicar |
| Sincronización con el CRM | El vínculo es una relación, no una copia viva (decisión 9.6) | Crear un tercero desde una cuenta copia los datos una vez; luego cada uno se edita por su lado |
| Contactos en el importador | BL-44 los prevé con el importador general | Una segunda plantilla de contactos por tipo y número del tercero |
| Cuentas bancarias del proveedor | No están en el alcance y son datos financieros de personas | Tabla hija con su propio permiso cuando Compras pague por transferencia |
| Catálogo DIVIPOLA de municipios | Lo carga Facturación verificado contra la fuente oficial | `codigo_municipio` ya existe con su forma (cinco cifras); Facturación añade la llave al catálogo |
| Identificador externo para reimportar | BL-44 | `crm_vinculos_externos` es del CRM; Terceros tendrá el suyo con BL-44 |
| Multiempresa o terceros compartidos entre instalaciones | PP-DEC-01 | Ninguna |

### 1.3 Valores fijados por la directora

Reversibles; se registran como PP-DEC al implementarse:

1. D-3 opción c: tabla `terceros` neutral, del módulo `terceros` (ni del CRM ni del núcleo), con enlace opcional a `crm_cuentas` en los dos sentidos, sin que `terceros` dependa de `crm`. `depende: []`, `integra: ['crm']`.
2. Identificación colombiana: tipo de documento (CC, CE, NIT, TI, pasaporte, PEP, PPT, NIT de extranjero y documento extranjero), número normalizado, DV del NIT calculado y comprobado en la base, unicidad de (tipo, número) también entre archivados. Persona natural o jurídica, razón social o nombres y apellidos, nombre comercial.
3. Roles a demanda (BL-35): cliente y proveedor asignados al primer documento de Ventas o Compras, o a mano. Datos mínimos de proveedor: condición de pago en días y moneda por defecto. Responsabilidades tributarias como campos simples, sin motor de impuestos.
4. Una dirección principal y correo y teléfono principales en la fila; contactos adicionales en tabla hija simple. Nada de salud ni datos sensibles.
5. Permisos `app_terceros`, `edit_terceros` y `exportar_terceros` (como `exportar_crm`, BL-12a). Importador por función de base con simulacro (como `productos_importar`) y exportador.
6. Archivo `25-terceros.sql`. Compras y Ventas pasan a depender de `terceros` en lugar de `crm` (cambio en `modulos.ts` en este módulo; ajusta PP-DEC-22).
7. Altas idempotentes (`src/lib/altas.ts`, `idAlta.ts`) y pautas de interfaz ya integradas (`Dialogo` con `sucio`, `ErrorCarga`, `Resumen` en rejilla).

### 1.4 Decisiones técnicas que fija este diseño

Se registran como PP-DEC al implementarse; no son del usuario.

1. El vínculo con el CRM es una tabla puente (`terceros_cuentas_crm`), no una columna en `terceros` ni en `crm_cuentas`. Con una columna, el `on delete set null` de la llave dispararía los triggers de la tabla vinculada con los permisos de quien borra la cuenta, y la supresión de una cuenta (Ley 1581) fallaría por un permiso de Terceros. En la puente, borrar cualquiera de los dos lados borra la fila en cascada sin tocar el otro (2.5).
2. La puente la crea una sola función, `terceros_puente_crm()` (solo el dueño), que llaman `25-terceros.sql` al final y `21e-crm-terceros.sql`. Así se crea sea cual sea el orden de activación sin cambiar `archivosDeModulo`: si el CRM ya estaba, la crea el 25; si llega después, la crea el 21e, que `modulos.mjs --activar crm` aplica como corrección pendiente (2.5).
3. Tipo de documento como `text` con check y claves cortas (`cc`, `nit`…), no como catálogo editable: es normativo y la instalación no lo cambia. El código DIAN de cada tipo lo fija Facturación contra el anexo técnico vigente (tabla de 2.2, a confirmar).
4. El DV se comprueba con un check que llama a la función inmutable `terceros_dv`, no solo en un trigger: vale también para la service role y el instalador, y ningún dato viejo puede quedar con un DV que no cuadra (comprobación 45).
5. Roles como filas (`terceros_roles`) y no como marcas booleanas: cada rol lleva sus propios datos (condición de pago, moneda) y los de cliente crecerán con Ventas y Cartera sin tocar `terceros`.
6. El rol a demanda lo asigna la función de publicar de cada documento, que ya es `security definer`, llamando a `terceros_rol_asegurar` (solo el dueño). Terceros no necesita otra definer para eso (4.7).
7. Los documentos copian nombre y documento del tercero al crearse (`terceros_aplicar_referencia`, 2.6), como las líneas copian el producto. Por eso corregir el documento de un tercero con documentos se admite (decisión 9.3) sin reescribir lo emitido, y no hace falta un registro de tablas como `productos_lineas`: la comprobación 47 recorre las llaves hacia `terceros(id)`.
8. Leen el módulo quienes ven Terceros y quienes ven un módulo que depende directamente de él (`terceros_puede_leer()`, como `productos_puede_leer()`).
9. Exportar es un permiso propio con función de base, tope y auditoría, como `crm_exportar`. Igual que allí, gobierna la exportación de la pantalla y no la lectura masiva por la API (riesgo en 10).
10. Un solo historial, `terceros_cambios`, para el tercero, sus roles, sus contactos y su vínculo; al borrar se suprime, como `crm_cambios` (2.7).
11. La importación decide crear, actualizar o sin cambio en la base, como `productos_importar` (dirección de BL-44), con la clave (tipo, número) de BL-16.

## 2. Modelo de datos

Todas las tablas viven en `public`, con RLS, la política restrictiva `modulo_terceros` (`aplicar_politica_modulo`) y `exigir_mfa` (`aplicar_exigir_mfa()` al final del archivo). La puente lleva además `modulo_crm`. Orden de creación: funciones de identificación (4.5), `terceros`, `terceros_roles`, `terceros_contactos`, `terceros_cambios`, triggers, funciones de API y, al final, `terceros_puente_crm()` y su llamada. El bloque 0 exige `00b-contrato-tabla.sql`, `02-auditoria.sql`, `04-instalacion-modulos.sql` (`aplicar_politica_modulo`, `instalacion.pais`, `instalacion.moneda_base`) y `pg_trgm` en `extensions` (lo crea si falta y aborta si está en otro esquema, como `22-catalogo.sql`).

### 2.1 `terceros`

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `id` | `uuid` | PK, `gen_random_uuid()` | Lo que referencian roles, contactos, vínculo y documentos. El formulario lo genera para el alta idempotente |
| `naturaleza` | `text not null` | check `naturaleza in ('natural', 'juridica')` | Decide qué nombre lleva y qué tipos de documento admite |
| `tipo_documento` | `text not null` | check `tipo_documento in ('cc', 'ce', 'ti', 'nit', 'pas', 'pep', 'ppt', 'nit_ext', 'doc_ext')`; check `terceros_tipo_naturaleza_check` `naturaleza = 'natural' or tipo_documento in ('nit', 'nit_ext')` | Una persona jurídica solo se identifica con NIT (o NIT de otro país). Una persona natural puede tener NIT (su cédula con DV, si está inscrita en el RUT) |
| `numero_documento` | `text not null` | check `terceros_numero_check`: `tipo_documento in ('cc', 'ti', 'nit')` exige `^[1-9][0-9]{2,14}$`; los demás `^[0-9A-Z]{3,20}$` | Normalizado por el trigger (2.2). Sin ceros a la izquierda en los numéricos: un cero delante es casi siempre un error de digitación y daría dos terceros para la misma persona |
| `digito_verificacion` | `smallint` | check `(tipo_documento = 'nit') = (digito_verificacion is not null)`; check `terceros_dv_check` `tipo_documento <> 'nit' or digito_verificacion is not distinct from public.terceros_dv(numero_documento)` | Solo el NIT lo lleva. Lo calcula el trigger si llega nulo; si llega, la base lo compara. `is not distinct from`: `terceros_dv` devuelve nulo ante un número inválido y una comparación con nulo dejaría pasar el check |
| `razon_social` | `text` | check 1 a 200 caracteres | Persona jurídica |
| `nombres`, `apellidos` | `text` | check 1 a 100 caracteres cada uno | Persona natural; `apellidos` puede faltar (personas extranjeras con un solo nombre) |
| — | | check `terceros_nombre_check`: `(naturaleza = 'juridica' and razon_social is not null and nombres is null and apellidos is null) or (naturaleza = 'natural' and razon_social is null and nombres is not null)` | Un nombre por naturaleza, sin mezclas |
| `nombre_comercial` | `text` | check 1 a 200 caracteres | Opcional, para los dos |
| `nombre` | `text generated always as (…) stored` | | `razon_social` en una jurídica; `nombres` y `apellidos` unidos por un espacio en una natural. Lo que muestran listas, selectores y copias |
| `nombre_normalizado` | `text generated always as (…) stored` | índice `terceros_nombre_normalizado_idx` entre los no archivados | `lower` con espacios reducidos, calculado desde las columnas base (una generada no puede leer otra generada). Mismo motivo que en `productos`: con la RLS, un índice de expresión no se usa |
| `responsable_iva` | `boolean` | | Régimen de IVA: verdadero responsable, falso no responsable, nulo sin dato. Nulo y no falso: un dato tributario que nadie preguntó no debe parecer respondido |
| `regimen_simple` | `boolean not null default false` | | Régimen Simple de Tributación |
| `gran_contribuyente`, `autorretenedor` | `boolean not null default false` | | Las dos marcas que cambian las retenciones (BL-62) |
| `email` | `text` | check igual que `crm_cuentas_email_check` | Correo principal; Facturación lo usará para enviar la factura electrónica si no se fija otro |
| `telefono` | `text` | check hasta 40 caracteres | Texto libre como en el CRM; la reducción a dígitos llega con BL-19 |
| `direccion` | `text` | check hasta 300 caracteres | Dirección principal |
| `municipio` | `text` | check hasta 120 caracteres | Nombre del municipio o ciudad |
| `codigo_municipio` | `text` | check `codigo_municipio is null or codigo_municipio ~ '^[0-9]{5}$'` | Código DIVIPOLA; la factura electrónica lo exige. Sin catálogo hasta Facturación (1.2) |
| `pais` | `text not null` | check `pais ~ '^[A-Z]{2}$'` | ISO 3166-1 alfa-2. Nulo al escribir toma `instalacion.pais` (trigger); no hay `default` porque un `default` no puede leer otra tabla |
| `notas` | `text` | check hasta 2000 caracteres | |
| contrato | | `contrato_aplicar('public.terceros')` | Autoría, fechas, `creado_via` (`importacion` en el importador) y `archivado_en` |

Índices:

- `terceros_documento_unico`: único sobre `(tipo_documento, numero_documento)`, **sin condición** (valor 2 de 1.3): recuperar un documento archivado es restaurar el tercero.
- `terceros_numero_idx` sobre `numero_documento`: el aviso de mismo número con otro tipo (decisión 9.4) y la búsqueda exacta.
- `terceros_nombre_trgm`, `terceros_comercial_trgm`, `terceros_numero_trgm` y `terceros_email_trgm`: gin con `extensions.gin_trgm_ops`.
- `terceros_activos_nombre_idx` sobre `(nombre, id) where archivado_en is null`: el orden de la lista.

**Trigger `terceros_preparar`** (BEFORE INSERT OR UPDATE, invoker, nombre anterior a `zz_`):

1. Documento: separa el DV de un NIT escrito con guion (2.2) y normaliza el número con `terceros_normalizar_numero`. Si el NIT trae DV en el texto y además en `digito_verificacion`, y no coinciden, falla con pista `terceros_dv` (23514). Si `digito_verificacion` llega nulo en un NIT, lo calcula. Fuera del NIT no lo toca: un DV en otro tipo lo rechaza el check.
2. Nombres: `btrim` y espacios interiores reducidos a uno en `razon_social`, `nombres`, `apellidos` y `nombre_comercial`; un texto vacío queda nulo.
3. `email` en minúsculas y sin espacios en los extremos; `telefono`, `direccion` y `municipio` con `btrim`.
4. `pais` nulo toma `instalacion.pais`; en mayúsculas.

Es invoker: solo lee la propia fila y `instalacion`, que todo miembro lee. No necesita comprobar el permiso antes, como `productos_preparar`, porque no gasta números de una serie ni lee tablas de otros módulos.

Cambiar `tipo_documento`, `numero_documento` o `naturaleza` se admite también con documentos (decisión 9.3): queda en el historial y los documentos conservan su copia (2.6).

### 2.2 Identificación: normalización y dígito de verificación

| Clave | Tipo | Código DIAN (a confirmar en la 0.9) | Forma |
|---|---|---|---|
| `cc` | Cédula de ciudadanía | 13 | numérica |
| `ce` | Cédula de extranjería | 22 | alfanumérica |
| `ti` | Tarjeta de identidad | 12 | numérica |
| `nit` | NIT | 31 | numérica, con DV |
| `pas` | Pasaporte | 41 | alfanumérica |
| `pep` | Permiso especial de permanencia | 47 | alfanumérica |
| `ppt` | Permiso por protección temporal | 48 | alfanumérica |
| `nit_ext` | NIT de otro país | 50 | alfanumérica, sin DV |
| `doc_ext` | Documento de identificación extranjero | 42 | alfanumérica |

Los códigos son los que cita BL-16 y el anexo técnico de la factura electrónica; no se guardan aquí. Facturación los fija en su archivo, verificados contra el anexo vigente, igual que `productos_unidades.codigo_dian`.

**Normalización** (`terceros_normalizar_numero(tipo, texto)`, inmutable, y la misma regla en `src/lib/documento.ts`):

- Mayúsculas; se quitan espacios, puntos, comas y guiones.
- En un NIT, si el texto termina en guion y una cifra («900.123.456-8», «900123456 - 8»), esa cifra es el DV y no entra en el número. Sin guion, todo es número: «9001234568» se guarda como un NIT de diez cifras con su propio DV calculado (riesgo del DV pegado, 10).
- El resultado se valida con el check de 2.1; un número con letras en un tipo numérico falla con 23514.

**Dígito de verificación** (`terceros_dv(numero text) returns smallint`, `immutable`, invoker):

- Solo cifras, entre 1 y 15. Cualquier otra entrada devuelve nulo.
- Pesos de derecha a izquierda: 3, 7, 13, 17, 19, 23, 29, 37, 41, 43, 47, 53, 59, 67, 71.
- `r = suma(cifra × peso) mod 11`; DV = `r` si `r` es 0 o 1; si no, `11 − r`.

Ejemplo con 800197268 (el NIT de la DIAN, cuyo DV publicado es 4):

| Cifra (de derecha a izquierda) | 8 | 6 | 2 | 7 | 9 | 1 | 0 | 0 | 8 |
|---|---|---|---|---|---|---|---|---|---|
| Peso | 3 | 7 | 13 | 17 | 19 | 23 | 29 | 37 | 41 |
| Producto | 24 | 42 | 26 | 119 | 171 | 23 | 0 | 0 | 328 |

Suma 733; 733 mod 11 = 7; DV = 11 − 7 = **4**. Casos de borde para las pruebas: 900123456 da 8; 900000002 da residuo 1 y DV **1**; 900000009 da residuo 0 y DV **0**.

### 2.3 `terceros_roles`

| Columna | Tipo | Restricción | Por qué |
|---|---|---|---|
| `tercero_id` | `uuid not null` | FK a `terceros(id) on delete cascade` | El rol es parte del tercero; un tercero con documentos no se borra (llave `restrict` de los documentos), así que la cascada solo alcanza a terceros sin historia |
| `rol` | `text not null` | check `rol in ('cliente', 'proveedor')`; PK `(tercero_id, rol)` | Un rol una vez por tercero |
| `condicion_pago_dias` | `smallint` | check `condicion_pago_dias is null or condicion_pago_dias between 0 and 365` | Plazo de pago en días: 0 es contado; nulo, sin dato. Para un proveedor, el plazo que da; para un cliente, el que se le da. Compras y Ventas lo proponen al crear el documento |
| `moneda` | `public.codigo_moneda` | | Moneda en que factura o se le factura. Nula es la moneda base. Con una moneda por instalación (PP-DEC-24, D-15 opción a) es informativa: Compras y Ventas crean sus documentos en la moneda base y avisan si el rol dice otra. No es un importe, así que no va en par |
| contrato | | `contrato_aplicar('public.terceros_roles', array['archivado_en'])` | Un rol se quita, no se archiva; `creado_via` dice si llegó a mano, por importación o por regla (el primer documento) |

- Índice `terceros_roles_rol_idx` sobre `(rol, tercero_id)`: los filtros por rol de la lista y de la búsqueda.
- Quitar un rol no bloquea nada: el siguiente documento publicado lo vuelve a poner. Bloquear un tercero queda fuera (1.2).

### 2.4 `terceros_contactos`

| Columna | Tipo | Restricción |
|---|---|---|
| `id` | `uuid` | PK; lo genera el formulario (alta idempotente) |
| `tercero_id` | `uuid not null` | FK a `terceros(id) on delete cascade` |
| `nombre` | `text not null` | check 1 a 200 caracteres |
| `cargo` | `text` | check hasta 120 caracteres |
| `email` | `text` | check igual que `terceros.email` |
| `telefono` | `text` | check hasta 40 caracteres |
| `notas` | `text` | check hasta 1000 caracteres |
| contrato | | `contrato_aplicar('public.terceros_contactos', array['archivado_en'])`: un contacto se borra, no se archiva; así sus datos salen de verdad (Ley 1581) |

- Índice `terceros_contactos_tercero_idx` sobre `(tercero_id, nombre)`.
- Trigger `terceros_contacto_preparar` (BEFORE INSERT OR UPDATE, invoker): `btrim` del nombre y los textos, `email` en minúsculas.
- Sin relación con `crm_contactos`: no se copian ni se sincronizan.

### 2.5 Vínculo con el CRM: `terceros_cuentas_crm` y `terceros_puente_crm()`

| Columna | Tipo | Restricción |
|---|---|---|
| `tercero_id` | `uuid` | PK; FK a `terceros(id) on delete cascade` |
| `cuenta_id` | `uuid not null` | único `terceros_cuentas_crm_cuenta_unica`; FK a `crm_cuentas(id) on delete cascade` |
| contrato | | `contrato_aplicar('public.terceros_cuentas_crm', array['archivado_en'])`: un vínculo se quita, no se archiva |

- Uno a uno (decisión 9.5): una cuenta con un tercero y un tercero con una cuenta, por la PK y el único.
- Sin `update` para nadie de la API: cambiar el vínculo es quitarlo y ponerlo.
- Trigger `terceros_vinculo_validar` (BEFORE INSERT, invoker): exige que quien vincula vea la cuenta (`exists (select 1 from crm_cuentas where id = new.cuenta_id)` con su RLS) y el tercero; si no, 42501 con pista `terceros_cuenta_no_visible`. La llave foránea se comprueba sin RLS y, sin este paso, alguien podría vincular un id de una cuenta que no ve y saber por el error si existe.
- Borrar la cuenta (supresión en el CRM) o el tercero borra el vínculo en cascada. Las acciones de una llave corren sin la RLS ni los permisos de quien borra, y la puente no tiene triggers que los exijan en el borrado: la supresión de una cuenta nunca falla por Terceros.

**`terceros_puente_crm() returns void`** (plpgsql, invoker, solo el dueño: `revoke execute … from public, anon, authenticated, service_role`):

1. Si `to_regclass('public.crm_cuentas')` o `to_regclass('public.terceros')` es nulo, termina sin hacer nada.
2. `create table if not exists public.terceros_cuentas_crm (…)` con sus llaves (texto estático en el cuerpo: plpgsql no valida tablas al crear la función, sí al ejecutarla); `contrato_aplicar`; RLS, políticas de 3.2, `aplicar_politica_modulo(…, array['terceros', 'crm'])` (dos restrictivas: sin uno de los dos módulos activo nada pasa) y `exigir_mfa`; grants; el trigger de validación y el de historial (`terceros_registrar_cambio`).
3. Comprueba lo creado como la comprobación 48 y aborta si algo falta.

La llaman:

- `25-terceros.sql`, en su último bloque antes de la verificación final. Si el CRM ya estaba instalado, crea la puente.
- `21e-crm-terceros.sql` (bloque 0: exige `21-crm.sql`; luego `if to_regprocedure('public.terceros_puente_crm()') is not null then perform public.terceros_puente_crm(); end if;`). Si Terceros ya estaba instalado y el CRM llega después, crea la puente. Si Terceros no está, no hace nada y queda registrado.

Así no hay orden de activación en el que la puente falte: si el CRM llega primero, el 21e no hace nada y el 25 la crea después; si Terceros llega primero, el 21e la crea al activar el CRM. En una instalación con el CRM ya activo, `modulos.mjs --listar` mostrará el 21e como corrección pendiente hasta que se corra `--activar crm`; aplicarlo sin Terceros no cambia nada.

### 2.6 Referencias desde los documentos: `terceros_aplicar_referencia`

Toda tabla de Compras, Ventas o Facturación que nombre un tercero se crea en su archivo de esquema y luego llama `select public.terceros_aplicar_referencia('public.<tabla>', '<modulo>');`. La función (4.6) añade lo que falte:

| Columna | Qué |
|---|---|
| `tercero_id uuid not null` | FK a `terceros(id) on delete restrict`, con índice `<tabla>_tercero_idx`: un tercero con documentos no se borra, se archiva |
| `tercero_nombre text not null` | Copia de `nombre` |
| `tercero_tipo_documento text not null`, `tercero_numero_documento text not null`, `tercero_dv smallint` | Copia de la identificación |

- Trigger `terceros_referencia_preparar` (BEFORE INSERT OR UPDATE, invoker, nombre anterior a `zy_` y `zz_`): en el alta, si cambia `tercero_id` o si llega `tercero_nombre` nulo, lee el tercero y escribe las copias, ignorando lo que mande el cliente; rechaza un tercero archivado en el alta o al cambiar de tercero (pista `terceros_archivado`, 23514). En cualquier otro cambio conserva las copias de `old`. Poner `tercero_nombre` en nulo es la forma de refrescar la copia: la usará la publicación de una factura para llevar los datos del día al documento (decisión de Facturación).
- Lee con los permisos de quien escribe, que ve el tercero por `terceros_puede_leer()` (Compras y Ventas están en la lista). Sin bloqueo de fila: la copia es una foto y no hay guarda que proteger, al revés que la unidad base de un producto.
- Una sola referencia por tabla, con nombre fijo `tercero_id`. Si un documento necesita dos (remitente y transportador), la función recibe el nombre de la columna en un `25b`.
- La convención va a `docs/esquema.md` como sección «Terceros en los documentos».

### 2.7 `terceros_cambios` (exenta del contrato)

| Columna | Tipo | Restricción |
|---|---|---|
| `id` | `bigint generated always as identity` | PK |
| `tercero_id` | `uuid not null` | sin llave: sobrevive al borrado para dejar la fila `delete` |
| `entidad` | `text not null` | check `entidad in ('tercero', 'rol', 'contacto', 'vinculo')` |
| `entidad_id` | `text not null` | el `id` del tercero o del contacto, la clave del rol, el `id` de la cuenta del vínculo |
| `operacion` | `text not null` | check `operacion in ('insert', 'update', 'delete')` |
| `campos` | `text[] not null default '{}'` | |
| `antes`, `despues` | `jsonb` | recortados a 2 KB como en el CRM |
| `autor_id` | `uuid` | `auth.uid()` |
| `created_at` | `timestamptz not null default now()` | |

- Índice `terceros_cambios_tercero_idx` sobre `(tercero_id, created_at desc)`.
- La escribe solo `terceros_registrar_cambio` (AFTER INSERT OR UPDATE OR DELETE en `terceros`, `terceros_roles`, `terceros_contactos` y la puente; **definer**, porque la API no tiene `insert`). En un update guarda solo los campos que cambian, sin `updated_at`, `updated_by`, `creado_via`, `nombre` ni `nombre_normalizado` (generadas).
- **Supresión** (Ley 1581, como `crm_registrar_cambio`): al borrar un tercero, borra todas las filas de su `tercero_id` y deja una sola fila `delete` sin `antes` ni `despues`; al borrar un contacto, borra las filas de ese contacto y deja una `delete` sin datos. Un hijo borrado en cascada cuyo tercero ya no existe no escribe nada, sea cual sea el orden en que corran los triggers. Un rol o un vínculo borrados dejan su fila `delete` con `antes` (no tienen datos de personas).
- El borrado de un tercero deja además `terceros.delete` en `audit_log` con `auditar_cambio` AFTER DELETE en `terceros` (`entity_id` es el `id`), como `crm_cuentas`.
- Exenta en `EXENTAS` de `contrato-tabla.test.ts`: «historial con supresión: solo lo escribe terceros_registrar_cambio, con autor_id y created_at propios».

## 3. Permisos y RLS

### 3.1 Registro

| Clave | Etiqueta | Qué da |
|---|---|---|
| `app_terceros` | Ver Terceros | Ver el módulo, leer terceros, roles, contactos, vínculo e historial |
| `edit_terceros` | Editar terceros | Crear, editar, archivar y restaurar terceros; poner y quitar roles; contactos; vincular con el CRM; importar |
| `exportar_terceros` | Exportar terceros | Descargar el CSV por `terceros_exportar` |

- Ninguno es solo-admin. Borrar un tercero es solo de un administrador y solo si nada lo referencia.
- `exportar_terceros` no lleva semilla: en una instalación nueva no hay roles con `app_terceros`.
- Importar no es un permiso aparte: escribe lo mismo que el formulario, por la misma RLS.
- Los tres van también en `src/types.ts` (catálogo del shell, con descripción).

Entrada nueva en `src/lib/modulos.ts`, después de `crm`:

```ts
{
  slug: 'terceros',
  nombre: 'Terceros',
  icono: 'terceros',
  ruta: '/terceros',
  estado: 'disponible',
  permisos: [
    { clave: 'app_terceros', etiqueta: 'Ver Terceros' },
    { clave: 'edit_terceros', etiqueta: 'Editar terceros' },
    { clave: 'exportar_terceros', etiqueta: 'Exportar terceros' },
  ],
  widgets: [],
  acciones: [],
  tablas: ['terceros', 'terceros_roles', 'terceros_contactos', 'terceros_cambios', 'terceros_cuentas_crm'],
  sql: '25-terceros.sql',
  depende: [],
  integra: ['crm'],
  conectores: [],
  limites: {},
}
```

Si el icono `terceros` no existe en `ICONOS_LINEA`, se dibuja uno de línea en el mismo paso o se usa `crm` y se anota.

Cambios en las entradas planeadas (valor 6 de 1.3 y decisión 9.1):

```ts
planeado('compras', 'Compras', ['productos', 'terceros'], ['inventario']),
planeado('ventas', 'Ventas', ['productos', 'terceros'], ['cotizador', 'inventario', 'crm']),
planeado('facturacion', 'Facturación', ['productos', 'terceros'], ['ventas', 'compras'], ['facturacion']),
```

- Ventas suma `crm` a `integra`: el puente comercial (oportunidad o cuenta que pasa a pedido) llega con su fase y no bloquea la activación.
- El comentario del registro sobre «terceros (crm, hoy el único lugar de clientes y proveedores)» pasa a decir que los terceros son el módulo `terceros` (D-3 opción c).
- `cotizador` (heredado, planeado) no cambia: su clasificación es D-1.
- La lista de `terceros_puede_leer()` es la de los módulos con `'terceros'` en `depende`: con la 9.1 recomendada, `compras`, `ventas` y `facturacion`.

### 3.2 Políticas, tabla por tabla

Todas `to authenticated`, cada función envuelta en `(select …)`. Además de las permisivas, `modulo_terceros` y `exigir_mfa` (restrictivas) en todas, y `modulo_crm` en la puente. Nada para `anon`. Abreviaturas: **leer** = `terceros_puede_leer()`; **edit** = `has_perm('edit_terceros') and` leer; **crm** = `puede_ver_app('crm')`.

**`terceros_puede_leer()`** (`language sql stable`, invoker): `puede_ver_app('terceros')` o `puede_ver_app(s)` para algún módulo que depende directamente de Terceros. Grant de `execute` a `authenticated`. `esquema.test.ts` compara la lista con `MODULOS.filter((m) => m.depende.includes('terceros'))`, leyendo la última definición entre `25-terceros.sql` y sus `25b…`.

| Tabla | select | insert | update | delete |
|---|---|---|---|---|
| `terceros` | leer | edit en `with check` | edit en `using` y `with check` | `is_admin()` |
| `terceros_roles` | leer | edit | edit en `using` y `with check` | edit |
| `terceros_contactos` | leer | edit | edit en `using` y `with check` | edit |
| `terceros_cambios` | `puede_ver_app('terceros')` | sin política ni grant | sin política ni grant | sin política ni grant |
| `terceros_cuentas_crm` | leer and crm | edit and crm | sin política ni grant | edit and crm |

En prosa:

- Escribir exige leer, como en Productos: los triggers invoker validan con lo que ve quien escribe.
- Quien lee Terceros desde Compras o Ventas ve también contactos y roles: quien hace un pedido necesita a quién llamar y el plazo. No ve el historial.
- Quien solo ve el CRM no ve el vínculo ni el tercero: la ficha de la cuenta muestra la sección Tercero solo con leer (5.6).
- La fila del tercero trae `created_by` y `updated_by` para todo el que la lee. Se acepta, como en Productos.
- Grants: `revoke all … from anon, authenticated` en las cinco; `select, insert, update, delete` a `authenticated` sobre `terceros`, `terceros_roles` y `terceros_contactos` (de tabla: el `insert` incluye `id`, que el alta idempotente manda); `select, insert, delete` sobre la puente; `select` sobre `terceros_cambios`. `service_role`: `select, insert, update, delete` sin `truncate` sobre las tres de negocio y la puente (`truncate` saltaría historial y auditoría); `select` sobre `terceros_cambios`.
- El bloque final aborta si alguna tabla queda sin RLS, sin `modulo_terceros` o sin `exigir_mfa` (la puente, también sin `modulo_crm`), si `authenticated` tiene escritura sobre `terceros_cambios` o `update` sobre la puente, o si alguna función de trigger es ejecutable por la API.

## 4. Funciones de base

### 4.1 Cuáles son `security definer` y por qué

| Función | Tipo | Por qué |
|---|---|---|
| `terceros_registrar_cambio()` | trigger, **definer** | Escribe `terceros_cambios`, sobre la que la API no tiene `insert`, y la purga al suprimir |
| `terceros_preparar()`, `terceros_contacto_preparar()`, `terceros_vinculo_validar()`, `terceros_referencia_preparar()` | trigger, invoker | Leen lo que quien escribe ya puede leer |
| `terceros_dv(text)`, `terceros_normalizar_numero(text, text)` | `immutable`, invoker | Cálculo puro; las usan los checks, el trigger, la búsqueda y el importador. Grant a `authenticated` y `service_role` (un check ejecuta la función con los derechos de quien escribe) |
| `terceros_puede_leer()` | invoker | Solo compone `puede_ver_app`, que ya es definer |
| `terceros_buscar`, `terceros_importar`, `terceros_exportar` | invoker | La RLS de quien llama decide filas y escrituras |
| `terceros_aplicar_referencia`, `terceros_rol_asegurar`, `terceros_puente_crm` | invoker, solo el dueño | Las llaman archivos de esquema o funciones definer de otros módulos. `revoke execute … from public, anon, authenticated, service_role` |

Las de trigger llevan `revoke execute … from public, anon, authenticated`.

### 4.2 `terceros_buscar`

```text
terceros_buscar(p_q text default null, p_rol text default null, p_preferir text default null,
                p_naturaleza text default null, p_archivados boolean default false,
                p_limite int default 50, p_desde int default 0)
returns table (fila public.terceros, roles text[], total bigint)
language sql stable security invoker
```

- Devuelve la fila compuesta (añadir columnas en un `25b` no obliga a recrearla) y los roles del tercero ordenados.
- Escapa `\ % _`; busca con `ilike` en `nombre`, `nombre_comercial` y `email`, y compara el término normalizado (`terceros_normalizar_numero('cc', p_q)`, que solo quita separadores) como prefijo de `numero_documento`.
- `p_rol` filtra (`'cliente'` o `'proveedor'`; otro valor, 22023 pista `terceros_rol`). `p_preferir` no filtra: ordena primero a los que tienen ese rol. Los selectores de Compras pasan `p_preferir => 'proveedor'` y los de Ventas `'cliente'`; la lista usa `p_rol`.
- Orden: número exacto primero, luego el rol preferido, luego `nombre, id`. Tope 200 por página; `total` con `count(*) over ()`. Sin archivados por defecto.
- No nombra la puente: la ficha lee el vínculo aparte (Reglas para agentes).
- La usan la lista, Ctrl+K, la exportación y los selectores de tercero de los documentos.

### 4.3 `terceros_importar`

```text
terceros_importar(p_filas jsonb, p_simular boolean default true) returns jsonb
language plpgsql security invoker set search_path = public, pg_temp
```

- Exige `has_perm('edit_terceros')` y leer (pista `terceros_importar`, 42501); hasta 500 filas por llamada (pista `terceros_importar_lote`, 22023). El navegador parte en lotes de `TAMANO_LOTE` (100 por defecto, medido con el caso 23.23).
- Cada fila, ya mapeada por el navegador: `fila`, `naturaleza`, `tipo_documento`, `numero_documento` (texto tal cual), `digito_verificacion` (opcional), `razon_social`, `nombres`, `apellidos`, `nombre_comercial`, `email`, `telefono`, `direccion`, `municipio`, `codigo_municipio`, `pais`, `responsable_iva`, `regimen_simple`, `gran_contribuyente`, `autorretenedor`, `notas`, `archivado` y `roles` (`{cliente: {condicion_pago_dias, moneda}, proveedor: {…}}`). Una clave ausente no cambia lo guardado. Un rol presente se asegura y actualiza sus datos si vienen; un rol ausente no se quita (vaciar o quitar se hace en la ficha).
- Repetidos dentro del lote: marca como error todas las filas con el mismo tipo y número normalizado, y no las escribe. El navegador hace lo mismo sobre el archivo entero antes de partirlo.
- Empareja por (tipo, número normalizado) contra todos los terceros, archivados incluidos. Sin documento, la fila es un error: el documento es obligatorio (decisión 9.2).
- Avisos que no impiden escribir, en `avisos` de la fila: el número ya existe con otro tipo (pista `terceros_mismo_numero`, decisión 9.4) y un NIT de diez o más cifras sin DV aparte cuya última cifra es el DV de las anteriores (pista `terceros_dv_pegado`, «¿el número trae el DV pegado?»).
- Escribe con `creado_via = 'importacion'` en el tercero y en sus roles. Cada fila en su propio `begin … exception`, con su pista.
- Simulacro con la excepción final atrapada, como `productos_importar`. No hay series: no hace falta marcador.
- Devuelve `{crear, actualizar, sin_cambio, error, filas: [{fila, accion, id, errores, avisos}]}`. Sin simular, deja `terceros.importar` en `audit_log` con los conteos.

### 4.4 `terceros_exportar`

```text
terceros_exportar(p_q text default null, p_rol text default null,
                  p_naturaleza text default null, p_archivados boolean default false) returns jsonb
language plpgsql security invoker set search_path = public, pg_temp
```

- Como `crm_exportar` (21c): exige `has_perm('exportar_terceros')` (pista `terceros_exportar`, 42501); recorre `terceros_buscar` de 200 en 200 con la RLS de quien exporta; más de 10 000 terceros, 54000 con pista `terceros_exportar_tope`; si el `total` cambia entre páginas, 40001 con pista `terceros_exportar_cambio`; deja `terceros.exportar` en `audit_log` («Exportó N terceros») en la misma transacción.
- Devuelve `{total, filas}` en un solo jsonb (fuera del «Max rows» de PostgREST), con cada tercero y sus roles con plazo y moneda. Sin contactos (1.2).
- El tope del importador es el mismo, para que el archivo sea reimportable entero.

### 4.5 `terceros_dv` y `terceros_normalizar_numero`

Definidas en 2.2. `terceros_dv` en `language sql immutable` (con `generate_series` sobre las cifras) o `plpgsql immutable`; ninguna levanta errores: devuelven nulo ante una entrada inválida y el check o el trigger deciden. La comprobación 43 exige que sigan siendo `immutable` (un check no puede llamar a una función que no lo sea sin dejar datos inconsistentes).

### 4.6 `terceros_aplicar_referencia`

```text
terceros_aplicar_referencia(p_tabla regclass, p_modulo text) returns void
language plpgsql security invoker set search_path = public, pg_temp
```

Como `productos_aplicar_linea`: comprueba que `p_tabla` es una tabla simple de `public` y `p_modulo` un slug válido; añade las columnas de 2.6 que falten y comprueba el tipo de las que estaban; crea la llave `on delete restrict`, el índice y el trigger. Solo la ejecuta el dueño.

### 4.7 `terceros_rol_asegurar`

```text
terceros_rol_asegurar(p_tercero uuid, p_rol text) returns void
language plpgsql security invoker set search_path = public, pg_temp
```

- `insert into terceros_roles (tercero_id, rol, creado_via) values (p_tercero, p_rol, 'regla') on conflict do nothing`.
- Solo el dueño la ejecuta. La llamará la función `security definer` que publica el documento de Compras o Ventas, en su transacción, después de comprobar su propio permiso (por ejemplo `publicar_compras`): corre como el dueño, así que escribe el rol aunque quien publica no tenga `edit_terceros`, que es lo que pide el rol a demanda.
- Al publicar y no al crear el borrador (decisión 9.7): un borrador borrado no deja un rol que no corresponde.
- Deja su fila `insert` en el historial con `autor_id` de la sesión de quien publicó.

### 4.8 `terceros_puente_crm`

En 2.5.

## 5. Pantallas

Rutas bajo `/terceros/*` (`src/modulos/terceros/rutas.tsx` y `RutasTerceros.tsx`), con el patrón del CRM y de Productos: `CabeceraPagina`, `BarraFiltros`, `Dialogo` (con `sucio` en todo formulario: cerrar con cambios pide confirmación), `ErrorCarga` en todo error de lectura, filtros en la URL, `Cargar más` de 50 en 50. A 1280 px tablas; a 375 px tarjetas, filtros plegados y diálogos a pantalla completa. Documento siempre con `formatearDocumento` de `src/lib/documento.ts`: «NIT 900.123.456-8», «CC 1.020.304.050», «Pasaporte AB12345».

### 5.1 Lista (`/terceros`)

- Cabecera «Terceros» con Nuevo tercero e Importar (con `edit_terceros`) y Exportar (con `exportar_terceros`).
- `Resumen` en rejilla: Terceros (destacado), Clientes, Proveedores, Sin rol. Cada contador es un botón que aplica o suelta el filtro de rol; los que están en cero no se pintan.
- Filtros: búsqueda (nombre, nombre comercial, número o correo), Rol, Naturaleza, Archivados.
- 1280 px: Nombre (con el nombre comercial debajo, si lo hay), Documento, Roles (marcas «Cliente», «Proveedor»), Municipio, Teléfono, Correo, y la marca «Archivado». La fila abre la ficha.
- 375 px: tarjeta con nombre y documento en la primera línea, roles y municipio en la segunda.
- Estados: cargando (esqueleto), vacío sin filtros (con Nuevo tercero si hay permiso), vacío con filtros (Quitar filtros), error (`ErrorCarga` con Reintentar).
- Ctrl+K: proveedor «Terceros» en `rutas.tsx` con `terceros_buscar` (cinco resultados: título el nombre, meta el documento).

### 5.2 Ficha (`/terceros/:id`)

- Cabecera con nombre y documento; botones Editar, Archivar o Restaurar (con `edit_terceros`) y Borrar (solo administrador; si la base lo niega por referencias, el mensaje dice que se archive).
- Pestañas:
  - Datos: identificación, nombre comercial, datos tributarios (Responsable de IVA: Sí, No o Sin dato; Régimen simple; Gran contribuyente; Autorretenedor), correo, teléfono, dirección, municipio y código, país, notas, creado y actualizado.
  - Roles: Cliente y Proveedor con condición de pago («30 días», «Contado») y moneda («Moneda base» si es nula). Añadir rol, Editar y Quitar (con `edit_terceros`).
  - Contactos: tabla Nombre, Cargo, Correo, Teléfono; Nuevo contacto, Editar y Borrar (con `edit_terceros`). A 375 px, tarjetas.
  - CRM: solo si el módulo `crm` está activo y quien mira lo ve. Muestra la cuenta vinculada (nombre, tipo, etapa) con Abrir en el CRM y Desvincular, o Vincular con una cuenta (selector con `crm_buscar`). Con `edit_terceros`.
  - Historial: con `app_terceros`; lista legible de `terceros_cambios` («Teléfono: … → …», «Rol proveedor: plazo 30 → 45 días», «Vinculado a una cuenta del CRM»), con autor y fecha. Una supresión se lee «Contacto borrado».

### 5.3 Formulario del tercero (diálogo)

- Naturaleza: Persona natural o Persona jurídica (botones de opción). Cambia los campos de nombre y los tipos de documento que se ofrecen (jurídica: NIT y NIT de otro país).
- Tipo de documento y Número. Al salir del número se muestra la forma normalizada y, en un NIT, el DV calculado al lado («DV 8»); si se escribió con guion y el DV no cuadra, el error va junto al campo. El DV no se escribe en un campo propio.
- Al salir del número, si ya existe un tercero con ese número y otro tipo, una línea con su nombre y el botón Abrir (decisión 9.4); no impide guardar.
- Razón social, o Nombres y Apellidos; Nombre comercial.
- Correo, Teléfono, Dirección, Municipio, Código de municipio, País (selector, por defecto el de la instalación).
- Responsable de IVA (Sí, No, Sin dato), Régimen simple, Gran contribuyente, Autorretenedor; Notas.
- Todos los campos de nombre, documento, correo, teléfono y dirección con `campoPersona`; los demás con `autoComplete="off"`. Sin `placeholder`.
- Alta idempotente: `useIdAlta` y `filaYaCreada` de `src/lib/altas.ts`, con equivalencias para lo que la base transforma: `numero_documento` y `digito_verificacion` (se comparan normalizados y con el DV calculado), `email` (minúsculas), `pais` (nulo equivale al de la instalación) y los nombres (espacios reducidos). Con datos distintos, `AltaDistinta` y `FichaExistente`.
- 23505 de `terceros_documento_unico`: «Ya existe un tercero con ese documento» y `FichaExistente` con el que lo tiene (se busca por tipo y número; si está archivado, el botón dice Restaurar).
- Edición concurrente (BL-09): `.eq('updated_at', leido)`; con cero filas, «Otra persona cambió este tercero. Recarga para ver sus cambios.»
- Errores traducidos por pista o por nombre de restricción (`traducirError`).

### 5.4 Roles y contactos (diálogos)

- Rol: Rol (Cliente o Proveedor), Condición de pago en días (vacío: sin dato; 0: contado), Moneda (selector ISO; vacío es la moneda base). Un 23505 de la llave del rol (otra pestaña lo puso) recarga y dice «Ya tiene ese rol».
- Contacto: Nombre, Cargo, Correo, Teléfono, Notas, con `campoPersona` en los cuatro primeros. Alta idempotente con `useIdAlta`.

### 5.5 Importador CSV (diálogo)

Con `ImportadorCsv`, `leerCsv` y las piezas de `src/lib/importacion.ts`, como Productos:

1. Archivo. Descargar plantilla (encabezados y una fila `EJEMPLO-`, que se omite).
2. Mapeo en el navegador por alias: Naturaleza, Tipo de documento (acepta la clave, el nombre, la sigla y el código DIAN: «CC», «Cédula de ciudadanía», «13»), Número, DV, Razón social, Nombres, Apellidos, Nombre comercial, Correo, Teléfono, Dirección, Municipio, Código de municipio, País, Responsable de IVA, Régimen simple, Gran contribuyente, Autorretenedor, Cliente, Plazo cliente, Moneda cliente, Proveedor, Plazo proveedor, Moneda proveedor, Notas, Archivado. Naturaleza vacía se deduce: con razón social, jurídica; con nombres, natural; con las dos o ninguna, error de la fila. Sí y No en las columnas booleanas; «Sin dato» o vacío en Responsable de IVA. Repetidos por tipo y número normalizado sobre el archivo entero.
3. Vista previa con `terceros_importar` simulado, lote a lote: Crear, Actualizar, Sin cambio, Con error, y los avisos (mismo número con otro tipo, DV pegado) en una lista aparte, con el documento original y el normalizado.
4. Escribiendo: los mismos lotes sin simular, con avance y Cancelar entre lotes.
5. Fin: conteos y Descargar reporte.

Tope: 10 000 filas por archivo, el de la exportación.

### 5.6 Vínculo con una cuenta del CRM

Desde la ficha del tercero (5.2, pestaña CRM) y desde la ficha de la cuenta en el CRM (`src/modulos/crm/`), sección «Tercero», visible solo si Terceros está activo y quien mira tiene leer:

- Sin vínculo: Vincular con un tercero (selector con `terceros_buscar`) y Crear tercero desde esta cuenta (con `edit_terceros`).
- Crear tercero desde esta cuenta abre el formulario de 5.3 prellenado una sola vez: naturaleza por el tipo de la cuenta (persona: natural; empresa: jurídica), el nombre en Razón social o en Nombres (quien guarda separa los apellidos), el documento, correo, teléfono, dirección, ciudad (en Municipio) y país. Nunca etapa, origen, etiquetas, campos propios, notas ni nada de salud. El documento del CRM no trae tipo (BL-16) y un NIT puede venir con el DV pegado: si se elige NIT y la última cifra es el DV de las anteriores, el formulario propone separar («900123456» con DV 8). Al guardar, crea el tercero y luego el vínculo; si el vínculo falla, el tercero queda creado y el mensaje lo dice con Abrir.
- Con vínculo: nombre y documento del tercero, sus roles, Abrir tercero y Desvincular.
- Sin sincronización: editar la cuenta no cambia el tercero ni al revés (decisión 9.6).

### 5.7 Exportar (diálogo)

Resumen de los filtros activos y Descargar CSV, con `exportar_terceros`. Una sola llamada a `terceros_exportar`; el CSV con `escribirCsv` (`;`, BOM, fórmulas neutralizadas) y las columnas de la plantilla en el mismo orden, para reimportarlo. Errores traducidos: tope («Más de 10 000 terceros: filtra la lista»), lista cambiada y sin permiso.

### 5.8 Fuera del módulo

- CRM: la sección «Tercero» de la ficha de cuenta (5.6), en `src/modulos/crm/paginas/` con su lógica en `crm/lib/datos.ts`.
- Compras y Ventas: el selector de tercero con `terceros_buscar` y `p_preferir`, y la condición de pago propuesta del rol; llegan con esas fases.
- Administración: nada.

## 6. Pruebas de permisos y verificación

### 6.1 Sección 23 de `supabase/pruebas/rls-simulacion.sql`

**23) Terceros.** Con el patrón de la 19 y la 22: activa `terceros` en la transacción, crea los roles `prueba-rls-ter-ver` (`app_terceros`), `prueba-rls-ter-edit` (más `edit_terceros`) y `prueba-rls-ter-exp` (más `exportar_terceros`), que se asignan y quitan a la cuenta miembro como postgres entre casos, y sale `OMITIDO 23 terceros · falta 25-terceros.sql` si el archivo no está aplicado o faltan las cuentas miembro y admin. Los casos del vínculo (23.26 y 23.27) salen `OMITIDO` si falta `21-crm.sql`. Para las referencias, postgres crea una tabla `prueba_docs` dentro de la transacción y le aplica `terceros_aplicar_referencia(…, 'compras')`. La cabecera del archivo suma la sección a su lista y a «Requiere».

| Caso | Qué | Resultado esperado |
|---|---|---|
| 23.1 | Cuenta de solo miembro, con el módulo activo y filas en todo: lee las cinco tablas; inserta un tercero | `0` en las cinco / `42501` |
| 23.2 | Con `app_terceros`: lee terceros, roles, contactos e historial; inserta un tercero; cambia un teléfono | `lee ×4 / 42501 / 0 filas` |
| 23.3 | Con `edit_terceros`: jurídica NIT «900.123.456-8» con autoría falsa | `entró`; número `900123456`, DV 8, `created_by` el miembro, `creado_via` `manual` |
| 23.4 | NIT 800197268 sin DV; NIT «900123456-7»; NIT 900123456 con `digito_verificacion` 7 | `entró` con DV 4 / `23514 terceros_dv` / `23514` (check `terceros_dv_check`) |
| 23.5 | `terceros_dv` con `900000002`, `900000009`, `12A` y una cadena de 16 cifras | `1 / 0 / nulo / nulo` |
| 23.6 | CC con DV; CC «0123»; jurídica con CC; natural sin nombres; jurídica con nombres; NIT con letras | `23514 ×6` con su restricción |
| 23.7 | Otro alta `(nit, 900123456)`; archivar el primero y volver a crearlo; CC 900123456 | `23505 / 23505 / entró` |
| 23.8 | CE « ab 12.345 »; correo en mayúsculas; país nulo; natural con nombres «  Ana   María » | `AB12345` / en minúsculas / el de `instalacion` / `nombre` «Ana María» |
| 23.9 | Alta con `id` del cliente; repetir el mismo `insert` | `entró` / `23505` que nombra `terceros_pkey` (lo que `esLlaveRepetida` reconoce), no `terceros_documento_unico`: la PK se crea con la tabla, antes que el único, y es el primer índice que se comprueba |
| 23.10 | Roles con `edit_terceros`: proveedor con plazo 30 y moneda `USD`; plazo 400; rol `socio`; repetir proveedor; moneda `usd` | `entró / 23514 / 23514 / 23505 / 23514` |
| 23.11 | `terceros_rol_asegurar` como miembro; como postgres sobre un tercero sin rol y sobre uno con rol | sin privilegio / fila con `creado_via` `regla` y fila `insert` en el historial / sin cambio |
| 23.12 | Contactos: con `edit_terceros` crea, cambia y borra; con solo `app_terceros` crea y borra | `entró / 1 fila / 1 fila` / `42501 / 0 filas` |
| 23.13 | Historial: cambio de teléfono; miembro inserta en `terceros_cambios`; borrar un contacto con historial | fila con `campos = {telefono}` sin `updated_by` / `42501` / solo queda una fila `delete` sin `antes` ni `despues` para ese contacto |
| 23.14 | Borrado: miembro con `edit_terceros` borra un tercero; admin borra uno sin referencias, con roles y contactos; admin borra uno referido por `prueba_docs` | `0 filas` / `1 fila`, una sola fila en `terceros_cambios` (`delete`, sin datos) y `terceros.delete` en `audit_log` con `entity_id` el `id` / `23503` |
| 23.15 | Referencias en `prueba_docs`: alta con copias falsas; con un tercero archivado; renombrar el tercero; poner `tercero_nombre` en nulo | copias reales / `23514 terceros_archivado` / la copia no cambia / copia refrescada |
| 23.16 | Miembro con solo `app_compras` (fila `compras` activa en `modulos_instalacion`, insertada como postgres como hace 19.15 con `inventario`) lee terceros, contactos, roles e historial | `lee ×3 / 0 filas` |
| 23.17 | Módulo inactivo: miembro con los tres permisos lee e inserta | `0 filas / 42501` |
| 23.18 | `terceros_importar` simulado con tres filas (NIT nuevo sin DV, uno existente con otro teléfono, CC con letras) | `1 crear / 1 actualizar / 1 error` y nada escrito |
| 23.19 | La misma importación sin simular, con `Proveedor: sí` en la nueva; reimportar las válidas | `creado_via importacion` en tercero y rol, una fila `terceros.importar` / `sin_cambio 2` y ninguna fila nueva en el historial |
| 23.20 | Lote con el mismo NIT dos veces, con «900.123.456» y «900123456», y una fila sin número | las tres con error y nada escrito |
| 23.21 | Fila CC 900123456 con NIT 900123456 existente; fila NIT 9001234568 sin DV | `crear` con aviso `terceros_mismo_numero` / `crear` con aviso `terceros_dv_pegado` |
| 23.22 | Importar sin `edit_terceros`; importar 501 filas | `42501 / 22023` |
| 23.23 | Lote de 500 filas nuevas simulado como `authenticated` con su `statement_timeout` | `OK` si termina en menos de 6 s; el detalle lleva la duración |
| 23.24 | Exportar con `app_terceros` sin `exportar_terceros`; con el permiso | `42501` y ninguna fila `terceros.exportar` / `{total, filas}` con los roles y una fila `terceros.exportar` |
| 23.25 | `anon` lee las cinco tablas y ejecuta las funciones de la API; `authenticated` y `service_role` ejecutan `terceros_aplicar_referencia`, `terceros_rol_asegurar` y `terceros_puente_crm` | `42501` o sin privilegio en todo |
| 23.26 | Con el CRM: la puente existe con sus llaves en `cascade`; vincular con `edit_terceros` sin `app_crm`; con los dos; otro tercero a la misma cuenta; admin borra la cuenta | `existe` / `42501` / `entró` / `23505` / vínculo borrado, tercero intacto, fila `vinculo` `delete` en el historial |
| 23.27 | Con el CRM: desactivar `crm` en la transacción y leer el vínculo; `terceros_puente_crm()` llamada otra vez como postgres | `0 filas` / sin cambio ni error (idempotente) |
| 23.28 | Miembro con solo `edit_terceros` (sin lectura) crea un tercero, un contacto y un rol | `42501 ×3` y nada escrito |
| 23.29 | Cambiar tipo y número de un tercero referido por `prueba_docs` | `1 fila`; la copia del documento conserva el anterior; fila en el historial con `campos` `{numero_documento, tipo_documento}` |

El caso 23.16 depende de que `has_modulo('compras')` mire solo la fila, como 19.15 con `inventario`; si un trigger la prohíbe para un planeado, sale `OMITIDO` con el motivo. El tope de exportación (10 000) no se prueba insertando 10 001 filas: lo vigila la comprobación 46 en el código.

### 6.2 Comprobaciones nuevas de `supabase/esquema/verificar.sql`

Siguen a las de Existencias (42) y salen `OMITIDO` si `to_regclass('public.terceros')` es nulo («Terceros no está instalado (25-terceros.sql)»). Las genéricas 1, 2, 7, 15 y 16 cubren RLS, MFA, política de módulo, contrato y moneda sin cambios.

| N.º | Comprobación | DIFIERE (o AVISO) si |
|---|---|---|
| 43 | Funciones de Terceros | las definer `terceros_%` no son exactamente `terceros_registrar_cambio`; `terceros_buscar`, `terceros_importar`, `terceros_exportar`, `terceros_puede_leer`, `terceros_dv` o `terceros_normalizar_numero` faltan, o alguna sin `search_path`; `terceros_dv` o `terceros_normalizar_numero` no son `immutable`; `terceros_importar` no nombra `has_perm('edit_terceros')`; `anon` ejecuta alguna; `authenticated` o `service_role` ejecutan `terceros_aplicar_referencia`, `terceros_rol_asegurar`, `terceros_puente_crm` o una de trigger |
| 44 | Historial cerrado | `authenticated` o `anon` con `insert`, `update` o `delete` sobre `terceros_cambios`; falta o está desactivado `terceros_registrar_cambio` en `terceros`, `terceros_roles`, `terceros_contactos` o la puente (si existe); falta `auditar_cambio` en `terceros` |
| 45 | Identificación | falta el índice único `(tipo_documento, numero_documento)` o tiene condición; faltan `terceros_dv_check`, `terceros_numero_check`, `terceros_tipo_naturaleza_check` o `terceros_nombre_check`; alguna fila con NIT cuyo DV no es `terceros_dv(numero_documento)` (con datos: una restricción desactivada o una fila de antes) |
| 46 | Exportación | `terceros_exportar` falta, es definer, no nombra `has_perm('exportar_terceros')`, `audit_log` ni el tope `10000`, o no devuelve un solo `jsonb` |
| 47 | Referencias | una tabla con llave hacia `terceros(id)`, salvo `terceros_roles`, `terceros_contactos` y `terceros_cuentas_crm`, no tiene `terceros_referencia_preparar` activo, índice sobre `tercero_id`, la llave en `on delete restrict` o las cuatro columnas de copia |
| 48 | Puente con el CRM | existen `terceros` y `crm_cuentas` y falta `terceros_cuentas_crm`, o le falta RLS, `modulo_terceros`, `modulo_crm`, `exigir_mfa`, alguna de sus dos llaves en `cascade`, el único de `cuenta_id` o `terceros_vinculo_validar`; o `authenticated` tiene `update` sobre ella. El detalle dice que se aplique `21e-crm-terceros.sql` con `modulos.mjs --activar crm` |
| 49 | Mismo número con otro tipo (AVISO) | hay números de documento repetidos entre tipos distintos; el detalle da cuántos |

Las 43 a 45 y 47 van también en el bloque final de `25-terceros.sql`; la 48, en `terceros_puente_crm` (paso 3) y en el bloque final de `21e-crm-terceros.sql`.

### 6.3 Pruebas sin base de datos

- `src/lib/__tests__/documento.test.ts`: `normalizarNumero` con los casos de 23.3, 23.6 y 23.8; `calcularDv` con 800197268 (4), 900123456 (8), 900000002 (1), 900000009 (0) y 10203040 (3), y con entradas inválidas. Sin NIT de empresas reales salvo el de la DIAN, que es el ejemplo que ella publica; `separarNitFusionado`; `formatearDocumento`. Las mismas tablas de casos que la sección 23, para que navegador y base no se separen.
- `src/modulos/terceros/lib/__tests__/importador.test.ts`, `exportador.test.ts`, `filtros.test.ts`: alias, deducción de naturaleza, repetidos sobre el archivo, columnas de la plantilla en el orden del exportador.
- `src/modulos/terceros/__tests__/terceros.render.test.tsx`: sin `edit_terceros` no hay Nuevo tercero ni Importar; sin `exportar_terceros` no hay Exportar; Borrar solo administrador; sin el CRM activo no hay pestaña CRM; cargando, vacío y error.
- `src/modulos/terceros/lib/__tests__/altas.test.ts`: las equivalencias del alta idempotente (número con puntos contra el normalizado, DV nulo contra el calculado, correo en mayúsculas, país nulo).

## 7. Plan de archivos

En este orden, un paso por bloque probado (`0.7.N — Área: qué cambia`, con viñeta en `CHANGELOG.md`):

| Paso | Archivos | Qué |
|---|---|---|
| 1 | `src/lib/documento.ts` y su prueba | Normalización, DV, formato y separación del NIT fusionado, sin pantallas: lo usan Terceros y el CRM |
| 2 | `supabase/esquema/25-terceros.sql`; `21e-crm-terceros.sql`; `verificar.sql` (43 a 49); `rls-simulacion.sql` (sección 23); `src/lib/__tests__/contrato-tabla.test.ts`, `esquema.test.ts` | Esquema de las secciones 2 a 4, iterado con `ensayar.mjs --simular` (con y sin `21-crm.sql`) hasta que la 23 salga entera en OK; el caso 23.23 fija `TAMANO_LOTE` y la medición va en el mensaje del commit. Solo entonces se commitea y el usuario activa con `modulos.mjs --activar terceros` (y `--activar crm` si el CRM ya estaba, para registrar el 21e) |
| 3 | `src/lib/modulos.ts`, `src/types.ts`, `src/lib/__tests__/modulos.test.ts` si fija dependencias, `docs/modulos.md` (regenerado con `node tools/producto/documentar-modulos.mjs`) | Entrada de 3.1 con estado `disponible`; Compras, Ventas y Facturación con `terceros` en `depende` (decisión 9.1, antes de este paso) |
| 4 | `src/modulos/terceros/` (abajo) | Pantallas 5.1 a 5.5 y 5.7 |
| 5 | `src/modulos/crm/` (ficha de cuenta, `lib/datos.ts`, su prueba de render) | Sección «Tercero» de 5.6 |
| 6 | `docs/esquema.md`, `docs/glosario.md`, `docs/origen.md`, `AGENTS.md` | Sección «Terceros en los documentos» (2.6) y nota del puente con el CRM (2.5); términos de 7.1; fila en «Portes de módulo»; PP-DEC de 1.3 y 1.4, PP-DEC-22 ajustada (los terceros dejan de ser `crm` en `depende`) y lo que el usuario fije de la sección 9 |

Archivos de `src/modulos/terceros/`:

| Archivo | Qué |
|---|---|
| `rutas.tsx` | `ModuloShell`: rutas perezosas y búsqueda de Ctrl+K |
| `RutasTerceros.tsx` | `index` (lista), `:id` (ficha) |
| `terceros.css` | Solo lo que no da el shell |
| `lib/tipos.ts` | `Tercero`, `Rol`, `Contacto`, `Vinculo`, `Cambio` |
| `lib/datos.ts` | Lecturas y escrituras, altas idempotentes, `traducirError` por pista y restricción |
| `lib/filtros.ts` | Filtros de la URL y parámetros de `terceros_buscar` |
| `lib/importador.ts` | Alias, deducción de naturaleza, mapeo a `terceros_importar`, repetidos y `TAMANO_LOTE` |
| `lib/exportador.ts` | Plantilla, columnas y filas del CSV |
| `paginas/Terceros.tsx`, `FichaTercero.tsx`, `FormTercero.tsx`, `FormRol.tsx`, `FormContacto.tsx`, `VinculoCrm.tsx`, `Importar.tsx`, `Exportar.tsx` | Pantallas de la sección 5 |
| `lib/__tests__/…`, `__tests__/terceros.render.test.tsx` | Sección 6.3 |

Pruebas que cambian fuera del módulo:

- `contrato-tabla.test.ts`: `EXENTAS` suma `terceros_cambios`; `PARCIALES` suma `archivado_en` de `terceros_roles` («un rol se quita, no se archiva»), `terceros_contactos` («un contacto se borra para que sus datos salgan») y `terceros_cuentas_crm` («un vínculo se quita»).
- `esquema.test.ts`: bloque `esquema: 25-terceros` con: cada tabla del registro aparece en un `create table` de `25-terceros.sql` (la puente, dentro del cuerpo de `terceros_puente_crm`) y lleva `aplicar_politica_modulo(…, array['terceros'…])`; la puente con `array['terceros', 'crm']`; la única definer es `terceros_registrar_cambio`; la lista de `terceros_puede_leer()` igual a los dependientes directos; ningún archivo de esquema declara una columna `tercero_id` en un `create table` sin llamar `terceros_aplicar_referencia` para esa tabla; fuera del cuerpo de `terceros_puente_crm`, `25-terceros.sql` no nombra `crm_`; `21e-crm-terceros.sql` solo llama a la puente; ningún grant ni política para `anon`; los textos de la sección 23.
- `modulos.test.ts`, `rutas-modulos.test.ts`, `tablas-modulo.test.ts`, `formularios-neutros.test.ts` y `neutralidad.test.ts` cubren el registro, las rutas, las tablas, los campos sin `placeholder` y los textos.

### 7.1 Glosario

| Término | Definición | No decir |
|---|---|---|
| Tercero | Persona natural o jurídica con la que la empresa compra, vende o se relaciona (`terceros`) | cliente o proveedor para el tercero mismo; contacto; empresa (en el código) |
| Rol (del tercero) | Cliente o proveedor: lo que el tercero es para la empresa, con su condición de pago | tipo de tercero, categoría |
| Naturaleza | Persona natural o persona jurídica | tipo de persona (en el código), clase |
| Tipo de documento | CC, CE, TI, NIT, pasaporte, PEP, PPT, NIT de otro país o documento extranjero | tipo de identificación (en el código) |
| Número de documento | El número sin puntos, espacios ni DV | NIT (salvo cuando el tipo lo es), cédula (en general) |
| Dígito de verificación (DV) | Cifra de control del NIT calculada con el módulo 11 de la DIAN | dígito de control |
| Razón social | Nombre legal de una persona jurídica | nombre de la empresa (en el código) |
| Nombre comercial | Nombre con que se conoce al tercero, si difiere del legal | marca, alias |
| Contacto (del tercero) | Persona a quien se llama o escribe en nombre del tercero | contacto del CRM (es otra tabla) |
| Vínculo | Relación uno a uno entre un tercero y una cuenta del CRM | sincronización, enlace (en el código) |
| Condición de pago | Plazo en días para pagar; 0 es contado | crédito, plazo (en el código) |

## 8. Qué se portó del origen y qué se descartó

Leído en team-portal (ruta en `AGENTS.md`, «Origen del código») en el hash **b9fbe0d**, sin tocar su árbol ni su `.env`. Team-portal no tiene terceros: sus clientes viven en el CRM externo y en los proyectos. Quien implemente vuelve a leer en el hash de ese momento y anota ese hash en `docs/origen.md`.

| Ruta leída | Qué se porta (idea, neutralizada) | Qué se descarta y por qué |
|---|---|---|
| `supabase/migration-75-facturas.sql` | NIT sin DV y DV en columna aparte (`nit`, `nit_dv`) | El DV como texto sin comprobación; la identificación copiada en cada factura sin entidad propia; `projects.cliente_nit` |
| `supabase/esquema/21-crm.sql` (este repo) | Forma de correo y teléfono, país ISO alfa-2, índices trigrama, historial recortado a 2 KB con supresión al borrar, `auditar_cambio` en el borrado | Documento fusionado sin tipo (BL-16), etapa, origen y responsable (son comerciales), etiquetas y campos propios (BL-42), salud |
| `supabase/esquema/21c-crm-exportar.sql` (este repo) | Exportación por función con permiso, tope, comprobación de total y fila en la auditoría | La semilla del permiso: aquí no hay roles previos |
| `supabase/esquema/22-catalogo.sql` (este repo) | Importador en la base con simulacro, repetidos en el lote, `nombre_normalizado` como columna, búsqueda que devuelve la fila compuesta, contrato de referencias con copias | Series de código: el tercero se identifica por su documento |

Divergencias que se anotan en `docs/origen.md`:

| Objeto | team-portal | Producto |
|---|---|---|
| Identificación | `nit` y `nit_dv` como texto en `facturas` y `projects` | `terceros` con tipo, número normalizado y DV comprobado por check |
| Clientes y proveedores | en el CRM externo | `terceros` con roles a demanda; vínculo opcional con `crm_cuentas` |

## 9. Decisiones de negocio que necesitan al usuario

Las de la sección 1.3 no se preguntan. Estas se implementan con la recomendada.

### 9.1 ¿Facturación también depende de Terceros? (antes del paso 3)

- a) Sí: Compras, Ventas y Facturación pasan de `crm` a `terceros`.
- b) No: solo Compras y Ventas, como fijó la directora; Facturación sigue con `crm`.
- **Recomendación: a.** Una factura siempre lleva un tercero con su documento; con b, facturar exigiría el CRM entero (Vault, pgcrypto, salud), que es lo que D-3 quería evitar. Es una línea del registro y los dos módulos son planeados.
- Si se cambia después: una línea en `modulos.ts` y la lista de `terceros_puede_leer()` en un `25b`.

### 9.2 ¿El documento es obligatorio? (antes del paso 2)

- a) Sí: todo tercero tiene tipo y número.
- b) No: un tercero puede crearse sin documento y la unicidad aplica solo a los que lo tienen.
- **Recomendación: a.** Compras y Facturación lo necesitan, y la clave del importador es el documento. La venta a quien no se identifica se hace con un tercero «Consumidor final» con el número genérico que fije la norma de facturación, que crea Ventas o Facturación.
- Si se cambia después: de a a b es quitar un `not null` y volver parcial el índice; de b a a exige completar los que no lo tienen.

### 9.3 ¿Se corrige el documento de un tercero con documentos?

- a) Sí: queda en el historial y los documentos conservan la copia con que se crearon.
- b) No: con documentos, el tipo y el número quedan fijos; un error se corrige archivando y creando otro.
- **Recomendación: a.** Un NIT mal digitado en la primera orden de compra es común; las copias de 2.6 protegen lo emitido.
- Si se cambia después: un trigger definer que mire las referencias (como el paso 4 de `productos_preparar`), en un `25b`.

### 9.4 Mismo número con otro tipo (CC y NIT de la misma persona)

- a) Aviso al guardar e importar, sin bloquear; la comprobación 49 los cuenta.
- b) Bloqueo: un número no se repite entre tipos.
- **Recomendación: a.** Una persona natural con RUT tiene su cédula como NIT y puede aparecer de las dos formas; pero un pasaporte y una cédula de dos personas pueden coincidir. Bloquear daría falsos positivos.
- Si se cambia después: un índice único sobre el número para los tipos numéricos, tras limpiar los repetidos.

### 9.5 Vínculo con el CRM: uno a uno o varios

- a) Uno a uno.
- b) Un tercero con varias cuentas (sedes, sucursales en el CRM).
- **Recomendación: a.** Es lo más simple de entender y de mostrar; las sedes son direcciones del tercero, que quedan fuera (1.2).
- Si se cambia después: quitar el único de `cuenta_id` o pasar la PK a `(tercero_id, cuenta_id)`, en un `25b`.

### 9.6 ¿Se sincronizan los datos entre la cuenta y el tercero?

- a) No: crear desde la cuenta copia una vez; luego cada uno se edita por su lado.
- b) Sí: cambiar correo, teléfono o dirección en uno propone o aplica el cambio en el otro.
- **Recomendación: a.** La cuenta es comercial y el tercero fiscal: el correo de facturación no tiene por qué ser el del contacto comercial. b duplica triggers entre módulos y choca con la supresión de una cuenta del CRM.
- Si se cambia después: un botón «Traer datos de la cuenta» en la ficha, sin triggers.

### 9.7 ¿Cuándo se asigna el rol a demanda?

- a) Al publicar el primer documento (orden de compra o pedido publicado).
- b) Al crear el borrador.
- **Recomendación: a.** Un borrador que se borra no deja un proveedor que nunca lo fue, y la función de publicar ya es definer (4.7).
- Si se cambia después: Compras o Ventas llaman a `terceros_rol_asegurar` desde otra función; nada cambia aquí.

### 9.8 Responsabilidades tributarias: campos simples o códigos del RUT

- a) Cuatro campos: responsable de IVA (sí, no, sin dato), régimen simple, gran contribuyente, autorretenedor.
- b) Lista de códigos de responsabilidad fiscal del RUT (los que exige la factura electrónica).
- **Recomendación: a**, como fijó la directora para la primera versión. Facturación (0.9) traduce los cuatro campos a los códigos que pida el anexo y, si hacen falta más, añade la lista con un catálogo; lo confirma el asesor contable.
- Si se cambia después: una columna `responsabilidades text[]` con su catálogo y la migración de los cuatro campos.

### 9.9 Supresión de un tercero sin documentos

- a) Un administrador lo borra; el historial se suprime y queda solo la fila `delete` y la de `audit_log`.
- b) Nadie lo borra; solo se archiva.
- **Recomendación: a**, como el CRM. Un tercero con documentos no se borra (llave `restrict`): sus datos se conservan por la obligación de guardar los soportes, que confirma el asesor legal del cliente.
- Si se cambia después: quitar la política de `delete`.

## 10. Riesgos y lo que queda para Compras

### Riesgos

| Riesgo | Qué se hace |
|---|---|
| La misma persona en el CRM y en Terceros con datos distintos | Vínculo uno a uno visible en las dos fichas; crear desde la cuenta evita reescribir. Sin sincronización a propósito (9.6) |
| El CRM guarda el NIT con el DV pegado (BL-16 sin hacer): al crear desde la cuenta o al importar, un NIT de diez cifras se acepta con un DV propio | Propuesta de separación en el formulario (5.6) y aviso `terceros_dv_pegado` en el importador. La comprobación 45 no lo detecta: el DV cuadra con el número mal guardado |
| CC y NIT de la misma persona como dos terceros | Aviso en formulario e importador; comprobación 49 (9.4) |
| `exportar_terceros` no impide recorrer `terceros` por la API a quien lee | Igual que en el CRM (21c): el permiso gobierna la pantalla y deja rastro; acotar la lectura masiva es BL-12a para todos los módulos |
| La puente falta en una instalación (el 21e sin aplicar con Terceros ya activo antes que el CRM) | No ocurre por el orden de 2.5: el 21e se aplica al activar el CRM. La comprobación 48 lo detecta y dice qué correr |
| `25-terceros.sql` nombra el CRM fuera de la puente y aborta sin el CRM | Regla para agentes y prueba de `esquema.test.ts`; el paso 2 se ensaya con y sin `21-crm.sql` |
| La lista de `terceros_puede_leer()` se desalinea del registro | Prueba de `esquema.test.ts` contra los dependientes directos; un dependiente nuevo exige un `25b` |
| Un módulo crea una llave a `terceros` sin copias | Comprobación 47 y prueba de `esquema.test.ts` |
| El `statement_timeout` corta un lote de importación | Caso 23.23 y `TAMANO_LOTE` medido |
| Datos de personas naturales (cédula, correo, teléfono, dirección) leídos por todo usuario de Compras y Ventas | Necesarios para su trabajo; sin datos sensibles; `campoPersona` en los campos; supresión al borrar (2.7). La base legal del tratamiento (relación contractual) la confirma el asesor legal del cliente |
| La tabla de códigos DIAN de 2.2 cambia por norma | No se guarda aquí; Facturación la fija verificada contra el anexo vigente |
| La moneda del rol distinta de la moneda base sin multimoneda | Informativa; Compras y Ventas avisan al crear el documento y lo crean en la moneda base (D-15) |
| Un tercero archivado mientras se crea un documento suyo | El trigger de referencia lo rechaza en el alta; una carrera deja un borrador con un archivado, que la publicación de cada módulo vuelve a comprobar |

### Lo que queda para Compras (y Ventas)

- Crear sus documentos con `terceros_aplicar_referencia` (2.6) y su selector con `terceros_buscar(p_preferir => 'proveedor')`.
- En la función definer que publica la orden o la recepción, llamar `terceros_rol_asegurar(tercero, 'proveedor')` (4.7) y volver a rechazar un tercero archivado.
- Proponer `condicion_pago_dias` del rol proveedor en la orden y avisar si `moneda` no es la base.
- Decidir si la publicación refresca la copia del tercero (`tercero_nombre` en nulo, 2.6).
- Las retenciones de Facturación (BL-62) leerán `gran_contribuyente`, `autorretenedor`, `responsable_iva` y `regimen_simple`; el código de municipio y el correo, la factura electrónica.
- El puente con Existencias (4.8 de `inventario.md`) no cambia: la entrada externa no lleva tercero; si Compras lo quiere en la entrada, `inventario_documentos` recibe `terceros_aplicar_referencia` en un `24b`, nula por ser opcional, lo que exige ampliar la función a una referencia nula.
- Bloquear un proveedor, cuentas bancarias y varias direcciones, cuando se pidan (1.2).
