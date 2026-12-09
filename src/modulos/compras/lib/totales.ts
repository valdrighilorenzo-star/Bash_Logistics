// Totales e impuestos (docs/modulos/compras.md, 5.1 y 5.3). Es la vista previa
// de lo que se escribe; el desglose guardado lo da la base. En enteros, para no
// arrastrar el error de los decimales binarios; redondeo como el round de
// Postgres (la mitad, lejos de cero).

import { aMicro, deMicro } from '../../inventario/lib/cantidades'
import { leerDecimal } from '../../productos/lib/numeros'
import type { Numero } from './tipos'

/** División entera redondeando la mitad lejos de cero (divisor positivo). */
export function dividir(n: bigint, d: bigint): bigint {
  const a = n < 0n ? -n : n
  const q = (a * 2n + d) / (d * 2n)
  return n < 0n ? -q : q
}

// Millonésimas → centavos y al revés
const CENTAVO = 10_000n
const aCentavos = (n: Numero) => dividir(aMicro(n), CENTAVO)
const deCentavos = (c: bigint) => deMicro(c * CENTAVO)

/** round(cantidad × precio, 2); null sin precio o sin cantidad. */
export function subtotalLinea(cantidad: Numero | null, precio: Numero | null): string | null {
  if (cantidad === null || cantidad === '' || precio === null || precio === '') return null
  // millonésimas × millonésimas → centavos
  return deCentavos(dividir(aMicro(cantidad) * aMicro(precio), 10_000_000_000n))
}

export type LineaCalculo = { impuesto: string; porcentaje: Numero; subtotal: Numero | null }
export type ClaseCalculada = { impuesto: string; porcentaje: string; base: string; valor: string }

/** Por clase y porcentaje: base = suma de subtotales, valor = round(base × % / 100, 2). */
export function desglose(lineas: LineaCalculo[]): ClaseCalculada[] {
  const grupos = new Map<string, { impuesto: string; porcentaje: string; base: bigint }>()
  for (const l of lineas) {
    // Las líneas sin precio no entran
    if (l.subtotal === null || l.subtotal === '') continue
    const porcentaje = deMicro(aMicro(l.porcentaje))
    const clave = `${l.impuesto}|${porcentaje}`
    const g = grupos.get(clave) ?? { impuesto: l.impuesto, porcentaje, base: 0n }
    g.base += aCentavos(l.subtotal)
    grupos.set(clave, g)
  }
  return [...grupos.values()].map((g) => ({
    impuesto: g.impuesto,
    porcentaje: g.porcentaje,
    base: deCentavos(g.base),
    // centavos × millonésimas de porcentaje / (100 × 1 000 000)
    valor: deCentavos(dividir(g.base * aMicro(g.porcentaje), 100_000_000n)),
  }))
}

export type Totales = { subtotal: string; impuestos: string; total: string }

export function totales(clases: { base: Numero; valor: Numero }[]): Totales {
  const subtotal = clases.reduce((s, c) => s + aCentavos(c.base), 0n)
  const impuestos = clases.reduce((s, c) => s + aCentavos(c.valor), 0n)
  return { subtotal: deCentavos(subtotal), impuestos: deCentavos(impuestos), total: deCentavos(subtotal + impuestos) }
}

/**
 * Umbral guardado en instalacion.ajustes.compras.umbral_aprobacion (5.3):
 * ausente o null es sin aprobación por monto; un número entre 0 y el máximo de
 * importe es el umbral; cualquier otra cosa falla cerrado (0).
 */
export function leerUmbral(valor: unknown): number | null {
  if (valor === null || valor === undefined) return null
  return typeof valor === 'number' && valor >= 0 && valor < 1e14 ? valor : 0
}

/**
 * Lo escrito en Administración: vacío es sin umbral. Solo sale un número que la
 * base lea tal cual (de 0 al máximo de importe, con hasta 4 decimales).
 */
export function umbralDeCampo(texto: string): { umbral: number | null } | { error: string } {
  if (!texto.trim()) return { umbral: null }
  const s = leerDecimal(texto, ',')
  if (s === null || s.startsWith('-') || (s.split('.')[1] ?? '').length > 4 || Number(s) >= 1e14) {
    return { error: 'Escribe un importe de cero o más, con hasta 4 decimales.' }
  }
  return { umbral: Number(s) }
}

/** Estrictamente mayor: un total igual al umbral no pasa por aprobación. */
export function quedaPorAprobar(total: Numero, umbral: number | null): boolean {
  return umbral !== null && aMicro(total) > aMicro(umbral.toFixed(4))
}
