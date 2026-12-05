# Cuestionario de diagnóstico para clientes de Bash Logistics

Es el guion para evaluar la situación de un cliente y ajustar Bash Logistics a lo que necesita. Las preguntas van de lo creativo a lo técnico y terminan en lo comercial.

Hay dos formas de usarlo:
- en una reunión de levantamiento, como guion;
- dejando que el cliente llene él mismo `formulario/index.html`, que contiene las mismas preguntas y al final calcula una recomendación con los precios de `tarifas.md`.

Al cliente se le habla de «usted».

| Lector | Qué leer |
|---|---|
| Quien hace la reunión | Las secciones 1 a 12 en orden; las preguntas marcadas con **[clave]** son las que deciden el precio |
| Quien cotiza | La tabla «De las respuestas a la propuesta», al final |
| Una IA | Todo el documento, y además «Reglas para agentes» |

> **En resumen.** Doce bloques. Las preguntas marcadas con [clave] llevan al plan, a los usuarios, a los recargos y a la implementación. Las demás ajustan la configuración, la marca y el alcance. Cada pregunta indica entre corchetes qué decide.

Abreviaturas de lo que decide cada pregunta:

| Etiqueta | Significado |
|---|---|
| **P** | Plan |
| **U** | Usuarios |
| **R** | Recargo |
| **I** | Implementación |
| **C** | Configuración (no cambia el precio) |
| **A** | Alcance y riesgo |

## 1. Empresa y contexto

1. Razón social, NIT y sector. [C]
2. ¿Cuántas personas trabajan en la empresa? 1–10 · 11–50 · 51–200 · más de 200. [U, A]
3. ¿Cuántas sedes o bodegas tiene? [C, I]
4. ¿En qué país opera y en qué moneda factura? Esa será la moneda base de la instalación (PP-DEC-24). [C]
5. ¿Hay más de una empresa o razón social que deba trabajar en el mismo sistema? Si la respuesta es sí, se necesita una instalación por empresa (PP-DEC-01). [P, A]

## 2. Objetivos y dolores

1. ¿Qué problema quiere resolver primero? Opciones: ventas y seguimiento a clientes · inventario · compras · facturación y cartera · proyectos · información dispersa · otro. [P]
2. ¿Qué pasaría si no lo resuelve en los próximos 6 meses? [A]
3. ¿Cómo sabrá dentro de 90 días que funcionó? Pida un indicador con cifra, por ejemplo «cotizar en menos de 1 día». [A]
4. ¿Ya intentó resolverlo con otra herramienta? ¿Por qué no funcionó? [A]

## 3. Procesos por área

Para cada área se pregunta: ¿la necesita? ¿Cómo la lleva hoy (papel, Excel, otro software)? ¿Qué volumen tiene al mes?

| Área | Módulo | Estado | Decide |
|---|---|---|---|
| Clientes, prospectos y seguimiento | CRM | disponible | P |
| Catálogo de productos y servicios | Inventario | disponible | P |
| Correo del equipo dentro del sistema | Correo | disponible | P |
| Agenda y citas | Calendario | planeado | P |
| Proyectos y tareas | Proyectos | planeado | P |
| Procedimientos y manuales | Manuales | planeado | P |
| Cotizaciones | Cotizador | planeado | P |
| Compras a proveedores | Compras | planeado | P |
| Pedidos y ventas | Ventas | planeado | P |
| Existencias y bodegas | Existencias | planeado | P |
| Facturación | Facturación | planeado | P, R |
| Cuentas por cobrar | Cartera | planeado | P |
| Contabilidad | Contabilidad | planeado | P |
| Indicadores de gerencia | Gerencia | planeado | P |
| Personal, contratos y novedades | RR. HH. | planeado | P |
| Búsqueda de licitaciones públicas | Licitaciones | planeado | R |

Preguntas complementarias:
1. **[clave]** ¿Cuántos documentos genera al mes, sumando cotizaciones, pedidos y facturas? Menos de 1.000 · 1.000 a 5.000 · más de 5.000. [R: rendimiento]
2. ¿Qué pasos se aprueban hoy, quién los aprueba y por qué? Por ejemplo, descuentos o compras por encima de un monto. [C, I]

