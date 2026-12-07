# Orden O2b — Correcciones de la revisión de la unidad de interfaz

Sigues en la rama `bl/ui` (tu commit 0f22c61). Corrige estos tres hallazgos de la revisión de Codex. Cambios mínimos; español; sin emojis.

1. **Alta — `src/components/Dialogo.tsx`.** Con el formulario sucio, la confirmación «¿Descartar los cambios?» queda montada junto al diálogo padre, los dos con `aria-modal` y su propia trampa de foco; los manejadores de teclado compiten (la trampa del padre puede impedir llegar a «Descartar» o «Seguir editando» y Escape puede afectar a ambos). Esperado: mientras la confirmación está abierta, solo ella es modal y gestiona Tab y Escape; el padre suspende su trampa de foco y su manejo de Escape (y queda `inert` o `aria-hidden` para lectores); Escape cierra solo la confirmación y devuelve el foco al control del padre que la abrió. Si `Dialogo` se usa en otros diálogos anidados del producto, que la solución sirva para todos (una pila de diálogos es aceptable). Añade una prueba de lógica pura si extraes la pila o la decisión de quién gestiona el teclado a una función (las pruebas son Vitest sin jsdom: solo lógica pura).
2. **Baja — `src/components/ErrorCarga.tsx`.** Sin `alReintentar`, no se muestra el botón «Reintentar».
3. **Baja — `src/lib/__tests__/tamanos-minimos.test.ts`.** En el atajo `font:` no tomes el interlineado (lo que va tras `/`) como tamaño: `font: 16px/10px Arial` no es un hallazgo; `font: 600 10px/1 serif` sí. Añade los dos casos a la prueba de la propia expresión.

Antes de terminar: `npm run typecheck` y `node tools/seguridad/escanear-secretos.mjs` limpios (vitest y build los corre la directora). Un commit `bl/ui: correcciones de la revisión` por su encargo expreso, sin push. Informe de 200 palabras como máximo.
