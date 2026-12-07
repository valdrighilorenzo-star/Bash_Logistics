// Lotes y series (docs/modulos/inventario.md, 2.3 y 7.3). El código se
// normaliza igual que en la base: sin espacios y en mayúsculas.

export const RE_LOTE = /^[A-Z0-9][A-Z0-9._/-]{0,39}$/

export const normalizarLote = (texto: string): string => texto.replace(/\s/g, '').toUpperCase()

const FORMATO = 'solo admite letras sin tilde, cifras y . _ / -, empieza por letra o cifra y llega hasta 40 caracteres.'

export function leerLote(texto: string): { ok: true; lote: string | null } | { ok: false; error: string } {
  const lote = normalizarLote(texto)
  if (lote === '') return { ok: true, lote: null }
  return RE_LOTE.test(lote) ? { ok: true, lote } : { ok: false, error: `El código ${FORMATO}` }
}

/** Una serie por renglón: cada una será una línea de cantidad 1. */
export function leerSeries(texto: string): { series: string[]; errores: string[] } {
  const series: string[] = []
  const errores: string[] = []
  for (const renglon of texto.split(/\r?\n/)) {
    const s = normalizarLote(renglon)
    if (s === '') continue
    if (!RE_LOTE.test(s)) errores.push(`${renglon.trim()}: el código ${FORMATO}`)
    else if (series.includes(s)) errores.push(`Serie repetida: ${s}`)
    else series.push(s)
  }
  return { series, errores }
}

/** Primero el que vence antes; los que no vencen al final; a igualdad, el código. */
export function ordenarLotes<T extends { vencimiento: string | null; lote_codigo: string | null }>(lista: T[]): T[] {
  return [...lista].sort(
    (a, b) =>
      (a.vencimiento ?? '9999-99-99').localeCompare(b.vencimiento ?? '9999-99-99') ||
      (a.lote_codigo ?? '').localeCompare(b.lote_codigo ?? ''),
  )
}