## 4. Equipo y usuarios

1. **[clave]** ¿Cuántas personas usarán el sistema cada mes? [U, R: rendimiento]
2. ¿Qué roles hay (gerencia, comercial, bodega, administración, operación) y qué no debe ver cada uno? [C, I]
3. ¿Hay usuarios ocasionales que entran pocas veces al mes? Solo se cobran los meses en que entran. [U]
4. ¿Cuántos usuarios espera tener dentro de 12 meses? [U, A]
5. ¿Quién será el administrador del sistema dentro de la empresa? [C]

## 5. Datos y migración

1. **[clave]** ¿De cuántas fuentes vienen los datos: hojas de Excel, otro software, papel? [I]
2. **[clave]** ¿Cuántos registros hay que cargar en total (clientes, contactos y productos)? Hasta 2.000 · 2.000 a 7.000 · 7.000 a 20.000 · más de 20.000. [I]
3. ¿Los datos están limpios: sin duplicados, con documentos de identidad y con códigos de producto? [I, A]
4. ¿Necesita traer el histórico (ventas o actividades pasadas) o solo los datos vigentes? [I]

## 6. Integraciones

1. **[clave]** ¿Quiere atender o avisar a sus clientes por WhatsApp desde el sistema? [R]
2. **[clave]** ¿Usa HubSpot u otro CRM que deba seguir sincronizado? [R]
3. **[clave]** ¿Necesita emitir factura electrónica DIAN desde el sistema? ¿Tiene ya un proveedor tecnológico? [R]
4. **[clave]** ¿Quiere un sitio web público conectado al sistema, con formularios de contacto que entran al CRM? [R]
5. ¿Qué correo usa el equipo (Google Workspace, Microsoft 365, otro)? El módulo Correo usa su propio buzón. [C]
6. ¿Usa calendarios compartidos que haya que mantener sincronizados? [C]
7. ¿Necesita conciliar con el banco o importar extractos? [A: planeado]

## 7. Marca y experiencia

1. ¿Qué nombre verá el equipo dentro de la aplicación? (`VITE_PORTAL_NOMBRE`) [C]
2. ¿Tiene logo en vector (SVG o PDF) y colores de marca? [C]
3. ¿Qué tema prefiere por defecto: claro, cálido u oscuro? [C]
4. ¿Qué tono quiere en los textos del sistema: más formal o más cercano? [C]
5. ¿En qué dirección quiere la aplicación, por ejemplo `app.suempresa.com`? [C]
6. ¿El equipo la usará sobre todo en el computador, en el celular o en ambos? [C, A]

## 8. Técnico e infraestructura

1. **[clave]** ¿Tiene dominio propio? Si no lo tiene, ¿quiere que Bash lo registre y lo administre? [R]
2. ¿Prefiere que el sistema se hospede en las cuentas de Bash o en cuentas a nombre de la empresa, pagando usted directamente Supabase y Netlify? [C: descuento en la base]
3. ¿Quién administra hoy la tecnología en la empresa? [C]
4. ¿Cómo es la conexión a internet en las sedes y bodegas? [A]
5. ¿Tiene alguna política de TI que el sistema deba cumplir, como bloqueo de sitios o equipos administrados? [A]

## 9. Seguridad y normativa

1. **[clave]** ¿Va a guardar datos sensibles, como información de salud de pacientes o personas atendidas? [R: datos sensibles]
2. ¿Tiene una política de tratamiento de datos personales y recoge el consentimiento (Ley 1581 de 2012)? [A]
3. ¿Quiere que todo el equipo use segundo factor de autenticación o solo quien lo elija? [C]
4. ¿Cuánto tiempo debe conservar los registros y el historial de cambios? [C, A]
5. ¿Le han hecho o le harán auditorías externas? [A]

## 10. Capacidad

