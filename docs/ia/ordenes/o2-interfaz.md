# Orden O2 — Interfaz común: pautas del portal 2.x aplicadas al shell, CRM y Productos

Eres implementador en Bash Logistics. Lee primero `AGENTS.md`, `GUIA-UI.md` y `~/IA/estandares/ui.md` y `~/IA/estandares/00-principios.md` (están en `~/IA/estandares/`). Español, sin emojis, sin leyendas explicativas, sin texto de ayuda nuevo. Cambios quirúrgicos: no reformatees ni toques lo que no esté en esta orden.

## Alcance (en este orden)
1. **Diálogos** (`src/components/Dialogo.tsx` y su CSS): entrada con un fundido breve del fondo y de la caja (≤ 160 ms) que se omite con `prefers-reduced-motion: reduce`. Añade una prop opcional para «hay cambios sin guardar»: si está activa, cerrar por Esc, por la ×, por «Cancelar» o por clic en el fondo pregunta «¿Descartar los cambios?» con «Descartar» (peligro) y «Seguir editando»; sin cambios, cierra directo. Úsala en `FormCuenta`, `FormContacto`, `FormActividad` (`src/modulos/crm/paginas/`) y `FormProducto` (`src/modulos/productos/paginas/`), comparando el estado del formulario con el inicial. Mientras guarda, los campos quedan bloqueados y un doble clic en Guardar no envía dos veces.
2. **Ficha inexistente**: `FichaCuenta` y `FichaContacto` deben comportarse como `FichaProducto` (0.7.6): id que no existe o no es un uuid válido → «Esa cuenta no existe.» / «Ese contacto no existe.» con un botón para volver a la lista; nunca un aviso técnico.
3. **Resumen en una fila** (`src/components/Resumen.tsx`): cuadros del mismo tamaño que reparten el ancho; los contadores que filtran siguen filtrando y marcan el activo (`aria-pressed`); en 375 px se reparten en varias líneas sin partir un importe.
4. **Zona de clic y tamaño de letra**: todo botón o control de icono tiene al menos 24 × 24 px de zona de clic (WCAG 2.5.8); ningún `font-size` por debajo de 12 px (0,75 rem) en `src/**/*.css`. Añade la prueba `src/lib/__tests__/tamanos-minimos.test.ts` que lea los CSS y falle si encuentra un `font-size` menor de 12 px o 0,75 rem.
5. **Filas y tarjetas que abren una ficha**: si abren con `onClick`, que sean alcanzables con Tab y se abran con Enter o Espacio (o que sean un enlace real). Revisa listas de Cuentas, Contactos y Productos, en tabla y en tarjetas.
6. **Estados de carga y error**: donde una carga fallida deje la pantalla vacía o sin salida (CRM, Productos, Administración), que diga qué pasó y ofrezca «Reintentar», usando `EstadoVacio` y `Skeleton` existentes.

Fuera de alcance: temas, colores, la página Ajustes, divisas, cualquier cambio de esquema o de funciones de Netlify.

## Reglas
- Todo `<input>`/`<textarea>` nuevo con `autoComplete="off"`; los datos de personas usan `campoPersona` (`src/lib/campos.ts`).
- Antes de terminar: `npm run typecheck`, `npx vitest run --maxWorkers=8`, `npm run build` y `node tools/seguridad/escanear-secretos.mjs`, todos limpios.
- Comitea tú mismo al terminar, un solo commit con el mensaje `bl/ui: interfaz común del portal 2.x` (la directora renumera al integrar; el commit es por su encargo expreso). Sin push.

## Informe final (máx. 400 palabras)
Qué cambiaste por punto (archivos), qué no pudiste hacer y por qué, resultado de las cuatro comprobaciones, y qué pantallas conviene mirar en el navegador.
