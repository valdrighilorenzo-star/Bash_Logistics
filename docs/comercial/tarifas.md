# Tarifas de Bash Logistics

Propuesta del 2026-12-04 (decisión PP-DEC-28). Precios en pesos colombianos, sin IVA (19 %). El equivalente en dólares se calcula con una **TRM de referencia de COP 3.500 por USD** y se redondea al dólar entero. La TRM de referencia y la base de costos se revisan cada trimestre, y los precios cada enero con el IPC.

El formulario `formulario/index.html` usa esta misma lista de precios en su objeto `PRECIOS`. Si se cambia una cifra aquí, hay que cambiarla también allí.

| Lector | Qué leer |
|---|---|
| Quien vende | §2 Planes, §3 Mensualidad, §4 Implementación, §5 Recargos, §7 Ejemplos |
| Quien instala | §1 Base de costos y §6 Condiciones |
| Una IA que cotiza | Todo el documento, y además «Reglas para agentes» al final |

> **En resumen.** El cobro tiene tres partes:
> - **Implementación:** un pago único que depende del plan y del número de usuarios.
> - **Mensualidad:** una base por instalación más un valor por usuario activo.
> - **Recargos mensuales:** solo para los módulos que consumen capacidad (IA, WhatsApp, almacenamiento, rendimiento, facturación electrónica, sitio web, CRM externo y datos sensibles).
>
> Hoy solo el plan Arranque está completo para vender. Los demás planes incluyen módulos en estado `planeado`.

## 1. Base de costos

### 1.1 Precios de los proveedores (consultados el 2026-12-04)

