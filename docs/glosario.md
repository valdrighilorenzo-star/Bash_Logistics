# Glosario de portal-producto

El código, la interfaz y los documentos usan el término canónico. La columna «No decir» evita sinónimos que confunden.

| Término | Definición | No decir |
|---|---|---|
| Instalación | El portal de un cliente: un proyecto Supabase y un sitio Netlify (fila única `instalacion`) | tenant, empresa (en el código) |
| Módulo | Parte del producto que se activa por instalación (`src/lib/modulos.ts`) | app, plugin |
| Núcleo | El módulo siempre activo: miembros, roles, perfiles, avisos, widgets | base, core |
| Límite | Tope entero de un módulo en `modulos_instalacion.limites` (null = sin límite) | cuota, plan |
| Conector | Servicio externo que usa un módulo (correo, calendario) a través del proxy | integración |
| Instalador | `tools/instalar/aplicar.mjs` y `modulos.mjs`, corridos por quien instala | migrador |
| Portes | Revisión cruzada de arreglos de seguridad con el repo de origen (`docs/portes.md`) | sincronización |
| Permiso | Clave `app_<slug>` o verbo_objeto en `roles.permissions` | privilegio |
| Cuenta de servicio | Perfil con `es_servicio`; no cuenta para el límite de miembros | bot, usuario técnico |
| Cuenta | Registro central del CRM: una persona atendida o una empresa (`crm_cuentas.tipo`) | cliente (en el código), lead, account |
| Contacto | Persona vinculada a una cuenta: familiar o responsable de una persona atendida, o contacto de una empresa | lead |
| Actividad | Nota, llamada, reunión, correo o visita registrada sobre una cuenta o un contacto | tarea, evento |
| Etapa | Momento del seguimiento de una cuenta, de la lista configurable de la instalación | estado del deal, pipeline stage |
| Datos de salud | Historia de salud de una persona atendida: cifrada, con permiso propio, segundo factor y registro de accesos | historia clínica (no es una HC legal) |
| Consentimiento | Autorización registrada de la persona para tratar sus datos (y los de salud) | aceptación |
| Producto | Lo que la instalación compra, vende o presta: un bien o un servicio con código (`productos`) | artículo, ítem, SKU, referencia (en el código) |
| Código | Identificador del producto, único también entre archivados y normalizado (mayúsculas, sin espacios) | referencia, SKU |
| Categoría | Nodo del árbol en el que se clasifican los productos, hasta tres niveles | familia, grupo, línea |
| Unidad base | La unidad menor en la que se cuenta el producto, a la que se refieren el precio de lista y todo factor | UOM, unidad de stock |
| Unidad alterna | Otra unidad en la que se compra o vende el producto, con su factor | presentación, empaque (en el código) |
| Factor de conversión | Cuántas unidades base hay en una unidad alterna; 1 o más, o el inverso de un entero | multiplicador, equivalencia (en el código) |
| Clase de impuesto | Clave del catálogo que dice qué impuesto lleva el producto por defecto | tarifa (es un dato de la clase), IVA del producto |
| Porcentaje (de la clase) | La tarifa de una clase de impuesto, copiada en cada línea al crearse | tarifa_pct |
| Precio de lista | Precio general de venta del producto por unidad base, en la moneda base, sin IVA | precio base, PVP |
| Línea | Fila de un documento o movimiento que cuenta un producto en una unidad, con sus copias congeladas | renglón, detalle (en el código) |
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
| Orden de compra | Documento con que la empresa pide productos a un proveedor | pedido de compra (en el código), OC suelto en pantalla |
| Emitir | Sacar una orden de borrador: le da número, calcula totales y decide la aprobación | publicar (para la orden), enviar |
| Aprobar | Autorizar una orden por aprobar | autorizar (en el código), firmar |
| Devolver | Regresar una orden por aprobar a borrador con un motivo | rechazar (en el código) |
| Autoaprobación | Aprobación de quien creó, editó o emitió la orden, admitida solo si no hay otro aprobador que no sea autor | — |
| Umbral de aprobación | Total por encima del cual una orden necesita aprobación | tope, límite (en el código) |
| Recepción | Documento con lo que llegó de una orden | entrada (es de Existencias), remisión (es del proveedor) |
| Pendiente | Lo pedido menos lo recibido en recepciones publicadas | saldo (es de Existencias) |
| Cerrar | Dar por terminada una orden recibida o recibida en parte; lo pendiente no llegará | cancelar, finalizar |
| Desglose de impuestos | Base y valor por clase de impuesto de una orden | liquidación |
| Puente | Archivo de esquema que une dos módulos y el instalador aplica cuando los dos están activos | integración (en el código) |