1. **[clave]** ¿Cuántos archivos y adjuntos espera guardar en el primer año? Menos de 5 GB · 5 a 15 GB · 15 a 30 GB · 30 a 50 GB · más de 50 GB. [R: almacenamiento]
2. **[clave]** ¿Quiere usar el asistente de IA para redactar, resumir y buscar? Sin IA · uso ligero (hasta 500 consultas al mes) · uso intensivo (hasta 2.000). [R: IA]
3. **[clave]** ¿Cuántas fuentes de licitaciones quiere vigilar, si alguna? [R]
4. ¿Cuántos mensajes de WhatsApp calcula enviar al mes, separando avisos y promociones? [R: consumo]

## 11. Presupuesto, plazos y soporte

1. ¿Qué rango de inversión tiene previsto para la implementación? [A]
2. ¿Y para la mensualidad? [A]
3. ¿Para qué fecha necesita el sistema funcionando? [A]
4. ¿Qué soporte espera: correo con respuesta en 2 días, en 1 día, o atención en horas para los fallos críticos? [P]
5. ¿Prefiere pagar mes a mes o anual, que da 2 meses gratis? [C]

## 12. Decisión

1. ¿Quién toma la decisión y quién la paga? [A]
2. ¿Qué otras opciones está evaluando? [A]
3. ¿Qué criterios pesan más en la decisión: precio, facilidad, soporte, que sea a la medida, seguridad? [A]
4. ¿Cuál es el siguiente paso acordado y en qué fecha? [A]

## De las respuestas a la propuesta

`formulario/index.html` aplica estas reglas en el mismo orden.

| Resultado | Regla |
|---|---|
| **Plan** | **Empresa** si marca Facturación, Cartera, Contabilidad, Gerencia o RR. HH. **Operación** si marca Calendario, Proyectos, Manuales, Cotizador, Compras, Ventas o Existencias. En cualquier otro caso, **Arranque**. Si el plan resultante incluye módulos `planeado`, se avisa y se ofrece entrar por Arranque. |
| **Usuarios** | La respuesta 4.1, con un mínimo de 3. |
| **Rendimiento** | Nivel 3 si hay más de 25 usuarios o más de 5.000 documentos al mes. Nivel 2 si hay más de 10 usuarios o entre 1.000 y 5.000 documentos. Si no, ninguno. |
| **IA** | La respuesta 10.2: sin recargo, paquete de 500 o paquete de 2.000. |
| **Almacenamiento** | Bloques de 10 GB por encima de 5 GB: 5 a 15 GB = 1 bloque; 15 a 30 GB = 3 bloques; 30 a 50 GB = 5 bloques; más de 50 GB = se cotiza. |
| **WhatsApp, CRM externo, factura electrónica, sitio web, datos sensibles, dominio** | Un recargo por cada «sí» en 6.1, 6.2, 6.3, 6.4, 9.1 y 8.1. |
| **Licitaciones** | Un recargo por cada fuente de la respuesta 10.3. |
| **Hospedaje propio** | Si en 8.2 elige cuentas a nombre de la empresa, se aplica el descuento de la base y no se cobra rendimiento. |
| **Próximamente** | Se avisa de cada módulo `planeado` que entre en la propuesta, sea por la lista de 3 o por los recargos de facturación electrónica, sitio web y licitaciones. |
| **Varias empresas** | Si 1.5 es «sí», se avisa que cada razón social es una instalación aparte y se cotiza. |
| **Implementación** | Piso del plan; más los usuarios por encima de los incluidos; más los bloques de migración (fuentes adicionales de 5.1, más 1 bloque si hay entre 2.000 y 7.000 registros o 3 bloques si hay entre 7.000 y 20.000; más de 20.000 se cotiza); más las activaciones de WhatsApp y del CRM externo. La personalización se cotiza por horas después de la reunión. |

## Reglas para agentes

- Las respuestas de un cliente real se guardan fuera de este repositorio. Por ejemplo, las de un cliente de `clientes\` van en la carpeta de ese cliente.
- Si se añade o se quita una pregunta [clave], se actualizan la tabla de reglas, el formulario y `tarifas.md` en el mismo cambio.
- Los nombres y los estados de los módulos salen de `docs/modulos.md`.