| Proveedor | Concepto | Precio | Fuente |
|---|---|---|---|
| Supabase | Plan Pro por organización | USD 25 al mes, con USD 10 de crédito de cómputo | [supabase.com/pricing](https://supabase.com/pricing) |
| Supabase | Cómputo por proyecto | Micro USD 10, Small USD 15 y Medium USD 60 al mes | [Manage Compute usage](https://supabase.com/docs/guides/platform/manage-your-usage/compute) |
| Supabase | Ejemplo oficial con tres proyectos Micro | 25 + 30 − 10 = USD 45 al mes | [Billing FAQ](https://supabase.com/docs/guides/platform/billing-faq) |
| Netlify | Plan Pro | USD 20 al mes por equipo, con miembros ilimitados y 3.000 créditos (bajó de 5.000 en julio de 2026) | [netlify.com/pricing](https://www.netlify.com/pricing/) |
| Vercel | Plan Pro, solo como referencia | USD 20 al mes con un puesto incluido y USD 20 por cada puesto adicional | [Vercel Pro plan](https://vercel.com/docs/plans/pro-plan) |
| Gemini API | Modelo Flash | Tarifa introductoria hasta el 2026-12-31; desde el 2027-01-01, USD 1,50 de entrada y USD 7,50 de salida por millón de tokens (lista de Vertex AI). Se calcula con la tarifa de 2027 | [ai.google.dev/pricing](https://ai.google.dev/gemini-api/docs/pricing) |
| WhatsApp Cloud API | Colombia, por mensaje entregado | Marketing unos USD 0,0144; utilidad y autenticación unos USD 0,0009; servicio gratis. Cifra provisional: las fuentes no coinciden y Meta subió la utilidad en Colombia | [Meta, pricing](https://developers.facebook.com/docs/whatsapp/pricing) |
| HubSpot | Starter, lo paga el cliente | USD 15 al mes por puesto con pago anual y USD 20 mes a mes, sin contar promociones | [hubspot.com/pricing](https://www.hubspot.com/pricing/suite/starter) |
| Google Workspace | Business Starter, lo paga el cliente | COP 29.200 al mes por usuario con plan anual y COP 35.000 con plan flexible | [Google Workspace](https://knowledge.workspace.google.com/admin/billing/compare-flexible-and-annual-fixed-term-payment-plans?hl=es) |
| Dominio `.co` | Renovación anual | Unos USD 31 a 36 al año | [Dynadot](https://www.dynadot.com/es/dominio/co), [OVHcloud](https://www.ovhcloud.com/es/domains/tld/co/) |
| Facturación electrónica | Proveedor tecnológico habilitado por la DIAN | No publican precios; hay que pedir cotización | [Lista de la DIAN](https://micrositios.dian.gov.co/sistema-de-facturacion-electronica/proveedores-tecnologicos/) |
| TRM | Dólar en Colombia | COP 3.495,77 el 2026-12-01; se toman COP 3.500 como referencia | [Dolarhoy](https://www.dolarhoy.co/), [Superfinanciera](https://www.superfinanciera.gov.co/) |

### 1.2 Modelo de hospedaje

Cada cliente tiene su propio proyecto de Supabase y su propio sitio de Netlify (PP-DEC-01). Nada se comparte entre clientes.

- **Por defecto,** los proyectos viven en la organización Supabase Pro de Bash y los sitios en el equipo Netlify Pro de Bash. Cada cliente cuesta su cómputo y una parte de las dos cuotas fijas.
- **Si el cliente lo pide,** los proyectos se abren en cuentas a su nombre y él paga Supabase y Netlify directamente. En ese caso la base mensual se reduce en COP 100.000 y no se cobran los recargos de rendimiento, porque el cómputo lo paga el cliente (§3). El descuento queda por debajo del ahorro más bajo (COP 113.750, escenario Pequeña) para que Bash nunca pierda.

Para calcular el reparto de las cuotas fijas (USD 25 de Supabase y USD 20 de Netlify) se asume el peor caso razonable: **dos clientes**, es decir USD 22,50 por cliente. Con cinco clientes baja a USD 9.

- El crédito de USD 10 de Supabase no se descuenta, por prudencia.
- El correo sale por el buzón del propio cliente (conector `correo`) y no cuesta nada a Bash.
- El dominio también es del cliente; la app vive en un subdominio suyo.

### 1.3 Costo mensual por instalación

El soporte se valora en COP 60.000 por hora como costo interno.

| Escenario | Usuarios | Cómputo | Reparto fijo | Infraestructura | Soporte | Costo total |
|---|---|---|---|---|---|---|
| Pequeña | hasta 10 | Micro USD 10 | USD 22,50 | USD 32,50 = COP 113.750 | 1 h = COP 60.000 | **COP 173.750** |
| Mediana | 11 a 25 | Small USD 15 | USD 22,50 | USD 37,50 = COP 131.250 | 3 h = COP 180.000 | **COP 311.250** |
| Grande | más de 25 | Medium USD 60 | USD 22,50 | USD 82,50 = COP 288.750 | 6 h = COP 360.000 | **COP 648.750** |

**Costo variable** (se cobra en los recargos de §5):
- **IA:** una consulta típica de 3.000 tokens de entrada y 800 de salida cuesta USD 0,0105, unos COP 37.
- **Almacenamiento adicional:** USD 0,021 por GB al mes.
- **WhatsApp:** el costo de Meta por mensaje.
- **Facturación electrónica:** el precio del proveedor por documento.

Margen bruto objetivo: **60 % o más** sobre infraestructura y soporte. En Arranque se cumple salvo en tres puntos donde sube el escenario de costo: con 3 usuarios queda en 57 %, con 11 en 58 % y con 26 en 59 %.

## 2. Planes

Los planes son paquetes comerciales. Los módulos se siguen activando con `tools/instalar/modulos.mjs` y respetan las dependencias de `docs/modulos.md`.

| Plan | Módulos | Disponible hoy |
|---|---|---|
| **Arranque** | Núcleo, Correo, CRM e Inventario | Sí, todos los módulos están disponibles |
| **Operación** | Arranque más Calendario, Proyectos, Manuales, Cotizador, Compras, Ventas y Existencias | No: esos siete están `planeado` |
| **Empresa** | Operación más Facturación, Cartera, Contabilidad, Gerencia y RR. HH. | No: esos cinco están `planeado` |

- La IA, Licitaciones y Sitio web se contratan como recargos (§5), en cualquier plan.
- Un módulo `planeado` no se vende como si estuviera listo. Un cliente que necesite Operación o Empresa entra hoy por Arranque y sube de plan cuando su módulo esté disponible; la diferencia de implementación se cobra entonces.

## 3. Mensualidad

**Mensualidad = base por instalación + usuarios activos × valor por usuario del plan + recargos (§5)**

| Concepto | COP al mes | USD al mes |
|---|---|---|
| Base por instalación | 280.000 | 80 |
| Usuario en Arranque | 40.000 | 11 |
| Usuario en Operación | 55.000 | 16 |
| Usuario en Empresa | 75.000 | 21 |
| Descuento si el cliente paga Supabase y Netlify en su propia cuenta | −100.000 | −29 |

- **Usuario activo:** el que inicia sesión al menos una vez en el mes. Mínimo 3 usuarios.
- **Pago anual:** se pagan 10 mensualidades y se reciben 12. Los recargos de consumo (WhatsApp, documentos electrónicos) se facturan aparte cada mes.

## 4. Implementación

Es un pago único que se hace antes de instalar.

**Implementación = piso del plan + usuarios por encima de los incluidos × COP 150.000 + bloques de migración + activaciones (§5) + horas de personalización**

| Plan | Piso (COP) | Piso (USD) | Usuarios incluidos |
|---|---|---|---|
| Arranque | 2.500.000 | 714 | 5 |
| Operación | 4.500.000 | 1.286 | 8 |
| Empresa | 8.000.000 | 2.286 | 15 |

El piso incluye:
- la instalación del Supabase y el Netlify;
- la marca: nombre visible, logo, colores, tema y subdominio;
- los roles y permisos;
- la carga de 1 fuente de datos con hasta 2.000 registros;
- 2 sesiones de capacitación de 2 horas.

| Adicional | COP | USD |
|---|---|---|
| Usuario por encima de los incluidos (alta, rol y acompañamiento) | 150.000 | 43 |
| Bloque de migración. Cada fuente de datos adicional suma 1 bloque; por volumen, de 2.000 a 7.000 registros suman 1 bloque y de 7.000 a 20.000 suman 3; más de 20.000 se cotiza | 400.000 | 114 |
| Hora de personalización (campos, flujos, reportes) | 120.000 | 34 |
| Sesión de capacitación adicional de 2 h | 250.000 | 71 |

## 5. Recargos por capacidad

Cada recargo tiene su límite en la instalación (los límites de `modulos.ts`, PP-DEC-15). Si el cliente lo supera, no se le cobra automáticamente: se le avisa y pasa al paquete siguiente.

| Recargo | Mensual (COP) | Mensual (USD) | Activación única (COP) | Qué cubre |
|---|---|---|---|---|
| IA, paquete de 500 consultas | 60.000 | 17 | — | Gemini. Costo unos COP 18.400 |
| IA, paquete de 2.000 consultas | 200.000 | 57 | — | Costo unos COP 73.500 |
| WhatsApp, por número | 80.000 | 23 | 400.000 | Verificación del negocio y plantillas. El consumo de Meta se cobra aparte con un 20 % encima y se avisa antes de activar |
| Almacenamiento, cada 10 GB por encima de los 5 GB incluidos | 15.000 | 4 | — | Archivos y adjuntos. Por rangos: 5 a 15 GB, 1 bloque; 15 a 30 GB, 3; 30 a 50 GB, 5; más de 50 GB se cotiza |
| Rendimiento nivel 2 (Small) | 30.000 | 9 | — | Se aplica desde 11 usuarios o con 1.000 a 5.000 documentos al mes |
| Rendimiento nivel 3 (Medium) | 280.000 | 80 | — | Se aplica desde 26 usuarios o con más de 5.000 documentos al mes |
| Licitaciones, por fuente vigilada | 40.000 | 11 | — | Módulo `planeado` |
| Facturación electrónica DIAN | 90.000 | 26 | según proveedor | Integración con el proveedor tecnológico. Los documentos se cobran al costo del proveedor con un 25 % encima. Módulo `planeado` |
| Sitio web público | 150.000 | 43 | se cotiza | Hosting y mantenimiento. El diseño se cotiza aparte. Módulo `planeado` |
| CRM externo (HubSpot u otro) | 60.000 | 17 | 1.200.000 | Sincronización. La licencia del CRM la paga el cliente |
| Datos sensibles (salud) | 120.000 | 34 | — | Cifrado, segundo factor, registro de accesos y consentimiento (PP-DEC-19, Ley 1581) |
| Dominio gestionado por Bash | 12.500 | 4 | — | Solo si el cliente no tiene dominio propio. Equivale a COP 150.000 al año |

## 6. Soporte y condiciones

| Plan | Canal | Respuesta | Incluye |
|---|---|---|---|
| Arranque | Correo | 2 días hábiles | Actualizaciones del producto |
| Operación | Correo y WhatsApp | 1 día hábil | Revisión mensual de 30 minutos |
| Empresa | Correo y WhatsApp | 4 horas hábiles si el fallo es crítico | Reunión mensual |

- **Permanencia mínima:** 6 meses en pago mensual.
- **Salida del cliente:**
  - se le entrega la exportación CSV de cada módulo y una copia completa de su base de datos;
  - si lo pide, se le traspasa el proyecto Supabase a su propia cuenta por COP 500.000;
  - los datos se borran 30 días después del fin del contrato, con constancia escrita.
- **Reajuste:** cada enero, según el IPC del año anterior.
- **Impuestos:** IVA del 19 % en Colombia. La facturación al exterior debe revisarla el contador.

## 7. Ejemplos

Los tres ejemplos están calculados con §3, §4 y §5, y el formulario los reproduce exactamente.

### A. Pyme pequeña: Arranque, 5 usuarios, sin recargos

| | COP | USD |
|---|---|---|
| Mensualidad: 280.000 + 5 × 40.000 | **480.000** | 137 |
| Implementación: piso, con los 5 usuarios incluidos | **2.500.000** | 714 |
| Pago anual: 10 × 480.000 | 4.800.000 | 1.371 |

Costo del escenario Pequeña: COP 173.750. Margen: 64 %.

### B. Empresa mediana: Operación, 12 usuarios, IA de 500 consultas, 15 GB de archivos, entre 2.000 y 7.000 registros a migrar

| | COP | USD |
|---|---|---|
| Base más usuarios: 280.000 + 12 × 55.000 | 940.000 | |
| IA 500 + almacenamiento (1 bloque) + rendimiento nivel 2 | 105.000 | |
| **Mensualidad** | **1.045.000** | 299 |
| Piso de Operación | 4.500.000 | |
| 4 usuarios adicionales × 150.000 | 600.000 | |
| 1 bloque de migración | 400.000 | |
| **Implementación** | **5.500.000** | 1.571 |

Costo: escenario Mediana COP 311.250, más IA unos COP 18.400, más almacenamiento unos COP 1.000. Margen: 68 %. Este ejemplo es una cotización a futuro, porque Operación todavía no está disponible.

### C. Perfil con datos de salud: Arranque, 6 usuarios, datos sensibles, IA de 500 consultas y WhatsApp

| | COP | USD |
|---|---|---|
| Base más usuarios: 280.000 + 6 × 40.000 | 520.000 | |
| Datos sensibles + IA 500 + WhatsApp | 260.000 | |
| **Mensualidad** (sin el consumo de WhatsApp) | **780.000** | 223 |
| Consumo de WhatsApp de referencia: 300 mensajes de utilidad y 100 de marketing, con el 20 % | unos 7.200 | 2 |
| Piso de Arranque + 1 usuario adicional + activación de WhatsApp | **3.050.000** | 871 |

Costo: infraestructura Pequeña COP 113.750, más 2 horas de soporte (COP 120.000; una más que el escenario Pequeña, por los consentimientos y el registro de accesos de los datos de salud), más IA unos COP 18.400. En total, unos COP 252.150, sin contar el consumo de WhatsApp, que se cobra aparte con su margen. Margen: 68 %.

## Reglas para agentes

- No se cotiza un módulo `planeado` como si estuviera disponible. Se consulta `docs/modulos.md` antes de cotizar.
- Una cifra que cambie aquí se cambia también en `PRECIOS` de `formulario/index.html`, y se comprueba que los tres ejemplos de §7 siguen saliendo iguales en el formulario.
- Un precio de proveedor nuevo lleva su fecha de consulta y su enlace. Nunca se usa una cifra de memoria.
- Las respuestas de un cliente real no se guardan en este repositorio.
